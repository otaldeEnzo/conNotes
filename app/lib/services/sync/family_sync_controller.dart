import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Color;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../controllers/canvas_history_controller.dart';
import '../../ffi/native_bridge.dart';
import '../../models/ai_message_model.dart';
import '../../models/canvas_card_model.dart';
import '../../models/split_media_canvas_binding_model.dart';
import '../../models/sync/sync_device_model.dart';
import '../../models/sync/sync_operation_model.dart';
import '../../widgets/canvas_dot_grid_painter.dart';
import '../../widgets/ink_models.dart';
import '../../widgets/note_models.dart';
import '../../widgets/undo_commands.dart';
import '../settings_service.dart';
import '../workspace_storage_service.dart';
import 'blob_cas_service.dart';
import 'lan_transport_service.dart';
import 'sync_outbox_service.dart';
import 'sync_progress_state.dart';
import 'sync_transport_coordinator.dart';

/// Preferências persistentes de sincronização multi-dispositivo
class SyncPreferences {
  final bool syncAiKeys;
  final bool syncPenSlots;
  final bool syncAiHistory;
  final bool downloadLargeBlobsMobile;

  const SyncPreferences({
    this.syncAiKeys = false, // Opt-in explícito por segurança (SEC-06)
    this.syncPenSlots = true,
    this.syncAiHistory = true,
    this.downloadLargeBlobsMobile = false,
  });

  factory SyncPreferences.fromJson(Map<String, dynamic> json) {
    return SyncPreferences(
      syncAiKeys: json['sync_ai_keys'] as bool? ?? false,
      syncPenSlots: json['sync_pen_slots'] as bool? ?? true,
      syncAiHistory: json['sync_ai_history'] as bool? ?? true,
      downloadLargeBlobsMobile: json['download_large_blobs_mobile'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'sync_ai_keys': syncAiKeys,
        'sync_pen_slots': syncPenSlots,
        'sync_ai_history': syncAiHistory,
        'download_large_blobs_mobile': downloadLargeBlobsMobile,
      };

  SyncPreferences copyWith({
    bool? syncAiKeys,
    bool? syncPenSlots,
    bool? syncAiHistory,
    bool? downloadLargeBlobsMobile,
  }) {
    return SyncPreferences(
      syncAiKeys: syncAiKeys ?? this.syncAiKeys,
      syncPenSlots: syncPenSlots ?? this.syncPenSlots,
      syncAiHistory: syncAiHistory ?? this.syncAiHistory,
      downloadLargeBlobsMobile: downloadLargeBlobsMobile ?? this.downloadLargeBlobsMobile,
    );
  }
}

/// Controlador central da sincronização multi-dispositivo da Família no conNotes
class FamilySyncController extends ChangeNotifier {
  static final FamilySyncController instance = FamilySyncController._internal();
  FamilySyncController._internal();
  final Set<String> _deletedStrokeIds = {};
  final Map<String, int> _deletedNotes = {}; // noteId -> deletedAtMs tombstone
  final Map<String, int> _noteFolderVersions = {}; // noteId -> lastMovedAtMs
  final SyncOutboxService outbox = SyncOutboxService();
  SyncProgressState _syncProgress = const SyncProgressState();
  SyncProgressState get syncProgress => _syncProgress;

  void _persistFolderVersions() {
    final wp = _workspacePath;
    if (wp == null) return;
    final file = File(p.join(wp, '.sync', 'folder_versions.json'));
    file.writeAsString(jsonEncode(_noteFolderVersions)).catchError((_) => file);
  }

  void _persistDeletedStrokeIds() {
    final wp = _workspacePath;
    if (wp == null) return;
    final file = File(p.join(wp, '.sync', 'deleted_strokes.json'));
    file.writeAsString(jsonEncode(_deletedStrokeIds.toList())).catchError((_) => file);
  }

  void _persistDeletedNotes() {
    final wp = _workspacePath;
    if (wp == null) return;
    final file = File(p.join(wp, '.sync', 'deleted_notes.json'));
    file.writeAsString(jsonEncode(_deletedNotes)).catchError((_) => file);
  }

  void _updateProgress(SyncProgressState next) {
    _syncProgress = next.copyWith(pendingOutboxCount: outbox.pendingCount);
    notifyListeners();
  }

  Future<bool> _broadcastReliable(SyncOperationModel op) async {
    final ok = await transport.broadcastOperation(op);
    if (ok) {
      await outbox.markDelivered(op.hlc.toCanonicalString());
    } else if (op.type != 'noteUpserted') {
      // Snapshots completos `noteUpserted` não vão para a outbox em RAM/disco (evita OOM);
      // eles são reconciliados automaticamente via `syncSummary`.
      await outbox.enqueue(op);
      _updateProgress(_syncProgress.copyWith(
        lastError: 'Sem conexão ativa. Operação salva na fila offline.',
      ));
    }
    return ok;
  }

  // Fila sequencial para envio de snapshots `noteUpserted` (evita enxame paralelo e OOM)
  final List<String> _noteSyncQueue = [];
  final Set<String> _queuedNoteIds = {};
  bool _isDrainingNoteSyncQueue = false;

  // Fila sequencial para recebimento de snapshots `noteUpserted` (protege RAM/UI no mobile)
  final List<SyncOperationModel> _incomingNoteQueue = [];
  bool _isDrainingIncomingNotes = false;

  void _enqueueIncomingNote(SyncOperationModel op) {
    _incomingNoteQueue.add(op);
    if (!_isDrainingIncomingNotes) {
      unawaited(_drainIncomingNotes());
    }
  }

  Future<void> _drainIncomingNotes() async {
    if (_isDrainingIncomingNotes) return;
    _isDrainingIncomingNotes = true;
    try {
      while (_incomingNoteQueue.isNotEmpty) {
        final op = _incomingNoteQueue.removeAt(0);
        try {
          await _applyRemoteNoteUpserted(op);
        } catch (e) {
          debugPrint('[FamilySyncController] Erro na fila de entrada de notas (${op.noteId}): $e');
        }
        // Dá tempo ao GC e à UI thread (especialmente no Android) entre notas
        final delayMs = (Platform.isAndroid || Platform.isIOS) ? 40 : 15;
        await Future<void>.delayed(Duration(milliseconds: delayMs));
      }
    } finally {
      _isDrainingIncomingNotes = false;
      notifyListeners();
    }
  }

  void _enqueueNoteSync(String noteId) {
    if (!_isSyncEnabled || !_queuedNoteIds.add(noteId)) return;
    _noteSyncQueue.add(noteId);
    if (!_isDrainingNoteSyncQueue) {
      unawaited(_drainNoteSyncQueue());
    }
  }

  Future<void> _drainNoteSyncQueue() async {
    if (_isDrainingNoteSyncQueue) return;
    _isDrainingNoteSyncQueue = true;
    try {
      while (_noteSyncQueue.isNotEmpty && _isSyncEnabled) {
        final noteId = _noteSyncQueue.removeAt(0);
        _queuedNoteIds.remove(noteId);
        final note = _findNoteById(noteId);
        if (note == null) continue;
        try {
          await broadcastNoteUpserted(note);
        } catch (e) {
          debugPrint('[FamilySyncController] Erro ao enviar nota $noteId na fila: $e');
        }
        // Cede tempo ao event loop da UI entre notas para evitar congelamento e pico de RAM
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    } finally {
      _isDrainingNoteSyncQueue = false;
    }
  }

  final ConnotesNativeBridge bridge = ConnotesNativeBridge.instance;
  late final SyncTransportCoordinator transport = SyncTransportCoordinator(nativeBridge: bridge);

  String? _workspacePath;
  Map<String, dynamic>? _identityData;
  Map<String, dynamic>? _passportData;

  SessionHandoffState? _lastHandoffState;
  SessionHandoffState? get lastHandoffState => _lastHandoffState;

  bool _isSyncEnabled = false;
  bool get isSyncEnabled => _isSyncEnabled;
  bool get isFamilyActive => _passportData != null && _isSyncEnabled;

  String? get deviceId => _identityData?['device_id'] as String?;
  String? get deviceName => _identityData?['device_name'] as String?;
  Map<String, dynamic>? get passportData => _passportData;
  String? get familyId => _passportData?['family_id'] as String?;
  int get familyEpoch => (_passportData?['family_epoch'] as num?)?.toInt() ?? 1;
  String? get familySecretKeyHex => _passportData?['family_secret_key_hex'] as String?;

  /// Exporta o token compacto da família (ex: para pareamento direto ou cópia/cola)
  String? exportFamilyToken() {
    if (_passportData == null) return null;
    final payload = jsonEncode(_passportData);
    return 'CNF1:${base64UrlEncode(utf8.encode(payload))}';
  }

  /// Importa um token da família e junta o dispositivo instantaneamente à família
  Future<bool> importFamilyToken(String token, {String? deviceName}) async {
    try {
      String raw = token.trim();
      if (raw.startsWith('CNF1:')) {
        raw = raw.substring(5);
      }
      final jsonStr = utf8.decode(base64Url.decode(raw));
      final passport = jsonDecode(jsonStr) as Map<String, dynamic>;
      final name = deviceName ??
          (Platform.isAndroid
              ? 'Smartphone'
              : (Platform.isWindows ? 'Desktop' : 'Dispositivo'));
      return await joinFamilyWithPassport(
        deviceName: name,
        passportJson: passport,
      );
    } catch (e) {
      debugPrint('[importFamilyToken] Erro ao importar token da família: $e');
      return false;
    }
  }

  List<SyncDeviceModel> _familyMembers = [];
  List<SyncDeviceModel> get familyMembers => _familyMembers;

  Set<String> _currentlyOnlinePeerIds = {};
  Set<String> get onlineLanPeerIds => Set.unmodifiable(_currentlyOnlinePeerIds);
  DateTime? _lastSyncAllNotesTime;
  DateTime? _lastSyncedAt;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? _localTailscaleIp;
  String? get localTailscaleIp => _localTailscaleIp;
  final Map<String, DateTime> _lastPeerSyncTrigger = {};

  static bool isTailscaleIpv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final o0 = int.tryParse(parts[0]);
    final o1 = int.tryParse(parts[1]);
    final o2 = int.tryParse(parts[2]);
    final o3 = int.tryParse(parts[3]);
    if (o0 == null || o1 == null || o2 == null || o3 == null) return false;
    if (o2 < 0 || o2 > 255 || o3 < 0 || o3 > 255) return false;
    return o0 == 100 && o1 >= 64 && o1 <= 127;
  }

  Future<void> _refreshTailscaleIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      String? found;
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (isTailscaleIpv4(addr.address)) {
            found = addr.address;
            break;
          }
        }
        if (found != null) break;
      }
      _localTailscaleIp = found;
    } catch (_) {}
  }

  SyncPreferences _preferences = const SyncPreferences();
  SyncPreferences get preferences => _preferences;

  SyncHlcClock? _hlcClock;

  void _syncTransportCryptoMode() {
    final bool needsInterop = !bridge.isSyncSymbolsAvailable ||
        (_passportData?['members'] as List<dynamic>? ?? []).any((m) =>
            m is Map && m['crypto_mode'] == 'cn1');
    transport.preferInteroperableEnvelope = needsInterop;
  }

  String get activeCryptoModeLabel =>
      transport.preferInteroperableEnvelope ? 'CN1 Interop (HMAC-SHA256)' : 'ChaCha20-Poly1305 + LZ4';

  /// Atualiza e persiste as preferências de sincronização
  Future<void> updatePreferences(SyncPreferences updated) async {
    _preferences = updated;
    await _savePreferences();
    notifyListeners();
  }

  Future<void> _savePreferences() async {
    final wsPath = _workspacePath ?? WorkspaceStorageService.instance.workspacePath;
    final syncDir = Directory(p.join(wsPath, '.sync'));
    if (!syncDir.existsSync()) {
      await syncDir.create(recursive: true);
    }
    final prefsFile = File(p.join(syncDir.path, 'sync_prefs.json'));
    await prefsFile.writeAsString(jsonEncode(_preferences.toJson()), flush: true);
  }

  /// Dispara sincronização manual imediata e atualiza telemetria
  Future<void> triggerManualSync() async {
    if (!_isSyncEnabled) return;
    _updateProgress(_syncProgress.copyWith(clearError: true));
    await transport.nostrTransport.refreshSubscriptions();
    await outbox.flush((op) => transport.broadcastOperation(op));
    broadcastPresence();
    requestSyncCatchUp();
    await syncAllNotesWithFamily();
    _lastSyncedAt = DateTime.now();
    _updateProgress(_syncProgress.copyWith(isSyncing: false, clearError: true));
  }

  /// Renomeia o dispositivo local e propaga a alteração na família
  Future<void> renameCurrentDevice(String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty || _identityData == null) return;
    _identityData = {
      ..._identityData!,
      'device_name': clean,
    };
    if (_passportData != null && deviceId != null) {
      final members = List<Map<String, dynamic>>.from(
        (_passportData!['members'] as List<dynamic>? ?? [])
            .map((m) => Map<String, dynamic>.from(m as Map)),
      );
      final idx = members.indexWhere((m) => m['device_id'] == deviceId);
      if (idx >= 0) {
        members[idx] = {...members[idx], 'device_name': clean};
      }
      _passportData = {
        ..._passportData!,
        'members': members,
      };
    }
    await _saveSyncState();
    _parseFamilyMembers();
    if (_isSyncEnabled) {
      broadcastPresence();
    }
    notifyListeners();
  }

  // Batching de traços para reduzir tráfego em relays Nostr
  final Map<String, List<Map<String, dynamic>>> _pendingStrokeBatchByNote = {};
  final Map<String, String> _pendingBatchNoteTitles = {};
  final Map<String, Timer> _pendingStrokeBatchTimers = {};
  static const int _maxStrokeBatchSize = 20;
  static const Duration _strokeBatchWindow = Duration(milliseconds: 800);

  // Coalescência de atualizações de cards (evita rajadas durante resize/drag/edição)
  final Map<String, Timer> _pendingCardUpdateTimers = {};
  static const Duration _cardUpdateDebounceWindow = Duration(milliseconds: 300);

  void _scheduleCardUpdateBroadcast(CanvasCardModel card, NoteDocument note) {
    _pendingCardUpdateTimers[card.id]?.cancel();
    _pendingCardUpdateTimers[card.id] = Timer(_cardUpdateDebounceWindow, () {
      _pendingCardUpdateTimers.remove(card.id);
      if (_isSyncEnabled) {
        unawaited(_ingestAndBroadcastCardWithBlob(card, note));
      }
    });
  }

  void _enqueueStrokeForBatch(NoteDocument note, InkStroke stroke) {
    final list = _pendingStrokeBatchByNote.putIfAbsent(note.id, () => []);
    list.add(stroke.toSyncJson());
    _pendingBatchNoteTitles[note.id] = note.title;

    if (list.length >= _maxStrokeBatchSize) {
      _flushStrokeBatch(note.id);
      return;
    }

    _pendingStrokeBatchTimers[note.id]?.cancel();
    _pendingStrokeBatchTimers[note.id] = Timer(_strokeBatchWindow, () {
      _flushStrokeBatch(note.id);
    });
  }

  void _flushStrokeBatch(String noteId) {
    _pendingStrokeBatchTimers.remove(noteId)?.cancel();
    final strokes = _pendingStrokeBatchByNote.remove(noteId);
    final noteTitle = _pendingBatchNoteTitles.remove(noteId) ?? '';
    if (strokes == null || strokes.isEmpty || !_isSyncEnabled) return;

    final hlc = _generateLocalHlc();
    if (strokes.length == 1) {
      transport.broadcastOperation(SyncOperationModel(
        type: 'strokeAdded',
        noteId: noteId,
        payload: {
          'note_title': noteTitle,
          'stroke': strokes.first,
        },
        hlc: hlc,
      ));
    } else {
      transport.broadcastOperation(SyncOperationModel(
        type: 'strokesBatchAdded',
        noteId: noteId,
        payload: {
          'note_title': noteTitle,
          'strokes': strokes,
        },
        hlc: hlc,
      ));
    }
  }

  /// Inicializa o controlador com o workspace do conNotes
  Future<void> init(String workspacePath) async {
    _workspacePath = workspacePath;
    await BlobCasService.instance.init(workspacePath);

    // Carrega identidade e passaporte salvos em disco se existirem
    final syncDir = Directory(p.join(workspacePath, '.sync'));
    if (!syncDir.existsSync()) {
      await syncDir.create(recursive: true);
    }

    final identityFile = File(p.join(syncDir.path, 'device_identity.json'));
    if (identityFile.existsSync()) {
      try {
        _identityData = jsonDecode(await identityFile.readAsString()) as Map<String, dynamic>?;
      } catch (_) {}
    }

    final passportFile = File(p.join(syncDir.path, 'family_passport.json'));
    if (passportFile.existsSync()) {
      try {
        _passportData = jsonDecode(await passportFile.readAsString()) as Map<String, dynamic>?;
        _parseFamilyMembers();
      } catch (_) {}
    }

    final deletedStrokesFile = File(p.join(syncDir.path, 'deleted_strokes.json'));
    if (deletedStrokesFile.existsSync()) {
      try {
        final decoded = jsonDecode(await deletedStrokesFile.readAsString());
        if (decoded is List) {
          _deletedStrokeIds.addAll(decoded.map((e) => e.toString()));
        }
      } catch (_) {}
    }

    final deletedNotesFile = File(p.join(syncDir.path, 'deleted_notes.json'));
    if (deletedNotesFile.existsSync()) {
      try {
        final decoded = jsonDecode(await deletedNotesFile.readAsString());
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) _deletedNotes[k.toString()] = v.toInt();
          });
        }
      } catch (_) {}
    }

    final folderVersionsFile = File(p.join(syncDir.path, 'folder_versions.json'));
    if (folderVersionsFile.existsSync()) {
      try {
        final decoded = jsonDecode(await folderVersionsFile.readAsString());
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) _noteFolderVersions[k.toString()] = v.toInt();
          });
        }
      } catch (_) {}
    }

    await outbox.init(workspacePath);

    final prefsFile = File(p.join(syncDir.path, 'sync_prefs.json'));
    if (prefsFile.existsSync()) {
      try {
        final decoded = jsonDecode(await prefsFile.readAsString());
        if (decoded is Map<String, dynamic>) {
          _preferences = SyncPreferences.fromJson(decoded);
        }
      } catch (_) {}
    }

    if (deviceId != null) {
      _hlcClock = SyncHlcClock(nodeId: deriveStableNodeId(deviceId!));
    }
    _syncTransportCryptoMode();

    // Escuta operações recebidas da rede antes de iniciar os sockets
    transport.addOperationListener(_handleIncomingOperation);
    transport.addPeersListener((peers) {
      _updatePeerStatuses(peers);
    });

    // Se temos passaporte e chave, inicia a rede automaticamente
    if (_passportData != null && _identityData != null) {
      _isSyncEnabled = true;
      try {
        await _startTransport();
      } catch (e) {
        debugPrint('[FamilySyncController] Aviso ao iniciar transporte no init: $e');
      }
      broadcastPresence();
      broadcastAiKeys();
      requestSyncCatchUp();
      unawaited(Future<void>.delayed(const Duration(milliseconds: 2000), () {
        if (_isSyncEnabled) {
          broadcastPresence();
          requestSyncCatchUp();
        }
      }));
    }

    notifyListeners();
  }

  /// Cria uma nova família de dispositivos tendo este nó como fundador (mesma identidade!)
  Future<bool> createNewFamily({required String deviceName}) async {
    debugPrint('[FamilySyncController] createNewFamily iniciado para: $deviceName');
    final passport = bridge.syncCreateFamily(deviceName);
    if (passport == null) {
      debugPrint('[FamilySyncController] Erro: bridge.syncCreateFamily retornou null.');
      return false;
    }

    // Reutiliza a mesma DeviceIdentity criada junto com o FamilyPassport (corrige SEC-07)
    Map<String, dynamic>? identity;
    if (passport['identity'] is Map) {
      identity = Map<String, dynamic>.from(passport['identity'] as Map);
    } else {
      identity = bridge.syncInitDevice(deviceName);
    }
    if (identity == null) {
      debugPrint('[FamilySyncController] Erro: identidade do dispositivo nula.');
      return false;
    }
    _identityData = identity;
    _hlcClock = SyncHlcClock(nodeId: deriveStableNodeId(identity['device_id'] as String));

    final cleanPassport = Map<String, dynamic>.from(passport)..remove('identity');
    final members = List<Map<String, dynamic>>.from(
      (cleanPassport['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    final cryptoMode = bridge.isSyncSymbolsAvailable ? 'chacha20' : 'cn1';
    if (members.isNotEmpty) {
      members[0] = {
        ...members[0],
        'device_id': identity['device_id'],
        'device_name': deviceName,
        'ed25519_public_hex': identity['ed25519_public_hex'] ?? members[0]['ed25519_public_hex'] ?? '',
        if (identity['x25519_public_hex'] != null) 'x25519_public_hex': identity['x25519_public_hex'],
        'crypto_mode': cryptoMode,
      };
    }
    _passportData = {
      ...cleanPassport,
      'members': members,
    };

    await _saveSyncState();
    _parseFamilyMembers();
    _syncTransportCryptoMode();

    _isSyncEnabled = true;
    try {
      await _startTransport();
    } catch (e) {
      debugPrint('[FamilySyncController] Aviso ao iniciar transporte em createNewFamily: $e');
    }
    _lastSyncedAt = DateTime.now();
    notifyListeners();
    debugPrint('[FamilySyncController] Família criada com sucesso! FamilyId: $familyId');
    return true;
  }

  /// Ingressa em uma família existente recebendo o passaporte decifrado pelo PIN de 6 dígitos
  Future<bool> joinFamilyWithPassport({
    required String deviceName,
    required Map<String, dynamic> passportJson,
  }) async {
    final identity = bridge.syncInitDevice(deviceName);
    if (identity == null) return false;
    _identityData = identity;
    _hlcClock = SyncHlcClock(nodeId: deriveStableNodeId(identity['device_id'] as String));

    final formFactor = Platform.isAndroid
        ? 'smartphone'
        : (Platform.isWindows ? 'desktop' : 'laptop');

    final newMemberMap = {
      'device_id': identity['device_id'],
      'device_name': deviceName,
      'form_factor': formFactor,
      'transport_type': 'lan',
      'added_at_epoch': (passportJson['family_epoch'] as num?)?.toInt() ?? 1,
      'ed25519_public_hex': identity['ed25519_public_hex'] ?? '',
      if (identity['x25519_public_hex'] != null) 'x25519_public_hex': identity['x25519_public_hex'],
      'crypto_mode': bridge.isSyncSymbolsAvailable ? 'chacha20' : 'cn1',
    };

    final members = List<Map<String, dynamic>>.from(
      (passportJson['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    final existingIdx = members.indexWhere((m) => m['device_id'] == identity['device_id']);
    if (existingIdx >= 0) {
      members[existingIdx] = newMemberMap;
    } else {
      members.add(newMemberMap);
    }

    _passportData = {
      ...passportJson,
      'members': members,
    };

    await _saveSyncState();
    _parseFamilyMembers();
    _syncTransportCryptoMode();

    _isSyncEnabled = true;
    try {
      await _startTransport();
    } catch (e) {
      debugPrint('[FamilySyncController] Aviso ao iniciar transporte em joinFamilyWithPassport: $e');
    }

    // Anuncia a entrada deste novo dispositivo para todos os outros membros da família
    final hlc = _generateLocalHlc();
    transport.broadcastOperation(SyncOperationModel(
      type: 'memberJoined',
      noteId: '__family__',
      payload: newMemberMap,
      hlc: hlc,
    ));

    broadcastPresence();
    broadcastAiKeys();
    unawaited(Future<void>.delayed(const Duration(milliseconds: 300), () {
      syncAllNotesWithFamily();
    }));

    notifyListeners();
    return true;
  }

  /// Retorna o mapa de metadados do dispositivo atual
  Map<String, dynamic>? get currentDeviceMemberMap {
    if (_identityData == null) return null;
    final formFactor = Platform.isAndroid
        ? 'smartphone'
        : (Platform.isWindows ? 'desktop' : 'laptop');
    return {
      'device_id': _identityData!['device_id'],
      'device_name': deviceName ?? 'Dispositivo',
      'form_factor': formFactor,
      'transport_type': 'lan',
      'added_at_epoch': familyEpoch,
      'ed25519_public_hex': _identityData!['ed25519_public_hex'] ?? '',
      if (_identityData!['x25519_public_hex'] != null)
        'x25519_public_hex': _identityData!['x25519_public_hex'],
      'crypto_mode': bridge.isSyncSymbolsAvailable ? 'chacha20' : 'cn1',
      'tcp_port': transport.lanTransport.tcpPort,
      if (_localTailscaleIp != null && _localTailscaleIp!.isNotEmpty)
        'tailscale_ip': _localTailscaleIp,
    };
  }

  /// Registra um dispositivo que concluiu o pareamento e adiciona aos membros persistidos
  Future<void> addJoinedMember(Map<String, dynamic> memberMap, [String? peerAddress]) async {
    if (_passportData == null) return;
    final members = List<Map<String, dynamic>>.from(
      (_passportData!['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    final id = memberMap['device_id'] as String?;
    if (id == null) return;

    if (peerAddress != null) {
      memberMap['ip'] = peerAddress;
    }

    final idx = members.indexWhere((m) => m['device_id'] == id);
    if (idx >= 0) {
      members[idx] = memberMap;
    } else {
      members.add(memberMap);
    }

    _passportData = {
      ..._passportData!,
      'members': members,
    };

    await _saveSyncState();
    _parseFamilyMembers();
    _syncTransportCryptoMode();

    if (peerAddress != null) {
      final tcpPort = (memberMap['tcp_port'] as num?)?.toInt() ?? LanTransportService.defaultPort;
      transport.lanTransport.registerDirectPeer(
        id: id,
        name: memberMap['device_name'] as String? ?? 'Dispositivo Pareado',
        formFactor: memberMap['form_factor'] as String? ?? 'smartphone',
        ip: peerAddress,
        tcpPort: tcpPort,
      );
    }

    notifyListeners();

    // Sincroniza todas as notas e chaves de IA com o novo membro da família
    broadcastPresence();
    broadcastAiKeys();
    syncAllNotesWithFamily();
  }

  bool _isSyncingAllNotes = false;

  /// Transmite presença autenticada na família (via LAN e Nostr)
  void broadcastPresence() {
    if (!_isSyncEnabled || currentDeviceMemberMap == null) return;
    transport.broadcastOperation(SyncOperationModel(
      type: 'presence',
      noteId: '__family__',
      payload: currentDeviceMemberMap!,
      hlc: _generateLocalHlc(),
    ));
  }

  /// Transmite chaves de API de IA configuradas somente se o usuário ativou o opt-in `syncAiKeys`
  void broadcastAiKeys() {
    if (!_isSyncEnabled || !_preferences.syncAiKeys) return;
    final s = SettingsService.instance.currentSettings;
    final hasAnyKey = s.geminiApiKey.isNotEmpty ||
        s.openAiApiKey.isNotEmpty ||
        s.claudeApiKey.isNotEmpty ||
        s.ollamaEndpointUrl.isNotEmpty;
    if (!hasAnyKey) return;

    transport.broadcastOperation(SyncOperationModel(
      type: 'aiKeysShared',
      noteId: '__family__',
      payload: {
        'gemini_api_key': s.geminiApiKey,
        'openai_api_key': s.openAiApiKey,
        'claude_api_key': s.claudeApiKey,
        'ollama_endpoint_url': s.ollamaEndpointUrl,
        'active_ai_model_id': s.activeAiModelId,
        'enable_gemini': s.enableGemini,
        'enable_openai': s.enableOpenAi,
        'enable_claude': s.enableClaude,
        'enable_ollama': s.enableOllama,
      },
      hlc: _generateLocalHlc(),
    ));
  }

  /// Transmite a criação ou atualização de metadados de um caderno (cor, ícone, fixado, caminho relativo)
  void broadcastNotebookUpserted(NotebookFolder folder) {
    if (!_isSyncEnabled) return;
    final relativeFolder = WorkspaceStorageService.instance
        .getRelativeNotebookFolder('${folder.folderPath}/.placeholder');
    if (relativeFolder == null || relativeFolder.isEmpty) return;

    transport.broadcastOperation(SyncOperationModel(
      type: 'notebookUpserted',
      noteId: '__notebook__',
      payload: {
        'relative_folder': relativeFolder,
        'name': folder.name,
        'color': folder.color.toARGB32(),
        'icon': folder.iconKey,
        'is_pinned': folder.isPinned,
      },
      hlc: _generateLocalHlc(),
    ));
  }

  /// Transmite a exclusão de um caderno para os demais dispositivos da família
  void broadcastNotebookDeleted(String relativeFolder) {
    if (!_isSyncEnabled || relativeFolder.trim().isEmpty) return;
    transport.broadcastOperation(SyncOperationModel(
      type: 'notebookRemoved',
      noteId: '__notebook__',
      payload: {
        'relative_folder': relativeFolder.trim(),
      },
      hlc: _generateLocalHlc(),
    ));
  }

  /// Transmite toda a árvore de cadernos locais (incluindo subcadernos)
  Future<void> broadcastAllNotebooks() async {
    if (!_isSyncEnabled) return;
    void walk(List<NotebookFolder> folders) {
      for (final f in folders) {
        broadcastNotebookUpserted(f);
        if (f.subFolders.isNotEmpty) {
          walk(f.subFolders);
        }
      }
    }

    walk(WorkspaceStorageService.instance.notebooks);
  }

  /// Transmite a exclusão de uma nota (tombstone persistente) para impedir ressurreição em syncSummary
  void broadcastNoteDeleted(String noteId) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _deletedNotes[noteId] = nowMs;
    _persistDeletedNotes();
    if (!_isSyncEnabled) return;
    unawaited(_broadcastReliable(SyncOperationModel(
      type: 'noteDeleted',
      noteId: noteId,
      payload: {
        'note_id': noteId,
        'deleted_at_ms': nowMs,
      },
      hlc: _generateLocalHlc(),
    )));
  }

  /// Transmite a movimentação de uma nota entre cadernos (ou para a raiz se [targetRelativeFolder] for null)
  void broadcastNoteMoved(NoteDocument note, String? targetRelativeFolder) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _noteFolderVersions[note.id] = nowMs;
    _persistFolderVersions();
    if (!_isSyncEnabled) return;
    unawaited(_broadcastReliable(SyncOperationModel(
      type: 'noteMoved',
      noteId: note.id,
      payload: {
        'note_id': note.id,
        'title': note.title,
        'folder_updated_at_ms': nowMs,
        if (targetRelativeFolder != null && targetRelativeFolder.isNotEmpty)
          'relative_folder': targetRelativeFolder,
      },
      hlc: _generateLocalHlc(),
    )));
  }

  /// Callback opcional para mesclar threads globais de chat da IA recebidas remotamente
  void Function(Map<String, dynamic> threadJson)? onRemoteHomeAiThreadUpdated;

  /// Transmite uma thread global de chat da IA (Home) se `syncAiHistory` estiver habilitado
  void broadcastHomeAiThreadUpdated(Map<String, dynamic> threadJson) {
    if (!_isSyncEnabled || !_preferences.syncAiHistory) return;
    final threadId = threadJson['id']?.toString() ?? 'home_global_default';
    transport.broadcastOperation(SyncOperationModel(
      type: 'homeAiThreadUpdated',
      noteId: '__home_ai__',
      payload: {
        'thread_id': threadId,
        'thread': threadJson,
      },
      hlc: _generateLocalHlc(),
    ));
  }

  /// Transmite os slots de caneta se `syncPenSlots` estiver habilitado
  void broadcastPenSlotsIfAllowed(List<Map<String, dynamic>> slots) {
    if (!_isSyncEnabled || !_preferences.syncPenSlots) return;
    transport.broadcastOperation(SyncOperationModel(
      type: 'penSlotsUpdated',
      noteId: '__prefs__',
      payload: {'slots': slots},
      hlc: _generateLocalHlc(),
    ));
  }

  /// Transmite o histórico de IA de uma nota se `syncAiHistory` estiver habilitado
  void broadcastAiHistoryIfAllowed(NoteDocument note) {
    if (!_isSyncEnabled || !_preferences.syncAiHistory) return;
    transport.broadcastOperation(SyncOperationModel(
      type: 'aiHistoryUpdated',
      noteId: note.id,
      payload: {
        'note_id': note.id,
        'messages': note.aiChatHistory.map((m) => m.toJson()).toList(),
      },
      hlc: _generateLocalHlc(),
    ));
  }

  /// Callback opcional para aplicar slots de caneta recebidos remotamente
  void Function(List<Map<String, dynamic>> slots)? onRemotePenSlotsUpdated;

  /// Callback opcional para atualizar a UI aberta quando metadados (pauta/gridSpacing/título) chegam remotamente
  void Function(NoteDocument note)? onRemoteNoteMetaUpdated;

  final Map<String, Timer> _pendingMetaUpdateTimers = {};

  /// Transmite metadados leves da nota (pauta, gridSpacing, título, favorita, tags, tema, resumo IA)
  /// sem precisar reenviar todos os traços.
  void broadcastNoteMetaUpdated(NoteDocument note) {
    if (!_isSyncEnabled) return;
    _pendingMetaUpdateTimers[note.id]?.cancel();
    _pendingMetaUpdateTimers[note.id] = Timer(const Duration(milliseconds: 150), () {
      _pendingMetaUpdateTimers.remove(note.id);
      if (!_isSyncEnabled) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final effectiveMs = note.updatedAt.millisecondsSinceEpoch > nowMs
          ? note.updatedAt.millisecondsSinceEpoch
          : nowMs;
      note.updatedAt = DateTime.fromMillisecondsSinceEpoch(effectiveMs);
      unawaited(_broadcastReliable(SyncOperationModel(
        type: 'noteMetaUpdated',
        noteId: note.id,
        payload: {
          'note_id': note.id,
          'title': note.title,
          'background_type': note.backgroundType.name,
          'grid_spacing': note.gridSpacing,
          'is_favorite': note.isFavorite,
          'tags': note.tags,
          'theme_id': note.themeId,
          'ai_summary': note.aiSummary,
          'summary_updated_at': note.summaryUpdatedAt?.toIso8601String(),
          if (note.splitMediaState != null)
            'split_media_state': note.splitMediaState!.toJson(),
          'updated_at_ms': effectiveMs,
        },
        hlc: _generateLocalHlc(),
      )));
    });
  }

  /// Transmite a restauração de uma nota da Lixeira (limpando tombstone nos demais dispositivos)
  void broadcastNoteRestored(NoteDocument note, String? relativeFolder) {
    _deletedNotes.remove(note.id);
    _persistDeletedNotes();
    if (!_isSyncEnabled) return;
    unawaited(_broadcastReliable(SyncOperationModel(
      type: 'noteRestored',
      noteId: note.id,
      payload: {
        'note_id': note.id,
        'title': note.title,
        if (relativeFolder != null && relativeFolder.isNotEmpty)
          'relative_folder': relativeFolder,
        'restored_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      hlc: _generateLocalHlc(),
    )));
  }

  /// Transmite o aninhamento de uma subnota sob uma nota pai
  void broadcastSubnoteNested(String childNoteId, String parentNoteId) {
    if (!_isSyncEnabled) return;
    unawaited(_broadcastReliable(SyncOperationModel(
      type: 'subnoteNested',
      noteId: childNoteId,
      payload: {
        'child_note_id': childNoteId,
        'parent_note_id': parentNoteId,
      },
      hlc: _generateLocalHlc(),
    )));
  }

  /// Transmite a promoção de uma subnota para nota autônoma
  void broadcastSubnotePromoted(String subnoteId, String? relativeFolder) {
    if (!_isSyncEnabled) return;
    unawaited(_broadcastReliable(SyncOperationModel(
      type: 'subnotePromoted',
      noteId: subnoteId,
      payload: {
        'subnote_id': subnoteId,
        if (relativeFolder != null && relativeFolder.isNotEmpty)
          'relative_folder': relativeFolder,
      },
      hlc: _generateLocalHlc(),
    )));
  }

  /// Transmite todas as notas locais completas (e cadernos) para os membros da família
  Future<void> syncAllNotesWithFamily() async {
    if (!_isSyncEnabled || _isSyncingAllNotes) return;
    _isSyncingAllNotes = true;
    try {
      final allNotebooks = <NotebookFolder>[];
      void collectNb(List<NotebookFolder> folders) {
        for (final f in folders) {
          allNotebooks.add(f);
          if (f.subFolders.isNotEmpty) collectNb(f.subFolders);
        }
      }

      collectNb(WorkspaceStorageService.instance.notebooks);
      final allNotes = List<NoteDocument>.from(WorkspaceStorageService.instance.allNotes);

      _updateProgress(SyncProgressState(
        isSyncing: true,
        sentNotes: 0,
        totalNotes: allNotes.length,
        sentNotebooks: 0,
        totalNotebooks: allNotebooks.length,
        pendingOutboxCount: outbox.pendingCount,
      ));

      int sentNb = 0;
      for (final nb in allNotebooks) {
        broadcastNotebookUpserted(nb);
        sentNb++;
        _updateProgress(_syncProgress.copyWith(sentNotebooks: sentNb));
      }

      int sentN = 0;
      final noteDelayMs = (Platform.isAndroid || Platform.isIOS) ? 120 : 60;
      for (final note in allNotes) {
        await broadcastNoteUpserted(note);
        sentN++;
        _updateProgress(_syncProgress.copyWith(sentNotes: sentN));
        await Future<void>.delayed(Duration(milliseconds: noteDelayMs));
      }

      _lastSyncedAt = DateTime.now();
      _updateProgress(_syncProgress.copyWith(
        isSyncing: false,
        sentNotes: sentN,
        sentNotebooks: sentNb,
        clearError: true,
      ));
    } finally {
      _isSyncingAllNotes = false;
    }
  }

  /// Retorna o mapa de {noteId: updatedAtMs} de todas as notas locais ativas
  Map<String, int> getNotesSummary() {
    final map = <String, int>{};
    for (final note in WorkspaceStorageService.instance.allNotes) {
      map[note.id] = note.updatedAt.millisecondsSinceEpoch;
    }
    return map;
  }

  /// Retorna hashes estruturais leves por nota para anti-entropy independente do relógio local
  Map<String, String> getNotesContentHashes() {
    final map = <String, String>{};
    for (final note in WorkspaceStorageService.instance.allNotes) {
      if (note.isContentLoaded) {
        map[note.id] = note.computeSyncContentHash();
      }
    }
    return map;
  }

  /// Retorna o mapa de {noteId: relativeFolder} das notas que pertencem a cadernos
  Map<String, String> getNotesFolders() {
    final map = <String, String>{};
    for (final note in WorkspaceStorageService.instance.allNotes) {
      final rel = WorkspaceStorageService.instance.getRelativeNotebookFolder(note.filePath);
      if (rel != null && rel.isNotEmpty) {
        map[note.id] = rel;
      }
    }
    return map;
  }

  /// Dispara uma solicitação broadcast na família com o sumário leve de notas locais
  void requestSyncCatchUp() {
    if (!_isSyncEnabled || deviceId == null) return;
    transport.broadcastOperation(SyncOperationModel(
      type: 'syncSummary',
      noteId: '__family__',
      payload: {
        'requesting_device_id': deviceId!,
        'requesting_device_name': deviceName ?? 'Dispositivo',
        'notes': getNotesSummary(),
        'note_hashes': getNotesContentHashes(),
        'note_folders': getNotesFolders(),
        'note_folder_versions': _noteFolderVersions,
        'deleted_notes': _deletedNotes,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      },
      hlc: _generateLocalHlc(),
    ));
  }

  /// Agenda sincronização completa com debounce para evitar enxame repetido de pacotes
  Future<void> scheduleDebouncedSyncAllNotes({Duration delay = const Duration(milliseconds: 300)}) async {
    if (!_isSyncEnabled) return;
    final now = DateTime.now();
    if (_lastSyncAllNotesTime != null && now.difference(_lastSyncAllNotesTime!) < const Duration(seconds: 2)) {
      return;
    }
    _lastSyncAllNotesTime = now;
    await Future.delayed(delay);
    if (_isSyncEnabled) {
      await syncAllNotesWithFamily();
    }
  }

  Timer? _heartbeatTimer;

  void _startHeartbeatTimer() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 40), (_) {
      if (!_isSyncEnabled || _passportData == null) return;
      broadcastPresence();
      _registerKnownPersistedPeers();
    });
  }

  /// Chamado ao minimizar / pausar o app (economia de recursos exclusivamente em mobile)
  Future<void> onAppPaused() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (!_isSyncEnabled) return;
    await transport.onAppPaused();
  }

  /// Chamado ao retomar o app em primeiro plano (reativa sockets no mobile)
  Future<void> onAppResumed() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (!_isSyncEnabled || _passportData == null) return;
    debugPrint('[FamilySyncController] App mobile retornou ao primeiro plano. Reativando rede e sincronizando...');
    try {
      await transport.onAppResumed();
    } catch (e) {
      debugPrint('[FamilySyncController] Aviso ao retomar transporte no onAppResumed: $e');
    }

    _registerKnownPersistedPeers();
    unawaited(_probeSubnetPeersTcp());
    _startHeartbeatTimer();

    broadcastPresence();
    requestSyncCatchUp();
  }

  /// Revoga o acesso de um dispositivo da família com rotação REAL de chave (CSPRNG 256-bit)
  /// e encapsulamento X25519 para os membros restantes.
  Future<void> revokeMember(String targetDeviceId) async {
    if (_passportData == null || targetDeviceId == deviceId) return;

    final nextEpoch = familyEpoch + 1;
    final rng = Random.secure();
    final newKeyBytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final newFamilyKeyHex = newKeyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    final members = List<Map<String, dynamic>>.from(
      (_passportData!['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    members.removeWhere((m) => m['device_id'] == targetDeviceId);

    final myX25519Secret = _identityData?['x25519_secret_hex'] as String?;
    final myX25519Public = _identityData?['x25519_public_hex'] as String?;
    final wrappedKeys = <String, String>{};
    if (myX25519Secret != null && myX25519Secret.isNotEmpty) {
      for (final m in members) {
        final mId = m['device_id'] as String?;
        final mPub = m['x25519_public_hex'] as String?;
        if (mId == null || mId == deviceId || mPub == null || mPub.isEmpty) continue;
        final wrapped = bridge.syncWrapKeyForPeer(myX25519Secret, mPub, newFamilyKeyHex);
        if (wrapped != null && wrapped.isNotEmpty) {
          wrappedKeys[mId] = wrapped;
        }
      }
    }

    // 1. Notifica os demais membros (e o próprio alvo) na chave antiga antes de rotacionar
    if (_isSyncEnabled) {
      await transport.broadcastOperation(SyncOperationModel(
        type: 'memberRevoked',
        noteId: '__family__',
        payload: {
          'revoked_device_id': targetDeviceId,
          'family_epoch': nextEpoch,
          if (myX25519Public != null) 'sender_x25519_public_hex': myX25519Public,
          if (wrappedKeys.isNotEmpty) 'wrapped_keys': wrappedKeys,
        },
        hlc: _generateLocalHlc(),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }

    // 2. Rotaciona localmente a chave mestra, remove o membro e reinicia o transporte na NOVA chave
    _passportData = {
      ..._passportData!,
      'family_epoch': nextEpoch,
      'family_secret_key_hex': newFamilyKeyHex,
      'members': members,
    };

    transport.lanTransport.removePeer(targetDeviceId);

    await _saveSyncState();
    _parseFamilyMembers();
    _syncTransportCryptoMode();
    if (_isSyncEnabled) {
      await _startTransport();
    }
    notifyListeners();
  }

  /// Remove este dispositivo da família atual e encerra o transporte
  Future<void> leaveFamily() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _isSyncEnabled = false;
    _passportData = null;
    _familyMembers = [];
    _lastHandoffState = null;

    await transport.stop();

    final wsPath = _workspacePath ?? WorkspaceStorageService.instance.workspacePath;
    final passportFile = File(p.join(wsPath, '.sync', 'family_passport.json'));
    if (passportFile.existsSync()) {
      try {
        await passportFile.delete();
      } catch (_) {}
    }

    notifyListeners();
  }

  /// Gera um carimbo HLC causal monotônico para uma nova operação local
  SyncHlcModel _generateLocalHlc() {
    final nodeNumeric = deriveStableNodeId(deviceId ?? 'local');
    _hlcClock ??= SyncHlcClock(nodeId: nodeNumeric);
    return _hlcClock!.send();
  }

  /// Intercepta a conclusão de comandos na UI e transmite como diff CRDT
  void onCommandExecuted(UndoCommand command, NoteDocument note) {
    if (!_isSyncEnabled) return;

    if (command is BatchCommand) {
      for (final sub in command.commands) {
        onCommandExecuted(sub, note);
      }
      return;
    }

    final hlc = _generateLocalHlc();
    final List<SyncOperationModel> ops = [];

    if (command is AddStrokeCommand) {
      _enqueueStrokeForBatch(note, command.stroke);
      return;
    } else if (command is RemoveStrokesCommand) {
      final removedIds = command.strokes.map((s) => s.id).toList();
      _deletedStrokeIds.addAll(removedIds);
      _persistDeletedStrokeIds();
      ops.add(SyncOperationModel(
        type: 'strokesRemoved',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'stroke_ids': removedIds,
        },
        hlc: hlc,
      ));
    } else if (command is DuplicateStrokesCommand) {
      for (final s in command.duplicatedStrokes) {
        _enqueueStrokeForBatch(note, s);
      }
      return;
    } else if (command is MoveStrokesCommand) {
      ops.add(SyncOperationModel(
        type: 'strokesUpdated',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'strokes': command.updatedStrokes.map((s) => s.toSyncJson()).toList(),
        },
        hlc: hlc,
      ));
    } else if (command is ChangeColorCommand) {
      final updatedList = <Map<String, dynamic>>[];
      for (final id in command.newColors.keys) {
        final s = note.getStroke(id);
        if (s != null) updatedList.add(s.toSyncJson());
      }
      if (updatedList.isNotEmpty) {
        ops.add(SyncOperationModel(
          type: 'strokesUpdated',
          noteId: note.id,
          payload: {
            'note_title': note.title,
            'strokes': updatedList,
          },
          hlc: hlc,
        ));
      }
    } else if (command is SyncCardStrokesCommand) {
      final oldIds = command.oldStrokes.map((s) => s.id).toList();
      _deletedStrokeIds.addAll(oldIds);
      for (final s in command.newStrokes) {
        _deletedStrokeIds.remove(s.id);
      }
      _persistDeletedStrokeIds();
      ops.add(SyncOperationModel(
        type: 'strokesRemoved',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'stroke_ids': oldIds,
        },
        hlc: hlc,
      ));
      for (final s in command.newStrokes) {
        ops.add(SyncOperationModel(
          type: 'strokeAdded',
          noteId: note.id,
          payload: {
            'note_title': note.title,
            'stroke': s.toSyncJson(),
          },
          hlc: _generateLocalHlc(),
        ));
      }
    } else if (command is AddCardCommand) {
      unawaited(_ingestAndBroadcastCardWithBlob(command.card, note));
    } else if (command is UpdateCardCommand) {
      _scheduleCardUpdateBroadcast(command.newCard, note);
    } else if (command is RemoveCardCommand) {
      ops.add(SyncOperationModel(
        type: 'cardRemoved',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'card_id': command.card.id,
        },
        hlc: hlc,
      ));
    }

    for (final op in ops) {
      transport.broadcastOperation(op);
    }
  }

  /// Ingere mídia/PDF local de um card no CAS antes de transmitir seu estado pela rede
  Future<void> _ingestAndBroadcastCardWithBlob(CanvasCardModel card, NoteDocument note) async {
    CanvasCardModel updatedCard = card;
    final localPath = (card.pdfPath != null && card.pdfPath!.isNotEmpty)
        ? card.pdfPath
        : ((card.mediaData != null && card.mediaData!.isNotEmpty) ? card.mediaData : null);

    if (localPath != null &&
        !localPath.startsWith('cas://') &&
        !localPath.startsWith('data:') &&
        !localPath.startsWith('http') &&
        !localPath.trimLeft().startsWith('<svg')) {
      try {
        final f = File(localPath);
        if (f.existsSync()) {
          final manifest = await BlobCasService.instance.ingestFile(f);
          if (manifest != null) {
            updatedCard = card.copyWith(casBlobHash: manifest.blobHash);
            final idx = note.cards.indexWhere((c) => c.id == card.id);
            if (idx >= 0) {
              note.cards[idx] = updatedCard;
              WorkspaceStorageService.instance.scheduleAutoSave(note);
            }
            transport.broadcastOperation(SyncOperationModel(
              type: 'blobManifest',
              noteId: note.id,
              payload: {
                ...manifest.toJson(),
                'card_id': card.id,
              },
              hlc: _generateLocalHlc(),
            ));
          }
        }
      } catch (_) {}
    }

    transport.broadcastOperation(SyncOperationModel(
      type: 'cardUpserted',
      noteId: note.id,
      payload: {
        'note_title': note.title,
        'card': updatedCard.toJson(),
      },
      hlc: _generateLocalHlc(),
    ));
  }

  /// Intercepta um comando de Undo e transmite a operação inversa para os outros aparelhos
  void onCommandUndone(UndoCommand command, NoteDocument note) {
    if (!_isSyncEnabled) return;

    if (command is BatchCommand) {
      for (final sub in command.commands.reversed) {
        onCommandUndone(sub, note);
      }
      return;
    }

    if (command is AddStrokeCommand) {
      onCommandExecuted(RemoveStrokesCommand([command.stroke]), note);
    } else if (command is RemoveStrokesCommand) {
      for (final s in command.strokes) {
        onCommandExecuted(AddStrokeCommand(s), note);
      }
    } else if (command is DuplicateStrokesCommand) {
      onCommandExecuted(RemoveStrokesCommand(command.duplicatedStrokes), note);
    } else if (command is MoveStrokesCommand) {
      onCommandExecuted(
        MoveStrokesCommand(
          originalStrokes: command.updatedStrokes,
          updatedStrokes: command.originalStrokes,
        ),
        note,
      );
    } else if (command is ChangeColorCommand) {
      onCommandExecuted(
        ChangeColorCommand(
          previousColors: command.newColors,
          newColors: command.previousColors,
        ),
        note,
      );
    } else if (command is AddCardCommand) {
      onCommandExecuted(RemoveCardCommand(command.card), note);
    } else if (command is RemoveCardCommand) {
      onCommandExecuted(AddCardCommand(command.card), note);
    } else if (command is UpdateCardCommand) {
      onCommandExecuted(
        UpdateCardCommand(
          cardId: command.cardId,
          previousCard: command.newCard,
          newCard: command.previousCard,
        ),
        note,
      );
    }
  }

  /// Transmite a criação ou atualização de metadados e conteúdo completo de uma nota, ingerindo anexos no CAS
  Future<void> broadcastNoteUpserted(NoteDocument note) async {
    if (!_isSyncEnabled) return;

    // Garante que notas carregadas apenas como stub do índice tenham seu conteúdo completo hidratado antes do envio
    if (!note.isContentLoaded) {
      try {
        await WorkspaceStorageService.instance.ensureNoteLoaded(note);
      } catch (e) {
        debugPrint('[FamilySyncController] Aviso ao hidratar nota ${note.id} antes de broadcast: $e');
      }
    }

    bool updatedCards = false;
    final List<Map<String, dynamic>> manifestsToBroadcast = [];

    for (int i = 0; i < note.cards.length; i++) {
      final card = note.cards[i];
      var localPath = (card.pdfPath != null && card.pdfPath!.isNotEmpty)
          ? card.pdfPath
          : ((card.mediaData != null && card.mediaData!.isNotEmpty) ? card.mediaData : null);
      if ((localPath == null || localPath.startsWith('cas://')) &&
          card.casBlobHash != null &&
          card.casBlobHash!.isNotEmpty) {
        localPath = BlobCasService.instance.getBlobFile(card.casBlobHash!)?.path;
      }
      if (localPath != null &&
          !localPath.startsWith('cas://') &&
          !localPath.startsWith('data:') &&
          !localPath.startsWith('http') &&
          !localPath.trimLeft().startsWith('<svg')) {
        try {
          final f = File(localPath);
          if (await f.exists()) {
            final manifest = await BlobCasService.instance.ingestFile(f);
            if (manifest != null) {
              if (card.casBlobHash != manifest.blobHash) {
                note.cards[i] = card.copyWith(casBlobHash: manifest.blobHash);
                updatedCards = true;
              }
              manifestsToBroadcast.add({
                ...manifest.toJson(),
                'card_id': card.id,
              });
            }
          }
        } catch (_) {}
      }
    }

    if (updatedCards) {
      WorkspaceStorageService.instance.scheduleAutoSave(note);
    }

    final relativeFolder = WorkspaceStorageService.instance.getRelativeNotebookFolder(note.filePath);
    final hlc = _generateLocalHlc();
    final op = SyncOperationModel(
      type: 'noteUpserted',
      noteId: note.id,
      payload: {
        'id': note.id,
        'title': note.title,
        if (relativeFolder != null && relativeFolder.isNotEmpty) 'relative_folder': relativeFolder,
        'doc': note.toCnCanvasMap(includeHistory: false),
      },
      hlc: hlc,
    );
    final ok = await _broadcastReliable(op);
    if (ok) {
      await outbox.pruneForNote(note.id);
    }

    for (final manifestPayload in manifestsToBroadcast) {
      transport.broadcastOperation(SyncOperationModel(
        type: 'blobManifest',
        noteId: note.id,
        payload: manifestPayload,
        hlc: _generateLocalHlc(),
      ));
    }
  }

  /// Solicita a outros dispositivos da família os bytes de um anexo CAS ausente localmente.
  /// Use [force] = true quando o usuário acionar o download manualmente no mobile.
  Future<void> requestMissingBlob(String blobHash, String cardId, {int sizeBytes = 0, bool force = false}) async {
    if (!_isSyncEnabled || !BlobCasService.isValidBlobHash(blobHash)) return;
    if (BlobCasService.instance.hasBlob(blobHash)) return;

    final isMobile = Platform.isAndroid || Platform.isIOS;
    if (!force &&
        isMobile &&
        !_preferences.downloadLargeBlobsMobile &&
        sizeBytes > 2 * 1024 * 1024) {
      debugPrint('[FamilySyncController] Download automático de anexo grande ($sizeBytes B) adiado pela política mobile.');
      return;
    }

    transport.broadcastOperation(SyncOperationModel(
      type: 'blobRequest',
      noteId: '__blob__',
      payload: {
        'blob_hash': blobHash,
        'card_id': cardId,
        'requesting_device_id': deviceId,
      },
      hlc: _generateLocalHlc(),
    ));
  }

  /// Transmite a coordenada atual da tela para continuidade ("Continuar de onde parei")
  void broadcastHandoffState({
    required String noteId,
    required String noteTitle,
    required double panX,
    required double panY,
    required double zoom,
    int? activePdfPage,
  }) {
    if (!_isSyncEnabled || deviceId == null) return;

    final hlc = _generateLocalHlc();
    final op = SyncOperationModel(
      type: 'sessionHandoff',
      noteId: noteId,
      payload: {
        'device_id': deviceId,
        'device_name': deviceName ?? 'Dispositivo',
        'note_id': noteId,
        'note_title': noteTitle,
        'pan_x': panX,
        'pan_y': panY,
        'zoom': zoom,
        'active_pdf_page': activePdfPage,
        'updated_at': DateTime.now().toIso8601String(),
      },
      hlc: hlc,
    );

    transport.broadcastOperation(op);
  }

  /// Trata operações recebidas de outros dispositivos da família
  void _handleIncomingOperation(SyncOperationModel op) {
    final nodeNumeric = deriveStableNodeId(deviceId ?? 'local');
    _hlcClock ??= SyncHlcClock(nodeId: nodeNumeric);
    _hlcClock!.recv(op.hlc);
    _lastSyncedAt = DateTime.now();

    switch (op.type) {
      case 'memberJoined':
      case 'presence':
        _applyRemoteMemberJoined(op);
        break;
      case 'memberRevoked':
        _applyRemoteMemberRevoked(op);
        break;
      case 'aiKeysShared':
        _applyRemoteAiKeysShared(op);
        break;
      case 'blobManifest':
        _applyRemoteBlobManifest(op);
        break;
      case 'blobRequest':
        _applyRemoteBlobRequest(op);
        break;
      case 'blobChunk':
        _applyRemoteBlobChunk(op);
        break;
      case 'noteUpserted':
        _enqueueIncomingNote(op);
        break;
      case 'noteMetaUpdated':
        _applyRemoteNoteMetaUpdated(op);
        break;
      case 'noteRestored':
        _applyRemoteNoteRestored(op);
        break;
      case 'subnoteNested':
        _applyRemoteSubnoteNested(op);
        break;
      case 'subnotePromoted':
        _applyRemoteSubnotePromoted(op);
        break;
      case 'noteDeleted':
        _applyRemoteNoteDeleted(op);
        break;
      case 'noteMoved':
        _applyRemoteNoteMoved(op);
        break;
      case 'notebookUpserted':
        _applyRemoteNotebookUpserted(op);
        break;
      case 'notebookRemoved':
        _applyRemoteNotebookRemoved(op);
        break;
      case 'penSlotsUpdated':
        if (_preferences.syncPenSlots) {
          final rawSlots = op.payload['slots'];
          if (rawSlots is List && onRemotePenSlotsUpdated != null) {
            onRemotePenSlotsUpdated!(
              rawSlots.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList(),
            );
          }
        }
        break;
      case 'aiHistoryUpdated':
        if (_preferences.syncAiHistory) {
          _applyRemoteAiHistoryUpdated(op);
        }
        break;
      case 'homeAiThreadUpdated':
        if (_preferences.syncAiHistory && onRemoteHomeAiThreadUpdated != null) {
          final thread = op.payload['thread'];
          if (thread is Map) {
            onRemoteHomeAiThreadUpdated!(Map<String, dynamic>.from(thread));
          }
        }
        break;
      case 'strokeAdded':
        final addedId = op.payload['stroke'] is Map
            ? (op.payload['stroke'] as Map)['id']?.toString()
            : null;
        if (addedId == null || !_deletedStrokeIds.contains(addedId)) {
          _applyRemoteStroke(op);
        }
        break;
      case 'strokesBatchAdded':
        _applyRemoteStrokesBatch(op);
        break;
      case 'strokesRemoved':
        final removedIds = op.payload['stroke_ids'];
        if (removedIds is List) {
          for (final id in removedIds) {
            _deletedStrokeIds.add(id.toString());
          }
          _persistDeletedStrokeIds();
        }
        _applyRemoteStrokeRemoval(op);
        break;
      case 'strokesUpdated':
        _applyRemoteStrokesUpdated(op);
        break;
      case 'cardUpserted':
        _applyRemoteCardUpsert(op);
        break;
      case 'cardRemoved':
        _applyRemoteCardRemoval(op);
        break;
      case 'sessionHandoff':
        _applyRemoteHandoff(op);
        break;
      case 'syncRequest':
        _applyRemoteSyncRequest(op);
        break;
      case 'syncSummary':
        _applyRemoteSyncSummary(op);
        break;
      case 'notesRequest':
        _applyRemoteNotesRequest(op);
        break;
    }
  }

  void _applyRemoteSyncRequest(SyncOperationModel op) {
    final requestingId = op.payload['requesting_device_id'] as String?;
    if (requestingId == null || requestingId == deviceId) return;

    final now = DateTime.now();
    final lastTime = _lastPeerSyncTrigger[requestingId];
    if (lastTime != null && now.difference(lastTime) < const Duration(seconds: 3)) {
      return;
    }
    _lastPeerSyncTrigger[requestingId] = now;

    debugPrint('[FamilySyncController] syncRequest recebido de $requestingId. Enviando sumário diferencial...');
    broadcastAiKeys();
    requestSyncCatchUp();
  }

  void _applyRemoteSyncSummary(SyncOperationModel op) {
    final requestingId = op.payload['requesting_device_id'] as String?;
    if (requestingId == null || requestingId == deviceId) return;

    // Garante que a estrutura de cadernos também seja replicada ao responder ao sumário
    unawaited(broadcastAllNotebooks());

    final remoteNotes = (op.payload['notes'] as Map<String, dynamic>?) ?? {};
    final remoteHashes = (op.payload['note_hashes'] as Map<String, dynamic>?) ?? {};
    final remoteFolders = (op.payload['note_folders'] as Map<String, dynamic>?) ?? {};
    final remoteFolderVersions = (op.payload['note_folder_versions'] as Map<String, dynamic>?) ?? {};
    final remoteDeleted = (op.payload['deleted_notes'] as Map<String, dynamic>?) ?? {};

    // Reconcilia sequencialmente notas locais:
    // 1) raiz -> caderno (fallback legado sem versão)
    // 2) caderno A -> caderno B (ou caderno -> raiz) quando remoteFolderTs > localFolderTs
    final pendingMoves = <(NoteDocument, String?, int)>[];
    final candidateIds = <String>{...remoteFolders.keys, ...remoteFolderVersions.keys};
    for (final noteId in candidateIds) {
      final existing = _findNoteById(noteId);
      if (existing == null) continue;
      final targetRelRaw = remoteFolders[noteId]?.toString().trim() ?? '';
      final targetRel = targetRelRaw.isEmpty ? null : targetRelRaw;
      final localRelRaw = WorkspaceStorageService.instance.getRelativeNotebookFolder(existing.filePath);
      final localRel = (localRelRaw == null || localRelRaw.isEmpty) ? null : localRelRaw;
      if (targetRel == localRel) continue;

      final remoteVer = (remoteFolderVersions[noteId] as num?)?.toInt() ?? 0;
      final localVer = _noteFolderVersions[noteId] ?? 0;
      final shouldMove = (remoteVer > localVer) || (remoteVer == 0 && localRel == null && targetRel != null);
      if (shouldMove) {
        pendingMoves.add((existing, targetRel, remoteVer));
      }
    }
    if (pendingMoves.isNotEmpty) {
      unawaited(() async {
        for (final triple in pendingMoves) {
          try {
            if (triple.$2 != null) {
              await WorkspaceStorageService.instance.ensureSyncedNotebookExists(triple.$2!);
            }
            await WorkspaceStorageService.instance.moveNoteToNotebook(
              triple.$1,
              triple.$2,
              broadcastSync: false,
            );
            if (triple.$3 > 0) {
              _noteFolderVersions[triple.$1.id] = triple.$3;
            }
            debugPrint('[FamilySyncController] Nota "${triple.$1.title}" realocada para "${triple.$2 ?? "raiz"}" via syncSummary.');
          } catch (_) {}
        }
        _persistFolderVersions();
      }());
    }
    for (final entry in remoteDeleted.entries) {
      final delTs = (entry.value as num?)?.toInt() ?? 0;
      if (delTs > (_deletedNotes[entry.key] ?? 0)) {
        _deletedNotes[entry.key] = delTs;
        final existing = _findNoteById(entry.key);
        if (existing != null && existing.updatedAt.millisecondsSinceEpoch <= delTs) {
          unawaited(WorkspaceStorageService.instance.moveToTrash(existing, broadcastSync: false));
        }
      }
    }
    _persistDeletedNotes();

    final localNotes = WorkspaceStorageService.instance.allNotes;
    final localSummary = <String, int>{};

    // 1. Envia para o par apenas as notas locais que forem mais recentes ou divergirem no content_hash
    for (final note in localNotes) {
      final localTs = note.updatedAt.millisecondsSinceEpoch;
      localSummary[note.id] = localTs;
      final delTs = _deletedNotes[note.id];
      if (delTs != null && localTs <= delTs) continue;
      final remoteTs = (remoteNotes[note.id] as num?)?.toInt();
      final remoteHash = remoteHashes[note.id] as String?;
      final localHash = note.isContentLoaded ? note.computeSyncContentHash() : null;
      final hashMismatch = remoteHash != null && localHash != null && remoteHash != localHash;
      if (remoteTs == null || localTs > remoteTs || hashMismatch) {
        _enqueueNoteSync(note.id);
      }
    }

    // 2. Verifica se o par possui notas mais recentes ou divergentes que não temos aqui
    final missingOrOutdatedNoteIds = <String>[];
    for (final entry in remoteNotes.entries) {
      final remoteNoteId = entry.key;
      final remoteTs = (entry.value as num?)?.toInt() ?? 0;
      final delTs = _deletedNotes[remoteNoteId];
      if (delTs != null && remoteTs <= delTs) continue;
      final localTs = localSummary[remoteNoteId];
      if (localTs == null || remoteTs > localTs) {
        missingOrOutdatedNoteIds.add(remoteNoteId);
      }
    }

    if (missingOrOutdatedNoteIds.isNotEmpty) {
      transport.broadcastOperation(SyncOperationModel(
        type: 'notesRequest',
        noteId: '__family__',
        payload: {
          'requesting_device_id': deviceId,
          'note_ids': missingOrOutdatedNoteIds,
        },
        hlc: _generateLocalHlc(),
      ));
    }
  }

  void _applyRemoteNotesRequest(SyncOperationModel op) {
    final requestingId = op.payload['requesting_device_id'] as String?;
    if (requestingId == null || requestingId == deviceId) return;

    final requestedIds = (op.payload['note_ids'] as List<dynamic>?)?.cast<String>() ?? [];
    for (final id in requestedIds) {
      _enqueueNoteSync(id);
    }
  }

  void _applyRemoteMemberRevoked(SyncOperationModel op) {
    final revokedId = op.payload['revoked_device_id'] as String?;
    if (revokedId == null || revokedId.isEmpty) return;

    if (revokedId == deviceId) {
      leaveFamily();
      return;
    }

    if (_passportData == null) return;
    final members = List<Map<String, dynamic>>.from(
      (_passportData!['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    members.removeWhere((m) => m['device_id'] == revokedId);

    final remoteEpoch = (op.payload['family_epoch'] as num?)?.toInt() ?? (familyEpoch + 1);
    String? rotatedKeyHex;
    final wrappedKeys = op.payload['wrapped_keys'];
    final senderPub = op.payload['sender_x25519_public_hex'] as String?;
    final mySecret = _identityData?['x25519_secret_hex'] as String?;
    if (wrappedKeys is Map &&
        deviceId != null &&
        senderPub != null &&
        senderPub.isNotEmpty &&
        mySecret != null &&
        mySecret.isNotEmpty) {
      final myWrapped = wrappedKeys[deviceId] as String?;
      if (myWrapped != null && myWrapped.isNotEmpty) {
        rotatedKeyHex = bridge.syncUnwrapKeyFromPeer(mySecret, senderPub, myWrapped);
      }
    }

    _passportData = {
      ..._passportData!,
      'family_epoch': remoteEpoch > familyEpoch ? remoteEpoch : familyEpoch,
      if (rotatedKeyHex != null && rotatedKeyHex.isNotEmpty) 'family_secret_key_hex': rotatedKeyHex,
      'members': members,
    };

    transport.lanTransport.removePeer(revokedId);
    _saveSyncState();
    _parseFamilyMembers();
    _syncTransportCryptoMode();
    if (rotatedKeyHex != null && rotatedKeyHex.isNotEmpty && _isSyncEnabled) {
      unawaited(_startTransport());
    }
    notifyListeners();
  }

  void _applyRemoteAiKeysShared(SyncOperationModel op) {
    if (!_preferences.syncAiKeys) return;
    final current = SettingsService.instance.currentSettings;
    final remoteGemini = (op.payload['gemini_api_key'] as String?)?.trim() ?? '';
    final remoteOpenAi = (op.payload['openai_api_key'] as String?)?.trim() ?? '';
    final remoteClaude = (op.payload['claude_api_key'] as String?)?.trim() ?? '';
    final remoteOllama = (op.payload['ollama_endpoint_url'] as String?)?.trim() ?? '';

    bool changed = false;
    String newGemini = current.geminiApiKey;
    String newOpenAi = current.openAiApiKey;
    String newClaude = current.claudeApiKey;
    String newOllama = current.ollamaEndpointUrl;
    bool enableGemini = current.enableGemini;
    bool enableOpenAi = current.enableOpenAi;
    bool enableClaude = current.enableClaude;
    bool enableOllama = current.enableOllama;

    if (remoteGemini.isNotEmpty && newGemini != remoteGemini) {
      newGemini = remoteGemini;
      enableGemini = (op.payload['enable_gemini'] as bool?) ?? true;
      changed = true;
    }
    if (remoteOpenAi.isNotEmpty && newOpenAi != remoteOpenAi) {
      newOpenAi = remoteOpenAi;
      enableOpenAi = (op.payload['enable_openai'] as bool?) ?? true;
      changed = true;
    }
    if (remoteClaude.isNotEmpty && newClaude != remoteClaude) {
      newClaude = remoteClaude;
      enableClaude = (op.payload['enable_claude'] as bool?) ?? true;
      changed = true;
    }
    if (remoteOllama.isNotEmpty && newOllama != remoteOllama) {
      newOllama = remoteOllama;
      enableOllama = (op.payload['enable_ollama'] as bool?) ?? current.enableOllama;
      changed = true;
    }

    if (changed) {
      final updated = current.copyWith(
        geminiApiKey: newGemini,
        openAiApiKey: newOpenAi,
        claudeApiKey: newClaude,
        ollamaEndpointUrl: newOllama,
        enableGemini: enableGemini,
        enableOpenAi: enableOpenAi,
        enableClaude: enableClaude,
        enableOllama: enableOllama,
      );
      SettingsService.instance.saveSettings(updated, broadcastToFamily: false);
    }
  }

  void _applyRemoteBlobManifest(SyncOperationModel op) {
    final blobHash = op.payload['blob_hash'] as String?;
    final cardId = op.payload['card_id'] as String? ?? '';
    final sizeBytes = (op.payload['size_bytes'] as num?)?.toInt() ?? 0;
    if (blobHash == null || !BlobCasService.isValidBlobHash(blobHash)) return;

    if (!BlobCasService.instance.hasBlob(blobHash)) {
      requestMissingBlob(blobHash, cardId, sizeBytes: sizeBytes);
    }
  }

  Future<void> _applyRemoteBlobRequest(SyncOperationModel op) async {
    final blobHash = op.payload['blob_hash'] as String?;
    if (blobHash == null || !BlobCasService.isValidBlobHash(blobHash)) return;

    final file = BlobCasService.instance.getBlobFile(blobHash);
    if (file == null || !file.existsSync()) return;

    try {
      final bytes = await file.readAsBytes();
      final manifest = BlobCasService.instance.getManifest(blobHash, sizeBytes: bytes.length);
      // 48 KB em LAN direta; 20 KB em relays Nostr para respeitar limite NIP-01 (64 KB após Base64 + selagem)
      final chunkSize = transport.activeLanPeers.isNotEmpty ? 48 * 1024 : 20 * 1024;
      final totalChunks = (bytes.length / chunkSize).ceil();
      final effectiveChunks = totalChunks > 0 ? totalChunks : 1;

      for (int i = 0; i < effectiveChunks; i++) {
        final start = i * chunkSize;
        final end = (start + chunkSize < bytes.length) ? start + chunkSize : bytes.length;
        final slice = bytes.sublist(start, end);

        transport.broadcastOperation(SyncOperationModel(
          type: 'blobChunk',
          noteId: '__blob__',
          payload: {
            'blob_hash': blobHash,
            'hash_alg': manifest.hashAlg,
            'chunk_index': i,
            'total_chunks': effectiveChunks,
            'data_b64': base64Encode(slice),
          },
          hlc: _generateLocalHlc(),
        ));
        if (effectiveChunks > 1) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }
    } catch (e) {
      debugPrint('[FamilySyncController] Erro ao enviar chunks do blob $blobHash: $e');
    }
  }

  Future<void> _applyRemoteBlobChunk(SyncOperationModel op) async {
    final blobHash = op.payload['blob_hash'] as String?;
    final hashAlg = op.payload['hash_alg'] as String? ?? 'blake3';
    final chunkIndex = (op.payload['chunk_index'] as num?)?.toInt();
    final totalChunks = (op.payload['total_chunks'] as num?)?.toInt();
    final dataB64 = op.payload['data_b64'] as String?;

    if (blobHash == null ||
        !BlobCasService.isValidBlobHash(blobHash) ||
        chunkIndex == null ||
        totalChunks == null ||
        dataB64 == null) {
      return;
    }

    try {
      final chunkBytes = base64Decode(dataB64);
      final completed = await BlobCasService.instance.saveChunkAndCheckComplete(
        blobHash: blobHash,
        chunkIndex: chunkIndex,
        totalChunks: totalChunks,
        chunkData: Uint8List.fromList(chunkBytes),
        hashAlg: hashAlg,
      );

      if (completed) {
        CanvasHistoryController.instance.incrementStrokesVersion();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[FamilySyncController] Erro ao processar chunk do blob $blobHash: $e');
    }
  }

  void _applyRemoteMemberJoined(SyncOperationModel op) {
    if (_passportData == null) return;
    final newMemberId = op.payload['device_id'] as String?;
    if (newMemberId == null || newMemberId.isEmpty || newMemberId == deviceId) return;

    final members = List<Map<String, dynamic>>.from(
      (_passportData!['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    final idx = members.indexWhere((m) => m['device_id'] == newMemberId);
    final bool isTrulyNewMember = idx < 0;
    if (idx >= 0) {
      members[idx] = {...members[idx], ...op.payload};
    } else if (op.type == 'memberJoined') {
      members.add(Map<String, dynamic>.from(op.payload));
    } else {
      // Se for 'presence' de um dispositivo que não está na lista autorizada (ex: revogado), ignora
      return;
    }

    _passportData = {
      ..._passportData!,
      'members': members,
    };
    _saveSyncState();
    _parseFamilyMembers();
    _syncTransportCryptoMode();

    // Registra o membro no transporte LAN se tiver informações de rede (IP local ou Tailscale)
    final peerIp = op.payload['ip'] as String?;
    final tailscaleIp = op.payload['tailscale_ip'] as String?;
    final peerPort = (op.payload['tcp_port'] as num?)?.toInt() ?? LanTransportService.defaultPort;
    final peerName = op.payload['device_name'] as String? ?? 'Dispositivo Pareado';
    final peerFormFactor = op.payload['form_factor'] as String? ?? 'smartphone';

    if (tailscaleIp != null &&
        tailscaleIp.isNotEmpty &&
        isTailscaleIpv4(tailscaleIp) &&
        _localTailscaleIp != null &&
        (peerIp == null || peerIp.isEmpty || !transport.lanTransport.peers.any((p) => p.id == newMemberId))) {
      transport.lanTransport.registerDirectPeer(
        id: newMemberId,
        name: peerName,
        formFactor: peerFormFactor,
        ip: tailscaleIp,
        tcpPort: peerPort,
      );
      _probePeerTcp(newMemberId, tailscaleIp, peerPort);
    } else if (peerIp != null && peerIp.isNotEmpty) {
      transport.lanTransport.registerDirectPeer(
        id: newMemberId,
        name: peerName,
        formFactor: peerFormFactor,
        ip: peerIp,
        tcpPort: peerPort,
      );
    } else {
      // Se não houver IP explícito no payload, verifica se o peer foi detectado via LAN
      final known = transport.lanTransport.peers.firstWhere(
        (p) => p.id == newMemberId,
        orElse: () => SyncDeviceModel(
          id: '',
          name: '',
          formFactor: '',
          transportType: '',
          latencyMs: 0,
          lastSeen: DateTime.now(),
          ed25519PublicHex: '',
        ),
      );
      if (known.id.isEmpty) {
        final latestTemp = transport.lanTransport.peers.where((p) => p.id.startsWith('peer_')).toList();
        if (latestTemp.isNotEmpty) {
          final temp = latestTemp.last;
          final parts = temp.transportType.split(':');
          final ip = parts[0];
          final port = int.tryParse(parts.length > 1 ? parts[1] : '') ?? peerPort;
          transport.lanTransport.registerDirectPeer(
            id: newMemberId,
            name: peerName,
            formFactor: peerFormFactor,
            ip: ip,
            tcpPort: port,
          );
        }
      }
    }

    notifyListeners();

    final now = DateTime.now();
    final lastTrigger = _lastPeerSyncTrigger[newMemberId];
    final bool shouldTriggerPeerSync = lastTrigger == null || now.difference(lastTrigger) > const Duration(seconds: 4);

    if (isTrulyNewMember || op.type == 'memberJoined' || shouldTriggerPeerSync) {
      _lastPeerSyncTrigger[newMemberId] = now;
      broadcastAiKeys();
      requestSyncCatchUp();

      // Se recebemos presence via LAN com IP do par e não somos nós mesmos, responde com probe/presença
      if (op.type == 'presence' && peerIp != null && peerIp.isNotEmpty && newMemberId != deviceId) {
        _probePeerTcp(newMemberId, peerIp, peerPort);
      }
    }
  }

  Future<void> _applyRemoteNotebookUpserted(SyncOperationModel op) async {
    final relativeFolder = op.payload['relative_folder'] as String?;
    if (relativeFolder == null || relativeFolder.trim().isEmpty) return;

    final name = op.payload['name'] as String?;
    final colorValue = (op.payload['color'] as num?)?.toInt();
    final iconKey = op.payload['icon'] as String?;
    final isPinned = op.payload['is_pinned'] as bool?;

    try {
      await WorkspaceStorageService.instance.ensureSyncedNotebookExists(
        relativeFolder.trim(),
        name: name,
        color: colorValue != null ? Color(colorValue) : null,
        iconKey: iconKey,
        isPinned: isPinned,
      );
      notifyListeners();
    } catch (e) {
      debugPrint('[FamilySyncController] Erro ao aplicar notebookUpserted ($relativeFolder): $e');
    }
  }

  Future<void> _applyRemoteNotebookRemoved(SyncOperationModel op) async {
    final relativeFolder = op.payload['relative_folder'] as String?;
    if (relativeFolder == null || relativeFolder.trim().isEmpty) return;

    try {
      await WorkspaceStorageService.instance.removeSyncedNotebookIfEmpty(relativeFolder.trim());
      notifyListeners();
    } catch (_) {}
  }

  void _applyRemoteNoteMetaUpdated(SyncOperationModel op) {
    final noteId = op.payload['note_id'] as String? ?? op.noteId;
    final existing = _findNoteById(noteId);
    if (existing == null) return;

    final remoteUpdatedMs = (op.payload['updated_at_ms'] as num?)?.toInt() ?? 0;
    if (remoteUpdatedMs > 0 && remoteUpdatedMs < existing.updatedAt.millisecondsSinceEpoch) {
      return;
    }

    bool changed = false;
    bool bgChanged = false;

    final remoteTitle = op.payload['title'] as String?;
    if (remoteTitle != null && remoteTitle.isNotEmpty && existing.title != remoteTitle) {
      unawaited(WorkspaceStorageService.instance.updateSyncedNoteTitle(existing, remoteTitle));
      changed = true;
    }

    final bgName = op.payload['background_type'] as String?;
    if (bgName != null) {
      final parsedBg = CanvasBackgroundType.values.where((e) => e.name == bgName).firstOrNull;
      if (parsedBg != null && existing.backgroundType != parsedBg) {
        existing.backgroundType = parsedBg;
        bgChanged = true;
        changed = true;
      }
    }

    if (op.payload.containsKey('grid_spacing')) {
      final gs = (op.payload['grid_spacing'] as num?)?.toDouble();
      if (existing.gridSpacing != gs) {
        existing.gridSpacing = gs;
        bgChanged = true;
        changed = true;
      }
    }

    if (op.payload.containsKey('is_favorite')) {
      final fav = op.payload['is_favorite'] as bool?;
      if (fav != null && existing.isFavorite != fav) {
        existing.isFavorite = fav;
        changed = true;
      }
    }

    if (op.payload['tags'] is List) {
      final newTags = (op.payload['tags'] as List).map((e) => e.toString()).toList();
      if (!listEquals(existing.tags, newTags)) {
        existing.tags = newTags;
        changed = true;
      }
    }

    if (op.payload.containsKey('theme_id')) {
      final th = op.payload['theme_id'] as String?;
      if (existing.themeId != th) {
        existing.themeId = th;
        changed = true;
      }
    }

    if (op.payload.containsKey('ai_summary')) {
      final sum = op.payload['ai_summary'] as String?;
      if (existing.aiSummary != sum) {
        existing.aiSummary = sum;
        changed = true;
      }
    }

    final sumDateRaw = op.payload['summary_updated_at'] as String?;
    if (sumDateRaw != null) {
      final parsed = DateTime.tryParse(sumDateRaw);
      if (parsed != null && existing.summaryUpdatedAt != parsed) {
        existing.summaryUpdatedAt = parsed;
        changed = true;
      }
    }

    final splitRaw = op.payload['split_media_state'];
    if (splitRaw is Map) {
      try {
        existing.splitMediaState = SplitMediaNoteState.fromJson(Map<String, dynamic>.from(splitRaw));
        changed = true;
      } catch (_) {}
    }

    if (remoteUpdatedMs > 0) {
      existing.updatedAt = DateTime.fromMillisecondsSinceEpoch(remoteUpdatedMs);
    }

    if (changed) {
      if (bgChanged) {
        existing.incrementStrokesVersion();
        CanvasHistoryController.instance.incrementStrokesVersion();
      }
      WorkspaceStorageService.instance.scheduleAutoSave(existing);
      WorkspaceStorageService.instance.notesListNotifier.notifyListeners();
      onRemoteNoteMetaUpdated?.call(existing);
      notifyListeners();
      debugPrint('[FamilySyncController] Metadados atualizados via sync: "${existing.title}" (pauta=${existing.backgroundType.name})');
    }
  }

  Future<void> _applyRemoteNoteRestored(SyncOperationModel op) async {
    final noteId = op.payload['note_id'] as String? ?? op.noteId;
    final relativeFolder = op.payload['relative_folder'] as String?;
    _deletedNotes.remove(noteId);
    _persistDeletedNotes();

    final existing = _findNoteById(noteId);
    if (existing != null) return;

    final trashed = WorkspaceStorageService.instance.trashNotes
        .where((n) => n.id == noteId)
        .firstOrNull;
    if (trashed != null) {
      await WorkspaceStorageService.instance.restoreFromTrash(
        trashed,
        targetFolderName: relativeFolder,
        broadcastSync: false,
      );
      notifyListeners();
      return;
    }

    // Se não estiver na lixeira local, solicita o snapshot completo ao par
    transport.broadcastOperation(SyncOperationModel(
      type: 'notesRequest',
      noteId: '__family__',
      payload: {
        'requesting_device_id': deviceId,
        'note_ids': [noteId],
      },
      hlc: _generateLocalHlc(),
    ));
  }

  Future<void> _applyRemoteSubnoteNested(SyncOperationModel op) async {
    final childId = op.payload['child_note_id'] as String?;
    final parentId = op.payload['parent_note_id'] as String?;
    if (childId == null || parentId == null) return;
    final child = _findNoteById(childId);
    final parent = _findNoteById(parentId);
    if (child == null || parent == null) return;
    await WorkspaceStorageService.instance.nestNoteAsSubnote(
      child,
      parent,
      broadcastSync: false,
    );
    notifyListeners();
  }

  Future<void> _applyRemoteSubnotePromoted(SyncOperationModel op) async {
    final subnoteId = op.payload['subnote_id'] as String? ?? op.noteId;
    final relativeFolder = op.payload['relative_folder'] as String?;
    final subnote = _findNoteById(subnoteId);
    if (subnote == null) return;
    await WorkspaceStorageService.instance.promoteSubnote(
      subnote,
      targetFolderName: relativeFolder,
      broadcastSync: false,
    );
    notifyListeners();
  }

  Future<void> _applyRemoteNoteDeleted(SyncOperationModel op) async {
    final noteId = op.payload['note_id'] as String? ?? op.noteId;
    final deletedAtMs = (op.payload['deleted_at_ms'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    if (deletedAtMs > (_deletedNotes[noteId] ?? 0)) {
      _deletedNotes[noteId] = deletedAtMs;
      _persistDeletedNotes();
    }
    final existing = _findNoteById(noteId);
    if (existing != null && existing.updatedAt.millisecondsSinceEpoch <= deletedAtMs) {
      await WorkspaceStorageService.instance.moveToTrash(existing, broadcastSync: false);
      notifyListeners();
    }
  }

  Future<void> _applyRemoteNoteMoved(SyncOperationModel op) async {
    final noteId = op.payload['note_id'] as String? ?? op.noteId;
    final relativeFolder = op.payload['relative_folder'] as String?;
    final remoteVer = (op.payload['folder_updated_at_ms'] as num?)?.toInt() ?? 0;
    final localVer = _noteFolderVersions[noteId] ?? 0;
    if (remoteVer > 0 && remoteVer < localVer) return;
    if (remoteVer > 0) {
      _noteFolderVersions[noteId] = remoteVer;
      _persistFolderVersions();
    }
    final existing = _findNoteById(noteId);
    if (existing == null) return;
    if (relativeFolder != null && relativeFolder.trim().isNotEmpty) {
      await WorkspaceStorageService.instance.ensureSyncedNotebookExists(relativeFolder.trim());
    }
    await WorkspaceStorageService.instance.moveNoteToNotebook(
      existing,
      relativeFolder,
      broadcastSync: false,
    );
    notifyListeners();
  }

  void _applyRemoteAiHistoryUpdated(SyncOperationModel op) {
    final noteId = op.payload['note_id'] as String? ?? op.noteId;
    final existing = _findNoteById(noteId);
    if (existing == null) return;
    final messages = op.payload['messages'];
    if (messages is! List) return;
    final existingIds = existing.aiChatHistory.map((m) => m.id).toSet();
    bool added = false;
    for (final raw in messages) {
      if (raw is Map) {
        try {
          final parsed = AiMessage.fromJson(Map<String, dynamic>.from(raw));
          if (!existingIds.contains(parsed.id)) {
            existing.aiChatHistory.add(parsed);
            existingIds.add(parsed.id);
            added = true;
          }
        } catch (_) {}
      }
    }
    if (added) {
      WorkspaceStorageService.instance.scheduleAutoSave(existing);
      notifyListeners();
    }
  }

  /// Aplica a criação ou atualização completa de uma nota recebida via sync (CRDT Union)
  Future<void> _applyRemoteNoteUpserted(SyncOperationModel op) async {
    final noteId = op.noteId;
    final title = op.payload['title'] as String? ?? 'Nota Sincronizada';
    final relativeFolder = op.payload['relative_folder'] as String?;
    final docMap = op.payload['doc'] as Map<String, dynamic>?;

    final existing = _findNoteById(noteId);
    final tombstoneMs = _deletedNotes[noteId];
    if (tombstoneMs != null && docMap != null) {
      final header = docMap['connotesHeader'];
      final remoteUpdatedAt = header is Map ? DateTime.tryParse(header['updatedAt']?.toString() ?? '') : null;
      if (remoteUpdatedAt == null || remoteUpdatedAt.millisecondsSinceEpoch <= tombstoneMs) {
        return;
      }
    }
    if (existing == null) {
      try {
        NoteDocument newDoc;
        if (docMap != null) {
          newDoc = NoteDocument.fromCnCanvasMap(docMap);
        } else {
          newDoc = await WorkspaceStorageService.instance.ensureSyncedNoteExists(
            id: noteId,
            title: title,
            relativeFolder: relativeFolder,
          );
          CanvasHistoryController.instance.incrementStrokesVersion();
          notifyListeners();
          return;
        }
        for (final card in newDoc.cards) {
          final hash = card.casBlobHash;
          if (hash != null && hash.isNotEmpty && !BlobCasService.instance.hasBlob(hash)) {
            unawaited(requestMissingBlob(hash, card.id));
          }
        }
        await WorkspaceStorageService.instance.upsertSyncedNote(
          newDoc,
          relativeFolder: relativeFolder,
        );
        debugPrint('[FamilySyncController] Nota criada via sync: "${newDoc.title}" -> ${relativeFolder ?? "raiz"} (${newDoc.strokes.length} traços, ${newDoc.cards.length} cards)');
      } catch (e) {
        debugPrint('[FamilySyncController] Erro ao criar nota remota "$title" ($noteId): $e');
      }
      return;
    }

    // Se já existe localmente como stub leve, hidrata antes de mesclar para não perder traços/cards locais
    if (!existing.isContentLoaded) {
      try {
        await WorkspaceStorageService.instance.ensureNoteLoaded(existing);
      } catch (_) {}
    }

    // Se já existe localmente, faz o merge seguro sem perder traços ou cards locais (CRDT Union)
    if (docMap != null) {
      final remoteDoc = NoteDocument.fromCnCanvasMap(docMap);
      bool changed = false;

      // 1. Metadados da nota: atualiza apenas se a nota remota for estritamente mais recente
      if (remoteDoc.updatedAt.isAfter(existing.updatedAt)) {
        existing.updatedAt = remoteDoc.updatedAt;
        if (remoteDoc.title.isNotEmpty && existing.title != remoteDoc.title) {
          unawaited(WorkspaceStorageService.instance.updateSyncedNoteTitle(existing, remoteDoc.title));
          changed = true;
        }
        if (existing.backgroundType != remoteDoc.backgroundType) {
          existing.backgroundType = remoteDoc.backgroundType;
          changed = true;
        }
        if (existing.gridSpacing != remoteDoc.gridSpacing) {
          existing.gridSpacing = remoteDoc.gridSpacing;
          changed = true;
        }
        if (existing.isFavorite != remoteDoc.isFavorite) {
          existing.isFavorite = remoteDoc.isFavorite;
          changed = true;
        }
        if (!listEquals(existing.tags, remoteDoc.tags)) {
          existing.tags = List<String>.from(remoteDoc.tags);
          changed = true;
        }
        if (existing.themeId != remoteDoc.themeId) {
          existing.themeId = remoteDoc.themeId;
          changed = true;
        }
        if (remoteDoc.aiSummary != null && existing.aiSummary != remoteDoc.aiSummary) {
          existing.aiSummary = remoteDoc.aiSummary;
          existing.summaryUpdatedAt = remoteDoc.summaryUpdatedAt;
          changed = true;
        }
        if (remoteDoc.splitMediaState != null) {
          existing.splitMediaState = remoteDoc.splitMediaState;
          changed = true;
        }
      }

      // 1b. Garante que a nota fique no caderno informado pelo par caso ainda esteja na raiz
      if (relativeFolder != null && relativeFolder.trim().isNotEmpty) {
        final currentRel = WorkspaceStorageService.instance.getRelativeNotebookFolder(existing.filePath);
        if (currentRel == null || currentRel.isEmpty) {
          try {
            await WorkspaceStorageService.instance.ensureSyncedNotebookExists(relativeFolder.trim());
            await WorkspaceStorageService.instance.moveNoteToNotebook(
              existing,
              relativeFolder.trim(),
              broadcastSync: false,
            );
            debugPrint('[FamilySyncController] Nota "${existing.title}" movida para o caderno "$relativeFolder".');
          } catch (e) {
            debugPrint('[FamilySyncController] Erro ao mover nota "${existing.title}" para "$relativeFolder": $e');
          }
        }
      }

      // 2. Traços: União aditiva segura (nunca apaga traços locais por ausência no snapshot remoto;
      //    remoções explícitas chegam via operação delta 'strokesRemoved')
      final localStrokeIds = existing.strokes.map((s) => s.id).toSet();
      final strokesToAdd = <InkStroke>[];
      for (final s in remoteDoc.strokes) {
        if (!localStrokeIds.contains(s.id) && !_deletedStrokeIds.contains(s.id)) {
          strokesToAdd.add(s);
          changed = true;
        }
      }
      if (strokesToAdd.isNotEmpty) {
        existing.addAllStrokes(strokesToAdd);
      }

      // 3. Cards: Adiciona novos ou atualiza existentes se a versão remota do card for estritamente mais recente
      for (final remoteCard in remoteDoc.cards) {
        final idx = existing.cards.indexWhere((c) => c.id == remoteCard.id);
        if (idx < 0) {
          existing.cards.add(remoteCard);
          changed = true;
        } else {
          final localCard = existing.cards[idx];
          if (remoteCard.updatedAt.millisecondsSinceEpoch > localCard.updatedAt.millisecondsSinceEpoch) {
            existing.cards[idx] = remoteCard;
            changed = true;
          } else if (localCard.casBlobHash == null && remoteCard.casBlobHash != null) {
            existing.cards[idx] = localCard.copyWith(casBlobHash: remoteCard.casBlobHash);
            changed = true;
          }
        }
        final hash = remoteCard.casBlobHash;
        if (hash != null && hash.isNotEmpty && !BlobCasService.instance.hasBlob(hash)) {
          unawaited(requestMissingBlob(hash, remoteCard.id));
        }
      }

      if (changed) {
        existing.incrementStrokesVersion();
        CanvasHistoryController.instance.incrementStrokesVersion();
        WorkspaceStorageService.instance.scheduleAutoSave(existing);
        notifyListeners();
      }
    }
  }

  Future<NoteDocument> _ensureNoteExists(String noteId, {String? title}) async {
    final existing = _findNoteById(noteId);
    if (existing != null) {
      if (title != null && title.isNotEmpty && existing.title != title) {
        existing.title = title;
      }
      return existing;
    }

    final resolvedTitle = (title != null && title.isNotEmpty) ? title : 'Nota Sincronizada';
    return await WorkspaceStorageService.instance.ensureSyncedNoteExists(
      id: noteId,
      title: resolvedTitle,
    );
  }

  Future<void> _applyRemoteStrokesBatch(SyncOperationModel op) async {
    final batch = op.payload['strokes'];
    if (batch is! List || batch.isEmpty) return;

    final note = await _ensureNoteExists(
      op.noteId,
      title: op.payload['note_title'] as String?,
    );

    try {
      final strokesToAdd = <InkStroke>[];
      final seenInBatch = <String>{};
      for (final raw in batch) {
        if (raw is Map) {
          final map = Map<String, dynamic>.from(raw);
          final addedId = map['id']?.toString();
          if (addedId != null &&
              seenInBatch.add(addedId) &&
              !_deletedStrokeIds.contains(addedId) &&
              note.getStroke(addedId) == null) {
            strokesToAdd.add(InkStroke.fromJson(map));
          }
        }
      }

      if (strokesToAdd.isNotEmpty) {
        note.addAllStrokes(strokesToAdd);
        CanvasHistoryController.instance.incrementStrokesVersion();
        unawaited(WorkspaceStorageService.instance.saveNote(note, broadcastSync: false));
      }
    } catch (_) {}
  }

  Future<void> _applyRemoteStroke(SyncOperationModel op) async {
    final note = await _ensureNoteExists(
      op.noteId,
      title: op.payload['note_title'] as String?,
    );

    try {
      final strokeJson = op.payload['stroke'] as Map<String, dynamic>;
      final stroke = InkStroke.fromJson(strokeJson);

      if (_deletedStrokeIds.contains(stroke.id) || note.getStroke(stroke.id) != null) {
        return;
      }
      note.addStroke(stroke);
      CanvasHistoryController.instance.incrementStrokesVersion();
      await WorkspaceStorageService.instance.saveNoteNow(note, broadcastSync: false);
    } catch (_) {}
  }

  Future<void> _applyRemoteStrokeRemoval(SyncOperationModel op) async {
    final note = _findNoteById(op.noteId);
    if (note == null) return;

    try {
      final strokeIds = (op.payload['stroke_ids'] as List<dynamic>).cast<String>();
      for (final id in strokeIds) {
        note.removeStroke(id);
      }
      CanvasHistoryController.instance.incrementStrokesVersion();
      await WorkspaceStorageService.instance.saveNoteNow(note, broadcastSync: false);
    } catch (_) {}
  }

  Future<void> _applyRemoteStrokesUpdated(SyncOperationModel op) async {
    final note = await _ensureNoteExists(
      op.noteId,
      title: op.payload['note_title'] as String?,
    );

    try {
      final strokesList = op.payload['strokes'] as List<dynamic>? ?? [];
      final parsedStrokes = strokesList
          .map((s) => InkStroke.fromJson(s as Map<String, dynamic>))
          .toList();
      note.updateAllStrokes(parsedStrokes);
      CanvasHistoryController.instance.incrementStrokesVersion();
      await WorkspaceStorageService.instance.saveNoteNow(note, broadcastSync: false);
    } catch (_) {}
  }

  Future<void> _applyRemoteCardUpsert(SyncOperationModel op) async {
    final note = await _ensureNoteExists(
      op.noteId,
      title: op.payload['note_title'] as String?,
    );

    try {
      final cardJson = op.payload['card'] as Map<String, dynamic>;
      final card = CanvasCardModel.fromJson(cardJson);

      final hash = card.casBlobHash;
      if (hash != null && hash.isNotEmpty && !BlobCasService.instance.hasBlob(hash)) {
        unawaited(requestMissingBlob(hash, card.id));
      }

      final index = note.cards.indexWhere((c) => c.id == card.id);
      if (index >= 0) {
        final localCard = note.cards[index];
        if (card.updatedAt.millisecondsSinceEpoch >= localCard.updatedAt.millisecondsSinceEpoch) {
          note.cards[index] = (card.casBlobHash == null && localCard.casBlobHash != null)
              ? card.copyWith(casBlobHash: localCard.casBlobHash)
              : card;
        } else if (localCard.casBlobHash == null && card.casBlobHash != null) {
          note.cards[index] = localCard.copyWith(casBlobHash: card.casBlobHash);
        } else {
          return;
        }
      } else {
        note.cards.add(card);
      }
      CanvasHistoryController.instance.incrementStrokesVersion();
      await WorkspaceStorageService.instance.saveNoteNow(note, broadcastSync: false);
    } catch (_) {}
  }

  Future<void> _applyRemoteCardRemoval(SyncOperationModel op) async {
    final note = _findNoteById(op.noteId);
    if (note == null) return;

    final cardId = op.payload['card_id'] as String?;
    if (cardId == null) return;

    note.cards.removeWhere((c) => c.id == cardId);
    CanvasHistoryController.instance.incrementStrokesVersion();
    await WorkspaceStorageService.instance.saveNoteNow(note, broadcastSync: false);
  }

  void _applyRemoteHandoff(SyncOperationModel op) {
    try {
      final handoff = SessionHandoffState.fromJson(op.payload);
      if (handoff.deviceId == deviceId) return;

      _lastHandoffState = handoff;
      notifyListeners();
    } catch (_) {}
  }

  NoteDocument? _findNoteById(String noteId) {
    for (final note in WorkspaceStorageService.instance.allNotes) {
      if (note.id == noteId) return note;
    }
    return null;
  }

  void _parseFamilyMembers() {
    if (_passportData == null) return;
    final membersList = _passportData!['members'] as List<dynamic>? ?? [];

    _familyMembers = membersList.map((m) {
      final map = Map<String, dynamic>.from(m as Map);
      return SyncDeviceModel.fromJson({
        ...map,
        'is_current_device': map['device_id'] == deviceId,
      });
    }).toList();
  }

  void _updatePeerStatuses(List<SyncDeviceModel> activePeers) {
    if (_passportData == null) return;
    final authorizedMemberIds = (_passportData!['members'] as List<dynamic>? ?? [])
        .map((m) => (m as Map)['device_id'] as String?)
        .whereType<String>()
        .toSet();

    final activeMap = {
      for (final p in activePeers)
        if (authorizedMemberIds.contains(p.id)) p.id: p
    };
    final existingIds = _familyMembers.map((m) => m.id).toSet();
    bool shouldSaveState = false;

    final updatedMembers = _familyMembers
        .where((member) => authorizedMemberIds.contains(member.id))
        .map((member) {
      final activePeer = activeMap[member.id];
      if (activePeer != null) {
        final parts = activePeer.transportType.split(':');
        if (parts.length >= 2 && _passportData != null) {
          final members = _passportData!['members'] as List<dynamic>?;
          if (members != null) {
            for (final m in members) {
              if (m is Map && m['device_id'] == member.id) {
                if (m['ip'] != parts[0]) {
                  m['ip'] = parts[0];
                  m['tcp_port'] = int.tryParse(parts[1]) ?? LanTransportService.defaultPort;
                  shouldSaveState = true;
                }
                break;
              }
            }
          }
        }
        return member.copyWith(
          transportType: activePeer.transportType,
          formFactor: activePeer.formFactor,
          latencyMs: 1,
          lastSeen: DateTime.now(),
        );
      }
      return member;
    }).toList();

    bool newPeerFound = false;
    // Registra apenas peers que constam oficialmente na lista autorizada do passaporte
    for (final peer in activePeers) {
      if (authorizedMemberIds.contains(peer.id) && !existingIds.contains(peer.id)) {
        updatedMembers.add(peer.copyWith(isCurrentDevice: peer.id == deviceId));
        newPeerFound = true;
      }
    }

    bool newPeerOnline = false;
    for (final peer in activePeers) {
      if (authorizedMemberIds.contains(peer.id) && peer.id != deviceId) {
        if (!_currentlyOnlinePeerIds.contains(peer.id)) {
          newPeerOnline = true;
        }
      }
    }
    final previousOnlineIds = Set<String>.from(_currentlyOnlinePeerIds);
    _currentlyOnlinePeerIds = activePeers
        .map((p) => p.id)
        .where((id) => id != deviceId && authorizedMemberIds.contains(id))
        .toSet();

    final bool peerStateChanged = newPeerFound ||
        newPeerOnline ||
        shouldSaveState ||
        !setEquals(previousOnlineIds, _currentlyOnlinePeerIds) ||
        _didPeerListChange(_familyMembers, updatedMembers);

    _familyMembers = updatedMembers;
    if (shouldSaveState) {
      _saveSyncState();
    }
    if (peerStateChanged) {
      notifyListeners();
    }

    if (newPeerFound || newPeerOnline) {
      unawaited(outbox.flush((op) => transport.broadcastOperation(op)));
      broadcastAiKeys();
      requestSyncCatchUp();
    }
  }

  bool _didPeerListChange(List<SyncDeviceModel> oldList, List<SyncDeviceModel> newList) {
    if (oldList.length != newList.length) return true;
    for (int i = 0; i < oldList.length; i++) {
      final a = oldList[i];
      final b = newList[i];
      if (a.id != b.id ||
          a.name != b.name ||
          a.formFactor != b.formFactor ||
          a.transportType != b.transportType ||
          a.isCurrentDevice != b.isCurrentDevice) {
        return true;
      }
    }
    return false;
  }

  Future<void> _startTransport() async {
    if (familySecretKeyHex == null || deviceId == null || deviceName == null) return;

    await _refreshTailscaleIp();
    await transport.start(
      familyKeyHex: familySecretKeyHex!,
      deviceId: deviceId!,
      deviceName: deviceName!,
    );

    _registerKnownPersistedPeers();
    unawaited(_probeSubnetPeersTcp());
    _startHeartbeatTimer();
  }

  void _registerKnownPersistedPeers() {
    if (_passportData == null) return;
    final membersList = _passportData!['members'] as List<dynamic>? ?? [];
    for (final m in membersList) {
      final map = Map<String, dynamic>.from(m as Map);
      final memberId = map['device_id'] as String?;
      final ip = map['ip'] as String?;
      final tailscaleIp = map['tailscale_ip'] as String?;
      final tcpPort = (map['tcp_port'] as num?)?.toInt() ?? LanTransportService.defaultPort;
      if (memberId == null || memberId == deviceId) continue;
      final preferredIp = (_localTailscaleIp != null &&
              tailscaleIp != null &&
              isTailscaleIpv4(tailscaleIp))
          ? tailscaleIp
          : ip;
      if (preferredIp != null && preferredIp.isNotEmpty) {
        transport.lanTransport.registerDirectPeer(
          id: memberId,
          name: map['device_name'] as String? ?? 'Dispositivo Pareado',
          formFactor: map['form_factor'] as String? ?? 'smartphone',
          ip: preferredIp,
          tcpPort: tcpPort,
        );
        _probePeerTcp(memberId, preferredIp, tcpPort);
      }
    }
  }

  /// Varre a sub-rede local via TCP na porta padrão para reconectar membros mesmo com bloqueio de UDP Broadcast
  Future<void> _probeSubnetPeersTcp() async {
    if (familySecretKeyHex == null || currentDeviceMemberMap == null) return;

    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      final Set<String> prefixes = {};
      final Set<String> localIps = {};

      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          localIps.add(ip);
          final parts = ip.split('.');
          if (parts.length == 4) {
            prefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
          }
        }
      }

      final presenceOp = SyncOperationModel(
        type: 'presence',
        noteId: '__family__',
        payload: currentDeviceMemberMap!,
        hlc: _generateLocalHlc(),
      );
      final sealedPresence = bridge.syncSealPacket(
        familySecretKeyHex!,
        jsonEncode(presenceOp.toJson()),
        forceCn1: transport.preferInteroperableEnvelope,
      );
      if (sealedPresence == null) return;
      final sealedBytes = Uint8List.fromList(utf8.encode(sealedPresence));

      for (final prefix in prefixes) {
        const batchSize = 32;
        for (int start = 1; start <= 254; start += batchSize) {
          if (!_isSyncEnabled) return;
          final futures = <Future<void>>[];
          final end = (start + batchSize - 1).clamp(1, 254);
          for (int i = start; i <= end; i++) {
            final targetIp = '$prefix.$i';
            if (localIps.contains(targetIp)) continue;
            futures.add(_trySendSealedPresenceTcp(targetIp, LanTransportService.defaultPort, sealedBytes));
          }
          await Future.wait(futures);
        }
      }
    } catch (_) {}
  }

  Future<void> _trySendSealedPresenceTcp(String ip, int port, Uint8List sealedPacket) async {
    try {
      final socket = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 220));
      final lengthBytes = ByteData(4)..setUint32(0, sealedPacket.length, Endian.big);
      socket.add(lengthBytes.buffer.asUint8List());
      socket.add(sealedPacket);
      await socket.flush();
      await socket.close();
    } catch (_) {}
  }

  Future<void> _probePeerTcp(String peerId, String ip, int port) async {
    if (familySecretKeyHex == null || currentDeviceMemberMap == null) return;
    try {
      final presenceOp = SyncOperationModel(
        type: 'presence',
        noteId: '__family__',
        payload: currentDeviceMemberMap!,
        hlc: _generateLocalHlc(),
      );
      final sealed = bridge.syncSealPacket(
        familySecretKeyHex!,
        jsonEncode(presenceOp.toJson()),
        forceCn1: transport.preferInteroperableEnvelope,
      );
      if (sealed == null) return;
      final sealedBytes = Uint8List.fromList(utf8.encode(sealed));
      await _trySendSealedPresenceTcp(ip, port, sealedBytes);
    } catch (_) {}
  }

  Future<void> _saveSyncState() async {
    final wsPath = _workspacePath ?? WorkspaceStorageService.instance.workspacePath;
    final syncDir = Directory(p.join(wsPath, '.sync'));
    if (!syncDir.existsSync()) {
      await syncDir.create(recursive: true);
    }

    if (_identityData != null) {
      final identityFile = File(p.join(syncDir.path, 'device_identity.json'));
      await identityFile.writeAsString(jsonEncode(_identityData), flush: true);
    }

    if (_passportData != null) {
      final passportFile = File(p.join(syncDir.path, 'family_passport.json'));
      await passportFile.writeAsString(jsonEncode(_passportData), flush: true);
    }
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    transport.dispose();
    super.dispose();
  }
}
