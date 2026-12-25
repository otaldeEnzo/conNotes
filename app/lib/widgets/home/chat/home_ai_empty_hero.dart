import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../../theme/moscaro_glass_preset.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_extension.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../moscaro_liquid_button.dart';
import '../../svg_icon.dart';

/// Estado de boas-vindas em Liquid Glass com sugestões rápidas inteligentes
/// e dica dispensável (`GlassTip.inline` da `liquid_glass_widgets 1.33.0`).
class HomeAiEmptyHero extends StatefulWidget {
  final List<String> suggestions;
  final ValueChanged<String> onSuggestionTap;

  const HomeAiEmptyHero({
    super.key,
    required this.suggestions,
    required this.onSuggestionTap,
  });

  @override
  State<HomeAiEmptyHero> createState() => _HomeAiEmptyHeroState();
}

class _HomeAiEmptyHeroState extends State<HomeAiEmptyHero> {
  static bool _tipDismissedInSession = false;

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isLight = MoscaroTokens.isLight;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: isLight ? 0.14 : 0.18),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.5),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: isLight ? 0.15 : 0.25),
                      blurRadius: 24,
                      spreadRadius: -4,
                    ),
                  ],
                ),
                child: Center(
                  child: SvgIcon(name: 'ai', size: 26, color: accent),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'O que vamos explorar hoje?',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: MoscaroTokens.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Pergunte sobre qualquer nota, peça resumos, gere novas notas estruturadas ou organize seus cadernos.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: MoscaroTokens.textSecondary,
                ),
              ),
              if (widget.suggestions.isNotEmpty) ...[
                const SizedBox(height: 22),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.suggestions.map((s) {
                    return MoscaroLiquidButton(
                      onPressed: () => widget.onSuggestionTap(s),
                      iconName: 'ai',
                      iconSize: 12.5,
                      label: s,
                      fontSize: 11.8,
                      height: 34,
                      borderRadius: MoscaroTokens.radiusPill,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    );
                  }).toList(),
                ),
              ],
              if (!_tipDismissedInSession) ...[
                const SizedBox(height: 22),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: GlassTip.inline(
                    title: 'Atalho rápido',
                    message:
                        'Use Enter para enviar e Shift+Enter para quebrar linha. Você também pode anexar imagens e PDFs.',
                    icon: SvgIcon(name: 'ai', size: 16, color: accent),
                    borderRadius: 18,
                    settings: MoscaroGlassPreset.surface(),
                    quality: MoscaroGlassQuality.current,
                    onDismiss: () {
                      setState(() => _tipDismissedInSession = true);
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
