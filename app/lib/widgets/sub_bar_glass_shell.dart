import 'package:flutter/material.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';

/// Invólucro visual unificado para todas as Sub-barras flutuantes (Moscaro v2).
/// Aplica o mesmo sheen especular de cima para baixo e espessura canônica única (`40.0px`)
/// para todas as sub-barras, participando nativamente do `LiquidGlassBlendGroup`.
class SubBarGlassShell extends StatelessWidget {
  static const double canonicalThickness = 40.0;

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
    final EdgeInsetsGeometry effectivePadding = padding ??
        (isHorizontal
            ? const EdgeInsets.symmetric(horizontal: 5.5, vertical: 3.0)
            : const EdgeInsets.symmetric(horizontal: 3.0, vertical: 5.5));

    return SizedBox(
      height: isHorizontal ? canonicalThickness : null,
      width: isHorizontal ? null : canonicalThickness,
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
