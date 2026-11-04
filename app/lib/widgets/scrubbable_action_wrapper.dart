import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';

/// Envolve qualquer botão de ação para permitir ajuste contínuo de valores via Scroll do Mouse (PointerScrollEvent).
class ScrubbableActionWrapper extends StatefulWidget {
  final Widget child;
  final ValueChanged<double> onScrubDelta;
  final double deltaStep;
  final String Function()? getFormattedValue;
  final Color? indicatorColor;
  final double? currentVisualDiameter;
  final bool isHorizontalPlacement;

  const ScrubbableActionWrapper({
    super.key,
    required this.child,
    required this.onScrubDelta,
    this.deltaStep = 1.0,
    this.getFormattedValue,
    this.indicatorColor,
    this.currentVisualDiameter,
    this.isHorizontalPlacement = true,
  });

  @override
  State<ScrubbableActionWrapper> createState() => _ScrubbableActionWrapperState();
}

class _ScrubbableActionWrapperState extends State<ScrubbableActionWrapper> {
  Timer? _hideTimer;
  bool _isVisible = false;
  String _cachedValue = '';

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
        final scrollEvent = resolved as PointerScrollEvent;
        final delta = scrollEvent.scrollDelta.dy < 0 ? widget.deltaStep : -widget.deltaStep;
        widget.onScrubDelta(delta);

        if (widget.getFormattedValue != null) {
          setState(() {
            _cachedValue = widget.getFormattedValue!();
            _isVisible = true;
          });
        }

        _hideTimer?.cancel();
        _hideTimer = Timer(const Duration(milliseconds: 650), () {
          if (mounted) {
            setState(() {
              _isVisible = false;
            });
          }
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerSignal: _onPointerSignal,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          widget.child,
          if (_isVisible && _cachedValue.isNotEmpty)
            Positioned(
              top: widget.isHorizontalPlacement ? -36 : null,
              left: widget.isHorizontalPlacement ? null : 44,
              child: IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0.8, end: 1.0),
                  duration: const Duration(milliseconds: 90),
                  curve: Curves.easeOutCubic,
                  builder: (context, scale, child) => Transform.scale(
                    scale: scale,
                    child: child,
                  ),
                  child: ListenableBuilder(
                    listenable: MoscaroThemeController.instance,
                    builder: (context, _) {
                      final theme = MoscaroThemeController.instance.currentTheme;
                      final activeColor = widget.indicatorColor ?? theme.accentPrimary;

                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.currentVisualDiameter != null) ...[
                              Container(
                                width: (widget.currentVisualDiameter!).clamp(4.0, 16.0),
                                height: (widget.currentVisualDiameter!).clamp(4.0, 16.0),
                                decoration: BoxDecoration(
                                  color: activeColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Text(
                              _cachedValue,
                              style: TextStyle(
                                color: MoscaroTokens.textPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ).moscaroV2(
                        borderRadius: 14.0,
                        padding: EdgeInsets.zero,
                        borderColor: theme.accentPrimary.withValues(alpha: 0.5),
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
