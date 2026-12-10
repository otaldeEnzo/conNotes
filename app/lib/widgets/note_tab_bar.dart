import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../services/workspace_storage_service.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import 'svg_icon.dart';

/// Barra de Abas Superior Centralizada (Pílula Glassmorphism Moscaro v2 Pro Max).
class NoteTabBar extends StatefulWidget {
  final List<String> activeNoteIds;
  final String? selectedNoteId;
  final Map<String, String> noteTitles;
  final ValueChanged<String> onSelectNote;
  final ValueChanged<String>? onHoverNote;
  final ValueChanged<String> onCloseNote;
  final void Function(int oldIndex, int newIndex)? onReorderTabs;
  final VoidCallback onAddNote;
  final VoidCallback onToggleSidebar;
  final VoidCallback onOpenSettings;
  final VoidCallback? onToggleMinimap;
  final VoidCallback? onBackToHome;
  final bool isSidebarOpen;
  final bool isMinimapOpen;

  static const double tabItemWidth = 148.0;

  const NoteTabBar({
    super.key,
    required this.activeNoteIds,
    required this.selectedNoteId,
    required this.noteTitles,
    required this.onSelectNote,
    this.onHoverNote,
    required this.onCloseNote,
    this.onReorderTabs,
    required this.onAddNote,
    required this.onToggleSidebar,
    required this.onOpenSettings,
    this.onToggleMinimap,
    this.onBackToHome,
    this.isSidebarOpen = false,
    this.isMinimapOpen = false,
  });

  @override
  State<NoteTabBar> createState() => _NoteTabBarState();
}

class _NoteTabBarState extends State<NoteTabBar> {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollProgress = ValueNotifier<double>(0.0);
  bool _hasScrollOverflow = false;
  bool _showScrollIndicator = false;
  Timer? _scrollIndicatorTimer;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateScrollProgress);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollProgress());
  }

  @override
  void didUpdateWidget(covariant NoteTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeNoteIds.length != widget.activeNoteIds.length ||
        oldWidget.selectedNoteId != widget.selectedNoteId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _updateScrollProgress();
      });
    }
  }

  @override
  void dispose() {
    _scrollIndicatorTimer?.cancel();
    _scrollController.removeListener(_updateScrollProgress);
    _scrollController.dispose();
    _scrollProgress.dispose();
    super.dispose();
  }

  void _triggerScrollIndicator() {
    if (!_showScrollIndicator && mounted) {
      setState(() => _showScrollIndicator = true);
    }
    _scrollIndicatorTimer?.cancel();
    _scrollIndicatorTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted && _showScrollIndicator) {
        setState(() => _showScrollIndicator = false);
      }
    });
  }

  void _updateScrollProgress() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final hasOverflow = maxScroll > 0.5;
    if (!hasOverflow) {
      if (_scrollProgress.value != 0.0) {
        _scrollProgress.value = 0.0;
      }
      if (_hasScrollOverflow) {
        setState(() {
          _hasScrollOverflow = false;
        });
      }
      return;
    }
    final progress = (_scrollController.offset / maxScroll).clamp(0.0, 1.0);
    _triggerScrollIndicator();

    if (!_hasScrollOverflow) {
      setState(() {
        _hasScrollOverflow = true;
      });
    }
    if ((progress - _scrollProgress.value).abs() > 0.01) {
      _scrollProgress.value = progress;
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && _scrollController.hasClients) {
      _triggerScrollIndicator();
      final double delta = event.scrollDelta.dy != 0 ? event.scrollDelta.dy : event.scrollDelta.dx;
      final double targetOffset = (_scrollController.offset + delta).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController.jumpTo(targetOffset);
    }
  }

  String _resolveTabTitle(String noteId) {
    return WorkspaceStorageService.instance.getLiveNoteTitle(noteId) ??
        widget.noteTitles[noteId] ??
        'Nota sem título';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        WorkspaceStorageService.instance,
        MoscaroThemeController.instance,
      ]),
      builder: (context, _) {
        final screenWidth = MediaQuery.of(context).size.width;
        final isMobile = screenWidth < 600;
        final double absoluteMaxWidth = isMobile
            ? (screenWidth - 32.0).clamp(196.0, screenWidth)
            : (screenWidth * 0.85).clamp(240.0, 950.0);

        final double iconBtnSize = isMobile ? 28.0 : 24.0;
        final double spacing = isMobile ? 4.0 : 6.0;
        final ButtonStyle compactIconStyle = IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: Size(iconBtnSize, iconBtnSize),
          fixedSize: Size(iconBtnSize, iconBtnSize),
          padding: EdgeInsets.zero,
        );

        // Largura uniforme e padronizada para todas as abas (148px + 6px gap)
        final double tabsWidth = widget.activeNoteIds.isEmpty
            ? 120.0
            : widget.activeNoteIds.length * (NoteTabBar.tabItemWidth + 6.0) + 2.0;

        final double leftChrome = spacing +
            (widget.onBackToHome != null ? iconBtnSize + spacing : 0.0) +
            iconBtnSize +
            spacing +
            1.0 +
            spacing;
        final double rightChrome = spacing +
            1.0 +
            spacing +
            iconBtnSize +
            (widget.onToggleMinimap != null ? spacing + iconBtnSize : 0.0) +
            spacing +
            iconBtnSize +
            spacing;
        // +8.0 referente ao padding horizontal (4 + 4) interno da barra
        final double desiredWidth = 8.0 + leftChrome + rightChrome + tabsWidth;
        final double targetWidth = desiredWidth.clamp(isMobile ? 196.0 : 220.0, absoluteMaxWidth);

        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final accentSecondary = theme.accentSecondary;
        final isLight = MoscaroTokens.isLight;
        final textPrimary = MoscaroTokens.textPrimary;
        final textSecondary = MoscaroTokens.textSecondary;
        final iconColor = MoscaroTokens.iconInactive;
        final dividerColor = isLight ? Colors.black12 : Colors.white24;

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = math.max(0.0, constraints.maxWidth);
            final effectiveTargetWidth = maxW > 0 ? math.min(targetWidth, maxW) : targetWidth;

            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              height: 40,
              width: effectiveTargetWidth,
              child: ClipRect(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                          SizedBox(width: spacing),
                          if (widget.onBackToHome != null) ...[
                            IconButton(
                              icon: SvgIcon(
                                name: 'home',
                                size: 16,
                                color: iconColor,
                              ),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                widget.onBackToHome!();
                              },
                              tooltip: 'Página Inicial (Home)',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              style: compactIconStyle,
                            ),
                            SizedBox(width: spacing),
                          ],
                          TapRegion(
                            groupId: 'note_sidebar_region',
                            child: IconButton(
                              icon: SvgIcon(
                                assetName: 'grid',
                                size: 18,
                                color: widget.isSidebarOpen ? accent : iconColor,
                              ),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                widget.onToggleSidebar();
                              },
                              tooltip: 'Menu de Notas',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              style: compactIconStyle,
                            ),
                          ),
                          SizedBox(width: spacing),
                          Container(width: 1, height: 14, color: dividerColor),
                          SizedBox(width: spacing),
                          Expanded(
                            child: widget.activeNoteIds.isEmpty
                                ? Center(
                                    child: Text(
                                      'Nenhuma nota aberta',
                                      style: TextStyle(color: textSecondary.withValues(alpha: 0.6), fontSize: 12),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  )
                                : Listener(
                                    onPointerSignal: _handlePointerSignal,
                                    child: ScrollConfiguration(
                                      behavior: ScrollConfiguration.of(context).copyWith(
                                        dragDevices: {
                                          PointerDeviceKind.touch,
                                          PointerDeviceKind.mouse,
                                          PointerDeviceKind.trackpad,
                                        },
                                        scrollbars: false,
                                      ),
                                      child: Builder(
                                        builder: (context) {
                                          final selectedIndex = widget.selectedNoteId != null
                                              ? widget.activeNoteIds.indexOf(widget.selectedNoteId!)
                                              : -1;
                                          final isEconomy = theme.liquidGlassEconomy;
                                          return ClipRect(
                                            child: Stack(
                                              clipBehavior: Clip.hardEdge,
                                              children: [
                                                if (selectedIndex >= 0)
                                                  Positioned.fill(
                                                    child: LayoutBuilder(
                                                      builder: (context, tabAreaConstraints) {
                                                        final double areaW = tabAreaConstraints.maxWidth;
                                                        return TweenAnimationBuilder<double>(
                                                          tween: Tween<double>(end: selectedIndex.toDouble()),
                                                          duration: Duration(milliseconds: isEconomy ? 140 : 210),
                                                          curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                                                          builder: (context, animatedIndex, child) {
                                                            return AnimatedBuilder(
                                                              animation: _scrollController,
                                                              builder: (context, _) {
                                                                final scrollOffset = _scrollController.hasClients
                                                                    ? _scrollController.offset
                                                                    : 0.0;
                                                                final rawLeft =
                                                                    animatedIndex * (NoteTabBar.tabItemWidth + 6.0) -
                                                                        scrollOffset;
                                                                if (rawLeft + NoteTabBar.tabItemWidth <= 0.0 ||
                                                                    rawLeft >= areaW) {
                                                                  return const SizedBox.shrink();
                                                                }
                                                                return Align(
                                                                  alignment: Alignment.centerLeft,
                                                                  child: Transform.translate(
                                                                    offset: Offset(rawLeft, 0.0),
                                                                    child: OverflowBox(
                                                                      minWidth: NoteTabBar.tabItemWidth,
                                                                      maxWidth: NoteTabBar.tabItemWidth,
                                                                      minHeight: 32.0,
                                                                      maxHeight: 32.0,
                                                                      alignment: Alignment.centerLeft,
                                                                      child: child!,
                                                                    ),
                                                                  ),
                                                                );
                                                              },
                                                            );
                                                          },
                                                          child: Padding(
                                                            padding: const EdgeInsets.symmetric(horizontal: 3.0),
                                                            child: Builder(
                                                              builder: (innerCtx) {
                                                                final resolved = MoscaroGlassQuality.resolveNestedLayer(
                                                                  innerCtx,
                                                                  MoscaroGlassPreset.activeLens(
                                                                    tintColor: accent,
                                                                    tintOpacity: isLight ? 0.28 : 0.24,
                                                                  ),
                                                                );
                                                                return AdaptiveGlass(
                                                                  shape: const LiquidRoundedSuperellipse(
                                                                    borderRadius: MoscaroTokens.radiusButton,
                                                                  ),
                                                                  quality: MoscaroGlassQuality.current,
                                                                  useOwnLayer: resolved.useOwnLayer,
                                                                  allowElevation: resolved.allowElevation,
                                                                  settings: resolved.settings,
                                                                  child: const SizedBox.expand(),
                                                                );
                                                              },
                                                            ),
                                                          ),
                                                  );
                                                    },
                                                  ),
                                                  ),
                                              ReorderableListView.builder(
                                        scrollController: _scrollController,
                                        scrollDirection: Axis.horizontal,
                                        physics: const BouncingScrollPhysics(),
                                        buildDefaultDragHandles: false,
                                        proxyDecorator: (child, index, animation) {
                                          return Material(
                                            color: Colors.transparent,
                                            child: child,
                                          );
                                        },
                                        onReorderItem: (oldIndex, newIndex) {
                                          HapticFeedback.selectionClick();
                                          widget.onReorderTabs?.call(oldIndex, newIndex);
                                        },
                                        itemCount: widget.activeNoteIds.length,
                                        itemBuilder: (context, index) {
                                          final noteId = widget.activeNoteIds[index];
                                          final isSelected = noteId == widget.selectedNoteId;
                                          final title = _resolveTabTitle(noteId);

                                          return ReorderableDragStartListener(
                                            key: ValueKey('tab_$noteId'),
                                            index: index,
                                            child: _NoteTabItem(
                                              noteId: noteId,
                                              title: title,
                                              isSelected: isSelected,
                                              isLight: isLight,
                                              accent: accent,
                                              textPrimary: textPrimary,
                                              textSecondary: textSecondary,
                                              onSelect: widget.onSelectNote,
                                              onHover: widget.onHoverNote,
                                              onClose: widget.onCloseNote,
                                            ),
                                          );
                                        },
                                      ),
                                            ],
                                          ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                          ),
                          SizedBox(width: spacing),
                          Container(width: 1, height: 14, color: dividerColor),
                          SizedBox(width: spacing),
                          IconButton(
                            icon: SvgIcon(name: 'plus', color: iconColor, size: 16),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              widget.onAddNote();
                            },
                            tooltip: 'Nova Nota',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            style: compactIconStyle,
                          ),
                          SizedBox(width: spacing),
                          if (widget.onToggleMinimap != null) ...[
                            IconButton(
                              icon: SvgIcon(
                                name: 'layout',
                                size: 16,
                                color: widget.isMinimapOpen
                                    ? MoscaroThemeController.instance.currentTheme.accentPrimary
                                    : iconColor,
                              ),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                widget.onToggleMinimap?.call();
                              },
                              tooltip: widget.isMinimapOpen ? 'Ocultar Minimapa' : 'Mostrar Minimapa',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              style: compactIconStyle,
                            ),
                            SizedBox(width: spacing),
                          ],
                          IconButton(
                            icon: SvgIcon(assetName: 'settings', size: 16, color: iconColor),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              widget.onOpenSettings();
                            },
                            tooltip: 'Configurações (Ctrl + ,)',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            style: compactIconStyle,
                          ),
                          SizedBox(width: spacing),
                        ],
                      ),
                    ),
                    ),
                    if (widget.activeNoteIds.isNotEmpty && _hasScrollOverflow)
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 1,
                        child: AnimatedOpacity(
                          opacity: _showScrollIndicator ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOutCubic,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(1),
                            child: Container(
                              height: 2.0,
                              width: double.infinity,
                              color: isLight ? Colors.black12 : Colors.white12,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: ValueListenableBuilder<double>(
                                  valueListenable: _scrollProgress,
                                  builder: (context, progress, _) {
                                    return FractionallySizedBox(
                                      widthFactor: progress.clamp(0.1, 1.0),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [accent, accentSecondary],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ).moscaroV2(
              borderRadius: MoscaroTokens.radiusPill,
              enableBlur: MoscaroTokens.enableToolbarBlur,
              padding: EdgeInsets.zero,
            );
          },
        );
      },
    );
  }
}

class _NoteTabItem extends StatefulWidget {
  final String noteId;
  final String title;
  final bool isSelected;
  final bool isLight;
  final Color accent;
  final Color textPrimary;
  final Color textSecondary;
  final ValueChanged<String> onSelect;
  final ValueChanged<String>? onHover;
  final ValueChanged<String> onClose;

  const _NoteTabItem({
    super.key,
    required this.noteId,
    required this.title,
    required this.isSelected,
    required this.isLight,
    required this.accent,
    required this.textPrimary,
    required this.textSecondary,
    required this.onSelect,
    this.onHover,
    required this.onClose,
  });

  @override
  State<_NoteTabItem> createState() => _NoteTabItemState();
}

class _NoteTabItemState extends State<_NoteTabItem> with SingleTickerProviderStateMixin {
  bool _isHovered = false;
  bool _isCloseHovered = false;
  late final SingleSpringController _selectSpring;

  @override
  void initState() {
    super.initState();
    _selectSpring = SingleSpringController(
      vsync: this,
      spring: GlassSpring.snappy(duration: const Duration(milliseconds: 210)),
      initialValue: widget.isSelected ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant _NoteTabItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSelected != oldWidget.isSelected) {
      final economy = MoscaroThemeController.instance.currentTheme.liquidGlassEconomy;
      _selectSpring.spring = economy
          ? GlassSpring.smooth(duration: const Duration(milliseconds: 140))
          : GlassSpring.snappy(duration: const Duration(milliseconds: 210));
      _selectSpring.animateTo(widget.isSelected ? 1.0 : 0.0);
    }
  }

  @override
  void dispose() {
    _selectSpring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        if (event.buttons == kMiddleMouseButton) {
          widget.onClose(widget.noteId);
        }
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          setState(() => _isHovered = true);
          if (!widget.isSelected) {
            widget.onHover?.call(widget.noteId);
          }
        },
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onSelect(widget.noteId);
          },
          child: GlassGlow(
            glowColor: widget.accent.withValues(alpha: 0.3),
            glowRadius: 1.1,
            child: ListenableBuilder(
              listenable: _selectSpring,
              builder: (context, child) {
                final double pop = 1.0 + (_selectSpring.value * (1.0 - _selectSpring.value)).clamp(0.0, 0.25) * 0.14;
                return Transform.scale(
                  scale: (_isHovered ? 1.025 : 1.0) * pop,
                  child: child,
                );
              },
              child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.only(right: 6),
              width: NoteTabBar.tabItemWidth,
              padding: const EdgeInsets.only(left: 12, right: 6),
              decoration: BoxDecoration(
                color: widget.isSelected
                    ? Colors.transparent
                    : (_isHovered
                        ? (widget.isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.06))
                        : Colors.transparent),
                borderRadius: BorderRadius.circular(MoscaroTokens.radiusButton),
                border: Border.all(
                  color: widget.isSelected
                      ? Colors.transparent
                      : (_isHovered
                          ? (widget.isLight ? Colors.black.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.12))
                          : Colors.transparent),
                  width: 1.0,
                ),
                boxShadow: null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        color: widget.isSelected
                            ? (widget.isLight ? widget.accent : widget.textPrimary)
                            : widget.textSecondary,
                        fontSize: 12,
                        fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.normal,
                      ),
                      strutStyle: const StrutStyle(
                        fontSize: 12,
                        height: 1.0,
                        leading: 0,
                        forceStrutHeight: true,
                      ),
                      textHeightBehavior: const TextHeightBehavior(
                        applyHeightToFirstAscent: false,
                        applyHeightToLastDescent: false,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _isCloseHovered = true),
                    onExit: (_) => setState(() => _isCloseHovered = false),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onClose(widget.noteId);
                      },
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 20, minHeight: 24),
                        alignment: Alignment.center,
                        child: AnimatedScale(
                          scale: _isCloseHovered ? 1.2 : 1.0,
                          duration: const Duration(milliseconds: 100),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _isCloseHovered
                                  ? Colors.redAccent.withValues(alpha: 0.25)
                                  : Colors.transparent,
                            ),
                            child: SvgIcon(
                              name: 'close',
                              size: 11,
                              color: _isCloseHovered
                                  ? Colors.redAccent
                                  : (widget.isSelected
                                      ? widget.textSecondary
                                      : widget.textSecondary.withValues(alpha: 0.5)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}
