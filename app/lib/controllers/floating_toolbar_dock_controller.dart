import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/bar_orientation.dart';
import '../models/floating_bar_dock_state.dart';

/// Controlador reativo para a movimentação, ancoragem magnética e orientação da Toolbar Principal.
class FloatingToolbarDockController extends ValueNotifier<FloatingBarDockState> {
  static final FloatingToolbarDockController instance = FloatingToolbarDockController._();
  FloatingToolbarDockController._() : super(const FloatingBarDockState());

  FloatingBarDockState get state => value;
  ValueNotifier<FloatingBarDockState> get stateNotifier => this;

  /// Inicia o arraste calibrando a posição normalizada exatamente com a coordenada renderizada na tela,
  /// evitando qualquer salto ou teleporte quando a barra é clicada em estado ancorado.
  void startDrag(
    Offset currentTopLeft,
    Size viewportSize,
    Size barSize, {
    double leftSafeInset = 12.0,
    double rightSafeInset = 12.0,
    double topSafeInset = 98.0,
    double bottomSafeInset = 16.0,
  }) {
    final usableW = math.max(1.0, viewportSize.width - leftSafeInset - rightSafeInset - barSize.width);
    final usableH = math.max(1.0, viewportSize.height - topSafeInset - bottomSafeInset - barSize.height);

    final normalizedX = ((currentTopLeft.dx - leftSafeInset) / usableW).clamp(0.0, 1.0);
    final normalizedY = ((currentTopLeft.dy - topSafeInset) / usableH).clamp(0.0, 1.0);

    value = value.copyWith(
      zone: ToolbarDockZone.floating,
      normalizedPosition: Offset(normalizedX, normalizedY),
      clearSnapPreview: true,
    );
  }

  /// Atualiza a posição durante o arraste em tempo real (144Hz) e detecta aproximação magnética das 3 bordas.
  void updateDrag(
    Offset globalDelta,
    Size viewportSize,
    Size barSize, {
    double leftSafeInset = 12.0,
    double rightSafeInset = 12.0,
    double topSafeInset = 98.0,
    double bottomSafeInset = 16.0,
  }) {
    final current = value;
    final usableW = math.max(1.0, viewportSize.width - leftSafeInset - rightSafeInset - barSize.width);
    final usableH = math.max(1.0, viewportSize.height - topSafeInset - bottomSafeInset - barSize.height);

    final currentX = leftSafeInset + (current.normalizedPosition.dx * usableW);
    final currentY = topSafeInset + (current.normalizedPosition.dy * usableH);

    final newX = (currentX + globalDelta.dx).clamp(leftSafeInset, leftSafeInset + usableW);
    final newY = (currentY + globalDelta.dy).clamp(topSafeInset, topSafeInset + usableH);

    final newNormalized = Offset(
      usableW > 0 ? (newX - leftSafeInset) / usableW : 0.5,
      usableH > 0 ? (newY - topSafeInset) / usableH : 0.5,
    );

    // Detecção contínua do campo magnético (< 150px) e zona de encaixe (< 75px)
    const double glowRadius = 150.0;
    const double snapThreshold = 75.0;

    final distLeft = (newX - leftSafeInset).clamp(0.0, double.infinity);
    final distRight = ((viewportSize.width - rightSafeInset) - (newX + barSize.width)).clamp(0.0, double.infinity);
    final distBottom = ((viewportSize.height - bottomSafeInset) - (newY + barSize.height)).clamp(0.0, double.infinity);

    ToolbarDockZone? nearestZone;
    double nearestDist = double.infinity;

    if (distLeft < nearestDist) {
      nearestDist = distLeft;
      nearestZone = ToolbarDockZone.leftCenter;
    }
    if (distRight < nearestDist) {
      nearestDist = distRight;
      nearestZone = ToolbarDockZone.rightCenter;
    }
    if (distBottom < nearestDist) {
      nearestDist = distBottom;
      nearestZone = ToolbarDockZone.bottomCenter;
    }

    final ToolbarDockZone? glowZone = nearestDist < glowRadius ? nearestZone : null;
    final ToolbarDockZone? snapPreview = nearestDist < snapThreshold ? nearestZone : null;
    final double proximity = glowZone != null
        ? (1.0 - (nearestDist / glowRadius)).clamp(0.0, 1.0)
        : 0.0;

    value = current.copyWith(
      zone: ToolbarDockZone.floating,
      normalizedPosition: newNormalized,
      activeSnapPreviewZone: snapPreview,
      magneticGlowZone: glowZone,
      snapProximity: proximity,
      clearSnapPreview: glowZone == null,
    );
  }

  /// Finaliza o arraste, ancorando na zona detectada ou mantendo em flutuação livre.
  void endDrag() {
    final current = value;
    if (current.activeSnapPreviewZone != null) {
      final targetZone = current.activeSnapPreviewZone!;
      final newAxis = (targetZone == ToolbarDockZone.leftCenter || targetZone == ToolbarDockZone.rightCenter)
          ? Axis.vertical
          : Axis.horizontal;

      value = current.copyWith(
        zone: targetZone,
        axis: newAxis,
        clearSnapPreview: true,
      );
    } else {
      value = current.copyWith(
        zone: ToolbarDockZone.floating,
        clearSnapPreview: true,
      );
    }
  }

  static Offset getGripOffsetForOrientation(BarOrientation orientation, Size size) {
    switch (orientation) {
      case BarOrientation.deg0:
        return Offset(math.min(size.height / 2.0, 18.0), size.height / 2.0);
      case BarOrientation.deg90:
        return Offset(size.width / 2.0, math.min(size.width / 2.0, 18.0));
      case BarOrientation.deg180:
        return Offset(size.width - math.min(size.height / 2.0, 18.0), size.height / 2.0);
      case BarOrientation.deg270:
        return Offset(size.width / 2.0, size.height - math.min(size.width / 2.0, 18.0));
    }
  }

  /// Alterna a orientação no ciclo de 4 orientações (0°, 90°, 180°, 270°).
  /// [clockwise] = true: Sentido Horário (botão esquerdo).
  /// [clockwise] = false: Sentido Anti-Horário (botão direito).
  void rotate({
    required bool clockwise,
    Offset? gripCenterGlobal,
    Size? viewportSize,
    Size? currentBarSize,
    double leftSafeInset = 12.0,
    double rightSafeInset = 12.0,
    double topSafeInset = 98.0,
    double bottomSafeInset = 16.0,
  }) {
    final current = value;
    final BarOrientation nextOrientation;
    if (current.zone == ToolbarDockZone.leftCenter) {
      // Opção B no trilho vertical esquerdo: deg90 <-> deg0 <-> deg270
      // Sentido Horário (clockwise=true): deg0 -> deg90 -> deg270 -> deg0
      // Sentido Anti-Horário (clockwise=false): deg0 -> deg270 -> deg90 -> deg0
      if (clockwise) {
        switch (current.orientation) {
          case BarOrientation.deg0:
            nextOrientation = BarOrientation.deg90;
            break;
          case BarOrientation.deg90:
            nextOrientation = BarOrientation.deg270;
            break;
          case BarOrientation.deg270:
          case BarOrientation.deg180:
            nextOrientation = BarOrientation.deg0;
            break;
        }
      } else {
        switch (current.orientation) {
          case BarOrientation.deg0:
            nextOrientation = BarOrientation.deg270;
            break;
          case BarOrientation.deg270:
            nextOrientation = BarOrientation.deg90;
            break;
          case BarOrientation.deg90:
          case BarOrientation.deg180:
            nextOrientation = BarOrientation.deg0;
            break;
        }
      }
    } else if (current.zone == ToolbarDockZone.rightCenter) {
      // Opção B no trilho vertical direito: deg90 <-> deg180 <-> deg270
      // Rotação Horária (clockwise=true): deg180 -> deg90 -> deg270 -> deg180
      // Rotação Anti-Horária (clockwise=false): deg90 -> deg180 -> deg270 -> deg90
      if (clockwise) {
        switch (current.orientation) {
          case BarOrientation.deg180:
            nextOrientation = BarOrientation.deg90;
            break;
          case BarOrientation.deg90:
            nextOrientation = BarOrientation.deg270;
            break;
          case BarOrientation.deg270:
          case BarOrientation.deg0:
            nextOrientation = BarOrientation.deg180;
            break;
        }
      } else {
        switch (current.orientation) {
          case BarOrientation.deg90:
            nextOrientation = BarOrientation.deg180;
            break;
          case BarOrientation.deg180:
            nextOrientation = BarOrientation.deg270;
            break;
          case BarOrientation.deg270:
          case BarOrientation.deg0:
            nextOrientation = BarOrientation.deg90;
            break;
        }
      }
    } else {
      nextOrientation = clockwise
          ? current.orientation.rotateClockwise()
          : current.orientation.rotateCounterClockwise();
    }

    if (viewportSize != null) {
      final oldSize = currentBarSize ??
          (current.orientation.isHorizontal ? const Size(420, 36) : const Size(36, 420));
      final newSize = current.orientation.isHorizontal != nextOrientation.isHorizontal
          ? Size(oldSize.height, oldSize.width)
          : oldSize;

      final oldGripOffset = getGripOffsetForOrientation(current.orientation, oldSize);
      final newGripOffset = getGripOffsetForOrientation(nextOrientation, newSize);

      final oldUsableW = math.max(1.0, viewportSize.width - leftSafeInset - rightSafeInset - oldSize.width);
      final oldUsableH = math.max(1.0, viewportSize.height - topSafeInset - bottomSafeInset - oldSize.height);

      double currentX;
      double currentY;
      switch (current.zone) {
        case ToolbarDockZone.leftCenter:
          if (current.orientation.isHorizontal) {
            final vertThickness = oldSize.height;
            final horizGripX = getGripOffsetForOrientation(current.orientation, oldSize).dx;
            currentX = leftSafeInset + (vertThickness / 2.0) - horizGripX;
          } else {
            currentX = leftSafeInset;
          }
          currentY = topSafeInset + (current.normalizedPosition.dy * oldUsableH);
          break;
        case ToolbarDockZone.rightCenter:
          if (current.orientation.isHorizontal) {
            final vertThickness = oldSize.height;
            final horizGripX = getGripOffsetForOrientation(current.orientation, oldSize).dx;
            currentX = (viewportSize.width - rightSafeInset - vertThickness / 2.0) - horizGripX;
          } else {
            currentX = viewportSize.width - rightSafeInset - oldSize.width;
          }
          currentY = topSafeInset + (current.normalizedPosition.dy * oldUsableH);
          break;
        case ToolbarDockZone.bottomCenter:
          currentX = leftSafeInset + (current.normalizedPosition.dx * oldUsableW);
          currentY = viewportSize.height - bottomSafeInset - oldSize.height;
          break;
        case ToolbarDockZone.floating:
          currentX = leftSafeInset + (current.normalizedPosition.dx * oldUsableW);
          currentY = topSafeInset + (current.normalizedPosition.dy * oldUsableH);
          break;
      }

      final effectiveGripCenter = gripCenterGlobal ?? (Offset(currentX, currentY) + oldGripOffset);
      final newTopLeft = effectiveGripCenter - newGripOffset;

      final newUsableW = math.max(1.0, viewportSize.width - leftSafeInset - rightSafeInset - newSize.width);
      final newUsableH = math.max(1.0, viewportSize.height - topSafeInset - bottomSafeInset - newSize.height);

      final clampedX = (newTopLeft.dx - leftSafeInset).clamp(0.0, newUsableW);
      final clampedY = (newTopLeft.dy - topSafeInset).clamp(0.0, newUsableH);

      final Offset newNorm;
      switch (current.zone) {
        case ToolbarDockZone.bottomCenter:
          newNorm = Offset(clampedX / newUsableW, current.normalizedPosition.dy);
          break;
        case ToolbarDockZone.leftCenter:
        case ToolbarDockZone.rightCenter:
          newNorm = Offset(current.normalizedPosition.dx, clampedY / newUsableH);
          break;
        case ToolbarDockZone.floating:
          newNorm = Offset(clampedX / newUsableW, clampedY / newUsableH);
          break;
      }

      value = current.copyWith(
        orientation: nextOrientation,
        zone: current.zone,
        normalizedPosition: newNorm,
        clearSnapPreview: true,
      );
      return;
    }

    value = current.copyWith(
      orientation: nextOrientation,
      zone: current.zone,
    );
  }

  /// Alterna a orientação entre Horizontal e Vertical com rotação invariante ao redor do botão de drag.
  /// Mantido para compatibilidade reversa.
  void toggleAxis({
    Offset? gripCenterGlobal,
    Size? viewportSize,
    Size? currentBarSize,
    double leftSafeInset = 12.0,
    double rightSafeInset = 12.0,
    double topSafeInset = 98.0,
    double bottomSafeInset = 16.0,
  }) {
    rotate(
      clockwise: true,
      gripCenterGlobal: gripCenterGlobal,
      viewportSize: viewportSize,
      currentBarSize: currentBarSize,
      leftSafeInset: leftSafeInset,
      rightSafeInset: rightSafeInset,
      topSafeInset: topSafeInset,
      bottomSafeInset: bottomSafeInset,
    );
  }

  /// Alterna o modo Mini-Pod compacto.
  void toggleMinimized() {
    final current = value;
    value = current.copyWith(
      isMinimized: !current.isMinimized,
    );
  }

  /// Restaura para a posição padrão no centro da base (duplo clique no drag grip).
  void resetToDefault() {
    value = const FloatingBarDockState(
      zone: ToolbarDockZone.bottomCenter,
      normalizedPosition: Offset(0.5, 0.95),
      orientation: BarOrientation.deg0,
      isMinimized: false,
    );
  }

  /// Avalia a proximidade do cursor de escrita/desenho para evasão (Phantom Glass).
  void updateActiveStrokeProximity(Offset? pointerScreenPos, Rect? barScreenRect, bool isDrawing) {
    final current = value;
    if (!isDrawing || pointerScreenPos == null || barScreenRect == null) {
      if (current.isEvadingStroke) {
        value = current.copyWith(isEvadingStroke: false);
      }
      return;
    }

    final proximityZone = barScreenRect.inflate(56.0);
    final isNear = proximityZone.contains(pointerScreenPos);
    if (current.isEvadingStroke != isNear) {
      value = current.copyWith(isEvadingStroke: isNear);
    }
  }
}
