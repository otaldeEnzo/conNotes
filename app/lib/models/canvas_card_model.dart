import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/table_markdown_parser.dart';
import 'card_annotation_models.dart';
import 'graph_models.dart';
import 'table_models.dart';

/// Variável global para rastrear se algum campo de texto (bloco, título, etc) está sendo editado.
/// Utilizada para impedir que atalhos globais (como Delete/Backspace) interfiram na digitação.
bool globalIsEditingText = false;

/// Tipo de Card no Canvas Infinito
enum CardType {
  textLatex,
  media,
  pdf,
  graph,
  table,
}

/// Modo de exibicao do documento PDF no card
enum PdfDisplayMode {
  continuous,
  singlePage,
  grid,
}

/// Modelo de Dados para Cards no Canvas Infinito (Texto, Markdown, LaTeX, Mermaid & Mídia).
class CanvasCardModel {
  static const double mediaHeaderHeight = 28.0;
  static const double textHeaderHeight = 36.0;

  /// Calcula o tamanho inicial em coordenadas do mundo para um card de mídia
  /// proporcional ao tamanho atual da janela (`viewportSize`) e ao zoom (`zoomScale`).
  static Size computeViewportMediaSize({
    required double aspectRatio,
    required double zoomScale,
    Size? viewportSize,
  }) {
    final double safeZoom = zoomScale > 0 ? zoomScale : 1.0;
    final double safeAspect = aspectRatio > 0 ? aspectRatio : 1.6;
    final double winW = viewportSize?.width ?? 1280.0;
    final double winH = viewportSize?.height ?? 800.0;

    double visualWidth = (winW * 0.42).clamp(380.0, 960.0);
    final double maxVisualHeight = (winH * 0.68).clamp(280.0, 820.0);
    final double visualContentHeight = visualWidth / safeAspect;
    if (visualContentHeight > maxVisualHeight) {
      visualWidth = (maxVisualHeight * safeAspect).clamp(260.0, 960.0);
    }

    final double worldWidth = (visualWidth / safeZoom).clamp(120.0, 3200.0);
    final double worldHeight = (worldWidth / safeAspect) + mediaHeaderHeight;
    return Size(worldWidth, worldHeight);
  }

  static final RegExp _latexBeginEnvRegex = RegExp(r'\\begin\{(?:aligned|gathered|matrix|bmatrix|pmatrix|cases)\}');
  static final RegExp _latexEndEnvRegex = RegExp(r'\\end\{(?:aligned|gathered|matrix|bmatrix|pmatrix|cases)\}');
  static final RegExp _latexLineSplitRegex = RegExp(r'\\\\|\n');
  static final RegExp _latexFracRegex = RegExp(r'\\(?:d?frac|cfrac)');
  static final RegExp _latexSqrtRegex = RegExp(r'\\sqrt');
  static final RegExp _latexBigOpRegex = RegExp(r'\\(?:iint|iiint|oint|int|sum|prod|bigcup|bigcap)');
  static final RegExp _inlineMarkdownCleanupRegex = RegExp(r'(\*\*|__|~~|`)');
  static final RegExp _svgViewBoxRegex = RegExp(
    r'''viewBox\s*=\s*["']\s*([-\d.]+)[,\s]+([-\d.]+)[,\s]+([-\d.]+)[,\s]+([-\d.]+)\s*["']''',
    caseSensitive: false,
  );

  /// Divide o conteúdo de markdown em blocos atômicos, respeitando o separador
  /// explícito `\n---\n` se presente, ou segmentando blocos estruturais de forma inteligente
  /// (blocos de código ```, SVGs, fórmulas LaTeX $$, callouts > [! e títulos #).
  static List<String> splitContentIntoBlocks(String rawContent) {
    if (rawContent.isEmpty) return [''];
    if (rawContent.contains('\n---\n')) {
      return rawContent.split('\n---\n');
    }

    final lines = rawContent.split('\n');
    final blocks = <String>[];
    final currentTextLines = <String>[];

    void flushCurrentText() {
      if (currentTextLines.isNotEmpty) {
        final joined = currentTextLines.join('\n').trim();
        if (joined.isNotEmpty) {
          blocks.add(joined);
        }
        currentTextLines.clear();
      }
    }

    int i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.startsWith('```')) {
        flushCurrentText();
        final codeLines = <String>[line];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) {
          codeLines.add(lines[i]);
          i++;
        }
        blocks.add(codeLines.join('\n').trim());
        continue;
      } else if (trimmed.startsWith('<svg') || trimmed.contains('<svg')) {
        flushCurrentText();
        final svgLines = <String>[line];
        if (!trimmed.contains('</svg>')) {
          i++;
          while (i < lines.length && !lines[i].contains('</svg>')) {
            svgLines.add(lines[i]);
            i++;
          }
          if (i < lines.length) {
            svgLines.add(lines[i]);
            i++;
          }
        } else {
          i++;
        }
        blocks.add(svgLines.join('\n').trim());
        continue;
      } else if (trimmed.startsWith(r'$$') && (trimmed.length == 2 || !trimmed.endsWith(r'$$'))) {
        flushCurrentText();
        final mathLines = <String>[line];
        i++;
        while (i < lines.length && !lines[i].trim().endsWith(r'$$')) {
          mathLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) {
          mathLines.add(lines[i]);
          i++;
        }
        blocks.add(mathLines.join('\n').trim());
        continue;
      } else if (trimmed.startsWith(r'$$') && trimmed.endsWith(r'$$') && trimmed.length > 2) {
        flushCurrentText();
        blocks.add(trimmed);
        i++;
        continue;
      } else if (trimmed.startsWith('> [!') || trimmed.startsWith('>[!')) {
        flushCurrentText();
        final calloutLines = <String>[line];
        i++;
        while (i < lines.length) {
          final nextTrim = lines[i].trim();
          if (nextTrim.startsWith('>')) {
            if (nextTrim.startsWith('> [!') || nextTrim.startsWith('>[!')) break;
            calloutLines.add(lines[i]);
            i++;
          } else if (nextTrim.isEmpty &&
              i + 1 < lines.length &&
              lines[i + 1].trim().startsWith('>') &&
              !lines[i + 1].trim().startsWith('> [!') &&
              !lines[i + 1].trim().startsWith('>[!')) {
            calloutLines.add('>');
            i++;
          } else {
            break;
          }
        }
        blocks.add(calloutLines.join('\n').trim());
        continue;
      } else if (trimmed.startsWith('# ') || trimmed.startsWith('## ') || trimmed.startsWith('### ') || trimmed.startsWith('#### ')) {
        flushCurrentText();
        blocks.add(trimmed);
        i++;
        continue;
      } else if (trimmed.startsWith('![') && trimmed.contains('](') && trimmed.endsWith(')')) {
        flushCurrentText();
        blocks.add(trimmed);
        i++;
        continue;
      } else if (TableMarkdownParser.isTableRowLine(trimmed) &&
          i + 1 < lines.length &&
          TableMarkdownParser.isTableSeparatorLine(lines[i + 1])) {
        flushCurrentText();
        final tableLines = <String>[line, lines[i + 1]];
        i += 2;
        while (i < lines.length && lines[i].trim().contains('|')) {
          tableLines.add(lines[i]);
          i++;
        }
        blocks.add(tableLines.join('\n').trim());
        continue;
      } else {
        currentTextLines.add(line);
        i++;
      }
    }

    flushCurrentText();

    return blocks.isEmpty ? [''] : blocks;
  }

  double? _cachedMinHeightValue;
  double? _lastCachedWidth;
  String? _lastCachedContent;
  double? _lastCachedFontSize;
  String? _lastCachedFontFamily;
  bool? _lastCachedIsCollapsed;
  bool? _lastCachedLockAspectRatio;
  double? _lastCachedOriginalAspectRatio;
  PdfDisplayMode? _lastCachedPdfDisplayMode;
  int? _lastCachedTotalPdfPages;
  int? _lastCachedExcludedCount;

  /// Altura mínima real medida via RenderBox do conteúdo renderizado (transiente).
  double? measuredContentMinHeight;
  double? measuredForWidth;
  String? measuredForContent;

  /// Indica se a altura do card de texto encolhe/expande automaticamente ao conteúdo medido (ex: cards gerados por IA ou auto-fit ativo).
  bool isAutoFitHeight;

  /// Indica se o usuário redimensionou manualmente a altura do card para ter folga extra.
  bool hasManualSizeOverride;

  /// Retorna o piso mínimo absoluto de largura para acomodar o conteúdo sem quebrar
  double calculateMinWidth() {
    if (cardType == CardType.pdf) return 200.0;
    if (cardType == CardType.media) return 160.0;
    if (cardType == CardType.graph) return 300.0;
    double minW = 280.0;
    final rawChunks = splitContentIntoBlocks(content);
    for (final chunk in rawChunks) {
      final trimmed = chunk.trim();
      if (TableMarkdownParser.isNativeTableBlock(trimmed)) {
        minW = math.max(minW, 380.0);
      } else if (trimmed.startsWith(r'$$')) {
        final texLen = trimmed.replaceAll(RegExp(r'\s+'), ' ').length;
        if (texLen > 80) {
          minW = math.max(minW, 340.0);
        } else if (texLen > 50) {
          minW = math.max(minW, 300.0);
        }
      }
    }
    return minW;
  }

  double get cachedMinHeight {
    final excludedLen = excludedPageIndices.length;
    if (_cachedMinHeightValue == null ||
        _lastCachedWidth != width ||
        _lastCachedContent != content ||
        _lastCachedFontSize != fontSize ||
        _lastCachedFontFamily != fontFamily ||
        _lastCachedIsCollapsed != isCollapsed ||
        _lastCachedLockAspectRatio != lockAspectRatio ||
        _lastCachedOriginalAspectRatio != originalAspectRatio ||
        _lastCachedPdfDisplayMode != pdfDisplayMode ||
        _lastCachedTotalPdfPages != totalPdfPages ||
        _lastCachedExcludedCount != excludedLen) {
      _lastCachedWidth = width;
      _lastCachedContent = content;
      _lastCachedFontSize = fontSize;
      _lastCachedFontFamily = fontFamily;
      _lastCachedIsCollapsed = isCollapsed;
      _lastCachedLockAspectRatio = lockAspectRatio;
      _lastCachedOriginalAspectRatio = originalAspectRatio;
      _lastCachedPdfDisplayMode = pdfDisplayMode;
      _lastCachedTotalPdfPages = totalPdfPages;
      _lastCachedExcludedCount = excludedLen;
      _cachedMinHeightValue = calculateMinHeight();
    }
    return _cachedMinHeightValue!;
  }

  final String id;
  final CardType cardType;
  String title;
  double x;
  double y;
  double width;
  double height;
  final double? _manualMinHeight;
  String content;
  String fontFamily;
  double fontSize;
  TextAlign textAlign;
  Color? textColor;
  Color? highlightColor;
  bool isPinned;
  bool isCollapsed;
  Color? customGlassColor;
  String? mediaData;
  double? originalAspectRatio;
  bool lockAspectRatio;
  BoxFit mediaFit;
  String? caption;
  bool invertLuminance;
  bool isDrawOverMode;
  final double rotation;
  int imageRotationQuarterTurns;
  bool isFlippedHorizontal;
  bool isFlippedVertical;
  final List<String> attachedStrokeIds;
  final List<AnchoredTextNote> anchoredTextNotes;
  final bool isProcessing;
  // Propriedades especificas de CardType.pdf
  String? pdfPath;
  PdfDisplayMode pdfDisplayMode;
  int currentPdfPage;
  int totalPdfPages;
  double pdfPageGap;
  bool isPdfLocked;
  bool isDetached;
  Map<int, List<String>> pageAttachedStrokeIds;
  List<int> excludedPageIndices;
  final List<int> bookmarkedPages;
  final Map<int, int> pageRotations;
  final List<int> pageOrder;
  String? sourceMasterCardId;
  String? sourceDocumentTitle;
  int? sourcePageNumber;
  String? sourceText;
  double? sourceBoundsX;
  double? sourceBoundsY;
  double? sourceBoundsWidth;
  double? sourceBoundsHeight;
  String? casBlobHash;
  GraphCardData? graphData;
  TableCardData? tableData;
  final DateTime createdAt;
  DateTime updatedAt;

  CanvasCardModel({
    required this.id,
    this.cardType = CardType.textLatex,
    this.title = 'Card STEM',
    required this.x,
    required this.y,
    this.width = 340.0,
    this.height = 200.0,
    double? minHeight,
    this.content = '',
    this.fontFamily = 'Inter',
    this.fontSize = 14.0,
    this.textAlign = TextAlign.left,
    this.textColor,
    this.highlightColor,
    this.isPinned = false,
    this.isCollapsed = false,
    this.isProcessing = false,
    this.customGlassColor,
    this.mediaData,
    this.originalAspectRatio,
    this.lockAspectRatio = true,
    this.mediaFit = BoxFit.contain,
    this.caption,
    this.invertLuminance = false,
    this.isDrawOverMode = false,
    this.rotation = 0.0,
    this.imageRotationQuarterTurns = 0,
    this.isFlippedHorizontal = false,
    this.isFlippedVertical = false,
    this.attachedStrokeIds = const [],
    this.anchoredTextNotes = const [],
    this.pdfPath,
    this.pdfDisplayMode = PdfDisplayMode.singlePage,
    this.currentPdfPage = 1,
    this.totalPdfPages = 1,
    this.pdfPageGap = 56.0,
    this.isPdfLocked = false,
    this.isDetached = false,
    this.isAutoFitHeight = false,
    this.hasManualSizeOverride = false,
    this.measuredContentMinHeight,
    this.measuredForWidth,
    this.measuredForContent,
    this.sourceMasterCardId,
    this.sourceDocumentTitle,
    this.sourcePageNumber,
    this.sourceText,
    this.sourceBoundsX,
    this.sourceBoundsY,
    this.sourceBoundsWidth,
    this.sourceBoundsHeight,
    this.casBlobHash,
    this.graphData,
    this.tableData,
    Map<int, List<String>>? pageAttachedStrokeIds,
    List<int>? excludedPageIndices,
    List<int>? bookmarkedPages,
    Map<int, int>? pageRotations,
    List<int>? pageOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : _manualMinHeight = minHeight,
        pageAttachedStrokeIds = pageAttachedStrokeIds ?? <int, List<String>>{},
        excludedPageIndices = excludedPageIndices ?? <int>[],
        bookmarkedPages = bookmarkedPages ?? <int>[],
        pageRotations = pageRotations ?? <int, int>{},
        pageOrder = pageOrder ?? <int>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// Alias de tipo de card
  CardType get type => cardType;

  /// Indica se o card e do tipo PDF
  bool get isPdf => cardType == CardType.pdf;

  /// Indica se o card e do tipo Grafico 2D/3D
  bool get isGraph => cardType == CardType.graph;

  /// Retorna os IDs de tracos vinculados a uma pagina especifica do PDF
  List<String> getStrokesForPage(int pageNumber) {
    return pageAttachedStrokeIds[pageNumber] ?? const [];
  }

  /// Retorna o conjunto consolidado de todos os IDs de tracos do card
  Set<String> get allAttachedStrokeIds {
    final ids = <String>{...attachedStrokeIds};
    for (final strokes in pageAttachedStrokeIds.values) {
      ids.addAll(strokes);
    }
    return ids;
  }

  /// Centro geométrico do card no espaço do canvas
  Offset get center => Offset(x + width / 2.0, y + height / 2.0);

  /// Retorna a altura mínima requerida para acomodar todo o conteúdo sem barras de rolagem
  double get minHeight => effectiveMinHeight;

  /// Retorna a altura mínima efetiva priorizando a medição real do RenderBox quando válida para a largura/conteúdo atuais.
  double get effectiveMinHeight {
    if (isCollapsed) return 36.0;
    if (cardType == CardType.textLatex &&
        measuredContentMinHeight != null &&
        measuredForWidth != null &&
        (measuredForWidth! - width).abs() <= 2.0 &&
        measuredForContent == content) {
      return measuredContentMinHeight!;
    }
    return cachedMinHeight;
  }

  /// Retorna a altura visual efetiva do card, garantindo que todo o conteúdo caiba
  double get effectiveHeight {
    if (isCollapsed) return 36.0;
    return math.max(height, effectiveMinHeight);
  }

  /// Retorna a área mínima (largura * altura mínima) requerida pelo conteúdo.
  double get minArea => width * effectiveMinHeight;

  /// Calcula a altura mínima necessária para que todo o conteúdo do card caiba
  /// perfeitamente sem gerar barras de rolagem (scroll) ou avisos de overflow.
  double calculateMinHeight() {
    if (isCollapsed) return 36.0;

    if (cardType == CardType.media) {
      return 100.0;
    }

    if (cardType == CardType.graph) {
      return 280.0;
    }

    if (cardType == CardType.pdf) {
      final double effectiveAspectRatio =
          (originalAspectRatio != null && originalAspectRatio! > 0)
              ? originalAspectRatio!
              : (1.0 / 1.4142); // Proporcao padrao A4 (0.7071)
      final double singlePageHeight = width / effectiveAspectRatio;

      final double headerH = (sourceMasterCardId == null || isDetached) ? 28.0 : 0.0;
      if (pdfDisplayMode == PdfDisplayMode.singlePage || sourceMasterCardId != null) {
        return math.max(100.0, singlePageHeight + headerH);
      }

      final int excludedCount = excludedPageIndices.toSet().length;
      final int activePages = math.max(1, totalPdfPages - excludedCount);

      if (pdfDisplayMode == PdfDisplayMode.grid) {
        final int rows = (activePages / 2.0).ceil();
        final double itemWidth = (width - pdfPageGap) / 2.0;
        final double itemHeight = itemWidth / effectiveAspectRatio;
        final double totalHeight = (rows * itemHeight) + (math.max(0, rows - 1) * pdfPageGap);
        return math.max(100.0, totalHeight + headerH);
      }

      final double totalGaps = (activePages - 1) * pdfPageGap;
      final double totalHeight = (activePages * singlePageHeight) + totalGaps;
      return math.max(100.0, totalHeight + headerH);
    }

    const headerHeight = textHeaderHeight;
    const paddingVertical = 20.0; // 8px topo + 8px base + 4px bordas
    final availableTextWidth = math.max(120.0, width - 38.0); // 14px outer + 4px inner + borda de cada lado

    if (content.trim().isEmpty) {
      final titleTp = TextPainter(
        text: TextSpan(
          text: 'Card STEM',
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: fontSize + 2.0,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: availableTextWidth);

      final descTp = TextPainter(
        text: TextSpan(
          text: 'Clique duas vezes para digitar texto, fórmulas LaTeX (\$E=mc^2\$), diagramas Mermaid ou "/" para comandos...',
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: fontSize,
            height: 1.4,
            fontStyle: FontStyle.italic,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: availableTextWidth);

      final placeholderHeight = headerHeight + 20.0 + titleTp.height + 6.0 + descTp.height + 16.0;
      return math.max(110.0, placeholderHeight);
    }

    final rawChunks = splitContentIntoBlocks(content);
    double contentHeight = 0.0;

    for (final chunk in rawChunks) {
      final trimmed = chunk.trim();
      if (trimmed.isEmpty && rawChunks.length > 1) continue;

      if (TableMarkdownParser.isNativeTableBlock(trimmed)) {
        final parsedTable = TableMarkdownParser.parse(trimmed);
        final tableFontSize = (fontSize * 0.88).clamp(10.0, 26.0);
        final tableH = parsedTable != null
            ? TableMarkdownParser.estimateHeight(parsedTable, fontSize: tableFontSize)
            : 140.0;
        contentHeight += tableH + 16.0;
      } else if (trimmed.startsWith('```mermaid')) {
        final lineCount = trimmed.split('\n').length;
        contentHeight += math.max(150.0, lineCount * 20.0) + 16.0;
      } else if (trimmed.startsWith('```svg') || trimmed.startsWith('<svg') || trimmed.contains('<svg')) {
        double svgBlockH = 210.0;
        final vbMatch = _svgViewBoxRegex.firstMatch(trimmed);
        if (vbMatch != null) {
          final vbW = double.tryParse(vbMatch.group(3) ?? '');
          final vbH = double.tryParse(vbMatch.group(4) ?? '');
          if (vbW != null && vbH != null && vbW > 0 && vbH > 0) {
            svgBlockH = (availableTextWidth / (vbW / vbH)).clamp(100.0, 520.0);
          }
        }
        contentHeight += svgBlockH + 12.0;
      } else if (trimmed.startsWith('![') && trimmed.contains('](') && trimmed.endsWith(')')) {
        final openParen = trimmed.indexOf('](');
        final uriPart = openParen != -1 ? trimmed.substring(openParen + 2, trimmed.length - 1).trim() : '';
        contentHeight += uriPart.isEmpty ? 84.0 : 220.0;
      } else if (trimmed.startsWith('```')) {
        final innerLines = math.max(1, trimmed.split('\n').length - 2);
        contentHeight += (innerLines * (fontSize * 1.42)) + 32.0;
      } else if (trimmed.startsWith(r'$$')) {
        // Bloco LaTeX: extrai linhas reais de fórmulas descartando delimitadores e ambientes
        final hasMatrix = trimmed.contains(r'\begin{matrix') ||
            trimmed.contains(r'\begin{pmatrix') ||
            trimmed.contains(r'\begin{bmatrix') ||
            trimmed.contains(r'\begin{cases');
        var cleanTex = trimmed.replaceAll(r'$$', '').trim();
        cleanTex = cleanTex
            .replaceAll(_latexBeginEnvRegex, '')
            .replaceAll(_latexEndEnvRegex, '');
        final lines = cleanTex
            .split(_latexLineSplitRegex)
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();

        double mathBlockH = 16.0;
        if (lines.isEmpty) {
          mathBlockH += 24.0;
        } else {
          for (final line in lines) {
            final fracCount = _latexFracRegex.allMatches(line).length;
            final sqrtCount = _latexSqrtRegex.allMatches(line).length;
            final hasBigOp = _latexBigOpRegex.hasMatch(line);
            if (fracCount >= 2) {
              mathBlockH += 52.0;
            } else if (fracCount == 1) {
              mathBlockH += 38.0;
            } else if (hasBigOp) {
              mathBlockH += 42.0;
            } else if (sqrtCount > 0) {
              mathBlockH += 28.0;
            } else {
              mathBlockH += hasMatrix ? 28.0 : 23.0;
            }
          }
        }
        contentHeight += mathBlockH + 12.0;
      } else if (trimmed.startsWith('> [!') || trimmed.startsWith('>[!')) {
        final lines = trimmed.split('\n');
        double calloutInner = 28.0; // Header do callout (ícone + título + padding interno)
        final calloutMaxWidth = math.max(80.0, availableTextWidth - 28.0);
        for (final l in lines) {
          final trimmedLine = l.trim();
          if (trimmedLine.startsWith('> [!') || trimmedLine.startsWith('>[!')) continue;
          final cleanLine = trimmedLine.startsWith('>') ? trimmedLine.substring(1).trim() : trimmedLine;
          if (cleanLine.isEmpty) {
            calloutInner += 6.0;
            continue;
          }
          final cleanPlain = cleanLine.replaceAll(_inlineMarkdownCleanupRegex, '');
          final hasTallInlineMath = cleanLine.contains(r'\frac') || cleanLine.contains(r'\dfrac') || cleanLine.contains(r'\sum') || cleanLine.contains(r'\int');
          final tp = TextPainter(
            text: TextSpan(
              text: cleanPlain,
              style: TextStyle(fontFamily: fontFamily, fontSize: fontSize * 0.95, height: 1.42),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: calloutMaxWidth);
          calloutInner += tp.height + (hasTallInlineMath ? 12.0 : 3.0);
        }
        contentHeight += calloutInner + 12.0;
      } else if (trimmed.startsWith('# ') || trimmed.startsWith('## ') || trimmed.startsWith('### ') || trimmed.startsWith('#### ')) {
        double headingFontSize = fontSize * 1.1;
        String headingText = trimmed;
        if (trimmed.startsWith('# ')) {
          headingFontSize = fontSize * 1.45;
          headingText = trimmed.substring(2).trim();
        } else if (trimmed.startsWith('## ')) {
          headingFontSize = fontSize * 1.28;
          headingText = trimmed.substring(3).trim();
        } else if (trimmed.startsWith('### ')) {
          headingFontSize = fontSize * 1.15;
          headingText = trimmed.substring(4).trim();
        } else if (trimmed.startsWith('#### ')) {
          headingFontSize = fontSize * 1.05;
          headingText = trimmed.substring(5).trim();
        }
        headingText = headingText.replaceAll(_inlineMarkdownCleanupRegex, '');
        final tp = TextPainter(
          text: TextSpan(
            text: headingText.isEmpty ? ' ' : headingText,
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: headingFontSize,
              fontWeight: FontWeight.bold,
              height: 1.35,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: availableTextWidth);
        contentHeight += tp.height + 12.0;
      } else {
        final lines = chunk.split('\n');
        double paragraphH = 0.0;
        for (final line in lines) {
          final trimmedLine = line.trim();
          if (trimmedLine.isEmpty) {
            paragraphH += fontSize * 0.55;
            continue;
          }
          double lineFontSize = fontSize;
          FontWeight lineWeight = FontWeight.normal;
          String measurableLine = line;
          if (trimmedLine.startsWith('# ')) {
            lineFontSize = fontSize * 1.45;
            lineWeight = FontWeight.bold;
            measurableLine = trimmedLine.substring(2);
          } else if (trimmedLine.startsWith('## ')) {
            lineFontSize = fontSize * 1.28;
            lineWeight = FontWeight.bold;
            measurableLine = trimmedLine.substring(3);
          } else if (trimmedLine.startsWith('### ')) {
            lineFontSize = fontSize * 1.15;
            lineWeight = FontWeight.bold;
            measurableLine = trimmedLine.substring(4);
          }
          measurableLine = measurableLine.replaceAll(_inlineMarkdownCleanupRegex, '');
          final hasTallInlineMath = trimmedLine.contains(r'\frac') || trimmedLine.contains(r'\dfrac');

          final tp = TextPainter(
            text: TextSpan(
              text: measurableLine.isEmpty ? ' ' : measurableLine,
              style: TextStyle(
                fontFamily: fontFamily,
                fontSize: lineFontSize,
                fontWeight: lineWeight,
                height: 1.45,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: availableTextWidth);

          paragraphH += tp.height + (hasTallInlineMath ? 10.0 : 0.0);
        }
        contentHeight += paragraphH + 12.0;
      }
    }

    final provenanceHeight = sourcePageNumber != null ? 38.0 : 0.0;
    final totalMin = headerHeight + paddingVertical + contentHeight + provenanceHeight;
    return math.max(88.0, totalMin);
  }

  /// Calcula a altura necessária durante a edição ativa de um bloco específico
  /// acomodando o campo de texto do editor no bloco ativo e o formato renderizado nos demais blocos.
  double calculateEditingMinHeight({
    required int editingBlockIndex,
    required String activeEditingText,
  }) {
    if (isCollapsed) return 36.0;

    const headerHeight = 36.0;
    const paddingVertical = 24.0;
    final availableTextWidth = math.max(40.0, width - 46.0);

    final rawChunks = splitContentIntoBlocks(content);
    double contentHeight = 0.0;
    final totalChunks = math.max(rawChunks.length, editingBlockIndex + 1);

    for (int i = 0; i < totalChunks; i++) {
      if (i == editingBlockIndex) {
        // Bloco em modo de edição ativo: mede o texto bruto no editor + padding do campo
        final text = activeEditingText;
        final tp = TextPainter(
          text: TextSpan(
            text: text.isEmpty ? ' ' : text,
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: fontSize,
              height: 1.35,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: math.max(40.0, availableTextWidth - 100.0));

        final fieldPadding = (math.max(6.0, fontSize * 0.22) * 2) + 16.0;
        contentHeight += math.max(48.0, tp.height + fieldPadding) + 12.0;
        continue;
      }

      final chunk = i < rawChunks.length ? rawChunks[i] : '';
      final trimmed = chunk.trim();
      if (trimmed.isEmpty && totalChunks > 1) continue;

      if (TableMarkdownParser.isNativeTableBlock(trimmed)) {
        final parsedTable = TableMarkdownParser.parse(trimmed);
        final tableFontSize = (fontSize * 0.88).clamp(10.0, 26.0);
        final tableH = parsedTable != null
            ? TableMarkdownParser.estimateHeight(parsedTable, fontSize: tableFontSize)
            : 140.0;
        contentHeight += tableH + 16.0;
      } else if (trimmed.startsWith('```mermaid')) {
        final lineCount = trimmed.split('\n').length;
        contentHeight += math.max(160.0, lineCount * 22.0) + 20.0;
      } else if (trimmed.startsWith('```svg') || (trimmed.startsWith('<svg') && trimmed.endsWith('</svg>'))) {
        contentHeight += 220.0;
      } else if (trimmed.startsWith('![') && trimmed.contains('](') && trimmed.endsWith(')')) {
        contentHeight += 240.0;
      } else if (trimmed.startsWith('```')) {
        final lineCount = trimmed.split('\n').length;
        contentHeight += (lineCount * (fontSize * 1.45)) + 40.0;
      } else if (trimmed.startsWith(r'$$')) {
        var cleanTex = trimmed.replaceAll(r'$$', '').trim();
        cleanTex = cleanTex
            .replaceAll(_latexBeginEnvRegex, '')
            .replaceAll(_latexEndEnvRegex, '');
        final lines = cleanTex
            .split(_latexLineSplitRegex)
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        double mathBlockH = 20.0;
        for (final line in lines) {
          final fracCount = _latexFracRegex.allMatches(line).length;
          final sqrtCount = _latexSqrtRegex.allMatches(line).length;
          final hasBigOp = _latexBigOpRegex.hasMatch(line);
          if (fracCount >= 2) {
            mathBlockH += 56.0;
          } else if (fracCount == 1) {
            mathBlockH += 40.0;
          } else if (hasBigOp) {
            mathBlockH += 44.0;
          } else if (sqrtCount > 0) {
            mathBlockH += 30.0;
          } else {
            mathBlockH += 24.0;
          }
        }
        contentHeight += mathBlockH + 6.0;
      } else if (trimmed.startsWith('> [!')) {
        final lines = trimmed.split('\n');
        double calloutInner = 30.0;
        for (final l in lines) {
          final trimmedLine = l.trim();
          if (trimmedLine.startsWith('> [!')) continue;
          final cleanLine = trimmedLine.startsWith('>') ? trimmedLine.substring(1).trim() : trimmedLine;
          if (cleanLine.isEmpty) continue;
          final tp = TextPainter(
            text: TextSpan(
              text: cleanLine,
              style: TextStyle(fontFamily: fontFamily, fontSize: fontSize * 0.95, height: 1.45),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: math.max(40.0, availableTextWidth - 32.0));
          calloutInner += tp.height + 4.0;
        }
        contentHeight += calloutInner + 10.0;
      } else {
        final lines = chunk.split('\n');
        for (final line in lines) {
          final trimmedLine = line.trim();
          double lineFontSize = fontSize;
          if (trimmedLine.startsWith('# ')) {
            lineFontSize = fontSize * 1.5;
          } else if (trimmedLine.startsWith('## ')) {
            lineFontSize = fontSize * 1.3;
          } else if (trimmedLine.startsWith('### ')) {
            lineFontSize = fontSize * 1.15;
          }

          final tp = TextPainter(
            text: TextSpan(
              text: line.isEmpty ? ' ' : line,
              style: TextStyle(
                fontFamily: fontFamily,
                fontSize: lineFontSize,
                height: 1.45,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: availableTextWidth);

          contentHeight += tp.height;
        }
        contentHeight += 12.0;
      }
    }

    final provenanceHeight = sourcePageNumber != null ? 44.0 : 0.0;
    final totalMin = headerHeight + paddingVertical + contentHeight + provenanceHeight;
    return math.max(90.0, totalMin);
  }

  /// Gira o conteúdo da imagem em múltiplos de 90° e inverte largura e altura
  /// mantendo rigorosamente o centro geométrico no mesmo ponto da tela/canvas.
  void rotateQuarterTurns(int delta) {
    imageRotationQuarterTurns = (imageRotationQuarterTurns + delta) % 4;
    if (imageRotationQuarterTurns < 0) {
      imageRotationQuarterTurns += 4;
    }

    if (delta % 2 != 0) {
      // Troca largura e altura (compensando o cabeçalho de mídia quando aplicável)
      final oldW = width;
      final oldH = height;
      final double newW;
      final double newH;
      if (cardType == CardType.media) {
        final oldBodyH = math.max(60.0, oldH - mediaHeaderHeight);
        newW = oldBodyH;
        newH = oldW + mediaHeaderHeight;
      } else {
        newW = oldH;
        newH = oldW;
      }

      // Deslocamento para manter o centro invariante
      x += (oldW - newW) / 2.0;
      y += (oldH - newH) / 2.0;
      width = newW;
      height = newH;

      if (originalAspectRatio != null && originalAspectRatio! > 0) {
        originalAspectRatio = 1.0 / originalAspectRatio!;
      }
    }
    updatedAt = DateTime.now();
  }

  /// Alterna o espelhamento horizontal da mídia
  void toggleFlipHorizontal() {
    isFlippedHorizontal = !isFlippedHorizontal;
    updatedAt = DateTime.now();
  }

  /// Alterna o espelhamento vertical da mídia
  void toggleFlipVertical() {
    isFlippedVertical = !isFlippedVertical;
    updatedAt = DateTime.now();
  }

  CanvasCardModel copyWith({
    String? id,
    CardType? cardType,
    String? title,
    double? x,
    double? y,
    double? width,
    double? height,
    double? minHeight,
    String? content,
    String? fontFamily,
    double? fontSize,
    TextAlign? textAlign,
    Color? textColor,
    Color? highlightColor,
    bool? isPinned,
    bool? isCollapsed,
    bool? isProcessing,
    Color? customGlassColor,
    String? mediaData,
    double? originalAspectRatio,
    bool? lockAspectRatio,
    BoxFit? mediaFit,
    String? caption,
    bool? invertLuminance,
    bool? isDrawOverMode,
    double? rotation,
    int? imageRotationQuarterTurns,
    bool? isFlippedHorizontal,
    bool? isFlippedVertical,
    List<String>? attachedStrokeIds,
    List<AnchoredTextNote>? anchoredTextNotes,
    String? pdfPath,
    PdfDisplayMode? pdfDisplayMode,
    int? currentPdfPage,
    int? totalPdfPages,
    double? pdfPageGap,
    bool? isPdfLocked,
    bool? isDetached,
    bool? isAutoFitHeight,
    bool? hasManualSizeOverride,
    String? sourceMasterCardId,
    String? sourceDocumentTitle,
    int? sourcePageNumber,
    String? sourceText,
    double? sourceBoundsX,
    double? sourceBoundsY,
    double? sourceBoundsWidth,
    double? sourceBoundsHeight,
    String? casBlobHash,
    GraphCardData? graphData,
    TableCardData? tableData,
    Map<int, List<String>>? pageAttachedStrokeIds,
    List<int>? excludedPageIndices,
    List<int>? bookmarkedPages,
    Map<int, int>? pageRotations,
    List<int>? pageOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final nextWidth = width ?? this.width;
    final nextContent = content ?? this.content;
    final nextFontFamily = fontFamily ?? this.fontFamily;
    final nextFontSize = fontSize ?? this.fontSize;
    final keepMeasured = (nextWidth - this.width).abs() <= 1.5 &&
        nextContent == this.content &&
        nextFontFamily == this.fontFamily &&
        nextFontSize == this.fontSize;

    return CanvasCardModel(
      id: id ?? this.id,
      cardType: cardType ?? this.cardType,
      title: title ?? this.title,
      x: x ?? this.x,
      y: y ?? this.y,
      width: nextWidth,
      height: height ?? this.height,
      minHeight: minHeight ?? _manualMinHeight,
      content: nextContent,
      fontFamily: nextFontFamily,
      fontSize: nextFontSize,
      textAlign: textAlign ?? this.textAlign,
      textColor: textColor ?? this.textColor,
      highlightColor: highlightColor ?? this.highlightColor,
      isPinned: isPinned ?? this.isPinned,
      isCollapsed: isCollapsed ?? this.isCollapsed,
      isProcessing: isProcessing ?? this.isProcessing,
      customGlassColor: customGlassColor ?? this.customGlassColor,
      mediaData: mediaData ?? this.mediaData,
      originalAspectRatio: originalAspectRatio ?? this.originalAspectRatio,
      lockAspectRatio: lockAspectRatio ?? this.lockAspectRatio,
      mediaFit: mediaFit ?? this.mediaFit,
      caption: caption ?? this.caption,
      invertLuminance: invertLuminance ?? this.invertLuminance,
      isDrawOverMode: isDrawOverMode ?? this.isDrawOverMode,
      rotation: rotation ?? this.rotation,
      imageRotationQuarterTurns: imageRotationQuarterTurns ?? this.imageRotationQuarterTurns,
      isFlippedHorizontal: isFlippedHorizontal ?? this.isFlippedHorizontal,
      isFlippedVertical: isFlippedVertical ?? this.isFlippedVertical,
      attachedStrokeIds: attachedStrokeIds ?? this.attachedStrokeIds,
      anchoredTextNotes: anchoredTextNotes ?? this.anchoredTextNotes,
      pdfPath: pdfPath ?? this.pdfPath,
      pdfDisplayMode: pdfDisplayMode ?? this.pdfDisplayMode,
      currentPdfPage: currentPdfPage ?? this.currentPdfPage,
      totalPdfPages: totalPdfPages ?? this.totalPdfPages,
      pdfPageGap: pdfPageGap ?? this.pdfPageGap,
      isPdfLocked: isPdfLocked ?? this.isPdfLocked,
      isDetached: isDetached ?? this.isDetached,
      isAutoFitHeight: isAutoFitHeight ?? this.isAutoFitHeight,
      hasManualSizeOverride: hasManualSizeOverride ?? this.hasManualSizeOverride,
      measuredContentMinHeight: keepMeasured ? measuredContentMinHeight : null,
      measuredForWidth: keepMeasured ? measuredForWidth : null,
      measuredForContent: keepMeasured ? measuredForContent : null,
      sourceMasterCardId: sourceMasterCardId ?? this.sourceMasterCardId,
      sourceDocumentTitle: sourceDocumentTitle ?? this.sourceDocumentTitle,
      sourcePageNumber: sourcePageNumber ?? this.sourcePageNumber,
      sourceText: sourceText ?? this.sourceText,
      sourceBoundsX: sourceBoundsX ?? this.sourceBoundsX,
      sourceBoundsY: sourceBoundsY ?? this.sourceBoundsY,
      sourceBoundsWidth: sourceBoundsWidth ?? this.sourceBoundsWidth,
      sourceBoundsHeight: sourceBoundsHeight ?? this.sourceBoundsHeight,
      casBlobHash: casBlobHash ?? this.casBlobHash,
      graphData: graphData ?? this.graphData,
      tableData: tableData ?? this.tableData,
      pageAttachedStrokeIds: (pageAttachedStrokeIds ?? this.pageAttachedStrokeIds)
          .map((k, v) => MapEntry(k, List<String>.from(v))),
      excludedPageIndices:
          List<int>.from(excludedPageIndices ?? this.excludedPageIndices),
      bookmarkedPages:
          List<int>.from(bookmarkedPages ?? this.bookmarkedPages),
      pageRotations:
          Map<int, int>.from(pageRotations ?? this.pageRotations),
      pageOrder:
          List<int>.from(pageOrder ?? this.pageOrder),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'casBlobHash': casBlobHash,
      'cardType': cardType.name,
      'title': title,
      'x': x,
      'y': y,
      'width': width,
      'height': height,
      'minHeight': minHeight,
      'content': content,
      'fontFamily': fontFamily,
      'fontSize': fontSize,
      'textAlign': textAlign.name,
      'textColor': textColor?.toARGB32(),
      'highlightColor': highlightColor?.toARGB32(),
      'isPinned': isPinned,
      'isCollapsed': isCollapsed,
      'isProcessing': isProcessing,
      'customGlassColor': customGlassColor?.toARGB32(),
      'mediaData': mediaData,
      'originalAspectRatio': originalAspectRatio,
      'lockAspectRatio': lockAspectRatio,
      'mediaFit': mediaFit.name,
      'caption': caption,
      'invertLuminance': invertLuminance,
      'isDrawOverMode': isDrawOverMode,
      'rotation': rotation,
      'imageRotationQuarterTurns': imageRotationQuarterTurns,
      'isFlippedHorizontal': isFlippedHorizontal,
      'isFlippedVertical': isFlippedVertical,
      'attachedStrokeIds': attachedStrokeIds,
      if (anchoredTextNotes.isNotEmpty)
        'anchoredTextNotes': anchoredTextNotes.map((n) => n.toJson()).toList(),
      'pdfPath': pdfPath,
      'pdfDisplayMode': pdfDisplayMode.name,
      'currentPdfPage': currentPdfPage,
      'totalPdfPages': totalPdfPages,
      'pdfPageGap': pdfPageGap,
      'isPdfLocked': isPdfLocked,
      'isDetached': isDetached,
      'isAutoFitHeight': isAutoFitHeight,
      'sourceMasterCardId': sourceMasterCardId,
      'sourceDocumentTitle': sourceDocumentTitle,
      'sourcePageNumber': sourcePageNumber,
      'sourceText': sourceText,
      'sourceBoundsX': sourceBoundsX,
      'sourceBoundsY': sourceBoundsY,
      'sourceBoundsWidth': sourceBoundsWidth,
      'sourceBoundsHeight': sourceBoundsHeight,
      'pageAttachedStrokeIds': pageAttachedStrokeIds.map(
        (page, strokes) => MapEntry(page.toString(), strokes),
      ),
      'excludedPageIndices': excludedPageIndices,
      'bookmarkedPages': bookmarkedPages,
      'pageRotations': pageRotations.map(
        (page, rot) => MapEntry(page.toString(), rot),
      ),
      'pageOrder': pageOrder,
      if (graphData != null) 'graphData': graphData!.toJson(),
      if (tableData != null) 'tableData': tableData!.toJson(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  Map<String, dynamic> toJson() => toMap();

  factory CanvasCardModel.fromJson(Map<String, dynamic> json) => CanvasCardModel.fromMap(json);

  factory CanvasCardModel.fromMap(Map<String, dynamic> map) {
    TextAlign parsedAlign = TextAlign.left;
    if (map['textAlign'] != null) {
      for (final a in TextAlign.values) {
        if (a.name == map['textAlign']) {
          parsedAlign = a;
          break;
        }
      }
    }

    CardType parsedType = CardType.textLatex;
    if (map['cardType'] != null) {
      for (final t in CardType.values) {
        if (t.name == map['cardType']) {
          parsedType = t;
          break;
        }
      }
    }

    BoxFit parsedFit = BoxFit.contain;
    if (map['mediaFit'] != null) {
      for (final f in BoxFit.values) {
        if (f.name == map['mediaFit']) {
          parsedFit = f;
          break;
        }
      }
    }

    PdfDisplayMode parsedPdfMode = PdfDisplayMode.singlePage;
    if (map['pdfDisplayMode'] != null) {
      for (final m in PdfDisplayMode.values) {
        if (m.name == map['pdfDisplayMode']) {
          parsedPdfMode = m;
          break;
        }
      }
    }

    final Map<int, List<String>> parsedPageAttachedStrokes = {};
    if (map['pageAttachedStrokeIds'] is Map) {
      final rawMap = map['pageAttachedStrokeIds'] as Map;
      rawMap.forEach((key, value) {
        final pageNum = int.tryParse(key.toString());
        if (pageNum != null && value is List) {
          parsedPageAttachedStrokes[pageNum] =
              value.map((e) => e.toString()).toList();
        }
      });
    }

    final List<int> parsedExcludedPages = [];
    if (map['excludedPageIndices'] is List) {
      for (final item in map['excludedPageIndices'] as List) {
        if (item is num) {
          parsedExcludedPages.add(item.toInt());
        } else if (item != null) {
          final parsed = int.tryParse(item.toString());
          if (parsed != null) parsedExcludedPages.add(parsed);
        }
      }
    }

    final List<int> parsedBookmarkedPages = [];
    if (map['bookmarkedPages'] is List) {
      for (final item in map['bookmarkedPages'] as List) {
        if (item is num) {
          parsedBookmarkedPages.add(item.toInt());
        } else if (item != null) {
          final parsed = int.tryParse(item.toString());
          if (parsed != null) parsedBookmarkedPages.add(parsed);
        }
      }
    }

    final Map<int, int> parsedPageRotations = {};
    if (map['pageRotations'] is Map) {
      (map['pageRotations'] as Map).forEach((k, v) {
        final p = int.tryParse(k.toString());
        if (p != null && v is num) {
          parsedPageRotations[p] = v.toInt();
        }
      });
    }

    final List<int> parsedPageOrder = [];
    if (map['pageOrder'] is List) {
      for (final item in map['pageOrder'] as List) {
        if (item is num) {
          parsedPageOrder.add(item.toInt());
        } else if (item != null) {
          final parsed = int.tryParse(item.toString());
          if (parsed != null) parsedPageOrder.add(parsed);
        }
      }
    }

    String defaultTitle;
    if (parsedType == CardType.media) {
      defaultTitle = 'Media';
    } else if (parsedType == CardType.pdf) {
      defaultTitle = 'PDF STEM';
    } else if (parsedType == CardType.graph) {
      defaultTitle = 'Gráfico STEM';
    } else {
      defaultTitle = 'Card STEM';
    }

    TableCardData? parsedTableData;
    if (map['tableData'] is Map<String, dynamic>) {
      parsedTableData = TableCardData.fromJson(map['tableData'] as Map<String, dynamic>);
    } else if (map['tableData'] is Map) {
      parsedTableData = TableCardData.fromJson(Map<String, dynamic>.from(map['tableData'] as Map));
    }

    GraphCardData? parsedGraphData;
    if (map['graphData'] is Map<String, dynamic>) {
      parsedGraphData = GraphCardData.fromJson(map['graphData'] as Map<String, dynamic>);
    } else if (map['graphData'] is Map) {
      parsedGraphData = GraphCardData.fromJson(Map<String, dynamic>.from(map['graphData'] as Map));
    }

    return CanvasCardModel(
      id: map['id']?.toString() ?? 'card_${DateTime.now().millisecondsSinceEpoch}',
      cardType: parsedType,
      title: map['title']?.toString() ?? defaultTitle,
      x: (map['x'] as num?)?.toDouble() ?? 100.0,
      y: (map['y'] as num?)?.toDouble() ?? 100.0,
      width: (map['width'] as num?)?.toDouble() ?? 340.0,
      height: (map['height'] as num?)?.toDouble() ?? 200.0,
      minHeight: (map['minHeight'] as num?)?.toDouble() ?? 110.0,
      content: map['content']?.toString() ?? '',
      fontFamily: map['fontFamily']?.toString() ?? 'Inter',
      fontSize: (map['fontSize'] as num?)?.toDouble() ?? 14.0,
      textAlign: parsedAlign,
      textColor: map['textColor'] != null ? Color(map['textColor'] as int) : null,
      highlightColor: map['highlightColor'] != null ? Color(map['highlightColor'] as int) : null,
      isPinned: map['isPinned'] == true,
      isCollapsed: map['isCollapsed'] == true,
      isProcessing: map['isProcessing'] == true,
      customGlassColor: map['customGlassColor'] != null ? Color(map['customGlassColor'] as int) : null,
      mediaData: map['mediaData']?.toString(),
      originalAspectRatio: (map['originalAspectRatio'] as num?)?.toDouble(),
      lockAspectRatio: map['lockAspectRatio'] ?? true,
      mediaFit: parsedFit,
      caption: map['caption']?.toString(),
      invertLuminance: map['invertLuminance'] == true,
      isDrawOverMode: map['isDrawOverMode'] == true,
      rotation: (map['rotation'] as num?)?.toDouble() ?? 0.0,
      imageRotationQuarterTurns: (map['imageRotationQuarterTurns'] as num?)?.toInt() ?? 0,
      isFlippedHorizontal: map['isFlippedHorizontal'] == true,
      isFlippedVertical: map['isFlippedVertical'] == true,
      attachedStrokeIds: (map['attachedStrokeIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      pdfPath: map['pdfPath']?.toString(),
      pdfDisplayMode: parsedPdfMode,
      currentPdfPage: (map['currentPdfPage'] as num?)?.toInt() ?? 1,
      totalPdfPages: (map['totalPdfPages'] as num?)?.toInt() ?? 1,
      pdfPageGap: (map['pdfPageGap'] as num?)?.toDouble() ?? 56.0,
      isPdfLocked: map['isPdfLocked'] == true,
      isDetached: map['isDetached'] == true,
      isAutoFitHeight: map['isAutoFitHeight'] as bool? ?? true,
      sourceMasterCardId: map['sourceMasterCardId']?.toString(),
      sourceDocumentTitle: map['sourceDocumentTitle']?.toString(),
      sourcePageNumber: (map['sourcePageNumber'] as num?)?.toInt(),
      sourceText: map['sourceText']?.toString(),
      sourceBoundsX: (map['sourceBoundsX'] as num?)?.toDouble(),
      sourceBoundsY: (map['sourceBoundsY'] as num?)?.toDouble(),
      sourceBoundsWidth: (map['sourceBoundsWidth'] as num?)?.toDouble(),
      sourceBoundsHeight: (map['sourceBoundsHeight'] as num?)?.toDouble(),
      casBlobHash: map['casBlobHash']?.toString(),
      graphData: parsedGraphData,
      tableData: parsedTableData,
      pageAttachedStrokeIds: parsedPageAttachedStrokes,
      excludedPageIndices: parsedExcludedPages,
      bookmarkedPages: parsedBookmarkedPages,
      pageRotations: parsedPageRotations,
      pageOrder: parsedPageOrder,
      createdAt: map['createdAt'] != null ? DateTime.tryParse(map['createdAt'].toString()) : null,
      updatedAt: map['updatedAt'] != null ? DateTime.tryParse(map['updatedAt'].toString()) : null,
    );
  }
}
