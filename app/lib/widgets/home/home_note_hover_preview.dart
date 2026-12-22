import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../models/canvas_card_model.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../ink_models.dart';
import '../note_models.dart';
import '../svg_icon.dart';

/// Renderizador vetorial em miniatura dos traços e cartões de um NoteDocument.
/// Usado como preview interativo durante o hover do mouse.
class HomeNoteHoverPreview extends StatelessWidget {
  final NoteDocument note;
  final double width;
  final double height;
  final bool enableGlassWrapper;

  const HomeNoteHoverPreview({
    super.key,
    required this.note,
    this.width = 240,
    this.height = 140,
    this.enableGlassWrapper = true,
  });

  @override
  Widget build(BuildContext context) {
    final hasContent = note.strokes.isNotEmpty || note.cards.isNotEmpty;
    final isLight = MoscaroTokens.isLight;

    final content = Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isLight
            ? const Color(0x88F8FAFC)
            : const Color(0x550F131C),
        borderRadius: BorderRadius.circular(MoscaroTokens.radiusButton),
        border: Border.all(
          color: MoscaroTokens.auroraBlue.withValues(alpha: isLight ? 0.25 : 0.28),
          width: 1.0,
        ),
      ),
      child: RepaintBoundary(
        child: Stack(
          children: [
            // Fundo com Dot Grid minimalista (1 único drawRawPoints na GPU)
            Positioned.fill(
              child: CustomPaint(
                isComplex: true,
                willChange: false,
                painter: _PreviewGridPainter(
                  dotColor: isLight
                      ? const Color(0x200F172A)
                      : const Color(0x2500E1FF),
                ),
              ),
            ),

            if (hasContent)
              Positioned.fill(
                child: CustomPaint(
                  isComplex: true,
                  willChange: false,
                  painter: _CanvasContentMiniPainter(
                    noteId: note.id,
                    strokesVersion: note.strokesVersion,
                    updatedAtMs: note.updatedAt.millisecondsSinceEpoch,
                    strokes: note.strokes,
                    cards: note.cards,
                    isLight: isLight,
                  ),
                ),
              )
            else
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgIcon(
                    name: 'edit',
                    size: 24,
                    color: isLight
                        ? const Color(0x600F172A)
                        : const Color(0x6094A3B8),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Canvas em branco',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: isLight
                          ? const Color(0x700F172A)
                          : const Color(0x7094A3B8),
                    ),
                  ),
                ],
              ),
            ),

          // Tag de preview no topo
          Positioned(
            top: 6,
            right: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: (isLight ? Colors.white : Colors.black).withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isLight ? const Color(0x200F172A) : const Color(0x25FFFFFF),
                  width: 0.5,
                ),
              ),
              child: Text(
                'PREVIEW',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: MoscaroTokens.auroraBlue,
                ),
              ),
            ),
          ),
          ],
        ),
      ),
    );

    if (!enableGlassWrapper) return content;

    return content.moscaroV2(
      borderRadius: MoscaroTokens.radiusButton,
      blurSigma: 16.0,
      enableBlur: true,
      borderColor: MoscaroTokens.auroraBlue.withValues(alpha: 0.3),
    );
  }
}

/// Painter minimalista para a grade pontilhada no preview (1 único drawRawPoints na GPU)
class _PreviewGridPainter extends CustomPainter {
  final Color dotColor;

  _PreviewGridPainter({required this.dotColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    const spacing = 22.0;
    final cols = ((size.width - 8.0) / spacing).ceil().clamp(0, 200);
    final rows = ((size.height - 8.0) / spacing).ceil().clamp(0, 200);
    final coords = Float32List(cols * rows * 2);
    int idx = 0;
    for (int c = 0; c < cols; c++) {
      final x = 8.0 + c * spacing;
      for (int r = 0; r < rows; r++) {
        coords[idx++] = x;
        coords[idx++] = 8.0 + r * spacing;
      }
    }

    final paint = Paint()
      ..color = dotColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    canvas.drawRawPoints(ui.PointMode.points, coords, paint);
  }

  @override
  bool shouldRepaint(covariant _PreviewGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}

class _CachedMiniPicture {
  final int strokesVersion;
  final int strokeCount;
  final int cardCount;
  final int updatedAtMs;
  final bool isLight;
  final ui.Image image;

  const _CachedMiniPicture({
    required this.strokesVersion,
    required this.strokeCount,
    required this.cardCount,
    required this.updatedAtMs,
    required this.isLight,
    required this.image,
  });

  bool matches({
    required int strokesVersion,
    required int strokeCount,
    required int cardCount,
    required int updatedAtMs,
    required bool isLight,
  }) {
    return this.strokesVersion == strokesVersion &&
        this.strokeCount == strokeCount &&
        this.cardCount == cardCount &&
        this.updatedAtMs == updatedAtMs &&
        this.isLight == isLight;
  }
}

/// Painter que normaliza as coordenadas de strokes e cards e os desenha com escala ajustada,
/// mantendo cache em `ui.Picture` por nota/revisão para evitar recomputação no hover.
class _CanvasContentMiniPainter extends CustomPainter {
  static const int _maxCachedPictures = 40;
  static final Map<String, _CachedMiniPicture> _pictureCache = {};

  final String noteId;
  final int strokesVersion;
  final int updatedAtMs;
  final List<InkStroke> strokes;
  final List<CanvasCardModel> cards;
  final bool isLight;

  _CanvasContentMiniPainter({
    required this.noteId,
    required this.strokesVersion,
    required this.updatedAtMs,
    required this.strokes,
    required this.cards,
    required this.isLight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (strokes.isEmpty && cards.isEmpty) return;

    final existing = _pictureCache[noteId];
    if (existing != null &&
        existing.matches(
          strokesVersion: strokesVersion,
          strokeCount: strokes.length,
          cardCount: cards.length,
          updatedAtMs: updatedAtMs,
          isLight: isLight,
        )) {
      // Atualiza ordem LRU e desenha textura rasterizada (1 único quad na GPU)
      // sem nunca regenerar o ui.Image durante o morph/redimensionamento.
      _pictureCache.remove(noteId);
      _pictureCache[noteId] = existing;
      _drawFittedImage(canvas, existing.image, size);
      return;
    }

    // Calcula bounding box do conteúdo ANTES de rasterizar para gerar uma
    // textura na proporção exata da nota (zero letterbox duplo e nitidez máxima).
    final bounds = _computeContentBounds();
    if (bounds == null) return;

    final contentWidth = math.max(bounds.width, 60.0);
    final contentHeight = math.max(bounds.height, 60.0);
    final padWorld = math.max(contentWidth, contentHeight) * 0.025;
    final paddedBounds = Rect.fromLTRB(
      bounds.left - padWorld,
      bounds.top - padWorld,
      bounds.right + padWorld,
      bounds.bottom + padWorld,
    );

    const double maxSide = 1440.0;
    final aspect = paddedBounds.width / paddedBounds.height;
    final int imgW;
    final int imgH;
    if (aspect >= 1.0) {
      imgW = maxSide.round();
      imgH = (maxSide / aspect).round().clamp(32, maxSide.round());
    } else {
      imgH = maxSide.round();
      imgW = (maxSide * aspect).round().clamp(32, maxSide.round());
    }

    final recorder = ui.PictureRecorder();
    final recordCanvas = Canvas(recorder);
    _paintToCanvas(
      recordCanvas,
      Size(imgW.toDouble(), imgH.toDouble()),
      paddedBounds,
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(imgW, imgH);
    picture.dispose();

    if (existing != null) {
      _pictureCache.remove(noteId);
      existing.image.dispose();
    } else if (_pictureCache.length >= _maxCachedPictures) {
      final oldestKey = _pictureCache.keys.first;
      final evicted = _pictureCache.remove(oldestKey);
      evicted?.image.dispose();
    }

    _pictureCache[noteId] = _CachedMiniPicture(
      strokesVersion: strokesVersion,
      strokeCount: strokes.length,
      cardCount: cards.length,
      updatedAtMs: updatedAtMs,
      isLight: isLight,
      image: image,
    );

    _drawFittedImage(canvas, image, size);
  }

  void _drawFittedImage(Canvas canvas, ui.Image image, Size size) {
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    // Margem interna sutil (~2.5%) para evitar que traços encostem na borda.
    const double outerPad = 14.0;
    final innerSize = Size(
      math.max(1.0, size.width - outerPad * 2),
      math.max(1.0, size.height - outerPad * 2),
    );
    final fitted = applyBoxFit(BoxFit.contain, src.size, innerSize);
    final dst = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()
        ..filterQuality = FilterQuality.high
        ..isAntiAlias = true,
    );
  }

  Rect? _computeContentBounds() {
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = -double.infinity;
    double maxY = -double.infinity;

    for (final stroke in strokes) {
      for (final p in stroke.points) {
        final dx = p.point.dx;
        final dy = p.point.dy;
        if (dx < minX) minX = dx;
        if (dy < minY) minY = dy;
        if (dx > maxX) maxX = dx;
        if (dy > maxY) maxY = dy;
      }
    }

    for (final card in cards) {
      if (card.x < minX) minX = card.x;
      if (card.y < minY) minY = card.y;
      final right = card.x + card.width;
      final bottom = card.y + card.height;
      if (right > maxX) maxX = right;
      if (bottom > maxY) maxY = bottom;
    }

    if (minX == double.infinity || minY == double.infinity) return null;
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  void _paintToCanvas(Canvas canvas, Size size, Rect paddedBounds) {
    final scaleX = size.width / paddedBounds.width;
    final scaleY = size.height / paddedBounds.height;
    final scale = math.min(scaleX, scaleY);

    final renderedWidth = paddedBounds.width * scale;
    final renderedHeight = paddedBounds.height * scale;
    final offsetX = (size.width - renderedWidth) / 2 - (paddedBounds.left * scale);
    final offsetY = (size.height - renderedHeight) / 2 - (paddedBounds.top * scale);

    canvas.save();
    canvas.translate(offsetX, offsetY);
    canvas.scale(scale, scale);

    // Desenhar cards
    for (final card in cards) {
      final cardRect = Rect.fromLTWH(card.x, card.y, card.width, card.height);
      final rrect = RRect.fromRectAndRadius(cardRect, const Radius.circular(8.0));

      final cardBgPaint = Paint()
        ..color = (isLight ? const Color(0xEEFFFFFF) : const Color(0xE81E293B))
        ..style = PaintingStyle.fill;
      canvas.drawRRect(rrect, cardBgPaint);

      final cardBorderPaint = Paint()
        ..color = MoscaroTokens.auroraBlue.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 / scale;
      canvas.drawRRect(rrect, cardBorderPaint);

      // Linhas ilustrativas simulando texto dentro do card
      final textLinePaint = Paint()
        ..color = (isLight ? const Color(0x660F172A) : const Color(0x6694A3B8))
        ..style = PaintingStyle.fill;

      final lineCount = math.min(3, (card.height / 18).floor());
      for (int i = 0; i < lineCount; i++) {
        final lineY = card.y + 12.0 + (i * 12.0);
        final lineWidth = (card.width - 20.0) * (i == lineCount - 1 ? 0.6 : 0.85);
        if (lineY + 4 < card.y + card.height) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(card.x + 10.0, lineY, lineWidth, 4.0),
              const Radius.circular(2.0),
            ),
            textLinePaint,
          );
        }
      }
    }

    // Garante espessura mínima legível mesmo quando o conteúdo é muito amplo
    final minWorldStrokeWidth = 1.25 / math.max(scale, 0.001);

    // Desenhar strokes
    for (final stroke in strokes) {
      if (stroke.points.length < 2) continue;

      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = math.max(stroke.strokeWidth, minWorldStrokeWidth)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true;

      final path = Path();
      path.moveTo(stroke.points.first.point.dx, stroke.points.first.point.dy);

      for (int i = 1; i < stroke.points.length; i++) {
        final p0 = stroke.points[i - 1].point;
        final p1 = stroke.points[i].point;
        path.quadraticBezierTo(
          p0.dx,
          p0.dy,
          (p0.dx + p1.dx) / 2,
          (p0.dy + p1.dy) / 2,
        );
      }
      path.lineTo(stroke.points.last.point.dx, stroke.points.last.point.dy);
      canvas.drawPath(path, paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CanvasContentMiniPainter oldDelegate) {
    return oldDelegate.noteId != noteId ||
        oldDelegate.strokesVersion != strokesVersion ||
        oldDelegate.updatedAtMs != updatedAtMs ||
        oldDelegate.strokes.length != strokes.length ||
        oldDelegate.cards.length != cards.length ||
        oldDelegate.isLight != isLight;
  }
}
