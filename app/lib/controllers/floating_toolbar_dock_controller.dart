import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/floating_bar_dock_state.dart';

/// Controlador reativo para a movimentação, ancoragem magnética e orientação da Toolbar Principal.
class FloatingToolbarDockController extends ValueNotifier<FloatingBarDockState> {
  static final FloatingToolbarDockController instance = FloatingToolbarDockController._();
  FloatingToolbarDockController._() : super(const FloatingBarDockState());

  FloatingBarDockState get state => value;
  ValueNotifier<FloatingBarDockState> get stateNotifier => this;

  /// Atualiza a posição durante o arraste em tempo real (144Hz) e detecta aproximação magnética das 3 bordas.
  void updateDrag(
    Offset globalDelta,
    Size viewportSize,
    Size barSize, {
    double leftSafeInset = 12.0,
    double rightSafeInset = 12.0,
    double topSafeInset = 68.0,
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
      (newX - leftSafeInset) / usableW,
      (newY - topSafeInset) / usableH,
    );

    // Detecção das 3 bordas magnéticas permitidas (< 32px): Esquerda, Direita e Base
    const double snapThreshold = 32.0;
    ToolbarDockZone? snapPreview;

    final distLeft = newX - leftSafeInset;
    final distRight = (viewportSize.width - rightSafeInset) - (newX + barSize.width);
    final distBottom = (viewportSize.height - bottomSafeInset) - (newY + barSize.height);

    if (distLeft < snapThreshold) {
      snapPreview = ToolbarDockZone.leftCenter;
    } else if (distRight < snapThreshold) {
      snapPreview = ToolbarDockZone.rightCenter;
    } else if (distBottom < snapThreshold) {
      snapPreview = ToolbarDockZone.bottomCenter;
    }

    value = current.copyWith(
      zone: ToolbarDockZone.floating,
      normalizedPosition: newNormalized,
      activeSnapPreviewZone: snapPreview,
      clearSnapPreview: snapPreview == null,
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

  /// Alterna a orientação entre Horizontal e Vertical.
  /// Se ancorada em Base, muda para floating na mesma coordenada e adota Vertical.
  void toggleAxis() {
    final current = value;
    final nextAxis = current.axis == Axis.horizontal ? Axis.vertical : Axis.horizontal;
    ToolbarDockZone nextZone = current.zone;

    if (current.zone == ToolbarDockZone.bottomCenter && nextAxis == Axis.vertical) {
      nextZone = ToolbarDockZone.floating;
    } else if ((current.zone == ToolbarDockZone.leftCenter || current.zone == ToolbarDockZone.rightCenter) &&
        nextAxis == Axis.horizontal) {
      nextZone = ToolbarDockZone.floating;
    }

    value = current.copyWith(
      axis: nextAxis,
      zone: nextZone,
    );
  }

  /// Alterna o modo Mini-Pod compacto.
  void toggleMinimized() {
    final current = value;
    value = current.copyWith(
      isMinimized: !current.isMinimized,
    );
  }

  /// Restaura para a posição padrão no topo central (duplo clique no drag grip).
  void resetToDefault() {
    value = const FloatingBarDockState(
      zone: ToolbarDockZone.floating,
      normalizedPosition: Offset(0.5, 0.04),
      axis: Axis.horizontal,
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
