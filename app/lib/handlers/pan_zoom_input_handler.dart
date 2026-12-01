import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

class PanZoomInputHandler {
  final ValueNotifier<Offset> panNotifier;
  final ValueNotifier<double> zoomNotifier;
  final VoidCallback onInteracting;
  final VoidCallback onScheduleBounceCheck;

  bool _isInertiaActive = false;
  bool _inertiaFrameScheduled = false;
  Duration? _lastInertiaTimestamp;
  Offset _currentVelocity = Offset.zero;

  PanZoomInputHandler({
    required this.panNotifier,
    required this.zoomNotifier,
    required this.onInteracting,
    required this.onScheduleBounceCheck,
  });

  void stopInertia() {
    _isInertiaActive = false;
    _lastInertiaTimestamp = null;
    _currentVelocity = Offset.zero;
  }

  void startInertia([Offset? initialVelocity]) {
    final vel = initialVelocity ?? _currentVelocity;
    stopInertia();
    if (vel.distance < 1.2) {
      _currentVelocity = Offset.zero;
      return;
    }
    _currentVelocity = vel;
    _isInertiaActive = true;
    _scheduleNextInertiaFrame();
  }

  void _scheduleNextInertiaFrame() {
    if (!_isInertiaActive || _inertiaFrameScheduled) return;
    _inertiaFrameScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((Duration timestamp) {
      _inertiaFrameScheduled = false;
      if (!_isInertiaActive) return;

      final double dtMs = _lastInertiaTimestamp == null
          ? 16.6667
          : ((timestamp - _lastInertiaTimestamp!).inMicroseconds / 1000.0).clamp(1.0, 50.0);
      _lastInertiaTimestamp = timestamp;
      final double frameFactor = dtMs / 16.6667;

      _applyPanDeltaRaw(_currentVelocity * frameFactor);
      _currentVelocity *= math.pow(0.92, frameFactor).toDouble();

      if (_currentVelocity.distance < 0.25) {
        stopInertia();
        onScheduleBounceCheck();
        return;
      }
      _scheduleNextInertiaFrame();
    });
  }

  void _applyPanDeltaRaw(Offset delta) {
    onInteracting();
    final current = panNotifier.value;
    final double rawX = current.dx + delta.dx;
    final double rawY = current.dy + delta.dy;
    double newX = rawX;
    double newY = rawY;
    if (rawX > 0) {
      newX = 30.0 * math.log(1.0 + rawX / 30.0);
    }
    if (rawY > 0) {
      newY = 30.0 * math.log(1.0 + rawY / 30.0);
    }
    panNotifier.value = Offset(newX, newY);
  }

  void dispose() {
    stopInertia();
  }

  void handlePointerScroll(PointerScrollEvent event) {
    GestureBinding.instance.pointerSignalResolver.register(event, (resolvedEvent) {
      if (resolvedEvent is! PointerScrollEvent) return;
      final rawDy = resolvedEvent.scrollDelta.dy;
      final isCtrlPressed = HardwareKeyboard.instance.isControlPressed;
      final isShiftPressed = HardwareKeyboard.instance.isShiftPressed;

      if (isCtrlPressed) {
        final clampedDelta = rawDy.clamp(-80.0, 80.0);
        final delta = -clampedDelta * 0.0015;
        stopInertia();
        onInteracting();
        handleZoomDelta(delta, resolvedEvent.localPosition);
      } else if (isShiftPressed) {
        final clampedDelta = rawDy.clamp(-150.0, 150.0);
        handlePanDelta(Offset(-clampedDelta, 0.0));
        onScheduleBounceCheck();
      } else {
        final clampedDx = resolvedEvent.scrollDelta.dx.clamp(-150.0, 150.0);
        final clampedDy = rawDy.clamp(-150.0, 150.0);
        handlePanDelta(Offset(-clampedDx, -clampedDy));
        onScheduleBounceCheck();
      }
    });
  }

  void handlePanDelta(Offset delta) {
    onInteracting();
    _currentVelocity = _currentVelocity * 0.4 + delta * 0.6;

    final current = panNotifier.value;
    final double rawX = current.dx + delta.dx;
    final double rawY = current.dy + delta.dy;

    double newX = rawX;
    double newY = rawY;

    // Resistência elástica assintótica logarítmica caso ultrapasse o limite do 4º quadrante (0, 0)
    if (rawX > 0) {
      newX = 30.0 * math.log(1.0 + rawX / 30.0);
    }
    if (rawY > 0) {
      newY = 30.0 * math.log(1.0 + rawY / 30.0);
    }

    panNotifier.value = Offset(newX, newY);
  }

  void handleZoomDelta(double delta, Offset focalPoint) {
    final double currentZoom = zoomNotifier.value;
    final Offset currentPan = panNotifier.value;
    final double newScale = (currentZoom + delta).clamp(0.25, 4.0);
    if (newScale == currentZoom) return;

    final Offset focalInCanvas = (focalPoint - currentPan) / currentZoom;
    zoomNotifier.value = newScale;
    final rawPan = focalPoint - (focalInCanvas * newScale);
    panNotifier.value = Offset(math.min(0.0, rawPan.dx), math.min(0.0, rawPan.dy));
  }

  /// Processa simultaneamente a translação focal e a variação de escala da pinça multi-toque
  /// de forma atômica e matematicamente acoplada, evitando jitter e notificações duplicadas.
  void handleMultiTouchTransform({
    required Offset previousCentroid,
    required Offset currentCentroid,
    required double scaleRatio,
  }) {
    stopInertia();
    onInteracting();

    final double currentZoom = zoomNotifier.value;
    final Offset currentPan = panNotifier.value;

    // 1. Calcula o novo zoom clampado aos limites da arquitetura (0.25 a 4.0)
    final double targetZoom = (currentZoom * scaleRatio).clamp(0.25, 4.0);

    // 2. Projeta o centróide anterior nas coordenadas do canvas (ponto focal invariante)
    final Offset focalInCanvas = (previousCentroid - currentPan) / currentZoom;

    // 3. Calcula o novo pan para que o ponto focal acompanhe exatamente o deslocamento dos dedos
    final Offset rawPan = currentCentroid - (focalInCanvas * targetZoom);

    // 4. Aplica resistência elástica consistente (rubberband logarítmico) caso ultrapasse o 4º quadrante (0, 0)
    double newX = rawPan.dx;
    double newY = rawPan.dy;
    if (newX > 0) {
      newX = 30.0 * math.log(1.0 + newX / 30.0);
    }
    if (newY > 0) {
      newY = 30.0 * math.log(1.0 + newY / 30.0);
    }

    // 5. Atribuição atômica sem notificações intermediárias conflitantes
    if ((targetZoom - currentZoom).abs() > 0.0001) {
      zoomNotifier.value = targetZoom;
    }
    panNotifier.value = Offset(newX, newY);
  }
}
