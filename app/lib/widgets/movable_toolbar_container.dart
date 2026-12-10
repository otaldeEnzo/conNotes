import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_glass_preset.dart';
import '../controllers/floating_toolbar_dock_controller.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../models/bar_orientation.dart';
import '../models/floating_bar_dock_state.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'svg_icon.dart';

typedef MovableToolbarBuilder = Widget Function(
  BuildContext context,
  Axis direction,
  bool isMinimized,
  GestureDragStartCallback onDragStart,
  GestureDragUpdateCallback onDragUpdate,
  GestureDragEndCallback onDragEnd,
  void Function([Offset? gripCenter]) onToggleAxis,
  VoidCallback onToggleMinimize,
  VoidCallback onDoubleTapGrip, {
  void Function(bool clockwise, [Offset? gripCenter])? onRotate,
  BarOrientation? orientation,
});

/// Container espacial que posiciona, anima e resolve a logística em tempo real da Toolbar Principal,
/// Sub-Barras ativas, e o Ghost Snap Preview composto (144Hz Zero-Rebuild).
class MovableToolbarContainer extends StatefulWidget {
  final FloatingToolbarDockController dockController;
  final MovableToolbarBuilder toolbarBuilder;
  final Widget Function(BuildContext context, Axis direction, [BarOrientation? orientation])? subBarBuilder;
  final Widget Function(BuildContext context, Axis direction, [BarOrientation? orientation])? secondarySubBarBuilder;
  final Widget Function(BuildContext context, [Axis? direction])? gridMenuBuilder;
  final bool isSubBarVisible;
  final bool isSecondarySubBarVisible;
  final bool isGridMenuOpen;
  final double leftSafeInset;
  final double rightSafeInset;
  final double? bottomSafeInset;
  final Size viewportSize;
  final bool isSidebarResizing;
  final double? subBarAnchorOffsetY;

  const MovableToolbarContainer({
    super.key,
    required this.dockController,
    required this.toolbarBuilder,
    this.subBarBuilder,
    this.secondarySubBarBuilder,
    this.gridMenuBuilder,
    this.isSubBarVisible = false,
    this.isSecondarySubBarVisible = false,
    this.isGridMenuOpen = false,
    this.leftSafeInset = 12.0,
    this.rightSafeInset = 12.0,
    this.bottomSafeInset,
    required this.viewportSize,
    this.isSidebarResizing = false,
    this.subBarAnchorOffsetY,
  });

  @override
  State<MovableToolbarContainer> createState() => _MovableToolbarContainerState();
}

class _MovableToolbarContainerState extends State<MovableToolbarContainer>
    with TickerProviderStateMixin {
  final GlobalKey _clusterKey = GlobalKey();
  final GlobalKey _mainPillKey = GlobalKey();
  late final AnimationController _splitController;
  late final AnimationController _secondarySplitController;
  Widget? _cachedSubBarWidget;
  Widget? _pendingSubBarWidget;
  Key? _cachedSubBarKey;
  bool _wasSubBarVisible = false;
  Widget? _cachedSecondarySubBarWidget;
  bool _wasSecondarySubBarVisible = false;
  Size _mainPillSize = const Size(380, 34);
  Size _clusterSize = const Size(380, 38);
  Axis _previousAxis = Axis.horizontal;
  bool _isDragging = false;
  Offset _currentPillPos = Offset.zero;
  bool _dragInitialFlip = false;
  ToolbarDockZone? _lastZone;
  Offset? _lastNormalizedPos;
  BarOrientation? _lastOrientation;
  double? _lastLeftSafeInset;
  double? _lastRightSafeInset;
  Listenable? _dockAndThemeListenable;

  Listenable get _effectiveDockAndThemeListenable =>
      _dockAndThemeListenable ??= Listenable.merge([
        widget.dockController.stateNotifier,
        MoscaroThemeController.instance,
      ]);

  @override
  void initState() {
    super.initState();
    _splitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 200),
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted) {
          if (_pendingSubBarWidget != null) {
            setState(() {
              _cachedSubBarWidget = _pendingSubBarWidget;
              _pendingSubBarWidget = null;
            });
            _splitController.forward();
          } else if (_cachedSubBarWidget != null) {
            setState(() {
              _cachedSubBarWidget = null;
            });
          }
        }
      });
    _secondarySplitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 220),
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted && _cachedSecondarySubBarWidget != null) {
          setState(() {
            _cachedSecondarySubBarWidget = null;
          });
        }
      });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureCluster());
  }

  @override
  void dispose() {
    _splitController.dispose();
    _secondarySplitController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MovableToolbarContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dockController != widget.dockController) {
      _dockAndThemeListenable = Listenable.merge([
        widget.dockController.stateNotifier,
        MoscaroThemeController.instance,
      ]);
    }
  }

  void _measureCluster() {
    if (!mounted || _isDragging) return;
    bool changed = false;
    final dockState = widget.dockController.state;
    final bool expectHorizontal = dockState.axis == Axis.horizontal;
    final mainBox = _mainPillKey.currentContext?.findRenderObject() as RenderBox?;
    if (mainBox != null && mainBox.hasSize) {
      final measured = mainBox.size;
      // Ignora medições transitórias com aspect ratio da orientação anterior logo após rotacionar
      final bool aspectMatches = dockState.isMinimized ||
          (expectHorizontal ? measured.width >= measured.height : measured.height >= measured.width);
      if (aspectMatches &&
          ((measured.width - _mainPillSize.width).abs() > 1.0 ||
              (measured.height - _mainPillSize.height).abs() > 1.0)) {
        _mainPillSize = measured;
        changed = true;
      }
      _lastMeasuredClusterRect = Offset.zero & measured;
    }

    final clusterBox = _clusterKey.currentContext?.findRenderObject() as RenderBox?;
    if (clusterBox != null && clusterBox.hasSize) {
      if ((clusterBox.size.width - _clusterSize.width).abs() > 1.0 ||
          (clusterBox.size.height - _clusterSize.height).abs() > 1.0) {
        _clusterSize = clusterBox.size;
        changed = true;
      }
    }

    if (changed && mounted) {
      setState(() {});
    }
  }

  void _notifySpatialCoordinator(Offset topLeft, Size size) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final effectiveBottom = widget.bottomSafeInset ??
          (math.max(16.0, MediaQuery.paddingOf(context).bottom + 8.0) +
              MediaQuery.viewInsetsOf(context).bottom);
      FloatingBarsSpatialCoordinator.instance.updateViewportAndPrimaryRect(
        viewportSize: widget.viewportSize,
        primaryClusterRect: Rect.fromLTWH(topLeft.dx, topLeft.dy, size.width, size.height),
        leftSafeInset: widget.leftSafeInset,
        rightSafeInset: widget.rightSafeInset,
        bottomSafeInset: effectiveBottom,
      );
    });
  }

  Rect? _lastMeasuredClusterRect;
  Size? _lastMeasuredViewportSize;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final Size effectiveViewport = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : widget.viewportSize.width,
          constraints.maxHeight.isFinite ? constraints.maxHeight : widget.viewportSize.height,
        );
        return ListenableBuilder(
      listenable: _effectiveDockAndThemeListenable,
      builder: (context, _) {
        final dockState = widget.dockController.state;
        final bool shouldMeasure = _lastMeasuredViewportSize != effectiveViewport ||
            _lastOrientation != dockState.orientation ||
            _lastZone != dockState.zone ||
            _lastMeasuredClusterRect == null;
        if (shouldMeasure) {
          _lastMeasuredViewportSize = effectiveViewport;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _measureCluster();
          });
        }

        final bool isRotating = dockState.axis != _previousAxis;
        if (isRotating) {
          _previousAxis = dockState.axis;
          _mainPillSize = Size(_mainPillSize.height, _mainPillSize.width);
          _clusterSize = Size(_clusterSize.height, _clusterSize.width);
        }

        final isHorizontal = dockState.axis == Axis.horizontal;
        final topSafeInset = FloatingBarsSpatialCoordinator.topSafeInset;
        final double bottomSafeInset = widget.bottomSafeInset ??
            (math.max(16.0, MediaQuery.paddingOf(context).bottom + 8.0) +
                MediaQuery.viewInsetsOf(context).bottom);

        final usableW = math.max(1.0, effectiveViewport.width - widget.leftSafeInset - widget.rightSafeInset - _mainPillSize.width);
        final usableH = math.max(1.0, effectiveViewport.height - topSafeInset - bottomSafeInset - _mainPillSize.height);

        double pillX;
        double pillY;

        final bool isEdgeTab = dockState.isMinimized && dockState.zone != ToolbarDockZone.floating;

        switch (dockState.zone) {
          case ToolbarDockZone.leftCenter:
            if (isEdgeTab) {
              pillX = 0.0;
            } else if (isHorizontal) {
              final vertThickness = _mainPillSize.height;
              final horizGripX = FloatingToolbarDockController.getGripOffsetForOrientation(dockState.orientation, _mainPillSize).dx;
              pillX = widget.leftSafeInset + (vertThickness / 2.0) - horizGripX;
            } else {
              pillX = widget.leftSafeInset;
            }
            pillY = (topSafeInset + (dockState.normalizedPosition.dy * usableH)).clamp(topSafeInset, topSafeInset + usableH);
            break;
          case ToolbarDockZone.rightCenter:
            if (isEdgeTab) {
              pillX = effectiveViewport.width - _mainPillSize.width;
            } else if (isHorizontal) {
              final vertThickness = _mainPillSize.height;
              final horizGripX = FloatingToolbarDockController.getGripOffsetForOrientation(dockState.orientation, _mainPillSize).dx;
              pillX = (effectiveViewport.width - widget.rightSafeInset - vertThickness / 2.0) - horizGripX;
            } else {
              pillX = effectiveViewport.width - widget.rightSafeInset - _mainPillSize.width;
            }
            pillY = (topSafeInset + (dockState.normalizedPosition.dy * usableH)).clamp(topSafeInset, topSafeInset + usableH);
            break;
          case ToolbarDockZone.bottomCenter:
            pillX = widget.leftSafeInset + (dockState.normalizedPosition.dx * usableW);
            pillY = isEdgeTab
                ? (effectiveViewport.height - _mainPillSize.height)
                : (effectiveViewport.height - bottomSafeInset - _mainPillSize.height);
            break;
          case ToolbarDockZone.floating:
            pillX = widget.leftSafeInset + (dockState.normalizedPosition.dx * usableW);
            pillY = topSafeInset + (dockState.normalizedPosition.dy * usableH);
            break;
        }

        final clampedPillPos = isEdgeTab
            ? Offset(pillX, pillY)
            : Offset(
                pillX.clamp(widget.leftSafeInset, widget.leftSafeInset + usableW),
                pillY.clamp(topSafeInset, topSafeInset + usableH),
              );
        _currentPillPos = clampedPillPos;

        // Troca de lado em tempo real durante o arraste (Live Mid-Screen Flip)
        final bool naturalFlip = isHorizontal
            ? (dockState.normalizedPosition.dy > 0.60 || dockState.zone == ToolbarDockZone.bottomCenter)
            : (dockState.normalizedPosition.dx > 0.50 || dockState.zone == ToolbarDockZone.rightCenter);
        final bool flipSubBar = _isDragging ? _dragInitialFlip : naturalFlip;

        _notifySpatialCoordinator(clampedPillPos, _mainPillSize);

        final bool isDockPositionChanged = _lastZone != dockState.zone ||
            _lastNormalizedPos != dockState.normalizedPosition ||
            _lastOrientation != dockState.orientation ||
            _lastLeftSafeInset != widget.leftSafeInset ||
            _lastRightSafeInset != widget.rightSafeInset ||
            isRotating;

        _lastZone = dockState.zone;
        _lastNormalizedPos = dockState.normalizedPosition;
        _lastOrientation = dockState.orientation;
        _lastLeftSafeInset = widget.leftSafeInset;
        _lastRightSafeInset = widget.rightSafeInset;

        final Widget toolbarWidget = Container(
          key: _mainPillKey,
          child: isEdgeTab
              ? _buildEdgeTabHandle(dockState.zone)
              : widget.toolbarBuilder(
                  context,
                  dockState.axis,
                  dockState.isMinimized,
                  (details) {
                    _dragInitialFlip = naturalFlip;
                    setState(() => _isDragging = true);
                    widget.dockController.startDrag(
                      _currentPillPos,
                      effectiveViewport,
                      _mainPillSize,
                      leftSafeInset: widget.leftSafeInset,
                      rightSafeInset: widget.rightSafeInset,
                    );
                  },
                  (details) {
                    widget.dockController.updateDrag(
                      details.delta,
                      effectiveViewport,
                      _mainPillSize,
                      leftSafeInset: widget.leftSafeInset,
                      rightSafeInset: widget.rightSafeInset,
                    );
                  },
                  (details) {
                    setState(() => _isDragging = false);
                    widget.dockController.endDrag();
                  },
                  ([gripCenter]) {
                    widget.dockController.toggleAxis(
                      gripCenterGlobal: gripCenter,
                      viewportSize: effectiveViewport,
                      currentBarSize: _mainPillSize,
                      leftSafeInset: widget.leftSafeInset,
                      rightSafeInset: widget.rightSafeInset,
                    );
                  },
                  widget.dockController.toggleMinimized,
                  widget.dockController.resetToDefault,
                  onRotate: (clockwise, [gripCenter]) {
                    widget.dockController.rotate(
                      clockwise: clockwise,
                      gripCenterGlobal: gripCenter,
                      viewportSize: effectiveViewport,
                      currentBarSize: _mainPillSize,
                      leftSafeInset: widget.leftSafeInset,
                      rightSafeInset: widget.rightSafeInset,
                    );
                  },
                  orientation: dockState.orientation,
                ),
        );

        Widget? subBarWidget;
        if (!isEdgeTab && widget.isSubBarVisible && widget.subBarBuilder != null) {
          subBarWidget = widget.subBarBuilder!(context, dockState.axis, dockState.orientation);
        }

        Widget? gridWidget;
        if (!isEdgeTab && widget.isGridMenuOpen && widget.gridMenuBuilder != null) {
          gridWidget = KeyedSubtree(
            key: const ValueKey('cluster_grid_menu'),
            child: widget.gridMenuBuilder!(context, dockState.axis),
          );
        }

        final Widget? subBarOrGrid = subBarWidget ?? gridWidget;
        final bool isGrid = gridWidget != null;

        final bool showSubBarOrGrid = subBarOrGrid != null && !isEdgeTab;
        final Key? incomingKey = subBarOrGrid?.key;
        final bool subBarKeyChanged =
            showSubBarOrGrid && _wasSubBarVisible && _cachedSubBarKey != null && _cachedSubBarKey != incomingKey;

        final bool isEconomy = MoscaroThemeController.instance.currentTheme.liquidGlassEconomy;
        _splitController.duration = Duration(milliseconds: isEconomy ? 140 : 300);
        _splitController.reverseDuration = Duration(milliseconds: isEconomy ? 110 : 200);

        if (subBarKeyChanged) {
          // Troca A -> B: coalescer A para dentro da barra e depois emergir B como nova gota
          _cachedSubBarKey = incomingKey;
          _pendingSubBarWidget = subBarOrGrid;
          if (_splitController.value > 0.0) {
            _splitController.reverse();
          } else {
            _cachedSubBarWidget = _pendingSubBarWidget;
            _pendingSubBarWidget = null;
            _splitController.forward();
          }
        } else if (_wasSubBarVisible != showSubBarOrGrid) {
          _wasSubBarVisible = showSubBarOrGrid;
          _cachedSubBarKey = incomingKey;
          _pendingSubBarWidget = null;
          if (showSubBarOrGrid) {
            _cachedSubBarWidget = subBarOrGrid;
            _splitController.forward();
          } else {
            _splitController.reverse();
          }
        } else if (showSubBarOrGrid && _pendingSubBarWidget == null) {
          // Atualiza props da mesma sub-barra sem reiniciar a animação de gota
          _cachedSubBarWidget = subBarOrGrid;
        }

        // Gota secundária independente (ex: CardsSubBar)
        Widget? secondaryWidget;
        if (!isEdgeTab && widget.isSecondarySubBarVisible && widget.secondarySubBarBuilder != null) {
          secondaryWidget = widget.secondarySubBarBuilder!(context, dockState.axis, dockState.orientation);
        }
        final bool showSecondary = secondaryWidget != null && !isEdgeTab;
        _secondarySplitController.duration = Duration(milliseconds: isEconomy ? 140 : 300);
        _secondarySplitController.reverseDuration = Duration(milliseconds: isEconomy ? 110 : 220);
        if (_wasSecondarySubBarVisible != showSecondary) {
          _wasSecondarySubBarVisible = showSecondary;
          if (showSecondary) {
            _cachedSecondarySubBarWidget = secondaryWidget;
            _secondarySplitController.forward();
          } else {
            _secondarySplitController.reverse();
          }
        } else if (showSecondary) {
          _cachedSecondarySubBarWidget = secondaryWidget;
        }

        final Widget? activeOrClosingSubBar = _cachedSubBarWidget ?? (showSubBarOrGrid ? subBarOrGrid : null);
        final Widget? activeOrClosingSecondary =
            _cachedSecondarySubBarWidget ?? (showSecondary ? secondaryWidget : null);
        final Offset morphOffset = isHorizontal
            ? Offset(0.0, flipSubBar ? 42.0 : -42.0)
            : Offset(flipSubBar ? 42.0 : -42.0, 0.0);
        final Alignment morphAlign = isHorizontal
            ? (flipSubBar ? Alignment.bottomCenter : Alignment.topCenter)
            : (flipSubBar ? Alignment.centerRight : Alignment.centerLeft);

        final Duration animDuration = (_isDragging || isRotating || widget.isSidebarResizing || !isDockPositionChanged)
            ? Duration.zero
            : const Duration(milliseconds: 220);
        const animCurve = Cubic(0.22, 1.0, 0.36, 1.0);

        return AnimatedBuilder(
          animation: Listenable.merge([_splitController, _secondarySplitController]),
          builder: (context, _) {
            final double t = _splitController.value;
            final double moveT = Curves.easeInOutCubic.transform(t);
            final double blendU = ((t - 0.62) / 0.24).clamp(0.0, 1.0);
            final double blendSmooth = blendU * blendU * (3.0 - 2.0 * blendU);
            final double primaryBlend = (activeOrClosingSubBar != null) ? 38.0 * (1.0 - blendSmooth) : 0.0;

            final double t2 = _secondarySplitController.value;
            final double moveT2 = Curves.easeInOutCubic.transform(t2);
            final double blendU2 = ((t2 - 0.62) / 0.24).clamp(0.0, 1.0);
            final double blendSmooth2 = blendU2 * blendU2 * (3.0 - 2.0 * blendU2);
            final double secondaryBlend = (activeOrClosingSecondary != null) ? 38.0 * (1.0 - blendSmooth2) : 0.0;

            final double liveBlend = math.max(primaryBlend, secondaryBlend);

            // Micro-puxão e recuo elástico da barra principal sincronizado com a cisão da gota
            final double neckTension = (t > 0.0 && t < 0.86)
                ? math.sin((t / 0.86) * math.pi)
                : 0.0;
            final double neckTension2 = (t2 > 0.0 && t2 < 0.86)
                ? math.sin((t2 / 0.86) * math.pi)
                : 0.0;
            final double combinedTension = math.max(neckTension, neckTension2);
            final Offset mainBarPull = isHorizontal
                ? Offset(0.0, (flipSubBar ? -2.8 : 2.8) * combinedTension)
                : Offset((flipSubBar ? -2.8 : 2.8) * combinedTension, 0.0);
            final double mainBarScale = 1.0 - 0.022 * combinedTension;

            // Deformação anisotrópica da gota primária
            final double stretch = neckTension * 0.14;
            final double squeeze = neckTension * 0.05;
            final double baseScale = 0.55 + 0.45 * moveT;
            final double subScaleX = isHorizontal
                ? (baseScale - squeeze).clamp(0.45, 1.15)
                : (baseScale + stretch).clamp(0.45, 1.18);
            final double subScaleY = isHorizontal
                ? (baseScale + stretch).clamp(0.45, 1.18)
                : (baseScale - squeeze).clamp(0.45, 1.15);
            final double subOpacity = (t / 0.10).clamp(0.0, 1.0);

            // Deformação anisotrópica da gota secundária independente
            final double stretch2 = neckTension2 * 0.14;
            final double squeeze2 = neckTension2 * 0.05;
            final double baseScale2 = 0.55 + 0.45 * moveT2;
            final double sub2ScaleX = isHorizontal
                ? (baseScale2 - squeeze2).clamp(0.45, 1.15)
                : (baseScale2 + stretch2).clamp(0.45, 1.18);
            final double sub2ScaleY = isHorizontal
                ? (baseScale2 + stretch2).clamp(0.45, 1.18)
                : (baseScale2 - squeeze2).clamp(0.45, 1.15);
            final double sub2Opacity = (t2 / 0.10).clamp(0.0, 1.0);
            final double secondaryStackOffset =
                (activeOrClosingSubBar != null ? 50.0 * moveT : 0.0);

            final Widget stackContent = Stack(
              children: [
                // 1. Ghost Snap Preview composto nas bordas magnéticas (Esquerda, Direita, Base)
                if (dockState.activeSnapPreviewZone != null)
                  _buildDualCapsuleGhostPreview(
                    zone: dockState.activeSnapPreviewZone!,
                    isSubBarOpen: widget.isSubBarVisible || widget.isSecondarySubBarVisible,
                    currentDragPos: clampedPillPos,
                  ),

                // 2. Toolbar Principal (sem RepaintBoundary interno para o LiquidGlassBlendGroup ler a geometria ao vivo)
                AnimatedPositioned(
                  duration: animDuration,
                  curve: animCurve,
                  left: clampedPillPos.dx + mainBarPull.dx,
                  top: clampedPillPos.dy + mainBarPull.dy,
                  child: IgnorePointer(
                    ignoring: dockState.isEvadingStroke,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 120),
                      opacity: dockState.isEvadingStroke ? 0.18 : 1.0,
                      child: AnimatedScale(
                        duration: const Duration(milliseconds: 140),
                        scale: _isDragging ? 1.025 : (dockState.isEvadingStroke ? 0.985 : 1.0),
                        curve: Curves.easeOutCubic,
                        child: Transform.scale(
                          scale: mainBarScale,
                          child: toolbarWidget,
                        ),
                      ),
                    ),
                  ),
                ),

                // 3. Gota Primária (Sub-Barra de Ferramenta / Grid Menu)
                if (activeOrClosingSubBar != null && !isEdgeTab)
                  Positioned(
                    left: (isHorizontal
                            ? (clampedPillPos.dx + (_mainPillSize.width / 2.0))
                            : (flipSubBar
                                ? (clampedPillPos.dx - 10.0)
                                : (clampedPillPos.dx + _mainPillSize.width + 10.0))) +
                        (morphOffset.dx * (1.0 - moveT)),
                    top: (isHorizontal
                            ? (flipSubBar
                                ? (clampedPillPos.dy - 10.0)
                                : (clampedPillPos.dy + _mainPillSize.height + 10.0))
                            : (clampedPillPos.dy + (isGrid ? 360.0 : (_mainPillSize.height / 2.0)))) +
                        (morphOffset.dy * (1.0 - moveT)),
                    child: FractionalTranslation(
                      translation: isHorizontal
                          ? Offset(-0.5, flipSubBar ? -1.0 : 0.0)
                          : Offset(flipSubBar ? -1.0 : 0.0, isGrid ? 0.0 : -0.5),
                      child: IgnorePointer(
                        ignoring: !showSubBarOrGrid || _pendingSubBarWidget != null || dockState.isEvadingStroke,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 120),
                          opacity: dockState.isEvadingStroke ? 0.18 : 1.0,
                          child: AnimatedScale(
                            duration: const Duration(milliseconds: 140),
                            scale: _isDragging ? 1.025 : (dockState.isEvadingStroke ? 0.985 : 1.0),
                            curve: Curves.easeOutCubic,
                            child: Transform.scale(
                              scaleX: subScaleX,
                              scaleY: subScaleY,
                              alignment: morphAlign,
                              child: Opacity(
                                opacity: subOpacity,
                                child: Container(
                                  key: _clusterKey,
                                  child: activeOrClosingSubBar,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // 4. Gota Secundária Independente (ex: CardsSubBar)
                if (activeOrClosingSecondary != null && !isEdgeTab)
                  Positioned(
                    left: (isHorizontal
                            ? (clampedPillPos.dx + (_mainPillSize.width / 2.0))
                            : (flipSubBar
                                ? (clampedPillPos.dx - 10.0 - secondaryStackOffset)
                                : (clampedPillPos.dx + _mainPillSize.width + 10.0 + secondaryStackOffset))) +
                        (morphOffset.dx * (1.0 - moveT2)),
                    top: (isHorizontal
                            ? (flipSubBar
                                ? (clampedPillPos.dy - 10.0 - secondaryStackOffset)
                                : (clampedPillPos.dy + _mainPillSize.height + 10.0 + secondaryStackOffset))
                            : (clampedPillPos.dy + (_mainPillSize.height / 2.0))) +
                        (morphOffset.dy * (1.0 - moveT2)),
                    child: FractionalTranslation(
                      translation: isHorizontal
                          ? Offset(-0.5, flipSubBar ? -1.0 : 0.0)
                          : Offset(flipSubBar ? -1.0 : 0.0, -0.5),
                      child: IgnorePointer(
                        ignoring: !showSecondary || dockState.isEvadingStroke,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 120),
                          opacity: dockState.isEvadingStroke ? 0.18 : 1.0,
                          child: AnimatedScale(
                            duration: const Duration(milliseconds: 140),
                            scale: _isDragging ? 1.025 : (dockState.isEvadingStroke ? 0.985 : 1.0),
                            curve: Curves.easeOutCubic,
                            child: Transform.scale(
                              scaleX: sub2ScaleX,
                              scaleY: sub2ScaleY,
                              alignment: morphAlign,
                              child: Opacity(
                                opacity: sub2Opacity,
                                child: activeOrClosingSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );

            if (MoscaroGlassQuality.current == GlassQuality.premium) {
              return RepaintBoundary(
                child: LiquidGlassLayer(
                  settings: MoscaroGlassPreset.surface(),
                  child: LiquidGlassBlendGroup(
                    blend: liveBlend,
                    child: stackContent,
                  ),
                ),
              );
            }
            return stackContent;
          },
        );
      },
    );
      },
    );
  }

  /// Desenha a silhueta composta das cápsulas no trilho magnético (Ghost Snap Preview)
  Widget _buildDualCapsuleGhostPreview({
    required ToolbarDockZone zone,
    required bool isSubBarOpen,
    required Offset currentDragPos,
  }) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final previewColor = theme.accentPrimary;

        final double topSafeInset = FloatingBarsSpatialCoordinator.topSafeInset;
        final double bottomSafeInset = widget.bottomSafeInset ??
            (math.max(16.0, MediaQuery.paddingOf(context).bottom + 8.0) +
                MediaQuery.viewInsetsOf(context).bottom);

        final double majorDim = math.max(_mainPillSize.width, _mainPillSize.height);
        final double minorDim = math.min(_mainPillSize.width, _mainPillSize.height);
        final double toolbarMainLen = majorDim > 50.0 ? majorDim : 540.0;
        final double toolbarThickness = minorDim > 20.0 ? minorDim : 46.0;
        final double subBarMainLen = (_clusterSize.width > 50.0 && (_clusterSize.width - _mainPillSize.width).abs() > 10.0)
            ? math.min(360.0, math.max(_clusterSize.width, _clusterSize.height))
            : 340.0;
        const double subBarThickness = 44.0;
        const double gap = 6.0;

        Widget ghostToolbar(bool isH) => Container(
              width: isH ? toolbarMainLen : toolbarThickness,
              height: isH ? toolbarThickness : toolbarMainLen,
              decoration: BoxDecoration(
                color: previewColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
                border: Border.all(color: previewColor.withValues(alpha: 0.55), width: 1.5),
                boxShadow: [
                  BoxShadow(color: previewColor.withValues(alpha: 0.20), blurRadius: 16),
                ],
              ),
            );

        Widget ghostSubBar(bool isH) => Container(
              width: isH ? subBarMainLen : subBarThickness,
              height: isH ? subBarThickness : subBarMainLen,
              decoration: BoxDecoration(
                color: previewColor.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
                border: Border.all(color: previewColor.withValues(alpha: 0.40), width: 1.2),
              ),
            );

        double? left;
        double? top;
        double? right;
        double? bottom;
        Widget previewContent;

        switch (zone) {
          case ToolbarDockZone.bottomCenter:
            bottom = bottomSafeInset;
            left = currentDragPos.dx.clamp(
              widget.leftSafeInset,
              math.max(widget.leftSafeInset, widget.viewportSize.width - widget.rightSafeInset - toolbarMainLen),
            );
            previewContent = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (isSubBarOpen) ...[
                  ghostSubBar(true),
                  const SizedBox(height: gap),
                ],
                ghostToolbar(true),
              ],
            );
            break;

          case ToolbarDockZone.leftCenter:
            left = widget.leftSafeInset;
            final maxGhostH = toolbarMainLen;
            final clampedY = currentDragPos.dy.clamp(
              topSafeInset,
              math.max(topSafeInset, widget.viewportSize.height - bottomSafeInset - maxGhostH),
            ).toDouble();
            top = clampedY;
            previewContent = Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ghostToolbar(false),
                if (isSubBarOpen) ...[
                  const SizedBox(width: gap),
                  ghostSubBar(false),
                ],
              ],
            );
            break;

          case ToolbarDockZone.rightCenter:
            right = widget.rightSafeInset;
            final maxGhostH = toolbarMainLen;
            final clampedY = currentDragPos.dy.clamp(
              topSafeInset,
              math.max(topSafeInset, widget.viewportSize.height - bottomSafeInset - maxGhostH),
            ).toDouble();
            top = clampedY;
            previewContent = Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (isSubBarOpen) ...[
                  ghostSubBar(false),
                  const SizedBox(width: gap),
                ],
                ghostToolbar(false),
              ],
            );
            break;

          case ToolbarDockZone.floating:
            return const SizedBox.shrink();
        }

        return Positioned(
          left: left,
          top: top,
          right: right,
          bottom: bottom,
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              builder: (context, progress, child) => Opacity(
                opacity: progress.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 0.95 + (0.05 * progress),
                  child: child,
                ),
              ),
              child: previewContent,
            ),
          ),
        );
      },
    );
  }

  Widget _buildEdgeTabHandle(ToolbarDockZone zone) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final isHorizontal = zone == ToolbarDockZone.bottomCenter;
    final width = isHorizontal ? 68.0 : 12.0;
    final height = isHorizontal ? 12.0 : 68.0;

    BorderRadius borderRadius;
    switch (zone) {
      case ToolbarDockZone.leftCenter:
        borderRadius = const BorderRadius.only(
          topRight: Radius.circular(8),
          bottomRight: Radius.circular(8),
        );
        break;
      case ToolbarDockZone.rightCenter:
        borderRadius = const BorderRadius.only(
          topLeft: Radius.circular(8),
          bottomLeft: Radius.circular(8),
        );
        break;
      case ToolbarDockZone.bottomCenter:
        borderRadius = const BorderRadius.only(
          topLeft: Radius.circular(8),
          topRight: Radius.circular(8),
        );
        break;
      case ToolbarDockZone.floating:
        borderRadius = BorderRadius.circular(MoscaroTokens.radiusPill);
        break;
    }

    return Tooltip(
      message: 'Expandir Barra de Ferramentas',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.dockController.toggleMinimized,
          child: Padding(
            padding: EdgeInsets.only(
              right: zone == ToolbarDockZone.leftCenter ? 24.0 : 0.0,
              left: zone == ToolbarDockZone.rightCenter ? 24.0 : 0.0,
              top: zone == ToolbarDockZone.bottomCenter ? 24.0 : 0.0,
            ),
            child: Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                color: theme.glassColor,
                borderRadius: borderRadius,
                border: Border.all(
                  color: theme.accentPrimary.withValues(alpha: 0.7),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: theme.accentPrimary.withValues(alpha: 0.3),
                    blurRadius: 10,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Center(
                child: SvgIcon(
                  name: 'drag_grip',
                  size: isHorizontal ? 10 : 8,
                  color: theme.accentPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
