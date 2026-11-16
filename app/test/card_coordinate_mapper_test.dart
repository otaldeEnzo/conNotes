import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/models/canvas_card_model.dart';
import '../lib/models/card_annotation_models.dart';
import '../lib/widgets/ink_models.dart';

void main() {
  group('CardCoordinateMapper', () {
    test('Mapeia coordenadas de imagem (CardType.media) com resize livre, rotação e espelhamento', () {
      final mediaCard = CanvasCardModel(
        id: 'img_1',
        x: 100,
        y: 200,
        width: 400,
        height: 200 + CanvasCardModel.mediaHeaderHeight,
        cardType: CardType.media,
      );

      final rect = CardCoordinateMapper.getContentRect(mediaCard)!;
      expect(rect, equals(Rect.fromLTWH(100, 200 + CanvasCardModel.mediaHeaderHeight, 400, 200)));

      // Centro do corpo da imagem -> (0.5, 0.5)
      final centerNorm = CardCoordinateMapper.canvasToNormalized(rect.center, rect);
      expect(centerNorm.dx, closeTo(0.5, 1e-6));
      expect(centerNorm.dy, closeTo(0.5, 1e-6));

      // Ponto (200, 228 + 50) -> (0.25, 0.25)
      final pNorm = CardCoordinateMapper.canvasToNormalized(
        const Offset(200, 200 + CanvasCardModel.mediaHeaderHeight + 50),
        rect,
      );
      expect(pNorm.dx, closeTo(0.25, 1e-6));
      expect(pNorm.dy, closeTo(0.25, 1e-6));

      // Após resize livre para 800x100, o ponto normalizado acompanha proporcionalmente
      final localAfterResize = CardCoordinateMapper.normalizedToLocal(pNorm, const Size(800, 100));
      expect(localAfterResize.dx, closeTo(200, 1e-6));
      expect(localAfterResize.dy, closeTo(25, 1e-6));

      // Round-trip com rotação 90° e espelhamento horizontal
      final rotNorm = CardCoordinateMapper.canvasToNormalized(
        Offset(rect.left + 100, rect.top + 50),
        rect,
        quarterTurns: 1,
        flipH: true,
      );
      final rotLocal = CardCoordinateMapper.normalizedToLocal(
        rotNorm,
        rect.size,
        quarterTurns: 1,
        flipH: true,
      );
      expect(rotLocal.dx, closeTo(100, 1e-5));
      expect(rotLocal.dy, closeTo(50, 1e-5));
    });

    test('Hit-test em PDF nos modos singlePage, continuous e grid', () {
      // Modo contínuo com 3 páginas
      final pdfCard = CanvasCardModel(
        id: 'pdf_1',
        x: 50,
        y: 100,
        width: 400,
        height: 1800,
        cardType: CardType.pdf,
        pdfDisplayMode: PdfDisplayMode.continuous,
        totalPdfPages: 3,
        originalAspectRatio: 0.8, // pageH = 400 / 0.8 = 500
        pdfPageGap: 40,
      );

      // Página 1: top = 128, height = 500
      final hit1 = CardCoordinateMapper.hitTestCardContent(const Offset(200, 300), [pdfCard]);
      expect(hit1, isNotNull);
      expect(hit1!.pageNumber, equals(1));

      // Gap entre página 1 e 2 (128 + 500 = 628 até 668) -> null
      final hitGap = CardCoordinateMapper.hitTestCardContent(const Offset(200, 645), [pdfCard]);
      expect(hitGap, isNull);

      // Página 2: top = 668, height = 500
      final hit2 = CardCoordinateMapper.hitTestCardContent(const Offset(200, 800), [pdfCard]);
      expect(hit2, isNotNull);
      expect(hit2!.pageNumber, equals(2));

      // Modo grade
      final gridPdf = pdfCard.copyWith(pdfDisplayMode: PdfDisplayMode.grid);
      final hitGrid2 = CardCoordinateMapper.hitTestCardContent(const Offset(350, 250), [gridPdf]);
      expect(hitGrid2, isNotNull);
      expect(hitGrid2!.pageNumber, equals(2));
    });
  });

  group('Serialização de Anotações Ancoradas', () {
    test('AnchoredTextNote toJson/fromJson', () {
      const note = AnchoredTextNote(
        id: 'n1',
        relX: 0.25,
        relY: 0.6,
        relWidth: 0.4,
        text: 'Fórmula de Euler',
        fontSize: 15.0,
        colorValue: 0xFF00E5FF,
        pageNumber: 3,
      );
      final restored = AnchoredTextNote.fromJson(note.toJson());
      expect(restored.id, equals('n1'));
      expect(restored.relX, equals(0.25));
      expect(restored.relY, equals(0.6));
      expect(restored.text, equals('Fórmula de Euler'));
      expect(restored.pageNumber, equals(3));
    });

    test('InkStroke com normalizedPoints e parentPageNumber toJson/fromJson', () {
      final stroke = InkStroke(
        id: 's1',
        points: [StrokePoint(point: const Offset(100, 100))],
        normalizedPoints: [StrokePoint(point: const Offset(0.5, 0.5), pressure: 0.8)],
        color: Colors.cyan,
        strokeWidth: 3.0,
        parentCardId: 'pdf_1',
        parentPageNumber: 2,
      );
      final restored = InkStroke.fromJson(stroke.toJson());
      expect(restored.parentCardId, equals('pdf_1'));
      expect(restored.parentPageNumber, equals(2));
      expect(restored.normalizedPoints, isNotNull);
      expect(restored.normalizedPoints!.first.point, equals(const Offset(0.5, 0.5)));
    });
  });
}
