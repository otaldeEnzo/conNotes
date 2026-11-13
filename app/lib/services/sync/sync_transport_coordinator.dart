import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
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

    final opJson = jsonEncode(op.toJson());
    // Criptografa com ChaCha20-Poly1305 + compressão LZ4 via Rust FFI
    final sealedHex = bridge.syncSealPacket(_familyKeyHex!, opJson);
    if (sealedHex == null) return false;

    bool sentLan = false;
    // 1. Transmite direto via LAN para todos os peers conhecidos (latência < 5ms)
    final sealedBytes = Uint8List.fromList(utf8.encode(sealedHex));
    await lanTransport.broadcastPacket(sealedBytes);
    sentLan = activeLanPeers.isNotEmpty;

    // 2. Publica no Nostr Relay para garantir sincronização assíncrona (com aparelhos desligados)
    final sentNostr = await nostrTransport.publishEnvelope(sealedHex);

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
      _processSealedEnvelope(sealedHex, peerAddress: peerAddress);
    } catch (_) {}
  }

  void _handleIncomingNostrEnvelope(String sealedHex, String relayUrl) {
    _processSealedEnvelope(sealedHex);
  }

  void _processSealedEnvelope(String sealedHex, {String? peerAddress}) {
    if (_familyKeyHex == null) return;

    // Decifra com ChaCha20-Poly1305 + descompacta LZ4 (ou envelope autenticado CN1)
    final plainJson = bridge.syncOpenPacket(_familyKeyHex!, sealedHex);
    if (plainJson == null) return;

    try {
      final opMap = jsonDecode(plainJson) as Map<String, dynamic>;
      final op = SyncOperationModel.fromJson(opMap);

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
