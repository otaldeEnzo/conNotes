import 'package:flutter/material.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'svg_icon.dart';

/// Cluster contextual animado na barra de formatação que se expande
/// quando um bloco de mídia (Imagem ou SVG) está ativo/selecionado no card de texto.
class CardContextualMediaCluster extends StatelessWidget {
  final bool isMediaActive;
  final Axis direction;
  final VoidCallback? onOpenLightbox;
  final VoidCallback? onPopOutToMediaCard;
  final VoidCallback? onCopyMedia;
  final VoidCallback? onDeleteMedia;

  const CardContextualMediaCluster({
    super.key,
    required this.isMediaActive,
    this.direction = Axis.horizontal,
    this.onOpenLightbox,
    this.onPopOutToMediaCard,
    this.onCopyMedia,
    this.onDeleteMedia,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final isHorizontal = direction == Axis.horizontal;

        final divider = Container(
          width: isHorizontal ? 1 : 16,
          height: isHorizontal ? 16 : 1,
          color: theme.accentPrimary.withValues(alpha: 0.45),
        );

        return AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 160),
            opacity: isMediaActive ? 1.0 : 0.0,
            child: isMediaActive
                ? Flex(
                    direction: direction,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      divider,
                      SizedBox(
                        width: isHorizontal ? 4 : 0,
                        height: isHorizontal ? 0 : 4,
                      ),
                      _buildClusterButton(
                        iconName: 'maximize',
                        tooltip: 'Visualizar em Tela Cheia (Lightbox)',
                        themeAccent: theme.accentPrimary,
                        onTap: onOpenLightbox,
                        isHorizontal: isHorizontal,
                      ),
                      SizedBox(
                        width: isHorizontal ? 2 : 0,
                        height: isHorizontal ? 0 : 2,
                      ),
                      _buildClusterButton(
                        iconName: 'external',
                        tooltip: 'Destacar para Card de Mídia no Canvas',
                        themeAccent: theme.accentPrimary,
                        onTap: onPopOutToMediaCard,
                        isHorizontal: isHorizontal,
                      ),
                      SizedBox(
                        width: isHorizontal ? 2 : 0,
                        height: isHorizontal ? 0 : 2,
                      ),
                      _buildClusterButton(
                        iconName: 'copy',
                        tooltip: 'Copiar Mídia (Área de Transferência)',
                        themeAccent: theme.accentPrimary,
                        onTap: onCopyMedia,
                        isHorizontal: isHorizontal,
                      ),
                      SizedBox(
                        width: isHorizontal ? 2 : 0,
                        height: isHorizontal ? 0 : 2,
                      ),
                      _buildClusterButton(
                        iconName: 'trash',
                        tooltip: 'Excluir Mídia do Card',
                        themeAccent: Colors.redAccent,
                        onTap: onDeleteMedia,
                        isHorizontal: isHorizontal,
                      ),
                      SizedBox(
                        width: isHorizontal ? 4 : 0,
                        height: isHorizontal ? 0 : 4,
                      ),
                      divider,
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        );
      },
    );
  }

  Widget _buildClusterButton({
    required String iconName,
    required String tooltip,
    required Color themeAccent,
    required VoidCallback? onTap,
    required bool isHorizontal,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: isHorizontal ? 26 : 30,
          height: isHorizontal ? 26 : 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: themeAccent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: themeAccent.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          child: SvgIcon(
            name: iconName,
            size: 13,
            color: themeAccent,
          ),
        ),
      ),
    );
  }
}
