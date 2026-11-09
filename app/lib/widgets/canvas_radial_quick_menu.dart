import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_extension.dart';
import 'svg_icon.dart';

/// Item de Ação Rápida para o Menu Radial Touch Moscaro v2.
class CanvasRadialMenuItem {
  final String id;
  final String label;
  final String svgIcon;
  final VoidCallback onTap;
  final Color? customAccent;

  const CanvasRadialMenuItem({
    required this.id,
    required this.label,
    required this.svgIcon,
    required this.onTap,
    this.customAccent,
  });
}

/// Menu Radial Touch-Friendly Moscaro v2 para Acesso Rápido sob o Polegar.
///
/// Desenvolvido para interação fluida em tablets e smartphones:
/// - Liquid Glassmorphism com desfoque de fundo e borda sutil.
/// - Posicionamento radial angular calculado trigonometricamente.
/// - Alvos de toque táteis ergonômicos (>= 44x44dp).
/// - Suporte a feedback háptico e animação elástica de abertura.
/// - Zero emojis (exclusivamente ícones vetoriais SVG).
class CanvasRadialQuickMenu extends StatefulWidget {
  final Offset center;
  final List<CanvasRadialMenuItem> items;
  final VoidCallback onClose;
  final double radius;

  const CanvasRadialQuickMenu({
    super.key,
    required this.center,
    required this.items,
    required this.onClose,
    this.radius = 80.0,
  });

  @override
  State<CanvasRadialQuickMenu> createState() => _CanvasRadialQuickMenuState();
}

class _CanvasRadialQuickMenuState extends State<CanvasRadialQuickMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );

    _scaleAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutBack,
    );

    _rotationAnimation = Tween<double>(
      begin: -0.25,
      end: 0.0,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    ));

    _animController.forward();
    HapticFeedback.lightImpact();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _dismissWithAction(VoidCallback action) {
    HapticFeedback.selectionClick();
    _animController.reverse().then((_) {
      if (mounted) {
        action();
        widget.onClose();
      }
    });
  }

  void _dismissOnly() {
    _animController.reverse().then((_) {
      if (mounted) {
        widget.onClose();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final screenSize = MediaQuery.sizeOf(context);

    // Ajusta o centróide para evitar que o anel radial ultrapasse as bordas da tela
    final clampedCenterX = widget.center.dx.clamp(
      widget.radius + 32.0,
      screenSize.width - (widget.radius + 32.0),
    );
    final clampedCenterY = widget.center.dy.clamp(
      widget.radius + 32.0,
      screenSize.height - (widget.radius + 32.0),
    );
    final clampedCenter = Offset(clampedCenterX, clampedCenterY);

    final int count = widget.items.length;
    final double angleStep = count > 0 ? (2 * math.pi) / count : 0.0;

    return Stack(
      children: [
        // Fundo invisível para consumir toques e fechar o menu
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _dismissOnly,
          ),
        ),

        // Centro do Menu Radial com Animação de Entrada
        Positioned(
          left: clampedCenter.dx - (widget.radius + 28.0),
          top: clampedCenter.dy - (widget.radius + 28.0),
          width: (widget.radius + 28.0) * 2,
          height: (widget.radius + 28.0) * 2,
          child: AnimatedBuilder(
            animation: _animController,
            builder: (context, child) {
              return Transform.scale(
                scale: _scaleAnimation.value,
                child: Transform.rotate(
                  angle: _rotationAnimation.value,
                  child: child,
                ),
              );
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Núcleo Central de Fechamento (Centro da Roda)
                GestureDetector(
                  onTap: _dismissOnly,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isLight
                          ? Colors.black.withValues(alpha: 0.08)
                          : Colors.white.withValues(alpha: 0.12),
                      border: Border.all(
                        color: isLight
                            ? MoscaroTokens.borderSubtle
                            : MoscaroTokens.borderGlow,
                        width: 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: Center(
                      child: SvgIcon(
                        name: 'close',
                        size: 16,
                        color: MoscaroTokens.textSecondary,
                      ),
                    ),
                  ),
                ),

                // Botões Radiais Periféricos
                for (int i = 0; i < count; i++) ...[
                  Builder(
                    builder: (context) {
                      final item = widget.items[i];
                      // Começa no topo (-pi/2) e gira em sentido horário
                      final angle = -math.pi / 2 + (i * angleStep);
                      final offsetX = widget.radius * math.cos(angle);
                      final offsetY = widget.radius * math.sin(angle);
                      final itemAccent = item.customAccent ?? accent;

                      return Transform.translate(
                        offset: Offset(offsetX, offsetY),
                        child: _RadialItemButton(
                          item: item,
                          accent: itemAccent,
                          isLight: isLight,
                          onPressed: () => _dismissWithAction(item.onTap),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RadialItemButton extends StatefulWidget {
  final CanvasRadialMenuItem item;
  final Color accent;
  final bool isLight;
  final VoidCallback onPressed;

  const _RadialItemButton({
    required this.item,
    required this.accent,
    required this.isLight,
    required this.onPressed,
  });

  @override
  State<_RadialItemButton> createState() => _RadialItemButtonState();
}

class _RadialItemButtonState extends State<_RadialItemButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final double scale = _isPressed ? 0.90 : (_isHovered ? 1.12 : 1.0);

    return Tooltip(
      message: widget.item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        onTap: widget.onPressed,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(
                    sigmaX: MoscaroTokens.blurSigma,
                    sigmaY: MoscaroTokens.blurSigma,
                  ),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.isLight
                          ? Colors.white.withValues(alpha: 0.92)
                          : const Color(0xFF141721).withValues(alpha: 0.90),
                      border: Border.all(
                        color: _isHovered
                            ? widget.accent
                            : (widget.isLight
                                ? MoscaroTokens.borderSubtle
                                : MoscaroTokens.borderGlow),
                        width: _isHovered ? 1.5 : 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _isHovered
                              ? widget.accent.withValues(alpha: 0.35)
                              : Colors.black.withValues(alpha: 0.25),
                          blurRadius: _isHovered ? 12 : 8,
                          spreadRadius: _isHovered ? 1 : 0,
                        ),
                      ],
                    ),
                    child: Center(
                      child: SvgIcon(
                        name: widget.item.svgIcon,
                        size: 18,
                        color: _isHovered ? widget.accent : MoscaroTokens.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
