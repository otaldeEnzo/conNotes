import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../models/bar_orientation.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/toolbar_responsive_metrics.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/stem_ink_theme_adapter.dart';
import 'canvas_dot_grid_painter.dart';
import 'svg_icon.dart';
import 'ink_models.dart';
import 'selection_models.dart';
import 'scrubbable_action_wrapper.dart';
import 'toolbar_recessed_group.dart';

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
  final GlobalKey _toolsContentKey = GlobalKey();
  int _tapCount = 0;
  Timer? _tapTimer;
  int _toolTransitionTick = 0;

  @override
  void didUpdateWidget(covariant ToolbarPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool toolChanged = oldWidget.isPenActive != widget.isPenActive ||
        oldWidget.isEraserActive != widget.isEraserActive ||
        oldWidget.isShapesActive != widget.isShapesActive ||
        oldWidget.isSelectActive != widget.isSelectActive ||
        oldWidget.isLaserActive != widget.isLaserActive;
    if (toolChanged) {
      _toolTransitionTick++;
    }
  }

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
    final metrics = ToolbarResponsiveMetrics.of(context);
    final bool isMobile = metrics.isCompact;
    final double barScaleFactor = metrics.scale;
    final double iconSize = metrics.iconSize;
    final double undoRedoIconSize = metrics.undoRedoIconSize;
    final double dragGripSize = metrics.dragGripSize;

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

    final int activeToolIdx = widget.isPenActive
        ? 0
        : (widget.isEraserActive
            ? 1
            : (widget.isShapesActive
                ? 2
                : (widget.isSelectActive ? 3 : (widget.isLaserActive ? 4 : -1))));
    final Color activeToolColor =
        widget.isPenActive ? displayPenColor : theme.accentPrimary;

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
      customActiveColor: widget.isEraserActive ? theme.accentPrimary : null,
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
          ? EdgeInsets.symmetric(
              horizontal: (3.5 * barScaleFactor).clamp(2.5, 4.0),
              vertical: (1.0 * barScaleFactor).clamp(0.5, 1.5),
            )
          : EdgeInsets.symmetric(
              horizontal: (1.0 * barScaleFactor).clamp(0.5, 1.5),
              vertical: (3.5 * barScaleFactor).clamp(2.5, 4.0),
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
              // Grupo 1: Histórico (Desfazer / Refazer)
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                child: Flex(
                  direction: orientation.axis,
                  textDirection: textDirection,
                  verticalDirection: verticalDirection,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _ToolbarActionButton(
                      assetName: 'undo',
                      tooltip: 'Desfazer (Ctrl + Z)',
                      onPressed: widget.onUndo,
                      isEnabled: widget.canUndo,
                      iconSize: undoRedoIconSize,
                      showActiveCircle: false,
                    ),
                    buildGap(2),
                    _ToolbarActionButton(
                      assetName: 'redo',
                      tooltip: 'Refazer (Ctrl + Y)',
                      onPressed: widget.onRedo,
                      isEnabled: widget.canRedo,
                      iconSize: undoRedoIconSize,
                      showActiveCircle: false,
                    ),
                  ],
                ),
              ),
              buildGap(5),

              // Grupo 2: Ferramentas de Traço com Lente Deslizante Liquid Glass Real
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                activeGlowColor: activeToolIdx >= 0 ? activeToolColor : null,
                child: Builder(
                  builder: (context) {
                    final double targetT = activeToolIdx >= 0
                        ? ((activeToolIdx / 4.0) * 2.0 - 1.0)
                        : 0.0;
                    final double alignedT = isHorizontal
                        ? (textDirection == TextDirection.rtl ? -targetT : targetT)
                        : (verticalDirection == VerticalDirection.up ? -targetT : targetT);

                    final Widget toolsContent = RepaintBoundary(
                      key: _toolsContentKey,
                      child: Flex(
                        direction: orientation.axis,
                        textDirection: textDirection,
                        verticalDirection: verticalDirection,
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // 3. Caneta STEM com Scrubbing
                          penButton,

                          // 4. Borracha Inteligente com Scrubbing
                          eraserButton,

                          // 4.1 Formas Geométricas (SVG)
                          _ToolbarActionButton(
                            assetName: 'shapes',
                            tooltip: 'Formas Inteligentes',
                            onPressed: widget.onSelectShapes,
                            iconSize: iconSize,
                            customActiveColor: widget.isShapesActive ? theme.accentPrimary : null,
                            showActiveCircle: false,
                          ),

                          // 4.2 Seleção e Transformação (SVG)
                          _ToolbarActionButton(
                            assetName: widget.selectionType == SelectionType.rectangle ? 'select_rect' : 'select_lasso',
                            tooltip: 'Seleção e Transformação (${widget.selectionType == SelectionType.rectangle ? "Retângulo" : "Laço"})',
                            onPressed: widget.onSelectTool,
                            iconSize: iconSize,
                            customActiveColor: widget.isSelectActive ? theme.accentPrimary : null,
                            showActiveCircle: false,
                          ),

                          // 4.3 Ponteiro Laser STEM (SVG)
                          _ToolbarActionButton(
                            assetName: 'laser',
                            tooltip: 'Ponteiro Laser Efêmero (Apresentação STEM)',
                            onPressed: widget.onSelectLaser,
                            iconSize: iconSize,
                            customActiveColor: widget.isLaserActive ? theme.accentPrimary : null,
                            showActiveCircle: false,
                          ),
                        ],
                      ),
                    );

                    return Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        toolsContent,
                        if (activeToolIdx >= 0)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: TweenAnimationBuilder<Color?>(
                                tween: ColorTween(end: activeToolColor),
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOutCubic,
                                builder: (context, animatedToolColor, _) {
                                  final Color liveToolColor = animatedToolColor ?? activeToolColor;
                                  return TweenAnimationBuilder<double>(
                                    tween: Tween<double>(end: alignedT),
                                    duration: Duration(milliseconds: theme.liquidGlassEconomy ? 140 : 240),
                                    curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                                    builder: (context, t, _) {
                                      final Alignment align = isHorizontal
                                          ? Alignment(t, 0.0)
                                          : Alignment(0.0, t);
                                      return TweenAnimationBuilder<double>(
                                        key: ValueKey('toolbar_lens_$_toolTransitionTick'),
                                        tween: Tween<double>(begin: 0.0, end: 1.0),
                                        duration: Duration(milliseconds: theme.liquidGlassEconomy ? 150 : 260),
                                        curve: Curves.easeOutCubic,
                                        builder: (context, pulseProgress, _) {
                                          final double wave = pulseProgress * (1.0 - pulseProgress) * 4.0;
                                          final double liveThickness = (0.80 + 0.20 * wave).clamp(0.0, 1.0);
                                          return Stack(
                                            children: [
                                              AnimatedGlassIndicator(
                                                backgroundKey: _toolsContentKey,
                                                velocity: 0.0,
                                                itemCount: 5,
                                                alignment: align,
                                                direction: orientation.axis,
                                                thickness: liveThickness,
                                                quality: MoscaroGlassQuality.current,
                                                indicatorColor: Colors.transparent,
                                                isBackgroundIndicator: false,
                                                paintBackground: false,
                                                paintGlass: true,
                                                paintInnerShadow: false,
                                                borderRadius: MoscaroTokens.radiusPill,
                                                pinchStrength: theme.liquidGlassEconomy ? 0.0 : 0.65,
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 0.0,
                                                  vertical: (2.5 * barScaleFactor).clamp(1.5, 3.0),
                                                ),
                                                expansion: EdgeInsets.zero,
                                                settings: MoscaroGlassPreset.activeLens(
                                                  tintColor: liveToolColor,
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      );
                                    },
                                  );
                                },
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              buildGap(5),

              // Grupo 3: Utilitários, CAS, Grid e IA
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                child: Flex(
                  direction: orientation.axis,
                  textDirection: textDirection,
                  verticalDirection: verticalDirection,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // 5. Régua & Transferidor STEM (SVG)
                    _ToolbarActionButton(
                      assetName: 'ruler',
                      tooltip: 'Instrumentos de Medição STEM (Régua / Transferidor)',
                      onPressed: widget.onToggleRuler,
                      iconSize: iconSize,
                      customActiveColor: widget.isRulerActive ? theme.accentPrimary : null,
                    ),
                    buildGap(3),

                    // 5.1 Inserir Cards no Canvas (Card STEM)
                    _ToolbarActionButton(
                      assetName: 'card',
                      tooltip: 'Inserir Cards (Texto, Markdown, LaTeX, Mermaid)',
                      onPressed: widget.onToggleCards,
                      iconSize: iconSize,
                      customActiveColor: widget.isCardsActive ? theme.accentPrimary : null,
                    ),
                    buildGap(3),

                    // 5.2 Motor CAS Local (Selecao Matematica no Canvas)
                    _ToolbarActionButton(
                      assetName: 'cas_math',
                      tooltip: 'Motor CAS Local (Ctrl + M)',
                      onPressed: widget.onToggleCasMath,
                      iconSize: iconSize,
                      customActiveColor: widget.isCasMathActive ? theme.accentPrimary : null,
                    ),
                    buildGap(3),

                    // 6. Grid / Fundo (SVG)
                    _ToolbarActionButton(
                      assetName: 'grid',
                      tooltip: 'Fundo do Canvas',
                      onPressed: widget.onToggleGridMenu,
                      iconSize: iconSize,
                      customActiveColor: widget.isGridMenuOpen ? theme.accentPrimary : null,
                      rotateWhenActive: true,
                    ),
                    buildGap(3),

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
            ],
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MoscaroTokens.radiusPill),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: isLight ? 0.10 : 0.045),
            Colors.transparent,
            Colors.black.withValues(alpha: isLight ? 0.03 : 0.09),
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: (5.0 * barScaleFactor).clamp(3.5, 6.0),
          vertical: (3.0 * barScaleFactor).clamp(2.0, 3.5),
        ),
        child: Flex(
          direction: orientation.axis,
          textDirection: textDirection,
          verticalDirection: verticalDirection,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            dragGrip,
            buildGap(4),
            actionPod,
          ],
        ),
      ),
    ).moscaroV2(
      borderRadius: MoscaroTokens.radiusPill,
      useOwnLayer: false,
      padding: EdgeInsets.zero,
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
    final metrics = ToolbarResponsiveMetrics.of(context);
    final isMobile = metrics.isCompact;
    final bool isActive = widget.customActiveColor != null;
    final Color activeColor = widget.customActiveColor ?? MoscaroTokens.auroraBlue;
    final Color activeIconColor = (!isLight && activeColor.computeLuminance() < 0.25)
        ? Color.lerp(activeColor, Colors.white, 0.38)!
        : activeColor;
    final Color defaultColor = isLight ? MoscaroTokens.iconInactive : Colors.white70;
    final Color disabledColor = isLight ? Colors.black26 : Colors.white24;

    final Color currentColor = !widget.isEnabled
        ? disabledColor
        : (isActive ? activeIconColor : (_isHovered ? activeIconColor : defaultColor));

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
                minWidth: metrics.buttonExtent,
                minHeight: metrics.buttonExtent,
              ),
              alignment: Alignment.center,
              child: GlassGlow(
                glowColor: activeColor.withValues(alpha: 0.35),
                glowRadius: 1.2,
                child: ListenableBuilder(
                  listenable: _activeSpring,
                  builder: (context, child) {
                    final double springT = _activeSpring.value.clamp(0.0, 1.15);
                    final double pop = 1.0 + (springT * (1.0 - springT)).clamp(0.0, 0.25) * 0.28;
                    final bool isLiquid = MoscaroGlassQuality.current != GlassQuality.minimal;
                    Widget scaled = Transform.scale(
                      scale: currentScale * pop,
                      child: child,
                    );
                    if (isLiquid && widget.showActiveCircle && springT > 0.01) {
                      final double circleScale = (0.60 + 0.40 * springT).clamp(0.60, 1.12);
                      final double circleOpacity = springT.clamp(0.0, 1.0);
                      scaled = SizedBox(
                        width: metrics.activeGlassExtent,
                        height: metrics.activeGlassExtent,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            IgnorePointer(
                              child: Opacity(
                                opacity: circleOpacity,
                                child: Transform.scale(
                                  scale: circleScale,
                                  child: AdaptiveGlass(
                                    shape: const LiquidOval(),
                                    quality: MoscaroGlassQuality.current,
                                    useOwnLayer: true,
                                    allowElevation: false,
                                    settings: MoscaroGlassPreset.activeLens(
                                      tintColor: activeColor,
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ),
                            ),
                            scaled,
                          ],
                        ),
                      );
                    }
                    return scaled;
                  },
                  child: AnimatedContainer(
                duration: const Duration(milliseconds: 80),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.all(isMobile ? 3.0 : (5.0 * (widget.iconSize / 20.0)).clamp(3.0, 5.5)),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isActive && widget.showActiveCircle && MoscaroGlassQuality.current == GlassQuality.minimal)
                      ? activeColor.withValues(alpha: 0.18)
                      : (_isHovered && widget.isEnabled && !(isActive && widget.showActiveCircle)
                          ? (isLight ? Colors.black.withValues(alpha: 0.05) : Colors.white.withValues(alpha: 0.08))
                          : Colors.transparent),
                  border: Border.all(
                    color: (isActive && widget.showActiveCircle && MoscaroGlassQuality.current == GlassQuality.minimal)
                        ? activeColor.withValues(alpha: 0.45)
                        : Colors.transparent,
                    width: 1,
                  ),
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
