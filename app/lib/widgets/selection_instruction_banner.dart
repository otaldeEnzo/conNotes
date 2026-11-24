import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'moscaro_window_title_bar.dart';
import 'svg_icon.dart';

/// Barra de instrução padronizada (Moscaro v2 + Tema Ativo) para etapas de
/// seleção de área no canvas (Motor CAS e Painel Lateral de IA).
/// Posiciona-se automaticamente abaixo da TabBar em qualquer tamanho de tela.
class SelectionInstructionBanner extends StatelessWidget {
  final String iconName;
  final String message;
  final VoidCallback onCancel;
  final List<Widget> trailing;

  const SelectionInstructionBanner({
    super.key,
    required this.iconName,
    required this.message,
    required this.onCancel,
    this.trailing = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final tabBarTop = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
        ? math.max(10.0, MediaQuery.paddingOf(context).top + 6.0)
        : 48.0;

    return Positioned(
      top: tabBarTop + 52.0,
      left: 16,
      right: 16,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              SvgIcon(name: iconName, size: 16, color: accent),
              Text(
                message,
                style: TextStyle(
                  color: MoscaroTokens.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.none,
                ),
              ),
              ...trailing,
              GestureDetector(
                onTap: onCancel,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: MoscaroTokens.isLight
                        ? Colors.black.withValues(alpha: 0.06)
                        : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Cancelar (Esc)',
                    style: TextStyle(
                      color: MoscaroTokens.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ],
          ).moscaroV2(
            borderRadius: MoscaroTokens.radiusPill,
            borderColor: accent.withValues(alpha: 0.45),
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
          ),
        ),
      ),
    );
  }
}
