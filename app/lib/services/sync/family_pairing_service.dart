import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'family_sync_controller.dart';
import 'nostr_relay_transport_service.dart';

/// Serviço de coordenação de pareamento multi-dispositivo (P2P LAN UDP + Nostr Relay Fallback)
class FamilyPairingService {
  static final FamilyPairingService instance = FamilyPairingService._internal();
  FamilyPairingService._internal();

  static const int pairingPort = 49183;
  static const int lanPort = 49182;

  RawDatagramSocket? _broadcasterSocket;
  Timer? _broadcastTimer;
  bool _isBroadcasting = false;
  String? _activeBroadcastingPin;
  String? _activeBroadcastingToken;

  final List<WebSocket> _pairingRelaySockets = [];

  bool get isBroadcasting => _isBroadcasting;
  String? get activePin => _activeBroadcastingPin;

  /// Inicia o anúncio contínuo do passaporte da família associado a um PIN de 6 dígitos
  Future<void> startBroadcastingPairingOffer({
    required String pin,
    required String familyToken,
  }) async {
    await stopBroadcasting();

    _isBroadcasting = true;
    _activeBroadcastingPin = pin;
    _activeBroadcastingToken = familyToken;

    debugPrint('[FamilyPairingService] Iniciando anúncio do PIN: $pin');

    // 1. Socket UDP Broadcast na rede local
    try {
      _broadcasterSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        pairingPort,
        reuseAddress: true,
        reusePort: true,
      );
      _broadcasterSocket!.broadcastEnabled = true;
      _broadcasterSocket!.listen(_handleBroadcasterUdpEvent);

      _broadcastTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) {
        _sendOfferPacket();
      });
      _sendOfferPacket();
    } catch (e) {
      debugPrint('[FamilyPairingService] Erro ao abrir socket de anúncio UDP: $e');
    }

    // 2. Anúncio em Relays Nostr públicos para pareamento cross-network
    _publishNostrPairingOffer(pin, familyToken);
  }

  /// Interrompe o anúncio
  Future<void> stopBroadcasting() async {
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _isBroadcasting = false;
    _activeBroadcastingPin = null;
    _activeBroadcastingToken = null;

    try {
      _broadcasterSocket?.close();
    } catch (_) {}
    _broadcasterSocket = null;

    for (final ws in _pairingRelaySockets) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _pairingRelaySockets.clear();
  }

  /// Envia pacote UDP de oferta com o token da família
  void _sendOfferPacket() {
    if (_broadcasterSocket == null || _activeBroadcastingPin == null || _activeBroadcastingToken == null) {
      return;
    }

    final message = 'CNPAIR_OFFER:$_activeBroadcastingPin:$_activeBroadcastingToken';
    final bytes = utf8.encode(message);

    try {
      _broadcasterSocket!.send(bytes, InternetAddress('255.255.255.255'), pairingPort);
      _broadcasterSocket!.send(bytes, InternetAddress('255.255.255.255'), lanPort);
    } catch (e) {
      debugPrint('[FamilyPairingService] Falha ao enviar UDP offer: $e');
    }
  }

  void _handleBroadcasterUdpEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read || _broadcasterSocket == null) return;

    final datagram = _broadcasterSocket!.receive();
    if (datagram == null) return;

    try {
      final msg = utf8.decode(datagram.data);
      if (msg.startsWith('CNPAIR_REQ:') && _activeBroadcastingPin != null && _activeBroadcastingToken != null) {
        final reqPin = msg.substring('CNPAIR_REQ:'.length).trim();
        if (reqPin == _activeBroadcastingPin) {
          // Envia resposta direta unicast para quem requisitou
          final reply = 'CNPAIR_OFFER:$_activeBroadcastingPin:$_activeBroadcastingToken';
          _broadcasterSocket!.send(utf8.encode(reply), datagram.address, datagram.port);
        }
      }
    } catch (_) {}
  }

  /// Conecta a uma família existente usando o PIN de 6 dígitos digitado pelo usuário
  Future<bool> connectWithPin({
    required String pin,
    String? deviceName,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final completer = Completer<String?>();
    RawDatagramSocket? clientSocket;
    Timer? probeTimer;
    final List<WebSocket> relaySockets = [];

    final cleanPin = pin.trim();

    // 1. Escuta UDP local
    try {
      clientSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0, // Porta aleatória para o cliente
        reuseAddress: true,
        reusePort: true,
      );
      clientSocket.broadcastEnabled = true;

      clientSocket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final d = clientSocket?.receive();
        if (d == null) return;

        try {
          final msg = utf8.decode(d.data);
          if (msg.startsWith('CNPAIR_OFFER:$cleanPin:')) {
            final token = msg.substring('CNPAIR_OFFER:$cleanPin:'.length);
            if (!completer.isCompleted) completer.complete(token);
          }
        } catch (_) {}
      });

      // Dispara sonda contínua procurando o host do PIN
      final probeBytes = utf8.encode('CNPAIR_REQ:$cleanPin');
      probeTimer = Timer.periodic(const Duration(milliseconds: 600), (_) {
        try {
          clientSocket?.send(probeBytes, InternetAddress('255.255.255.255'), pairingPort);
          clientSocket?.send(probeBytes, InternetAddress('255.255.255.255'), lanPort);
        } catch (_) {}
      });
      clientSocket.send(probeBytes, InternetAddress('255.255.255.255'), pairingPort);
      clientSocket.send(probeBytes, InternetAddress('255.255.255.255'), lanPort);
    } catch (e) {
      debugPrint('[FamilyPairingService] Erro ao abrir socket cliente UDP: $e');
    }

    // 2. Consulta em Relays Nostr em paralelo
    _queryNostrPairingOffer(cleanPin, (token) {
      if (!completer.isCompleted) completer.complete(token);
    }, relaySockets);

    String? token;
    try {
      token = await completer.future.timeout(timeout, onTimeout: () => null);
    } catch (_) {
      token = null;
    } finally {
      probeTimer?.cancel();
      try {
        clientSocket?.close();
      } catch (_) {}
      for (final ws in relaySockets) {
        try {
          await ws.close();
        } catch (_) {}
      }
    }

    if (token == null || token.isEmpty) {
      debugPrint('[FamilyPairingService] Timeout ao procurar PIN $cleanPin na rede.');
      return false;
    }

    // Importa o passaporte no controlador
    return await FamilySyncController.instance.importFamilyToken(
      token,
      deviceName: deviceName,
    );
  }

  /// Publica a oferta em relays Nostr efêmeros com o canal derivado do PIN
  Future<void> _publishNostrPairingOffer(String pin, String token) async {
    final pinHash = sha256.convert(utf8.encode('connotes-pin-$pin')).toString();

    for (final url in NostrRelayTransportService.defaultRelays) {
      try {
        final ws = await WebSocket.connect(url).timeout(const Duration(seconds: 4));
        _pairingRelaySockets.add(ws);

        final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
        final eventMap = {
          'kind': 20004, // Kind efêmero Nostr
          'created_at': now,
          'tags': [
            ['d', pinHash],
          ],
          'content': token,
          'pubkey': pinHash,
          'id': sha256.convert(utf8.encode('$pinHash:$now:$token')).toString(),
          'sig': pinHash,
        };

        ws.add(jsonEncode(['EVENT', eventMap]));
      } catch (_) {}
    }
  }

  /// Escuta em relays Nostr pelo evento com a tag do PIN
  Future<void> _queryNostrPairingOffer(
    String pin,
    void Function(String token) onFound,
    List<WebSocket> relaySockets,
  ) async {
    final pinHash = sha256.convert(utf8.encode('connotes-pin-$pin')).toString();

    for (final url in NostrRelayTransportService.defaultRelays) {
      try {
        final ws = await WebSocket.connect(url).timeout(const Duration(seconds: 4));
        relaySockets.add(ws);

        ws.listen((data) {
          try {
            final list = jsonDecode(data.toString()) as List<dynamic>;
            if (list.length >= 3 && list[0] == 'EVENT') {
              final ev = list[2] as Map<String, dynamic>;
              final content = ev['content'] as String?;
              if (content != null && content.isNotEmpty) {
                onFound(content);
              }
            }
          } catch (_) {}
        });

        final subId = 'pair_${pinHash.substring(0, 8)}';
        final req = [
          'REQ',
          subId,
          {
            'kinds': [20004],
            '#d': [pinHash],
            'limit': 1,
          }
        ];
        ws.add(jsonEncode(req));
      } catch (_) {}
    }
  }
}
