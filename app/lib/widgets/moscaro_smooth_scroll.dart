import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Aplica rolagem suave com parada firme e animação rápida exclusivamente para
/// eventos de roda do mouse ([PointerDeviceKind.mouse]).
///
/// - Trackpad e touch permanecem 100% nativos (sem sensação borrachuda).
/// - Ignora eventos com modificadores de zoom (`Ctrl`, `Meta`, `Alt`) para não
///   conflitar com o zoom/pan do Canvas ou de PDFs (`SplitMedia`).
/// - Suporta aninhamento de múltiplos [MoscaroSmoothScroll]: o mais interno
///   que puder rolar no eixo solicitado consome o evento.
class MoscaroSmoothScroll extends StatefulWidget {
  final Widget child;
  final ScrollController? controller;
  final Axis scrollDirection;
  final bool enabled;

  /// Taxa de amortecimento exponencial (maior = mais rápido e firme).
  /// `20.0` entrega ~90% do deslocamento em ~115ms e para com firmeza em ~200ms.
  final double damping;

  /// Quando `true` em um scrollable horizontal, permite que o scroll vertical
  /// padrão da roda do mouse (sem precisar segurar `Shift`) role horizontalmente.
  final bool mapVerticalWheelToHorizontal;

  const MoscaroSmoothScroll({
    super.key,
    required this.child,
    this.controller,
    this.scrollDirection = Axis.vertical,
    this.enabled = true,
    this.damping = 20.0,
    this.mapVerticalWheelToHorizontal = false,
  });

  @override
  State<MoscaroSmoothScroll> createState() => _MoscaroSmoothScrollState();
}

class _MoscaroSmoothScrollState extends State<MoscaroSmoothScroll>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Duration? _lastElapsed;
  double? _targetOffset;
  double? _lastAppliedOffset;

  ScrollController? _resolveController() {
    if (!mounted) return null;
    return widget.controller ?? PrimaryScrollController.maybeOf(context);
  }

  ScrollPosition? _resolvePosition() {
    final controller = _resolveController();
    if (controller == null || !controller.hasClients) return null;
    if (controller.positions.length != 1) return null;
    final position = controller.position;
    if (!position.hasContentDimensions) return null;
    return position;
  }

  double _extractDelta(PointerScrollEvent event, ScrollPosition position) {
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    double rawDelta;
    if (position.axis == Axis.vertical) {
      if (isShift) return 0.0;
      if (event.scrollDelta.dy.abs() < 0.01) return 0.0;
      if (event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()) return 0.0;
      rawDelta = event.scrollDelta.dy;
    } else {
      if (event.scrollDelta.dx.abs() >= 0.01) {
        rawDelta = event.scrollDelta.dx;
      } else if ((isShift || widget.mapVerticalWheelToHorizontal) &&
          event.scrollDelta.dy.abs() >= 0.01) {
        rawDelta = event.scrollDelta.dy;
      } else {
        return 0.0;
      }
    }
    return axisDirectionIsReversed(position.axisDirection)
        ? -rawDelta
        : rawDelta;
  }

  bool _canConsume(PointerScrollEvent event) {
    if (!widget.enabled || !mounted) return false;
    if (event.kind != PointerDeviceKind.mouse) return false;

    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isMetaPressed || kb.isAltPressed) {
      return false;
    }

    final position = _resolvePosition();
    if (position == null) return false;

    final delta = _extractDelta(event, position);
    if (delta == 0.0) return false;

    if (position.maxScrollExtent <= position.minScrollExtent) return false;

    // Se já estiver encostado na borda na direção do scroll, libera para
    // um eventual scrollable pai ou comportamento padrão.
    final currentBase = _targetOffset ?? position.pixels;
    if (delta > 0 && currentBase >= position.maxScrollExtent - 0.5) {
      return false;
    }
    if (delta < 0 && currentBase <= position.minScrollExtent + 0.5) {
      return false;
    }

    return true;
  }

  void _consumeScroll(PointerScrollEvent event) {
    final position = _resolvePosition();
    if (position == null) return;

    final delta = _extractDelta(event, position);
    if (delta == 0.0) return;

    // Se outra fonte (arrasto de scrollbar, teclado, jumpTo) moveu a posição
    // desde o último tick, sincroniza a base a partir do valor real.
    final base = (_targetOffset != null &&
            _lastAppliedOffset != null &&
            (position.pixels - _lastAppliedOffset!).abs() <= 2.0)
        ? _targetOffset!
        : position.pixels;

    _targetOffset = (base + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _lastAppliedOffset = position.pixels;

    _ensureTickerStarted();
  }

  void _ensureTickerStarted() {
    _ticker ??= createTicker(_onTick);
    if (!_ticker!.isActive) {
      _lastElapsed = null;
      _ticker!.start();
    }
  }

  void _stopTicker() {
    if (_ticker != null && _ticker!.isActive) {
      _ticker!.stop();
    }
    _lastElapsed = null;
    _targetOffset = null;
    _lastAppliedOffset = null;
  }

  void _onTick(Duration elapsed) {
    final position = _resolvePosition();
    final target = _targetOffset;
    if (position == null || target == null) {
      _stopTicker();
      return;
    }

    // Cancela imediatamente se o usuário arrastou a scrollbar ou pulou de posição.
    if (_lastAppliedOffset != null &&
        (position.pixels - _lastAppliedOffset!).abs() > 2.0) {
      _stopTicker();
      return;
    }

    final clampedTarget =
        target.clamp(position.minScrollExtent, position.maxScrollExtent);
    _targetOffset = clampedTarget;

    final current = position.pixels;
    final remaining = clampedTarget - current;

    if (remaining.abs() <= 0.35) {
      if (current != clampedTarget) {
        position.jumpTo(clampedTarget);
      }
      _stopTicker();
      return;
    }

    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    final dt = prev == null
        ? (1.0 / 60.0)
        : ((elapsed - prev).inMicroseconds / 1000000.0).clamp(0.001, 0.05);

    final factor = 1.0 - math.exp(-widget.damping * dt);
    final next = (current + remaining * factor)
        .clamp(position.minScrollExtent, position.maxScrollExtent);

    _lastAppliedOffset = next;
    position.jumpTo(next);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _ticker = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SmoothScrollIntercept(
      canConsume: _canConsume,
      onConsume: _consumeScroll,
      child: widget.child,
    );
  }
}

class _SmoothScrollIntercept extends SingleChildRenderObjectWidget {
  final bool Function(PointerScrollEvent event) canConsume;
  final void Function(PointerScrollEvent event) onConsume;

  const _SmoothScrollIntercept({
    required this.canConsume,
    required this.onConsume,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderSmoothScrollIntercept(
      canConsume: canConsume,
      onConsume: onConsume,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSmoothScrollIntercept renderObject,
  ) {
    renderObject
      ..canConsume = canConsume
      ..onConsume = onConsume;
  }
}

/// Intercepta [PointerScrollEvent] adicionando-se antes dos filhos no hit-test
/// e elege o handler mais interno capaz de consumir o eixo solicitado.
class _RenderSmoothScrollIntercept extends RenderProxyBox {
  _RenderSmoothScrollIntercept({
    required this.canConsume,
    required this.onConsume,
  });

  bool Function(PointerScrollEvent event) canConsume;
  void Function(PointerScrollEvent event) onConsume;

  static final Expando<List<_RenderSmoothScrollIntercept>> _candidates =
      Expando<List<_RenderSmoothScrollIntercept>>();

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    // Registra-se antes dos filhos para conseguir coordenar a resolução
    // do PointerScrollEvent antes que o Scrollable interno dê jumpTo seco.
    result.add(BoxHitTestEntry(this, position));
    hitTestChildren(result, position: position);
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is! PointerScrollEvent) return;
    if (event.kind != PointerDeviceKind.mouse) return;

    var list = _candidates[event];
    if (list == null) {
      list = <_RenderSmoothScrollIntercept>[this];
      _candidates[event] = list;
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (PointerSignalEvent resolved) {
          final scrollEvent = resolved as PointerScrollEvent;
          final handlers = _candidates[scrollEvent];
          if (handlers == null) return;
          // Percorre de dentro para fora (mais interno tem prioridade).
          for (var i = handlers.length - 1; i >= 0; i--) {
            final handler = handlers[i];
            if (handler.attached && handler.canConsume(scrollEvent)) {
              handler.onConsume(scrollEvent);
              return;
            }
          }
        },
      );
    } else {
      list.add(this);
    }
  }
}
