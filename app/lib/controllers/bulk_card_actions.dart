import 'package:flutter/material.dart';
import '../models/canvas_card_model.dart';

/// Aplica ações em lote sobre cards selecionados do mesmo tipo.
class BulkCardActions {
  const BulkCardActions._();

  /// Rotaciona todos os cards de mídia selecionados em incrementos de 90°.
  static void rotateMediaCards(
    List<CanvasCardModel> cards, {
    required bool clockwise,
    VoidCallback? onChanged,
  }) {
    final delta = clockwise ? 1 : -1;
    bool changed = false;
    for (final card in cards) {
      if (card.type != CardType.media) continue;
      card.imageRotationQuarterTurns = (card.imageRotationQuarterTurns + delta) % 4;
      if (card.imageRotationQuarterTurns < 0) {
        card.imageRotationQuarterTurns += 4;
      }
      changed = true;
    }
    if (changed) onChanged?.call();
  }

  /// Alterna a inversão de cores (modo escuro) em todos os cards de mídia selecionados.
  static void toggleMediaInvert(
    List<CanvasCardModel> cards, {
    VoidCallback? onChanged,
  }) {
    final mediaCards = cards.where((c) => c.type == CardType.media).toList();
    if (mediaCards.isEmpty) return;
    final targetInvert = !mediaCards.every((c) => c.invertLuminance);
    for (final card in mediaCards) {
      card.invertLuminance = targetInvert;
    }
    onChanged?.call();
  }

  /// Alterna a transparência de fundo nos cards selecionados de um tipo específico.
  static void toggleCardGlassTransparent(
    List<CanvasCardModel> cards, {
    required CardType type,
    VoidCallback? onChanged,
  }) {
    final typedCards = cards.where((c) => c.type == type).toList();
    if (typedCards.isEmpty) return;
    final allTransparent = typedCards.every((c) => c.customGlassColor == Colors.transparent);
    final nextColor = allTransparent ? null : Colors.transparent;
    for (final card in typedCards) {
      card.customGlassColor = nextColor;
    }
    onChanged?.call();
  }

  /// Aplica uma cor de texto em todos os cards de texto selecionados.
  static void setTextCardsColor(
    List<CanvasCardModel> cards,
    Color? color, {
    VoidCallback? onChanged,
  }) {
    bool changed = false;
    for (final card in cards) {
      if (card.type != CardType.textLatex) continue;
      card.textColor = color;
      changed = true;
    }
    if (changed) onChanged?.call();
  }

  /// Ajusta o tamanho da fonte em todos os cards de texto selecionados.
  static void stepTextCardsFontSize(
    List<CanvasCardModel> cards,
    double delta, {
    VoidCallback? onChanged,
  }) {
    bool changed = false;
    for (final card in cards) {
      if (card.type != CardType.textLatex) continue;
      card.fontSize = (card.fontSize + delta).clamp(10.0, 48.0);
      changed = true;
    }
    if (changed) onChanged?.call();
  }

  /// Replica as propriedades visuais/configuração de [updated] para todos os
  /// cards selecionados do mesmo tipo.
  static void syncCardProperties(
    CanvasCardModel updated,
    List<CanvasCardModel> selectedCards, {
    VoidCallback? onChanged,
  }) {
    for (final card in selectedCards) {
      if (card.type != updated.type) continue;
      card.textColor = updated.textColor;
      card.highlightColor = updated.highlightColor;
      card.customGlassColor = updated.customGlassColor;
      card.fontSize = updated.fontSize;
      card.fontFamily = updated.fontFamily;
      card.invertLuminance = updated.invertLuminance;
      card.imageRotationQuarterTurns = updated.imageRotationQuarterTurns;
      card.pdfDisplayMode = updated.pdfDisplayMode;
    }
    onChanged?.call();
  }

  /// Alterna o modo de exibição de todos os cards PDF selecionados.
  static void cyclePdfDisplayMode(
    List<CanvasCardModel> cards, {
    VoidCallback? onChanged,
  }) {
    final pdfCards = cards.where((c) => c.type == CardType.pdf).toList();
    if (pdfCards.isEmpty) return;
    const modes = PdfDisplayMode.values;
    final currentIdx = modes.indexOf(pdfCards.first.pdfDisplayMode);
    final nextMode = modes[(currentIdx + 1) % modes.length];
    for (final card in pdfCards) {
      card.pdfDisplayMode = nextMode;
    }
    onChanged?.call();
  }
}
