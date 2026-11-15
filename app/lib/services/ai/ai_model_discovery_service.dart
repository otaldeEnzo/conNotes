import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../models/ai_provider_models.dart';
import '../../widgets/settings_models.dart';

/// Serviço de descoberta dinâmica de modelos de IA a partir das APIs configuradas.
class AiModelDiscoveryService {
  static final AiModelDiscoveryService instance = AiModelDiscoveryService._();
  AiModelDiscoveryService._();

  final List<AiModelDefinition> _discoveredModels = [];
  DateTime? _lastFetchAt;
  bool _isFetching = false;

  static const Duration _cacheTtl = Duration(minutes: 15);
  static const Duration _requestTimeout = Duration(seconds: 5);

  List<AiModelDefinition> get discoveredModels =>
      List.unmodifiable(_discoveredModels);

  /// Retorna todos os modelos disponíveis (estáticos + descobertos) para as chaves ativas.
  List<AiModelDefinition> getMergedModels(AppSettingsState settings) {
    final staticIds = AiModelDefinition.allModels.map((m) => m.id).toSet();
    final combined = <AiModelDefinition>[
      ...AiModelDefinition.allModels,
      ..._discoveredModels.where((m) => !staticIds.contains(m.id)),
    ];

    final filtered = combined.where((model) {
      switch (model.provider) {
        case AiProviderType.gemini:
          return settings.enableGemini &&
              settings.geminiApiKey.trim().startsWith('AIzaSy') &&
              settings.geminiApiKey.trim().length > 20;
        case AiProviderType.openAi:
          return settings.enableOpenAi &&
              settings.openAiApiKey.trim().startsWith('sk-') &&
              settings.openAiApiKey.trim().length > 20;
        case AiProviderType.claude:
          return settings.enableClaude &&
              settings.claudeApiKey.trim().startsWith('sk-ant-') &&
              settings.claudeApiKey.trim().length > 20;
        case AiProviderType.ollama:
          final url = settings.ollamaEndpointUrl.trim();
          return settings.enableOllama &&
              (url.startsWith('http://') || url.startsWith('https://'));
      }
    }).toList();

    filtered.sort((a, b) => _extractVersionScore(b.id).compareTo(_extractVersionScore(a.id)));
    return filtered;
  }

  static double _extractVersionScore(String id) {
    final match = RegExp(r'(\d+)(?:\.(\d+))?').firstMatch(id);
    if (match == null) return 0.0;
    final major = int.tryParse(match.group(1) ?? '0') ?? 0;
    final minor = int.tryParse(match.group(2) ?? '0') ?? 0;
    return major + (minor / 100.0);
  }

  /// Resolve um modelo pelo ID buscando na lista estática e nos descobertos.
  AiModelDefinition? resolveById(String id) {
    if (id.trim().isEmpty) return null;
    for (final m in AiModelDefinition.allModels) {
      if (m.id == id) return m;
    }
    for (final m in _discoveredModels) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Atualiza a lista de modelos consultando as APIs habilitadas (com cache).
  Future<List<AiModelDefinition>> refreshModels(
    AppSettingsState settings, {
    bool force = false,
  }) async {
    if (_isFetching) return _discoveredModels;
    if (!force &&
        _lastFetchAt != null &&
        DateTime.now().difference(_lastFetchAt!) < _cacheTtl &&
        _discoveredModels.isNotEmpty) {
      return _discoveredModels;
    }

    _isFetching = true;
    try {
      final futures = <Future<List<AiModelDefinition>>>[];

      if (settings.enableGemini &&
          settings.geminiApiKey.trim().startsWith('AIzaSy')) {
        futures.add(_fetchGeminiModels(settings.geminiApiKey.trim()));
      }
      if (settings.enableOpenAi &&
          settings.openAiApiKey.trim().startsWith('sk-')) {
        futures.add(_fetchOpenAiModels(settings.openAiApiKey.trim()));
      }
      if (settings.enableClaude &&
          settings.claudeApiKey.trim().startsWith('sk-ant-')) {
        futures.add(_fetchClaudeModels(settings.claudeApiKey.trim()));
      }
      if (settings.enableOllama &&
          settings.ollamaEndpointUrl.trim().startsWith('http')) {
        futures.add(_fetchOllamaModels(settings.ollamaEndpointUrl.trim()));
      }

      if (futures.isEmpty) return _discoveredModels;

      final results = await Future.wait(futures);
      final fresh = results.expand((list) => list).toList();
      if (fresh.isNotEmpty) {
        _discoveredModels
          ..clear()
          ..addAll(fresh);
        _lastFetchAt = DateTime.now();
      }
    } catch (e) {
      debugPrint('[AiModelDiscoveryService] Erro ao descobrir modelos: $e');
    } finally {
      _isFetching = false;
    }

    return _discoveredModels;
  }

  Future<List<AiModelDefinition>> _fetchGeminiModels(String apiKey) async {
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models?key=$apiKey',
      );
      final res = await http.get(uri).timeout(_requestTimeout);
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final models = data['models'] as List<dynamic>? ?? [];
      final out = <AiModelDefinition>[];
      for (final item in models) {
        final map = item as Map<String, dynamic>;
        final rawName = map['name'] as String? ?? '';
        final id = rawName.replaceFirst('models/', '');
        final methods = (map['supportedGenerationMethods'] as List<dynamic>?)
                ?.cast<String>() ??
            [];
        if (!methods.contains('generateContent') || !id.contains('gemini')) {
          continue;
        }
        final lowerId = id.toLowerCase();
        if (lowerId.contains('-tts') ||
            lowerId.contains('-image') ||
            lowerId.contains('nano-banana') ||
            lowerId.contains('customtools') ||
            lowerId.contains('robotics') ||
            lowerId.contains('computer-use') ||
            lowerId.endsWith('-latest')) {
          continue;
        }
        out.add(AiModelDefinition(
          id: id,
          displayName: map['displayName'] as String? ?? id,
          provider: AiProviderType.gemini,
          description:
              map['description'] as String? ?? 'Modelo Gemini descoberto via API.',
          badge: 'Novo',
          contextWindow: '${((map['inputTokenLimit'] as int? ?? 128000) ~/ 1000)}k',
        ));
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<List<AiModelDefinition>> _fetchOpenAiModels(String apiKey) async {
    try {
      final uri = Uri.parse('https://api.openai.com/v1/models');
      final res = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $apiKey'},
      ).timeout(_requestTimeout);
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final models = data['data'] as List<dynamic>? ?? [];
      final out = <AiModelDefinition>[];
      for (final item in models) {
        final map = item as Map<String, dynamic>;
        final id = map['id'] as String? ?? '';
        final lowerId = id.toLowerCase();
        if (!(id.startsWith('gpt-') ||
                id.startsWith('o1') ||
                id.startsWith('o3') ||
                id.startsWith('o4')) ||
            lowerId.contains('realtime') ||
            lowerId.contains('audio') ||
            lowerId.contains('transcribe') ||
            lowerId.contains('tts')) {
          continue;
        }
        out.add(AiModelDefinition(
          id: id,
          displayName: id,
          provider: AiProviderType.openAi,
          description: 'Modelo OpenAI descoberto via API.',
          badge: 'Novo',
        ));
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<List<AiModelDefinition>> _fetchClaudeModels(String apiKey) async {
    try {
      final uri = Uri.parse('https://api.anthropic.com/v1/models');
      final res = await http.get(
        uri,
        headers: {
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
        },
      ).timeout(_requestTimeout);
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final models = data['data'] as List<dynamic>? ?? [];
      return models.map((item) {
        final map = item as Map<String, dynamic>;
        final id = map['id'] as String? ?? '';
        return AiModelDefinition(
          id: id,
          displayName: map['display_name'] as String? ?? id,
          provider: AiProviderType.claude,
          description: 'Modelo Anthropic Claude descoberto via API.',
          badge: 'Novo',
          contextWindow: '200k',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<AiModelDefinition>> _fetchOllamaModels(String endpointUrl) async {
    try {
      final base = endpointUrl.endsWith('/')
          ? endpointUrl.substring(0, endpointUrl.length - 1)
          : endpointUrl;
      final uri = Uri.parse('$base/api/tags');
      final res = await http.get(uri).timeout(_requestTimeout);
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final models = data['models'] as List<dynamic>? ?? [];
      return models.map((item) {
        final map = item as Map<String, dynamic>;
        final name = map['name'] as String? ?? '';
        return AiModelDefinition(
          id: name,
          displayName: name,
          provider: AiProviderType.ollama,
          description: 'Modelo local Ollama descoberto automaticamente.',
          badge: 'Local',
          isLocal: true,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }
}
