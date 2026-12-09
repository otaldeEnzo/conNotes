import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../models/table_models.dart';
import '../../services/cards_telemetry_controller.dart';
import '../../services/handwriting_recognizer_service.dart';
import '../../services/table_formula_engine.dart';
import '../../services/table_markdown_parser.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';
import 'table_cell_ink_overlay.dart';
import 'table_rich_cell_view.dart';

/// Widget interativo do Card de Tabela / Planilha Científica Híbrida.
class TableCardWidget extends StatefulWidget {
  final TableCardData data;
  final bool isSelected;
  final ValueChanged<TableCardData> onChanged;
  final VoidCallback? onRequestInkCell;
  final String? fontFamily;
  final double? fontSize;

  const TableCardWidget({
    super.key,
    required this.data,
    required this.isSelected,
    required this.onChanged,
    this.onRequestInkCell,
    this.fontFamily,
    this.fontSize,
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

  // Estado de escrita com caneta diretamente na célula (Wet Ink + Debounce 700ms / blur)
  ({int row, int col})? _inkCell;
  final List<List<Offset>> _inkStrokes = [];
  final ValueNotifier<int> _inkRepaintNotifier = ValueNotifier<int>(0);
  Timer? _inkCommitTimer;
  int? _activeInkPointer;
  double _activeInkCellWidth = 100.0;
  double _activeInkCellHeight = 32.0;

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
    _inkCommitTimer?.cancel();
    if (_activeInkPointer != null) {
      CardsTelemetryController.instance.setInteractingWithCard(false);
    }
    _inkRepaintNotifier.dispose();
    _cellFocusNode.removeListener(_onFocusChanged);
    _cellFocusNode.dispose();
    _cellController.dispose();
    _vController.dispose();
    _hController.dispose();
    super.dispose();
  }

  String _inferColumnHint(int col) {
    int numericHits = 0;
    int nonEmptyHits = 0;
    for (final row in widget.data.rows) {
      if (col >= row.length) continue;
      final raw = row[col].rawInput.trim();
      if (raw.isEmpty) continue;
      nonEmptyHits++;
      final normalized = raw.replaceAll(',', '.');
      if (double.tryParse(normalized) != null) {
        numericHits++;
      }
    }
    if (nonEmptyHits > 0 && numericHits == nonEmptyHits) {
      return 'numeric';
    }
    return 'text';
  }

  void _handleCellInkDown(int row, int col, Offset localPos, double w, double h, int pointer) {
    if (_inkCell != null && (_inkCell!.row != row || _inkCell!.col != col)) {
      _commitInkNow();
    }
    _inkCommitTimer?.cancel();
    CardsTelemetryController.instance.setInteractingWithCard(true);
    _activeInkPointer = pointer;
    _activeInkCellWidth = w;
    _activeInkCellHeight = h;

    if (_inkCell?.row != row || _inkCell?.col != col) {
      setState(() {
        _editingCell = null;
        _inkCell = (row: row, col: col);
        _inkStrokes.clear();
        _inkStrokes.add([localPos]);
      });
    } else {
      _inkStrokes.add([localPos]);
    }
    _inkRepaintNotifier.value++;
  }

  void _handleCellInkMove(Offset localPos, int pointer) {
    if (_activeInkPointer != pointer || _inkStrokes.isEmpty) return;
    _inkStrokes.last.add(localPos);
    _inkRepaintNotifier.value++;
  }

  void _handleCellInkUpOrCancel(int pointer) {
    if (_activeInkPointer != pointer) return;
    _activeInkPointer = null;
    CardsTelemetryController.instance.setInteractingWithCard(false);
    _inkCommitTimer?.cancel();
    _inkCommitTimer = Timer(HandwritingRecognizerService.cellCommitDebounce, () {
      _commitInkNow();
    });
  }

  void _eraseInkAt(Offset localPos, int pointer) {
    _inkCommitTimer?.cancel();
    CardsTelemetryController.instance.setInteractingWithCard(true);
    _activeInkPointer = pointer;
    const double radiusSq = 196.0; // 14px eraser radius
    final before = _inkStrokes.length;
    _inkStrokes.removeWhere(
      (stroke) => stroke.any((p) => (p - localPos).distanceSquared <= radiusSq),
    );
    if (_inkStrokes.length != before) {
      _inkRepaintNotifier.value++;
    }
  }

  Future<void> _commitInkNow() async {
    _inkCommitTimer?.cancel();
    final targetCell = _inkCell;
    if (targetCell == null || _inkStrokes.isEmpty) {
      if (_inkCell != null && mounted) {
        setState(() {
          _inkCell = null;
          _inkStrokes.clear();
        });
      }
      return;
    }

    final strokesSnapshot = _inkStrokes
        .where((s) => s.isNotEmpty)
        .map((s) => List<Offset>.from(s, growable: false))
        .toList(growable: false);
    final w = _activeInkCellWidth;
    final h = _activeInkCellHeight;

    setState(() {
      _inkCell = null;
      _inkStrokes.clear();
    });

    if (strokesSnapshot.isEmpty) return;
    final res = await HandwritingRecognizerService.instance.recognizeTableCell(
      strokes: strokesSnapshot,
      columnHint: _inferColumnHint(targetCell.col),
      cellWidth: w,
      cellHeight: h,
    );
    if (!mounted || res == null || res.text.isEmpty) return;

    final prev = widget.data.rows[targetCell.row][targetCell.col].rawInput.trim();
    final combined = prev.isEmpty ? res.text : '$prev ${res.text}';

    final nextRows = [
      for (var r = 0; r < widget.data.rows.length; r++)
        [
          for (var c = 0; c < widget.data.rows[r].length; c++)
            (r == targetCell.row && c == targetCell.col)
                ? widget.data.rows[r][c].copyWith(rawInput: combined)
                : widget.data.rows[r][c],
        ],
    ];
    final evaluated = TableFormulaEngine.evaluateTable(
      widget.data.copyWith(rows: nextRows),
    );
    widget.onChanged(evaluated);
  }

  void _startEditing(int row, int col) {
    if (_inkCell != null && (_inkCell!.row != row || _inkCell!.col != col)) {
      _commitInkNow();
    }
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
        const double rowIndexWidth = 34.0;
        final double effectiveFontSize = (widget.fontSize ?? 12.0).clamp(9.0, 28.0);
        final String effectiveFontFamily =
            (widget.fontFamily != null && widget.fontFamily!.trim().isNotEmpty)
                ? widget.fontFamily!
                : 'Inter';

        return LayoutBuilder(
          builder: (context, constraints) {
            final availW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : (rowIndexWidth + colCount * 96.0);
            final naturalHeaderH = TableMarkdownParser.estimateRowHeight(
              widget.data.columns,
              fontSize: effectiveFontSize,
            );
            final naturalRowHeights = [
              for (final row in widget.data.rows)
                TableMarkdownParser.estimateRowHeight(
                  row.map((c) => c.displayValue).toList(),
                  fontSize: effectiveFontSize,
                ),
            ];
            final naturalTotalH = naturalHeaderH +
                naturalRowHeights.fold<double>(0.0, (a, b) => a + b);
            final availH = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : naturalTotalH;
            final double heightScale =
                availH > naturalTotalH && naturalTotalH > 0
                    ? (availH / naturalTotalH)
                    : 1.0;
            final double headerHeight = naturalHeaderH * heightScale;
            double rowHeightFor(int r) => naturalRowHeights[r] * heightScale;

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
                          height: headerHeight,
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
                            height: headerHeight,
                            accent: accent,
                            isLight: isLight,
                            fontFamily: effectiveFontFamily,
                            fontSize: effectiveFontSize,
                          ),
                      ],
                    ),
                    // Linhas de células
                    for (var r = 0; r < widget.data.rows.length; r++)
                      Row(
                        children: [
                          Container(
                            width: rowIndexWidth,
                            height: rowHeightFor(r),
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
                                fontSize: (effectiveFontSize * 0.85).clamp(9.0, 18.0),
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
                              height: rowHeightFor(r),
                              accent: accent,
                              fontFamily: effectiveFontFamily,
                              fontSize: effectiveFontSize,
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
    required String fontFamily,
    required double fontSize,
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
                  child: TableRichCellView(
                    text: label,
                    fontFamily: fontFamily,
                    fontSize: (fontSize * 0.96).clamp(9.0, 26.0),
                    baseFontWeight: FontWeight.w600,
                    textColor: (isX || isY) ? accent : MoscaroTokens.textPrimary,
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
    required String fontFamily,
    required double fontSize,
  }) {
    final isEditing =
        _editingCell?.row == row && _editingCell?.col == col;
    final isInkActive =
        _inkCell?.row == row && _inkCell?.col == col;

    if (isInkActive) {
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.stylus) {
            _handleCellInkDown(row, col, e.localPosition, width, height, e.pointer);
          } else if (e.kind == PointerDeviceKind.invertedStylus) {
            _eraseInkAt(e.localPosition, e.pointer);
          } else {
            _commitInkNow();
          }
        },
        onPointerMove: (e) {
          if (e.kind == PointerDeviceKind.stylus) {
            _handleCellInkMove(e.localPosition, e.pointer);
          } else if (e.kind == PointerDeviceKind.invertedStylus) {
            _eraseInkAt(e.localPosition, e.pointer);
          }
        },
        onPointerUp: (e) => _handleCellInkUpOrCancel(e.pointer),
        onPointerCancel: (e) => _handleCellInkUpOrCancel(e.pointer),
        child: TableCellInkOverlay(
          strokes: _inkStrokes,
          repaintNotifier: _inkRepaintNotifier,
          showCombBox: HandwritingRecognizerService.instance.needsCombBox,
          existingText: cell.displayValue.trim(),
          accentColor: accent,
          cellWidth: width,
          cellHeight: height,
        ),
      );
    }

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
            fontFamily: fontFamily,
            fontSize: fontSize,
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
    final hasRichMarkup = display.contains(r'$') ||
        display.contains(r'\(') ||
        display.contains('<br') ||
        display.contains('**') ||
        display.contains('*') ||
        display.contains('`') ||
        display.contains('\n');

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (e.kind == PointerDeviceKind.stylus) {
          _handleCellInkDown(row, col, e.localPosition, width, height, e.pointer);
        }
      },
      onPointerMove: (e) {
        if (e.kind == PointerDeviceKind.stylus) {
          _handleCellInkMove(e.localPosition, e.pointer);
        }
      },
      onPointerUp: (e) => _handleCellInkUpOrCancel(e.pointer),
      onPointerCancel: (e) => _handleCellInkUpOrCancel(e.pointer),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _startEditing(row, col),
        child: Container(
          width: width,
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: Border(
              right: BorderSide(color: MoscaroTokens.borderSubtle),
              bottom: BorderSide(color: MoscaroTokens.borderSubtle),
            ),
          ),
          child: hasRichMarkup
              ? TableRichCellView(
                  text: display,
                  fontFamily: fontFamily,
                  fontSize: fontSize,
                  textColor: cell.hasError
                      ? Colors.redAccent
                      : (cell.isFormula ? accent : MoscaroTokens.textPrimary),
                )
              : Text(
                  display,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: cell.isFormula ? 'JetBrains Mono' : fontFamily,
                    fontSize: fontSize,
                    color: cell.hasError
                        ? Colors.redAccent
                        : (cell.isFormula ? accent : MoscaroTokens.textPrimary),
                  ),
                ),
        ),
      ),
    );
  }
}
