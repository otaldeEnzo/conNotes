import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../models/graph_models.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';
import 'graph_canvas_view.dart';
import 'graph_equations_panel.dart';
import 'graph_presets.dart';
import 'graph_value_table_sheet.dart';

/// Popover Moscaro v2 responsivo do Plotador de Gráficos 2D/3D.
class GraphPlotterPopover extends StatefulWidget {
  final GraphCardData? initialData;
  final String? initialExpression;
  final bool initialIs3D;
  final ValueChanged<GraphCardData>? onPinToCanvas;
  final VoidCallback? onClose;
  final Future<void> Function(Uint8List pngBytes)? onExportPng;

  const GraphPlotterPopover({
    super.key,
    this.initialData,
    this.initialExpression,
    this.initialIs3D = false,
    this.onPinToCanvas,
    this.onClose,
    this.onExportPng,
  });

  @override
  State<GraphPlotterPopover> createState() => _GraphPlotterPopoverState();
}

class _GraphPlotterPopoverState extends State<GraphPlotterPopover> {
  late GraphCardData _data;
  final GlobalKey _repaintBoundaryKey = GlobalKey();
  final ScrollController _presetsScrollController = ScrollController();
  bool _showPresets = false;
  bool _showTable = false;
  bool _exportingPng = false;

  @override
  void initState() {
    super.initState();
    _data = widget.initialData ??
        GraphCardData.initial(
          expression: widget.initialExpression,
          is3D: widget.initialIs3D,
        );
  }

  @override
  void dispose() {
    _presetsScrollController.dispose();
    super.dispose();
  }

  void _toggleDimension(bool to3D) {
    if (_data.is3D == to3D) return;
    final updatedSeries = _data.series.map((s) {
      if (to3D && !s.mode.is3D) {
        return s.copyWith(mode: GraphMode.surface3d);
      } else if (!to3D && s.mode.is3D) {
        return s.copyWith(mode: GraphMode.explicit2d);
      }
      return s;
    }).toList();
    setState(() {
      _data = _data.copyWith(is3D: to3D, series: updatedSeries);
    });
  }

  Future<void> _handleExportPng() async {
    if (_exportingPng) return;
    setState(() => _exportingPng = true);
    try {
      final bytes = await GraphCanvasView.capturePngBytes(_repaintBoundaryKey);
      if (bytes != null && widget.onExportPng != null) {
        await widget.onExportPng!(bytes);
      }
    } finally {
      if (mounted) setState(() => _exportingPng = false);
    }
  }

  void _applyPreset(GraphPreset preset) {
    setState(() {
      _data = preset.buildData();
      _showPresets = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final screenSize = MediaQuery.sizeOf(context);
        final isCompactScreen = screenSize.width < 600.0;

        final maxWidth = isCompactScreen
            ? (screenSize.width - 20.0).clamp(280.0, 580.0)
            : (screenSize.width * 0.72).clamp(620.0, 920.0);
        final maxHeight = isCompactScreen
            ? (screenSize.height * 0.82).clamp(420.0, 740.0)
            : (screenSize.height * 0.74).clamp(460.0, 660.0);

        return SizedBox(
          width: maxWidth,
          height: maxHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(accent, isCompactScreen),
              if (_showPresets) _buildPresetsStrip(accent),
              Divider(height: 1, color: MoscaroTokens.borderSubtle),
              Expanded(
                child: Stack(
                  children: [
                    if (isCompactScreen)
                      Column(
                        children: [
                          Expanded(
                            flex: 5,
                            child: GraphCanvasView(
                              data: _data,
                              repaintBoundaryKey: _repaintBoundaryKey,
                              onChanged: (next) => setState(() => _data = next),
                            ),
                          ),
                          Divider(height: 1, color: MoscaroTokens.borderSubtle),
                          Expanded(
                            flex: 4,
                            child: GraphEquationsPanel(
                              data: _data,
                              compact: true,
                              onChanged: (next) => setState(() => _data = next),
                            ),
                          ),
                        ],
                      )
                    else
                      Row(
                        children: [
                          SizedBox(
                            width: 268,
                            child: GraphEquationsPanel(
                              data: _data,
                              onChanged: (next) => setState(() => _data = next),
                            ),
                          ),
                          VerticalDivider(
                            width: 1,
                            color: MoscaroTokens.borderSubtle,
                          ),
                          Expanded(
                            child: GraphCanvasView(
                              data: _data,
                              repaintBoundaryKey: _repaintBoundaryKey,
                              onChanged: (next) => setState(() => _data = next),
                            ),
                          ),
                        ],
                      ),
                    if (_showTable)
                      Positioned(
                        top: 10,
                        right: 10,
                        child: GraphValueTableSheet(
                          data: _data,
                          onClose: () => setState(() => _showTable = false),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ).moscaroV2(
          borderRadius: 20.0,
          enableBlur: MoscaroTokens.enableModalsBlur,
          padding: EdgeInsets.zero,
        );
      },
    );
  }

  Widget _buildHeader(Color accent, bool isCompact) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          SvgIcon(
            name: _data.is3D ? 'cube' : 'activity',
            size: 16,
            color: accent,
          ),
          const SizedBox(width: 8),
          if (!isCompact) ...[
            Text(
              'Plotador STEM',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: MoscaroTokens.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
          ],
          _buildDimensionToggle(accent),
          const Spacer(),
          _HeaderToolButton(
            icon: 'sparkles',
            label: isCompact ? null : 'Presets',
            tooltip: 'Presets STEM',
            active: _showPresets,
            accent: accent,
            onTap: () => setState(() => _showPresets = !_showPresets),
          ),
          const SizedBox(width: 4),
          _HeaderToolButton(
            icon: 'table',
            label: isCompact ? null : 'Tabela',
            tooltip: 'Tabela (x, y)',
            active: _showTable,
            accent: accent,
            onTap: () => setState(() => _showTable = !_showTable),
          ),
          const SizedBox(width: 4),
          _HeaderToolButton(
            icon: 'download',
            label: isCompact ? null : 'PNG',
            tooltip: 'Exportar PNG',
            active: _exportingPng,
            accent: accent,
            onTap: _handleExportPng,
          ),
          if (widget.onPinToCanvas != null) ...[
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => widget.onPinToCanvas!(_data),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isCompact ? 8 : 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.65),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SvgIcon(name: 'pin', size: 13, color: accent),
                    const SizedBox(width: 5),
                    Text(
                      isCompact ? 'Fixar' : 'Fixar no Canvas',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (widget.onClose != null) ...[
            const SizedBox(width: 6),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: widget.onClose,
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: SvgIcon(
                  name: 'close',
                  size: 15,
                  color: MoscaroTokens.iconInactive,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDimensionToggle(Color accent) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: MoscaroTokens.isLight
            ? Colors.black.withValues(alpha: 0.05)
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MoscaroTokens.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DimPill(
            label: '2D',
            icon: 'grid',
            selected: !_data.is3D,
            accent: accent,
            onTap: () => _toggleDimension(false),
          ),
          _DimPill(
            label: '3D',
            icon: 'cube',
            selected: _data.is3D,
            accent: accent,
            onTap: () => _toggleDimension(true),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetsStrip(Color accent) {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: MoscaroTokens.isLight
            ? Colors.black.withValues(alpha: 0.03)
            : Colors.white.withValues(alpha: 0.03),
      ),
      child: MoscaroSleekScrollbar(
        controller: _presetsScrollController,
        scrollDirection: Axis.horizontal,
        thickness: 3.0,
        child: ListView.separated(
          controller: _presetsScrollController,
          scrollDirection: Axis.horizontal,
          itemCount: GraphPresets.all.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final preset = GraphPresets.all[index];
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _applyPreset(preset),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: MoscaroTokens.isLight
                      ? Colors.white.withValues(alpha: 0.6)
                      : Colors.black.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: MoscaroTokens.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SvgIcon(name: preset.iconName, size: 13, color: accent),
                    const SizedBox(width: 6),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          preset.name,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: MoscaroTokens.textPrimary,
                          ),
                        ),
                        Text(
                          preset.formulaPreview,
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 9.5,
                            color: MoscaroTokens.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DimPill extends StatelessWidget {
  final String label;
  final String icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _DimPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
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
          color: selected ? accent.withValues(alpha: 0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgIcon(
              name: icon,
              size: 12,
              color: selected ? accent : MoscaroTokens.iconInactive,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accent : MoscaroTokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderToolButton extends StatelessWidget {
  final String icon;
  final String? label;
  final String tooltip;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  const _HeaderToolButton({
    required this.icon,
    this.label,
    required this.tooltip,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: label != null ? 8 : 6,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: active ? accent.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active
                  ? accent.withValues(alpha: 0.5)
                  : MoscaroTokens.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgIcon(
                name: icon,
                size: 13,
                color: active ? accent : MoscaroTokens.iconInactive,
              ),
              if (label != null) ...[
                const SizedBox(width: 4),
                Text(
                  label!,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: active ? accent : MoscaroTokens.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
