import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'moscaro_liquid_button.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'sub_bar_glass_shell.dart';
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
                          final isMobile = MediaQuery.sizeOf(ctx).width < 600;
                          final String labelText = isMobile
                              ? (item['label'] as String)
                                  .replaceAll('Card de ', '')
                                  .replaceAll('Card ', '')
                              : item['label'] as String;

                          return MoscaroLiquidButton(
                            onPressed: () => onSelectPreset(preset),
                            isSelected: isSel,
                            accentColor: themeAccent,
                            iconName: item['icon'] as String,
                            label: isHorizontal ? labelText : null,
                            iconSize: 13.5,
                            fontSize: isMobile ? 10.0 : 11.0,
                            tooltip: '${item['label']}\n${item['desc']}\nClique no canvas para inserir.',
                            padding: isHorizontal
                                ? EdgeInsets.symmetric(horizontal: isMobile ? 5 : 7, vertical: 3)
                                : const EdgeInsets.all(4),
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
