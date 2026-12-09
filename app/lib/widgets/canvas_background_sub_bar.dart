import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'canvas_dot_grid_painter.dart';
import 'svg_icon.dart';

/// Sub-Barra elegante para alternância do estilo de fundo do canvas (Dot Grid, Isométrico, Pautado, Em Branco).
/// Segue 100% o Design System Moscaro v2 (Liquid Glass, SVG puro, sem blocos monolíticos).
class CanvasBackgroundSubBar extends StatelessWidget {
  final CanvasBackgroundType currentBackground;
  final ValueChanged<CanvasBackgroundType> onSelectBackground;
  final double gridSpacing;
  final ValueChanged<double>? onSelectGridSpacing;
  final Axis direction;
  final VoidCallback? onClose;

  const CanvasBackgroundSubBar({
    super.key,
    required this.currentBackground,
    required this.onSelectBackground,
    this.gridSpacing = 28.0,
    this.onSelectGridSpacing,
    this.direction = Axis.horizontal,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final isLight = MoscaroTokens.isLight;
        final themeAccent = theme.accentPrimary;
        final textPrimary = MoscaroTokens.textPrimary;
        final glassTint = MoscaroTokens.glassTint;
        final blur = (MoscaroTokens.enableSubBarsBlur && MoscaroTokens.blurSigma > 0)
            ? MoscaroTokens.blurSigma
            : 0.0;

        final items = [
          (
            type: CanvasBackgroundType.dotGrid,
            label: 'Dot Grid',
            icon: 'grid',
            tooltip: 'Grade de Pontos (com Glow reativo ao cursor)',
          ),
          (
            type: CanvasBackgroundType.isometric,
            label: 'Isométrico',
            icon: 'cube',
            tooltip: 'Grade Isométrica (STEM 3D)',
          ),
          (
            type: CanvasBackgroundType.pautado,
            label: 'Pautado',
            icon: 'notebook_lines',
            tooltip: 'Linhas Horizontais (Caderno / Notebook)',
          ),
          (
            type: CanvasBackgroundType.emBranco,
            label: 'Em Branco',
            icon: 'blank',
            tooltip: 'Canvas Limpo (Sem grade)',
          ),
        ];

        final isHorizontal = direction == Axis.horizontal;
        final int selectedIdx = items.indexWhere((e) => e.type == currentBackground).clamp(0, items.length - 1);
        final bool isEconomy = theme.liquidGlassEconomy;

        final segmented = GlassSegmentedControl(
          segments: [
            for (final item in items)
              GlassSegment(
                label: item.label,
                icon: SvgIcon(
                  name: item.icon,
                  size: 13.0,
                  color: currentBackground == item.type ? themeAccent : MoscaroTokens.textSecondary,
                ),
                semanticLabel: item.tooltip,
              ),
          ],
          selectedIndex: selectedIdx,
          onSegmentSelected: (idx) => onSelectBackground(items[idx].type),
          height: isHorizontal ? 38.0 : 36.0,
          borderRadius: MoscaroTokens.radiusPill,
          quality: MoscaroGlassQuality.current,
          useOwnLayer: false,
          backgroundColor: Colors.transparent,
          indicatorColor: themeAccent.withValues(alpha: isLight ? 0.18 : 0.22),
          activeSelectedColor: themeAccent,
          selectedTextStyle: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: themeAccent,
          ),
          unselectedTextStyle: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: textPrimary,
          ),
          indicatorExpansion: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          indicatorJelly: isEconomy
              ? IndicatorJellyPhysics.disabled
              : const IndicatorJellyPhysics(
                  travelStretch: 0.08,
                  travelStretchDuration: Duration(milliseconds: 190),
                  travelStretchHold: Duration(milliseconds: 40),
                  travelStretchRelaxDuration: Duration(milliseconds: 150),
                  trailingDuration: Duration(milliseconds: 250),
                  trailingBounce: 0.14,
                ),
        );

        Widget content = SizedBox(
          height: isHorizontal ? 40.0 : 38.0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 348.0,
                child: segmented,
              ),
              if (currentBackground != CanvasBackgroundType.emBranco &&
                  onSelectGridSpacing != null) ...[
                const SizedBox(width: 6.0),
                Container(
                  width: 1.0,
                  height: 16.0,
                  color: MoscaroTokens.borderSubtle,
                ),
                const SizedBox(width: 6.0),
                for (final scale in const [
                  ('P', 18.0, 'Escala pequena (18px)'),
                  ('M', 28.0, 'Escala media (28px)'),
                  ('G', 40.0, 'Escala grande (40px)'),
                  ('GG', 56.0, 'Escala extra grande (56px)'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 2.0),
                    child: Tooltip(
                      message: scale.$3,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => onSelectGridSpacing!(scale.$2),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7.0, vertical: 4.0),
                            decoration: BoxDecoration(
                              color: (gridSpacing - scale.$2).abs() < 1.0
                                  ? themeAccent.withValues(alpha: 0.22)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8.0),
                              border: Border.all(
                                color: (gridSpacing - scale.$2).abs() < 1.0
                                    ? themeAccent.withValues(alpha: 0.6)
                                    : Colors.transparent,
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              scale.$1,
                              style: TextStyle(
                                color: (gridSpacing - scale.$2).abs() < 1.0
                                    ? themeAccent
                                    : MoscaroTokens.textSecondary,
                                fontSize: 11.0,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              if (onClose != null) ...[
                const SizedBox(width: 4.0),
                Container(
                  width: 1.0,
                  height: 16.0,
                  color: MoscaroTokens.borderSubtle,
                ),
                const SizedBox(width: 4.0),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClose,
                    child: Padding(
                      padding: const EdgeInsets.all(4.0),
                      child: SvgIcon(
                        name: 'close',
                        size: 12.0,
                        color: MoscaroTokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );

        return content.moscaroV2(
          borderRadius: MoscaroTokens.radiusPill,
          enableBlur: MoscaroTokens.enableSubBarsBlur,
          useOwnLayer: false,
          padding: EdgeInsets.zero,
        );
      },
    );
  }
}

class _BackgroundOptionButton extends StatefulWidget {
  final ({CanvasBackgroundType type, String label, String icon, String tooltip}) item;
  final bool isSelected;
  final Color themeAccent;
  final Color textPrimary;
  final VoidCallback onTap;

  const _BackgroundOptionButton({
    required this.item,
    required this.isSelected,
    required this.themeAccent,
    required this.textPrimary,
    required this.onTap,
  });

  @override
  State<_BackgroundOptionButton> createState() => _BackgroundOptionButtonState();
}

class _BackgroundOptionButtonState extends State<_BackgroundOptionButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final activeBg = widget.isSelected
        ? widget.themeAccent.withValues(alpha: 0.18)
        : (_isHovered ? widget.themeAccent.withValues(alpha: 0.08) : Colors.transparent);
    final activeBorder = widget.isSelected
        ? widget.themeAccent.withValues(alpha: 0.55)
        : (_isHovered ? widget.themeAccent.withValues(alpha: 0.25) : Colors.transparent);
    final activeTextColor = widget.isSelected ? widget.themeAccent : widget.textPrimary;
    final activeIconColor = widget.isSelected ? widget.themeAccent : MoscaroTokens.textSecondary;

    return Tooltip(
      message: widget.item.tooltip,
      decoration: BoxDecoration(
        color: MoscaroTokens.glassTint,
        borderRadius: BorderRadius.circular(8.0),
        border: Border.all(color: MoscaroTokens.borderGlow, width: 0.8),
      ),
      textStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 11.0,
        color: widget.textPrimary,
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
            decoration: BoxDecoration(
              color: activeBg,
              borderRadius: BorderRadius.circular(14.0),
              border: Border.all(color: activeBorder, width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgIcon(
                  name: widget.item.icon,
                  size: 13.0,
                  color: activeIconColor,
                ),
                const SizedBox(width: 5.0),
                Text(
                  widget.item.label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11.5,
                    fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: activeTextColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
