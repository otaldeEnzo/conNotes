import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'svg_icon.dart';

/// Item descritivo para o seletor deslizante em Liquid Glass.
class MoscaroLiquidPillItem<T> {
  final T value;
  final String? label;
  final String? iconName;
  final String? tooltip;

  const MoscaroLiquidPillItem({
    required this.value,
    this.label,
    this.iconName,
    this.tooltip,
  });
}

/// Seletor exclusivo com lente deslizante real (`AnimatedGlassIndicator`) em Liquid Glass.
/// Mantém o efeito de vidro refrativo, dispersão cromática e brilho especular ativo
/// tanto durante o deslize quanto no estado parado (idle), em horizontal e vertical.
class MoscaroLiquidPillSelector<T> extends StatefulWidget {
  final List<MoscaroLiquidPillItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onSelected;
  final Color? accentColor;
  final Axis direction;
  final double itemExtent;
  final double crossAxisExtent;
  final double borderRadius;
  final double iconSize;
  final double fontSize;
  final bool showLabelWhenHorizontal;
  final bool stackIconAndLabel;

  const MoscaroLiquidPillSelector({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onSelected,
    this.accentColor,
    this.direction = Axis.horizontal,
    this.itemExtent = 78.0,
    this.crossAxisExtent = 34.0,
    this.borderRadius = MoscaroTokens.radiusPill,
    this.iconSize = 13.5,
    this.fontSize = 11.0,
    this.showLabelWhenHorizontal = true,
    this.stackIconAndLabel = false,
  });

  @override
  State<MoscaroLiquidPillSelector<T>> createState() =>
      _MoscaroLiquidPillSelectorState<T>();
}

class _MoscaroLiquidPillSelectorState<T>
    extends State<MoscaroLiquidPillSelector<T>> {
  final GlobalKey _contentKey = GlobalKey();
  int _transitionTick = 0;
  int? _hoveredIndex;
  double _prevCoord = 0.0;
  double _slideVelocity = 0.0;

  @override
  void didUpdateWidget(covariant MoscaroLiquidPillSelector<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedValue != widget.selectedValue) {
      _transitionTick++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final bool isEconomy = theme.liquidGlassEconomy;
    final bool isHorizontal = widget.direction == Axis.horizontal;
    final Color targetColor = widget.accentColor ?? theme.accentPrimary;
    final int count = widget.items.length;
    if (count == 0) return const SizedBox.shrink();

    final int selectedIdx = widget.items
        .indexWhere((item) => item.value == widget.selectedValue)
        .clamp(0, count - 1);

    final double totalMainExtent = widget.itemExtent * count;
    final double targetCoord =
        count > 1 ? (selectedIdx / (count - 1)) * 2.0 - 1.0 : 0.0;
    final double dirSign = (targetCoord - _prevCoord).sign;
    _slideVelocity = dirSign * 420.0;
    _prevCoord = targetCoord;

    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: targetColor),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, animatedColor, _) {
        final Color activeColor = animatedColor ?? targetColor;
        final LiquidGlassSettings lensSettings =
            MoscaroGlassPreset.activeLens(tintColor: activeColor);

        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetCoord),
          duration: Duration(milliseconds: isEconomy ? 150 : 280),
          curve: const Cubic(0.22, 1.0, 0.36, 1.0),
          builder: (context, coord, _) {
            final Alignment indicatorAlignment =
                isHorizontal ? Alignment(coord, 0.0) : Alignment(0.0, coord);

            return TweenAnimationBuilder<double>(
              key: ValueKey('pill_lens_pulse_$_transitionTick'),
              tween: Tween<double>(begin: 0.0, end: 1.0),
              duration: Duration(milliseconds: isEconomy ? 160 : 320),
              curve: Curves.easeOutCubic,
              builder: (context, pulseProgress, _) {
                // Em repouso (idle), mantém thickness = 0.78 para preservar o brilho
                // especular e a refração do vidro; durante o deslize sobe para 1.0.
                final double transitWave =
                    pulseProgress * (1.0 - pulseProgress) * 4.0;
                final double liveThickness =
                    (0.78 + 0.22 * transitWave).clamp(0.0, 1.0);
                final double liveVelocity = _slideVelocity * transitWave;

                return SizedBox(
                  width: isHorizontal ? totalMainExtent : widget.crossAxisExtent,
                  height: isHorizontal ? widget.crossAxisExtent : totalMainExtent,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      // 1. Itens interativos (capturados pela lente refrativa colorida acima)
                      RepaintBoundary(
                        key: _contentKey,
                        child: Flex(
                          direction: widget.direction,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int i = 0; i < count; i++)
                              _buildSegmentItem(
                                index: i,
                                item: widget.items[i],
                                isSelected: i == selectedIdx,
                                isHovered: _hoveredIndex == i,
                                isHorizontal: isHorizontal,
                                activeColor: activeColor,
                              ),
                          ],
                        ),
                      ),

                      // 3. Lente Liquid Glass real ACIMA do conteúdo (refração + dispersão cromática + brilho especular contínuo)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              AnimatedGlassIndicator(
                                backgroundKey: _contentKey,
                                velocity: liveVelocity,
                                itemCount: count,
                                alignment: indicatorAlignment,
                                direction: widget.direction,
                                thickness: liveThickness,
                                quality: MoscaroGlassQuality.current,
                                indicatorColor: Colors.transparent,
                                isBackgroundIndicator: false,
                                paintBackground: false,
                                paintGlass: true,
                                paintInnerShadow: false,
                                borderRadius: widget.borderRadius,
                                settings: lensSettings,
                                pinchStrength: isEconomy ? 0.0 : 0.65,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2.0,
                                  vertical: 2.5,
                                ),
                                expansion: EdgeInsets.zero,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildSegmentItem({
    required int index,
    required MoscaroLiquidPillItem<T> item,
    required bool isSelected,
    required bool isHovered,
    required bool isHorizontal,
    required Color activeColor,
  }) {
    final bool isLight = MoscaroTokens.isLight;
    final Color fgColor = isSelected
        ? activeColor
        : (isHovered ? MoscaroTokens.textPrimary : MoscaroTokens.textSecondary);
    final Color labelColor = isSelected
        ? (isLight ? activeColor : Colors.white)
        : (isHovered ? MoscaroTokens.textPrimary : MoscaroTokens.textSecondary);

    final bool showLabel = item.label != null &&
        (isHorizontal && widget.showLabelWhenHorizontal ||
            item.iconName == null);

    Widget content;
    if (item.iconName != null && showLabel) {
      if (widget.stackIconAndLabel) {
        content = Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgIcon(name: item.iconName!, size: widget.iconSize, color: fgColor),
            const SizedBox(height: 1.5),
            Text(
              item.label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: widget.fontSize,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: labelColor,
                height: 1.05,
              ),
            ),
          ],
        );
      } else {
        content = Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgIcon(name: item.iconName!, size: widget.iconSize, color: fgColor),
            const SizedBox(width: 4.5),
            Flexible(
              child: Text(
                item.label!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: widget.fontSize,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: labelColor,
                  height: 1.05,
                ),
              ),
            ),
          ],
        );
      }
    } else if (item.iconName != null) {
      content =
          SvgIcon(name: item.iconName!, size: widget.iconSize, color: fgColor);
    } else {
      content = Text(
        item.label ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: widget.fontSize,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          color: isSelected ? activeColor : labelColor,
          height: 1.05,
        ),
      );
    }

    Widget interactive = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hoveredIndex = index),
      onExit: (_) {
        if (_hoveredIndex == index) setState(() => _hoveredIndex = null);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSelected(item.value),
        child: SizedBox(
          width: isHorizontal ? widget.itemExtent : widget.crossAxisExtent,
          height: isHorizontal ? widget.crossAxisExtent : widget.itemExtent,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0),
              child: content,
            ),
          ),
        ),
      ),
    );

    if (item.tooltip != null) {
      interactive = Tooltip(message: item.tooltip!, child: interactive);
    }
    return interactive;
  }
}
