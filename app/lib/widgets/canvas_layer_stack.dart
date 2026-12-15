import 'dart:io';
import 'package:flutter/material.dart';
import 'note_models.dart';
import '../models/canvas_card_model.dart';
import 'ink_models.dart';
import 'selection_models.dart';
import 'stem_ruler_model.dart';
import 'stem_protractor_model.dart';
import 'stem_ruler_widget.dart';
import 'stem_protractor_widget.dart';
import 'canvas_cards_layer.dart';
import 'canvas_layers.dart';
import 'canvas_dot_grid_painter.dart';
import 'selection_overlay_painter.dart';
import 'laser_pointer.dart';
import '../theme/moscaro_theme_controller.dart';
import 'settings_models.dart';
import '../models/theme_models.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'interactive_dot_grid_glow_painter.dart';

class CanvasLayerStack extends StatefulWidget {
  final NoteDocument? note;
  final Set<String>? openNoteIds;
  final CanvasBackgroundType backgroundType;
  final bool isSettingsOpen;
  final AppSettingsState? settings;
  final ValueNotifier<Offset> panNotifier;
  final ValueNotifier<double> zoomNotifier;
  final ValueNotifier<Offset?> mousePosNotifier;
  final ValueNotifier<bool> isInteractingNotifier;
  final ValueNotifier<int> committedStrokesNotifier;
  final ValueNotifier<int> activeStrokeUpdateNotifier;
  final ValueNotifier<int> selectionUpdateNotifier;
  final ValueNotifier<int> transientUpdateNotifier;
  final ValueNotifier<int> rulerUpdateNotifier;
  final InkStroke? activeStroke;
  final InkStroke? Function()? getActiveStroke;
  final SelectionState selectionState;
  final SelectionState Function()? getSelectionState;
  final int strokesVersion;
  final TransientStrokesPictureCache transientPictureCache;
  final SelectedStrokesPictureCache dragPictureCache;
  final LaserPointerEngine laserEngine;
  final StemRulerState rulerState;
  final StemProtractorState protractorState;
  final String? selectedCardId;
  final String activeTool;
  final double eraserRadius;
  final ValueChanged<CanvasCardModel> onUpdateCard;
  final ValueChanged<String?> onSelectCard;
  final ValueChanged<String> onDeleteCard;
  final ValueChanged<CanvasCardModel> onDuplicateCard;
  final ValueChanged<CanvasCardModel>? onAddCard;
  final ValueChanged<StemRulerState> onRulerStateChanged;
  final ValueChanged<StemProtractorState> onProtractorStateChanged;
  final VoidCallback onCloseRuler;
  final VoidCallback onCloseProtractor;
  final ValueChanged<CanvasCardModel>? onSolveWithAi;
  final ValueChanged<String>? onAskAiText;
  final ValueChanged<CanvasCardModel>? onExtractLatex;
  final void Function(List<InkStroke> finalStrokes, String cardId)? onSyncCardStrokes;
  final void Function(String masterCardId, int pageNumber, String? text, [CanvasCardModel? sourceCard])? onJumpToPdfSource;
  final ValueChanged<bool>? onHoverGraphPlotAreaChanged;
  final void Function(CanvasCardModel card, double? rawX, double? rawY)?
      onDragPositionPreview;

  const CanvasLayerStack({
    super.key,
    required this.note,
    this.openNoteIds,
    required this.backgroundType,
    this.isSettingsOpen = false,
    this.settings,
    required this.panNotifier,
    required this.zoomNotifier,
    required this.mousePosNotifier,
    required this.isInteractingNotifier,
    required this.committedStrokesNotifier,
    required this.activeStrokeUpdateNotifier,
    required this.selectionUpdateNotifier,
    required this.transientUpdateNotifier,
    required this.rulerUpdateNotifier,
    this.activeStroke,
    this.getActiveStroke,
    this.selectionState = const SelectionState(),
    this.getSelectionState,
    required this.strokesVersion,
    required this.transientPictureCache,
    required this.dragPictureCache,
    required this.laserEngine,
    required this.rulerState,
    required this.protractorState,
    required this.selectedCardId,
    required this.activeTool,
    required this.eraserRadius,
    required this.onUpdateCard,
    required this.onSelectCard,
    required this.onDeleteCard,
    required this.onDuplicateCard,
    this.onAddCard,
    required this.onRulerStateChanged,
    required this.onProtractorStateChanged,
    required this.onCloseRuler,
    required this.onCloseProtractor,
    this.onSolveWithAi,
    this.onAskAiText,
    this.onExtractLatex,
    this.onSyncCardStrokes,
    this.onJumpToPdfSource,
    this.onHoverGraphPlotAreaChanged,
    this.onDragPositionPreview,
  });

  @override
  State<CanvasLayerStack> createState() => _CanvasLayerStackState();
}

class _CanvasLayerStackState extends State<CanvasLayerStack> with TickerProviderStateMixin {
  late Listenable _dotGridRepaint;
  late final AnimationController _bgTransitionController;
  final ValueNotifier<double> _bgTransitionProgress = ValueNotifier<double>(1.0);
  CanvasBackgroundType? _prevBackgroundType;

  late final AnimationController _spacingAnimController;
  late final ValueNotifier<double> _animatedGridSpacing;
  double _spacingAnimStart = 28.0;
  double _spacingAnimEnd = 28.0;
  late Listenable _glowRepaint;
  late Listenable _transientRepaint;
  late Listenable _selectionRepaint;
  late Listenable _laserRepaint;
  late Listenable _rulerRepaint;
  late Listenable _activeStrokeRepaint;

  String? _lastCheckedBgPath;
  bool _lastBgFileExists = false;

  // Cache LRU da árvore de Cards das abas visitadas (até 5 abas) em um IndexedStack:
  // trocar entre abas já visitadas muda apenas 1 inteiro (`index`) sem destruir nem
  // remontar CanvasCardWidgets, LaTeX (flutter_math_fork), imagens ou PDFs (< 1ms).
  static const int _maxCachedCardTabs = 5;
  final List<NoteDocument> _cachedCardNotes = [];
  final List<String> _lruTabOrder = [];
  final Map<String, ({ValueNotifier<Offset> pan, ValueNotifier<double> zoom})> _frozenTabCameras = {};

  ({ValueNotifier<Offset> pan, ValueNotifier<double> zoom}) _ensureFrozenCamera(NoteDocument note) {
    return _frozenTabCameras.putIfAbsent(
      note.id,
      () => (
        pan: ValueNotifier<Offset>(Offset(note.panX, note.panY)),
        zoom: ValueNotifier<double>(note.zoomScale),
      ),
    );
  }

  void _disposeFrozenCamera(String noteId) {
    final entry = _frozenTabCameras.remove(noteId);
    if (entry != null) {
      entry.pan.dispose();
      entry.zoom.dispose();
    }
  }

  void _syncCachedCardTabs({NoteDocument? previousNote}) {
    final activeNote = widget.note;
    if (previousNote != null && previousNote.id != activeNote?.id) {
      final frozen = _ensureFrozenCamera(previousNote);
      frozen.pan.value = Offset(previousNote.panX, previousNote.panY);
      frozen.zoom.value = previousNote.zoomScale;
    }

    final openIds = widget.openNoteIds;
    if (openIds != null) {
      _cachedCardNotes.removeWhere((n) {
        final keep = openIds.contains(n.id) || n.id == activeNote?.id;
        if (!keep) {
          _lruTabOrder.remove(n.id);
          _disposeFrozenCamera(n.id);
        }
        return !keep;
      });
    }

    if (activeNote == null) return;

    final existingIdx = _cachedCardNotes.indexWhere((n) => n.id == activeNote.id);
    if (existingIdx == -1) {
      _cachedCardNotes.add(activeNote);
    } else if (!identical(_cachedCardNotes[existingIdx], activeNote)) {
      _cachedCardNotes[existingIdx] = activeNote;
    }

    _lruTabOrder.remove(activeNote.id);
    _lruTabOrder.add(activeNote.id);

    while (_cachedCardNotes.length > _maxCachedCardTabs && _lruTabOrder.isNotEmpty) {
      final evictId = _lruTabOrder.first;
      if (evictId == activeNote.id) break;
      _lruTabOrder.removeAt(0);
      _cachedCardNotes.removeWhere((n) => n.id == evictId);
      _disposeFrozenCamera(evictId);
    }
  }

  @override
  void initState() {
    super.initState();
    final initialSpacing = widget.note?.gridSpacing ?? widget.settings?.gridSpacing ?? 28.0;
    _spacingAnimStart = initialSpacing;
    _spacingAnimEnd = initialSpacing;
    _animatedGridSpacing = ValueNotifier<double>(initialSpacing);

    _bgTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        _bgTransitionProgress.value =
            Curves.easeOutCubic.transform(_bgTransitionController.value);
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _prevBackgroundType = null;
          _bgTransitionProgress.value = 1.0;
        }
      });

    _spacingAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        final t = Curves.easeOutCubic.transform(_spacingAnimController.value);
        _animatedGridSpacing.value =
            _spacingAnimStart + (_spacingAnimEnd - _spacingAnimStart) * t;
      });

    _rebuildListenables();
    _syncCachedCardTabs();
  }

  @override
  void dispose() {
    _bgTransitionController.dispose();
    _bgTransitionProgress.dispose();
    _spacingAnimController.dispose();
    _animatedGridSpacing.dispose();
    for (final entry in _frozenTabCameras.values) {
      entry.pan.dispose();
      entry.zoom.dispose();
    }
    _frozenTabCameras.clear();
    super.dispose();
  }

  void _rebuildListenables() {
    _dotGridRepaint = Listenable.merge([
      widget.panNotifier,
      widget.zoomNotifier,
      _bgTransitionProgress,
      _animatedGridSpacing,
      MoscaroThemeController.instance,
    ]);
    _glowRepaint = Listenable.merge([
      widget.mousePosNotifier,
      widget.panNotifier,
      widget.zoomNotifier,
    ]);
    _transientRepaint = Listenable.merge([
      widget.panNotifier,
      widget.zoomNotifier,
      widget.transientUpdateNotifier,
    ]);
    _selectionRepaint = Listenable.merge([
      widget.panNotifier,
      widget.zoomNotifier,
      widget.selectionUpdateNotifier,
    ]);
    _laserRepaint = Listenable.merge([
      widget.laserEngine.repaintNotifier,
      widget.panNotifier,
      widget.zoomNotifier,
    ]);
    _rulerRepaint = Listenable.merge([
      widget.panNotifier,
      widget.zoomNotifier,
      widget.rulerUpdateNotifier,
    ]);
    _activeStrokeRepaint = Listenable.merge([
      widget.panNotifier,
      widget.zoomNotifier,
      widget.activeStrokeUpdateNotifier,
    ]);
  }

  @override
  void didUpdateWidget(covariant CanvasLayerStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.panNotifier != widget.panNotifier ||
        oldWidget.zoomNotifier != widget.zoomNotifier ||
        oldWidget.mousePosNotifier != widget.mousePosNotifier ||
        oldWidget.transientUpdateNotifier != widget.transientUpdateNotifier ||
        oldWidget.selectionUpdateNotifier != widget.selectionUpdateNotifier ||
        oldWidget.laserEngine != widget.laserEngine ||
        oldWidget.rulerUpdateNotifier != widget.rulerUpdateNotifier ||
        oldWidget.activeStrokeUpdateNotifier != widget.activeStrokeUpdateNotifier) {
      _rebuildListenables();
    }
    if (oldWidget.backgroundType != widget.backgroundType) {
      _prevBackgroundType = oldWidget.backgroundType;
      _bgTransitionProgress.value = 0.0;
      _bgTransitionController.forward(from: 0.0);
    }
    final newSpacing = widget.note?.gridSpacing ?? widget.settings?.gridSpacing ?? 28.0;
    if ((newSpacing - _spacingAnimEnd).abs() > 0.01) {
      _spacingAnimStart = _animatedGridSpacing.value;
      _spacingAnimEnd = newSpacing;
      _spacingAnimController.forward(from: 0.0);
    }
    if (!identical(oldWidget.note, widget.note) ||
        oldWidget.note?.id != widget.note?.id ||
        oldWidget.openNoteIds != widget.openNoteIds) {
      _syncCachedCardTabs(previousNote: oldWidget.note);
    }
  }

  bool _checkBgFileExists(String? path) {
    if (path == null || path.isEmpty) {
      _lastCheckedBgPath = path;
      _lastBgFileExists = false;
      return false;
    }
    if (_lastCheckedBgPath != path) {
      _lastCheckedBgPath = path;
      _lastBgFileExists = File(path).existsSync();
    }
    return _lastBgFileExists;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.note != null && !_cachedCardNotes.any((n) => n.id == widget.note!.id)) {
      _syncCachedCardTabs();
    }
    return ExcludeSemantics(
      child: Stack(
      children: [
        // Camada 0: Imagem de Fundo do Disco (Hardware Accelerated)
        ListenableBuilder(
          listenable: MoscaroThemeController.instance,
          builder: (context, _) {
              final themeCtrl = MoscaroThemeController.instance;
              final isImageMode = themeCtrl.backgroundMode == CanvasBackgroundMode.customImage ||
                  (themeCtrl.currentTheme.bgMode == CanvasBackgroundMode.customImage && themeCtrl.currentTheme.bgImagePath != null);
              final path = themeCtrl.customImagePath ?? themeCtrl.currentTheme.bgImagePath;
              final opacity = themeCtrl.customImageOpacity;

              if (isImageMode && _checkBgFileExists(path)) {
                return Positioned.fill(
                  child: Image.file(
                    File(path!),
                    fit: BoxFit.cover,
                    opacity: AlwaysStoppedAnimation(opacity),
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),

        // Camada 1: Fundo (DotGrid / Linhas / Branco) com suporte a Temas e Texturas STEM
        RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: CanvasDotGridPainter(
              panOffset: widget.panNotifier.value,
              zoomScale: widget.zoomNotifier.value,
              panNotifier: widget.panNotifier,
              zoomNotifier: widget.zoomNotifier,
              themeController: MoscaroThemeController.instance,
              mousePosition: null, // Passado null para desativar o CPU loop lento
              backgroundType: widget.backgroundType,
              previousBackgroundType: _prevBackgroundType,
              transitionNotifier: _bgTransitionProgress,
              spacingNotifier: _animatedGridSpacing,
              gridSpacing: widget.note?.gridSpacing ?? widget.settings?.gridSpacing ?? 28.0,
              enableMouseGlow: false,
              mouseGlowRadius: widget.settings?.mouseGlowRadius ?? 120.0,
              theme: MoscaroThemeController.instance.currentTheme,
              backgroundMode: MoscaroThemeController.instance.backgroundMode,
              customSolidColor: MoscaroThemeController.instance.customSolidColor,
              customGradientStart: MoscaroThemeController.instance.customGradientStart,
              customGradientEnd: MoscaroThemeController.instance.customGradientEnd,
              textureType: MoscaroThemeController.instance.textureType,
              repaint: _dotGridRepaint,
            ),
          ),
        ),

        // Camada 1.5: Efeito de Brilho Orgânico e Vivo dos Pontos do Dot Grid (O(K) acelerado)
        if ((widget.settings?.enableMouseGlow ?? true) && widget.backgroundType == CanvasBackgroundType.dotGrid)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: InteractiveDotGridGlowPainter(
                    mousePosNotifier: widget.mousePosNotifier,
                    panNotifier: widget.panNotifier,
                    zoomNotifier: widget.zoomNotifier,
                    gridSpacing: widget.note?.gridSpacing ?? widget.settings?.gridSpacing ?? 28.0,
                    glowRadius: widget.settings?.mouseGlowRadius ?? 140.0,
                    glowColor: MoscaroThemeController.instance.currentTheme.mouseGlowColor,
                    backgroundType: widget.backgroundType,
                    isDark: !MoscaroTokens.isLight,
                    repaint: _glowRepaint,
                  ),
                ),
              ),
            ),
          ),


        // Camada 2: Traços Confirmados (Otimizada para 144 FPS constante com isolamento de drag)
        if (widget.note != null)
          _OptimizedCommittedStrokesLayer(
            note: widget.note!,
            panNotifier: widget.panNotifier,
            zoomNotifier: widget.zoomNotifier,
            committedStrokesNotifier: widget.committedStrokesNotifier,
            isInteractingNotifier: widget.isInteractingNotifier,
            selectionUpdateNotifier: widget.selectionUpdateNotifier,
            getSelectionState: widget.getSelectionState,
            selectionState: widget.selectionState,
          ),

        // Camada 2.5: Traços Transitórios
        IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: TransientStrokesPainter(
                cache: widget.transientPictureCache,
                panOffset: widget.panNotifier.value,
                zoomScale: widget.zoomNotifier.value,
                panNotifier: widget.panNotifier,
                zoomNotifier: widget.zoomNotifier,
                updateNotifier: widget.transientUpdateNotifier,
                repaint: _transientRepaint,
              ),
            ),
          ),
        ),


        // Camada 4: Overlay de Seleção
        if (!widget.isSettingsOpen && widget.note != null)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: SelectionOverlayPainter(
                  selectionState: widget.selectionState,
                  getSelectionState: widget.getSelectionState ?? (() => widget.selectionState),
                  note: widget.note!,
                  panOffset: widget.panNotifier.value,
                  zoomScale: widget.zoomNotifier.value,
                  panNotifier: widget.panNotifier,
                  zoomNotifier: widget.zoomNotifier,
                  repaintNotifier: widget.selectionUpdateNotifier,
                  dragCache: widget.dragPictureCache,
                  repaint: _selectionRepaint,
                ),
              ),
            ),
          ),

        // Camada 5: Cursor Halo da Borracha (Sub-camada isolada ultra-fluida sem widget rebuilds)
        if (!widget.isSettingsOpen && widget.activeTool == 'eraser')
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _EraserHaloPainter(
                    mousePosNotifier: widget.mousePosNotifier,
                    radius: widget.eraserRadius,
                  ),
                ),
              ),
            ),
          ),

        // Camada 6: Laser Pointer
        if (!widget.isSettingsOpen)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: LaserPointerPainter(
                  engine: widget.laserEngine,
                  panNotifier: widget.panNotifier,
                  zoomNotifier: widget.zoomNotifier,
                  repaint: _laserRepaint,
                ),
              ),
            ),
          ),

        // Camada 7: Régua STEM
        if (!widget.isSettingsOpen && widget.rulerState.isVisible)
          ListenableBuilder(
            listenable: _rulerRepaint,
            builder: (context, _) {
              final pan = widget.panNotifier.value;
              final zoom = widget.zoomNotifier.value;
              return TweenAnimationBuilder<double>(
                key: const ValueKey('ruler_fade_entrance'),
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                builder: (context, t, child) => Transform.scale(
                  scale: 0.94 + (0.06 * t),
                  child: child,
                ),
                child: StemRulerWidget(
                  state: widget.rulerState,
                  panOffset: pan,
                  zoomScale: zoom,
                  onStateChanged: widget.onRulerStateChanged,
                  onClose: widget.onCloseRuler,
                ),
              );
            },
          ),

        // Camada 7.1: Transferidor STEM
        if (widget.protractorState.isVisible)
          ListenableBuilder(
            listenable: _rulerRepaint,
            builder: (context, _) {
              final pan = widget.panNotifier.value;
              final zoom = widget.zoomNotifier.value;
              return TweenAnimationBuilder<double>(
                key: const ValueKey('protractor_fade_entrance'),
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                builder: (context, t, child) => Transform.scale(
                  scale: 0.94 + (0.06 * t),
                  child: child,
                ),
                child: StemProtractorWidget(
                  state: widget.protractorState,
                  panOffset: pan,
                  zoomScale: zoom,
                  onStateChanged: widget.onProtractorStateChanged,
                  onClose: widget.onCloseProtractor,
                ),
              );
            },
          ),

        if (widget.note != null && _cachedCardNotes.isNotEmpty)
          IndexedStack(
            index: _cachedCardNotes
                .indexWhere((n) => n.id == widget.note!.id)
                .clamp(0, _cachedCardNotes.length - 1),
            sizing: StackFit.expand,
            children: _cachedCardNotes.map((tabNote) {
              final isCurrent = tabNote.id == widget.note!.id;
              final frozen = _ensureFrozenCamera(tabNote);
              return KeyedSubtree(
                key: ValueKey('cards_layer_tab_${tabNote.id}'),
                child: TickerMode(
                  enabled: isCurrent,
                  child: CanvasCardsLayer(
                    isActive: isCurrent,
                    cards: tabNote.cards,
                    getAttachedStrokes: (ids) => ids.map((id) => tabNote.getStroke(id)).whereType<InkStroke>().toList(),
                    activeTool: isCurrent ? widget.activeTool : 'pen',
                    selectedCardId: isCurrent ? widget.selectedCardId : null,
                    selectionState: isCurrent ? widget.selectionState : const SelectionState(),
                    getSelectionState: isCurrent ? (widget.getSelectionState ?? (() => widget.selectionState)) : null,
                    selectionUpdateNotifier: isCurrent ? widget.selectionUpdateNotifier : null,
                    panNotifier: isCurrent ? widget.panNotifier : frozen.pan,
                    zoomNotifier: isCurrent ? widget.zoomNotifier : frozen.zoom,
                    onUpdateCard: widget.onUpdateCard,
                    onSelectCard: widget.onSelectCard,
                    onDeleteCard: widget.onDeleteCard,
                    onDuplicateCard: widget.onDuplicateCard,
                    onAddCard: widget.onAddCard,
                    onSolveWithAi: widget.onSolveWithAi,
                    onAskAiText: widget.onAskAiText,
                    onExtractLatex: widget.onExtractLatex,
                    onSyncCardStrokes: widget.onSyncCardStrokes,
                    onJumpToPdfSource: widget.onJumpToPdfSource,
                    onHoverGraphPlotAreaChanged: widget.onHoverGraphPlotAreaChanged,
                    onDragPositionPreview: widget.onDragPositionPreview,
                  ),
                ),
              );
            }).toList(),
          ),

        // Camada 8.5: Traço Ativo da Caneta (Zero Widget Rebuild — repinta direto no RenderObject a 180+ FPS)
        if (!widget.isSettingsOpen && widget.note != null)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  willChange: true,
                  painter: ActiveStrokePainter(
                    activeStroke: widget.activeStroke,
                    getActiveStroke: widget.getActiveStroke,
                    updateNotifier: widget.activeStrokeUpdateNotifier,
                    panOffset: widget.panNotifier.value,
                    zoomScale: widget.zoomNotifier.value,
                    panNotifier: widget.panNotifier,
                    zoomNotifier: widget.zoomNotifier,
                    repaint: _activeStrokeRepaint,
                  ),
                ),
              ),
            ),
          ),
      ],
      ),
    );
  }
}

class _EraserHaloPainter extends CustomPainter {
  final ValueNotifier<Offset?> mousePosNotifier;
  final double radius;
  final Paint _fillPaint = Paint()
    ..color = const Color(0x2200E1FF)
    ..style = PaintingStyle.fill;
  final Paint _strokePaint = Paint()
    ..color = const Color(0x8800E1FF)
    ..strokeWidth = 1.5
    ..style = PaintingStyle.stroke;

  _EraserHaloPainter({required this.mousePosNotifier, required this.radius})
      : super(repaint: mousePosNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final pos = mousePosNotifier.value;
    if (pos == null) return;
    canvas.drawCircle(pos, radius, _fillPaint);
    canvas.drawCircle(pos, radius, _strokePaint);
  }

  @override
  bool shouldRepaint(covariant _EraserHaloPainter oldDelegate) {
    return oldDelegate.radius != radius || oldDelegate.mousePosNotifier != mousePosNotifier;
  }
}

class _OptimizedCommittedStrokesLayer extends StatefulWidget {
  final NoteDocument note;
  final ValueNotifier<Offset> panNotifier;
  final ValueNotifier<double> zoomNotifier;
  final ValueNotifier<int> committedStrokesNotifier;
  final ValueNotifier<bool> isInteractingNotifier;
  final ValueNotifier<int>? selectionUpdateNotifier;
  final SelectionState Function()? getSelectionState;
  final SelectionState selectionState;

  const _OptimizedCommittedStrokesLayer({
    required this.note,
    required this.panNotifier,
    required this.zoomNotifier,
    required this.committedStrokesNotifier,
    required this.isInteractingNotifier,
    this.selectionUpdateNotifier,
    this.getSelectionState,
    required this.selectionState,
  });

  @override
  State<_OptimizedCommittedStrokesLayer> createState() => _OptimizedCommittedStrokesLayerState();
}

class _OptimizedCommittedStrokesLayerState extends State<_OptimizedCommittedStrokesLayer> {
  final ValueNotifier<int> _hideStateNotifier = ValueNotifier<int>(0);
  bool _lastHideSelected = false;
  Set<String>? _lastSelectedIds;
  Set<String>? _cachedHiddenIds;
  int _lastCachedStrokesVersion = -1;
  int _lastCachedHideVersion = -1;

  @override
  void initState() {
    super.initState();
    widget.selectionUpdateNotifier?.addListener(_onSelectionUpdate);
  }

  @override
  void didUpdateWidget(covariant _OptimizedCommittedStrokesLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionUpdateNotifier != widget.selectionUpdateNotifier) {
      oldWidget.selectionUpdateNotifier?.removeListener(_onSelectionUpdate);
      widget.selectionUpdateNotifier?.addListener(_onSelectionUpdate);
    }
    if (oldWidget.note != widget.note) {
      _lastCachedStrokesVersion = -1;
    }
  }

  @override
  void dispose() {
    widget.selectionUpdateNotifier?.removeListener(_onSelectionUpdate);
    _hideStateNotifier.dispose();
    super.dispose();
  }

  void _onSelectionUpdate() {
    final activeSel = widget.getSelectionState?.call() ?? widget.selectionState;
    final hideSelected = activeSel.isDraggingSelection || activeSel.isTransforming;
    final selectedIds = activeSel.selectedStrokeIds;

    // Só dispara rebuild da Camada 2 se o status de ocultação mudou ou os IDs selecionados mudaram,
    // garantindo ZERO rebuilds da lista inteira de traços durante o arrasto contínuo do mouse.
    if (hideSelected != _lastHideSelected ||
        (_lastSelectedIds?.length != selectedIds.length) ||
        (_lastSelectedIds != null && !_lastSelectedIds!.containsAll(selectedIds))) {
      _lastHideSelected = hideSelected;
      _lastSelectedIds = Set<String>.from(selectedIds);
      _hideStateNotifier.value++;
    }
  }

  Set<String>? _resolveHiddenStrokeIds(SelectionState activeSel, bool hideSelected) {
    final currentStrokesVer = widget.committedStrokesNotifier.value;
    final currentHideVer = _hideStateNotifier.value;
    if (_lastCachedStrokesVersion == currentStrokesVer && _lastCachedHideVersion == currentHideVer) {
      return _cachedHiddenIds;
    }
    _lastCachedStrokesVersion = currentStrokesVer;
    _lastCachedHideVersion = currentHideVer;

    final attachedIds = <String>{};
    for (final card in widget.note.cards) {
      if (card.cardType == CardType.media && card.isDrawOverMode == true) {
        attachedIds.addAll(card.attachedStrokeIds);
      } else if (card.cardType == CardType.pdf) {
        final activePage = card.currentPdfPage;
        final pageStrokes = card.pageAttachedStrokeIds[activePage];
        if (pageStrokes != null && pageStrokes.isNotEmpty) {
          attachedIds.addAll(pageStrokes);
        }
      }
    }
    if (hideSelected) {
      _cachedHiddenIds = {...activeSel.selectedStrokeIds, ...attachedIds};
    } else {
      _cachedHiddenIds = attachedIds.isNotEmpty ? attachedIds : null;
    }
    return _cachedHiddenIds;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.committedStrokesNotifier,
        _hideStateNotifier,
        widget.isInteractingNotifier,
      ]),
      builder: (context, _) {
        final activeSel = widget.getSelectionState?.call() ?? widget.selectionState;
        final hideSelected = activeSel.isDraggingSelection || activeSel.isTransforming;
        final isInteracting = widget.isInteractingNotifier.value;

        return IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              isComplex: true,
              willChange: isInteracting,
              painter: CommittedStrokesPainter(
                strokes: widget.note.strokes,
                strokesCount: widget.note.strokes.length,
                strokesVersion: widget.committedStrokesNotifier.value,
                hiddenStrokeIds: _resolveHiddenStrokeIds(activeSel, hideSelected),
                panOffset: widget.panNotifier.value,
                zoomScale: widget.zoomNotifier.value,
                panNotifier: widget.panNotifier,
                zoomNotifier: widget.zoomNotifier,
                pictureCache: widget.note.pictureCache,
                isInteracting: isInteracting,
                repaint: Listenable.merge([
                  widget.panNotifier,
                  widget.zoomNotifier,
                  widget.committedStrokesNotifier,
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
