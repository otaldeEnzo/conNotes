import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'svg_icon.dart';

/// Micro-indicador discreto e elegante de carregamento assíncrono de fotos e mídias no Canvas.
/// Adere estritamente ao Design System Moscaro v2 (vidro líquido, blur, borda pulsante, zero emojis).
class CanvasMediaLoadingPulse extends StatefulWidget {
  final double width;
  final double height;
  final bool isCompact;

  const CanvasMediaLoadingPulse({
    super.key,
    this.width = 240.0,
    this.height = 140.0,
    this.isCompact = false,
  });

  @override
  State<CanvasMediaLoadingPulse> createState() => _CanvasMediaLoadingPulseState();
}

class _CanvasMediaLoadingPulseState extends State<CanvasMediaLoadingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);

    _pulseAnimation = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final isLight = MoscaroTokens.isLight;

        return AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (context, child) {
            final t = _pulseAnimation.value;
            final dynamicBorderColor = Color.lerp(
              isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
              accent.withValues(alpha: 0.65),
              t,
            )!;

            return Container(
              width: widget.width,
              height: widget.height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.12 * t),
                    blurRadius: 18 * t,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.isCompact ? 8 : 18),
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: MoscaroTokens.blurSigma,
                    sigmaY: MoscaroTokens.blurSigma,
                  ),
                  child: Container(
                    padding: widget.isCompact
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: MoscaroTokens.glassTint,
                      borderRadius: BorderRadius.circular(widget.isCompact ? 8 : 18),
                      border: Border.all(color: dynamicBorderColor, width: 1.2),
                    ),
                    child: widget.isCompact
                        ? Center(
                            child: SvgIcon(
                              name: 'image',
                              size: 16,
                              color: accent.withValues(alpha: 0.45 + 0.55 * t),
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Ícone SVG animado em anel de vidro
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: accent.withValues(alpha: 0.10 + 0.10 * t),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.35 + 0.35 * t),
                                    width: 1.2,
                                  ),
                                ),
                                child: Center(
                                  child: SvgIcon(
                                    name: 'image',
                                    size: 22,
                                    color: accent,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),

                              // Texto principal
                              Text(
                                'Otimizando mídia...',
                                style: TextStyle(
                                  color: MoscaroTokens.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                              const SizedBox(height: 3),

                              // Subtexto
                              Text(
                                'Comprimindo em background',
                                style: TextStyle(
                                  color: MoscaroTokens.textSecondary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: -0.1,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
