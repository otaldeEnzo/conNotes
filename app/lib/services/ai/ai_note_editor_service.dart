import 'dart:math' as math;
import '../../models/canvas_card_model.dart';
import '../../widgets/note_models.dart';
import '../workspace_storage_service.dart';

/// Serviço para editar notas existentes adicionando novos cards sem sobrepor objetos já criados no canvas.
class AiNoteEditorService {
  static final AiNoteEditorService instance = AiNoteEditorService._();
  AiNoteEditorService._();

  /// Adiciona novos blocos Markdown/KaTeX/SVG em uma nota existente abaixo do conteúdo atual.
  Future<NoteDocument> appendContentToNote({
    required NoteDocument note,
    required String rawMarkdown,
    String sectionTitlePrefix = 'Adição IA',
  }) async {
    double maxBottom = 80.0;
    double minLeft = 80.0;

    for (final card in note.cards) {
      maxBottom = math.max(maxBottom, card.y + card.height);
      minLeft = math.min(minLeft, card.x);
    }

    for (final stroke in note.strokes) {
      maxBottom = math.max(maxBottom, stroke.boundingBox?.bottom ?? 0.0);
    }

    final blocks = rawMarkdown
        .split(RegExp(r'\n---+\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final effectiveBlocks = blocks.isNotEmpty
        ? blocks
        : CanvasCardModel.splitContentIntoBlocks(rawMarkdown)
            .where((b) => b.trim().isNotEmpty)
            .toList();

    double cursorY = maxBottom + 48.0;
    final startX = minLeft.clamp(40.0, 240.0);
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    for (int i = 0; i < effectiveBlocks.length; i++) {
      final block = effectiveBlocks[i];
      final estLines = (block.length / 55).ceil().clamp(4, 22);
      final isVisual = block.contains('```svg') || block.contains('```mermaid');
      final cardHeight = isVisual ? 340.0 : (estLines * 24.0 + 72.0);

      note.cards.add(CanvasCardModel(
        id: '${note.id}_ai_edit_${nowMs}_$i',
        title: effectiveBlocks.length == 1
            ? sectionTitlePrefix
            : '$sectionTitlePrefix ${i + 1}',
        x: startX,
        y: cursorY,
        width: 480.0,
        height: cardHeight,
        content: block,
      ));

      cursorY += cardHeight + 32.0;
    }

    note.updatedAt = DateTime.now();
    await WorkspaceStorageService.instance.saveNoteNow(note);
    return note;
  }
}
