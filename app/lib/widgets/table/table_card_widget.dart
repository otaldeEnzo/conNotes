import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../../models/table_models.dart';
import '../../services/table_formula_engine.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';

/// Widget interativo do Card de Tabela / Planilha Científica Híbrida.
class TableCardWidget extends StatefulWidget {
  final TableCardData data;
  final bool isSelected;
  final ValueChanged<TableCardData> onChanged;
  final VoidCallback? onRequestInkCell;

  const TableCardWidget({
    super.key,
    required this.data,
    required this.isSelected,
    required this.onChanged,
    this.onRequestInkCell,
  });

  @override
  State<TableCardWidget> createState() => _TableCardWidgetState();
}

class _TableCardWidgetState extends State<TableCardWidget> {
  final ScrollController _vController = ScrollController();
  final ScrollController _hController = ScrollController();
  ({int row, int col})? _editingCell;
  final TextEditingController _cellController = TextEditingController();
  final FocusNode _cellFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _cellFocusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (!_cellFocusNode.hasFocus && _editingCell != null) {
      _commitCellEdit();
    }
  }

  @override
  void dispose() {
    _cellFocusNode.removeListener(_onFocusChanged);
    _cellFocusNode.dispose();
    _cellController.dispose();
    _vController.dispose();
    _hController.dispose();
    super.dispose();
  }

  void _startEditing(int row, int col) {
    setState(() {
      _editingCell = (row: row, col: col);
      _cellController.text = widget.data.rows[row][col].rawInput;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cellFocusNode.requestFocus();
    });
  }

  void _commitCellEdit() {
    final editing = _editingCell;
    if (editing == null) return;
    final nextRows = [
      for (var r = 0; r < widget.data.rows.length; r++)
        [
          for (var c = 0; c < widget.data.rows[r].length; c++)
            (r == editing.row && c == editing.col)
                ? widget.data.rows[r][c].copyWith(
                    rawInput: _cellController.text,
                  )
                : widget.data.rows[r][c],
        ],
    ];
    final evaluated = TableFormulaEngine.evaluateTable(
      widget.data.copyWith(rows: nextRows),
    );
    setState(() => _editingCell = null);
    widget.onChanged(evaluated);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
        final isLight = MoscaroTokens.isLight;
        final colCount = widget.data.columns.length;
        final rowCount = widget.data.rows.length;
        const double rowIndexWidth = 34.0;

        return LayoutBuilder(
          builder: (context, constraints) {
            final availW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : (rowIndexWidth + colCount * 96.0);
            final availH = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : ((rowCount + 1) * 32.0);
            final double defaultColWidth = math.max(
              56.0,
              (availW - rowIndexWidth) / math.max(1, colCount),
            );
            double widthForCol(int c) {
              if (c < widget.data.columnWidths.length &&
                  widget.data.columnWidths[c] != null) {
                return math.max(48.0, widget.data.columnWidths[c]!);
              }
              return defaultColWidth;
            }
            final double rowHeight = math.max(
              26.0,
              availH / math.max(1, rowCount + 1),
            );

            return MoscaroSleekScrollbar(
          controller: _vController,
          child: SingleChildScrollView(
            controller: _vController,
            child: MoscaroSleekScrollbar(
              controller: _hController,
              child: SingleChildScrollView(
                controller: _hController,
                scrollDirection: Axis.horizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Cabeçalho das colunas (A, B, C...)
                    Row(
                      children: [
                        Container(
                          width: rowIndexWidth,
                          height: rowHeight,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isLight
                                ? Colors.black.withValues(alpha: 0.04)
                                : Colors.white.withValues(alpha: 0.05),
                            border: Border(
                              right: BorderSide(color: MoscaroTokens.borderSubtle),
                              bottom: BorderSide(color: MoscaroTokens.borderSubtle),
                            ),
                          ),
                          child: SvgIcon(
                            name: 'grid',
                            size: 11,
                            color: MoscaroTokens.iconInactive,
                          ),
                        ),
                        for (var c = 0; c < colCount; c++)
                          _buildColumnHeader(
                            colIndex: c,
                            colCount: colCount,
                            label: widget.data.columns[c],
                            width: widthForCol(c),
                            nextColWidth: c + 1 < colCount ? widthForCol(c + 1) : null,
                            height: rowHeight,
                            accent: accent,
                            isLight: isLight,
                          ),
                      ],
                    ),
                    // Linhas de células
                    for (var r = 0; r < widget.data.rows.length; r++)
                      Row(
                        children: [
                          Container(
                            width: rowIndexWidth,
                            height: rowHeight,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isLight
                                  ? Colors.black.withValues(alpha: 0.03)
                                  : Colors.white.withValues(alpha: 0.03),
                              border: Border(
                                right: BorderSide(color: MoscaroTokens.borderSubtle),
                                bottom: BorderSide(color: MoscaroTokens.borderSubtle),
                              ),
                            ),
                            child: Text(
                              '${r + 1}',
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 10.5,
                                color: MoscaroTokens.textMuted,
                              ),
                            ),
                          ),
                          for (var c = 0; c < colCount; c++)
                            _buildCell(
                              row: r,
                              col: c,
                              cell: c < widget.data.rows[r].length
                                  ? widget.data.rows[r][c]
                                  : const TableCellData(),
                              width: widthForCol(c),
                              height: rowHeight,
                              accent: accent,
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
          },
        );
      },
    );
  }

  Widget _buildColumnHeader({
    required int colIndex,
    required int colCount,
    required String label,
    required double width,
    required double? nextColWidth,
    required double height,
    required Color accent,
    required bool isLight,
  }) {
    final isX = widget.data.selectedColX == colIndex;
    final isY = widget.data.selectedColY == colIndex;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        InkWell(
          onTap: () {
            widget.onChanged(widget.data.copyWith(selectedColX: colIndex));
          },
          onSecondaryTap: () {
            widget.onChanged(widget.data.copyWith(selectedColY: colIndex));
          },
          child: Container(
            width: width,
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: (isX || isY)
                  ? accent.withValues(alpha: 0.14)
                  : (isLight
                      ? Colors.black.withValues(alpha: 0.04)
                      : Colors.white.withValues(alpha: 0.05)),
              border: Border(
                right: BorderSide(color: MoscaroTokens.borderSubtle),
                bottom: BorderSide(
                  color: (isX || isY) ? accent : MoscaroTokens.borderSubtle,
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: (isX || isY) ? accent : MoscaroTokens.textPrimary,
                    ),
                  ),
                ),
                if (isX || isY)
                  Text(
                    isX && isY ? 'X/Y' : (isX ? 'X' : 'Y'),
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (colIndex + 1 < colCount && nextColWidth != null)
          Positioned(
            right: -4,
            top: 0,
            bottom: 0,
            width: 8,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (details) {
                  const minW = 48.0;
                  final maxDelta = nextColWidth - minW;
                  final minDelta = minW - width;
                  final clampedDelta =
                      details.delta.dx.clamp(minDelta, maxDelta);
                  if (clampedDelta == 0) return;

                  final nextWidths = List<double?>.generate(
                    colCount,
                    (i) => i < widget.data.columnWidths.length
                        ? widget.data.columnWidths[i]
                        : null,
                  );
                  nextWidths[colIndex] = width + clampedDelta;
                  nextWidths[colIndex + 1] = nextColWidth - clampedDelta;
                  widget.onChanged(
                    widget.data.copyWith(columnWidths: nextWidths),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCell({
    required int row,
    required int col,
    required TableCellData cell,
    required double width,
    required double height,
    required Color accent,
  }) {
    final isEditing =
        _editingCell?.row == row && _editingCell?.col == col;

    if (isEditing) {
      return Container(
        width: width,
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.1),
          border: Border.all(color: accent, width: 1.2),
        ),
        child: TextField(
          controller: _cellController,
          focusNode: _cellFocusNode,
          onSubmitted: (_) => _commitCellEdit(),
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 11.5,
            color: MoscaroTokens.textPrimary,
          ),
          decoration: const InputDecoration(
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 6),
          ),
        ),
      );
    }

    final display = cell.displayValue.trim();
    final isLatex = display.startsWith(r'$') && display.endsWith(r'$') && display.length > 2;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _startEditing(row, col),
      child: Container(
        width: width,
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: MoscaroTokens.borderSubtle),
            bottom: BorderSide(color: MoscaroTokens.borderSubtle),
          ),
        ),
        child: isLatex
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Math.tex(
                  display.substring(1, display.length - 1),
                  textStyle: TextStyle(
                    fontSize: 12,
                    color: MoscaroTokens.textPrimary,
                  ),
                  onErrorFallback: (_) => Text(
                    display,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 11.5,
                      color: MoscaroTokens.textPrimary,
                    ),
                  ),
                ),
              )
            : Text(
                display,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 11.5,
                  color: cell.hasError
                      ? Colors.redAccent
                      : (cell.isFormula ? accent : MoscaroTokens.textPrimary),
                ),
              ),
      ),
    );
  }
}
