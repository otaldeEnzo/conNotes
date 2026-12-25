import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../../models/ai_chat_thread_model.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../moscaro_liquid_button.dart';
import '../../moscaro_sleek_scrollbar.dart';
import '../../moscaro_smooth_scroll.dart';
import '../../svg_icon.dart';

/// Painel lateral retrátil (telas largas) e barra horizontal de pílulas (telas compactas)
/// para navegação entre threads do Chat IA Global.
class HomeAiThreadsRail extends StatefulWidget {
  final List<AiChatThread> threads;
  final String activeThreadId;
  final ValueChanged<AiChatThread> onSelectThread;
  final VoidCallback onNewThread;

  const HomeAiThreadsRail({
    super.key,
    required this.threads,
    required this.activeThreadId,
    required this.onSelectThread,
    required this.onNewThread,
  });

  @override
  State<HomeAiThreadsRail> createState() => _HomeAiThreadsRailState();
}

class _HomeAiThreadsRailState extends State<HomeAiThreadsRail> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isLight = MoscaroTokens.isLight;

    return Container(
      decoration: BoxDecoration(
        color: isLight
            ? Colors.white.withValues(alpha: 0.35)
            : Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: MoscaroTokens.borderSubtle,
          width: 0.8,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                SvgIcon(name: 'ai', size: 13.5, color: accent),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Conversas',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: MoscaroTokens.textPrimary,
                    ),
                  ),
                ),
                MoscaroLiquidButton(
                  onPressed: widget.onNewThread,
                  iconName: 'add',
                  width: 26,
                  height: 26,
                  iconSize: 13,
                  isCircle: true,
                  tooltip: 'Nova conversa',
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: MoscaroSleekScrollbar(
              controller: _scrollController,
              child: MoscaroSmoothScroll(
                controller: _scrollController,
                child: ListView.separated(
                  controller: _scrollController,
                  itemCount: widget.threads.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final t = widget.threads[index];
                    final selected = t.id == widget.activeThreadId;
                    return _ThreadRailTile(
                      thread: t,
                      isSelected: selected,
                      accent: accent,
                      onTap: () => widget.onSelectThread(t),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThreadRailTile extends StatefulWidget {
  final AiChatThread thread;
  final bool isSelected;
  final Color accent;
  final VoidCallback onTap;

  const _ThreadRailTile({
    required this.thread,
    required this.isSelected,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_ThreadRailTile> createState() => _ThreadRailTileState();
}

class _ThreadRailTileState extends State<_ThreadRailTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final bg = widget.isSelected
        ? widget.accent.withValues(alpha: isLight ? 0.14 : 0.18)
        : (_isHovered
            ? (isLight
                ? Colors.black.withValues(alpha: 0.04)
                : Colors.white.withValues(alpha: 0.05))
            : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.isSelected
                  ? widget.accent.withValues(alpha: 0.45)
                  : Colors.transparent,
              width: 0.9,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.isSelected
                      ? widget.accent
                      : MoscaroTokens.textSecondary.withValues(alpha: 0.35),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.thread.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight:
                        widget.isSelected ? FontWeight.w600 : FontWeight.w400,
                    color: widget.isSelected
                        ? MoscaroTokens.textPrimary
                        : MoscaroTokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barra horizontal de pílulas de threads para telas compactas com scroll suave via hover.
class HomeAiThreadsPillsBar extends StatefulWidget {
  final List<AiChatThread> threads;
  final String activeThreadId;
  final ValueChanged<AiChatThread> onSelectThread;

  const HomeAiThreadsPillsBar({
    super.key,
    required this.threads,
    required this.activeThreadId,
    required this.onSelectThread,
  });

  @override
  State<HomeAiThreadsPillsBar> createState() => _HomeAiThreadsPillsBarState();
}

class _HomeAiThreadsPillsBarState extends State<HomeAiThreadsPillsBar> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: MoscaroSmoothScroll(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        mapVerticalWheelToHorizontal: true,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: GlassBackdropGroup(
            child: ListView.separated(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            itemCount: widget.threads.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, index) {
              final t = widget.threads[index];
              final selected = t.id == widget.activeThreadId;
              return MoscaroLiquidButton(
                key: ValueKey('ai_thread_pill_${t.id}'),
                onPressed: () => widget.onSelectThread(t),
                label: t.title,
                isSelected: selected,
                height: 28,
                fontSize: 11.2,
                padding: const EdgeInsets.symmetric(horizontal: 11),
              );
            },
          ),
          ),
        ),
      ),
    );
  }
}
