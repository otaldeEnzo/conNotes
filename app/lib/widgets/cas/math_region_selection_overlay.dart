import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/cas_models.dart';
import '../../services/cas/math_region_recognizer_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../selection_instruction_banner.dart';
import '../svg_icon.dart';

/// Overlay de selecao de regiao matematica para o Motor CAS Local.
/// Suporta selecao por retangulo por padrao e deteccao inteligente de laco livre
/// quando o usuario desenha uma curva fechada ao redor da conta.
class MathRegionSelectionOverlay extends StatefulWidget {
  final ValueChanged<MathRegionSelection> onRegionSelected;
  final VoidCallback onCancel;

  const MathRegionSelectionOverlay({
    super.key,
    required this.onRegionSelected,
    required this.onCancel,
  });

  @override
  State<MathRegionSelectionOverlay> createState() =>
      _MathRegionSelectionOverlayState();
}

class _MathRegionSelectionOverlayState extends State<MathRegionSelectionOverlay> {
  Offset? _startPoint;
  Offset? _currentPoint;
  final List<Offset> _trail = [];
  bool _forceLasso = false;
  bool _allowPrimaryDrag = true;

  bool get _isLassoActive =>
      _forceLasso || MathRegionRecognizerService.shouldTreatAsLasso(_trail);

  Rect? get _selectionRect {
    if (_trail.isEmpty && (_startPoint == null || _currentPoint == null)) {
      return null;
    }
    if (_isLassoActive && _trail.length >= 2) {
      double minX = _trail.first.dx;
      double minY = _trail.first.dy;
      double maxX = _trail.first.dx;
      double maxY = _trail.first.dy;
      for (final p in _trail) {
        minX = math.min(minX, p.dx);
        minY = math.min(minY, p.dy);
        maxX = math.max(maxX, p.dx);
        maxY = math.max(maxY, p.dy);
      }
      return Rect.fromLTRB(minX, minY, maxX, maxY);
    }
    if (_startPoint != null && _currentPoint != null) {
      return Rect.fromPoints(_startPoint!, _currentPoint!);
    }
    return null;
  }

  void _onPanStart(DragStartDetails details) {
    setState(() {
      _startPoint = details.localPosition;
      _currentPoint = details.localPosition;
      _trail
        ..clear()
        ..add(details.localPosition);
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    setState(() {
      _currentPoint = details.localPosition;
      if (_trail.isEmpty ||
          (_trail.last - details.localPosition).distance >= 4.0) {
        _trail.add(details.localPosition);
      }
    });
  }

  void _onPanEnd(DragEndDetails details) {
    final rect = _selectionRect;
    if (rect != null && (rect.width > 12 || rect.height > 12)) {
      final isLasso = _isLassoActive && _trail.length >= 3;
      widget.onRegionSelected(
        MathRegionSelection(
          screenRect: rect,
          screenLassoPoints: isLasso ? List<Offset>.from(_trail) : const [],
          isLasso: isLasso,
        ),
      );
    } else {
      widget.onCancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final rect = _selectionRect;
    final isLasso = _isLassoActive;

    return FocusScope(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onCancel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          _allowPrimaryDrag = (e.buttons & kPrimaryButton) != 0 &&
              (e.buttons & (kSecondaryButton | kMiddleMouseButton)) == 0;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: (d) {
            if (_allowPrimaryDrag) _onPanStart(d);
          },
          onPanUpdate: (d) {
            if (_allowPrimaryDrag) _onPanUpdate(d);
          },
          onPanEnd: (d) {
            if (_allowPrimaryDrag) _onPanEnd(d);
          },
        child: Stack(
          children: [
            const Positioned.fill(child: SizedBox.shrink()),

            // Laco livre ou retangulo inteligente
            if (isLasso && _trail.length >= 2)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _LassoPathPainter(
                      points: _trail,
                      accentColor: accent,
                    ),
                  ),
                ),
              )
            else if (rect != null)
              Positioned.fromRect(
                rect: rect,
                child: Container(
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    border: Border.all(color: accent, width: 1.8),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.32),
                        blurRadius: 14,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
              ),

            // Pilula superior Moscaro v2 de instrucao e modo (abaixo da TabBar)
            SelectionInstructionBanner(
              iconName: 'cas_math',
              message: 'Selecione a equacao no canvas (retangulo ou laco)',
              onCancel: widget.onCancel,
              trailing: [
                _ModeToggleChip(
                  label: _forceLasso ? 'Laco' : 'Retangulo',
                  iconName: _forceLasso ? 'select_lasso' : 'select_rect',
                  accentColor: accent,
                  onTap: () => setState(() => _forceLasso = !_forceLasso),
                ),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _ModeToggleChip extends StatelessWidget {
  final String label;
  final String iconName;
  final Color accentColor;
  final VoidCallback onTap;

  const _ModeToggleChip({
    required this.label,
    required this.iconName,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accentColor.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgIcon(name: iconName, size: 12, color: accentColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: accentColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LassoPathPainter extends CustomPainter {
  final List<Offset> points;
  final Color accentColor;

  _LassoPathPainter({required this.points, required this.accentColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    path.close();

    final fillPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = accentColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _LassoPathPainter oldDelegate) => true;
}
