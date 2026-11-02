import 'package:flutter/material.dart';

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
  final Axis axis;
  final bool isMinimized;
  final ToolbarDockZone? activeSnapPreviewZone;
  final bool isEvadingStroke;

  const FloatingBarDockState({
    this.zone = ToolbarDockZone.floating,
    this.normalizedPosition = const Offset(0.5, 0.04),
    this.axis = Axis.horizontal,
    this.isMinimized = false,
    this.activeSnapPreviewZone,
    this.isEvadingStroke = false,
  });

  FloatingBarDockState copyWith({
    ToolbarDockZone? zone,
    Offset? normalizedPosition,
    Axis? axis,
    bool? isMinimized,
    ToolbarDockZone? activeSnapPreviewZone,
    bool clearSnapPreview = false,
    bool? isEvadingStroke,
  }) {
    return FloatingBarDockState(
      zone: zone ?? this.zone,
      normalizedPosition: normalizedPosition ?? this.normalizedPosition,
      axis: axis ?? this.axis,
      isMinimized: isMinimized ?? this.isMinimized,
      activeSnapPreviewZone: clearSnapPreview
          ? null
          : (activeSnapPreviewZone ?? this.activeSnapPreviewZone),
      isEvadingStroke: isEvadingStroke ?? this.isEvadingStroke,
    );
  }
}
