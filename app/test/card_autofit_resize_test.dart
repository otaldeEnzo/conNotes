import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/models/canvas_card_model.dart';
import 'package:connotes_app/widgets/svg_icon.dart';
import 'package:connotes_app/widgets/card_resizable_frame.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SvgIcon Robustness & Alias Tests', () {
    testWidgets('SvgIcon renders external icon without missing asset exception', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SvgIcon(name: 'external', size: 24, color: Colors.blue),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SvgIcon), findsOneWidget);
    });

    testWidgets('SvgIcon renders unknown key using fallback file icon without throwing', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SvgIcon(name: 'completely_unknown_non_existent_key_xyz', size: 24, color: Colors.blue),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SvgIcon), findsOneWidget);
    });
  });

  group('CanvasCardModel Min Floor & Auto-fit Tests', () {
    test('calculateMinWidth returns comfortable reading floor for standard text', () {
      final card = CanvasCardModel(
        id: 'c1',
        x: 0,
        y: 0,
        content: 'Linha curta de anotação.',
      );
      expect(card.calculateMinWidth(), greaterThanOrEqualTo(280.0));
    });

    test('calculateMinWidth expands floor for long LaTeX formulas', () {
      final shortCard = CanvasCardModel(
        id: 'c1',
        x: 0,
        y: 0,
        content: r'$$x + y = z$$',
      );
      final longCard = CanvasCardModel(
        id: 'c2',
        x: 0,
        y: 0,
        content: r'$$\int_{-\infty}^{\infty} e^{-x^2} dx = \sqrt{\pi} \quad \text{e mais formulas extensas indivisiveis aqui} \quad \sum_{n=1}^{\infty} \frac{1}{n^2}$$',
      );
      expect(longCard.calculateMinWidth(), greaterThan(shortCard.calculateMinWidth()));
    });

    test('calculateMinHeight grows when blocks are added and shrinks when removed', () {
      final baseCard = CanvasCardModel(
        id: 'c1',
        x: 0,
        y: 0,
        width: 340.0,
        content: 'Primeiro paragrafo de texto.',
      );
      final baseH = baseCard.calculateMinHeight();

      final expandedCard = CanvasCardModel(
        id: 'c1',
        x: 0,
        y: 0,
        width: 340.0,
        content: "Primeiro paragrafo de texto.\n---\n\$\$\\int_0^1 x^2 dx\$\$\n---\n```svg\n<svg viewBox=\"0 0 400 300\"></svg>\n```",
      );
      final expandedH = expandedCard.calculateMinHeight();
      expect(expandedH, greaterThan(baseH + 100.0));

      final shrunkCard = CanvasCardModel(
        id: 'c1',
        x: 0,
        y: 0,
        width: 340.0,
        content: 'Primeiro paragrafo de texto.',
      );
      final shrunkH = shrunkCard.calculateMinHeight();
      expect(shrunkH, equals(baseH));
    });

    test('hasManualSizeOverride flag preserves manual gap until snap to content', () {
      final card = CanvasCardModel(
        id: 'c1',
        x: 0,
        y: 0,
        width: 340.0,
        height: 600.0,
        hasManualSizeOverride: true,
        content: 'Texto simples',
      );
      final minH = card.calculateMinHeight();
      expect(card.height, greaterThan(minH));
      expect(card.hasManualSizeOverride, isTrue);

      final snapped = card.copyWith(
        height: minH,
        hasManualSizeOverride: false,
        isAutoFitHeight: true,
      );
      expect(snapped.height, equals(minH));
      expect(snapped.hasManualSizeOverride, isFalse);
      expect(snapped.isAutoFitHeight, isTrue);
    });
  });

  group('CardResizableFrame Clamping & Drag Interaction Tests', () {
    testWidgets('Double tap on bottom edge snaps card height to content minimum', (tester) async {
      CanvasCardModel liveCard = CanvasCardModel(
        id: 'c_snap',
        x: 0,
        y: 0,
        width: 340.0,
        height: 500.0,
        hasManualSizeOverride: true,
        content: 'Texto curto para teste de snap.',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return CardResizableFrame(
                  card: liveCard,
                  isSelected: true,
                  onUpdateCard: (updated) {
                    setState(() {
                      liveCard = updated;
                    });
                  },
                  builder: (context, size) {
                    return Container(width: size.width, height: size.height, color: Colors.blue);
                  },
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gestures = find.byType(GestureDetector);
      expect(gestures, findsWidgets);

      final bottomEdgeFinder = gestures.at(gestures.evaluate().length - 2);
      await tester.tap(bottomEdgeFinder);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(bottomEdgeFinder);
      await tester.pumpAndSettle();

      expect(liveCard.hasManualSizeOverride, isFalse);
      expect(liveCard.isAutoFitHeight, isTrue);
      expect(liveCard.height, lessThan(500.0));
    });

    test('calculateEditingMinHeight expands when raw text or formula is longer than rendered block', () {
      final card = CanvasCardModel(
        id: 'c_edit',
        x: 0,
        y: 0,
        width: 320.0,
        content: "Diagrama Vetorial\n---\nTexto base com formula",
      );
      final normalH = card.calculateMinHeight();

      final editingH = card.calculateEditingMinHeight(
        editingBlockIndex: 1,
        activeEditingText: "Texto base expandido com multiplas linhas de codigo LaTeX:\n"
            r"$$\int_{-\infty}^{\infty} e^{-x^2} dx = \sqrt{\pi}$$"
            "\nMais explicacoes matematicas detalhadas na linha 3\nE uma quarta linha longa que quebra no card.",
      );
      expect(editingH, greaterThan(normalH));
    });
  });
}
