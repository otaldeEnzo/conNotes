import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../models/canvas_card_model.dart';
import '../controllers/canvas_input_context.dart';
import '../handlers/ink_input_handler.dart';
import '../handlers/selection_input_handler.dart';
import '../handlers/pan_zoom_input_handler.dart';
import '../services/settings_service.dart';
import '../widgets/ink_models.dart';
import '../widgets/selection_models.dart';
import '../widgets/selection_overlay_painter.dart';
import '../widgets/settings_models.dart';
import '../widgets/stem_ruler_model.dart';
import '../widgets/stem_protractor_model.dart';
import '../widgets/card_format_floating_pill.dart';
import '../theme/moscaro_theme_controller.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../services/cards_telemetry_controller.dart';
import '../services/stylus_native_channel.dart';

typedef CanvasLayerBuilder = Widget Function(BuildContext context, InkStroke? Function() getActiveStroke);

/// Estado do Hover do Stylus/Mouse para feedback visual em tempo real.
class CanvasHoverState {
  final Offset? position;
  final PointerDeviceKind? deviceKind;
  final int buttons;
  final double pressure;
  final double distance;
  final bool isTemporaryEraser;
  final bool isBarrelButton;
  final bool isInvertedStylus;
  final StylusBarrelAction? activeBarrelAction;
  final bool isVisible;

  const CanvasHoverState({
    this.position,
    this.deviceKind,
    this.buttons = 0,
    this.pressure = 0.0,
    this.distance = 0.0,
    this.isTemporaryEraser = false,
    this.isBarrelButton = false,
    this.isInvertedStylus = false,
    this.activeBarrelAction,
    this.isVisible = false,
  });

  CanvasHoverState copyWith({
    Offset? position,
    PointerDeviceKind? deviceKind,
    int? buttons,
    double? pressure,
    double? distance,
    bool? isTemporaryEraser,
    bool? isBarrelButton,
    bool? isInvertedStylus,
    StylusBarrelAction? activeBarrelAction,
    bool? isVisible,
  }) {
    return CanvasHoverState(
      position: position ?? this.position,
      deviceKind: deviceKind ?? this.deviceKind,
      buttons: buttons ?? this.buttons,
      pressure: pressure ?? this.pressure,
      distance: distance ?? this.distance,
      isTemporaryEraser: isTemporaryEraser ?? this.isTemporaryEraser,
      isBarrelButton: isBarrelButton ?? this.isBarrelButton,
      isInvertedStylus: isInvertedStylus ?? this.isInvertedStylus,
      activeBarrelAction: activeBarrelAction ?? this.activeBarrelAction,
      isVisible: isVisible ?? this.isVisible,
    );
  }
}

class CanvasInputRouter extends StatefulWidget {
  final CanvasInputContext canvasContext;
  final Widget? child;
  final CanvasLayerBuilder? builder;
  final PenSlotPreset activePenPreset;
  final ValueNotifier<int> activeStrokeUpdateNotifier;
  final ValueNotifier<int> selectionUpdateNotifier;
  final ValueNotifier<Offset> panNotifier;
  final ValueNotifier<double> zoomNotifier;
  final Function(InkStroke) onCommitStroke;
  final VoidCallback onScheduleBounceCheck;
  final SelectedStrokesPictureCache? dragPictureCache;
  final bool isSelectingArea;
  final bool isHoveringGraphPlotArea;

  const CanvasInputRouter({
    super.key,
    required this.canvasContext,
    this.child,
    this.builder,
    required this.activePenPreset,
    required this.activeStrokeUpdateNotifier,
    required this.selectionUpdateNotifier,
    required this.panNotifier,
    required this.zoomNotifier,
    required this.onCommitStroke,
    required this.onScheduleBounceCheck,
    this.dragPictureCache,
    this.isSelectingArea = false,
    this.isHoveringGraphPlotArea = false,
  }) : assert(child != null || builder != null, 'Either child or builder must be provided');

  @override
  State<CanvasInputRouter> createState() => _CanvasInputRouterState();
}

class _CanvasInputRouterState extends State<CanvasInputRouter> {
  late final InkInputHandler _inkHandler;
  late final SelectionInputHandler _selectionHandler;
  late final PanZoomInputHandler _panZoomHandler;

  // Notifier para renderização desacoplada e suave do feedback de hover
  final ValueNotifier<CanvasHoverState> _hoverNotifier = ValueNotifier(const CanvasHoverState());
  CanvasHoverState? _pendingHoverState;
  bool _hoverFlushScheduled = false;

  // Rastreamento de Stylus e Rejeição de Palma
  int _lastStylusTimestampMs = -10000;
  final Set<int> _activePalmPointerIds = {};
  int? _activeDrawingPointerId;

  // Estado dos botões do stylus (Hold vs Toggle) para Botão Inferior (Primário) e Superior (Secundário)
  bool _lastButtonsPrimaryPressed = false;
  bool _lastButtonsSecondaryPressed = false;
  bool _isPrimaryBarrelToggleActive = false;
  bool _isSecondaryBarrelToggleActive = false;
  StylusBarrelAction? _currentActiveAction;
  bool _isActionExecuting = false;

  bool _isDraggingRuler = false;
  bool _isRotatingRuler = false;
  Offset? _rulerDragStart;
  StemRulerState? _rulerInitialState;

  bool _isDraggingProtractor = false;
  bool _isRotatingProtractor = false;
  bool _isResizingProtractor = false;
  Offset? _protractorDragStart;
  StemProtractorState? _protractorInitialState;

  bool _isInteractingWithCard = false;
  String? _activeDrawOverCardId;
  int _lastMediaClickTime = 0;
  String? _lastMediaClickCardId;
  Offset? _lastMediaClickPos;
  final ValueNotifier<MouseCursor> _cursorNotifier = ValueNotifier(SystemMouseCursors.basic);
  Offset? _lastPointerLocalPosition;

  // Multi-Touch & Gestos Táteis Móveis
  final Map<int, Offset> _activeTouchPointers = {};
  final Map<int, int> _touchPointerStartTimes = {};
  final Map<int, Offset> _touchPointerStartPositions = {};
  bool _isMultiTouching = false;
  Offset? _lastPinchCentroid;
  double? _lastPinchDistance;
  bool _hasTriggeredTripleSwipe = false;
  bool _hasSeenStylusInSession = false;

  // Alternância Automática Mouse <-> Stylus
  bool _isStylusModeActive = false;
  String? _lastMouseTool;
  String? _lastStylusTool;
  Offset? _mouseMoveAnchor;
  int _lastStylusEventTimeMs = 0;

  void _handleAutoSwitchInputMode(PointerEvent event) {
    if (!SettingsService.instance.currentSettings.autoSwitchInputMode) return;
    final kind = event.kind;
    if (kind == PointerDeviceKind.stylus || kind == PointerDeviceKind.invertedStylus) {
      _lastStylusEventTimeMs = DateTime.now().millisecondsSinceEpoch;
      _mouseMoveAnchor = null;
      if (!_isStylusModeActive) {
        _lastMouseTool = widget.canvasContext.activeTool;
        _isStylusModeActive = true;
        final targetTool = _lastStylusTool;
        if (targetTool != null && targetTool != widget.canvasContext.activeTool) {
          widget.canvasContext.setActiveTool(targetTool);
        }
      }
      return;
    }

    if (kind == PointerDeviceKind.mouse && _isStylusModeActive) {
      bool shouldSwitchToMouse = event is PointerDownEvent;
      if (!shouldSwitchToMouse && (event is PointerHoverEvent || event is PointerMoveEvent)) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - _lastStylusEventTimeMs >= 350) {
          _mouseMoveAnchor ??= event.localPosition;
          if ((event.localPosition - _mouseMoveAnchor!).distance >= 18.0) {
            shouldSwitchToMouse = true;
          }
        }
      }
      if (shouldSwitchToMouse) {
        _lastStylusTool = widget.canvasContext.activeTool;
        _isStylusModeActive = false;
        _mouseMoveAnchor = null;
        final targetTool = _lastMouseTool;
        if (targetTool != null && targetTool != widget.canvasContext.activeTool) {
          widget.canvasContext.setActiveTool(targetTool);
        }
      }
    }
  }

  // Gestos de 2 Dedos (Undo / Redo)
  int _lastTwoFingerTapTime = 0;
  int _twoFingerTapCount = 0;
  Timer? _twoFingerTapTimer;

  // Gesto de Long Press no Canvas
  Timer? _longPressTimer;
  Offset? _longPressStartPosition;
  Offset? _longPressCanvasPoint;

  void _resetStemToolInteractions() {
    _isDraggingRuler = false;
    _isRotatingRuler = false;
    _rulerDragStart = null;
    _rulerInitialState = null;
    _isDraggingProtractor = false;
    _isRotatingProtractor = false;
    _isResizingProtractor = false;
    _protractorDragStart = null;
    _protractorInitialState = null;
  }

  @override
  void initState() {
    super.initState();
    _inkHandler = InkInputHandler(
      activeStrokeUpdateNotifier: widget.activeStrokeUpdateNotifier,
      onInteracting: widget.canvasContext.setInteracting,
    );
    _selectionHandler = SelectionInputHandler(
      selectionUpdateNotifier: widget.selectionUpdateNotifier,
      onInteracting: widget.canvasContext.setInteracting,
      onStrokesCommitted: () {
        widget.canvasContext.incrementCommittedStrokes();
        widget.canvasContext.incrementStrokesVersion();
        widget.canvasContext.scheduleAutoSave();
      },
      dragPictureCache: widget.dragPictureCache,
    );
    _panZoomHandler = PanZoomInputHandler(
      panNotifier: widget.panNotifier,
      zoomNotifier: widget.zoomNotifier,
      onInteracting: widget.canvasContext.setInteracting,
      onScheduleBounceCheck: widget.onScheduleBounceCheck,
    );
    SettingsService.instance.addListener(_onSettingsChanged);
    StylusNativeChannel.instance.addListener(_onStylusNativeStateChanged);
    widget.panNotifier.addListener(_onCanvasTransform);
    widget.zoomNotifier.addListener(_onCanvasTransform);
  }

  void _onCanvasTransform() {
    final ctx = widget.canvasContext;
    if (_lastPointerLocalPosition != null && ctx.selectionState.isDraggingSelection) {
      final rawCanvasPoint = (_lastPointerLocalPosition! - ctx.panOffset) / ctx.zoomScale;
      final canvasPoint = Offset(math.max(0.0, rawCanvasPoint.dx), math.max(0.0, rawCanvasPoint.dy));
      _selectionHandler.updateSelection(
        canvasPoint: canvasPoint,
        selectionState: ctx.selectionState,
        selectionType: ctx.selectionState.type,
        zoomScale: ctx.zoomScale,
        onUpdateState: ctx.updateSelectionState,
      );
    }
  }

  void _onStylusNativeStateChanged(StylusNativeStateData state) {
    int buttons = 0;
    if (state.isPrimaryBarrelPressed) buttons |= kSecondaryStylusButton;
    if (state.isSecondaryBarrelPressed) buttons |= 0x08;
    _handleButtonTransitions(
      buttons,
      forcePrimaryPressed: state.isPrimaryBarrelPressed,
      forceSecondaryPressed: state.isSecondaryBarrelPressed,
    );
  }

  void _onSettingsChanged() {
    _resetToolAndToggleStates();
  }

  void _resetToolAndToggleStates() {
    _isPrimaryBarrelToggleActive = false;
    _isSecondaryBarrelToggleActive = false;
    _lastButtonsPrimaryPressed = false;
    _lastButtonsSecondaryPressed = false;
    _isActionExecuting = false;
    _currentActiveAction = null;
    if (_cursorNotifier.value != SystemMouseCursors.basic) {
      _cursorNotifier.value = SystemMouseCursors.basic;
    }
  }

  @override
  void didUpdateWidget(CanvasInputRouter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activePenPreset.id != widget.activePenPreset.id) {
      _isActionExecuting = false;
      _currentActiveAction = null;
    }
    if (oldWidget.panNotifier != widget.panNotifier) {
      oldWidget.panNotifier.removeListener(_onCanvasTransform);
      widget.panNotifier.addListener(_onCanvasTransform);
    }
    if (oldWidget.zoomNotifier != widget.zoomNotifier) {
      oldWidget.zoomNotifier.removeListener(_onCanvasTransform);
      widget.zoomNotifier.addListener(_onCanvasTransform);
    }
  }

  @override
  void dispose() {
    widget.panNotifier.removeListener(_onCanvasTransform);
    widget.zoomNotifier.removeListener(_onCanvasTransform);
    SettingsService.instance.removeListener(_onSettingsChanged);
    StylusNativeChannel.instance.removeListener(_onStylusNativeStateChanged);
    _longPressTimer?.cancel();
    _twoFingerTapTimer?.cancel();
    _hoverNotifier.dispose();
    _cursorNotifier.dispose();
    _panZoomHandler.dispose();
    super.dispose();
  }

  /// Heurística estrita de Rejeição de Palma (Palm Rejection)
  bool _isPalmContact(PointerEvent event) {
    final now = event.timeStamp.inMilliseconds;
    if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus) {
      _lastStylusTimestampMs = now;
      return false;
    }

    // 0. Regra 0 de Prioridade da Caneta: se o stylus estiver desenhando ativamente, qualquer toque capacitivo é rejeitado como palma
    if (_inkHandler.isDrawing) {
      widget.canvasContext.onPalmContactRejected(
        position: event.localPosition,
        contactSize: event.size > 0 ? event.size : (event is PointerDownEvent ? event.radiusMajor : 0),
      );
      return true;
    }

    // 1. Proximidade temporal com caneta ativa (rejeita toques de dedos nos 300ms após uso do stylus)
    if (now - _lastStylusTimestampMs < 300 && _activeTouchPointers.isEmpty) {
      widget.canvasContext.onPalmContactRejected(
        position: event.localPosition,
        contactSize: event.size > 0 ? event.size : (event is PointerDownEvent ? event.radiusMajor : 0),
      );
      return true;
    }

    // 2. Detecção de área de contato estendida (palma da mão apoiada na tela)
    if (event is PointerDownEvent && (event.size > 0.35 || event.radiusMajor > 26.0 || event.radiusMinor > 20.0)) {
      widget.canvasContext.onPalmContactRejected(
        position: event.localPosition,
        contactSize: event.size > 0 ? event.size : event.radiusMajor,
      );
      return true;
    }

    // 3. Pressão excessiva no toque capacitivo sem stylus
    if (event is PointerDownEvent && (event.pressure > 0.95 && event.radiusMajor > 18.0)) {
      widget.canvasContext.onPalmContactRejected(
        position: event.localPosition,
        contactSize: event.size > 0 ? event.size : event.radiusMajor,
      );
      return true;
    }

    return false;
  }

  /// Detecta se o Botão Inferior (Primário / Barrel 1) está pressionado
  bool _isPrimaryBarrelPressed(int buttons) {
    if (StylusNativeChannel.instance.state.isPrimaryBarrelPressed) return true;
    return (buttons & kSecondaryMouseButton != 0) || (buttons & kSecondaryStylusButton != 0);
  }

  /// Detecta se o Botão Superior (Secundário / Barrel 2) está pressionado
  bool _isSecondaryBarrelPressed(int buttons) {
    if (StylusNativeChannel.instance.state.isSecondaryBarrelPressed) return true;
    return (buttons & 0x08 != 0) || (buttons & 0x10 != 0);
  }

  void _handleButtonTransitions(int currentButtons, {bool? forcePrimaryPressed, bool? forceSecondaryPressed}) {
    final settings = SettingsService.instance.currentSettings;

    final isPrimaryPressed = forcePrimaryPressed ?? _isPrimaryBarrelPressed(currentButtons);
    final wasPrimaryPressed = _lastButtonsPrimaryPressed;
    if (!wasPrimaryPressed && isPrimaryPressed) {
      if (settings.stylusPrimaryTriggerMode == StylusTriggerMode.toggle) {
        _isPrimaryBarrelToggleActive = !_isPrimaryBarrelToggleActive;
      }
    }
    _lastButtonsPrimaryPressed = isPrimaryPressed;

    final isSecondaryPressed = forceSecondaryPressed ?? _isSecondaryBarrelPressed(currentButtons);
    final wasSecondaryPressed = _lastButtonsSecondaryPressed;
    if (!wasSecondaryPressed && isSecondaryPressed) {
      if (settings.stylusSecondaryTriggerMode == StylusTriggerMode.toggle) {
        _isSecondaryBarrelToggleActive = !_isSecondaryBarrelToggleActive;
      }
    }
    _lastButtonsSecondaryPressed = isSecondaryPressed;
  }

  StylusBarrelAction _getEffectiveStylusAction(int buttons, PointerDeviceKind? kind) {
    if (kind != PointerDeviceKind.stylus && kind != PointerDeviceKind.invertedStylus) {
      return StylusBarrelAction.disabled;
    }

    // Se Shift ou Ctrl estiverem pressionados (desenho de reta ou seta com mesa digitalizadora),
    // ignora mapeamentos de clique secundário do driver a menos que o botão físico da caneta esteja realmente pressionado.
    final isModifierHeld = InkInputHandler.isShiftModifierPressed() || InkInputHandler.isCtrlModifierPressed();
    if (isModifierHeld &&
        !StylusNativeChannel.instance.state.isPrimaryBarrelPressed &&
        !StylusNativeChannel.instance.state.isSecondaryBarrelPressed &&
        !StylusNativeChannel.instance.state.isInvertedEraser &&
        kind != PointerDeviceKind.invertedStylus) {
      return StylusBarrelAction.disabled;
    }

    final settings = SettingsService.instance.currentSettings;

    // 1. Botão Superior (Secundário / Barrel 2)
    if (settings.stylusSecondaryBarrelAction != StylusBarrelAction.disabled) {
      final isPressed = _isSecondaryBarrelPressed(buttons);
      final isActive = (settings.stylusSecondaryTriggerMode == StylusTriggerMode.hold)
          ? isPressed
          : _isSecondaryBarrelToggleActive;
      if (isActive) {
        return settings.stylusSecondaryBarrelAction;
      }
    }

    // 2. Botão Inferior (Primário / Barrel 1)
    if (settings.stylusPrimaryBarrelAction != StylusBarrelAction.disabled) {
      final isPressed = _isPrimaryBarrelPressed(buttons);
      final isActive = (settings.stylusPrimaryTriggerMode == StylusTriggerMode.hold)
          ? isPressed
          : _isPrimaryBarrelToggleActive;
      if (isActive) {
        return settings.stylusPrimaryBarrelAction;
      }
    }

    // 3. Ponta Traseira Física (Inverted Eraser)
    bool isInverted = kind == PointerDeviceKind.invertedStylus ||
        StylusNativeChannel.instance.state.isInvertedEraser;
    
    if (isInverted) {
      return StylusBarrelAction.strokeEraser;
    }

    return StylusBarrelAction.disabled;
  }

  void _updateHoverState({
    required Offset? position,
    PointerDeviceKind? deviceKind,
    int buttons = 0,
    double pressure = 0.0,
    double distance = 0.0,
    bool isVisible = true,
  }) {
    final nextVisible = isVisible && position != null;
    final prev = _pendingHoverState ?? _hoverNotifier.value;
    if (!nextVisible && !prev.isVisible) {
      return;
    }
    if (nextVisible &&
        prev.isVisible &&
        prev.position != null &&
        prev.buttons == buttons &&
        prev.deviceKind == deviceKind &&
        (prev.position! - position).distanceSquared < 0.25) {
      return;
    }

    final isBarrel = _isPrimaryBarrelPressed(buttons) || _isSecondaryBarrelPressed(buttons);
    final isInverted = deviceKind == PointerDeviceKind.invertedStylus;
    final barrelAction = _getEffectiveStylusAction(buttons, deviceKind);
    final isEraser = isInverted ||
        barrelAction == StylusBarrelAction.strokeEraser ||
        barrelAction == StylusBarrelAction.pixelEraser;

    _pendingHoverState = CanvasHoverState(
      position: position,
      deviceKind: deviceKind,
      buttons: buttons,
      pressure: pressure,
      distance: distance,
      isTemporaryEraser: isEraser,
      isBarrelButton: isBarrel || _isPrimaryBarrelToggleActive || _isSecondaryBarrelToggleActive,
      isInvertedStylus: isInverted,
      activeBarrelAction: barrelAction,
      isVisible: nextVisible,
    );

    if (!_hoverFlushScheduled) {
      _hoverFlushScheduled = true;
      SchedulerBinding.instance.scheduleFrameCallback((_) {
        _hoverFlushScheduled = false;
        if (!mounted) return;
        final pending = _pendingHoverState;
        if (pending != null) {
          _pendingHoverState = null;
          _hoverNotifier.value = pending;
        }
      });
    }
  }
  void _updateCursorForSelection(Offset canvasPoint) {
    MouseCursor nextCursor = SystemMouseCursors.basic;
    final ctx = widget.canvasContext;
    if (ctx.selectionState.hasSelection && ctx.selectionState.bounds != null) {
      final handle = SelectionGeometry.getHandleAtPoint(
        canvasPoint,
        ctx.selectionState.bounds!,
        ctx.zoomScale,
        rotation: ctx.selectionState.rotationAngle,
      );
      switch (handle) {
        case SelectionHandleType.topCenter:
        case SelectionHandleType.bottomCenter:
          nextCursor = SystemMouseCursors.resizeUpDown;
          break;
        case SelectionHandleType.centerLeft:
        case SelectionHandleType.centerRight:
          nextCursor = SystemMouseCursors.resizeLeftRight;
          break;
        case SelectionHandleType.topLeft:
        case SelectionHandleType.bottomRight:
          nextCursor = SystemMouseCursors.resizeUpLeftDownRight;
          break;
        case SelectionHandleType.topRight:
        case SelectionHandleType.bottomLeft:
          nextCursor = SystemMouseCursors.resizeUpRightDownLeft;
          break;
        default:
          break;
      }
    }
    if (_cursorNotifier.value != nextCursor) {
      _cursorNotifier.value = nextCursor;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctx = widget.canvasContext;
    final note = ctx.currentNote;

    final childWidget = widget.builder != null
        ? widget.builder!(context, () => _inkHandler.activeStroke)
        : widget.child!;

    return ValueListenableBuilder<MouseCursor>(
      valueListenable: _cursorNotifier,
      builder: (context, cursor, child) {
        return MouseRegion(
          cursor: cursor,
          onExit: (_) {
            _updateHoverState(position: null, isVisible: false);
          },
          child: child,
        );
      },
      child: Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) {
            _lastPointerLocalPosition = event.localPosition;
            if ((globalIsHoveringFloatingPill &&
                    FloatingBarsSpatialCoordinator.instance.isPointOverAnyBar(event.localPosition)) ||
                widget.isHoveringGraphPlotArea) {
              return;
            }
            _panZoomHandler.handlePointerScroll(event);
          }
        },
        onPointerHover: (event) {
          _handleAutoSwitchInputMode(event);
          _handleButtonTransitions(event.buttons);
          final bool isOverFloatingBar = FloatingBarsSpatialCoordinator.instance.isPointOverAnyBar(event.localPosition);
          globalIsHoveringFloatingPill = isOverFloatingBar || CardFormatFloatingPill.hasActivePopover;

          final rawCanvasPoint = (event.localPosition - ctx.panOffset) / ctx.zoomScale;
          final canvasPoint = Offset(math.max(0.0, rawCanvasPoint.dx), math.max(0.0, rawCanvasPoint.dy));

          _updateCursorForSelection(canvasPoint);

          CardsTelemetryController.instance.updatePointerEvent(
            eventType: 'Hover',
            deviceKind: event.kind,
            buttons: event.buttons,
            pressure: event.pressure,
            screenPosition: event.localPosition,
            canvasPosition: canvasPoint,
            activeTool: ctx.activeTool,
            selectedCardId: ctx.selectedCardId,
            cards: note?.cards,
          );

          if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus) {
            _lastStylusTimestampMs = event.timeStamp.inMilliseconds;
            ctx.onStylusHover(
              position: event.localPosition,
              pressure: event.pressure > 0.0 ? event.pressure : null,
              tilt: event.tilt != 0.0 ? event.tilt : null,
              distance: event.distance != 0.0 ? event.distance : null,
            );
          }

          _updateHoverState(
            position: event.localPosition,
            deviceKind: event.kind,
            buttons: event.buttons,
            pressure: event.pressure,
            distance: event.distance,
            isVisible: true,
          );
        },
        onPointerDown: (event) {
          _handleAutoSwitchInputMode(event);
          _handleButtonTransitions(event.buttons);
          _lastPointerLocalPosition = event.localPosition;
          _panZoomHandler.stopInertia();

          if (widget.isHoveringGraphPlotArea) {
            _isInteractingWithCard = true;
            return;
          }

          // 1. Verificação de Rejeição de Palma
          if (_isPalmContact(event)) {
            _activePalmPointerIds.add(event.pointer);
            return;
          }

          if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus) {
            _lastStylusTimestampMs = event.timeStamp.inMilliseconds;
            _hasSeenStylusInSession = true;
          }

          // Rastreamento Multi-Toque Capacitivo (Dedos)
          if (event.kind == PointerDeviceKind.touch) {
            final media = MediaQuery.sizeOf(context);
            final gestureInsets = MediaQuery.systemGestureInsetsOf(context);
            const minEdgeMargin = 16.0;
            final isNearLeftEdge = event.localPosition.dx <= math.max(minEdgeMargin, gestureInsets.left);
            final isNearRightEdge = event.localPosition.dx >= (media.width - math.max(minEdgeMargin, gestureInsets.right));
            final isNearBottomEdge = event.localPosition.dy >= (media.height - math.max(20.0, gestureInsets.bottom));
            if (isNearLeftEdge || isNearRightEdge || isNearBottomEdge) {
              // Ignora início prematuro de gestos no canvas para permitir navegação do sistema
              return;
            }

            _activeTouchPointers[event.pointer] = event.localPosition;
            _touchPointerStartTimes[event.pointer] = DateTime.now().millisecondsSinceEpoch;
            _touchPointerStartPositions[event.pointer] = event.localPosition;

            if (_activeTouchPointers.length >= 2) {
              _isMultiTouching = true;
              _longPressTimer?.cancel();
              _longPressTimer = null;

              // Cancelamento Imediato de Traço Fantasma (apenas se não for traço de stylus ativo)
              final now = event.timeStamp.inMilliseconds;
              final isStylusActive = (now - _lastStylusTimestampMs < 1200);
              if (_inkHandler.isDrawing && !isStylusActive) {
                _inkHandler.cancelActiveStroke();
              }

              if (_activeTouchPointers.length == 2) {
                final p1 = _activeTouchPointers.values.elementAt(0);
                final p2 = _activeTouchPointers.values.elementAt(1);
                _lastPinchCentroid = (p1 + p2) / 2.0;
                _lastPinchDistance = math.max(10.0, (p1 - p2).distance);
              }
              return;
            }
          }

          ctx.updateMousePos(event.localPosition);
          final rawCanvasPoint = (event.localPosition - ctx.panOffset) / ctx.zoomScale;
          final canvasPoint = Offset(math.max(0.0, rawCanvasPoint.dx), math.max(0.0, rawCanvasPoint.dy));
          ctx.updatePointerInfo(event.timeStamp.inMilliseconds, canvasPoint);

          // Detecta se o toque inicial caiu sobre qualquer área de card ou suas alças de redimensionamento
          final cardHit = note != null
              ? CardsTelemetryController.detectCardZone(
                  cards: note.cards,
                  selectedCardId: ctx.selectedCardId,
                  canvasPoint: canvasPoint,
                )
              : (zone: CardHoverZone.none, card: null);

          final cardUnderPointer = cardHit.card ?? ctx.findCardAtPoint(canvasPoint);
          final bool isOverMediaImage = cardUnderPointer != null &&
              cardUnderPointer.cardType == CardType.media &&
              canvasPoint.dy >= (cardUnderPointer.y + 28.0) &&
              (cardHit.zone == CardHoverZone.none || cardHit.zone == CardHoverZone.body);

          final bool isSisterPdf = cardUnderPointer != null &&
              cardUnderPointer.cardType == CardType.pdf &&
              cardUnderPointer.sourceMasterCardId != null &&
              !cardUnderPointer.isDetached;
          final bool isOverPdfBody = cardUnderPointer != null &&
              cardUnderPointer.cardType == CardType.pdf &&
              canvasPoint.dy >= (cardUnderPointer.y + (isSisterPdf ? 0.0 : 28.0)) &&
              (cardHit.zone == CardHoverZone.none || cardHit.zone == CardHoverZone.body);

          if (isOverMediaImage) {
            final now = DateTime.now().millisecondsSinceEpoch;
            final isDoubleTap = _lastMediaClickCardId == cardUnderPointer.id &&
                (now - _lastMediaClickTime) < 400 &&
                _lastMediaClickPos != null &&
                (event.localPosition - _lastMediaClickPos!).distance < 35.0;

            _lastMediaClickTime = now;
            _lastMediaClickCardId = cardUnderPointer.id;
            _lastMediaClickPos = event.localPosition;

            if (isDoubleTap) {
              _lastMediaClickTime = 0;
              _lastMediaClickCardId = null;
              _lastMediaClickPos = null;
              _activeDrawOverCardId = null;
              _isInteractingWithCard = false;
              _inkHandler.cancelActiveStroke();
              if (note != null && note.strokes.isNotEmpty) {
                final lastStroke = note.strokes.last;
                if (lastStroke.parentCardId == cardUnderPointer.id && lastStroke.points.length <= 4) {
                  note.removeStroke(lastStroke.id);
                  cardUnderPointer.attachedStrokeIds.remove(lastStroke.id);
                  ctx.incrementStrokesVersion();
                }
              }
              ctx.openMediaLightbox(cardUnderPointer.id);
              return;
            }
          } else {
            _lastMediaClickTime = 0;
            _lastMediaClickCardId = null;
            _lastMediaClickPos = null;
          }

          final bool isDrawOverMediaCard = (isOverMediaImage || isOverPdfBody) &&
              (ctx.activeTool == 'pen' ||
                  ctx.activeTool == 'highlighter' ||
                  ctx.activeTool == 'eraser' ||
                  ctx.activeTool == 'laser' ||
                  ctx.activeTool == 'shapes' ||
                  ctx.activeTool == 'shape' ||
                  cardUnderPointer.isDrawOverMode == true);

          if (isDrawOverMediaCard) {
            _activeDrawOverCardId = cardUnderPointer.id;
          } else {
            _activeDrawOverCardId = null;
          }

          final bool isInsideBulkSelection = ctx.selectionState.hasSelection &&
              ctx.selectionState.bounds != null &&
              (SelectionGeometry.getHandleAtPoint(
                    canvasPoint,
                    ctx.selectionState.bounds!,
                    ctx.zoomScale,
                    rotation: ctx.selectionState.rotationAngle,
                    isTouch: event.kind == PointerDeviceKind.touch,
                  ) !=
                  SelectionHandleType.none ||
                  ctx.selectionState.bounds!
                      .inflate((event.kind == PointerDeviceKind.touch ? 20.0 : 10.0) / ctx.zoomScale)
                      .contains(canvasPoint));

          final bool isTouchingCard = !isInsideBulkSelection &&
              (cardHit.zone != CardHoverZone.none || ctx.findCardAtPoint(canvasPoint) != null) &&
              !isDrawOverMediaCard;
          _isInteractingWithCard = isTouchingCard;

          CardsTelemetryController.instance.updatePointerEvent(
            eventType: 'Down',
            deviceKind: event.kind,
            buttons: event.buttons,
            pressure: event.pressure,
            screenPosition: event.localPosition,
            canvasPosition: canvasPoint,
            activeTool: ctx.activeTool,
            selectedCardId: ctx.selectedCardId,
            cards: note?.cards,
            isInteractingWithCard: isTouchingCard,
          );

          final effectiveAction = _getEffectiveStylusAction(event.buttons, event.kind);
          _currentActiveAction = effectiveAction;

          _updateHoverState(
            position: event.localPosition,
            deviceKind: event.kind,
            buttons: event.buttons,
            pressure: event.pressure,
            distance: event.distance,
            isVisible: effectiveAction != StylusBarrelAction.disabled,
          );

          // Agenda gesto de Long-Press no Canvas Vazio
          final nowMs = event.timeStamp.inMilliseconds;
          final isStylusActiveRecently = (nowMs - _lastStylusTimestampMs < 1200);
          final shouldInhibitTouch = _inkHandler.isDrawing || isStylusActiveRecently;

          if (event.kind == PointerDeviceKind.touch && !isTouchingCard && !shouldInhibitTouch) {
            _longPressStartPosition = event.localPosition;
            _longPressCanvasPoint = canvasPoint;
            _longPressTimer?.cancel();
            _longPressTimer = Timer(const Duration(milliseconds: 460), () {
              if (mounted && _activeTouchPointers.length == 1 && !_isMultiTouching) {
                _inkHandler.cancelActiveStroke();
                HapticFeedback.selectionClick();
                ctx.onLongPressCanvas(
                  screenPoint: _longPressStartPosition ?? event.localPosition,
                  canvasPoint: _longPressCanvasPoint ?? canvasPoint,
                );
              }
            });
          }

          // Modo Caneta Desenha / Dedo Move (Stylus-Only Mode por Padrão ou Auto-Switch)
          final settings = SettingsService.instance.currentSettings;
          final bool isStylusOnlyMode = settings.enableStylusOnlyDrawing ||
              (settings.autoSwitchInputMode && _isStylusModeActive);
          if (event.kind == PointerDeviceKind.touch &&
              isStylusOnlyMode &&
              !isTouchingCard &&
              effectiveAction == StylusBarrelAction.disabled &&
              !shouldInhibitTouch) {
            _isActionExecuting = true;
            _currentActiveAction = StylusBarrelAction.pan;
            ctx.hideUIElementsOnInteraction();
            ctx.setInteracting();
            return;
          }

          // Se estiver tocando num card ou suas alças, seleciona se necessário e NÃO permite iniciar traços/formas/borracha
          // IMPORTANTE: Defer o selectCard para pós-frame para que o PointerDown original
          // propagate completamente até os GestureDetectors dos cards antes de qualquer rebuild.
          if (isTouchingCard) {
            final clickedCard = cardUnderPointer;
            if (clickedCard != null) {
              final bool isMediaImageArea = clickedCard.cardType == CardType.media &&
                  canvasPoint.dy >= (clickedCard.y + 28.0) &&
                  (cardHit.zone == CardHoverZone.none || cardHit.zone == CardHoverZone.body);
              if (!isMediaImageArea && ctx.selectedCardId != clickedCard.id) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  ctx.selectCard(clickedCard.id);
                  ctx.updateSelectionState(SelectionState.empty());
                });
              }
            }
            return;
          }

          // 2. Execução da Ação do Barrel Button / Stylus Invertido
          if (effectiveAction != StylusBarrelAction.disabled) {
            _isActionExecuting = true;
            _currentActiveAction = effectiveAction;
            ctx.hideUIElementsOnInteraction();
            ctx.setInteracting();

            switch (effectiveAction) {
              case StylusBarrelAction.strokeEraser:
                ctx.eraseStrokesNear(canvasPoint, mode: EraserMode.stroke);
                ctx.onBarrelButtonPressed(isPressed: true, position: event.localPosition);
                return;
              case StylusBarrelAction.pixelEraser:
                ctx.eraseStrokesNear(canvasPoint, mode: EraserMode.precision);
                ctx.onBarrelButtonPressed(isPressed: true, position: event.localPosition);
                return;
              case StylusBarrelAction.selectionLasso:
                if (note != null) {
                  _selectionHandler.startSelection(
                    canvasPoint: canvasPoint,
                    selectionState: ctx.selectionState,
                    selectionType: SelectionType.lasso,
                    zoomScale: ctx.zoomScale,
                    currentNote: note,
                    onUpdateState: ctx.updateSelectionState,
                  );
                }
                return;
              case StylusBarrelAction.selectionRect:
                if (note != null) {
                  _selectionHandler.startSelection(
                    canvasPoint: canvasPoint,
                    selectionState: ctx.selectionState,
                    selectionType: SelectionType.rectangle,
                    zoomScale: ctx.zoomScale,
                    currentNote: note,
                    onUpdateState: ctx.updateSelectionState,
                  );
                }
                return;
              case StylusBarrelAction.colorPicker:
                ctx.sampleColorAt(canvasPoint);
                ctx.triggerHapticFeedback();
                return;
              case StylusBarrelAction.pan:
                return;
              case StylusBarrelAction.disabled:
                break;
            }
          }

          // 3. Botão do meio (Pan / Navegação de mouse: buttons == 4)
          if (event.buttons == 4 || (event.buttons & kMiddleMouseButton != 0)) {
            _isActionExecuting = true;
            _currentActiveAction = StylusBarrelAction.pan;
            ctx.hideUIElementsOnInteraction();
            ctx.setInteracting();
            return;
          }

          // 4. Toque / Clique Primário / Stylus Drawing
          final bool isTouch = event.kind == PointerDeviceKind.touch;
          final bool canTouchDraw = !isStylusOnlyMode;
          final bool isTouchingInstrument =
              (ctx.rulerState.isVisible && ctx.rulerState.containsPoint(canvasPoint)) ||
              (ctx.protractorState.isVisible && ctx.protractorState.containsPoint(canvasPoint));

          if (isTouch && !canTouchDraw && !isTouchingCard && !isTouchingInstrument) {
            // Rejeição estrita: dedo nunca desenha no modo Stylus-Only
            return;
          }

          if (event.buttons == 1 || (event.buttons & kPrimaryMouseButton != 0) || (event.kind == PointerDeviceKind.stylus && effectiveAction == StylusBarrelAction.disabled)) {
            ctx.hideUIElementsOnInteraction();

            // Interação direta com a Régua STEM (Arrastar ou Rotacionar)
            if (ctx.rulerState.isVisible && ctx.rulerState.containsPoint(canvasPoint)) {
              final isCenter = ctx.rulerState.isNearCenterProtractor(canvasPoint);
              _isRotatingRuler = isCenter;
              _isDraggingRuler = !isCenter;
              _rulerDragStart = canvasPoint;
              _rulerInitialState = ctx.rulerState;
              ctx.setInteracting();
              return;
            }

            // Interação direta com o Transferidor STEM (Arrastar, Rotacionar ou Ajustar Raio)
            if (ctx.protractorState.isVisible && ctx.protractorState.containsPoint(canvasPoint)) {
              final isRotate = ctx.protractorState.isNearRotateHandle(canvasPoint);
              final isResize = !isRotate && ctx.protractorState.isNearRadiusHandle(canvasPoint);
              _isRotatingProtractor = isRotate;
              _isResizingProtractor = isResize;
              _isDraggingProtractor = !isRotate && !isResize;
              _protractorDragStart = canvasPoint;
              _protractorInitialState = ctx.protractorState;
              ctx.setInteracting();
              return;
            }

            // 1. Verifica se o ponto está sobre alguma barra flutuante visível em tela (Toolbar, pílula de card, popover ou sub-barra)
            final bool isOverFloatingBar =
                FloatingBarsSpatialCoordinator.instance.isPointOverAnyBar(event.position) ||
                FloatingBarsSpatialCoordinator.instance.isPointOverAnyBar(event.localPosition);

            // 2. Se houver popover aberto na pílula flutuante (ex: STEM Hub, Cores, Tipografia), o 1º clique fora fecha o popover
            if (CardFormatFloatingPill.hasActivePopover && !isOverFloatingBar && cardUnderPointer == null) {
              CardFormatFloatingPill.closeActivePopover?.call();
              return;
            }

            // 3. Se o clique foi no vazio (fora de qualquer card e fora da barra), desmarca o card imediatamente e desfaz o foco/teclado
            final bool hasActiveTextFocus =
                (FocusManager.instance.primaryFocus?.hasFocus ?? false) || globalIsEditingText;
            if (!isOverFloatingBar &&
                !isDrawOverMediaCard &&
                cardUnderPointer == null &&
                (ctx.selectedCardId != null || hasActiveTextFocus)) {
              FocusManager.instance.primaryFocus?.unfocus();
              SystemChannels.textInput.invokeMethod('TextInput.hide');
              globalIsEditingText = false;
              if (ctx.selectedCardId != null) {
                ctx.selectCard(null);
              }
              if (ctx.selectionState.selectedCardIds.isNotEmpty) {
                ctx.updateSelectionState(SelectionState.empty());
              }
              globalIsHoveringFloatingPill = false;
            }

            // 4. Se o clique é diretamente sobre a barra flutuante, deixa os botões dela processarem o evento sem iniciar traços
            if (isOverFloatingBar) {
              _isInteractingWithCard = true;
              return;
            }

            if (note != null) {
              // Se há uma seleção ativa no canvas, checamos primeiro se o toque foi sobre ela
              // (nas alças de redimensionamento/rotação ou no corpo da seleção para mover).
              if (ctx.selectionState.hasSelection) {
                final bounds = ctx.selectionState.bounds;
                if (bounds != null) {
                  final bool isTouchEvent = event.kind == PointerDeviceKind.touch;
                  final handle = SelectionGeometry.getHandleAtPoint(
                    canvasPoint,
                    bounds,
                    ctx.zoomScale,
                    rotation: ctx.selectionState.rotationAngle,
                    isTouch: isTouchEvent,
                  );
                  final isInside = bounds.inflate((isTouchEvent ? 20.0 : 10.0) / ctx.zoomScale).contains(canvasPoint);

                  if (handle != SelectionHandleType.none || isInside) {
                    // Usuário clicou na seleção existente para manipular/mover/redimensionar
                    _selectionHandler.startSelection(
                      canvasPoint: canvasPoint,
                      selectionState: ctx.selectionState,
                      selectionType: ctx.selectionState.type,
                      zoomScale: ctx.zoomScale,
                      currentNote: note,
                      onUpdateState: ctx.updateSelectionState,
                      isTouch: isTouchEvent,
                    );
                    return;
                  } else {
                    // Usuário clicou FORA da seleção existente -> limpa a seleção
                    ctx.updateSelectionState(SelectionState.empty());
                  }
                }
              }

              if (widget.isSelectingArea) {
                return;
              }

              if (ctx.activeTool == 'card_insert') {
                ctx.insertCardAt(canvasPoint);
                return;
              } else if (ctx.activeTool == 'laser') {
                ctx.laserEngine.onPointerDown(canvasPoint);
                return;
              } else if (ctx.activeTool == 'select') {
                final bool isTouchEvent = event.kind == PointerDeviceKind.touch;
                _selectionHandler.startSelection(
                  canvasPoint: canvasPoint,
                  selectionState: ctx.selectionState,
                  selectionType: ctx.selectionType,
                  zoomScale: ctx.zoomScale,
                  currentNote: note,
                  onUpdateState: ctx.updateSelectionState,
                  isTouch: isTouchEvent,
                );
                return;
              }

              if (ctx.activeTool == 'pen') {
                if (_inkHandler.isDrawing) {
                  final prevStroke = _inkHandler.finishStroke();
                  if (prevStroke != null) {
                    widget.onCommitStroke(prevStroke);
                  }
                }
                _activeDrawingPointerId = event.pointer;
                final pressure = event.kind != PointerDeviceKind.mouse && event.pressure > 0.0
                    ? event.pressure
                    : 0.6;
                _inkHandler.startStroke(
                  canvasPoint: canvasPoint,
                  pressure: pressure,
                  preset: widget.activePenPreset,
                  rulerState: ctx.rulerState,
                  protractorState: ctx.protractorState,
                  drawAndHoldDurationMs: SettingsService.instance.currentSettings.drawAndHoldDurationMs,
                );
              } else if (ctx.activeTool == 'shapes') {
                if (_inkHandler.isDrawing) {
                  final prevStroke = _inkHandler.finishStroke();
                  if (prevStroke != null) {
                    widget.onCommitStroke(prevStroke);
                  }
                }
                _activeDrawingPointerId = event.pointer;
                final pressure = event.kind != PointerDeviceKind.mouse && event.pressure > 0.0
                    ? event.pressure
                    : 0.6;
                _inkHandler.startGeometricShape(
                  shapeType: ctx.activeShapeType,
                  canvasPoint: canvasPoint,
                  pressure: pressure,
                  preset: widget.activePenPreset,
                );
              } else if (ctx.activeTool == 'eraser') {
                ctx.eraseStrokesNear(canvasPoint);
              }
            }
          }
        },
        onPointerMove: (event) {
          _handleAutoSwitchInputMode(event);
          _handleButtonTransitions(event.buttons);
          if (_activePalmPointerIds.contains(event.pointer)) {
            return;
          }

          // Inking session pointer ID lock: ignore secondary pointers to prevent zig-zag artifacts
          if (_activeDrawingPointerId != null && event.pointer != _activeDrawingPointerId) {
            return;
          }

          if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus) {
            _lastStylusTimestampMs = event.timeStamp.inMilliseconds;
          }

          final isPanningMove = _isMultiTouching ||
              event.buttons == 4 ||
              (event.buttons & kMiddleMouseButton != 0) ||
              (_isActionExecuting && _currentActiveAction == StylusBarrelAction.pan);

          _lastPointerLocalPosition = event.localPosition;
          if (!_inkHandler.isDrawing && !isPanningMove) {
            ctx.updateMousePos(event.localPosition);
          }

          if (_lastMediaClickPos != null && (event.localPosition - _lastMediaClickPos!).distance > 6.0) {
            _lastMediaClickTime = 0;
            _lastMediaClickCardId = null;
            _lastMediaClickPos = null;
          }

          // Rastreamento Multi-Toque (Pinch-to-zoom, Pan de 2 dedos, Swipe de 3 dedos)
          if (event.kind == PointerDeviceKind.touch && _activeTouchPointers.containsKey(event.pointer)) {
            _activeTouchPointers[event.pointer] = event.localPosition;

            if (_longPressStartPosition != null && (event.localPosition - _longPressStartPosition!).distance > 12.0) {
              _longPressTimer?.cancel();
              _longPressTimer = null;
            }

            if (_activeTouchPointers.length == 2 && _lastPinchCentroid != null && _lastPinchDistance != null) {
              final p1 = _activeTouchPointers.values.elementAt(0);
              final p2 = _activeTouchPointers.values.elementAt(1);
              final rawCentroid = (p1 + p2) / 2.0;
              final rawDist = math.max(10.0, (p1 - p2).distance);

              final prevDist = _lastPinchDistance!;
              final prevCentroid = _lastPinchCentroid!;

              // Filtro anti-jitter: Deadband capacitivo e suavização exponencial (EMA)
              final distDelta = rawDist - prevDist;
              double effectiveDist = prevDist;
              if (distDelta.abs() >= 1.2) {
                // Suavização EMA com fator 0.85 para eliminar oscilação de 120Hz/240Hz
                effectiveDist = prevDist + distDelta * 0.85;
              }

              final centroidDelta = rawCentroid - prevCentroid;
              final effectiveCentroid = prevCentroid + centroidDelta * 0.85;

              final scaleRatio = effectiveDist / prevDist;

              _panZoomHandler.handleMultiTouchTransform(
                previousCentroid: prevCentroid,
                currentCentroid: effectiveCentroid,
                scaleRatio: scaleRatio,
              );

              _lastPinchCentroid = effectiveCentroid;
              _lastPinchDistance = effectiveDist;
              return;
            } else if (_activeTouchPointers.length >= 3) {
              final startPos = _touchPointerStartPositions[event.pointer];
              if (startPos != null && (event.localPosition.dy - startPos.dy).abs() > 60.0) {
                if (!_hasTriggeredTripleSwipe) {
                  _hasTriggeredTripleSwipe = true;
                  ctx.onTripleSwipeGesture();
                  HapticFeedback.mediumImpact();
                }
              }
              return;
            }
          }

          final rawCanvasPoint = (event.localPosition - ctx.panOffset) / ctx.zoomScale;
          final canvasPoint = Offset(math.max(0.0, rawCanvasPoint.dx), math.max(0.0, rawCanvasPoint.dy));

          final isInteractingCard = _isInteractingWithCard || CardsTelemetryController.instance.isInteractingWithCard;
          final isActivelyErasing = (ctx.activeTool == 'eraser' && event.buttons != 0) ||
              (_isActionExecuting && (_currentActiveAction == StylusBarrelAction.strokeEraser || _currentActiveAction == StylusBarrelAction.pixelEraser));

          if (!_inkHandler.isDrawing && !isActivelyErasing) {
            CardsTelemetryController.instance.updatePointerEvent(
              eventType: 'Move',
              deviceKind: event.kind,
              buttons: event.buttons,
              pressure: event.pressure,
              screenPosition: event.localPosition,
              canvasPosition: canvasPoint,
              activeTool: ctx.activeTool,
              selectedCardId: ctx.selectedCardId,
              cards: note?.cards,
              isInteractingWithCard: isInteractingCard,
            );
          }

          final effectiveAction = _getEffectiveStylusAction(event.buttons, event.kind);
          if (!_inkHandler.isDrawing && !isPanningMove) {
            _updateHoverState(
              position: event.localPosition,
              deviceKind: event.kind,
              buttons: event.buttons,
              pressure: event.pressure,
              distance: event.distance,
              isVisible: _isActionExecuting || effectiveAction != StylusBarrelAction.disabled,
            );
          }

          final bool isNonPanBarrelActionActive =
              (_isActionExecuting &&
                  _currentActiveAction != null &&
                  _currentActiveAction != StylusBarrelAction.pan &&
                  _currentActiveAction != StylusBarrelAction.disabled) ||
              (event.kind == PointerDeviceKind.stylus &&
                  effectiveAction != StylusBarrelAction.disabled &&
                  effectiveAction != StylusBarrelAction.pan);

          if (!widget.isHoveringGraphPlotArea &&
              !isNonPanBarrelActionActive &&
              (event.buttons == 4 || (event.buttons & kMiddleMouseButton != 0) || (_isActionExecuting && _currentActiveAction == StylusBarrelAction.pan))) {
            _panZoomHandler.handlePanDelta(event.delta);
            return;
          }

          // Se estiver interagindo com um Card (arrastando, redimensionando, digitando),
          // bloqueia estritamente qualquer desenho de tinta, borracha ou laço do canvas.
          if (isInteractingCard) {
            return;
          }

          // Execução de ação contínua do Stylus Barrel Button
          if (_isActionExecuting && _currentActiveAction != null) {
            ctx.setInteracting();
            switch (_currentActiveAction!) {
              case StylusBarrelAction.strokeEraser:
                ctx.eraseStrokesNear(canvasPoint, mode: EraserMode.stroke);
                return;
              case StylusBarrelAction.pixelEraser:
                ctx.eraseStrokesNear(canvasPoint, mode: EraserMode.precision);
                return;
              case StylusBarrelAction.selectionLasso:
                _selectionHandler.updateSelection(
                  canvasPoint: canvasPoint,
                  selectionState: ctx.selectionState,
                  selectionType: SelectionType.lasso,
                  zoomScale: ctx.zoomScale,
                  onUpdateState: ctx.updateSelectionState,
                );
                return;
              case StylusBarrelAction.selectionRect:
                _selectionHandler.updateSelection(
                  canvasPoint: canvasPoint,
                  selectionState: ctx.selectionState,
                  selectionType: SelectionType.rectangle,
                  zoomScale: ctx.zoomScale,
                  onUpdateState: ctx.updateSelectionState,
                );
                return;
              case StylusBarrelAction.colorPicker:
                ctx.sampleColorAt(canvasPoint);
                return;
              case StylusBarrelAction.pan:
                _panZoomHandler.handlePanDelta(event.delta);
                return;
              case StylusBarrelAction.disabled:
                break;
            }
          }

          final settingsMove = SettingsService.instance.currentSettings;
          final bool isStylusOnlyMode = settingsMove.enableStylusOnlyDrawing ||
              (settingsMove.autoSwitchInputMode && _isStylusModeActive);
          final bool isTouch = event.kind == PointerDeviceKind.touch;
          final bool canTouchDraw = !isStylusOnlyMode;
          final bool isManipulatingInstrument =
              _isDraggingRuler ||
              _isRotatingRuler ||
              _isDraggingProtractor ||
              _isRotatingProtractor ||
              _isResizingProtractor;

          if (isTouch && !canTouchDraw && !isManipulatingInstrument) {
            // Dedo em movimento no modo Stylus-Only atua estritamente no Pan
            if (_currentActiveAction == StylusBarrelAction.pan) {
              _panZoomHandler.handlePanDelta(event.delta);
            }
            return;
          }

          final isStylusDrawingMove = event.kind == PointerDeviceKind.stylus &&
              effectiveAction == StylusBarrelAction.disabled &&
              (event.pressure > 0.0 || _inkHandler.isDrawing);

          if (event.buttons == 1 || (event.buttons & kPrimaryMouseButton != 0) || isStylusDrawingMove) {
            if (ctx.activeTool == 'laser') {
              ctx.laserEngine.onPointerMove(canvasPoint);
              return;
            }

            // Movimentação / Rotação da Régua STEM
            if (_isDraggingRuler && _rulerDragStart != null && _rulerInitialState != null) {
              ctx.setInteracting();
              final delta = canvasPoint - _rulerDragStart!;
              ctx.updateRulerState(_rulerInitialState!.copyWith(
                center: _rulerInitialState!.center + delta,
              ));
              return;
            }

            if (_isRotatingRuler && _rulerInitialState != null && _rulerDragStart != null) {
              ctx.setInteracting();
              final center = _rulerInitialState!.center;
              final initialAngle = math.atan2(_rulerDragStart!.dy - center.dy, _rulerDragStart!.dx - center.dx);
              final currentAngle = math.atan2(canvasPoint.dy - center.dy, canvasPoint.dx - center.dx);

              double diff = currentAngle - initialAngle;
              while (diff > math.pi) {
                diff -= 2 * math.pi;
              }
              while (diff < -math.pi) {
                diff += 2 * math.pi;
              }

              final targetAngle = _rulerInitialState!.angle + diff;
              final snapped = StemRulerState.snapAngle(targetAngle);
              ctx.updateRulerState(_rulerInitialState!.copyWith(angle: snapped));
              return;
            }

            // Movimentação / Rotação do Transferidor STEM
            if (_isDraggingProtractor && _protractorDragStart != null && _protractorInitialState != null) {
              ctx.setInteracting();
              final delta = canvasPoint - _protractorDragStart!;
              ctx.updateProtractorState(_protractorInitialState!.copyWith(
                center: _protractorInitialState!.center + delta,
              ));
              return;
            }

            if (_isRotatingProtractor && _protractorInitialState != null && _protractorDragStart != null) {
              ctx.setInteracting();
              final center = _protractorInitialState!.center;
              final initialAngle = math.atan2(_protractorDragStart!.dy - center.dy, _protractorDragStart!.dx - center.dx);
              final currentAngle = math.atan2(canvasPoint.dy - center.dy, canvasPoint.dx - center.dx);

              double diff = currentAngle - initialAngle;
              while (diff > math.pi) {
                diff -= 2 * math.pi;
              }
              while (diff < -math.pi) {
                diff += 2 * math.pi;
              }

              final targetAngle = _protractorInitialState!.angle + diff;
              final snapped = StemProtractorState.snapAngle(targetAngle);
              ctx.updateProtractorState(_protractorInitialState!.copyWith(angle: snapped));
              return;
            }

            if (_isResizingProtractor && _protractorInitialState != null) {
              ctx.setInteracting();
              final newRadius = (canvasPoint - _protractorInitialState!.center).distance;
              ctx.updateProtractorState(_protractorInitialState!.copyWith(radius: newRadius));
              return;
            }

            if (note != null) {
              if (widget.isSelectingArea) {
                return;
              }
              // Se a seleção estiver ativa sendo arrastada ou redimensionada pelas alças
              if (ctx.selectionState.isDraggingSelection || ctx.selectionState.isTransforming) {
                _selectionHandler.updateSelection(
                  canvasPoint: canvasPoint,
                  selectionState: ctx.selectionState,
                  selectionType: ctx.selectionState.type,
                  zoomScale: ctx.zoomScale,
                  onUpdateState: ctx.updateSelectionState,
                );
                return;
              }

              if (ctx.activeTool == 'pen') {
                final pressure = event.kind != PointerDeviceKind.mouse && event.pressure > 0.0
                    ? event.pressure
                    : 0.6;
                _inkHandler.appendPoint(
                  canvasPoint: canvasPoint,
                  pressure: pressure,
                  preset: widget.activePenPreset,
                  rulerState: ctx.rulerState,
                  protractorState: ctx.protractorState,
                  drawAndHoldDurationMs: SettingsService.instance.currentSettings.drawAndHoldDurationMs,
                );
              } else if (ctx.activeTool == 'shapes') {
                final pressure = event.kind != PointerDeviceKind.mouse && event.pressure > 0.0
                    ? event.pressure
                    : 0.6;
                _inkHandler.updateGeometricShape(
                  shapeType: ctx.activeShapeType,
                  canvasPoint: canvasPoint,
                  pressure: pressure,
                  preset: widget.activePenPreset,
                );
              } else if (ctx.activeTool == 'eraser') {
                ctx.eraseStrokesNear(canvasPoint);
              } else if (ctx.activeTool == 'select') {
                _selectionHandler.updateSelection(
                  canvasPoint: canvasPoint,
                  selectionState: ctx.selectionState,
                  selectionType: ctx.selectionType,
                  zoomScale: ctx.zoomScale,
                  onUpdateState: ctx.updateSelectionState,
                );
              }
            }
          }
        },
        onPointerUp: (event) {
          _lastPointerLocalPosition = null;
          _handleButtonTransitions(event.buttons);
          _longPressTimer?.cancel();
          _longPressTimer = null;

          if (_activeDrawingPointerId == event.pointer) {
            _activeDrawingPointerId = null;
          } else if (_activeDrawingPointerId != null && event.kind != PointerDeviceKind.touch) {
            return;
          }

          if (event.kind == PointerDeviceKind.touch) {
            final startTime = _touchPointerStartTimes.remove(event.pointer);
            final startPos = _touchPointerStartPositions.remove(event.pointer);
            final wasMultiTouch = _isMultiTouching;
            _activeTouchPointers.remove(event.pointer);

            // Recalcula a linha de base quando restarem >= 2 dedos para evitar saltos de zoom (3->2 dedos)
            if (_activeTouchPointers.length >= 2) {
              final it = _activeTouchPointers.values.iterator;
              it.moveNext();
              final p1 = it.current;
              it.moveNext();
              final p2 = it.current;
              _lastPinchCentroid = (p1 + p2) / 2.0;
              _lastPinchDistance = math.max(10.0, (p1 - p2).distance);
            } else {
              _lastPinchCentroid = null;
              _lastPinchDistance = null;
            }

            if (_activeTouchPointers.isEmpty) {
              final endedAction = _currentActiveAction;
              _isMultiTouching = false;
              _hasTriggeredTripleSwipe = false;
              _isActionExecuting = false;
              _currentActiveAction = null;
              if (wasMultiTouch || endedAction == StylusBarrelAction.pan) {
                _panZoomHandler.startInertia();
              }

              final now = DateTime.now().millisecondsSinceEpoch;
              final duration = startTime != null ? now - startTime : 999;
              final moved = (startPos != null && (event.localPosition - startPos).distance > 22.0);

              // Reconhecimento de Undo (2 toques com 2 dedos) e Redo (3 toques com 2 dedos) com debounce para não disparar undo antes do redo
              if (wasMultiTouch && duration < 340 && !moved) {
                if (now - _lastTwoFingerTapTime < 380) {
                  _twoFingerTapCount++;
                } else {
                  _twoFingerTapCount = 1;
                }
                _lastTwoFingerTapTime = now;
                _twoFingerTapTimer?.cancel();

                if (_twoFingerTapCount == 2) {
                  _twoFingerTapTimer = Timer(const Duration(milliseconds: 240), () {
                    if (!mounted) return;
                    if (_twoFingerTapCount == 2) {
                      ctx.undo();
                      HapticFeedback.lightImpact();
                      widget.onScheduleBounceCheck();
                    }
                    _twoFingerTapCount = 0;
                  });
                } else if (_twoFingerTapCount >= 3) {
                  ctx.redo();
                  HapticFeedback.mediumImpact();
                  _twoFingerTapCount = 0;
                  widget.onScheduleBounceCheck();
                }
              }
            }
            if (wasMultiTouch) {
              return;
            }
          }

          if (_activePalmPointerIds.remove(event.pointer)) {
            return;
          }

          // If an inking session is active, ignore pointer up from other pointers
          if (_activeDrawingPointerId != null && event.pointer != _activeDrawingPointerId) {
            return;
          }
          if (_activeDrawingPointerId == event.pointer) {
            _activeDrawingPointerId = null;
          }

          final rawCanvasPoint = (event.localPosition - ctx.panOffset) / ctx.zoomScale;
          final canvasPoint = Offset(math.max(0.0, rawCanvasPoint.dx), math.max(0.0, rawCanvasPoint.dy));

          final bool primaryStillPressed = (event.buttons & kPrimaryMouseButton) != 0;
          final bool stillDraggingCard = CardsTelemetryController.instance.current.isDraggingCard && primaryStillPressed;

          CardsTelemetryController.instance.updatePointerEvent(
            eventType: 'Up',
            deviceKind: event.kind,
            buttons: event.buttons,
            pressure: 0.0,
            screenPosition: event.localPosition,
            canvasPosition: canvasPoint,
            activeTool: ctx.activeTool,
            selectedCardId: ctx.selectedCardId,
            cards: note?.cards,
            isInteractingWithCard: stillDraggingCard || (primaryStillPressed && _isInteractingWithCard),
          );

          // Failsafe: encerra drag ou resize apenas quando o botao primario foi de fato liberado
          if (!primaryStillPressed) {
            if (CardsTelemetryController.instance.current.isResizingCard) {
              CardsTelemetryController.instance.endCardResize();
            }
            if (CardsTelemetryController.instance.current.isDraggingCard) {
              CardsTelemetryController.instance.endCardDrag();
            }

            if (_isInteractingWithCard) {
              _isInteractingWithCard = false;
              CardsTelemetryController.instance.setInteractingWithCard(false);
              return;
            }
          }

          if (_isActionExecuting && _currentActiveAction != null) {
            final finishedAction = _currentActiveAction!;
            _isActionExecuting = false;
            _currentActiveAction = null;

            switch (finishedAction) {
              case StylusBarrelAction.strokeEraser:
              case StylusBarrelAction.pixelEraser:
                ctx.scheduleEraseCommit();
                ctx.onBarrelButtonPressed(isPressed: false, position: event.localPosition);
                break;
              case StylusBarrelAction.selectionLasso:
              case StylusBarrelAction.selectionRect:
                _selectionHandler.finishSelection(
                  selectionState: ctx.selectionState,
                  currentNote: note,
                  onUpdateState: ctx.updateSelectionState,
                );
                break;
              case StylusBarrelAction.colorPicker:
                break;
              case StylusBarrelAction.pan:
                _panZoomHandler.startInertia();
                widget.onScheduleBounceCheck();
                break;
              case StylusBarrelAction.disabled:
                break;
            }

            _updateHoverState(
              position: event.localPosition,
              deviceKind: event.kind,
              buttons: 0,
              pressure: 0.0,
              isVisible: true,
            );
            return;
          }

          if (ctx.activeTool == 'laser') {
            ctx.laserEngine.onPointerUp();
            return;
          }

          if (_isDraggingRuler || _isRotatingRuler || _isDraggingProtractor || _isRotatingProtractor || _isResizingProtractor) {
            _resetStemToolInteractions();
            return;
          }

          // Se finalizou o arraste ou transformação da seleção existente
          if (ctx.selectionState.isDraggingSelection || ctx.selectionState.isTransforming) {
            if (note != null) {
              _selectionHandler.finishSelection(
                selectionState: ctx.selectionState,
                currentNote: note,
                onUpdateState: ctx.updateSelectionState,
              );
            }
            return;
          }

          if (ctx.activeTool == 'pen' || ctx.activeTool == 'shapes') {
            final finishedStroke = _inkHandler.finishStroke();
            if (finishedStroke != null) {
              final targetCardId = _activeDrawOverCardId;
              final strokeToCommit = targetCardId != null
                  ? finishedStroke.copyWith(parentCardId: targetCardId)
                  : finishedStroke;

              widget.onCommitStroke(strokeToCommit);
              if (targetCardId != null) {
                ctx.attachStrokeToCard(targetCardId, strokeToCommit.id);
              }
            }
          } else if (ctx.activeTool == 'eraser') {
            ctx.scheduleEraseCommit();
          } else if (ctx.activeTool == 'select') {
            _selectionHandler.finishSelection(
              selectionState: ctx.selectionState,
              currentNote: note,
              onUpdateState: ctx.updateSelectionState,
            );
          }
          _activeDrawOverCardId = null;
        },
        onPointerCancel: (event) {
          _lastPointerLocalPosition = null;
          _handleButtonTransitions(event.buttons);
          _longPressTimer?.cancel();
          _longPressTimer = null;
          _resetStemToolInteractions();
          if (_inkHandler.isDrawing) {
            _inkHandler.cancelActiveStroke();
          }
          _activeTouchPointers.remove(event.pointer);
          _touchPointerStartTimes.remove(event.pointer);
          _touchPointerStartPositions.remove(event.pointer);
          if (_activeTouchPointers.length >= 2) {
            final it = _activeTouchPointers.values.iterator;
            it.moveNext();
            final p1 = it.current;
            it.moveNext();
            final p2 = it.current;
            _lastPinchCentroid = (p1 + p2) / 2.0;
            _lastPinchDistance = math.max(10.0, (p1 - p2).distance);
          } else {
            _lastPinchCentroid = null;
            _lastPinchDistance = null;
          }
          if (_activeTouchPointers.isEmpty) {
            _isMultiTouching = false;
            _isActionExecuting = false;
            _currentActiveAction = null;
          }
          _panZoomHandler.stopInertia();
          _activeDrawOverCardId = null;
          _activePalmPointerIds.remove(event.pointer);
          if (_activeDrawingPointerId == event.pointer) {
            _activeDrawingPointerId = null;
          }
          final bool primaryStillPressed = (event.buttons & kPrimaryMouseButton) != 0;
          if (!primaryStillPressed) {
            _isInteractingWithCard = false;
            CardsTelemetryController.instance.setInteractingWithCard(false);
            if (CardsTelemetryController.instance.current.isResizingCard) {
              CardsTelemetryController.instance.endCardResize();
            }
            if (CardsTelemetryController.instance.current.isDraggingCard) {
              CardsTelemetryController.instance.endCardDrag();
            }
          }
          CardsTelemetryController.instance.updatePointerEvent(
            eventType: 'Cancel',
            deviceKind: event.kind,
            buttons: event.buttons,
            pressure: 0.0,
            screenPosition: event.localPosition,
            canvasPosition: null,
            activeTool: ctx.activeTool,
            selectedCardId: ctx.selectedCardId,
            cards: note?.cards,
            isInteractingWithCard: primaryStillPressed && (CardsTelemetryController.instance.current.isDraggingCard || _isInteractingWithCard),
          );
          if (_isActionExecuting && _currentActiveAction != null) {
            if (_currentActiveAction == StylusBarrelAction.strokeEraser ||
                _currentActiveAction == StylusBarrelAction.pixelEraser) {
              ctx.scheduleEraseCommit();
            }
          }
          _isActionExecuting = false;
          _currentActiveAction = null;
        },
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            childWidget,
            // Camada de Feedback Visual de Hover Desacoplada e Suave
            Positioned.fill(
              child: IgnorePointer(
                child: _CanvasHoverFeedbackOverlay(
                  hoverNotifier: _hoverNotifier,
                  canvasContext: ctx,
                  activePenPreset: widget.activePenPreset,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Overlay visual de feedback de hover do stylus/mouse limpo e de alta precisão.
class _CanvasHoverFeedbackOverlay extends StatelessWidget {
  final ValueNotifier<CanvasHoverState> hoverNotifier;
  final CanvasInputContext canvasContext;
  final PenSlotPreset activePenPreset;

  const _CanvasHoverFeedbackOverlay({
    required this.hoverNotifier,
    required this.canvasContext,
    required this.activePenPreset,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _HoverRingCustomPainter(
          hoverNotifier: hoverNotifier,
          canvasContext: canvasContext,
          activePenPreset: activePenPreset,
          repaint: Listenable.merge([
            hoverNotifier,
            MoscaroThemeController.instance,
            SettingsService.instance,
          ]),
        ),
      ),
    );
  }
}

/// CustomPainter para desenhar os anéis luminosos e retículos de alta precisão.
class _HoverRingCustomPainter extends CustomPainter {
  final ValueNotifier<CanvasHoverState> hoverNotifier;
  final CanvasInputContext canvasContext;
  final PenSlotPreset activePenPreset;

  final Paint _ringPaint = Paint()..style = PaintingStyle.stroke;
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _borderPaint = Paint()..style = PaintingStyle.stroke;

  _HoverRingCustomPainter({
    required this.hoverNotifier,
    required this.canvasContext,
    required this.activePenPreset,
    Listenable? repaint,
  }) : super(repaint: repaint ?? hoverNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final settings = SettingsService.instance.currentSettings;
    if (!settings.enableStylusHoverPreview) return;

    final hoverState = hoverNotifier.value;
    if (!hoverState.isVisible || hoverState.position == null) return;

    // Oculta o retículo de hover quando a caneta estiver tocando a tela/escrevendo (pressão > 0)
    // para evitar o círculo expansivo intrusivo sob a ponta física da caneta.
    if (hoverState.pressure > 0.0 && !hoverState.isTemporaryEraser && !hoverState.isInvertedStylus) {
      return;
    }

    final center = hoverState.position!;
    final zoom = canvasContext.zoomScale;

    String effectiveTool = canvasContext.activeTool;
    final barrelAction = hoverState.activeBarrelAction;

    if (hoverState.isInvertedStylus) {
      effectiveTool = 'eraser';
    } else if (barrelAction != null && barrelAction != StylusBarrelAction.disabled) {
      switch (barrelAction) {
        case StylusBarrelAction.strokeEraser:
        case StylusBarrelAction.pixelEraser:
          effectiveTool = 'eraser';
          break;
        case StylusBarrelAction.selectionLasso:
        case StylusBarrelAction.selectionRect:
          effectiveTool = 'select';
          break;
        case StylusBarrelAction.colorPicker:
          effectiveTool = 'colorPicker';
          break;
        case StylusBarrelAction.pan:
          effectiveTool = 'pan';
          break;
        case StylusBarrelAction.disabled:
          break;
      }
    }

    final isEraser = effectiveTool == 'eraser' ||
        hoverState.isTemporaryEraser ||
        hoverState.isInvertedStylus;

    if (isEraser) {
      return;
    }

    double radius = 10.0;
    if (effectiveTool == 'pen' || effectiveTool == 'shapes') {
      radius = math.max(2.5, (activePenPreset.strokeWidth * zoom) / 2.0);
    } else if (effectiveTool == 'laser') {
      radius = 7.0;
    }

    final theme = MoscaroThemeController.instance.currentTheme;
    final accentPrimary = theme.accentPrimary;
    final penColor = activePenPreset.color;

    if (effectiveTool == 'laser') {
      _fillPaint.color = const Color(0xFFFF0055).withValues(alpha: 0.35);
      canvas.drawCircle(center, 6.0, _fillPaint);

      _fillPaint.color = const Color(0xFFFF2A6D);
      canvas.drawCircle(center, 2.5, _fillPaint);
      return;
    }

    if (effectiveTool == 'select') {
      _ringPaint
        ..color = accentPrimary.withValues(alpha: 0.75)
        ..strokeWidth = 1.0;
      canvas.drawCircle(center, radius, _ringPaint);

      _fillPaint.color = Colors.white;
      canvas.drawCircle(center, 1.2, _fillPaint);
      return;
    }

    if (effectiveTool == 'colorPicker') {
      _ringPaint
        ..color = accentPrimary
        ..strokeWidth = 1.2;
      canvas.drawCircle(center, radius, _ringPaint);

      _fillPaint.color = penColor;
      canvas.drawCircle(center, 3.5, _fillPaint);

      _borderPaint
        ..color = Colors.white.withValues(alpha: 0.8)
        ..strokeWidth = 0.8;
      canvas.drawCircle(center, 3.5, _borderPaint);
      return;
    }

    if (effectiveTool == 'pan') {
      _ringPaint
        ..color = accentPrimary.withValues(alpha: 0.6)
        ..strokeWidth = 1.0;
      canvas.drawCircle(center, radius, _ringPaint);

      _fillPaint.color = Colors.white;
      canvas.drawCircle(center, 1.2, _fillPaint);
      return;
    }

    // Feedback da Caneta / Formas: Anel na espessura exata da caneta + micro-ponto de precisão
    _ringPaint
      ..color = penColor.withValues(alpha: 0.55)
      ..strokeWidth = 0.9;
    canvas.drawCircle(center, radius, _ringPaint);

    _fillPaint.color = penColor.computeLuminance() > 0.6 ? Colors.black87 : Colors.white;
    canvas.drawCircle(center, 1.2, _fillPaint);
  }

  @override
  bool shouldRepaint(covariant _HoverRingCustomPainter oldDelegate) {
    return oldDelegate.hoverNotifier != hoverNotifier ||
        oldDelegate.canvasContext != canvasContext ||
        oldDelegate.activePenPreset != activePenPreset;
  }
}

