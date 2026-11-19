import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import '../../ffi/native_bridge.dart';
import '../../models/sync/sync_device_model.dart';
import '../../models/sync/sync_operation_model.dart';
import 'lan_transport_service.dart';
import 'nostr_relay_transport_service.dart';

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

    // Notas grandes (> 150 traços) excedem o limite de 64KB dos relays Nostr e trafegam apenas via LAN
    if (op.type == 'noteUpserted' && activeLanPeers.isEmpty) {
      final doc = op.payload['doc'];
      if (doc is Map) {
        final canvasData = doc['canvasData'];
        final strokes = canvasData is Map ? canvasData['strokes'] : null;
        if (strokes is List && strokes.length > 150) {
          return false;
        }
      }
    }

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
    // Criptografa com ChaCha20-Poly1305 + compressão LZ4 via Rust FFI (offload para Isolate se > 16 KB)
    final familyKey = _familyKeyHex!;
    final String? sealedHex;
    if (opJson.length > 16384 && identical(bridge, ConnotesNativeBridge.instance)) {
      sealedHex = await Isolate.run(
        () => ConnotesNativeBridge.instance.syncSealPacket(familyKey, opJson),
      );
    } else {
      sealedHex = bridge.syncSealPacket(familyKey, opJson);
    }
    if (sealedHex == null) return false;

    bool sentLan = false;
    // 1. Transmite direto via LAN para todos os peers conhecidos (latência < 5ms)
    final sealedBytes = utf8.encode(sealedHex);
    await lanTransport.broadcastPacket(sealedBytes);
    sentLan = activeLanPeers.isNotEmpty;

    // 2. Publica no Nostr Relay para garantir sincronização assíncrona (com aparelhos desligados)
    // Relays públicos possuem limite estrito de payload (NIP-01: max 64KB).
    // Documentos inteiros pesados (com megabytes de traços) trafegam exclusivamente via LAN TCP direto.
    bool sentNostr = false;
    if (sealedHex.length <= 65536) {
      sentNostr = await nostrTransport.publishEnvelope(sealedHex);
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

    // Decifra com ChaCha20-Poly1305 + descompacta LZ4 (offload para Isolate se > 16 KB)
    final String? plainJson;
    if (sealedHex.length > 16384 && identical(bridge, ConnotesNativeBridge.instance)) {
      plainJson = await Isolate.run(
        () => ConnotesNativeBridge.instance.syncOpenPacket(familyKey, sealedHex),
      );
    } else {
      plainJson = bridge.syncOpenPacket(familyKey, sealedHex);
    }
    if (plainJson == null) return;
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
      if (_deviceId != null && op.hlc.nodeId == (_deviceId!.hashCode).abs()) {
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
