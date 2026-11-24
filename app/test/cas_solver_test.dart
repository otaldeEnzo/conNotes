import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/models/canvas_card_model.dart';
import 'package:connotes_app/models/cas_models.dart';
import 'package:connotes_app/services/cas/cas_ffi_service.dart';
import 'package:connotes_app/services/cas/math_hwr_model_manager.dart';
import 'package:connotes_app/services/cas/math_region_recognizer_service.dart';
import 'package:connotes_app/services/cas/math_stroke_rasterizer.dart';
import 'package:connotes_app/services/cas/math_vision_ai_service.dart';
import 'package:connotes_app/widgets/canvas_dot_grid_painter.dart';
import 'package:connotes_app/widgets/cas/cas_card_formatter.dart';
import 'package:connotes_app/widgets/cas/math_solver_popover.dart';
import 'package:connotes_app/widgets/ink_models.dart';
import 'package:connotes_app/widgets/selection_models.dart';
import 'package:connotes_app/widgets/toolbar_pill.dart';

void main() {
  group('CasFfiService & Rust CAS Integration', () {
    test('solves algebraic, calculus, geometry, and degree expressions', () {
      final resQuad = CasFfiService.instance.solve(
        expression: 'x^2 - 5x + 6 = 0',
      );
      expect(resQuad.success, isTrue);
      expect(resQuad.steps, isNotEmpty);

      if (CasFfiService.instance.isNativeAvailable) {
        final deriv = CasFfiService.instance.solve(
          expression: r'\frac{d}{dx}(x^3)',
        );
        expect(deriv.success, isTrue);
        expect(deriv.resultPlain, contains('x'));

        final trigDeg = CasFfiService.instance.solve(
          expression: r'\sin(30^\circ)',
          angleMode: CasAngleMode.rad,
        );
        expect(trigDeg.success, isTrue);
        expect(trigDeg.detectedDegrees, isTrue);
        expect(trigDeg.numericValue, '0.5');

        final geo = CasFfiService.instance.solve(
          expression: 'area_triangle_sides(3, 4, 5)',
        );
        expect(geo.success, isTrue);
        expect(geo.numericValue, '6');

        final sqrtEq = CasFfiService.instance.solve(
          expression: r'(x - 1)^2 - x = \sqrt{x}',
        );
        expect(sqrtEq.success, isTrue);
        expect(sqrtEq.usedNumericFallback, isTrue);
        expect(sqrtEq.resultPlain, contains('0.198'));

        final infSeries = CasFfiService.instance.solve(
          expression: r'(b) \sum_{n=1}^{\infty} \frac{sen^2 n}{2^n}',
        );
        if (infSeries.success && infSeries.numericValue != null) {
          expect(double.parse(infSeries.numericValue!), closeTo(0.637465, 0.002));
        }

        final deep = '${'(' * 80}x${')' * 80}';
        final dosRes = CasFfiService.instance.solve(expression: deep);
        if (!dosRes.success) {
          expect(dosRes.error, isNotNull);
        }
      }
    });

    test('MathHwrModelManager enforces HTTPS + HuggingFace host allowlist', () {
      expect(
        MathHwrModelManager.isAllowedModelUri(
          Uri.parse('https://huggingface.co/breezedeus/pix2text-mfr-1.5/resolve/main/tokenizer.json'),
        ),
        isTrue,
      );
      expect(
        MathHwrModelManager.isAllowedModelUri(Uri.parse('http://huggingface.co/model.onnx')),
        isFalse,
      );
      expect(
        MathHwrModelManager.isAllowedModelUri(Uri.parse('https://evil.example.com/model.onnx')),
        isFalse,
      );
    });
  });

  group('MathRegionRecognizerService', () {
    test('extracts LaTeX math from intersecting card and detects degrees', () async {
      final card = CanvasCardModel(
        id: 'card_1',
        x: 100,
        y: 100,
        width: 240,
        height: 120,
        content: r'$$\sin(30^\circ) + \cos(60^\circ)$$',
      );

      final res = await MathRegionRecognizerService.recognizeRegion(
        selection: const MathRegionSelection(
          screenRect: Rect.fromLTWH(90, 90, 260, 140),
        ),
        cards: [card],
        strokes: const [],
        panOffset: Offset.zero,
        zoomScale: 1.0,
      );

      expect(res.source, MathRecognitionSource.card);
      expect(res.detectedDegrees, isTrue);
      expect(res.latex, r'\sin(30^\circ) + \cos(60^\circ)');
    });

    test('applies InkStroke.transform and lasso polygon hit-testing', () async {
      // Stroke sits inside selection ONLY after applying transform (+150, +150)
      final shiftedStroke = InkStroke(
        id: 's1',
        color: Colors.white,
        strokeWidth: 3.0,
        transform: const Offset(150, 150),
        points: [
          StrokePoint(point: const Offset(10, 20)),
          StrokePoint(point: const Offset(10, 60)),
        ],
      );

      final lasso = <Offset>[
        const Offset(140, 140),
        const Offset(210, 140),
        const Offset(210, 230),
        const Offset(140, 230),
      ];

      final res = await MathRegionRecognizerService.recognizeRegion(
        selection: MathRegionSelection(
          screenRect: const Rect.fromLTWH(140, 140, 70, 90),
          screenLassoPoints: lasso,
          isLasso: true,
        ),
        cards: const [],
        strokes: [shiftedStroke],
        panOffset: Offset.zero,
        zoomScale: 1.0,
      );

      expect(res.source, MathRecognitionSource.handwriting);
      if (CasFfiService.instance.isNativeAvailable) {
        expect(res.latex, contains('1'));
      }
    });

    test('shouldTreatAsLasso distinguishes closed loops from straight drags', () {
      final straight = List.generate(
        15,
        (i) => Offset(i * 10.0, i * 8.0),
      );
      expect(MathRegionRecognizerService.shouldTreatAsLasso(straight), isFalse);

      final loop = List.generate(24, (i) {
        final a = (i / 23.0) * 2 * math.pi;
        return Offset(100 + 50 * math.cos(a), 100 + 50 * math.sin(a));
      });
      expect(MathRegionRecognizerService.shouldTreatAsLasso(loop), isTrue);
    });
  });

  group('MathSolverPopover & ToolbarPill UI', () {
    testWidgets('MathSolverPopover renders, edits, toggles RAD/DEG, expands steps, and inserts card',
        (tester) async {
      String? insertedTitle;
      String? insertedContent;
      bool? insertedFull;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MathSolverPopover(
                recognition: const MathRecognitionResult(
                  latex: '2 + 3',
                  confidence: 1.0,
                  source: MathRecognitionSource.card,
                  canvasBounds: Rect.fromLTWH(0, 0, 100, 50),
                ),
                onClose: () {},
                onInsertCard: ({
                  required String title,
                  required String content,
                  required bool isFullResolution,
                }) {
                  insertedTitle = title;
                  insertedContent = content;
                  insertedFull = isFullResolution;
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Motor CAS Local'), findsOneWidget);
      expect(find.text('RAD'), findsOneWidget);
      expect(find.text('DEG'), findsOneWidget);
      expect(find.textContaining('Passo a passo'), findsOneWidget);

      // Toggle DEG mode
      await tester.tap(find.text('DEG'));
      await tester.pumpAndSettle();

      // Expandir operation button exists
      expect(find.text('Expandir'), findsOneWidget);

      // Expand step-by-step
      await tester.tap(find.textContaining('Passo a passo'));
      await tester.pumpAndSettle();

      // Insert Result
      await tester.tap(find.text('Inserir Resultado'));
      await tester.pumpAndSettle();
      expect(insertedTitle, 'Resultado CAS');
      expect(insertedFull, isFalse);
      expect(insertedContent, isNotNull);

      // Insert Full Resolution
      await tester.tap(find.text('Inserir Resolucao'));
      await tester.pumpAndSettle();
      expect(insertedTitle, 'Resolucao CAS');
      expect(insertedFull, isTrue);
    });

    testWidgets('MathSolverPopover shows loading indicator and error banner safely',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MathSolverPopover(
                recognition: const MathRecognitionResult(
                  latex: '',
                  confidence: 0.0,
                  source: MathRecognitionSource.image,
                  canvasBounds: Rect.fromLTWH(0, 0, 100, 50),
                  error: 'Erro controlado de teste',
                ),
                isRecognizing: true,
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

      expect(find.text('Reconhecendo expressao com modelo local...'), findsOneWidget);
      expect(find.text('Erro controlado de teste'), findsOneWidget);
      expect(find.text('Imagem/PDF'), findsOneWidget);
    });

    testWidgets('ToolbarPill displays CAS Math button and triggers callback', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ToolbarPill(
              currentBackground: CanvasBackgroundType.dotGrid,
              onBackgroundChanged: (_) {},
              onSelectPen: () {},
              onSelectEraser: () {},
              onSelectShapes: () {},
              onSelectTool: () {},
              isSelectActive: false,
              onSelectLaser: () {},
              onToggleRuler: () {},
              onToggleCards: () {},
              isCasMathActive: true,
              onToggleCasMath: () => tapped = true,
              selectionType: SelectionType.rectangle,
              onToggleAI: () {},
              isAIOpen: false,
              isPenActive: true,
              isEraserActive: false,
              activePenPreset: const PenSlotPreset(
                id: 'p1',
                name: 'Padrao',
                color: Colors.white,
                strokeWidth: 2.0,
              ),
              onUndo: () {},
              onRedo: () {},
              canUndo: false,
              canRedo: false,
              onToggleGridMenu: () {},
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      final casTooltip = find.byTooltip('Motor CAS Local (Ctrl + M)');
      expect(casTooltip, findsOneWidget);
      await tester.tap(casTooltip);
      expect(tapped, isTrue);
    });
  });

  group('Hybrid Stage 2 Vision AI & Rasterizer', () {
    test('MathVisionAiService.sanitizeLatexOutput strips wrappers and rejects error prose', () {
      expect(
        MathVisionAiService.sanitizeLatexOutput('```latex\n\\int x\\,dx\n```'),
        r'\int x\,dx',
      );
      expect(
        MathVisionAiService.sanitizeLatexOutput(r'$$\displaystyle \left(x - 1\right)^2 = \sqrt{x}$$'),
        r'(x - 1)^2 = \sqrt{x}',
      );
      expect(
        MathVisionAiService.sanitizeLatexOutput(r'\[ \left|\frac{1}{x}\right| > 0 \]'),
        r'|\frac{1}{x}| > 0',
      );
      expect(
        MathVisionAiService.sanitizeLatexOutput('Falha na conexão com o Gemini: timeout'),
        isNull,
      );
      expect(
        MathVisionAiService.sanitizeLatexOutput('Erro no servidor Ollama local (500)'),
        isNull,
      );
    });

    test('MathStrokeRasterizer.rasterizeStrokesToPng produces valid PNG header', () async {
      final png = await MathStrokeRasterizer.rasterizeStrokesToPng(const [
        [Offset(10, 10), Offset(10, 90)],
        [Offset(30, 50), Offset(90, 50)],
      ]);
      expect(png, isNotNull);
      expect(png!.length, greaterThan(8));
      expect(png.sublist(0, 4), equals(const [0x89, 0x50, 0x4E, 0x47]));
    });
  });

  group('CasCardFormatter', () {
    test('wrapDisplayLatex strips redundant delimiters and wraps in \$\$', () {
      expect(CasCardFormatter.wrapDisplayLatex('  x = 2  '), r'$$x = 2$$');
      expect(CasCardFormatter.wrapDisplayLatex(r'$$x = 2$$'), r'$$x = 2$$');
      expect(CasCardFormatter.wrapDisplayLatex(r'$x = 2$'), r'$$x = 2$$');
      expect(CasCardFormatter.wrapDisplayLatex(r'\[x = 2\]'), r'$$x = 2$$');
      expect(CasCardFormatter.wrapDisplayLatex(r'\(x = 2\)'), r'$$x = 2$$');
      expect(CasCardFormatter.wrapDisplayLatex(r'$$\[x = 2\]$$'), r'$$x = 2$$');
      expect(CasCardFormatter.wrapDisplayLatex('   '), isEmpty);
      expect(CasCardFormatter.wrapDisplayLatex(r'$$$$'), isEmpty);
    });

    test('formatResultContent formats resultLatex as display LaTeX', () {
      const res = CasSolveResult(
        success: true,
        parsedLatex: 'x = 3',
        resultPlain: 'x = 3',
        resultLatex: r'$x = 3$',
        resolvedOperation: 'solve',
      );
      expect(CasCardFormatter.formatResultContent(res), r'$$x = 3$$');

      const emptyRes = CasSolveResult(
        success: true,
        parsedLatex: '',
        resultPlain: '',
        resultLatex: '',
        resolvedOperation: 'solve',
      );
      expect(CasCardFormatter.formatResultContent(emptyRes), isEmpty);
    });

    test('formatResolutionContent formats expression, steps, and result', () {
      const res = CasSolveResult(
        success: true,
        parsedLatex: r'x^2 - 4 = 0',
        resultPlain: 'x = -2, 2',
        resultLatex: r'$$x \in \{-2, 2\}$$',
        resolvedOperation: 'solve',
        steps: [
          CasStep(
            title: 'Fatoracao',
            explanation: 'Diferenca de quadrados',
            latex: r'(x - 2)(x + 2) = 0',
          ),
          CasStep(
            title: 'Raizes',
            explanation: '',
            latex: r'x = 2 \lor x = -2',
          ),
          CasStep(
            title: '',
            explanation: 'Verificacao concluida',
            latex: '',
          ),
        ],
      );

      final formatted = CasCardFormatter.formatResolutionContent(res);
      expect(formatted, contains('**Expressao**\n\$\$x^2 - 4 = 0\$\$'));
      expect(formatted, contains('**Passo a passo**'));
      expect(formatted, contains('1. **Fatoracao**: Diferenca de quadrados'));
      expect(formatted, contains(r'$$(x - 2)(x + 2) = 0$$'));
      expect(formatted, contains('2. **Raizes**'));
      expect(formatted, contains(r'$$x = 2 \lor x = -2$$'));
      expect(formatted, contains('3. Verificacao concluida'));
      expect(formatted, contains('**Resultado**\n\$\$x \\in \\{-2, 2\\}\$\$'));
    });
  });
}
