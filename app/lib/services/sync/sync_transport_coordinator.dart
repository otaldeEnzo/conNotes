import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import '../../ffi/native_bridge.dart';
import '../../models/sync/sync_device_model.dart';
import '../../models/sync/sync_operation_model.dart';
import 'lan_transport_service.dart';
import 'nostr_relay_transport_service.dart';
import 'sync_note_chunk_service.dart';

/// Orquestrador unificado de transporte híbrido (LAN UDP prioritário + Nostr Relays global)
class SyncTransportCoordinator {
  final LanTransportService lanTransport;
  final NostrRelayTransportService nostrTransport;
  final ConnotesNativeBridge bridge;

  String? _familyKeyHex;
  String? _deviceId;
  String? _deviceName;

  final Set<String> _processedHlcTimestamps = {};
  final List<void Function(SyncOperationModel op)> _operationListeners = [];
  final List<void Function(List<SyncDeviceModel> peers)> _peersListeners = [];

  bool _isRunning = false;
  bool preferInteroperableEnvelope = false;
  final SyncNoteChunkService _noteChunkService = SyncNoteChunkService();
  Future<void> _envelopeQueue = Future<void>.value();
  bool get isRunning => _isRunning;
  List<SyncDeviceModel> get activeLanPeers => lanTransport.peers;
  int get activeNostrRelays => nostrTransport.connectedRelayCount;

  SyncTransportCoordinator({
    LanTransportService? lan,
    NostrRelayTransportService? nostr,
    ConnotesNativeBridge? nativeBridge,
  })  : lanTransport = lan ?? LanTransportService(),
        nostrTransport = nostr ?? NostrRelayTransportService(),
        bridge = nativeBridge ?? ConnotesNativeBridge.instance {
    // Escuta pacotes diretos da LAN
    lanTransport.addPacketListener(_handleIncomingLanPacket);
    lanTransport.addPeerListener((peers) {
      for (final l in _peersListeners) {
        l(peers);
      }
    });

    // Escuta envelopes vindos dos Relays Nostr
    nostrTransport.addEnvelopeListener(_handleIncomingNostrEnvelope);
  }

  /// Inicia ambos os motores de transporte com a chave da família
  Future<void> start({
    required String familyKeyHex,
    required String deviceId,
    required String deviceName,
  }) async {
    _familyKeyHex = familyKeyHex;
    _deviceId = deviceId;
    _deviceName = deviceName;

    // 1. Inicia o canal LAN UDP com beacon horário derivado pelo Rust
    await lanTransport.start(
      familyKeyHex: familyKeyHex,
      deviceId: deviceId,
      deviceName: deviceName,
      beaconDeriver: (key, hour) {
        return bridge.syncDeriveBeacon(key, hour) ?? '';
      },
    );

    // 2. Inicia o canal Nostr Relay com tópico diário derivado pelo Rust
    await nostrTransport.start(
      familyKeyHex: familyKeyHex,
      channelDeriver: (key, date) {
        return bridge.syncDeriveChannel(key, date) ?? '';
      },
    );

    _isRunning = true;
  }

  /// Transmite uma operação CRDT atômica pela melhor rota disponível
  Future<bool> broadcastOperation(SyncOperationModel op) async {
    if (!_isRunning || _familyKeyHex == null) return false;

    // Marca localmente para não reprocessar reflexos
    _processedHlcTimestamps.add(op.hlc.toCanonicalString());

    final String opJson;
    if (op.type == 'noteUpserted' || op.type == 'blobChunk') {
      final opMap = op.toJson();
      opJson = await Isolate.run(() => jsonEncode(opMap));
    } else {
      opJson = jsonEncode(op.toJson());
    }
    if (opJson.length > 512 * 1024 && activeLanPeers.isEmpty) return false;
    // Criptografa diretamente no isolate principal via Rust FFI (nunca chamar ConnotesNativeBridge
    // dentro de Isolate.run, pois isso recarrega e tenta copiar a DLL em cada pacote).
    final familyKey = _familyKeyHex!;
    final forceCn1 = preferInteroperableEnvelope;
    final String? sealedHex = bridge.syncSealPacket(familyKey, opJson, forceCn1: forceCn1);
    if (sealedHex == null) return false;

    // 1. Transmite direto via LAN para todos os peers conhecidos (latência < 5ms)
    final sealedBytes = utf8.encode(sealedHex);
    final sentLanCount = await lanTransport.broadcastPacket(sealedBytes);
    final sentLan = sentLanCount > 0;

    // 2. Publica no Nostr Relay para garantir sincronização assíncrona (com aparelhos desligados)
    // Relays públicos possuem limite estrito de payload (NIP-01: max 64KB).
    // Para notas grandes fora da LAN, fatiamos o envelope selado em chunks de ~20 KB.
    bool sentNostr = false;
    if (sealedHex.length <= 65536) {
      sentNostr = await nostrTransport.publishEnvelope(sealedHex);
    } else if (op.type == 'noteUpserted' && !sentLan) {
      final chunkPayloads = _noteChunkService.splitSealedNote(
        noteId: op.noteId,
        sealedPayload: sealedHex,
      );
      if (chunkPayloads.isNotEmpty) {
        int sentChunks = 0;
        for (final chunkPayload in chunkPayloads) {
          final chunkOp = SyncOperationModel(
            type: 'noteChunk',
            noteId: op.noteId,
            payload: chunkPayload,
            hlc: op.hlc,
          );
          final sealedChunk = bridge.syncSealPacket(
            familyKey,
            jsonEncode(chunkOp.toJson()),
            forceCn1: forceCn1,
          );
          if (sealedChunk != null && sealedChunk.length <= 65536) {
            if (await nostrTransport.publishEnvelope(sealedChunk)) {
              sentChunks++;
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        sentNostr = sentChunks == chunkPayloads.length;
        debugPrint('[SyncTransportCoordinator] noteChunk (${op.noteId}): $sentChunks/${chunkPayloads.length} chunks publicados no Nostr.');
      }
    }

    if (op.type == 'noteUpserted') {
      debugPrint('[SyncTransportCoordinator] noteUpserted (${op.noteId}): ${sealedHex.length} B | LAN=$sentLanCount | Nostr=$sentNostr');
    }

    return sentLan || sentNostr;
  }

  /// Adiciona um ouvinte para operações CRDT recebidas e decifradas
  void addOperationListener(void Function(SyncOperationModel op) listener) {
    if (!_operationListeners.contains(listener)) {
      _operationListeners.add(listener);
    }
  }

  /// Adiciona um ouvinte para novos peers descobertos
  void addPeersListener(void Function(List<SyncDeviceModel> peers) listener) {
    if (!_peersListeners.contains(listener)) {
      _peersListeners.add(listener);
    }
  }

  void _handleIncomingLanPacket(Uint8List packetBytes, String peerAddress) {
    try {
      final sealedHex = utf8.decode(packetBytes);
      _enqueueEnvelope(sealedHex, peerAddress: peerAddress);
    } catch (_) {}
  }

  void _handleIncomingNostrEnvelope(String sealedHex, String relayUrl) {
    _enqueueEnvelope(sealedHex);
  }

  void _enqueueEnvelope(String sealedHex, {String? peerAddress}) {
    _envelopeQueue = _envelopeQueue
        .catchError((_) {})
        .then((_) => _processSealedEnvelope(sealedHex, peerAddress: peerAddress));
  }

  Future<void> _processSealedEnvelope(String sealedHex, {String? peerAddress}) async {
    final familyKey = _familyKeyHex;
    if (familyKey == null) return;

    // Decifra diretamente via Rust FFI (evita recarregar a DLL dentro de Isolate.run)
    final String? plainJson = bridge.syncOpenPacket(familyKey, sealedHex);
    if (plainJson == null) return;
    // Se recebemos um envelope CN1 válido de um par sem FFI nativo (ex: Android),
    // ativa automaticamente o modo interoperável para que nossas respostas também sejam decifradas.
    if (sealedHex.startsWith('CN1:') && !preferInteroperableEnvelope) {
      preferInteroperableEnvelope = true;
      debugPrint('[SyncTransportCoordinator] Modo CN1 interoperável ativado automaticamente após receber envelope CN1.');
    }
    final String rawJson = plainJson;

    try {
      final Map<String, dynamic> opMap;
      if (rawJson.length > 32768) {
        opMap = await Isolate.run(() => jsonDecode(rawJson) as Map<String, dynamic>);
      } else {
        opMap = jsonDecode(rawJson) as Map<String, dynamic>;
      }
      final op = SyncOperationModel.fromJson(opMap);
      // Ignora operações originadas por este próprio dispositivo (eco Nostr/UDP após reconexão ou reinício)
      if (_deviceId != null && op.hlc.nodeId == deriveStableNodeId(_deviceId!)) {
        return;
      }

      // Remonta notas grandes fatiadas para transporte via relays Nostr
      if (op.type == 'noteChunk') {
        final reassembled = _noteChunkService.addChunk(op.payload);
        if (reassembled != null) {
          await _processSealedEnvelope(reassembled, peerAddress: peerAddress);
        }
        return;
      }

      // Se recebido via LAN, garante que o endereço IP real de origem esteja disponível no payload
      if (peerAddress != null &&
          peerAddress.isNotEmpty &&
          (op.type == 'presence' || op.type == 'memberJoined') &&
          (op.payload['ip'] == null || (op.payload['ip'] as String).isEmpty)) {
        op.payload['ip'] = peerAddress;
      }

      final hlcKey = op.hlc.toCanonicalString();
      // Desduplicação instantânea: descarta se já processamos este evento
      if (_processedHlcTimestamps.contains(hlcKey)) return;
      _processedHlcTimestamps.add(hlcKey);

      // Limita o histórico de desduplicação em memória preservando os mais recentes
      if (_processedHlcTimestamps.length > 5000) {
        final toRemove = _processedHlcTimestamps.take(2500).toList();
        _processedHlcTimestamps.removeAll(toRemove);
      }

      for (final listener in _operationListeners) {
        listener(op);
      }
    } catch (_) {
      // Ignora payload malformado
    }
  }

  /// Interrompe a sincronização de rede ativa
  Future<void> stop() async {
    await onAppPaused();
    _familyKeyHex = null;
  }

  /// Chamado ao pausar / minimizar o app (economia estrita de bateria)
  Future<void> onAppPaused() async {
    await lanTransport.stop();
    await nostrTransport.stop();
    _isRunning = false;
  }

  /// Chamado ao retomar o app (reativa sockets e faz catchup instantâneo)
  Future<void> onAppResumed() async {
    if (_familyKeyHex != null && _deviceId != null && _deviceName != null) {
      await start(
        familyKeyHex: _familyKeyHex!,
        deviceId: _deviceId!,
        deviceName: _deviceName!,
      );
    }
  }

  /// Encerra todos os serviços
  Future<void> dispose() async {
    await onAppPaused();
    _operationListeners.clear();
    _peersListeners.clear();
    _processedHlcTimestamps.clear();
  }
}
