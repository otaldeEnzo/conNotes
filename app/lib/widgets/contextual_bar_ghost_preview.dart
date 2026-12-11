import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';

/// Aura luminosa progressiva + preview fantasma minimalista nos trilhos magnéticos
/// (Esquerda, Direita ou Base) durante o arraste de qualquer barra contextual.
class ContextualBarGhostPreview extends StatelessWidget {
  const ContextualBarGhostPreview({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        FloatingBarsSpatialCoordinator.instance,
        FloatingBarsSpatialCoordinator.instance.dragTransformVersion,
        MoscaroThemeController.instance,
      ]),
      builder: (context, _) {
        final coordinator = FloatingBarsSpatialCoordinator.instance;
        final info = coordinator.activeSnapPreviewInfo;
        final glowInfo = coordinator.activeMagneticGlowInfo;
        if (info == null && glowInfo == null) {
          return const Positioned(
            left: 0,
            top: 0,
            width: 0,
            height: 0,
            child: SizedBox.shrink(),
          );
        }

        final theme = MoscaroThemeController.instance.currentTheme;
        final accentColor = theme.accentPrimary;

        return Positioned.fill(
          child: IgnorePointer(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (glowInfo != null) _buildMagneticRailGlow(glowInfo, accentColor),
                if (info != null) _buildMinimalistGhost(info, accentColor),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMagneticRailGlow(ContextualMagneticGlowInfo glow, Color glowColor) {
    final double intensity = math.pow(glow.proximity.clamp(0.0, 1.0), 1.3).toDouble();
    final rect = glow.visibleCanvasRect;
    final double major = math.max(glow.barSize.width, glow.barSize.height);

    switch (glow.zone) {
      case ContextualDockZone.bottomRail:
        final double railWidth = math.max(180.0, major + 48.0).clamp(120.0, rect.width);
        final double centerX = glow.barCenter.dx.clamp(
          rect.left + railWidth / 2.0,
          math.max(rect.left + railWidth / 2.0, rect.right - railWidth / 2.0),
        );
        return Positioned(
          left: centerX - railWidth / 2.0,
          top: rect.bottom - 22.0,
          width: railWidth,
          height: 32.0,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.bottomCenter,
                    radius: 0.95,
                    colors: [
                      glowColor.withValues(alpha: 0.22 * intensity),
                      glowColor.withValues(alpha: 0.06 * intensity),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
              ),
              Positioned(
                bottom: 8.0,
                left: 18.0,
                right: 18.0,
                child: Container(
                  height: 1.5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(1.0),
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        glowColor.withValues(alpha: 0.20 + 0.60 * intensity),
                        Colors.transparent,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: glowColor.withValues(alpha: 0.45 * intensity),
                        blurRadius: 8.0 + 6.0 * intensity,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

      case ContextualDockZone.leftRail:
      case ContextualDockZone.rightRail:
        final bool isLeft = glow.zone == ContextualDockZone.leftRail;
        final double railHeight = math.max(180.0, major + 48.0).clamp(120.0, rect.height);
        final double centerY = glow.barCenter.dy.clamp(
          rect.top + railHeight / 2.0,
          math.max(rect.top + railHeight / 2.0, rect.bottom - railHeight / 2.0),
        );
        return Positioned(
          left: isLeft ? math.max(0.0, rect.left - 10.0) : rect.right - 22.0,
          top: centerY - railHeight / 2.0,
          width: 32.0,
          height: railHeight,
          child: Stack(
            alignment: isLeft ? Alignment.centerLeft : Alignment.centerRight,
            children: [
              Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: isLeft ? Alignment.centerLeft : Alignment.centerRight,
                    radius: 0.95,
                    colors: [
                      glowColor.withValues(alpha: 0.22 * intensity),
                      glowColor.withValues(alpha: 0.06 * intensity),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
              ),
              Positioned(
                top: 18.0,
                bottom: 18.0,
                left: isLeft ? 8.0 : null,
                right: isLeft ? null : 8.0,
                child: Container(
                  width: 1.5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(1.0),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        glowColor.withValues(alpha: 0.20 + 0.60 * intensity),
                        Colors.transparent,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: glowColor.withValues(alpha: 0.45 * intensity),
                        blurRadius: 8.0 + 6.0 * intensity,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

      case ContextualDockZone.pinned:
      case ContextualDockZone.floating:
        return const SizedBox.shrink();
    }
  }

  Widget _buildMinimalistGhost(ContextualSnapPreviewInfo info, Color previewColor) {
    final rect = info.previewRect;
    final double intensity = math.pow(info.proximity.clamp(0.0, 1.0), 1.15).toDouble();

    return Positioned(
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          key: ValueKey(info.zone),
          tween: Tween<double>(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          builder: (context, progress, child) => Opacity(
            opacity: progress.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.94 + (0.06 * progress),
              child: child,
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: previewColor.withValues(alpha: 0.018 + 0.024 * intensity),
              borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
              border: Border.all(
                color: previewColor.withValues(alpha: 0.28 + 0.44 * intensity),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: previewColor.withValues(alpha: 0.14 * intensity),
                  blurRadius: 10.0 + 6.0 * intensity,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
