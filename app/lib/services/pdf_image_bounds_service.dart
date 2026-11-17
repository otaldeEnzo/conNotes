import 'dart:ui';

/// Serviço de inspeção geométrica para regiões de figuras em páginas PDF.
/// Retorna apenas resultados previamente em cache na UI thread para evitar
/// chamadas FFI síncronas concorrentes ao worker isolate do PDFium/pdfrx.
class PdfImageBoundsService {
  PdfImageBoundsService._internal();

  static final PdfImageBoundsService instance = PdfImageBoundsService._internal();

  final Map<String, Map<int, List<Rect>>> _cache = {};

  /// Retorna as regiões (Rect em Flutter space) em cache da página sem tocar o PDFium na UI thread.
  List<Rect> getImageRectsForPageSync({
    required String pdfPath,
    required int pageNumber,
    required double nativePageWidth,
    required double nativePageHeight,
  }) {
    if (pdfPath.isEmpty || pageNumber < 1) return const [];
    return _cache[pdfPath]?[pageNumber] ?? const <Rect>[];
  }

  void clearCache() {
    _cache.clear();
  }
}
