import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../controllers/floating_toolbar_dock_controller.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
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
  VoidCallback onToggleAxis,
  VoidCallback onToggleMinimize,
  VoidCallback onDoubleTapGrip,
);

/// Container espacial que posiciona, anima e resolve a logística em tempo real da Toolbar Principal,
/// Sub-Barras ativas, e o Ghost Snap Preview composto (144Hz Zero-Rebuild).
class MovableToolbarContainer extends StatefulWidget {
  final FloatingToolbarDockController dockController;
  final MovableToolbarBuilder toolbarBuilder;
  final Widget Function(BuildContext context, Axis direction)? subBarBuilder;
  final Widget Function(BuildContext context)? gridMenuBuilder;
  final bool isSubBarVisible;
  final bool isGridMenuOpen;
  final double leftSafeInset;
  final double rightSafeInset;
  final Size viewportSize;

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
  });

  @override
  State<MovableToolbarContainer> createState() => _MovableToolbarContainerState();
}

class _MovableToolbarContainerState extends State<MovableToolbarContainer> {
  final GlobalKey _clusterKey = GlobalKey();
  Size _lastMeasuredSize = const Size(540, 52);
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureCluster());
  }

  void _measureCluster() {
    final renderBox = _clusterKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize && renderBox.size != _lastMeasuredSize) {
      _lastMeasuredSize = renderBox.size;
    }
  }

  void _notifySpatialCoordinator(Offset topLeft, Size size) {
    FloatingBarsSpatialCoordinator.instance.updateViewportAndPrimaryRect(
      viewportSize: widget.viewportSize,
      primaryClusterRect: Rect.fromLTWH(topLeft.dx, topLeft.dy, size.width, size.height),
      leftSafeInset: widget.leftSafeInset,
      rightSafeInset: widget.rightSafeInset,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<FloatingBarDockState>(
      valueListenable: widget.dockController.stateNotifier,
      builder: (context, dockState, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _measureCluster();
        });

        final isHorizontal = dockState.axis == Axis.horizontal;
        const topSafeInset = FloatingBarsSpatialCoordinator.topSafeInset;
        const bottomSafeInset = FloatingBarsSpatialCoordinator.bottomSafeInset;

        final usableW = math.max(1.0, widget.viewportSize.width - widget.leftSafeInset - widget.rightSafeInset - _lastMeasuredSize.width);
        final usableH = math.max(1.0, widget.viewportSize.height - topSafeInset - bottomSafeInset - _lastMeasuredSize.height);

        double targetX;
        double targetY;

        switch (dockState.zone) {
          case ToolbarDockZone.leftCenter:
            targetX = widget.leftSafeInset;
            targetY = topSafeInset + (usableH / 2.0);
            break;
          case ToolbarDockZone.rightCenter:
            targetX = widget.viewportSize.width - widget.rightSafeInset - _lastMeasuredSize.width;
            targetY = topSafeInset + (usableH / 2.0);
            break;
          case ToolbarDockZone.bottomCenter:
            targetX = widget.leftSafeInset + (usableW / 2.0);
            targetY = widget.viewportSize.height - bottomSafeInset - _lastMeasuredSize.height;
            break;
          case ToolbarDockZone.floating:
            targetX = widget.leftSafeInset + (dockState.normalizedPosition.dx * usableW);
            targetY = topSafeInset + (dockState.normalizedPosition.dy * usableH);
            break;
        }

        final currentPos = Offset(
          targetX.clamp(widget.leftSafeInset, widget.leftSafeInset + usableW),
          targetY.clamp(topSafeInset, topSafeInset + usableH),
        );

        _notifySpatialCoordinator(currentPos, _lastMeasuredSize);

        // Troca de lado em tempo real durante o arraste (Live Mid-Screen Flip)
        final bool flipSubBar = isHorizontal
            ? (dockState.normalizedPosition.dy > 0.60 || dockState.zone == ToolbarDockZone.bottomCenter)
            : (dockState.normalizedPosition.dx > 0.50 || dockState.zone == ToolbarDockZone.rightCenter);

        return Stack(
          children: [
            // 1. Ghost Snap Preview composto nas bordas magnéticas (Esquerda, Direita, Base)
            if (dockState.activeSnapPreviewZone != null)
              _buildDualCapsuleGhostPreview(
                zone: dockState.activeSnapPreviewZone!,
                isSubBarOpen: widget.isSubBarVisible,
              ),

            // 2. Conjunto Físico Acoplado (ToolbarPill + Sub-Barra Ativa + GridMenuCard)
            AnimatedPositioned(
              duration: _isDragging ? Duration.zero : const Duration(milliseconds: 220),
              curve: const Cubic(0.22, 1.0, 0.36, 1.0),
              left: currentPos.dx,
              top: currentPos.dy,
              child: IgnorePointer(
                ignoring: dockState.isEvadingStroke,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 120),
                  opacity: dockState.isEvadingStroke ? 0.18 : 1.0,
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 140),
                    scale: _isDragging ? 1.025 : (dockState.isEvadingStroke ? 0.985 : 1.0),
                    curve: Curves.easeOutCubic,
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
  }) {
    final toolbarWidget = widget.toolbarBuilder(
      context,
      dockState.axis,
      dockState.isMinimized,
      (details) {
        setState(() => _isDragging = true);
      },
      (details) {
        widget.dockController.updateDrag(
          details.delta,
          widget.viewportSize,
          _lastMeasuredSize,
          leftSafeInset: widget.leftSafeInset,
          rightSafeInset: widget.rightSafeInset,
        );
      },
      (details) {
        setState(() => _isDragging = false);
        widget.dockController.endDrag();
      },
      widget.dockController.toggleAxis,
      widget.dockController.toggleMinimized,
      widget.dockController.resetToDefault,
    );

    Widget? subBarWidget;
    if (widget.isSubBarVisible && widget.subBarBuilder != null) {
      subBarWidget = widget.subBarBuilder!(context, dockState.axis);
    }

    Widget? gridWidget;
    if (widget.isGridMenuOpen && widget.gridMenuBuilder != null) {
      gridWidget = widget.gridMenuBuilder!(context);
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
      if (flipSubBar) {
        if (gridWidget != null) children.add(gridWidget);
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
        if (gridWidget != null) children.add(gridWidget);
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: children,
      );
    }
  }

  /// Desenha a silhueta composta das cápsulas no trilho magnético (Dual Capsule Preview)
  Widget _buildDualCapsuleGhostPreview({
    required ToolbarDockZone zone,
    required bool isSubBarOpen,
  }) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final previewColor = theme.accentPrimary;

        const double topSafeInset = FloatingBarsSpatialCoordinator.topSafeInset;
        const double bottomSafeInset = FloatingBarsSpatialCoordinator.bottomSafeInset;

        double? left;
        double? top;
        double? right;
        double? bottom;
        Axis ghostAxis = Axis.horizontal;

        switch (zone) {
          case ToolbarDockZone.leftCenter:
            left = widget.leftSafeInset;
            top = topSafeInset + 40;
            ghostAxis = Axis.vertical;
            break;
          case ToolbarDockZone.rightCenter:
            right = widget.rightSafeInset;
            top = topSafeInset + 40;
            ghostAxis = Axis.vertical;
            break;
          case ToolbarDockZone.bottomCenter:
            bottom = bottomSafeInset;
            left = (widget.viewportSize.width - 480) / 2;
            ghostAxis = Axis.horizontal;
            break;
          case ToolbarDockZone.floating:
            return const SizedBox.shrink();
        }

        final isH = ghostAxis == Axis.horizontal;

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
                  scale: 0.94 + (0.06 * progress),
                  child: child,
                ),
              ),
              child: Flex(
                direction: ghostAxis,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: isH ? 460 : 44,
                    height: isH ? 44 : 460,
                    decoration: BoxDecoration(
                      color: previewColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
                      border: Border.all(color: previewColor.withValues(alpha: 0.55), width: 1.5),
                      boxShadow: [
                        BoxShadow(color: previewColor.withValues(alpha: 0.20), blurRadius: 16),
                      ],
                    ),
                  ),
                  if (isSubBarOpen) ...[
                    SizedBox(width: isH ? 0 : 8, height: isH ? 8 : 0),
                    Container(
                      width: isH ? 320 : 44,
                      height: isH ? 44 : 320,
                      decoration: BoxDecoration(
                        color: previewColor.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
                        border: Border.all(color: previewColor.withValues(alpha: 0.40), width: 1.2),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
