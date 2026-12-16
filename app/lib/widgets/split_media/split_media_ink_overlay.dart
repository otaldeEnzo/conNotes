import 'dart:ui';
import 'package:flutter/material.dart';
import '../ink_models.dart';

/// Camada leve de tinta vetorial sobre o painel de mídia (PDF/Imagem),
/// permitindo anotar diretamente sobre a mídia com caneta/stylus ou borracha.
class SplitMediaInkOverlay extends StatefulWidget {
  final List<InkStroke> strokes;
  final bool isAnnotateMode;
  final bool isEraserActive;
  final Color activeColor;
  final double activeStrokeWidth;
  final VoidCallback onStrokesChanged;

  const SplitMediaInkOverlay({
    super.key,
    required this.strokes,
    required this.isAnnotateMode,
    required this.isEraserActive,
    required this.activeColor,
    required this.activeStrokeWidth,
    required this.onStrokesChanged,
  });

  @override
  State<SplitMediaInkOverlay> createState() => _SplitMediaInkOverlayState();
}

class _SplitMediaInkOverlayState extends State<SplitMediaInkOverlay> {
  InkStroke? _activeStroke;
  bool _isErasing = false;

  bool _shouldHandlePointer(PointerEvent event) {
    return widget.isAnnotateMode || event.kind == PointerDeviceKind.stylus;
  }

  void _eraseNear(Offset pos) {
    const thresholdSq = 18.0 * 18.0;
    final before = widget.strokes.length;
    widget.strokes.removeWhere((stroke) {
      for (final sp in stroke.points) {
        if ((sp.point - pos).distanceSquared <= thresholdSq) {
          return true;
        }
      }
      return false;
    });
    if (widget.strokes.length != before) {
      setState(() {});
      widget.onStrokesChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: widget.isAnnotateMode
          ? HitTestBehavior.opaque
          : HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (!_shouldHandlePointer(event)) return;
        if (widget.isEraserActive) {
          _isErasing = true;
          _eraseNear(event.localPosition);
          return;
        }
        setState(() {
          _activeStroke = InkStroke(
            id: 'media_stroke_${DateTime.now().microsecondsSinceEpoch}',
            color: widget.activeColor,
            strokeWidth: widget.activeStrokeWidth,
            points: [
              StrokePoint(
                point: event.localPosition,
                pressure: event.pressure,
              ),
            ],
          );
        });
      },
      onPointerMove: (event) {
        if (_isErasing) {
          _eraseNear(event.localPosition);
          return;
        }
        if (_activeStroke == null) return;
        setState(() {
          _activeStroke!.points.add(
            StrokePoint(
              point: event.localPosition,
              pressure: event.pressure,
            ),
          );
        });
      },
      onPointerUp: (_) {
        if (_isErasing) {
          _isErasing = false;
          return;
        }
        if (_activeStroke != null) {
          widget.strokes.add(_activeStroke!);
          _activeStroke = null;
          setState(() {});
          widget.onStrokesChanged();
        }
      },
      onPointerCancel: (_) {
        _isErasing = false;
        if (_activeStroke != null) {
          setState(() => _activeStroke = null);
        }
      },
      child: CustomPaint(
        painter: _MediaInkPainter(
          strokes: widget.strokes,
          activeStroke: _activeStroke,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MediaInkPainter extends CustomPainter {
  final List<InkStroke> strokes;
  final InkStroke? activeStroke;

  _MediaInkPainter({
    required this.strokes,
    required this.activeStroke,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      _drawStroke(canvas, stroke);
    }
    if (activeStroke != null) {
      _drawStroke(canvas, activeStroke!);
    }
  }

  void _drawStroke(Canvas canvas, InkStroke stroke) {
    if (stroke.points.isEmpty) return;
    final paint = Paint()
      ..color = stroke.color
      ..strokeWidth = stroke.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (stroke.points.length == 1) {
      canvas.drawCircle(
        stroke.points.first.point,
        stroke.strokeWidth * 0.5,
        paint..style = PaintingStyle.fill,
      );
      return;
    }

    final path = Path()..moveTo(stroke.points.first.point.dx, stroke.points.first.point.dy);
    for (var i = 1; i < stroke.points.length; i++) {
      final p = stroke.points[i].point;
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _MediaInkPainter oldDelegate) => true;
}
