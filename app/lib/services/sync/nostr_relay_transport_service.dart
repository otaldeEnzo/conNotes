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
  String? _previousDailyChannel;
  String? _cachedPubkeyChannel;
  String? _cachedChannelPubkeyHex;
  final Set<String> _seenEventIds = {};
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
    final yesterdayUtc = nowUtc.subtract(const Duration(days: 1));
    final dateStr = _formatDateUtc(nowUtc);
    final yesterdayStr = _formatDateUtc(yesterdayUtc);
    _currentDailyChannel = channelDeriver(familyKeyHex, dateStr);
    _previousDailyChannel = channelDeriver(familyKeyHex, yesterdayStr);

    await _connectAllRelays();

    // Rotação automática de canal às 00:00 UTC (mantém ontem + hoje durante a virada)
    _dailyChannelTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      final todayUtc = DateTime.now().toUtc();
      final todayStr = _formatDateUtc(todayUtc);
      final prevStr = _formatDateUtc(todayUtc.subtract(const Duration(days: 1)));
      final key = _familyKeyHex ?? familyKeyHex;
      final newChannel = channelDeriver(key, todayStr);
      final newPrevChannel = channelDeriver(key, prevStr);
      if (newChannel != _currentDailyChannel || newPrevChannel != _previousDailyChannel) {
        _currentDailyChannel = newChannel;
        _previousDailyChannel = newPrevChannel;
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
    final sigHex = finalSign?['sig_hex'] ?? finalSign?['sig'];
    if (sigHex == null || sigHex.isEmpty) {
      debugPrint('[NostrRelayTransportService] Assinatura Schnorr indisponível (sem FFI). Pulando publicação Nostr.');
      return false;
    }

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
      if (socket.readyState != WebSocket.open) continue;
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

  String _formatDateUtc(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  void _subscribeRelay(WebSocket socket) {
    if (_currentDailyChannel == null || socket.readyState != WebSocket.open) return;

    final channels = <String>[
      _currentDailyChannel!,
      if (_previousDailyChannel != null && _previousDailyChannel != _currentDailyChannel)
        _previousDailyChannel!,
    ];

    final subscriptionMessage = jsonEncode([
      'REQ',
      'connotes-sync',
      {
        'kinds': [1],
        '#t': channels,
        'limit': 500,
      }
    ]);

    try {
      socket.add(subscriptionMessage);
    } catch (_) {}
  }

  /// Reconecta relays caídos e reenvia `REQ` para puxar eventos já armazenados no canal.
  Future<void> refreshSubscriptions() async {
    if (!_isStarted) return;
    if (_activeSockets.length < _relayUrls.length) {
      await _connectAllRelays();
    }
    _resubscribeAll();
  }

  void _resubscribeAll() {
    final closeMsg = jsonEncode(['CLOSE', 'connotes-sync']);
    for (final socket in _activeSockets.values) {
      if (socket.readyState != WebSocket.open) continue;
      try {
        socket.add(closeMsg);
      } catch (_) {}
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
        final eventId = event['id'] as String?;
        if (eventId != null && eventId.isNotEmpty) {
          if (!_seenEventIds.add(eventId)) return;
          if (_seenEventIds.length > 4000) {
            final toDrop = _seenEventIds.take(2000).toList(growable: false);
            _seenEventIds.removeAll(toDrop);
          }
        }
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
    _previousDailyChannel = null;
    _seenEventIds.clear();
    _isConnected = false;

    for (final socket in socketsToClose) {
      try {
        await socket.close();
      } catch (_) {}
    }
  }
}
