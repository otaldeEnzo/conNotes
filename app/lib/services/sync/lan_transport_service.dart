import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../../models/sync/sync_device_model.dart';

/// Serviço de descoberta e transmissão direta na rede local (LAN UDP / Hotspot)
class LanTransportService {
  static const int defaultPort = 49182;
  static const String beaconPrefix = 'CNBEAC:';

  RawDatagramSocket? _udpSocket;
  ServerSocket? _tcpServer;
  Timer? _beaconTimer;

  String? _familyKeyHex;
  String? _deviceId;
  String? _deviceName;
  String? _currentHourBeacon;

  final Map<String, SyncDeviceModel> _discoveredPeers = {};
  final List<void Function(Uint8List packet, String peerId)> _packetListeners = [];
  final List<void Function(List<SyncDeviceModel> peers)> _peerListeners = [];

  bool _isListening = false;
  bool get isListening => _isListening;
  List<SyncDeviceModel> get peers => _discoveredPeers.values.toList();

  /// Inicializa e inicia a escuta e anúncio em rede local
  Future<void> start({
    required String familyKeyHex,
    required String deviceId,
    required String deviceName,
    required String Function(String familyKey, int hourTimestamp) beaconDeriver,
  }) async {
    if (_isListening) await stop();

    _familyKeyHex = familyKeyHex;
    _deviceId = deviceId;
    _deviceName = deviceName;

    final hourTimestamp = DateTime.now().toUtc().millisecondsSinceEpoch ~/ (1000 * 3600);
    _currentHourBeacon = beaconDeriver(familyKeyHex, hourTimestamp);

    try {
      // 1. Inicia o servidor TCP para recebimento confiável de diffs grandes e traços
      _tcpServer = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      _tcpServer!.listen(_handleTcpConnection);

      // 2. Inicia o socket UDP Broadcast para descoberta
      _udpSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        defaultPort,
        reuseAddress: true,
        reusePort: true,
      );
      _udpSocket!.broadcastEnabled = true;
      _udpSocket!.listen(_handleUdpEvent);

      _isListening = true;

      // 3. Dispara beacon periódico a cada 3 segundos
      _beaconTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        _broadcastPresence();
      });

      // Dispara o primeiro anúncio imediatamente
      _broadcastPresence();
    } catch (e) {
      debugPrint('[LanTransportService] Erro ao inicializar LAN sockets: $e');
      _isListening = false;
    }
  }

  /// Transmite um pacote de dados selado para um nó específico da rede local
  Future<bool> sendPacketToPeer(String peerId, Uint8List sealedPacket) async {
    final peer = _discoveredPeers[peerId];
    if (peer == null) return false;

    // Conecta via TCP direto
    try {
      final parts = peer.transportType.split(':');
      final ip = parts[0];
      final port = int.tryParse(parts.length > 1 ? parts[1] : '') ?? defaultPort;

      final socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 2));
      // Prefixo de 4 bytes com tamanho do payload (big-endian)
      final lengthBytes = ByteData(4)..setUint32(0, sealedPacket.length, Endian.big);
      socket.add(lengthBytes.buffer.asUint8List());
      socket.add(sealedPacket);
      await socket.flush();
      await socket.close();
      return true;
    } catch (e) {
      debugPrint('[LanTransportService] Falha ao enviar pacote via LAN para $peerId: $e');
      return false;
    }
  }

  /// Transmite um pacote selado para todos os dispositivos locais conhecidos
  Future<void> broadcastPacket(Uint8List sealedPacket) async {
    for (final peerId in _discoveredPeers.keys) {
      await sendPacketToPeer(peerId, sealedPacket);
    }
  }

  /// Adiciona um ouvinte para pacotes de dados recebidos
  void addPacketListener(void Function(Uint8List packet, String peerId) listener) {
    _packetListeners.add(listener);
  }

  /// Adiciona um ouvinte para alterações na lista de dispositivos locais
  void addPeerListener(void Function(List<SyncDeviceModel> peers) listener) {
    _peerListeners.add(listener);
  }

  /// Envia pulso UDP broadcast de presença
  void _broadcastPresence() {
    if (_udpSocket == null || _currentHourBeacon == null || _tcpServer == null) return;

    final payload = jsonEncode({
      'id': _deviceId,
      'name': _deviceName,
      'tcp_port': _tcpServer!.port,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    final message = '$beaconPrefix$_currentHourBeacon:$payload';
    final bytes = utf8.encode(message);

    try {
      _udpSocket!.send(bytes, InternetAddress('255.255.255.255'), defaultPort);
    } catch (_) {
      // Ignora erro em interfaces sem suporte a broadcast
    }
  }

  /// Processa eventos recebidos no socket UDP
  void _handleUdpEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read || _udpSocket == null) return;

    final datagram = _udpSocket!.receive();
    if (datagram == null) return;

    try {
      final raw = utf8.decode(datagram.data);
      if (!raw.startsWith(beaconPrefix)) return;

      final content = raw.substring(beaconPrefix.length);
      final colonIndex = content.indexOf(':');
      if (colonIndex == -1) return;

      final beaconHash = content.substring(0, colonIndex);
      final jsonStr = content.substring(colonIndex + 1);

      // Valida se o hash confere com o beacon horário da família
      if (beaconHash != _currentHourBeacon) return;

      final data = jsonDecode(jsonStr) as Map<String, dynamic>;
      final peerId = data['id'] as String?;
      final peerName = data['name'] as String?;
      final peerTcpPort = (data['tcp_port'] as num?)?.toInt() ?? defaultPort;

      // Ignora os próprios pacotes refletidos
      if (peerId == null || peerId == _deviceId) return;

      final peerAddress = datagram.address.address;
      final peerModel = SyncDeviceModel(
        id: peerId,
        name: peerName ?? 'Dispositivo LAN',
        formFactor: 'laptop',
        transportType: '$peerAddress:$peerTcpPort',
        latencyMs: 1,
        lastSeen: DateTime.now(),
        ed25519PublicHex: '',
      );

      _discoveredPeers[peerId] = peerModel;
      _notifyPeerListeners();
    } catch (_) {
      // Ignora pacotes malformados
    }
  }

  /// Trata conexão de entrada TCP com novo pacote de diff
  void _handleTcpConnection(Socket socket) {
    final buffer = <int>[];
    int? expectedLength;

    socket.listen(
      (data) {
        buffer.addAll(data);
        if (expectedLength == null && buffer.length >= 4) {
          final byteData = ByteData.sublistView(Uint8List.fromList(buffer.sublist(0, 4)));
          expectedLength = byteData.getUint32(0, Endian.big);
        }

        if (expectedLength != null && buffer.length >= 4 + expectedLength!) {
          final payload = Uint8List.fromList(buffer.sublist(4, 4 + expectedLength!));
          for (final listener in _packetListeners) {
            listener(payload, socket.remoteAddress.address);
          }
        }
      },
      onError: (_) => socket.destroy(),
      onDone: () => socket.destroy(),
      cancelOnError: true,
    );
  }

  void _notifyPeerListeners() {
    final list = peers;
    for (final l in _peerListeners) {
      l(list);
    }
  }

  /// Encerra sockets e timers (usado ao minimizar o app ou desligar sync)
  Future<void> stop() async {
    _beaconTimer?.cancel();
    _beaconTimer = null;

    _udpSocket?.close();
    _udpSocket = null;

    await _tcpServer?.close();
    _tcpServer = null;

    _discoveredPeers.clear();
    _isListening = false;
    _notifyPeerListeners();
  }
}
