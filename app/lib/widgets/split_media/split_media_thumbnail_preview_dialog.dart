import 'dart:io';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:pdfrx/pdfrx.dart';
import '../../models/split_media_item_model.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';

/// Resultado da seleção no pré-visualizador de miniaturas.
class SplitMediaThumbnailSelection {
  final String mediaId;
  final int pageIndex;

  const SplitMediaThumbnailSelection({
    required this.mediaId,
    required this.pageIndex,
  });
}

/// Abre o pré-visualizador de miniaturas (`moscaro-v2` Liquid Glass)
/// mostrando todas as páginas/mídias da nota.
Future<SplitMediaThumbnailSelection?> showSplitMediaThumbnailPreviewDialog({
  required BuildContext context,
  required List<SplitMediaItemModel> mediaItems,
  required String? activeMediaId,
  required int currentPageIndex,
}) {
  return showGeneralDialog<SplitMediaThumbnailSelection>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fechar miniaturas',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (ctx, anim, _) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: _SplitMediaThumbnailPreviewDialog(
            mediaItems: mediaItems,
            activeMediaId: activeMediaId,
            currentPageIndex: currentPageIndex,
          ),
        ),
      );
    },
  );
}

class _SplitMediaThumbnailPreviewDialog extends StatefulWidget {
  final List<SplitMediaItemModel> mediaItems;
  final String? activeMediaId;
  final int currentPageIndex;

  const _SplitMediaThumbnailPreviewDialog({
    required this.mediaItems,
    required this.activeMediaId,
    required this.currentPageIndex,
  });

  @override
  State<_SplitMediaThumbnailPreviewDialog> createState() =>
      _SplitMediaThumbnailPreviewDialogState();
}

class _SplitMediaThumbnailPreviewDialogState
    extends State<_SplitMediaThumbnailPreviewDialog> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final accent = MoscaroTokens.accentBlue;
    final size = MediaQuery.sizeOf(context);

    return Center(
      child: Material(
        color: Colors.transparent,
        child: GlassContainer(
          settings: MoscaroGlassPreset.surface(),
          shape: const LiquidRoundedSuperellipse(
            borderRadius: MoscaroTokens.radiusPanel,
          ),
          child: Container(
            width: (size.width * 0.72).clamp(420.0, 860.0),
            height: (size.height * 0.72).clamp(360.0, 680.0),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: MoscaroTokens.glassTint.withValues(
                alpha: isLight ? 0.55 : 0.36,
              ),
              borderRadius: BorderRadius.circular(MoscaroTokens.radiusPanel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SvgIcon(name: 'grid', size: 18, color: accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Miniaturas da Nota (${widget.mediaItems.length})',
                        style: TextStyle(
                          color: MoscaroTokens.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    MoscaroLiquidButton(
                      width: 28,
                      height: 28,
                      padding: EdgeInsets.zero,
                      isCircle: true,
                      iconName: 'x',
                      iconSize: 14,
                      foregroundColor: MoscaroTokens.textSecondary,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: widget.mediaItems.isEmpty
                      ? Center(
                          child: Text(
                            'Nenhuma mídia adicionada nesta nota.',
                            style: TextStyle(
                              color: MoscaroTokens.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        )
                      : MoscaroSleekScrollbar(
                          controller: _scrollController,
                          child: ListView.separated(
                            controller: _scrollController,
                            itemCount: widget.mediaItems.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 18),
                            itemBuilder: (ctx, idx) {
                              final item = widget.mediaItems[idx];
                              return _MediaThumbnailSection(
                                item: item,
                                isActiveMedia: item.id == widget.activeMediaId,
                                currentPageIndex: widget.currentPageIndex,
                                accent: accent,
                                onSelectPage: (pageIdx) {
                                  Navigator.of(context).pop(
                                    SplitMediaThumbnailSelection(
                                      mediaId: item.id,
                                      pageIndex: pageIdx,
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaThumbnailSection extends StatelessWidget {
  final SplitMediaItemModel item;
  final bool isActiveMedia;
  final int currentPageIndex;
  final Color accent;
  final ValueChanged<int> onSelectPage;

  const _MediaThumbnailSection({
    required this.item,
    required this.isActiveMedia,
    required this.currentPageIndex,
    required this.accent,
    required this.onSelectPage,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SvgIcon(
              name: item.type == SplitMediaType.pdf
                  ? 'file'
                  : item.type == SplitMediaType.image
                      ? 'image'
                      : 'video',
              size: 14,
              color: isActiveMedia ? accent : MoscaroTokens.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isActiveMedia ? accent : MoscaroTokens.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              item.type == SplitMediaType.pdf
                  ? '${item.totalPages} págs'
                  : item.type.name.toUpperCase(),
              style: TextStyle(
                color: MoscaroTokens.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (item.type == SplitMediaType.pdf)
          PdfDocumentViewBuilder.file(
            item.localPath,
            builder: (context, document) {
              final count = document?.pages.length ?? item.totalPages;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: List.generate(count, (pageIdx) {
                  final isSelected =
                      isActiveMedia && pageIdx == currentPageIndex;
                  return _ThumbnailTile(
                    label: 'Pág. ${pageIdx + 1}',
                    isSelected: isSelected,
                    accent: accent,
                    onTap: () => onSelectPage(pageIdx),
                    child: document != null
                        ? PdfPageView(
                            document: document,
                            pageNumber: pageIdx + 1,
                            alignment: Alignment.center,
                          )
                        : Center(
                            child: Text(
                              '${pageIdx + 1}',
                              style: TextStyle(
                                color: MoscaroTokens.textSecondary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                  );
                }),
              );
            },
          )
        else if (item.type == SplitMediaType.image)
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _ThumbnailTile(
                label: item.title,
                isSelected: isActiveMedia,
                accent: accent,
                onTap: () => onSelectPage(0),
                child: Image.file(
                  File(item.localPath),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Center(
                    child: SvgIcon(
                      name: 'image',
                      size: 24,
                      color: MoscaroTokens.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          )
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _ThumbnailTile(
                label: item.title,
                isSelected: isActiveMedia,
                accent: accent,
                onTap: () => onSelectPage(0),
                child: Center(
                  child: SvgIcon(
                    name: 'video',
                    size: 28,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _ThumbnailTile extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Color accent;
  final VoidCallback onTap;
  final Widget child;

  const _ThumbnailTile({
    required this.label,
    required this.isSelected,
    required this.accent,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 124,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: isSelected
              ? accent.withValues(alpha: 0.16)
              : Colors.black.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? accent
                : MoscaroTokens.borderSubtle,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 112,
                height: 144,
                color: Colors.white.withValues(alpha: 0.92),
                child: child,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isSelected ? accent : MoscaroTokens.textPrimary,
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
