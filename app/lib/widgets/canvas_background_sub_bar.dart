import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'canvas_dot_grid_painter.dart';
import 'svg_icon.dart';

/// Sub-Barra elegante para alternância do estilo de fundo do canvas (Dot Grid, Isométrico, Pautado, Em Branco).
/// Segue 100% o Design System Moscaro v2 (Liquid Glass, SVG puro, sem blocos monolíticos).
class CanvasBackgroundSubBar extends StatelessWidget {
  final CanvasBackgroundType currentBackground;
  final ValueChanged<CanvasBackgroundType> onSelectBackground;
  final Axis direction;
  final VoidCallback? onClose;

  const CanvasBackgroundSubBar({
    super.key,
    required this.currentBackground,
    required this.onSelectBackground,
    this.direction = Axis.horizontal,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final isLight = MoscaroTokens.isLight;
        final themeAccent = theme.accentPrimary;
        final textPrimary = MoscaroTokens.textPrimary;
        final glassTint = MoscaroTokens.glassTint;
        final blur = (MoscaroTokens.enableSubBarsBlur && MoscaroTokens.blurSigma > 0)
            ? MoscaroTokens.blurSigma
            : 0.0;

        final items = [
          (
            type: CanvasBackgroundType.dotGrid,
            label: 'Dot Grid',
            icon: 'grid',
            tooltip: 'Grade de Pontos (com Glow reativo ao cursor)',
          ),
          (
            type: CanvasBackgroundType.isometric,
            label: 'Isométrico',
            icon: 'cube',
            tooltip: 'Grade Isométrica (STEM 3D)',
          ),
          (
            type: CanvasBackgroundType.pautado,
            label: 'Pautado',
            icon: 'notebook_lines',
            tooltip: 'Linhas Horizontais (Caderno / Notebook)',
          ),
          (
            type: CanvasBackgroundType.emBranco,
            label: 'Em Branco',
            icon: 'blank',
            tooltip: 'Canvas Limpo (Sem grade)',
          ),
        ];

        final isHorizontal = direction == Axis.horizontal;

        Widget content = Container(
          height: isHorizontal ? 36.0 : 34.0,
          padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 3.0),
          decoration: BoxDecoration(
            color: isLight
                ? const Color(0xFFF8FAFC).withValues(alpha: 0.94)
                : glassTint,
            borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
            border: Border.all(
              color: isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 14.0,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4.0, right: 6.0),
                child: SvgIcon(
                  name: 'grid',
                  size: 13.0,
                  color: MoscaroTokens.textSecondary,
                ),
              ),
              for (int i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: 4.0),
                _BackgroundOptionButton(
                  item: items[i],
                  isSelected: currentBackground == items[i].type,
                  themeAccent: themeAccent,
                  textPrimary: textPrimary,
                  onTap: () => onSelectBackground(items[i].type),
                ),
              ],
              if (onClose != null) ...[
                const SizedBox(width: 6.0),
                Container(
                  width: 1.0,
                  height: 16.0,
                  color: MoscaroTokens.borderSubtle,
                ),
                const SizedBox(width: 4.0),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onClose,
                    child: Padding(
                      padding: const EdgeInsets.all(4.0),
                      child: SvgIcon(
                        name: 'close',
                        size: 12.0,
                        color: MoscaroTokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );

        if (blur > 0) {
          content = ClipRRect(
            borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: content,
            ),
          );
        }

        return content;
      },
    );
  }
}

class _BackgroundOptionButton extends StatefulWidget {
  final ({CanvasBackgroundType type, String label, String icon, String tooltip}) item;
  final bool isSelected;
  final Color themeAccent;
  final Color textPrimary;
  final VoidCallback onTap;

  const _BackgroundOptionButton({
    required this.item,
    required this.isSelected,
    required this.themeAccent,
    required this.textPrimary,
    required this.onTap,
  });

  @override
  State<_BackgroundOptionButton> createState() => _BackgroundOptionButtonState();
}

class _BackgroundOptionButtonState extends State<_BackgroundOptionButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final activeBg = widget.isSelected
        ? widget.themeAccent.withValues(alpha: 0.18)
        : (_isHovered ? widget.themeAccent.withValues(alpha: 0.08) : Colors.transparent);
    final activeBorder = widget.isSelected
        ? widget.themeAccent.withValues(alpha: 0.55)
        : (_isHovered ? widget.themeAccent.withValues(alpha: 0.25) : Colors.transparent);
    final activeTextColor = widget.isSelected ? widget.themeAccent : widget.textPrimary;
    final activeIconColor = widget.isSelected ? widget.themeAccent : MoscaroTokens.textSecondary;

    return Tooltip(
      message: widget.item.tooltip,
      decoration: BoxDecoration(
        color: MoscaroTokens.glassTint,
        borderRadius: BorderRadius.circular(8.0),
        border: Border.all(color: MoscaroTokens.borderGlow, width: 0.8),
      ),
      textStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 11.0,
        color: widget.textPrimary,
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
            decoration: BoxDecoration(
              color: activeBg,
              borderRadius: BorderRadius.circular(14.0),
              border: Border.all(color: activeBorder, width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgIcon(
                  name: widget.item.icon,
                  size: 13.0,
                  color: activeIconColor,
                ),
                const SizedBox(width: 5.0),
                Text(
                  widget.item.label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11.5,
                    fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: activeTextColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
