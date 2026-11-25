import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../models/graph_models.dart';
import '../../services/cas/graph_ffi_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../svg_icon.dart';
import 'graph_2d_painter.dart';
import 'graph_3d_painter.dart';

/// Área interativa reutilizável de plotagem 2D e 3D.
/// Utilizada tanto no `GraphPlotterPopover` quanto no `GraphCardWidget`.
class GraphCanvasView extends StatefulWidget {
  final GraphCardData data;
  final ValueChanged<GraphCardData> onChanged;
  final GlobalKey? repaintBoundaryKey;
  final bool interactive;
  final ValueChanged<bool>? onHoverPlotAreaChanged;
  final bool showMiniControls;
  final VoidCallback? onResetCamera;

  const GraphCanvasView({
    super.key,
    required this.data,
    required this.onChanged,
    this.repaintBoundaryKey,
    this.interactive = true,
    this.onHoverPlotAreaChanged,
    this.showMiniControls = true,
    this.onResetCamera,
  });

  /// Captura o gráfico atual do `RepaintBoundary` como bytes PNG.
  static Future<Uint8List?> capturePngBytes(
    GlobalKey boundaryKey, {
    double pixelRatio = 2.0,
  }) async {
    final ctx = boundaryKey.currentContext;
    if (ctx == null) return null;
    final renderObject = ctx.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) return null;
    final image = await renderObject.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  @override
  State<GraphCanvasView> createState() => _GraphCanvasViewState();
}

class _GraphCanvasViewState extends State<GraphCanvasView> {
  final GlobalKey _internalRepaintKey = GlobalKey();
  GraphInspectedPoint? _inspectedPoint;
  Size _lastSize = const Size(400, 300);
  GraphViewport2D? _transientViewport;
  GraphCamera3D? _transientCamera;
  bool _isDragging = false;
  bool _isMiddlePanning = false;
  Offset? _lastMiddlePointerPos;

  GraphViewport2D get _effectiveViewport =>
      _transientViewport ?? widget.data.viewport2D;

  GraphCamera3D get _effectiveCamera =>
      _transientCamera ?? widget.data.camera3D;

  @override
  void didUpdateWidget(covariant GraphCanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && !_isMiddlePanning) {
      _transientViewport = null;
      _transientCamera = null;
    }
  }

  GlobalKey get _effectiveRepaintKey =>
      widget.repaintBoundaryKey ?? _internalRepaintKey;

  Map<String, double> _paramMap() {
    return {for (final s in widget.data.sliders) s.name: s.value};
  }

  Offset _worldToScreen2D(double wx, double wy, Size size) {
    final vp = widget.data.viewport2D;
    final sx = ((wx - vp.xMin) / vp.width) * size.width;
    final sy = (1.0 - (wy - vp.yMin) / vp.height) * size.height;
    return Offset(sx, sy);
  }

  Offset _screenToWorld2D(Offset pos, Size size) {
    final vp = widget.data.viewport2D;
    final wx = vp.xMin + (pos.dx / math.max(1.0, size.width)) * vp.width;
    final wy = vp.yMax - (pos.dy / math.max(1.0, size.height)) * vp.height;
    return Offset(wx, wy);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (!widget.interactive || event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    final zoomFactor = dy > 0 ? 1.12 : 0.89;

    if (widget.data.is3D) {
      final cam = widget.data.camera3D;
      final nextZoom = (cam.zoom / zoomFactor).clamp(0.3, 4.5);
      widget.onChanged(
        widget.data.copyWith(camera3D: cam.copyWith(zoom: nextZoom)),
      );
      return;
    }

    final vp = widget.data.viewport2D;
    final anchor = _screenToWorld2D(event.localPosition, _lastSize);
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;

    final scaleX = (!isAlt || isShift) ? zoomFactor : 1.0;
    final scaleY = (!isShift || isAlt) ? zoomFactor : 1.0;

    final nextXMin = anchor.dx - (anchor.dx - vp.xMin) * scaleX;
    final nextXMax = anchor.dx + (vp.xMax - anchor.dx) * scaleX;
    final nextYMin = anchor.dy - (anchor.dy - vp.yMin) * scaleY;
    final nextYMax = anchor.dy + (vp.yMax - anchor.dy) * scaleY;

    if ((nextXMax - nextXMin).abs() < 1e-4 ||
        (nextXMax - nextXMin).abs() > 1e6 ||
        (nextYMax - nextYMin).abs() < 1e-4 ||
        (nextYMax - nextYMin).abs() > 1e6) {
      return;
    }

    widget.onChanged(
      widget.data.copyWith(
        viewport2D: vp.copyWith(
          xMin: nextXMin,
          xMax: nextXMax,
          yMin: nextYMin,
          yMax: nextYMax,
        ),
      ),
    );
  }

  void _applyPanDelta(Offset delta) {
    if (!widget.interactive) return;

    if (widget.data.is3D) {
      final cam = _effectiveCamera;
      final nextYaw = cam.yaw + delta.dx * 0.01;
      final nextPitch = (cam.pitch + delta.dy * 0.01).clamp(
        -math.pi * 0.48,
        math.pi * 0.48,
      );
      setState(() {
        _isDragging = true;
        _transientCamera = cam.copyWith(yaw: nextYaw, pitch: nextPitch);
      });
      return;
    }

    final vp = _effectiveViewport;
    final dxWorld = -(delta.dx / math.max(1.0, _lastSize.width)) * vp.width;
    final dyWorld = (delta.dy / math.max(1.0, _lastSize.height)) * vp.height;

    setState(() {
      _isDragging = true;
      _transientViewport = vp.copyWith(
        xMin: vp.xMin + dxWorld,
        xMax: vp.xMax + dxWorld,
        yMin: vp.yMin + dyWorld,
        yMax: vp.yMax + dyWorld,
      );
    });
  }

  void _commitTransientCamera() {
    final vp = _transientViewport;
    final cam = _transientCamera;
    setState(() {
      _isDragging = false;
      _isMiddlePanning = false;
      _lastMiddlePointerPos = null;
      _transientViewport = null;
      _transientCamera = null;
    });
    if (vp != null) {
      widget.onChanged(widget.data.copyWith(viewport2D: vp));
    } else if (cam != null) {
      widget.onChanged(widget.data.copyWith(camera3D: cam));
    }
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    _applyPanDelta(details.delta);
  }

  void _handlePanEnd(DragEndDetails details) {
    _commitTransientCamera();
  }

  void _handleTapUp(TapUpDetails details) {
    if (!widget.interactive || widget.data.is3D) return;
    final world = _screenToWorld2D(details.localPosition, _lastSize);
    final hit = GraphFfiService.instance.findNearestCurvePoint(
      series: widget.data.series,
      targetX: world.dx,
      targetY: world.dy,
      viewport: widget.data.viewport2D,
      params: _paramMap(),
    );
    setState(() {
      _inspectedPoint = hit;
    });
  }

  void _zoomByFactor(double factor) {
    if (widget.data.is3D) {
      final cam = widget.data.camera3D;
      widget.onChanged(
        widget.data.copyWith(
          camera3D: cam.copyWith(zoom: (cam.zoom / factor).clamp(0.3, 4.5)),
        ),
      );
      return;
    }
    final vp = widget.data.viewport2D;
    final cx = (vp.xMin + vp.xMax) * 0.5;
    final cy = (vp.yMin + vp.yMax) * 0.5;
    final hw = vp.width * 0.5 * factor;
    final hh = vp.height * 0.5 * factor;
    widget.onChanged(
      widget.data.copyWith(
        viewport2D: vp.copyWith(
          xMin: cx - hw,
          xMax: cx + hw,
          yMin: cy - hh,
          yMax: cy + hh,
        ),
      ),
    );
  }

  void _resetView() {
    setState(() => _inspectedPoint = null);
    if (widget.onResetCamera != null) {
      widget.onResetCamera!();
      return;
    }
    widget.onChanged(
      widget.data.copyWith(
        viewport2D: const GraphViewport2D(),
        camera3D: const GraphCamera3D(),
      ),
    );
  }

  String _fmt(double value) {
    if (!value.isFinite) return '—';
    if (value.abs() < 1e-9) return '0';
    return value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final isLight = MoscaroTokens.isLight;
        final params = _paramMap();

        return LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(
              constraints.maxWidth.isFinite ? constraints.maxWidth : 400.0,
              constraints.maxHeight.isFinite ? constraints.maxHeight : 300.0,
            );
            _lastSize = size;

            return MouseRegion(
              cursor: widget.interactive
                  ? (widget.data.is3D
                      ? SystemMouseCursors.grab
                      : SystemMouseCursors.precise)
                  : SystemMouseCursors.basic,
              onEnter: (_) => widget.onHoverPlotAreaChanged?.call(true),
              onExit: (_) => widget.onHoverPlotAreaChanged?.call(false),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerSignal: _handlePointerSignal,
                onPointerDown: (e) {
                  if (!widget.interactive) return;
                  if ((e.buttons & kMiddleMouseButton) != 0) {
                    _isMiddlePanning = true;
                    _lastMiddlePointerPos = e.localPosition;
                  }
                },
                onPointerMove: (e) {
                  if (!_isMiddlePanning || _lastMiddlePointerPos == null) return;
                  final delta = e.localPosition - _lastMiddlePointerPos!;
                  _lastMiddlePointerPos = e.localPosition;
                  _applyPanDelta(delta);
                },
                onPointerUp: (_) {
                  if (_isMiddlePanning) _commitTransientCamera();
                },
                onPointerCancel: (_) {
                  if (_isMiddlePanning) _commitTransientCamera();
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: _handlePanUpdate,
                  onPanEnd: _handlePanEnd,
                  onTapUp: _handleTapUp,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        key: _effectiveRepaintKey,
                        child: Container(
                          color: isLight
                              ? Colors.white.withValues(alpha: 0.72)
                              : MoscaroTokens.backgroundDeep.withValues(
                                  alpha: 0.85,
                                ),
                          child: CustomPaint(
                            size: size,
                            painter: widget.data.is3D
                                ? Graph3DPainter(
                                    series: widget.data.series,
                                    camera: _effectiveCamera,
                                    params: params,
                                    inspectedPoint: _inspectedPoint,
                                    surfaceGridN: 28,
                                  )
                                : Graph2DPainter(
                                    series: widget.data.series,
                                    viewport: _effectiveViewport,
                                    params: params,
                                    inspectedPoint: _inspectedPoint,
                                    integralRegion: widget.data.integralRegion,
                                    curveSamples: _isDragging ? 140 : 320,
                                  ),
                          ),
                        ),
                      ),
                      if (!widget.data.is3D && _inspectedPoint != null)
                        _buildInspectedTooltip(
                          _inspectedPoint!,
                          size,
                          accent,
                        ),
                      if (widget.showMiniControls && widget.interactive)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: _buildMiniControls(accent),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildInspectedTooltip(
    GraphInspectedPoint pt,
    Size canvasSize,
    Color accent,
  ) {
    final screenPos = _worldToScreen2D(pt.x, pt.y, canvasSize);
    const double tipWidth = 176.0;
    const double tipHeight = 82.0;

    final double left = (screenPos.dx + 12.0).clamp(
      8.0,
      math.max(8.0, canvasSize.width - tipWidth - 8.0),
    ).toDouble();
    final double top = (screenPos.dy - tipHeight - 10.0).clamp(
      8.0,
      math.max(8.0, canvasSize.height - tipHeight - 8.0),
    ).toDouble();

    return Positioned(
      left: left,
      top: top,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 150, maxWidth: tipWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SvgIcon(name: 'target', size: 12, color: accent),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '(${_fmt(pt.x)}, ${_fmt(pt.y)})',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: MoscaroTokens.textPrimary,
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => setState(() => _inspectedPoint = null),
                  child: SvgIcon(
                    name: 'close',
                    size: 11,
                    color: MoscaroTokens.iconInactive,
                  ),
                ),
              ],
            ),
            if (pt.derivative != null) ...[
              const SizedBox(height: 3),
              Text(
                "f'(x) = ${_fmt(pt.derivative!)}",
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 10.5,
                  color: accent,
                ),
              ),
            ],
            if (pt.secondDerivative != null) ...[
              const SizedBox(height: 2),
              Text(
                "f''(x) = ${_fmt(pt.secondDerivative!)}",
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 10.5,
                  color: MoscaroTokens.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ).moscaroV2(
        borderRadius: 12.0,
        enableBlur: MoscaroTokens.enableCardsBlur,
        borderColor: accent.withValues(alpha: 0.45),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      ),
    );
  }

  Widget _buildMiniControls(Color accent) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _MiniBtn(
          icon: 'plus',
          tooltip: 'Aproximar (Zoom In)',
          onTap: () => _zoomByFactor(0.78),
        ),
        _MiniBtn(
          icon: 'minus',
          tooltip: 'Afastar (Zoom Out)',
          onTap: () => _zoomByFactor(1.28),
        ),
        _MiniBtn(
          icon: 'refresh',
          tooltip: 'Resetar visualização',
          onTap: _resetView,
        ),
      ],
    ).moscaroV2(
      borderRadius: MoscaroTokens.radiusPill,
      enableBlur: MoscaroTokens.enableCardsBlur,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    );
  }
}

class _MiniBtn extends StatelessWidget {
  final String icon;
  final String tooltip;
  final VoidCallback onTap;

  const _MiniBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: SvgIcon(
            name: icon,
            size: 13,
            color: MoscaroTokens.iconInactive,
          ),
        ),
      ),
    );
  }
}
