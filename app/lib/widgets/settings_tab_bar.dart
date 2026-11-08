import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_theme_controller.dart';
import 'settings_models.dart';
import 'svg_icon.dart';

/// Barra Superior de Configurações no padrão Moscaro v2 (Refinamento UI/UX Pro Max).
class SettingsTabBar extends StatefulWidget {
  final SettingsCategory activeCategory;
  final ValueChanged<SettingsCategory> onSelectCategory;
  final VoidCallback onBackToNotes;

  const SettingsTabBar({
    super.key,
    required this.activeCategory,
    required this.onSelectCategory,
    required this.onBackToNotes,
  });

  @override
  State<SettingsTabBar> createState() => _SettingsTabBarState();
}

class _SettingsTabBarState extends State<SettingsTabBar> {
  final ScrollController _scrollController = ScrollController();
  final Map<SettingsCategory, GlobalKey> _categoryKeys = {
    for (final cat in SettingsCategory.values) cat: GlobalKey(),
  };
  SettingsCategory? _hoveredCategory;
  bool _isBackHovered = false;

  @override
  void initState() {
    super.initState();
    _scrollToActiveCategory();
  }

  @override
  void didUpdateWidget(SettingsTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeCategory != widget.activeCategory) {
      _scrollToActiveCategory();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToActiveCategory() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final key = _categoryKeys[widget.activeCategory];
      if (key?.currentContext != null) {
        Scrollable.ensureVisible(
          key!.currentContext!,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: 0.5,
        );
      }
    });
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && _scrollController.hasClients) {
      final delta = event.scrollDelta.dy != 0 ? event.scrollDelta.dy : event.scrollDelta.dx;
      final target = (_scrollController.offset + delta).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final screenWidth = MediaQuery.sizeOf(context).width;
        final isMobile = screenWidth < 600;
        final availableWidth = (screenWidth - (isMobile ? 16.0 : 32.0)).clamp(200.0, double.infinity);
        final maxBarWidth = math.min(1190.0, availableWidth);

        final isLight = MoscaroTokens.isLight;
        final textPrimary = MoscaroTokens.textPrimary;
        final textSecondary = MoscaroTokens.textSecondary;
        final dividerColor = isLight ? Colors.black12 : Colors.white12;

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxBarWidth,
            maxHeight: 40,
          ),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 1. Botão de Voltar para Notas (Fixo à esquerda)
                MouseRegion(
                  onEnter: (_) => setState(() => _isBackHovered = true),
                  onExit: (_) => setState(() => _isBackHovered = false),
                  child: GestureDetector(
                    onTap: widget.onBackToNotes,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      padding: EdgeInsets.symmetric(
                        horizontal: isMobile ? 8 : 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _isBackHovered
                            ? (isLight ? Colors.black.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.12))
                            : (isLight ? Colors.black.withValues(alpha: 0.03) : Colors.white.withValues(alpha: 0.05)),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _isBackHovered
                              ? MoscaroTokens.auroraBlue.withValues(alpha: 0.5)
                              : (isLight ? Colors.black12 : Colors.white12),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SvgIcon(
                            assetName: 'arrow_left',
                            size: 13,
                            color: _isBackHovered ? MoscaroTokens.auroraBlue : textPrimary,
                          ),
                          if (!isMobile || screenWidth > 380) ...[
                            const SizedBox(width: 6),
                            Text(
                              'Voltar',
                              style: TextStyle(
                                color: _isBackHovered ? MoscaroTokens.auroraBlue : textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                // 2. Divisor Vertical Sutil
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Container(
                    width: 1,
                    color: dividerColor,
                  ),
                ),

                // 3. Abas de Configurações Scrolláveis (Touch, Stylus, Mouse, Trackpad)
                Expanded(
                  child: Listener(
                    onPointerSignal: _handlePointerSignal,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(
                        dragDevices: {
                          PointerDeviceKind.touch,
                          PointerDeviceKind.mouse,
                          PointerDeviceKind.trackpad,
                          PointerDeviceKind.stylus,
                        },
                        scrollbars: false,
                      ),
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: SettingsCategory.values.map((category) {
                            final isSelected = widget.activeCategory == category;
                            final isHovered = _hoveredCategory == category;

                            return MouseRegion(
                              key: _categoryKeys[category],
                              onEnter: (_) => setState(() => _hoveredCategory = category),
                              onExit: (_) => setState(() => _hoveredCategory = null),
                              child: GestureDetector(
                                onTap: () => widget.onSelectCategory(category),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.easeOutCubic,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  margin: const EdgeInsets.symmetric(horizontal: 2),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? (isLight ? MoscaroTokens.auroraBlue.withValues(alpha: 0.15) : MoscaroTokens.auroraBlue.withValues(alpha: 0.20))
                                        : (isHovered
                                            ? (isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.08))
                                            : Colors.transparent),
                                    gradient: isSelected
                                        ? LinearGradient(
                                            colors: [
                                              MoscaroTokens.auroraBlue.withValues(alpha: isLight ? 0.18 : 0.25),
                                              MoscaroTokens.auroraPurple.withValues(alpha: isLight ? 0.10 : 0.15),
                                            ],
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                          )
                                        : null,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: isSelected
                                          ? MoscaroTokens.auroraBlue.withValues(alpha: isLight ? 0.6 : 0.85)
                                          : (isHovered
                                              ? (isLight ? Colors.black12 : Colors.white24)
                                              : Colors.transparent),
                                      width: isSelected ? 1.3 : 1.0,
                                    ),
                                    boxShadow: isSelected
                                        ? [
                                            BoxShadow(
                                              color: MoscaroTokens.auroraBlue.withValues(alpha: 0.20),
                                              blurRadius: 8,
                                              spreadRadius: -2,
                                            ),
                                          ]
                                        : [],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SvgIcon(
                                        assetName: category.iconName,
                                        size: 13,
                                        color: isSelected
                                            ? MoscaroTokens.auroraBlue
                                            : (isHovered ? textPrimary : textSecondary),
                                      ),
                                      const SizedBox(width: 7),
                                      Text(
                                        category.label,
                                        style: TextStyle(
                                          color: isSelected
                                              ? (isLight ? MoscaroTokens.auroraBlue : textPrimary)
                                              : (isHovered ? textPrimary : textSecondary),
                                          fontSize: 12,
                                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                                          letterSpacing: 0.1,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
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
          padding: EdgeInsets.zero,
        );
      },
    );
  }
}
