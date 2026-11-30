import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import 'stem_ruler_model.dart';
import 'svg_icon.dart';

/// Sub-Barra Flutuante de Instrumentos de Medição STEM (Régua e Transferidor).
/// Estilizada universalmente no padrão Moscaro v2.
/// Aparece centralizada acima da Toolbar quando o modo de medição está aberto.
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
        child: Container(
              height: isHorizontal ? 32 : null,
              width: isHorizontal ? null : 32,
              padding: isHorizontal
                  ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                  : const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
              child: Flex(
                direction: direction,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. Botão Régua Linear
                  _buildToolButton(
                    type: MeasurementToolType.ruler,
                    label: 'Régua Linear',
                    assetName: 'ruler',
                    isSelected: activeTool == MeasurementToolType.ruler,
                    isHorizontal: isHorizontal,
                  ),
                  SizedBox(width: isHorizontal ? 6 : 0, height: isHorizontal ? 0 : 6),

                  Container(
                    width: isHorizontal ? 1 : 18,
                    height: isHorizontal ? 16 : 1,
                    color: Colors.white12,
                  ),
                  SizedBox(width: isHorizontal ? 6 : 0, height: isHorizontal ? 0 : 6),

                  // 2. Botão Transferidor
                  _buildToolButton(
                    type: MeasurementToolType.protractor,
                    label: 'Transferidor',
                    assetName: 'protractor',
                    isSelected: activeTool == MeasurementToolType.protractor,
                    isHorizontal: isHorizontal,
                  ),
                ],
              ),
            ).moscaroV2(
              borderRadius: MoscaroTokens.radiusPill,
              padding: EdgeInsets.zero,
              useOwnLayer: false,
            ),
          ),
        );
  }

  Widget _buildToolButton({
    required MeasurementToolType type,
    required String label,
    required String assetName,
    required bool isSelected,
    required bool isHorizontal,
  }) {
    return Tooltip(
      message: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => onSelectTool(type),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: isHorizontal
                ? const EdgeInsets.symmetric(horizontal: 10, vertical: 3)
                : const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: isSelected
                  ? MoscaroTokens.auroraBlue.withValues(alpha: 0.22)
                  : Colors.transparent,
              border: Border.all(
                color: isSelected
                    ? MoscaroTokens.auroraBlue.withValues(alpha: 0.7)
                    : Colors.transparent,
                width: 1.2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgIcon(
                  assetName: assetName,
                  size: 16,
                  color: isSelected ? MoscaroTokens.auroraBlue : Colors.white70,
                ),
                if (isHorizontal) ...[
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: isSelected ? MoscaroTokens.auroraBlue : Colors.white70,
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
