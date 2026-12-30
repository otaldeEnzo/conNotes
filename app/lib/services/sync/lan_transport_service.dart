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
  int _beaconBurstCount = 0;

  String? _familyKeyHex;
  String? _deviceId;
  String? _deviceName;
  String? _currentHourBeacon;
  int? _currentBeaconHour;
  String Function(String familyKey, int hourTimestamp)? _beaconDeriver;
  static const Duration _peerStaleTtl = Duration(seconds: 90);

  final Map<String, SyncDeviceModel> _discoveredPeers = {};
  final Map<String, int> _peerFailureCounts = {};
  final Map<String, DateTime> _peerCooldownUntil = {};
  final List<void Function(Uint8List packet, String peerId)> _packetListeners = [];
  final List<void Function(List<SyncDeviceModel> peers)> _peerListeners = [];

  bool _isListening = false;
  bool get isListening => _isListening;
  List<SyncDeviceModel> get peers => _discoveredPeers.values.toList();
  int get tcpPort => _tcpServer?.port ?? defaultPort;

  /// Registra diretamente um peer conhecido com seu IP e porta TCP
  void registerDirectPeer({
    required String id,
    required String name,
    required String formFactor,
    required String ip,
    required int tcpPort,
  }) {
    if (id == _deviceId || ip.isEmpty) return;
    _peerFailureCounts.remove(id);
    _peerCooldownUntil.remove(id);
    _discoveredPeers[id] = SyncDeviceModel(
      id: id,
      name: name,
      formFactor: formFactor,
      transportType: '$ip:$tcpPort',
      latencyMs: 1,
      lastSeen: DateTime.now(),
      ed25519PublicHex: '',
    );
    _notifyPeerListeners();
  }

  /// Remove um peer da lista ativa de dispositivos conhecidos
  void removePeer(String peerId) {
    if (_discoveredPeers.remove(peerId) != null) {
      _notifyPeerListeners();
    }
  }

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
    _beaconDeriver = beaconDeriver;

    final hourTimestamp = DateTime.now().toUtc().millisecondsSinceEpoch ~/ (1000 * 3600);
    _currentBeaconHour = hourTimestamp;
    _currentHourBeacon = beaconDeriver(familyKeyHex, hourTimestamp);

    try {
      // 1. Inicia o servidor TCP para recebimento confiável de diffs grandes e traços
      try {
        _tcpServer = await ServerSocket.bind(InternetAddress.anyIPv4, defaultPort);
      } catch (_) {
        _tcpServer = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      }
      _tcpServer!.listen(_handleTcpConnection);

      // 2. Inicia o socket UDP Broadcast para descoberta
      try {
        _udpSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          defaultPort,
          reuseAddress: true,
        );
      } catch (_) {
        _udpSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          0,
          reuseAddress: true,
        );
      }
      _udpSocket!.broadcastEnabled = true;
      _udpSocket!.listen(_handleUdpEvent);

      _isListening = true;
      _beaconBurstCount = 0;

      // 3. Cadência adaptativa: 3s nos primeiros 5 broadcasts, depois 15s em regime contínuo
      _scheduleNextBeacon();

      // Dispara o primeiro anúncio imediatamente
      _broadcastPresence();
    } catch (e) {
      debugPrint('[LanTransportService] Erro ao inicializar LAN sockets: $e');
      _isListening = false;
    }
  }

  void _scheduleNextBeacon() {
    _beaconTimer?.cancel();
    if (!_isListening) return;
    final delay = _beaconBurstCount < 5
        ? const Duration(seconds: 3)
        : const Duration(seconds: 15);
    _beaconTimer = Timer(delay, () {
      if (!_isListening) return;
      _beaconBurstCount++;
      _broadcastPresence();
      _scheduleNextBeacon();
    });
  }

  /// Transmite um pacote de dados selado para um nó específico da rede local
  Future<bool> sendPacketToPeer(String peerId, Uint8List sealedPacket) async {
    final peer = _discoveredPeers[peerId];
    if (peer == null) return false;

    final cooldownUntil = _peerCooldownUntil[peerId];
    if (cooldownUntil != null) {
      if (DateTime.now().isBefore(cooldownUntil)) {
        return false;
      }
      _peerCooldownUntil.remove(peerId);
      _peerFailureCounts.remove(peerId);
    }

    // Conecta via TCP direto (timeout curto + circuit breaker após 2 falhas)
    try {
      final parts = peer.transportType.split(':');
      final ip = parts[0];
      final port = int.tryParse(parts.length > 1 ? parts[1] : '') ?? defaultPort;

      final socket = await Socket.connect(ip, port, timeout: const Duration(milliseconds: 1200));
      // Prefixo de 4 bytes com tamanho do payload (big-endian)
      final lengthBytes = ByteData(4)..setUint32(0, sealedPacket.length, Endian.big);
      socket.add(lengthBytes.buffer.asUint8List());
      socket.add(sealedPacket);
      await socket.flush();
      await socket.close();
      _peerFailureCounts.remove(peerId);
      _peerCooldownUntil.remove(peerId);
      return true;
    } catch (e) {
      final failures = (_peerFailureCounts[peerId] ?? 0) + 1;
      _peerFailureCounts[peerId] = failures;
      if (failures >= 2) {
        final wasInCooldown = _peerCooldownUntil.containsKey(peerId);
        _peerCooldownUntil[peerId] = DateTime.now().add(const Duration(seconds: 30));
        if (!wasInCooldown) {
          debugPrint('[LanTransportService] Peer $peerId em cooldown (30s) após $failures falhas TCP: $e');
        }
      }
      return false;
    }
  }

  /// Transmite um pacote selado para todos os dispositivos locais conhecidos em paralelo.
  /// Retorna a quantidade de peers que receberam o pacote com sucesso.
  Future<int> broadcastPacket(Uint8List sealedPacket) async {
    final peerIds = _discoveredPeers.keys.toList(growable: false);
    if (peerIds.isEmpty) return 0;
    final results = await Future.wait(peerIds.map((peerId) => sendPacketToPeer(peerId, sealedPacket)));
    return results.where((ok) => ok).length;
  }

  /// Adiciona um ouvinte para pacotes de dados recebidos
  void addPacketListener(void Function(Uint8List packet, String peerId) listener) {
    _packetListeners.add(listener);
  }

  /// Adiciona um ouvinte para alterações na lista de dispositivos locais
  void addPeerListener(void Function(List<SyncDeviceModel> peers) listener) {
    _peerListeners.add(listener);
  }

  void _pruneStalePeers() {
    final cutoff = DateTime.now().subtract(_peerStaleTtl);
    final staleIds = _discoveredPeers.entries
        .where((e) => e.value.lastSeen.isBefore(cutoff))
        .map((e) => e.key)
        .toList(growable: false);
    if (staleIds.isEmpty) return;
    for (final id in staleIds) {
      _discoveredPeers.remove(id);
      _peerFailureCounts.remove(id);
      _peerCooldownUntil.remove(id);
    }
    _notifyPeerListeners();
  }

  /// Envia pulso UDP broadcast de presença em todas as sub-redes IPv4 locais
  Future<void> _broadcastPresence() async {
    if (_udpSocket == null || _tcpServer == null) return;

    // Rotaciona o beacon horário automaticamente para evitar falha após 2h de sessão
    final nowHour = DateTime.now().toUtc().millisecondsSinceEpoch ~/ (1000 * 3600);
    if (_beaconDeriver != null && _familyKeyHex != null && nowHour != _currentBeaconHour) {
      _currentBeaconHour = nowHour;
      _currentHourBeacon = _beaconDeriver!(_familyKeyHex!, nowHour);
    }
    if (_currentHourBeacon == null) return;

    _pruneStalePeers();

    final formFactor = Platform.isAndroid
        ? 'smartphone'
        : (Platform.isWindows ? 'desktop' : 'laptop');

    final payload = jsonEncode({
      'id': _deviceId,
      'name': _deviceName,
      'form_factor': formFactor,
      'tcp_port': _tcpServer!.port,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    final message = '$beaconPrefix$_currentHourBeacon:$payload';
    final bytes = utf8.encode(message);

    final targets = await getSubnetBroadcastAddresses();
    for (final addr in targets) {
      try {
        _udpSocket?.send(bytes, addr, defaultPort);
      } catch (_) {}
    }

    // Envia presença unicast direta para IPs conhecidos de peers para contornar isolamento AP / firewall
    final peersSnapshot = _discoveredPeers.values.toList(growable: false);
    for (final peer in peersSnapshot) {
      try {
        final parts = peer.transportType.split(':');
        final ip = parts[0];
        if (ip.isNotEmpty) {
          _udpSocket?.send(bytes, InternetAddress(ip), defaultPort);
        }
      } catch (_) {}
    }
  }

  static List<InternetAddress>? _cachedBroadcastAddresses;
  static DateTime? _cachedBroadcastAddressesAt;
  static const Duration _broadcastCacheTtl = Duration(seconds: 45);

  /// Calcula todos os endereços de broadcast IPv4 (255.255.255.255 + x.y.z.255 de cada interface ativa)
  static Future<List<InternetAddress>> getSubnetBroadcastAddresses() async {
    final now = DateTime.now();
    if (_cachedBroadcastAddresses != null &&
        _cachedBroadcastAddressesAt != null &&
        now.difference(_cachedBroadcastAddressesAt!) < _broadcastCacheTtl) {
      return _cachedBroadcastAddresses!;
    }

    final addresses = <String>{'255.255.255.255'};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final parts = addr.address.split('.');
          if (parts.length == 4) {
            addresses.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
          }
        }
      }
    } catch (_) {}
    final result = addresses.map((a) => InternetAddress(a)).toList(growable: false);
    _cachedBroadcastAddresses = result;
    _cachedBroadcastAddressesAt = now;
    return result;
  }

  /// Valida o beacon com tolerância de até 1 hora de dessincronização de relógio entre aparelhos
  bool _isValidBeaconHash(String hash) {
    if (hash == _currentHourBeacon) return true;
    if (_familyKeyHex == null || _beaconDeriver == null) return false;
    final nowHour = DateTime.now().toUtc().millisecondsSinceEpoch ~/ (1000 * 3600);
    for (int h = nowHour - 1; h <= nowHour + 1; h++) {
      if (_beaconDeriver!(_familyKeyHex!, h) == hash) return true;
    }
    return false;
  }

  /// Processa eventos recebidos no socket UDP
  void _handleUdpEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read || _udpSocket == null) return;

    Datagram? datagram;
    while ((datagram = _udpSocket!.receive()) != null) {
      try {
        final raw = utf8.decode(datagram!.data);
        if (!raw.startsWith(beaconPrefix)) continue;

        final content = raw.substring(beaconPrefix.length);
        final colonIndex = content.indexOf(':');
        if (colonIndex == -1) continue;

        final beaconHash = content.substring(0, colonIndex);
        final jsonStr = content.substring(colonIndex + 1);

        // Valida se o hash confere com o beacon horário da família
        if (!_isValidBeaconHash(beaconHash)) continue;

        final data = jsonDecode(jsonStr) as Map<String, dynamic>;
        final peerId = data['id'] as String?;
        final peerName = data['name'] as String?;
        final formFactor = data['form_factor'] as String? ??
            (peerName?.toLowerCase().contains('phone') == true ||
                    peerName?.toLowerCase().contains('celular') == true
                ? 'smartphone'
                : 'desktop');
        final peerTcpPort = (data['tcp_port'] as num?)?.toInt() ?? defaultPort;

        // Ignora os próprios pacotes refletidos
        if (peerId == null || peerId == _deviceId) continue;

        final peerAddress = datagram.address.address;
        final peerModel = SyncDeviceModel(
          id: peerId,
          name: peerName ?? 'Dispositivo LAN',
          formFactor: formFactor,
          transportType: '$peerAddress:$peerTcpPort',
          latencyMs: 1,
          lastSeen: DateTime.now(),
          ed25519PublicHex: '',
        );

        _peerFailureCounts.remove(peerId);
        _peerCooldownUntil.remove(peerId);
        _discoveredPeers[peerId] = peerModel;
        _notifyPeerListeners();
      } catch (_) {
        // Ignora pacotes malformados
      }
    }
  }

  /// Trata conexão de entrada TCP com framing seguro para múltiplos pacotes
  void _handleTcpConnection(Socket socket) {
    final builder = BytesBuilder(copy: false);
    int? expectedLength;
    const int maxPacketBytes = 16 * 1024 * 1024; // 16 MB max para envelopes diretos

    socket
        .timeout(
          const Duration(seconds: 10),
          onTimeout: (sink) => sink.close(),
        )
        .listen(
      (data) {
        builder.add(data);
        while (true) {
          if (expectedLength == null) {
            if (builder.length >= 4) {
              final bytes = builder.takeBytes();
              expectedLength = ByteData.sublistView(bytes, 0, 4).getUint32(0, Endian.big);
              if (expectedLength! > maxPacketBytes) {
                socket.destroy();
                return;
              }
              if (bytes.length > 4) {
                builder.add(Uint8List.sublistView(bytes, 4));
              }
            } else {
              break;
            }
          }

          if (expectedLength != null && builder.length >= expectedLength!) {
            final len = expectedLength!;
            final bytes = builder.takeBytes();
            final payload = Uint8List.sublistView(bytes, 0, len);
            if (bytes.length > len) {
              builder.add(Uint8List.sublistView(bytes, len));
            }
            expectedLength = null;

            final remoteIp = socket.remoteAddress.address;
            for (final entry in _discoveredPeers.entries) {
              if (entry.value.transportType.startsWith('$remoteIp:')) {
                _peerFailureCounts.remove(entry.key);
                _peerCooldownUntil.remove(entry.key);
              }
            }
            for (final listener in _packetListeners) {
              listener(payload, remoteIp);
            }
          } else {
            break;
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
