import 'package:flutter/material.dart';

/// Define as 4 orientações espaciais possíveis de uma barra de ferramentas ou barra contextual.
enum BarOrientation {
  /// 0°: Horizontal normal, Drag Grip na esquerda, fluxo LTR
  deg0,

  /// 90°: Vertical normal, Drag Grip no topo, fluxo TTB (de cima para baixo)
  deg90,

  /// 180°: Horizontal invertido, Drag Grip na direita, fluxo RTL (da direita para a esquerda)
  deg180,

  /// 270°: Vertical invertido, Drag Grip na base, fluxo BTT (de baixo para cima)
  deg270;

  bool get isHorizontal => this == BarOrientation.deg0 || this == BarOrientation.deg180;
  bool get isVertical => this == BarOrientation.deg90 || this == BarOrientation.deg270;
  bool get isInverted => this == BarOrientation.deg180 || this == BarOrientation.deg270;

  Axis get axis => isHorizontal ? Axis.horizontal : Axis.vertical;

  BarOrientation rotateClockwise() {
    switch (this) {
      case BarOrientation.deg0:
        return BarOrientation.deg90;
      case BarOrientation.deg90:
        return BarOrientation.deg180;
      case BarOrientation.deg180:
        return BarOrientation.deg270;
      case BarOrientation.deg270:
        return BarOrientation.deg0;
    }
  }

  BarOrientation rotateCounterClockwise() {
    switch (this) {
      case BarOrientation.deg0:
        return BarOrientation.deg270;
      case BarOrientation.deg270:
        return BarOrientation.deg180;
      case BarOrientation.deg180:
        return BarOrientation.deg90;
      case BarOrientation.deg90:
        return BarOrientation.deg0;
    }
  }

  static BarOrientation fromAxis(Axis axis) {
    return axis == Axis.horizontal ? BarOrientation.deg0 : BarOrientation.deg90;
  }
}
