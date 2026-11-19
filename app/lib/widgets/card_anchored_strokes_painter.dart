import 'package:flutter/material.dart';
import '../models/card_annotation_models.dart';
import 'ink_models.dart';
import 'canvas_layers.dart';

/// CustomPainter reutilizável para renderizar traços ancorados (em coordenadas normalizadas [0..1]
/// ou fallback legado) sobre o corpo de uma Imagem ou de uma página específica de PDF.
class CardAnchoredStrokesPainter extends CustomPainter {
  final List<InkStroke> strokes;
  final double cardX;
  final double cardY;
  final double baseWidth;
  final double baseHeight;
  final int quarterTurns;
  final bool flipH;
  final bool flipV;
  final double headerOffset;

  final Paint _reusablePaint = Paint();
  static final Map<String, Path> _localPathCache = {};
  static const int _maxLocalPathCache = 500;

  CardAnchoredStrokesPainter({
    required this.strokes,
    this.cardX = 0.0,
    this.cardY = 0.0,
    this.baseWidth = 1.0,
    this.baseHeight = 1.0,
    this.quarterTurns = 0,
    this.flipH = false,
    this.flipV = false,
    this.headerOffset = 0.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (strokes.isEmpty || size.width <= 0 || size.height <= 0) return;

    final normalizedStrokes = <InkStroke>[];
    final legacyStrokes = <InkStroke>[];

    for (final s in strokes) {
      if (s.normalizedPoints != null && s.normalizedPoints!.isNotEmpty) {
        normalizedStrokes.add(s);
      } else {
        legacyStrokes.add(s);
      }
    }

    // 1. Traços modernos com coordenadas normalizadas [0..1]
    if (normalizedStrokes.isNotEmpty) {
      final actualBaseHeight = (baseHeight - headerOffset).clamp(1.0, double.infinity);
      final useBaseRef = baseWidth > 1.0 && actualBaseHeight > 1.0;
      final refSize = useBaseRef ? Size(baseWidth, actualBaseHeight) : size;
      final needsScale = useBaseRef &&
          ((size.width - refSize.width).abs() > 0.5 ||
              (size.height - refSize.height).abs() > 0.5);

      final mapped = normalizedStrokes.map((s) {
        final cacheKey =
            '${s.id}_${refSize.width.toStringAsFixed(1)}_${refSize.height.toStringAsFixed(1)}_${quarterTurns}_${flipH}_${flipV}_${s.normalizedPoints!.length}';
        var cached = _localPathCache.remove(cacheKey);
        if (cached != null) {
          _localPathCache[cacheKey] = cached;
          return s.copyWith(cachedPath: cached, transform: Offset.zero);
        }
        final localPts = s.normalizedPoints!
            .map(
              (sp) => StrokePoint(
                point: CardCoordinateMapper.normalizedToLocal(
                  sp.point,
                  refSize,
                  quarterTurns: quarterTurns,
                  flipH: flipH,
                  flipV: flipV,
                ),
                pressure: sp.pressure,
                tilt: sp.tilt,
              ),
            )
            .toList();
        final mappedStroke = s.copyWith(points: localPts, transform: Offset.zero)
          ..cachedPath = null
          ..cachedRawPoints = null;
        if (_localPathCache.length >= _maxLocalPathCache) {
          _localPathCache.remove(_localPathCache.keys.first);
        }
        // Será populado por StrokePictureCache.drawSingleStroke na primeira passada
        return mappedStroke;
      }).toList();

      if (needsScale) {
        canvas.save();
        canvas.scale(size.width / refSize.width, size.height / refSize.height);
      }

      for (int i = 0; i < mapped.length; i++) {
        final s = mapped[i];
        if (s.toolType == InkToolType.highlighter) {
          StrokePictureCache.drawSingleStroke(canvas, s, _reusablePaint);
          if (s.cachedPath != null) {
            final orig = normalizedStrokes[i];
            final cacheKey =
                '${orig.id}_${refSize.width.toStringAsFixed(1)}_${refSize.height.toStringAsFixed(1)}_${quarterTurns}_${flipH}_${flipV}_${orig.normalizedPoints!.length}';
            _localPathCache[cacheKey] = s.cachedPath!;
          }
        }
      }
      for (int i = 0; i < mapped.length; i++) {
        final s = mapped[i];
        if (s.toolType != InkToolType.highlighter) {
          StrokePictureCache.drawSingleStroke(canvas, s, _reusablePaint);
          if (s.cachedPath != null) {
            final orig = normalizedStrokes[i];
            final cacheKey =
                '${orig.id}_${refSize.width.toStringAsFixed(1)}_${refSize.height.toStringAsFixed(1)}_${quarterTurns}_${flipH}_${flipV}_${orig.normalizedPoints!.length}';
            _localPathCache[cacheKey] = s.cachedPath!;
          }
        }
      }

      if (needsScale) {
        canvas.restore();
      }
    }

    // 2. Fallback para traços legados sem normalizedPoints
    if (legacyStrokes.isNotEmpty) {
      final actualBaseHeight = (baseHeight - headerOffset).clamp(1.0, double.infinity);
      final scaleX = baseWidth > 0 ? (size.width / baseWidth) : 1.0;
      final scaleY = actualBaseHeight > 0 ? (size.height / actualBaseHeight) : 1.0;

      canvas.save();
      if (scaleX != 1.0 || scaleY != 1.0) {
        canvas.scale(scaleX, scaleY);
      }
      canvas.translate(-cardX, -(cardY + headerOffset));

      for (final s in legacyStrokes) {
        if (s.toolType == InkToolType.highlighter) {
          StrokePictureCache.drawSingleStroke(canvas, s, _reusablePaint);
        }
      }
      for (final s in legacyStrokes) {
        if (s.toolType != InkToolType.highlighter) {
          StrokePictureCache.drawSingleStroke(canvas, s, _reusablePaint);
        }
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CardAnchoredStrokesPainter oldDelegate) {
    if (cardX != oldDelegate.cardX ||
        cardY != oldDelegate.cardY ||
        baseWidth != oldDelegate.baseWidth ||
        baseHeight != oldDelegate.baseHeight ||
        quarterTurns != oldDelegate.quarterTurns ||
        flipH != oldDelegate.flipH ||
        flipV != oldDelegate.flipV) {
      return true;
    }
    if (identical(strokes, oldDelegate.strokes)) return false;
    if (strokes.length != oldDelegate.strokes.length) return true;
    for (int i = 0; i < strokes.length; i++) {
      if (strokes[i].id != oldDelegate.strokes[i].id ||
          strokes[i].points.length != oldDelegate.strokes[i].points.length) {
        return true;
      }
    }
    return false;
  }
}
