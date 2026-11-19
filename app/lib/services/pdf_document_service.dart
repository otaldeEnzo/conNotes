import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';
import '../widgets/ink_models.dart';
import 'pdf_object_detection_service.dart';
import 'pdf_page_spatial_index.dart';

/// Singleton service managing pdfrx Pdfium document lifecycles, text fragment metrics,
/// caching, and high-resolution 300 DPI composite annotation export.
class PdfDocumentService {
  PdfDocumentService._internal();

  static PdfDocumentService _instance = PdfDocumentService._internal();

  /// Global singleton instance.
  static PdfDocumentService get instance => _instance;

  /// Visible for testing to allow stub/mock injection.
  @visibleForTesting
  static set instance(PdfDocumentService testInstance) => _instance = testInstance;

  static const int _maxCachedDocuments = 8;
  static const int _maxCachedPages = 48;
  final Map<String, PdfDocument> _documentCache = <String, PdfDocument>{};
  final Map<String, Future<PdfDocument>> _inFlightLoads = <String, Future<PdfDocument>>{};
  final Map<String, Map<int, PdfPageText>> _pageTextCache = <String, Map<int, PdfPageText>>{};
  final Map<String, Map<int, PdfPageSpatialIndex>> _spatialIndexCache = <String, Map<int, PdfPageSpatialIndex>>{};
  final List<(String, int)> _pageTextLru = <(String, int)>[];
  final List<(String, int)> _spatialIndexLru = <(String, int)>[];
  final Map<String, List<PdfOutlineNode>> _outlineCache = <String, List<PdfOutlineNode>>{};
  final Map<String, int> _activeDocRefCounts = <String, int>{};
  bool _isInitialized = false;

  void _touchPageLru<T>(
    List<(String, int)> lru,
    Map<String, Map<int, T>> cache,
    String filePath,
    int pageNumber,
  ) {
    lru.removeWhere((e) => e.$1 == filePath && e.$2 == pageNumber);
    lru.add((filePath, pageNumber));
    while (lru.length > _maxCachedPages) {
      final oldest = lru.removeAt(0);
      final map = cache[oldest.$1];
      map?.remove(oldest.$2);
      if (map != null && map.isEmpty) {
        cache.remove(oldest.$1);
      }
    }
  }

  /// Indicates whether pdfrx engine has been initialized.
  bool get isInitialized => _isInitialized;

  /// Current number of active cached documents.
  int get cachedDocumentCount => _documentCache.length;

  /// Bootstraps native pdfrx platform channels and Pdfium bindings.
  /// Idempotent: safe to invoke repeatedly.
  Future<void> initialize() async {
    if (_isInitialized) return;
    try {
      WidgetsFlutterBinding.ensureInitialized();
      if (Platform.isWindows) {
        const fontsDir = r'C:\Windows\Fonts';
        if (!Pdfrx.fontPaths.contains(fontsDir) && Directory(fontsDir).existsSync()) {
          Pdfrx.fontPaths.add(fontsDir);
        }
      }
    } catch (e) {
      debugPrint('PdfDocumentService.initialize warning: $e');
    }
    _isInitialized = true;
  }

  /// Opens and caches a PdfDocument from a local filesystem path with bounded LRU eviction
  /// and concurrent load deduplication.
  Future<PdfDocument> loadDocument(String filePath, {PdfPasswordProvider? passwordProvider}) async {
    await initialize();

    final cached = _documentCache.remove(filePath);
    if (cached != null) {
      // Re-insert at the end to maintain LRU order
      _documentCache[filePath] = cached;
      return cached;
    }

    final inFlight = _inFlightLoads[filePath];
    if (inFlight != null) {
      return inFlight;
    }

    final loadFuture = () async {
      try {
        _evictOldestIfNeeded();
        final doc = await PdfDocument.openFile(filePath, passwordProvider: passwordProvider);
        _documentCache[filePath] = doc;
        return doc;
      } finally {
        _inFlightLoads.remove(filePath);
      }
    }();

    _inFlightLoads[filePath] = loadFuture;
    return loadFuture;
  }

  void _evictOldestIfNeeded() {
    while (_documentCache.length >= _maxCachedDocuments) {
      String? keyToEvict;
      for (final key in _documentCache.keys) {
        if ((_activeDocRefCounts[key] ?? 0) <= 0) {
          keyToEvict = key;
          break;
        }
      }
      if (keyToEvict != null) {
        disposeDocument(keyToEvict);
      } else {
        break;
      }
    }
  }

  /// Retains a document path as actively mounted on the canvas to prevent LRU eviction.
  void retainActiveDocument(String filePath) {
    _activeDocRefCounts[filePath] = (_activeDocRefCounts[filePath] ?? 0) + 1;
  }

  /// Releases an active canvas document path.
  void releaseActiveDocument(String filePath) {
    final current = _activeDocRefCounts[filePath];
    if (current == null || current <= 1) {
      _activeDocRefCounts.remove(filePath);
    } else {
      _activeDocRefCounts[filePath] = current - 1;
    }
  }

  /// Spatial index caching accessors.
  PdfPageSpatialIndex? getCachedSpatialIndex(String filePath, int pageNumber) {
    final index = _spatialIndexCache[filePath]?[pageNumber];
    if (index != null) {
      _touchPageLru(_spatialIndexLru, _spatialIndexCache, filePath, pageNumber);
    }
    return index;
  }

  void cacheSpatialIndex(String filePath, int pageNumber, PdfPageSpatialIndex index) {
    _spatialIndexCache.putIfAbsent(filePath, () => <int, PdfPageSpatialIndex>{})[pageNumber] = index;
    _touchPageLru(_spatialIndexLru, _spatialIndexCache, filePath, pageNumber);
  }

  /// Asynchronously loads and caches the table of contents / outline hierarchy of the PDF.
  Future<List<PdfOutlineNode>> loadOutline(String filePath) async {
    final cached = _outlineCache[filePath];
    if (cached != null) {
      return cached;
    }

    try {
      final doc = await loadDocument(filePath);
      final outline = await doc.loadOutline();
      _outlineCache[filePath] = outline;
      return outline;
    } catch (e) {
      debugPrint('PdfDocumentService.loadOutline error on $filePath: $e');
      return const [];
    }
  }

  /// Asynchronously parses and caches text fragment metrics from a specific page.
  /// [pageNumber] is 1-based (1..pages.length).
  Future<PdfPageText?> loadPageText(String filePath, int pageNumber) async {
    final cachedPageMap = _pageTextCache[filePath];
    if (cachedPageMap != null && cachedPageMap.containsKey(pageNumber)) {
      _touchPageLru(_pageTextLru, _pageTextCache, filePath, pageNumber);
      return cachedPageMap[pageNumber];
    }

    try {
      final doc = await loadDocument(filePath);
      if (pageNumber < 1 || pageNumber > doc.pages.length) {
        return null;
      }

      final page = doc.pages[pageNumber - 1];
      final pageText = await page.loadText();
      _pageTextCache.putIfAbsent(filePath, () => <int, PdfPageText>{})[pageNumber] = pageText;
      _touchPageLru(_pageTextLru, _pageTextCache, filePath, pageNumber);
      return pageText;
    } catch (e) {
      debugPrint('PdfDocumentService.loadPageText error on $filePath page $pageNumber: $e');
      return null;
    }
  }

  /// Returns whether a given 1-based [pageNumber] is excluded from export.
  @visibleForTesting
  static bool shouldExcludePage(int pageNumber, Iterable<int> excludedPageIndices) {
    return excludedPageIndices.contains(pageNumber);
  }

  /// Retrieves ink strokes specifically for 1-based [pageNumber] without bleeding.
  @visibleForTesting
  static List<InkStroke> getStrokesForPage(
    int pageNumber,
    Map<int, List<InkStroke>> strokesPerPage,
  ) {
    return strokesPerPage[pageNumber] ?? const <InkStroke>[];
  }

  /// Exports an annotated PDF document by compositing high-resolution (300 DPI) base page
  /// bitmaps with user ink strokes into a flattened document via package:pdf.
  ///
  /// [originalPdfPath]: Local path to source PDF.
  /// [outputPath]: Destination path for the exported PDF.
  /// [strokesPerPage]: Map of page numbers (1-based) to page-local ink strokes.
  /// [cardWidth]: Display width of the card on canvas, used to scale stroke coordinates.
  /// [excludedPageIndices]: Page numbers (1-based) excluded from export (e.g. detached pages).
  Future<void> exportAnnotatedPdf({
    required String originalPdfPath,
    required String outputPath,
    required Map<int, List<InkStroke>> strokesPerPage,
    required double cardWidth,
    required List<int> excludedPageIndices,
  }) async {
    final doc = await loadDocument(originalPdfPath);
    final pdfDoc = pw.Document();

    const double targetDpi = 300.0;
    const double pdfPointsDpi = 72.0;
    const double dpiScale = targetDpi / pdfPointsDpi; // 4.166667

    final Set<int> excludedSet = excludedPageIndices.toSet();

    for (int pageNum = 1; pageNum <= doc.pages.length; pageNum++) {
      if (shouldExcludePage(pageNum, excludedSet)) {
        continue;
      }

      final page = doc.pages[pageNum - 1];
      final int targetPixelWidth = (page.width * dpiScale).round();
      final int targetPixelHeight = (page.height * dpiScale).round();

      // Render base page to raster bitmap
      final renderedPageImage = await page.render(
        fullWidth: targetPixelWidth.toDouble(),
        fullHeight: targetPixelHeight.toDouble(),
      );

      if (renderedPageImage == null) {
        continue;
      }

      final ui.Image baseUiImage;
      try {
        baseUiImage = await renderedPageImage.createImage();
      } finally {
        renderedPageImage.dispose();
      }

      try {
        final List<InkStroke> pageStrokes = getStrokesForPage(pageNum, strokesPerPage);

        final Uint8List pngBytes;

        if (pageStrokes.isEmpty) {
          final byteData = await baseUiImage.toByteData(format: ui.ImageByteFormat.png);
          if (byteData == null) {
            continue;
          }
          pngBytes = byteData.buffer.asUint8List();
        } else {
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(
            recorder,
            Rect.fromLTWH(0.0, 0.0, targetPixelWidth.toDouble(), targetPixelHeight.toDouble()),
          );

          // 1. Draw base page raster image
          canvas.drawImage(baseUiImage, Offset.zero, Paint());

          // 2. Scale transform from card display width to 300 DPI raster pixels
          final double strokeScale = cardWidth > 0.0 ? (targetPixelWidth / cardWidth) : dpiScale;
          canvas.save();
          canvas.scale(strokeScale, strokeScale);

          // 3. Paint each stroke
          for (final stroke in pageStrokes) {
            _paintStroke(canvas, stroke);
          }

          canvas.restore();

          final picture = recorder.endRecording();
          ui.Image? compositeUiImage;
          try {
            compositeUiImage = await picture.toImage(targetPixelWidth, targetPixelHeight);
            final byteData = await compositeUiImage.toByteData(format: ui.ImageByteFormat.png);
            if (byteData == null) {
              continue;
            }
            pngBytes = byteData.buffer.asUint8List();
          } finally {
            picture.dispose();
            compositeUiImage?.dispose();
          }
        }

        // 4. Append page to package:pdf document
        pdfDoc.addPage(
          pw.Page(
            pageFormat: pw_pdf.PdfPageFormat(page.width, page.height, marginAll: 0),
            build: (pw.Context context) {
              return pw.FullPage(
                ignoreMargins: true,
                child: pw.Image(
                  pw.MemoryImage(pngBytes),
                  fit: pw.BoxFit.fill,
                ),
              );
            },
          ),
        );
      } finally {
        baseUiImage.dispose();
      }
    }

    final pdfBytes = await pdfDoc.save();
    final outputFile = File(outputPath);
    await outputFile.parent.create(recursive: true);

    final tmpFile = File('$outputPath.tmp');
    await tmpFile.writeAsBytes(pdfBytes, flush: true);
    if (await tmpFile.exists() && (await tmpFile.length()) > 0) {
      try {
        await tmpFile.rename(outputPath);
      } on FileSystemException {
        await tmpFile.copy(outputPath);
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
    }
  }

  /// Paints a single InkStroke on a Canvas during export flattening.
  void _paintStroke(ui.Canvas canvas, InkStroke stroke) {
    if (stroke.points.isEmpty) return;

    final isHighlighter = stroke.toolType == InkToolType.highlighter;
    final strokeColor = isHighlighter ? stroke.color.withValues(alpha: 0.4) : stroke.color;

    final paint = Paint()
      ..color = strokeColor
      ..strokeWidth = stroke.strokeWidth
      ..strokeCap = isHighlighter ? StrokeCap.square : StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (stroke.points.length == 1) {
      final dotPaint = Paint()
        ..color = strokeColor
        ..style = PaintingStyle.fill;
      canvas.drawCircle(stroke.points.first.point, stroke.strokeWidth / 2.0, dotPaint);
      return;
    }

    final path = InkStroke.buildCatmullRomPath(stroke.points);
    canvas.drawPath(path, paint);
  }

  /// Disposes a specific cached document and releases native Pdfium resources.
  void disposeDocument(String filePath) {
    final doc = _documentCache.remove(filePath);
    _pageTextCache.remove(filePath);
    _spatialIndexCache.remove(filePath);
    _pageTextLru.removeWhere((e) => e.$1 == filePath);
    _spatialIndexLru.removeWhere((e) => e.$1 == filePath);
    _outlineCache.remove(filePath);
    _activeDocRefCounts.remove(filePath);
    PdfObjectDetectionService.instance.clearCache(filePath);
    if (doc != null) {
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (!_documentCache.containsValue(doc)) {
          try {
            doc.dispose();
          } catch (_) {}
        }
      });
    }
  }

  /// Disposes all cached documents and text fragments.
  void disposeAll() {
    for (final doc in _documentCache.values) {
      doc.dispose();
    }
    _documentCache.clear();
    _pageTextCache.clear();
    _spatialIndexCache.clear();
    _pageTextLru.clear();
    _spatialIndexLru.clear();
    _outlineCache.clear();
    _activeDocRefCounts.clear();
    PdfObjectDetectionService.instance.clearCache();
  }
}
