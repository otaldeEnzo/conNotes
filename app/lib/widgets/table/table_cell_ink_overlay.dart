import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../theme/moscaro_v2_tokens.dart';

/// Overlay visual modular para renderização imediata de tinta (Wet Ink) e
/// guias sutis de Comb Box dentro de uma célula ativa de tabela.
class TableCellInkOverlay extends StatelessWidget {
  final List<List<Offset>> strokes;
  final ValueListenable<int> repaintNotifier;
  final bool showCombBox;
  final String existingText;
  final Color accentColor;
  final double cellWidth;
  final double cellHeight;

  const TableCellInkOverlay({
    super.key,
    required this.strokes,
    required this.repaintNotifier,
    required this.showCombBox,
    this.existingText = '',
    required this.accentColor,
    required this.cellWidth,
    required this.cellHeight,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        width: cellWidth,
        height: cellHeight,
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: 0.08),
          border: Border.all(
            color: accentColor.withValues(alpha: 0.85),
            width: 1.2,
          ),
        ),
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            if (existingText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  existingText,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    color: MoscaroTokens.textSecondary.withValues(alpha: 0.65),
                  ),
                ),
              ),
            CustomPaint(
              size: Size(cellWidth, cellHeight),
              painter: _TableCellInkPainter(
                strokes: strokes,
                showCombBox: showCombBox,
                accentColor: accentColor,
                inkColor: MoscaroTokens.textPrimary,
                combGuideColor: MoscaroTokens.borderSubtle,
                repaint: repaintNotifier,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TableCellInkPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final bool showCombBox;
  final Color accentColor;
  final Color inkColor;
  final Color combGuideColor;

  _TableCellInkPainter({
    required this.strokes,
    required this.showCombBox,
    required this.accentColor,
    required this.inkColor,
    required this.combGuideColor,
    required Listenable repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    if (showCombBox) {
      final int slots = math.max(3, (size.width / 22.0).floor());
      final double slotW = size.width / slots;
      final guidePaint = Paint()
        ..color = combGuideColor.withValues(alpha: 0.6)
        ..strokeWidth = 0.8
        ..style = PaintingStyle.stroke;

      final double tickTop = size.height * 0.65;
      for (int i = 1; i < slots; i++) {
        final x = i * slotW;
        canvas.drawLine(Offset(x, tickTop), Offset(x, size.height - 2.0), guidePaint);
      }
      // Linha base sutil para guiar altura da escrita
      canvas.drawLine(
        Offset(4.0, size.height - 4.0),
        Offset(size.width - 4.0, size.height - 4.0),
        guidePaint..color = accentColor.withValues(alpha: 0.25),
      );
    }

    final inkPaint = Paint()
      ..color = inkColor
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(stroke.first, 1.1, inkPaint..style = PaintingStyle.fill);
        inkPaint.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (int i = 1; i < stroke.length - 1; i++) {
        final mid = Offset(
          (stroke[i].dx + stroke[i + 1].dx) / 2.0,
          (stroke[i].dy + stroke[i + 1].dy) / 2.0,
        );
        path.quadraticBezierTo(stroke[i].dx, stroke[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(stroke.last.dx, stroke.last.dy);
      canvas.drawPath(path, inkPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TableCellInkPainter oldDelegate) {
    return oldDelegate.showCombBox != showCombBox ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.inkColor != inkColor;
  }
}
