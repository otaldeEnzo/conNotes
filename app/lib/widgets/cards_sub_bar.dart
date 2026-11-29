import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'svg_icon.dart';

enum CardTypePreset {
  generalMarkdownLatex,
  media,
  pdf,
  graph,
  table,
}

/// Sub-Barra de Criação de Cards no Canvas (100% Moscaro Glass).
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
        final isLight = MoscaroTokens.isLight;
        final themeAccent = MoscaroThemeController.instance.currentTheme.accentPrimary;
        final textPrimary = MoscaroTokens.textPrimary;
        final glassTint = MoscaroTokens.glassTint;
        final blur = (MoscaroTokens.enableSubBarsBlur && MoscaroTokens.blurSigma > 0)
            ? MoscaroTokens.blurSigma
            : 0.0;

        final items = [
          {
            'preset': CardTypePreset.generalMarkdownLatex,
            'icon': 'card',
            'label': 'Card Markdown & LaTeX',
            'desc': 'Texto rico, equações e diagramas',
          },
          {
            'preset': CardTypePreset.media,
            'icon': 'image',
            'label': 'Card de Mídia',
            'desc': 'Imagens, diagramas e GIFs (Upload ou Ctrl+V)',
          },
          {
            'preset': CardTypePreset.pdf,
            'icon': 'pdf',
            'label': 'Card PDF STEM',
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
            'label': 'Tabela / Planilha',
            'desc': 'Planilha científica com fórmulas, LaTeX e plotagem de colunas',
          },
        ];

        final isHorizontal = direction == Axis.horizontal;

        Widget content = Container(
          height: isHorizontal ? 32 : null,
          width: isHorizontal ? null : 32,
          padding: isHorizontal
              ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
              : const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          decoration: BoxDecoration(
            color: isLight
                ? const Color(0xFFF8FAFC).withValues(alpha: 0.92)
                : glassTint,
            borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
            border: Border.all(
              color: isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: MoscaroSleekScrollbar(
            scrollDirection: direction,
            thumbVisibility: false,
            child: SingleChildScrollView(
              scrollDirection: direction,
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

                      return Tooltip(
                        message: '${item['label']}\n${item['desc']}\nClique no canvas para inserir.',
                        child: InkWell(
                          onTap: () => onSelectPreset(preset),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: isHorizontal
                                ? EdgeInsets.symmetric(horizontal: isMobile ? 6 : 8, vertical: 2)
                                : const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? themeAccent.withValues(alpha: 0.18)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSel ? themeAccent : Colors.transparent,
                                width: 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SvgIcon(
                                  name: item['icon'] as String,
                                  size: 14,
                                  color: isSel ? themeAccent : textPrimary,
                                ),
                                if (isHorizontal) ...[
                                  const SizedBox(width: 4),
                                  Text(
                                    isMobile
                                        ? (item['label'] as String).replaceAll('Card de ', '').replaceAll('Card ', '')
                                        : item['label'] as String,
                                    style: TextStyle(
                                      color: isSel ? themeAccent : textPrimary,
                                      fontSize: isMobile ? 10 : 11,
                                      fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (item != items.last)
                    SizedBox(width: isHorizontal ? 4 : 0, height: isHorizontal ? 0 : 4),
                ],
              ],
            ),
          ),
          ),
            );

        return ClipRRect(
          borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
          child: blur > 0
              ? BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: blur,
                    sigmaY: blur,
                  ),
                  child: content,
                )
              : content,
        );
      },
    );
  }
}
