import 'package:flutter/material.dart';
import '../../models/graph_models.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import 'graph_canvas_view.dart';

/// Card interativo de Gráfico 2D/3D persistido no canvas (`CardType.graph`).
/// Adapta-se dinamicamente ao tamanho redimensionado do card e captura
/// scroll/pan/rotação 3D quando o ponteiro está em hover sobre a área útil.
class GraphCardWidget extends StatefulWidget {
  final GraphCardData data;
  final ValueChanged<GraphCardData> onChanged;
  final bool isSelected;
  final ValueChanged<bool>? onHoverPlotAreaChanged;
  final GlobalKey? repaintBoundaryKey;

  const GraphCardWidget({
    super.key,
    required this.data,
    required this.onChanged,
    this.isSelected = false,
    this.onHoverPlotAreaChanged,
    this.repaintBoundaryKey,
  });

  @override
  State<GraphCardWidget> createState() => _GraphCardWidgetState();
}

class _GraphCardWidgetState extends State<GraphCardWidget> {
  bool _isHoveringPlot = false;

  void _setHoverPlot(bool hovering) {
    if (_isHoveringPlot == hovering) return;
    _isHoveringPlot = hovering;
    widget.onHoverPlotAreaChanged?.call(hovering);
  }

  @override
  void dispose() {
    if (_isHoveringPlot) {
      widget.onHoverPlotAreaChanged?.call(false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final isLight = MoscaroTokens.isLight;

        return LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 480.0;
            final cardHeight = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : 320.0;

            return ClipRRect(
              borderRadius: BorderRadius.circular(16.0),
              child: Container(
                width: cardWidth,
                height: cardHeight,
                decoration: BoxDecoration(
                  color: MoscaroTokens.glassTint,
                  borderRadius: BorderRadius.circular(16.0),
                  border: Border.all(
                    color: widget.isSelected
                        ? accent.withValues(alpha: 0.7)
                        : (isLight
                            ? MoscaroTokens.borderSubtle
                            : MoscaroTokens.borderGlow),
                    width: widget.isSelected
                        ? MoscaroTokens.borderWidthAurora
                        : MoscaroTokens.borderWidthSubtle,
                  ),
                ),
                child: MouseRegion(
                  onEnter: (_) => _setHoverPlot(true),
                  onExit: (_) => _setHoverPlot(false),
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) => _setHoverPlot(true),
                    child: GraphCanvasView(
                      data: widget.data,
                      onChanged: widget.onChanged,
                      repaintBoundaryKey: widget.repaintBoundaryKey,
                      onHoverPlotAreaChanged: _setHoverPlot,
                      showMiniControls: cardWidth >= 260.0,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
