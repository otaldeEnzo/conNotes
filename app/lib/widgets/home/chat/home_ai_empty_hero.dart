import 'package:flutter/material.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../moscaro_liquid_button.dart';
import '../../svg_icon.dart';

/// Estado de boas-vindas em Liquid Glass com sugestões rápidas inteligentes.
class HomeAiEmptyHero extends StatelessWidget {
  final List<String> suggestions;
  final ValueChanged<String> onSuggestionTap;

  const HomeAiEmptyHero({
    super.key,
    required this.suggestions,
    required this.onSuggestionTap,
  });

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
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 22),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: suggestions.map((s) {
                    return MoscaroLiquidButton(
                      onPressed: () => onSuggestionTap(s),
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
            ],
          ),
        ),
      ),
    );
  }
}
