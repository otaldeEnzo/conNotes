import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'svg_icon.dart';

/// Botão padrão universal do conNotes.
///
/// Renderiza automaticamente em **Liquid Glass** (herdando `MoscaroGlassPreset`)
/// sempre que o modo Liquid Glass estiver ativo nas configurações, e faz fallback
/// suave para superfície fosca Moscaro quando desativado.
class MoscaroLiquidButton extends StatefulWidget {
  final VoidCallback? onPressed;
  final Widget? child;
  final String? label;
  final String? iconName;
  final bool isSelected;
  final bool isPrimary;
  final Color? accentColor;
  final Color? foregroundColor;
  final EdgeInsetsGeometry? padding;
  final double borderRadius;
  final bool isCircle;
  final double? width;
  final double? height;
  final String? tooltip;
  final double iconSize;
  final double fontSize;
  final bool enableHaptics;
  final bool? useOwnLayer;

  const MoscaroLiquidButton({
    super.key,
    required this.onPressed,
    this.child,
    this.label,
    this.iconName,
    this.isSelected = false,
    this.isPrimary = false,
    this.accentColor,
    this.foregroundColor,
    this.padding,
    this.borderRadius = MoscaroTokens.radiusPill,
    this.isCircle = false,
    this.width,
    this.height,
    this.tooltip,
    this.iconSize = 14.0,
    this.fontSize = 11.5,
    this.enableHaptics = true,
    this.useOwnLayer,
  });

  @override
  State<MoscaroLiquidButton> createState() => _MoscaroLiquidButtonState();
}

class _MoscaroLiquidButtonState extends State<MoscaroLiquidButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final bool isLight = MoscaroTokens.isLight;
        final bool enabled = widget.onPressed != null;
        final bool active = widget.isSelected || widget.isPrimary;
        final bool isMicroButton =
            (widget.width != null && widget.width! <= 24) ||
            (widget.height != null && widget.height! <= 24);
        final bool useLiquid = MoscaroGlassQuality.current != GlassQuality.minimal;
        final Color effectiveAccent = widget.accentColor ?? theme.accentPrimary;

        final Color resolvedFg = widget.foregroundColor ??
            (active
                ? (isLight ? effectiveAccent : Colors.white)
                : (_isHovered && enabled
                    ? MoscaroTokens.textPrimary
                    : MoscaroTokens.textSecondary));

        final Color resolvedIconColor = widget.foregroundColor ??
            (active
                ? effectiveAccent
                : (_isHovered && enabled
                    ? MoscaroTokens.textPrimary
                    : MoscaroTokens.textSecondary));

        final Widget innerContent = widget.child ??
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (widget.iconName != null)
                  SvgIcon(
                    name: widget.iconName!,
                    size: widget.iconSize,
                    color: enabled
                        ? resolvedIconColor
                        : resolvedIconColor.withValues(alpha: 0.4),
                  ),
                if (widget.iconName != null && widget.label != null)
                  const SizedBox(width: 5),
                if (widget.label != null)
                  Flexible(
                    child: Text(
                      widget.label!,
                      style: TextStyle(
                        color: enabled
                            ? resolvedFg
                            : resolvedFg.withValues(alpha: 0.4),
                        fontSize: widget.fontSize,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        letterSpacing: 0.1,
                        height: 1.1,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            );

        final EdgeInsetsGeometry resolvedPadding = widget.padding ??
            (widget.isCircle
                ? const EdgeInsets.all(6)
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 6));

        Widget surface;
        if (useLiquid) {
          final LiquidGlassSettings glassSettings = active
              ? MoscaroGlassPreset.activeLens(
                  tintColor: effectiveAccent,
                  tintOpacity: widget.isPrimary
                      ? (isLight ? 0.30 : 0.34)
                      : (isLight ? 0.24 : 0.28),
                )
              : MoscaroGlassPreset.buttonSurface(
                  tintColor: _isHovered && enabled ? effectiveAccent : null,
                  isHovered: _isHovered && enabled,
                );
          final LiquidGlassSettings baseGlassSettings =
              (!active && isMicroButton)
                  ? glassSettings.copyWith(
                      thickness: 14.0,
                      chromaticAberration: 0.008,
                      rimLight: 0.44,
                      fresnelStrength: 0.38,
                    )
                  : glassSettings;
          final LiquidGlassSettings effectiveGlassSettings = enabled
              ? baseGlassSettings
              : baseGlassSettings.copyWith(
                  visibility: (baseGlassSettings.visibility * 0.55).clamp(0.25, 1.0),
                );
          final resolved = MoscaroGlassQuality.resolveNestedLayer(
            context,
            effectiveGlassSettings,
            useOwnLayerOverride: widget.useOwnLayer,
          );

          surface = AdaptiveGlass(
            useOwnLayer: resolved.useOwnLayer,
            quality: resolved.quality,
            allowElevation: resolved.allowElevation,
            isInteractive: true,
            shape: widget.isCircle
                ? const LiquidOval()
                : LiquidRoundedSuperellipse(borderRadius: widget.borderRadius),
            settings: resolved.settings,
            child: Container(
              width: widget.width,
              height: widget.height,
              padding: resolvedPadding,
              alignment: widget.width != null ? Alignment.center : null,
              child: widget.width != null
                  ? innerContent
                  : Center(
                      widthFactor: 1.0,
                      heightFactor: 1.0,
                      child: innerContent,
                    ),
            ),
          );
        } else {
          final ShapeBorder fallbackShape = widget.isCircle
              ? CircleBorder(
                  side: BorderSide(
                    color: active
                        ? effectiveAccent.withValues(alpha: 0.6)
                        : (isLight
                            ? Colors.black.withValues(alpha: 0.10)
                            : Colors.white.withValues(alpha: 0.12)),
                    width: 1.0,
                  ),
                )
              : RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  side: BorderSide(
                    color: active
                        ? effectiveAccent.withValues(alpha: 0.6)
                        : (isLight
                            ? Colors.black.withValues(alpha: 0.10)
                            : Colors.white.withValues(alpha: 0.12)),
                    width: 1.0,
                  ),
                );

          surface = AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: widget.width,
            height: widget.height,
            padding: resolvedPadding,
            alignment: widget.width != null ? Alignment.center : null,
            decoration: ShapeDecoration(
              color: active
                  ? effectiveAccent.withValues(alpha: isLight ? 0.16 : 0.20)
                  : (_isHovered && enabled
                      ? (isLight
                          ? Colors.black.withValues(alpha: 0.06)
                          : Colors.white.withValues(alpha: 0.09))
                      : (isLight
                          ? Colors.black.withValues(alpha: 0.03)
                          : Colors.white.withValues(alpha: 0.05))),
              shape: fallbackShape,
            ),
            child: widget.width != null
                ? innerContent
                : Center(
                    widthFactor: 1.0,
                    heightFactor: 1.0,
                    child: innerContent,
                  ),
          );
        }

        final double targetScale = !enabled
            ? 1.0
            : (_isPressed ? 0.95 : (_isHovered ? 1.03 : 1.0));

        Widget interactive = MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() {
            _isHovered = false;
            _isPressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => setState(() => _isPressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _isPressed = false) : null,
            onTapCancel: () => setState(() => _isPressed = false),
            onTap: enabled
                ? () {
                    if (widget.enableHaptics) {
                      HapticFeedback.selectionClick();
                    }
                    widget.onPressed!();
                  }
                : null,
            child: AnimatedScale(
              scale: targetScale,
              duration: const Duration(milliseconds: 90),
              curve: Curves.easeOutCubic,
              child: useLiquid
                  ? surface
                  : Opacity(
                      opacity: enabled ? 1.0 : 0.45,
                      child: surface,
                    ),
            ),
          ),
        );

        if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
          interactive = Tooltip(
            message: widget.tooltip!,
            child: interactive,
          );
        }

        return interactive;
      },
    );
  }
}
