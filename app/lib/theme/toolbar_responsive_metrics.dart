import 'package:flutter/widgets.dart';

/// Métricas responsivas contínuas para a Barra Principal e Sub-barras flutuantes.
/// Calcula proporções suaves com base nas dimensões reais da tela do dispositivo,
/// evitando degraus bruscos entre mobile, tablet, notebook e monitores 2K/4K.
class ToolbarResponsiveMetrics {
  final double scale;
  final double buttonExtent;
  final double activeGlassExtent;
  final double iconSize;
  final double undoRedoIconSize;
  final double dragGripSize;
  final double subBarThickness;
  final double subBarInnerExtent;
  final double secondaryStackOffset;
  final double morphOffsetDistance;
  final bool isCompact;

  const ToolbarResponsiveMetrics._({
    required this.scale,
    required this.buttonExtent,
    required this.activeGlassExtent,
    required this.iconSize,
    required this.undoRedoIconSize,
    required this.dragGripSize,
    required this.subBarThickness,
    required this.subBarInnerExtent,
    required this.secondaryStackOffset,
    required this.morphOffsetDistance,
    required this.isCompact,
  });

  factory ToolbarResponsiveMetrics.of(BuildContext context) {
    return ToolbarResponsiveMetrics.fromSize(MediaQuery.sizeOf(context));
  }

  factory ToolbarResponsiveMetrics.fromSize(Size screenSize) {
    final double w = screenSize.width;
    final double shortest = screenSize.shortestSide;
    final bool isCompact = w < 600;

    // Combina largura e menor lado para lidar bem com janelas estreitas e telas de alta resolução.
    final double effectiveDim = (w * 0.65) + (shortest * 0.35);

    // Curva contínua normalizada em torno de 1080p/1440p (~1620 efetivo -> 1.00):
    // ~480 -> 0.80 | ~900 -> 0.90 | ~1620 -> 1.00 | ~2200+ -> 1.08
    final double rawScale;
    if (effectiveDim <= 1620.0) {
      final double t = ((effectiveDim - 480.0) / (1620.0 - 480.0)).clamp(0.0, 1.0);
      rawScale = 0.80 + 0.20 * t;
    } else {
      final double t = ((effectiveDim - 1620.0) / (2400.0 - 1620.0)).clamp(0.0, 1.0);
      rawScale = 1.00 + 0.09 * t;
    }

    final double scale = rawScale.clamp(0.80, 1.09);
    final double subBarThickness = (34.0 * scale).clamp(29.0, 38.0);
    final double subBarInnerExtent = (subBarThickness - (5.0 * scale)).clamp(23.0, 32.0);

    return ToolbarResponsiveMetrics._(
      scale: scale,
      buttonExtent: (35.0 * scale).clamp(29.0, 39.0),
      activeGlassExtent: (29.0 * scale).clamp(24.0, 33.0),
      iconSize: (18.0 * scale).clamp(15.0, 20.0),
      undoRedoIconSize: (16.5 * scale).clamp(13.5, 18.5),
      dragGripSize: (13.0 * scale).clamp(10.5, 14.5),
      subBarThickness: subBarThickness,
      subBarInnerExtent: subBarInnerExtent,
      secondaryStackOffset: subBarThickness + 10.0,
      morphOffsetDistance: subBarThickness + 6.0,
      isCompact: isCompact,
    );
  }
}
