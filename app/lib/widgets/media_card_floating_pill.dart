import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../models/canvas_card_model.dart';
import '../services/media_compression_service.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'media_orientation_popover.dart';
import 'svg_icon.dart';
import 'canvas_contextual_bar_shell.dart';

/// Pílula Flutuante de Ações para o Card de Mídia (100% Moscaro Glass v2).
/// Totalmente integrada ao MoscaroThemeController, reativa a temas claros/escuros e livre de emojis.
class MediaCardFloatingPill extends StatefulWidget {
  final CanvasCardModel card;
  final ValueChanged<CanvasCardModel> onUpdateCard;
  final VoidCallback onDuplicateCard;
  final VoidCallback onDeleteCard;
  final VoidCallback? onSolveWithAi;
  final VoidCallback? onExtractLatex;
  final VoidCallback? onOpenLightbox;
  final double zoomScale;
  final Offset Function()? getCardScreenCenter;
  final ValueChanged<double>? onTransientRotationChanged;
  final ValueChanged<double>? onRotationEnd;
  final Axis direction;
  final bool isDetached;
  final bool isEvadingStroke;
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;
  final void Function([Offset? gripCenter])? onToggleAxis;
  final void Function(bool clockwise, [Offset? gripCenter])? onRotate;
  final VoidCallback? onReattach;
  final VoidCallback? onReset;
  final bool openPopoversUpward;
  final bool openPopoversLeftward;

  const MediaCardFloatingPill({
    super.key,
    required this.card,
    required this.onUpdateCard,
    required this.onDuplicateCard,
    required this.onDeleteCard,
    this.onSolveWithAi,
    this.onExtractLatex,
    this.onOpenLightbox,
    this.zoomScale = 1.0,
    this.getCardScreenCenter,
    this.onTransientRotationChanged,
    this.onRotationEnd,
    this.direction = Axis.horizontal,
    this.isDetached = false,
    this.isEvadingStroke = false,
    this.openPopoversUpward = false,
    this.openPopoversLeftward = false,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onToggleAxis,
    this.onRotate,
    this.onReattach,
    this.onReset,
  });

  @override
  State<MediaCardFloatingPill> createState() => _MediaCardFloatingPillState();
}

class _MediaCardFloatingPillState extends State<MediaCardFloatingPill> {
  bool _isOrientationPopoverOpen = false;

  Future<void> _handleReplaceImage(BuildContext context) async {
    try {
      final result = await FilePickerPlatform.instance.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'gif'],
      );

      if (result.isNotEmpty) {
        final path = result.first.path;
        if (path != null) {
          final bytes = await File(path).readAsBytes();
          final compressed = await MediaCompressionService.compressImageBytes(bytes);
          if (compressed != null) {
            final updated = widget.card.copyWith(
              mediaData: compressed.dataUri,
              originalAspectRatio: compressed.aspectRatio,
              height: widget.card.lockAspectRatio && compressed.aspectRatio > 0
                  ? (widget.card.width / compressed.aspectRatio)
                  : widget.card.height,
            );
            widget.onUpdateCard(updated);
          }
        }
      }
    } catch (e) {
      debugPrint('[MediaCardFloatingPill] Erro ao substituir imagem: $e');
    }
  }

  void _handleRotateCw() {
    debugPrint('[MediaCardFloatingPill] _handleRotateCw executed');
    final updated = widget.card.copyWith();
    updated.rotateQuarterTurns(1);
    widget.onUpdateCard(updated);
  }

  void _handleRotateCcw() {
    debugPrint('[MediaCardFloatingPill] _handleRotateCcw executed');
    final updated = widget.card.copyWith();
    updated.rotateQuarterTurns(-1);
    widget.onUpdateCard(updated);
  }

  void _handleFlipH() {
    debugPrint('[MediaCardFloatingPill] _handleFlipH executed');
    final updated = widget.card.copyWith();
    updated.toggleFlipHorizontal();
    widget.onUpdateCard(updated);
  }

  void _handleFlipV() {
    debugPrint('[MediaCardFloatingPill] _handleFlipV executed');
    final updated = widget.card.copyWith();
    updated.toggleFlipVertical();
    widget.onUpdateCard(updated);
  }

  void _toggleInvertLuminance() {
    widget.onUpdateCard(widget.card.copyWith(
      invertLuminance: !widget.card.invertLuminance,
    ));
  }


  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final isLight = MoscaroTokens.isLight;
        final theme = MoscaroThemeController.instance.currentTheme;
        final themeAccent = theme.accentPrimary;
        final dividerColor = isLight ? Colors.black12 : Colors.white12;

        final isHorizontal = widget.direction == Axis.horizontal;
        final pillRow = Container(
          padding: isHorizontal
              ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
              : const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          decoration: BoxDecoration(
            color: isLight
                ? Colors.black.withValues(alpha: 0.035)
                : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
            border: Border.all(
              color: isLight
                  ? MoscaroTokens.borderSubtle.withValues(alpha: 0.5)
                  : MoscaroTokens.borderGlow.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          child: Flex(
            direction: widget.direction,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Ação IA: Resolver Exercício com IA
              if (widget.onSolveWithAi != null)
                _PillActionButton(
                  iconName: 'sparkle',
                  tooltip: 'Resolver exercício com IA',
                  iconColor: themeAccent,
                  onPressed: widget.onSolveWithAi!,
                ),

              // Ação IA: Extrair LaTeX / OCR
              if (widget.onExtractLatex != null)
                _PillActionButton(
                  iconName: 'ai',
                  tooltip: 'Extrair LaTeX / OCR para novo card',
                  onPressed: widget.onExtractLatex!,
                ),

              // Inverter Luminância (Dark Mode para Gráficos Brancos)
              _PillActionButton(
                iconName: 'contrast',
                tooltip: widget.card.invertLuminance
                    ? 'Luminância invertida (fundo escuro)'
                    : 'Inverter luminância (Dark Mode)',
                isActive: widget.card.invertLuminance,
                onPressed: _toggleInvertLuminance,
              ),

              // Visualizar em Tela Cheia (Lightbox)
              if (widget.onOpenLightbox != null)
                _PillActionButton(
                  iconName: 'maximize',
                  tooltip: 'Ver em tela cheia (duplo clique)',
                  onPressed: widget.onOpenLightbox!,
                ),

              Container(
                width: isHorizontal ? 1.0 : 18.0,
                height: isHorizontal ? 18.0 : 1.0,
                color: dividerColor,
                margin: EdgeInsets.symmetric(
                  horizontal: isHorizontal ? 4.0 : 0.0,
                  vertical: isHorizontal ? 0.0 : 4.0,
                ),
              ),

              // Botão de Rotação / Orientação (Abre o popover Moscaro v2 ancorado)
              _PillActionButton(
                iconName: 'rotate_cw',
                tooltip: 'Orientação e Espelhamento de Imagem',
                isActive: _isOrientationPopoverOpen,
                onPressed: () {
                  setState(() {
                    _isOrientationPopoverOpen = !_isOrientationPopoverOpen;
                  });
                },
              ),

              // Substituir imagem
              _PillActionButton(
                iconName: 'restore',
                tooltip: 'Substituir imagem...',
                onPressed: () => _handleReplaceImage(context),
              ),

              Container(
                width: isHorizontal ? 1.0 : 18.0,
                height: isHorizontal ? 18.0 : 1.0,
                color: dividerColor,
                margin: EdgeInsets.symmetric(
                  horizontal: isHorizontal ? 4.0 : 0.0,
                  vertical: isHorizontal ? 0.0 : 4.0,
                ),
              ),

              // Duplicar Card
              _PillActionButton(
                iconName: 'plus',
                tooltip: 'Duplicar card (Ctrl+D)',
                onPressed: widget.onDuplicateCard,
              ),

              // Deletar Card
              _PillActionButton(
                iconName: 'trash',
                tooltip: 'Excluir card',
                iconColor: const Color(0xFFFF5252),
                onPressed: widget.onDeleteCard,
              ),
            ],
          ),
        );

        final layoutScope = ContextualBarLayoutScope.of(context);
        final openLeftward = layoutScope?.openPopoversLeftward ?? false;

        final popoverWidget = AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          reverseDuration: const Duration(milliseconds: 130),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.88, end: 1.0).animate(animation),
                alignment: isHorizontal ? Alignment.bottomCenter : Alignment.centerRight,
                child: child,
              ),
            );
          },
          child: _isOrientationPopoverOpen
              ? Padding(
                  key: const ValueKey('media_orientation_popover_open'),
                  padding: isHorizontal
                      ? const EdgeInsets.only(bottom: 6.0)
                      : EdgeInsets.only(
                          right: openLeftward ? 6.0 : 0.0,
                          left: openLeftward ? 0.0 : 6.0,
                        ),
                  child: MediaOrientationPopover(
                    onRotateCw: _handleRotateCw,
                    onRotateCcw: _handleRotateCcw,
                    onFlipH: _handleFlipH,
                    onFlipV: _handleFlipV,
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('media_orientation_popover_closed')),
        );

        return CanvasContextualBarShell(
          categoryKey: 'media_card',
          direction: widget.direction,
          isDetached: widget.isDetached,
          isEvadingStroke: widget.isEvadingStroke,
          openPopoversUpward: widget.openPopoversUpward,
          openPopoversLeftward: widget.openPopoversLeftward,
          onDragStart: widget.onDragStart,
          onDragUpdate: widget.onDragUpdate,
          onDragEnd: widget.onDragEnd,
          onToggleAxis: widget.onToggleAxis,
          onRotate: widget.onRotate,
          onReattach: widget.onReattach,
          onReset: widget.onReset,
          secondaryChild: _isOrientationPopoverOpen ? popoverWidget : null,
          child: pillRow,
        );
      },
    );
  }
}

class _PillActionButton extends StatefulWidget {
  final String iconName;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isActive;
  final Color? iconColor;

  const _PillActionButton({
    required this.iconName,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
    this.iconColor,
  });

  @override
  State<_PillActionButton> createState() => _PillActionButtonState();
}

class _PillActionButtonState extends State<_PillActionButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final themeAccent = theme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final defaultColor = isLight ? MoscaroTokens.textSecondary : Colors.white70;

    final effectiveColor = widget.iconColor ?? (widget.isActive ? themeAccent : (_isHovered ? themeAccent : defaultColor));
    final double scale = _isPressed ? 0.90 : (_isHovered ? 1.08 : 1.0);

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 300),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () {
            if (_isPressed) setState(() => _isPressed = false);
          },
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.isActive
                    ? themeAccent.withValues(alpha: 0.25)
                    : (_isHovered
                        ? (isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.08))
                        : Colors.transparent),
                border: widget.isActive
                    ? Border.all(color: themeAccent.withValues(alpha: 0.4), width: 1.0)
                    : null,
                boxShadow: widget.isActive
                    ? [
                        BoxShadow(
                          color: themeAccent.withValues(alpha: 0.35),
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: SvgIcon(
                name: widget.iconName,
                size: 16,
                color: effectiveColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}


