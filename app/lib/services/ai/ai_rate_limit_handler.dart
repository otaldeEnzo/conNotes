import 'dart:math' as math;
import '../../models/ai_provider_models.dart';
import '../../widgets/settings_models.dart';
import 'ai_model_discovery_service.dart';

/// Gerenciador de resiliência contra limites de taxa (HTTP 429 / 503) e seleção automática de fallback.
class AiRateLimitHandler {
  static final AiRateLimitHandler instance = AiRateLimitHandler._();
  AiRateLimitHandler._();

  final math.Random _rng = math.Random();
  final Map<String, DateTime> _cooldownUntilByModelId = {};

  /// Marca um modelo como temporariamente em cooldown devido a HTTP 429.
  void markRateLimited(String modelId, {int retryAfterSeconds = 20}) {
    _cooldownUntilByModelId[modelId] =
        DateTime.now().add(Duration(seconds: retryAfterSeconds));
  }

  /// Verifica se o modelo está em cooldown de rate limit.
  bool isRateLimited(String modelId) {
    final until = _cooldownUntilByModelId[modelId];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _cooldownUntilByModelId.remove(modelId);
      return false;
    }
    return true;
  }

  /// Calcula o tempo de espera com backoff exponencial + jitter.
  Duration computeBackoff(int attempt, {int? retryAfterHeaderSeconds}) {
    if (retryAfterHeaderSeconds != null && retryAfterHeaderSeconds > 0) {
      return Duration(seconds: retryAfterHeaderSeconds.clamp(1, 30));
    }
    final baseMs = 900 * (1 << attempt.clamp(0, 4));
    final jitterMs = _rng.nextInt(400);
    return Duration(milliseconds: baseMs + jitterMs);
  }

  /// Seleciona automaticamente um modelo alternativo disponível caso o atual atinja 429/quota.
  AiModelDefinition? selectFallbackModel(
    AiModelDefinition current,
    AppSettingsState settings,
  ) {
    final available = AiModelDiscoveryService.instance.getMergedModels(settings);
    // 1. Tenta outro modelo do mesmo provedor que não esteja em cooldown (ex: Pro -> Flash)
    for (final candidate in available) {
      if (candidate.id != current.id &&
          candidate.provider == current.provider &&
          !isRateLimited(candidate.id)) {
        return candidate;
      }
    }
    // 2. Tenta qualquer outro provedor configurado pelo usuário (incluindo Ollama local)
    for (final candidate in available) {
      if (candidate.id != current.id && !isRateLimited(candidate.id)) {
        return candidate;
      }
    }
    return null;
  }
}
