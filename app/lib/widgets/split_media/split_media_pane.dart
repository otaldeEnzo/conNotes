import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import '../../models/split_media_item_model.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../ink_models.dart';
import '../moscaro_liquid_button.dart';
import '../pdf_region_crop_overlay.dart';
import '../svg_icon.dart';
import 'split_media_ink_overlay.dart';

/// Painel polimórfico de mídia da Tela Dividida (PDF 1 página por vez, Imagem ou Vídeo/Áudio).
class SplitMediaPane extends StatefulWidget {
  final SplitMediaItemModel? media;
  final int currentPageIndex;
  final ValueChanged<int> onPageCountDetected;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<bool>? onLandscapeDetected;
  final VoidCallback onAddMedia;
  final bool isCropMode;
  final bool isAnnotateMediaMode;
  final bool invertMediaColors;
  final List<InkStroke> mediaStrokes;
  final bool isEraserActive;
  final Color activePenColor;
  final double activePenWidth;
  final VoidCallback? onMediaStrokesChanged;
  final ValueChanged<Uint8List>? onCropCompleted;
  final VoidCallback? onCancelCrop;

  const SplitMediaPane({
    super.key,
    required this.media,
    required this.currentPageIndex,
    required this.onPageCountDetected,
    required this.onPageChanged,
    this.onLandscapeDetected,
    required this.onAddMedia,
    this.isCropMode = false,
    this.isAnnotateMediaMode = false,
    this.invertMediaColors = false,
    this.mediaStrokes = const [],
    this.isEraserActive = false,
    this.activePenColor = const Color(0xFF00E1FF),
    this.activePenWidth = 2.5,
    this.onMediaStrokesChanged,
    this.onCropCompleted,
    this.onCancelCrop,
  });

  @override
  State<SplitMediaPane> createState() => SplitMediaPaneState();
}

class SplitMediaPaneState extends State<SplitMediaPane> {
  final GlobalKey _captureKey = GlobalKey();
  static final Map<String, PdfDocument> _pdfDocCache = {};
  final TransformationController _pdfTransformController =
      TransformationController();
  bool _isMiddlePanning = false;
  PdfDocument? _loadedPdfDoc;
  String? _loadedPdfPath;
  bool _isLoadingPdf = false;
  String? _pdfError;

  @override
  void initState() {
    super.initState();
    _syncPdfDocument();
  }

  @override
  void didUpdateWidget(covariant SplitMediaPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.media?.localPath != widget.media?.localPath ||
        oldWidget.media?.type != widget.media?.type) {
      _syncPdfDocument();
    }
  }

  @override
  void dispose() {
    _pdfTransformController.dispose();
    _disposePdf();
    super.dispose();
  }

  Future<void> _disposePdf() async {
    _loadedPdfDoc = null;
    _loadedPdfPath = null;
  }

  Future<void> _syncPdfDocument() async {
    final media = widget.media;
    if (media == null || media.type != SplitMediaType.pdf) {
      await _disposePdf();
      if (mounted) setState(() => _pdfError = null);
      return;
    }

    if (_loadedPdfPath == media.localPath && _loadedPdfDoc != null) {
      return;
    }

    final cached = _pdfDocCache[media.localPath];
    if (cached != null) {
      _loadedPdfDoc = cached;
      _loadedPdfPath = media.localPath;
      if (mounted) {
        setState(() {
          _isLoadingPdf = false;
          _pdfError = null;
        });
      }
      if (cached.pages.isNotEmpty) {
        final idx = widget.currentPageIndex.clamp(0, cached.pages.length - 1);
        final page = cached.pages[idx];
        widget.onLandscapeDetected?.call(page.width > page.height);
      }
      return;
    }

    await _disposePdf();
    if (!mounted) return;
    setState(() {
      _isLoadingPdf = true;
      _pdfError = null;
    });

    try {
      final file = File(media.localPath);
      if (!await file.exists()) {
        if (mounted) {
          setState(() {
            _isLoadingPdf = false;
            _pdfError = 'Arquivo PDF não encontrado: ${media.localPath}';
          });
        }
        return;
      }

      final doc = await PdfDocument.openFile(media.localPath);
      _pdfDocCache[media.localPath] = doc;
      if (!mounted) {
        return;
      }
      _loadedPdfDoc = doc;
      _loadedPdfPath = media.localPath;
      setState(() => _isLoadingPdf = false);
      if (doc.pages.length != media.totalPages) {
        widget.onPageCountDetected(doc.pages.length);
      }
      if (doc.pages.isNotEmpty) {
        final idx = widget.currentPageIndex.clamp(0, doc.pages.length - 1);
        final page = doc.pages[idx];
        widget.onLandscapeDetected?.call(page.width > page.height);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingPdf = false;
          _pdfError = 'Falha ao abrir PDF: $e';
        });
      }
    }
  }

  /// Captura o conteúdo visível do painel de mídia (ou uma região específica) como PNG.
  Future<Uint8List?> captureSnapshotPng({Rect? cropRect}) async {
    final boundary =
        _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    const pixelRatio = 2.0;
    final fullImage = await boundary.toImage(pixelRatio: pixelRatio);
    if (cropRect == null) {
      final byteData = await fullImage.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    }

    final srcRect = Rect.fromLTWH(
      cropRect.left * pixelRatio,
      cropRect.top * pixelRatio,
      cropRect.width * pixelRatio,
      cropRect.height * pixelRatio,
    );
    final dstRect = Rect.fromLTWH(0, 0, srcRect.width, srcRect.height);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, dstRect);
    canvas.drawImageRect(fullImage, srcRect, dstRect, ui.Paint());
    final picture = recorder.endRecording();
    final cropped = await picture.toImage(
      srcRect.width.round().clamp(1, 8192),
      srcRect.height.round().clamp(1, 8192),
    );
    final byteData = await cropped.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  Future<void> _handleRegionCrop(Rect rect) async {
    final bytes = await captureSnapshotPng(cropRect: rect);
    if (bytes != null && bytes.isNotEmpty) {
      widget.onCropCompleted?.call(bytes);
    }
    widget.onCancelCrop?.call();
  }

  Future<void> _openInSystemPlayer(String path) async {
    if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [path]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    if (media == null) {
      return _buildEmptyState();
    }

    final rawMediaContent = RepaintBoundary(
      key: _captureKey,
      child: Container(
        color: Colors.transparent,
        child: switch (media.type) {
          SplitMediaType.pdf => _buildPdfViewer(media),
          SplitMediaType.image => _buildImageViewer(media),
          SplitMediaType.video ||
          SplitMediaType.audio ||
          SplitMediaType.other =>
            _buildMediaCard(media),
        },
      ),
    );

    final mediaContent = widget.invertMediaColors
        ? ColorFiltered(
            colorFilter: const ColorFilter.matrix([
              -1, 0, 0, 0, 255,
              0, -1, 0, 0, 255,
              0, 0, -1, 0, 255,
              0, 0, 0, 1, 0,
            ]),
            child: rawMediaContent,
          )
        : rawMediaContent;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (media.type == SplitMediaType.pdf &&
            (event.buttons & kMiddleMouseButton) != 0) {
          setState(() => _isMiddlePanning = true);
        }
      },
      onPointerMove: (event) {
        if (media.type == SplitMediaType.pdf &&
            (_isMiddlePanning ||
                (event.buttons & kMiddleMouseButton) != 0)) {
          final matrix = _pdfTransformController.value.clone();
          final scale = matrix.getMaxScaleOnAxis();
          matrix.translate(event.delta.dx / scale, event.delta.dy / scale);
          _pdfTransformController.value = matrix;
        }
      },
      onPointerUp: (_) {
        if (_isMiddlePanning) {
          setState(() => _isMiddlePanning = false);
        }
      },
      onPointerCancel: (_) {
        if (_isMiddlePanning) {
          setState(() => _isMiddlePanning = false);
        }
      },
      onPointerSignal: (event) {
        if (media.type == SplitMediaType.pdf &&
            event is PointerScrollEvent &&
            HardwareKeyboard.instance.isControlPressed) {
          final factor = event.scrollDelta.dy < 0 ? 1.12 : 0.89;
          final currentScale =
              _pdfTransformController.value.getMaxScaleOnAxis();
          final nextScale = (currentScale * factor).clamp(0.5, 5.0);
          final appliedFactor = nextScale / currentScale;
          if ((appliedFactor - 1.0).abs() < 0.0001) return;

          final box = context.findRenderObject() as RenderBox?;
          final center = box != null && box.hasSize
              ? Offset(box.size.width / 2, box.size.height / 2)
              : event.localPosition;
          final focal = HardwareKeyboard.instance.isShiftPressed
              ? center
              : event.localPosition;

          final matrix = _pdfTransformController.value.clone();
          matrix.translate(focal.dx, focal.dy);
          matrix.scale(appliedFactor);
          matrix.translate(-focal.dx, -focal.dy);
          _pdfTransformController.value = matrix;
        }
      },
      child: Stack(
      fit: StackFit.expand,
      children: [
        mediaContent,
        if (widget.onMediaStrokesChanged != null)
          SplitMediaInkOverlay(
            strokes: widget.mediaStrokes,
            isAnnotateMode: widget.isAnnotateMediaMode,
            isEraserActive: widget.isEraserActive,
            activeColor: widget.activePenColor,
            activeStrokeWidth: widget.activePenWidth,
            onStrokesChanged: widget.onMediaStrokesChanged!,
          ),
        if (widget.isCropMode)
          LayoutBuilder(
            builder: (context, constraints) {
              return PdfRegionCropOverlay(
                pageWidth: constraints.maxWidth,
                pageHeight: constraints.maxHeight,
                onCropAsImage: _handleRegionCrop,
                onCropAsStemCard: _handleRegionCrop,
                onCancel: () => widget.onCancelCrop?.call(),
              );
            },
          ),
      ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgIcon(name: 'file', size: 36, color: accent),
            const SizedBox(height: 14),
            Text(
              'Nenhuma mídia selecionada',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: MoscaroTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Adicione PDFs, fotos ou vídeos para estudar ao lado do canvas.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: MoscaroTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            MoscaroLiquidButton(
              onPressed: widget.onAddMedia,
              isPrimary: true,
              iconName: 'plus',
              label: 'Adicionar Mídia',
            ),
          ],
        ),
      ),
    ).moscaroV2(
      borderRadius: 18,
      padding: EdgeInsets.zero,
    );
  }

  Widget _buildPdfViewer(SplitMediaItemModel media) {
    if (_isLoadingPdf) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_pdfError != null || _loadedPdfDoc == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _pdfError ?? 'PDF indisponível',
            textAlign: TextAlign.center,
            style: TextStyle(color: MoscaroTokens.textSecondary, fontSize: 12.5),
          ),
        ),
      );
    }

    final pageNumber =
        (widget.currentPageIndex + 1).clamp(1, _loadedPdfDoc!.pages.length);

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -300 && pageNumber < _loadedPdfDoc!.pages.length) {
          widget.onPageChanged(widget.currentPageIndex + 1);
        } else if (v > 300 && widget.currentPageIndex > 0) {
          widget.onPageChanged(widget.currentPageIndex - 1);
        }
      },
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if ((event.buttons & kMiddleMouseButton) != 0) {
                setState(() => _isMiddlePanning = true);
              }
            },
            onPointerMove: (event) {
              if (_isMiddlePanning ||
                  (event.buttons & kMiddleMouseButton) != 0) {
                final matrix = _pdfTransformController.value.clone();
                matrix.translate(event.delta.dx, event.delta.dy);
                _pdfTransformController.value = matrix;
              }
            },
            onPointerUp: (_) {
              if (_isMiddlePanning) {
                setState(() => _isMiddlePanning = false);
              }
            },
            onPointerCancel: (_) {
              if (_isMiddlePanning) {
                setState(() => _isMiddlePanning = false);
              }
            },
            onPointerSignal: (event) {
              if (event is PointerScrollEvent &&
                  HardwareKeyboard.instance.isControlPressed) {
                final factor = event.scrollDelta.dy < 0 ? 1.12 : 0.89;
                final currentScale =
                    _pdfTransformController.value.getMaxScaleOnAxis();
                final nextScale = (currentScale * factor).clamp(0.5, 5.0);
                final appliedFactor = nextScale / currentScale;
                if ((appliedFactor - 1.0).abs() < 0.0001) return;

                final focal = HardwareKeyboard.instance.isShiftPressed
                    ? Offset(
                        constraints.maxWidth / 2,
                        constraints.maxHeight / 2,
                      )
                    : event.localPosition;

                final matrix = _pdfTransformController.value.clone();
                matrix.translate(focal.dx, focal.dy);
                matrix.scale(appliedFactor);
                matrix.translate(-focal.dx, -focal.dy);
                _pdfTransformController.value = matrix;
              }
            },
            child: ValueListenableBuilder<Matrix4>(
              valueListenable: _pdfTransformController,
              builder: (context, matrix, child) => Transform(
                transform: matrix,
                child: child,
              ),
              child: SizedBox.expand(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 190),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.03, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: SizedBox.expand(
                    key: ValueKey('${media.id}_page_$pageNumber'),
                    child: PdfPageView(
                      document: _loadedPdfDoc,
                      pageNumber: pageNumber,
                      alignment: Alignment.center,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildImageViewer(SplitMediaItemModel media) {
    final file = File(media.localPath);
    if (!file.existsSync()) {
      return Center(
        child: Text(
          'Imagem não encontrada: ${media.localPath}',
          style: TextStyle(color: MoscaroTokens.textSecondary, fontSize: 12.5),
        ),
      );
    }
    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 5.0,
      child: Center(
        child: Image.file(
          file,
          fit: BoxFit.contain,
        ),
      ),
    );
  }

  Widget _buildMediaCard(SplitMediaItemModel media) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.14),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Center(
                child: SvgIcon(
                  name: media.type.svgIconName,
                  size: 26,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              media.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: MoscaroTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Arquivo ${media.type.name.toUpperCase()} local vinculado a este canvas.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: MoscaroTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            MoscaroLiquidButton(
              onPressed: () => _openInSystemPlayer(media.localPath),
              isPrimary: true,
              iconName: 'pill_expand',
              label: 'Abrir no Player do Sistema',
            ),
          ],
        ),
      ),
    );
  }
}
