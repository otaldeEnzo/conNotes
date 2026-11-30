import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../models/bar_orientation.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/stem_ink_theme_adapter.dart';
import 'canvas_dot_grid_painter.dart';
import 'svg_icon.dart';
import 'ink_models.dart';
import 'selection_models.dart';
import 'scrubbable_action_wrapper.dart';

/// Pílula Flutuante Principal contendo Desfazer, Refazer, Caneta Ativa, Borracha, Grid e IA.
class ToolbarPill extends StatefulWidget {
  final CanvasBackgroundType currentBackground;
  final ValueChanged<CanvasBackgroundType> onBackgroundChanged;
  final VoidCallback onSelectPen;
  final VoidCallback onSelectEraser;
  final VoidCallback onSelectShapes;
  final VoidCallback onSelectTool;
  final bool isSelectActive;
  final bool isShapesActive;
  final SelectionType selectionType;
  final VoidCallback onToggleAI;
  final bool isAIOpen;
  final bool isPenActive;
  final bool isEraserActive;
  final PenSlotPreset activePenPreset;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final bool canUndo;
  final bool canRedo;
  final bool isLaserActive;
  final VoidCallback onSelectLaser;
  final bool isRulerActive;
  final VoidCallback onToggleRuler;
  final bool isCardsActive;
  final VoidCallback onToggleCards;
  final bool isCasMathActive;
  final VoidCallback? onToggleCasMath;
  final bool isGridMenuOpen;
  final VoidCallback onToggleGridMenu;
  final Axis direction;
  final BarOrientation? orientation;
  final bool isMinimized;
  final void Function([Offset? gripCenter])? onToggleAxis;
  final void Function(bool clockwise, [Offset? gripCenter])? onRotate;
  final VoidCallback? onToggleMinimize;
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;
  final VoidCallback? onDoubleTapGrip;
  final ValueChanged<double>? onScrubPenWidth;
  final ValueChanged<double>? onScrubEraserRadius;
  final double? currentPenWidth;
  final double? currentEraserRadius;

  const ToolbarPill({
    super.key,
    required this.currentBackground,
    required this.onBackgroundChanged,
    required this.onSelectPen,
    required this.onSelectEraser,
    required this.onSelectShapes,
    required this.onSelectTool,
    required this.isSelectActive,
    this.isShapesActive = false,
    this.isLaserActive = false,
    required this.onSelectLaser,
    this.isRulerActive = false,
    required this.onToggleRuler,
    this.isCardsActive = false,
    required this.onToggleCards,
    this.isCasMathActive = false,
    this.onToggleCasMath,
    required this.selectionType,
    required this.onToggleAI,
    required this.isAIOpen,
    required this.isPenActive,
    required this.isEraserActive,
    required this.activePenPreset,
    required this.onUndo,
    required this.onRedo,
    required this.canUndo,
    required this.canRedo,
    this.isGridMenuOpen = false,
    required this.onToggleGridMenu,
    this.direction = Axis.horizontal,
    this.orientation,
    this.isMinimized = false,
    this.onToggleAxis,
    this.onRotate,
    this.onToggleMinimize,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onDoubleTapGrip,
    this.onScrubPenWidth,
    this.onScrubEraserRadius,
    this.currentPenWidth,
    this.currentEraserRadius,
  });

  @override
  State<ToolbarPill> createState() => _ToolbarPillState();
}

class _ToolbarPillState extends State<ToolbarPill> {
  final GlobalKey _dragGripKey = GlobalKey();
  int _tapCount = 0;
  Timer? _tapTimer;

  @override
  void dispose() {
    _tapTimer?.cancel();
    super.dispose();
  }

  void _handleRotate(bool clockwise) {
    Offset? gripCenter;
    final box = _dragGripKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      gripCenter = box.localToGlobal(Offset(box.size.width / 2.0, box.size.height / 2.0));
    }
    if (widget.onRotate != null) {
      widget.onRotate!(clockwise, gripCenter);
    } else if (widget.onToggleAxis != null && clockwise) {
      widget.onToggleAxis!(gripCenter);
    }
  }

  void _onGripTap() {
    _tapCount++;
    _tapTimer?.cancel();
    if (_tapCount >= 3) {
      _tapCount = 0;
      widget.onDoubleTapGrip?.call(); // Triplo clique: reseta posição para o centro da base
    } else {
      _tapTimer = Timer(const Duration(milliseconds: 260), () {
        if (!mounted) return;
        if (_tapCount == 1) {
          _handleRotate(false); // 1 clique esquerdo: gira no sentido anti-horário
        } else if (_tapCount == 2) {
          widget.onToggleMinimize?.call(); // 2 cliques: minimiza / expande
        }
        _tapCount = 0;
      });
    }
  }

  void _onGripSecondaryTap() {
    _tapTimer?.cancel();
    _tapCount = 0;
    _handleRotate(true); // Clique direito: gira no sentido horário
  }

  void _onGripPanStart(DragStartDetails details) {
    _tapTimer?.cancel();
    _tapCount = 0;
    widget.onDragStart?.call(details);
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final screenH = MediaQuery.sizeOf(context).height;
    final bool isMobile = screenW < 600;
    final double barScaleFactor = screenW > 1024 ? 1.0 : (screenW >= 600 ? 0.88 : 0.74);
    final double iconSize = isMobile ? 16.0 : (20.0 * barScaleFactor).clamp(14.0, 20.0);
    final double undoRedoIconSize = isMobile ? 15.0 : (18.0 * barScaleFactor).clamp(13.0, 18.0);
    final double dragGripSize = isMobile ? 12.0 : (14.0 * barScaleFactor).clamp(10.0, 14.0);

    final isLight = MoscaroTokens.isLight;
    final theme = MoscaroThemeController.instance.currentTheme;
    final dividerColor = isLight ? Colors.black12 : Colors.white24;
    final displayPenColor = StemInkThemeAdapter.adaptStrokeColor(
      widget.activePenPreset.color,
      isLightTheme: isLight,
    );
    final orientation = widget.orientation ?? BarOrientation.fromAxis(widget.direction);
    final isHorizontal = orientation.axis == Axis.horizontal;
    final textDirection = orientation == BarOrientation.deg180 ? TextDirection.rtl : TextDirection.ltr;
    final verticalDirection = orientation == BarOrientation.deg270 ? VerticalDirection.up : VerticalDirection.down;

    Widget buildDivider() {
      return Container(
        width: isHorizontal ? 1 : 18,
        height: isHorizontal ? 18 : 1,
        color: dividerColor,
      );
    }

    Widget buildGap(double size) {
      final scaled = isMobile ? (size > 2.5 ? 2.5 : size) : (size * barScaleFactor).clamp(2.0, size);
      return SizedBox(
        width: isHorizontal ? scaled : 0,
        height: isHorizontal ? 0 : scaled,
      );
    }

    // Drag Grip multifunção na extremidade (Arraste + clique esquerdo anti-horário / clique direito horário / 2 cliques / 3 cliques)
    final dragGrip = Tooltip(
      message: 'Arraste: Mover\nBotão Esquerdo: Girar Anti-horário\nBotão Direito: Girar Horário\n2 Cliques: Minimizar\n3 Cliques: Resetar Posição',
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          key: _dragGripKey,
          behavior: HitTestBehavior.opaque,
          onTap: _onGripTap,
          onSecondaryTap: _onGripSecondaryTap,
          onPanStart: _onGripPanStart,
          onPanUpdate: widget.onDragUpdate,
          onPanEnd: widget.onDragEnd,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isMobile ? 3.0 : (5.0 * barScaleFactor).clamp(3.0, 5.0),
              vertical: isMobile ? 2.0 : (5.0 * barScaleFactor).clamp(3.0, 5.0),
            ),
            child: SvgIcon(name: 'drag_grip', size: dragGripSize, color: MoscaroTokens.iconInactive),
          ),
        ),
      ),
    );

    if (widget.isMinimized) {
      final miniPod = Container(
        padding: isHorizontal
            ? const EdgeInsets.symmetric(horizontal: 5, vertical: 2)
            : const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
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
          direction: orientation.axis,
          textDirection: textDirection,
          verticalDirection: verticalDirection,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _ToolbarActionButton(
              assetName: widget.isPenActive
                  ? 'pen'
                  : (widget.isEraserActive
                      ? 'eraser'
                      : (widget.isShapesActive
                          ? 'shapes'
                          : (widget.isCasMathActive
                              ? 'cas_math'
                              : (widget.isSelectActive ? 'select' : 'pen')))),
              tooltip: 'Ferramenta Ativa',
              onPressed: widget.onSelectPen,
              iconSize: iconSize,
              customActiveColor: widget.isPenActive ? displayPenColor : theme.accentPrimary,
              badgeColor: widget.isPenActive ? displayPenColor : null,
            ),
            buildGap(3),
            _ToolbarActionButton(
              assetName: 'undo',
              tooltip: 'Desfazer (Ctrl + Z)',
              onPressed: widget.onUndo,
              isEnabled: widget.canUndo,
              iconSize: 18,
            ),
          ],
        ),
      );

      return Flex(
        direction: orientation.axis,
        textDirection: textDirection,
        verticalDirection: verticalDirection,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          dragGrip,
          buildGap(3),
          buildDivider(),
          buildGap(3),
          miniPod,
        ],
      ).moscaroV2(
        borderRadius: MoscaroTokens.radiusPill,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      );
    }

    final double btnExtent = isMobile ? 36.0 : 44.0;
    final int activeToolIdx = widget.isPenActive
        ? 0
        : (widget.isEraserActive
            ? 1
            : (widget.isShapesActive
                ? 2
                : (widget.isSelectActive ? 3 : (widget.isLaserActive ? 4 : -1))));
    final Color activeToolColor = widget.isPenActive
        ? displayPenColor
        : (widget.isEraserActive
            ? MoscaroTokens.auroraPink
            : (widget.isShapesActive
                ? MoscaroTokens.auroraAmber
                : (widget.isSelectActive
                    ? theme.accentPrimary
                    : (widget.isLaserActive ? MoscaroTokens.auroraPink : theme.accentPrimary))));

    Widget penButton = _ToolbarActionButton(
      assetName: 'pen',
      tooltip: 'Caneta STEM (${widget.activePenPreset.name})',
      onPressed: widget.onSelectPen,
      iconSize: iconSize,
      customActiveColor: widget.isPenActive ? displayPenColor : null,
      badgeColor: displayPenColor,
      showActiveCircle: false,
    );

    if (widget.onScrubPenWidth != null) {
      penButton = ScrubbableActionWrapper(
        onScrubDelta: widget.onScrubPenWidth!,
        deltaStep: 0.5,
        indicatorColor: displayPenColor,
        currentVisualDiameter: widget.currentPenWidth,
        getFormattedValue: () => '${(widget.currentPenWidth ?? 2.0).toStringAsFixed(1)} px',
        isHorizontalPlacement: isHorizontal,
        child: penButton,
      );
    }

    Widget eraserButton = _ToolbarActionButton(
      assetName: 'eraser',
      tooltip: 'Borracha Inteligente',
      onPressed: widget.onSelectEraser,
      iconSize: iconSize,
      customActiveColor: widget.isEraserActive ? MoscaroTokens.auroraPink : null,
      showActiveCircle: false,
    );

    if (widget.onScrubEraserRadius != null) {
      eraserButton = ScrubbableActionWrapper(
        onScrubDelta: widget.onScrubEraserRadius!,
        deltaStep: 2.0,
        indicatorColor: MoscaroTokens.auroraPink,
        currentVisualDiameter: widget.currentEraserRadius != null ? (widget.currentEraserRadius! / 2.0) : null,
        getFormattedValue: () => '${(widget.currentEraserRadius ?? 20.0).round()} px',
        isHorizontalPlacement: isHorizontal,
        child: eraserButton,
      );
    }

    final actionPod = Container(
      padding: isHorizontal
          ? EdgeInsets.symmetric(horizontal: isMobile ? 3.0 : (5.0 * barScaleFactor).clamp(3.0, 5.0), vertical: isMobile ? 1.5 : 2.0)
          : EdgeInsets.symmetric(horizontal: isMobile ? 1.5 : 2.0, vertical: isMobile ? 3.0 : (5.0 * barScaleFactor).clamp(3.0, 5.0)),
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
      child: ConstrainedBox(
        constraints: isHorizontal
            ? BoxConstraints(maxWidth: (screenW - 56.0).clamp(120.0, 680.0))
            : BoxConstraints(maxHeight: (screenH - 120.0).clamp(120.0, 680.0)),
        child: SingleChildScrollView(
          scrollDirection: orientation.axis,
          physics: const BouncingScrollPhysics(),
          child: Flex(
                direction: orientation.axis,
                textDirection: textDirection,
                verticalDirection: verticalDirection,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 1. Desfazer (Undo)
              _ToolbarActionButton(
                assetName: 'undo',
                tooltip: 'Desfazer (Ctrl + Z)',
                onPressed: widget.onUndo,
                isEnabled: widget.canUndo,
                iconSize: undoRedoIconSize,
              ),
              buildGap(2),

              // 2. Refazer (Redo)
              _ToolbarActionButton(
                assetName: 'redo',
                tooltip: 'Refazer (Ctrl + Y)',
                onPressed: widget.onRedo,
                isEnabled: widget.canRedo,
                iconSize: undoRedoIconSize,
              ),
              buildGap(4),
              buildDivider(),
              buildGap(6),

              // 3 a 4.3: Ferramentas Principais com Lente Deslizante Liquid Glass
              Stack(
                alignment: Alignment.center,
                children: [
                  if (activeToolIdx >= 0)
                    Positioned.fill(
                      child: Builder(
                        builder: (context) {
                          final double t = (activeToolIdx / 4.0) * 2.0 - 1.0;
                          final Alignment align = isHorizontal
                              ? Alignment(textDirection == TextDirection.rtl ? -t : t, 0.0)
                              : Alignment(0.0, verticalDirection == VerticalDirection.up ? -t : t);
                          return AnimatedAlign(
                            duration: Duration(milliseconds: theme.liquidGlassEconomy ? 150 : 230),
                            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                            alignment: align,
                            child: SizedBox(
                              width: btnExtent,
                              height: btnExtent,
                              child: Center(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: activeToolColor.withValues(alpha: 0.38),
                                        blurRadius: 10,
                                        spreadRadius: 0,
                                      ),
                                    ],
                                  ),
                                  child: SizedBox(
                                    width: btnExtent - 4,
                                    height: btnExtent - 4,
                                    child: AdaptiveGlass(
                                      shape: const LiquidOval(),
                                      quality: MoscaroGlassQuality.current,
                                      useOwnLayer: true,
                                      settings: LiquidGlassSettings(
                                        blur: 0.0,
                                        thickness: 18.0,
                                        refractiveIndex: 1.32,
                                        ambientRim: 0.75,
                                        lightIntensity: 1.0,
                                        glassColor: activeToolColor.withValues(alpha: 0.22),
                                        bodyMode: GlassBodyMode.clear,
                                      ),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: activeToolColor.withValues(alpha: 0.72),
                                            width: 1.15,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  Flex(
                    direction: orientation.axis,
                    textDirection: textDirection,
                    verticalDirection: verticalDirection,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // 3. Caneta STEM com Scrubbing
                      penButton,
                      buildGap(4),

                      // 4. Borracha Inteligente com Scrubbing
                      eraserButton,
                      buildGap(4),

                      // 4.1 Formas Geométricas (SVG)
                      _ToolbarActionButton(
                        assetName: 'shapes',
                        tooltip: 'Formas Inteligentes',
                        onPressed: widget.onSelectShapes,
                        iconSize: iconSize,
                        customActiveColor: widget.isShapesActive ? MoscaroTokens.auroraAmber : null,
                        showActiveCircle: false,
                      ),
                      buildGap(4),

                      // 4.2 Seleção e Transformação (SVG)
                      _ToolbarActionButton(
                        assetName: widget.selectionType == SelectionType.rectangle ? 'select_rect' : 'select_lasso',
                        tooltip: 'Seleção e Transformação (${widget.selectionType == SelectionType.rectangle ? "Retângulo" : "Laço"})',
                        onPressed: widget.onSelectTool,
                        iconSize: iconSize,
                        customActiveColor: widget.isSelectActive ? theme.accentPrimary : null,
                        showActiveCircle: false,
                      ),
                      buildGap(4),

                      // 4.3 Ponteiro Laser STEM (SVG)
                      _ToolbarActionButton(
                        assetName: 'laser',
                        tooltip: 'Ponteiro Laser Efêmero (Apresentação STEM)',
                        onPressed: widget.onSelectLaser,
                        iconSize: iconSize,
                        customActiveColor: widget.isLaserActive ? MoscaroTokens.auroraPink : null,
                        showActiveCircle: false,
                      ),
                    ],
                  ),
                ],
              ),
              buildGap(4),

              // 5. Régua & Transferidor STEM (SVG)
              _ToolbarActionButton(
                assetName: 'ruler',
                tooltip: 'Instrumentos de Medição STEM (Régua / Transferidor)',
                onPressed: widget.onToggleRuler,
                iconSize: iconSize,
                customActiveColor: widget.isRulerActive ? theme.accentPrimary : null,
              ),
              buildGap(4),

              // 5.1 Inserir Cards no Canvas (Card STEM)
              _ToolbarActionButton(
                assetName: 'card',
                tooltip: 'Inserir Cards (Texto, Markdown, LaTeX, Mermaid)',
                onPressed: widget.onToggleCards,
                iconSize: iconSize,
                customActiveColor: widget.isCardsActive ? theme.accentPrimary : null,
              ),
              buildGap(4),

              // 5.2 Motor CAS Local (Selecao Matematica no Canvas)
              _ToolbarActionButton(
                assetName: 'cas_math',
                tooltip: 'Motor CAS Local (Ctrl + M)',
                onPressed: widget.onToggleCasMath,
                iconSize: iconSize,
                customActiveColor: widget.isCasMathActive ? theme.accentPrimary : null,
              ),
              buildGap(4),
              buildDivider(),
              buildGap(6),

              // 6. Grid / Fundo (SVG)
              _ToolbarActionButton(
                assetName: 'grid',
                tooltip: 'Fundo do Canvas',
                onPressed: widget.onToggleGridMenu,
                iconSize: iconSize,
                customActiveColor: widget.isGridMenuOpen ? theme.accentPrimary : null,
                rotateWhenActive: true,
              ),
              buildGap(4),
              buildDivider(),
              buildGap(6),

              // 7. Botão IA (SVG)
              TapRegion(
                groupId: 'ai_sidebar_region',
                child: _ToolbarActionButton(
                  assetName: 'ai',
                  tooltip: widget.isAIOpen ? 'Fechar IA' : 'Assistente STEM IA',
                  onPressed: widget.onToggleAI,
                  iconSize: iconSize,
                  customActiveColor: widget.isAIOpen ? MoscaroTokens.auroraPurple : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutBack,
      alignment: Alignment.center,
      child: Flex(
        direction: orientation.axis,
        textDirection: textDirection,
        verticalDirection: verticalDirection,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          dragGrip,
          buildGap(3),
          buildDivider(),
          buildGap(3),
          actionPod,
        ],
      ),
    ).moscaroV2(
      borderRadius: MoscaroTokens.radiusPill,
      useOwnLayer: false,
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 3.0 : (5.0 * barScaleFactor).clamp(3.0, 5.0),
        vertical: isMobile ? 2.0 : (3.0 * barScaleFactor).clamp(2.0, 3.0),
      ),
    );
  }
}

class _ToolbarActionButton extends StatefulWidget {
  final String assetName;
  final String tooltip;
  final VoidCallback? onPressed;
  final double iconSize;
  final Color? customActiveColor;
  final bool isEnabled;
  final Color? badgeColor;
  final bool rotateWhenActive;
  final bool showActiveCircle;

  const _ToolbarActionButton({
    required this.assetName,
    required this.tooltip,
    required this.onPressed,
    this.iconSize = 20,
    this.customActiveColor,
    this.isEnabled = true,
    this.badgeColor,
    this.rotateWhenActive = false,
    this.showActiveCircle = true,
  });

  @override
  State<_ToolbarActionButton> createState() => _ToolbarActionButtonState();
}

class _ToolbarActionButtonState extends State<_ToolbarActionButton> with SingleTickerProviderStateMixin {
  bool _isHovered = false;
  bool _isPressed = false;
  late final SingleSpringController _activeSpring;

  @override
  void initState() {
    super.initState();
    _activeSpring = SingleSpringController(
      vsync: this,
      spring: GlassSpring.snappy(duration: const Duration(milliseconds: 210)),
      initialValue: widget.customActiveColor != null ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant _ToolbarActionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasActive = oldWidget.customActiveColor != null;
    final isNowActive = widget.customActiveColor != null;
    if (wasActive != isNowActive) {
      final economy = MoscaroThemeController.instance.currentTheme.liquidGlassEconomy;
      _activeSpring.spring = economy
          ? GlassSpring.smooth(duration: const Duration(milliseconds: 140))
          : GlassSpring.snappy(duration: const Duration(milliseconds: 210));
      _activeSpring.animateTo(isNowActive ? 1.0 : 0.0);
    }
  }

  @override
  void dispose() {
    _activeSpring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final bool isActive = widget.customActiveColor != null;
    final Color activeColor = widget.customActiveColor ?? MoscaroTokens.auroraBlue;
    final Color defaultColor = isLight ? MoscaroTokens.iconInactive : Colors.white70;
    final Color disabledColor = isLight ? Colors.black26 : Colors.white24;

    final Color currentColor = !widget.isEnabled
        ? disabledColor
        : (isActive ? activeColor : (_isHovered ? activeColor : defaultColor));

    final double currentScale = !widget.isEnabled
        ? 1.0
        : (_isPressed ? 0.90 : (_isHovered ? 1.08 : 1.0));

    final double currentRotation = (widget.rotateWhenActive && isActive) ? 0.125 : 0.0;

    final Widget iconWidget = SvgIcon(
      key: ValueKey(widget.assetName),
      name: widget.assetName,
      size: widget.iconSize,
      color: currentColor,
    );

    return RepaintBoundary(
      child: MouseRegion(
        cursor: widget.isEnabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) {
          if (widget.isEnabled) setState(() => _isHovered = true);
        },
        onExit: (_) {
          if (widget.isEnabled) setState(() => _isHovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.isEnabled && widget.onPressed != null
              ? (_) => setState(() => _isPressed = true)
              : null,
          onTapUp: widget.isEnabled && widget.onPressed != null
              ? (_) => setState(() => _isPressed = false)
              : null,
          onTapCancel: () {
            if (_isPressed) setState(() => _isPressed = false);
          },
          onTap: widget.isEnabled && widget.onPressed != null
              ? () {
                  HapticFeedback.selectionClick();
                  widget.onPressed!();
                }
              : null,
          child: Tooltip(
            message: widget.tooltip,
            child: Container(
              constraints: BoxConstraints(
                minWidth: isMobile ? 36.0 : 44.0,
                minHeight: isMobile ? 36.0 : 44.0,
              ),
              alignment: Alignment.center,
              child: GlassGlow(
                glowColor: activeColor.withValues(alpha: 0.35),
                glowRadius: 1.2,
                child: ListenableBuilder(
                  listenable: _activeSpring,
                  builder: (context, child) {
                    final double pop = 1.0 + (_activeSpring.value * (1.0 - _activeSpring.value)).clamp(0.0, 0.25) * 0.28;
                    Widget scaled = AnimatedScale(
                      scale: currentScale * pop,
                      duration: const Duration(milliseconds: 60),
                      curve: Curves.easeOutCubic,
                      child: child,
                    );
                    if (isActive && widget.showActiveCircle && MoscaroGlassQuality.current != GlassQuality.minimal) {
                      scaled = AdaptiveGlass(
                        shape: const LiquidOval(),
                        quality: MoscaroGlassQuality.current,
                        useOwnLayer: false,
                        settings: LiquidGlassSettings(
                          blur: 0.0,
                          thickness: 14.0,
                          refractiveIndex: 1.25,
                          ambientRim: 0.35,
                          lightIntensity: 0.8,
                          glassColor: activeColor.withValues(alpha: 0.16),
                          bodyMode: GlassBodyMode.clear,
                        ),
                        child: scaled,
                      );
                    }
                    return scaled;
                  },
                  child: AnimatedContainer(
                duration: const Duration(milliseconds: 80),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.all(isMobile ? 3.0 : (6.5 * (widget.iconSize / 20.0)).clamp(3.5, 7.0)),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isActive && widget.showActiveCircle)
                      ? activeColor.withValues(alpha: 0.18)
                      : (_isHovered && widget.isEnabled
                          ? (isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.08))
                          : Colors.transparent),
                  border: Border.all(
                    color: (isActive && widget.showActiveCircle)
                        ? activeColor.withValues(alpha: 0.45)
                        : Colors.transparent,
                    width: 1,
                  ),
                  boxShadow: (isActive && widget.showActiveCircle)
                      ? [
                          BoxShadow(
                            color: activeColor.withValues(alpha: 0.35),
                            blurRadius: 8,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    widget.rotateWhenActive
                        ? AnimatedRotation(
                            turns: currentRotation,
                            duration: const Duration(milliseconds: 100),
                            curve: Curves.easeOutCubic,
                            child: iconWidget,
                          )
                        : iconWidget,
                    if (widget.badgeColor != null)
                      Positioned(
                        right: -3,
                        bottom: -3,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 80),
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: widget.badgeColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isLight ? Colors.black45 : Colors.white,
                              width: 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: widget.badgeColor!.withValues(alpha: 0.6),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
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
