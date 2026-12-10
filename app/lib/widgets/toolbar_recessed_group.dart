import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';

/// Cápsula interna rebaixada ("recessed well") para agrupar blocos funcionais
/// dentro de barras Liquid Glass, criando profundidade tátil e ritmo visual.
class ToolbarRecessedGroup extends StatelessWidget {
  final Widget child;
  final bool isHorizontal;
  final Color? activeGlowColor;

  const ToolbarRecessedGroup({
    super.key,
    required this.child,
    this.isHorizontal = true,
    this.activeGlowColor,
  });

  @override
  Widget build(BuildContext context) {
    final bool isLight = MoscaroTokens.isLight;
    final Color fill = isLight
        ? Colors.black.withValues(alpha: 0.045)
        : Colors.black.withValues(alpha: 0.22);
    final Color border = isLight
        ? Colors.black.withValues(alpha: 0.07)
        : Colors.white.withValues(alpha: 0.065);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: isHorizontal
          ? const EdgeInsets.symmetric(horizontal: 3.5, vertical: 2.0)
          : const EdgeInsets.symmetric(horizontal: 2.0, vertical: 3.5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
        border: Border.all(color: border, width: 0.6),
        boxShadow: activeGlowColor != null
            ? [
                BoxShadow(
                  color: activeGlowColor!.withValues(alpha: isLight ? 0.08 : 0.09),
                  blurRadius: 10,
                  spreadRadius: -3,
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}
