import 'package:flutter/material.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'svg_icon.dart';

/// Cluster contextual animado na barra de formatação que se expande
/// quando um bloco de mídia (Imagem ou SVG) está ativo/selecionado no card de texto.
class CardContextualMediaCluster extends StatelessWidget {
  final bool isMediaActive;
  final Axis direction;
  final VoidCallback? onChangeMedia;
  final VoidCallback? onOpenLightbox;
  final VoidCallback? onPopOutToMediaCard;
  final VoidCallback? onCopyMedia;
  final VoidCallback? onDeleteMedia;

  const CardContextualMediaCluster({
    super.key,
    required this.isMediaActive,
    this.direction = Axis.horizontal,
    this.onChangeMedia,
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
        final isLight = MoscaroTokens.isLight;
        final textPrimary = isLight ? MoscaroTokens.textPrimary : MoscaroTokens.textSecondary;
        final isHorizontal = direction == Axis.horizontal;

        final divider = Container(
          width: isHorizontal ? 1 : 18,
          height: isHorizontal ? 18 : 1,
          margin: EdgeInsets.symmetric(
            horizontal: isHorizontal ? 5 : 0,
            vertical: isHorizontal ? 0 : 5,
          ),
          color: isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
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
                      _buildClusterButton(
                        iconName: 'folder',
                        tooltip: 'Trocar Mídia (Selecionar Arquivo)',
                        iconColor: textPrimary.withValues(alpha: 0.85),
                        onTap: onChangeMedia,
                        isHorizontal: isHorizontal,
                      ),
                      SizedBox(
                        width: isHorizontal ? 2 : 0,
                        height: isHorizontal ? 0 : 2,
                      ),
                      _buildClusterButton(
                        iconName: 'maximize',
                        tooltip: 'Visualizar em Tela Cheia (Lightbox)',
                        iconColor: textPrimary.withValues(alpha: 0.85),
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
                        iconColor: textPrimary.withValues(alpha: 0.85),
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
                        iconColor: textPrimary.withValues(alpha: 0.85),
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
                        iconColor: Colors.redAccent.withValues(alpha: 0.85),
                        onTap: onDeleteMedia,
                        isHorizontal: isHorizontal,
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
    required Color iconColor,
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
          decoration: const BoxDecoration(
            color: Colors.transparent,
          ),
          child: SvgIcon(
            name: iconName,
            size: 13,
            color: iconColor,
          ),
        ),
      ),
    );
  }
}
