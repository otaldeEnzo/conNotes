import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/ai_provider_models.dart';
import '../models/ai_message_model.dart';
import '../widgets/settings_models.dart';
import 'ai/ai_model_discovery_service.dart';
import 'ai/ai_rate_limit_handler.dart';
import 'settings_service.dart';
import 'sync/blob_cas_service.dart';

/// Ponte Unificada de IA Multi-Provedor com suporte a Streaming SSE e System Prompts STEM.
class AiServiceBridge {
  static final AiServiceBridge instance = AiServiceBridge._();
  AiServiceBridge._();

  static final http.Client _sharedHttpClient = http.Client();

  /// Constrói o System Prompt calibrado para ciências exatas e conversação natural humana
  String buildStemSystemPrompt(AppSettingsState settings, {String? scopeContext}) {
    final buffer = StringBuffer();
    buffer.writeln('Você é o assistente inteligente STEM do conNotes. Você ajuda o usuário de forma natural, humana, empática e direta ao ponto.');
    buffer.writeln('');
    buffer.writeln('DIRETRIZES DE COMPORTAMENTO:');
    buffer.writeln('1. Conversação Humana e Natural: Seja amigável, direto e objetivo. Evite respostas engessadas, robóticas ou prolixas.');
    buffer.writeln('2. Saudações e Conversas Simples: Se o usuário enviar ou escrever uma saudação ("Oi", "Olá", "Como vai?", etc.), responda com simpatia e prontidão para ajudar (ex: "Olá! Tudo bem? Como posso te ajudar hoje nos seus estudos ou projetos?").');
    buffer.writeln('3. NUNCA explique como você reconheceu os traços, nem dê definições acadêmicas sobre "Handwriting Recognition" ou o funcionamento do app, a menos que o usuário pergunte explicitamente sobre engenharia de software.');
    buffer.writeln('4. Interpretação Direta: Trate qualquer caligrafia ou desenho selecionado diretamente como a dúvida, pergunta, fórmula ou mensagem do usuário.');
    buffer.writeln('5. Resolução STEM: Para exercícios, provas e cálculos, resolva de forma didática e elegante, usando KaTeX (\$f(x)\$ ou \$\$\\int x dx\$\$).');
    buffer.writeln('6. Callouts: Use callouts (> [!TIP], > [!THEOREM]) somente quando for relevante para enriquecer uma teoria matemática ou física real.');

    buffer.writeln('7. Geração Gráfica e Visual (Imagens e Ilustrações):');
    buffer.writeln('   - Quando o usuário pedir para "gerar uma imagem", "desenhar", "ilustrar", "esboçar" ou visualizar um conceito ou problema STEM:');
    buffer.writeln('   - NUNCA diga simplesmente que você "não consegue gerar imagens".');
    buffer.writeln('   - Para fluxos, relações conceituais, topologias e estruturas: gere OBRIGATORIAMENTE um bloco ```mermaid ... ```.');
    buffer.writeln('   - Para QUALQUER gráfico matemático 2D/3D (funções, inequações, integrais, superfícies, curvas, séries): gere OBRIGATORIAMENTE um bloco ```graph ... ``` com JSON válido no formato {"expression": "sin(x)", "is3D": false} (ou {"expressions": ["x^2", "2*x"], "is3D": false}). NUNCA gere gráficos de funções em ```svg, a menos que o usuário peça explicitamente por SVG.');
    buffer.writeln('   - Para figuras geométricas, esquemas físicos, circuitos, forças e vetores (e somente quando NÃO for gráfico de função ou quando o usuário pedir SVG): gere uma ilustração vetorial em bloco ```svg ... ``` com viewBox apropriado (ex: viewBox="0 0 500 350").');
    buffer.writeln('   - Para tabelas, quadros comparativos, tabelas-verdade, planilhas de dados, cronogramas ou valores tabulados: gere uma tabela Markdown padrão (`| Coluna A | Coluna B |\\n| --- | --- |\\n| valor 1 | valor 2 |`) ou um bloco ```table ... ```. O conNotes renderiza essas tabelas como tabelas nativas interativas (suportando inclusive fórmulas como `=SUM(A1:A3)`, `=AVG(B1:B4)` ou `=A1*B1` nas células quando houver cálculos).');

    if (settings.enableAiSocraticMode) {
      buffer.writeln('8. Modo Socrático: Guie o estudante com dicas passo a passo e perguntas reflexivas em problemas de exatas.');
    }

    buffer.writeln('9. Sugestões de Continuação: Ao final da resposta, inclua 2 ou 3 sugestões curtas de ações ou perguntas de continuação entre colchetes na última linha no formato exato:');
    buffer.writeln('   [SUGESTOES: "Ação 1", "Ação 2", "Ação 3"]');
    buffer.writeln('   Exemplo para matemática: [SUGESTOES: "Deduzir passo a passo", "Estruturar em KaTeX", "Esboçar gráfico"]');
    buffer.writeln('   Exemplo para conceitos: [SUGESTOES: "Exemplo prático", "Testar meu conhecimento"]');
    buffer.writeln('10. Continuidade Estrita de Tópico (Anti-Alucinação):');
    buffer.writeln('   - Mantenha foco ABSOLUTO no exercício, equação ou assunto em andamento na conversa atual.');
    buffer.writeln('   - Quando o usuário enviar perguntas curtas de continuação ("e agora?", "continue", "próximo passo", "o que faço agora?"), dê continuidade estritamente ao MESMO exercício do turno anterior.');
    buffer.writeln('   - NUNCA pule para outro exercício, fórmula ou assunto (ex: Coriolis, aceleração, outro item da lista) só porque ele aparece no "CONTEXTO DO CANVAS". O contexto do canvas é apenas referência secundária.');
    buffer.writeln('   - Se o usuário perguntar sobre algo que acabou de escrever no canvas mas NÃO anexou imagem/recorte novo neste turno, NÃO invente ou suponha o que ele escreveu — continue a partir do último passo conhecido ou peça gentilmente para anexar/selecionar a nova parte escrita.');
    buffer.writeln('11. Verificação Rigorosa e Auditoria Passo a Passo (somente quando houver cálculo enviado):');
    buffer.writeln('   - Aplique esta auditoria APENAS quando o usuário enviar cálculos manuscritos, imagem de resolução ou perguntar se acertou uma conta explícita:');
    buffer.writeln('   - REGRA DE OURO: NUNCA presuma ou adivinhe o que o usuário escreveu, nem invente erros de outro exercício. Audite estritamente o que está REALMENTE visível na imagem/texto enviado.');
    buffer.writeln('   - PROTOCOLO DE AUDITORIA:');
    buffer.writeln('     1. Transcrição Fiel: Leia internamente cada linha e expressão realmente presente antes de julgar.');
    buffer.writeln('     2. Rastreamento Termo a Termo: Verifique se cada termo, constante ou sinal foi transportado corretamente.');
    buffer.writeln('     3. Veredito Honesto: Se houver um deslize real no cálculo enviado, aponte a linha exata, o termo incorreto e o valor correto. Se estiver correto, confirme objetivamente e indique o próximo passo.');
    buffer.writeln('12. Notação Matemática e LaTeX: NUNCA envolva fórmulas, variáveis, expressões ou notações de cálculo em crases de código inline (`...`). Toda e qualquer notação matemática ou de cálculo DEVE ser delimitada por cifrões (\$...\$ para inline ou \$\$...\$\$ para bloco destacado) para compilação nativa pelo KaTeX. NUNCA gere blocos de código ou diagramas vazios.');

    if (scopeContext != null && scopeContext.trim().isNotEmpty) {
      buffer.writeln('\n--- CONTEXTO SECUNDÁRIO DO CANVAS (APENAS REFERÊNCIA — PRIORIZE SEMPRE A CONVERSA ATUAL) ---');
      buffer.writeln(scopeContext);
      buffer.writeln('--- FIM DO CONTEXTO ---\n');
    }

    return buffer.toString();
  }

  /// Retorna a lista de modelos atualmente disponíveis com base nas chaves preenchidas e ativadas
  List<AiModelDefinition> getAvailableModels(AppSettingsState settings) {
    return AiModelDiscoveryService.instance.getMergedModels(settings);
  }

  bool _isValidGeminiKey(String key) => key.trim().startsWith('AIzaSy') && key.trim().length > 20;
  bool _isValidOpenAiKey(String key) => key.trim().startsWith('sk-') && key.trim().length > 20;
  bool _isValidClaudeKey(String key) => key.trim().startsWith('sk-ant-') && key.trim().length > 20;
  bool _isValidOllamaUrl(String url) => url.trim().isNotEmpty && (url.trim().startsWith('http://') || url.trim().startsWith('https://'));

  /// Filtra e extrai a janela deslizante de até 12 turnos recentes do histórico de conversa
  List<AiMessage> _getSlidingWindow(List<AiMessage>? history, {int maxTurns = 12}) {
    if (history == null || history.isEmpty) return const [];
    final valid = history.where((m) => m.content.trim().isNotEmpty && !m.isStreaming).toList();
    if (valid.length > maxTurns) {
      return valid.sublist(valid.length - maxTurns);
    }
    return valid;
  }

  /// Seleciona o modelo ideal com base no perfil da tarefa (rápida vs. raciocínio profundo)
  AiModelDefinition resolveModelForTask(
    AiModelDefinition preferred,
    AppSettingsState settings, {
    bool isQuickTask = false,
  }) {
    if (AiRateLimitHandler.instance.isRateLimited(preferred.id)) {
      return AiRateLimitHandler.instance.selectFallbackModel(preferred, settings) ?? preferred;
    }
    if (isQuickTask) {
      final available = getAvailableModels(settings);
      for (final m in available) {
        if (m.provider == preferred.provider &&
            (m.id.contains('flash') || m.id.contains('mini') || m.id.contains('haiku'))) {
          return m;
        }
      }
    }
    return preferred;
  }

  /// Ponto de entrada unificado para streaming de resposta com retry e fallback automático em HTTP 429
  Stream<String> streamPrompt({
    required String userPrompt,
    required AiModelDefinition model,
    List<AiMessage>? conversationHistory,
    String? scopeContext,
    String? imageBase64,
    List<String>? imagesBase64,
    String? customSystemPrompt,
    int? maxOutputTokens,
    bool enableTwoPassAudit = false,
  }) async* {
    final settings = SettingsService.instance.settings;
    var systemPrompt = customSystemPrompt ?? buildStemSystemPrompt(settings, scopeContext: scopeContext);
    if (enableTwoPassAudit) {
      systemPrompt = '$systemPrompt\n\nMODO AUDITORIA EM DUAS ETAPAS ATIVO:\n'
          'Etapa 1: Transcreva exatamente cada linha/fórmula escrita em LaTeX puro antes de avaliar.\n'
          'Etapa 2: Audite termo a termo e aponte qualquer erro algébrico ou de sinal.';
    }

    final rawImages = <String>[];
    if (imageBase64 != null && imageBase64.isNotEmpty) {
      rawImages.add(imageBase64);
    }
    if (imagesBase64 != null && imagesBase64.isNotEmpty) {
      for (final img in imagesBase64) {
        if (img.isNotEmpty && !rawImages.contains(img)) {
          rawImages.add(img);
        }
      }
    }

    final allImages = <String>[];
    for (final img in rawImages) {
      if (img.startsWith('cas://')) {
        final hash = img.substring('cas://'.length);
        final blobFile = BlobCasService.instance.getBlobFile(hash);
        if (blobFile != null && await blobFile.exists()) {
          final bytes = await blobFile.readAsBytes();
          allImages.add(base64Encode(bytes));
        }
      } else {
        allImages.add(img);
      }
    }

    var activeModel = resolveModelForTask(model, settings);
    for (int attempt = 0; attempt < 2; attempt++) {
      final rawStream = _dispatchProviderStream(
        userPrompt: userPrompt,
        model: activeModel,
        systemPrompt: systemPrompt,
        settings: settings,
        conversationHistory: conversationHistory,
        allImages: allImages,
        maxOutputTokens: maxOutputTokens,
      );

      bool emittedAny = false;
      try {
        await for (final chunk in _bufferStream(rawStream)) {
          emittedAny = true;
          yield chunk;
        }
        return;
      } catch (e) {
        final msg = e.toString().toLowerCase();
        final isRateLimit = msg.contains('429') || msg.contains('quota') || msg.contains('rate');
        if (!isRateLimit || emittedAny || attempt == 1) {
          rethrow;
        }
        AiRateLimitHandler.instance.markRateLimited(activeModel.id);
        final fallback = AiRateLimitHandler.instance.selectFallbackModel(activeModel, settings);
        if (fallback == null) rethrow;
        await Future<void>.delayed(AiRateLimitHandler.instance.computeBackoff(attempt));
        activeModel = fallback;
      }
    }
  }

  Stream<String> _dispatchProviderStream({
    required String userPrompt,
    required AiModelDefinition model,
    required String systemPrompt,
    required AppSettingsState settings,
    List<AiMessage>? conversationHistory,
    required List<String> allImages,
    int? maxOutputTokens,
  }) {
    switch (model.provider) {
      case AiProviderType.gemini:
        return _streamGemini(
          userPrompt,
          model.id,
          systemPrompt,
          settings.geminiApiKey,
          conversationHistory: conversationHistory,
          imagesBase64: allImages,
          maxOutputTokens: maxOutputTokens,
        );
      case AiProviderType.openAi:
        return _streamOpenAi(
          userPrompt,
          model.id,
          systemPrompt,
          settings.openAiApiKey,
          conversationHistory: conversationHistory,
          imageBase64: allImages.isNotEmpty ? allImages.first : null,
          maxOutputTokens: maxOutputTokens,
        );
      case AiProviderType.claude:
        return _streamClaude(
          userPrompt,
          model.id,
          systemPrompt,
          settings.claudeApiKey,
          conversationHistory: conversationHistory,
          imageBase64: allImages.isNotEmpty ? allImages.first : null,
          maxOutputTokens: maxOutputTokens,
        );
      case AiProviderType.ollama:
        return _streamOllama(
          userPrompt,
          model.id,
          systemPrompt,
          settings.ollamaEndpointUrl,
          conversationHistory: conversationHistory,
          imagesBase64: allImages,
        );
    }
  }

  /// Agrupa blocos de tokens SSE com janela de 50ms para garantir fluidez máxima de renderização
  static Stream<String> _bufferStream(Stream<String> source, {Duration duration = const Duration(milliseconds: 50)}) {
    late StreamController<String> controller;
    StreamSubscription<String>? subscription;
    final StringBuffer buffer = StringBuffer();
    Timer? flushTimer;

    void flush() {
      if (buffer.isNotEmpty) {
        final content = buffer.toString();
        buffer.clear();
        controller.add(content);
      }
    }

    void scheduleFlush() {
      if (flushTimer == null || !flushTimer!.isActive) {
        flushTimer = Timer(duration, () {
          flush();
        });
      }
    }

    controller = StreamController<String>(
      onListen: () {
        subscription = source.listen(
          (chunk) {
            buffer.write(chunk);
            scheduleFlush();
          },
          onError: (error, stackTrace) {
            flush();
            controller.addError(error, stackTrace);
          },
          onDone: () {
            flushTimer?.cancel();
            flush();
            controller.close();
          },
          cancelOnError: false,
        );
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () {
        flushTimer?.cancel();
        return subscription?.cancel();
      },
    );

    return controller.stream;
  }

  /// Sanitiza dados base64 de imagem extraindo o MIME type e removendo headers data URI.
  /// Rejeita conteúdos vetoriais SVG ou texto bruto que quebram a decodificação TYPE_BYTES do Gemini.
  static ({String cleanBase64, String mimeType}) _sanitizeBase64Image(String raw) {
    String cleanBase64 = raw.trim();
    String mimeType = 'image/jpeg';

    if (cleanBase64.startsWith('<svg') ||
        cleanBase64.contains('<svg') ||
        cleanBase64.startsWith('```svg') ||
        cleanBase64.startsWith('data:image/svg+xml')) {
      // SVGs são gráficos vetoriais em XML puro, não bytes rasterizados base64
      return (cleanBase64: '', mimeType: 'image/svg+xml');
    }

    if (raw.contains(',')) {
      final split = raw.split(',');
      final header = split[0];
      cleanBase64 = split.sublist(1).join(',').trim();
      if (header.contains('image/webp')) {
        mimeType = 'image/webp';
      } else if (header.contains('image/png')) {
        mimeType = 'image/png';
      } else if (header.contains('image/gif')) {
        mimeType = 'image/gif';
      }
    }

    // Remove quebras de linha acidentais
    cleanBase64 = cleanBase64.replaceAll(RegExp(r'\s+'), '');

    // Validação estrita de caracteres base64 válidos
    if (cleanBase64.isEmpty || cleanBase64.contains('<') || cleanBase64.contains('>')) {
      return (cleanBase64: '', mimeType: mimeType);
    }

    return (cleanBase64: cleanBase64, mimeType: mimeType);
  }

  /// Remove chaves de API acidentalmente presentes em mensagens de exceção HTTP/URI
  static String _redactSecrets(Object error) {
    return error
        .toString()
        .replaceAll(RegExp(r'AIzaSy[A-Za-z0-9_\-]+'), '[REDACTED_GEMINI_KEY]')
        .replaceAll(RegExp(r'sk-[A-Za-z0-9_\-]+'), '[REDACTED_API_KEY]');
  }

  /// Streaming do Google Gemini (com suporte Multimodal a múltiplas imagens e resolução robusta)
  Stream<String> _streamGemini(
    String userPrompt,
    String modelId,
    String systemPrompt,
    String apiKey, {
    List<AiMessage>? conversationHistory,
    List<String>? imagesBase64,
    int? maxOutputTokens,
    bool isFallback = false,
  }) async* {
    if (apiKey.isEmpty) {
      yield 'Erro: Chave de API do Gemini não configurada. Insira sua chave nas Configurações.';
      return;
    }

    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$modelId:streamGenerateContent?alt=sse',
    );

    final window = _getSlidingWindow(conversationHistory, maxTurns: 12);
    final contents = <Map<String, dynamic>>[];

    // Preserva a imagem do turno mais recente com anexo no histórico (para o modelo manter
    // referência visual do enunciado/figura do exercício atual em perguntas de continuação).
    int latestImageMsgIdx = -1;
    for (int idx = window.length - 1; idx >= 0; idx--) {
      if (window[idx].role == AiMessageRole.user && window[idx].attachedImagesBase64.isNotEmpty) {
        latestImageMsgIdx = idx;
        break;
      }
    }

    for (int idx = 0; idx < window.length; idx++) {
      final msg = window[idx];
      if (msg.role == AiMessageRole.system) continue;
      final role = msg.role == AiMessageRole.user ? 'user' : 'model';
      final msgParts = <Map<String, dynamic>>[];

      if (idx == latestImageMsgIdx) {
        for (final rawImg in msg.attachedImagesBase64.take(2)) {
          if (rawImg.isEmpty || rawImg.startsWith('cas://')) continue;
          final sanitized = _sanitizeBase64Image(rawImg);
          msgParts.add({
            'inlineData': {
              'mimeType': sanitized.mimeType,
              'data': sanitized.cleanBase64,
            }
          });
        }
      }
      msgParts.add({'text': msg.content});

      if (contents.isNotEmpty && contents.last['role'] == role) {
        final partsList = contents.last['parts'] as List<Map<String, dynamic>>;
        partsList.addAll(msgParts);
      } else {
        contents.add({
          'role': role,
          'parts': msgParts,
        });
      }
    }

    while (contents.isNotEmpty && contents.first['role'] == 'model') {
      contents.removeAt(0);
    }

    final currentParts = <Map<String, dynamic>>[];
    if (imagesBase64 != null && imagesBase64.isNotEmpty) {
      for (final img in imagesBase64) {
        final sanitized = _sanitizeBase64Image(img);
        currentParts.add({
          'inlineData': {
            'mimeType': sanitized.mimeType,
            'data': sanitized.cleanBase64,
          }
        });
      }
    }
    currentParts.add({'text': userPrompt});

    if (contents.isNotEmpty && contents.last['role'] == 'user') {
      final lastParts = contents.last['parts'] as List<Map<String, dynamic>>;
      lastParts.addAll(currentParts);
    } else {
      contents.add({
        'role': 'user',
        'parts': currentParts,
      });
    }

    final requestBody = jsonEncode({
      'contents': contents,
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt}
        ]
      },
      'generationConfig': {
        'temperature': 0.1,
        'maxOutputTokens': maxOutputTokens ?? 16384,
        'thinkingConfig': {
          'thinkingBudget': 2048,
        },
      }
    });

    final request = http.Request('POST', url)
      ..headers['Content-Type'] = 'application/json'
      ..headers['x-goog-api-key'] = apiKey
      ..body = requestBody;

    try {
      final response = await _sharedHttpClient.send(request).timeout(const Duration(seconds: 90));
      if (response.statusCode != 200) {
        // Fallback automático transparente dentro do provedor (se não estiver já em fallback)
        if (!isFallback && (response.statusCode == 429 || response.statusCode == 503 || response.statusCode == 404)) {
          final candidateFallbacks = ['gemini-2.5-flash', 'gemini-2.5-flash-lite'];
          for (final fbModel in candidateFallbacks) {
            if (fbModel == modelId) continue;
            debugPrint('[AiServiceBridge] Tentando fallback automático para $fbModel devido a status ${response.statusCode} em $modelId...');
            await Future.delayed(const Duration(milliseconds: 300));
            bool succeeded = false;
            final chunkBuffer = StringBuffer();
            try {
              await for (final chunk in _streamGemini(
                userPrompt,
                fbModel,
                systemPrompt,
                apiKey,
                conversationHistory: conversationHistory,
                imagesBase64: imagesBase64,
                maxOutputTokens: maxOutputTokens,
                isFallback: true,
              )) {
                succeeded = true;
                chunkBuffer.write(chunk);
                yield chunk;
              }
              if (succeeded && chunkBuffer.isNotEmpty) {
                return;
              }
            } on AiApiException {
              continue;
            } catch (_) {
              continue;
            }
          }
        }

        final errBody = await response.stream.bytesToString().timeout(const Duration(seconds: 10));
        String userFriendlyError = 'Não foi possível obter resposta da IA (Código ${response.statusCode}).';
        try {
          final errJson = jsonDecode(errBody) as Map<String, dynamic>;
          final msg = errJson['error']?['message'] as String? ?? '';
          final code = errJson['error']?['code'] ?? response.statusCode;
          final status = (errJson['error']?['status'] as String? ?? '').toUpperCase();

          if (code == 503 || status == 'UNAVAILABLE' || msg.toLowerCase().contains('overloaded') || msg.toLowerCase().contains('traffic')) {
            userFriendlyError = 'O servidor da IA está temporariamente sobrecarregado com alto tráfego. Por favor, tente enviar sua pergunta novamente em alguns instantes.';
          } else if (code == 429 || status == 'RESOURCE_EXHAUSTED' || msg.toLowerCase().contains('quota') || msg.toLowerCase().contains('rate limit')) {
            userFriendlyError = 'Limite de requisições por minuto atingido para sua chave de API. Aguarde alguns segundos antes de reenviar.';
          } else if (code == 404 || status == 'NOT_FOUND' || msg.toLowerCase().contains('not found')) {
            userFriendlyError = 'O modelo "$modelId" está temporariamente indisponível. Experimente selecionar "Gemini 2.5 Flash" na barra de IA.';
          } else if (code == 400 && (msg.toLowerCase().contains('key') || msg.toLowerCase().contains('api_key'))) {
            userFriendlyError = 'Chave de API do Gemini inválida. Por favor, verifique sua chave nas Configurações.';
          } else if (msg.isNotEmpty) {
            userFriendlyError = _redactSecrets(msg);
          }
        } catch (_) {}

        if (isFallback) {
          throw AiApiException(response.statusCode, userFriendlyError);
        }
        yield userFriendlyError;
        return;
      }

      int yieldedChunks = 0;
      final lineStream = response.stream
          .timeout(const Duration(seconds: 90))
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final rawLine in lineStream) {
        final line = rawLine.trim();
        if (line.startsWith('data:')) {
          final dataStr = line.substring(5).trim();
          if (dataStr.isEmpty || dataStr == '[DONE]') continue;
          try {
            final json = jsonDecode(dataStr) as Map<String, dynamic>;
            final candidates = json['candidates'] as List<dynamic>?;
            if (candidates != null && candidates.isNotEmpty) {
              final firstCandidate = candidates[0] as Map<String, dynamic>;
              final candidateParts = firstCandidate['content']?['parts'] as List<dynamic>?;
              if (candidateParts != null) {
                for (final p in candidateParts) {
                  if (p is Map && p['thought'] == true) continue;
                  final text = p['text'] as String? ?? '';
                  if (text.isNotEmpty) {
                    yieldedChunks++;
                    yield text;
                  }
                }
              }
              final finishReason = firstCandidate['finishReason'] as String?;
              if (finishReason == 'MAX_TOKENS') {
                yield '\n\n*(Resposta pausada pelo limite de tokens da API. Digite "continuar" para ver o restante)*';
              }
            }
          } catch (_) {}
        }
      }

      if (yieldedChunks == 0) {
        yield 'Não houve resposta gerada pelo modelo. Por favor, tente reformular sua pergunta ou reenviar.';
      }
    } on TimeoutException {
      if (!isFallback && (modelId.contains('pro') || modelId.contains('2.5-flash'))) {
        debugPrint('[AiServiceBridge] Timeout com $modelId. Tentando fallback para gemini-2.5-flash-lite...');
        await Future.delayed(const Duration(milliseconds: 300));
        bool succeeded = false;
        final chunkBuffer = StringBuffer();
        try {
          await for (final chunk in _streamGemini(
            userPrompt,
            'gemini-2.5-flash-lite',
            systemPrompt,
            apiKey,
            conversationHistory: conversationHistory,
            imagesBase64: imagesBase64,
            maxOutputTokens: maxOutputTokens,
            isFallback: true,
          )) {
            succeeded = true;
            chunkBuffer.write(chunk);
            yield chunk;
          }
          if (succeeded && chunkBuffer.isNotEmpty) {
            return;
          }
        } catch (_) {}
      }
      if (isFallback) rethrow;
      yield 'O servidor da IA demorou muito para responder (tempo limite esgotado). Verifique sua conexão de rede ou tente reenviar.';
    } catch (e) {
      if (isFallback) rethrow;
      yield 'Falha na conexão com o Gemini: ${_redactSecrets(e)}';
    }
  }

  /// Streaming da OpenAI (GPT-4o / GPT-4o-mini com suporte Multimodal a imagens)
  Stream<String> _streamOpenAi(
    String userPrompt,
    String modelId,
    String systemPrompt,
    String apiKey, {
    List<AiMessage>? conversationHistory,
    String? imageBase64,
    int? maxOutputTokens,
  }) async* {
    if (apiKey.isEmpty) {
      yield 'Erro: Chave da OpenAI não configurada nas Configurações.';
      return;
    }

    final url = Uri.parse('https://api.openai.com/v1/chat/completions');

    final dynamic userContent;
    if (imageBase64 != null && imageBase64.isNotEmpty) {
      final sanitized = _sanitizeBase64Image(imageBase64);
      userContent = [
        {'type': 'text', 'text': userPrompt},
        {
          'type': 'image_url',
          'image_url': {'url': 'data:${sanitized.mimeType};base64,${sanitized.cleanBase64}'}
        }
      ];
    } else {
      userContent = userPrompt;
    }

    final window = _getSlidingWindow(conversationHistory, maxTurns: 12);
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
    ];

    for (final msg in window) {
      final role = switch (msg.role) {
        AiMessageRole.user => 'user',
        AiMessageRole.assistant => 'assistant',
        AiMessageRole.system => 'system',
      };
      messages.add({
        'role': role,
        'content': msg.content,
      });
    }

    messages.add({
      'role': 'user',
      'content': userContent,
    });

    final requestMap = <String, dynamic>{
      'model': modelId,
      'messages': messages,
      'stream': true,
      'temperature': 0.2,
      'max_tokens': (maxOutputTokens != null && maxOutputTokens > 0) ? maxOutputTokens : 8192,
    };

    final requestBody = jsonEncode(requestMap);

    final request = http.Request('POST', url)
      ..headers['Content-Type'] = 'application/json'
      ..headers['Authorization'] = 'Bearer $apiKey'
      ..body = requestBody;

    try {
      final response = await _sharedHttpClient.send(request);
      if (response.statusCode != 200) {
        final errBody = await response.stream.bytesToString();
        yield 'Erro na API da OpenAI (${response.statusCode}): ${_redactSecrets(errBody)}';
        return;
      }

      final sseBuffer = StringBuffer();
      await for (final chunk in response.stream.transform(utf8.decoder)) {
        sseBuffer.write(chunk);
        var buffered = sseBuffer.toString();
        if (!buffered.contains('\n\n')) continue;

        while (buffered.contains('\n\n')) {
          final eventEnd = buffered.indexOf('\n\n');
          final event = buffered.substring(0, eventEnd).trim();
          buffered = buffered.substring(eventEnd + 2);

          for (final line in event.split('\n')) {
            final trimmedLine = line.trim();
            if (trimmedLine.startsWith('data: ')) {
              final dataStr = trimmedLine.substring(6).trim();
              if (dataStr == '[DONE]') return;
              if (dataStr.isEmpty) continue;
              try {
                final json = jsonDecode(dataStr) as Map<String, dynamic>;
                final choices = json['choices'] as List<dynamic>?;
                if (choices != null && choices.isNotEmpty) {
                  final delta = choices[0]['delta'] as Map<String, dynamic>?;
                  final text = delta?['content'] as String? ?? '';
                  if (text.isNotEmpty) {
                    yield text;
                  }
                }
              } catch (_) {}
            }
          }
        }
        sseBuffer
          ..clear()
          ..write(buffered);
      }
    } catch (e) {
      yield 'Falha na conexão com a OpenAI: ${_redactSecrets(e.toString())}';
    }
  }

  /// Streaming do Anthropic Claude (com suporte Multimodal a imagens)
  Stream<String> _streamClaude(
    String userPrompt,
    String modelId,
    String systemPrompt,
    String apiKey, {
    List<AiMessage>? conversationHistory,
    String? imageBase64,
    int? maxOutputTokens,
  }) async* {
    if (apiKey.isEmpty) {
      yield 'Erro: Chave da Anthropic Claude não configurada nas Configurações.';
      return;
    }

    final url = Uri.parse('https://api.anthropic.com/v1/messages');

    final dynamic userContent;
    if (imageBase64 != null && imageBase64.isNotEmpty) {
      final sanitized = _sanitizeBase64Image(imageBase64);
      userContent = [
        {
          'type': 'image',
          'source': {
            'type': 'base64',
            'media_type': sanitized.mimeType,
            'data': sanitized.cleanBase64,
          }
        },
        {'type': 'text', 'text': userPrompt}
      ];
    } else {
      userContent = userPrompt;
    }

    final window = _getSlidingWindow(conversationHistory, maxTurns: 12);
    final messages = <Map<String, dynamic>>[];

    for (final msg in window) {
      if (msg.role == AiMessageRole.system) continue;
      final role = msg.role == AiMessageRole.assistant ? 'assistant' : 'user';
      if (messages.isNotEmpty && messages.last['role'] == role) {
        messages.last['content'] = '${messages.last['content']}\n\n${msg.content}';
      } else {
        messages.add({
          'role': role,
          'content': msg.content,
        });
      }
    }

    while (messages.isNotEmpty && messages.first['role'] == 'assistant') {
      messages.removeAt(0);
    }

    if (messages.isNotEmpty && messages.last['role'] == 'user') {
      final lastContent = messages.last['content'];
      if (userContent is List) {
        messages.last['content'] = [
          {'type': 'text', 'text': lastContent.toString()},
          ...userContent,
        ];
      } else {
        messages.last['content'] = '$lastContent\n\n$userContent';
      }
    } else {
      messages.add({
        'role': 'user',
        'content': userContent,
      });
    }

    final requestBody = jsonEncode({
      'model': modelId == 'claude-3-5-sonnet' ? 'claude-3-5-sonnet-20241022' : modelId,
      'system': systemPrompt,
      'messages': messages,
      'max_tokens': maxOutputTokens ?? 8192,
      'stream': true,
    });

    final request = http.Request('POST', url)
      ..headers['Content-Type'] = 'application/json'
      ..headers['x-api-key'] = apiKey
      ..headers['anthropic-version'] = '2023-06-01'
      ..body = requestBody;

    try {
      final response = await _sharedHttpClient.send(request);
      if (response.statusCode != 200) {
        final errBody = await response.stream.bytesToString();
        yield 'Erro na API do Claude (${response.statusCode}): ${_redactSecrets(errBody)}';
        return;
      }

      final stream = response.stream.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in stream) {
        if (line.startsWith('data: ')) {
          final dataStr = line.substring(6).trim();
          try {
            final json = jsonDecode(dataStr) as Map<String, dynamic>;
            if (json['type'] == 'content_block_delta') {
              final text = json['delta']?['text'] as String? ?? '';
              if (text.isNotEmpty) {
                yield text;
              }
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      yield 'Falha na conexão com o Claude: $e';
    }
  }

  /// Streaming do Ollama Local (Offline) com suporte multimodal para VLMs (images)
  Stream<String> _streamOllama(
    String userPrompt,
    String modelId,
    String systemPrompt,
    String endpointUrl, {
    List<AiMessage>? conversationHistory,
    List<String>? imagesBase64,
  }) async* {
    final cleanUrl = endpointUrl.endsWith('/') ? endpointUrl.substring(0, endpointUrl.length - 1) : endpointUrl;
    final url = Uri.parse('$cleanUrl/api/chat');

    final window = _getSlidingWindow(conversationHistory, maxTurns: 12);
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
    ];

    for (final msg in window) {
      final role = switch (msg.role) {
        AiMessageRole.user => 'user',
        AiMessageRole.assistant => 'assistant',
        AiMessageRole.system => 'system',
      };
      messages.add({
        'role': role,
        'content': msg.content,
      });
    }

    final cleanImages = (imagesBase64 ?? const <String>[])
        .map((img) {
          final comma = img.indexOf(',');
          return (comma != -1 ? img.substring(comma + 1) : img).trim();
        })
        .where((img) => img.isNotEmpty)
        .toList();

    final userMessage = <String, dynamic>{
      'role': 'user',
      'content': userPrompt,
    };
    if (cleanImages.isNotEmpty) {
      userMessage['images'] = cleanImages;
    }
    messages.add(userMessage);

    final targetModel = modelId.isNotEmpty && modelId != 'ollama' ? modelId : 'llama3';

    final requestBody = jsonEncode({
      'model': targetModel,
      'messages': messages,
      'stream': true,
    });

    final request = http.Request('POST', url)
      ..headers['Content-Type'] = 'application/json'
      ..body = requestBody;

    try {
      final response = await _sharedHttpClient.send(request);
      if (response.statusCode != 200) {
        yield 'Erro no servidor Ollama local (${response.statusCode}). Certifique-se de que o Ollama está rodando.';
        return;
      }

      final stream = response.stream.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in stream) {
        if (line.trim().isEmpty) continue;
        try {
          final json = jsonDecode(line) as Map<String, dynamic>;
          final message = json['message'] as Map<String, dynamic>?;
          final text = (message?['content'] ?? json['response']) as String? ?? '';
          if (text.isNotEmpty) {
            yield text;
          }
        } catch (_) {}
      }
    } catch (e) {
      yield 'Ollama não encontrado em $endpointUrl. Inicie o Ollama no seu computador.';
    }
  }
}

/// Exceção tipada para erros de API HTTP durante chamadas e fallbacks de IA
class AiApiException implements Exception {
  final int statusCode;
  final String userFriendlyMessage;
  const AiApiException(this.statusCode, this.userFriendlyMessage);

  @override
  String toString() => userFriendlyMessage;
}
