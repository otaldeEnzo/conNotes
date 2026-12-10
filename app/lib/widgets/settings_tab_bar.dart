import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_glass_preset.dart';
import 'moscaro_liquid_button.dart';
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
        final theme = MoscaroThemeController.instance.currentTheme;
        final themeAccent = theme.accentPrimary;
        final useLiquid = theme.enableLiquidGlass;

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxBarWidth,
            maxHeight: 40,
          ),
          child: Container(
            height: 40,
            padding: const EdgeInsets.all(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 1. Botão de Voltar para Notas (Fixo à esquerda)
                SizedBox(
                  height: 32,
                  child: MoscaroLiquidButton(
                    onPressed: widget.onBackToNotes,
                    iconName: 'arrow_left',
                    label: (!isMobile || screenWidth > 380) ? 'Voltar' : null,
                    iconSize: 13,
                    fontSize: 12,
                    height: 32,
                    borderRadius: MoscaroTokens.radiusButton,
                    padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 10 : 12,
                      vertical: 0,
                    ),
                  ),
                ),

                // 2. Divisor Vertical Sutil
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Container(
                    width: 1,
                    height: 14,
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
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: SettingsCategory.values.map((category) {
                              final isSelected = widget.activeCategory == category;
                              final isHovered = _hoveredCategory == category;

                              final tabContent = Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  SvgIcon(
                                    assetName: category.iconName,
                                    size: 13,
                                    color: isSelected
                                        ? themeAccent
                                        : (isHovered ? textPrimary : textSecondary),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    category.label,
                                    style: TextStyle(
                                      color: isSelected
                                          ? (isLight ? themeAccent : textPrimary)
                                          : (isHovered ? textPrimary : textSecondary),
                                      fontSize: 12,
                                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                                      letterSpacing: 0.1,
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
                                  ),
                                ],
                              ),
                            );

                            return MouseRegion(
                              key: _categoryKeys[category],
                              cursor: SystemMouseCursors.click,
                              onEnter: (_) => setState(() => _hoveredCategory = category),
                              onExit: (_) => setState(() => _hoveredCategory = null),
                              child: GestureDetector(
                                onTap: () => widget.onSelectCategory(category),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 2),
                                  child: SizedBox(
                                    height: 32,
                                    child: (isSelected && useLiquid)
                                        ? Builder(
                                            builder: (innerCtx) {
                                              final resolved =
                                                  MoscaroGlassQuality
                                                      .resolveNestedLayer(
                                                innerCtx,
                                                MoscaroGlassPreset.activeLens(
                                                  tintColor: themeAccent,
                                                ),
                                              );
                                              return AdaptiveGlass(
                                                useOwnLayer:
                                                    resolved.useOwnLayer,
                                                allowElevation:
                                                    resolved.allowElevation,
                                                shape: const LiquidRoundedSuperellipse(
                                                  borderRadius:
                                                      MoscaroTokens.radiusButton,
                                                ),
                                                settings: resolved.settings,
                                                quality:
                                                    MoscaroGlassQuality.current,
                                                child: Center(child: tabContent),
                                              );
                                            },
                                          )
                                        : AnimatedContainer(
                                            duration: const Duration(milliseconds: 200),
                                            curve: Curves.easeOutCubic,
                                            decoration: BoxDecoration(
                                              color: isSelected
                                                  ? themeAccent.withValues(alpha: isLight ? 0.15 : 0.20)
                                                  : (isHovered
                                                      ? (isLight
                                                          ? Colors.black.withValues(alpha: 0.05)
                                                          : Colors.white.withValues(alpha: 0.08))
                                                      : Colors.transparent),
                                              borderRadius: BorderRadius.circular(MoscaroTokens.radiusButton),
                                              border: Border.all(
                                                color: isSelected
                                                    ? themeAccent.withValues(alpha: isLight ? 0.6 : 0.85)
                                                    : (isHovered
                                                        ? (isLight ? Colors.black12 : Colors.white24)
                                                        : Colors.transparent),
                                                width: isSelected ? 1.2 : 1.0,
                                              ),
                                            ),
                                            child: Center(child: tabContent),
                                          ),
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
