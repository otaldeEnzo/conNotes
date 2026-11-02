import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Resultado resolvido do posicionamento espacial de uma barra contextual.
class ResolvedContextualBarPlacement {
  final Offset screenOffset;
  final Axis effectiveAxis;
  final bool isHiddenOffscreen;
  final bool openPopoversUpward;
  final bool openPopoversLeftward;

  const ResolvedContextualBarPlacement({
    required this.screenOffset,
    required this.effectiveAxis,
    this.isHiddenOffscreen = false,
    required this.openPopoversUpward,
    required this.openPopoversLeftward,
  });
}

/// Motor central de logística espacial e resolução determinística de colisões entre barras.
class FloatingBarsSpatialCoordinator extends ChangeNotifier {
  static final FloatingBarsSpatialCoordinator instance = FloatingBarsSpatialCoordinator._();
  FloatingBarsSpatialCoordinator._();

  /// Retângulo atual ocupado em tela pelo conjunto em tempo real (ToolbarPill + Sub-Barra Ativa)
  Rect _primaryToolbarClusterRect = Rect.zero;
  Size _viewportSize = const Size(1280, 800);
  double _leftSafeInset = 12.0;
  double _rightSafeInset = 12.0;
  static const double topSafeInset = 68.0; // Abaixo da NoteTabBar
  static const double bottomSafeInset = 16.0;

  // Memória de sessão por categoria ('text_card', 'pdf_card', 'media_card', 'stroke_selection')
  final Map<String, Offset?> _detachedNormalizedPositions = {};
  final Map<String, Axis> _preferredAxes = {};

  Rect get primaryToolbarClusterRect => _primaryToolbarClusterRect;
  Size get viewportSize => _viewportSize;
  double get leftSafeInset => _leftSafeInset;
  double get rightSafeInset => _rightSafeInset;

  bool isCategoryDetached(String categoryKey) => _detachedNormalizedPositions[categoryKey] != null;
  Axis getCategoryAxis(String categoryKey) => _preferredAxes[categoryKey] ?? Axis.horizontal;

  void setDetachedPosition(String categoryKey, Offset normalizedPos) {
    _detachedNormalizedPositions[categoryKey] = normalizedPos;
    notifyListeners();
  }

  void updateDetachedDelta(String categoryKey, Offset delta, Size barSize) {
    final visibleW = math.max(1.0, _viewportSize.width - _leftSafeInset - _rightSafeInset - barSize.width);
    final visibleH = math.max(1.0, _viewportSize.height - topSafeInset - bottomSafeInset - barSize.height);
    final currentNorm = _detachedNormalizedPositions[categoryKey] ?? Offset.zero;
    final currentPxX = currentNorm.dx * visibleW;
    final currentPxY = currentNorm.dy * visibleH;
    final newPxX = (currentPxX + delta.dx).clamp(0.0, visibleW);
    final newPxY = (currentPxY + delta.dy).clamp(0.0, visibleH);
    _detachedNormalizedPositions[categoryKey] = Offset(newPxX / visibleW, newPxY / visibleH);
    notifyListeners();
  }

  Offset getDetachedScreenOffset(String categoryKey, Size barSize) {
    final norm = _detachedNormalizedPositions[categoryKey] ?? Offset.zero;
    final visibleCanvasRect = Rect.fromLTRB(
      _leftSafeInset,
      topSafeInset,
      math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
      math.max(topSafeInset + 100, _viewportSize.height - bottomSafeInset),
    );
    final usableW = math.max(1.0, visibleCanvasRect.width - barSize.width);
    final usableH = math.max(1.0, visibleCanvasRect.height - barSize.height);
    return Offset(
      visibleCanvasRect.left + (norm.dx.clamp(0.0, 1.0) * usableW),
      visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * usableH),
    );
  }

  void toggleCategoryAxis(String categoryKey) {
    final current = _preferredAxes[categoryKey] ?? Axis.horizontal;
    _preferredAxes[categoryKey] = current == Axis.horizontal ? Axis.vertical : Axis.horizontal;
    notifyListeners();
  }

  void reattachCategory(String categoryKey) {
    _detachedNormalizedPositions.remove(categoryKey);
    _preferredAxes[categoryKey] = Axis.horizontal;
    notifyListeners();
  }

  void updateViewportAndPrimaryRect({
    required Size viewportSize,
    required Rect primaryClusterRect,
    required double leftSafeInset,
    required double rightSafeInset,
  }) {
    final changed = _viewportSize != viewportSize ||
        _primaryToolbarClusterRect != primaryClusterRect ||
        _leftSafeInset != leftSafeInset ||
        _rightSafeInset != rightSafeInset;
    _viewportSize = viewportSize;
    _primaryToolbarClusterRect = primaryClusterRect;
    _leftSafeInset = leftSafeInset;
    _rightSafeInset = rightSafeInset;
    if (changed) notifyListeners();
  }

  /// Resolve a posição final na tela de qualquer Barra Contextual (Card ou Seleção de Traços),
  /// garantindo:
  /// 1. Sticky Viewport Clamping quando ancorada ao elemento
  /// 2. Preservação na janela quando redimensionada
  /// 3. Anticolisão contra a Toolbar Principal + Sub-Barra (Empurrão lateral em telas amplas ou Fallback ortogonal em telas pequenas)
  /// 4. Anticolisão contra o ZoomHudPill (canto inferior direito)
  ResolvedContextualBarPlacement resolveContextualBar({
    required String categoryKey,
    required Rect targetElementScreenAABB,
    required Size contextualBarSize,
  }) {
    final isDetached = _detachedNormalizedPositions[categoryKey] != null;
    Axis effectiveAxis = _preferredAxes[categoryKey] ?? Axis.horizontal;

    final visibleCanvasRect = Rect.fromLTRB(
      _leftSafeInset,
      topSafeInset,
      math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
      math.max(topSafeInset + 100, _viewportSize.height - bottomSafeInset),
    );

    // 1. Se ancorada (Pinned) e o elemento saiu 100% da área visível do canvas, oculta suavemente
    if (!isDetached && !visibleCanvasRect.overlaps(targetElementScreenAABB)) {
      return ResolvedContextualBarPlacement(
        screenOffset: Offset.zero,
        effectiveAxis: effectiveAxis,
        isHiddenOffscreen: true,
        openPopoversUpward: false,
        openPopoversLeftward: false,
      );
    }

    double desiredX;
    double desiredY;
    if (isDetached) {
      final norm = _detachedNormalizedPositions[categoryKey]!;
      final usableW = math.max(1.0, visibleCanvasRect.width - contextualBarSize.width);
      final usableH = math.max(1.0, visibleCanvasRect.height - contextualBarSize.height);
      desiredX = visibleCanvasRect.left + (norm.dx.clamp(0.0, 1.0) * usableW);
      desiredY = visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * usableH);
    } else {
      if (effectiveAxis == Axis.horizontal) {
        desiredX = targetElementScreenAABB.center.dx - (contextualBarSize.width / 2.0);
        desiredY = targetElementScreenAABB.top - contextualBarSize.height - 12.0;
        // Sticky Top Clamping: se o topo do card subiu além de topSafeInset, desliza até a base do card
        if (desiredY < topSafeInset) {
          desiredY = math.min(
            math.max(topSafeInset, targetElementScreenAABB.bottom - contextualBarSize.height - 12.0),
            visibleCanvasRect.bottom - contextualBarSize.height,
          );
        }
      } else {
        desiredX = targetElementScreenAABB.left - contextualBarSize.width - 12.0;
        desiredY = targetElementScreenAABB.top;
        if (desiredX < visibleCanvasRect.left) {
          desiredX = targetElementScreenAABB.right + 12.0;
        }
      }
    }

    double resolvedX = desiredX.clamp(
      visibleCanvasRect.left,
      math.max(visibleCanvasRect.left, visibleCanvasRect.right - contextualBarSize.width),
    );
    double resolvedY = desiredY.clamp(
      visibleCanvasRect.top,
      math.max(visibleCanvasRect.top, visibleCanvasRect.bottom - contextualBarSize.height),
    );

    Rect candidateRect = Rect.fromLTWH(resolvedX, resolvedY, contextualBarSize.width, contextualBarSize.height);

    // Anticolisão contra a Toolbar Principal + Sub-Barra (_primaryToolbarClusterRect)
    final paddedPrimary = _primaryToolbarClusterRect.inflate(10.0);
    if (paddedPrimary.overlaps(candidateRect)) {
      final isCompactScreen = visibleCanvasRect.width < 560.0 ||
          (paddedPrimary.width + candidateRect.width + 24.0 > visibleCanvasRect.width * 0.35 &&
              effectiveAxis == Axis.vertical);

      if (isCompactScreen && effectiveAxis == Axis.vertical) {
        effectiveAxis = Axis.horizontal;
        final swappedSize = Size(contextualBarSize.height, contextualBarSize.width);
        resolvedX = (visibleCanvasRect.center.dx - swappedSize.width / 2).clamp(
          visibleCanvasRect.left,
          math.max(visibleCanvasRect.left, visibleCanvasRect.right - swappedSize.width),
        );
        resolvedY = (paddedPrimary.center.dy < visibleCanvasRect.center.dy)
            ? visibleCanvasRect.bottom - swappedSize.height - 48.0
            : visibleCanvasRect.top;
        candidateRect = Rect.fromLTWH(resolvedX, resolvedY, swappedSize.width, swappedSize.height);
      } else {
        final pushRight = paddedPrimary.right - candidateRect.left;
        final pushLeft = candidateRect.right - paddedPrimary.left;
        final pushDown = paddedPrimary.bottom - candidateRect.top;
        final pushUp = candidateRect.bottom - paddedPrimary.top;

        final candidates = <Offset>[
          if (resolvedX + pushRight + candidateRect.width <= visibleCanvasRect.right)
            Offset(resolvedX + pushRight, resolvedY),
          if (resolvedX - pushLeft >= visibleCanvasRect.left)
            Offset(resolvedX - pushLeft, resolvedY),
          if (resolvedY + pushDown + candidateRect.height <= visibleCanvasRect.bottom)
            Offset(resolvedX, resolvedY + pushDown),
          if (resolvedY - pushUp >= visibleCanvasRect.top)
            Offset(resolvedX, resolvedY - pushUp),
        ];

        if (candidates.isNotEmpty) {
          candidates.sort((a, b) => (a - Offset(resolvedX, resolvedY))
              .distanceSquared
              .compareTo((b - Offset(resolvedX, resolvedY)).distanceSquared));
          resolvedX = candidates.first.dx;
          resolvedY = candidates.first.dy;
          candidateRect = Rect.fromLTWH(resolvedX, resolvedY, candidateRect.width, candidateRect.height);
        }
      }
    }

    // Anticolisão contra o ZoomHudPill no canto inferior direito
    final zoomHudRect = Rect.fromLTWH(
      _viewportSize.width - _rightSafeInset - 148.0,
      _viewportSize.height - 58.0,
      148.0,
      46.0,
    );
    if (zoomHudRect.overlaps(candidateRect)) {
      resolvedY = math.max(visibleCanvasRect.top, zoomHudRect.top - candidateRect.height - 10.0);
    }

    return ResolvedContextualBarPlacement(
      screenOffset: Offset(resolvedX, resolvedY),
      effectiveAxis: effectiveAxis,
      isHiddenOffscreen: false,
      openPopoversUpward: resolvedY > _viewportSize.height * 0.55,
      openPopoversLeftward: resolvedX > _viewportSize.width * 0.55,
    );
  }
}
