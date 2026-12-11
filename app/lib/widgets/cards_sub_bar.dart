import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/toolbar_responsive_metrics.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'sub_bar_glass_shell.dart';
import 'svg_icon.dart';
import 'toolbar_recessed_group.dart';

enum CardTypePreset {
  generalMarkdownLatex,
  media,
  pdf,
  graph,
  table,
}

/// Sub-Barra de Criação de Cards no Canvas (100% Moscaro Liquid Glass).
class CardsSubBar extends StatelessWidget {
  final bool isVisible;
  final CardTypePreset? activePreset;
  final ValueChanged<CardTypePreset> onSelectPreset;
  final Axis direction;

  const CardsSubBar({
    super.key,
    required this.isVisible,
    this.activePreset,
    required this.onSelectPreset,
    this.direction = Axis.horizontal,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final themeAccent = MoscaroThemeController.instance.currentTheme.accentPrimary;

        final items = [
          {
            'preset': CardTypePreset.generalMarkdownLatex,
            'icon': 'card',
            'label': 'Markdown & LaTeX',
            'desc': 'Texto rico, equações e diagramas',
          },
          {
            'preset': CardTypePreset.media,
            'icon': 'image',
            'label': 'Mídia',
            'desc': 'Imagens, diagramas e GIFs (Upload ou Ctrl+V)',
          },
          {
            'preset': CardTypePreset.pdf,
            'icon': 'pdf',
            'label': 'PDF STEM',
            'desc': 'Visualização contínua ou página única (Upload, Drag&Drop ou Ctrl+V)',
          },
          {
            'preset': CardTypePreset.graph,
            'icon': 'activity',
            'label': 'Gráfico 2D/3D',
            'desc': 'Plotador interativo de funções 2D e superfícies 3D',
          },
          {
            'preset': CardTypePreset.table,
            'icon': 'grid',
            'label': 'Tabela',
            'desc': 'Planilha científica com fórmulas, LaTeX e plotagem de colunas',
          },
        ];

        final isHorizontal = direction == Axis.horizontal;
        final isLight = MoscaroTokens.isLight;
        final metrics = ToolbarResponsiveMetrics.of(context);
        final Color activeIconColor = (!isLight && themeAccent.computeLuminance() < 0.25)
            ? Color.lerp(themeAccent, Colors.white, 0.38)!
            : themeAccent;

        return SubBarGlassShell(
          isHorizontal: isHorizontal,
          enableBlur: MoscaroTokens.enableSubBarsBlur,
          child: MoscaroSleekScrollbar(
            scrollDirection: direction,
            thumbVisibility: false,
            child: SingleChildScrollView(
              scrollDirection: direction,
              child: ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                child: Flex(
                  direction: direction,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final item in items) ...[
                      Builder(
                        builder: (ctx) {
                          final preset = item['preset'] as CardTypePreset;
                          final isSel = activePreset == preset;
                          final isMobile = metrics.isCompact;
                          final String labelText = isMobile
                              ? (item['label'] as String)
                                  .replaceAll('Card de ', '')
                                  .replaceAll('Card ', '')
                              : item['label'] as String;

                          final content = Padding(
                            padding: isHorizontal
                                ? EdgeInsets.symmetric(horizontal: isMobile ? 6 : 8, vertical: 3)
                                : const EdgeInsets.all(4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SvgIcon(
                                  name: item['icon'] as String,
                                  size: 13.5,
                                  color: isSel ? activeIconColor : MoscaroTokens.textSecondary,
                                ),
                                if (isHorizontal) ...[
                                  const SizedBox(width: 5),
                                  Text(
                                    labelText,
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: isMobile ? 10.0 : 11.0,
                                      fontWeight: isSel ? FontWeight.w600 : FontWeight.w500,
                                      color: isSel ? MoscaroTokens.textPrimary : MoscaroTokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );

                          final bool useLiquid = isSel && MoscaroGlassQuality.current != GlassQuality.minimal;

                          return Tooltip(
                            message: '${item['label']}\n${item['desc']}\nClique no canvas para inserir.',
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  onSelectPreset(preset);
                                },
                                child: useLiquid
                                    ? AdaptiveGlass(
                                        shape: const LiquidRoundedSuperellipse(borderRadius: 14),
                                        quality: MoscaroGlassQuality.current,
                                        useOwnLayer: true,
                                        allowElevation: false,
                                        settings: MoscaroGlassPreset.activeLens(tintColor: themeAccent),
                                        child: content,
                                      )
                                    : Container(
                                        decoration: isSel
                                            ? BoxDecoration(
                                                color: themeAccent.withValues(alpha: 0.18),
                                                borderRadius: BorderRadius.circular(14),
                                                border: Border.all(
                                                  color: themeAccent.withValues(alpha: 0.45),
                                                  width: 1.0,
                                                ),
                                              )
                                            : null,
                                        child: content,
                                      ),
                              ),
                            ),
                          );
                        },
                      ),
                      if (item != items.last)
                        SizedBox(width: isHorizontal ? 3 : 0, height: isHorizontal ? 0 : 3),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
