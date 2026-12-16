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
import '../theme/toolbar_responsive_metrics.dart';
import 'svg_icon.dart';
import 'toolbar_recessed_group.dart';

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
  final ValueChanged<BuildContext>? onAddNoteWithContext;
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
    this.onAddNoteWithContext,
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
  int? _hoveredIndex;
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
        if (oldWidget.selectedNoteId != widget.selectedNoteId) {
          _scrollToSelectedTab();
        }
      });
    }
  }

  ScrollPosition? get _safeScrollPosition =>
      _scrollController.positions.length == 1 ? _scrollController.position : null;

  double get _safeScrollOffset =>
      _scrollController.positions.length == 1 ? _scrollController.offset : 0.0;

  void _scrollToSelectedTab() {
    final pos = _safeScrollPosition;
    if (pos == null || widget.selectedNoteId == null) return;
    final idx = widget.activeNoteIds.indexOf(widget.selectedNoteId!);
    if (idx < 0) return;
    final metrics = ToolbarResponsiveMetrics.of(context);
    final tabW = (144.0 * metrics.scale).clamp(118.0, 162.0);
    const gap = 4.0;
    final itemStart = idx * (tabW + gap);
    final itemEnd = itemStart + tabW;
    final viewport = pos.viewportDimension;
    final current = pos.pixels;
    double? target;
    if (itemStart < current) {
      target = itemStart;
    } else if (itemEnd > current + viewport) {
      target = itemEnd - viewport;
    }
    if (target != null) {
      _scrollController.animateTo(
        target.clamp(0.0, pos.maxScrollExtent),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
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
    final pos = _safeScrollPosition;
    if (pos == null) return;
    final maxScroll = pos.maxScrollExtent;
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
    final progress = (pos.pixels / maxScroll).clamp(0.0, 1.0);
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
    final pos = _safeScrollPosition;
    if (event is PointerScrollEvent && pos != null) {
      _triggerScrollIndicator();
      final double delta = event.scrollDelta.dy != 0 ? event.scrollDelta.dy : event.scrollDelta.dx;
      final double targetOffset = (pos.pixels + delta).clamp(
        0.0,
        pos.maxScrollExtent,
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
        final screenWidth = MediaQuery.sizeOf(context).width;
        final metrics = ToolbarResponsiveMetrics.of(context);
        final isMobile = screenWidth < 600;
        final double absoluteMaxWidth = isMobile
            ? (screenWidth - 32.0).clamp(210.0, screenWidth)
            : (screenWidth * 0.85).clamp(260.0, 960.0);

        final double barHeight = (metrics.buttonExtent + 8.0).clamp(36.0, 44.0);
        final double innerHeight = barHeight - 8.0;
        final double btnExtent = (innerHeight - 4.0).clamp(24.0, 32.0);
        final double iconSz = (15.5 * metrics.scale).clamp(13.0, 17.5);
        final double tabW = (144.0 * metrics.scale).clamp(118.0, 162.0);
        const double tabGap = 4.0;
        final double spacing = isMobile ? 3.0 : 4.0;

        final double tabsWidth = widget.activeNoteIds.isEmpty
            ? 124.0
            : widget.activeNoteIds.length * (tabW + tabGap) + 4.0;

        final int leftBtnCount = (widget.onBackToHome != null ? 1 : 0) + 1;
        final int rightBtnCount = 2 + (widget.onToggleMinimap != null ? 1 : 0);
        final double leftChrome = leftBtnCount * btnExtent + (leftBtnCount - 1) * 2.0 + 10.0 + spacing;
        final double rightChrome = rightBtnCount * btnExtent + (rightBtnCount - 1) * 2.0 + 10.0 + spacing;
        final double desiredWidth = 10.0 + leftChrome + rightChrome + tabsWidth;
        final double targetWidth = desiredWidth.clamp(isMobile ? 210.0 : 240.0, absoluteMaxWidth);

        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final accentSecondary = theme.accentSecondary;
        final isLight = MoscaroTokens.isLight;
        final textPrimary = MoscaroTokens.textPrimary;
        final textSecondary = MoscaroTokens.textSecondary;
        final iconColor = MoscaroTokens.iconInactive;
        final Color activeIconColor = (!isLight && accent.computeLuminance() < 0.25)
            ? Color.lerp(accent, Colors.white, 0.42)!
            : accent;

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = math.max(0.0, constraints.maxWidth);
            final effectiveTargetWidth = maxW > 0 ? math.min(targetWidth, maxW) : targetWidth;

            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              height: barHeight,
              width: effectiveTargetWidth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white.withValues(alpha: isLight ? 0.10 : 0.045),
                      Colors.transparent,
                      Colors.black.withValues(alpha: isLight ? 0.03 : 0.09),
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              ToolbarRecessedGroup(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.onBackToHome != null) ...[
                                      _TabBarActionButton(
                                        extent: btnExtent,
                                        iconSize: iconSz,
                                        iconName: 'home',
                                        tooltip: 'Página Inicial (Home)',
                                        isActive: false,
                                        accent: accent,
                                        activeIconColor: activeIconColor,
                                        inactiveIconColor: iconColor,
                                        isLight: isLight,
                                        onTap: widget.onBackToHome!,
                                      ),
                                      const SizedBox(width: 2),
                                    ],
                                    TapRegion(
                                      groupId: 'note_sidebar_region',
                                      child: _TabBarActionButton(
                                        extent: btnExtent,
                                        iconSize: iconSz + 1.0,
                                        assetName: 'grid',
                                        tooltip: 'Menu de Notas',
                                        isActive: widget.isSidebarOpen,
                                        accent: accent,
                                        activeIconColor: activeIconColor,
                                        inactiveIconColor: iconColor,
                                        isLight: isLight,
                                        onTap: widget.onToggleSidebar,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(width: spacing),
                              Expanded(
                                child: ToolbarRecessedGroup(
                                  child: widget.activeNoteIds.isEmpty
                                      ? Center(
                                          child: Text(
                                            'Nenhuma nota aberta',
                                            style: TextStyle(
                                              color: textSecondary.withValues(alpha: 0.65),
                                              fontSize: 12,
                                            ),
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
                                                final Widget tabsList = ReorderableListView.builder(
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
                                                    final isLast = index == widget.activeNoteIds.length - 1;
                                                    final nextId = !isLast ? widget.activeNoteIds[index + 1] : null;
                                                    final nextSelected = nextId != null && nextId == widget.selectedNoteId;
                                                    final hideDivider = isLast ||
                                                        isSelected ||
                                                        nextSelected ||
                                                        _hoveredIndex == index ||
                                                        _hoveredIndex == index + 1;

                                                    return ReorderableDragStartListener(
                                                      key: ValueKey('tab_$noteId'),
                                                      index: index,
                                                      child: _NoteTabItem(
                                                        noteId: noteId,
                                                        title: title,
                                                        width: tabW,
                                                        gap: tabGap,
                                                        isSelected: isSelected,
                                                        showRightDivider: !hideDivider,
                                                        isLight: isLight,
                                                        accent: activeIconColor,
                                                        textPrimary: textPrimary,
                                                        textSecondary: textSecondary,
                                                        onSelect: widget.onSelectNote,
                                                        onHover: (id) {
                                                          if (_hoveredIndex != index) {
                                                            setState(() => _hoveredIndex = index);
                                                          }
                                                          widget.onHoverNote?.call(id);
                                                        },
                                                        onHoverExit: () {
                                                          if (_hoveredIndex == index) {
                                                            setState(() => _hoveredIndex = null);
                                                          }
                                                        },
                                                        onClose: widget.onCloseNote,
                                                      ),
                                                    );
                                                  },
                                                );

                                                return ClipRRect(
                                                  borderRadius: BorderRadius.circular(999),
                                                  child: tabsList,
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                              SizedBox(width: spacing),
                              ToolbarRecessedGroup(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Builder(
                                      builder: (btnCtx) => _TabBarActionButton(
                                        extent: btnExtent,
                                        iconSize: iconSz,
                                        iconName: 'plus',
                                        tooltip: 'Nova Nota',
                                        isActive: false,
                                        accent: accent,
                                        activeIconColor: activeIconColor,
                                        inactiveIconColor: iconColor,
                                        isLight: isLight,
                                        onTap: () {
                                          if (widget.onAddNoteWithContext != null) {
                                            widget.onAddNoteWithContext!(btnCtx);
                                          } else {
                                            widget.onAddNote();
                                          }
                                        },
                                      ),
                                    ),
                                    if (widget.onToggleMinimap != null) ...[
                                      const SizedBox(width: 2),
                                      _TabBarActionButton(
                                        extent: btnExtent,
                                        iconSize: iconSz,
                                        iconName: 'layout',
                                        tooltip: widget.isMinimapOpen
                                            ? 'Ocultar Minimapa'
                                            : 'Mostrar Minimapa',
                                        isActive: widget.isMinimapOpen,
                                        accent: accent,
                                        activeIconColor: activeIconColor,
                                        inactiveIconColor: iconColor,
                                        isLight: isLight,
                                        onTap: widget.onToggleMinimap!,
                                      ),
                                    ],
                                    const SizedBox(width: 2),
                                    _TabBarActionButton(
                                      extent: btnExtent,
                                      iconSize: iconSz,
                                      assetName: 'settings',
                                      tooltip: 'Configurações (Ctrl + ,)',
                                      isActive: false,
                                      accent: accent,
                                      activeIconColor: activeIconColor,
                                      inactiveIconColor: iconColor,
                                      isLight: isLight,
                                      onTap: widget.onOpenSettings,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (widget.activeNoteIds.isNotEmpty && _hasScrollOverflow)
                        Positioned(
                          left: 20,
                          right: 20,
                          bottom: 1.5,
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
                borderColor: isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
                borderWidth: MoscaroTokens.borderWidthSubtle,
                padding: EdgeInsets.zero,
              ),
            );
          },
        );
      },
    );
  }
}

class _TabBarActionButton extends StatefulWidget {
  final double extent;
  final double iconSize;
  final String? iconName;
  final String? assetName;
  final String tooltip;
  final bool isActive;
  final Color accent;
  final Color activeIconColor;
  final Color inactiveIconColor;
  final bool isLight;
  final VoidCallback onTap;

  const _TabBarActionButton({
    required this.extent,
    required this.iconSize,
    this.iconName,
    this.assetName,
    required this.tooltip,
    required this.isActive,
    required this.accent,
    required this.activeIconColor,
    required this.inactiveIconColor,
    required this.isLight,
    required this.onTap,
  });

  @override
  State<_TabBarActionButton> createState() => _TabBarActionButtonState();
}

class _TabBarActionButtonState extends State<_TabBarActionButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final Color iconColor = widget.isActive
        ? widget.activeIconColor
        : (_isHovered
            ? (widget.isLight ? Colors.black87 : Colors.white)
            : widget.inactiveIconColor);

    Widget icon = SvgIcon(
      name: widget.iconName,
      assetName: widget.assetName,
      size: widget.iconSize,
      color: iconColor,
    );

    Widget buttonBody = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      width: widget.extent,
      height: widget.extent,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: !widget.isActive && _isHovered
            ? (widget.isLight
                ? Colors.black.withValues(alpha: 0.06)
                : Colors.white.withValues(alpha: 0.08))
            : Colors.transparent,
      ),
      child: icon,
    );

    if (widget.isActive) {
      buttonBody = SizedBox(
        width: widget.extent,
        height: widget.extent,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: AdaptiveGlass(
                shape: const LiquidOval(),
                quality: MoscaroGlassQuality.current,
                useOwnLayer: true,
                allowElevation: false,
                settings: MoscaroGlassPreset.activeLens(
                  tintColor: widget.accent,
                  tintOpacity: widget.isLight ? 0.24 : 0.20,
                ),
                child: const SizedBox.expand(),
              ),
            ),
            icon,
          ],
        ),
      );
    }

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onTap();
          },
          child: AnimatedScale(
            scale: _isHovered ? 1.05 : 1.0,
            duration: const Duration(milliseconds: 120),
            child: buttonBody,
          ),
        ),
      ),
    );
  }
}

class _NoteTabItem extends StatefulWidget {
  final String noteId;
  final String title;
  final double width;
  final double gap;
  final bool isSelected;
  final bool showRightDivider;
  final bool isLight;
  final Color accent;
  final Color textPrimary;
  final Color textSecondary;
  final ValueChanged<String> onSelect;
  final ValueChanged<String>? onHover;
  final VoidCallback? onHoverExit;
  final ValueChanged<String> onClose;

  const _NoteTabItem({
    required this.noteId,
    required this.title,
    required this.width,
    required this.gap,
    required this.isSelected,
    required this.showRightDivider,
    required this.isLight,
    required this.accent,
    required this.textPrimary,
    required this.textSecondary,
    required this.onSelect,
    this.onHover,
    this.onHoverExit,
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
          widget.onHover?.call(widget.noteId);
        },
        onExit: (_) {
          setState(() => _isHovered = false);
          widget.onHoverExit?.call();
        },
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
              child: Builder(
                builder: (innerCtx) {
                  final bool useLiquid =
                      MoscaroThemeController.instance.currentTheme.enableLiquidGlass;
                  final Widget tabRow = Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          widget.title,
                          style: TextStyle(
                            color: widget.isSelected
                                ? (widget.isLight ? widget.accent : widget.textPrimary)
                                : (_isHovered
                                    ? widget.textPrimary.withValues(alpha: 0.9)
                                    : widget.textSecondary),
                            fontSize: 12,
                            fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w500,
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
                            constraints: const BoxConstraints(minWidth: 20, minHeight: 22),
                            alignment: Alignment.center,
                            child: AnimatedScale(
                              scale: _isCloseHovered ? 1.18 : 1.0,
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
                                  size: 10.5,
                                  color: _isCloseHovered
                                      ? Colors.redAccent
                                      : (widget.isSelected
                                          ? widget.textPrimary.withValues(alpha: 0.80)
                                          : (_isHovered
                                              ? widget.textSecondary
                                              : widget.textSecondary.withValues(alpha: 0.45))),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );

                  final Widget pill = (widget.isSelected && useLiquid)
                      ? Builder(
                          builder: (glassCtx) {
                            final resolved = MoscaroGlassQuality.resolveNestedLayer(
                              glassCtx,
                              MoscaroGlassPreset.activeLens(
                                tintColor: widget.accent,
                              ),
                            );
                            return AdaptiveGlass(
                              useOwnLayer: resolved.useOwnLayer,
                              allowElevation: resolved.allowElevation,
                              shape: const LiquidRoundedSuperellipse(
                                borderRadius: MoscaroTokens.radiusPill,
                              ),
                              settings: resolved.settings,
                              quality: resolved.quality,
                              child: Container(
                                width: widget.width,
                                padding: const EdgeInsets.only(left: 12, right: 6),
                                alignment: Alignment.center,
                                child: tabRow,
                              ),
                            );
                          },
                        )
                      : AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutCubic,
                          width: widget.width,
                          padding: const EdgeInsets.only(left: 12, right: 6),
                          decoration: BoxDecoration(
                            color: widget.isSelected
                                ? widget.accent.withValues(alpha: widget.isLight ? 0.15 : 0.20)
                                : (_isHovered
                                    ? (widget.isLight
                                        ? Colors.black.withValues(alpha: 0.05)
                                        : Colors.white.withValues(alpha: 0.06))
                                    : Colors.transparent),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: widget.isSelected
                                  ? widget.accent.withValues(alpha: widget.isLight ? 0.6 : 0.85)
                                  : (_isHovered
                                      ? (widget.isLight
                                          ? Colors.black.withValues(alpha: 0.10)
                                          : Colors.white.withValues(alpha: 0.10))
                                      : Colors.transparent),
                              width: 0.9,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: tabRow),
                              AnimatedOpacity(
                                opacity: widget.showRightDivider ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 140),
                                child: Container(
                                  width: 1,
                                  height: 12,
                                  margin: const EdgeInsets.only(left: 2),
                                  color: widget.isLight ? Colors.black12 : Colors.white12,
                                ),
                              ),
                            ],
                          ),
                        );

                  return Padding(
                    padding: EdgeInsets.only(right: widget.gap),
                    child: pill,
                  );
                },
              ),
          ),
        ),
      ),
    ),
    );
  }
}
