import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_extension.dart';
import 'svg_icon.dart';
import 'canvas_contextual_bar_shell.dart';
import 'scrubbable_action_wrapper.dart';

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

    final isLight = MoscaroTokens.isLight;
    final barButtons = Container(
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
          // 1. Duplicar
          _buildActionButton(
            assetName: 'duplicate',
            tooltip: 'Duplicar Traços (Ctrl+D)',
            onPressed: widget.onDuplicate,
          ),
          const SizedBox(width: 4, height: 4),

          // 2. Mudar Cor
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
          const SizedBox(width: 4, height: 4),

          // 2.5 Ajuste de Espessura
          if (widget.onScaleStrokeWidth != null) ...[
            weightButton,
            const SizedBox(width: 4, height: 4),
          ],

          // 3. Rotação (Clique: +90° | Arrastar: 360° Livre)
          _buildRotationButton(),
          const SizedBox(width: 4, height: 4),

          if (widget.onAskAi != null) ...[
            // 3.5 Perguntar à IA
            _buildActionButton(
              assetName: 'ai',
              tooltip: 'Perguntar à IA sobre a seleção',
              onPressed: widget.onAskAi!,
            ),
            const SizedBox(width: 4, height: 4),
          ],

          if (widget.onPlotMath != null) ...[
            // 3.6 Plotar Gráfico da Seleção
            widget.isPlottingMath
                ? Tooltip(
                    message: 'Reconhecendo expressão...',
                    child: SizedBox(
                      width: 30,
                      height: 30,
                      child: Center(
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: MoscaroThemeController.instance.currentTheme.accentPrimary,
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
            const SizedBox(width: 4, height: 4),
          ],
          if (widget.onCasMath != null) ...[
            _buildActionButton(
              assetName: 'cas_math',
              tooltip: 'Resolver no Motor CAS Local',
              hoverColor: MoscaroThemeController.instance.currentTheme.accentPrimary,
              onPressed: widget.onCasMath!,
            ),
            const SizedBox(width: 4, height: 4),
          ],

          Container(
            width: isHorizontal ? 1 : 16,
            height: isHorizontal ? 16 : 1,
            color: MoscaroTokens.borderSubtle,
          ),
          const SizedBox(width: 4, height: 4),

          // 4. Deletar
          _buildActionButton(
            assetName: 'trash',
            tooltip: 'Excluir Traços (Delete)',
            hoverColor: Colors.redAccent,
            onPressed: widget.onDelete,
          ),
        ],
      ),
    );

    Widget? colorPickerWidget;
    if (_isColorPickerOpen) {
      colorPickerWidget = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 1.5),
                  boxShadow: [
                    BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 6),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ).moscaroV2(
        borderRadius: 20.0,
        padding: EdgeInsets.zero,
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
            child: Container(
              padding: const EdgeInsets.all(7),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.transparent,
              ),
              child: const SvgIcon(
                assetName: 'rotate',
                size: 18,
                color: Colors.white70,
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
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onPressed,
          child: Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isActive ? MoscaroTokens.auroraBlue.withValues(alpha: 0.2) : Colors.transparent,
            ),
            child: SvgIcon(
              assetName: assetName,
              size: 18,
              color: isActive ? MoscaroTokens.auroraBlue : Colors.white70,
            ),
          ),
        ),
      ),
    );
  }
}
