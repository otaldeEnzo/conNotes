import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/table_models.dart';
import '../../services/table_formula_engine.dart';
import '../../theme/moscaro_theme_controller.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../canvas_contextual_bar_shell.dart';
import '../sub_bar_glass_shell.dart';
import '../svg_icon.dart';
import '../toolbar_recessed_group.dart';

/// Barra contextual flutuante em estilo barra dupla (Moscaro v2) para o Card de Tabela.
class TableCardContextualBar extends StatefulWidget {
  final TableCardData data;
  final ValueChanged<TableCardData> onChanged;
  final void Function(List<Offset> points, int regressionDegree) onPlotColumns;
  final Axis direction;
  final bool isDetached;
  final bool isEvadingStroke;
  final bool openPopoversUpward;
  final bool openPopoversLeftward;
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;
  final void Function([Offset? gripCenter])? onToggleAxis;
  final VoidCallback? onReattach;
  final VoidCallback? onReset;

  const TableCardContextualBar({
    super.key,
    required this.data,
    required this.onChanged,
    required this.onPlotColumns,
    this.direction = Axis.horizontal,
    this.isDetached = false,
    this.isEvadingStroke = false,
    this.openPopoversUpward = false,
    this.openPopoversLeftward = false,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onToggleAxis,
    this.onReattach,
    this.onReset,
  });

  @override
  State<TableCardContextualBar> createState() => _TableCardContextualBarState();
}

class _TableCardContextualBarState extends State<TableCardContextualBar> {
  String? _activeSubBar; // 'size' | 'regression'
  final TextEditingController _rowsCtrl = TextEditingController();
  final TextEditingController _colsCtrl = TextEditingController();

  @override
  void dispose() {
    _rowsCtrl.dispose();
    _colsCtrl.dispose();
    super.dispose();
  }

  void _toggleSubBar(String key) {
    setState(() {
      if (_activeSubBar == key) {
        _activeSubBar = null;
      } else {
        _activeSubBar = key;
        if (key == 'size') {
          _rowsCtrl.text = widget.data.rows.length.toString();
          _colsCtrl.text = widget.data.columns.length.toString();
        }
      }
    });
  }

  void _resizeTable(int targetRows, int targetCols) {
    final rCount = targetRows.clamp(1, 50);
    final cCount = targetCols.clamp(1, 26);

    final nextCols = List<String>.generate(
      cCount,
      (i) => i < widget.data.columns.length
          ? widget.data.columns[i]
          : String.fromCharCode(65 + (i % 26)),
    );

    final nextRows = List<List<TableCellData>>.generate(rCount, (r) {
      final existingRow = r < widget.data.rows.length ? widget.data.rows[r] : null;
      return List<TableCellData>.generate(cCount, (c) {
        if (existingRow != null && c < existingRow.length) {
          return existingRow[c];
        }
        return const TableCellData();
      });
    });

    final nextWidths = List<double?>.generate(
      cCount,
      (i) => i < widget.data.columnWidths.length
          ? widget.data.columnWidths[i]
          : null,
    );

    widget.onChanged(
      widget.data.copyWith(
        columns: nextCols,
        rows: nextRows,
        columnWidths: nextWidths,
        selectedColX: widget.data.selectedColX.clamp(0, cCount - 1),
        selectedColY: widget.data.selectedColY.clamp(0, cCount - 1),
      ),
    );
  }

  void _exportCsv() {
    final buf = StringBuffer();
    buf.writeln(widget.data.columns.join(','));
    for (final row in widget.data.rows) {
      buf.writeln(
        row.map((c) => c.displayValue.replaceAll(',', ';')).join(','),
      );
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
  }

  Widget? _buildSubBar(Color accent) {
    final isHorizontal = widget.direction == Axis.horizontal;
    if (_activeSubBar == 'size') {
      return SubBarGlassShell(
        isHorizontal: isHorizontal,
        enableBlur: MoscaroTokens.enableSubBarsBlur,
        child: ToolbarRecessedGroup(
          isHorizontal: isHorizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SubBtn(
                label: '+Linha',
                accent: accent,
                onTap: () => _resizeTable(
                  widget.data.rows.length + 1,
                  widget.data.columns.length,
                ),
              ),
              const SizedBox(width: 4),
              _SubBtn(
                label: '+Coluna',
                accent: accent,
                onTap: () => _resizeTable(
                  widget.data.rows.length,
                  widget.data.columns.length + 1,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 38,
                height: 24,
                child: TextField(
                  controller: _rowsCtrl,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11,
                    color: MoscaroTokens.textPrimary,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '×',
                  style: TextStyle(
                    fontSize: 12,
                    color: MoscaroTokens.textSecondary,
                  ),
                ),
              ),
              SizedBox(
                width: 38,
                height: 24,
                child: TextField(
                  controller: _colsCtrl,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11,
                    color: MoscaroTokens.textPrimary,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _SubBtn(
                label: 'Aplicar',
                accent: accent,
                filled: true,
                onTap: () {
                  final r = int.tryParse(_rowsCtrl.text.trim()) ??
                      widget.data.rows.length;
                  final c = int.tryParse(_colsCtrl.text.trim()) ??
                      widget.data.columns.length;
                  _resizeTable(r, c);
                  setState(() => _activeSubBar = null);
                },
              ),
            ],
          ),
        ),
      );
    }

    if (_activeSubBar == 'regression') {
      return SubBarGlassShell(
        isHorizontal: isHorizontal,
        enableBlur: MoscaroTokens.enableSubBarsBlur,
        child: ToolbarRecessedGroup(
          isHorizontal: isHorizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SubBtn(
                label: 'Linear',
                accent: accent,
                onTap: () {
                  final pts = TableFormulaEngine.extractPointPairs(widget.data);
                  widget.onPlotColumns(pts, 1);
                  setState(() => _activeSubBar = null);
                },
              ),
              const SizedBox(width: 4),
              _SubBtn(
                label: 'Grau 2',
                accent: accent,
                onTap: () {
                  final pts = TableFormulaEngine.extractPointPairs(widget.data);
                  widget.onPlotColumns(pts, 2);
                  setState(() => _activeSubBar = null);
                },
              ),
              const SizedBox(width: 4),
              _SubBtn(
                label: 'Grau 3',
                accent: accent,
                onTap: () {
                  final pts = TableFormulaEngine.extractPointPairs(widget.data);
                  widget.onPlotColumns(pts, 3);
                  setState(() => _activeSubBar = null);
                },
              ),
            ],
          ),
        ),
      );
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isHorizontal = widget.direction == Axis.horizontal;
    final sizeLabel =
        '${widget.data.rows.length}×${widget.data.columns.length}';

    return CanvasContextualBarShell(
      direction: widget.direction,
      isDetached: widget.isDetached,
      isEvadingStroke: widget.isEvadingStroke,
      openPopoversUpward: widget.openPopoversUpward,
      openPopoversLeftward: widget.openPopoversLeftward,
      onDragStart: widget.onDragStart,
      onDragUpdate: widget.onDragUpdate,
      onDragEnd: widget.onDragEnd,
      onToggleAxis: widget.onToggleAxis,
      onReattach: widget.onReattach,
      onReset: widget.onReset,
      secondaryChild: _buildSubBar(accent),
      child: ToolbarRecessedGroup(
        isHorizontal: isHorizontal,
        activeGlowColor: _activeSubBar != null ? accent : null,
        child: Flex(
          direction: widget.direction,
          mainAxisSize: MainAxisSize.min,
          children: [
            _BarBtn(
              icon: 'grid',
              label: isHorizontal ? sizeLabel : null,
              isActive: _activeSubBar == 'size',
              accent: accent,
              onTap: () => _toggleSubBar('size'),
            ),
            const SizedBox(width: 4, height: 4),
            _BarBtn(
              icon: 'activity',
              label: isHorizontal ? 'Plotar' : null,
              accent: accent,
              onTap: () {
                final pts = TableFormulaEngine.extractPointPairs(widget.data);
                widget.onPlotColumns(pts, 0);
              },
            ),
            const SizedBox(width: 4, height: 4),
            _BarBtn(
              icon: 'activity',
              label: isHorizontal ? 'Regressão' : null,
              isActive: _activeSubBar == 'regression',
              accent: accent,
              onTap: () => _toggleSubBar('regression'),
            ),
            const SizedBox(width: 4, height: 4),
            _BarBtn(
              icon: 'copy_code',
              label: isHorizontal ? 'CSV' : null,
              accent: accent,
              onTap: _exportCsv,
            ),
          ],
        ),
      ),
    );
  }
}

class _BarBtn extends StatelessWidget {
  final String icon;
  final String? label;
  final bool isActive;
  final Color accent;
  final VoidCallback onTap;

  const _BarBtn({
    required this.icon,
    this.label,
    this.isActive = false,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final Color activeColor = (!isLight && accent.computeLuminance() < 0.25)
        ? Color.lerp(accent, Colors.white, 0.38)!
        : accent;
    final bool useLiquid = isActive && MoscaroGlassQuality.current != GlassQuality.minimal;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SvgIcon(
            name: icon,
            size: 13,
            color: isActive ? activeColor : MoscaroTokens.textPrimary,
          ),
          if (label != null) ...[
            const SizedBox(width: 4),
            Text(
              label!,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isActive ? activeColor : MoscaroTokens.textPrimary,
              ),
            ),
          ],
        ],
      ),
    );

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: useLiquid
          ? AdaptiveGlass(
              shape: const LiquidRoundedSuperellipse(borderRadius: 12),
              quality: MoscaroGlassQuality.current,
              useOwnLayer: true,
              allowElevation: false,
              settings: MoscaroGlassPreset.activeLens(tintColor: accent),
              child: content,
            )
          : Container(
              decoration: isActive
                  ? BoxDecoration(
                      color: accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    )
                  : null,
              child: content,
            ),
    );
  }
}

class _SubBtn extends StatelessWidget {
  final String label;
  final Color accent;
  final bool filled;
  final VoidCallback onTap;

  const _SubBtn({
    required this.label,
    required this.accent,
    this.filled = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: filled
              ? accent.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: filled
                ? accent.withValues(alpha: 0.55)
                : MoscaroTokens.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: filled ? accent : MoscaroTokens.textPrimary,
          ),
        ),
      ),
    );
  }
}
