import 'package:flutter/material.dart';
import '../controllers/bulk_card_actions.dart';
import '../models/canvas_card_model.dart';
import '../models/graph_models.dart';
import '../models/table_models.dart';
import '../theme/moscaro_theme_controller.dart';
import 'canvas_contextual_bar_shell.dart';
import 'card_format_floating_pill.dart';
import 'graph/graph_card_contextual_bar.dart';
import 'media_card_floating_pill.dart';
import 'pdf_card_floating_pill.dart';
import 'selection_action_bar.dart';
import 'svg_icon.dart';
import 'table/table_card_contextual_bar.dart';

/// Tipos de objeto que podem compor uma seleção múltipla no canvas.
enum BulkSelectionCategory {
  strokes,
  text,
  media,
  pdf,
  table,
  graph,
}

/// Dock modular de seleção múltipla (`moscaro-v2`).
///
/// Exibe bolinhas compactas por tipo de objeto selecionado. Ao expandir uma
/// bolinha, abre a barra contextual **real** daquele tipo, empurrando
/// suavemente as demais bolinhas (colisão em `Flex`), e aplica as ações em
/// lote a todos os itens do mesmo tipo na seleção.
class BulkSelectionDock extends StatefulWidget {
  final List<CanvasCardModel> selectedCards;
  final int selectedStrokeCount;
  final List<Color> availableColors;
  final Axis direction;
  final bool isDetached;
  final bool isEvadingStroke;
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;
  final void Function([Offset? gripCenter])? onToggleAxis;
  final VoidCallback? onReattach;
  final VoidCallback? onReset;
  final VoidCallback onDuplicateAll;
  final VoidCallback onDeleteAll;
  final VoidCallback onDeselect;
  final ValueChanged<Color>? onChangeStrokesColor;
  final VoidCallback? onRotateStrokes90;
  final ValueChanged<double>? onScaleStrokesWidth;
  final VoidCallback? onAskAi;
  final VoidCallback? onPlotMath;
  final VoidCallback onCardsMutated;

  const BulkSelectionDock({
    super.key,
    required this.selectedCards,
    required this.selectedStrokeCount,
    required this.availableColors,
    this.direction = Axis.horizontal,
    this.isDetached = false,
    this.isEvadingStroke = false,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onToggleAxis,
    this.onReattach,
    this.onReset,
    required this.onDuplicateAll,
    required this.onDeleteAll,
    required this.onDeselect,
    this.onChangeStrokesColor,
    this.onRotateStrokes90,
    this.onScaleStrokesWidth,
    this.onAskAi,
    this.onPlotMath,
    required this.onCardsMutated,
  });

  @override
  State<BulkSelectionDock> createState() => _BulkSelectionDockState();
}

class _BulkSelectionDockState extends State<BulkSelectionDock> {
  BulkSelectionCategory? _expandedCategory;

  List<BulkSelectionCategory> get _presentCategories {
    final cats = <BulkSelectionCategory>[];
    if (widget.selectedStrokeCount > 0) cats.add(BulkSelectionCategory.strokes);
    if (widget.selectedCards.any((c) => c.type == CardType.textLatex)) {
      cats.add(BulkSelectionCategory.text);
    }
    if (widget.selectedCards.any((c) => c.type == CardType.media)) {
      cats.add(BulkSelectionCategory.media);
    }
    if (widget.selectedCards.any((c) => c.type == CardType.pdf)) {
      cats.add(BulkSelectionCategory.pdf);
    }
    if (widget.selectedCards.any((c) => c.type == CardType.table)) {
      cats.add(BulkSelectionCategory.table);
    }
    if (widget.selectedCards.any((c) => c.type == CardType.graph)) {
      cats.add(BulkSelectionCategory.graph);
    }
    return cats;
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final textPrimary = isLight ? Colors.black87 : Colors.white;
    final accent = theme.accentPrimary;
    final isHorizontal = widget.direction == Axis.horizontal;
    final categories = _presentCategories;

    if (_expandedCategory != null && !categories.contains(_expandedCategory)) {
      _expandedCategory = null;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CanvasContextualBarShell(
          direction: widget.direction,
          isDetached: widget.isDetached,
          isEvadingStroke: widget.isEvadingStroke,
          onDragStart: widget.onDragStart,
          onDragUpdate: widget.onDragUpdate,
          onDragEnd: widget.onDragEnd,
          onToggleAxis: widget.onToggleAxis,
          onReattach: widget.onReattach,
          onReset: widget.onReset,
          child: Flex(
            direction: widget.direction,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < categories.length; i++) ...[
                _buildCategoryOrb(
                  categories[i],
                  _expandedCategory == categories[i],
                  accent,
                  textPrimary,
                  isLight,
                ),
                if (i < categories.length - 1)
                  SizedBox(width: isHorizontal ? 4 : 0, height: isHorizontal ? 0 : 4),
              ],
              _buildDivider(isHorizontal, isLight),
              _buildIconButton(
                assetName: 'copy.svg',
                tooltip: 'Duplicar selecionados',
                color: textPrimary,
                onTap: widget.onDuplicateAll,
              ),
              _buildIconButton(
                assetName: 'trash.svg',
                tooltip: 'Excluir selecionados',
                color: Colors.redAccent,
                onTap: widget.onDeleteAll,
              ),
            ],
          ),
        ),
        if (_expandedCategory != null) ...[
          const SizedBox(height: 8),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: _buildRealCategoryBar(_expandedCategory!),
          ),
        ],
      ],
    );
  }

  Widget _buildCategoryOrb(
    BulkSelectionCategory cat,
    bool isExpanded,
    Color accent,
    Color textPrimary,
    bool isLight,
  ) {
    final (assetName, label) = switch (cat) {
      BulkSelectionCategory.strokes => ('pen.svg', 'Traços'),
      BulkSelectionCategory.text => ('type.svg', 'Texto'),
      BulkSelectionCategory.media => ('image.svg', 'Mídia'),
      BulkSelectionCategory.pdf => ('file-text.svg', 'PDF'),
      BulkSelectionCategory.table => ('table.svg', 'Tabela'),
      BulkSelectionCategory.graph => ('trending-up.svg', 'Gráfico'),
    };
    return Tooltip(
      message: isExpanded ? 'Recolher barra de $label' : 'Abrir barra de $label',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() {
          _expandedCategory = isExpanded ? null : cat;
        }),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: isExpanded
                ? accent.withValues(alpha: 0.20)
                : (isLight
                    ? Colors.black.withValues(alpha: 0.05)
                    : Colors.white.withValues(alpha: 0.06)),
            shape: BoxShape.circle,
            border: Border.all(
              color: isExpanded
                  ? accent.withValues(alpha: 0.65)
                  : (isLight
                      ? Colors.black.withValues(alpha: 0.1)
                      : Colors.white.withValues(alpha: 0.14)),
            ),
          ),
          child: SvgIcon(
            assetName: assetName,
            size: 16,
            color: isExpanded ? accent : textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildRealCategoryBar(BulkSelectionCategory cat) {
    switch (cat) {
      case BulkSelectionCategory.strokes:
        return SelectionActionBar(
          availableColors: widget.availableColors,
          onDuplicate: widget.onDuplicateAll,
          onChangeColor: widget.onChangeStrokesColor ?? (_) {},
          onRotate90: widget.onRotateStrokes90 ?? () {},
          onDelete: widget.onDeleteAll,
          onDeselect: widget.onDeselect,
          direction: widget.direction,
          onScaleStrokeWidth: widget.onScaleStrokesWidth,
          onAskAi: widget.onAskAi,
          onPlotMath: widget.onPlotMath,
        );
      case BulkSelectionCategory.media:
        final rep = widget.selectedCards.firstWhere((c) => c.type == CardType.media);
        return MediaCardFloatingPill(
          card: rep,
          direction: widget.direction,
          onUpdateCard: (updated) => BulkCardActions.syncCardProperties(
            updated,
            widget.selectedCards,
            onChanged: widget.onCardsMutated,
          ),
          onDuplicateCard: widget.onDuplicateAll,
          onDeleteCard: widget.onDeleteAll,
        );
      case BulkSelectionCategory.text:
        final rep = widget.selectedCards.firstWhere((c) => c.type == CardType.textLatex);
        return CardFormatFloatingPill(
          card: rep,
          cardWidth: rep.width,
          direction: widget.direction,
          activeStyles: CardActiveTextStyles(
            textColor: rep.textColor,
            highlightColor: rep.highlightColor,
            fontSize: rep.fontSize,
            fontFamily: rep.fontFamily,
          ),
          onUpdateCard: (updated) => BulkCardActions.syncCardProperties(
            updated,
            widget.selectedCards,
            onChanged: widget.onCardsMutated,
          ),
          onInsertSnippet: (_) {},
          onWrapSelection: (_, __) {},
          onApplyTextColor: (c) => BulkCardActions.setTextCardsColor(
            widget.selectedCards,
            c,
            onChanged: widget.onCardsMutated,
          ),
          onApplyHighlightColor: (c) {
            for (final card in widget.selectedCards) {
              if (card.type == CardType.textLatex) card.highlightColor = c;
            }
            widget.onCardsMutated();
          },
          onApplyFontSize: (size) {
            for (final card in widget.selectedCards) {
              if (card.type == CardType.textLatex) card.fontSize = size;
            }
            widget.onCardsMutated();
          },
          onApplyFontFamily: (family) {
            for (final card in widget.selectedCards) {
              if (card.type == CardType.textLatex) card.fontFamily = family;
            }
            widget.onCardsMutated();
          },
          onDeleteCard: widget.onDeleteAll,
          onDuplicateCard: widget.onDuplicateAll,
        );
      case BulkSelectionCategory.pdf:
        final rep = widget.selectedCards.firstWhere((c) => c.type == CardType.pdf);
        return PdfCardFloatingPill(
          card: rep,
          direction: widget.direction,
          onUpdateCard: (updated) => BulkCardActions.syncCardProperties(
            updated,
            widget.selectedCards,
            onChanged: widget.onCardsMutated,
          ),
          onDuplicateCard: widget.onDuplicateAll,
          onDeleteCard: widget.onDeleteAll,
        );
      case BulkSelectionCategory.table:
        final rep = widget.selectedCards.firstWhere((c) => c.type == CardType.table);
        return TableCardContextualBar(
          data: rep.tableData ?? TableCardData.initial(),
          direction: widget.direction,
          onChanged: (newData) {
            for (final card in widget.selectedCards) {
              if (card.type == CardType.table) card.tableData = newData;
            }
            widget.onCardsMutated();
          },
          onPlotColumns: (_, __) {},
        );
      case BulkSelectionCategory.graph:
        final rep = widget.selectedCards.firstWhere((c) => c.type == CardType.graph);
        return GraphCardContextualBar(
          data: rep.graphData ?? GraphCardData.initial(),
          direction: widget.direction,
          onChanged: (newData) {
            for (final card in widget.selectedCards) {
              if (card.type == CardType.graph) card.graphData = newData;
            }
            widget.onCardsMutated();
          },
          onDelete: widget.onDeleteAll,
        );
    }
  }

  Widget _buildIconButton({
    required String assetName,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: SvgIcon(assetName: assetName, size: 15, color: color),
        ),
      ),
    );
  }

  Widget _buildDivider(bool isHorizontal, bool isLight) {
    final color = isLight
        ? Colors.black.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.14);
    return Container(
      width: isHorizontal ? 1 : 18,
      height: isHorizontal ? 18 : 1,
      margin: EdgeInsets.symmetric(
        horizontal: isHorizontal ? 4 : 0,
        vertical: isHorizontal ? 0 : 4,
      ),
      color: color,
    );
  }
}
