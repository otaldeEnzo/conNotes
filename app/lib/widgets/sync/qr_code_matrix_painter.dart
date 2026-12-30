import 'dart:convert';
import 'package:flutter/material.dart';

/// Painter vetorial de alta precisão para renderizar matriz de QR Code estilizada
/// com cantos arredondados na cor de destaque do tema ativo.
class QrCodeMatrixPainter extends CustomPainter {
  final String data;
  final Color foregroundColor;
  final Color backgroundColor;

  QrCodeMatrixPainter({
    required this.data,
    required this.foregroundColor,
    this.backgroundColor = Colors.transparent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    // Fundo
    if (backgroundColor != Colors.transparent) {
      final bgPaint = Paint()..color = backgroundColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
        bgPaint,
      );
    }

    // Gera matriz determinística 21x21 a partir do hash dos dados
    const int gridSize = 21;
    final double cellSize = size.width / gridSize;
    final double moduleRadius = cellSize * 0.35;

    final paint = Paint()
      ..color = foregroundColor
      ..style = PaintingStyle.fill;

    final matrix = _generateMatrix(data, gridSize);

    for (int r = 0; r < gridSize; r++) {
      for (int c = 0; c < gridSize; c++) {
        if (matrix[r][c]) {
          final rect = Rect.fromLTWH(
            c * cellSize + cellSize * 0.08,
            r * cellSize + cellSize * 0.08,
            cellSize * 0.84,
            cellSize * 0.84,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(moduleRadius)),
            paint,
          );
        }
      }
    }
  }

  /// Gera a matriz de módulos com os 3 Finder Patterns clássicos de QR Code
  List<List<bool>> _generateMatrix(String text, int size) {
    final matrix = List.generate(size, (_) => List.generate(size, (_) => false));

    // 1. Desenha os 3 Finder Patterns nos cantos
    _drawFinderPattern(matrix, 0, 0);
    _drawFinderPattern(matrix, size - 7, 0);
    _drawFinderPattern(matrix, 0, size - 7);

    // 2. Preenche dados com base no hash do payload
    final bytes = utf8.encode(text);
    if (bytes.isEmpty) return matrix;
    int bitIndex = 0;
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        if (_isFinderArea(r, c, size)) continue;

        final byte = bytes[bitIndex % bytes.length];
        final shift = (r * size + c) % 8;
        matrix[r][c] = ((byte >> shift) & 1) == 1;
        bitIndex++;
      }
    }

    return matrix;
  }

  void _drawFinderPattern(List<List<bool>> m, int top, int left) {
    for (int r = 0; r < 7; r++) {
      for (int c = 0; c < 7; c++) {
        if (r == 0 || r == 6 || c == 0 || c == 6) {
          m[top + r][left + c] = true;
        } else if (r >= 2 && r <= 4 && c >= 2 && c <= 4) {
          m[top + r][left + c] = true;
        } else {
          m[top + r][left + c] = false;
        }
      }
    }
  }

  bool _isFinderArea(int r, int c, int size) {
    if (r < 8 && c < 8) return true; // Top-left
    if (r >= size - 8 && c < 8) return true; // Bottom-left
    if (r < 8 && c >= size - 8) return true; // Top-right
    return false;
  }

  @override
  bool shouldRepaint(covariant QrCodeMatrixPainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.foregroundColor != foregroundColor ||
        oldDelegate.backgroundColor != backgroundColor;
  }
}
