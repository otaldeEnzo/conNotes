import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/canvas_card_model.dart';
import '../services/cards_telemetry_controller.dart';
import 'infinite_hit_test_stack.dart';

typedef ResizableFrameBuilder = Widget Function(
  BuildContext context,
  Size currentSize,
);

class CardResizableFrame extends StatefulWidget {
  final CanvasCardModel card;
  final bool isSelected;
  final double zoomScale;
  final ValueNotifier<double>? zoomNotifier;
  final ValueNotifier<double?>? measuredMinHeightNotifier;
  final ValueChanged<CanvasCardModel> onUpdateCard;
  final ResizableFrameBuilder builder;

  const CardResizableFrame({
    super.key,
    required this.card,
    required this.isSelected,
    this.zoomScale = 1.0,
    this.zoomNotifier,
    this.measuredMinHeightNotifier,
    required this.onUpdateCard,
    required this.builder,
  });

  @override
  State<CardResizableFrame> createState() => _CardResizableFrameState();
}

class _CardResizableFrameState extends State<CardResizableFrame> {
  double get _currentZoom {
    final z = widget.zoomNotifier?.value ?? widget.zoomScale;
    return z > 0 ? z : 1.0;
  }

  Offset? _dragStartPos;
  double? _initialWidth;
  double? _initialHeight;
  double? _cachedDragMinHeight;
  double? _lastDragMeasuredWidth;
  double? _cachedStaticMinHeight;
  bool _wasAutoFitAtDragStart = true;
  bool _activeDragIsRightOnly = false;

  final ValueNotifier<Size?> _dragSizeNotifier = ValueNotifier(null);

  @override
  void initState() {
    super.initState();
    _cachedStaticMinHeight = widget.card.effectiveMinHeight;
    widget.measuredMinHeightNotifier?.addListener(_onMeasuredMinHeightChanged);
  }

  @override
  void didUpdateWidget(CardResizableFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.measuredMinHeightNotifier != widget.measuredMinHeightNotifier) {
      oldWidget.measuredMinHeightNotifier?.removeListener(_onMeasuredMinHeightChanged);
      widget.measuredMinHeightNotifier?.addListener(_onMeasuredMinHeightChanged);
    }
    if (oldWidget.card.content != widget.card.content ||
        oldWidget.card.width != widget.card.width ||
        oldWidget.card.height != widget.card.height ||
        oldWidget.card.fontSize != widget.card.fontSize ||
        oldWidget.card.fontFamily != widget.card.fontFamily ||
        oldWidget.card.isCollapsed != widget.card.isCollapsed ||
        oldWidget.card.lockAspectRatio != widget.card.lockAspectRatio ||
        oldWidget.card.originalAspectRatio != widget.card.originalAspectRatio ||
        oldWidget.card.pdfDisplayMode != widget.card.pdfDisplayMode ||
        oldWidget.card.totalPdfPages != widget.card.totalPdfPages ||
        oldWidget.card.excludedPageIndices != widget.card.excludedPageIndices) {
      _cachedStaticMinHeight = widget.card.effectiveMinHeight;
    }
  }

  void _onMeasuredMinHeightChanged() {
    final measured = widget.measuredMinHeightNotifier?.value;
    if (measured == null || !mounted) return;
    _cachedStaticMinHeight = measured;
    final currentDrag = _dragSizeNotifier.value;
    if (currentDrag != null &&
        widget.card.cardType == CardType.textLatex &&
        widget.card.measuredForWidth != null &&
        (widget.card.measuredForWidth! - currentDrag.width).abs() <= 4.0) {
      _cachedDragMinHeight = measured;
      if (_activeDragIsRightOnly && _wasAutoFitAtDragStart) {
        if ((currentDrag.height - measured).abs() > 0.5) {
          _dragSizeNotifier.value = Size(currentDrag.width, measured);
        }
      } else if (currentDrag.height < measured) {
        _dragSizeNotifier.value = Size(currentDrag.width, measured);
      }
    }
  }

  @override
  void dispose() {
    widget.measuredMinHeightNotifier?.removeListener(_onMeasuredMinHeightChanged);
    _dragSizeNotifier.dispose();
    super.dispose();
  }

  double? _resolveMediaAspectRatio() {
    final explicit = widget.card.originalAspectRatio;
    if (explicit != null && explicit > 0) return explicit;
    final w = _initialWidth ?? widget.card.width;
    final bodyH = (_initialHeight ?? widget.card.height) - CanvasCardModel.mediaHeaderHeight;
    if (w > 0 && bodyH > 10.0) {
      return w / bodyH;
    }
    return null;
  }

  void _onPanStart(DragStartDetails details, {bool isRight = false, bool isBottom = false, bool isCorner = false}) {
    _dragStartPos = details.globalPosition;
    _initialWidth = widget.card.width;
    _activeDragIsRightOnly = isRight && !isCorner;

    if (widget.card.cardType == CardType.media) {
      const mediaHeaderH = CanvasCardModel.mediaHeaderHeight;
      final ratio = widget.card.lockAspectRatio ? _resolveMediaAspectRatio() : null;
      _cachedDragMinHeight = mediaHeaderH + 60.0;
      _initialHeight = (ratio != null && ratio > 0)
          ? ((widget.card.width / ratio) + mediaHeaderH)
          : math.max(widget.card.height, mediaHeaderH + 60.0);
      _wasAutoFitAtDragStart = false;
    } else {
      final startMin = widget.card.effectiveMinHeight;
      _cachedStaticMinHeight = startMin;
      _cachedDragMinHeight = startMin;
      _wasAutoFitAtDragStart = widget.card.isAutoFitHeight || (widget.card.height - startMin).abs() <= 14.0;
      _initialHeight = math.max(widget.card.height, startMin);
    }

    _lastDragMeasuredWidth = widget.card.width;
    _dragSizeNotifier.value = Size(_initialWidth!, _initialHeight!);

    final handle = isCorner
        ? CardHoverZone.corner
        : (isRight ? CardHoverZone.rightEdge : CardHoverZone.bottomEdge);
    CardsTelemetryController.instance.startCardResize(
      cardId: widget.card.id,
      handle: handle,
    );
  }

  void _onPanUpdate(DragUpdateDetails details, {bool isRight = false, bool isBottom = false, bool isCorner = false}) {
    if (_dragStartPos == null || _initialWidth == null || _initialHeight == null) return;
    final delta = (details.globalPosition - _dragStartPos!) / _currentZoom;

    double newWidth = _initialWidth!;
    double newHeight = _initialHeight!;

    final isMedia = widget.card.cardType == CardType.media;

    if (isMedia) {
      const minMediaWidth = 120.0;
      const minMediaBodyHeight = 60.0;
      const mediaHeaderH = CanvasCardModel.mediaHeaderHeight;
      final ratio = widget.card.lockAspectRatio ? _resolveMediaAspectRatio() : null;

      if (widget.card.lockAspectRatio && ratio != null && ratio > 0) {
        if (isCorner) {
          final avgDelta = (delta.dx + (delta.dy * ratio)) / 2.0;
          newWidth = (_initialWidth! + avgDelta).clamp(minMediaWidth, 2400.0);
          newHeight = (newWidth / ratio) + mediaHeaderH;
        } else if (isRight) {
          newWidth = (_initialWidth! + delta.dx).clamp(minMediaWidth, 2400.0);
          newHeight = (newWidth / ratio) + mediaHeaderH;
        } else if (isBottom) {
          final rawBodyHeight = ((_initialHeight! - mediaHeaderH) + delta.dy).clamp(minMediaBodyHeight, 2400.0);
          newWidth = (rawBodyHeight * ratio).clamp(minMediaWidth, 2400.0);
          newHeight = (newWidth / ratio) + mediaHeaderH;
        }
        if (newHeight - mediaHeaderH < minMediaBodyHeight) {
          final clampedW = (minMediaBodyHeight * ratio).clamp(minMediaWidth, 2400.0);
          newWidth = clampedW;
          newHeight = (clampedW / ratio) + mediaHeaderH;
        }
      } else {
        const minTotalMediaH = minMediaBodyHeight + mediaHeaderH;
        if (isCorner) {
          newWidth = (_initialWidth! + delta.dx).clamp(minMediaWidth, 2400.0);
          newHeight = (_initialHeight! + delta.dy).clamp(minTotalMediaH, 2400.0);
        } else if (isRight) {
          newWidth = (_initialWidth! + delta.dx).clamp(minMediaWidth, 2400.0);
          newHeight = _initialHeight!;
        } else if (isBottom) {
          newHeight = (_initialHeight! + delta.dy).clamp(minTotalMediaH, 2400.0);
          newWidth = _initialWidth!;
        }
      }
    } else if (widget.card.lockAspectRatio &&
        widget.card.originalAspectRatio != null &&
        widget.card.originalAspectRatio! > 0) {
      final ratio = widget.card.originalAspectRatio!;
      if (isCorner) {
        final avgDelta = (delta.dx + (delta.dy * ratio)) / 2.0;
        newWidth = (_initialWidth! + avgDelta).clamp(120.0, 2400.0);
        newHeight = (newWidth / ratio).clamp(60.0, 2400.0);
      } else if (isRight) {
        newWidth = (_initialWidth! + delta.dx).clamp(120.0, 2400.0);
        newHeight = (newWidth / ratio).clamp(60.0, 2400.0);
      } else if (isBottom) {
        newHeight = (_initialHeight! + delta.dy).clamp(60.0, 2400.0);
        newWidth = (newHeight * ratio).clamp(120.0, 2400.0);
      }
    } else {
      final minWidthFloor = widget.card.calculateMinWidth();
      if (isRight || isCorner) {
        newWidth = (_initialWidth! + delta.dx).clamp(minWidthFloor, 2400.0);
        if (_lastDragMeasuredWidth == null || (newWidth - _lastDragMeasuredWidth!).abs() >= 2.0) {
          _cachedDragMinHeight = widget.card.copyWith(width: newWidth).calculateMinHeight();
          _lastDragMeasuredWidth = newWidth;
        }
      }
      double dynamicMinHeight = _cachedDragMinHeight ?? _cachedStaticMinHeight ?? widget.card.effectiveMinHeight;
      if (widget.card.measuredContentMinHeight != null &&
          widget.card.measuredForWidth != null &&
          (widget.card.measuredForWidth! - newWidth).abs() <= 4.0 &&
          widget.card.measuredForContent == widget.card.content) {
        dynamicMinHeight = widget.card.measuredContentMinHeight!;
      }

      if (isRight && !isCorner) {
        final shouldHugHeight = !widget.card.hasManualSizeOverride || _wasAutoFitAtDragStart;
        newHeight = shouldHugHeight
            ? dynamicMinHeight
            : math.max(_initialHeight!, dynamicMinHeight);
      } else if (isBottom || isCorner) {
        newHeight = (_initialHeight! + delta.dy).clamp(dynamicMinHeight, 2400.0);
      } else {
        newHeight = math.max(newHeight, dynamicMinHeight);
      }
    }

    final newSize = Size(newWidth, newHeight);
    _dragSizeNotifier.value = newSize;

    CardsTelemetryController.instance.updateCardResize(
      delta: delta,
      currentSize: newSize,
    );
  }

  void _onPanEnd(DragEndDetails details) {
    CardsTelemetryController.instance.endCardResize();
    if (_dragSizeNotifier.value != null) {
      final finalWidth = _dragSizeNotifier.value!.width;
      double finalHeight = _dragSizeNotifier.value!.height;
      bool nextIsAutoFit = widget.card.isAutoFitHeight;
      bool nextHasManualOverride = widget.card.hasManualSizeOverride;

      if (widget.card.cardType == CardType.media) {
        const mediaHeaderH = CanvasCardModel.mediaHeaderHeight;
        final ratio = widget.card.lockAspectRatio ? _resolveMediaAspectRatio() : null;
        if (widget.card.lockAspectRatio && ratio != null && ratio > 0) {
          finalHeight = (finalWidth / ratio) + mediaHeaderH;
        } else {
          finalHeight = math.max(finalHeight, mediaHeaderH + 60.0);
        }
        _cachedStaticMinHeight = widget.card.copyWith(width: finalWidth, height: finalHeight).cachedMinHeight;
      } else {
        final hasExactMeasured = widget.card.measuredContentMinHeight != null &&
            widget.card.measuredForWidth != null &&
            (widget.card.measuredForWidth! - finalWidth).abs() <= 4.0 &&
            widget.card.measuredForContent == widget.card.content;
        final dynamicMin = hasExactMeasured
            ? widget.card.measuredContentMinHeight!
            : widget.card.copyWith(width: finalWidth).calculateMinHeight();

        if (widget.card.lockAspectRatio &&
            widget.card.originalAspectRatio != null &&
            widget.card.originalAspectRatio! > 0) {
          finalHeight = finalWidth / widget.card.originalAspectRatio!;
        } else if (_activeDragIsRightOnly && (!widget.card.hasManualSizeOverride || _wasAutoFitAtDragStart)) {
          finalHeight = dynamicMin;
          nextIsAutoFit = true;
          nextHasManualOverride = false;
        } else {
          finalHeight = math.max(finalHeight, dynamicMin);
          final extraGap = finalHeight - dynamicMin;
          if (!_activeDragIsRightOnly) {
            nextHasManualOverride = extraGap > 12.0;
            nextIsAutoFit = !nextHasManualOverride;
          }
        }
        _cachedStaticMinHeight = dynamicMin;
      }

      widget.onUpdateCard(widget.card.copyWith(
        width: finalWidth,
        height: finalHeight,
        isAutoFitHeight: nextIsAutoFit,
        hasManualSizeOverride: nextHasManualOverride,
      ));
      _dragSizeNotifier.value = null;
    }
    _dragStartPos = null;
    _initialWidth = null;
    _initialHeight = null;
    _cachedDragMinHeight = null;
    _lastDragMeasuredWidth = null;
    _activeDragIsRightOnly = false;
  }

  void _snapToContent() {
    if (widget.card.cardType == CardType.media) return;
    final dynamicMin = widget.card.measuredContentMinHeight ?? widget.card.calculateMinHeight();
    widget.onUpdateCard(widget.card.copyWith(
      height: dynamicMin,
      hasManualSizeOverride: false,
      isAutoFitHeight: true,
    ));
  }

  void _onPanCancel() {
    CardsTelemetryController.instance.endCardResize();
    _dragSizeNotifier.value = null;
    _dragStartPos = null;
    _initialWidth = null;
    _initialHeight = null;
    _cachedDragMinHeight = null;
    _lastDragMeasuredWidth = null;
    _activeDragIsRightOnly = false;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        _dragSizeNotifier,
        if (widget.measuredMinHeightNotifier != null) widget.measuredMinHeightNotifier!,
      ]),
      builder: (context, child) {
        final dragSize = _dragSizeNotifier.value;
        final currentWidth = dragSize?.width ?? widget.card.width;
        final isMedia = widget.card.cardType == CardType.media;

        double currentHeight;
        if (widget.card.isCollapsed) {
          currentHeight = 36.0;
        } else if (isMedia) {
          const mediaHeaderH = CanvasCardModel.mediaHeaderHeight;
          if (dragSize != null) {
            currentHeight = math.max(dragSize.height, mediaHeaderH + 60.0);
          } else if (widget.card.lockAspectRatio &&
              widget.card.originalAspectRatio != null &&
              widget.card.originalAspectRatio! > 0) {
            currentHeight = (currentWidth / widget.card.originalAspectRatio!) + mediaHeaderH;
          } else {
            currentHeight = math.max(widget.card.height, mediaHeaderH + 60.0);
          }
        } else {
          final effectiveMinHeight = dragSize != null
              ? (_cachedDragMinHeight ?? _cachedStaticMinHeight ?? widget.card.effectiveMinHeight)
              : widget.card.effectiveMinHeight;
          final targetHeight = dragSize?.height ??
              ((widget.card.isAutoFitHeight &&
                      widget.card.measuredContentMinHeight != null &&
                      widget.card.content.trim().isNotEmpty)
                  ? effectiveMinHeight
                  : widget.card.height);
          currentHeight = math.max(targetHeight, effectiveMinHeight);
        }

        final showHandles = widget.isSelected && !widget.card.isPinned && !widget.card.isCollapsed;
        final isTouch = Theme.of(context).platform == TargetPlatform.android ||
            Theme.of(context).platform == TargetPlatform.iOS ||
            (MediaQuery.sizeOf(context).width < 800);
        final cornerSize = isTouch ? 38.0 : 24.0;
        final edgeThickness = isTouch ? 22.0 : 12.0;

        return InfiniteHitTestSizedBox(
          width: currentWidth,
          height: currentHeight + 60.0,
          child: InfiniteHitTestStack(
            clipBehavior: Clip.none,
            children: [
              // 1. O filho encapsulado recebe as restrições completas
              Positioned.fill(
                child: widget.builder(context, Size(currentWidth, currentHeight)),
              ),

              // 2. Regiões dinâmicas de borda (Invisíveis)
              if (showHandles) ...[
                // Borda Direita (Vertical)
                Positioned(
                  right: 0,
                  top: 60.0,
                  width: edgeThickness,
                  height: math.max(0.0, currentHeight - cornerSize),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    hitTestBehavior: HitTestBehavior.opaque,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (details) => _onPanStart(details, isRight: true),
                      onPanUpdate: (details) => _onPanUpdate(details, isRight: true),
                      onPanEnd: _onPanEnd,
                      onPanCancel: _onPanCancel,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),

                // Borda Inferior (Horizontal)
                Positioned(
                  left: 0,
                  top: 60.0 + currentHeight - edgeThickness,
                  width: math.max(0.0, currentWidth - cornerSize),
                  height: edgeThickness,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeUpDown,
                    hitTestBehavior: HitTestBehavior.opaque,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: _snapToContent,
                      onPanStart: (details) => _onPanStart(details, isBottom: true),
                      onPanUpdate: (details) => _onPanUpdate(details, isBottom: true),
                      onPanEnd: _onPanEnd,
                      onPanCancel: _onPanCancel,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),

                // Canto Inferior Direito (Diagonal)
                Positioned(
                  right: 0,
                  top: 60.0 + currentHeight - cornerSize,
                  width: cornerSize,
                  height: cornerSize,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeUpLeftDownRight,
                    hitTestBehavior: HitTestBehavior.opaque,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: _snapToContent,
                      onPanStart: (details) => _onPanStart(details, isCorner: true),
                      onPanUpdate: (details) => _onPanUpdate(details, isCorner: true),
                      onPanEnd: _onPanEnd,
                      onPanCancel: _onPanCancel,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
