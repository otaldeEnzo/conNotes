import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'moscaro_smooth_scroll.dart';

/// Moscaro Modern Standard Sleek Scrollbar.
///
/// Encapsulates Flutter's [RawScrollbar] with a thin, non-intrusive track,
/// a translucent active theme accent thumb that smoothly reacts to light and dark modes,
/// and fast, firm mouse-wheel smooth scrolling via [MoscaroSmoothScroll].
class MoscaroSleekScrollbar extends StatelessWidget {
  /// The scrollable child widget (e.g. ListView, GridView, SingleChildScrollView).
  final Widget child;

  /// Optional ScrollController attached to the scrollable child.
  final ScrollController? controller;

  /// Whether the scrollbar thumb should always be visible or auto-hide.
  final bool thumbVisibility;

  /// Whether the scrollbar track should be visible.
  final bool trackVisibility;

  /// Custom thickness of the scrollbar thumb. Defaults to 4.0px.
  final double thickness;

  /// Padding around the scrollbar.
  final EdgeInsetsGeometry? padding;

  /// Optional custom thumb color override. If null, automatically binds to active theme accent.
  final Color? thumbColor;

  /// The scroll direction of the scrollbar. Defaults to [Axis.vertical].
  final Axis scrollDirection;

  /// Enables smooth mouse-wheel scrolling with firm clamping. Defaults to `true`.
  final bool enableSmoothScroll;

  const MoscaroSleekScrollbar({
    super.key,
    required this.child,
    this.controller,
    this.thumbVisibility = true,
    this.trackVisibility = false,
    this.thickness = 4.0,
    this.padding,
    this.thumbColor,
    this.scrollDirection = Axis.vertical,
    this.enableSmoothScroll = true,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final activeTheme = MoscaroThemeController.instance.currentTheme;
        final themeAccent = activeTheme.accentPrimary;
        final isLight = MoscaroTokens.isLight;

        final effectiveThumbColor = thumbColor ??
            (isLight
                ? themeAccent.withValues(alpha: 0.55)
                : themeAccent.withValues(alpha: 0.38));

        final trackColor = isLight
            ? Colors.black.withValues(alpha: 0.04)
            : Colors.white.withValues(alpha: 0.03);

        return RawScrollbar(
          controller: controller,
          thumbVisibility: controller != null ? thumbVisibility : false,
          trackVisibility: controller != null ? trackVisibility : false,
          thickness: thickness,
          radius: const Radius.circular(8.0),
          thumbColor: effectiveThumbColor,
          trackColor: trackColor,
          padding: padding,
          interactive: true,
          scrollbarOrientation: scrollDirection == Axis.horizontal
              ? ScrollbarOrientation.bottom
              : ScrollbarOrientation.right,
          child: MoscaroSmoothScroll(
            controller: controller,
            scrollDirection: scrollDirection,
            enabled: enableSmoothScroll,
            child: child,
          ),
        );
      },
    );
  }
}
