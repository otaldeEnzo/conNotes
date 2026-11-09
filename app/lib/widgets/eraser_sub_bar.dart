import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import 'ink_models.dart';
import 'svg_icon.dart';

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
    final dividerColor = isLight ? Colors.black12 : Colors.white12;
    final idleBorderColor = isLight ? Colors.black26 : Colors.white24;

    final isHorizontal = direction == Axis.horizontal;

    Widget buildDivider() => Container(
          width: isHorizontal ? 1 : 18,
          height: isHorizontal ? 18 : 1,
          color: dividerColor,
        );

    Widget buildGap(double size) => SizedBox(
          width: isHorizontal ? size : 0,
          height: isHorizontal ? 0 : size,
        );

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
                  // 1. Botão: Borracha de Traço Inteiro
                  _buildModeButton(
                    mode: EraserMode.stroke,
                    label: 'Traço',
                    assetName: 'eraser',
                    isSelected: activeMode == EraserMode.stroke,
                    isHorizontal: isHorizontal,
                  ),
                  buildGap(4),

                  // 2. Botão: Borracha de Precisão / Segmentos
                  _buildModeButton(
                    mode: EraserMode.precision,
                    label: 'Precisão',
                    assetName: 'eraser',
                    isSelected: activeMode == EraserMode.precision,
                    isHorizontal: isHorizontal,
                  ),
                  buildGap(6),

                  buildDivider(),
                  buildGap(6),

                  // 3. Quatro Presets Rápidos de Tamanho
                  for (final preset in sizePresets)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isHorizontal ? 2 : 0,
                        vertical: isHorizontal ? 0 : 2,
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
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            alignment: Alignment.center,
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: (radius - preset).abs() < 3.0
                                    ? MoscaroTokens.auroraBlue.withValues(alpha: 0.25)
                                    : Colors.transparent,
                                border: Border.all(
                                  color: (radius - preset).abs() < 3.0
                                      ? MoscaroTokens.auroraBlue
                                      : idleBorderColor,
                                  width: (radius - preset).abs() < 3.0 ? 1.4 : 1.0,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Container(
                                width: (preset / 96.0 * 10.0).clamp(3.0, 10.0),
                                height: (preset / 96.0 * 10.0).clamp(3.0, 10.0),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: (radius - preset).abs() < 3.0
                                      ? MoscaroTokens.auroraBlue
                                      : textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                  if (isHorizontal) ...[
                    buildGap(4),
                    // 4. Slider Contínuo com Snap Magnético (Horizontal)
                    SizedBox(
                      width: (MediaQuery.sizeOf(context).width * 0.20).clamp(70.0, 120.0),
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.5,
                          activeTrackColor: MoscaroTokens.auroraBlue,
                          inactiveTrackColor: idleBorderColor,
                          thumbColor: MoscaroTokens.auroraBlue,
                          overlayColor: MoscaroTokens.auroraBlue.withValues(alpha: 0.2),
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                        ),
                        child: Slider(
                          value: radius.clamp(6.0, 120.0),
                          min: 6.0,
                          max: 120.0,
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

                    // Label com o tamanho atual em px
                    Text(
                      '${radius.round()}px',
                      style: TextStyle(
                        color: textSecondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ] else ...[
                    buildGap(4),
                    // 4. Slider Contínuo com Snap Magnético (Vertical)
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
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3.0,
                            activeTrackColor: MoscaroTokens.auroraBlue,
                            inactiveTrackColor: idleBorderColor,
                            thumbColor: MoscaroTokens.auroraBlue,
                            overlayColor: MoscaroTokens.auroraBlue.withValues(alpha: 0.2),
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                          ),
                          child: Slider(
                            value: radius.clamp(6.0, 120.0),
                            min: 6.0,
                            max: 120.0,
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
                    ),
                  ],

                  buildGap(6),
                  buildDivider(),
                  buildGap(6),

                  // 5. Toggle: Apagar apenas marca-texto
                  Tooltip(
                    message: 'Apenas Marca-Texto',
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => onToggleHighlighterOnly(!eraseHighlighterOnly),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: isHorizontal
                              ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                              : const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: eraseHighlighterOnly
                                ? MoscaroTokens.auroraAmber.withValues(alpha: 0.2)
                                : Colors.transparent,
                            border: Border.all(
                              color: eraseHighlighterOnly
                                  ? MoscaroTokens.auroraAmber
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
                                            : textSecondary.withValues(alpha: 0.5),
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
                ],
              ),
            ).moscaroV2(
              borderRadius: MoscaroTokens.radiusPill,
              enableBlur: MoscaroTokens.enableSubBarsBlur,
              padding: EdgeInsets.zero,
            ),
          ),
        );
  }

  Widget _buildModeButton({
    required EraserMode mode,
    required String label,
    required String assetName,
    required bool isSelected,
    required bool isHorizontal,
  }) {
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;

    return Tooltip(
      message: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => onSelectMode(mode),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: isHorizontal
                ? const EdgeInsets.symmetric(horizontal: 5, vertical: 2)
                : const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: isSelected
                  ? MoscaroTokens.auroraBlue.withValues(alpha: 0.18)
                  : Colors.transparent,
              border: Border.all(
                color: isSelected ? MoscaroTokens.auroraBlue : Colors.transparent,
                width: 1.0,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: MoscaroTokens.auroraBlue.withValues(alpha: 0.3),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgIcon(
                  name: assetName,
                  size: 13,
                  color: isSelected ? MoscaroTokens.auroraBlue : textSecondary,
                ),
                if (isHorizontal) ...[
                  const SizedBox(width: 3),
                  Text(
                    label,
                    style: TextStyle(
                      color: isSelected ? textPrimary : textSecondary,
                      fontSize: 10.5,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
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
