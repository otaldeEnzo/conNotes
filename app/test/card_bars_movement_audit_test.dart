import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:connotes_app/controllers/floating_bars_spatial_coordinator.dart';
import 'package:connotes_app/controllers/floating_toolbar_dock_controller.dart';
import 'package:connotes_app/models/bar_orientation.dart';
import 'package:connotes_app/models/canvas_card_model.dart';
import 'package:connotes_app/models/floating_bar_dock_state.dart';
import 'package:connotes_app/widgets/canvas_card_widget.dart';
import 'package:connotes_app/widgets/card_format_floating_pill.dart';
import 'package:connotes_app/widgets/pdf_card_floating_pill.dart';
import 'package:connotes_app/widgets/canvas_contextual_bar_shell.dart';
import 'package:connotes_app/widgets/canvas_background_sub_bar.dart';
import 'package:connotes_app/widgets/canvas_dot_grid_painter.dart';
import 'package:connotes_app/widgets/pdf_search_pill_input.dart';
import 'package:connotes_app/services/pdf_search_engine.dart';
import 'package:connotes_app/widgets/contextual_bar_ghost_preview.dart';
import 'package:connotes_app/widgets/svg_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Auditoria do Sistema de Movimento das Barras de Cards (TDD)', () {
    late FloatingBarsSpatialCoordinator coordinator;

    setUp(() {
      coordinator = FloatingBarsSpatialCoordinator.instance;
      coordinator.clearActiveBar('pdf_card');
      coordinator.clearActiveBar('card_format');
      coordinator.clearActiveBar('media_card');
      coordinator.reattachCategory('pdf_card');
      coordinator.reattachCategory('card_format');
      coordinator.reattachCategory('media_card');
      coordinator.updateViewportAndPrimaryRect(
        viewportSize: const Size(1280, 800),
        primaryClusterRect: const Rect.fromLTWH(400, 720, 480, 44),
        leftSafeInset: 12.0,
        rightSafeInset: 12.0,
      );
    });

    test('1. Paridade 1:1 entre ContextualBarGhostPreview e Posição Final no Trilho com Anticolisão', () {
      // Simula arrasto da categoria 'pdf_card' para o trilho inferior próximo à toolbar principal
      const category = 'pdf_card';
      final barSize = coordinator.getBarSize(category, Axis.horizontal);
      coordinator.startCategoryDrag(
        category,
        const Offset(600, 750),
        cursorGlobalPosition: const Offset(600, 750),
        targetElementScreenAABB: const Rect.fromLTWH(200, 200, 400, 300),
      );

      // Simula cursor perto da base para ativar o snap no bottomRail
      coordinator.updateCategoryDragWithCursor(category, const Offset(600, 770), barSize);

      final snapZone = coordinator.getCategorySnapPreview(category);
      expect(snapZone, equals(ContextualDockZone.bottomRail));

      final previewInfo = coordinator.activeSnapPreviewInfo;
      expect(previewInfo, isNotNull);
      final previewTopLeft = previewInfo!.previewRect.topLeft;

      // Finaliza o arrasto e resolve a posição final
      coordinator.endCategoryDrag(category);

      final placement = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(200, 200, 400, 300),
        contextualBarSize: barSize,
      );

      // A posição do preview fantasma DEVE ser idêntica à posição final da barra estacionada
      expect(placement.screenOffset.dx, closeTo(previewTopLeft.dx, 0.5));
      expect(placement.screenOffset.dy, closeTo(previewTopLeft.dy, 0.5));
    });

    test('2. Rotação Invariante em Modo Floating ancorada no Drag Grip (cursor não sai do botão)', () {
      const category = 'card_format';
      coordinator.setDetachedPosition(category, const Offset(0.5, 0.2));

      final initialSizeH = coordinator.getBarSize(category, Axis.horizontal);
      final placementBefore = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: initialSizeH,
      );

      final gripBefore = placementBefore.screenOffset +
          Offset(math.min(initialSizeH.height / 2.0, 18.0), initialSizeH.height / 2.0);

      // Rotaciona para vertical com o gripCenter como pivô
      coordinator.toggleCategoryAxis(category, gripCenter: gripBefore);
      expect(coordinator.getCategoryAxis(category), equals(Axis.vertical));

      final sizeV = coordinator.getBarSize(category, Axis.vertical);
      final placementAfter = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeV,
      );

      final gripAfter = placementAfter.screenOffset +
          Offset(sizeV.width / 2.0, math.min(sizeV.width / 2.0, 18.0));

      // O botão de drag deve se manter rigorosamente na mesma posição física (distância < 1.0px)
      expect((gripBefore - gripAfter).distance, lessThan(1.0));
    });

    testWidgets('3. Isolamento de Medição da Cápsula Principal com secondaryChild Aberto', (tester) async {
      const category = 'pdf_card';
      const mainPillWidth = 320.0;
      const mainPillHeight = 44.0;
      const subPillHeight = 120.0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanvasContextualBarShell(
              categoryKey: category,
              direction: Axis.horizontal,
              openPopoversUpward: true,
              secondaryChild: Container(
                width: 240.0,
                height: subPillHeight,
                color: Colors.red,
              ),
              child: const SizedBox(
                width: mainPillWidth,
                height: mainPillHeight,
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final measured = coordinator.getBarSize(category, Axis.horizontal);

      // A cápsula principal deve reportar sua altura real (~44-50px com padding), NUNCA inflar com os 120px da sub-barra!
      expect(measured.height, lessThan(60.0));
    });

    testWidgets('4. Sincronização e Limpeza Confiável de globalIsHoveringFloatingPill no dispose()', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CanvasContextualBarShell(
              categoryKey: 'media_card',
              direction: Axis.horizontal,
              child: SizedBox(width: 200, height: 44),
            ),
          ),
        ),
      );

      // Simula mouse sobre a barra
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(tester.getCenter(find.byType(CanvasContextualBarShell)));
      await tester.pump();

      expect(globalIsHoveringFloatingPill, isTrue);

      // Desmonta o widget da árvore (card desmarcado ou deletado)
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox.shrink(),
          ),
        ),
      );
      await tester.pump();

      // globalIsHoveringFloatingPill DEVE ser resetado imediatamente para false
      expect(globalIsHoveringFloatingPill, isFalse);
    });

    test('5. Rotação Invariante da Toolbar Principal ao redor do Drag Grip', () {
      final controller = FloatingToolbarDockController.instance;
      const viewportSize = Size(1920, 1080);
      const barSizeH = Size(420, 36);

      // Simula toolbar posicionada na tela
      controller.startDrag(
        const Offset(600, 500),
        viewportSize,
        barSizeH,
      );

      const gripOffsetH = Offset(18.0, 18.0);
      final gripBefore = const Offset(600, 500) + gripOffsetH;

      // Executa rotação fornecendo a posição global do drag grip
      controller.toggleAxis(
        gripCenterGlobal: gripBefore,
        viewportSize: viewportSize,
        currentBarSize: barSizeH,
      );

      expect(controller.state.axis, equals(Axis.vertical));

      const barSizeV = Size(36, 420);
      final usableW = viewportSize.width - 12.0 - 12.0 - barSizeV.width;
      final usableH = viewportSize.height - 98.0 - 16.0 - barSizeV.height;

      final renderedX = 12.0 + (controller.state.normalizedPosition.dx * usableW);
      final renderedY = 98.0 + (controller.state.normalizedPosition.dy * usableH);

      const gripOffsetV = Offset(18.0, 18.0);
      final gripAfter = Offset(renderedX, renderedY) + gripOffsetV;

      // O botão de drag da toolbar principal deve se manter exatamente no mesmo ponto (distância < 1.0px)
      expect((gripBefore - gripAfter).distance, lessThan(1.0));
    });

    testWidgets('TEST EXACT CANVAS CARD AND PILL POSITION', (tester) async {
      final card = CanvasCardModel(
        id: 'test_card_1',
        title: 'Recorte STEM (Pág. 2)',
        cardType: CardType.media,
        x: 100,
        y: 200,
        width: 300,
        height: 200,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned(
                  left: card.x,
                  top: card.y - 60.0,
                  child: CanvasCardWidget(
                    card: card,
                    isSelected: true,
                    onUpdateCard: (_) {},
                    onSelectCard: (_) {},
                    onDeleteCard: (_) {},
                    onDuplicateCard: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final headerFinder = find.text('Recorte STEM (Pág. 2)');
      final pillFinder = find.byType(CanvasContextualBarShell);

      expect(headerFinder, findsOneWidget);
      expect(pillFinder, findsOneWidget);

      final headerRect = tester.getRect(headerFinder);
      final pillRect = tester.getRect(pillFinder);

      // Invariante essencial: A barra contextual deve estar ESTRITAMENTE acima do card/header, com folga confortável
      expect(pillRect.bottom, lessThanOrEqualTo(headerRect.top));
      expect(headerRect.top - pillRect.bottom, greaterThanOrEqualTo(18.0));
    });

    test('7. Alternância de eixo da Toolbar ancorada a trilho (bottomCenter/leftCenter) NÃO deve desacoplar para floating', () {
      final toolbarController = FloatingToolbarDockController.instance;

      // 1. Toolbar na base (bottomCenter)
      toolbarController.resetToDefault();
      expect(toolbarController.state.zone, equals(ToolbarDockZone.bottomCenter));
      expect(toolbarController.state.axis, equals(Axis.horizontal));

      // Alterna o eixo
      toolbarController.toggleAxis(
        viewportSize: const Size(1280, 800),
        currentBarSize: const Size(420, 36),
      );

      // DEVE permanecer presa ao trilho bottomCenter, mudando apenas para Axis.vertical
      expect(toolbarController.state.axis, equals(Axis.vertical));
      expect(toolbarController.state.zone, equals(ToolbarDockZone.bottomCenter));

      // Alterna de volta
      toolbarController.toggleAxis(
        viewportSize: const Size(1280, 800),
        currentBarSize: const Size(36, 420),
      );
      expect(toolbarController.state.axis, equals(Axis.horizontal));
      expect(toolbarController.state.zone, equals(ToolbarDockZone.bottomCenter));
    });

    test('8. Alternância de eixo de Barra Contextual ancorada a trilho (bottomRail/leftRail/pinned) NÃO deve desacoplar para floating', () {
      const category = 'pdf_card';

      // 1. Barra arrastada e presa ao trilho inferior (bottomRail)
      final barSize = coordinator.getBarSize(category, Axis.horizontal);
      coordinator.startCategoryDrag(
        category,
        const Offset(600, 750),
        cursorGlobalPosition: const Offset(600, 750),
        targetElementScreenAABB: const Rect.fromLTWH(200, 200, 400, 300),
      );
      coordinator.updateCategoryDragWithCursor(category, const Offset(600, 770), barSize);
      coordinator.endCategoryDrag(category);
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      // Alterna o eixo da barra no trilho
      coordinator.toggleCategoryAxis(category);
      expect(coordinator.getCategoryAxis(category), equals(Axis.vertical));
      // DEVE permanecer no trilho inferior!
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      // 2. Barra pinned ao card ao rotacionar desacopla suavemente para floating mantendo o botão sob o mouse
      coordinator.reattachCategory(category);
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.pinned));

      coordinator.toggleCategoryAxis(category);
      expect(coordinator.getCategoryAxis(category), equals(Axis.vertical));
      // DEVE desacoplar para floating para manter o botão sob o mouse ao girar!
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.floating));
    });

    test('9. Ciclo completo de 4 orientações da Toolbar: Horário (esq) e Anti-horário (dir)', () {
      final toolbar = FloatingToolbarDockController.instance;
      toolbar.resetToDefault();
      expect(toolbar.state.orientation, equals(BarOrientation.deg0));

      // Ciclo Horário (0 -> 90 -> 180 -> 270 -> 0)
      toolbar.rotate(clockwise: true);
      expect(toolbar.state.orientation, equals(BarOrientation.deg90));
      expect(toolbar.state.axis, equals(Axis.vertical));

      toolbar.rotate(clockwise: true);
      expect(toolbar.state.orientation, equals(BarOrientation.deg180));
      expect(toolbar.state.axis, equals(Axis.horizontal));
      expect(toolbar.state.orientation.isInverted, isTrue);

      toolbar.rotate(clockwise: true);
      expect(toolbar.state.orientation, equals(BarOrientation.deg270));
      expect(toolbar.state.axis, equals(Axis.vertical));
      expect(toolbar.state.orientation.isInverted, isTrue);

      toolbar.rotate(clockwise: true);
      expect(toolbar.state.orientation, equals(BarOrientation.deg0));
      expect(toolbar.state.axis, equals(Axis.horizontal));

      // Ciclo Anti-Horário (0 -> 270 -> 180 -> 90 -> 0)
      toolbar.rotate(clockwise: false);
      expect(toolbar.state.orientation, equals(BarOrientation.deg270));

      toolbar.rotate(clockwise: false);
      expect(toolbar.state.orientation, equals(BarOrientation.deg180));

      toolbar.rotate(clockwise: false);
      expect(toolbar.state.orientation, equals(BarOrientation.deg90));

      toolbar.rotate(clockwise: false);
      expect(toolbar.state.orientation, equals(BarOrientation.deg0));
    });

    test('10. Ciclo completo de 4 orientações da Barra Contextual e permanência em trilho', () {
      const category = 'media_card';
      final barSize = coordinator.getBarSize(category, Axis.horizontal);
      coordinator.startCategoryDrag(
        category,
        const Offset(600, 750),
        cursorGlobalPosition: const Offset(600, 750),
      );
      coordinator.updateCategoryDragWithCursor(category, const Offset(600, 770), barSize);
      coordinator.endCategoryDrag(category);
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg0));

      // Gira no sentido horário (clique esquerdo)
      coordinator.rotateCategory(categoryKey: category, clockwise: true);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg90));
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      coordinator.rotateCategory(categoryKey: category, clockwise: true);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg180));
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      coordinator.rotateCategory(categoryKey: category, clockwise: true);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg270));
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      coordinator.rotateCategory(categoryKey: category, clockwise: true);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg0));
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      // Gira no sentido anti-horário (clique direito)
      coordinator.rotateCategory(categoryKey: category, clockwise: false);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg270));
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      coordinator.rotateCategory(categoryKey: category, clockwise: false);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg180));
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      coordinator.rotateCategory(categoryKey: category, clockwise: false);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg90));
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));

      coordinator.rotateCategory(categoryKey: category, clockwise: false);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg0));
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.bottomRail));
    });

    testWidgets('11. ContextualBarGhostPreview no Stack renderiza quando há activeSnapPreviewInfo', (tester) async {
      const category = 'media_card';
      final barSize = coordinator.getBarSize(category, Axis.horizontal);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                ContextualBarGhostPreview(),
              ],
            ),
          ),
        ),
      );

      // Dispara o drag para o trilho esquerdo
      coordinator.startCategoryDrag(
        category,
        const Offset(200, 200),
        cursorGlobalPosition: const Offset(200, 200),
      );
      coordinator.updateCategoryDragWithCursor(category, const Offset(15, 200), barSize);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(coordinator.activeSnapPreviewInfo, isNotNull);
      final ghostFinder = find.byType(ContextualBarGhostPreview);
      expect(ghostFinder, findsOneWidget);
      final ghostRect = tester.getRect(ghostFinder);
      expect(ghostRect.width, greaterThan(0));
      expect(ghostRect.height, greaterThan(0));
    });

    testWidgets('12. Ao arrastar a barra de um card para o trilho magnético esquerdo, o ghost deve aparecer', (tester) async {
      coordinator.reattachCategory('media_card');
      final card = CanvasCardModel(
        id: 'test_card_drag',
        title: 'Recorte STEM (Pág. 2)',
        cardType: CardType.media,
        x: 200,
        y: 200,
        width: 300,
        height: 200,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                const ContextualBarGhostPreview(),
                Positioned(
                  left: card.x,
                  top: card.y - 60.0,
                  child: CanvasCardWidget(
                    card: card,
                    isSelected: true,
                    onUpdateCard: (_) {},
                    onSelectCard: (_) {},
                    onDeleteCard: (_) {},
                    onDuplicateCard: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final grip = find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'drag_grip');
      expect(grip, findsOneWidget);
      final gripCenter = tester.getCenter(grip);

      final gesture = await tester.startGesture(gripCenter);
      // Move um pouco para vencer o slop do GestureDetector e acionar onPanStart
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump();

      // Move para perto do trilho esquerdo (x = 20)
      await gesture.moveTo(const Offset(20, 300));
      await tester.pump();

      expect(coordinator.activeSnapPreviewInfo, isNotNull);
      expect(coordinator.isCategoryDragging("media_card"), isTrue);
      expect(coordinator.getCategorySnapPreview("media_card"), equals(ContextualDockZone.leftRail));

      final ghostFinder = find.byType(ContextualBarGhostPreview);
      expect(ghostFinder, findsOneWidget);

      final ghostRect = tester.getRect(ghostFinder);
      expect(ghostRect.width, greaterThan(0));
      expect(ghostRect.height, greaterThan(0));
      expect(ghostRect.left, equals(12.0)); // Trilho esquerdo com safe inset de 12.0
    });

    testWidgets('13. CardFormatFloatingPill em orientação vertical não produz nenhum erro ou aviso de RenderFlex overflowed', (tester) async {
      final card = CanvasCardModel(
        id: 'test_vertical_pill',
        title: 'Texto Vertical',
        cardType: CardType.textLatex,
        x: 100,
        y: 100,
        width: 320,
        height: 200,
      );

      final errors = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        errors.add(details);
        originalOnError?.call(details);
      };

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: CardFormatFloatingPill(
                  card: card,
                  direction: Axis.vertical,
                  onUpdateCard: (_) {},
                  onInsertSnippet: (_) {},
                  onWrapSelection: (_, __) {},
                  onApplyTextColor: (_) {},
                  onApplyFontSize: (_) {},
                  onDeleteCard: () {},
                  onDuplicateCard: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final overflowErrors = errors.where((e) => e.toString().contains('overflowed')).toList();
        expect(overflowErrors, isEmpty, reason: 'Nenhum RenderFlex overflowed deve ser gerado na vertical');
      } finally {
        FlutterError.onError = originalOnError;
      }
    });

    testWidgets('14. Disparar evento de scroll com o mouse na barra contextual altera o offset do scroll', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: CanvasContextualBarShell(
                direction: Axis.vertical,
                maxCrossLength: 120.0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(
                    15,
                    (index) => Container(
                      key: ValueKey('scroll_item_$index'),
                      height: 30,
                      width: 40,
                      color: Colors.blue,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollableFinder = find.byType(Scrollable);
      expect(scrollableFinder, findsOneWidget);
      final scrollableState = tester.state<ScrollableState>(scrollableFinder);
      expect(scrollableState.position.pixels, equals(0.0));
      expect(scrollableState.position.maxScrollExtent, greaterThan(0.0));

      final center = tester.getCenter(find.byKey(const ValueKey('scroll_item_0')));
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, 60),
        ),
      );
      await tester.pumpAndSettle();

      expect(scrollableState.position.pixels, greaterThan(0.0));
    });

    testWidgets('15. Arraste de barra de card para o trilho magnético (esquerdo e base) aciona activeSnapPreviewInfo e renderiza ContextualBarGhostPreview com as dimensões corretas', (tester) async {
      const category = 'media_card';
      final hBarSize = coordinator.getBarSize(category, Axis.horizontal);
      final vBarSize = coordinator.getBarSize(category, Axis.vertical);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                ContextualBarGhostPreview(),
              ],
            ),
          ),
        ),
      );

      // 1. Arraste para o trilho magnético esquerdo
      coordinator.startCategoryDrag(
        category,
        const Offset(200, 200),
        cursorGlobalPosition: const Offset(200, 200),
      );
      coordinator.updateCategoryDragWithCursor(category, const Offset(15, 200), hBarSize);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(coordinator.activeSnapPreviewInfo, isNotNull);
      expect(coordinator.activeSnapPreviewInfo!.zone, equals(ContextualDockZone.leftRail));
      expect(coordinator.activeSnapPreviewInfo!.previewRect.left, equals(12.0));
      expect(coordinator.activeSnapPreviewInfo!.previewRect.width, closeTo(vBarSize.width, 1e-6));
      expect(coordinator.activeSnapPreviewInfo!.previewRect.height, closeTo(vBarSize.height, 1e-6));

      final ghostFinder = find.byType(ContextualBarGhostPreview);
      expect(ghostFinder, findsOneWidget);
      final ghostRectLeft = tester.getRect(ghostFinder);
      expect(ghostRectLeft.left, equals(12.0));
      expect(ghostRectLeft.width, closeTo(vBarSize.width, 1e-6));
      expect(ghostRectLeft.height, closeTo(vBarSize.height, 1e-6));

      // 2. Arraste para o trilho magnético inferior (base)
      coordinator.updateCategoryDragWithCursor(category, const Offset(400, 780), hBarSize);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(coordinator.activeSnapPreviewInfo, isNotNull);
      expect(coordinator.activeSnapPreviewInfo!.zone, equals(ContextualDockZone.bottomRail));
      expect(coordinator.activeSnapPreviewInfo!.previewRect.bottom, equals(800.0 - 16.0));
      expect(coordinator.activeSnapPreviewInfo!.previewRect.width, equals(hBarSize.width));
      expect(coordinator.activeSnapPreviewInfo!.previewRect.height, equals(hBarSize.height));

      final ghostRectBottom = tester.getRect(ghostFinder);
      expect(ghostRectBottom.bottom, closeTo(800.0 - 16.0, 1e-6));
      expect(ghostRectBottom.width, closeTo(hBarSize.width, 1e-6));
      expect(ghostRectBottom.height, closeTo(hBarSize.height, 1e-6));

      coordinator.endCategoryDrag(category);
    });

    test('16. Duas barras sobrepostas no trilho esquerdo (ex: media_card e card_format) se repelem colinearmente mantendo o mesmo X (12.0), deslizando uma abaixo da outra no eixo Y, sem criar colunas paralelas', () {
      coordinator.reattachCategory('media_card');
      coordinator.reattachCategory('card_format');
      coordinator.updateViewportAndPrimaryRect(
        viewportSize: const Size(1280, 1200),
        primaryClusterRect: Rect.zero,
        leftSafeInset: 12.0,
        rightSafeInset: 12.0,
      );

      final size1 = coordinator.getBarSize('media_card', Axis.vertical);
      final size2 = coordinator.getBarSize('card_format', Axis.vertical);

      // Posiciona media_card no trilho esquerdo
      coordinator.startCategoryDrag('media_card', const Offset(12, 100));
      coordinator.updateCategoryDragWithCursor('media_card', const Offset(12, 100));
      coordinator.endCategoryDrag('media_card');

      final placement1 = coordinator.resolveContextualBar(
        categoryKey: 'media_card',
        targetElementScreenAABB: const Rect.fromLTWH(200, 200, 300, 200),
        contextualBarSize: size1,
      );
      expect(placement1.screenOffset.dx, equals(12.0));

      // Posiciona card_format exatamente na mesma coordenada no trilho esquerdo
      coordinator.startCategoryDrag('card_format', const Offset(12, 100));
      coordinator.updateCategoryDragWithCursor('card_format', const Offset(12, 100));
      coordinator.endCategoryDrag('card_format');

      final placement2 = coordinator.resolveContextualBar(
        categoryKey: 'card_format',
        targetElementScreenAABB: const Rect.fromLTWH(200, 200, 300, 200),
        contextualBarSize: size2,
      );

      // Ambas as barras devem se manter rigorosamente com X cravado em 12.0 (sem colunas paralelas de 56px)
      expect(placement1.screenOffset.dx, equals(12.0));
      expect(placement2.screenOffset.dx, equals(12.0));

      // As barras devem ter deslizado colinearmente no eixo Y
      expect(placement2.screenOffset.dy, isNot(equals(placement1.screenOffset.dy)));
      expect(placement2.screenOffset.dy, greaterThanOrEqualTo(placement1.screenOffset.dy + size1.height));

      final rect1 = Rect.fromLTWH(placement1.screenOffset.dx, placement1.screenOffset.dy, size1.width, size1.height);
      final rect2 = Rect.fromLTWH(placement2.screenOffset.dx, placement2.screenOffset.dy, size2.width, size2.height);
      expect(rect1.overlaps(rect2), isFalse);
    });

    test('17. Duas barras sobrepostas no trilho inferior se repelem colinearmente mantendo o mesmo Y, deslizando uma ao lado da outra no eixo X, sem empilhar acima', () {
      coordinator.reattachCategory('media_card');
      coordinator.reattachCategory('card_format');
      coordinator.updateViewportAndPrimaryRect(
        viewportSize: const Size(1280, 800),
        primaryClusterRect: Rect.zero,
        leftSafeInset: 12.0,
        rightSafeInset: 12.0,
      );

      final size1 = coordinator.getBarSize('media_card', Axis.horizontal);
      final size2 = coordinator.getBarSize('card_format', Axis.horizontal);

      // Posiciona media_card no trilho inferior
      coordinator.startCategoryDrag('media_card', const Offset(200, 780));
      coordinator.updateCategoryDragWithCursor('media_card', const Offset(200, 780));
      coordinator.endCategoryDrag('media_card');

      final placement1 = coordinator.resolveContextualBar(
        categoryKey: 'media_card',
        targetElementScreenAABB: const Rect.fromLTWH(200, 200, 300, 200),
        contextualBarSize: size1,
      );

      // Posiciona card_format na mesma coordenada no trilho inferior
      coordinator.startCategoryDrag('card_format', const Offset(200, 780));
      coordinator.updateCategoryDragWithCursor('card_format', const Offset(200, 780));
      coordinator.endCategoryDrag('card_format');

      final placement2 = coordinator.resolveContextualBar(
        categoryKey: 'card_format',
        targetElementScreenAABB: const Rect.fromLTWH(200, 200, 300, 200),
        contextualBarSize: size2,
      );

      // Ambas as barras devem se manter rigorosamente com o mesmo Y cravado na base (sem empilhamento vertical)
      expect(placement1.screenOffset.dy, equals(800.0 - 16.0 - 44.0));
      expect(placement2.screenOffset.dy, equals(800.0 - 16.0 - 44.0));

      // As barras devem ter deslizado colinearmente no eixo X
      expect(placement2.screenOffset.dx, isNot(equals(placement1.screenOffset.dx)));

      final rect1 = Rect.fromLTWH(placement1.screenOffset.dx, placement1.screenOffset.dy, size1.width, size1.height);
      final rect2 = Rect.fromLTWH(placement2.screenOffset.dx, placement2.screenOffset.dy, size2.width, size2.height);
      expect(rect1.overlaps(rect2), isFalse);
    });

    test('18. Rotação horária (botão esquerdo) e anti-horária (botão direito) de uma barra de card mantém o centro do drag grip invariante sob a mesma coordenada do mouse', () {
      coordinator.updateViewportAndPrimaryRect(
        viewportSize: const Size(1920, 1080),
        primaryClusterRect: Rect.zero,
        leftSafeInset: 12.0,
        rightSafeInset: 12.0,
      );

      const category = 'card_format';
      coordinator.setDetachedPosition(category, const Offset(0.5, 0.52));

      final sizeH = coordinator.getBarSize(category, Axis.horizontal);
      final sizeV = coordinator.getBarSize(category, Axis.vertical);

      final p0 = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeH,
      );
      final grip0 = p0.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg0, sizeH);

      // Sentido Horário (0° -> 90° -> 180° -> 270° -> 0°)
      // 0° -> 90°
      coordinator.rotateCategory(categoryKey: category, clockwise: true, gripCenter: grip0);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg90));
      final p90 = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeV,
      );
      final grip90 = p90.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg90, sizeV);
      expect((grip90 - grip0).distance, lessThan(1.0));

      // 90° -> 180°
      coordinator.rotateCategory(categoryKey: category, clockwise: true, gripCenter: grip90);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg180));
      final p180 = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeH,
      );
      final grip180 = p180.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg180, sizeH);
      expect((grip180 - grip0).distance, lessThan(1.0));

      // 180° -> 270°
      coordinator.rotateCategory(categoryKey: category, clockwise: true, gripCenter: grip180);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg270));
      final p270 = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeV,
      );
      final grip270 = p270.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg270, sizeV);
      expect((grip270 - grip0).distance, lessThan(1.0));

      // 270° -> 0°
      coordinator.rotateCategory(categoryKey: category, clockwise: true, gripCenter: grip270);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg0));
      final p0Final = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeH,
      );
      final grip0Final = p0Final.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg0, sizeH);
      expect((grip0Final - grip0).distance, lessThan(1.0));

      // Sentido Anti-Horário (0° -> 270° -> 180° -> 90° -> 0°)
      // 0° -> 270°
      coordinator.rotateCategory(categoryKey: category, clockwise: false, gripCenter: grip0);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg270));
      final pCcw270 = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeV,
      );
      final gripCcw270 = pCcw270.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg270, sizeV);
      expect((gripCcw270 - grip0).distance, lessThan(1.0));

      // 270° -> 180°
      coordinator.rotateCategory(categoryKey: category, clockwise: false, gripCenter: gripCcw270);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg180));
      final pCcw180 = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeH,
      );
      final gripCcw180 = pCcw180.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg180, sizeH);
      expect((gripCcw180 - grip0).distance, lessThan(1.0));

      // 180° -> 90°
      coordinator.rotateCategory(categoryKey: category, clockwise: false, gripCenter: gripCcw180);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg90));
      final pCcw90 = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeV,
      );
      final gripCcw90 = pCcw90.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg90, sizeV);
      expect((gripCcw90 - grip0).distance, lessThan(1.0));

      // 90° -> 0°
      coordinator.rotateCategory(categoryKey: category, clockwise: false, gripCenter: gripCcw90);
      expect(coordinator.getCategoryOrientation(category), equals(BarOrientation.deg0));
      final pCcw0 = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(100, 100, 300, 200),
        contextualBarSize: sizeH,
      );
      final gripCcw0 = pCcw0.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg0, sizeH);
      expect((gripCcw0 - grip0).distance, lessThan(1.0));

      // Rotação a partir do estado PINNED: o botão permanece matematicamente sob o mouse
      coordinator.reattachCategory(category);
      final pinnedPlacement = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(600, 400, 300, 200),
        contextualBarSize: sizeH,
      );
      final pinnedGrip = pinnedPlacement.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg0, sizeH);

      coordinator.rotateCategory(categoryKey: category, clockwise: true, gripCenter: pinnedGrip);
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.floating));
      final rotFromPinnedPlacement = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(600, 400, 300, 200),
        contextualBarSize: sizeV,
      );
      final rotGrip = rotFromPinnedPlacement.screenOffset + FloatingBarsSpatialCoordinator.getGripOffsetForOrientation(BarOrientation.deg90, sizeV);
      expect((rotGrip - pinnedGrip).distance, lessThan(1.0));
    });

    test('19. Rotação horária e anti-horária da Toolbar mantém o centro do drag grip invariante sob a mesma coordenada do mouse', () {
      final toolbar = FloatingToolbarDockController.instance;
      const viewportSize = Size(1920, 1080);
      const barSizeH = Size(420, 36);
      const barSizeV = Size(36, 420);

      // Simula toolbar posicionada na tela em modo floating
      toolbar.startDrag(
        const Offset(800, 550),
        viewportSize,
        barSizeH,
      );
      toolbar.endDrag();

      final grip0 = const Offset(800, 550) + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg0, barSizeH);

      // Rotação Horária (0° -> 90° -> 180° -> 270° -> 0°)
      // 0° -> 90°
      toolbar.rotate(clockwise: true, gripCenterGlobal: grip0, viewportSize: viewportSize, currentBarSize: barSizeH);
      expect(toolbar.state.orientation, equals(BarOrientation.deg90));
      Offset pos90 = Offset(
        12.0 + (toolbar.state.normalizedPosition.dx * (viewportSize.width - 24.0 - barSizeV.width)),
        98.0 + (toolbar.state.normalizedPosition.dy * (viewportSize.height - 98.0 - 16.0 - barSizeV.height)),
      );
      final grip90 = pos90 + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg90, barSizeV);
      expect((grip90 - grip0).distance, lessThan(1.0));

      // 90° -> 180°
      toolbar.rotate(clockwise: true, gripCenterGlobal: grip90, viewportSize: viewportSize, currentBarSize: barSizeV);
      expect(toolbar.state.orientation, equals(BarOrientation.deg180));
      Offset pos180 = Offset(
        12.0 + (toolbar.state.normalizedPosition.dx * (viewportSize.width - 24.0 - barSizeH.width)),
        98.0 + (toolbar.state.normalizedPosition.dy * (viewportSize.height - 98.0 - 16.0 - barSizeH.height)),
      );
      final grip180 = pos180 + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg180, barSizeH);
      expect((grip180 - grip0).distance, lessThan(1.0));

      // 180° -> 270°
      toolbar.rotate(clockwise: true, gripCenterGlobal: grip180, viewportSize: viewportSize, currentBarSize: barSizeH);
      expect(toolbar.state.orientation, equals(BarOrientation.deg270));
      Offset pos270 = Offset(
        12.0 + (toolbar.state.normalizedPosition.dx * (viewportSize.width - 24.0 - barSizeV.width)),
        98.0 + (toolbar.state.normalizedPosition.dy * (viewportSize.height - 98.0 - 16.0 - barSizeV.height)),
      );
      final grip270 = pos270 + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg270, barSizeV);
      expect((grip270 - grip0).distance, lessThan(1.0));

      // 270° -> 0°
      toolbar.rotate(clockwise: true, gripCenterGlobal: grip270, viewportSize: viewportSize, currentBarSize: barSizeV);
      expect(toolbar.state.orientation, equals(BarOrientation.deg0));
      Offset pos0Final = Offset(
        12.0 + (toolbar.state.normalizedPosition.dx * (viewportSize.width - 24.0 - barSizeH.width)),
        98.0 + (toolbar.state.normalizedPosition.dy * (viewportSize.height - 98.0 - 16.0 - barSizeH.height)),
      );
      final grip0Final = pos0Final + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg0, barSizeH);
      expect((grip0Final - grip0).distance, lessThan(1.0));

      // Rotação Anti-Horária (0° -> 270° -> 180° -> 90° -> 0°)
      // 0° -> 270°
      toolbar.rotate(clockwise: false, gripCenterGlobal: grip0, viewportSize: viewportSize, currentBarSize: barSizeH);
      expect(toolbar.state.orientation, equals(BarOrientation.deg270));
      Offset posCcw270 = Offset(
        12.0 + (toolbar.state.normalizedPosition.dx * (viewportSize.width - 24.0 - barSizeV.width)),
        98.0 + (toolbar.state.normalizedPosition.dy * (viewportSize.height - 98.0 - 16.0 - barSizeV.height)),
      );
      final gripCcw270 = posCcw270 + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg270, barSizeV);
      expect((gripCcw270 - grip0).distance, lessThan(1.0));

      // 270° -> 180°
      toolbar.rotate(clockwise: false, gripCenterGlobal: gripCcw270, viewportSize: viewportSize, currentBarSize: barSizeV);
      expect(toolbar.state.orientation, equals(BarOrientation.deg180));
      Offset posCcw180 = Offset(
        12.0 + (toolbar.state.normalizedPosition.dx * (viewportSize.width - 24.0 - barSizeH.width)),
        98.0 + (toolbar.state.normalizedPosition.dy * (viewportSize.height - 98.0 - 16.0 - barSizeH.height)),
      );
      final gripCcw180 = posCcw180 + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg180, barSizeH);
      expect((gripCcw180 - grip0).distance, lessThan(1.0));

      // 180° -> 90°
      toolbar.rotate(clockwise: false, gripCenterGlobal: gripCcw180, viewportSize: viewportSize, currentBarSize: barSizeH);
      expect(toolbar.state.orientation, equals(BarOrientation.deg90));
      Offset posCcw90 = Offset(
        12.0 + (toolbar.state.normalizedPosition.dx * (viewportSize.width - 24.0 - barSizeV.width)),
        98.0 + (toolbar.state.normalizedPosition.dy * (viewportSize.height - 98.0 - 16.0 - barSizeV.height)),
      );
      final gripCcw90 = posCcw90 + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg90, barSizeV);
      expect((gripCcw90 - grip0).distance, lessThan(1.0));

      // 90° -> 0°
      toolbar.rotate(clockwise: false, gripCenterGlobal: gripCcw90, viewportSize: viewportSize, currentBarSize: barSizeV);
      expect(toolbar.state.orientation, equals(BarOrientation.deg0));
      Offset posCcw0 = Offset(
        12.0 + (toolbar.state.normalizedPosition.dx * (viewportSize.width - 24.0 - barSizeH.width)),
        98.0 + (toolbar.state.normalizedPosition.dy * (viewportSize.height - 98.0 - 16.0 - barSizeH.height)),
      );
      final gripCcw0 = posCcw0 + FloatingToolbarDockController.getGripOffsetForOrientation(BarOrientation.deg0, barSizeH);
      expect((gripCcw0 - grip0).distance, lessThan(1.0));
    });

    test('20. Arrasto de Barra Vertical para o Trilho Esquerdo Ativa Ghost Preview e Ancoragem LeftRail', () {
      const category = 'media_card';
      final barSizeV = coordinator.getBarSize(category, Axis.vertical);

      // Simula início de arrasto da barra vertical no centro-esquerda da tela
      coordinator.startCategoryDrag(
        category,
        const Offset(250, 300),
        cursorGlobalPosition: const Offset(265, 318),
        targetElementScreenAABB: const Rect.fromLTWH(300, 200, 400, 300),
      );

      // Usuário arrasta a barra em direção ao trilho esquerdo (cursor a 25px da margem esquerda)
      coordinator.updateCategoryDragWithCursor(category, const Offset(37, 280), barSizeV);

      // O trilho esquerdo DEVE ser detectado imediatamente
      final snapZone = coordinator.getCategorySnapPreview(category);
      expect(snapZone, equals(ContextualDockZone.leftRail));

      final previewInfo = coordinator.activeSnapPreviewInfo;
      expect(previewInfo, isNotNull);
      expect(previewInfo!.zone, equals(ContextualDockZone.leftRail));
      expect(previewInfo.axis, equals(Axis.vertical));
      expect(previewInfo.previewRect.left, equals(12.0)); // margem esquerda (leftSafeInset)
      expect(previewInfo.previewRect.width, equals(barSizeV.width));

      // Finaliza o arrasto e verifica ancoragem
      coordinator.endCategoryDrag(category);
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.leftRail));
      expect(coordinator.getCategoryAxis(category), equals(Axis.vertical));

      final placement = coordinator.resolveContextualBar(
        categoryKey: category,
        targetElementScreenAABB: const Rect.fromLTWH(300, 200, 400, 300),
        contextualBarSize: barSizeV,
      );
      expect(placement.screenOffset.dx, equals(12.0));
      expect(placement.screenOffset.dy, equals(previewInfo.previewRect.top));
    });

    test('21. Arrasto de Barra Vertical para o Trilho Direito Ativa Ghost Preview e Ancoragem RightRail', () {
      const category = 'card_format';
      final barSizeV = coordinator.getBarSize(category, Axis.vertical);

      coordinator.startCategoryDrag(
        category,
        const Offset(900, 250),
        cursorGlobalPosition: const Offset(915, 268),
        targetElementScreenAABB: const Rect.fromLTWH(600, 200, 400, 300),
      );

      // Cursor a 20px da margem direita (1280 - 12 - 20 = 1248)
      coordinator.updateCategoryDragWithCursor(category, const Offset(1250, 320), barSizeV);

      final snapZone = coordinator.getCategorySnapPreview(category);
      expect(snapZone, equals(ContextualDockZone.rightRail));

      final previewInfo = coordinator.activeSnapPreviewInfo;
      expect(previewInfo, isNotNull);
      expect(previewInfo!.zone, equals(ContextualDockZone.rightRail));
      expect(previewInfo.previewRect.right, equals(1280.0 - 12.0)); // rightSafeInset

      coordinator.endCategoryDrag(category);
      expect(coordinator.getCategoryDockZone(category), equals(ContextualDockZone.rightRail));
    });

    testWidgets('22. ContextualBarGhostPreview Renderiza em Stack com Positioned e Moscaro Glow sem Erro', (tester) async {
      final key = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              key: key,
              children: const [
                ContextualBarGhostPreview(),
              ],
            ),
          ),
        ),
      );

      // Inicialmente sem preview, deve retornar Positioned com child SizedBox.shrink
      expect(find.byType(ContextualBarGhostPreview), findsOneWidget);
      expect(coordinator.activeSnapPreviewInfo, isNull);

      // Ativa preview simulando arrasto para trilho esquerdo
      const category = 'media_card';
      final barSizeV = coordinator.getBarSize(category, Axis.vertical);
      coordinator.startCategoryDrag(
        category,
        const Offset(200, 200),
        cursorGlobalPosition: const Offset(215, 218),
      );
      coordinator.updateCategoryDragWithCursor(category, const Offset(30, 250), barSizeV);

      await tester.pumpAndSettle();

      // Ghost preview ativo visível na árvore
      expect(coordinator.activeSnapPreviewInfo, isNotNull);
      final previewFinder = find.byType(ContextualBarGhostPreview);
      expect(previewFinder, findsOneWidget);

      // Finaliza o drag e verifica que volta ao estado oculto
      coordinator.endCategoryDrag(category);
      await tester.pumpAndSettle();
      expect(coordinator.activeSnapPreviewInfo, isNull);
    });

    testWidgets('23. Regressão CanvasScaffold: clearActiveBar(stroke_selection) não apaga o Ghost Preview das barras de Card (card_format, media_card, pdf_card)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                // Reproduz exatamente a ordem de build do CanvasScaffold (linha 2222 antes da linha 2515):
                // quando não há seleção de traços, chama clearActiveBar('stroke_selection') a cada notificação do coordinator.
                ListenableBuilder(
                  listenable: coordinator,
                  builder: (context, _) {
                    coordinator.clearActiveBar('stroke_selection');
                    return const SizedBox.shrink();
                  },
                ),
                const ContextualBarGhostPreview(),
              ],
            ),
          ),
        ),
      );

      for (final category in ['card_format', 'media_card', 'pdf_card']) {
        final barSizeH = coordinator.getBarSize(category, Axis.horizontal);

        // Início do drag no meio da tela
        coordinator.startCategoryDrag(
          category,
          const Offset(400, 300),
          cursorGlobalPosition: const Offset(418, 322),
        );
        await tester.pump();

        // 1. Aproxima do trilho esquerdo (LeftRail)
        coordinator.updateCategoryDragWithCursor(category, const Offset(35, 300), barSizeH);
        await tester.pump();

        expect(coordinator.activeSnapPreviewInfo, isNotNull, reason: 'Ghost deve existir para $category no leftRail');
        expect(coordinator.activeSnapPreviewInfo!.zone, equals(ContextualDockZone.leftRail));
        final rectLeft = tester.getRect(find.byType(ContextualBarGhostPreview));
        expect(rectLeft.left, equals(12.0));
        expect(rectLeft.width, greaterThan(0));
        expect(rectLeft.height, greaterThan(0));

        // 2. Aproxima do trilho direito (RightRail)
        coordinator.updateCategoryDragWithCursor(category, const Offset(1255, 300), barSizeH);
        await tester.pump();

        expect(coordinator.activeSnapPreviewInfo, isNotNull, reason: 'Ghost deve existir para $category no rightRail');
        expect(coordinator.activeSnapPreviewInfo!.zone, equals(ContextualDockZone.rightRail));
        final rectRight = tester.getRect(find.byType(ContextualBarGhostPreview));
        expect(rectRight.right, equals(1280.0 - 12.0));
        expect(rectRight.width, greaterThan(0));

        // 3. Aproxima do trilho inferior (BottomRail)
        coordinator.updateCategoryDragWithCursor(category, const Offset(600, 770), barSizeH);
        await tester.pump();

        expect(coordinator.activeSnapPreviewInfo, isNotNull, reason: 'Ghost deve existir para $category no bottomRail');
        expect(coordinator.activeSnapPreviewInfo!.zone, equals(ContextualDockZone.bottomRail));
        final rectBottom = tester.getRect(find.byType(ContextualBarGhostPreview));
        expect(rectBottom.width, greaterThan(0));
        expect(rectBottom.height, greaterThan(0));

        coordinator.endCategoryDrag(category);
        await tester.pump();
      }
    });

    testWidgets('24. Sub-barra de IA e Modos de Exibição no modo vertical abre como Asa Horizontal (height: 34.0, Row) sem overflow', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final card = CanvasCardModel(
        id: 'test_pdf_wing',
        title: 'Documento STEM',
        cardType: CardType.pdf,
        x: 100,
        y: 100,
        width: 320,
        height: 400,
      );

      final errors = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        errors.add(details);
      };

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: PdfCardFloatingPill(
                  card: card,
                  direction: Axis.vertical,
                  onUpdateCard: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Clica no botão de IA (ícone sparkle) para abrir a sub-barra de ações de IA
        final aiBtnFinder = find.byWidgetPredicate(
          (w) => w is SvgIcon && w.name == 'sparkle',
        );
        expect(aiBtnFinder, findsAtLeastNWidgets(1));
        await tester.tap(aiBtnFinder.first);
        await tester.pumpAndSettle();

        // A sub-barra 'subpill_ai' deve estar aberta na árvore
        final aiSubPillFinder = find.byKey(const ValueKey('subpill_ai'));
        expect(aiSubPillFinder, findsOneWidget);

        // A asa horizontal DEVE ter altura de 34.0px e largura maior que a barra vertical
        final subPillSize = tester.getSize(aiSubPillFinder);
        expect(subPillSize.height, closeTo(34.0, 1.0));
        expect(subPillSize.width, greaterThan(120.0));

        // Todos os botões textuais estão presentes e sem erro de layout
        expect(find.textContaining('Resumir'), findsOneWidget);
        expect(find.textContaining('LaTeX'), findsOneWidget);
        expect(find.textContaining('Diagrama'), findsOneWidget);
        expect(find.textContaining('Flashcards'), findsOneWidget);
        expect(errors, isEmpty);

        // 2. Fecha com o botão de fechar (close)
        final closeBtn = find.byWidgetPredicate(
          (w) => w is SvgIcon && w.name == 'close',
        );
        expect(closeBtn, findsOneWidget);
        await tester.tap(closeBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('subpill_ai')), findsNothing);
      } finally {
        FlutterError.onError = originalOnError;
      }
    });

    testWidgets('25. Transição e animação fluida (SlideTransition + ScaleTransition + FadeTransition) da Asa Horizontal', (tester) async {
      final card = CanvasCardModel(
        id: 'test_pdf_anim',
        title: 'Doc Anim',
        cardType: CardType.pdf,
        x: 100,
        y: 100,
        width: 320,
        height: 400,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PdfCardFloatingPill(
                card: card,
                direction: Axis.vertical,
                onUpdateCard: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Clica no botão de IA
      final aiBtn = find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'sparkle').first;
      await tester.tap(aiBtn);
      
      // Meio da animação (100ms)
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SlideTransition), findsWidgets);
      expect(find.byType(FadeTransition), findsWidgets);
      expect(find.byType(ScaleTransition), findsWidgets);

      // Finaliza a animação
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('subpill_ai')), findsOneWidget);
    });

    testWidgets('26. Alinhamento Vertical Dinâmico: Asa se alinha ao centro de seu respectivo botão ativo', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final card = CanvasCardModel(
        id: 'test_pdf_align',
        title: 'Doc Align',
        cardType: CardType.pdf,
        x: 100,
        y: 100,
        width: 320,
        height: 400,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PdfCardFloatingPill(
                card: card,
                direction: Axis.vertical,
                onUpdateCard: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Abre Modos de Exibição (camadas)
      final layersBtn = find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'layers').first;
      await tester.tap(layersBtn);
      await tester.pumpAndSettle();

      final displayModesFinder = find.byKey(const ValueKey('subpill_display_modes'));
      expect(displayModesFinder, findsOneWidget);
      final displayModesTop = tester.getTopLeft(displayModesFinder).dy;

      // Fecha Modos de Exibição
      await tester.tap(layersBtn);
      await tester.pumpAndSettle();

      // 2. Abre Ações de IA (sparkle)
      final aiBtn = find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'sparkle').first;
      await tester.tap(aiBtn);
      await tester.pumpAndSettle();

      final aiFinder = find.byKey(const ValueKey('subpill_ai'));
      expect(aiFinder, findsOneWidget);
      final aiTop = tester.getTopLeft(aiFinder).dy;

      // O botão de IA fica substancialmente mais abaixo que o de camadas na barra vertical.
      // Portanto, o alinhamento Y da asa de IA DEVE ser significativamente maior que o de modos de exibição (> 150px de diferença).
      expect(aiTop, greaterThan(displayModesTop + 150.0));
    });

    testWidgets('27. Persistência de Saída: Sub-barra executa animação de saída antes de sumir da árvore', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final card = CanvasCardModel(
        id: 'test_pdf_exit_anim',
        title: 'Doc Exit Anim',
        cardType: CardType.pdf,
        x: 100,
        y: 100,
        width: 320,
        height: 400,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PdfCardFloatingPill(
                card: card,
                direction: Axis.vertical,
                onUpdateCard: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Abre IA
      final aiBtn = find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'sparkle').first;
      await tester.tap(aiBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('subpill_ai')), findsOneWidget);

      // Fecha IA clicando novamente no botão
      await tester.tap(aiBtn);
      // Avança apenas 50ms (no meio da animação de saída de 150ms)
      await tester.pump(const Duration(milliseconds: 50));

      // A sub-barra AINDA DEVE existir na árvore (não foi descartada instantaneamente em 0ms)
      expect(find.byKey(const ValueKey('subpill_ai')), findsOneWidget);

      // Avança até o término completo da animação
      await tester.pumpAndSettle();

      // Agora sim foi removida da árvore
      expect(find.byKey(const ValueKey('subpill_ai')), findsNothing);
    });

    testWidgets('28. PDF Search Sub-Pill no modo vertical abre como Asa com campo de texto e controles', (tester) async {
      final card = CanvasCardModel(
        id: 'pdf_test_search',
        title: 'Doc Search',
        cardType: CardType.pdf,
        x: 100,
        y: 100,
        width: 320,
        height: 400,
        pdfPath: 'test.pdf',
        totalPdfPages: 5,
      );

      final searchEngine = PdfSearchEngine();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PdfCardFloatingPill(
                card: card,
                direction: Axis.vertical,
                searchEngine: searchEngine,
                onUpdateCard: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Clica no botão de busca (ícone 'search')
      final searchBtn = find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'search').first;
      await tester.tap(searchBtn);
      await tester.pumpAndSettle();

      // A sub-barra de busca deve estar aberta
      final subPillFinder = find.byKey(const ValueKey('subpill_search'));
      expect(subPillFinder, findsOneWidget);

      // Deve conter o TextField para digitação
      expect(find.descendant(of: subPillFinder, matching: find.byType(TextField)), findsOneWidget);

      // Deve conter os chevrons de navegação de busca
      expect(find.descendant(of: subPillFinder, matching: find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'chevron_up')), findsOneWidget);
      expect(find.descendant(of: subPillFinder, matching: find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'chevron_down')), findsOneWidget);

      // Digita no campo de busca
      await tester.enterText(find.byType(TextField), 'integral');
      await tester.pumpAndSettle();

      // Clica no botão de fechar a busca
      final closeBtn = find.descendant(of: subPillFinder, matching: find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'close'));
      expect(closeBtn, findsOneWidget);
      await tester.tap(closeBtn);
      await tester.pumpAndSettle();

      // Sub-barra fechada
      expect(find.byKey(const ValueKey('subpill_search')), findsNothing);
    });

    testWidgets('29. CanvasBackgroundSubBar renderiza os 4 estilos e emite seleção com Moscaro styling', (tester) async {
      CanvasBackgroundType selectedBg = CanvasBackgroundType.dotGrid;
      bool wasClosed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: CanvasBackgroundSubBar(
                currentBackground: selectedBg,
                direction: Axis.vertical,
                onClose: () => wasClosed = true,
                onSelectBackground: (newBg) {
                  selectedBg = newBg;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Deve conter os 4 estilos
      expect(find.text('Dot Grid'), findsOneWidget);
      expect(find.text('Isométrico'), findsOneWidget);
      expect(find.text('Pautado'), findsOneWidget);
      expect(find.text('Em Branco'), findsOneWidget);

      // Seleciona Pautado
      await tester.tap(find.text('Pautado'));
      await tester.pumpAndSettle();
      expect(selectedBg, equals(CanvasBackgroundType.pautado));

      // Seleciona Em Branco
      await tester.tap(find.text('Em Branco'));
      await tester.pumpAndSettle();
      expect(selectedBg, equals(CanvasBackgroundType.emBranco));

      // Clica no botão de fechar
      final closeIcon = find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'close');
      expect(closeIcon, findsOneWidget);
      await tester.tap(closeIcon);
      await tester.pumpAndSettle();
      expect(wasClosed, isTrue);
    });

    testWidgets('30. HitTest e Interatividade do Campo de Busca e Chevrons na Asa Vertical', (tester) async {
      final card = CanvasCardModel(
        id: 'pdf_test_hittest',
        title: 'Doc HitTest',
        cardType: CardType.pdf,
        x: 100,
        y: 100,
        width: 320,
        height: 400,
        pdfPath: 'test.pdf',
        totalPdfPages: 5,
      );

      final searchEngine = PdfSearchEngine();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PdfCardFloatingPill(
                card: card,
                direction: Axis.vertical,
                searchEngine: searchEngine,
                onUpdateCard: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Abre busca
      final searchBtn = find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'search').first;
      await tester.tap(searchBtn);
      await tester.pumpAndSettle();

      // Clica diretamente no TextField
      final textFieldFinder = find.byType(TextField);
      expect(textFieldFinder, findsOneWidget);
      await tester.tap(textFieldFinder);
      await tester.pumpAndSettle();

      // Digita texto
      await tester.enterText(textFieldFinder, 'termo');
      await tester.pumpAndSettle();
      expect(find.text('termo'), findsOneWidget);

      // Clica no chevron de próxima ocorrência dentro da subbarra de busca
      final nextBtn = find.descendant(
        of: find.byKey(const ValueKey('subpill_search')),
        matching: find.byWidgetPredicate((w) => w is SvgIcon && w.name == 'chevron_down'),
      );
      expect(nextBtn, findsOneWidget);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();
    });

    test('31. Rotação em trilho vertical (leftCenter e rightCenter) mantém o centro do drag grip imóvel sob a mesma coordenada de tela', () {
      final toolbar = FloatingToolbarDockController.instance;
      const viewportSize = Size(1920, 1080);
      const barSizeH = Size(420, 44);
      const barSizeV = Size(44, 420);

      // Ancorado no trilho esquerdo (leftCenter) na vertical
      toolbar.value = const FloatingBarDockState(
        zone: ToolbarDockZone.leftCenter,
        normalizedPosition: Offset(0.0, 0.4),
        orientation: BarOrientation.deg90,
      );

      // Em modo vertical no trilho esquerdo:
      // pillX = 12.0 (leftSafeInset). Grip está em x = 12.0 + 22.0 = 34.0
      const oldUsableH = 1080.0 - 98.0 - 16.0 - 420.0;
      final gripVerticalY = 98.0 + (0.4 * oldUsableH) + 18.0;
      final gripBefore = Offset(34.0, gripVerticalY);

      // 1. Rotação anti-horária (botão esquerdo) em leftCenter:
      // Vai de deg90 (vertical) para deg0 (horizontal)
      toolbar.rotate(
        clockwise: false,
        gripCenterGlobal: gripBefore,
        viewportSize: viewportSize,
        currentBarSize: barSizeV,
      );
      expect(toolbar.state.orientation, equals(BarOrientation.deg0));
      expect(toolbar.state.zone, equals(ToolbarDockZone.leftCenter));

      // No modo horizontal no trilho esquerdo:
      // pillX = leftSafeInset + (vertThickness / 2) - horizGripX = 12.0 + 22.0 - 18.0 = 16.0
      // gripX = pillX + 18.0 = 34.0!
      final horizPillX = 12.0 + (44.0 / 2.0) - 18.0;
      const newUsableH = 1080.0 - 98.0 - 16.0 - 44.0;
      final horizPillY = 98.0 + (toolbar.state.normalizedPosition.dy * newUsableH);
      final gripAfter = Offset(horizPillX + 18.0, horizPillY + 22.0);

      expect((gripAfter - gripBefore).distance, lessThan(1.0), reason: 'Grip deve permanecer estritamente imóvel no mesmo ponto');

      // 2. Rotação horária (botão direito) de volta para deg90
      toolbar.rotate(
        clockwise: true,
        gripCenterGlobal: gripAfter,
        viewportSize: viewportSize,
        currentBarSize: barSizeH,
      );
      expect(toolbar.state.orientation, equals(BarOrientation.deg90));
      final finalPillY = 98.0 + (toolbar.state.normalizedPosition.dy * oldUsableH);
      final gripFinal = Offset(12.0 + 22.0, finalPillY + 18.0);
      expect((gripFinal - gripBefore).distance, lessThan(1.0));

      // 3. Trilho direito (rightCenter)
      toolbar.value = const FloatingBarDockState(
        zone: ToolbarDockZone.rightCenter,
        normalizedPosition: Offset(1.0, 0.4),
        orientation: BarOrientation.deg90,
      );
      final rightGripBefore = Offset(1920.0 - 12.0 - 22.0, gripVerticalY);

      // Rotação anti-horária (botão esquerdo) em rightCenter:
      // Vai de deg90 para deg180 (horizontal com grip na direita)
      toolbar.rotate(
        clockwise: false,
        gripCenterGlobal: rightGripBefore,
        viewportSize: viewportSize,
        currentBarSize: barSizeV,
      );
      expect(toolbar.state.orientation, equals(BarOrientation.deg180));
      expect(toolbar.state.zone, equals(ToolbarDockZone.rightCenter));

      // pillX em rightCenter horizontal:
      // pillX = (1920 - 12 - 22) - (420 - 18) = 1886 - 402 = 1484
      // gripX = 1484 + 402 = 1886 = 1920 - 12 - 22!
      final rightHorizPillX = (1920.0 - 12.0 - 22.0) - (420.0 - 18.0);
      final rightHorizPillY = 98.0 + (toolbar.state.normalizedPosition.dy * newUsableH);
      final rightGripAfter = Offset(rightHorizPillX + (420.0 - 18.0), rightHorizPillY + 22.0);

      expect((rightGripAfter - rightGripBefore).distance, lessThan(1.0), reason: 'Grip no trilho direito deve permanecer estritamente imóvel');
    });
  });
}
