import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../controllers/floating_toolbar_dock_controller.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../models/bar_orientation.dart';
import '../models/floating_bar_dock_state.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';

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
  Size _mainPillSize = const Size(540, 48);
  Size _clusterSize = const Size(540, 52);
  Axis _previousAxis = Axis.horizontal;
  bool _isDragging = false;
  Offset _currentPillPos = Offset.zero;
  bool _dragInitialFlip = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureCluster());
  }

  void _measureCluster() {
    if (!mounted || _isDragging) return;
    bool changed = false;
    final mainBox = _mainPillKey.currentContext?.findRenderObject() as RenderBox?;
    if (mainBox != null && mainBox.hasSize) {
      if ((mainBox.size.width - _mainPillSize.width).abs() > 1.0 ||
          (mainBox.size.height - _mainPillSize.height).abs() > 1.0) {
        _mainPillSize = mainBox.size;
        changed = true;
      }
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
      FloatingBarsSpatialCoordinator.instance.updateViewportAndPrimaryRect(
        viewportSize: widget.viewportSize,
        primaryClusterRect: Rect.fromLTWH(topLeft.dx, topLeft.dy, size.width, size.height),
        leftSafeInset: widget.leftSafeInset,
        rightSafeInset: widget.rightSafeInset,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<FloatingBarDockState>(
      valueListenable: widget.dockController.stateNotifier,
      builder: (context, dockState, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _measureCluster();
        });

        final bool isRotating = dockState.axis != _previousAxis;
        if (isRotating) {
          _previousAxis = dockState.axis;
          _mainPillSize = Size(_mainPillSize.height, _mainPillSize.width);
          _clusterSize = Size(_clusterSize.height, _clusterSize.width);
        }

        final isHorizontal = dockState.axis == Axis.horizontal;
        const topSafeInset = FloatingBarsSpatialCoordinator.topSafeInset;
        const bottomSafeInset = FloatingBarsSpatialCoordinator.bottomSafeInset;

        final usableW = math.max(1.0, widget.viewportSize.width - widget.leftSafeInset - widget.rightSafeInset - _mainPillSize.width);
        final usableH = math.max(1.0, widget.viewportSize.height - topSafeInset - bottomSafeInset - _mainPillSize.height);

        double pillX;
        double pillY;

        switch (dockState.zone) {
          case ToolbarDockZone.leftCenter:
            if (isHorizontal) {
              final vertThickness = _mainPillSize.height;
              final horizGripX = FloatingToolbarDockController.getGripOffsetForOrientation(dockState.orientation, _mainPillSize).dx;
              pillX = widget.leftSafeInset + (vertThickness / 2.0) - horizGripX;
            } else {
              pillX = widget.leftSafeInset;
            }
            pillY = (topSafeInset + (dockState.normalizedPosition.dy * usableH)).clamp(topSafeInset, topSafeInset + usableH);
            break;
          case ToolbarDockZone.rightCenter:
            if (isHorizontal) {
              final vertThickness = _mainPillSize.height;
              final horizGripX = FloatingToolbarDockController.getGripOffsetForOrientation(dockState.orientation, _mainPillSize).dx;
              pillX = (widget.viewportSize.width - widget.rightSafeInset - vertThickness / 2.0) - horizGripX;
            } else {
              pillX = widget.viewportSize.width - widget.rightSafeInset - _mainPillSize.width;
            }
            pillY = (topSafeInset + (dockState.normalizedPosition.dy * usableH)).clamp(topSafeInset, topSafeInset + usableH);
            break;
          case ToolbarDockZone.bottomCenter:
            pillX = widget.leftSafeInset + (dockState.normalizedPosition.dx * usableW);
            pillY = widget.viewportSize.height - bottomSafeInset - _mainPillSize.height;
            break;
          case ToolbarDockZone.floating:
            pillX = widget.leftSafeInset + (dockState.normalizedPosition.dx * usableW);
            pillY = topSafeInset + (dockState.normalizedPosition.dy * usableH);
            break;
        }

        final clampedPillPos = Offset(
          pillX.clamp(widget.leftSafeInset, widget.leftSafeInset + usableW),
          pillY.clamp(topSafeInset, topSafeInset + usableH),
        );
        _currentPillPos = clampedPillPos;

        // Troca de lado em tempo real durante o arraste (Live Mid-Screen Flip)
        final bool naturalFlip = isHorizontal
            ? (dockState.normalizedPosition.dy > 0.60 || dockState.zone == ToolbarDockZone.bottomCenter)
            : (dockState.normalizedPosition.dx > 0.50 || dockState.zone == ToolbarDockZone.rightCenter);
        final bool flipSubBar = _isDragging ? _dragInitialFlip : naturalFlip;

        // Projeção do Cluster: a ToolbarPill permanece travada em clampedPillPos;
        // a sub-barra se projeta para fora (para cima/baixo ou para os lados) sem deslocar a pílula principal
        double clusterLeft = clampedPillPos.dx;
        double clusterTop = clampedPillPos.dy;

        if (isHorizontal) {
          if (flipSubBar) {
            clusterTop = clampedPillPos.dy - math.max(0.0, _clusterSize.height - _mainPillSize.height);
          } else {
            clusterTop = clampedPillPos.dy;
          }
          clusterLeft = clampedPillPos.dx - math.max(0.0, (_clusterSize.width - _mainPillSize.width) / 2.0);
        } else {
          if (flipSubBar) {
            clusterLeft = clampedPillPos.dx - math.max(0.0, _clusterSize.width - _mainPillSize.width);
          } else {
            clusterLeft = clampedPillPos.dx;
          }
          clusterTop = clampedPillPos.dy - math.max(0.0, (_clusterSize.height - _mainPillSize.height) / 2.0);
        }

        final boundedClusterPos = Offset(
          clusterLeft.clamp(widget.leftSafeInset, math.max(widget.leftSafeInset, widget.viewportSize.width - widget.rightSafeInset - _clusterSize.width)),
          clusterTop.clamp(topSafeInset, math.max(topSafeInset, widget.viewportSize.height - bottomSafeInset - _clusterSize.height)),
        );

        _notifySpatialCoordinator(boundedClusterPos, _clusterSize);

        return Stack(
          children: [
            // 1. Ghost Snap Preview composto nas bordas magnéticas (Esquerda, Direita, Base)
            if (dockState.activeSnapPreviewZone != null)
              _buildDualCapsuleGhostPreview(
                zone: dockState.activeSnapPreviewZone!,
                isSubBarOpen: widget.isSubBarVisible,
                currentDragPos: clampedPillPos,
              ),

            // 2. Conjunto Físico Acoplado (ToolbarPill + Sub-Barra Ativa + GridMenuCard)
            AnimatedPositioned(
              duration: (_isDragging || widget.isSidebarResizing || isRotating) ? Duration.zero : const Duration(milliseconds: 220),
              curve: const Cubic(0.22, 1.0, 0.36, 1.0),
              left: boundedClusterPos.dx,
              top: boundedClusterPos.dy,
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
                      child: RepaintBoundary(
                        child: Container(
                          key: _clusterKey,
                          constraints: BoxConstraints(
                            maxWidth: isHorizontal
                                ? (widget.viewportSize.width - widget.leftSafeInset - widget.rightSafeInset - 16.0)
                                : 420.0,
                            maxHeight: isHorizontal
                                ? 360.0
                                : (widget.viewportSize.height - topSafeInset - bottomSafeInset - 16.0),
                          ),
                          child: _buildClusterLayout(
                            dockState: dockState,
                            isHorizontal: isHorizontal,
                            flipSubBar: flipSubBar,
                            naturalFlip: naturalFlip,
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
      },
    );
  }

  Widget _buildClusterLayout({
    required FloatingBarDockState dockState,
    required bool isHorizontal,
    required bool flipSubBar,
    required bool naturalFlip,
  }) {
    final toolbarWidget = Container(
      key: _mainPillKey,
      child: widget.toolbarBuilder(
        context,
        dockState.axis,
        dockState.isMinimized,
        (details) {
          _dragInitialFlip = naturalFlip;
          setState(() => _isDragging = true);
          widget.dockController.startDrag(
            _currentPillPos,
            widget.viewportSize,
            _mainPillSize,
            leftSafeInset: widget.leftSafeInset,
            rightSafeInset: widget.rightSafeInset,
          );
        },
        (details) {
          widget.dockController.updateDrag(
            details.delta,
            widget.viewportSize,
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
            viewportSize: widget.viewportSize,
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
            viewportSize: widget.viewportSize,
            currentBarSize: _mainPillSize,
            leftSafeInset: widget.leftSafeInset,
            rightSafeInset: widget.rightSafeInset,
          );
        },
        orientation: dockState.orientation,
      ),
    );

    Widget? subBarWidget;
    if (widget.isSubBarVisible && widget.subBarBuilder != null) {
      subBarWidget = KeyedSubtree(
        key: const ValueKey('cluster_sub_bar'),
        child: widget.subBarBuilder!(context, dockState.axis, dockState.orientation),
      );
    }

    Widget? gridWidget;
    if (widget.isGridMenuOpen && widget.gridMenuBuilder != null) {
      gridWidget = KeyedSubtree(
        key: const ValueKey('cluster_grid_menu'),
        child: widget.gridMenuBuilder!(context, dockState.axis),
      );
    }

    final children = <Widget>[];

    if (isHorizontal) {
      if (flipSubBar) {
        if (gridWidget != null) children.add(gridWidget);
        if (subBarWidget != null) {
          children.add(subBarWidget);
          children.add(const SizedBox(height: 6));
        }
        children.add(toolbarWidget);
      } else {
        children.add(toolbarWidget);
        if (subBarWidget != null) {
          children.add(const SizedBox(height: 6));
          children.add(subBarWidget);
        }
        if (gridWidget != null) children.add(gridWidget);
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: children,
      );
    } else {
      // In vertical mode:
      // If gridWidget is open (canvas background style sub-bar), align it to the grid button height (~360px).
      final effectiveGridWidget = gridWidget != null
          ? Padding(
              padding: const EdgeInsets.only(top: 360.0),
              child: gridWidget,
            )
          : null;

      if (flipSubBar) {
        if (effectiveGridWidget != null) children.add(effectiveGridWidget);
        if (subBarWidget != null) {
          children.add(subBarWidget);
          children.add(const SizedBox(width: 6));
        }
        children.add(toolbarWidget);
      } else {
        children.add(toolbarWidget);
        if (subBarWidget != null) {
          children.add(const SizedBox(width: 6));
          children.add(subBarWidget);
        }
        if (effectiveGridWidget != null) children.add(effectiveGridWidget);
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: effectiveGridWidget != null ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: children,
      );
    }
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

        const double topSafeInset = FloatingBarsSpatialCoordinator.topSafeInset;
        const double bottomSafeInset = FloatingBarsSpatialCoordinator.bottomSafeInset;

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
}
