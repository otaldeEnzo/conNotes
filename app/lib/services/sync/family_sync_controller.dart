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
import 'lan_transport_service.dart';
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

    await _startTransport();
    _isSyncEnabled = true;

    // Anuncia a entrada deste novo dispositivo para todos os outros membros da família
    final hlc = _generateLocalHlc();
    transport.broadcastOperation(SyncOperationModel(
      type: 'memberJoined',
      noteId: '__family__',
      payload: newMemberMap,
      hlc: hlc,
    ));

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

    // Sincroniza todas as notas com o novo membro da família
    syncAllNotesWithFamily();
  }

  bool _isSyncingAllNotes = false;

  /// Transmite todas as notas locais completas para os membros da família de forma assíncrona não-bloqueante
  Future<void> syncAllNotesWithFamily() async {
    if (!_isSyncEnabled || _isSyncingAllNotes) return;
    _isSyncingAllNotes = true;
    try {
      final allNotes = List<NoteDocument>.from(WorkspaceStorageService.instance.allNotes);
      for (final note in allNotes) {
        broadcastNoteUpserted(note);
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    } finally {
      _isSyncingAllNotes = false;
    }
  }

  /// Revoga o acesso de um dispositivo da família e incrementa a época criptográfica
  Future<void> revokeMember(String targetDeviceId) async {
    if (_passportData == null || targetDeviceId == deviceId) return;

    final members = List<Map<String, dynamic>>.from(
      (_passportData!['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    members.removeWhere((m) => m['device_id'] == targetDeviceId);

    final nextEpoch = familyEpoch + 1;
    _passportData = {
      ..._passportData!,
      'family_epoch': nextEpoch,
      'members': members,
    };

    await _saveSyncState();
    _parseFamilyMembers();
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
      ops.add(SyncOperationModel(
        type: 'strokeAdded',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'stroke': command.stroke.toJson(),
        },
        hlc: hlc,
      ));
    } else if (command is RemoveStrokesCommand) {
      ops.add(SyncOperationModel(
        type: 'strokesRemoved',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'stroke_ids': command.strokes.map((s) => s.id).toList(),
        },
        hlc: hlc,
      ));
    } else if (command is DuplicateStrokesCommand) {
      for (final s in command.duplicatedStrokes) {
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
    } else if (command is MoveStrokesCommand) {
      ops.add(SyncOperationModel(
        type: 'strokesUpdated',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'strokes': command.updatedStrokes.map((s) => s.toJson()).toList(),
        },
        hlc: hlc,
      ));
    } else if (command is ChangeColorCommand) {
      final updatedList = <Map<String, dynamic>>[];
      for (final id in command.newColors.keys) {
        final s = note.getStroke(id);
        if (s != null) updatedList.add(s.toJson());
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
      ops.add(SyncOperationModel(
        type: 'strokesRemoved',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'stroke_ids': command.oldStrokes.map((s) => s.id).toList(),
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
      ops.add(SyncOperationModel(
        type: 'cardUpserted',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'card': command.card.toJson(),
        },
        hlc: hlc,
      ));
    } else if (command is UpdateCardCommand) {
      ops.add(SyncOperationModel(
        type: 'cardUpserted',
        noteId: note.id,
        payload: {
          'note_title': note.title,
          'card': command.newCard.toJson(),
        },
        hlc: hlc,
      ));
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

  /// Transmite a criação ou atualização de metadados e conteúdo completo de uma nota
  void broadcastNoteUpserted(NoteDocument note) {
    if (!_isSyncEnabled) return;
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
        _applyRemoteMemberJoined(op);
        break;
      case 'noteUpserted':
        _applyRemoteNoteUpserted(op);
        break;
      case 'strokeAdded':
        _applyRemoteStroke(op);
        break;
      case 'strokesRemoved':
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
    }
  }

  void _applyRemoteMemberJoined(SyncOperationModel op) {
    if (_passportData == null) return;
    final newMemberId = op.payload['device_id'] as String?;
    if (newMemberId == null || newMemberId.isEmpty) return;

    final members = List<Map<String, dynamic>>.from(
      (_passportData!['members'] as List<dynamic>? ?? [])
          .map((m) => Map<String, dynamic>.from(m as Map)),
    );
    final idx = members.indexWhere((m) => m['device_id'] == newMemberId);
    if (idx >= 0) {
      members[idx] = {...members[idx], ...op.payload};
    } else {
      members.add(Map<String, dynamic>.from(op.payload));
    }

    _passportData = {
      ..._passportData!,
      'members': members,
    };
    _saveSyncState();
    _parseFamilyMembers();

    // Registra o novo membro no transporte LAN se tiver informações de rede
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
        // Tenta associar peer temporário recente ou registra pelo menos com id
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

    // Quando um membro entra, envia todas as nossas notas para ele
    syncAllNotesWithFamily();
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
      await WorkspaceStorageService.instance.saveNote(newDoc);
      CanvasHistoryController.instance.incrementStrokesVersion();
      notifyListeners();
      return;
    }

    // Se já existe localmente, faz o merge seguro sem perder traços ou cards locais
    if (docMap != null) {
      final remoteDoc = NoteDocument.fromCnCanvasMap(docMap);
      bool changed = false;

      final localStrokeIds = existing.strokes.map((s) => s.id).toSet();
      for (final s in remoteDoc.strokes) {
        if (!localStrokeIds.contains(s.id)) {
          existing.addStroke(s);
          changed = true;
        }
      }

      final localCardIds = existing.cards.map((c) => c.id).toSet();
      for (final c in remoteDoc.cards) {
        if (!localCardIds.contains(c.id)) {
          existing.cards.add(c);
          changed = true;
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

  Future<void> _applyRemoteStroke(SyncOperationModel op) async {
    final note = await _ensureNoteExists(
      op.noteId,
      title: op.payload['note_title'] as String?,
    );

    try {
      final strokeJson = op.payload['stroke'] as Map<String, dynamic>;
      final stroke = InkStroke.fromJson(strokeJson);

      note.addStroke(stroke);
      CanvasHistoryController.instance.incrementStrokesVersion();
      await WorkspaceStorageService.instance.saveNoteNow(note);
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
      await WorkspaceStorageService.instance.saveNoteNow(note);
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
      await WorkspaceStorageService.instance.saveNoteNow(note);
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

      final index = note.cards.indexWhere((c) => c.id == card.id);
      if (index >= 0) {
        note.cards[index] = card;
      } else {
        note.cards.add(card);
      }
      CanvasHistoryController.instance.incrementStrokesVersion();
      await WorkspaceStorageService.instance.saveNoteNow(note);
    } catch (_) {}
  }

  Future<void> _applyRemoteCardRemoval(SyncOperationModel op) async {
    final note = _findNoteById(op.noteId);
    if (note == null) return;

    final cardId = op.payload['card_id'] as String?;
    if (cardId == null) return;

    note.cards.removeWhere((c) => c.id == cardId);
    CanvasHistoryController.instance.incrementStrokesVersion();
    await WorkspaceStorageService.instance.saveNoteNow(note);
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
    final activeMap = {for (final p in activePeers) p.id: p};
    final existingIds = _familyMembers.map((m) => m.id).toSet();
    bool shouldSaveState = false;

    final updatedMembers = _familyMembers.map((member) {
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
    // Auto-registra membros da família recém-pareados descobertos pelo beacon autenticado da família
    for (final peer in activePeers) {
      if (!existingIds.contains(peer.id)) {
        updatedMembers.add(peer.copyWith(isCurrentDevice: peer.id == deviceId));
        newPeerFound = true;
      }
    }

    _familyMembers = updatedMembers;
    if (shouldSaveState) {
      _saveSyncState();
    }
    notifyListeners();

    if (newPeerFound) {
      syncAllNotesWithFamily();
    }
  }

  Future<void> _startTransport() async {
    if (familySecretKeyHex == null || deviceId == null || deviceName == null) return;

    await transport.start(
      familyKeyHex: familySecretKeyHex!,
      deviceId: deviceId!,
      deviceName: deviceName!,
    );

    _registerKnownPersistedPeers();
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

  Future<void> _probePeerTcp(String peerId, String ip, int port) async {
    try {
      final socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 2));
      final probe = jsonEncode({
        'type': 'probe',
        'sender_id': deviceId,
        'sender_name': deviceName,
      });
      final bytes = utf8.encode(probe);
      final header = ByteData(4)..setUint32(0, bytes.length, Endian.big);
      socket.add(header.buffer.asUint8List());
      socket.add(bytes);
      await socket.flush();
      await socket.close();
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
    transport.dispose();
    super.dispose();
  }
}
