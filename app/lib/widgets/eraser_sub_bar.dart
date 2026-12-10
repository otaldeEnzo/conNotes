import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter/services.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import 'ink_models.dart';
import 'moscaro_liquid_pill_selector.dart';
import 'svg_icon.dart';
import 'sub_bar_glass_shell.dart';
import 'toolbar_recessed_group.dart';

/// Sub-Barra Flutuante da Borracha (Vidro Líquido Moscaro v2).
/// Surge centralizada acima da Toolbar principal quando a borracha está ativa.
class EraserSubBar extends StatelessWidget {
  final bool isVisible;
  final EraserMode activeMode;
  final double radius;
  final bool eraseHighlighterOnly;
  final ValueChanged<EraserMode> onSelectMode;
  final ValueChanged<double> onChangeRadius;
  final ValueChanged<bool> onToggleHighlighterOnly;
  final Axis direction;

  static const List<double> sizePresets = [12.0, 24.0, 48.0, 96.0];

  const EraserSubBar({
    super.key,
    required this.isVisible,
    required this.activeMode,
    required this.radius,
    required this.eraseHighlighterOnly,
    required this.onSelectMode,
    required this.onChangeRadius,
    required this.onToggleHighlighterOnly,
    this.direction = Axis.horizontal,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final textSecondary = MoscaroTokens.textSecondary;

    final isHorizontal = direction == Axis.horizontal;

    Widget buildGap(double size) => SizedBox(
          width: isHorizontal ? size : 0,
          height: isHorizontal ? 0 : size,
        );

    return IgnorePointer(
      ignoring: !isVisible,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 100),
        opacity: isVisible ? 1.0 : 0.0,
        child: SubBarGlassShell(
          isHorizontal: isHorizontal,
          enableBlur: MoscaroTokens.enableSubBarsBlur,
          child: Flex(
            direction: direction,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 1. Seletor Líquido: Traço vs Precisão
              MoscaroLiquidPillSelector<EraserMode>(
                direction: direction,
                selectedValue: activeMode,
                onSelected: onSelectMode,
                itemExtent: isHorizontal ? 82.0 : 28.0,
                crossAxisExtent: isHorizontal ? 28.0 : 28.0,
                iconSize: 13.0,
                fontSize: 10.5,
                showLabelWhenHorizontal: true,
                items: const [
                  MoscaroLiquidPillItem(
                    value: EraserMode.stroke,
                    label: 'Traço',
                    iconName: 'eraser',
                    tooltip: 'Borracha de Traço Inteiro',
                  ),
                  MoscaroLiquidPillItem(
                    value: EraserMode.precision,
                    label: 'Precisão',
                    iconName: 'eraser',
                    tooltip: 'Borracha de Precisão',
                  ),
                ],
              ),
              buildGap(5),

              // 3 & 4. Cápsula de Espessura (4 Presets + Slider + Label)
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                child: Flex(
                  direction: direction,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final preset in sizePresets)
                      Builder(
                        builder: (context) {
                          final bool isSelected = (radius - preset).abs() < 3.0;
                          return Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: isHorizontal ? 1.5 : 0,
                              vertical: isHorizontal ? 0 : 1.5,
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  onChangeRadius(preset);
                                },
                                child: Container(
                                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                  alignment: Alignment.center,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    width: 21,
                                    height: 21,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isSelected
                                          ? MoscaroTokens.auroraBlue.withValues(alpha: 0.24)
                                          : Colors.transparent,
                                      border: isSelected
                                          ? Border.all(
                                              color: MoscaroTokens.auroraBlue.withValues(alpha: 0.70),
                                              width: 1.0,
                                            )
                                          : null,
                                      boxShadow: isSelected
                                          ? [
                                              BoxShadow(
                                                color: MoscaroTokens.auroraBlue.withValues(alpha: 0.28),
                                                blurRadius: 8,
                                              ),
                                            ]
                                          : null,
                                    ),
                                    alignment: Alignment.center,
                                    child: Container(
                                      width: (preset / 96.0 * 10.0).clamp(3.0, 10.0),
                                      height: (preset / 96.0 * 10.0).clamp(3.0, 10.0),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isSelected
                                            ? MoscaroTokens.auroraBlue
                                            : textSecondary.withValues(alpha: 0.85),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    if (isHorizontal) ...[
                      buildGap(4),
                      SizedBox(
                        width: (MediaQuery.sizeOf(context).width * 0.20).clamp(70.0, 120.0),
                        child: GlassSlider(
                          value: radius.clamp(6.0, 120.0),
                          min: 6.0,
                          max: 120.0,
                          trackHeight: 5.0,
                          thumbRadius: 6.5,
                          activeColor: MoscaroTokens.auroraBlue,
                          inactiveColor: isLight
                              ? Colors.black.withValues(alpha: 0.14)
                              : Colors.white.withValues(alpha: 0.14),
                          thumbColor: MoscaroTokens.auroraBlue,
                          quality: MoscaroGlassQuality.current,
                          useOwnLayer: false,
                          onChanged: (val) {
                            double snapped = val;
                            for (final p in sizePresets) {
                              if ((val - p).abs() <= 4.0) {
                                snapped = p;
                                break;
                              }
                            }
                            onChangeRadius(snapped);
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Text(
                          '${radius.round()}px',
                          style: TextStyle(
                            color: textSecondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ] else ...[
                      buildGap(4),
                      Text(
                        '${radius.round()}px',
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      buildGap(2),
                      SizedBox(
                        width: 30,
                        height: 80,
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: GlassSlider(
                            value: radius.clamp(6.0, 120.0),
                            min: 6.0,
                            max: 120.0,
                            trackHeight: 3.5,
                            thumbRadius: 6.0,
                            activeColor: MoscaroTokens.auroraBlue,
                            inactiveColor: MoscaroTokens.borderSubtle,
                            thumbColor: MoscaroTokens.auroraBlue,
                            quality: MoscaroGlassQuality.current,
                            useOwnLayer: false,
                            onChanged: (val) {
                              double snapped = val;
                              for (final p in sizePresets) {
                                if ((val - p).abs() <= 4.0) {
                                  snapped = p;
                                  break;
                                }
                              }
                              onChangeRadius(snapped);
                            },
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              buildGap(5),

              // 5. Toggle: Apagar apenas marca-texto em cápsula própria
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                activeGlowColor: eraseHighlighterOnly ? MoscaroTokens.auroraAmber : null,
                child: Tooltip(
                  message: 'Apenas Marca-Texto',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => onToggleHighlighterOnly(!eraseHighlighterOnly),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: isHorizontal
                            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5)
                            : const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: eraseHighlighterOnly
                              ? MoscaroTokens.auroraAmber.withValues(alpha: 0.22)
                              : Colors.transparent,
                          border: Border.all(
                            color: eraseHighlighterOnly
                                ? MoscaroTokens.auroraAmber.withValues(alpha: 0.85)
                                : Colors.transparent,
                            width: 1.0,
                          ),
                        ),
                        child: isHorizontal
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: eraseHighlighterOnly
                                          ? MoscaroTokens.auroraAmber
                                          : textSecondary.withValues(alpha: 0.55),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'Só Marca-Texto',
                                    style: TextStyle(
                                      color: eraseHighlighterOnly
                                          ? MoscaroTokens.auroraAmber
                                          : textSecondary,
                                      fontSize: 11,
                                      fontWeight: eraseHighlighterOnly
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              )
                            : SvgIcon(
                                name: 'highlighter',
                                size: 15,
                                color: eraseHighlighterOnly
                                    ? MoscaroTokens.auroraAmber
                                    : textSecondary.withValues(alpha: 0.6),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
          ),
        );
  }
}
