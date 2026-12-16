import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import '../services/diagnostics_override_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import 'moscaro_morph_container.dart';
import '../theme/moscaro_theme_controller.dart';
import '../models/canvas_card_model.dart';
import '../models/graph_models.dart';
import '../models/table_models.dart';
import 'graph/graph_card_widget.dart';
import 'table/table_card_widget.dart';
import 'graph/graph_equations_panel.dart';
import 'card_format_floating_pill.dart';
import 'canvas_card_media_view.dart';
import 'media_card_floating_pill.dart';
import 'media_lightbox_modal.dart';
import 'markdown_latex_block_view.dart';
import 'svg_icon.dart';
import 'card_resizable_frame.dart';
import '../services/cards_telemetry_controller.dart';
import 'infinite_hit_test_stack.dart';
import 'ink_models.dart';
import 'card_processing_view.dart';
import 'card_streaming_preview_view.dart';
import 'canvas_card_pdf_view.dart';
import 'pdf_corner_resize_handle.dart';
import 'pdf_card_floating_pill.dart';
import 'pdf_toc_sidebar_drawer.dart';
import 'pdf_delete_confirm_dialog.dart';
import '../services/pdf_search_engine.dart';
import '../controllers/pdf_family_live_preview_controller.dart';
import '../controllers/canvas_selection_controller.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../controllers/floating_toolbar_dock_controller.dart';

/// Widget Completo do Card no Canvas Infinito (100% Moscaro Glass + Regiões Dinâmicas de Redimensionamento).
class CanvasCardWidget extends StatefulWidget {
  static final Map<String, double> actualHeights = {};

  final CanvasCardModel card;
  final bool isSelected;
  final double zoomScale;
  final ValueNotifier<double>? zoomNotifier;
  final ValueNotifier<Offset>? panNotifier;
  final ValueChanged<CanvasCardModel> onUpdateCard;
  final ValueChanged<String> onSelectCard;
  final ValueChanged<String> onDeleteCard;
  final ValueChanged<CanvasCardModel> onDuplicateCard;
  final ValueChanged<CanvasCardModel>? onAddCard;
  final List<CanvasCardModel>? allCards;
  final double gridSpacing;
  final VoidCallback? onSolveWithAi;
  final ValueChanged<CanvasCardModel>? onSolveCardWithAi;
  final ValueChanged<String>? onAskAiText;
  final VoidCallback? onExtractLatex;
  final List<InkStroke> Function(Set<String> ids)? getAttachedStrokes;
  final bool isPrimarySelected;
  final String activeTool;
  final void Function(List<InkStroke> finalStrokes, String cardId)? onSyncCardStrokes;
  final void Function(String masterCardId, int pageNumber, String? text, [CanvasCardModel? sourceCard])? onJumpToPdfSource;
  final ValueChanged<bool>? onHoverGraphPlotAreaChanged;
  final void Function(CanvasCardModel card, double? rawX, double? rawY)?
      onDragPositionPreview;
  final Offset Function()? getCanvasOrigin;

  const CanvasCardWidget({
    super.key,
    required this.card,
    required this.isSelected,
    this.isPrimarySelected = true,
    this.zoomScale = 1.0,
    this.zoomNotifier,
    this.panNotifier,
    required this.onUpdateCard,
    required this.onSelectCard,
    required this.onDeleteCard,
    required this.onDuplicateCard,
    this.onAddCard,
    this.allCards,
    this.gridSpacing = 28.0,
    this.onSolveWithAi,
    this.onSolveCardWithAi,
    this.onAskAiText,
    this.onExtractLatex,
    this.getAttachedStrokes,
    this.activeTool = 'pen',
    this.onSyncCardStrokes,
    this.onJumpToPdfSource,
    this.onHoverGraphPlotAreaChanged,
    this.onDragPositionPreview,
    this.getCanvasOrigin,
  });

  @override
  State<CanvasCardWidget> createState() => _CanvasCardWidgetState();
}

class _CanvasCardWidgetState extends State<CanvasCardWidget> {
  double get _currentZoom {
    final z = widget.zoomNotifier?.value ?? widget.zoomScale;
    return z > 0 ? z : 1.0;
  }

  Offset? _dragStartPos;
  Offset? _currentMouseGlobalPos;
  Offset? _grabOffset;
  double? _initialCardX;
  double? _initialCardY;
  bool _isEditingTitle = false;
  bool _isEditingBlock = false;
  bool _isResizing = false;
  Timer? _resizeMeasureDebounceTimer;
  double? _elasticEditingHeight;
  bool _isPdfCropActive = false;
  bool _isPdfTocOpen = false;
  late TextEditingController _titleController;
  final FocusNode _titleFocusNode = FocusNode();
  final GlobalKey<MarkdownLatexBlockViewState> _blockViewKey = GlobalKey<MarkdownLatexBlockViewState>();
  static final _fallbackZoomNotifier = ValueNotifier<double>(1.0);
  CardActiveTextStyles _activeStyles = const CardActiveTextStyles();
  bool get _shouldShowFloatingPill =>
      widget.card.cardType != CardType.graph &&
      widget.isPrimarySelected &&
      !widget.card.isProcessing &&
      widget.isSelected &&
      !widget.card.isCollapsed;

  final ValueNotifier<Offset> _dragOffsetNotifier = ValueNotifier<Offset>(Offset.zero);
  final ValueNotifier<double?> _measuredMinHeightNotifier = ValueNotifier<double?>(null);
  Offset? _lastOverlayPan;
  double? _lastOverlayZoom;
  bool _measureCallbackScheduled = false;
  double? _lastRequestedMeasureWidth;
  String? _lastRequestedMeasureContent;
  double? _lastRequestedMeasureFontSize;
  String? _lastRequestedMeasureFontFamily;
  late final ValueNotifier<double> _dragRotationNotifier = ValueNotifier<double>(widget.card.rotation);
  late final ValueNotifier<bool> _showFloatingPillNotifier = ValueNotifier<bool>(_shouldShowFloatingPill);
  final OverlayPortalController _floatingBarPortalController = OverlayPortalController();
  late final PdfSearchEngine _pdfSearchEngine = PdfSearchEngine(
    onNavigateToPage: _onPdfPageJump,
  );

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.card.title);
    _measuredMinHeightNotifier.value = widget.card.measuredContentMinHeight;
    _pdfSearchEngine.onNavigateToPage ??= _onPdfPageJump;
    if (_shouldShowFloatingPill) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _shouldShowFloatingPill && !_floatingBarPortalController.isShowing) {
          _floatingBarPortalController.show();
        }
      });
    }
    if (widget.card.cardType == CardType.textLatex) {
      _scheduleContentMeasurement(forWidth: widget.card.width, followUpFrame: true);
    }
  }

  RenderBox? _findBlocksColumnRenderBox() {
    final root = _blockViewKey.currentContext?.findRenderObject();
    if (root == null) return null;

    RenderObject? viewport;
    void findViewport(RenderObject node) {
      if (viewport != null) return;
      if (node is RenderAbstractViewport) {
        viewport = node;
        return;
      }
      node.visitChildren(findViewport);
    }
    findViewport(root);
    if (viewport == null) return null;

    RenderFlex? columnFlex;
    void findOuterColumn(RenderObject node) {
      if (columnFlex != null) return;
      if (node is RenderFlex && node.direction == Axis.vertical) {
        columnFlex = node;
        return;
      }
      node.visitChildren(findOuterColumn);
    }
    viewport!.visitChildren(findOuterColumn);
    return columnFlex;
  }

  void _scheduleContentMeasurement({required double forWidth, bool followUpFrame = false}) {
    if (_measureCallbackScheduled) return;
    if (widget.card.cardType != CardType.textLatex ||
        widget.card.isCollapsed ||
        widget.card.isProcessing) {
      return;
    }
    if (widget.card.content.trim().isEmpty && !widget.card.content.contains('\n---\n') && !_isEditingBlock) {
      return;
    }

    _measureCallbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureCallbackScheduled = false;
      if (!mounted ||
          widget.card.cardType != CardType.textLatex ||
          widget.card.isCollapsed ||
          widget.card.isProcessing) {
        return;
      }

      final columnBox = _findBlocksColumnRenderBox();
      if (columnBox == null || !columnBox.hasSize) return;

      final innerColumnHeight = columnBox.size.height;
      if (innerColumnHeight <= 0.0 || !innerColumnHeight.isFinite) return;

      // 36px cabeçalho + 16px padding vertical (8px topo + 8px base) + 4px bordas superior/inferior = 56px
      final measuredTotal = math.max(88.0, innerColumnHeight + 56.0);
      final measuredCardWidth = (columnBox.size.width + 31.0).clamp(160.0, 2400.0);
      final effectiveWidth = (measuredCardWidth - forWidth).abs() <= 6.0 ? forWidth : measuredCardWidth;

      final prevMeasured = widget.card.measuredContentMinHeight;
      widget.card.measuredContentMinHeight = measuredTotal;
      widget.card.measuredForWidth = effectiveWidth;
      widget.card.measuredForContent = widget.card.content;
      CanvasCardWidget.actualHeights[widget.card.id] = measuredTotal;

      final hasManualGap = widget.card.hasManualSizeOverride ||
          (!widget.card.isAutoFitHeight && widget.card.height > measuredTotal + 10.0);
      final isHugContent = widget.card.isAutoFitHeight || !hasManualGap;
      // Durante edição de bloco, o card expande elásticamente se o conteúdo/código crescer
      final targetHeight = _isEditingBlock
          ? math.max(widget.card.height, measuredTotal)
          : (isHugContent ? measuredTotal : math.max(widget.card.height, measuredTotal));
      final shouldSyncCardHeight = !_isResizing &&
          (effectiveWidth - widget.card.width).abs() <= 2.0 &&
          (widget.card.height - targetHeight).abs() > 2.0;

      if (shouldSyncCardHeight) {
        widget.card.height = targetHeight;
        widget.onUpdateCard(widget.card.copyWith(
          height: targetHeight,
          hasManualSizeOverride: hasManualGap && !isHugContent,
          isAutoFitHeight: isHugContent,
        ));
      }

      if (prevMeasured == null || (prevMeasured - measuredTotal).abs() > 0.5 || shouldSyncCardHeight) {
        _measuredMinHeightNotifier.value = measuredTotal;
      }

      if (followUpFrame && (prevMeasured == null || (prevMeasured - measuredTotal).abs() > 2.0)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _scheduleContentMeasurement(forWidth: widget.card.width, followUpFrame: false);
          }
        });
      }
    });
  }

  void _onPdfPageJump(int newPage) {
    if (widget.card.currentPdfPage != newPage) {
      final updated = widget.card.copyWith(currentPdfPage: newPage);
      final newMinH = updated.calculateMinHeight();
      widget.onUpdateCard(updated.copyWith(height: newMinH));
    }
  }

  List<int> _getPdfActivePages() {
    final total = widget.card.totalPdfPages;
    final excluded = widget.card.excludedPageIndices.toSet();
    final active = <int>[];
    for (int i = 1; i <= total; i++) {
      if (!excluded.contains(i)) {
        active.add(i);
      }
    }
    return active;
  }

  void _handleDetachCurrentPage() {
    final pageNum = widget.card.currentPdfPage;
    final ratio = (widget.card.originalAspectRatio != null && widget.card.originalAspectRatio! > 0)
        ? widget.card.originalAspectRatio!
        : (1.0 / 1.4142);
    final pageHeight = widget.card.width / ratio;
    final pageStrokes = widget.card.getStrokesForPage(pageNum);

    final cleanBaseTitle = widget.card.title.replaceAll(RegExp(r'\s*\((Pág|Pag)\.?\s*\d+\)', caseSensitive: false), '').trim();
    final detachedTitle = cleanBaseTitle.isNotEmpty ? cleanBaseTitle : 'Documento PDF';

    final detachedCard = CanvasCardModel(
      id: 'pdf_page_${widget.card.id}_p${pageNum}_${DateTime.now().millisecondsSinceEpoch}',
      cardType: CardType.pdf,
      title: detachedTitle,
      x: widget.card.x + widget.card.width + 40.0,
      y: widget.card.y,
      width: widget.card.width,
      height: pageHeight,
      pdfPath: widget.card.pdfPath,
      pdfDisplayMode: PdfDisplayMode.singlePage,
      currentPdfPage: pageNum,
      totalPdfPages: widget.card.totalPdfPages,
      originalAspectRatio: widget.card.originalAspectRatio,
      invertLuminance: widget.card.invertLuminance,
      isPdfLocked: false,
      isDetached: true,
      sourceMasterCardId: widget.card.id,
      pageAttachedStrokeIds: <int, List<String>>{pageNum: List<String>.from(pageStrokes)},
      attachedStrokeIds: List<String>.from(pageStrokes),
    );

    widget.onDuplicateCard(detachedCard);

    final newExcluded = List<int>.from(widget.card.excludedPageIndices);
    if (!newExcluded.contains(pageNum)) {
      newExcluded.add(pageNum);
    }

    final newStrokesMap = Map<int, List<String>>.from(widget.card.pageAttachedStrokeIds)
      ..remove(pageNum);

    final remainingActive = [
      for (int i = 1; i <= widget.card.totalPdfPages; i++)
        if (!newExcluded.contains(i)) i
    ];

    final nextActivePage = remainingActive.contains(widget.card.currentPdfPage)
        ? widget.card.currentPdfPage
        : (remainingActive.isNotEmpty ? remainingActive.first : 1);

    final updatedMasterCard = widget.card.copyWith(
      excludedPageIndices: newExcluded,
      pageAttachedStrokeIds: newStrokesMap,
      currentPdfPage: nextActivePage,
    );

    final newMinHeight = updatedMasterCard.calculateMinHeight();
    widget.onUpdateCard(updatedMasterCard.copyWith(height: newMinHeight));
  }

  void _handleReattachPage(int pageNumber) {
    final newExcluded = List<int>.from(widget.card.excludedPageIndices)..remove(pageNumber);
    final updatedMaster = widget.card.copyWith(
      excludedPageIndices: newExcluded,
      currentPdfPage: pageNumber,
    );
    final newMinHeight = updatedMaster.calculateMinHeight();
    widget.onUpdateCard(updatedMaster.copyWith(height: newMinHeight));

    if (widget.allCards != null) {
      for (final c in widget.allCards!) {
        if (c.cardType == CardType.pdf &&
            (c.sourceMasterCardId == widget.card.id || c.id.startsWith('pdf_page_${widget.card.id}_p$pageNumber')) &&
            c.currentPdfPage == pageNumber) {
          widget.onDeleteCard(c.id);
          break;
        }
      }
    }
  }

  void _handleReattachToMaster() {
    final masterId = widget.card.sourceMasterCardId;
    if (masterId == null) return;

    if (widget.allCards != null) {
      final matches = widget.allCards!.where((c) => c.id == masterId);
      if (matches.isNotEmpty) {
        final master = matches.first;
        final newExcluded = List<int>.from(master.excludedPageIndices)
          ..remove(widget.card.currentPdfPage);
        final updatedMaster = master.copyWith(
          excludedPageIndices: newExcluded,
          currentPdfPage: widget.card.currentPdfPage,
        );
        final newMinHeight = updatedMaster.calculateMinHeight();
        widget.onUpdateCard(updatedMaster.copyWith(height: newMinHeight));
      }
    }
    widget.onDeleteCard(widget.card.id);
  }

  Future<void> _handleDeletePdfCard() async {
    final isMaster = widget.card.sourceMasterCardId == null;
    if (isMaster && widget.allCards != null) {
      final familyMembers = widget.allCards!.where((c) =>
          c.cardType == CardType.pdf &&
          (c.id == widget.card.id || c.sourceMasterCardId == widget.card.id)).toList();

      if (familyMembers.length > 1) {
        final choice = await PdfDeleteConfirmDialog.show(
          context,
          pageNumber: widget.card.currentPdfPage,
          totalPages: widget.card.totalPdfPages,
        );

        if (choice == null || choice == PdfDeleteChoice.cancel) {
          return;
        }

        if (choice == PdfDeleteChoice.deleteAllPages) {
          for (final member in familyMembers) {
            widget.onDeleteCard(member.id);
          }
          return;
        }

        if (choice == PdfDeleteChoice.deleteCurrentPageOnly) {
          final remaining = familyMembers.where((c) => c.id != widget.card.id).toList();
          if (remaining.isNotEmpty) {
            remaining.sort((a, b) => a.currentPdfPage.compareTo(b.currentPdfPage));
            final newMaster = remaining.first;
            final updatedNewMaster = newMaster.copyWith(
              sourceMasterCardId: null,
            );
            widget.onUpdateCard(updatedNewMaster);

            for (final other in remaining.skip(1)) {
              widget.onUpdateCard(other.copyWith(sourceMasterCardId: newMaster.id));
            }
          }
          widget.onDeleteCard(widget.card.id);
          return;
        }
      }
    }

    widget.onDeleteCard(widget.card.id);
  }

  @override
  void didUpdateWidget(CanvasCardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.card.title != widget.card.title && !_isEditingTitle) {
      _titleController.text = widget.card.title;
    }
    final shouldShow = _shouldShowFloatingPill;
    if (shouldShow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _shouldShowFloatingPill) setState(() {});
      });
    }
    if (_showFloatingPillNotifier.value != shouldShow) {
      _showFloatingPillNotifier.value = shouldShow;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_shouldShowFloatingPill) {
          if (!_floatingBarPortalController.isShowing) {
            _floatingBarPortalController.show();
          }
        } else {
          if (_floatingBarPortalController.isShowing) {
            _floatingBarPortalController.hide();
          }
          _isEditingBlock = false;
          final categoryKey = widget.card.cardType == CardType.pdf
              ? 'pdf_card'
              : (widget.card.cardType == CardType.media ? 'media_card' : 'card_format');
          FloatingBarsSpatialCoordinator.instance.clearActiveBar(categoryKey, ownerCardId: widget.card.id);
        }
      });
    }
    if (oldWidget.card.rotation != widget.card.rotation) {
      _dragRotationNotifier.value = widget.card.rotation;
    }
    if (widget.card.cardType == CardType.textLatex &&
        (oldWidget.card.content != widget.card.content ||
            oldWidget.card.width != widget.card.width ||
            oldWidget.card.fontSize != widget.card.fontSize ||
            oldWidget.card.fontFamily != widget.card.fontFamily ||
            oldWidget.card.isCollapsed != widget.card.isCollapsed ||
            oldWidget.card.isProcessing != widget.card.isProcessing)) {
      _scheduleContentMeasurement(
        forWidth: widget.card.width,
        followUpFrame: oldWidget.card.content != widget.card.content,
      );
    }
    if (_dragStartPos != null) {
      if (oldWidget.panNotifier != widget.panNotifier) {
        oldWidget.panNotifier?.removeListener(_onCanvasTransformDuringDrag);
        widget.panNotifier?.addListener(_onCanvasTransformDuringDrag);
      }
      if (oldWidget.zoomNotifier != widget.zoomNotifier) {
        oldWidget.zoomNotifier?.removeListener(_onCanvasTransformDuringDrag);
        widget.zoomNotifier?.addListener(_onCanvasTransformDuringDrag);
      }
    }
  }

  @override
  void dispose() {
    if (_floatingBarPortalController.isShowing) {
      _floatingBarPortalController.hide();
    }
    _showFloatingPillNotifier.dispose();
    if (widget.isSelected) {
      final categoryKey = widget.card.cardType == CardType.pdf
          ? 'pdf_card'
          : (widget.card.cardType == CardType.media ? 'media_card' : 'card_format');
      FloatingBarsSpatialCoordinator.instance.clearActiveBar(categoryKey, ownerCardId: widget.card.id);
    }
    widget.panNotifier?.removeListener(_onCanvasTransformDuringDrag);
    widget.zoomNotifier?.removeListener(_onCanvasTransformDuringDrag);
    CanvasCardWidget.actualHeights.remove(widget.card.id);
    _titleController.dispose();
    _titleFocusNode.dispose();
    _resizeMeasureDebounceTimer?.cancel();
    _dragOffsetNotifier.dispose();
    _measuredMinHeightNotifier.dispose();
    _dragRotationNotifier.dispose();
    _pdfSearchEngine.dispose();
    super.dispose();
  }

  void _submitTitle() {
    globalIsEditingText = false;
    final clean = _titleController.text.trim();
    final defaultTitle = widget.card.cardType == CardType.pdf
        ? 'Documento PDF'
        : (widget.card.cardType == CardType.graph ? 'Gráfico STEM' : 'Card STEM');
    widget.onUpdateCard(widget.card.copyWith(title: clean.isNotEmpty ? clean : defaultTitle));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() => _isEditingTitle = false);
      }
    });
  }

  static final RegExp _pdfPageSuffixRegex =
      RegExp(r'\s*\((Pág|Pag)\.?\s*\d+\)', caseSensitive: false);

  String get _displayPdfTitle {
    final raw = widget.card.title.isNotEmpty ? widget.card.title : 'Documento PDF';
    final cleaned = raw.replaceAll(_pdfPageSuffixRegex, '').trim();
    return cleaned.isNotEmpty ? cleaned : raw;
  }

  Offset? _currentDelta;

  int? _activeDragPointerId;
  bool _dragFlushScheduled = false;
  Listenable? _cachedOverlayStructuralListenable;
  Listenable? _cachedOverlayTransformListenable;
  ValueNotifier<double>? _cachedTransformZoom;
  ValueNotifier<Offset>? _cachedTransformPan;

  Listenable get _overlayStructuralListenable =>
      _cachedOverlayStructuralListenable ??= Listenable.merge([
        _showFloatingPillNotifier,
        FloatingBarsSpatialCoordinator.instance,
        FloatingToolbarDockController.instance,
      ]);

  Listenable get _overlayTransformListenable {
    if (_cachedOverlayTransformListenable == null ||
        _cachedTransformZoom != widget.zoomNotifier ||
        _cachedTransformPan != widget.panNotifier) {
      _cachedTransformZoom = widget.zoomNotifier;
      _cachedTransformPan = widget.panNotifier;
      _cachedOverlayTransformListenable = Listenable.merge([
        _dragOffsetNotifier,
        FloatingBarsSpatialCoordinator.instance.dragTransformVersion,
        if (widget.zoomNotifier != null) widget.zoomNotifier!,
        if (widget.panNotifier != null) widget.panNotifier!,
      ]);
    }
    return _cachedOverlayTransformListenable!;
  }

  String get _cardBarCategoryKey => widget.card.cardType == CardType.pdf
      ? 'pdf_card'
      : (widget.card.cardType == CardType.media ? 'media_card' : 'card_format');

  Rect _computeCardScreenAABB(double cardX, double cardY) {
    final pan = widget.panNotifier?.value ?? Offset.zero;
    final zoom = _currentZoom;
    final h = CanvasCardWidget.actualHeights[widget.card.id] ?? widget.card.height;
    return Rect.fromLTWH(
      cardX * zoom + pan.dx,
      cardY * zoom + pan.dy,
      widget.card.width * zoom,
      h * zoom,
    );
  }

  bool get _isInBulkSelection {
    final sel = CanvasSelectionController.instance.state;
    return sel.hasSelection &&
        sel.selectedCardIds.contains(widget.card.id) &&
        (sel.selectedCardIds.length + sel.selectedStrokeIds.length) > 1;
  }

  void _startDragAt(Offset globalPosition) {
    if (_isEditingTitle || _isInBulkSelection) return;
    widget.onSelectCard(widget.card.id);
    if (widget.card.isPinned) return;

    final pan = widget.panNotifier?.value ?? Offset.zero;
    final zoom = _currentZoom;
    final startCanvasPoint = (globalPosition - pan) / zoom;
    _dragStartPos = globalPosition;
    _currentMouseGlobalPos = globalPosition;
    _initialCardX = widget.card.x;
    _initialCardY = widget.card.y;
    _grabOffset = startCanvasPoint - Offset(widget.card.x, widget.card.y);
    _dragOffsetNotifier.value = Offset.zero;
    _currentDelta = Offset.zero;

    // Se a barra contextual do card estiver próxima (floating), trava sua posição relativa ao card
    FloatingBarsSpatialCoordinator.instance.beginOwnerCardDrag(
      categoryKey: _cardBarCategoryKey,
      cardScreenAABB: _computeCardScreenAABB(widget.card.x, widget.card.y),
    );

    CardsTelemetryController.instance.startCardDrag(cardId: widget.card.id);
    widget.panNotifier?.addListener(_onCanvasTransformDuringDrag);
    widget.zoomNotifier?.addListener(_onCanvasTransformDuringDrag);

    if (widget.card.cardType == CardType.pdf) {
      final familyId = widget.card.sourceMasterCardId ?? widget.card.id;
      PdfFamilyLivePreviewController.instance.beginInteraction(familyId);
    }
  }

  void _scheduleCardDragFlush() {
    if (_dragFlushScheduled) return;
    _dragFlushScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _dragFlushScheduled = false;
      if (!mounted || _dragStartPos == null) return;
      _updateCardDragPosition();
      if (_initialCardX != null && _initialCardY != null && _currentDelta != null) {
        widget.onDragPositionPreview?.call(
          widget.card,
          _initialCardX! + _currentDelta!.dx,
          _initialCardY! + _currentDelta!.dy,
        );
      }
    });
  }

  void _updateDragAt(Offset globalPosition) {
    if (_isEditingTitle || widget.card.isPinned || _dragStartPos == null) return;
    _currentMouseGlobalPos = globalPosition;
    _scheduleCardDragFlush();
  }

  void _onHeaderPointerDown(PointerDownEvent event) {
    if (_isInBulkSelection) return;
    if ((event.buttons & kPrimaryMouseButton) == 0) return;
    _activeDragPointerId = event.pointer;
    _startDragAt(event.position);
  }

  void _onHeaderPointerMove(PointerMoveEvent event) {
    if (_dragStartPos == null || _activeDragPointerId != event.pointer) return;
    _updateDragAt(event.position);
  }

  void _onHeaderPointerUp(PointerUpEvent event) {
    if (_dragStartPos == null) return;
    if (_activeDragPointerId == event.pointer || (event.buttons & kPrimaryMouseButton) == 0) {
      _finishHeaderDrag();
      _activeDragPointerId = null;
    }
  }

  void _onHeaderPointerCancel(PointerCancelEvent event) {
    if (_dragStartPos == null) return;
    if (_activeDragPointerId == event.pointer) {
      _finishHeaderDrag();
      _activeDragPointerId = null;
    }
  }

  void _onHeaderPanStart(DragStartDetails details) {
    if (_isInBulkSelection) return;
    if (_dragStartPos != null) return;
    _startDragAt(details.globalPosition);
  }

  void _onHeaderPanUpdate(DragUpdateDetails details) {
    if (_dragStartPos == null) return;
    _updateDragAt(details.globalPosition);
  }

  void _onHeaderPanEnd(DragEndDetails details) {
    if (_dragStartPos == null) return;
    _finishHeaderDrag();
  }

  void _onHeaderPanCancel() {
    if (_dragStartPos == null) return;
    _finishHeaderDrag();
  }

  void _onCanvasTransformDuringDrag() {
    if (_dragStartPos != null && _currentMouseGlobalPos != null && _grabOffset != null) {
      _updateCardDragPosition();
    }
  }

  void _updateCardDragPosition() {
    if (_currentMouseGlobalPos == null || _grabOffset == null || _initialCardX == null || _initialCardY == null) return;
    final pan = widget.panNotifier?.value ?? Offset.zero;
    final zoom = _currentZoom;
    final currentCanvasPoint = (_currentMouseGlobalPos! - pan) / zoom;
    final targetCardPos = currentCanvasPoint - _grabOffset!;
    final delta = targetCardPos - Offset(_initialCardX!, _initialCardY!);
    _currentDelta = delta;

    final isPdfCard = widget.card.cardType == CardType.pdf;
    if (isPdfCard && widget.allCards != null) {
      final masterId = widget.card.sourceMasterCardId ?? widget.card.id;
      final transforms = <String, PdfCardLiveTransform>{};
      for (final c in widget.allCards!) {
        if (c.cardType == CardType.pdf && (c.id == masterId || c.sourceMasterCardId == masterId)) {
          transforms[c.id] = PdfCardLiveTransform(
            scale: 1.0,
            translation: delta,
            finalWidth: c.width,
            finalHeight: c.height,
            finalX: c.x + delta.dx,
            finalY: c.y + delta.dy,
          );
        }
      }
      PdfFamilyLivePreviewController.instance.updateInteraction(transforms);
    } else {
      _dragOffsetNotifier.value = delta;
    }

    CardsTelemetryController.instance.updateCardDragDelta(delta);
  }

  void _finishHeaderDrag() {
    if (_dragStartPos == null) return;
    if (widget.isSelected && !_showFloatingPillNotifier.value) {
      _showFloatingPillNotifier.value = true;
    }
    widget.onDragPositionPreview?.call(widget.card, null, null);
    widget.panNotifier?.removeListener(_onCanvasTransformDuringDrag);
    widget.zoomNotifier?.removeListener(_onCanvasTransformDuringDrag);

    try {
      final finalDelta = _currentDelta ?? Offset.zero;
      if (_initialCardX != null && _initialCardY != null) {
        FloatingBarsSpatialCoordinator.instance.endOwnerCardDrag(
          categoryKey: _cardBarCategoryKey,
          finalCardScreenAABB: _computeCardScreenAABB(
            _initialCardX! + finalDelta.dx,
            _initialCardY! + finalDelta.dy,
          ),
        );
      }
      if (finalDelta != Offset.zero && _initialCardX != null && _initialCardY != null) {
        if (widget.card.cardType == CardType.pdf && widget.allCards != null) {
          final masterId = widget.card.sourceMasterCardId ?? widget.card.id;
          final siblings = widget.allCards!.where((c) =>
              c.cardType == CardType.pdf &&
              (c.id == masterId || c.sourceMasterCardId == masterId));

          for (final s in siblings) {
            if (s.id == widget.card.id) {
              widget.onUpdateCard(widget.card.copyWith(
                x: _initialCardX! + finalDelta.dx,
                y: _initialCardY! + finalDelta.dy,
              ));
            } else {
              widget.onUpdateCard(s.copyWith(
                x: s.x + finalDelta.dx,
                y: s.y + finalDelta.dy,
              ));
            }
          }
        } else {
          widget.onUpdateCard(widget.card.copyWith(
            x: _initialCardX! + finalDelta.dx,
            y: _initialCardY! + finalDelta.dy,
          ));
        }
      }
    } finally {
      CardsTelemetryController.instance.endCardDrag();
      if (widget.card.cardType == CardType.pdf) {
        PdfFamilyLivePreviewController.instance.endInteraction();
      }
      _dragOffsetNotifier.value = Offset.zero;
      _dragStartPos = null;
      _currentMouseGlobalPos = null;
      _grabOffset = null;
      _currentDelta = null;
      _initialCardX = null;
      _initialCardY = null;
      _activeDragPointerId = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final alignY = (widget.card.height > 0)
        ? (60.0 / (widget.card.height + 60.0))
        : 0.0;

    return ValueListenableBuilder<Offset>(
      valueListenable: _dragOffsetNotifier,
      builder: (context, dragOffset, child) {
        return Transform.translate(
          offset: dragOffset,
          child: ValueListenableBuilder<double>(
            valueListenable: _dragRotationNotifier,
            builder: (context, rotation, rotatedChild) {
              return Transform.rotate(
                angle: rotation,
                alignment: Alignment(0.0, alignY),
                child: rotatedChild,
              );
            },
            child: child,
          ),
        );
      },
      child: RepaintBoundary(
        child: ListenableBuilder(
          listenable: MoscaroThemeController.instance,
          builder: (context, _) {
          final isLight = MoscaroTokens.isLight;
          final themeAccent = MoscaroTokens.auroraBlue;
          final textPrimary = MoscaroTokens.textPrimary;
          final textSecondary = MoscaroTokens.textSecondary;
          final glassTint = widget.card.customGlassColor ?? MoscaroTokens.glassTint;
          final isSelected = widget.isSelected;
          final isCollapsed = widget.card.isCollapsed;
          final isMediaCard = widget.card.cardType == CardType.media;
          final isPdfCard = widget.card.cardType == CardType.pdf;
          final isGraphCard = widget.card.cardType == CardType.graph;
          final isTableCard = widget.card.cardType == CardType.table;
          final isProcessing = widget.card.isProcessing;

          final cardBody = !isCollapsed
              ? (isProcessing
                  ? (widget.card.content.trim().isNotEmpty
                      ? CardStreamingPreviewView(content: widget.card.content)
                      : const CardProcessingView())
                  : (isTableCard
                      ? TableCardWidget(
                          data: widget.card.tableData ?? TableCardData.initial(),
                          isSelected: isSelected,
                          fontFamily: widget.card.fontFamily,
                          fontSize: (widget.card.fontSize * 0.88).clamp(10.0, 26.0),
                          onChanged: (nextData) {
                            widget.onUpdateCard(
                              widget.card.copyWith(tableData: nextData),
                            );
                          },
                        )
                      : (isGraphCard
                      ? GraphCardWidget(
                          data: widget.card.graphData ?? GraphCardData.initial(),
                          isSelected: isSelected,
                          onHoverPlotAreaChanged: widget.onHoverGraphPlotAreaChanged,
                          onChanged: (nextGraphData) {
                            widget.onUpdateCard(
                              widget.card.copyWith(graphData: nextGraphData),
                            );
                          },
                        )
                      : (isPdfCard
                      ? CanvasCardPdfView(
                          card: widget.card,
                          isSelected: isSelected,
                          onUpdateCard: widget.onUpdateCard,
                          zoomScale: widget.zoomScale,
                          zoomNotifier: widget.zoomNotifier,
                          panNotifier: widget.panNotifier,
                          onSelectCard: () => widget.onSelectCard(widget.card.id),
                          onDeleteCard: () => widget.onDeleteCard(widget.card.id),
                          onDuplicateCard: widget.onDuplicateCard,
                          onAddCard: widget.onAddCard,
                          onSolveCardWithAi: widget.onSolveCardWithAi,
                          onAskAiText: widget.onAskAiText,
                          getAttachedStrokes: widget.getAttachedStrokes,
                          activeTool: widget.activeTool,
                          onSyncCardStrokes: widget.onSyncCardStrokes,
                          searchEngine: _pdfSearchEngine,
                          isCropActive: _isPdfCropActive,
                          onCancelCrop: () => setState(() => _isPdfCropActive = false),
                          isTocOpen: false,
                          onCloseToc: () => setState(() => _isPdfTocOpen = false),
                        )
                      : (isMediaCard
                          ? CanvasCardMediaView(
                              card: widget.card,
                              isSelected: isSelected,
                              onUpdateCard: widget.onUpdateCard,
                              zoomScale: widget.zoomScale,
                              getAttachedStrokes: widget.getAttachedStrokes,
                              activeTool: widget.activeTool,
                              onSyncCardStrokes: widget.onSyncCardStrokes,
                            )
                          : MarkdownLatexBlockView(
                              key: _blockViewKey,
                              card: widget.card,
                              isSelected: isSelected,
                              onSelectCard: () => widget.onSelectCard(widget.card.id),
                              onEditingModeChanged: (editing) {
                                if (mounted && _isEditingBlock != editing) {
                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                    if (mounted && _isEditingBlock != editing) {
                                      setState(() {
                                        _isEditingBlock = editing;
                                        if (!editing) {
                                          _elasticEditingHeight = null;
                                        }
                                      });
                                      _scheduleContentMeasurement(
                                        forWidth: widget.card.width,
                                        followUpFrame: true,
                                      );
                                    }
                                  });
                                }
                              },
                              onRequiredEditingHeightChanged: (reqHeight) {
                                if (mounted) {
                                  final newHeight = (reqHeight > 0.0) ? reqHeight : null;
                                  if (_elasticEditingHeight != newHeight) {
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (mounted && _elasticEditingHeight != newHeight) {
                                        setState(() {
                                          _elasticEditingHeight = newHeight;
                                        });
                                      }
                                    });
                                  }
                                  _scheduleContentMeasurement(
                                    forWidth: widget.card.width,
                                    followUpFrame: false,
                                  );
                                }
                              },
                              onActiveStylesChanged: (styles) {
                                if (mounted) {
                                  if (_activeStyles != styles) {
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (mounted && _activeStyles != styles) {
                                        setState(() => _activeStyles = styles);
                                      }
                                    });
                                  }
                                }
                              },
                              onContentChanged: (newContent) {
                                final updatedCard = widget.card.copyWith(content: newContent);
                                final calculatedMin = updatedCard.calculateMinHeight();
                                final finalHeight = updatedCard.isAutoFitHeight
                                    ? calculatedMin
                                    : math.max(widget.card.height, calculatedMin);
                                widget.onUpdateCard(updatedCard.copyWith(height: finalHeight));
                              },
                              onJumpToSource: (widget.card.sourceMasterCardId != null && widget.card.sourcePageNumber != null)
                                  ? () => widget.onJumpToPdfSource?.call(
                                        widget.card.sourceMasterCardId!,
                                        widget.card.sourcePageNumber!,
                                        widget.card.sourceText,
                                        widget.card,
                                      )
                                  : null,
                              onPopOutMedia: (mediaData) {
                                double? ratio;
                                final vbMatch = RegExp(
                                  r'''viewBox\s*=\s*["']\s*([-\d.]+)[,\s]+([-\d.]+)[,\s]+([-\d.]+)[,\s]+([-\d.]+)\s*["']''',
                                  caseSensitive: false,
                                ).firstMatch(mediaData);
                                if (vbMatch != null) {
                                  final w = double.tryParse(vbMatch.group(3) ?? '');
                                  final h = double.tryParse(vbMatch.group(4) ?? '');
                                  if (w != null && h != null && w > 0 && h > 0) {
                                    ratio = w / h;
                                  }
                                }
                                const popWidth = 400.0;
                                final popHeight = (ratio != null && ratio > 0)
                                    ? (popWidth / ratio) + CanvasCardModel.mediaHeaderHeight
                                    : 300.0 + CanvasCardModel.mediaHeaderHeight;
                                final newCard = CanvasCardModel(
                                  id: 'card_${DateTime.now().microsecondsSinceEpoch}',
                                  x: widget.card.x + widget.card.width + 40,
                                  y: widget.card.y,
                                  width: popWidth,
                                  height: popHeight,
                                  cardType: CardType.media,
                                  mediaData: mediaData,
                                  originalAspectRatio: ratio,
                                  lockAspectRatio: true,
                                );
                                widget.onAddCard?.call(newCard);
                              },
                            ))))))
              : const SizedBox.shrink();

          Widget frameBuilder(BuildContext context, Size currentSize, [Widget? resizeHandle]) {
            CanvasCardWidget.actualHeights[widget.card.id] = currentSize.height;
            if (widget.card.cardType == CardType.textLatex &&
                !isCollapsed &&
                !isProcessing &&
                (widget.card.content.trim().isNotEmpty || widget.card.content.contains('\n---\n') || _isEditingBlock)) {
              if (_lastRequestedMeasureWidth == null ||
                  (_lastRequestedMeasureWidth! - currentSize.width).abs() >= 1.0 ||
                  _lastRequestedMeasureContent != widget.card.content ||
                  _lastRequestedMeasureFontSize != widget.card.fontSize ||
                  _lastRequestedMeasureFontFamily != widget.card.fontFamily) {
                _lastRequestedMeasureWidth = currentSize.width;
                _lastRequestedMeasureContent = widget.card.content;
                _lastRequestedMeasureFontSize = widget.card.fontSize;
                _lastRequestedMeasureFontFamily = widget.card.fontFamily;
                if (_isResizing) {
                  _resizeMeasureDebounceTimer?.cancel();
                  final targetWidth = currentSize.width;
                  _resizeMeasureDebounceTimer = Timer(const Duration(milliseconds: 90), () {
                    if (mounted) {
                      _scheduleContentMeasurement(forWidth: targetWidth);
                    }
                  });
                } else {
                  _scheduleContentMeasurement(forWidth: currentSize.width);
                }
              }
            }
            final isMasterPdfCard = isPdfCard && (widget.card.sourceMasterCardId == null || widget.card.isDetached);
            final double effectiveTextCardHeight = (_isEditingBlock && _elasticEditingHeight != null)
                ? math.max(currentSize.height, _elasticEditingHeight!)
                : currentSize.height;
            final double cardBodyHeight = isPdfCard
                ? (currentSize.height + (isMasterPdfCard ? 28.0 : 0.0))
                : effectiveTextCardHeight;
            final Size effectiveContainerSize = isPdfCard
                ? currentSize
                : Size(currentSize.width, effectiveTextCardHeight);

            final cardMainBodyWidget = Positioned(
              key: const ValueKey('card_main_body'),
              top: 60.0,
              left: 0,
              width: currentSize.width,
              height: isPdfCard ? null : cardBodyHeight,
              child: TapRegion(
                  groupId: 'card_block_editor_${widget.card.id}',
                  onTapOutside: (_) {
                    if (globalIsHoveringFloatingPill || CardFormatFloatingPill.hasActivePopover) {
                      return;
                    }
                    if (_blockViewKey.currentState?.isEditing == true) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && _blockViewKey.currentState?.isEditing == true) {
                          _blockViewKey.currentState?.commitBlockEdit();
                        }
                      });
                    }
                  },
                  child: isPdfCard
                      ? _buildCardContainer(
                          isSelected: isSelected,
                          themeAccent: themeAccent,
                          isLight: isLight,
                          glassTint: glassTint,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                          isCollapsed: isCollapsed,
                          currentSize: currentSize,
                          child: cardBody,
                          resizeHandle: resizeHandle,
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: _buildCardContainer(
                            isSelected: isSelected,
                            themeAccent: themeAccent,
                            isLight: isLight,
                            glassTint: glassTint,
                            textPrimary: textPrimary,
                            textSecondary: textSecondary,
                            isCollapsed: isCollapsed,
                            currentSize: effectiveContainerSize,
                            child: cardBody,
                          ),
                        ),
                ),
            );

              return ValueListenableBuilder<double>(
                valueListenable: _dragRotationNotifier,
                child: cardMainBodyWidget,
                builder: (context, currentRotation, staticCardBody) {
                  return InfiniteHitTestStack(
                    clipBehavior: Clip.none,
                    children: [
                      // 1. O Card Principal em Vidro Liquido Moscaro estático (sem rebuild no giro)
                      staticCardBody!,

                      // 2. Pílula Flutuante Superior Contextual (Hitbox zero na árvore local para não bloquear o canvas; vive no Overlay)
                      Positioned(
                        key: ValueKey('floating_pill_anchor_${widget.card.id}'),
                        left: 0,
                        top: 0,
                        width: 0,
                        height: 0,
                        child: OverlayPortal(
                          controller: _floatingBarPortalController,
                          overlayChildBuilder: (context) {
                            return ListenableBuilder(
                              listenable: _overlayStructuralListenable,
                              builder: (context, _) {
                                if (!_showFloatingPillNotifier.value || isTableCard || _isInBulkSelection) {
                                  return const SizedBox.shrink();
                                }
                                  final coordinator = FloatingBarsSpatialCoordinator.instance;
                                  final categoryKey = isPdfCard ? 'pdf_card' : (isMediaCard ? 'media_card' : 'card_format');
                                  final isDetached = coordinator.isCategoryDetached(categoryKey);
                                  final direction = coordinator.getCategoryAxis(categoryKey);
                                  final isEvadingStroke = FloatingToolbarDockController.instance.state.isEvadingStroke;
                                  final barSize = coordinator.getBarSize(categoryKey, direction);

                                  final zoom = widget.zoomNotifier?.value ?? widget.zoomScale;
                                  final pan = widget.panNotifier?.value ?? Offset.zero;
                                  final dragOffset = _dragOffsetNotifier.value;

                                  final canvasOrigin = widget.getCanvasOrigin?.call() ?? Offset.zero;
                                  final cardScreenAABB = Rect.fromLTWH(
                                    (widget.card.x + dragOffset.dx) * zoom + pan.dx + canvasOrigin.dx,
                                    (widget.card.y + dragOffset.dy) * zoom + pan.dy + canvasOrigin.dy,
                                    currentSize.width * zoom,
                                    cardBodyHeight * zoom,
                                  );

                                  final placement = coordinator.resolveContextualBar(
                                    categoryKey: categoryKey,
                                    targetElementScreenAABB: cardScreenAABB,
                                    contextualBarSize: barSize,
                                    ownerCardId: widget.card.id,
                                  );

                                    Widget pillBody = isMediaCard
                                        ? ValueListenableBuilder<double>(
                                            valueListenable: widget.zoomNotifier ?? _fallbackZoomNotifier,
                                            builder: (context, currentZoomVal, _) {
                                              return MediaCardFloatingPill(
                                                key: ValueKey('media_pill_${widget.card.id}'),
                                                card: widget.card,
                                                zoomScale: currentZoomVal,
                                                direction: placement.effectiveAxis,
                                                isDetached: isDetached,
                                                isEvadingStroke: isEvadingStroke,
                                                openPopoversUpward: placement.openPopoversUpward,
                                                openPopoversLeftward: placement.openPopoversLeftward,
                                                onToggleAxis: ([gripCenter]) => coordinator.toggleCategoryAxis(categoryKey, gripCenter: gripCenter),
                                                onRotate: (clockwise, [gripCenter]) => coordinator.rotateCategory(categoryKey: categoryKey, clockwise: clockwise, gripCenter: gripCenter),
                                                onReattach: () => coordinator.reattachCategory(categoryKey),
                                                onReset: () => coordinator.resetCategory(categoryKey),
                                                onDragStart: (details) => coordinator.startCategoryDrag(
                                                  categoryKey,
                                                  placement.screenOffset,
                                                  cursorGlobalPosition: details.globalPosition,
                                                  targetElementScreenAABB: cardScreenAABB,
                                                ),
                                                onDragEnd: (details) => coordinator.endCategoryDrag(categoryKey),
                                                onDragUpdate: (details) => coordinator.updateCategoryDragWithCursor(
                                                  categoryKey,
                                                  details.globalPosition,
                                                  barSize,
                                                ),
                                                onUpdateCard: widget.onUpdateCard,
                                                onDuplicateCard: () => widget.onDuplicateCard(widget.card),
                                                onDeleteCard: () => widget.onDeleteCard(widget.card.id),
                                                onSolveWithAi: widget.onSolveWithAi,
                                                onExtractLatex: widget.onExtractLatex,
                                                onOpenLightbox: () async {
                                                  final attached = widget.getAttachedStrokes != null && widget.card.attachedStrokeIds.isNotEmpty
                                                      ? widget.getAttachedStrokes!(widget.card.attachedStrokeIds.toSet())
                                                      : <InkStroke>[];
                                                  final finalStrokes = await MediaLightboxModal.show(
                                                    context,
                                                    mediaData: widget.card.mediaData,
                                                    title: widget.card.title.isNotEmpty ? widget.card.title : 'Visualização de Mídia',
                                                    initialStrokes: attached,
                                                    cardX: widget.card.x,
                                                    cardY: widget.card.y + 28.0,
                                                    cardWidth: widget.card.width,
                                                    cardHeight: math.max(1.0, widget.card.height - 28.0),
                                                    parentCardId: widget.card.id,
                                                  );
                                                  if (finalStrokes != null && widget.onSyncCardStrokes != null) {
                                                    widget.onSyncCardStrokes!(finalStrokes, widget.card.id);
                                                  }
                                                },
                                              );
                                            },
                                          )
                                        : (isPdfCard
                                            ? ValueListenableBuilder<double>(
                                                valueListenable: widget.zoomNotifier ?? _fallbackZoomNotifier,
                                                builder: (context, currentZoomVal, _) {
                                                  final selIds = CanvasSelectionController.instance.state.selectedCardIds;
                                                  return PdfCardFloatingPill(
                                                    key: ValueKey('pdf_pill_${widget.card.id}'),
                                                    card: widget.card,
                                                    allCards: widget.allCards,
                                                    selectedPageIds: selIds,
                                                    zoomScale: currentZoomVal,
                                                    zoomNotifier: widget.zoomNotifier,
                                                    direction: placement.effectiveAxis,
                                                    isDetached: isDetached,
                                                    isEvadingStroke: isEvadingStroke,
                                                    openPopoversUpward: placement.openPopoversUpward,
                                                    openPopoversLeftward: placement.openPopoversLeftward,
                                                    onToggleAxis: ([gripCenter]) => coordinator.toggleCategoryAxis(categoryKey, gripCenter: gripCenter),
                                                onRotate: (clockwise, [gripCenter]) => coordinator.rotateCategory(categoryKey: categoryKey, clockwise: clockwise, gripCenter: gripCenter),
                                                    onReattach: () => coordinator.reattachCategory(categoryKey),
                                                    onReset: () => coordinator.resetCategory(categoryKey),
                                                    onDetachDragStart: (details) => coordinator.startCategoryDrag(
                                                      categoryKey,
                                                      placement.screenOffset,
                                                      cursorGlobalPosition: details.globalPosition,
                                                      targetElementScreenAABB: cardScreenAABB,
                                                    ),
                                                    onDetachDragEnd: (details) => coordinator.endCategoryDrag(categoryKey),
                                                    onDetachDragUpdate: (details) => coordinator.updateCategoryDragWithCursor(
                                                      categoryKey,
                                                      details.globalPosition,
                                                      barSize,
                                                    ),
                                                    onUpdateCard: widget.onUpdateCard,
                                                    onPageChanged: _onPdfPageJump,
                                                    onPageJump: _onPdfPageJump,
                                                    onDeleteCard: _handleDeletePdfCard,
                                                    onDuplicateCard: () => widget.onDuplicateCard(widget.card),
                                                    onDuplicateMultipleCards: (cards) {
                                                      for (final c in cards) {
                                                        widget.onDuplicateCard(c);
                                                      }
                                                    },
                                                    onDeleteMultipleCards: (ids) {
                                                      for (final id in ids) {
                                                        widget.onDeleteCard(id);
                                                      }
                                                    },
                                                    getAttachedStrokes: widget.getAttachedStrokes,
                                                    searchEngine: _pdfSearchEngine,
                                                    isCardSelected: isSelected,
                                                    totalPages: widget.card.totalPdfPages,
                                                    activePageNumber: widget.card.currentPdfPage,
                                                    activePages: _getPdfActivePages(),
                                                    isSisterPage: isPdfCard && widget.card.sourceMasterCardId != null && !widget.card.isDetached,
                                                    onPanStart: _onHeaderPanStart,
                                                    onPanUpdate: _onHeaderPanUpdate,
                                                    onPanEnd: _onHeaderPanEnd,
                                                    onPanCancel: _onHeaderPanCancel,
                                                    onDetachCurrentPage: _handleDetachCurrentPage,
                                                    onReattachPage: _handleReattachPage,
                                                    onReattachToMaster: _handleReattachToMaster,
                                                    onToggleCrop: () => setState(() => _isPdfCropActive = !_isPdfCropActive),
                                                    isCropActive: _isPdfCropActive,
                                                    onToggleToc: () => setState(() => _isPdfTocOpen = !_isPdfTocOpen),
                                                    isTocOpen: _isPdfTocOpen,
                                                    onToggleBookmark: () {
                                                      final page = widget.card.currentPdfPage;
                                                      final bookmarks = List<int>.from(widget.card.bookmarkedPages);
                                                      if (bookmarks.contains(page)) {
                                                        bookmarks.remove(page);
                                                      } else {
                                                        bookmarks.add(page);
                                                      }
                                                      widget.onUpdateCard(widget.card.copyWith(bookmarkedPages: bookmarks));
                                                    },
                                                    isCurrentPageBookmarked: widget.card.bookmarkedPages.contains(widget.card.currentPdfPage),
                                                  );
                                                },
                                              )
                                            : CardFormatFloatingPill(
                                                key: ValueKey('format_pill_${widget.card.id}'),
                                                card: widget.card,
                                                cardWidth: currentSize.width,
                                                activeStyles: _activeStyles,
                                                direction: placement.effectiveAxis,
                                                isDetached: isDetached,
                                                isEvadingStroke: isEvadingStroke,
                                                openPopoversUpward: placement.openPopoversUpward,
                                                openPopoversLeftward: placement.openPopoversLeftward,
                                                onToggleAxis: ([gripCenter]) => coordinator.toggleCategoryAxis(categoryKey, gripCenter: gripCenter),
                                                onRotate: (clockwise, [gripCenter]) => coordinator.rotateCategory(categoryKey: categoryKey, clockwise: clockwise, gripCenter: gripCenter),
                                                onReattach: () => coordinator.reattachCategory(categoryKey),
                                                onReset: () => coordinator.resetCategory(categoryKey),
                                                onDragStart: (details) => coordinator.startCategoryDrag(
                                                  categoryKey,
                                                  placement.screenOffset,
                                                  cursorGlobalPosition: details.globalPosition,
                                                  targetElementScreenAABB: cardScreenAABB,
                                                ),
                                                onDragEnd: (details) => coordinator.endCategoryDrag(categoryKey),
                                                onDragUpdate: (details) => coordinator.updateCategoryDragWithCursor(
                                                  categoryKey,
                                                  details.globalPosition,
                                                  barSize,
                                                ),
                                                onUpdateCard: widget.onUpdateCard,
                                                onInsertSnippet: (snippet) {
                                                  if (_blockViewKey.currentState != null) {
                                                    _blockViewKey.currentState!.insertSnippetAtActive(snippet);
                                                  } else {
                                                    final updatedContent = '${widget.card.content}$snippet';
                                                    widget.onUpdateCard(widget.card.copyWith(content: updatedContent));
                                                  }
                                                },
                                                onWrapSelection: (prefix, suffix) {
                                                  if (_blockViewKey.currentState != null) {
                                                    _blockViewKey.currentState!.wrapSelection(prefix: prefix, suffix: suffix);
                                                  } else {
                                                    final updatedContent = '${widget.card.content}$prefix$suffix';
                                                    widget.onUpdateCard(widget.card.copyWith(content: updatedContent));
                                                  }
                                                },
                                                onApplyTextColor: (color) {
                                                  if (_blockViewKey.currentState != null && _blockViewKey.currentState!.isEditing) {
                                                    _blockViewKey.currentState!.applyTextColor(color);
                                                  } else {
                                                    widget.onUpdateCard(widget.card.copyWith(textColor: color));
                                                  }
                                                },
                                                onApplyHighlightColor: (color) {
                                                  if (_blockViewKey.currentState != null && _blockViewKey.currentState!.isEditing) {
                                                    _blockViewKey.currentState!.applyHighlightColor(color);
                                                  }
                                                },
                                                onApplyFontSize: (size) {
                                                  if (_blockViewKey.currentState != null && _blockViewKey.currentState!.isEditing) {
                                                    _blockViewKey.currentState!.applyFontSize(size);
                                                  } else {
                                                    widget.onUpdateCard(widget.card.copyWith(fontSize: size));
                                                  }
                                                },
                                                onChangeMedia: () => _blockViewKey.currentState?.pickActiveMedia(),
                                                onOpenLightbox: () => _blockViewKey.currentState?.openActiveMediaLightbox(),
                                                 onPopOutToMediaCard: () => _blockViewKey.currentState?.popOutActiveMedia(),
                                                 onCopyMedia: () => _blockViewKey.currentState?.copyActiveMedia(),
                                                 onDeleteMedia: () => _blockViewKey.currentState?.deleteActiveMedia(),
                                                 onApplyFontFamily: (family) {
                                                  if (_blockViewKey.currentState != null && _blockViewKey.currentState!.isEditing) {
                                                    _blockViewKey.currentState!.applyFontFamily(family);
                                                  } else {
                                                    widget.onUpdateCard(widget.card.copyWith(fontFamily: family));
                                                  }
                                                },
                                                onDeleteCard: () => widget.onDeleteCard(widget.card.id),
                                                onDuplicateCard: () => widget.onDuplicateCard(widget.card),
                                              ));

                                  final isCategoryDragging = coordinator.isCategoryDragging(categoryKey);

                                  return ListenableBuilder(
                                    listenable: _overlayTransformListenable,
                                    child: pillBody,
                                    builder: (context, staticPillBody) {
                                      final liveZoom = widget.zoomNotifier?.value ?? widget.zoomScale;
                                      final livePan = widget.panNotifier?.value ?? Offset.zero;
                                      final liveDragOffset = _dragOffsetNotifier.value;
                                      final bool isTransformTick =
                                          _lastOverlayPan != livePan || _lastOverlayZoom != liveZoom;
                                      _lastOverlayPan = livePan;
                                      _lastOverlayZoom = liveZoom;
                                      final bool isInstantMove =
                                          _dragStartPos != null || isTransformTick;

                                      final liveCanvasOrigin = widget.getCanvasOrigin?.call() ?? Offset.zero;
                                      final liveCardScreenAABB = Rect.fromLTWH(
                                        (widget.card.x + liveDragOffset.dx) * liveZoom + livePan.dx + liveCanvasOrigin.dx,
                                        (widget.card.y + liveDragOffset.dy) * liveZoom + livePan.dy + liveCanvasOrigin.dy,
                                        currentSize.width * liveZoom,
                                        cardBodyHeight * liveZoom,
                                      );

                                      final livePlacement = coordinator.resolveContextualBar(
                                        categoryKey: categoryKey,
                                        targetElementScreenAABB: liveCardScreenAABB,
                                        contextualBarSize: barSize,
                                        ownerCardId: widget.card.id,
                                      );

                                      if (livePlacement.isHiddenOffscreen) {
                                        return const SizedBox.shrink();
                                      }

                                      return InfiniteHitTestStack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          AnimatedPositioned(
                                            duration: (isCategoryDragging || isInstantMove)
                                                ? Duration.zero
                                                : const Duration(milliseconds: 220),
                                            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                                            left: livePlacement.screenOffset.dx,
                                            top: livePlacement.screenOffset.dy,
                                            child: MoscaroMorphContainer(
                                              isVisible: true,
                                              originOffset: livePlacement.effectiveAxis == Axis.horizontal
                                                  ? Offset(0, livePlacement.screenOffset.dy < liveCardScreenAABB.top ? 36 : -36)
                                                  : Offset(livePlacement.screenOffset.dx < liveCardScreenAABB.left ? 36 : -36, 0),
                                              scaleAlignment: livePlacement.effectiveAxis == Axis.horizontal
                                                  ? (livePlacement.screenOffset.dy < liveCardScreenAABB.top
                                                      ? Alignment.bottomCenter
                                                      : Alignment.topCenter)
                                                  : (livePlacement.screenOffset.dx < liveCardScreenAABB.left
                                                      ? Alignment.centerRight
                                                      : Alignment.centerLeft),
                                              builder: (context, v) => staticPillBody!,
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  );
                                },
                              );
                            },
                            child: const SizedBox.shrink(),
                          ),
                        ),

                      // 3. Gaveta Lateral de Sumario e Marcadores (TOC Drawer desimpedida de ClipRect)
                      if (isPdfCard && _isPdfTocOpen)
                        Positioned(
                          left: currentSize.width + 12.0,
                          top: 60.0,
                          child: PdfTocSidebarDrawer(
                            card: widget.card,
                            exactHeight: cardBodyHeight,
                            onPageJump: (page) {
                              _onPdfPageJump(page);
                            },
                            onToggleBookmark: (page) {
                              final bookmarks = List<int>.from(widget.card.bookmarkedPages);
                              if (bookmarks.contains(page)) {
                                bookmarks.remove(page);
                              } else {
                                bookmarks.add(page);
                              }
                              widget.onUpdateCard(widget.card.copyWith(bookmarkedPages: bookmarks));
                            },
                            onClose: () => setState(() => _isPdfTocOpen = false),
                          ),
                        ),

                      if (isSelected &&
                          isGraphCard &&
                          !isCollapsed &&
                          (widget.card.graphData?.showEquationsPanel ?? true))
                        Positioned(
                          key: ValueKey('graph_equations_subcard_${widget.card.id}'),
                          top: 60.0,
                          left: currentSize.width + 12.0,
                          width: 290.0,
                          height: cardBodyHeight,
                          child: MouseRegion(
                            onEnter: (_) =>
                                widget.onHoverGraphPlotAreaChanged?.call(true),
                            onExit: (_) =>
                                widget.onHoverGraphPlotAreaChanged?.call(false),
                            child: Listener(
                              behavior: HitTestBehavior.opaque,
                              onPointerDown: (_) =>
                                  widget.onHoverGraphPlotAreaChanged?.call(true),
                              child: GraphEquationsPanel(
                                data: widget.card.graphData ??
                                    GraphCardData.initial(),
                                compact: true,
                                onChanged: (nextGraphData) {
                                  widget.onUpdateCard(
                                    widget.card.copyWith(graphData: nextGraphData),
                                  );
                                },
                                onClose: () {
                                  final g = widget.card.graphData ??
                                      GraphCardData.initial();
                                  widget.onHoverGraphPlotAreaChanged?.call(false);
                                  widget.onUpdateCard(
                                    widget.card.copyWith(
                                      graphData: g.copyWith(
                                        showEquationsPanel: false,
                                      ),
                                    ),
                                  );
                                },
                              ).moscaroV2(
                                borderRadius: 14.0,
                                enableBlur: MoscaroTokens.enableCardsBlur &&
                                    MoscaroTokens.blurSigma > 0,
                                blurSigma: MoscaroTokens.blurSigma,
                                padding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                        ),

                    ],
                  );
                },
              );
            }

        if (isPdfCard) {
          return PdfCornerResizeFrame(
            card: widget.card,
            isSelected: isSelected,
            zoomScale: widget.zoomScale,
            zoomNotifier: widget.zoomNotifier,
            onUpdateCard: widget.onUpdateCard,
            allCards: widget.allCards,
            builder: frameBuilder,
          );
        }

        return CardResizableFrame(
          card: widget.card,
          isSelected: isSelected,
          zoomScale: widget.zoomScale,
          zoomNotifier: widget.zoomNotifier,
          measuredMinHeightNotifier: _measuredMinHeightNotifier,
          onUpdateCard: widget.onUpdateCard,
          onResizeStateChanged: (resizing) {
            _isResizing = resizing;
            if (!resizing) {
              _resizeMeasureDebounceTimer?.cancel();
              _scheduleContentMeasurement(forWidth: widget.card.width);
            }
          },
          builder: frameBuilder,
        );
      },
      ),
    ),
  );
}

  Widget _buildCardContainer({
    required bool isSelected,
    required Color themeAccent,
    required bool isLight,
    required Color glassTint,
    required Color textPrimary,
    required Color textSecondary,
    required bool isCollapsed,
    required Size currentSize,
    required Widget child,
    Widget? resizeHandle,
  }) {
    final isElevated = _isEditingBlock;
    final borderColor = (isElevated || isSelected)
        ? themeAccent
        : (isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow);

    final cardShadows = [
      BoxShadow(
        color: themeAccent.withValues(alpha: isElevated ? (isLight ? 0.22 : 0.38) : (isSelected ? 0.28 : 0.0)),
        blurRadius: isElevated ? 32 : (isSelected ? 20 : 14),
        spreadRadius: isElevated ? 2 : (isSelected ? 1 : 0),
        offset: Offset(0, isElevated ? 12 : 6),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: isElevated ? (isLight ? 0.25 : 0.55) : (isLight ? 0.08 : 0.40)),
        blurRadius: isElevated ? 24 : 16,
        offset: Offset(0, isElevated ? 8 : 4),
      ),
    ];

    if (widget.card.cardType == CardType.pdf) {
      final isSisterPage = widget.card.sourceMasterCardId != null && !widget.card.isDetached;
      if (isSisterPage) {
        return SizedBox(
          width: currentSize.width,
          height: currentSize.height,
          child: child,
        );
      }

      return SizedBox(
        width: currentSize.width,
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              // Cabecalho de Arraste do PDF (Vidro Liquido Moscaro v2 com Blur)
              Listener(
                onPointerDown: _onHeaderPointerDown,
                onPointerMove: _onHeaderPointerMove,
                onPointerUp: _onHeaderPointerUp,
                onPointerCancel: _onHeaderPointerCancel,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onSelectCard(widget.card.id),
                  onDoubleTap: () {
                    widget.onSelectCard(widget.card.id);
                    globalIsEditingText = true;
                    setState(() {
                      _isEditingTitle = true;
                      _titleController.text = _displayPdfTitle;
                    });
                    _titleFocusNode.requestFocus();
                  },
                  child: MouseRegion(
                  cursor: SystemMouseCursors.move,
                  child: Builder(
                    builder: (context) {
                      final bool bypass = DiagnosticsOverrideController.instance.bypassBackdropFilter;
                      final bool enableHeaderBlur = !bypass && MoscaroTokens.enableCardsBlur && MoscaroTokens.blurSigma > 0;
                      final bool useLiquid = MoscaroThemeController.instance.currentTheme.enableLiquidGlass;
                      final headerRow = Container(
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(color: borderColor, width: isSelected ? 1.5 : 1.0),
                            left: BorderSide(color: borderColor, width: isSelected ? 1.5 : 1.0),
                            right: BorderSide(color: borderColor, width: isSelected ? 1.5 : 1.0),
                            bottom: BorderSide(
                              color: isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
                              width: 0.8,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            SvgIcon(name: 'pdf', size: 13, color: themeAccent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _isEditingTitle
                              ? Container(
                                  height: 20,
                                  alignment: Alignment.centerLeft,
                                  child: TextField(
                                    controller: _titleController,
                                    focusNode: _titleFocusNode,
                                    autofocus: true,
                                    style: TextStyle(
                                      color: textPrimary,
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                      border: InputBorder.none,
                                    ),
                                    onSubmitted: (_) => _submitTitle(),
                                    onTapOutside: (_) => _submitTitle(),
                                  ),
                                )
                              : Tooltip(
                                  message: 'Clique duas vezes para renomear',
                                  child: Text(
                                    _displayPdfTitle,
                                    style: TextStyle(
                                      color: textPrimary,
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                        ),
                        if (widget.card.totalPdfPages > 1) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: themeAccent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Pág. ${widget.card.currentPdfPage} / ${widget.card.totalPdfPages}',
                              style: TextStyle(
                                color: themeAccent,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );

                  return ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                    child: headerRow.moscaroV2(
                      borderRadius: 0,
                      backgroundColor: useLiquid ? null : glassTint,
                      borderWidth: 0,
                      borderColor: Colors.transparent,
                      customShadows: const [],
                      padding: EdgeInsets.zero,
                      enableBlur: enableHeaderBlur,
                      blurSigma: MoscaroTokens.blurSigma,
                    ),
                  );
                },
              ),
            ),
          ),
        ),

              // Corpo do PDF com as paginas renderizadas com largura completa
              child,
            ],
          ),
          if (resizeHandle != null)
            resizeHandle,
        ],
      ),
    ),
  );
    }

    if (widget.card.cardType == CardType.media) {
      return SizedBox(
        width: currentSize.width,
        height: currentSize.height,
        child: ClipRect(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cabecalho de Arraste da Midia (Vidro Liquido Moscaro v2)
              Listener(
                onPointerDown: _onHeaderPointerDown,
                onPointerMove: _onHeaderPointerMove,
                onPointerUp: _onHeaderPointerUp,
                onPointerCancel: _onHeaderPointerCancel,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onSelectCard(widget.card.id),
                  onDoubleTap: () {
                    widget.onSelectCard(widget.card.id);
                    globalIsEditingText = true;
                    setState(() {
                      _isEditingTitle = true;
                      _titleController.text = widget.card.title;
                    });
                    _titleFocusNode.requestFocus();
                  },
                  child: MouseRegion(
                  cursor: SystemMouseCursors.move,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                    child: Container(
                      height: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isLight ? Colors.black.withValues(alpha: 0.04) : Colors.white.withValues(alpha: 0.05),
                      ),
                      child: Row(
                      children: [
                        SvgIcon(
                          name: widget.card.isGraph ? 'activity' : 'image',
                          size: 13,
                          color: themeAccent,
                        ),
                        const SizedBox(width: 6),
                        if (widget.card.isGraph) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: themeAccent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              (widget.card.graphData?.is3D ?? false)
                                  ? '3D'
                                  : '2D',
                              style: TextStyle(
                                color: themeAccent,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              () {
                                final visible = (widget.card.graphData?.series ??
                                        const <GraphSeries>[])
                                    .where((s) =>
                                        s.isVisible &&
                                        s.expression.trim().isNotEmpty)
                                    .map((s) => s.expression.trim())
                                    .toList();
                                return visible.isEmpty
                                    ? 'Gráfico STEM'
                                    : visible.join('  •  ');
                              }(),
                              style: TextStyle(
                                color: textPrimary,
                                fontSize: 11.0,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.2,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          GestureDetector(
                            onTap: () {
                              final g = widget.card.graphData ??
                                  GraphCardData.initial();
                              widget.onUpdateCard(
                                widget.card.copyWith(
                                  graphData: g.copyWith(
                                    showEquationsPanel: !g.showEquationsPanel,
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: (widget.card.graphData
                                            ?.showEquationsPanel ??
                                        false)
                                    ? themeAccent.withValues(alpha: 0.18)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: SvgIcon(
                                name: 'cas_math',
                                size: 13,
                                color: (widget.card.graphData
                                            ?.showEquationsPanel ??
                                        false)
                                    ? themeAccent
                                    : textSecondary,
                              ),
                            ),
                          ),
                        ] else
                        Expanded(
                          child: _isEditingTitle
                              ? Container(
                                  height: 20,
                                  alignment: Alignment.centerLeft,
                                  child: TextField(
                                    controller: _titleController,
                                    focusNode: _titleFocusNode,
                                    autofocus: true,
                                    style: TextStyle(
                                      color: textPrimary,
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                      border: InputBorder.none,
                                    ),
                                    onSubmitted: (_) => _submitTitle(),
                                    onTapOutside: (_) => _submitTitle(),
                                  ),
                                )
                              : Tooltip(
                                  message: 'Clique duas vezes para renomear',
                                  child: Text(
                                    widget.card.title.isNotEmpty ? widget.card.title : 'Media',
                                    style: TextStyle(
                                      color: textPrimary,
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    ).moscaroV2(
                      borderRadius: 0,
                      backgroundColor: MoscaroThemeController.instance.currentTheme.enableLiquidGlass
                          ? null
                          : glassTint,
                      borderWidth: 0,
                      borderColor: Colors.transparent,
                      customShadows: const [],
                      padding: EdgeInsets.zero,
                      enableBlur: MoscaroTokens.enableCardsBlur && MoscaroTokens.blurSigma > 0,
                      blurSigma: MoscaroTokens.blurSigma,
                    ),
                  ),
                ),
              ),
            ),

              // Corpo da Mídia: NUNCA seleciona o card ao clicar na imagem (seleção exclusiva pelo cabeçalho)
              Expanded(
                child: ExcludeSemantics(child: child),
              ),
            ],
          ).moscaroV2(
            borderRadius: 14,
            backgroundColor: glassTint,
            borderColor: borderColor,
            borderWidth: isSelected ? 1.5 : 1.0,
            customShadows: cardShadows,
            padding: EdgeInsets.zero,
            // O corpo da mídia é opaco (imagem/gráfico cobre quase 100% do card),
            // portanto BackdropFilter aqui desperdiçava 1 pass de blur GPU por card
            // sem benefício visual perceptível.
            enableBlur: false,
            blurSigma: 0,
          ),
        ),
      );
    }

    return AnimatedContainer(
      duration: (_isEditingBlock || _isResizing) ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: currentSize.width,
      height: currentSize.height,
      child: ClipRect(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabeçalho de Arraste e Título do Card
            Listener(
              onPointerDown: _onHeaderPointerDown,
              onPointerMove: _onHeaderPointerMove,
              onPointerUp: _onHeaderPointerUp,
              onPointerCancel: _onHeaderPointerCancel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onSelectCard(widget.card.id),
                onDoubleTap: () {
                  widget.onSelectCard(widget.card.id);
                  globalIsEditingText = true;
                  setState(() {
                    _isEditingTitle = true;
                    _titleController.text = widget.card.title;
                  });
                  _titleFocusNode.requestFocus();
                },
                child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isLight ? Colors.black.withValues(alpha: 0.03) : Colors.white.withValues(alpha: 0.04),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                ),
                child: Row(
                  children: [
                    SvgIcon(
                      name: widget.card.cardType == CardType.graph && !widget.card.isPinned
                          ? 'activity'
                          : 'pin',
                      size: 14,
                      color: widget.card.isPinned ? const Color(0xFFFF007A) : themeAccent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _isEditingTitle
                          ? Container(
                              height: 24,
                              alignment: Alignment.centerLeft,
                              child: TextField(
                                controller: _titleController,
                                focusNode: _titleFocusNode,
                                autofocus: true,
                                style: TextStyle(
                                  color: textPrimary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.3,
                                ),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                  border: InputBorder.none,
                                ),
                                onSubmitted: (_) => _submitTitle(),
                                onTapOutside: (_) => _submitTitle(),
                              ),
                            )
                          : Tooltip(
                              message: 'Clique duas vezes para renomear',
                              child: Text(
                                widget.card.title,
                                style: TextStyle(
                                  color: textPrimary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.3,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                    ),
                    if (widget.card.isPinned)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: SvgIcon(name: 'lock', size: 13, color: textSecondary),
                      ),
                  ],
                ),
              ),
            ),
          ),

            // Corpo do Card (Blocos de Conteúdo passado como child para evitar rebuild no resize)
            // ExcludeSemantics fora do modo edição evita 4ms/frame de Semantics.ensureGeometry
            // em fórmulas LaTeX/Markdown durante pan/zoom/escrita.
            if (!isCollapsed)
              Expanded(
                child: ExcludeSemantics(
                  excluding: !_isEditingBlock,
                  child: child,
                ),
              ),
          ],
        ).moscaroV2(
          borderRadius: 14,
          // No modo Liquid Glass, delega o backgroundColor ao moscaroV2 para
          // garantir exatamente a mesma transparência/refração das barras e abas.
          backgroundColor: MoscaroThemeController.instance.currentTheme.enableLiquidGlass
              ? null
              : glassTint,
          borderColor: borderColor,
          borderWidth: isElevated ? 1.8 : (isSelected ? 1.5 : 1.0),
          customShadows: cardShadows,
          padding: EdgeInsets.zero,
          enableBlur: MoscaroTokens.enableCardsBlur && MoscaroTokens.blurSigma > 0,
          blurSigma: MoscaroTokens.blurSigma,
        ),
      ),
    );
  }
}
