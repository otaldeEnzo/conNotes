import 'package:flutter/material.dart';
import '../../../models/ai_provider_models.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../moscaro_sleek_scrollbar.dart';
import '../../moscaro_smooth_scroll.dart';
import '../../svg_icon.dart';

/// Conteúdo compacto e rolável de seleção de modelos de IA para uso dentro do
/// `GlassPopover(showArrow: true)` da `liquid_glass_widgets 1.33.0`.
class HomeAiModelListContent extends StatefulWidget {
  final List<AiModelDefinition> models;
  final String activeModelId;
  final ValueChanged<AiModelDefinition> onSelected;

  const HomeAiModelListContent({
    super.key,
    required this.models,
    required this.activeModelId,
    required this.onSelected,
  });

  @override
  State<HomeAiModelListContent> createState() => _HomeAiModelListContentState();
}

class _HomeAiModelListContentState extends State<HomeAiModelListContent> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
      child: MoscaroSleekScrollbar(
        controller: _scrollController,
        child: MoscaroSmoothScroll(
          controller: _scrollController,
          child: ListView.separated(
            controller: _scrollController,
            padding: const EdgeInsets.only(right: 4),
            itemCount: widget.models.length,
            separatorBuilder: (_, __) => const SizedBox(height: 2),
            itemBuilder: (context, index) {
              final model = widget.models[index];
              final isSelected = model.id == widget.activeModelId;
              return _ModelMenuRow(
                model: model,
                isSelected: isSelected,
                accent: accent,
                onTap: () => widget.onSelected(model),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ModelMenuRow extends StatefulWidget {
  final AiModelDefinition model;
  final bool isSelected;
  final Color accent;
  final VoidCallback onTap;

  const _ModelMenuRow({
    required this.model,
    required this.isSelected,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_ModelMenuRow> createState() => _ModelMenuRowState();
}

class _ModelMenuRowState extends State<_ModelMenuRow> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final bg = widget.isSelected
        ? widget.accent.withValues(alpha: isLight ? 0.14 : 0.18)
        : (_isHovered
            ? (isLight
                ? Colors.black.withValues(alpha: 0.05)
                : Colors.white.withValues(alpha: 0.06))
            : Colors.transparent);

    final badgeText = widget.model.badge.trim();
    final isNew = badgeText.toLowerCase() == 'novo' ||
        badgeText.toLowerCase() == 'new';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: widget.isSelected
                  ? widget.accent.withValues(alpha: 0.42)
                  : Colors.transparent,
              width: 0.9,
            ),
          ),
          child: Row(
            children: [
              SvgIcon(
                name: widget.isSelected ? 'check' : 'ai',
                size: 12.5,
                color: widget.isSelected
                    ? widget.accent
                    : MoscaroTokens.textSecondary.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.model.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.2,
                    fontWeight:
                        widget.isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: widget.isSelected
                        ? MoscaroTokens.textPrimary
                        : MoscaroTokens.textPrimary.withValues(alpha: 0.9),
                  ),
                ),
              ),
              if (badgeText.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isNew ? 6 : 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isNew
                        ? widget.accent.withValues(alpha: isLight ? 0.16 : 0.22)
                        : (isLight
                            ? Colors.black.withValues(alpha: 0.05)
                            : Colors.white.withValues(alpha: 0.07)),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: isNew
                          ? widget.accent.withValues(alpha: 0.5)
                          : MoscaroTokens.borderSubtle,
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    isNew ? 'NEW' : badgeText,
                    style: TextStyle(
                      fontSize: isNew ? 8.8 : 9.4,
                      fontWeight: isNew ? FontWeight.w800 : FontWeight.w600,
                      letterSpacing: isNew ? 0.55 : 0.1,
                      color: isNew
                          ? widget.accent
                          : MoscaroTokens.textSecondary,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
