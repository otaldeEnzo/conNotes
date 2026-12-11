import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../models/bar_orientation.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/toolbar_responsive_metrics.dart';
import 'svg_icon.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'card_format_floating_pill.dart';
import 'infinite_hit_test_stack.dart';

bool globalIsDraggingFloatingBar = false;

/// Escopo herdado para informar aos popovers internos em qual direção abrir (Smart Popover Flip)
/// e qual a orientação espacial ativa (0°, 90°, 180°, 270°).
class ContextualBarLayoutScope extends InheritedWidget {
  final bool openPopoversUpward;
  final bool openPopoversLeftward;
  final Axis direction;
  final BarOrientation orientation;

  const ContextualBarLayoutScope({
    super.key,
    required this.openPopoversUpward,
    required this.openPopoversLeftward,
    required this.direction,
    this.orientation = BarOrientation.deg0,
    required super.child,
  });

  static ContextualBarLayoutScope? of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ContextualBarLayoutScope>();
  }

  @override
  bool updateShouldNotify(ContextualBarLayoutScope oldWidget) {
    return openPopoversUpward != oldWidget.openPopoversUpward ||
        openPopoversLeftward != oldWidget.openPopoversLeftward ||
        direction != oldWidget.direction ||
        orientation != oldWidget.orientation;
  }
}

/// Shell universal para as 4 barras contextuais do canvas.
/// Provê Drag Grip com elevação tátil, alternância Horizontal/Vertical, Reancoragem (Pin),
/// Evasão de traço (Phantom Glass) e Scroll interno anti-overflow.
class CanvasContextualBarShell extends StatefulWidget {
  final Widget child;
  final Widget? secondaryChild;
  final String? categoryKey;
  final Axis direction;
  final BarOrientation? orientation;
  final bool isDetached;
  final bool isEvadingStroke;
  final bool openPopoversUpward;
  final bool openPopoversLeftward;
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;
  final void Function([Offset? gripCenter])? onToggleAxis;
  final void Function(bool clockwise, [Offset? gripCenter])? onRotate;
  final VoidCallback? onReattach;
  final VoidCallback? onDetach;
  final VoidCallback? onReset;
  final double maxCrossLength;
  final Offset? screenOffset;
  final double? secondaryAnchorOffsetY;
  final Size? secondaryEstimatedSize;
  final bool isHostInteracting;

  const CanvasContextualBarShell({
    super.key,
    required this.child,
    this.secondaryChild,
    this.categoryKey,
    this.direction = Axis.horizontal,
    this.orientation,
    this.isDetached = false,
    this.isEvadingStroke = false,
    this.openPopoversUpward = false,
    this.openPopoversLeftward = false,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onToggleAxis,
    this.onRotate,
    this.onReattach,
    this.onDetach,
    this.onReset,
    this.maxCrossLength = 720.0,
    this.screenOffset,
    this.secondaryAnchorOffsetY,
    this.secondaryEstimatedSize,
    this.isHostInteracting = false,
  });

  @override
  State<CanvasContextualBarShell> createState() => _CanvasContextualBarShellState();
}

class _CanvasContextualBarShellState extends State<CanvasContextualBarShell>
    with SingleTickerProviderStateMixin {
  final GlobalKey _mainPillKey = GlobalKey();
  final GlobalKey _dragHandleKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _secondaryAnimController;
  Widget? _displayedSecondaryChild;
  double? _displayedAnchorOffsetY;
  bool _isDragging = false;
  bool _isHoveringBar = false;
  int _tapCount = 0;
  Timer? _tapTimer;

  @override
  void initState() {
    super.initState();
    final isEconomy = MoscaroThemeController.instance.currentTheme.liquidGlassEconomy;
    _secondaryAnimController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: isEconomy ? 140 : 300),
      reverseDuration: Duration(milliseconds: isEconomy ? 110 : 200),
    );
    _secondaryAnimController.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) {
        setState(() {
          _displayedSecondaryChild = null;
          _displayedAnchorOffsetY = null;
        });
      }
    });
    if (widget.secondaryChild != null) {
      _displayedSecondaryChild = widget.secondaryChild;
      _displayedAnchorOffsetY = widget.secondaryAnchorOffsetY;
      _secondaryAnimController.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(CanvasContextualBarShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.secondaryChild != null) {
      _displayedSecondaryChild = widget.secondaryChild;
      if (widget.secondaryAnchorOffsetY != null) {
        _displayedAnchorOffsetY = widget.secondaryAnchorOffsetY;
      }
      if (_secondaryAnimController.status != AnimationStatus.forward &&
          _secondaryAnimController.status != AnimationStatus.completed) {
        _secondaryAnimController.forward();
      }
    } else if (widget.secondaryChild == null && _displayedSecondaryChild != null) {
      if (_secondaryAnimController.status != AnimationStatus.reverse &&
          _secondaryAnimController.status != AnimationStatus.dismissed) {
        _secondaryAnimController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _secondaryAnimController.dispose();
    _tapTimer?.cancel();
    _scrollController.dispose();
    globalIsHoveringFloatingPill = false;
    super.dispose();
  }

  void _handleRotate(bool clockwise) {
    Offset? gripCenter;
    final box = _dragHandleKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      gripCenter = box.localToGlobal(Offset(box.size.width / 2.0, box.size.height / 2.0));
    }
    if (widget.onRotate != null) {
      widget.onRotate!(clockwise, gripCenter);
    } else if (widget.categoryKey != null) {
      FloatingBarsSpatialCoordinator.instance.rotateCategory(
        categoryKey: widget.categoryKey!,
        clockwise: clockwise,
        gripCenter: gripCenter,
      );
    } else if (widget.onToggleAxis != null && clockwise) {
      widget.onToggleAxis!(gripCenter);
    }
  }

  void _onGripTap() {
    _tapTimer?.cancel();
    _tapCount++;
    _tapTimer = Timer(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      if (_tapCount == 1) {
        _handleRotate(false); // 1 clique esquerdo: gira no sentido anti-horário
      } else if (_tapCount == 2) {
        if (widget.isDetached) {
          if (widget.onReattach != null) {
            widget.onReattach!();
          } else if (widget.categoryKey != null) {
            FloatingBarsSpatialCoordinator.instance.reattachCategory(widget.categoryKey!);
          }
        } else {
          if (widget.onDetach != null) {
            widget.onDetach!();
          } else if (widget.categoryKey != null) {
            final box = context.findRenderObject() as RenderBox?;
            final offset = box != null ? box.localToGlobal(Offset.zero) : Offset.zero;
            FloatingBarsSpatialCoordinator.instance.toggleCategoryDetach(widget.categoryKey!, offset);
          }
        }
      } else if (_tapCount >= 3) {
        // 3 cliques: resetar para origem padrão
        if (widget.onReset != null) {
          widget.onReset!();
        } else if (widget.categoryKey != null) {
          FloatingBarsSpatialCoordinator.instance.resetCategory(widget.categoryKey!);
        }
      }
      _tapCount = 0;
    });
  }

  void _onGripSecondaryTap() {
    _tapTimer?.cancel();
    _tapCount = 0;
    _handleRotate(true); // Clique com botão direito: gira no sentido horário
  }

  void _handleDragStart(DragStartDetails details) {
    _tapTimer?.cancel();
    _tapCount = 0;
    globalIsDraggingFloatingBar = true;
    setState(() => _isDragging = true);
    widget.onDragStart?.call(details);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    widget.onDragUpdate?.call(details);
  }

  void _handleDragEnd(DragEndDetails details) {
    globalIsDraggingFloatingBar = false;
    setState(() => _isDragging = false);
    widget.onDragEnd?.call(details);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.categoryKey != null && !_isDragging) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isDragging) return;
        final box = _mainPillKey.currentContext?.findRenderObject() as RenderBox?;
        if (box != null && box.hasSize) {
          FloatingBarsSpatialCoordinator.instance.reportMeasuredBarSize(
            widget.categoryKey!,
            widget.direction,
            box.size,
          );
        }
      });
    }

    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final categoryOrientation = widget.categoryKey != null
            ? FloatingBarsSpatialCoordinator.instance.getCategoryOrientation(widget.categoryKey!)
            : null;
        final orientation = widget.orientation ??
            (categoryOrientation != null && categoryOrientation.axis == widget.direction
                ? categoryOrientation
                : BarOrientation.fromAxis(widget.direction));
        final effectiveAxis = orientation.axis;
        final isHorizontal = effectiveAxis == Axis.horizontal;
        final textDirection = orientation == BarOrientation.deg180 ? TextDirection.rtl : TextDirection.ltr;
        final verticalDirection = orientation == BarOrientation.deg270 ? VerticalDirection.up : VerticalDirection.down;

        final dragHandle = Tooltip(
          decoration: BoxDecoration(
            color: theme.glassColor,
            borderRadius: BorderRadius.circular(10.0),
            border: Border.all(
              color: MoscaroTokens.isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 12.0,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          textStyle: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11.0,
            fontWeight: FontWeight.w500,
            color: MoscaroTokens.textPrimary,
            height: 1.35,
          ),
          message: 'Arraste: Mover / Ancorar aos Trilhos\nBotão Esquerdo: Girar Anti-horário\nBotão Direito: Girar Horário\n2 Cliques: ${widget.isDetached ? "Reancorar ao Card" : "Destacar Barra"}\n3 Cliques: Resetar Posição Padrão',
          child: MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: GestureDetector(
              key: _dragHandleKey,
              behavior: HitTestBehavior.opaque,
              onTap: _onGripTap,
              onSecondaryTap: _onGripSecondaryTap,
              onPanStart: _handleDragStart,
              onPanUpdate: _handleDragUpdate,
              onPanEnd: _handleDragEnd,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5.0, vertical: 5.0),
                child: SvgIcon(
                  name: 'drag_grip',
                  size: 14,
                  color: widget.isDetached ? theme.accentPrimary : MoscaroTokens.iconInactive,
                ),
              ),
            ),
          ),
        );

        final divider = Container(
          width: isHorizontal ? 1 : 16,
          height: isHorizontal ? 16 : 1,
          color: MoscaroTokens.borderSubtle,
        );

        final shellContent = Flex(
          direction: effectiveAxis,
          textDirection: textDirection,
          verticalDirection: verticalDirection,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            dragHandle,
            divider,
            Flexible(
              child: Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent && _scrollController.hasClients) {
                    final delta = effectiveAxis == Axis.horizontal
                        ? (event.scrollDelta.dx != 0 ? event.scrollDelta.dx : event.scrollDelta.dy)
                        : event.scrollDelta.dy;
                    final target = (_scrollController.offset + delta).clamp(
                      0.0,
                      _scrollController.position.maxScrollExtent,
                    );
                    _scrollController.jumpTo(target);
                  }
                },
                child: MoscaroSleekScrollbar(
                  key: ValueKey(effectiveAxis),
                  controller: _scrollController,
                  scrollDirection: effectiveAxis,
                  thickness: 3.0,
                  thumbVisibility: false,
                  child: SingleChildScrollView(
                    key: ValueKey('scroll_$effectiveAxis'),
                    controller: _scrollController,
                    scrollDirection: effectiveAxis,
                    physics: const ClampingScrollPhysics(),
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ],
        );

        final screenSize = MediaQuery.sizeOf(context);
        final maxAvailableWidth = math.max(120.0, screenSize.width - 24.0);
        final maxAvailableHeight = math.max(120.0, screenSize.height - 24.0);

        final bool isReactive = !widget.isDetached && (_isHoveringBar || _isDragging || widget.isHostInteracting);
        final Alignment hostEdge =
            FloatingBarsSpatialCoordinator.instance.getHostEdgeAlignment(widget.categoryKey) ??
                (isHorizontal ? Alignment.bottomCenter : Alignment.centerRight);
        final bool bridgeBottom = isHorizontal && hostEdge == Alignment.bottomCenter;
        final bool bridgeTop = isHorizontal && hostEdge == Alignment.topCenter;
        final bool bridgeRight = !isHorizontal && hostEdge == Alignment.centerRight;
        final bool bridgeLeft = !isHorizontal && hostEdge == Alignment.centerLeft;

        final Offset reactivePull = isReactive
            ? (isHorizontal
                ? Offset(0.0, bridgeBottom ? 2.5 : -2.5)
                : Offset(bridgeRight ? 2.5 : -2.5, 0.0))
            : Offset.zero;

        final metrics = ToolbarResponsiveMetrics.of(context);
        final bool isLight = MoscaroTokens.isLight;
        final double shellHPad = (5.0 * metrics.scale).clamp(3.5, 6.0);
        final double shellVPad = (2.5 * metrics.scale).clamp(2.0, 3.0);

        final mainCapsule = Container(
          constraints: BoxConstraints(
            maxWidth: isHorizontal
                ? math.min(widget.maxCrossLength, maxAvailableWidth)
                : math.min(320.0, maxAvailableWidth),
            maxHeight: isHorizontal
                ? math.min(260.0, maxAvailableHeight)
                : math.min(widget.maxCrossLength, maxAvailableHeight),
          ),
          child: Container(
            key: _mainPillKey,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: isLight ? 0.10 : 0.045),
                    Colors.transparent,
                    Colors.black.withValues(alpha: isLight ? 0.03 : 0.09),
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
              child: Padding(
                padding: isHorizontal
                    ? EdgeInsets.symmetric(horizontal: shellHPad, vertical: shellVPad)
                    : EdgeInsets.symmetric(horizontal: shellVPad, vertical: shellHPad),
                child: shellContent,
              ),
            ).moscaroV2(
              borderRadius: MoscaroTokens.radiusPill,
              enableBlur: MoscaroTokens.enableCardsBlur,
              borderColor: (_isDragging || isReactive)
                  ? theme.accentPrimary.withValues(alpha: _isDragging ? 0.65 : 0.45)
                  : (isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow),
              borderWidth: _isDragging ? MoscaroTokens.borderWidthAurora : MoscaroTokens.borderWidthSubtle,
              padding: EdgeInsets.zero,
              useOwnLayer: false,
            ),
          ),
        );

        final Widget capsuleWithBridge = Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            mainCapsule,
            if (!widget.isDetached && MoscaroGlassQuality.current == GlassQuality.premium)
              Positioned(
                bottom: bridgeBottom ? -7.0 : null,
                top: bridgeTop ? -7.0 : null,
                right: bridgeRight ? -7.0 : null,
                left: bridgeLeft ? -7.0 : null,
                child: IgnorePointer(
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutBack,
                    scale: isReactive ? 1.0 : 0.01,
                    child: AdaptiveGlass.grouped(
                      quality: MoscaroGlassQuality.current,
                      shape: const LiquidRoundedSuperellipse(borderRadius: 999),
                      child: SizedBox(
                        width: isHorizontal ? 38.0 : 6.0,
                        height: isHorizontal ? 6.0 : 38.0,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );

        final interactiveCapsule = MouseRegion(
          hitTestBehavior: HitTestBehavior.opaque,
          onEnter: (_) {
            globalIsHoveringFloatingPill = true;
            if (!_isHoveringBar) setState(() => _isHoveringBar = true);
          },
          onHover: (_) => globalIsHoveringFloatingPill = true,
          onExit: (_) {
            globalIsHoveringFloatingPill = false;
            if (_isHoveringBar) setState(() => _isHoveringBar = false);
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) {
              globalIsHoveringFloatingPill = true;
            },
            child: IgnorePointer(
              ignoring: widget.isEvadingStroke,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 120),
                opacity: widget.isEvadingStroke ? 0.18 : 1.0,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  transform: Matrix4.translationValues(reactivePull.dx, reactivePull.dy, 0.0),
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 160),
                    scale: _isDragging
                        ? 1.025
                        : (widget.isEvadingStroke ? 0.985 : (isReactive ? 1.015 : 1.0)),
                    curve: Curves.easeOutCubic,
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey('card_recoil_${_displayedSecondaryChild != null}_${_displayedSecondaryChild?.key}'),
                      tween: Tween<double>(begin: 0.0, end: 1.0),
                      duration: Duration(
                        milliseconds: theme.liquidGlassEconomy ? 120 : 280,
                      ),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, child) {
                        final double recoil = 1.0 - 0.03 * (t * (1.0 - t) * 4.0);
                        return Transform.scale(scale: recoil, child: child);
                      },
                      child: capsuleWithBridge,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        Widget fullLayout;
        if (_displayedSecondaryChild != null) {
          const double gap = 6.0;
          final coordinator = FloatingBarsSpatialCoordinator.instance;
          final viewport = coordinator.viewportSize;
          final topSafe = FloatingBarsSpatialCoordinator.topSafeInset;
          final double bottomSafe = FloatingBarsSpatialCoordinator.bottomSafeInset;
          final rightSafe = coordinator.rightSafeInset;
          final leftSafe = coordinator.leftSafeInset;

          final ctx = _mainPillKey.currentContext;
          final pillBox = (ctx != null && ctx.mounted) ? ctx.findRenderObject() as RenderBox? : null;
          final currentGlobalOffset = (pillBox != null && pillBox.hasSize)
              ? pillBox.localToGlobal(Offset.zero)
              : null;
          final effectiveGlobalOffset = currentGlobalOffset ??
              widget.screenOffset ??
              (widget.categoryKey != null ? coordinator.getBarScreenRect(widget.categoryKey!)?.topLeft : null);

          final double estWingWidth = widget.secondaryEstimatedSize?.width ?? 320.0;
          final double estWingHeight = widget.secondaryEstimatedSize?.height ?? 34.0;

          // Vertical dynamic alignment and clamping
          double? localTop;
          if (!isHorizontal) {
            final anchorY = _displayedAnchorOffsetY ?? 20.0;
            final double wingHeight = estWingHeight;
            if (effectiveGlobalOffset != null) {
              final double desiredGlobalY = effectiveGlobalOffset.dy + anchorY - (wingHeight / 2.0);
              final double maxGlobalY = math.max(topSafe, viewport.height - bottomSafe - wingHeight);
              final double clampedGlobalY = desiredGlobalY.clamp(topSafe, maxGlobalY);
              localTop = math.max(0.0, clampedGlobalY - effectiveGlobalOffset.dy);
            } else {
              localTop = math.max(0.0, anchorY - (wingHeight / 2.0));
            }
          }

          // Horizontal dynamic flip (Smart-Flip against AI sidebar & right screen border)
          bool effectiveLeftward = widget.openPopoversLeftward;
          if (!isHorizontal && effectiveGlobalOffset != null) {
            final double approxWingWidth = estWingWidth;
            final double spaceOnRight = viewport.width - rightSafe - (effectiveGlobalOffset.dx + 44.0 + gap);
            final double spaceOnLeft = effectiveGlobalOffset.dx - leftSafe - gap;
            if (spaceOnRight < approxWingWidth && spaceOnLeft >= approxWingWidth) {
              effectiveLeftward = true;
            } else if (spaceOnLeft < approxWingWidth && spaceOnRight >= approxWingWidth) {
              effectiveLeftward = false;
            }
          }

          final animatedWing = AnimatedBuilder(
            animation: _secondaryAnimController,
            builder: (context, child) {
              final curveVal = CurvedAnimation(
                parent: _secondaryAnimController,
                curve: Curves.easeOutBack,
                reverseCurve: Curves.easeInCubic,
              );
              final double v = curveVal.value;
              final Offset morphOriginOffset;
              final Alignment scaleAlignment;
              if (isHorizontal) {
                morphOriginOffset = const Offset(0.0, 54.0);
                scaleAlignment = Alignment.bottomCenter;
              } else {
                morphOriginOffset = effectiveLeftward
                    ? const Offset(54.0, 0.0)
                    : const Offset(-54.0, 0.0);
                scaleAlignment = effectiveLeftward ? Alignment.centerRight : Alignment.centerLeft;
              }

              return Transform.translate(
                offset: morphOriginOffset * (1.0 - v),
                child: Transform.scale(
                  scale: (0.35 + 0.65 * v).clamp(0.05, 1.2),
                  alignment: scaleAlignment,
                  child: RepaintBoundary(child: child),
                ),
              );
            },
            child: _displayedSecondaryChild!,
          );

          final interactiveWing = MouseRegion(
            hitTestBehavior: HitTestBehavior.opaque,
            onEnter: (_) => globalIsHoveringFloatingPill = true,
            onHover: (_) => globalIsHoveringFloatingPill = true,
            onExit: (_) => globalIsHoveringFloatingPill = false,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) {
                globalIsHoveringFloatingPill = true;
              },
              child: animatedWing,
            ),
          );

          fullLayout = InfiniteHitTestStack(
            clipBehavior: Clip.none,
            alignment: isHorizontal
                ? Alignment.topCenter
                : (effectiveLeftward ? Alignment.topRight : Alignment.topLeft),
            children: [
              if (!isHorizontal)
                SizedBox(
                  width: math.min(44.0 + gap + math.max(340.0, estWingWidth), maxAvailableWidth),
                ),
              Material(
                type: MaterialType.transparency,
                child: interactiveCapsule,
              ),
              if (isHorizontal)
                Positioned(
                  bottom: 38.0 + gap,
                  left: -240.0,
                  right: -240.0,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.max(120.0, MediaQuery.sizeOf(context).width - 24.0),
                        maxHeight: math.max(120.0, MediaQuery.sizeOf(context).height - 24.0),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: interactiveWing,
                      ),
                    ),
                  ),
                )
              else
                Positioned(
                  top: localTop,
                  right: effectiveLeftward ? 44.0 + gap : null,
                  left: !effectiveLeftward ? 44.0 + gap : null,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.max(120.0, MediaQuery.sizeOf(context).width - 24.0),
                      maxHeight: math.max(120.0, MediaQuery.sizeOf(context).height - 24.0),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: interactiveWing,
                    ),
                  ),
                ),
            ],
          );
        } else {
          fullLayout = InfiniteHitTestStack(
            clipBehavior: Clip.none,
            alignment: isHorizontal ? Alignment.bottomLeft : Alignment.topLeft,
            children: [
              interactiveCapsule,
            ],
          );
        }

        Widget morphedLayout = fullLayout;
        if (MoscaroGlassQuality.current == GlassQuality.premium) {
          morphedLayout = LiquidGlassLayer(
            settings: MoscaroGlassPreset.surface(),
            child: AnimatedBuilder(
              animation: _secondaryAnimController,
              builder: (context, child) {
                final double t = _secondaryAnimController.value;
                final double blendU = ((t - 0.62) / 0.24).clamp(0.0, 1.0);
                final double blendSmooth = blendU * blendU * (3.0 - 2.0 * blendU);
                final double wingBlend = (_displayedSecondaryChild != null)
                    ? 38.0 * (1.0 - blendSmooth)
                    : 0.0;
                final double bridgeBlend = !widget.isDetached ? 16.0 : 0.0;
                return LiquidGlassBlendGroup(
                  blend: math.max(wingBlend, bridgeBlend),
                  child: child!,
                );
              },
              child: fullLayout,
            ),
          );
        }

        return ContextualBarLayoutScope(
          openPopoversUpward: widget.openPopoversUpward,
          openPopoversLeftward: widget.openPopoversLeftward,
          direction: effectiveAxis,
          orientation: orientation,
          child: morphedLayout,
        );
      },
    );
  }
}
