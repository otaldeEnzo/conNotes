import 'package:flutter/material.dart';
import '../../services/diagnostics_override_controller.dart';
import '../../theme/moscaro_theme_controller.dart';

/// Overlay de destaque animado no padrão Moscaro v2 + Tema Ativo
/// exibido temporariamente sobre um card referenciado pela IA.
class CanvasCardHighlightOverlay extends StatefulWidget {
  final double width;
  final double height;
  final double borderRadius;

  const CanvasCardHighlightOverlay({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 16.0,
  });

  @override
  State<CanvasCardHighlightOverlay> createState() =>
      _CanvasCardHighlightOverlayState();
}

class _CanvasCardHighlightOverlayState extends State<CanvasCardHighlightOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (!DiagnosticsOverrideController.instance.pauseIdleAnimations) {
      _controller.repeat(reverse: true);
    }
    DiagnosticsOverrideController.instance.addListener(_onDiagOverrideChanged);
    _pulse = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
  }

  void _onDiagOverrideChanged() {
    if (!mounted) return;
    if (DiagnosticsOverrideController.instance.pauseIdleAnimations) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    DiagnosticsOverrideController.instance.removeListener(_onDiagOverrideChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          final t = _pulse.value;
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              color: accent.withValues(alpha: 0.06 + (0.08 * t)),
              border: Border.all(
                color: accent.withValues(alpha: 0.65 + (0.35 * t)),
                width: 2.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.25 + (0.25 * t)),
                  blurRadius: 18 + (10 * t),
                  spreadRadius: 2 * t,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
