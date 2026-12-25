import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'svg_icon.dart';

class MoscaroGlassMenuItem<T> {
  final T value;
  final String label;
  final String? svgIconName;
  final IconData? icon;
  final Color? color;
  final bool isDestructive;
  final bool isDivider;

  const MoscaroGlassMenuItem({
    required this.value,
    required this.label,
    this.svgIconName,
    this.icon,
    this.color,
    this.isDestructive = false,
    this.isDivider = false,
  });

  const MoscaroGlassMenuItem.divider({
    required this.value,
  })  : label = '',
        svgIconName = null,
        icon = null,
        color = null,
        isDestructive = false,
        isDivider = true;
}

/// Botão e Menu Popover Flutuante no Padrão Moscaro v2 com Vidro Líquido Real e Blur.
class MoscaroGlassPopupMenu<T> extends StatelessWidget {
  final List<MoscaroGlassMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final Widget? icon;
  final String? tooltip;

  const MoscaroGlassPopupMenu({
    super.key,
    required this.items,
    required this.onSelected,
    this.icon,
    this.tooltip,
  });

  static Widget _glassPopupTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Sem FadeTransition/OpacityLayer: no Impeller, Opacity sobre BackdropFilter
    // quebra o sampling e gera flash esbranquiçado/transparente na animação.
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return ScaleTransition(
      scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
      alignment: Alignment.topCenter,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }

  /// Exibe o menu glass flutuante diretamente em coordenadas de tela arbitrárias (Long-Press)
  static Future<T?> showAtPosition<T>({
    required BuildContext context,
    required Offset position,
    required List<MoscaroGlassMenuItem<T>> items,
    ValueChanged<T>? onSelected,
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'MoscaroGlassMenu',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      transitionBuilder: _glassPopupTransition,
      pageBuilder: (ctx, anim1, anim2) {
        return ListenableBuilder(
          listenable: MoscaroThemeController.instance,
          builder: (context, _) {
            final activeTheme = MoscaroThemeController.instance.currentTheme;
            final activeAccent = activeTheme.accentPrimary;
            final isBlurEnabled = activeTheme.enableModalsBlur;
            final effectiveBlur = isBlurEnabled ? activeTheme.blurSigma : 0.0;
            final screenWidth = MediaQuery.of(context).size.width;
            final screenHeight = MediaQuery.of(context).size.height;

            final double estimatedHeight = items.length * 36.0 + 20.0;

            return Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
                Positioned(
                  left: position.dx.clamp(16.0, math.max(16.0, screenWidth - 195.0)),
                  top: position.dy.clamp(16.0, math.max(16.0, screenHeight - estimatedHeight - 16.0)),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Container(
                      width: 180,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: items.map((item) {
                          if (item.isDivider) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                              child: Divider(
                                height: 1,
                                thickness: 1,
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            );
                          }
                          return _GlassMenuItemWidget<T>(
                            item: item,
                            accentColor: activeAccent,
                            onTap: () {
                              Navigator.of(ctx).pop(item.value);
                              onSelected?.call(item.value);
                            },
                          );
                        }).toList(),
                      ),
                    ).moscaroV2(
                      borderRadius: 16,
                      blurSigma: effectiveBlur,
                      enableBlur: isBlurEnabled && effectiveBlur > 0,
                      backgroundColor: MoscaroTokens.glassTint,
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                      borderColor: MoscaroTokens.isLight
                          ? MoscaroTokens.borderSubtle
                          : activeAccent.withValues(alpha: 0.28),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showMenu(BuildContext context) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'MoscaroGlassMenu',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      transitionBuilder: _glassPopupTransition,
      pageBuilder: (ctx, anim1, anim2) {
        return ListenableBuilder(
          listenable: MoscaroThemeController.instance,
          builder: (context, _) {
            final activeTheme = MoscaroThemeController.instance.currentTheme;
            final activeAccent = activeTheme.accentPrimary;
            final isBlurEnabled = activeTheme.enableModalsBlur;
            final effectiveBlur = isBlurEnabled ? activeTheme.blurSigma : 0.0;

            final screenSize = MediaQuery.of(context).size;
            final double estimatedHeight = items.length * 36.0 + 20.0;
            final double calculatedTop = (offset.dy + size.height + 6.0 + estimatedHeight > screenSize.height - 12.0)
                ? (offset.dy - estimatedHeight - 6.0).clamp(12.0, math.max(12.0, screenSize.height - estimatedHeight - 12.0))
                : (offset.dy + size.height + 6.0);
            final double calculatedLeft = (offset.dx + size.width - 175.0).clamp(12.0, math.max(12.0, screenSize.width - 187.0));

            return Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
                Positioned(
                  left: calculatedLeft,
                  top: calculatedTop,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Container(
                      width: 175,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: items.map((item) {
                          if (item.isDivider) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                              child: Divider(
                                height: 1,
                                thickness: 1,
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            );
                          }
                          return _GlassMenuItemWidget<T>(
                            item: item,
                            accentColor: activeAccent,
                            onTap: () {
                              Navigator.of(ctx).pop(item.value);
                              onSelected(item.value);
                            },
                          );
                        }).toList(),
                      ),
                    ).moscaroV2(
                      borderRadius: 16,
                      blurSigma: effectiveBlur,
                      enableBlur: isBlurEnabled && effectiveBlur > 0,
                      backgroundColor: MoscaroTokens.glassTint,
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                      borderColor: MoscaroTokens.isLight
                          ? MoscaroTokens.borderSubtle
                          : MoscaroTokens.borderGlow,
                      borderWidth: 1.0,
                      customShadows: [
                        BoxShadow(
                          color: MoscaroTokens.isLight
                              ? const Color(0x180F172A)
                              : Colors.black.withValues(alpha: 0.55),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final isBlurEnabled = theme.enableCardsBlur || theme.enableModalsBlur;
        final effectiveBlur = isBlurEnabled ? theme.blurSigma : 0.0;

        Widget buttonWidget = GestureDetector(
          onTap: () => _showMenu(context),
          behavior: HitTestBehavior.opaque,
          child: icon ??
              Container(
                padding: const EdgeInsets.all(6),
                child: SvgIcon(name: 'more_vertical', color: MoscaroTokens.iconInactive, size: 14),
              ).moscaroV2(
                borderRadius: 10,
                blurSigma: effectiveBlur,
                enableBlur: isBlurEnabled && effectiveBlur > 0,
                backgroundColor: MoscaroTokens.glassTint,
                borderColor: MoscaroTokens.isLight
                    ? MoscaroTokens.borderSubtle
                    : MoscaroTokens.borderGlow,
                borderWidth: 1.0,
                padding: const EdgeInsets.all(6),
              ),
        );

        if (tooltip != null && tooltip!.isNotEmpty) {
          return Tooltip(message: tooltip!, child: buttonWidget);
        }
        return buttonWidget;
      },
    );
  }
}

class _GlassMenuItemWidget<T> extends StatefulWidget {
  final MoscaroGlassMenuItem<T> item;
  final Color accentColor;
  final VoidCallback onTap;

  const _GlassMenuItemWidget({
    required this.item,
    required this.accentColor,
    required this.onTap,
  });

  @override
  State<_GlassMenuItemWidget<T>> createState() => _GlassMenuItemWidgetState<T>();
}

class _GlassMenuItemWidgetState<T> extends State<_GlassMenuItemWidget<T>> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isDestructive = item.isDestructive;
    final color = isDestructive
        ? const Color(0xFFEF4444)
        : (_isHovered ? widget.accentColor : MoscaroTokens.textPrimary);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 1.5),
          decoration: BoxDecoration(
            color: _isHovered
                ? (isDestructive
                    ? const Color(0xFFEF4444).withValues(alpha: 0.14)
                    : widget.accentColor.withValues(alpha: 0.14))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _isHovered
                  ? (isDestructive
                      ? const Color(0xFFEF4444).withValues(alpha: 0.35)
                      : widget.accentColor.withValues(alpha: 0.35))
                  : Colors.transparent,
              width: 0.8,
            ),
          ),
          child: Row(
            children: [
              if (item.svgIconName != null)
                SvgIcon(name: item.svgIconName!, size: 14, color: color)
              else if (item.icon != null)
                Icon(item.icon, size: 14, color: color),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  item.label,
                  style: TextStyle(
                    color: color,
                    fontSize: 12.5,
                    fontWeight: _isHovered ? FontWeight.w600 : FontWeight.w500,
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
