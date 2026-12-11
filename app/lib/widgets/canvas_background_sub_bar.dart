import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/toolbar_responsive_metrics.dart';
import '../theme/moscaro_theme_controller.dart';
import 'canvas_dot_grid_painter.dart';
import 'moscaro_liquid_pill_selector.dart';
import 'sub_bar_glass_shell.dart';
import 'svg_icon.dart';
import 'toolbar_recessed_group.dart';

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

  static const _scaleOptions = [
    MoscaroLiquidPillItem<double>(value: 18.0, label: 'P', tooltip: 'Escala pequena (18px)'),
    MoscaroLiquidPillItem<double>(value: 28.0, label: 'M', tooltip: 'Escala média (28px)'),
    MoscaroLiquidPillItem<double>(value: 40.0, label: 'G', tooltip: 'Escala grande (40px)'),
    MoscaroLiquidPillItem<double>(value: 56.0, label: 'GG', tooltip: 'Escala extra grande (56px)'),
  ];

  double _nearestScaleValue(double spacing) {
    double best = _scaleOptions.first.value;
    double bestDiff = (spacing - best).abs();
    for (final opt in _scaleOptions) {
      final diff = (spacing - opt.value).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        best = opt.value;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final themeAccent = theme.accentPrimary;
        final isHorizontal = direction == Axis.horizontal;
        final metrics = ToolbarResponsiveMetrics.of(context);
        final double innerExtent = metrics.subBarInnerExtent;

        final backgroundSelector = MoscaroLiquidPillSelector<CanvasBackgroundType>(
          direction: direction,
          selectedValue: currentBackground,
          onSelected: onSelectBackground,
          accentColor: themeAccent,
          itemExtent: isHorizontal ? (80.0 * metrics.scale).clamp(68.0, 88.0) : innerExtent,
          crossAxisExtent: innerExtent,
          iconSize: 12.5,
          fontSize: 10.5,
          stackIconAndLabel: true,
          items: const [
            MoscaroLiquidPillItem(
              value: CanvasBackgroundType.dotGrid,
              label: 'Dot Grid',
              iconName: 'grid',
              tooltip: 'Grade de Pontos (com Glow reativo ao cursor)',
            ),
            MoscaroLiquidPillItem(
              value: CanvasBackgroundType.isometric,
              label: 'Isométrico',
              iconName: 'cube',
              tooltip: 'Grade Isométrica (STEM 3D)',
            ),
            MoscaroLiquidPillItem(
              value: CanvasBackgroundType.pautado,
              label: 'Pautado',
              iconName: 'notebook_lines',
              tooltip: 'Linhas Horizontais (Caderno / Notebook)',
            ),
            MoscaroLiquidPillItem(
              value: CanvasBackgroundType.emBranco,
              label: 'Em Branco',
              iconName: 'blank',
              tooltip: 'Canvas Limpo (Sem grade)',
            ),
          ],
        );

        final bool showSizeSelector =
            currentBackground != CanvasBackgroundType.emBranco && onSelectGridSpacing != null;

        return SubBarGlassShell(
          isHorizontal: isHorizontal,
          enableBlur: MoscaroTokens.enableSubBarsBlur,
          child: Flex(
            direction: direction,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              backgroundSelector,
              if (onSelectGridSpacing != null)
                ClipRect(
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    reverseDuration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: isHorizontal ? Alignment.centerLeft : Alignment.topCenter,
                    child: IgnorePointer(
                      ignoring: !showSizeSelector,
                      child: AnimatedOpacity(
                        opacity: showSizeSelector ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 170),
                        curve: Curves.easeOutCubic,
                        child: AnimatedScale(
                          scale: showSizeSelector ? 1.0 : 0.86,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: isHorizontal ? Alignment.centerLeft : Alignment.topCenter,
                          child: showSizeSelector
                              ? Flex(
                                  direction: direction,
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: isHorizontal ? 5.0 : 0.0,
                                      height: isHorizontal ? 0.0 : 5.0,
                                    ),
                                    ToolbarRecessedGroup(
                                      isHorizontal: isHorizontal,
                                      child: MoscaroLiquidPillSelector<double>(
                                        direction: direction,
                                        selectedValue: _nearestScaleValue(gridSpacing),
                                        onSelected: onSelectGridSpacing!,
                                        accentColor: themeAccent,
                                        itemExtent: isHorizontal
                                            ? (28.0 * metrics.scale).clamp(24.0, 32.0)
                                            : (26.0 * metrics.scale).clamp(22.0, 30.0),
                                        crossAxisExtent: (innerExtent - 2.0).clamp(22.0, 30.0),
                                        borderRadius: 10.0,
                                        fontSize: 10.5,
                                        items: _scaleOptions,
                                      ),
                                    ),
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
              if (onClose != null) ...[
                SizedBox(width: isHorizontal ? 5.0 : 0.0, height: isHorizontal ? 0.0 : 5.0),
                ToolbarRecessedGroup(
                  isHorizontal: isHorizontal,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onClose,
                      child: Padding(
                        padding: const EdgeInsets.all(5.0),
                        child: SvgIcon(
                          name: 'close',
                          size: 12.0,
                          color: MoscaroTokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
