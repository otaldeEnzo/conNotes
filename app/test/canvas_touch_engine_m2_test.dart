import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/controllers/canvas_input_context.dart';
import 'package:connotes_app/handlers/pan_zoom_input_handler.dart';
import 'package:connotes_app/models/canvas_card_model.dart';
import 'package:connotes_app/services/settings_service.dart';
import 'package:connotes_app/widgets/canvas_input_router.dart';
import 'package:connotes_app/widgets/ink_models.dart';
import 'package:connotes_app/widgets/laser_pointer.dart';
import 'package:connotes_app/widgets/note_models.dart';
import 'package:connotes_app/widgets/selection_models.dart';
import 'package:connotes_app/widgets/settings_models.dart';
import 'package:connotes_app/widgets/smart_shapes.dart';
import 'package:connotes_app/widgets/stem_protractor_model.dart';
import 'package:connotes_app/widgets/stem_ruler_model.dart';
import 'package:connotes_app/services/cards_telemetry_controller.dart';
import 'package:connotes_app/widgets/ephemeral_zoom_toast.dart';
import 'package:connotes_app/widgets/undo_commands.dart';

class _FakeCanvasInputContext implements CanvasInputContext {
  @override
  NoteDocument? currentNote = NoteDocument(
    id: 'test_note',
    title: 'Test Note',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  @override
  String activeTool = 'pen';

  @override
  void setActiveTool(String tool) {
    activeTool = tool;
  }

  @override
  SelectionState selectionState = SelectionState.empty();

  @override
  SelectionType selectionType = SelectionType.lasso;

  @override
  Offset panOffset = Offset.zero;

  @override
  double zoomScale = 1.0;

  @override
  Offset? mousePos;

  @override
  double smoothedPressure = 0.5;

  @override
  int lastPointerTimestampMs = 0;

  @override
  Offset? lastPointerCanvasPoint;

  @override
  ShapeType activeShapeType = ShapeType.rectangle;

  @override
  bool isGridMenuOpen = false;

  @override
  StemRulerState rulerState = const StemRulerState();

  @override
  StemProtractorState protractorState = const StemProtractorState();

  @override
  String? selectedCardId;

  @override
  LaserPointerEngine laserEngine = LaserPointerEngine();

  @override
  double eraserRadius = 24.0;

  @override
  bool isPalmRejectionEnabled = true;

  bool interactingCalled = false;
  bool eraseCalled = false;
  EraserMode? lastEraserMode;
  bool undoCalled = false;
  bool redoCalled = false;

  @override
  void eraseStrokesNear(Offset canvasPoint, {EraserMode? mode}) {
    eraseCalled = true;
    lastEraserMode = mode;
  }

  @override
  void scheduleEraseCommit() {}

  @override
  Color? sampleColorAt(Offset canvasPoint) => null;

  @override
  CanvasCardModel? findCardAtPoint(Offset canvasPoint) => null;

  @override
  void attachStrokeToCard(String cardId, String strokeId) {}

  @override
  void hideUIElementsOnInteraction() {}

  @override
  void incrementCommittedStrokes() {}

  @override
  void incrementStrokesVersion() {}

  @override
  void insertCardAt(Offset canvasPoint) {}

  @override
  void openMediaLightbox(String cardId) {}

  @override
  void pushCommand(UndoCommand command, {required bool execute, NoteDocument? note}) {}

  @override
  void scheduleAutoSave() {}

  @override
  void selectCard(String? id) {
    selectedCardId = id;
  }

  @override
  void setInteracting() {
    interactingCalled = true;
  }

  @override
  void triggerHapticFeedback() {}

  @override
  void triggerSelectionUpdate() {}

  @override
  void updateMousePos(Offset? pos) {
    mousePos = pos;
  }

  @override
  void updatePointerInfo(int timestampMs, Offset? canvasPoint) {
    lastPointerTimestampMs = timestampMs;
    lastPointerCanvasPoint = canvasPoint;
  }

  @override
  void updateProtractorState(StemProtractorState state) {
    protractorState = state;
  }

  @override
  void updateRulerState(StemRulerState state) {
    rulerState = state;
  }

  @override
  void updateSelectionState(SelectionState state) {
    selectionState = state;
  }

  @override
  void updateSmoothedPressure(double pressure) {
    smoothedPressure = pressure;
  }

  @override
  void onBarrelButtonPressed({required bool isPressed, Offset? position}) {}

  @override
  void onInvertedStylusChanged({required bool isInverted}) {}

  @override
  void onPalmContactRejected({required Offset position, required double contactSize}) {}

  @override
  void onStylusHover({Offset? position, double? pressure, double? tilt, double? distance}) {}

  @override
  void undo() {
    undoCalled = true;
  }

  @override
  void redo() {
    redoCalled = true;
  }

  @override
  void onLongPressCanvas({required Offset screenPoint, required Offset canvasPoint}) {}

  @override
  void onTripleSwipeGesture() {}
}

void main() {
  group('Milestone 2: Touch Engine & Stylus Strict Rejection', () {
    test('Settings models have enableStylusOnlyDrawing = true by default', () {
      const defaultSettings = AppSettingsState();
      expect(defaultSettings.enableStylusOnlyDrawing, isTrue);

      final deserialized = AppSettingsState.fromJson({});
      expect(deserialized.enableStylusOnlyDrawing, isTrue);
    });

    test('PanZoomInputHandler.handleMultiTouchTransform atomic calculation and invariant projection', () {
      final panNotifier = ValueNotifier<Offset>(const Offset(-50, -50));
      final zoomNotifier = ValueNotifier<double>(1.0);
      bool interactingCalled = false;

      final handler = PanZoomInputHandler(
        panNotifier: panNotifier,
        zoomNotifier: zoomNotifier,
        onInteracting: () => interactingCalled = true,
        onScheduleBounceCheck: () {},
      );

      handler.handleMultiTouchTransform(
        previousCentroid: const Offset(200, 200),
        currentCentroid: const Offset(220, 220),
        scaleRatio: 1.25,
      );

      expect(interactingCalled, isTrue);
      expect(zoomNotifier.value, equals(1.25));

      // Invariant: focalInCanvas = (200 - (-50), 200 - (-50)) / 1.0 = (250, 250)
      // rawPan = (220, 220) - (250 * 1.25, 250 * 1.25) = (220 - 312.5, 220 - 312.5) = (-92.5, -92.5)
      expect(panNotifier.value.dx, closeTo(-92.5, 0.001));
      expect(panNotifier.value.dy, closeTo(-92.5, 0.001));
    });

    test('PanZoomInputHandler.handleMultiTouchTransform applies consistent rubberbanding', () {
      final panNotifier = ValueNotifier<Offset>(Offset.zero);
      final zoomNotifier = ValueNotifier<double>(1.0);

      final handler = PanZoomInputHandler(
        panNotifier: panNotifier,
        zoomNotifier: zoomNotifier,
        onInteracting: () {},
        onScheduleBounceCheck: () {},
      );

      handler.handleMultiTouchTransform(
        previousCentroid: const Offset(100, 100),
        currentCentroid: const Offset(300, 300),
        scaleRatio: 1.0,
      );

      // focalInCanvas = (100, 100)
      // rawPan = (300, 300) - (100 * 1.0, 100 * 1.0) = (200, 200)
      // rubberband logarítmico = 30.0 * ln(1.0 + 200 / 30.0) ≈ 61.106
      expect(panNotifier.value.dx, closeTo(61.106, 0.05));
      expect(panNotifier.value.dy, closeTo(61.106, 0.05));
    });

    testWidgets('Strict finger rejection in default Stylus-Only mode', (WidgetTester tester) async {
      final fakeContext = _FakeCanvasInputContext();
      final strokeUpdateNotifier = ValueNotifier<int>(0);
      final selectionUpdateNotifier = ValueNotifier<int>(0);
      final panNotifier = ValueNotifier<Offset>(Offset.zero);
      final zoomNotifier = ValueNotifier<double>(1.0);
      final committedStrokes = <InkStroke>[];

      const activePenPreset = PenSlotPreset(
        id: 'slot_1',
        name: 'Pen',
        color: Colors.white,
        strokeWidth: 2.0,
      );

      SettingsService.instance.updateSettingsInMemory(const AppSettingsState(
        enableStylusOnlyDrawing: true,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanvasInputRouter(
              canvasContext: fakeContext,
              activePenPreset: activePenPreset,
              activeStrokeUpdateNotifier: strokeUpdateNotifier,
              selectionUpdateNotifier: selectionUpdateNotifier,
              panNotifier: panNotifier,
              zoomNotifier: zoomNotifier,
              onCommitStroke: (s) => committedStrokes.add(s),
              onScheduleBounceCheck: () {},
              child: Container(color: Colors.black),
            ),
          ),
        ),
      );

      // Simulate a touch drag with finger
      final gesture = await tester.createGesture(kind: PointerDeviceKind.touch);
      await gesture.down(const Offset(100, 100));
      await tester.pump();
      await gesture.moveBy(const Offset(50, 50));
      await tester.pump();
      await gesture.up();
      await gesture.removePointer();
      await tester.pump();

      // Finger touch must NOT commit or create strokes
      expect(committedStrokes.isEmpty, isTrue);
      // Finger touch must navigate/pan the canvas
      expect(panNotifier.value.dx, greaterThan(0.0));
      expect(panNotifier.value.dy, greaterThan(0.0));
    });

    testWidgets('Stylus drawing works normally in Stylus-Only mode', (WidgetTester tester) async {
      final fakeContext = _FakeCanvasInputContext();
      final strokeUpdateNotifier = ValueNotifier<int>(0);
      final selectionUpdateNotifier = ValueNotifier<int>(0);
      final panNotifier = ValueNotifier<Offset>(Offset.zero);
      final zoomNotifier = ValueNotifier<double>(1.0);
      final committedStrokes = <InkStroke>[];

      const activePenPreset = PenSlotPreset(
        id: 'slot_1',
        name: 'Pen',
        color: Colors.white,
        strokeWidth: 2.0,
      );

      SettingsService.instance.updateSettingsInMemory(const AppSettingsState(
        enableStylusOnlyDrawing: true,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanvasInputRouter(
              canvasContext: fakeContext,
              activePenPreset: activePenPreset,
              activeStrokeUpdateNotifier: strokeUpdateNotifier,
              selectionUpdateNotifier: selectionUpdateNotifier,
              panNotifier: panNotifier,
              zoomNotifier: zoomNotifier,
              onCommitStroke: (s) => committedStrokes.add(s),
              onScheduleBounceCheck: () {},
              child: Container(color: Colors.black),
            ),
          ),
        ),
      );

      // Simulate stylus drawing
      final gesture = await tester.createGesture(kind: PointerDeviceKind.stylus);
      await gesture.down(const Offset(100, 100));
      await tester.pump();
      await gesture.moveBy(const Offset(50, 50));
      await tester.pump();
      await gesture.up();
      await gesture.removePointer();
      await tester.pump();

      // Stylus MUST draw and commit stroke
      expect(committedStrokes.length, equals(1));
      expect(committedStrokes.first.points.isNotEmpty, isTrue);
    });

    testWidgets('User opt-in: Finger drawing works when enableStylusOnlyDrawing is false', (WidgetTester tester) async {
      final fakeContext = _FakeCanvasInputContext();
      final strokeUpdateNotifier = ValueNotifier<int>(0);
      final selectionUpdateNotifier = ValueNotifier<int>(0);
      final panNotifier = ValueNotifier<Offset>(Offset.zero);
      final zoomNotifier = ValueNotifier<double>(1.0);
      final committedStrokes = <InkStroke>[];

      const activePenPreset = PenSlotPreset(
        id: 'slot_1',
        name: 'Pen',
        color: Colors.white,
        strokeWidth: 2.0,
      );

      SettingsService.instance.updateSettingsInMemory(const AppSettingsState(
        enableStylusOnlyDrawing: false,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanvasInputRouter(
              canvasContext: fakeContext,
              activePenPreset: activePenPreset,
              activeStrokeUpdateNotifier: strokeUpdateNotifier,
              selectionUpdateNotifier: selectionUpdateNotifier,
              panNotifier: panNotifier,
              zoomNotifier: zoomNotifier,
              onCommitStroke: (s) => committedStrokes.add(s),
              onScheduleBounceCheck: () {},
              child: Container(color: Colors.black),
            ),
          ),
        ),
      );

      // Simulate finger touch with stylus-only disabled
      final gesture = await tester.createGesture(kind: PointerDeviceKind.touch);
      await gesture.down(const Offset(100, 100));
      await tester.pump();
      await gesture.moveBy(const Offset(50, 50));
      await tester.pump();
      await gesture.up();
      await gesture.removePointer();
      await tester.pump();

      // Finger should be allowed to draw
      expect(committedStrokes.length, equals(1));
      expect(committedStrokes.first.points.isNotEmpty, isTrue);
    });

    testWidgets('Two-finger pinch zoom and pointer lift teardown', (WidgetTester tester) async {
      final fakeContext = _FakeCanvasInputContext();
      final strokeUpdateNotifier = ValueNotifier<int>(0);
      final selectionUpdateNotifier = ValueNotifier<int>(0);
      final panNotifier = ValueNotifier<Offset>(Offset.zero);
      final zoomNotifier = ValueNotifier<double>(1.0);
      final committedStrokes = <InkStroke>[];

      const activePenPreset = PenSlotPreset(
        id: 'slot_1',
        name: 'Pen',
        color: Colors.white,
        strokeWidth: 2.0,
      );

      SettingsService.instance.updateSettingsInMemory(const AppSettingsState(
        enableStylusOnlyDrawing: true,
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CanvasInputRouter(
              canvasContext: fakeContext,
              activePenPreset: activePenPreset,
              activeStrokeUpdateNotifier: strokeUpdateNotifier,
              selectionUpdateNotifier: selectionUpdateNotifier,
              panNotifier: panNotifier,
              zoomNotifier: zoomNotifier,
              onCommitStroke: (s) => committedStrokes.add(s),
              onScheduleBounceCheck: () {},
              child: Container(color: Colors.black),
            ),
          ),
        ),
      );

      // Down with finger 1
      final finger1 = await tester.createGesture(kind: PointerDeviceKind.touch);
      await finger1.down(const Offset(100, 100));
      await tester.pump();

      // Down with finger 2
      final finger2 = await tester.createGesture(kind: PointerDeviceKind.touch);
      await finger2.down(const Offset(200, 100));
      await tester.pump();

      final initialZoom = zoomNotifier.value;

      // Move finger 2 apart (pinch zoom out / enlarge)
      await finger2.moveBy(const Offset(100, 0)); // Distance moves from 100 to 200
      await tester.pump();

      expect(zoomNotifier.value, greaterThan(initialZoom));

      // Lift finger 1 - teardown of pinch should occur immediately
      await finger1.up();
      await finger1.removePointer();
      await tester.pump();

      final zoomAfterFinger1Lift = zoomNotifier.value;

      // Move finger 2 - since < 2 pointers remain, it should NOT trigger pinch zoom jump or draw
      await finger2.moveBy(const Offset(20, 20));
      await tester.pump();

      expect(zoomNotifier.value, equals(zoomAfterFinger1Lift));
      expect(committedStrokes.isEmpty, isTrue);

      await finger2.up();
      await finger2.removePointer();
      await tester.pump();
    });

    test('CardsTelemetryController.detectCardZone provides 48x48 touch targets for corners and rotation handle', () {
      final card = CanvasCardModel(
        id: 'test_card_1',
        title: 'STEM Card',
        cardType: CardType.textLatex,
        x: 100.0,
        y: 100.0,
        width: 200.0,
        height: 250.0,
      );

      // Rotation handle center is at (200, 76), size 48x48 -> (176..224, 52..100)
      final rotHit = CardsTelemetryController.detectCardZone(
        cards: [card],
        selectedCardId: 'test_card_1',
        canvasPoint: const Offset(215.0, 65.0),
      );
      expect(rotHit.zone, equals(CardHoverZone.rotationHandle));

      final effectiveH = card.height > card.cachedMinHeight ? card.height : card.cachedMinHeight;

      // Bottom right corner is at x=300, y=100+effectiveH. With 48x48 cornerSize:
      final cornerHit = CardsTelemetryController.detectCardZone(
        cards: [card],
        selectedCardId: 'test_card_1',
        canvasPoint: Offset(card.x + card.width - 10.0, card.y + effectiveH - 10.0),
      );
      expect(cornerHit.zone, equals(CardHoverZone.corner));

      // Bottom edge: x from 100 to 252, y around 100+effectiveH - 5
      final bottomHit = CardsTelemetryController.detectCardZone(
        cards: [card],
        selectedCardId: 'test_card_1',
        canvasPoint: Offset(150.0, card.y + effectiveH - 5.0),
      );
      expect(bottomHit.zone, equals(CardHoverZone.bottomEdge));
    });

    test('PanZoomInputHandler kinetic inertia starts and stops cleanly', () {
      final panNotifier = ValueNotifier<Offset>(Offset.zero);
      final zoomNotifier = ValueNotifier<double>(1.0);

      final handler = PanZoomInputHandler(
        panNotifier: panNotifier,
        zoomNotifier: zoomNotifier,
        onInteracting: () {},
        onScheduleBounceCheck: () {},
      );

      // Start inertia with initial velocity
      handler.startInertia(const Offset(20.0, 20.0));
      // Stop inertia immediately
      handler.stopInertia();

      handler.dispose();
      expect(panNotifier.value, equals(Offset.zero));
    });

    testWidgets('EphemeralZoomToast reacts to zoomNotifier and renders Moscaro v2 liquid glass percentage', (WidgetTester tester) async {
      final zoomNotifier = ValueNotifier<double>(1.0);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EphemeralZoomToast(
              zoomNotifier: zoomNotifier,
              displayDuration: const Duration(milliseconds: 1200),
            ),
          ),
        ),
      );

      // Initially 1.0 (100%), trigger zoom update
      zoomNotifier.value = 1.45;
      await tester.pump();

      expect(find.text('145%'), findsOneWidget);

      // Advance clock past 1200ms
      await tester.pump(const Duration(milliseconds: 1300));
      // AnimatedOpacity animates out
      await tester.pump(const Duration(milliseconds: 250));
    });
  });
}
