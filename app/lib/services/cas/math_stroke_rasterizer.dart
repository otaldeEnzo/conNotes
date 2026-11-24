import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Rasteriza tracos vetoriais ou buffers RGBA para PNG nitido (tinta preta sobre fundo branco puro)
/// visando maxima precisao no reconhecimento 2D local (ONNX) e por IA Visual (VLM).
class MathStrokeRasterizer {
  MathStrokeRasterizer._();

  /// Converte tracos normalizados em imagem PNG de alto contraste (preto no branco).
  static Future<Uint8List?> rasterizeStrokesToPng(
    List<List<Offset>> strokes, {
    int maxWidth = 1024,
    int maxHeight = 512,
  }) async {
    if (strokes.isEmpty) return null;

    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    for (final s in strokes) {
      for (final p in s) {
        if (p.dx < minX) minX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy > maxY) maxY = p.dy;
      }
    }

    if (!minX.isFinite || !minY.isFinite) return null;

    final rawW = math.max(1.0, maxX - minX);
    final rawH = math.max(1.0, maxY - minY);
    final pad = math.max(16.0, math.max(rawW, rawH) * 0.10);
    final totalW = rawW + 2.0 * pad;
    final totalH = rawH + 2.0 * pad;

    final fitScale = math.min(maxWidth / totalW, maxHeight / totalH);
    final minScale = 320.0 / math.max(totalW, 1.0);
    final scale = math.max(fitScale, math.min(fitScale, minScale));
    final safeScale = scale <= 0 ? 1.0 : math.min(fitScale, math.max(1.0, minScale));

    final outW = (totalW * safeScale).round().clamp(120, maxWidth);
    final outH = (totalH * safeScale).round().clamp(80, maxHeight);
    final drawScale = math.min((outW - 24.0) / rawW, (outH - 24.0) / rawH);
    final offsetX = (outW - rawW * drawScale) * 0.5;
    final offsetY = (outH - rawH * drawScale) * 0.5;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      Paint()..color = Colors.white,
    );

    final strokeWidth = (outH * 0.018).clamp(2.4, 4.4);
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final dotPaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    for (final s in strokes) {
      if (s.isEmpty) continue;
      if (s.length == 1) {
        final cx = (s.first.dx - minX) * drawScale + offsetX;
        final cy = (s.first.dy - minY) * drawScale + offsetY;
        canvas.drawCircle(Offset(cx, cy), strokeWidth * 0.55, dotPaint);
        continue;
      }

      final path = Path();
      final p0x = (s.first.dx - minX) * drawScale + offsetX;
      final p0y = (s.first.dy - minY) * drawScale + offsetY;
      path.moveTo(p0x, p0y);

      for (int i = 1; i < s.length - 1; i++) {
        final currX = (s[i].dx - minX) * drawScale + offsetX;
        final currY = (s[i].dy - minY) * drawScale + offsetY;
        final nextX = (s[i + 1].dx - minX) * drawScale + offsetX;
        final nextY = (s[i + 1].dy - minY) * drawScale + offsetY;
        path.quadraticBezierTo(
          currX,
          currY,
          (currX + nextX) * 0.5,
          (currY + nextY) * 0.5,
        );
      }

      final lastX = (s.last.dx - minX) * drawScale + offsetX;
      final lastY = (s.last.dy - minY) * drawScale + offsetY;
      path.lineTo(lastX, lastY);
      canvas.drawPath(path, paint);
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(outW, outH);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// Converte um recorte RGBA bruto (ex: captura de PDF/imagem) para PNG.
  static Future<Uint8List?> rgbaToPng(
    Uint8List rgba,
    int width,
    int height,
  ) async {
    if (rgba.isEmpty || width <= 0 || height <= 0) return null;
    if (rgba.length < width * height * 4) return null;

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final image = await completer.future;
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}
