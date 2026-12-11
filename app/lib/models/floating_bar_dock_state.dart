import 'package:flutter/material.dart';
import 'bar_orientation.dart';

/// Zonas de ancoragem da Toolbar Principal.
/// Regra arquitetural: Não há trilho magnético no topo (apenas leftCenter, rightCenter, bottomCenter e floating).
enum ToolbarDockZone {
  leftCenter,
  rightCenter,
  bottomCenter,
  floating,
}

/// Estado imutável do posicionamento, ancoragem e evasão da Toolbar Principal.
class FloatingBarDockState {
  final ToolbarDockZone zone;
  /// Posição normalizada (0.0 a 1.0) na viewport quando zone == ToolbarDockZone.floating.
  /// Por padrão inicia em Offset(0.5, 0.04) (topo central flutuante livre).
  final Offset normalizedPosition;
  final BarOrientation orientation;
  final bool isMinimized;
  final ToolbarDockZone? activeSnapPreviewZone;
  final ToolbarDockZone? magneticGlowZone;
  final double snapProximity;
  final bool isEvadingStroke;

  Axis get axis => orientation.axis;

  const FloatingBarDockState({
    this.zone = ToolbarDockZone.bottomCenter,
    this.normalizedPosition = const Offset(0.5, 0.95),
    this.orientation = BarOrientation.deg0,
    this.isMinimized = false,
    this.activeSnapPreviewZone,
    this.magneticGlowZone,
    this.snapProximity = 0.0,
    this.isEvadingStroke = false,
  });

  FloatingBarDockState copyWith({
    ToolbarDockZone? zone,
    Offset? normalizedPosition,
    BarOrientation? orientation,
    Axis? axis,
    bool? isMinimized,
    ToolbarDockZone? activeSnapPreviewZone,
    ToolbarDockZone? magneticGlowZone,
    double? snapProximity,
    bool clearSnapPreview = false,
    bool? isEvadingStroke,
  }) {
    final effectiveOrientation = orientation ??
        (axis != null ? BarOrientation.fromAxis(axis) : this.orientation);

    return FloatingBarDockState(
      zone: zone ?? this.zone,
      normalizedPosition: normalizedPosition ?? this.normalizedPosition,
      orientation: effectiveOrientation,
      isMinimized: isMinimized ?? this.isMinimized,
      activeSnapPreviewZone: clearSnapPreview
          ? null
          : (activeSnapPreviewZone ?? this.activeSnapPreviewZone),
      magneticGlowZone: clearSnapPreview
          ? null
          : (magneticGlowZone ?? this.magneticGlowZone),
      snapProximity: clearSnapPreview ? 0.0 : (snapProximity ?? this.snapProximity),
      isEvadingStroke: isEvadingStroke ?? this.isEvadingStroke,
    );
  }
}
