import 'package:flutter/material.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';

/// Preview fantasma translúcido exibido nas bordas magnéticas (Esquerda, Direita ou Base)
/// durante o arraste de qualquer barra contextual de card ou seleção.
class ContextualBarGhostPreview extends StatelessWidget {
  const ContextualBarGhostPreview({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        FloatingBarsSpatialCoordinator.instance,
        MoscaroThemeController.instance,
      ]),
      builder: (context, _) {
        final info = FloatingBarsSpatialCoordinator.instance.activeSnapPreviewInfo;
        if (info == null) {
          return const Positioned(
            left: 0,
            top: 0,
            width: 0,
            height: 0,
            child: SizedBox.shrink(),
          );
        }

        final theme = MoscaroThemeController.instance.currentTheme;
        final previewColor = theme.accentPrimary;
        final rect = info.previewRect;

        return Positioned(
          left: rect.left,
          top: rect.top,
          width: rect.width,
          height: rect.height,
          child: IgnorePointer(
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
                    color: previewColor.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
                    border: Border.all(
                      color: previewColor.withValues(alpha: 0.55),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: previewColor.withValues(alpha: 0.20),
                        blurRadius: 16.0,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
