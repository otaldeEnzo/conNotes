import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/stem_ink_theme_adapter.dart';
import 'canvas_layers.dart';
import 'note_models.dart';
import 'selection_models.dart';

/// Gerenciador de Cache para o bloco de traços selecionados em movimento
class SelectedStrokesPictureCache {
  ui.Picture? _picture;
  Set<String>? _cachedIds;
  int? _cachedStrokesVersion;
  bool? _cachedIsLight;

  void update(NoteDocument note, Set<String> selectedIds) {
    final isLight = MoscaroTokens.isLight;
    final strokesVersion = note.strokesVersion;

    if (_cachedIds != null &&
        _cachedStrokesVersion == strokesVersion &&
        _cachedIsLight == isLight &&
        _cachedIds!.length == selectedIds.length &&
        _cachedIds!.containsAll(selectedIds) &&
        _picture != null) {
      return;
    }

    StrokePictureCache.safeDisposePicture(_picture);
    _picture = null;

    if (selectedIds.isEmpty) {
      _cachedIds = null;
      _cachedStrokesVersion = null;
      _cachedIsLight = null;
      return;
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final reusablePaint = Paint();

    for (final id in selectedIds) {
      final stroke = note.getStroke(id);
      if (stroke != null) {
        StrokePictureCache.drawSingleStroke(canvas, stroke, reusablePaint);
      }
    }

    _picture = recorder.endRecording();
    _cachedIds = Set<String>.from(selectedIds);
    _cachedStrokesVersion = strokesVersion;
    _cachedIsLight = isLight;
  }

  void draw(Canvas canvas) {
    if (_picture != null) {
      canvas.drawPicture(_picture!);
    }
  }

  void invalidate() {
    StrokePictureCache.safeDisposePicture(_picture);
    _picture = null;
    _cachedIds = null;
    _cachedStrokesVersion = null;
    _cachedIsLight = null;
  }

  void dispose() {
    StrokePictureCache.safeDisposePicture(_picture);
    _picture = null;
    _cachedIds = null;
    _cachedStrokesVersion = null;
    _cachedIsLight = null;
  }
}

/// Painter isolado de alta performance para desenhar o Overlay de Seleção
/// (Caixa delimitadora, Laço dinâmico, Traços em arraste e Alças Moscaro v2).
class SelectionOverlayPainter extends CustomPainter {
  final SelectionState? selectionState;
  final SelectionState Function()? getSelectionState;
  final NoteDocument note;
  final Offset panOffset;
  final double zoomScale;
  final ValueNotifier<Offset>? panNotifier;
  final ValueNotifier<double>? zoomNotifier;
  final ValueNotifier<int>? repaintNotifier;
  final SelectedStrokesPictureCache dragCache;

  final Paint _selectFillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _selectBorderPaint = Paint()..style = PaintingStyle.stroke;
  final Paint _glowPaint = Paint()..style = PaintingStyle.stroke;
  final Paint _boxBorderPaint = Paint()..style = PaintingStyle.stroke;
  final Paint _hudBgPaint = Paint()..style = PaintingStyle.fill;
  final Paint _hudBorderPaint = Paint()..style = PaintingStyle.stroke;
  final Path _dashPath = Path();

  SelectionOverlayPainter({
    this.selectionState,
    this.getSelectionState,
    required this.note,
    required this.panOffset,
    required this.zoomScale,
    this.panNotifier,
    this.zoomNotifier,
    this.repaintNotifier,
    required this.dragCache,
    Listenable? repaint,
  }) : super(repaint: repaint ?? repaintNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final activeState = getSelectionState != null ? getSelectionState!() : (selectionState ?? const SelectionState());
    final effPan = panNotifier?.value ?? panOffset;
    final effZoom = zoomNotifier?.value ?? zoomScale;

    canvas.save();
    canvas.translate(effPan.dx, effPan.dy);
    canvas.scale(effZoom);

    // 1. Desenhar a área de seleção em andamento (Retângulo ou Laço)
    if (activeState.isSelectingArea) {
      _drawLiveSelectionGlow(canvas, note, activeState, effZoom);
      if (activeState.type == SelectionType.rectangle &&
          activeState.startPoint != null &&
          activeState.currentPoint != null) {
        _drawSelectingRect(canvas, Rect.fromPoints(activeState.startPoint!, activeState.currentPoint!), effZoom);
      } else if (activeState.type == SelectionType.lasso && activeState.lassoPoints.length > 1) {
        _drawSelectingLasso(canvas, activeState.lassoPoints, effZoom);
      }
    }

    // 2. Se houver traços selecionados ou cards selecionados, desenhar a Bounding Box com 8 alças
    final hasSelectableItems = activeState.selectedStrokeIds.isNotEmpty || activeState.selectedCardIds.isNotEmpty;
    if (activeState.hasSelection && hasSelectableItems && activeState.bounds != null) {
      final bounds = activeState.bounds!;
      final dragOffset = activeState.dragOffset;
      final transformBounds = activeState.transformBounds;
      final isResizing = transformBounds != null &&
          activeState.activeHandle != SelectionHandleType.rotation &&
          activeState.activeHandle != SelectionHandleType.none;
      final activeBox = isResizing ? transformBounds : bounds.shift(dragOffset);
      final pivot = activeBox.center;
      final rotation = activeState.rotationAngle;

      // 2.1 Zero-Lag: Desenhar traços selecionados deslocados / rotacionados / escalados
      if (activeState.isDraggingSelection || activeState.isTransforming) {
        if (isResizing) {
          _drawResizedStrokesPreview(canvas, note, activeState.selectedStrokeIds, bounds, transformBounds);
        } else {
          canvas.save();
          canvas.translate(dragOffset.dx, dragOffset.dy);
          if (rotation != 0.0) {
            canvas.translate(bounds.center.dx, bounds.center.dy);
            canvas.rotate(rotation);
            canvas.translate(-bounds.center.dx, -bounds.center.dy);
          }

          dragCache.update(note, activeState.selectedStrokeIds);
          dragCache.draw(canvas);
          canvas.restore();
        }
      }

      // 2.2 Moldura da Bounding Box com 8 Alças e Alça Superior de Rotação
      _drawSelectionBox(
        canvas,
        activeBox,
        effZoom,
        rotation: isResizing ? 0.0 : rotation,
        pivot: pivot,
        activeHandle: activeState.activeHandle,
      );
    }

    canvas.restore();
  }

  void _drawLiveSelectionGlow(
    Canvas canvas,
    dynamic note,
    SelectionState activeState,
    double effZoom,
  ) {
    final bool isRect = activeState.type == SelectionType.rectangle &&
        activeState.startPoint != null &&
        activeState.currentPoint != null;
    final bool isLasso = activeState.type == SelectionType.lasso &&
        activeState.lassoPoints.length >= 3;
    if (!isRect && !isLasso) return;

    final Rect? rect = isRect
        ? Rect.fromPoints(activeState.startPoint!, activeState.currentPoint!)
        : null;
    final Rect? polyBounds = isLasso
        ? SelectionGeometry.computePolygonBounds(activeState.lassoPoints)
        : null;

    final glowPaint = Paint()
      ..color = const Color(0xFF00D2FF).withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5.0 / effZoom);

    for (final stroke in note.strokes) {
      if (stroke.points.length < 2) continue;
      final bool matched = isRect
          ? SelectionGeometry.isStrokeInRect(stroke, rect!)
          : SelectionGeometry.isStrokeInLasso(
              stroke,
              activeState.lassoPoints,
              precomputedBounds: polyBounds,
            );
      if (!matched) continue;

      glowPaint.strokeWidth = stroke.strokeWidth + 6.0 / effZoom;
      final path = Path()
        ..moveTo(
          stroke.points.first.point.dx + stroke.transform.dx,
          stroke.points.first.point.dy + stroke.transform.dy,
        );
      for (int i = 1; i < stroke.points.length; i++) {
        path.lineTo(
          stroke.points[i].point.dx + stroke.transform.dx,
          stroke.points[i].point.dy + stroke.transform.dy,
        );
      }
      canvas.drawPath(path, glowPaint);
    }
  }

  void _drawSelectingRect(Canvas canvas, Rect rect, double effZoom) {
    _selectFillPaint.color = MoscaroTokens.auroraBlue.withValues(alpha: 0.08);
    canvas.drawRect(rect, _selectFillPaint);

    _selectBorderPaint
      ..color = MoscaroTokens.auroraBlue
      ..strokeWidth = 1.5 / effZoom;

    _drawDashedRect(canvas, rect, _selectBorderPaint, effZoom);
  }

  void _drawSelectingLasso(Canvas canvas, List<Offset> points, double effZoom) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }

    _selectFillPaint.color = MoscaroTokens.auroraBlue.withValues(alpha: 0.06);
    canvas.drawPath(path, _selectFillPaint);

    _selectBorderPaint
      ..color = MoscaroTokens.auroraBlue
      ..strokeWidth = 1.5 / effZoom;

    _drawDashedPolyline(canvas, points, _selectBorderPaint, effZoom, fallbackPath: path);
  }

  static final Map<int, TextPainter> _degTextPainters = {};
  static double _degCachedZoom = 1.0;

  void _drawSelectionBox(
    Canvas canvas,
    Rect bounds,
    double effZoom, {
    double rotation = 0.0,
    Offset? pivot,
    SelectionHandleType activeHandle = SelectionHandleType.none,
  }) {
    final center = pivot ?? bounds.center;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (rotation != 0.0) canvas.rotate(rotation);
    canvas.translate(-center.dx, -center.dy);

    final inflated = bounds.inflate(6.0 / effZoom);
    final rrect = RRect.fromRectAndRadius(inflated, Radius.circular(8.0 / effZoom));

    // Halo Glow de Seleção Adaptado ao Tema Ativo
    final themeAccent = StemInkThemeAdapter.adaptStrokeColor(
      MoscaroTokens.auroraBlue,
      isLightTheme: MoscaroTokens.isLight,
    );
    _glowPaint
      ..color = themeAccent.withValues(alpha: MoscaroTokens.isLight ? 0.35 : 0.25)
      ..strokeWidth = 3.0 / effZoom
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6.0 / effZoom);
    canvas.drawRRect(rrect, _glowPaint);

    // Borda Neon Principal
    _boxBorderPaint
      ..color = themeAccent
      ..strokeWidth = 1.6 / effZoom;
    canvas.drawRRect(rrect, _boxBorderPaint);


    // HUD Moscaro de Graus em Rotação (Exibido no topo da seleção durante rotação ativa)
    if (rotation != 0.0 || activeHandle == SelectionHandleType.rotation) {
      final deg = ((rotation * 180.0 / math.pi) % 360.0).round();
      if (_degCachedZoom != effZoom) {
        _degTextPainters.clear();
        _degCachedZoom = effZoom;
      }
      final textPainter = _degTextPainters.putIfAbsent(deg, () {
        if (_degTextPainters.length >= 360) {
          _degTextPainters.remove(_degTextPainters.keys.first);
        }
        final textSpan = TextSpan(
          text: '$deg°',
          style: TextStyle(
            color: MoscaroTokens.auroraBlue,
            fontSize: 12.0 / effZoom,
            fontWeight: FontWeight.bold,
          ),
        );
        return TextPainter(
          text: textSpan,
          textDirection: TextDirection.ltr,
        )..layout();
      });

      final hudCenter = Offset(inflated.center.dx, inflated.top - (20.0 / effZoom));
      final hudRect = Rect.fromCenter(
        center: hudCenter,
        width: textPainter.width + 12.0 / effZoom,
        height: textPainter.height + 6.0 / effZoom,
      );

      _hudBgPaint.color = MoscaroTokens.backgroundSurface.withValues(alpha: 0.9);
      _hudBorderPaint
        ..color = MoscaroTokens.auroraBlue.withValues(alpha: 0.5)
        ..strokeWidth = 1.0 / effZoom;

      final hudRRect = RRect.fromRectAndRadius(hudRect, Radius.circular(6.0 / effZoom));
      canvas.drawRRect(hudRRect, _hudBgPaint);
      canvas.drawRRect(hudRRect, _hudBorderPaint);

      textPainter.paint(
        canvas,
        Offset(hudCenter.dx - textPainter.width / 2, hudCenter.dy - textPainter.height / 2),
      );
    }

    canvas.restore();
  }


  void _drawResizedStrokesPreview(
    Canvas canvas,
    NoteDocument note,
    Set<String> selectedIds,
    Rect bounds,
    Rect transformBounds,
  ) {
    if (bounds.width <= 0 || bounds.height <= 0) return;

    final double scaleX = transformBounds.width / bounds.width;
    final double scaleY = transformBounds.height / bounds.height;

    canvas.save();
    canvas.translate(transformBounds.left, transformBounds.top);
    canvas.scale(scaleX, scaleY);
    canvas.translate(-bounds.left, -bounds.top);

    dragCache.update(note, selectedIds);
    dragCache.draw(canvas);

    canvas.restore();
  }

  void _drawDashedRect(Canvas canvas, Rect rect, Paint paint, double effZoom) {
    final double dashWidth = 6.0 / effZoom;
    final double dashSpace = 4.0 / effZoom;
    final double step = dashWidth + dashSpace;

    // Fallback para linha sólida se houver excesso de dashes
    final perimeter = (rect.width + rect.height) * 2.0;
    if (perimeter / step > 300) {
      canvas.drawRect(rect, paint);
      return;
    }

    _dashPath.reset();
    _appendDashedLine(_dashPath, rect.topLeft, rect.topRight, dashWidth, dashSpace);
    _appendDashedLine(_dashPath, rect.topRight, rect.bottomRight, dashWidth, dashSpace);
    _appendDashedLine(_dashPath, rect.bottomRight, rect.bottomLeft, dashWidth, dashSpace);
    _appendDashedLine(_dashPath, rect.bottomLeft, rect.topLeft, dashWidth, dashSpace);
    canvas.drawPath(_dashPath, paint);
  }

  void _appendDashedLine(Path path, Offset start, Offset end, double dashWidth, double dashSpace) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final totalLen = math.sqrt(dx * dx + dy * dy);
    if (totalLen <= 0.0001) return;

    final ux = dx / totalLen;
    final uy = dy / totalLen;
    final step = dashWidth + dashSpace;
    double dist = 0.0;

    while (dist < totalLen) {
      final nextDist = math.min(dist + dashWidth, totalLen);
      path.moveTo(start.dx + ux * dist, start.dy + uy * dist);
      path.lineTo(start.dx + ux * nextDist, start.dy + uy * nextDist);
      dist += step;
    }
  }

  void _drawDashedPolyline(
    Canvas canvas,
    List<Offset> points,
    Paint paint,
    double effZoom, {
    Path? fallbackPath,
  }) {
    if (points.length < 2) return;
    final double dashWidth = 6.0 / effZoom;
    final double dashSpace = 4.0 / effZoom;

    double totalLen = 0.0;
    for (int i = 0; i < points.length - 1; i++) {
      totalLen += (points[i + 1] - points[i]).distance;
    }
    if (totalLen / (dashWidth + dashSpace) > 300) {
      if (fallbackPath != null) {
        canvas.drawPath(fallbackPath, paint);
      }
      return;
    }

    _dashPath.reset();
    bool drawing = true;
    double remaining = dashWidth;

    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final dx = p1.dx - p0.dx;
      final dy = p1.dy - p0.dy;
      final segLen = math.sqrt(dx * dx + dy * dy);
      if (segLen <= 0.0001) continue;

      final ux = dx / segLen;
      final uy = dy / segLen;
      double pos = 0.0;

      while (pos < segLen) {
        final advance = math.min(remaining, segLen - pos);
        if (drawing) {
          _dashPath.moveTo(p0.dx + ux * pos, p0.dy + uy * pos);
          _dashPath.lineTo(p0.dx + ux * (pos + advance), p0.dy + uy * (pos + advance));
        }
        pos += advance;
        remaining -= advance;
        if (remaining <= 0.0001) {
          drawing = !drawing;
          remaining = drawing ? dashWidth : dashSpace;
        }
      }
    }
    canvas.drawPath(_dashPath, paint);
  }

  @override
  bool shouldRepaint(covariant SelectionOverlayPainter oldDelegate) {
    return oldDelegate.panOffset != panOffset ||
           oldDelegate.zoomScale != zoomScale ||
           oldDelegate.panNotifier != panNotifier ||
           oldDelegate.zoomNotifier != zoomNotifier ||
           oldDelegate.selectionState != selectionState;
  }
}
