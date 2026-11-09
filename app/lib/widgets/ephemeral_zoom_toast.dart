import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';

/// Toast efêmero para feedback visual da escala de zoom durante gestos de pinça ou rolagem.
/// Desaparece automaticamente após 1200ms de inatividade e possui IgnorePointer para não
/// bloquear interações táteis ou de caneta com o canvas.
class EphemeralZoomToast extends StatefulWidget {
  final ValueNotifier<double> zoomNotifier;
  final Duration displayDuration;

  const EphemeralZoomToast({
    super.key,
    required this.zoomNotifier,
    this.displayDuration = const Duration(milliseconds: 1200),
  });

  @override
  State<EphemeralZoomToast> createState() => _EphemeralZoomToastState();
}

class _EphemeralZoomToastState extends State<EphemeralZoomToast> {
  Timer? _hideTimer;
  bool _isVisible = false;
  double _lastZoom = 1.0;

  @override
  void initState() {
    super.initState();
    _lastZoom = widget.zoomNotifier.value;
    widget.zoomNotifier.addListener(_onZoomChanged);
  }

  @override
  void didUpdateWidget(covariant EphemeralZoomToast oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoomNotifier != widget.zoomNotifier) {
      oldWidget.zoomNotifier.removeListener(_onZoomChanged);
      widget.zoomNotifier.addListener(_onZoomChanged);
      _lastZoom = widget.zoomNotifier.value;
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.zoomNotifier.removeListener(_onZoomChanged);
    super.dispose();
  }

  void _onZoomChanged() {
    final currentZoom = widget.zoomNotifier.value;
    if ((currentZoom - _lastZoom).abs() < 0.005 && _isVisible) {
      return;
    }
    _lastZoom = currentZoom;

    _hideTimer?.cancel();
    if (!_isVisible && mounted) {
      setState(() => _isVisible = true);
    }

    _hideTimer = Timer(widget.displayDuration, () {
      if (mounted) {
        setState(() => _isVisible = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final percentage = (_lastZoom * 100).round();
    final isLight = MoscaroTokens.isLight;

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _isVisible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: MoscaroTokens.glassTint,
            borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
            border: Border.all(
              color: isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
              width: MoscaroTokens.borderWidthSubtle,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 10.0,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: MoscaroTokens.blurSigma,
                sigmaY: MoscaroTokens.blurSigma,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: MoscaroTokens.auroraBlue,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: MoscaroTokens.auroraBlue.withValues(alpha: 0.6),
                          blurRadius: 4,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$percentage%',
                    style: TextStyle(
                      color: MoscaroTokens.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
