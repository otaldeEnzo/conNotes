import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'canvas_card_model.dart';

/// Nota de texto ancorada em coordenadas normalizadas [0.0 .. 1.0] sobre uma imagem ou página de PDF.
class AnchoredTextNote {
  final String id;
  final double relX;
  final double relY;
  final double relWidth;
  final String text;
  final double fontSize;
  final int colorValue;
  final int? pageNumber;

  const AnchoredTextNote({
    required this.id,
    required this.relX,
    required this.relY,
    this.relWidth = 0.35,
    this.text = '',
    this.fontSize = 14.0,
    this.colorValue = 0xFFFFFFFF,
    this.pageNumber,
  });

  AnchoredTextNote copyWith({
    String? id,
    double? relX,
    double? relY,
    double? relWidth,
    String? text,
    double? fontSize,
    int? colorValue,
    int? pageNumber,
  }) {
    return AnchoredTextNote(
      id: id ?? this.id,
      relX: relX ?? this.relX,
      relY: relY ?? this.relY,
      relWidth: relWidth ?? this.relWidth,
      text: text ?? this.text,
      fontSize: fontSize ?? this.fontSize,
      colorValue: colorValue ?? this.colorValue,
      pageNumber: pageNumber ?? this.pageNumber,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'relX': relX,
        'relY': relY,
        'relWidth': relWidth,
        'text': text,
        'fontSize': fontSize,
        'colorValue': colorValue,
        if (pageNumber != null) 'pageNumber': pageNumber,
      };

  factory AnchoredTextNote.fromJson(Map<String, dynamic> json) {
    return AnchoredTextNote(
      id: json['id'] as String? ?? 'note_${DateTime.now().microsecondsSinceEpoch}',
      relX: (json['relX'] as num?)?.toDouble() ?? 0.1,
      relY: (json['relY'] as num?)?.toDouble() ?? 0.1,
      relWidth: (json['relWidth'] as num?)?.toDouble() ?? 0.35,
      text: json['text'] as String? ?? '',
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 14.0,
      colorValue: json['colorValue'] as int? ?? 0xFFFFFFFF,
      pageNumber: json['pageNumber'] as int?,
    );
  }
}

/// Resultado de hit-test indicando em qual card (e página, se PDF) um ponto do canvas tocou.
class CardContentHit {
  final CanvasCardModel card;
  final int? pageNumber;
  final Rect contentRect;

  const CardContentHit({
    required this.card,
    this.pageNumber,
    required this.contentRect,
  });
}

/// Mapeia coordenadas entre o espaço global do canvas e coordenadas normalizadas [0.0 .. 1.0]
/// de cards de Imagem (CardType.media) e páginas de PDF (CardType.pdf).
class CardCoordinateMapper {
  /// Retorna a lista ordenada de números de página (1-based) ativos em um card PDF.
  static List<int> getActivePdfPages(CanvasCardModel card) {
    final excluded = card.excludedPageIndices.toSet();
    final total = math.max(1, card.totalPdfPages);
    final baseOrder = card.pageOrder.isNotEmpty
        ? card.pageOrder.where((p) => p >= 1 && p <= total).toList()
        : List<int>.generate(total, (i) => i + 1);
    final active = baseOrder.where((p) => !excluded.contains(p)).toList();
    return active.isNotEmpty ? active : [card.currentPdfPage.clamp(1, total)];
  }

  /// Calcula a altura exibida de uma página específica de PDF levando em conta rotação.
  static double getPdfPageHeight(CanvasCardModel card, int pageNumber, {double? widthOverride}) {
    final turns = card.pageRotations[pageNumber] ?? 0;
    final isTransposed = (turns % 2) != 0;
    final baseRatio = (card.originalAspectRatio != null && card.originalAspectRatio! > 0)
        ? card.originalAspectRatio!
        : (1.0 / 1.4142);
    final effectiveRatio = isTransposed ? (1.0 / baseRatio) : baseRatio;
    final w = widthOverride ?? card.width;
    return w / effectiveRatio;
  }

  /// Calcula o retângulo no espaço global do canvas ocupado pelo conteúdo de uma imagem
  /// ou de uma página específica de um PDF.
  static Rect? getContentRect(CanvasCardModel card, {int? pageNumber}) {
    if (card.isCollapsed) return null;

    if (card.cardType == CardType.media) {
      const headerH = CanvasCardModel.mediaHeaderHeight;
      final bodyH = math.max(1.0, card.height - headerH);
      return Rect.fromLTWH(card.x, card.y + headerH, card.width, bodyH);
    }

    if (card.cardType == CardType.pdf) {
      final isSister = card.sourceMasterCardId != null && !card.isDetached;
      final headerH = isSister ? 0.0 : CanvasCardModel.mediaHeaderHeight;

      if (isSister || card.pdfDisplayMode == PdfDisplayMode.singlePage) {
        final targetPage = pageNumber ?? card.currentPdfPage;
        if (targetPage != card.currentPdfPage) return null;
        final pageH = getPdfPageHeight(card, targetPage);
        return Rect.fromLTWH(card.x, card.y + headerH, card.width, pageH);
      }

      final activePages = getActivePdfPages(card);
      final targetPage = pageNumber ?? card.currentPdfPage;
      final idx = activePages.indexOf(targetPage);
      if (idx < 0) return null;

      if (card.pdfDisplayMode == PdfDisplayMode.continuous) {
        double topOffset = 0.0;
        for (int i = 0; i < idx; i++) {
          topOffset += getPdfPageHeight(card, activePages[i]) + card.pdfPageGap;
        }
        final pageH = getPdfPageHeight(card, targetPage);
        return Rect.fromLTWH(card.x, card.y + headerH + topOffset, card.width, pageH);
      }

      if (card.pdfDisplayMode == PdfDisplayMode.grid) {
        final gap = card.pdfPageGap;
        final colW = math.max(1.0, (card.width - gap) / 2.0);
        double rowTop = 0.0;
        for (int i = 0; i < idx - (idx % 2); i += 2) {
          final p1 = activePages[i];
          final p2 = (i + 1 < activePages.length) ? activePages[i + 1] : null;
          final h1 = getPdfPageHeight(card, p1, widthOverride: colW);
          final h2 = p2 != null ? getPdfPageHeight(card, p2, widthOverride: colW) : 0.0;
          rowTop += math.max(h1, h2) + gap;
        }
        final col = idx % 2;
        final left = card.x + col * (colW + gap);
        final top = card.y + headerH + rowTop;
        final colH = getPdfPageHeight(card, targetPage, widthOverride: colW);
        return Rect.fromLTWH(left, top, colW, colH);
      }
    }

    return null;
  }

  /// Verifica se `canvasPoint` está dentro do corpo de alguma Imagem ou página de PDF.
  /// Percorre de cima para baixo (último card desenhado tem prioridade).
  static CardContentHit? hitTestCardContent(
    Offset canvasPoint,
    List<CanvasCardModel> cards,
  ) {
    for (final card in cards.reversed) {
      if (card.isCollapsed) continue;
      if (card.cardType == CardType.media) {
        final rect = getContentRect(card);
        if (rect != null && rect.contains(canvasPoint)) {
          return CardContentHit(card: card, contentRect: rect);
        }
      } else if (card.cardType == CardType.pdf) {
        final isSister = card.sourceMasterCardId != null && !card.isDetached;
        if (isSister || card.pdfDisplayMode == PdfDisplayMode.singlePage) {
          final rect = getContentRect(card, pageNumber: card.currentPdfPage);
          if (rect != null && rect.contains(canvasPoint)) {
            return CardContentHit(
              card: card,
              pageNumber: card.currentPdfPage,
              contentRect: rect,
            );
          }
        } else {
          final activePages = getActivePdfPages(card);
          for (final pageNum in activePages) {
            final rect = getContentRect(card, pageNumber: pageNum);
            if (rect != null && rect.contains(canvasPoint)) {
              return CardContentHit(
                card: card,
                pageNumber: pageNum,
                contentRect: rect,
              );
            }
          }
        }
      }
    }
    return null;
  }

  /// Converte um ponto do canvas global para coordenadas normalizadas [0.0 .. 1.0]
  /// dentro de `contentRect`. Permite valores levemente fora de [0, 1] se o traço cruzar a borda.
  static Offset canvasToNormalized(
    Offset canvasPoint,
    Rect contentRect, {
    int quarterTurns = 0,
    bool flipH = false,
    bool flipV = false,
  }) {
    final w = math.max(1.0, contentRect.width);
    final h = math.max(1.0, contentRect.height);
    double nx = (canvasPoint.dx - contentRect.left) / w;
    double ny = (canvasPoint.dy - contentRect.top) / h;

    // Desfaz espelhamento
    if (flipH) nx = 1.0 - nx;
    if (flipV) ny = 1.0 - ny;

    // Desfaz rotação (quarterTurns no sentido horário)
    final turns = ((quarterTurns % 4) + 4) % 4;
    for (int i = 0; i < turns; i++) {
      final prevX = nx;
      nx = ny;
      ny = 1.0 - prevX;
    }

    return Offset(nx, ny);
  }

  /// Converte uma coordenada normalizada [0.0 .. 1.0] para coordenadas locais (pixels)
  /// dentro de um widget de tamanho `targetSize`.
  static Offset normalizedToLocal(
    Offset normPoint,
    Size targetSize, {
    int quarterTurns = 0,
    bool flipH = false,
    bool flipV = false,
  }) {
    double nx = normPoint.dx;
    double ny = normPoint.dy;

    final turns = ((quarterTurns % 4) + 4) % 4;
    for (int i = 0; i < turns; i++) {
      final prevX = nx;
      nx = 1.0 - ny;
      ny = prevX;
    }

    if (flipH) nx = 1.0 - nx;
    if (flipV) ny = 1.0 - ny;

    return Offset(nx * targetSize.width, ny * targetSize.height);
  }
}
