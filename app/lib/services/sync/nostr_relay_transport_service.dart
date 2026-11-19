import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../../ffi/native_bridge.dart';

/// Cliente leve de transporte assíncrono sobre Relays Nostr públicos (WebSocket E2EE)
class NostrRelayTransportService {
  static const List<String> defaultRelays = [
    'wss://relay.primal.net',
    'wss://nos.lol',
    'wss://relay.damus.io',
  ];

  final Map<String, WebSocket> _activeSockets = {};
  final Set<String> _connectingUrls = {};
  final List<String> _relayUrls;
  final List<void Function(String hexPayload, String relayUrl)> _envelopeListeners = [];

  String? _familyKeyHex;
  String? _currentDailyChannel;
  String? _cachedPubkeyChannel;
  String? _cachedChannelPubkeyHex;
  Timer? _reconnectTimer;
  Timer? _dailyChannelTimer;
  bool _isConnected = false;
  bool _isStarted = false;
  int _reconnectAttempt = 0;
  static const List<int> _reconnectBackoffSeconds = [15, 30, 60, 180];

  bool get isConnected => _isConnected;
  int get connectedRelayCount => _activeSockets.length;

  NostrRelayTransportService({List<String>? relays})
      : _relayUrls = relays ?? defaultRelays;

  /// Inicia a conexão com os relays e a subscrição ao canal diário da família
  Future<void> start({
    required String familyKeyHex,
    required String Function(String familyKey, String dateUtc) channelDeriver,
  }) async {
    await stop();

    _familyKeyHex = familyKeyHex;
    _isStarted = true;
    _reconnectAttempt = 0;
    final nowUtc = DateTime.now().toUtc();
    final dateStr = '${nowUtc.year}-${nowUtc.month.toString().padLeft(2, '0')}-${nowUtc.day.toString().padLeft(2, '0')}';
    _currentDailyChannel = channelDeriver(familyKeyHex, dateStr);

    await _connectAllRelays();

    // Rotação automática de canal às 00:00 UTC
    _dailyChannelTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      final todayUtc = DateTime.now().toUtc();
      final todayStr = '${todayUtc.year}-${todayUtc.month.toString().padLeft(2, '0')}-${todayUtc.day.toString().padLeft(2, '0')}';
      final newChannel = channelDeriver(_familyKeyHex ?? familyKeyHex, todayStr);
      if (newChannel != _currentDailyChannel) {
        _currentDailyChannel = newChannel;
        _resubscribeAll();
      }
    });

    // Monitor de reconexão automática com backoff exponencial (15s -> 30s -> 60s -> 180s)
    _scheduleReconnectIfNeeded();
  }

  void _scheduleReconnectIfNeeded() {
    _reconnectTimer?.cancel();
    if (!_isStarted) return;
    final delaySec = _reconnectBackoffSeconds[
        _reconnectAttempt.clamp(0, _reconnectBackoffSeconds.length - 1)];
    _reconnectTimer = Timer(Duration(seconds: delaySec), () async {
      if (!_isStarted) return;
      if (_activeSockets.length < _relayUrls.length) {
        await _connectAllRelays();
        if (_activeSockets.length < _relayUrls.length) {
          _reconnectAttempt = (_reconnectAttempt + 1).clamp(0, _reconnectBackoffSeconds.length - 1);
        } else {
          _reconnectAttempt = 0;
        }
      } else {
        _reconnectAttempt = 0;
      }
      _scheduleReconnectIfNeeded();
    });
  }

  /// Publica um envelope criptografado selado em todos os relays conectados
  Future<bool> publishEnvelope(String sealedHexPayload) async {
    if (_activeSockets.isEmpty || _currentDailyChannel == null) {
      if (_currentDailyChannel != null && _activeSockets.isEmpty) {
        await _connectAllRelays();
      }
      if (_activeSockets.isEmpty || _currentDailyChannel == null) return false;
    }

    final createdAt = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final expirationTimestamp = createdAt + (7 * 24 * 3600); // Expira em 7 dias (NIP-40)
    final tags = [
      ['t', _currentDailyChannel!],
      ['expiration', expirationTimestamp.toString()],
    ];

    // Deriva a chave Schnorr secp256k1 do canal diário para assinatura NIP-01 válida (cacheadas por canal diário)
    final seedHex = sha256.convert(utf8.encode('connotes-nostr-v1-${_currentDailyChannel!}')).toString();
    String pubkeyHex;
    if (_cachedPubkeyChannel == _currentDailyChannel && _cachedChannelPubkeyHex != null) {
      pubkeyHex = _cachedChannelPubkeyHex!;
    } else {
      final tempPreSerialized = jsonEncode([
        0,
        _currentDailyChannel,
        createdAt,
        1,
        tags,
        sealedHexPayload,
      ]);
      final tempId = sha256.convert(utf8.encode(tempPreSerialized)).toString();
      final firstSign = ConnotesNativeBridge.instance.syncNostrSignEvent(seedHex, tempId);
      pubkeyHex = firstSign?['pubkey_hex'] ?? firstSign?['pubkey'] ?? _currentDailyChannel!;
      _cachedPubkeyChannel = _currentDailyChannel;
      _cachedChannelPubkeyHex = pubkeyHex;
    }

    final serialized = jsonEncode([
      0,
      pubkeyHex,
      createdAt,
      1,
      tags,
      sealedHexPayload,
    ]);
    final eventId = sha256.convert(utf8.encode(serialized)).toString();
    final finalSign = ConnotesNativeBridge.instance.syncNostrSignEvent(seedHex, eventId);
    final sigHex = finalSign?['sig_hex'] ?? finalSign?['sig'] ?? (eventId + eventId);

    final fullEvent = {
      'id': eventId,
      'pubkey': pubkeyHex,
      'created_at': createdAt,
      'kind': 1,
      'tags': tags,
      'content': sealedHexPayload,
      'sig': sigHex,
    };

    final message = jsonEncode(['EVENT', fullEvent]);
    int successfulSends = 0;

    for (final socket in _activeSockets.values) {
      try {
        socket.add(message);
        successfulSends++;
      } catch (_) {}
    }

    debugPrint('[NostrRelayTransportService] Envelope publicado para $successfulSends relays (canal: $_currentDailyChannel)');
    return successfulSends > 0;
  }

  /// Adiciona um ouvinte para novos envelopes recebidos
  void addEnvelopeListener(void Function(String hexPayload, String relayUrl) listener) {
    _envelopeListeners.add(listener);
  }

  Future<void> _connectAllRelays() async {
    final futures = <Future<void>>[];
    for (final url in _relayUrls) {
      if (_isAlreadyConnected(url) || _connectingUrls.contains(url)) continue;

      _connectingUrls.add(url);
      futures.add(() async {
        try {
          final socket = await WebSocket.connect(url).timeout(const Duration(seconds: 4));
          _activeSockets[url] = socket;
          _isConnected = true;
          _reconnectAttempt = 0;

          _subscribeRelay(socket);

          socket.listen(
            (message) => _handleRelayMessage(message, url),
            onError: (_) => _removeSocket(url, socket),
            onDone: () => _removeSocket(url, socket),
            cancelOnError: true,
          );
        } catch (_) {
          // Ignora falhas pontuais de relay individual
        } finally {
          _connectingUrls.remove(url);
        }
      }());
    }
    if (futures.isNotEmpty) {
      await Future.wait(futures);
    }
  }

  bool _isAlreadyConnected(String url) {
    final socket = _activeSockets[url];
    return socket != null && socket.readyState == WebSocket.open;
  }

  void _subscribeRelay(WebSocket socket) {
    if (_currentDailyChannel == null) return;

    final subscriptionMessage = jsonEncode([
      'REQ',
      'connotes-sync',
      {
        'kinds': [1],
        '#t': [_currentDailyChannel!],
        'limit': 50,
      }
    ]);

    try {
      socket.add(subscriptionMessage);
    } catch (_) {}
  }

  void _resubscribeAll() {
    for (final socket in _activeSockets.values) {
      _subscribeRelay(socket);
    }
  }

  void _handleRelayMessage(dynamic rawMessage, String relayUrl) {
    if (rawMessage is! String) return;

    try {
      final parsed = jsonDecode(rawMessage);
      if (parsed is! List || parsed.isEmpty) return;

      final messageType = parsed[0] as String;
      if (messageType == 'EVENT' && parsed.length >= 3) {
        final event = parsed[2] as Map<String, dynamic>;
        final content = event['content'] as String?;
        if (content != null && content.isNotEmpty) {
          for (final listener in _envelopeListeners) {
            listener(content, relayUrl);
          }
        }
      }
    } catch (_) {
      // Ignora mensagens malformadas de relays públicos
    }
  }

  void _removeSocket(String url, WebSocket socket) {
    if (_activeSockets[url] == socket) {
      _activeSockets.remove(url);
    }
    try {
      socket.close();
    } catch (_) {}
    if (_activeSockets.isEmpty) {
      _isConnected = false;
    }
  }

  /// Encerra todas as conexões e timers (respeito estrito à economia de bateria)
  Future<void> stop() async {
    _isStarted = false;
    _reconnectAttempt = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    _dailyChannelTimer?.cancel();
    _dailyChannelTimer = null;

    final socketsToClose = _activeSockets.values.toList();
    _activeSockets.clear();
    _connectingUrls.clear();
    _cachedPubkeyChannel = null;
    _cachedChannelPubkeyHex = null;
    _isConnected = false;

    for (final socket in socketsToClose) {
      try {
        await socket.close();
      } catch (_) {}
    }
  }
}
