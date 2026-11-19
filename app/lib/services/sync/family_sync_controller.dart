import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../controllers/canvas_history_controller.dart';
import '../../ffi/native_bridge.dart';
import '../../models/canvas_card_model.dart';
import '../../models/sync/sync_device_model.dart';
import '../../models/sync/sync_operation_model.dart';
import '../../widgets/ink_models.dart';
import '../../widgets/note_models.dart';
import '../../widgets/undo_commands.dart';
import '../settings_service.dart';
import '../workspace_storage_service.dart';
import 'blob_cas_service.dart';
import 'lan_transport_service.dart';
import 'sync_transport_coordinator.dart';

/// Controlador central da sincronização multi-dispositivo da Família no conNotes
class FamilySyncController extends ChangeNotifier {
  static final FamilySyncController instance = FamilySyncController._internal();
  FamilySyncController._internal();
  final Set<String> _deletedStrokeIds = {};

  void _persistDeletedStrokeIds() {
    final wp = _workspacePath;
    if (wp == null) return;
    final file = File(p.join(wp, '.sync', 'deleted_strokes.json'));
    file.writeAsString(jsonEncode(_deletedStrokeIds.toList())).catchError((_) => file);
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
  DateTime? _lastSyncAllNotesTime;
  final Map<String, DateTime> _lastPeerSyncTrigger = {};

  int _localLogicalCounter = 0;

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

  /// Cria uma nova família de dispositivos tendo este nó como fundador
  Future<bool> createNewFamily({required String deviceName}) async {
    debugPrint('[FamilySyncController] createNewFamily iniciado para: $deviceName');
    final identity = bridge.syncInitDevice(deviceName);
    if (identity == null) {
      debugPrint('[FamilySyncController] Erro: bridge.syncInitDevice retornou null. Símbolos nativos disponíveis: ${bridge.isSyncSymbolsAvailable}');
      return false;
    }
    _identityData = identity;

    final passport = bridge.syncCreateFamily(deviceName);
    if (passport == null) {
      debugPrint('[FamilySyncController] Erro: bridge.syncCreateFamily retornou null.');
      return false;
    }
    _passportData = passport;

    await _saveSyncState();
    _parseFamilyMembers();

    _isSyncEnabled = true;
    try {
      await _startTransport();
    } catch (e) {
      debugPrint('[FamilySyncController] Aviso ao iniciar transporte em createNewFamily: $e');
    }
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
      'tcp_port': transport.lanTransport.tcpPort,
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

  /// Transmite chaves de API de IA configuradas para outros membros da família
  void broadcastAiKeys() {
    if (!_isSyncEnabled) return;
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

  /// Transmite todas as notas locais completas para os membros da família de forma assíncrona não-bloqueante
  Future<void> syncAllNotesWithFamily() async {
    if (!_isSyncEnabled || _isSyncingAllNotes) return;
    _isSyncingAllNotes = true;
    try {
      final allNotes = List<NoteDocument>.from(WorkspaceStorageService.instance.allNotes);
      for (final note in allNotes) {
        await broadcastNoteUpserted(note);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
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

  /// Revoga o acesso de um dispositivo da família, propaga na rede e incrementa a época criptográfica
  Future<void> revokeMember(String targetDeviceId) async {
    if (_passportData == null || targetDeviceId == deviceId) return;

    final nextEpoch = familyEpoch + 1;

    // 1. Notifica os demais membros (e o próprio alvo) antes de desconectá-lo
    if (_isSyncEnabled) {
      transport.broadcastOperation(SyncOperationModel(
        type: 'memberRevoked',
        noteId: '__family__',
        payload: {
          'revoked_device_id': targetDeviceId,
          'family_epoch': nextEpoch,
        },
        hlc: _generateLocalHlc(),
      ));
    }

    // 2. Remove da lista do passaporte e da tabela de roteamento LAN
    final members = List<Map<String, dynamic>>.from(
      (_passportData!['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    members.removeWhere((m) => m['device_id'] == targetDeviceId);

    _passportData = {
      ..._passportData!,
      'family_epoch': nextEpoch,
      'members': members,
    };

    transport.lanTransport.removePeer(targetDeviceId);

    await _saveSyncState();
    _parseFamilyMembers();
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

  /// Gera um carimbo HLC para uma nova operação local
  SyncHlcModel _generateLocalHlc() {
    final physicalMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    _localLogicalCounter++;
    final nodeNumeric = (deviceId?.hashCode ?? 1).abs();

    return SyncHlcModel(
      physicalMs: physicalMs,
      logicalCounter: _localLogicalCounter,
      nodeId: nodeNumeric,
    );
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
            'stroke': s.toJson(),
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
    if (transport.activeLanPeers.isEmpty && note.strokes.length > 150) {
      return;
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

    final hlc = _generateLocalHlc();
    final op = SyncOperationModel(
      type: 'noteUpserted',
      noteId: note.id,
      payload: {
        'id': note.id,
        'title': note.title,
        'doc': note.toCnCanvasMap(),
      },
      hlc: hlc,
    );
    transport.broadcastOperation(op);

    for (final manifestPayload in manifestsToBroadcast) {
      transport.broadcastOperation(SyncOperationModel(
        type: 'blobManifest',
        noteId: note.id,
        payload: manifestPayload,
        hlc: _generateLocalHlc(),
      ));
    }
  }

  /// Solicita a outros dispositivos da família os bytes de um anexo CAS ausente localmente
  Future<void> requestMissingBlob(String blobHash, String cardId) async {
    if (!_isSyncEnabled || blobHash.isEmpty) return;
    if (BlobCasService.instance.hasBlob(blobHash)) return;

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
        _applyRemoteNoteUpserted(op);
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

    final remoteNotes = (op.payload['notes'] as Map<String, dynamic>?) ?? {};
    final localNotes = WorkspaceStorageService.instance.allNotes;
    final localSummary = <String, int>{};

    // 1. Envia para o par apenas as notas locais que forem mais recentes do que o par possui
    for (final note in localNotes) {
      localSummary[note.id] = note.updatedAt.millisecondsSinceEpoch;
      final remoteTs = (remoteNotes[note.id] as num?)?.toInt();
      if (remoteTs == null || note.updatedAt.millisecondsSinceEpoch > remoteTs) {
        // O par está desatualizado nesta nota (ou não a possui). Envia a nota atualizada!
        unawaited(broadcastNoteUpserted(note));
      }
    }

    // 2. Verifica se o par possui notas mais recentes que não temos ou que estão desatualizadas aqui
    final missingOrOutdatedNoteIds = <String>[];
    for (final entry in remoteNotes.entries) {
      final remoteNoteId = entry.key;
      final remoteTs = (entry.value as num?)?.toInt() ?? 0;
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
      final note = _findNoteById(id);
      if (note != null) {
        unawaited(broadcastNoteUpserted(note));
      }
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
    _passportData = {
      ..._passportData!,
      'family_epoch': remoteEpoch > familyEpoch ? remoteEpoch : familyEpoch,
      'members': members,
    };

    transport.lanTransport.removePeer(revokedId);
    _saveSyncState();
    _parseFamilyMembers();
    notifyListeners();
  }

  void _applyRemoteAiKeysShared(SyncOperationModel op) {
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
    if (blobHash == null || blobHash.isEmpty) return;

    if (!BlobCasService.instance.hasBlob(blobHash)) {
      requestMissingBlob(blobHash, cardId);
    }
  }

  Future<void> _applyRemoteBlobRequest(SyncOperationModel op) async {
    final blobHash = op.payload['blob_hash'] as String?;
    if (blobHash == null || blobHash.isEmpty) return;

    final file = BlobCasService.instance.getBlobFile(blobHash);
    if (file == null || !file.existsSync()) return;

    try {
      final bytes = await file.readAsBytes();
      const chunkSize = 48 * 1024;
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
    final chunkIndex = (op.payload['chunk_index'] as num?)?.toInt();
    final totalChunks = (op.payload['total_chunks'] as num?)?.toInt();
    final dataB64 = op.payload['data_b64'] as String?;

    if (blobHash == null || chunkIndex == null || totalChunks == null || dataB64 == null) {
      return;
    }

    try {
      final chunkBytes = base64Decode(dataB64);
      final completed = await BlobCasService.instance.saveChunkAndCheckComplete(
        blobHash: blobHash,
        chunkIndex: chunkIndex,
        totalChunks: totalChunks,
        chunkData: Uint8List.fromList(chunkBytes),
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

    // Registra o membro no transporte LAN se tiver informações de rede
    final peerIp = op.payload['ip'] as String?;
    final peerPort = (op.payload['tcp_port'] as num?)?.toInt() ?? LanTransportService.defaultPort;
    final peerName = op.payload['device_name'] as String? ?? 'Dispositivo Pareado';
    final peerFormFactor = op.payload['form_factor'] as String? ?? 'smartphone';

    if (peerIp != null && peerIp.isNotEmpty) {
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

  /// Aplica a criação ou atualização completa de uma nota recebida via sync (CRDT Union)
  Future<void> _applyRemoteNoteUpserted(SyncOperationModel op) async {
    final noteId = op.noteId;
    final title = op.payload['title'] as String? ?? 'Nota Sincronizada';
    final docMap = op.payload['doc'] as Map<String, dynamic>?;

    final existing = _findNoteById(noteId);
    if (existing == null) {
      NoteDocument newDoc;
      if (docMap != null) {
        newDoc = NoteDocument.fromCnCanvasMap(docMap);
      } else {
        newDoc = await WorkspaceStorageService.instance.ensureSyncedNoteExists(
          id: noteId,
          title: title,
        );
      }
      for (final card in newDoc.cards) {
        final hash = card.casBlobHash;
        if (hash != null && hash.isNotEmpty && !BlobCasService.instance.hasBlob(hash)) {
          unawaited(requestMissingBlob(hash, card.id));
        }
      }
      await WorkspaceStorageService.instance.saveNote(newDoc);
      CanvasHistoryController.instance.incrementStrokesVersion();
      notifyListeners();
      return;
    }

    // Se já existe localmente, faz o merge seguro sem perder traços ou cards locais (CRDT Union)
    if (docMap != null) {
      final remoteDoc = NoteDocument.fromCnCanvasMap(docMap);
      bool changed = false;

      // 1. Metadados da nota: atualiza apenas se a nota remota for estritamente mais recente
      if (remoteDoc.updatedAt.isAfter(existing.updatedAt)) {
        existing.updatedAt = remoteDoc.updatedAt;
        if (remoteDoc.title.isNotEmpty && existing.title != remoteDoc.title) {
          existing.title = remoteDoc.title;
          changed = true;
        }
        if (existing.backgroundType != remoteDoc.backgroundType) {
          existing.backgroundType = remoteDoc.backgroundType;
          changed = true;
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
        note.cards[index] = card;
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
      final tcpPort = (map['tcp_port'] as num?)?.toInt() ?? LanTransportService.defaultPort;
      if (memberId != null && memberId != deviceId && ip != null && ip.isNotEmpty) {
        transport.lanTransport.registerDirectPeer(
          id: memberId,
          name: map['device_name'] as String? ?? 'Dispositivo Pareado',
          formFactor: map['form_factor'] as String? ?? 'smartphone',
          ip: ip,
          tcpPort: tcpPort,
        );
        _probePeerTcp(memberId, ip, tcpPort);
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
