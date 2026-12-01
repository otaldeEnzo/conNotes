import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../widgets/ink_models.dart';
import '../widgets/canvas_layers.dart';
import '../widgets/smart_shapes.dart';
import '../widgets/stem_ruler_model.dart';
import '../widgets/stem_protractor_model.dart';

typedef _GetAsyncKeyStateNative = ffi.Int16 Function(ffi.Int32 vKey);
typedef _GetAsyncKeyStateDart = int Function(int vKey);

class InkInputHandler {
  static _GetAsyncKeyStateDart? _win32GetAsyncKeyState;
  static bool _win32InitAttempted = false;
  static final Stopwatch _modifierClock = Stopwatch()..start();
  static int _lastShiftCheckUs = -10000;
  static bool _cachedShift = false;
  static int _lastCtrlCheckUs = -10000;
  static bool _cachedCtrl = false;

  static bool _isWin32VirtualKeyPressed(int vKey) {
    if (!Platform.isWindows) return false;
    if (!_win32InitAttempted) {
      _win32InitAttempted = true;
      try {
        final user32 = ffi.DynamicLibrary.open('user32.dll');
        _win32GetAsyncKeyState = user32
            .lookupFunction<_GetAsyncKeyStateNative, _GetAsyncKeyStateDart>('GetAsyncKeyState');
      } catch (_) {}
    }
    final fn = _win32GetAsyncKeyState;
    if (fn == null) return false;
    return (fn(vKey) & 0x8000) != 0;
  }

  /// Verifica se Shift está pressionado (compatível com teclado físico e ExpressKeys/Stylus em mesas digitalizadoras)
  static bool isShiftModifierPressed() {
    if (HardwareKeyboard.instance.isShiftPressed) return true;
    final nowUs = _modifierClock.elapsedMicroseconds;
    if (nowUs - _lastShiftCheckUs < 8000) return _cachedShift;
    _lastShiftCheckUs = nowUs;
    _cachedShift = _isWin32VirtualKeyPressed(0x10);
    return _cachedShift;
  }

  /// Verifica se Ctrl está pressionado (compatível com teclado físico e ExpressKeys/Stylus em mesas digitalizadoras)
  static bool isCtrlModifierPressed() {
    if (HardwareKeyboard.instance.isControlPressed) return true;
    final nowUs = _modifierClock.elapsedMicroseconds;
    if (nowUs - _lastCtrlCheckUs < 8000) return _cachedCtrl;
    _lastCtrlCheckUs = nowUs;
    _cachedCtrl = _isWin32VirtualKeyPressed(0x11);
    return _cachedCtrl;
  }

  final ValueNotifier<int> activeStrokeUpdateNotifier;
  final VoidCallback onInteracting;

  bool isDrawing = false;
  InkStroke? activeStroke;
  Timer? drawAndHoldTimer;
  Offset? _holdAnchorPoint;

  bool isSmartShapeSnapped = false;
  ShapeType? snappedShapeType;
  ShapeType? activeModifierShapeType;
  Offset? smartShapeStartPoint;
  Offset? smartShapeInitialEndPoint;
  Offset? smartShapeSnapCursorPos;
  List<StrokePoint>? smartShapeOriginalPoints;
  Rect? smartShapeInitialBounds;
  Offset? smartShapeCenter;
  Offset? shapeDragStartPoint;

  InkInputHandler({
    required this.activeStrokeUpdateNotifier,
    required this.onInteracting,
  });

  bool _strokeRepaintScheduled = false;

  void _scheduleStrokeRepaint() {
    if (_strokeRepaintScheduled) return;
    _strokeRepaintScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _strokeRepaintScheduled = false;
      activeStrokeUpdateNotifier.value++;
    });
  }

  void cancelActiveStroke() {
    _strokeRepaintScheduled = false;
    isDrawing = false;
    activeStroke = null;
    activeModifierShapeType = null;
    _holdAnchorPoint = null;
    drawAndHoldTimer?.cancel();
    drawAndHoldTimer = null;
    activeStrokeUpdateNotifier.value++;
  }

  Offset? _smoothedCursorPos;
  double _smoothedPressure = 0.6;
  int _lastMoveTimestampMs = 0;

  void startStroke({
    required Offset canvasPoint,
    required double pressure,
    required PenSlotPreset preset,
    StemRulerState? rulerState,
    StemProtractorState? protractorState,
    int drawAndHoldDurationMs = 700,
  }) {
    onInteracting();
    isSmartShapeSnapped = false;
    snappedShapeType = null;
    activeModifierShapeType = null;
    smartShapeStartPoint = canvasPoint;
    smartShapeInitialEndPoint = null;
    smartShapeSnapCursorPos = null;
    smartShapeOriginalPoints = null;
    smartShapeInitialBounds = null;
    smartShapeCenter = null;

    final snapped = (rulerState != null && rulerState.isVisible)
        ? rulerState.snapPoint(canvasPoint)
        : ((protractorState != null && protractorState.isVisible)
            ? protractorState.snapPoint(canvasPoint)
            : null);
    final effectiveStartPoint = snapped ?? canvasPoint;
    smartShapeStartPoint = effectiveStartPoint;
    _smoothedCursorPos = effectiveStartPoint;
    _smoothedPressure = pressure;
    _lastMoveTimestampMs = DateTime.now().millisecondsSinceEpoch;

    isDrawing = true;
    final isShift = isShiftModifierPressed();
    final isCtrl = isCtrlModifierPressed();

    if (isShift || isCtrl) {
      final shapeType = isCtrl ? ShapeType.arrow : ShapeType.line;
      activeModifierShapeType = shapeType;
      final initialPath = SmartShapeEngine.generateShapePath(
        shapeType,
        effectiveStartPoint,
        effectiveStartPoint + const Offset(1, 1),
      );

      activeStroke = InkStroke(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        points: [
          StrokePoint(point: effectiveStartPoint, pressure: pressure),
          StrokePoint(point: effectiveStartPoint + const Offset(1, 1), pressure: pressure),
        ],
        color: preset.color,
        strokeWidth: preset.strokeWidth,
        toolType: preset.toolType,
        enablePressure: preset.enablePressure,
        isShape: true,
        cachedPath: initialPath,
      );
      activeStrokeUpdateNotifier.value++;
      return;
    }

    activeStroke = InkStroke(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      points: [StrokePoint(point: effectiveStartPoint, pressure: pressure)],
      color: preset.color,
      strokeWidth: preset.strokeWidth,
      toolType: preset.toolType,
      enablePressure: preset.enablePressure,
    );
    activeStrokeUpdateNotifier.value++;

    _holdAnchorPoint = null;
    drawAndHoldTimer?.cancel();
    drawAndHoldTimer = null;
  }

  void _ensureDrawAndHoldTimer(int durationMs, PenSlotPreset preset, [int? fullDurationMs]) {
    drawAndHoldTimer?.cancel();
    final totalDuration = fullDurationMs ?? durationMs;
    final expectedFireMs = DateTime.now().millisecondsSinceEpoch + durationMs;
    drawAndHoldTimer = Timer(Duration(milliseconds: durationMs), () {
      drawAndHoldTimer = null;
      if (!isDrawing || activeStroke == null) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      // Se houve stall na UI thread (timer disparou atrasado > 90ms), reagenda para drenar eventos pendentes
      if (now - expectedFireMs > 90) {
        _lastMoveTimestampMs = now;
        if (activeStroke!.points.isNotEmpty) {
          _holdAnchorPoint = activeStroke!.points.last.point;
        }
        _ensureDrawAndHoldTimer(totalDuration, preset, totalDuration);
        return;
      }
      final elapsedSinceMove = now - _lastMoveTimestampMs;
      if (elapsedSinceMove < totalDuration - 30) {
        final remaining = (totalDuration - elapsedSinceMove).clamp(30, totalDuration);
        _ensureDrawAndHoldTimer(remaining, preset, totalDuration);
        return;
      }
      _triggerDrawAndHoldSnap(preset);
    });
  }

  void _triggerDrawAndHoldSnap(PenSlotPreset preset) {
    if (isDrawing && activeStroke != null && activeStroke!.points.length >= 14 && !isSmartShapeSnapped) {
      final originalPts = activeStroke!.points;
      double minX = double.infinity, minY = double.infinity;
      double maxX = double.negativeInfinity, maxY = double.negativeInfinity;
      for (final p in originalPts) {
        if (p.point.dx < minX) minX = p.point.dx;
        if (p.point.dy < minY) minY = p.point.dy;
        if (p.point.dx > maxX) maxX = p.point.dx;
        if (p.point.dy > maxY) maxY = p.point.dy;
      }
      final drawnBounds = Rect.fromLTRB(minX, minY, maxX, maxY);
      // Nunca converte micro-glifos de escrita matemática (ex: 'n', 'a', '=', '->') em formas geométricas
      final diag = Offset(drawnBounds.width, drawnBounds.height).distance;
      if (diag < 28.0) return;

      final recognized = SmartShapeEngine.recognizeDrawnShape(originalPts);
      if (recognized != null) {
        final ptsCopy = List<StrokePoint>.from(originalPts);
        isSmartShapeSnapped = true;
        snappedShapeType = recognized;
        smartShapeOriginalPoints = ptsCopy;
        smartShapeStartPoint = ptsCopy.first.point;
        smartShapeSnapCursorPos = ptsCopy.last.point;

        if (recognized == ShapeType.arrow || recognized == ShapeType.doubleArrow) {
          smartShapeInitialEndPoint = SmartShapeEngine.findArrowTipPoint(ptsCopy);
        } else {
          smartShapeInitialEndPoint = ptsCopy.last.point;
        }

        smartShapeInitialBounds = drawnBounds;
        smartShapeCenter = drawnBounds.center;

        final shapePath = SmartShapeEngine.generateRecognizedPath(
          recognized,
          ptsCopy,
          drawnBounds,
        );

        activeStroke = InkStroke(
          id: activeStroke!.id,
          points: [
            StrokePoint(point: smartShapeStartPoint!, pressure: _smoothedPressure),
            StrokePoint(point: smartShapeSnapCursorPos!, pressure: _smoothedPressure),
          ],
          color: activeStroke!.color,
          strokeWidth: activeStroke!.strokeWidth,
          toolType: preset.toolType,
          enablePressure: preset.enablePressure,
          isShape: true,
          cachedPath: shapePath,
        );
        activeStrokeUpdateNotifier.value++;
      }
    }
  }

  void appendPoint({
    required Offset canvasPoint,
    required double pressure,
    required PenSlotPreset preset,
    StemRulerState? rulerState,
    StemProtractorState? protractorState,
    int drawAndHoldDurationMs = 700,
  }) {
    if (!isDrawing || activeStroke == null) return;

    // 1. Teclas Modificadoras: Shift = Linha Reta, Ctrl = Seta STEM (suporta mouse e mesa digitalizadora)
    final isShift = isShiftModifierPressed();
    final isCtrl = isCtrlModifierPressed();

    if (isShift || isCtrl || activeModifierShapeType != null) {
      drawAndHoldTimer?.cancel();
      drawAndHoldTimer = null;
      if (isCtrl) {
        activeModifierShapeType = ShapeType.arrow;
      } else if (isShift) {
        activeModifierShapeType = ShapeType.line;
      }
      final shapeType = activeModifierShapeType!;
      final startPoint = smartShapeStartPoint ?? activeStroke!.points.first.point;
      final shapePath = SmartShapeEngine.generateShapePath(shapeType, startPoint, canvasPoint);

      activeStroke = InkStroke(
        id: activeStroke!.id,
        points: [
          StrokePoint(point: startPoint, pressure: pressure),
          StrokePoint(point: canvasPoint, pressure: pressure),
        ],
        color: activeStroke!.color,
        strokeWidth: activeStroke!.strokeWidth,
        toolType: preset.toolType,
        enablePressure: preset.enablePressure,
        isShape: true,
        cachedPath: shapePath,
      );
      _scheduleStrokeRepaint();
      return;
    }

    // 2. Se já fez o snap do Smart Shape, o arraste redimensiona/orienta a forma suavemente
    if (isSmartShapeSnapped && snappedShapeType != null && smartShapeStartPoint != null) {
      final recognized = snappedShapeType!;
      final Path shapePath;

      if (recognized == ShapeType.line ||
          recognized == ShapeType.arrow ||
          recognized == ShapeType.doubleArrow) {
        final snapOrigin = smartShapeSnapCursorPos ?? canvasPoint;
        final initialEnd = smartShapeInitialEndPoint ?? snapOrigin;
        final dragDelta = canvasPoint - snapOrigin;
        final newEnd = initialEnd + dragDelta;
        shapePath = SmartShapeEngine.generateShapePath(recognized, smartShapeStartPoint!, newEnd);
      } else {
        final Rect newBounds;
        if (smartShapeInitialBounds != null && smartShapeCenter != null) {
          final initBounds = smartShapeInitialBounds!;
          final center = smartShapeCenter!;
          final snapOrigin = smartShapeSnapCursorPos ?? smartShapeStartPoint!;
          final delta = canvasPoint - snapOrigin;

          final newWidth = math.max(12.0, initBounds.width + delta.dx * 2);
          final newHeight = math.max(12.0, initBounds.height + delta.dy * 2);
          newBounds = Rect.fromCenter(center: center, width: newWidth, height: newHeight);
        } else {
          newBounds = Rect.fromPoints(smartShapeStartPoint!, canvasPoint);
        }
        shapePath = SmartShapeEngine.generateRecognizedPath(
          recognized,
          smartShapeOriginalPoints ?? activeStroke!.points,
          newBounds,
        );
      }

      activeStroke = InkStroke(
        id: activeStroke!.id,
        points: [
          StrokePoint(point: smartShapeStartPoint!, pressure: pressure),
          StrokePoint(point: canvasPoint, pressure: pressure),
        ],
        color: activeStroke!.color,
        strokeWidth: activeStroke!.strokeWidth,
        toolType: preset.toolType,
        enablePressure: preset.enablePressure,
        isShape: true,
        cachedPath: shapePath,
      );
      _scheduleStrokeRepaint();
      return;
    }

    // 3. Desenho normal da caneta com Estabilização Adaptativa de Velocidade (Estilo 1€ Filter / GoodNotes)
    final isSnappedToTool = (rulerState != null && rulerState.isVisible) ||
        (protractorState != null && protractorState.isVisible);
    final snapped = (rulerState != null && rulerState.isVisible)
        ? rulerState.snapPoint(canvasPoint)
        : ((protractorState != null && protractorState.isVisible)
            ? protractorState.snapPoint(canvasPoint)
            : null);
    final rawPoint = snapped ?? canvasPoint;

    final prevSmoothed = _smoothedCursorPos ?? rawPoint;
    final rawDelta = rawPoint - prevSmoothed;
    final rawDist = rawDelta.distance;

    // Quando não está preso à régua/transferidor, aplica filtro adaptativo anti-tremor (jitter)
    // Em baixa velocidade (< 8px), filtra intensamente o tremor da mão/digitalizador (alpha ~0.36).
    // Em alta velocidade, reduz a inércia (alpha até 0.85) para zero input-lag.
    final Offset effectivePoint;
    if (isSnappedToTool && snapped != null) {
      effectivePoint = snapped;
      _smoothedCursorPos = snapped;
    } else {
      final velocityFactor = (rawDist / 10.0).clamp(0.0, 1.0);
      final alpha = 0.36 + 0.64 * velocityFactor;
      effectivePoint = Offset(
        prevSmoothed.dx + rawDelta.dx * alpha,
        prevSmoothed.dy + rawDelta.dy * alpha,
      );
      _smoothedCursorPos = effectivePoint;
    }

    _smoothedPressure = _smoothedPressure * 0.45 + pressure * 0.55;

    final pts = activeStroke!.points;
    final lastPoint = pts.last.point;
    final distSq = (effectivePoint - lastPoint).distanceSquared;

    // Limiar mínimo de espaçamento (0.95px, distSq >= 0.9) para preservar micro-vértices STEM
    // (índices matemáticos x_1, acentos e pontos) sem serrilhado no contorno.
    if (distSq >= 0.9) {
      pts.add(StrokePoint(point: effectivePoint, pressure: _smoothedPressure));
      activeStroke!.cachedPath = null;
      _scheduleStrokeRepaint();

      if (pts.length >= 12) {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (_holdAnchorPoint == null) {
          _holdAnchorPoint = effectivePoint;
          _lastMoveTimestampMs = now;
          _ensureDrawAndHoldTimer(drawAndHoldDurationMs, preset);
        } else {
          final movedDist = (effectivePoint - _holdAnchorPoint!).distance;
          if (movedDist > 2.0) {
            _holdAnchorPoint = effectivePoint;
            _lastMoveTimestampMs = now;
            _ensureDrawAndHoldTimer(drawAndHoldDurationMs, preset);
          }
        }
      } else {
        _lastMoveTimestampMs = DateTime.now().millisecondsSinceEpoch;
        _holdAnchorPoint = null;
        drawAndHoldTimer?.cancel();
        drawAndHoldTimer = null;
      }
    }
  }

  void startGeometricShape({
    required ShapeType shapeType,
    required Offset canvasPoint,
    required double pressure,
    required PenSlotPreset preset,
  }) {
    onInteracting();
    shapeDragStartPoint = canvasPoint;
    isDrawing = true;

    final initialPath = SmartShapeEngine.generateShapePath(
      shapeType,
      canvasPoint,
      canvasPoint + const Offset(1, 1),
    );

    activeStroke = InkStroke(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      points: [
        StrokePoint(point: canvasPoint, pressure: pressure),
        StrokePoint(point: canvasPoint + const Offset(1, 1), pressure: pressure),
      ],
      color: preset.color,
      strokeWidth: preset.strokeWidth,
      toolType: preset.toolType,
      enablePressure: preset.enablePressure,
      isShape: true,
      cachedPath: initialPath,
    );
    activeStrokeUpdateNotifier.value++;
  }

  void updateGeometricShape({
    required ShapeType shapeType,
    required Offset canvasPoint,
    required double pressure,
    required PenSlotPreset preset,
  }) {
    if (!isDrawing || shapeDragStartPoint == null || activeStroke == null) return;
    onInteracting();

    final shapePath = SmartShapeEngine.generateShapePath(
      shapeType,
      shapeDragStartPoint!,
      canvasPoint,
    );

    activeStroke = InkStroke(
      id: activeStroke!.id,
      points: [
        StrokePoint(point: shapeDragStartPoint!, pressure: pressure),
        StrokePoint(point: canvasPoint, pressure: pressure),
      ],
      color: preset.color,
      strokeWidth: preset.strokeWidth,
      toolType: preset.toolType,
      enablePressure: preset.enablePressure,
      isShape: true,
      cachedPath: shapePath,
    );
    activeStrokeUpdateNotifier.value++;
  }

  InkStroke? finishStroke() {
    drawAndHoldTimer?.cancel();
    drawAndHoldTimer = null;
    _holdAnchorPoint = null;
    shapeDragStartPoint = null;
    if (!isDrawing || activeStroke == null) return null;

    final finished = activeStroke!;
    finished.disposeLiveCache();
    isDrawing = false;
    activeStroke = null;
    activeModifierShapeType = null;
    isSmartShapeSnapped = false;
    snappedShapeType = null;

    // Se for uma forma geométrica ou Smart Shape, amostra os pontos definitivos do Path agora
    if (finished.isShape && finished.cachedPath != null) {
      final lastPressure = finished.points.isNotEmpty ? finished.points.last.pressure : 0.6;
      finished.points.clear();
      finished.points.addAll(SmartShapeEngine.samplePathPoints(finished.cachedPath!, pressure: lastPressure));
    } else if (!finished.isShape && finished.points.isNotEmpty) {
      // Garante que o caminho cachedPath definitivo seja construído com 100% dos pontos finais
      if ((finished.toolType == InkToolType.fountain || finished.enablePressure)) {
        finished.cachedPath = FreehandOutlineRenderer.generateOutlinePath(
          finished.points,
          baseWidth: finished.strokeWidth,
          isTapered: finished.toolType == InkToolType.fountain,
          isLive: false,
        );
      } else {
        finished.cachedPath = StrokePictureCache.buildSmoothCatmullRomPath(finished.points);
      }
    }

    _strokeRepaintScheduled = false;
    activeStrokeUpdateNotifier.value++;
    return finished;
  }

  void cancel() {
    _strokeRepaintScheduled = false;
    drawAndHoldTimer?.cancel();
    _holdAnchorPoint = null;
    isDrawing = false;
    activeStroke = null;
    isSmartShapeSnapped = false;
    snappedShapeType = null;
    shapeDragStartPoint = null;
    activeStrokeUpdateNotifier.value++;
  }
}
