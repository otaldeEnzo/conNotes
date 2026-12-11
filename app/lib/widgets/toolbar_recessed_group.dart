import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/toolbar_responsive_metrics.dart';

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
    final metrics = ToolbarResponsiveMetrics.of(context);
    final double hPad = (3.0 * metrics.scale).clamp(2.0, 3.5);
    final double vPad = (1.5 * metrics.scale).clamp(1.0, 2.0);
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
          ? EdgeInsets.symmetric(horizontal: hPad, vertical: vPad)
          : EdgeInsets.symmetric(horizontal: vPad, vertical: hPad),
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
