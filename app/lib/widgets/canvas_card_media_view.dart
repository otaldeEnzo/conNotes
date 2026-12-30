import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../models/canvas_card_model.dart';
import '../services/sync/blob_cas_service.dart';
import '../services/sync/family_sync_controller.dart';
import 'svg_icon.dart';
import 'moscaro_liquid_button.dart';
import 'anchored_text_note_overlay.dart';
import 'card_anchored_strokes_painter.dart';
import 'ink_models.dart';
import 'canvas_layers.dart';

/// Renderizador Visual do Conteudo do Card de Midia (Imagens estaticas e GIFs).
/// Otimizado com cache de texturas sob demanda (ResizeImage / cacheWidth) para economizar VRAM.
class CanvasCardMediaView extends StatefulWidget {
  final CanvasCardModel card;
  final bool isSelected;
  final ValueChanged<CanvasCardModel> onUpdateCard;
  final double zoomScale;
  final List<InkStroke> Function(Set<String> ids)? getAttachedStrokes;
  final String activeTool;
  final void Function(List<InkStroke> finalStrokes, String cardId)? onSyncCardStrokes;

  const CanvasCardMediaView({
    super.key,
    required this.card,
    required this.isSelected,
    required this.onUpdateCard,
    this.zoomScale = 1.0,
    this.getAttachedStrokes,
    this.activeTool = 'pen',
    this.onSyncCardStrokes,
  });

  @override
  State<CanvasCardMediaView> createState() => _CanvasCardMediaViewState();
}

class _CanvasCardMediaViewState extends State<CanvasCardMediaView> {
  Uint8List? _cachedBytes;
  String? _lastDataUri;

  void _onCasDownloadProgressChanged() {
    if (!mounted) return;
    final casHash = widget.card.casBlobHash;
    if (casHash != null &&
        casHash.isNotEmpty &&
        _cachedBytes == null &&
        BlobCasService.instance.hasBlob(casHash)) {
      setState(() {
        _decodeMediaData();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    BlobCasService.instance.downloadProgressNotifier.addListener(_onCasDownloadProgressChanged);
    _decodeMediaData();
  }

  @override
  void dispose() {
    BlobCasService.instance.downloadProgressNotifier.removeListener(_onCasDownloadProgressChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CanvasCardMediaView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.card.mediaData != _lastDataUri ||
        oldWidget.card.casBlobHash != widget.card.casBlobHash) {
      _decodeMediaData();
    }
  }

  static final Map<String, Uint8List> _globalMediaCache = {};
  static final Map<String, ui.Image> _invertedImageCache = {};
  static final Set<String> _inFlightInvertKeys = {};
  String? _asyncLoadingKey;

  Future<void> _buildInvertedImageAsync(
    String cacheKey,
    Uint8List bytes,
    int targetWidth,
  ) async {
    if (_invertedImageCache.containsKey(cacheKey) ||
        _inFlightInvertKeys.contains(cacheKey)) {
      return;
    }
    _inFlightInvertKeys.add(cacheKey);
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetWidth,
      );
      final frame = await codec.getNextFrame();
      final srcImage = frame.image;
      final byteData = await srcImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final w = srcImage.width;
      final h = srcImage.height;
      srcImage.dispose();
      codec.dispose();
      if (byteData == null) return;

      final pixels = byteData.buffer.asUint8List();
      for (int i = 0; i < pixels.length; i += 4) {
        pixels[i] = 255 - pixels[i];
        pixels[i + 1] = 255 - pixels[i + 1];
        pixels[i + 2] = 255 - pixels[i + 2];
      }

      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        pixels,
        w,
        h,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      final inverted = await completer.future;

      _invertedImageCache.remove(cacheKey);
      _invertedImageCache[cacheKey] = inverted;
      if (_invertedImageCache.length > 32) {
        _invertedImageCache.remove(_invertedImageCache.keys.first);
      }
      if (mounted) {
        setState(() {});
      }
    } catch (_) {
      // Fallback para ColorFiltered permanece ativo se a decodificação falhar
    } finally {
      _inFlightInvertKeys.remove(cacheKey);
    }
  }

  void _cacheBytes(String cacheKey, Uint8List bytes) {
    _globalMediaCache.remove(cacheKey);
    _globalMediaCache[cacheKey] = bytes;
    if (_globalMediaCache.length > 32) {
      _globalMediaCache.remove(_globalMediaCache.keys.first);
    }
  }

  Future<void> _loadFileBytesAsync(File file, String cacheKey, String? expectedDataUri) async {
    _asyncLoadingKey = cacheKey;
    try {
      final bytes = await file.readAsBytes();
      if (!mounted || _lastDataUri != expectedDataUri || _asyncLoadingKey != cacheKey) {
        return;
      }
      _cacheBytes(cacheKey, bytes);
      setState(() {
        _cachedBytes = bytes;
      });
    } catch (_) {}
  }

  void _decodeMediaData() {
    final mediaData = widget.card.mediaData;
    _lastDataUri = mediaData;
    _asyncLoadingKey = null;
    if (mediaData == null || mediaData.isEmpty) {
      _cachedBytes = null;
      return;
    }

    final casHash = widget.card.casBlobHash;
    if (casHash != null && casHash.isNotEmpty) {
      final cacheKey = 'cas_$casHash';
      final cached = _globalMediaCache.remove(cacheKey);
      if (cached != null) {
        _globalMediaCache[cacheKey] = cached;
        _cachedBytes = cached;
        return;
      }
      final blobFile = BlobCasService.instance.getBlobFile(casHash);
      if (blobFile != null && blobFile.existsSync()) {
        _cachedBytes = null;
        _loadFileBytesAsync(blobFile, cacheKey, mediaData);
        return;
      } else {
        FamilySyncController.instance.requestMissingBlob(casHash, widget.card.id);
      }
    }

    if (mediaData.startsWith('cas://')) {
      final hash = mediaData.substring('cas://'.length);
      final cacheKey = 'cas_$hash';
      final cached = _globalMediaCache.remove(cacheKey);
      if (cached != null) {
        _globalMediaCache[cacheKey] = cached;
        _cachedBytes = cached;
        return;
      }
      final blobFile = BlobCasService.instance.getBlobFile(hash);
      if (blobFile != null && blobFile.existsSync()) {
        _cachedBytes = null;
        _loadFileBytesAsync(blobFile, cacheKey, mediaData);
        return;
      } else {
        FamilySyncController.instance.requestMissingBlob(hash, widget.card.id);
        _cachedBytes = null;
        return;
      }
    }

    if (mediaData.trimLeft().startsWith('data:image/svg+xml')) {
      _cachedBytes = null;
      return;
    }

    if (!mediaData.startsWith('data:') && !mediaData.startsWith('http')) {
      final cacheKey = 'file_${mediaData.hashCode}_${mediaData.length}';
      final cached = _globalMediaCache.remove(cacheKey);
      if (cached != null) {
        _globalMediaCache[cacheKey] = cached;
        _cachedBytes = cached;
        return;
      }
      final file = File(mediaData);
      if (file.existsSync()) {
        _cachedBytes = null;
        _loadFileBytesAsync(file, cacheKey, mediaData);
        return;
      }
    }

    if (mediaData.startsWith('data:')) {
      final commaIndex = mediaData.indexOf(',');
      if (commaIndex != -1) {
        final b64 = mediaData.substring(commaIndex + 1);
        final cacheKey = '${widget.card.id}_${b64.length}_${b64.hashCode}';
        if (_globalMediaCache.containsKey(cacheKey)) {
          final bytes = _globalMediaCache.remove(cacheKey)!;
          _globalMediaCache[cacheKey] = bytes;
          _cachedBytes = bytes;
          return;
        }

        try {
          _cachedBytes = base64Decode(b64);
          _cacheBytes(cacheKey, _cachedBytes!);
        } catch (e) {
          debugPrint('[CanvasCardMediaView] Erro ao decodificar Base64: $e');
          _cachedBytes = null;
        }
      }
    }
  }



  static const ColorFilter _invertLuminanceFilter = ColorFilter.matrix(<double>[
    -1, 0, 0, 0, 255,
    0, -1, 0, 0, 255,
    0, 0, -1, 0, 255,
    0, 0, 0, 1, 0,
  ]);

  String _extractCleanSvg(String rawMedia) {
    String clean = rawMedia.trim();
    if (clean.startsWith('data:image/svg+xml')) {
      final commaIdx = clean.indexOf(',');
      if (commaIdx != -1) {
        final header = clean.substring(0, commaIdx).toLowerCase();
        final payload = clean.substring(commaIdx + 1);
        try {
          if (header.contains('base64')) {
            clean = utf8.decode(base64Decode(payload));
          } else {
            clean = Uri.decodeFull(payload);
          }
        } catch (_) {}
      }
    }

    final svgBlockMatch = RegExp(r'<svg[\s\S]*?<\/svg>', caseSensitive: false).firstMatch(clean);
    if (svgBlockMatch != null) {
      clean = svgBlockMatch.group(0)!.trim();
    } else {
      if (clean.startsWith('```svg')) {
        clean = clean.substring(6);
      } else if (clean.startsWith('```xml')) {
        clean = clean.substring(6);
      } else if (clean.startsWith('```')) {
        clean = clean.substring(3);
      }
      if (clean.endsWith('```')) {
        clean = clean.substring(0, clean.length - 3);
      }
      clean = clean.trim();
    }

    // Garante viewBox explícito caso o SVG só possua width/height numéricos
    final openTagMatch = RegExp(r'<svg\b([^>]*)>', caseSensitive: false).firstMatch(clean);
    if (openTagMatch != null) {
      final attrs = openTagMatch.group(1)!;
      if (!RegExp(r'\bviewBox\s*=', caseSensitive: false).hasMatch(attrs)) {
        final wMatch = RegExp(r'''\bwidth\s*=\s*["']\s*([\d.]+)(?:px|pt)?\s*["']''', caseSensitive: false).firstMatch(attrs);
        final hMatch = RegExp(r'''\bheight\s*=\s*["']\s*([\d.]+)(?:px|pt)?\s*["']''', caseSensitive: false).firstMatch(attrs);
        final w = wMatch != null ? double.tryParse(wMatch.group(1)!) : null;
        final h = hMatch != null ? double.tryParse(hMatch.group(1)!) : null;
        if (w != null && h != null && w > 0 && h > 0) {
          clean = clean.replaceFirstMapped(
            RegExp(r'<svg\b', caseSensitive: false),
            (m) => '${m.group(0)} viewBox="0 0 $w $h"',
          );
        }
      }
    }

    return clean;
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;

    final mediaData = widget.card.mediaData;
    final trimmedMedia = mediaData?.trim() ?? '';
    final isSvg = trimmedMedia.isNotEmpty &&
        (trimmedMedia.startsWith('<svg') ||
            trimmedMedia.startsWith('```svg') ||
            trimmedMedia.startsWith('data:image/svg+xml') ||
            (trimmedMedia.contains('<svg') && trimmedMedia.contains('</svg>')) ||
            trimmedMedia.toLowerCase().endsWith('.svg'));

    Widget imageContent;
    if (isSvg) {
      final cleanSvg = _extractCleanSvg(trimmedMedia);

      Widget svgWidget = SizedBox.expand(
        child: SvgPicture.string(
          cleanSvg,
          width: double.infinity,
          height: double.infinity,
          fit: BoxFit.fill,
          placeholderBuilder: (_) => _buildPlaceholder('Carregando SVG...'),
        ),
      );

      if (card.invertLuminance) {
        svgWidget = ColorFiltered(
          colorFilter: _invertLuminanceFilter,
          child: svgWidget,
        );
      }

      if (card.imageRotationQuarterTurns != 0) {
        svgWidget = RotatedBox(
          quarterTurns: card.imageRotationQuarterTurns,
          child: svgWidget,
        );
      }

      if (card.isFlippedHorizontal || card.isFlippedVertical) {
        svgWidget = Transform.scale(
          scaleX: card.isFlippedHorizontal ? -1.0 : 1.0,
          scaleY: card.isFlippedVertical ? -1.0 : 1.0,
          child: svgWidget,
        );
      }

      imageContent = RepaintBoundary(
        child: svgWidget,
      );
    } else if (_cachedBytes != null) {
      final int targetW = (card.width * 2.0).round().clamp(256, 2048);
      final String invKey =
          'inv:${card.casBlobHash ?? card.id}:${_cachedBytes!.length}:$targetW';
      final ui.Image? preInverted =
          card.invertLuminance ? _invertedImageCache[invKey] : null;

      Widget img;
      if (card.invertLuminance && preInverted != null) {
        // Textura já invertida em memória: ZERO ColorFilterLayer / saveLayer na GPU!
        img = SizedBox.expand(
          child: RawImage(
            image: preInverted,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
          ),
        );
      } else {
        if (card.invertLuminance) {
          _buildInvertedImageAsync(invKey, _cachedBytes!, targetW);
        }
        img = SizedBox.expand(
          child: Image.memory(
            _cachedBytes!,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.fill,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            cacheWidth: targetW,
            errorBuilder: (context, error, stackTrace) {
              return _buildPlaceholder(
                'Erro ao carregar midia',
                isError: true,
              );
            },
          ),
        );
        if (card.invertLuminance) {
          img = ColorFiltered(
            colorFilter: _invertLuminanceFilter,
            child: img,
          );
        }
      }

      if (card.imageRotationQuarterTurns != 0) {
        img = RotatedBox(
          quarterTurns: card.imageRotationQuarterTurns,
          child: img,
        );
      }

      if (card.isFlippedHorizontal || card.isFlippedVertical) {
        img = Transform.scale(
          scaleX: card.isFlippedHorizontal ? -1.0 : 1.0,
          scaleY: card.isFlippedVertical ? -1.0 : 1.0,
          child: img,
        );
      }

      imageContent = RepaintBoundary(
        child: img,
      );
    } else {
      final missingCasHash = card.casBlobHash;
      final isMissingSyncedBlob = missingCasHash != null &&
          missingCasHash.isNotEmpty &&
          !BlobCasService.instance.hasBlob(missingCasHash);
      imageContent = _buildPlaceholder(
        isMissingSyncedBlob ? 'Anexo aguardando download' : 'Nenhuma midia carregada',
        casHashToDownload: isMissingSyncedBlob ? missingCasHash : null,
      );
    }

    final attachedStrokes = widget.getAttachedStrokes != null && card.attachedStrokeIds.isNotEmpty
        ? widget.getAttachedStrokes!(card.attachedStrokeIds.toSet())
        : <InkStroke>[];

    Widget finalContent = imageContent;
    if (attachedStrokes.isNotEmpty || card.anchoredTextNotes.isNotEmpty) {
      finalContent = Stack(
        fit: StackFit.expand,
        children: [
          imageContent,
          if (attachedStrokes.isNotEmpty)
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: CardAnchoredStrokesPainter(
                    strokes: attachedStrokes,
                    cardX: card.x,
                    cardY: card.y,
                    baseWidth: card.width,
                    baseHeight: card.height,
                    quarterTurns: card.imageRotationQuarterTurns,
                    flipH: card.isFlippedHorizontal,
                    flipV: card.isFlippedVertical,
                    headerOffset: CanvasCardModel.mediaHeaderHeight,
                  ),
                ),
              ),
            ),
          if (card.anchoredTextNotes.isNotEmpty && widget.onUpdateCard != null)
            AnchoredTextNoteOverlay(
              notes: card.anchoredTextNotes,
              onUpdateNote: (updated) {
                final next = card.anchoredTextNotes
                    .map((n) => n.id == updated.id ? updated : n)
                    .toList();
                widget.onUpdateCard!(card.copyWith(anchoredTextNotes: next));
              },
              onDeleteNote: (noteId) {
                final next = card.anchoredTextNotes.where((n) => n.id != noteId).toList();
                widget.onUpdateCard!(card.copyWith(anchoredTextNotes: next));
              },
            ),
        ],
      );
    }

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(13.0)),
      child: SizedBox.expand(
        child: finalContent,
      ),
    );
  }

  Widget _buildPlaceholder(
    String message, {
    bool isError = false,
    String? casHashToDownload,
  }) {
    return Container(
      color: const Color(0xEB0E1018),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgIcon(
              name: isError ? 'close' : 'image',
              size: 32.0,
              color: isError ? const Color(0xFFFF5252) : const Color(0x6600E1FF),
            ),
            const SizedBox(height: 8.0),
            Text(
              message,
              style: TextStyle(
                color: isError ? const Color(0xFFFF5252) : const Color(0x80FFFFFF),
                fontSize: 12.0,
              ),
            ),
            if (casHashToDownload != null && casHashToDownload.isNotEmpty) ...[
              const SizedBox(height: 10.0),
              MoscaroLiquidButton(
                iconName: 'sync',
                label: 'Baixar agora',
                iconSize: 13,
                fontSize: 11,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                onPressed: () {
                  FamilySyncController.instance.requestMissingBlob(
                    casHashToDownload,
                    widget.card.id,
                    force: true,
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CardMediaStrokesPainter extends CustomPainter {
  final List<InkStroke> strokes;
  final double cardX;
  final double cardY;
  final double baseWidth;
  final double baseHeight;
  final Paint _reusablePaint = Paint();

  _CardMediaStrokesPainter({
    required this.strokes,
    required this.cardX,
    required this.cardY,
    required this.baseWidth,
    required this.baseHeight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (strokes.isEmpty) return;
    
    final actualBaseHeight = math.max(1.0, baseHeight - 28.0);
    final scaleX = (baseWidth > 0 && size.width > 0) ? (size.width / baseWidth) : 1.0;
    final scaleY = (actualBaseHeight > 0 && size.height > 0) ? (size.height / actualBaseHeight) : 1.0;

    canvas.save();
    if (scaleX != 1.0 || scaleY != 1.0) {
      canvas.scale(scaleX, scaleY);
    }
    // O corpo da imagem do card começa em cardY + 28.0 por conta do cabeçalho de 28px
    canvas.translate(-cardX, -(cardY + 28.0));

    // 1. Marca-textos primeiro
    for (final s in strokes) {
      if (s.toolType == InkToolType.highlighter) {
        StrokePictureCache.drawSingleStroke(canvas, s, _reusablePaint);
      }
    }

    // 2. Traços regulares
    for (final s in strokes) {
      if (s.toolType != InkToolType.highlighter) {
        StrokePictureCache.drawSingleStroke(canvas, s, _reusablePaint);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CardMediaStrokesPainter oldDelegate) {
    if (cardX != oldDelegate.cardX ||
        cardY != oldDelegate.cardY ||
        baseWidth != oldDelegate.baseWidth ||
        baseHeight != oldDelegate.baseHeight) {
      return true;
    }
    if (identical(strokes, oldDelegate.strokes)) {
      return false;
    }
    if (strokes.length != oldDelegate.strokes.length) {
      return true;
    }
    for (int i = 0; i < strokes.length; i++) {
      if (strokes[i].id != oldDelegate.strokes[i].id ||
          strokes[i].points.length != oldDelegate.strokes[i].points.length) {
        return true;
      }
    }
    return false;
  }
}
