import 'package:flutter/material.dart';
import '../models/canvas_card_model.dart';

/// Resultado do cálculo de snap magnético entre cards no canvas.
class CanvasSnapResult {
  final double x;
  final double y;
  final double? verticalGuideX;
  final double? horizontalGuideY;

  const CanvasSnapResult({
    required this.x,
    required this.y,
    this.verticalGuideX,
    this.horizontalGuideY,
  });
}

/// Utilitário puro para calcular alinhamento magnético (left, center, right / top, center, bottom)
/// entre o card em movimento e os demais cards do canvas.
class CanvasSnapGuides {
  static CanvasSnapResult computeSnap({
    required CanvasCardModel movingCard,
    required double rawX,
    required double rawY,
    required List<CanvasCardModel> otherCards,
    double threshold = 8.0,
    double maxCrossAxisDistance = 700.0,
  }) {
    final w = movingCard.width;
    final h = movingCard.height;

    double bestX = rawX;
    double bestDx = threshold + 1.0;
    double? guideX;

    double bestY = rawY;
    double bestDy = threshold + 1.0;
    double? guideY;

    final movingXs = [rawX, rawX + w / 2.0, rawX + w];
    final movingYs = [rawY, rawY + h / 2.0, rawY + h];

    for (final other in otherCards) {
      if (other.id == movingCard.id) continue;

      final dxCenter = ((rawX + w / 2.0) - (other.x + other.width / 2.0)).abs();
      final dyCenter = ((rawY + h / 2.0) - (other.y + other.height / 2.0)).abs();
      if (dxCenter > maxCrossAxisDistance && dyCenter > maxCrossAxisDistance) {
        continue;
      }

      final otherXs = [other.x, other.x + other.width / 2.0, other.x + other.width];
      for (var i = 0; i < movingXs.length; i++) {
        for (final ox in otherXs) {
          final diff = (movingXs[i] - ox).abs();
          if (diff < bestDx) {
            bestDx = diff;
            guideX = ox;
            if (i == 0) {
              bestX = ox;
            } else if (i == 1) {
              bestX = ox - w / 2.0;
            } else {
              bestX = ox - w;
            }
          }
        }
      }

      final otherYs = [other.y, other.y + other.height / 2.0, other.y + other.height];
      for (var i = 0; i < movingYs.length; i++) {
        for (final oy in otherYs) {
          final diff = (movingYs[i] - oy).abs();
          if (diff < bestDy) {
            bestDy = diff;
            guideY = oy;
            if (i == 0) {
              bestY = oy;
            } else if (i == 1) {
              bestY = oy - h / 2.0;
            } else {
              bestY = oy - h;
            }
          }
        }
      }
    }

    return CanvasSnapResult(
      x: bestDx <= threshold ? bestX : rawX,
      y: bestDy <= threshold ? bestY : rawY,
      verticalGuideX: bestDx <= threshold ? guideX : null,
      horizontalGuideY: bestDy <= threshold ? guideY : null,
    );
  }
}

/// Painter que desenha as linhas-guia de alinhamento magnético no canvas.
class CanvasSnapGuidesPainter extends CustomPainter {
  final double? verticalGuideX;
  final double? horizontalGuideY;
  final Offset panOffset;
  final double zoomScale;
  final Color accentColor;

  const CanvasSnapGuidesPainter({
    required this.verticalGuideX,
    required this.horizontalGuideY,
    required this.panOffset,
    required this.zoomScale,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (verticalGuideX == null && horizontalGuideY == null) return;

    final paint = Paint()
      ..color = accentColor.withValues(alpha: 0.75)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    if (verticalGuideX != null) {
      final sx = verticalGuideX! * zoomScale + panOffset.dx;
      canvas.drawLine(Offset(sx, 0), Offset(sx, size.height), paint);
    }
    if (horizontalGuideY != null) {
      final sy = horizontalGuideY! * zoomScale + panOffset.dy;
      canvas.drawLine(Offset(0, sy), Offset(size.width, sy), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CanvasSnapGuidesPainter oldDelegate) {
    return oldDelegate.verticalGuideX != verticalGuideX ||
        oldDelegate.horizontalGuideY != horizontalGuideY ||
        oldDelegate.panOffset != panOffset ||
        oldDelegate.zoomScale != zoomScale ||
        oldDelegate.accentColor != accentColor;
  }
}
