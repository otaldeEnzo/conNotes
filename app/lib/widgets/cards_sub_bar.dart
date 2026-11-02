import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'svg_icon.dart';

enum CardTypePreset {
  generalMarkdownLatex,
  media,
  pdf,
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
        final themeAccent = MoscaroTokens.auroraBlue;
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
        ];

        final isHorizontal = direction == Axis.horizontal;

        Widget content = Container(
          height: isHorizontal ? 46 : null,
          width: isHorizontal ? null : 46,
          padding: isHorizontal
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4)
              : const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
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

                      return Tooltip(
                        message: '${item['label']}\n${item['desc']}\nClique no canvas para inserir.',
                        child: InkWell(
                          onTap: () => onSelectPreset(preset),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: isHorizontal
                                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
                                : const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? themeAccent.withValues(alpha: 0.18)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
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
                                  size: 16,
                                  color: isSel ? themeAccent : textPrimary,
                                ),
                                if (isHorizontal) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    item['label'] as String,
                                    style: TextStyle(
                                      color: isSel ? themeAccent : textPrimary,
                                      fontSize: 12,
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
