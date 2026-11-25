import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import '../../models/ai_provider_models.dart';
import '../ai_service_bridge.dart';
import '../settings_service.dart';

/// Servico Hibrido Estagio 2: transcreve imagens limpas (preto no branco) de manuscrito
/// matematico em LaTeX puro usando o provedor multimodal configurado no conNotes
/// (Gemini Flash, OpenAI GPT-4o mini, Claude Haiku/Sonnet ou VLM local via Ollama).
class MathVisionAiService {
  MathVisionAiService._();
  static final MathVisionAiService instance = MathVisionAiService._();

  static const String _latexOcrSystemPrompt =
      'Voce e um motor OCR matematico de alta precisao. '
      'Transcreva EXATAMENTE a expressao matematica manuscrita ou impressa na imagem para LaTeX puro em uma unica linha.\n'
      'REGRAS ESTRITAS:\n'
      '1. Responda APENAS com o codigo LaTeX bruto da expressao. Nunca explique, nunca resolva, nunca comente.\n'
      '2. NAO use blocos ```latex```, ``` ou delimitadores \$, \$\$, \\[, \\(.\n'
      '3. Preserve fielmente simbolos manuscritos cursivos: integrais (\\int), diferenciais (dx, dy, \\frac{dy}{dx}, d^2 x), '
      'fracoes (\\frac{}{}), radicais (\\sqrt{}), modulos (|...|), potencias (^{}), inequacoes (<, >, \\le, \\ge), '
      'matrizes (\\begin{pmatrix}...\\end{pmatrix}) e multiplicacao (\\cdot).\n'
      '4. Nao invente termos nem complete calculos que nao estao desenhados na imagem.';

  /// Retorna true quando o recurso esta ativado nas configs de IA e ha provedor multimodal configurado.
  bool get isVisionAiAvailable {
    final settings = SettingsService.instance.settings;
    if (!settings.enableAiHandwritingOcr) return false;
    return AiServiceBridge.instance.getAvailableModels(settings).isNotEmpty;
  }

  /// Seleciona o modelo multimodal rapido preferido do usuario (flash / mini / haiku / local).
  AiModelDefinition? resolveFastVisionModel() {
    final settings = SettingsService.instance.settings;
    final available = AiServiceBridge.instance.getAvailableModels(settings);
    if (available.isEmpty) return null;

    // Prioriza modelos rápidos e econômicos para OCR matemático (evita 429/custo em modelos pesados como Argon).
    const fastPriorityIds = [
      'gemini-2.5-flash',
      'gemini-2.0-flash',
      'gemini-2.5-flash-lite',
      'gemini-2.0-flash-lite',
      'claude-3-5-haiku-latest',
      'gpt-4o-mini',
    ];
    for (final fastId in fastPriorityIds) {
      final match = available.where((m) => m.id == fastId);
      if (match.isNotEmpty) return match.first;
    }

    final cheapMatch = available.where((m) {
      final id = m.id.toLowerCase();
      return id.contains('flash-lite') ||
          id.contains('flash') ||
          id.contains('haiku') ||
          id.contains('mini');
    });
    if (cheapMatch.isNotEmpty) return cheapMatch.first;

    final preferredId = settings.activeAiModelId.trim().isNotEmpty
        ? settings.activeAiModelId.trim()
        : settings.selectedAiModelId.trim();

    final preferred = available.firstWhere(
      (m) => m.id == preferredId,
      orElse: () => available.first,
    );

    return AiServiceBridge.instance.resolveModelForTask(
      preferred,
      settings,
      isQuickTask: true,
    );
  }

  /// Envia imagem PNG (preto no branco) e retorna LaTeX puro sanitizado, ou null em caso de falha/timeout.
  Future<String?> transcribeImageToLatex(
    Uint8List pngBytes, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (pngBytes.isEmpty) return null;
    final model = resolveFastVisionModel();
    if (model == null) return null;

    try {
      final b64 = base64Encode(pngBytes);
      final buffer = StringBuffer();

      await Future(() async {
        await for (final chunk in AiServiceBridge.instance.streamPrompt(
          userPrompt: 'Transcreva exatamente a expressao matematica da imagem em LaTeX puro.',
          model: model,
          imageBase64: b64,
          customSystemPrompt: _latexOcrSystemPrompt,
          maxOutputTokens: 1024,
        )) {
          buffer.write(chunk);
        }
      }).timeout(timeout);

      return sanitizeLatexOutput(buffer.toString());
    } catch (_) {
      return null;
    }
  }

  /// Limpa delimitadores Markdown/KaTeX e filtra mensagens de erro da resposta do VLM.
  static String? sanitizeLatexOutput(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;

    // Remove blocos de codigo markdown (```latex ... ``` ou ``` ... ```)
    final fenceMatch = RegExp(
      r'^```(?:[a-zA-Z]*)\s*([\s\S]*?)\s*```$',
      multiLine: false,
    ).firstMatch(s);
    if (fenceMatch != null) {
      s = (fenceMatch.group(1) ?? '').trim();
    } else {
      s = s
          .replaceAll(RegExp(r'^```[a-zA-Z]*\s*'), '')
          .replaceAll(RegExp(r'\s*```$'), '')
          .trim();
    }

    // Rejeita mensagens de erro ou truncamento retornadas como texto pelo provedor de streaming
    final lower = s.toLowerCase();
    if (lower.startsWith('falha na conexão') ||
        lower.startsWith('o modelo') ||
        lower.contains('temporariamente indispon') ||
        lower.contains('status 404') ||
        lower.contains('status 429') ||
        lower.startsWith('erro no servidor') ||
        lower.startsWith('ollama não encontrado') ||
        lower.startsWith('erro ao conectar') ||
        lower.startsWith('chave api') ||
        lower.contains('limite de requisições') ||
        lower.contains('limite de requisicoes') ||
        lower.contains('rate limit') ||
        lower.contains('quota') ||
        lower.contains('resposta pausada pelo limite de tokens')) {
      return null;
    }

    // Remove delimitadores matematicos externos repetidamente
    while (true) {
      final t = s.trim();
      if (t.startsWith(r'$$') && t.endsWith(r'$$') && t.length >= 4) {
        s = t.substring(2, t.length - 2);
      } else if (t.startsWith(r'$') && t.endsWith(r'$') && t.length >= 2) {
        s = t.substring(1, t.length - 1);
      } else if (t.startsWith(r'\[') && t.endsWith(r'\]') && t.length >= 4) {
        s = t.substring(2, t.length - 2);
      } else if (t.startsWith(r'\(') && t.endsWith(r'\)') && t.length >= 4) {
        s = t.substring(2, t.length - 2);
      } else {
        break;
      }
    }

    s = s
        .replaceAll(r'\displaystyle', '')
        .replaceAll(r'\textstyle', '')
        .replaceAll(r'\limits', '')
        .replaceAll(r'\left(', '(')
        .replaceAll(r'\right)', ')')
        .replaceAll(r'\left[', '[')
        .replaceAll(r'\right]', ']')
        .replaceAll(r'\left|', '|')
        .replaceAll(r'\right|', '|')
        .replaceAll(r'\left\vert', r'\vert')
        .replaceAll(r'\right\vert', r'\vert')
        .replaceAll(r'\left.', '')
        .replaceAll(r'\right.', '')
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (s.isEmpty) return null;
    return s;
  }
}
