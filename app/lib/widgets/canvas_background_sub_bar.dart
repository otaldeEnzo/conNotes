import 'package:flutter/material.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'canvas_dot_grid_painter.dart';
import 'moscaro_liquid_pill_selector.dart';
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

        final backgroundSelector = MoscaroLiquidPillSelector<CanvasBackgroundType>(
          direction: direction,
          selectedValue: currentBackground,
          onSelected: onSelectBackground,
          accentColor: themeAccent,
          itemExtent: isHorizontal ? 84.0 : 36.0,
          crossAxisExtent: isHorizontal ? 38.0 : 36.0,
          iconSize: 13.0,
          fontSize: 11.0,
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

        final Widget content = Padding(
          padding: isHorizontal
              ? const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0)
              : const EdgeInsets.symmetric(horizontal: 2.0, vertical: 4.0),
          child: Flex(
            direction: direction,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              backgroundSelector,
              if (currentBackground != CanvasBackgroundType.emBranco &&
                  onSelectGridSpacing != null) ...[
                SizedBox(width: isHorizontal ? 5.0 : 0.0, height: isHorizontal ? 0.0 : 5.0),
                Container(
                  width: isHorizontal ? 1.0 : 16.0,
                  height: isHorizontal ? 16.0 : 1.0,
                  color: MoscaroTokens.borderSubtle,
                ),
                SizedBox(width: isHorizontal ? 5.0 : 0.0, height: isHorizontal ? 0.0 : 5.0),
                MoscaroLiquidPillSelector<double>(
                  direction: direction,
                  selectedValue: _nearestScaleValue(gridSpacing),
                  onSelected: onSelectGridSpacing!,
                  accentColor: themeAccent,
                  itemExtent: isHorizontal ? 30.0 : 28.0,
                  crossAxisExtent: isHorizontal ? 30.0 : 32.0,
                  borderRadius: 10.0,
                  fontSize: 10.5,
                  items: _scaleOptions,
                ),
              ],
              if (onClose != null) ...[
                SizedBox(width: isHorizontal ? 4.0 : 0.0, height: isHorizontal ? 0.0 : 4.0),
                Container(
                  width: isHorizontal ? 1.0 : 16.0,
                  height: isHorizontal ? 16.0 : 1.0,
                  color: MoscaroTokens.borderSubtle,
                ),
                SizedBox(width: isHorizontal ? 4.0 : 0.0, height: isHorizontal ? 0.0 : 4.0),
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
