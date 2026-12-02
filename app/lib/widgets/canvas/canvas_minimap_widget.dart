import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/canvas_card_model.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../note_models.dart';
import '../svg_icon.dart';

/// Minimapa espacial retrátil do Canvas Infinito (estilo VS Code Minimap em 2D).
///
/// Exibe uma visão geral leve de cards, PDFs e traços da nota ativa com o
/// retângulo da câmera atual. Clicar ou arrastar move a câmera instantaneamente.
class CanvasMinimapWidget extends StatefulWidget {
  final NoteDocument? note;
  final ValueNotifier<Offset> panNotifier;
  final ValueNotifier<double> zoomNotifier;
  final ValueNotifier<int> committedStrokesNotifier;
  final ValueChanged<Offset> onJumpToWorldPoint;
  final VoidCallback onClose;
  final Size viewportSize;

  static const double mapWidth = 152.0;
  static const double _padding = 10.0;
  static const double _minReadableScale = 0.014;

  const CanvasMinimapWidget({
    super.key,
    required this.note,
    required this.panNotifier,
    required this.zoomNotifier,
    required this.committedStrokesNotifier,
    required this.onJumpToWorldPoint,
    required this.onClose,
    required this.viewportSize,
  });

  @override
  State<CanvasMinimapWidget> createState() => _CanvasMinimapWidgetState();
}

class _CanvasMinimapWidgetState extends State<CanvasMinimapWidget> {
  String? _hoveredLabel;
  Offset? _hoveredLocalPos;
  double _minimapZoom = 1.0;
  Offset _minimapManualOffset = Offset.zero;
  bool _isMiddlePanning = false;
  Offset? _lastMiddlePos;

  // Textura rasterizada GPU (ui.Image) com os cards e traços da nota:
  // gerada assincronamente apenas quando a nota/traços mudam (1 única drawImage O(1) por frame!).
  ui.Image? _cachedContentImage;
  String? _cachedNoteId;
  int _cachedStrokesVer = -1;
  int _cachedCardCount = -1;
  double? _cachedScale;
  Rect? _cachedContentBounds;
  bool? _cachedIsLight;
  bool _isBakingImage = false;
  int _bakeGeneration = 0;

  @override
  void dispose() {
    _bakeGeneration++;
    _cachedContentImage?.dispose();
    _cachedContentImage = null;
    super.dispose();
  }

  /// Calcula bounds ESTÁVEIS apenas a partir do conteúdo da nota (cards + strokes),
  /// sem depender do viewport atual — assim o pan/zoom nunca invalida a textura em cache.
  Rect _computeStableContentBounds(NoteDocument? doc) {
    Rect? bounds;
    if (doc != null) {
      for (final card in doc.cards) {
        final r = Rect.fromLTWH(card.x, card.y, card.width, card.height);
        bounds = bounds == null ? r : bounds.expandToInclude(r);
      }
      for (final stroke in doc.strokes) {
        final b = stroke.boundingBox;
        if (b != null && b.isFinite && !b.isEmpty) {
          bounds = bounds == null ? b : bounds.expandToInclude(b);
        }
      }
    }
    final base = (bounds ?? const Rect.fromLTWH(0, 0, 1600, 1000)).inflate(200.0);
    // Respeita o limite do 4º quadrante do canvas (x >= 0, y >= 0)
    return Rect.fromLTRB(
      math.max(0.0, base.left),
      math.max(0.0, base.top),
      math.max(1200.0, base.right),
      math.max(800.0, base.bottom),
    );
  }

  ({Rect worldBounds, double scale, Offset offset, double drawnW, double drawnH}) _computeTransform(
    NoteDocument? doc,
    Rect viewportWorld,
    Size mapSize,
  ) {
    final bounds = _computeStableContentBounds(doc);
    final usableW = math.max(1.0, mapSize.width - CanvasMinimapWidget._padding * 2);
    final usableH = math.max(1.0, mapSize.height - CanvasMinimapWidget._padding * 2);
    final scaleX = usableW / math.max(1.0, bounds.width);
    final scaleY = usableH / math.max(1.0, bounds.height);
    // Escala mínima legível (estilo VS Code) multiplicada pelo zoom próprio do minimapa
    final baseScale = math.min(scaleX, math.max(scaleY, CanvasMinimapWidget._minReadableScale));
    final scale = baseScale * _minimapZoom;
    final drawnW = bounds.width * scale;
    final drawnH = bounds.height * scale;

    double scrollX = 0.0;
    if (drawnW > usableW) {
      final maxScrollX = drawnW - usableW;
      final vpProgressX = ((viewportWorld.center.dx - bounds.left) / math.max(1.0, bounds.width))
          .clamp(0.0, 1.0);
      scrollX = vpProgressX * maxScrollX;
    }

    double scrollY = 0.0;
    if (drawnH > usableH) {
      final maxScrollY = drawnH - usableH;
      final vpProgress = ((viewportWorld.center.dy - bounds.top) / math.max(1.0, bounds.height))
          .clamp(0.0, 1.0);
      scrollY = vpProgress * maxScrollY;
    }

    final baseOffsetX = drawnW > usableW
        ? CanvasMinimapWidget._padding - scrollX
        : CanvasMinimapWidget._padding + (usableW - drawnW) / 2.0;
    final baseOffsetY = CanvasMinimapWidget._padding - scrollY;

    final rawX = baseOffsetX + _minimapManualOffset.dx;
    final rawY = baseOffsetY + _minimapManualOffset.dy;
    final minX = math.min(CanvasMinimapWidget._padding, usableW - drawnW + CanvasMinimapWidget._padding);
    final minY = math.min(CanvasMinimapWidget._padding, usableH - drawnH + CanvasMinimapWidget._padding);

    final offset = Offset(
      rawX.clamp(minX, CanvasMinimapWidget._padding),
      rawY.clamp(minY, CanvasMinimapWidget._padding),
    );
    return (
      worldBounds: bounds,
      scale: scale,
      offset: offset,
      drawnW: drawnW,
      drawnH: drawnH,
    );
  }

  Rect _currentViewportWorld() {
    final pan = widget.panNotifier.value;
    final zoom = widget.zoomNotifier.value.clamp(0.05, 10.0);
    final w = widget.viewportSize.width > 0 ? widget.viewportSize.width : 1280.0;
    final h = widget.viewportSize.height > 0 ? widget.viewportSize.height : 720.0;
    return Rect.fromLTWH(-pan.dx / zoom, -pan.dy / zoom, w / zoom, h / zoom);
  }

  void _handleLocalPointer(Offset localPos, Size mapSize) {
    final vp = _currentViewportWorld();
    final t = _computeTransform(widget.note, vp, mapSize);
    final worldX = t.worldBounds.left + (localPos.dx - t.offset.dx) / t.scale;
    final worldY = t.worldBounds.top + (localPos.dy - t.offset.dy) / t.scale;
    widget.onJumpToWorldPoint(Offset(worldX, worldY));
  }

  void _handleHover(Offset localPos, Size mapSize) {
    final doc = widget.note;
    if (doc == null || doc.cards.isEmpty) {
      if (_hoveredLabel != null) {
        setState(() {
          _hoveredLabel = null;
          _hoveredLocalPos = null;
        });
      }
      return;
    }
    final vp = _currentViewportWorld();
    final t = _computeTransform(doc, vp, mapSize);
    final wx = t.worldBounds.left + (localPos.dx - t.offset.dx) / t.scale;
    final wy = t.worldBounds.top + (localPos.dy - t.offset.dy) / t.scale;
    String? found;
    for (int i = doc.cards.length - 1; i >= 0; i--) {
      final c = doc.cards[i];
      if (wx >= c.x && wx <= c.x + c.width && wy >= c.y && wy <= c.y + c.height) {
        final rawTitle = c.title.trim();
        if (rawTitle.isNotEmpty) {
          found = rawTitle;
        } else if (c.cardType == CardType.pdf) {
          found = 'PDF Pág. ${c.currentPdfPage}';
        } else {
          found = 'Card';
        }
        break;
      }
    }
    if (found != _hoveredLabel || (found != null && _hoveredLocalPos != localPos)) {
      setState(() {
        _hoveredLabel = found;
        _hoveredLocalPos = found != null ? localPos : null;
      });
    }
  }

  ui.Image? _getOrScheduleContentImage(
    NoteDocument doc,
    Rect worldBounds,
    double scale,
    double drawnW,
    double drawnH,
    Color accent,
    bool isLight,
  ) {
    final strokesVer = widget.committedStrokesNotifier.value;
    final cardCount = doc.cards.length;
    final isUpToDate = _cachedContentImage != null &&
        _cachedNoteId == doc.id &&
        _cachedStrokesVer == strokesVer &&
        _cachedCardCount == cardCount &&
        _cachedContentBounds == worldBounds &&
        _cachedScale == scale &&
        _cachedIsLight == isLight;

    if (isUpToDate) {
      return _cachedContentImage;
    }

    if (!_isBakingImage) {
      _isBakingImage = true;
      final gen = ++_bakeGeneration;
      final imgW = drawnW.ceil().clamp(16, 512);
      final imgH = drawnH.ceil().clamp(16, 2048);
      final sx = imgW / math.max(1.0, worldBounds.width);
      final sy = imgH / math.max(1.0, worldBounds.height);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      Rect rectToImg(Rect wr) => Rect.fromLTWH(
            (wr.left - worldBounds.left) * sx,
            (wr.top - worldBounds.top) * sy,
            wr.width * sx,
            wr.height * sy,
          );

      final cardFill = Paint()
        ..color = (isLight ? Colors.black : Colors.white).withValues(alpha: 0.08);
      final cardBorder = Paint()
        ..color = (isLight ? Colors.black : Colors.white).withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8;
      final pdfFill = Paint()..color = accent.withValues(alpha: 0.14);

      for (final card in doc.cards) {
        final mr = rectToImg(Rect.fromLTWH(card.x, card.y, card.width, card.height));
        canvas.drawRRect(
          RRect.fromRectAndRadius(mr, const Radius.circular(2)),
          card.cardType == CardType.pdf ? pdfFill : cardFill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(mr, const Radius.circular(2)),
          cardBorder,
        );
      }

      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round;

      for (final stroke in doc.strokes) {
        final pts = stroke.points;
        if (pts.isEmpty) continue;
        strokePaint.color = stroke.color.withValues(
          alpha: stroke.color.a < 0.99 ? 0.5 : 0.85,
        );
        if (pts.length == 1) {
          final p = pts.first.point + stroke.transform;
          canvas.drawCircle(
            Offset((p.dx - worldBounds.left) * sx, (p.dy - worldBounds.top) * sy),
            0.9,
            strokePaint,
          );
          continue;
        }
        final step = math.max(1, (pts.length / 8).ceil());
        final path = Path();
        final p0 = pts.first.point + stroke.transform;
        path.moveTo((p0.dx - worldBounds.left) * sx, (p0.dy - worldBounds.top) * sy);
        for (int i = step; i < pts.length; i += step) {
          final p = pts[i].point + stroke.transform;
          path.lineTo((p.dx - worldBounds.left) * sx, (p.dy - worldBounds.top) * sy);
        }
        final pLast = pts.last.point + stroke.transform;
        path.lineTo((pLast.dx - worldBounds.left) * sx, (pLast.dy - worldBounds.top) * sy);
        canvas.drawPath(path, strokePaint);
      }

      final picture = recorder.endRecording();
      picture.toImage(imgW, imgH).then((baked) {
        picture.dispose();
        _isBakingImage = false;
        if (!mounted || gen != _bakeGeneration) {
          baked.dispose();
          return;
        }
        _cachedContentImage?.dispose();
        _cachedContentImage = baked;
        _cachedNoteId = doc.id;
        _cachedStrokesVer = strokesVer;
        _cachedCardCount = cardCount;
        _cachedContentBounds = worldBounds;
        _cachedScale = scale;
        _cachedIsLight = isLight;
        setState(() {});
      }).catchError((_) {
        picture.dispose();
        _isBakingImage = false;
      });
    }

    return _cachedContentImage;
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: MoscaroThemeController.instance,
        builder: (context, _) {
          final theme = MoscaroThemeController.instance.currentTheme;
          final accent = theme.accentPrimary;
          final textSecondary = MoscaroTokens.textSecondary;

          return SizedBox(
            width: CanvasMinimapWidget.mapWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cabeçalho compacto
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 6, 4),
                child: Row(
                  children: [
                    SvgIcon(name: 'layout', color: accent, size: 13),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Minimapa',
                        style: TextStyle(
                          color: MoscaroTokens.textPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onClose,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: SvgIcon(name: 'close', color: textSecondary, size: 12),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: MoscaroTokens.borderSubtle),
              // Área interativa do mapa preenchendo toda a altura disponível
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final mapSize = Size(
                      CanvasMinimapWidget.mapWidth,
                      math.max(120.0, constraints.maxHeight),
                    );
                    return MouseRegion(
                      onHover: (e) => _handleHover(e.localPosition, mapSize),
                      onExit: (_) {
                        if (_hoveredLabel != null) {
                          setState(() {
                            _hoveredLabel = null;
                            _hoveredLocalPos = null;
                          });
                        }
                      },
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (event) {
                          if ((event.buttons & kMiddleMouseButton) != 0) {
                            _isMiddlePanning = true;
                            _lastMiddlePos = event.localPosition;
                          }
                        },
                        onPointerMove: (event) {
                          if (_isMiddlePanning && _lastMiddlePos != null) {
                            final delta = event.localPosition - _lastMiddlePos!;
                            _lastMiddlePos = event.localPosition;
                            // Pan exclusivo dentro do minimapa (não move o canvas principal)
                            setState(() {
                              _minimapManualOffset += delta;
                            });
                          }
                        },
                        onPointerUp: (_) {
                          _isMiddlePanning = false;
                          _lastMiddlePos = null;
                        },
                        onPointerCancel: (_) {
                          _isMiddlePanning = false;
                          _lastMiddlePos = null;
                        },
                        onPointerSignal: (event) {
                          if (event is PointerScrollEvent) {
                            final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                                HardwareKeyboard.instance.isMetaPressed;
                            final isShift = HardwareKeyboard.instance.isShiftPressed;

                            if (isCtrl) {
                              final factor = event.scrollDelta.dy < 0 ? 1.15 : 0.87;
                              final nextZoom = (_minimapZoom * factor).clamp(0.5, 3.5);
                              if (nextZoom != _minimapZoom) {
                                // Zoom focalizado exatamente na posição do cursor dentro do minimapa
                                final vp = _currentViewportWorld();
                                final oldT = _computeTransform(widget.note, vp, mapSize);
                                final worldAtCursorX = oldT.worldBounds.left +
                                    (event.localPosition.dx - oldT.offset.dx) / oldT.scale;
                                final worldAtCursorY = oldT.worldBounds.top +
                                    (event.localPosition.dy - oldT.offset.dy) / oldT.scale;

                                final ratio = nextZoom / _minimapZoom;
                                final newScale = oldT.scale * ratio;
                                final desiredOffsetX = event.localPosition.dx -
                                    (worldAtCursorX - oldT.worldBounds.left) * newScale;
                                final desiredOffsetY = event.localPosition.dy -
                                    (worldAtCursorY - oldT.worldBounds.top) * newScale;

                                setState(() {
                                  _minimapZoom = nextZoom;
                                  final newT = _computeTransform(widget.note, vp, mapSize);
                                  _minimapManualOffset += Offset(
                                    desiredOffsetX - newT.offset.dx,
                                    desiredOffsetY - newT.offset.dy,
                                  );
                                });
                              }
                              return;
                            }

                            final currentPan = widget.panNotifier.value;
                            if (isShift && event.scrollDelta.dx == 0) {
                              final nextX = math.min(0.0, currentPan.dx - event.scrollDelta.dy * 1.4);
                              widget.panNotifier.value = Offset(nextX, currentPan.dy);
                            } else {
                              final nextY = math.min(0.0, currentPan.dy - event.scrollDelta.dy * 1.4);
                              final nextX = math.min(0.0, currentPan.dx - event.scrollDelta.dx * 1.4);
                              widget.panNotifier.value = Offset(nextX, nextY);
                            }
                          }
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) => _handleLocalPointer(d.localPosition, mapSize),
                              onPanStart: (d) => _handleLocalPointer(d.localPosition, mapSize),
                              onPanUpdate: (d) => _handleLocalPointer(d.localPosition, mapSize),
                              child: CustomPaint(
                                size: mapSize,
                                painter: _MinimapPainter(
                                  note: widget.note,
                                  panNotifier: widget.panNotifier,
                                  zoomNotifier: widget.zoomNotifier,
                                  committedStrokesNotifier: widget.committedStrokesNotifier,
                                  viewportSize: widget.viewportSize,
                                  accent: accent,
                                  isLight: MoscaroTokens.isLight,
                                  computeTransform: _computeTransform,
                                  currentViewportWorld: _currentViewportWorld,
                                  getOrScheduleContentImage: _getOrScheduleContentImage,
                                  imageRevision: _bakeGeneration,
                                ),
                              ),
                            ),
                            if (_hoveredLabel != null && _hoveredLocalPos != null)
                              Positioned(
                                left: 6,
                                right: 6,
                                top: (_hoveredLocalPos!.dy - 28).clamp(4.0, math.max(4.0, mapSize.height - 28.0)),
                                child: IgnorePointer(
                                  child: Text(
                                    _hoveredLabel!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: MoscaroTokens.textPrimary,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ).moscaroV2(
                                    borderRadius: 10,
                                    enableBlur: true,
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    borderColor: accent.withValues(alpha: 0.45),
                                    borderWidth: 1.0,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            ),
          ).moscaroV2(
            borderRadius: 14,
            enableBlur: true,
            padding: EdgeInsets.zero,
            borderColor: accent.withValues(alpha: 0.35),
            borderWidth: 1.0,
          );
        },
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  final NoteDocument? note;
  final ValueNotifier<Offset> panNotifier;
  final ValueNotifier<double> zoomNotifier;
  final ValueNotifier<int> committedStrokesNotifier;
  final Size viewportSize;
  final Color accent;
  final bool isLight;
  final ({Rect worldBounds, double scale, Offset offset, double drawnW, double drawnH}) Function(
    NoteDocument?,
    Rect,
    Size,
  ) computeTransform;
  final Rect Function() currentViewportWorld;
  final ui.Image? Function(
    NoteDocument,
    Rect,
    double,
    double,
    double,
    Color,
    bool,
  ) getOrScheduleContentImage;
  final int imageRevision;

  static final Paint _imagePaint = Paint()..filterQuality = FilterQuality.low;

  _MinimapPainter({
    required this.note,
    required this.panNotifier,
    required this.zoomNotifier,
    required this.committedStrokesNotifier,
    required this.viewportSize,
    required this.accent,
    required this.isLight,
    required this.computeTransform,
    required this.currentViewportWorld,
    required this.getOrScheduleContentImage,
    required this.imageRevision,
  }) : super(
          repaint: Listenable.merge([
            panNotifier,
            zoomNotifier,
            committedStrokesNotifier,
          ]),
        );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final vp = currentViewportWorld();
    final t = computeTransform(note, vp, size);

    final doc = note;
    if (doc != null) {
      final img = getOrScheduleContentImage(
        doc,
        t.worldBounds,
        t.scale,
        t.drawnW,
        t.drawnH,
        accent,
        isLight,
      );
      if (img != null) {
        final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
        final dst = Rect.fromLTWH(t.offset.dx, t.offset.dy, t.drawnW, t.drawnH);
        canvas.drawImageRect(img, src, dst, _imagePaint);
      }
    }

    final tl = Offset(
      t.offset.dx + (vp.left - t.worldBounds.left) * t.scale,
      t.offset.dy + (vp.top - t.worldBounds.top) * t.scale,
    );
    final vpMap = Rect.fromLTWH(tl.dx, tl.dy, vp.width * t.scale, vp.height * t.scale);
    canvas.drawRRect(
      RRect.fromRectAndRadius(vpMap, const Radius.circular(3)),
      Paint()..color = accent.withValues(alpha: 0.16),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(vpMap, const Radius.circular(3)),
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter oldDelegate) {
    return oldDelegate.note != note ||
        oldDelegate.accent != accent ||
        oldDelegate.isLight != isLight ||
        oldDelegate.viewportSize != viewportSize ||
        oldDelegate.imageRevision != imageRevision;
  }
}
