import 'package:flutter/material.dart';
import '../../models/split_media_item_model.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';

/// Gaveta lateral recolhível para gerenciar, alternar e reordenar as mídias da nota.
class SplitMediaPlaylistDrawer extends StatelessWidget {
  final List<SplitMediaItemModel> items;
  final String? activeMediaId;
  final ValueChanged<String> onSelectMedia;
  final void Function(int oldIndex, int newIndex) onReorderMedia;
  final ValueChanged<String> onRemoveMedia;
  final VoidCallback onAddMedia;
  final VoidCallback onClose;

  const SplitMediaPlaylistDrawer({
    super.key,
    required this.items,
    required this.activeMediaId,
    required this.onSelectMedia,
    required this.onReorderMedia,
    required this.onRemoveMedia,
    required this.onAddMedia,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final isLight = MoscaroTokens.isLight;
    final accent = theme.accentPrimary;

    return Container(
      width: 280,
      margin: const EdgeInsets.only(right: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
            child: Row(
              children: [
                SvgIcon(name: 'folder', size: 15, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mídias da Nota (${items.length})',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: MoscaroTokens.textPrimary,
                    ),
                  ),
                ),
                MoscaroLiquidButton(
                  onPressed: onAddMedia,
                  iconName: 'plus',
                  width: 28,
                  height: 28,
                  isCircle: true,
                  tooltip: 'Adicionar mídia',
                ),
                const SizedBox(width: 4),
                MoscaroLiquidButton(
                  onPressed: onClose,
                  iconName: 'pill_minimize',
                  width: 28,
                  height: 28,
                  isCircle: true,
                  tooltip: 'Fechar lista',
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: (isLight ? Colors.black : Colors.white).withValues(alpha: 0.08),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SvgIcon(
                            name: 'file',
                            size: 28,
                            color: MoscaroTokens.iconInactive,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Nenhuma mídia adicionada ainda.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: MoscaroTokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          MoscaroLiquidButton(
                            onPressed: onAddMedia,
                            isPrimary: true,
                            iconName: 'plus',
                            label: 'Importar Mídia',
                          ),
                        ],
                      ),
                    ),
                  )
                : MoscaroSleekScrollbar(
                    child: ReorderableListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                      buildDefaultDragHandles: false,
                      itemCount: items.length,
                      onReorder: onReorderMedia,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final isSelected = item.id == activeMediaId;
                        return Container(
                          key: ValueKey(item.id),
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? accent.withValues(alpha: isLight ? 0.12 : 0.16)
                                : (isLight ? Colors.black : Colors.white)
                                    .withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? accent.withValues(alpha: 0.6)
                                  : (isLight ? Colors.black : Colors.white)
                                      .withValues(alpha: 0.08),
                              width: isSelected ? 1.2 : 0.8,
                            ),
                          ),
                          child: Row(
                            children: [
                              ReorderableDragStartListener(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 12,
                                  ),
                                  child: SvgIcon(
                                    name: 'drag_grip',
                                    size: 14,
                                    color: MoscaroTokens.iconInactive,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: MoscaroLiquidButton(
                                  onPressed: () => onSelectMedia(item.id),
                                  isSelected: isSelected,
                                  borderRadius: 10,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      SvgIcon(
                                        name: item.type.svgIconName,
                                        size: 14,
                                        color: isSelected
                                            ? accent
                                            : MoscaroTokens.textSecondary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: isSelected
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                color: MoscaroTokens.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              item.isPaginated
                                                  ? 'PDF · Pág. ${item.lastPageIndex + 1}/${item.totalPages}'
                                                  : item.type.name.toUpperCase(),
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: MoscaroTokens.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: MoscaroLiquidButton(
                                  onPressed: () => onRemoveMedia(item.id),
                                  iconName: 'trash',
                                  width: 26,
                                  height: 26,
                                  isCircle: true,
                                  tooltip: 'Remover mídia',
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ).moscaroV2(
        borderRadius: MoscaroTokens.radiusPanel,
        padding: EdgeInsets.zero,
      ),
    );
  }
}
