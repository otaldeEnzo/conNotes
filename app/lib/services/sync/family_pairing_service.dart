import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../../ffi/native_bridge.dart';
import 'family_sync_controller.dart';
import 'lan_transport_service.dart';
import 'nostr_relay_transport_service.dart';

/// Serviço de coordenação de pareamento multi-dispositivo (P2P LAN UDP + Nostr Relay Fallback)
class FamilyPairingService {
  static final FamilyPairingService instance = FamilyPairingService._internal();
  FamilyPairingService._internal();

  static const int pairingPort = 49183;
  static const int lanPort = 49182;

  RawDatagramSocket? _broadcasterSocket;
  ServerSocket? _broadcasterTcpServer;
  Timer? _broadcastTimer;
  bool _isBroadcasting = false;
  String? _activeBroadcastingPin;
  String? _activeBroadcastingToken;

  final List<WebSocket> _pairingRelaySockets = [];
  final StreamController<String> _onDevicePairedController = StreamController<String>.broadcast();
  final StreamController<String> _onPairingLockedController = StreamController<String>.broadcast();
  Stream<String> get onDevicePaired => _onDevicePairedController.stream;
  Stream<String> get onPairingLocked => _onPairingLockedController.stream;

  // Rate limiting contra força bruta de PIN (5 tentativas/IP, 10 globais)
  static const int _maxFailedAttemptsPerIp = 5;
  static const int _maxGlobalFailedAttempts = 10;
  final Map<String, int> _failedAttemptsByIp = {};
  int _totalFailedAttempts = 0;

  bool get isBroadcasting => _isBroadcasting;
  String? get activePin => _activeBroadcastingPin;

  bool _recordFailedAttempt(String ip) {
    final ipCount = (_failedAttemptsByIp[ip] ?? 0) + 1;
    _failedAttemptsByIp[ip] = ipCount;
    _totalFailedAttempts++;
    if (_totalFailedAttempts >= _maxGlobalFailedAttempts || ipCount >= _maxFailedAttemptsPerIp) {
      if (_totalFailedAttempts >= _maxGlobalFailedAttempts) {
        _onPairingLockedController.add('Muitas tentativas inválidas. Por segurança, o código foi encerrado. Gere um novo código.');
        unawaited(stopBroadcasting());
      }
      return true;
    }
    return false;
  }

  /// Inicia o anúncio contínuo do passaporte da família associado a um PIN de 6 dígitos
  Future<void> startBroadcastingPairingOffer({
    required String pin,
    required String familyToken,
  }) async {
    await stopBroadcasting();

    _isBroadcasting = true;
    _activeBroadcastingPin = pin;
    _activeBroadcastingToken = familyToken;
    _failedAttemptsByIp.clear();
    _totalFailedAttempts = 0;

    debugPrint('[FamilyPairingService] Iniciando anúncio do PIN: $pin');

    // 1. Socket UDP Broadcast na rede local
    try {
      try {
        _broadcasterSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          pairingPort,
          reuseAddress: true,
        );
      } catch (_) {
        _broadcasterSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          0,
          reuseAddress: true,
        );
      }
      _broadcasterSocket!.broadcastEnabled = true;
      _broadcasterSocket!.listen(_handleBroadcasterUdpEvent);

      _broadcastTimer = Timer.periodic(const Duration(milliseconds: 1000), (_) {
        _sendOfferPacket();
      });
      _sendOfferPacket();
    } catch (e) {
      debugPrint('[FamilyPairingService] Erro ao abrir socket de anúncio UDP: $e');
    }

    // 1.1 Servidor TCP direto para pareamento LAN sem depender de multicast/broadcast UDP
    try {
      _broadcasterTcpServer = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        pairingPort,
        shared: true,
      );
      _broadcasterTcpServer!.listen((client) {
        _handleBroadcasterTcpClient(client);
      });
    } catch (e) {
      debugPrint('[FamilyPairingService] Erro ao abrir socket TCP de pareamento: $e');
    }

    // 2. Anúncio em Relays Nostr públicos para pareamento cross-network
    _publishNostrPairingOffer(pin, familyToken);
  }

  String _generateRandomSaltHex() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  String? _sealPayloadWithPinInteroperable(String pin, String plaintext) {
    final bridge = ConnotesNativeBridge.instance;
    final saltHex = _generateRandomSaltHex();
    final pinKeyHex = bridge.derivePinKeyPbkdf2(pin, saltHex);
    final sealedCn1 = bridge.syncSealPacketCn1(pinKeyHex, plaintext);
    if (sealedCn1 == null) return null;
    return '$saltHex:$sealedCn1';
  }

  String? _openPayloadWithPinInteroperable(String pin, String packed) {
    final bridge = ConnotesNativeBridge.instance;
    final sepIdx = packed.indexOf(':');
    if (sepIdx <= 0 || sepIdx >= packed.length - 1) return null;
    final saltHex = packed.substring(0, sepIdx);
    final sealedPayload = packed.substring(sepIdx + 1);

    // 1. Tenta derivação PBKDF2-HMAC-SHA256 interoperável (CNPAIR_SEALED2 / CNPAIR_JOINED_SEALED)
    final pbkdf2KeyHex = bridge.derivePinKeyPbkdf2(pin, saltHex);
    var decrypted = bridge.syncOpenPacket(pbkdf2KeyHex, sealedPayload);
    if (decrypted != null && decrypted.isNotEmpty) {
      return decrypted;
    }

    // 2. Fallback de compatibilidade com Argon2id FFI legado
    final argonKeyHex = bridge.syncDerivePinKey(pin, saltHex);
    if (argonKeyHex != null) {
      decrypted = bridge.syncOpenPacket(argonKeyHex, sealedPayload);
      if (decrypted != null && decrypted.isNotEmpty) {
        return decrypted;
      }
    }

    return null;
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

    try {
      await _broadcasterTcpServer?.close();
    } catch (_) {}
    _broadcasterTcpServer = null;

    final socketsToClose = _pairingRelaySockets.toList();
    _pairingRelaySockets.clear();
    for (final ws in socketsToClose) {
      try {
        await ws.close();
      } catch (_) {}
    }
  }

  /// Envia pacote UDP de oferta com o token da família cifrado (fail-closed: nunca envia em texto plano)
  Future<void> _sendOfferPacket() async {
    if (_broadcasterSocket == null || _activeBroadcastingPin == null || _activeBroadcastingToken == null) {
      return;
    }

    final sealedPayload = _sealPayloadWithPinInteroperable(_activeBroadcastingPin!, _activeBroadcastingToken!);
    if (sealedPayload == null) {
      debugPrint('[FamilyPairingService] Falha ao selar oferta de pareamento; abortando envio UDP.');
      return;
    }
    final message = 'CNPAIR_SEALED2:$sealedPayload';
    final bytes = utf8.encode(message);

    final targets = await LanTransportService.getSubnetBroadcastAddresses();
    for (final addr in targets) {
      try {
        _broadcasterSocket?.send(bytes, addr, pairingPort);
        _broadcasterSocket?.send(bytes, addr, lanPort);
      } catch (_) {}
    }
  }

  void _processIncomingJoinMessage(String msg, String peerIp, void Function(String ack) sendAck) {
    final pin = _activeBroadcastingPin;
    if (pin == null) return;

    String? jsonStr;
    if (msg.startsWith('CNPAIR_JOINED_SEALED:')) {
      final packed = msg.substring('CNPAIR_JOINED_SEALED:'.length).trim();
      jsonStr = _openPayloadWithPinInteroperable(pin, packed);
      if (jsonStr == null) {
        _recordFailedAttempt(peerIp);
        return;
      }
    } else if (msg.startsWith('CNPAIR_JOINED:')) {
      final prefix = 'CNPAIR_JOINED:$pin:';
      if (!msg.startsWith(prefix)) {
        _recordFailedAttempt(peerIp);
        return;
      }
      jsonStr = msg.substring(prefix.length).trim();
    } else {
      return;
    }

    final memberData = jsonDecode(jsonStr) as Map<String, dynamic>;
    FamilySyncController.instance.addJoinedMember(memberData, peerIp);
    sendAck('CNPAIR_ACK:$pin');
    _onDevicePairedController.add(memberData['device_name'] as String? ?? 'Dispositivo');
    // Fecha imediatamente a janela de exposição após parear um dispositivo
    unawaited(stopBroadcasting());
  }

  void _handleBroadcasterUdpEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read || _broadcasterSocket == null) return;

    Datagram? datagram;
    while ((datagram = _broadcasterSocket!.receive()) != null) {
      try {
        final msg = utf8.decode(datagram!.data).trim();
        final peerIp = datagram.address.address;

        if (msg.startsWith('CNPAIR_REQ2:') || msg.startsWith('CNPAIR_REQ:')) {
          if (_activeBroadcastingPin == null || _activeBroadcastingToken == null) continue;
          if ((_failedAttemptsByIp[peerIp] ?? 0) >= _maxFailedAttemptsPerIp) continue;

          final reqBody = msg.startsWith('CNPAIR_REQ2:')
              ? msg.substring('CNPAIR_REQ2:'.length).trim()
              : msg.substring('CNPAIR_REQ:'.length).trim();
          final reqPin = reqBody.split(':').first.trim();

          if (ConnotesNativeBridge.constantTimeEquals(reqPin, _activeBroadcastingPin!)) {
            final sealedPayload = _sealPayloadWithPinInteroperable(_activeBroadcastingPin!, _activeBroadcastingToken!);
            if (sealedPayload == null) continue;
            final replyBytes = utf8.encode('CNPAIR_SEALED2:$sealedPayload');
            _broadcasterSocket!.send(replyBytes, datagram.address, datagram.port);
            _broadcasterSocket!.send(replyBytes, datagram.address, pairingPort);
          } else {
            _recordFailedAttempt(peerIp);
          }
        } else if (msg.startsWith('CNPAIR_JOINED_SEALED:') || msg.startsWith('CNPAIR_JOINED:')) {
          _processIncomingJoinMessage(msg, peerIp, (ack) {
            final ackBytes = utf8.encode(ack);
            _broadcasterSocket?.send(ackBytes, datagram!.address, datagram.port);
            _broadcasterSocket?.send(ackBytes, datagram!.address, pairingPort);
          });
        }
      } catch (_) {}
    }
  }

  void _handleBroadcasterTcpClient(Socket client) {
    final clientIp = client.remoteAddress.address;
    client.listen(
      (data) {
        try {
          final msg = utf8.decode(data).trim();
          if (msg.startsWith('CNPAIR_REQ2:') || msg.startsWith('CNPAIR_REQ:')) {
            if (_activeBroadcastingPin == null || _activeBroadcastingToken == null) return;
            if ((_failedAttemptsByIp[clientIp] ?? 0) >= _maxFailedAttemptsPerIp) return;

            final reqBody = msg.startsWith('CNPAIR_REQ2:')
                ? msg.substring('CNPAIR_REQ2:'.length).trim()
                : msg.substring('CNPAIR_REQ:'.length).trim();
            final reqPin = reqBody.split(':').first.trim();

            if (ConnotesNativeBridge.constantTimeEquals(reqPin, _activeBroadcastingPin!)) {
              final sealedPayload = _sealPayloadWithPinInteroperable(_activeBroadcastingPin!, _activeBroadcastingToken!);
              if (sealedPayload == null) return;
              client.add(utf8.encode('CNPAIR_SEALED2:$sealedPayload\n'));
              client.flush();
            } else {
              _recordFailedAttempt(clientIp);
            }
          } else if (msg.startsWith('CNPAIR_JOINED_SEALED:') || msg.startsWith('CNPAIR_JOINED:')) {
            _processIncomingJoinMessage(msg, clientIp, (ack) {
              client.add(utf8.encode('$ack\n'));
              client.flush();
            });
          }
        } catch (_) {}
      },
      onError: (_) => client.destroy(),
      onDone: () => client.destroy(),
    );
  }

  String? _extractTokenFromOfferMessage(String msg, String cleanPin) {
    final trimmed = msg.trim();
    if (trimmed.startsWith('CNPAIR_SEALED2:')) {
      final packed = trimmed.substring('CNPAIR_SEALED2:'.length).trim();
      return _openPayloadWithPinInteroperable(cleanPin, packed);
    }
    if (trimmed.startsWith('CNPAIR_SEALED:')) {
      final packed = trimmed.substring('CNPAIR_SEALED:'.length).trim();
      return _openPayloadWithPinInteroperable(cleanPin, packed);
    }
    // Fail-closed: ofertas em texto plano (CNPAIR_OFFER:) não são mais aceitas
    return null;
  }

  /// Conecta a uma família existente usando o PIN de 6 dígitos digitado pelo usuário
  Future<bool> connectWithPin({
    required String pin,
    String? deviceName,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final completer = Completer<String?>();
    InternetAddress? founderAddress;
    RawDatagramSocket? clientSocket;
    Timer? probeTimer;
    final List<WebSocket> relaySockets = [];

    final cleanPin = pin.trim();

    // 1. Escuta UDP local (tenta bind na porta de pareamento para receber broadcasts do PC e respostas diretas)
    try {
      try {
        clientSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          pairingPort,
          reuseAddress: true,
        );
      } catch (_) {
        clientSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          0,
          reuseAddress: true,
        );
      }
      clientSocket.broadcastEnabled = true;

      clientSocket.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? d;
        while ((d = clientSocket?.receive()) != null) {
          try {
            final msg = utf8.decode(d!.data);
            final token = _extractTokenFromOfferMessage(msg, cleanPin);
            if (token != null && token.isNotEmpty) {
              founderAddress = d.address;
              if (!completer.isCompleted) completer.complete(token);
            }
          } catch (_) {}
        }
      });

      final caps = ConnotesNativeBridge.instance.isSyncSymbolsAvailable ? 'rust' : 'dart';
      final probeBytes = utf8.encode('CNPAIR_REQ2:$cleanPin:$caps\n');
      Future<void> sendProbes() async {
        final targets = await LanTransportService.getSubnetBroadcastAddresses();
        for (final addr in targets) {
          try {
            clientSocket?.send(probeBytes, addr, pairingPort);
            clientSocket?.send(probeBytes, addr, lanPort);
          } catch (_) {}
        }
      }

      // Varredura TCP paralela na sub-rede local em lotes (evita exaustão de file descriptors no Android)
      Future<void> probeSubnetTcp() async {
        final targets = await LanTransportService.getSubnetBroadcastAddresses();
        final subnetPrefixes = <String>{};
        for (final addr in targets) {
          final parts = addr.address.split('.');
          if (parts.length == 4 && parts[3] == '255') {
            if (parts[0] == '255' || parts[0] == '127' || parts[0] == '0') continue;
            subnetPrefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
          }
        }
        try {
          final ifaces = await NetworkInterface.list(
            type: InternetAddressType.IPv4,
            includeLoopback: false,
          );
          for (final iface in ifaces) {
            for (final addr in iface.addresses) {
              final parts = addr.address.split('.');
              if (parts.length == 4 && parts[0] != '127' && parts[0] != '0') {
                subnetPrefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
              }
            }
          }
        } catch (_) {}

        for (final prefix in subnetPrefixes) {
          const batchSize = 32;
          for (int start = 1; start <= 254; start += batchSize) {
            if (completer.isCompleted) return;
            final batchFutures = <Future<void>>[];
            final end = (start + batchSize - 1).clamp(1, 254);
            for (int i = start; i <= end; i++) {
              final host = '$prefix.$i';
              batchFutures.add(() async {
                try {
                  final s = await Socket.connect(host, pairingPort, timeout: const Duration(milliseconds: 400));
                  s.add(utf8.encode('CNPAIR_REQ2:$cleanPin:$caps\n'));
                  await s.flush();
                  final buffer = StringBuffer();
                  s.listen((respData) {
                    try {
                      buffer.write(utf8.decode(respData));
                      final fullText = buffer.toString();
                      final token = _extractTokenFromOfferMessage(fullText, cleanPin);
                      if (token != null && token.isNotEmpty) {
                        founderAddress = s.remoteAddress;
                        if (!completer.isCompleted) completer.complete(token);
                        s.destroy();
                      }
                    } catch (_) {}
                  }, onError: (_) => s.destroy(), onDone: () => s.destroy());
                } catch (_) {}
              }());
            }
            await Future.wait(batchFutures);
          }
        }
      }

      probeTimer = Timer.periodic(const Duration(milliseconds: 800), (_) {
        sendProbes();
      });
      sendProbes();
      probeSubnetTcp();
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
    final success = await FamilySyncController.instance.importFamilyToken(
      token,
      deviceName: deviceName,
    );

    // Envia confirmação de entrada direta para o fundador via conexão TCP dedicada
    if (success && founderAddress != null) {
      final myMember = FamilySyncController.instance.currentDeviceMemberMap;
      if (myMember != null) {
        final passportMembers = (FamilySyncController.instance.passportData?['members'] as List<dynamic>? ?? [])
            .map((m) => Map<String, dynamic>.from(m as Map))
            .toList();
        final myDeviceId = FamilySyncController.instance.deviceId;
        final founderMember = passportMembers.firstWhere(
          (m) => m['device_id'] != myDeviceId,
          orElse: () => passportMembers.isNotEmpty ? passportMembers.first : <String, dynamic>{},
        );
        final founderId = founderMember['device_id'] as String? ?? 'founder_host';
        final founderName = founderMember['device_name'] as String? ?? 'Dispositivo Pareado';
        final founderFormFactor = founderMember['form_factor'] as String? ?? 'desktop';
        final founderTcpPort = (founderMember['tcp_port'] as num?)?.toInt() ?? LanTransportService.defaultPort;

        final memberJson = jsonEncode(myMember);
        final sealedJoin = _sealPayloadWithPinInteroperable(cleanPin, memberJson);
        if (sealedJoin == null) {
          debugPrint('[FamilyPairingService] Falha ao selar CNPAIR_JOINED_SEALED.');
          return success;
        }
        final joinMsg = 'CNPAIR_JOINED_SEALED:$sealedJoin\n';
        final joinBytes = Uint8List.fromList(utf8.encode(joinMsg));

        try {
          final socket = await Socket.connect(
            founderAddress!,
            pairingPort,
            timeout: const Duration(seconds: 4),
          );
          socket.add(joinBytes);
          await socket.flush();
          await socket.close();
        } catch (_) {
          try {
            final socket = await Socket.connect(
              founderAddress!,
              founderTcpPort,
              timeout: const Duration(seconds: 4),
            );
            final lengthBytes = ByteData(4)..setUint32(0, joinBytes.length, Endian.big);
            socket.add(lengthBytes.buffer.asUint8List());
            socket.add(joinBytes);
            await socket.flush();
            await socket.close();
          } catch (e) {
            debugPrint('[FamilyPairingService] Erro ao conectar TCP com fundador ($founderAddress:$founderTcpPort): $e');
          }
        }

        // Registra o host fundador no LAN transport com o ID real do passaporte
        FamilySyncController.instance.transport.lanTransport.registerDirectPeer(
          id: founderId,
          name: founderName,
          formFactor: founderFormFactor,
          ip: founderAddress!.address,
          tcpPort: founderTcpPort,
        );

        // Dispara sincronização inicial de todas as notas
        FamilySyncController.instance.syncAllNotesWithFamily();
      }
    }

    return success;
  }

  static String _computePairingTag(String pin, int bucket) {
    return sha256.convert(utf8.encode('connotes-pin-v2-$bucket-$pin')).toString();
  }

  /// Publica a oferta efêmera (kind: 20004, expiração 5 min) em relays Nostr com assinatura Schnorr válida
  Future<void> _publishNostrPairingOffer(String pin, String token) async {
    final sealedContent = _sealPayloadWithPinInteroperable(pin, token);
    if (sealedContent == null) return;

    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final bucket = now ~/ 600; // Janela UTC de 10 minutos
    final pinTag = _computePairingTag(pin, bucket);
    final pinSeed = sha256.convert(utf8.encode('connotes-pin-seed-v2-$bucket-$pin')).toString();

    final tags = [
      ['d', pinTag],
      ['t', pinTag],
      ['expiration', (now + 300).toString()],
    ];

    const int ephemeralKind = 20004;
    final preSerialized = jsonEncode([0, pinSeed, now, ephemeralKind, tags, sealedContent]);
    final tempId = sha256.convert(utf8.encode(preSerialized)).toString();
    final firstSign = ConnotesNativeBridge.instance.syncNostrSignEvent(pinSeed, tempId);
    final pubkey = firstSign?['pubkey_hex'] ?? firstSign?['pubkey'];
    if (pubkey == null || pubkey.isEmpty) {
      debugPrint('[FamilyPairingService] Schnorr FFI indisponível; pulando oferta Nostr efêmera.');
      return;
    }

    final serialized = jsonEncode([0, pubkey, now, ephemeralKind, tags, sealedContent]);
    final eventId = sha256.convert(utf8.encode(serialized)).toString();
    final finalSign = ConnotesNativeBridge.instance.syncNostrSignEvent(pinSeed, eventId);
    final sig = finalSign?['sig_hex'] ?? finalSign?['sig'];
    if (sig == null || sig.isEmpty) return;

    final eventMap = {
      'kind': ephemeralKind,
      'created_at': now,
      'tags': tags,
      'content': sealedContent,
      'pubkey': pubkey,
      'id': eventId,
      'sig': sig,
    };

    final payload = jsonEncode(['EVENT', eventMap]);
    for (final url in NostrRelayTransportService.defaultRelays) {
      try {
        final ws = await WebSocket.connect(url).timeout(const Duration(seconds: 4));
        _pairingRelaySockets.add(ws);
        ws.add(payload);
      } catch (_) {}
    }
  }

  /// Escuta em relays Nostr pelo evento efêmero nas janelas UTC atual e anterior (10 min cada)
  Future<void> _queryNostrPairingOffer(
    String pin,
    void Function(String token) onFound,
    List<WebSocket> relaySockets,
  ) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final bucket = now ~/ 600;
    final tagsToQuery = [
      _computePairingTag(pin, bucket),
      _computePairingTag(pin, bucket - 1),
    ];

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
                final decrypted = _openPayloadWithPinInteroperable(pin, content);
                if (decrypted != null && decrypted.isNotEmpty) {
                  onFound(decrypted);
                }
              }
            }
          } catch (_) {}
        });

        final subId = 'pair_${tagsToQuery.first.substring(0, 8)}';
        final req = [
          'REQ',
          subId,
          {
            'kinds': [20004],
            '#d': tagsToQuery,
            'limit': 5,
          },
          {
            'kinds': [20004],
            '#t': tagsToQuery,
            'limit': 5,
          }
        ];
        ws.add(jsonEncode(req));
      } catch (_) {}
    }
  }
}
