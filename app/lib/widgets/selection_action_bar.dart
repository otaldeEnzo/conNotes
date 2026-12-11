import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/toolbar_responsive_metrics.dart';
import 'sub_bar_glass_shell.dart';
import 'svg_icon.dart';
import 'canvas_contextual_bar_shell.dart';
import 'scrubbable_action_wrapper.dart';
import 'toolbar_recessed_group.dart';

/// Barra Flutuante de Ações Rápidas da Seleção (Vidro Líquido Moscaro v2).
/// Permite Duplicar, Mudar Cor de todos os traços e Excluir.
class SelectionActionBar extends StatefulWidget {
  final List<Color> availableColors;
  final VoidCallback onDuplicate;
  final ValueChanged<Color> onChangeColor;
  final VoidCallback onRotate90;
  final GestureDragStartCallback? onRotatePanStart;
  final GestureDragUpdateCallback? onRotatePanUpdate;
  final GestureDragEndCallback? onRotatePanEnd;
  final VoidCallback onDelete;
  final VoidCallback onDeselect;
  final VoidCallback? onAskAi;
  final VoidCallback? onPlotMath;
  final VoidCallback? onCasMath;
  final bool isPlottingMath;
  final Axis direction;
  final bool isDetached;
  final bool isEvadingStroke;
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;
  final void Function([Offset? gripCenter])? onToggleAxis;
  final VoidCallback? onReattach;
  final VoidCallback? onReset;
  final ValueChanged<double>? onScaleStrokeWidth;
  final double? currentStrokeScale;
  final bool openPopoversUpward;
  final bool openPopoversLeftward;

  const SelectionActionBar({
    super.key,
    required this.availableColors,
    required this.onDuplicate,
    required this.onChangeColor,
    required this.onRotate90,
    this.onRotatePanStart,
    this.onRotatePanUpdate,
    this.onRotatePanEnd,
    required this.onDelete,
    required this.onDeselect,
    this.onAskAi,
    this.onPlotMath,
    this.onCasMath,
    this.isPlottingMath = false,
    this.direction = Axis.horizontal,
    this.isDetached = false,
    this.isEvadingStroke = false,
    this.openPopoversUpward = false,
    this.openPopoversLeftward = false,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onToggleAxis,
    this.onReattach,
    this.onReset,
    this.onScaleStrokeWidth,
    this.currentStrokeScale,
  });

  @override
  State<SelectionActionBar> createState() => _SelectionActionBarState();
}

class _SelectionActionBarState extends State<SelectionActionBar> {
  bool _isColorPickerOpen = false;

  @override
  Widget build(BuildContext context) {
    final isHorizontal = widget.direction == Axis.horizontal;
    final metrics = ToolbarResponsiveMetrics.of(context);
    final themeAccent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final Color activeIconColor = (!isLight && themeAccent.computeLuminance() < 0.25)
        ? Color.lerp(themeAccent, Colors.white, 0.38)!
        : themeAccent;

    Widget weightButton = _buildActionButton(
      assetName: 'stroke_weight',
      tooltip: 'Ajustar Espessura dos Traços (Girar Scroll)',
      onPressed: () {},
    );

    if (widget.onScaleStrokeWidth != null) {
      weightButton = ScrubbableActionWrapper(
        onScrubDelta: widget.onScaleStrokeWidth!,
        deltaStep: 0.2,
        currentVisualDiameter: widget.currentStrokeScale != null ? (widget.currentStrokeScale! * 6.0) : 6.0,
        getFormattedValue: () => '${(widget.currentStrokeScale ?? 1.0).toStringAsFixed(1)}x',
        isHorizontalPlacement: isHorizontal,
        child: weightButton,
      );
    }

    final barButtons = Flex(
      direction: widget.direction,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Grupo 1: Edição e Transformação
        ToolbarRecessedGroup(
          isHorizontal: isHorizontal,
          activeGlowColor: _isColorPickerOpen ? themeAccent : null,
          child: Flex(
            direction: widget.direction,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildActionButton(
                assetName: 'duplicate',
                tooltip: 'Duplicar Traços (Ctrl+D)',
                onPressed: widget.onDuplicate,
              ),
              const SizedBox(width: 2, height: 2),
              _buildActionButton(
                assetName: 'palette',
                tooltip: 'Mudar Cor dos Traços',
                onPressed: () {
                  setState(() {
                    _isColorPickerOpen = !_isColorPickerOpen;
                  });
                },
                isActive: _isColorPickerOpen,
              ),
              if (widget.onScaleStrokeWidth != null) ...[
                const SizedBox(width: 2, height: 2),
                weightButton,
              ],
              const SizedBox(width: 2, height: 2),
              _buildRotationButton(),
            ],
          ),
        ),

        if (widget.onAskAi != null || widget.onPlotMath != null || widget.onCasMath != null) ...[
          SizedBox(width: isHorizontal ? 4 : 0, height: isHorizontal ? 0 : 4),
          // Grupo 2: IA e Matemática
          ToolbarRecessedGroup(
            isHorizontal: isHorizontal,
            child: Flex(
              direction: widget.direction,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.onAskAi != null) ...[
                  _buildActionButton(
                    assetName: 'ai',
                    tooltip: 'Perguntar à IA sobre a seleção',
                    onPressed: widget.onAskAi!,
                  ),
                  const SizedBox(width: 2, height: 2),
                ],
                if (widget.onPlotMath != null) ...[
                  widget.isPlottingMath
                      ? Tooltip(
                          message: 'Reconhecendo expressão...',
                          child: SizedBox(
                            width: metrics.buttonExtent,
                            height: metrics.buttonExtent,
                            child: Center(
                              child: SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: activeIconColor,
                                ),
                              ),
                            ),
                          ),
                        )
                      : _buildActionButton(
                          assetName: 'activity',
                          tooltip: 'Plotar Gráfico da Seleção',
                          onPressed: widget.onPlotMath!,
                        ),
                  const SizedBox(width: 2, height: 2),
                ],
                if (widget.onCasMath != null)
                  _buildActionButton(
                    assetName: 'cas_math',
                    tooltip: 'Resolver no Motor CAS Local',
                    hoverColor: activeIconColor,
                    onPressed: widget.onCasMath!,
                  ),
              ],
            ),
          ),
        ],

        SizedBox(width: isHorizontal ? 4 : 0, height: isHorizontal ? 0 : 4),
        // Grupo 3: Excluir
        ToolbarRecessedGroup(
          isHorizontal: isHorizontal,
          child: _buildActionButton(
            assetName: 'trash',
            tooltip: 'Excluir Traços (Delete)',
            hoverColor: Colors.redAccent,
            onPressed: widget.onDelete,
          ),
        ),
      ],
    );

    Widget? colorPickerWidget;
    if (_isColorPickerOpen) {
      colorPickerWidget = SubBarGlassShell(
        isHorizontal: isHorizontal,
        enableBlur: MoscaroTokens.enableSubBarsBlur,
        child: ToolbarRecessedGroup(
          isHorizontal: isHorizontal,
          child: Wrap(
            direction: isHorizontal ? Axis.horizontal : Axis.vertical,
            spacing: 6,
            runSpacing: 4,
            children: widget.availableColors.map((color) {
              return GestureDetector(
                onTap: () {
                  widget.onChangeColor(color);
                  setState(() {
                    _isColorPickerOpen = false;
                  });
                },
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 1.4),
                    boxShadow: [
                      BoxShadow(color: color.withValues(alpha: 0.40), blurRadius: 5),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      );
    }

    return CanvasContextualBarShell(
      categoryKey: 'stroke_selection',
      direction: widget.direction,
      isDetached: widget.isDetached,
      isEvadingStroke: widget.isEvadingStroke,
      openPopoversUpward: widget.openPopoversUpward,
      openPopoversLeftward: widget.openPopoversLeftward,
      onDragStart: widget.onDragStart,
      onDragUpdate: widget.onDragUpdate,
      onDragEnd: widget.onDragEnd,
      onToggleAxis: widget.onToggleAxis,
      onReattach: widget.onReattach,
      onReset: widget.onReset,
      secondaryChild: colorPickerWidget,
      child: barButtons,
    );
  }

  Widget _buildRotationButton() {
    final metrics = ToolbarResponsiveMetrics.of(context);
    return Tooltip(
      message: 'Girar (Clique: 90° | Arraste: Livre)',
      child: GestureDetector(
        onPanStart: widget.onRotatePanStart,
        onPanUpdate: widget.onRotatePanUpdate,
        onPanEnd: widget.onRotatePanEnd,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: widget.onRotate90,
            child: SizedBox(
              width: metrics.buttonExtent,
              height: metrics.buttonExtent,
              child: Center(
                child: SvgIcon(
                  assetName: 'rotate',
                  size: metrics.iconSize,
                  color: MoscaroTokens.iconInactive,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required String assetName,
    required String tooltip,
    required VoidCallback onPressed,
    Color? hoverColor,
    bool isActive = false,
  }) {
    final metrics = ToolbarResponsiveMetrics.of(context);
    final themeAccent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final Color activeIconColor = (!isLight && themeAccent.computeLuminance() < 0.25)
        ? Color.lerp(themeAccent, Colors.white, 0.38)!
        : themeAccent;
    final bool useLiquid = isActive && MoscaroGlassQuality.current != GlassQuality.minimal;

    final iconWidget = SvgIcon(
      assetName: assetName,
      size: metrics.iconSize,
      color: isActive ? activeIconColor : (hoverColor ?? MoscaroTokens.iconInactive),
    );

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onPressed,
          child: SizedBox(
            width: metrics.buttonExtent,
            height: metrics.buttonExtent,
            child: Center(
              child: useLiquid
                  ? SizedBox(
                      width: metrics.activeGlassExtent,
                      height: metrics.activeGlassExtent,
                      child: Stack(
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
                      ),
                    )
                  : Container(
                      width: metrics.activeGlassExtent,
                      height: metrics.activeGlassExtent,
                      alignment: Alignment.center,
                      decoration: isActive
                          ? BoxDecoration(
                              shape: BoxShape.circle,
                              color: themeAccent.withValues(alpha: 0.2),
                              border: Border.all(color: themeAccent.withValues(alpha: 0.45), width: 1.0),
                            )
                          : null,
                      child: iconWidget,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
