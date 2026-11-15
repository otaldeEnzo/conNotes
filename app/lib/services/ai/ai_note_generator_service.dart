import '../../models/ai_provider_models.dart';
import '../../models/canvas_card_model.dart';
import '../../models/home_ai_attachment.dart';
import '../../widgets/note_models.dart';
import '../ai_service_bridge.dart';
import '../settings_service.dart';
import '../workspace_storage_service.dart';
import 'ai_model_discovery_service.dart';
import 'ai_rate_limit_handler.dart';

/// Serviço que gera uma Nota STEM completa (cards de teoria, KaTeX, SVG/Mermaid e exemplos)
/// posicionados automaticamente sem sobreposição no canvas.
class AiNoteGeneratorService {
  static final AiNoteGeneratorService instance = AiNoteGeneratorService._();
  AiNoteGeneratorService._();

  static final RegExp _noteGenIntentRegex = RegExp(
    r'\b(gere|gerar|crie|criar|monte|montar|faça|fazer)\s+(uma\s+)?(nota|aula|resumo\s+completo)\b',
    caseSensitive: false,
  );

  /// Identifica se o prompt do usuário pede a geração de uma nova nota estruturada.
  bool isNoteGenerationRequest(String prompt) {
    return _noteGenIntentRegex.hasMatch(prompt.trim());
  }

  /// Extrai um título limpo para a nota a partir do pedido do usuário.
  String extractTopicTitle(String prompt) {
    final cleaned = prompt
        .replaceAll(_noteGenIntentRegex, '')
        .replaceAll(
          RegExp(
            r'^\s*(com\s+explica[cç][aã]o\s+sobre|sobre|de|explicando)\s+',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    if (cleaned.isEmpty) return 'Nota Gerada por IA';
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }

  /// Constrói uma Nota completa a partir do conteúdo Markdown/KaTeX/SVG gerado pela IA.
  Future<NoteDocument> createStructuredNoteFromResponse({
    required String title,
    required String rawMarkdown,
    List<HomeAiAttachment> attachments = const [],
  }) async {
    final now = DateTime.now();
    final noteId = 'ai_note_${now.millisecondsSinceEpoch}';

    final sections = rawMarkdown
        .split(RegExp(r'\n---+\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final blocks = sections.isNotEmpty
        ? sections
        : CanvasCardModel.splitContentIntoBlocks(rawMarkdown)
            .where((b) => b.trim().isNotEmpty)
            .toList();

    final cards = <CanvasCardModel>[];
    double leftY = 80.0;
    double rightY = 80.0;
    const double colWidth = 460.0;
    const double leftX = 80.0;
    const double rightX = 580.0;
    const double verticalGap = 36.0;

    for (int i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final useLeft = leftY <= rightY;
      final x = useLeft ? leftX : rightX;
      final y = useLeft ? leftY : rightY;

      final estLines = (block.length / 55).ceil().clamp(4, 22);
      final isVisual = block.contains('```svg') || block.contains('```mermaid');
      final cardHeight = isVisual ? 340.0 : (estLines * 24.0 + 72.0);

      cards.add(CanvasCardModel(
        id: '${noteId}_card_$i',
        title: i == 0 ? title : 'Seção ${i + 1}',
        x: x,
        y: y,
        width: colWidth,
        height: cardHeight,
        content: block,
      ));

      if (useLeft) {
        leftY += cardHeight + verticalGap;
      } else {
        rightY += cardHeight + verticalGap;
      }
    }

    for (int i = 0; i < attachments.length; i++) {
      final att = attachments[i];
      final useLeft = leftY <= rightY;
      final x = useLeft ? leftX : rightX;
      final y = useLeft ? leftY : rightY;

      if (att.isPdf && att.filePath != null && att.filePath!.isNotEmpty) {
        const double pdfHeight = 580.0;
        cards.add(CanvasCardModel(
          id: '${noteId}_att_$i',
          cardType: CardType.pdf,
          title: att.name,
          x: x,
          y: y,
          width: colWidth,
          height: pdfHeight,
          content: att.filePath!,
          pdfPath: att.filePath,
        ));
        if (useLeft) {
          leftY += pdfHeight + verticalGap;
        } else {
          rightY += pdfHeight + verticalGap;
        }
      } else if (att.isImage && att.base64Data != null && att.base64Data!.isNotEmpty) {
        const double imgHeight = 360.0;
        cards.add(CanvasCardModel(
          id: '${noteId}_att_$i',
          cardType: CardType.media,
          title: att.name,
          x: x,
          y: y,
          width: colWidth,
          height: imgHeight,
          content: '',
          mediaData: 'data:image/png;base64,${att.base64Data}',
        ));
        if (useLeft) {
          leftY += imgHeight + verticalGap;
        } else {
          rightY += imgHeight + verticalGap;
        }
      }
    }

    final doc = NoteDocument(
      id: noteId,
      title: title,
      cards: cards,
      tags: const ['IA', 'Estudo'],
    );

    WorkspaceStorageService.instance.rootNotes.insert(0, doc);
    await WorkspaceStorageService.instance.saveNoteNow(doc);
    return doc;
  }

  /// Executa a geração completa via modelo ativo (com fallback automático de rate limit).
  Future<({String responseText, NoteDocument? createdNote})> generateWithPrompt(
    String userPrompt, {
    String? ragContext,
    List<String> imagesBase64 = const [],
    List<HomeAiAttachment> attachments = const [],
  }) async {
    final settings = SettingsService.instance.currentSettings;
    final available = AiModelDiscoveryService.instance.getMergedModels(settings);
    AiModelDefinition model = AiModelDiscoveryService.instance
            .resolveById(settings.selectedAiModelId) ??
        (available.isNotEmpty
            ? available.first
            : AiModelDefinition.allModels.first);

    if (AiRateLimitHandler.instance.isRateLimited(model.id)) {
      model = AiRateLimitHandler.instance.selectFallbackModel(model, settings) ??
          model;
    }

    final wantsNote = isNoteGenerationRequest(userPrompt);
    final attachmentsHint = (wantsNote && attachments.isNotEmpty)
        ? '\nArquivos anexados disponíveis: ${attachments.map((a) => a.name).join(', ')}.\n'
            'Se apenas alguns desses arquivos forem relacionados ao tema pedido, termine sua resposta com uma linha exata:\n'
            'ATTACHMENTS_USED: nome1, nome2'
        : '';
    final effectivePrompt = wantsNote
        ? '$userPrompt\n\nEstruture a resposta dividindo as seções com uma linha "---" entre:\n'
            '1. Introdução e intuição física/matemática\n'
            '2. Ilustração gráfica em bloco ```svg ... ``` (com viewBox="0 0 500 320")\n'
            '3. Formulação rigorosa e demonstração em KaTeX (\$\$...\$\$)\n'
            '4. Exemplo prático resolvido passo a passo.$attachmentsHint'
        : userPrompt;

    final buffer = StringBuffer();
    try {
      await for (final chunk in AiServiceBridge.instance.streamPrompt(
        userPrompt: effectivePrompt,
        model: model,
        scopeContext: ragContext,
        imagesBase64: imagesBase64,
      )) {
        buffer.write(chunk);
      }
    } catch (e) {
      final errStr = e.toString();
      if (errStr.contains('429') || errStr.contains('quota')) {
        AiRateLimitHandler.instance.markRateLimited(model.id);
        final fallback =
            AiRateLimitHandler.instance.selectFallbackModel(model, settings);
        if (fallback != null) {
          await for (final chunk in AiServiceBridge.instance.streamPrompt(
            userPrompt: effectivePrompt,
            model: fallback,
            scopeContext: ragContext,
            imagesBase64: imagesBase64,
          )) {
            buffer.write(chunk);
          }
        } else {
          rethrow;
        }
      } else {
        rethrow;
      }
    }

    var fullText = buffer.toString().trim();
    if (wantsNote && fullText.isNotEmpty) {
      var selectedAttachments = attachments;
      final usedMatch = RegExp(r'^ATTACHMENTS_USED:\s*(.+)$', multiLine: true)
          .firstMatch(fullText);
      if (usedMatch != null && attachments.isNotEmpty) {
        final rawNames = usedMatch
            .group(1)!
            .split(',')
            .map((s) => s.trim().toLowerCase())
            .where((s) => s.isNotEmpty)
            .toList();
        final matched = attachments
            .where((a) => rawNames.any(
                (n) => a.name.toLowerCase().contains(n) || n.contains(a.name.toLowerCase())))
            .toList();
        if (matched.isNotEmpty) {
          selectedAttachments = matched;
        }
        fullText = fullText.replaceFirst(usedMatch.group(0)!, '').trim();
      }

      final title = extractTopicTitle(userPrompt);
      final note = await createStructuredNoteFromResponse(
        title: title,
        rawMarkdown: fullText,
        attachments: selectedAttachments,
      );
      return (responseText: fullText, createdNote: note);
    }
    return (responseText: fullText, createdNote: null);
  }
}
