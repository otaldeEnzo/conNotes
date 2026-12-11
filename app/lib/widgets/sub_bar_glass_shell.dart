import 'package:flutter/material.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/toolbar_responsive_metrics.dart';

/// Invólucro visual unificado para todas as Sub-barras flutuantes (Moscaro v2).
/// Aplica o mesmo sheen especular de cima para baixo e espessura dinâmica unificada
/// (`ToolbarResponsiveMetrics.subBarThickness`) para todas as sub-barras,
/// participando nativamente do `LiquidGlassBlendGroup`.
class SubBarGlassShell extends StatelessWidget {
  static const double canonicalThickness = 34.0;

  final Widget child;
  final bool isHorizontal;
  final bool enableBlur;
  final EdgeInsetsGeometry? padding;

  const SubBarGlassShell({
    super.key,
    required this.child,
    this.isHorizontal = true,
    this.enableBlur = true,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final bool isLight = MoscaroTokens.isLight;
    final metrics = ToolbarResponsiveMetrics.of(context);
    final double thickness = metrics.subBarThickness;
    final double hPad = (5.0 * metrics.scale).clamp(3.5, 6.0);
    final double vPad = (2.0 * metrics.scale).clamp(1.5, 2.5);
    final EdgeInsetsGeometry effectivePadding = padding ??
        (isHorizontal
            ? EdgeInsets.symmetric(horizontal: hPad, vertical: vPad)
            : EdgeInsets.symmetric(horizontal: vPad, vertical: hPad));

    return SizedBox(
      height: isHorizontal ? thickness : null,
      width: isHorizontal ? null : thickness,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: isLight ? 0.10 : 0.045),
              Colors.transparent,
              Colors.black.withValues(alpha: isLight ? 0.03 : 0.09),
            ],
            stops: const [0.0, 0.45, 1.0],
          ),
        ),
        child: Padding(
          padding: effectivePadding,
          child: Center(
            widthFactor: isHorizontal ? 1.0 : null,
            heightFactor: isHorizontal ? null : 1.0,
            child: child,
          ),
        ),
      ),
    ).moscaroV2(
      borderRadius: MoscaroTokens.radiusPill,
      enableBlur: enableBlur,
      useOwnLayer: false,
      padding: EdgeInsets.zero,
    );
  }
}
