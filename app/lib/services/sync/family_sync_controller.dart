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
import '../workspace_storage_service.dart';
import 'blob_cas_service.dart';
import 'sync_transport_coordinator.dart';

/// Controlador central da sincronização multi-dispositivo da Família no conNotes
class FamilySyncController extends ChangeNotifier {
  static final FamilySyncController instance = FamilySyncController._internal();
  FamilySyncController._internal();

  final ConnotesNativeBridge bridge = ConnotesNativeBridge.instance;
  late final SyncTransportCoordinator transport = SyncTransportCoordinator(nativeBridge: bridge);

  String? _workspacePath;
  Map<String, dynamic>? _identityData;
  Map<String, dynamic>? _passportData;

  SessionHandoffState? _lastHandoffState;
  SessionHandoffState? get lastHandoffState => _lastHandoffState;

  bool _isSyncEnabled = false;
  bool get isSyncEnabled => _isSyncEnabled;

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

  int _localLogicalCounter = 0;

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

    // Se temos passaporte e chave, inicia a rede automaticamente
    if (_passportData != null && _identityData != null) {
      await _startTransport();
      _isSyncEnabled = true;
    }

    // Escuta operações recebidas da rede
    transport.addOperationListener(_handleIncomingOperation);
    transport.addPeersListener((peers) {
      _updatePeerStatuses(peers);
    });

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

    await _startTransport();
    _isSyncEnabled = true;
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

    _passportData = passportJson;

    await _saveSyncState();
    _parseFamilyMembers();

    await _startTransport();
    _isSyncEnabled = true;
    notifyListeners();
    return true;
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

    final hlc = _generateLocalHlc();
    SyncOperationModel? op;

    if (command is AddStrokeCommand) {
      op = SyncOperationModel(
        type: 'strokeAdded',
        noteId: note.id,
        payload: {
          'stroke': command.stroke.toJson(),
        },
        hlc: hlc,
      );
    } else if (command is RemoveStrokesCommand) {
      op = SyncOperationModel(
        type: 'strokesRemoved',
        noteId: note.id,
        payload: {
          'stroke_ids': command.strokes.map((s) => s.id).toList(),
        },
        hlc: hlc,
      );
    } else if (command is AddCardCommand) {
      op = SyncOperationModel(
        type: 'cardUpserted',
        noteId: note.id,
        payload: {
          'card': command.card.toJson(),
        },
        hlc: hlc,
      );
    } else if (command is UpdateCardCommand) {
      op = SyncOperationModel(
        type: 'cardUpserted',
        noteId: note.id,
        payload: {
          'card': command.newCard.toJson(),
        },
        hlc: hlc,
      );
    } else if (command is RemoveCardCommand) {
      op = SyncOperationModel(
        type: 'cardRemoved',
        noteId: note.id,
        payload: {
          'card_id': command.card.id,
        },
        hlc: hlc,
      );
    }

    if (op != null) {
      transport.broadcastOperation(op);
    }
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
      case 'strokeAdded':
        _applyRemoteStroke(op);
        break;
      case 'strokesRemoved':
        _applyRemoteStrokeRemoval(op);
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
    }
  }

  void _applyRemoteStroke(SyncOperationModel op) {
    final note = _findNoteById(op.noteId);
    if (note == null) return;

    try {
      final strokeJson = op.payload['stroke'] as Map<String, dynamic>;
      final stroke = InkStroke.fromJson(strokeJson);

      // Adiciona o traço sem passar pelo pushCommand (não polui o Undo local!)
      note.addStroke(stroke);
      CanvasHistoryController.instance.incrementStrokesVersion();
      WorkspaceStorageService.instance.saveNoteNow(note);
    } catch (_) {}
  }

  void _applyRemoteStrokeRemoval(SyncOperationModel op) {
    final note = _findNoteById(op.noteId);
    if (note == null) return;

    try {
      final strokeIds = (op.payload['stroke_ids'] as List<dynamic>).cast<String>();
      for (final id in strokeIds) {
        note.removeStroke(id);
      }
      CanvasHistoryController.instance.incrementStrokesVersion();
      WorkspaceStorageService.instance.saveNoteNow(note);
    } catch (_) {}
  }

  void _applyRemoteCardUpsert(SyncOperationModel op) {
    final note = _findNoteById(op.noteId);
    if (note == null) return;

    try {
      final cardJson = op.payload['card'] as Map<String, dynamic>;
      final card = CanvasCardModel.fromJson(cardJson);

      final index = note.cards.indexWhere((c) => c.id == card.id);
      if (index >= 0) {
        note.cards[index] = card;
      } else {
        note.cards.add(card);
      }
      CanvasHistoryController.instance.incrementStrokesVersion();
      WorkspaceStorageService.instance.saveNoteNow(note);
    } catch (_) {}
  }

  void _applyRemoteCardRemoval(SyncOperationModel op) {
    final note = _findNoteById(op.noteId);
    if (note == null) return;

    final cardId = op.payload['card_id'] as String?;
    if (cardId == null) return;

    note.cards.removeWhere((c) => c.id == cardId);
    CanvasHistoryController.instance.incrementStrokesVersion();
    WorkspaceStorageService.instance.saveNoteNow(note);
  }

  void _applyRemoteHandoff(SyncOperationModel op) {
    try {
      final handoff = SessionHandoffState.fromJson(op.payload);
      // Ignora handoffs do próprio aparelho
      if (handoff.deviceId == deviceId) return;

      _lastHandoffState = handoff;
      notifyListeners();
    } catch (_) {}
  }

  NoteDocument? _findNoteById(String noteId) {
    return WorkspaceStorageService.instance.allNotes.firstWhere(
      (n) => n.id == noteId,
      orElse: () => NoteDocument(id: '', title: ''),
    ).id.isNotEmpty
        ? WorkspaceStorageService.instance.allNotes.firstWhere((n) => n.id == noteId)
        : null;
  }

  void _parseFamilyMembers() {
    if (_passportData == null) return;
    final membersList = _passportData!['members'] as List<dynamic>? ?? [];

    _familyMembers = membersList.map((m) {
      final map = m as Map<String, dynamic>;
      return SyncDeviceModel.fromJson({
        ...map,
        'is_current_device': map['device_id'] == deviceId,
      });
    }).toList();
  }

  void _updatePeerStatuses(List<SyncDeviceModel> activePeers) {
    final activeMap = {for (final p in activePeers) p.id: p};

    _familyMembers = _familyMembers.map((member) {
      if (activeMap.containsKey(member.id)) {
        return member.copyWith(
          transportType: 'lan',
          latencyMs: 1,
          lastSeen: DateTime.now(),
        );
      }
      return member;
    }).toList();

    notifyListeners();
  }

  Future<void> _startTransport() async {
    if (familySecretKeyHex == null || deviceId == null || deviceName == null) return;

    await transport.start(
      familyKeyHex: familySecretKeyHex!,
      deviceId: deviceId!,
      deviceName: deviceName!,
    );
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
    transport.dispose();
    super.dispose();
  }
}
