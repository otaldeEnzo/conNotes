import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../models/canvas_card_model.dart';
import '../../models/cas_models.dart';
import '../../widgets/ink_models.dart';
import '../settings_service.dart';
import 'cas_ffi_service.dart';
import 'math_decimal_disambiguator.dart';
import 'math_stroke_rasterizer.dart';
import 'math_vision_ai_service.dart';

typedef RegionRgbaCaptureCallback = Future<({Uint8List rgba, int width, int height})?> Function();

/// Converte uma selecao de regiao na tela (retangulo ou laco livre) em expressao LaTeX,
/// priorizando cards de texto/LaTeX e usando arquitetura hibrida 2D em dois estagios
/// (Estagio 1: Pix2Text MFR 1.5 offline em Rust + Estagio 2: IA Visual sob demanda/baixa confianca).
class MathRegionRecognizerService {
  MathRegionRecognizerService._();

  static const double _confidenceGateThreshold = 0.85;

  static Future<MathRecognitionResult> recognizeRegion({
    required MathRegionSelection selection,
    required List<CanvasCardModel> cards,
    required List<InkStroke> strokes,
    required Offset panOffset,
    required double zoomScale,
    RegionRgbaCaptureCallback? captureRegionRgba,
    bool forceVisionAi = false,
  }) async {
    final safeZoom = zoomScale <= 0 ? 1.0 : zoomScale;
    final canvasRect = Rect.fromLTRB(
      (selection.screenRect.left - panOffset.dx) / safeZoom,
      (selection.screenRect.top - panOffset.dy) / safeZoom,
      (selection.screenRect.right - panOffset.dx) / safeZoom,
      (selection.screenRect.bottom - panOffset.dy) / safeZoom,
    );
    final canvasLasso = selection.screenLassoPoints
        .map((pt) => Offset((pt.dx - panOffset.dx) / safeZoom, (pt.dy - panOffset.dy) / safeZoom))
        .toList();

    final matchedCards = <CanvasCardModel>[];
    for (final card in cards) {
      if (card.cardType != CardType.textLatex) continue;
      final cardRect = Rect.fromLTWH(card.x, card.y, card.width, card.effectiveHeight);
      if (!cardRect.overlaps(canvasRect)) continue;
      if (!selection.isLasso || canvasLasso.length < 3 || _rectIntersectsPolygon(cardRect, canvasLasso)) {
        matchedCards.add(card);
      }
    }

    final matchedStrokes = <InkStroke>[];
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final hits = stroke.points.any((pt) {
        final canvasPt = pt.point + stroke.transform;
        if (!canvasRect.contains(canvasPt)) return false;
        if (selection.isLasso && canvasLasso.length >= 3) {
          return isPointInPolygon(canvasPt, canvasLasso);
        }
        return true;
      });
      if (hits) {
        matchedStrokes.add(stroke);
      }
    }

    if (matchedCards.isNotEmpty) {
      matchedCards.sort((a, b) {
        final dy = (a.y - b.y).abs();
        if (dy > 24.0) return a.y.compareTo(b.y);
        return a.x.compareTo(b.x);
      });
      final extracted = matchedCards
          .map((c) => extractMathFromCardContent(c.content))
          .where((s) => s.isNotEmpty)
          .join('; ');
      final hasDeg = extracted.contains('°') || extracted.contains(r'\circ');
      return MathRecognitionResult(
        latex: extracted,
        confidence: 1.0,
        source: matchedStrokes.isNotEmpty
            ? MathRecognitionSource.mixed
            : MathRecognitionSource.card,
        detectedDegrees: hasDeg,
        canvasBounds: canvasRect,
        engine: 'card_text_extractor',
      );
    }

    if (matchedStrokes.isNotEmpty) {
      final swTotal = Stopwatch()..start();
      final origin = canvasRect.topLeft;
      final normalizedStrokes = matchedStrokes
          .map(
            (s) => s.points
                .map((p) => (p.point + s.transform) - origin)
                .toList(),
          )
          .toList();

      if (forceVisionAi && MathVisionAiService.instance.isVisionAiAvailable) {
        final aiRes = await _tryVisionAiFromPng(
          () => MathStrokeRasterizer.rasterizeStrokesToPng(normalizedStrokes),
          source: MathRecognitionSource.handwriting,
          canvasBounds: canvasRect,
        );
        if (aiRes != null) return aiRes;
      }

      final decimalSep =
          SettingsService.instance.currentSettings.decimalSeparator;
      final swFfi = Stopwatch()..start();
      final rawLocal = await CasFfiService.instance.recognizeStrokes(
        normalizedStrokes,
        canvasBounds: canvasRect,
      );
      swFfi.stop();

      final swDisambig = Stopwatch()..start();
      final localRes = MathDecimalDisambiguator.rerankRecognition(
        rawLocal,
        strokes: normalizedStrokes,
        mode: decimalSep,
      );
      swDisambig.stop();

      final escalate = _shouldEscalateToVisionAi(localRes);
      debugPrint(
        '[CAS_SCAN_TIMING] strokes=${matchedStrokes.length} ffi=${swFfi.elapsedMilliseconds}ms disambig=${swDisambig.elapsedMilliseconds}ms total=${swTotal.elapsedMilliseconds}ms escalate=$escalate engine=${localRes.engine}',
      );

      if (escalate && MathVisionAiService.instance.isVisionAiAvailable) {
        final aiRes = await _tryVisionAiFromPng(
          () => MathStrokeRasterizer.rasterizeStrokesToPng(normalizedStrokes),
          source: MathRecognitionSource.handwriting,
          canvasBounds: canvasRect,
        );
        if (aiRes != null) return aiRes;
      }
      return localRes;
    }

    if (captureRegionRgba != null) {
      final captured = await captureRegionRgba();
      if (captured != null && captured.rgba.isNotEmpty) {
        if (forceVisionAi && MathVisionAiService.instance.isVisionAiAvailable) {
          final aiRes = await _tryVisionAiFromPng(
            () => MathStrokeRasterizer.rgbaToPng(
              captured.rgba,
              captured.width,
              captured.height,
            ),
            source: MathRecognitionSource.image,
            canvasBounds: canvasRect,
          );
          if (aiRes != null) return aiRes;
        }

        final decimalSep =
            SettingsService.instance.currentSettings.decimalSeparator;
        final localRes = MathDecimalDisambiguator.rerankRecognition(
          await CasFfiService.instance.recognizeRgbaImage(
            captured.rgba,
            captured.width,
            captured.height,
            canvasBounds: canvasRect,
          ),
          strokes: const [],
          mode: decimalSep,
        );

        if (_shouldEscalateToVisionAi(localRes) &&
            MathVisionAiService.instance.isVisionAiAvailable) {
          final aiRes = await _tryVisionAiFromPng(
            () => MathStrokeRasterizer.rgbaToPng(
              captured.rgba,
              captured.width,
              captured.height,
            ),
            source: MathRecognitionSource.image,
            canvasBounds: canvasRect,
          );
          if (aiRes != null) return aiRes;
        }
        return localRes;
      }
    }

    return MathRecognitionResult(
      latex: '',
      confidence: 0.0,
      source: MathRecognitionSource.manual,
      canvasBounds: canvasRect,
      engine: 'manual',
    );
  }

  static bool _shouldEscalateToVisionAi(MathRecognitionResult localRes) {
    final expr = localRes.latex.trim();
    // O motor offline local (Pix2Text-MFR ONNX ou DRACULAE v2) ja resolve fracoes, integrais, raizes e matrizes
    if ((localRes.engine == 'rust_draculae_v2' ||
            localRes.engine.startsWith('rust_ort_')) &&
        expr.isNotEmpty) {
      return false;
    }

    if (expr.isEmpty || localRes.confidence < _confidenceGateThreshold) {
      return true;
    }

    // Equacoes/notacoes complexas (calculo, limites, somatorios, matrizes) vao para IA Visual
    if (_isComplexExpression(expr)) {
      return true;
    }

    if (!CasFfiService.instance.isNativeAvailable) {
      return false;
    }

    // Operacoes algebricas simples que o motor local resolve ficam 100% locais;
    // se o motor local falhar no parsing ou na resolucao, escala para IA Visual.
    final decimalSep =
        SettingsService.instance.currentSettings.decimalSeparator;
    final preparedExpr = MathDecimalDisambiguator.prepareForCasSolver(
      expr,
      decimalSep,
    );
    final solveRes = CasFfiService.instance.solve(expression: preparedExpr);
    if (!solveRes.success) {
      return true;
    }
    return false;
  }

  static bool _isComplexExpression(String expr) {
    return expr.contains(r'\int') ||
        expr.contains(r'\oint') ||
        expr.contains(r'\lim') ||
        expr.contains(r'\sum') ||
        expr.contains(r'\prod') ||
        expr.contains(r'\partial') ||
        expr.contains(r'\begin{') ||
        expr.contains(r'\frac{d') ||
        expr.contains(r'\frac { d') ||
        // Artefatos tipicos de HWR local confundindo integrais/derivadas com subscritos (ex: d_1, d_x)
        RegExp(r'[a-zA-Z]_\{?[a-zA-Z0-9]+\}?').hasMatch(expr);
  }

  static Future<MathRecognitionResult?> _tryVisionAiFromPng(
    Future<Uint8List?> Function() renderPng, {
    required MathRecognitionSource source,
    required Rect canvasBounds,
  }) async {
    final png = await renderPng();
    if (png == null || png.isEmpty) return null;
    final aiLatex = await MathVisionAiService.instance.transcribeImageToLatex(png);
    if (aiLatex == null || aiLatex.trim().isEmpty) return null;
    return MathRecognitionResult(
      latex: aiLatex,
      confidence: 0.96,
      source: source,
      detectedDegrees: aiLatex.contains('°') || aiLatex.contains(r'\circ'),
      canvasBounds: canvasBounds,
      engine: 'hybrid_vision_ai',
    );
  }

  /// Extrai a expressao matematica limpa de um card Markdown/LaTeX.
  static String extractMathFromCardContent(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    final blockMath = RegExp(r'\$\$([\s\S]*?)\$\$').allMatches(trimmed).toList();
    if (blockMath.isNotEmpty) {
      return blockMath
          .map((m) => (m.group(1) ?? '').trim())
          .where((s) => s.isNotEmpty)
          .join('; ');
    }

    final bracketMath = RegExp(r'\\\[([\s\S]*?)\\\]').allMatches(trimmed).toList();
    if (bracketMath.isNotEmpty) {
      return bracketMath
          .map((m) => (m.group(1) ?? '').trim())
          .where((s) => s.isNotEmpty)
          .join('; ');
    }

    final inlineMath = RegExp(r'\$([^\$]+)\$').allMatches(trimmed).toList();
    if (inlineMath.isNotEmpty && trimmed.startsWith(r'$') && trimmed.endsWith(r'$')) {
      return inlineMath
          .map((m) => (m.group(1) ?? '').trim())
          .where((s) => s.isNotEmpty)
          .join('; ');
    }

    return trimmed.replaceAll(r'$$', '').trim();
  }

  /// Teste ray-casting ponto-em-poligono para selecao em laco livre.
  static bool isPointInPolygon(Offset point, List<Offset> polygon) {
    if (polygon.length < 3) return false;
    bool inside = false;
    int j = polygon.length - 1;
    for (int i = 0; i < polygon.length; i++) {
      final pi = polygon[i];
      final pj = polygon[j];
      final intersects = ((pi.dy > point.dy) != (pj.dy > point.dy)) &&
          (point.dx <
              (pj.dx - pi.dx) * (point.dy - pi.dy) / ((pj.dy - pi.dy) == 0 ? 1e-9 : (pj.dy - pi.dy)) +
                  pi.dx);
      if (intersects) inside = !inside;
      j = i;
    }
    return inside;
  }

  static bool _rectIntersectsPolygon(Rect rect, List<Offset> polygon) {
    final corners = [
      rect.center,
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ];
    if (corners.any((c) => isPointInPolygon(c, polygon))) return true;
    return polygon.any(rect.contains);
  }

  /// Classifica se um caminho de ponteiro livre forma um laco ou um retangulo simples.
  static bool shouldTreatAsLasso(List<Offset> points) {
    if (points.length < 10) return false;
    final start = points.first;
    final end = points.last;
    double minX = start.dx, minY = start.dy, maxX = start.dx, maxY = start.dy;
    for (final p in points) {
      minX = math.min(minX, p.dx);
      minY = math.min(minY, p.dy);
      maxX = math.max(maxX, p.dx);
      maxY = math.max(maxY, p.dy);
    }
    final diag = Offset(maxX - minX, maxY - minY).distance;
    if (diag < 30.0) return false;
    final endDist = (end - start).distance;
    return endDist < diag * 0.45;
  }
}
