import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_v2_extension.dart';
import '../controllers/floating_toolbar_dock_controller.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../models/bar_orientation.dart';
import '../models/floating_bar_dock_state.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'infinite_hit_test_stack.dart';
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
  final Widget Function(BuildContext context, [Axis? direction])? gridMenuBuilder;
  final bool isSubBarVisible;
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
    this.gridMenuBuilder,
    this.isSubBarVisible = false,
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

class _MovableToolbarContainerState extends State<MovableToolbarContainer> {
  final GlobalKey _clusterKey = GlobalKey();
  final GlobalKey _mainPillKey = GlobalKey();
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureCluster());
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
        final Offset morphOffset = isHorizontal
            ? Offset(0.0, flipSubBar ? 58.0 : -58.0)
            : Offset(flipSubBar ? 58.0 : -58.0, 0.0);
        final Alignment morphAlign = isHorizontal
            ? (flipSubBar ? Alignment.bottomCenter : Alignment.topCenter)
            : (flipSubBar ? Alignment.centerRight : Alignment.centerLeft);

        final Duration animDuration = (_isDragging || isRotating || widget.isSidebarResizing || !isDockPositionChanged)
            ? Duration.zero
            : const Duration(milliseconds: 220);
        const animCurve = Cubic(0.22, 1.0, 0.36, 1.0);

        final Widget stackContent = Stack(
          children: [
            // 1. Ghost Snap Preview composto nas bordas magnéticas (Esquerda, Direita, Base)
            if (dockState.activeSnapPreviewZone != null)
              _buildDualCapsuleGhostPreview(
                zone: dockState.activeSnapPreviewZone!,
                isSubBarOpen: widget.isSubBarVisible,
                currentDragPos: clampedPillPos,
              ),

            // 2. Toolbar Principal
            AnimatedPositioned(
              duration: animDuration,
              curve: animCurve,
              left: clampedPillPos.dx,
              top: clampedPillPos.dy,
              child: RepaintBoundary(
                child: IgnorePointer(
                  ignoring: dockState.isEvadingStroke,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 120),
                    opacity: dockState.isEvadingStroke ? 0.18 : 1.0,
                    child: AnimatedScale(
                      duration: const Duration(milliseconds: 140),
                      scale: _isDragging ? 1.025 : (dockState.isEvadingStroke ? 0.985 : 1.0),
                      curve: Curves.easeOutCubic,
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey('recoil_${showSubBarOrGrid}_${subBarOrGrid?.key}'),
                        tween: Tween<double>(begin: 0.0, end: 1.0),
                        duration: Duration(
                          milliseconds: MoscaroThemeController.instance.currentTheme.liquidGlassEconomy
                              ? 120
                              : 280,
                        ),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, child) {
                          final double recoil = 1.0 - 0.03 * (t * (1.0 - t) * 4.0);
                          return Transform.scale(scale: recoil, child: child);
                        },
                        child: toolbarWidget,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // 3. Sub-Barra Ativa / Grid Menu Acoplado com Morph Líquido e Hit-Test Independente
            // Usa exclusivamente `left` + `top` + `FractionalTranslation` (nunca alterna `right`/`bottom`
            // entre null e valor no AnimatedPositioned, evitando sobreposição ao alternar eixo).
            AnimatedPositioned(
              duration: animDuration,
              curve: animCurve,
              left: isHorizontal
                  ? (clampedPillPos.dx + (_mainPillSize.width / 2.0))
                  : (flipSubBar
                      ? (clampedPillPos.dx - 6.0)
                      : (clampedPillPos.dx + _mainPillSize.width + 6.0)),
              top: isHorizontal
                  ? (flipSubBar
                      ? (clampedPillPos.dy - 6.0)
                      : (clampedPillPos.dy + _mainPillSize.height + 6.0))
                  : (clampedPillPos.dy + (isGrid ? 360.0 : (_mainPillSize.height / 2.0))),
              child: FractionalTranslation(
                translation: isHorizontal
                    ? Offset(-0.5, flipSubBar ? -1.0 : 0.0)
                    : Offset(flipSubBar ? -1.0 : 0.0, isGrid ? 0.0 : -0.5),
                child: RepaintBoundary(
                  child: IgnorePointer(
                    ignoring: !showSubBarOrGrid || dockState.isEvadingStroke,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 120),
                      opacity: dockState.isEvadingStroke ? 0.18 : 1.0,
                      child: AnimatedScale(
                        duration: const Duration(milliseconds: 140),
                        scale: _isDragging ? 1.025 : (dockState.isEvadingStroke ? 0.985 : 1.0),
                        curve: Curves.easeOutCubic,
                        child: Container(
                          key: _clusterKey,
                          child: AnimatedSwitcher(
                            duration: Duration(
                              milliseconds: MoscaroThemeController.instance.currentTheme.liquidGlassEconomy
                                  ? 140
                                  : 420,
                            ),
                            switchInCurve: Curves.easeOutBack,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) {
                              return AnimatedBuilder(
                                animation: animation,
                                builder: (context, innerChild) {
                                  final double v = animation.value;
                                  // Mantém a sub-barra invisível enquanto ainda sobrepõe a barra principal
                                  // (v <= 0.32) e aplica fade-in/out quadrático suave ao emergir/recolher.
                                  final double fadeT = ((v - 0.32) / 0.68).clamp(0.0, 1.0);
                                  final double easedOpacity = fadeT * fadeT;
                                  return Transform.translate(
                                    offset: morphOffset * (1.0 - v),
                                    child: Transform.scale(
                                      scale: 0.35 + 0.65 * v,
                                      alignment: morphAlign,
                                      child: Opacity(
                                        opacity: easedOpacity,
                                        child: innerChild,
                                      ),
                                    ),
                                  );
                                },
                                child: child,
                              );
                            },
                            child: showSubBarOrGrid
                                ? subBarOrGrid
                                : const SizedBox.shrink(key: ValueKey('sub_bar_empty')),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );

        final activeTheme = MoscaroThemeController.instance.currentTheme;
        if (MoscaroGlassQuality.current == GlassQuality.premium) {
          return LiquidGlassLayer(
            settings: LiquidGlassSettings(
              blur: (activeTheme.liquidGlassBlur * 0.3).clamp(2.0, 5.5),
              thickness: activeTheme.liquidGlassLens.clamp(18.0, 32.0),
              glassColor: MoscaroTokens.glassTint.withValues(
                alpha: (MoscaroTokens.glassTint.a * (activeTheme.liquidGlassOpacity / 0.24))
                    .clamp(0.02, 0.85),
              ),
              lightIntensity: activeTheme.liquidGlassLightStrength.clamp(0.55, 1.0),
              ambientStrength: 0.35,
              ambientRim: 0.35,
              chromaticAberration: 0.025,
              refractiveIndex: 1.35,
              saturation: activeTheme.liquidGlassVibrancy ? 1.25 : 1.0,
              bodyMode: GlassBodyMode.clear,
            ),
            child: LiquidGlassBlendGroup(
              blend: 22.0,
              child: stackContent,
            ),
          );
        }
        return stackContent;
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
