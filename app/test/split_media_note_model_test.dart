import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/models/split_media_canvas_binding_model.dart';
import 'package:connotes_app/models/split_media_item_model.dart';
import 'package:connotes_app/widgets/ink_models.dart';
import 'package:connotes_app/widgets/note_models.dart';

void main() {
  group('SplitMediaNoteState', () {
    test('mantém canvas independente por página de PDF', () {
      final state = SplitMediaNoteState();
      final pdf = SplitMediaItemModel(
        id: 'pdf_1',
        type: SplitMediaType.pdf,
        title: 'Calculo I',
        localPath: '/tmp/calculo.pdf',
        orderIndex: 0,
        totalPages: 5,
      );
      state.mediaItems.add(pdf);
      state.activeMediaId = pdf.id;

      final page0 = state.getOrCreateBinding(pdf.id, 0);
      final page1 = state.getOrCreateBinding(pdf.id, 1);

      page0.strokes.add(
        InkStroke(
          id: 'stroke_p0',
          color: const Color(0xFF00E1FF),
          strokeWidth: 2.0,
          points: [StrokePoint(point: const Offset(10, 20))],
        ),
      );

      expect(page0.strokes.length, 1);
      expect(page1.strokes.length, 0);
      expect(state.getOrCreateBinding(pdf.id, 0).strokes.first.id, 'stroke_p0');
    });

    test('reordena mídias e limpa bindings ao remover mídia', () {
      final state = SplitMediaNoteState();
      final m1 = SplitMediaItemModel(
        id: 'm1',
        type: SplitMediaType.pdf,
        title: 'Lista 1',
        localPath: '/tmp/l1.pdf',
        orderIndex: 0,
        totalPages: 3,
      );
      final m2 = SplitMediaItemModel(
        id: 'm2',
        type: SplitMediaType.image,
        title: 'Diagrama',
        localPath: '/tmp/diag.png',
        orderIndex: 1,
      );
      state.mediaItems.addAll([m1, m2]);
      state.activeMediaId = m1.id;
      state.getOrCreateBinding(m1.id, 0);
      state.getOrCreateBinding(m2.id, 0);

      state.reorderMedia(0, 2);
      expect(state.mediaItems.map((e) => e.id).toList(), ['m2', 'm1']);
      expect(state.mediaItems[0].orderIndex, 0);
      expect(state.mediaItems[1].orderIndex, 1);

      state.removeMedia('m1');
      expect(state.mediaItems.length, 1);
      expect(state.activeMediaId, 'm2');
      expect(
        state.canvasBindings.containsKey(SplitMediaCanvasBindingModel.makeKey('m1', 0)),
        isFalse,
      );
      expect(
        state.canvasBindings.containsKey(SplitMediaCanvasBindingModel.makeKey('m2', 0)),
        isTrue,
      );
    });

    test('round-trip completo em NoteDocument.toCnCanvasMap / fromCnCanvasMap', () {
      final state = SplitMediaNoteState(
        activeMediaId: 'm_pdf',
        splitRatio: 0.42,
        isMediaOnLeft: false,
        focusMode: SplitMediaFocusMode.split,
        mediaItems: [
          SplitMediaItemModel(
            id: 'm_pdf',
            type: SplitMediaType.pdf,
            title: 'Apostila',
            localPath: '/tmp/apostila.pdf',
            orderIndex: 0,
            totalPages: 5,
            lastPageIndex: 2,
          ),
        ],
      );
      state.getOrCreateBinding('m_pdf', 2).panX = 120.0;

      final doc = NoteDocument(
        id: 'split_doc_1',
        title: 'Aula 01',
        noteType: NoteType.splitMedia,
        splitMediaState: state,
      );

      final map = doc.toCnCanvasMap();
      final restored = NoteDocument.fromCnCanvasMap(map);

      expect(restored.noteType, NoteType.splitMedia);
      expect(restored.splitMediaState, isNotNull);
      expect(restored.splitMediaState!.mediaItems.length, 1);
      expect(restored.splitMediaState!.mediaItems.first.lastPageIndex, 2);
      expect(restored.splitMediaState!.splitRatio, closeTo(0.42, 0.001));
      expect(restored.splitMediaState!.isMediaOnLeft, isFalse);
      expect(
        restored.splitMediaState!.getOrCreateBinding('m_pdf', 2).panX,
        closeTo(120.0, 0.001),
      );
    });
  });
}
