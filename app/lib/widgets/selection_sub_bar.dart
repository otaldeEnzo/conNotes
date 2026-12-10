import 'package:flutter/material.dart';
import '../theme/moscaro_theme_controller.dart';
import 'moscaro_liquid_pill_selector.dart';
import 'selection_models.dart';
import 'sub_bar_glass_shell.dart';
import 'toolbar_recessed_group.dart';

/// Sub-Barra Flutuante de Seleção (Vidro Líquido Moscaro v2).
/// Surge centralizada acima da Toolbar quando a ferramenta de seleção está ativa.
class SelectionSubBar extends StatelessWidget {
  final bool isVisible;
  final SelectionType activeType;
  final ValueChanged<SelectionType> onSelectType;
  final Axis direction;

  const SelectionSubBar({
    super.key,
    required this.isVisible,
    required this.activeType,
    required this.onSelectType,
    this.direction = Axis.horizontal,
  });

  @override
  Widget build(BuildContext context) {
    final isHorizontal = direction == Axis.horizontal;
    final theme = MoscaroThemeController.instance.currentTheme;

    return IgnorePointer(
      ignoring: !isVisible,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 100),
        opacity: isVisible ? 1.0 : 0.0,
        child: SubBarGlassShell(
          isHorizontal: isHorizontal,
          child: ToolbarRecessedGroup(
            isHorizontal: isHorizontal,
            child: MoscaroLiquidPillSelector<SelectionType>(
              direction: direction,
              selectedValue: activeType,
              onSelected: onSelectType,
              accentColor: theme.accentPrimary,
              itemExtent: isHorizontal ? 104.0 : 32.0,
              crossAxisExtent: 28.0,
              iconSize: 14.0,
              fontSize: 11.5,
              items: const [
                MoscaroLiquidPillItem(
                  value: SelectionType.rectangle,
                  label: 'Retângulo',
                  iconName: 'select_rect',
                  tooltip: 'Seleção Retangular',
                ),
                MoscaroLiquidPillItem(
                  value: SelectionType.lasso,
                  label: 'Laço',
                  iconName: 'select_lasso',
                  tooltip: 'Seleção por Laço Livre',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
