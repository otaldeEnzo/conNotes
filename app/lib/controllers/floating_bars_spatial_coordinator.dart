import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/bar_orientation.dart';
import '../widgets/moscaro_window_title_bar.dart';

/// Zonas magnéticas de ancoragem para as barras contextuais.
enum ContextualDockZone {
  pinned,
  leftRail,
  rightRail,
  bottomRail,
  floating,
}

/// Informações da pré-visualização fantasma para docking.
class ContextualSnapPreviewInfo {
  final ContextualDockZone zone;
  final Rect previewRect;
  final Axis axis;
  final double proximity;

  const ContextualSnapPreviewInfo({
    required this.zone,
    required this.previewRect,
    required this.axis,
    this.proximity = 1.0,
  });
}

/// Aura luminosa progressiva no trilho magnético durante o arraste de uma barra contextual.
class ContextualMagneticGlowInfo {
  final ContextualDockZone zone;
  final double proximity;
  final Offset barCenter;
  final Size barSize;
  final Rect visibleCanvasRect;

  const ContextualMagneticGlowInfo({
    required this.zone,
    required this.proximity,
    required this.barCenter,
    required this.barSize,
    required this.visibleCanvasRect,
  });
}

/// Resultado resolvido do posicionamento espacial de uma barra contextual.
class ResolvedContextualBarPlacement {
  final Offset screenOffset;
  final BarOrientation orientation;
  final bool isHiddenOffscreen;
  final bool openPopoversUpward;
  final bool openPopoversLeftward;

  Axis get effectiveAxis => orientation.axis;

  const ResolvedContextualBarPlacement({
    required this.screenOffset,
    required this.orientation,
    this.isHiddenOffscreen = false,
    required this.openPopoversUpward,
    required this.openPopoversLeftward,
  });
}

/// Motor central de logística espacial, trilhos magnéticos e resolução determinística de colisões entre barras.
class FloatingBarsSpatialCoordinator extends ChangeNotifier {
  static final FloatingBarsSpatialCoordinator instance = FloatingBarsSpatialCoordinator._();
  FloatingBarsSpatialCoordinator._();

  /// Retângulo atual ocupado em tela pelo conjunto em tempo real (ToolbarPill + Sub-Barra Ativa)
  Rect _primaryToolbarClusterRect = Rect.zero;
  Size _viewportSize = const Size(1280, 800);
  double _leftSafeInset = 12.0;
  double _rightSafeInset = 12.0;
  double _bottomSafeInset = 16.0;
  static double get topSafeInset =>
      MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar ? 64.0 : 98.0;
  static double get bottomSafeInset => instance._bottomSafeInset;

  // Memória de sessão por categoria ('text_card', 'pdf_card', 'media_card', 'stroke_selection')
  final Map<String, Offset?> _detachedNormalizedPositions = {};
  final Map<String, BarOrientation> _preferredOrientations = {};
  final Map<String, Axis> _preferredAxes = {};
  final Map<String, ContextualDockZone> _categoryDockZones = {};
  final Map<String, ContextualDockZone?> _categorySnapPreviews = {};
  final Map<String, Rect> _activeBarScreenRects = {};
  final Map<String, String> _activeBarOwners = {}; // categoryKey -> ownerCardId
  final Map<String, Rect> _activeDragTargetAABB = {};
  final Map<String, Map<Axis, Size>> _measuredBarSizes = {};
  final Map<String, Offset> _categoryGrabOffsets = {};
  final ValueNotifier<int> dragTransformVersion = ValueNotifier<int>(0);
  VoidCallback? onPersistentStateChanged;
  String? _activeDraggingCategory;
  ContextualSnapPreviewInfo? _activeSnapPreviewInfo;
  ContextualMagneticGlowInfo? _activeMagneticGlowInfo;
  String? _dragLockedBarCategory;
  Offset? _dragLockedBarRelativeOffset;

  /// Inicia o arraste do card hospedeiro: se a barra contextual estiver solta (`floating`)
  /// e próxima ao card (<= 140px), trava seu deslocamento relativo para acompanhá-lo 1:1.
  void beginOwnerCardDrag({
    required String categoryKey,
    required Rect cardScreenAABB,
    double proximityThreshold = 140.0,
  }) {
    _dragLockedBarCategory = null;
    _dragLockedBarRelativeOffset = null;
    if (getCategoryDockZone(categoryKey) != ContextualDockZone.floating) return;
    final barRect = _activeBarScreenRects[categoryKey];
    if (barRect == null) return;
    if (cardScreenAABB.inflate(proximityThreshold).overlaps(barRect)) {
      _dragLockedBarCategory = categoryKey;
      _dragLockedBarRelativeOffset = barRect.topLeft - cardScreenAABB.topLeft;
    }
  }

  /// Finaliza o arraste do card hospedeiro e persiste a nova posição relativa da barra próxima.
  void endOwnerCardDrag({
    required String categoryKey,
    required Rect finalCardScreenAABB,
  }) {
    if (_dragLockedBarCategory != categoryKey || _dragLockedBarRelativeOffset == null) {
      _dragLockedBarCategory = null;
      _dragLockedBarRelativeOffset = null;
      return;
    }
    final relOffset = _dragLockedBarRelativeOffset!;
    _dragLockedBarCategory = null;
    _dragLockedBarRelativeOffset = null;

    final visibleCanvasRect = Rect.fromLTRB(
      _leftSafeInset,
      topSafeInset,
      math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
      math.max(topSafeInset + 100, _viewportSize.height - _bottomSafeInset),
    );
    final effectiveAxis = getCategoryOrientation(categoryKey).axis;
    final effectiveBarSize = getBarSize(categoryKey, effectiveAxis);
    final usableW = math.max(1.0, visibleCanvasRect.width - effectiveBarSize.width);
    final usableH = math.max(1.0, visibleCanvasRect.height - effectiveBarSize.height);

    final finalBarX = (finalCardScreenAABB.left + relOffset.dx).clamp(
      visibleCanvasRect.left,
      math.max(visibleCanvasRect.left, visibleCanvasRect.right - effectiveBarSize.width),
    );
    final finalBarY = (finalCardScreenAABB.top + relOffset.dy).clamp(
      visibleCanvasRect.top,
      math.max(visibleCanvasRect.top, visibleCanvasRect.bottom - effectiveBarSize.height),
    );

    _detachedNormalizedPositions[categoryKey] = Offset(
      ((finalBarX - visibleCanvasRect.left) / usableW).clamp(0.0, 1.0),
      ((finalBarY - visibleCanvasRect.top) / usableH).clamp(0.0, 1.0),
    );
    notifyListeners();
    onPersistentStateChanged?.call();
  }

  Rect get primaryToolbarClusterRect => _primaryToolbarClusterRect;
  Size get viewportSize => _viewportSize;
  double get leftSafeInset => _leftSafeInset;
  double get rightSafeInset => _rightSafeInset;
  Rect? getBarScreenRect(String categoryKey) => _activeBarScreenRects[categoryKey];
  Offset? getCategoryGrabOffset(String categoryKey) => _categoryGrabOffsets[categoryKey];
  bool isCategoryDragging(String categoryKey) => _activeDraggingCategory == categoryKey;
  bool get isAnyCardDragging =>
      _activeDraggingCategory == 'card_format' ||
      _activeDraggingCategory == 'pdf_card' ||
      _activeDraggingCategory == 'media_card';

  bool isCategoryDetached(String categoryKey) =>
      _categoryDockZones[categoryKey] != null && _categoryDockZones[categoryKey] != ContextualDockZone.pinned;

  BarOrientation getCategoryOrientation(String categoryKey) =>
      _preferredOrientations[categoryKey] ??
      (_preferredAxes[categoryKey] != null
          ? BarOrientation.fromAxis(_preferredAxes[categoryKey]!)
          : BarOrientation.deg0);

  Axis getCategoryAxis(String categoryKey) => getCategoryOrientation(categoryKey).axis;

  ContextualDockZone getCategoryDockZone(String categoryKey) =>
      _categoryDockZones[categoryKey] ?? ContextualDockZone.pinned;

  ContextualDockZone? getCategorySnapPreview(String categoryKey) => _categorySnapPreviews[categoryKey];

  ContextualSnapPreviewInfo? get activeSnapPreviewInfo => _activeSnapPreviewInfo;
  ContextualMagneticGlowInfo? get activeMagneticGlowInfo => _activeMagneticGlowInfo;

  final Map<String, Alignment> _activeHostEdgeAlignments = {};

  /// Retorna a borda da barra voltada ao card hospedeiro (ex: Alignment.bottomCenter quando a barra está acima do card).
  Alignment? getHostEdgeAlignment(String? categoryKey) =>
      categoryKey != null ? _activeHostEdgeAlignments[categoryKey] : null;

  bool get hasActiveContextualBar => _activeBarScreenRects.isNotEmpty;

  /// Registra o tamanho exato do RenderBox medido pós-frame para máxima precisão de hit-testing e trilhos magnéticos
  void reportMeasuredBarSize(String categoryKey, Axis axis, Size size) {
    if (size.width <= 1.0 || size.height <= 1.0) return;
    final map = _measuredBarSizes.putIfAbsent(categoryKey, () => {});
    final oldSize = map[axis];
    if (oldSize == null ||
        (oldSize.width - size.width).abs() > 1.0 ||
        (oldSize.height - size.height).abs() > 1.0) {
      map[axis] = size;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (hasListeners) notifyListeners();
      });
    }
  }

  /// Retorna as dimensões realistas padronizadas para cada categoria de barra contextual em seu eixo
  Size getBarSize(String categoryKey, Axis axis) {
    final measured = _measuredBarSizes[categoryKey]?[axis];
    if (measured != null) return measured;
    switch (categoryKey) {
      case 'pdf_card':
        return axis == Axis.horizontal ? const Size(540, 44) : const Size(44, 520);
      case 'media_card':
        return axis == Axis.horizontal ? const Size(390, 44) : const Size(44, 460);
      case 'card_format':
        return axis == Axis.horizontal ? const Size(460, 44) : const Size(44, 480);
      case 'stroke_selection':
      default:
        return axis == Axis.horizontal ? const Size(260, 48) : const Size(48, 260);
    }
  }

  /// Retorna se o ponto de tela está sobre qualquer barra flutuante (Toolbar principal ou barras contextuais de cards/seleção).
  bool isPointOverAnyBar(Offset screenPoint) {
    if (_primaryToolbarClusterRect != Rect.zero &&
        _primaryToolbarClusterRect.inflate(18.0).contains(screenPoint)) {
      return true;
    }
    for (final rect in _activeBarScreenRects.values) {
      if (rect.inflate(36.0).contains(screenPoint)) {
        return true;
      }
    }
    return false;
  }

  void clearActiveBar(String categoryKey, {String? ownerCardId}) {
    if (ownerCardId != null && _activeBarOwners[categoryKey] != null && _activeBarOwners[categoryKey] != ownerCardId) {
      // Outro card da mesma categoria já assumiu a barra ativa
      return;
    }
    final hadActiveState = _activeBarOwners.containsKey(categoryKey) ||
        _activeBarScreenRects.containsKey(categoryKey) ||
        _categorySnapPreviews.containsKey(categoryKey) ||
        _activeDraggingCategory == categoryKey;
    if (!hadActiveState) {
      return;
    }
    _activeBarOwners.remove(categoryKey);
    _activeBarScreenRects.remove(categoryKey);
    _categorySnapPreviews.remove(categoryKey);
    _activeDragTargetAABB.remove(categoryKey);
    if (_activeDraggingCategory == categoryKey) {
      _activeDraggingCategory = null;
      if (_activeSnapPreviewInfo != null || _activeMagneticGlowInfo != null) {
        _activeSnapPreviewInfo = null;
        _activeMagneticGlowInfo = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (hasListeners) notifyListeners();
        });
      }
    }
  }

  void setDetachedPosition(String categoryKey, Offset normalizedPos) {
    _detachedNormalizedPositions[categoryKey] = normalizedPos;
    _categoryDockZones[categoryKey] = ContextualDockZone.floating;
    notifyListeners();
    onPersistentStateChanged?.call();
  }

  /// Inicializa o início de arrasto da barra contextual travando sua posição de tela original e o grabOffset 1:1
  void startCategoryDrag(
    String categoryKey,
    Offset initialScreenPos, {
    Offset? cursorGlobalPosition,
    Rect? targetElementScreenAABB,
  }) {
    _activeDraggingCategory = categoryKey;
    if (targetElementScreenAABB != null) {
      _activeDragTargetAABB[categoryKey] = targetElementScreenAABB;
    } else {
      _activeDragTargetAABB.remove(categoryKey);
    }

    if (cursorGlobalPosition != null) {
      _categoryGrabOffsets[categoryKey] = cursorGlobalPosition - initialScreenPos;
    } else {
      _categoryGrabOffsets[categoryKey] = Offset.zero;
    }

    final effectiveAxis = _preferredAxes[categoryKey] ?? Axis.horizontal;
    final barSize = getBarSize(categoryKey, effectiveAxis);
    final visibleCanvasRect = Rect.fromLTRB(
      _leftSafeInset,
      topSafeInset,
      math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
      math.max(topSafeInset + 100, _viewportSize.height - _bottomSafeInset),
    );
    final visibleW = math.max(1.0, visibleCanvasRect.width - barSize.width);
    final visibleH = math.max(1.0, visibleCanvasRect.height - barSize.height);

    final initX = (initialScreenPos.dx - visibleCanvasRect.left).clamp(0.0, visibleW);
    final initY = (initialScreenPos.dy - visibleCanvasRect.top).clamp(0.0, visibleH);
    _detachedNormalizedPositions[categoryKey] = Offset(initX / visibleW, initY / visibleH);
    _categoryDockZones[categoryKey] = ContextualDockZone.floating;
    _categorySnapPreviews[categoryKey] = null;
    _activeSnapPreviewInfo = null;
    _activeMagneticGlowInfo = null;
    notifyListeners();
    onPersistentStateChanged?.call();
  }

  /// Atualiza o arrasto livre da barra com detecção magnética contínua dos trilhos (Esquerda, Direita, Base).
  /// O posicionamento é computado diretamente a partir de cursorGlobalPosition - grabOffset para eliminar drift 1:1.
  void updateCategoryDragWithCursor(
    String categoryKey,
    Offset cursorGlobalPosition, [
    Size? barSize,
  ]) {
    _activeDraggingCategory = categoryKey;
    final currentAxis = _preferredAxes[categoryKey] ?? Axis.horizontal;
    final effectiveBarSize = barSize ?? getBarSize(categoryKey, currentAxis);
    final visibleCanvasRect = Rect.fromLTRB(
      _leftSafeInset,
      topSafeInset,
      math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
      math.max(topSafeInset + 100, _viewportSize.height - _bottomSafeInset),
    );
    final visibleW = math.max(1.0, visibleCanvasRect.width - effectiveBarSize.width);
    final visibleH = math.max(1.0, visibleCanvasRect.height - effectiveBarSize.height);

    final grabOffset = _categoryGrabOffsets[categoryKey] ?? Offset.zero;
    final targetScreenX = cursorGlobalPosition.dx - grabOffset.dx;
    final targetScreenY = cursorGlobalPosition.dy - grabOffset.dy;

    final clampedScreenX = targetScreenX.clamp(visibleCanvasRect.left, visibleCanvasRect.right - effectiveBarSize.width);
    final clampedScreenY = targetScreenY.clamp(visibleCanvasRect.top, visibleCanvasRect.bottom - effectiveBarSize.height);

    final newPxX = clampedScreenX - visibleCanvasRect.left;
    final newPxY = clampedScreenY - visibleCanvasRect.top;
    final newNorm = Offset(newPxX / visibleW, newPxY / visibleH);
    _detachedNormalizedPositions[categoryKey] = newNorm;
    _categoryDockZones[categoryKey] = ContextualDockZone.floating;

    // Detecção magnética EXCLUSIVA dos trilhos da tela (Left, Right, Bottom).
    // Conforme definido no Grill-Me, o retorno ao card é acionado exclusivamente via duplo clique no grip,
    // eliminando snaps acidentais enquanto o usuário arrasta sobre o card.
    ContextualDockZone? snapZone;
    ContextualSnapPreviewInfo? previewInfo;
    ContextualMagneticGlowInfo? glowInfo;
    const snapDistance = 90.0;
    const glowRadius = 150.0;

    // Distâncias efetivas da intenção do usuário (cursor e bordas da barra)
    final cursorX = cursorGlobalPosition.dx;
    final cursorY = cursorGlobalPosition.dy;

    // Trilho Esquerdo: Cursor próximo à borda esquerda OU barra encostando na margem esquerda
    final distCursorLeft = cursorX - visibleCanvasRect.left;
    final distBarLeft = clampedScreenX - visibleCanvasRect.left;
    final effectiveDistLeft = math.min(
      distCursorLeft < 0 ? 0.0 : distCursorLeft,
      distBarLeft < 0 ? 0.0 : distBarLeft,
    );

    // Trilho Direito: Cursor próximo à borda direita OU barra encostando na margem direita
    final distCursorRight = visibleCanvasRect.right - cursorX;
    final distBarRight = visibleCanvasRect.right - (clampedScreenX + effectiveBarSize.width);
    final effectiveDistRight = math.min(
      distCursorRight < 0 ? 0.0 : distCursorRight,
      distBarRight < 0 ? 0.0 : distBarRight,
    );

    // Trilho Inferior: Exclusivamente quando o CURSOR está próximo ao rodapé da tela
    // (impede falsos positivos com barras verticais compridas cujo fundo encosta no rodapé)
    final distCursorBottom = visibleCanvasRect.bottom - cursorY;
    final effectiveDistBottom = distCursorBottom < 0 ? 0.0 : distCursorBottom;

    final barCenter = Offset(
      clampedScreenX + effectiveBarSize.width / 2.0,
      clampedScreenY + effectiveBarSize.height / 2.0,
    );

    ContextualDockZone? closestGlowZone;
    double closestDist = double.infinity;
    if (effectiveDistLeft <= glowRadius && effectiveDistLeft < closestDist) {
      closestDist = effectiveDistLeft;
      closestGlowZone = ContextualDockZone.leftRail;
    }
    if (effectiveDistRight <= glowRadius && effectiveDistRight < closestDist) {
      closestDist = effectiveDistRight;
      closestGlowZone = ContextualDockZone.rightRail;
    }
    if (effectiveDistBottom <= glowRadius && effectiveDistBottom < closestDist) {
      closestDist = effectiveDistBottom;
      closestGlowZone = ContextualDockZone.bottomRail;
    }

    final double proximity = closestGlowZone != null
        ? (1.0 - (closestDist / glowRadius)).clamp(0.0, 1.0)
        : 0.0;

    if (closestGlowZone != null && proximity > 0.02) {
      glowInfo = ContextualMagneticGlowInfo(
        zone: closestGlowZone,
        proximity: proximity,
        barCenter: barCenter,
        barSize: effectiveBarSize,
        visibleCanvasRect: visibleCanvasRect,
      );
    }

    if (effectiveDistLeft <= snapDistance &&
        effectiveDistLeft <= effectiveDistRight &&
        (effectiveDistLeft <= effectiveDistBottom || distCursorBottom > snapDistance)) {
      // Trilho Esquerdo (Vertical)
      snapZone = ContextualDockZone.leftRail;
      final verticalBarSize = getBarSize(categoryKey, Axis.vertical);
      final usableH = math.max(1.0, visibleCanvasRect.height - verticalBarSize.height);
      final previewY = visibleCanvasRect.top + (newNorm.dy.clamp(0.0, 1.0) * usableH);
      final rawRect = Rect.fromLTWH(visibleCanvasRect.left, previewY, verticalBarSize.width, verticalBarSize.height);
      final adjustedRect = _resolveAntiCollision(
        candidateRect: rawRect,
        visibleCanvasRect: visibleCanvasRect,
        ignoreCategoryKey: categoryKey,
        isDragging: false,
      );
      previewInfo = ContextualSnapPreviewInfo(
        zone: snapZone,
        axis: Axis.vertical,
        previewRect: adjustedRect,
        proximity: proximity,
      );
    } else if (effectiveDistRight <= snapDistance &&
        effectiveDistRight <= effectiveDistLeft &&
        (effectiveDistRight <= effectiveDistBottom || distCursorBottom > snapDistance)) {
      // Trilho Direito (Vertical)
      snapZone = ContextualDockZone.rightRail;
      final verticalBarSize = getBarSize(categoryKey, Axis.vertical);
      final usableH = math.max(1.0, visibleCanvasRect.height - verticalBarSize.height);
      final previewY = visibleCanvasRect.top + (newNorm.dy.clamp(0.0, 1.0) * usableH);
      final rawRect = Rect.fromLTWH(
        visibleCanvasRect.right - verticalBarSize.width,
        previewY,
        verticalBarSize.width,
        verticalBarSize.height,
      );
      final adjustedRect = _resolveAntiCollision(
        candidateRect: rawRect,
        visibleCanvasRect: visibleCanvasRect,
        ignoreCategoryKey: categoryKey,
        isDragging: false,
      );
      previewInfo = ContextualSnapPreviewInfo(
        zone: snapZone,
        axis: Axis.vertical,
        previewRect: adjustedRect,
        proximity: proximity,
      );
    } else if (effectiveDistBottom <= snapDistance &&
        effectiveDistBottom <= effectiveDistLeft &&
        effectiveDistBottom <= effectiveDistRight) {
      // Trilho Inferior (Horizontal)
      snapZone = ContextualDockZone.bottomRail;
      final horizontalBarSize = getBarSize(categoryKey, Axis.horizontal);
      final usableW = math.max(1.0, visibleCanvasRect.width - horizontalBarSize.width);
      final previewX = visibleCanvasRect.left + (newNorm.dx.clamp(0.0, 1.0) * usableW);
      final rawRect = Rect.fromLTWH(
        previewX,
        visibleCanvasRect.bottom - horizontalBarSize.height,
        horizontalBarSize.width,
        horizontalBarSize.height,
      );
      final adjustedRect = _resolveAntiCollision(
        candidateRect: rawRect,
        visibleCanvasRect: visibleCanvasRect,
        ignoreCategoryKey: categoryKey,
        isDragging: false,
      );
      previewInfo = ContextualSnapPreviewInfo(
        zone: snapZone,
        axis: Axis.horizontal,
        previewRect: adjustedRect,
        proximity: proximity,
      );
    }

    _categorySnapPreviews[categoryKey] = snapZone;
    _activeSnapPreviewInfo = previewInfo;
    _activeMagneticGlowInfo = glowInfo;
    dragTransformVersion.value++;
  }

  /// Finaliza o arraste da barra contextual, ancorando no trilho magnético detectado ou mantendo livre.
  void endCategoryDrag(String categoryKey) {
    _activeDraggingCategory = null;
    _activeDragTargetAABB.remove(categoryKey);
    _categoryGrabOffsets.remove(categoryKey);
    final snapZone = _categorySnapPreviews[categoryKey];
    if (snapZone != null) {
      if (snapZone == ContextualDockZone.leftRail) {
        _categoryDockZones[categoryKey] = ContextualDockZone.leftRail;
        _preferredAxes[categoryKey] = Axis.vertical;
        if (getCategoryOrientation(categoryKey).isHorizontal) {
          _preferredOrientations[categoryKey] = BarOrientation.deg90;
        }
      } else if (snapZone == ContextualDockZone.rightRail) {
        _categoryDockZones[categoryKey] = ContextualDockZone.rightRail;
        _preferredAxes[categoryKey] = Axis.vertical;
        if (getCategoryOrientation(categoryKey).isHorizontal) {
          _preferredOrientations[categoryKey] = BarOrientation.deg90;
        }
      } else if (snapZone == ContextualDockZone.bottomRail) {
        _categoryDockZones[categoryKey] = ContextualDockZone.bottomRail;
        _preferredAxes[categoryKey] = Axis.horizontal;
        if (!getCategoryOrientation(categoryKey).isHorizontal) {
          _preferredOrientations[categoryKey] = BarOrientation.deg0;
        }
      } else if (snapZone == ContextualDockZone.pinned) {
        reattachCategory(categoryKey);
        return;
      }
    } else {
      _categoryDockZones[categoryKey] = ContextualDockZone.floating;
    }
    _categorySnapPreviews[categoryKey] = null;
    _activeSnapPreviewInfo = null;
    _activeMagneticGlowInfo = null;
    notifyListeners();
    onPersistentStateChanged?.call();
  }

  /// Alterna destaque/reancoragem da barra via duplo clique.
  void toggleCategoryDetach(String categoryKey, Offset currentScreenOffset) {
    final currentZone = getCategoryDockZone(categoryKey);
    if (currentZone == ContextualDockZone.pinned) {
      final visibleCanvasRect = Rect.fromLTRB(
        _leftSafeInset,
        topSafeInset,
        math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
        math.max(topSafeInset + 100, _viewportSize.height - _bottomSafeInset),
      );
      final axis = _preferredAxes[categoryKey] ?? Axis.horizontal;
      final size = getBarSize(categoryKey, axis);
      final usableW = math.max(1.0, visibleCanvasRect.width - size.width);
      final usableH = math.max(1.0, visibleCanvasRect.height - size.height);
      final normX = ((currentScreenOffset.dx - visibleCanvasRect.left) / usableW).clamp(0.0, 1.0);
      final normY = ((currentScreenOffset.dy - visibleCanvasRect.top) / usableH).clamp(0.0, 1.0);
      _detachedNormalizedPositions[categoryKey] = Offset(normX, normY);
      _categoryDockZones[categoryKey] = ContextualDockZone.floating;
      notifyListeners();
      onPersistentStateChanged?.call();
    } else {
      reattachCategory(categoryKey);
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
  void rotateCategory({
    required String categoryKey,
    required bool clockwise,
    Offset? gripCenter,
  }) {
    final currentOrientation = getCategoryOrientation(categoryKey);
    final currentZone = getCategoryDockZone(categoryKey);
    final BarOrientation nextOrientation;
    if (currentZone == ContextualDockZone.leftRail) {
      // Opção B no trilho vertical esquerdo: deg90 <-> deg0 <-> deg270
      // Sentido Horário (clockwise=true): deg0 -> deg90 -> deg270 -> deg0
      // Sentido Anti-Horário (clockwise=false): deg0 -> deg270 -> deg90 -> deg0
      if (clockwise) {
        switch (currentOrientation) {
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
        switch (currentOrientation) {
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
    } else if (currentZone == ContextualDockZone.rightRail) {
      // Opção B no trilho vertical direito: deg90 <-> deg180 <-> deg270
      // Rotação Horária (clockwise=true): deg180 -> deg90 -> deg270 -> deg180
      // Rotação Anti-Horária (clockwise=false): deg90 -> deg180 -> deg270 -> deg90
      if (clockwise) {
        switch (currentOrientation) {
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
        switch (currentOrientation) {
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
          ? currentOrientation.rotateClockwise()
          : currentOrientation.rotateCounterClockwise();
    }
    _preferredOrientations[categoryKey] = nextOrientation;
    _preferredAxes[categoryKey] = nextOrientation.axis;

    final visibleCanvasRect = Rect.fromLTRB(
      _leftSafeInset,
      topSafeInset,
      math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
      math.max(topSafeInset + 100, _viewportSize.height - _bottomSafeInset),
    );

    final oldSize = getBarSize(categoryKey, currentOrientation.axis);
    final newSize = getBarSize(categoryKey, nextOrientation.axis);

    final oldGripOffset = getGripOffsetForOrientation(currentOrientation, oldSize);
    final newGripOffset = getGripOffsetForOrientation(nextOrientation, newSize);

    // Determina a posição top-left atual na tela antes de rotacionar
    final norm = _detachedNormalizedPositions[categoryKey] ?? Offset.zero;
    final oldUsableW = math.max(1.0, visibleCanvasRect.width - oldSize.width);
    final oldUsableH = math.max(1.0, visibleCanvasRect.height - oldSize.height);

    double currentX;
    double currentY;
    switch (currentZone) {
      case ContextualDockZone.leftRail:
        if (currentOrientation.isHorizontal) {
          final vertThickness = oldSize.height;
          final horizGripX = getGripOffsetForOrientation(currentOrientation, oldSize).dx;
          currentX = visibleCanvasRect.left + (vertThickness / 2.0) - horizGripX;
        } else {
          currentX = visibleCanvasRect.left;
        }
        currentY = visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * oldUsableH);
        break;
      case ContextualDockZone.rightRail:
        if (currentOrientation.isHorizontal) {
          final vertThickness = oldSize.height;
          final horizGripX = getGripOffsetForOrientation(currentOrientation, oldSize).dx;
          currentX = (visibleCanvasRect.right - vertThickness / 2.0) - horizGripX;
        } else {
          currentX = visibleCanvasRect.right - oldSize.width;
        }
        currentY = visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * oldUsableH);
        break;
      case ContextualDockZone.bottomRail:
        currentX = visibleCanvasRect.left + (norm.dx.clamp(0.0, 1.0) * oldUsableW);
        currentY = visibleCanvasRect.bottom - oldSize.height;
        break;
      case ContextualDockZone.floating:
        currentX = visibleCanvasRect.left + (norm.dx.clamp(0.0, 1.0) * oldUsableW);
        currentY = visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * oldUsableH);
        break;
      case ContextualDockZone.pinned:
        if (_activeBarScreenRects.containsKey(categoryKey)) {
          final rect = _activeBarScreenRects[categoryKey]!;
          currentX = rect.left;
          currentY = rect.top;
        } else if (_activeDragTargetAABB.containsKey(categoryKey)) {
          final cardAABB = _activeDragTargetAABB[categoryKey]!;
          currentX = cardAABB.center.dx - (oldSize.width / 2.0);
          currentY = cardAABB.top - oldSize.height - 20.0;
        } else {
          currentX = visibleCanvasRect.left + (norm.dx.clamp(0.0, 1.0) * oldUsableW);
          currentY = visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * oldUsableH);
        }
        break;
    }

    // Centro efetivo do drag grip na tela
    final effectiveGripCenter = gripCenter ?? (Offset(currentX, currentY) + oldGripOffset);

    // Nova coordenada top-left mantendo o botão de drag milimetricamente no mesmo ponto
    final newTopLeft = effectiveGripCenter - newGripOffset;

    final newUsableW = math.max(1.0, visibleCanvasRect.width - newSize.width);
    final newUsableH = math.max(1.0, visibleCanvasRect.height - newSize.height);
    final clampedX = (newTopLeft.dx - visibleCanvasRect.left).clamp(0.0, newUsableW);
    final clampedY = (newTopLeft.dy - visibleCanvasRect.top).clamp(0.0, newUsableH);

    switch (currentZone) {
      case ContextualDockZone.bottomRail:
        _detachedNormalizedPositions[categoryKey] = Offset(clampedX / newUsableW, 1.0);
        _categoryDockZones[categoryKey] = ContextualDockZone.bottomRail;
        break;
      case ContextualDockZone.leftRail:
        _detachedNormalizedPositions[categoryKey] = Offset(0.0, clampedY / newUsableH);
        _categoryDockZones[categoryKey] = ContextualDockZone.leftRail;
        break;
      case ContextualDockZone.rightRail:
        _detachedNormalizedPositions[categoryKey] = Offset(1.0, clampedY / newUsableH);
        _categoryDockZones[categoryKey] = ContextualDockZone.rightRail;
        break;
      case ContextualDockZone.floating:
      case ContextualDockZone.pinned:
        _detachedNormalizedPositions[categoryKey] = Offset(clampedX / newUsableW, clampedY / newUsableH);
        _categoryDockZones[categoryKey] = ContextualDockZone.floating;
        break;
    }

    notifyListeners();
    onPersistentStateChanged?.call();
  }

  /// Sistema idêntico à Toolbar:
  /// 1 Clique: gira eixo entre Horizontal e Vertical rotacionando com o botão de drag como pivô invariante sob o cursor.
  /// Mantido para compatibilidade reversa.
  void toggleCategoryAxis(String categoryKey, {Offset? gripCenter}) {
    rotateCategory(categoryKey: categoryKey, clockwise: true, gripCenter: gripCenter);
  }

  /// 2 Cliques: reancora a barra diretamente ao elemento pai.
  void reattachCategory(String categoryKey) {
    _detachedNormalizedPositions.remove(categoryKey);
    _categoryDockZones[categoryKey] = ContextualDockZone.pinned;
    _preferredOrientations[categoryKey] = BarOrientation.deg0;
    _preferredAxes[categoryKey] = Axis.horizontal;
    _categorySnapPreviews[categoryKey] = null;
    _activeSnapPreviewInfo = null;
    _activeMagneticGlowInfo = null;
    _activeBarScreenRects.remove(categoryKey);
    notifyListeners();
    onPersistentStateChanged?.call();
  }

  /// 3 Cliques: restaura a barra à sua posição e orientação padrão.
  void resetCategory(String categoryKey) {
    reattachCategory(categoryKey);
  }

  /// Exporta o estado persistente (posição normalizada, trilho e orientação) das barras contextuais da nota atual.
  Map<String, dynamic> exportNoteBarStates() {
    final keys = <String>{
      ..._detachedNormalizedPositions.keys,
      ..._categoryDockZones.keys,
      ..._preferredOrientations.keys,
    };
    final result = <String, dynamic>{};
    for (final key in keys) {
      final zone = getCategoryDockZone(key);
      final orientation = getCategoryOrientation(key);
      final norm = _detachedNormalizedPositions[key];
      if (zone == ContextualDockZone.pinned &&
          orientation == BarOrientation.deg0 &&
          norm == null) {
        continue;
      }
      result[key] = <String, dynamic>{
        'dockZone': zone.name,
        'orientation': orientation.name,
        if (norm != null) 'normX': norm.dx,
        if (norm != null) 'normY': norm.dy,
      };
    }
    return result;
  }

  /// Restaura o estado persistente das barras contextuais ao abrir ou trocar de nota.
  void importNoteBarStates(Map<String, dynamic>? states, {bool notify = true}) {
    _detachedNormalizedPositions.clear();
    _preferredOrientations.clear();
    _preferredAxes.clear();
    _categoryDockZones.clear();
    _categorySnapPreviews.clear();
    _activeSnapPreviewInfo = null;
    _activeBarScreenRects.clear();

    if (states != null && states.isNotEmpty) {
      for (final entry in states.entries) {
        final raw = entry.value;
        if (raw is! Map) continue;
        final key = entry.key;

        final zoneName = raw['dockZone'] as String?;
        if (zoneName != null) {
          for (final z in ContextualDockZone.values) {
            if (z.name == zoneName) {
              _categoryDockZones[key] = z;
              break;
            }
          }
        }

        final orientName = raw['orientation'] as String?;
        if (orientName != null) {
          for (final o in BarOrientation.values) {
            if (o.name == orientName) {
              _preferredOrientations[key] = o;
              _preferredAxes[key] = o.axis;
              break;
            }
          }
        }

        final normX = (raw['normX'] as num?)?.toDouble();
        final normY = (raw['normY'] as num?)?.toDouble();
        if (normX != null && normY != null) {
          _detachedNormalizedPositions[key] = Offset(
            normX.clamp(0.0, 1.0),
            normY.clamp(0.0, 1.0),
          );
        }
      }
    }

    if (notify) {
      notifyListeners();
    }
  }

  void updateViewportAndPrimaryRect({
    required Size viewportSize,
    required Rect primaryClusterRect,
    required double leftSafeInset,
    required double rightSafeInset,
    double? bottomSafeInset,
  }) {
    final effectiveBottomSafe = bottomSafeInset ?? 16.0;
    final layoutChanged = _viewportSize != viewportSize ||
        _leftSafeInset != leftSafeInset ||
        _rightSafeInset != rightSafeInset ||
        _bottomSafeInset != effectiveBottomSafe;
    final clusterChanged = _primaryToolbarClusterRect != primaryClusterRect;

    bool needsNotify = layoutChanged;
    if (!needsNotify && clusterChanged && _activeBarScreenRects.isNotEmpty) {
      final expandedCluster = primaryClusterRect.inflate(120.0);
      final oldExpandedCluster = _primaryToolbarClusterRect.inflate(120.0);
      for (final barRect in _activeBarScreenRects.values) {
        if (expandedCluster.overlaps(barRect) || oldExpandedCluster.overlaps(barRect)) {
          needsNotify = true;
          break;
        }
      }
    }

    _viewportSize = viewportSize;
    _primaryToolbarClusterRect = primaryClusterRect;
    _leftSafeInset = leftSafeInset;
    _rightSafeInset = rightSafeInset;
    _bottomSafeInset = effectiveBottomSafe;
    if (needsNotify) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (hasListeners) notifyListeners();
      });
    }
  }

  /// Resolve a posição final na tela de qualquer Barra Contextual (Card ou Seleção de Traços),
  /// garantindo:
  /// 1. Trilhos Magnéticos (Left, Right, Bottom) ou Pinned com Sticky Viewport Clamping
  /// 2. Preservação na janela quando redimensionada
  /// 3. Anticolisão contra a Toolbar Principal + Sub-Barra
  ResolvedContextualBarPlacement resolveContextualBar({
    required String categoryKey,
    required Rect targetElementScreenAABB,
    required Size contextualBarSize,
    String? ownerCardId,
  }) {
    if (ownerCardId != null) {
      _activeBarOwners[categoryKey] = ownerCardId;
    }
    final dockZone = getCategoryDockZone(categoryKey);
    final isPinned = dockZone == ContextualDockZone.pinned;
    final BarOrientation effectiveOrientation = getCategoryOrientation(categoryKey);
    final Axis effectiveAxis = effectiveOrientation.axis;
    final effectiveBarSize = getBarSize(categoryKey, effectiveAxis);

    final visibleCanvasRect = Rect.fromLTRB(
      _leftSafeInset,
      topSafeInset,
      math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
      math.max(topSafeInset + 100, _viewportSize.height - _bottomSafeInset),
    );

    // 1. Se ancorada ao Card e o Card saiu 100% da área da janela, oculta suavemente
    final fullScreenRect = Rect.fromLTWH(0, 0, _viewportSize.width, _viewportSize.height);
    if (isPinned && !fullScreenRect.overlaps(targetElementScreenAABB)) {
      _activeBarScreenRects.remove(categoryKey);
      return ResolvedContextualBarPlacement(
        screenOffset: Offset.zero,
        orientation: effectiveOrientation,
        isHiddenOffscreen: true,
        openPopoversUpward: false,
        openPopoversLeftward: false,
      );
    }

    double desiredX;
    double desiredY;

    final usableW = math.max(1.0, visibleCanvasRect.width - effectiveBarSize.width);
    final usableH = math.max(1.0, visibleCanvasRect.height - effectiveBarSize.height);
    final norm = _detachedNormalizedPositions[categoryKey] ?? Offset.zero;

    switch (dockZone) {
      case ContextualDockZone.leftRail:
        if (effectiveAxis == Axis.horizontal) {
          final vertThickness = effectiveBarSize.height;
          final horizGripX = getGripOffsetForOrientation(effectiveOrientation, effectiveBarSize).dx;
          desiredX = visibleCanvasRect.left + (vertThickness / 2.0) - horizGripX;
        } else {
          desiredX = visibleCanvasRect.left;
        }
        desiredY = visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * usableH);
        break;

      case ContextualDockZone.rightRail:
        if (effectiveAxis == Axis.horizontal) {
          final vertThickness = effectiveBarSize.height;
          final horizGripX = getGripOffsetForOrientation(effectiveOrientation, effectiveBarSize).dx;
          desiredX = (visibleCanvasRect.right - vertThickness / 2.0) - horizGripX;
        } else {
          desiredX = visibleCanvasRect.right - effectiveBarSize.width;
        }
        desiredY = visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * usableH);
        break;

      case ContextualDockZone.bottomRail:
        desiredX = visibleCanvasRect.left + (norm.dx.clamp(0.0, 1.0) * usableW);
        desiredY = visibleCanvasRect.bottom - effectiveBarSize.height;
        break;

      case ContextualDockZone.floating:
        if (_dragLockedBarCategory == categoryKey && _dragLockedBarRelativeOffset != null) {
          desiredX = targetElementScreenAABB.left + _dragLockedBarRelativeOffset!.dx;
          desiredY = targetElementScreenAABB.top + _dragLockedBarRelativeOffset!.dy;
        } else {
          desiredX = visibleCanvasRect.left + (norm.dx.clamp(0.0, 1.0) * usableW);
          desiredY = visibleCanvasRect.top + (norm.dy.clamp(0.0, 1.0) * usableH);
        }
        break;

      case ContextualDockZone.pinned:
        const pinnedGap = 20.0;
        const minPinnedY = 46.0; // Margem de segurança logo abaixo da NoteTabBar
        if (effectiveAxis == Axis.horizontal) {
          desiredX = targetElementScreenAABB.center.dx - (effectiveBarSize.width / 2.0);
          final aboveCardY = targetElementScreenAABB.top - effectiveBarSize.height - pinnedGap;
          if (aboveCardY >= minPinnedY) {
            // Posiciona confortavelmente acima do card sem encostar nem sobrepor o cabeçalho
            desiredY = aboveCardY;
          } else if (targetElementScreenAABB.bottom + pinnedGap + effectiveBarSize.height <= visibleCanvasRect.bottom) {
            // Topo do card subiu além do topo da janela: posiciona confortavelmente ABAIXO do card (sem sobrepor)
            desiredY = targetElementScreenAABB.bottom + pinnedGap;
          } else {
            // Se o card for muito alto, ancora no topo seguro sem invadir a área do card
            desiredY = minPinnedY;
          }
        } else {
          desiredX = targetElementScreenAABB.left - effectiveBarSize.width - pinnedGap;
          desiredY = targetElementScreenAABB.top;
          if (desiredX < visibleCanvasRect.left) {
            desiredX = targetElementScreenAABB.right + pinnedGap;
          }
        }
        break;
    }

    final minY = isPinned ? 46.0 : visibleCanvasRect.top;
    double resolvedX = desiredX.clamp(
      visibleCanvasRect.left,
      math.max(visibleCanvasRect.left, visibleCanvasRect.right - effectiveBarSize.width),
    );
    double resolvedY = desiredY.clamp(
      minY,
      math.max(minY, visibleCanvasRect.bottom - effectiveBarSize.height),
    );

    Rect candidateRect = Rect.fromLTWH(resolvedX, resolvedY, effectiveBarSize.width, effectiveBarSize.height);

    candidateRect = _resolveAntiCollision(
      candidateRect: candidateRect,
      visibleCanvasRect: visibleCanvasRect,
      ignoreCategoryKey: categoryKey,
      isDragging: _activeDraggingCategory == categoryKey,
    );

    _activeBarScreenRects[categoryKey] = candidateRect;
    _activeHostEdgeAlignments[categoryKey] = effectiveOrientation.axis == Axis.horizontal
        ? (candidateRect.center.dy <= targetElementScreenAABB.center.dy
            ? Alignment.bottomCenter
            : Alignment.topCenter)
        : (candidateRect.center.dx <= targetElementScreenAABB.center.dx
            ? Alignment.centerRight
            : Alignment.centerLeft);

    return ResolvedContextualBarPlacement(
      screenOffset: candidateRect.topLeft,
      orientation: effectiveOrientation,
      isHiddenOffscreen: false,
      openPopoversUpward: dockZone == ContextualDockZone.bottomRail ||
          candidateRect.center.dy > visibleCanvasRect.center.dy,
      openPopoversLeftward: dockZone == ContextualDockZone.rightRail ||
          candidateRect.center.dx > visibleCanvasRect.center.dx,
    );
  }

  /// Resolve anticolisão contra Toolbar principal e outras barras ativas
  Rect _resolveAntiCollision({
    required Rect candidateRect,
    required Rect visibleCanvasRect,
    required String? ignoreCategoryKey,
    bool isDragging = false,
  }) {
    Rect curRect = candidateRect;

    Rect resolveAgainst(Rect obstacle) {
      if (!obstacle.overlaps(curRect)) return curRect;

      final double resolvedX = curRect.left;
      final double resolvedY = curRect.top;

      final pushRight = obstacle.right - curRect.left;
      final pushLeft = curRect.right - obstacle.left;
      final pushDown = obstacle.bottom - curRect.top;
      final pushUp = curRect.bottom - obstacle.top;

      final bool isLeftRail = (curRect.left - visibleCanvasRect.left).abs() <= 10.0;
      final bool isRightRail = (curRect.right - visibleCanvasRect.right).abs() <= 10.0;
      final bool isBottomRail = (curRect.bottom - visibleCanvasRect.bottom).abs() <= 10.0;

      final bool isVerticalRail = (isLeftRail || isRightRail) && (!isBottomRail || curRect.height >= curRect.width);
      final bool isHorizontalRail = isBottomRail && (!isLeftRail && !isRightRail || curRect.width > curRect.height);

      if (isVerticalRail) {
        // Trilhos verticais (leftRail, rightRail): prioriza ESTRITAMENTE o alinhamento colinear vertical (Y)
        final verticalCandidates = <Offset>[
          if (curRect.top + pushDown + curRect.height <= visibleCanvasRect.bottom)
            Offset(resolvedX, curRect.top + pushDown),
          if (curRect.top - pushUp >= visibleCanvasRect.top)
            Offset(resolvedX, curRect.top - pushUp),
        ];

        if (verticalCandidates.isNotEmpty) {
          verticalCandidates.sort((a, b) =>
              (a.dy - resolvedY).abs().compareTo((b.dy - resolvedY).abs()));
          final chosen = verticalCandidates.first;
          return Rect.fromLTWH(chosen.dx, chosen.dy, curRect.width, curRect.height);
        }

        // APENAS se NÃO houver espaço vertical em toda a aresta (trilho completamente saturado), permita empurrar para o lado
        final lateralCandidates = <Offset>[
          if (curRect.left + pushRight + curRect.width <= visibleCanvasRect.right)
            Offset(curRect.left + pushRight, resolvedY),
          if (curRect.left - pushLeft >= visibleCanvasRect.left)
            Offset(curRect.left - pushLeft, resolvedY),
        ];
        if (lateralCandidates.isNotEmpty) {
          lateralCandidates.sort((a, b) =>
              (a.dx - resolvedX).abs().compareTo((b.dx - resolvedX).abs()));
          final chosen = lateralCandidates.first;
          return Rect.fromLTWH(chosen.dx, chosen.dy, curRect.width, curRect.height);
        }
      } else if (isHorizontalRail) {
        // Trilhos horizontais (bottomRail): prioriza ESTRITAMENTE o alinhamento colinear horizontal (X)
        final horizontalCandidates = <Offset>[
          if (curRect.left + pushRight + curRect.width <= visibleCanvasRect.right)
            Offset(curRect.left + pushRight, resolvedY),
          if (curRect.left - pushLeft >= visibleCanvasRect.left)
            Offset(curRect.left - pushLeft, resolvedY),
        ];

        if (horizontalCandidates.isNotEmpty) {
          horizontalCandidates.sort((a, b) =>
              (a.dx - resolvedX).abs().compareTo((b.dx - resolvedX).abs()));
          final chosen = horizontalCandidates.first;
          return Rect.fromLTWH(chosen.dx, chosen.dy, curRect.width, curRect.height);
        }

        // APENAS se NÃO houver espaço horizontal em toda a aresta da base, permita empilhar acima (pushUp)
        if (curRect.top - pushUp >= visibleCanvasRect.top) {
          return Rect.fromLTWH(resolvedX, curRect.top - pushUp, curRect.width, curRect.height);
        }
      } else {
        // Modo flutuante / pinned: menor distância euclidiana normal
        final candidates = <Offset>[
          if (curRect.left + pushRight + curRect.width <= visibleCanvasRect.right)
            Offset(curRect.left + pushRight, resolvedY),
          if (curRect.left - pushLeft >= visibleCanvasRect.left)
            Offset(curRect.left - pushLeft, resolvedY),
          if (curRect.top + pushDown + curRect.height <= visibleCanvasRect.bottom)
            Offset(resolvedX, curRect.top + pushDown),
          if (curRect.top - pushUp >= visibleCanvasRect.top)
            Offset(resolvedX, curRect.top - pushUp),
        ];

        if (candidates.isNotEmpty) {
          candidates.sort((a, b) => (a - Offset(resolvedX, resolvedY))
              .distanceSquared
              .compareTo((b - Offset(resolvedX, resolvedY)).distanceSquared));
          final chosen = candidates.first;
          return Rect.fromLTWH(chosen.dx, chosen.dy, curRect.width, curRect.height);
        }
      }

      return curRect;
    }

    int pass = 0;
    bool moved = true;
    while (moved && pass < 3) {
      moved = false;
      pass++;

      // 1. Anticolisão contra a Toolbar Principal + Sub-Barra (_primaryToolbarClusterRect)
      final paddedPrimary = _primaryToolbarClusterRect.inflate(10.0);
      if (!isDragging && _primaryToolbarClusterRect != Rect.zero && paddedPrimary.overlaps(curRect)) {
        final next = resolveAgainst(paddedPrimary);
        if (next != curRect) {
          curRect = next;
          moved = true;
        }
      }

      // 2. Anticolisão contra outras barras contextuais ativas em _activeBarScreenRects
      for (final entry in _activeBarScreenRects.entries) {
        if (entry.key == ignoreCategoryKey) continue;
        final otherRect = entry.value.inflate(8.0);
        if (otherRect.overlaps(curRect)) {
          final next = resolveAgainst(otherRect);
          if (next != curRect) {
            curRect = next;
            moved = true;
          }
        }
      }
    }

    return curRect;
  }
}
