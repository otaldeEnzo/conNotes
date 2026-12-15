import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/toolbar_responsive_metrics.dart';
import '../models/canvas_card_model.dart';
import 'svg_icon.dart';
import 'stem_insert_hub_popover.dart';
import 'card_color_picker_popover.dart';
import 'card_typography_popover.dart';
import 'card_latex_editor_popover.dart';
import 'canvas_contextual_bar_shell.dart';
import 'card_contextual_stem_cluster.dart';
import 'card_contextual_media_cluster.dart';
import 'scrubbable_action_wrapper.dart';
import 'toolbar_recessed_group.dart';

bool globalIsHoveringFloatingPill = false;

/// Estado dos estilos ativos no cursor / seleção para confirmação visual na barra.
class CardActiveTextStyles {
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final bool isStrikethrough;
  final bool isSubscript;
  final bool isSuperscript;
  final bool isCode;
  final bool isLatex;
  final String? selectedText;
  final Color? textColor;
  final Color? highlightColor;
  final double? fontSize;
  final String? fontFamily;
  final bool isMediaActive;

  const CardActiveTextStyles({
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    this.isStrikethrough = false,
    this.isSubscript = false,
    this.isSuperscript = false,
    this.isCode = false,
    this.isLatex = false,
    this.selectedText,
    this.textColor,
    this.highlightColor,
    this.fontSize,
    this.fontFamily,
    this.isMediaActive = false,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CardActiveTextStyles &&
        other.isBold == isBold &&
        other.isItalic == isItalic &&
        other.isUnderline == isUnderline &&
        other.isStrikethrough == isStrikethrough &&
        other.isSubscript == isSubscript &&
        other.isSuperscript == isSuperscript &&
        other.isCode == isCode &&
        other.isLatex == isLatex &&
        other.selectedText == selectedText &&
        other.textColor == textColor &&
        other.highlightColor == highlightColor &&
        other.fontSize == fontSize &&
        other.fontFamily == fontFamily &&
        other.isMediaActive == isMediaActive;
  }

  @override
  int get hashCode => Object.hash(
        isBold,
        isItalic,
        isUnderline,
        isStrikethrough,
        isSubscript,
        isSuperscript,
        isCode,
        isLatex,
        selectedText,
        textColor,
        highlightColor,
        fontSize,
        fontFamily,
        isMediaActive,
      );
}

/// Enum para controle exclusivo dos popovers abertos da pílula flutuante.
enum ActivePillPopover {
  none,
  typography,
  textColor,
  highlightColor,
  stemHub,
  latexEditor,
}

/// Pílula Flutuante de Formatação Rica e Inserção STEM (100% Moscaro v2 Glass).
/// Totalmente modular, limpa e padronizada com ícones SVG vetoriais.
class CardFormatFloatingPill extends StatefulWidget {
  final CanvasCardModel card;
  final double cardWidth;
  final CardActiveTextStyles activeStyles;
  final ValueChanged<CanvasCardModel> onUpdateCard;
  final Function(String snippet) onInsertSnippet;
  final Function(String prefix, String suffix) onWrapSelection;
  final Function(Color color) onApplyTextColor;
  final Function(Color? color)? onApplyHighlightColor;
  final Function(double size) onApplyFontSize;
  final Function(String family)? onApplyFontFamily;
  final VoidCallback onDeleteCard;
  final VoidCallback onDuplicateCard;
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

  final VoidCallback? onChangeMedia;
  final VoidCallback? onOpenLightbox;
  final VoidCallback? onPopOutToMediaCard;
  final VoidCallback? onCopyMedia;
  final VoidCallback? onDeleteMedia;

  const CardFormatFloatingPill({
    super.key,
    required this.card,
    this.cardWidth = 340.0,
    this.activeStyles = const CardActiveTextStyles(),
    required this.onUpdateCard,
    required this.onInsertSnippet,
    required this.onWrapSelection,
    required this.onApplyTextColor,
    this.onApplyHighlightColor,
    required this.onApplyFontSize,
    this.onApplyFontFamily,
    required this.onDeleteCard,
    required this.onDuplicateCard,
    this.onChangeMedia,
    this.onOpenLightbox,
    this.onPopOutToMediaCard,
    this.onCopyMedia,
    this.onDeleteMedia,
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

  static bool hasActivePopover = false;
  static VoidCallback? closeActivePopover;

  @override
  State<CardFormatFloatingPill> createState() => _CardFormatFloatingPillState();
}

class _CardFormatFloatingPillState extends State<CardFormatFloatingPill> {
  ActivePillPopover _activePopover = ActivePillPopover.none;

  @override
  void dispose() {
    globalIsHoveringFloatingPill = false;
    if (CardFormatFloatingPill.closeActivePopover == _closePopover) {
      CardFormatFloatingPill.hasActivePopover = false;
      CardFormatFloatingPill.closeActivePopover = null;
    }
    super.dispose();
  }

  void _togglePopover(ActivePillPopover popover) {
    setState(() {
      if (_activePopover == popover) {
        _activePopover = ActivePillPopover.none;
        CardFormatFloatingPill.hasActivePopover = false;
        CardFormatFloatingPill.closeActivePopover = null;
      } else {
        _activePopover = popover;
        CardFormatFloatingPill.hasActivePopover = true;
        CardFormatFloatingPill.closeActivePopover = _closePopover;
      }
    });
  }

  void _closePopover() {
    if (_activePopover != ActivePillPopover.none) {
      setState(() {
        _activePopover = ActivePillPopover.none;
        CardFormatFloatingPill.hasActivePopover = false;
        CardFormatFloatingPill.closeActivePopover = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final isLight = MoscaroTokens.isLight;
        final themeAccent = MoscaroTokens.auroraBlue;
        final textPrimary = MoscaroTokens.textPrimary;
        final glassTint = MoscaroTokens.glassTint;

        final hasPopover = _activePopover != ActivePillPopover.none;
        final popoverWidget = hasPopover
            ? _buildActivePopover(isLight, themeAccent, textPrimary)
            : null;

        Size? secondaryEstimatedSize;
        double? secondaryAnchorOffsetY;
        if (hasPopover) {
          switch (_activePopover) {
            case ActivePillPopover.typography:
              secondaryEstimatedSize = const Size(320.0, 360.0);
              secondaryAnchorOffsetY = 80.0;
              break;
            case ActivePillPopover.textColor:
              secondaryEstimatedSize = const Size(320.0, 230.0);
              secondaryAnchorOffsetY = 160.0;
              break;
            case ActivePillPopover.highlightColor:
              secondaryEstimatedSize = const Size(320.0, 230.0);
              secondaryAnchorOffsetY = 190.0;
              break;
            case ActivePillPopover.stemHub:
              secondaryEstimatedSize = const Size(420.0, 380.0);
              secondaryAnchorOffsetY = 270.0;
              break;
            case ActivePillPopover.latexEditor:
              secondaryEstimatedSize = const Size(480.0, 540.0);
              secondaryAnchorOffsetY = 300.0;
              break;
            case ActivePillPopover.none:
              break;
          }
        }
        if (widget.direction != Axis.vertical) {
          secondaryAnchorOffsetY = null;
        }

        final effectiveFont = widget.card.fontFamily;
        final effectiveSize = widget.activeStyles.fontSize ?? widget.card.fontSize;

        return CanvasContextualBarShell(
          categoryKey: 'card_format',
          direction: widget.direction,
          isDetached: widget.isDetached,
          isEvadingStroke: widget.isEvadingStroke,
          openPopoversUpward: widget.openPopoversUpward,
          openPopoversLeftward: widget.openPopoversLeftward,
          secondaryAnchorOffsetY: secondaryAnchorOffsetY,
          secondaryEstimatedSize: secondaryEstimatedSize,
          onDragStart: widget.onDragStart,
          onDragUpdate: widget.onDragUpdate,
          onDragEnd: widget.onDragEnd,
          onToggleAxis: widget.onToggleAxis,
          onRotate: widget.onRotate,
          onReattach: widget.onReattach,
          onReset: widget.onReset,
          maxCrossLength: math.max(widget.cardWidth, 480.0),
          secondaryChild: popoverWidget,
          child: FocusScope(
            canRequestFocus: false,
            child: _buildBarInner(isLight, glassTint, themeAccent, textPrimary, effectiveFont, effectiveSize),
          ),
        );
      },
    );
  }

  Widget _buildActivePopover(bool isLight, Color themeAccent, Color textPrimary) {
    switch (_activePopover) {
      case ActivePillPopover.typography:
        return CardTypographyPopover(
          currentFontFamily: widget.activeStyles.fontFamily ?? widget.card.fontFamily,
          currentFontSize: widget.activeStyles.fontSize ?? widget.card.fontSize,
          onSelectFontFamily: (family) {
            if (widget.onApplyFontFamily != null) {
              widget.onApplyFontFamily!(family);
            } else {
              widget.onUpdateCard(widget.card.copyWith(fontFamily: family));
            }
          },
          onSelectFontSize: widget.onApplyFontSize,
          onClose: _closePopover,
        );

      case ActivePillPopover.textColor:
        return CardColorPickerPopover(
          currentTextColor: widget.activeStyles.textColor ?? widget.card.textColor,
          currentHighlightColor: widget.activeStyles.highlightColor,
          initialMode: ColorPickerMode.textColor,
          onSelectTextColor: widget.onApplyTextColor,
          onSelectHighlightColor: (color) {
            widget.onApplyHighlightColor?.call(color);
          },
          onClose: _closePopover,
        );

      case ActivePillPopover.highlightColor:
        return CardColorPickerPopover(
          currentTextColor: widget.activeStyles.textColor ?? widget.card.textColor,
          currentHighlightColor: widget.activeStyles.highlightColor,
          initialMode: ColorPickerMode.highlightColor,
          onSelectTextColor: widget.onApplyTextColor,
          onSelectHighlightColor: (color) {
            widget.onApplyHighlightColor?.call(color);
          },
          onClose: _closePopover,
        );

      case ActivePillPopover.stemHub:
        return StemInsertHubPopover(
          onInsertSnippet: widget.onInsertSnippet,
          onClose: _closePopover,
        );

      case ActivePillPopover.latexEditor:
        return CardLatexEditorPopover(
          initialLatex: widget.activeStyles.selectedText ?? '',
          onApply: (mathSnippet) {
            widget.onInsertSnippet(mathSnippet);
          },
          onClose: _closePopover,
        );

      case ActivePillPopover.none:
        return const SizedBox.shrink();
    }
  }

  Widget _buildBarInner(
    bool isLight,
    Color glassTint,
    Color themeAccent,
    Color textPrimary,
    String effectiveFont,
    double effectiveSize,
  ) {
    final isHorizontal = widget.direction == Axis.horizontal;
    Widget buildGap(double size) => isHorizontal ? SizedBox(width: size) : SizedBox(height: size);
    final metrics = ToolbarResponsiveMetrics.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final maxHorizontalWidth = math.min(screenWidth - 32.0, 780.0);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: isHorizontal ? maxHorizontalWidth : double.infinity,
      ),
      child: SizedBox(
        height: isHorizontal ? (metrics.subBarInnerExtent + 4.0) : null,
        width: isHorizontal ? null : (metrics.buttonExtent + 4.0),
        child: SingleChildScrollView(
          scrollDirection: widget.direction,
          physics: const BouncingScrollPhysics(),
          child: Flex(
            direction: widget.direction,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Grupo 1: Tipografia
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                activeGlowColor: _activePopover == ActivePillPopover.typography ? themeAccent : null,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent) {
                      GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
                        final scrollEvent = resolved as PointerScrollEvent;
                        final delta = scrollEvent.scrollDelta.dy < 0 ? 1.0 : -1.0;
                        final current = widget.activeStyles.fontSize ?? widget.card.fontSize;
                        final newSize = (current + delta).clamp(10.0, 48.0);
                        widget.onApplyFontSize(newSize);
                      });
                    }
                  },
                  child: ScrubbableActionWrapper(
                    isHorizontalPlacement: isHorizontal,
                    onScrubDelta: (delta) {
                      final current = widget.activeStyles.fontSize ?? widget.card.fontSize;
                      final newSize = (current + delta).clamp(10.0, 48.0);
                      widget.onApplyFontSize(newSize);
                    },
                    deltaStep: 1.0,
                    getFormattedValue: () => '${(widget.activeStyles.fontSize ?? widget.card.fontSize).round()} pt',
                    child: _buildTypographyButton(effectiveFont, effectiveSize, themeAccent, textPrimary),
                  ),
                ),
              ),

              buildGap(4),

              // Cluster contextual de Mídia (Expansão dinâmica quando bloco de imagem/SVG está ativo)
              CardContextualMediaCluster(
                isMediaActive: widget.activeStyles.isMediaActive,
                direction: widget.direction,
                onChangeMedia: widget.onChangeMedia,
                onOpenLightbox: widget.onOpenLightbox,
                onPopOutToMediaCard: widget.onPopOutToMediaCard,
                onCopyMedia: widget.onCopyMedia,
                onDeleteMedia: widget.onDeleteMedia,
              ),

              // Cluster contextual STEM (LaTeX e Cores Rápidas)
              CardContextualStemCluster(
                isLatex: widget.activeStyles.isLatex,
                hasSelection: widget.activeStyles.selectedText != null && widget.activeStyles.selectedText!.isNotEmpty,
                direction: widget.direction,
                onInsertSnippet: widget.onInsertSnippet,
                onApplyHighlightColor: widget.onApplyHighlightColor,
              ),

              // Grupo 2: Formatação Básica (B, I, U, S, Code, Math $)
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                child: Flex(
                  direction: widget.direction,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _buildFormatButton(
                      label: 'B',
                      tooltip: 'Negrito (Ctrl+B)',
                      isActive: widget.activeStyles.isBold,
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: () => widget.onWrapSelection('**', '**'),
                      isBoldText: true,
                    ),
                    buildGap(2),
                    _buildFormatButton(
                      label: 'I',
                      tooltip: 'Itálico (Ctrl+I)',
                      isActive: widget.activeStyles.isItalic,
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: () => widget.onWrapSelection('*', '*'),
                      isItalicText: true,
                    ),
                    buildGap(2),
                    _buildFormatButton(
                      label: 'U',
                      tooltip: 'Sublinhado (Ctrl+U)',
                      isActive: widget.activeStyles.isUnderline,
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: () => widget.onWrapSelection('<u>', '</u>'),
                      isUnderlineText: true,
                    ),
                    buildGap(2),
                    _buildFormatButton(
                      label: 'S',
                      tooltip: 'Tachado',
                      isActive: widget.activeStyles.isStrikethrough,
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: () => widget.onWrapSelection('~~', '~~'),
                      isStrikeText: true,
                    ),
                    buildGap(2),
                    _buildIconButton(
                      iconName: 'code',
                      tooltip: 'Código Monospace (`code`)',
                      isActive: widget.activeStyles.isCode,
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: () => widget.onWrapSelection('`', '`'),
                    ),
                    buildGap(2),
                    _buildFormatButton(
                      label: r'$',
                      tooltip: 'LaTeX Inline (\$f(x)\$)',
                      isActive: widget.activeStyles.isLatex || _activePopover == ActivePillPopover.latexEditor,
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: () => _togglePopover(ActivePillPopover.latexEditor),
                    ),
                  ],
                ),
              ),

              buildGap(4),

              // Grupo 3: Cores e STEM Hub
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                activeGlowColor: (_activePopover == ActivePillPopover.textColor ||
                        _activePopover == ActivePillPopover.highlightColor ||
                        _activePopover == ActivePillPopover.stemHub)
                    ? themeAccent
                    : null,
                child: Flex(
                  direction: widget.direction,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _buildColorButton(
                      iconName: 'palette',
                      tooltip: 'Cor do Texto',
                      dotColor: widget.activeStyles.textColor ?? widget.card.textColor,
                      isActive: _activePopover == ActivePillPopover.textColor,
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: () => _togglePopover(ActivePillPopover.textColor),
                    ),
                    buildGap(2),
                    _buildColorButton(
                      iconName: 'brush',
                      tooltip: 'Marca-texto (Realce)',
                      dotColor: widget.activeStyles.highlightColor,
                      isActive: _activePopover == ActivePillPopover.highlightColor,
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: () => _togglePopover(ActivePillPopover.highlightColor),
                    ),
                    buildGap(2),
                    _buildStemHubButton(themeAccent, textPrimary),
                  ],
                ),
              ),

              buildGap(4),

              // Grupo 4: Ações do Card (Duplicar, Excluir)
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                child: Flex(
                  direction: widget.direction,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _buildIconButton(
                      iconName: 'copy',
                      tooltip: 'Duplicar Card',
                      themeAccent: themeAccent,
                      textPrimary: textPrimary,
                      onTap: widget.onDuplicateCard,
                    ),
                    buildGap(2),
                    _buildIconButton(
                      iconName: 'trash',
                      tooltip: 'Excluir Card',
                      themeAccent: Colors.redAccent,
                      textPrimary: textPrimary,
                      onTap: widget.onDeleteCard,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypographyButton(
    String font,
    double size,
    Color themeAccent,
    Color textPrimary,
  ) {
    final isHorizontal = widget.direction == Axis.horizontal;
    final isOpen = _activePopover == ActivePillPopover.typography;
    return Tooltip(
      message: 'Alterar Tipografia e Tamanho',
      child: InkWell(
        onTap: () => _togglePopover(ActivePillPopover.typography),
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: isHorizontal ? null : 32,
          height: isHorizontal ? null : 32,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: isHorizontal
                ? const EdgeInsets.symmetric(horizontal: 6, vertical: 3)
                : const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isOpen ? themeAccent.withValues(alpha: 0.2) : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isOpen ? themeAccent.withValues(alpha: 0.5) : Colors.transparent,
                width: 0.8,
              ),
            ),
            child: isHorizontal
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${font.split(' ').first} ${size.round()}pt',
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: font,
                          color: isOpen ? themeAccent : textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 3),
                      SvgIcon(
                        name: 'chevron_down',
                        size: 10,
                        color: isOpen ? themeAccent : textPrimary.withValues(alpha: 0.6),
                      ),
                    ],
                  )
                : Text(
                    '${size.round()}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: font,
                      color: isOpen ? themeAccent : textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildFormatButton({
    required String label,
    required String tooltip,
    required bool isActive,
    required Color themeAccent,
    required Color textPrimary,
    required VoidCallback onTap,
    bool isBoldText = false,
    bool isItalicText = false,
    bool isUnderlineText = false,
    bool isStrikeText = false,
  }) {
    final isLight = MoscaroTokens.isLight;
    final Color activeTextColor = (!isLight && themeAccent.computeLuminance() < 0.25)
        ? Color.lerp(themeAccent, Colors.white, 0.38)!
        : themeAccent;
    final bool useLiquid = isActive && MoscaroGlassQuality.current != GlassQuality.minimal;
    final labelWidget = Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: isBoldText ? FontWeight.bold : FontWeight.w600,
        fontStyle: isItalicText ? FontStyle.italic : FontStyle.normal,
        decoration: isUnderlineText
            ? TextDecoration.underline
            : (isStrikeText ? TextDecoration.lineThrough : null),
        color: isActive ? activeTextColor : textPrimary.withValues(alpha: 0.85),
      ),
    );

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 26,
          height: 26,
          child: useLiquid
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    AdaptiveGlass(
                      shape: const LiquidOval(),
                      quality: MoscaroGlassQuality.current,
                      useOwnLayer: true,
                      allowElevation: false,
                      settings: MoscaroGlassPreset.activeLens(tintColor: themeAccent),
                      child: const SizedBox.expand(),
                    ),
                    labelWidget,
                  ],
                )
              : Container(
                  alignment: Alignment.center,
                  decoration: isActive
                      ? BoxDecoration(
                          color: themeAccent.withValues(alpha: 0.22),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: themeAccent.withValues(alpha: 0.6),
                            width: 0.8,
                          ),
                        )
                      : null,
                  child: labelWidget,
                ),
        ),
      ),
    );
  }

  Widget _buildIconButton({
    required String iconName,
    required String tooltip,
    bool isActive = false,
    required Color themeAccent,
    required Color textPrimary,
    required VoidCallback onTap,
  }) {
    final isLight = MoscaroTokens.isLight;
    final Color activeIconColor = (!isLight && themeAccent.computeLuminance() < 0.25)
        ? Color.lerp(themeAccent, Colors.white, 0.38)!
        : themeAccent;
    final bool useLiquid = isActive && MoscaroGlassQuality.current != GlassQuality.minimal;
    final iconWidget = SvgIcon(
      name: iconName,
      size: 13.5,
      color: isActive ? activeIconColor : textPrimary.withValues(alpha: 0.85),
    );

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 26,
          height: 26,
          child: useLiquid
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    AdaptiveGlass(
                      shape: const LiquidOval(),
                      quality: MoscaroGlassQuality.current,
                      useOwnLayer: true,
                      allowElevation: false,
                      settings: MoscaroGlassPreset.activeLens(tintColor: themeAccent),
                      child: const SizedBox.expand(),
                    ),
                    iconWidget,
                  ],
                )
              : Container(
                  alignment: Alignment.center,
                  decoration: isActive
                      ? BoxDecoration(
                          color: themeAccent.withValues(alpha: 0.22),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: themeAccent.withValues(alpha: 0.6),
                            width: 0.8,
                          ),
                        )
                      : null,
                  child: iconWidget,
                ),
        ),
      ),
    );
  }

  Widget _buildColorButton({
    required String iconName,
    required String tooltip,
    Color? dotColor,
    required bool isActive,
    required Color themeAccent,
    required Color textPrimary,
    required VoidCallback onTap,
  }) {
    final isHorizontal = widget.direction == Axis.horizontal;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: isHorizontal ? null : 26,
          height: 26,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: isHorizontal
                ? const EdgeInsets.symmetric(horizontal: 5, vertical: 3)
                : const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isActive ? themeAccent.withValues(alpha: 0.22) : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isActive ? themeAccent.withValues(alpha: 0.6) : Colors.transparent,
                width: 0.8,
              ),
            ),
            child: isHorizontal
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgIcon(
                        name: iconName,
                        size: 13,
                        color: isActive ? themeAccent : textPrimary.withValues(alpha: 0.85),
                      ),
                      if (dotColor != null) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.4),
                              width: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ],
                  )
                : Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      SvgIcon(
                        name: iconName,
                        size: 13,
                        color: isActive ? themeAccent : textPrimary.withValues(alpha: 0.85),
                      ),
                      if (dotColor != null)
                        Positioned(
                          right: -3,
                          bottom: -3,
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.6),
                                width: 0.6,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildStemHubButton(Color themeAccent, Color textPrimary) {
    final isHorizontal = widget.direction == Axis.horizontal;
    final isOpen = _activePopover == ActivePillPopover.stemHub;
    return Tooltip(
      message: 'STEM Hub (LaTeX, Mermaid & Callouts)',
      child: InkWell(
        onTap: () => _togglePopover(ActivePillPopover.stemHub),
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: isHorizontal ? null : 30,
          height: isHorizontal ? null : 30,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: isHorizontal
                ? const EdgeInsets.symmetric(horizontal: 7, vertical: 4)
                : const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isOpen
                  ? themeAccent.withValues(alpha: 0.28)
                  : themeAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isOpen
                    ? themeAccent
                    : themeAccent.withValues(alpha: 0.45),
                width: 0.9,
              ),
            ),
            child: isHorizontal
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgIcon(name: 'circuit', size: 13, color: themeAccent),
                      const SizedBox(width: 4),
                      Text(
                        'STEM Hub',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: themeAccent,
                        ),
                      ),
                    ],
                  )
                : SvgIcon(name: 'circuit', size: 14, color: themeAccent),
          ),
        ),
      ),
    );
  }
}
