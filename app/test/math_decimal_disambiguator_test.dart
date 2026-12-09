import 'package:connotes_app/models/cas_models.dart';
import 'package:connotes_app/services/cas/cas_ffi_service.dart';
import 'package:connotes_app/services/cas/math_decimal_disambiguator.dart';
import 'package:connotes_app/widgets/cas/math_solver_popover.dart';
import 'package:connotes_app/widgets/settings_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';

List<Offset> _rectDigitStroke(double left, double top, double width, double height) {
  return [
    Offset(left, top),
    Offset(left + width, top),
    Offset(left + width, top + height),
    Offset(left, top + height),
  ];
}

List<Offset> _commaStroke(double x, double baselineY, double digitH) {
  return [
    Offset(x, baselineY - digitH * 0.08),
    Offset(x - 1.5, baselineY + digitH * 0.14),
  ];
}

List<Offset> _midDotStroke(double x, double topY, double digitH) {
  final cy = topY + digitH * 0.5;
  return [
    Offset(x, cy - 1.0),
    Offset(x + 1.5, cy + 1.0),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MathDecimalDisambiguator display & CAS preparation', () {
    test('normalizes 4-part comma chains and BPE spaces in comma mode', () {
      const spaced = r'\frac{0, 5, 4, 8 + 1, 9, 4, 3 + 0, 25, 1, 8}{13 + 1, 9 + 1, 8}';
      final display = MathDecimalDisambiguator.normalizeDisplayLatex(
        spaced,
        DecimalSeparatorMode.comma,
      );
      expect(
        display,
        r'\frac{0,5 \cdot 4,8 + 1,9 \cdot 4,3 + 0,25 \cdot 1,8}{13 + 1,9 + 1,8}',
      );

      final prepared = MathDecimalDisambiguator.prepareForCasSolver(
        display,
        DecimalSeparatorMode.comma,
      );
      expect(
        prepared,
        r'\frac{0.5 \cdot 4.8 + 1.9 \cdot 4.3 + 0.25 \cdot 1.8}{13 + 1.9 + 1.8}',
      );

      if (CasFfiService.instance.isNativeAvailable) {
        final solveRes = CasFfiService.instance.solve(expression: prepared);
        expect(solveRes.success, isTrue);
        final numVal = double.tryParse(solveRes.numericValue ?? '');
        expect(numVal, isNotNull);
        expect(numVal!, closeTo(0.65988, 1e-4));
      }
    });

    test('normalizes 3-part comma chains including 13,0,25', () {
      expect(
        MathDecimalDisambiguator.normalizeDisplayLatex(
          '0,65,13 + 0,25 - 1,9 + 1,8,1,9',
          DecimalSeparatorMode.comma,
        ),
        r'0,65 \cdot 13 + 0,25 - 1,9 + 1,8 \cdot 1,9',
      );
      expect(
        MathDecimalDisambiguator.normalizeDisplayLatex(
          '13,0,25',
          DecimalSeparatorMode.comma,
        ),
        r'13 \cdot 0,25',
      );
    });

    test('converts English-dot beams with explicit cdot into comma decimals', () {
      expect(
        MathDecimalDisambiguator.normalizeDisplayLatex(
          r'\frac{0.5 \cdot 4.8}{13 + 1.9}',
          DecimalSeparatorMode.comma,
        ),
        r'\frac{0,5 \cdot 4,8}{13 + 1,9}',
      );
    });

    test('does not insert * after structural LaTeX braces like begin{vmatrix}', () {
      final prepared = MathDecimalDisambiguator.prepareForCasSolver(
        r'\begin{vmatrix}1 & 2 \\ 3 & 4\end{vmatrix}',
        DecimalSeparatorMode.comma,
      );
      expect(prepared, r'\begin{vmatrix}1 & 2 \\ 3 & 4\end{vmatrix}');

      final fracPrepared = MathDecimalDisambiguator.prepareForCasSolver(
        r'\frac{1}{12} 24',
        DecimalSeparatorMode.comma,
      );
      expect(fracPrepared, r'\frac{1}{12} * 24');
    });
  });

  group('MathDecimalDisambiguator stroke punctuation & reranking', () {
    test('reranks mixed scan using physical comma/dot stroke counts', () {
      const digitH = 40.0;
      const topY = 20.0;
      const baseY = topY + digitH;

      // 8 vírgulas na linha de base + 3 pontos de multiplicação centralizados
      final strokes = <List<Offset>>[];
      var x = 10.0;
      for (var i = 0; i < 3; i++) {
        // Decimal esquerdo
        strokes.add(_rectDigitStroke(x, topY, 18, digitH));
        x += 22;
        strokes.add(_commaStroke(x, baseY, digitH));
        x += 8;
        strokes.add(_rectDigitStroke(x, topY, 18, digitH));
        x += 24;
        // Ponto de multiplicação centralizado
        strokes.add(_midDotStroke(x, topY, digitH));
        x += 12;
        // Decimal direito
        strokes.add(_rectDigitStroke(x, topY, 18, digitH));
        x += 22;
        strokes.add(_commaStroke(x, baseY, digitH));
        x += 8;
        strokes.add(_rectDigitStroke(x, topY, 18, digitH));
        x += 30;
      }
      // Mais 3 vírgulas no denominador
      for (var i = 0; i < 4; i++) {
        strokes.add(_rectDigitStroke(x, topY, 18, digitH));
        x += 22;
        strokes.add(_commaStroke(x, baseY, digitH));
        x += 8;
        strokes.add(_rectDigitStroke(x, topY, 18, digitH));
        x += 26;
      }

      final profile = MathDecimalDisambiguator.analyzeStrokePunctuation(strokes);
      expect(profile.hasStrokeEvidence, isTrue);
      expect(profile.commaCount, 10);
      expect(profile.dotCount, 3);

      const mixedRaw = MathRecognitionResult(
        latex: r'\frac{0,5.4,8 + 1,9.4,3 + 0,25.1,8}{13 + 1.9 + 1,8}',
        confidence: 0.9,
        source: MathRecognitionSource.handwriting,
        canvasBounds: Rect.fromLTWH(0, 0, 400, 120),
        engine: 'rust_ort_texteller',
        alternatives: [
          r'\frac{0,5 \cdot 4,8 + 1,9 \cdot 4,3 + 0,25 \cdot 1,8}{13 + 1,9 + 1,8}',
        ],
      );

      final reranked = MathDecimalDisambiguator.rerankRecognition(
        mixedRaw,
        strokes: strokes,
        mode: DecimalSeparatorMode.comma,
      );

      expect(
        reranked.latex,
        r'\frac{0,5 \cdot 4,8 + 1,9 \cdot 4,3 + 0,25 \cdot 1,8}{13 + 1,9 + 1,8}',
      );
    });

    test('disambiguates mixed dot and comma per position from stroke geometry and strips leading =', () {
      // Simula os traços de: 220 . 18 + 121 , 47 · 7230 -> [dot, comma, dot]
      final strokes = <List<Offset>>[
        // Dígito à esquerda do 1º separador (220)
        [const Offset(10, 10), const Offset(10, 50)],
        // 1º separador: ponto pequeno no centro vertical
        [const Offset(26, 30), const Offset(28, 32)],
        // Dígito à direita (18)
        [const Offset(40, 10), const Offset(40, 50)],
        // Dígito à esquerda do 2º separador (121)
        [const Offset(120, 10), const Offset(120, 50)],
        // 2º separador: vírgula longa na linha de base descendo abaixo dos dígitos
        [const Offset(136, 40), const Offset(135, 58)],
        // Dígito à direita (47)
        [const Offset(150, 10), const Offset(150, 50)],
        // 3º separador: ponto centralizado de multiplicação
        [const Offset(172, 28), const Offset(174, 30)],
        // Dígito à direita (7230)
        [const Offset(190, 10), const Offset(190, 50)],
      ];

      final profile = MathDecimalDisambiguator.analyzeStrokePunctuation(strokes);
      expect(profile.commaCount, 1);
      expect(profile.dotCount, 2);
      expect(profile.isCommaSequence, [false, true, false]);

      const raw = MathRecognitionResult(
        latex: r'= \frac{220.18^3}{12} + 121.47^2 \cdot 7230 =',
        confidence: 0.92,
        source: MathRecognitionSource.handwriting,
        canvasBounds: Rect.fromLTWH(0, 0, 220, 70),
      );

      final reranked = MathDecimalDisambiguator.rerankRecognition(
        raw,
        strokes: strokes,
        mode: DecimalSeparatorMode.comma,
      );

      expect(
        reranked.latex,
        r'\frac{220 \cdot 18^3}{12} + 121,47^2 \cdot 7230',
      );
      expect(
        MathDecimalDisambiguator.prepareForCasSolver(
          r'= \frac{220 \cdot 18^3}{12} + 121,47^2 \cdot 7230',
          DecimalSeparatorMode.comma,
        ),
        r'\frac{220 \cdot 18^3}{12} + 121.47^2 \cdot 7230',
      );
    });
  });

  group('MathSolverPopover didUpdateWidget display sync', () {
    testWidgets('normalizes display LaTeX when recognition arrives via didUpdateWidget', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MathSolverPopover(
                recognition: const MathRecognitionResult(
                  latex: '',
                  confidence: 0.0,
                  source: MathRecognitionSource.handwriting,
                  canvasBounds: Rect.fromLTWH(0, 0, 200, 60),
                ),
                onClose: () {},
                onInsertCard: ({
                  required String title,
                  required String content,
                  required bool isFullResolution,
                }) {},
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MathSolverPopover(
                recognition: const MathRecognitionResult(
                  latex: r'\frac{0,5,4,8}{13 + 1,9}',
                  confidence: 0.95,
                  source: MathRecognitionSource.handwriting,
                  canvasBounds: Rect.fromLTWH(0, 0, 200, 60),
                  engine: 'rust_ort_texteller',
                ),
                onClose: () {},
                onInsertCard: ({
                  required String title,
                  required String content,
                  required bool isFullResolution,
                }) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Tapping the rendered Math header switches to the TextField backed by _exprController.
      await tester.tap(find.byType(Math).first);
      await tester.pump();

      expect(find.text(r'\frac{0,5 \cdot 4,8}{13 + 1,9}'), findsOneWidget);
    });
  });
}
