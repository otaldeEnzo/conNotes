import 'package:flutter/material.dart';
import 'moscaro_liquid_pill_selector.dart';
import 'stem_ruler_model.dart';
import 'sub_bar_glass_shell.dart';
import 'toolbar_recessed_group.dart';

/// Sub-Barra Flutuante de Instrumentos de Medição STEM (Régua e Transferidor).
/// Estilizada universalmente no padrão Moscaro v2 Liquid Glass.
class RulerSubBar extends StatelessWidget {
  final bool isVisible;
  final MeasurementToolType activeTool;
  final ValueChanged<MeasurementToolType> onSelectTool;
  final Axis direction;

  const RulerSubBar({
    super.key,
    required this.isVisible,
    required this.activeTool,
    required this.onSelectTool,
    this.direction = Axis.horizontal,
  });

  @override
  Widget build(BuildContext context) {
    final isHorizontal = direction == Axis.horizontal;

    return IgnorePointer(
      ignoring: !isVisible,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 100),
        opacity: isVisible ? 1.0 : 0.0,
        child: SubBarGlassShell(
          isHorizontal: isHorizontal,
          child: ToolbarRecessedGroup(
            isHorizontal: isHorizontal,
            child: MoscaroLiquidPillSelector<MeasurementToolType>(
              direction: direction,
              selectedValue: activeTool,
              onSelected: onSelectTool,
              itemExtent: isHorizontal ? 108.0 : 28.0,
              crossAxisExtent: isHorizontal ? 28.0 : 28.0,
              iconSize: 15.0,
              fontSize: 11.5,
              showLabelWhenHorizontal: true,
              items: const [
                MoscaroLiquidPillItem(
                  value: MeasurementToolType.ruler,
                  label: 'Régua Linear',
                  iconName: 'ruler',
                  tooltip: 'Régua Linear',
                ),
                MoscaroLiquidPillItem(
                  value: MeasurementToolType.protractor,
                  label: 'Transferidor',
                  iconName: 'protractor',
                  tooltip: 'Transferidor',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
