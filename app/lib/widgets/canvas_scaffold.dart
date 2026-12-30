import 'dart:math' as math;
import 'dart:async';
import 'canvas_snap_guides_overlay.dart';
import '../models/table_models.dart';
import '../services/table_markdown_parser.dart';
import 'table/table_card_contextual_bar.dart';
import '../services/ai/home_ai_chat_controller.dart';
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'moscaro_window_title_bar.dart';
import 'note_type_picker_dialog.dart';
import '../controllers/canvas_input_context.dart';
import '../controllers/canvas_selection_controller.dart';
import '../controllers/pdf_provenance_highlight_controller.dart';
import 'canvas_input_router.dart';
import 'canvas_layer_stack.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'canvas_dot_grid_painter.dart';
import 'toolbar_pill.dart';
import 'moscaro_morph_container.dart';
import 'pen_slots_sub_bar.dart';
import 'ai_sidebar.dart';
import 'note_tab_bar.dart';
import 'canvas/canvas_minimap_widget.dart';
import 'note_sidebar.dart';
import 'note_models.dart';
import 'split_media/split_media_note_view.dart';
import 'ink_models.dart';
import 'canvas_layers.dart';
import '../models/bar_orientation.dart';
import 'ephemeral_zoom_toast.dart';
import 'selection_models.dart';
import 'bulk_selection_dock.dart';
import 'selection_overlay_painter.dart';
import 'selection_action_bar.dart';
import 'selection_sub_bar.dart';
import 'eraser_sub_bar.dart';
import 'shapes_sub_bar.dart';
import 'canvas_background_sub_bar.dart';
import 'laser_pointer.dart';
import 'smart_shapes.dart';
import 'stem_ruler_model.dart';
import 'stem_protractor_model.dart';
import 'ruler_sub_bar.dart';
import 'settings_models.dart';
import 'settings_tab_bar.dart';
import '../theme/moscaro_theme_controller.dart';
import '../services/settings_service.dart';
import '../services/workspace_storage_service.dart';
import '../services/app_session_service.dart';
import 'undo_commands.dart';
import 'moscaro_glass_popup_menu.dart';
import 'modals/media_source_picker_sheet.dart';
import 'canvas_media_loading_pulse.dart';
import '../dev_hub/dev_hub_server.dart';
import '../models/canvas_card_model.dart';
import '../models/card_annotation_models.dart';
import 'card_format_floating_pill.dart';
import 'pdf_card_floating_pill.dart';
import 'contextual_bar_ghost_preview.dart';
import 'media_lightbox_modal.dart';
import 'cards_sub_bar.dart';
import 'movable_toolbar_container.dart';
import '../controllers/floating_toolbar_dock_controller.dart';
import '../controllers/floating_bars_spatial_coordinator.dart';
import '../models/ai_message_model.dart';
import '../models/ai_provider_models.dart';
import '../models/cas_models.dart';
import '../models/graph_models.dart';
import '../services/ai/ai_model_discovery_service.dart';
import '../services/cas/math_region_recognizer_service.dart';
import 'cas/math_region_selection_overlay.dart';
import 'cas/math_solver_popover.dart';
import 'graph/graph_card_contextual_bar.dart';
import 'graph/graph_plotter_popover.dart';
import '../services/ai_service_bridge.dart';
import 'cards_debug_overlay.dart';
import '../services/cards_telemetry_controller.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:pasteboard/pasteboard.dart';
import 'markdown_latex_block_view.dart';
import '../services/pdf_document_service.dart';
import '../services/media_compression_service.dart';
import 'canvas_area_selection_overlay.dart';
import 'debug/performance_debug_hud.dart';
import '../services/diagnostics_override_controller.dart';
import '../services/vm_service_client.dart';
import '../services/canvas_clipboard_service.dart';
import '../services/canvas_media_ocr_service.dart';
import '../controllers/pen_slots_controller.dart';
import '../controllers/canvas_history_controller.dart';
import '../services/sync/blob_cas_service.dart';
import '../services/sync/family_sync_controller.dart';
import 'settings_overlay_view.dart';
import '../services/screen_wakelock_service.dart';

class CanvasHomeScreen extends StatefulWidget {
  final NoteDocument? initialNote;
  final List<String>? initialOpenNoteIds;
  final void Function(List<String> activeTabIds)? onBackToHome;

  const CanvasHomeScreen({
    super.key,
    this.initialNote,
    this.initialOpenNoteIds,
    this.onBackToHome,
  });

  @override
  State<CanvasHomeScreen> createState() => _CanvasHomeScreenState();
}

class _CanvasHomeScreenState extends State<CanvasHomeScreen> with TickerProviderStateMixin, WidgetsBindingObserver implements CanvasInputContext {
  // Estado de Documentos e Notas
  final List<NoteDocument> _notes = [];
  final List<String> _activeNoteIds = [];
  String? _selectedNoteId;
  final ValueNotifier<bool> _isSidebarOpenNotifier = ValueNotifier(false);
  bool get _isSidebarOpen => _isSidebarOpenNotifier.value;
  set _isSidebarOpen(bool val) => _isSidebarOpenNotifier.value = val;
  bool _isMinimapOpen = false;

  // Motor do Ponteiro Laser
  final LaserPointerEngine _laserEngine = LaserPointerEngine();

  // Estado de Navegação do Canvas Desacoplado (144Hz Zero-Rebuild)
  final ValueNotifier<Offset> _panNotifier = ValueNotifier(Offset.zero);
  final ValueNotifier<double> _zoomNotifier = ValueNotifier(1.0);
  final ValueNotifier<Offset?> _mousePosNotifier = ValueNotifier(null);
  CanvasBackgroundType _currentBackground = CanvasBackgroundType.dotGrid;

  Offset get _panOffset => _panNotifier.value;
  double get _zoomScale => _zoomNotifier.value;

  // Animação de Retorno à Zona Segura (4º Quadrante: x >= 0, y >= 0)
  late AnimationController _bounceController;
  Animation<Offset>? _bounceAnimation;
  Timer? _scrollBounceTimer;

  // Estado de Ferramentas & Sub-Barra de Canetas Vivas
  final ValueNotifier<String> _activeToolNotifier = ValueNotifier('pen');
  String get _activeTool => _activeToolNotifier.value;
  set _activeTool(String val) => _activeToolNotifier.value = val;
  final ValueNotifier<bool> _isPenSubBarVisibleNotifier = ValueNotifier(true);
  bool get _isPenSubBarVisible => _isPenSubBarVisibleNotifier.value;
  set _isPenSubBarVisible(bool val) => _isPenSubBarVisibleNotifier.value = val;

  List<PenSlotPreset> get _penSlots => PenSlotsController.instance.slots;
  String get _activeSlotId => PenSlotsController.instance.activeSlotId;

  // Histórico Universal de Desfazer/Refazer (Command Pattern)
  final AppUndoManager _undoManager = AppUndoManager();
  int _strokesVersion = 0;

  final ValueNotifier<bool> _isAIOpenNotifier = ValueNotifier(false);
  bool get _isAIOpen => _isAIOpenNotifier.value;
  set _isAIOpen(bool val) => _isAIOpenNotifier.value = val;
  final ValueNotifier<double> _aiSidebarWidthNotifier = ValueNotifier(SettingsService.instance.settings.aiSidebarWidth);
  final ValueNotifier<bool> _isAiSidebarResizingNotifier = ValueNotifier(false);
  final List<AiMessage> _aiMessages = [];
  final ValueNotifier<int> _aiChatRevisionNotifier = ValueNotifier<int>(0);
  bool _isAiStreaming = false;
  StreamSubscription<String>? _aiStreamSubscription;
  AiModelDefinition _activeAiModel = AiModelDefinition.allModels.first;
  AiScopeType _activeAiScope = AiScopeType.activeNote;
  bool _isDebugCardsOverlayVisible = false;
  final GlobalKey<AiSidebarState> _aiSidebarKey = GlobalKey<AiSidebarState>();
  final GlobalKey _canvasRepaintBoundaryKey = GlobalKey();
  bool _isSelectingAreaForAi = false;
  bool _isSelectingAreaForCas = false;
  bool _isRecognizingCas = false;
  bool _isPlottingLasso = false;
  final ValueNotifier<({double? x, double? y})> _snapGuidesNotifier =
      ValueNotifier((x: null, y: null));
  Timer? _snapGuideClearTimer;
  Offset? _lastSnapPreviewPos;
  int _lastSnapPreviewMs = 0;
  MathRegionSelection? _activeCasSelection;
  MathRecognitionResult? _activeCasRecognition;
  Offset? _casPopoverOffset;
  Offset? _pendingMediaCanvasPoint;
  bool _isGraphPopoverOpen = false;
  String? _graphPopoverInitialExpression;
  GraphCardData? _graphPopoverInitialData;
  bool _isHoveringGraphPlotArea = false;

  // Desenhos / Escrita Manual do traço ativo
  final ValueNotifier<int> _activeStrokeUpdateNotifier = ValueNotifier(0);

  // Estado da Ferramenta de Seleção (Área Retangular, Laço e Tap-to-Select)
  SelectionType _selectionType = SelectionType.rectangle;
  EraserConfig _eraserConfig = const EraserConfig();
  SelectionState _selectionState = SelectionState.empty();
  final ValueNotifier<int> _selectionUpdateNotifier = ValueNotifier(0);
  final ValueNotifier<int> _committedStrokesNotifier = ValueNotifier(0);
  ValueNotifier<int> get _strokeUpdateNotifier => _committedStrokesNotifier;
  final ValueNotifier<int> _canvasUpdateNotifier = ValueNotifier(0);
  final SelectedStrokesPictureCache _dragPictureCache = SelectedStrokesPictureCache();
  final TransientStrokesPictureCache _transientPictureCache = TransientStrokesPictureCache();
  final ValueNotifier<int> _transientUpdateNotifier = ValueNotifier(0);

  // Estado de Formas Geométricas & Smart Shapes (Draw & Hold)
  ShapeType _activeShapeType = ShapeType.line;
  Timer? _drawAndHoldTimer;
  // Estado das Ferramentas de Medição STEM (Régua e Transferidor - Fase 5.2)
  MeasurementToolType _activeMeasurementTool = MeasurementToolType.ruler;
  final ValueNotifier<bool> _isMeasurementSubBarVisibleNotifier = ValueNotifier(false);
  bool get _isMeasurementSubBarVisible => _isMeasurementSubBarVisibleNotifier.value;
  set _isMeasurementSubBarVisible(bool val) => _isMeasurementSubBarVisibleNotifier.value = val;
  StemRulerState _rulerState = const StemRulerState(isVisible: false);
  StemProtractorState _protractorState = const StemProtractorState(isVisible: false);
  final ValueNotifier<int> _rulerUpdateNotifier = ValueNotifier(0);

  final ValueNotifier<bool> _isGridMenuOpenNotifier = ValueNotifier(false);
  bool get _isGridMenuOpen => _isGridMenuOpenNotifier.value;
  set _isGridMenuOpen(bool val) => _isGridMenuOpenNotifier.value = val;
  double _keyboardPanShift = 0.0;
  // Estado dos Cards do Canvas (Fase 11)
  final ValueNotifier<bool> _isCardsSubBarVisibleNotifier = ValueNotifier(false);
  bool get _isCardsSubBarVisible => _isCardsSubBarVisibleNotifier.value;
  set _isCardsSubBarVisible(bool val) => _isCardsSubBarVisibleNotifier.value = val;
  CardTypePreset? _activeCardPreset;
  final ValueNotifier<String?> _selectedCardIdNotifier = ValueNotifier(null);
  String? get _selectedCardId => _selectedCardIdNotifier.value;
  set _selectedCardId(String? val) => _selectedCardIdNotifier.value = val;
  double _smoothedPressure = 0.6;
  int _lastPointerTimestampMs = 0;
  Offset? _lastPointerCanvasPoint;

  // Interação (Renderização Híbrida)
  final ValueNotifier<bool> _isInteractingNotifier = ValueNotifier(false);
  Offset? _lastSelectionBarPan;
  double? _lastSelectionBarZoom;
  Offset? _lastGraphBarPan;
  double? _lastGraphBarZoom;
  final ValueNotifier<Offset?> _casPopoverOffsetNotifier = ValueNotifier(null);
  Timer? _interactionTimer;

  // --- CanvasInputContext Implementation ---
  @override
  NoteDocument? get currentNote => _currentNote;
  @override
  String get activeTool => _activeTool;
  @override
  void setActiveTool(String tool) => _activeTool = tool;
  @override
  SelectionState get selectionState => _selectionState;
  @override
  SelectionType get selectionType => _selectionType;
  @override
  Offset get panOffset => _panOffset;
  @override
  double get zoomScale => _zoomScale;
  @override
  Offset? get mousePos => _mousePosNotifier.value;
  @override
  double get smoothedPressure => _smoothedPressure;
  @override
  int get lastPointerTimestampMs => _lastPointerTimestampMs;
  @override
  Offset? get lastPointerCanvasPoint => _lastPointerCanvasPoint;
  @override
  ShapeType get activeShapeType => _activeShapeType;
  @override
  bool get isGridMenuOpen => _isGridMenuOpen;
  @override
  StemRulerState get rulerState => _rulerState;
  @override
  StemProtractorState get protractorState => _protractorState;
  @override
  String? get selectedCardId => _selectedCardId;

  @override
  LaserPointerEngine get laserEngine => _laserEngine;

  @override
  void insertCardAt(Offset canvasPoint) {
    _insertCardAtPosition(canvasPoint, preset: _activeCardPreset);
  }

  @override
  void updateSelectionState(SelectionState state) {
    final bool finishedBulkCardTransform =
        (_selectionState.isDraggingSelection || _selectionState.transformBounds != null) &&
            !state.isDraggingSelection &&
            state.transformBounds == null &&
            state.selectedCardIds.isNotEmpty;
    _selectionState = state;
    CanvasSelectionController.instance.updateState(state);
    final bool isBulkSelection =
        !state.isSelectingArea && (state.selectedCardIds.length + state.selectedStrokeIds.length) > 1;
    if (!state.isSelectingArea && state.selectedCardIds.length == 1 && state.selectedStrokeIds.isEmpty) {
      if (_selectedCardId != state.selectedCardIds.first) {
        setState(() {
          _selectedCardId = state.selectedCardIds.first;
        });
      } else if (finishedBulkCardTransform) {
        setState(() {});
      }
    } else if (state.isEmpty || isBulkSelection) {
      if (_selectedCardId != null || finishedBulkCardTransform) {
        setState(() {
          _selectedCardId = null;
        });
      }
    } else if (finishedBulkCardTransform) {
      setState(() {});
    }
    _selectionUpdateNotifier.value++;
  }
  @override
  void triggerSelectionUpdate() {
    _selectionUpdateNotifier.value++;
  }
  @override
  void setInteracting() {
    _setInteracting();
  }
  @override
  void triggerHapticFeedback() {
    HapticFeedback.lightImpact();
  }
  @override
  void updateSmoothedPressure(double pressure) {
    _smoothedPressure = pressure;
  }
  @override
  void updatePointerInfo(int timestampMs, Offset? canvasPoint) {
    _lastPointerTimestampMs = timestampMs;
    _lastPointerCanvasPoint = canvasPoint;
  }
  @override
  void pushCommand(UndoCommand command, {required bool execute, NoteDocument? note}) {
    if (note != null) {
      _undoManager.pushCommand(command, execute: execute, note: note);
    }
  }
  @override
  void scheduleAutoSave() {
    if (_currentNote != null) {
      WorkspaceStorageService.instance.scheduleAutoSave(_currentNote!);
    }
  }
  @override
  void incrementStrokesVersion() {
    _strokesVersion++;
  }
  @override
  void incrementCommittedStrokes() {
    _committedStrokesNotifier.value++;
    if (_selectionState.selectedCardIds.isNotEmpty) {
      setState(() {});
    }
  }
  @override
  void selectCard(String? id) {
    if (_selectedCardId != id) {
      setState(() {
        _selectedCardId = id;
        if (id == null && _selectionState.selectedCardIds.isNotEmpty) {
          _selectionState = SelectionState.empty();
        }
      });
      _selectedCardIdNotifier.value = id;
      _canvasUpdateNotifier.value++;
    }
  }
  @override
  void hideUIElementsOnInteraction() {
    if (!_isCardsSubBarVisible && !_isGridMenuOpen && !_isSettingsOpen) {
      return;
    }
    _isCardsSubBarVisible = false;
    _isGridMenuOpen = false;
    _isSettingsOpen = false;
  }
  // -----------------------------------------

  int _lastInteractionMs = 0;

  void _setInteracting() {
    _lastInteractionMs = DateTime.now().millisecondsSinceEpoch;
    ScreenWakelockService.instance.reportUserActivity();
    if (!_isInteractingNotifier.value) {
      _isInteractingNotifier.value = true;
    }
    if (_interactionTimer == null || !_interactionTimer!.isActive) {
      _scheduleInteractionEnd(160);
    }
  }

  void _scheduleInteractionEnd(int delayMs) {
    _interactionTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      final elapsed = DateTime.now().millisecondsSinceEpoch - _lastInteractionMs;
      if (elapsed < 150) {
        _scheduleInteractionEnd(160 - elapsed);
      } else {
        _isInteractingNotifier.value = false;
      }
    });
  }

  // Clipboard gerenciado pelo CanvasClipboardService isolado
  int _globalCounter = 0;
  Timer? _telemetrySyncTimer;
  final Map<String, InkStroke> _pendingErasures = {};
  bool _eraseCommitScheduled = false;
  DateTime? _lastLifecyclePersistAt;
  Offset? _pendingMousePos;
  bool _hasPendingMousePosUpdate = false;
  bool _mousePosFrameScheduled = false;
  final List<Offset> _pendingEraserSamples = [];
  Rect? _pendingEraserSweptBox;
  double _pendingEraserRadius = 16.0;
  EraserMode? _pendingEraserMode;
  NoteDocument? _pendingEraserNote;
  bool _eraserBatchScheduled = false;

  // Estado das Configurações do conNotes (Fase 6)
  AppSettingsState _settings = AppSettingsState.defaults();
  final ValueNotifier<bool> _isSettingsOpenNotifier = ValueNotifier(false);
  bool get _isSettingsOpen => _isSettingsOpenNotifier.value;
  set _isSettingsOpen(bool val) {
    if (val && _isAIOpen) {
      _isAIOpen = false;
    }
    _isSettingsOpenNotifier.value = val;
  }
  final ValueNotifier<SettingsCategory> _activeSettingsCategoryNotifier = ValueNotifier(SettingsCategory.visual);
  SettingsCategory get _activeSettingsCategory => _activeSettingsCategoryNotifier.value;
  set _activeSettingsCategory(SettingsCategory val) => _activeSettingsCategoryNotifier.value = val;

  bool _cameraDirtyForCurrentNote = false;

  bool _syncAiMessagesToNote([NoteDocument? targetNote, bool finalizeStreaming = false]) {
    final note = targetNote ?? _currentNote;
    if (note == null) return false;
    final nextMessages = finalizeStreaming
        ? _aiMessages.map((m) => m.isStreaming ? m.copyWith(isStreaming: false) : m).toList()
        : _aiMessages;
    final hasChanged = note.aiChatHistory.length != nextMessages.length ||
        _aiMessages.any((m) => m.isStreaming);
    if (!hasChanged) return false;
    note.aiChatHistory
      ..clear()
      ..addAll(nextMessages);
    note.updatedAt = DateTime.now();
    if (finalizeStreaming || !nextMessages.any((m) => m.isStreaming)) {
      FamilySyncController.instance.broadcastAiHistoryIfAllowed(note);
    }
    return true;
  }

  void _hydrateNoteIfNeeded(NoteDocument targetNote) {
    if (targetNote.isContentLoaded) {
      FloatingBarsSpatialCoordinator.instance.importNoteBarStates(
        targetNote.contextualBarStates,
      );
      _scheduleAdjacentTabsPrewarm();
      return;
    }
    WorkspaceStorageService.instance.ensureNoteLoaded(targetNote).then((hydrated) {
      if (!mounted || _selectedNoteId != hydrated.id) return;
      FloatingBarsSpatialCoordinator.instance.importNoteBarStates(
        hydrated.contextualBarStates,
        notify: false,
      );
      setState(() {
        _panNotifier.value = Offset(hydrated.panX, hydrated.panY);
        _zoomNotifier.value = hydrated.zoomScale;
        _currentBackground = hydrated.backgroundType;
        _cameraDirtyForCurrentNote = false;
        _aiMessages
          ..clear()
          ..addAll(hydrated.aiChatHistory);
        _aiChatRevisionNotifier.value++;
        _strokesVersion++;
        _committedStrokesNotifier.value++;
        _canvasUpdateNotifier.value++;
      });
      _scheduleAdjacentTabsPrewarm();
    });
  }

  void _loadSavedSettings() async {
    // Fast-path: `main()` já carregou SettingsService, MoscaroThemeController e o índice do Workspace.
    // Evita re-ler settings.json do disco e evita chamar MoscaroThemeController.initialize() de novo
    // (que disparava um rebuild completo da árvore inteira logo após o Frame 1!).
    if (WorkspaceStorageService.instance.isInitialized &&
        WorkspaceStorageService.instance.allNotes.isNotEmpty) {
      final current = _currentNote;
      if (current != null) {
        _hydrateNoteIfNeeded(current);
      }
      return;
    }

    final loaded = await SettingsService.instance.loadSettings();
    PenSlotsController.instance.initialize(loaded);
    MoscaroTokens.blurSigma = loaded.blurSigma;
    MoscaroThemeController.instance.initialize(
      themeId: loaded.activeThemeId,
      bgModeId: loaded.customBgMode,
      customSolidHex: loaded.customBgColorHex,
      customGradStartHex: loaded.customGradStartHex,
      customGradEndHex: loaded.customGradEndHex,
      textureId: loaded.customTextureType,
      imagePath: loaded.customImagePath,
      imageOpacity: loaded.customImageOpacity,
      customThemes: loaded.customThemes,
    );

    if (WorkspaceStorageService.instance.allNotes.isEmpty) {
      await WorkspaceStorageService.instance.initialize(
        customPath: loaded.workspaceDirectoryPath,
      );
    }

    final allNotes = WorkspaceStorageService.instance.allNotes;

    NoteDocument? defaultNote;
    if (allNotes.isEmpty) {
      defaultNote = await WorkspaceStorageService.instance.createNote(title: 'Anotações STEM');
    }

    final initialTarget = allNotes.isNotEmpty
        ? (widget.initialNote != null
            ? (_findNoteById(allNotes, widget.initialNote!.id) ?? widget.initialNote!)
            : allNotes.first)
        : null;

    if (mounted) {
      setState(() {
        if (allNotes.isNotEmpty) {
          _notes.clear();
          _notes.addAll(allNotes);
          final target = initialTarget ?? allNotes.first;
          _activeNoteIds.clear();
          if (widget.initialOpenNoteIds != null && widget.initialOpenNoteIds!.isNotEmpty) {
            for (final id in widget.initialOpenNoteIds!) {
              if (_findNoteById(allNotes, id) != null && !_activeNoteIds.contains(id)) {
                _activeNoteIds.add(id);
              }
            }
          }
          if (!_activeNoteIds.contains(target.id)) {
            _activeNoteIds.add(target.id);
          }
          final previousSelectedId = _selectedNoteId;
          _selectedNoteId = target.id;
          _panNotifier.value = Offset(target.panX, target.panY);
          _zoomNotifier.value = target.zoomScale;
          _currentBackground = target.backgroundType;
          _cameraDirtyForCurrentNote = false;
          if (_aiMessages.isEmpty || previousSelectedId != target.id) {
            _aiMessages
              ..clear()
              ..addAll(target.aiChatHistory);
            _aiChatRevisionNotifier.value++;
          }
        } else if (defaultNote != null) {
          _notes.clear();
          _notes.add(defaultNote);
          _activeNoteIds.clear();
          _activeNoteIds.add(defaultNote.id);
          _selectedNoteId = defaultNote.id;
          _currentBackground = defaultNote.backgroundType;
          _cameraDirtyForCurrentNote = false;
          _aiMessages
            ..clear()
            ..addAll(defaultNote.aiChatHistory);
          _aiChatRevisionNotifier.value++;
        }
        final savedEraserMode = EraserMode.values.firstWhere(
          (m) => m.name == loaded.lastEraserMode,
          orElse: () => EraserMode.stroke,
        );
        _eraserConfig = EraserConfig(
          mode: savedEraserMode,
          radius: loaded.lastEraserRadius,
          eraseHighlighterOnly: loaded.lastEraseHighlighterOnly,
        );
        _settings = loaded;
      });
      if (initialTarget != null) {
        _hydrateNoteIfNeeded(initialTarget);
      }
    }
  }

  void _updateSettings(AppSettingsState newSettings) {
    final themesToKeep = newSettings.customThemes.isNotEmpty
        ? newSettings.customThemes
        : MoscaroThemeController.instance.customThemes;
    final mergedSettings = newSettings.copyWith(customThemes: themesToKeep);

    MoscaroTokens.blurSigma = mergedSettings.blurSigma;
    MoscaroThemeController.instance.initialize(
      themeId: mergedSettings.activeThemeId,
      bgModeId: mergedSettings.customBgMode,
      customSolidHex: mergedSettings.customBgColorHex,
      customGradStartHex: mergedSettings.customGradStartHex,
      customGradEndHex: mergedSettings.customGradEndHex,
      textureId: mergedSettings.customTextureType,
      imagePath: mergedSettings.customImagePath,
      imageOpacity: mergedSettings.customImageOpacity,
      customThemes: themesToKeep,
    );
    setState(() {
      _settings = mergedSettings;
      if (_currentNote != null) {
        _currentNote?.pictureCache.invalidatePictures();
      }
      _committedStrokesNotifier.value++;
      _canvasUpdateNotifier.value++;
    });
    ScreenWakelockService.instance.syncWithSetting(mergedSettings.keepScreenAwake);
    SettingsService.instance.saveSettings(mergedSettings);
  }

  void _resetSettingsCategory() {
    final def = AppSettingsState.defaults();
    AppSettingsState updated = _settings;
    switch (_activeSettingsCategory) {
      case SettingsCategory.themes:
        updated = _settings.copyWith(
          activeThemeId: def.activeThemeId,
          customBgMode: def.customBgMode,
          customBgColorHex: def.customBgColorHex,
          customGradStartHex: def.customGradStartHex,
          customGradEndHex: def.customGradEndHex,
          customTextureType: def.customTextureType,
          customImagePath: def.customImagePath,
          customImageOpacity: def.customImageOpacity,
        );
        break;
      case SettingsCategory.visual:
        updated = _settings.copyWith(
          blurSigma: def.blurSigma,
          enableAuroraBorders: def.enableAuroraBorders,
          showTelemetryHud: def.showTelemetryHud,
        );
        break;
      case SettingsCategory.canvas:
        updated = _settings.copyWith(
          gridSpacing: def.gridSpacing,
          enableMouseGlow: def.enableMouseGlow,
          mouseGlowRadius: def.mouseGlowRadius,
        );
        break;
      case SettingsCategory.pen:
        updated = _settings.copyWith(
          rdpSmoothingTolerance: def.rdpSmoothingTolerance,
          pressureSensitivity: def.pressureSensitivity,
          drawAndHoldDurationMs: def.drawAndHoldDurationMs,
        );
        break;
      case SettingsCategory.measurement:
        updated = _settings.copyWith(
          angleSnapStepDegrees: def.angleSnapStepDegrees,
          inkSnapTolerance: def.inkSnapTolerance,
        );
        break;
      case SettingsCategory.shortcuts:
      case SettingsCategory.sync:
        break;
      case SettingsCategory.ai:
        updated = _settings.copyWith(
          geminiApiKey: def.geminiApiKey,
          openAiApiKey: def.openAiApiKey,
          claudeApiKey: def.claudeApiKey,
          ollamaEndpointUrl: def.ollamaEndpointUrl,
          activeAiModelId: def.activeAiModelId,
        );
        break;
    }
    _updateSettings(updated);
  }

  void _syncContextualBarStatesToNote(NoteDocument note) {
    final exported = FloatingBarsSpatialCoordinator.instance.exportNoteBarStates();
    note.contextualBarStates
      ..clear()
      ..addAll(exported);
  }

  void _handleContextualBarPersistentStateChanged() {
    final note = _currentNote;
    if (note == null || !note.isContentLoaded) return;
    _syncContextualBarStatesToNote(note);
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  @override
  void initState() {
    super.initState();
    _noteSwitchController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..value = 1.0;
    _noteSwitchController!.addStatusListener((status) {
      if (status == AnimationStatus.completed && _outgoingNoteSnapshot != null) {
        _outgoingNoteSnapshot?.dispose();
        _outgoingNoteSnapshot = null;
      }
    });
    FloatingBarsSpatialCoordinator.instance.onPersistentStateChanged =
        _handleContextualBarPersistentStateChanged;
    FamilySyncController.instance.onRemoteNoteMetaUpdated = (updatedNote) {
      if (!mounted || _currentNote?.id != updatedNote.id) return;
      setState(() {
        _currentBackground = updatedNote.backgroundType;
      });
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPendingHighlightTarget();
    });
    WidgetsBinding.instance.addObserver(this);
    final existingStorageNotes = WorkspaceStorageService.instance.allNotes;
    if (existingStorageNotes.isNotEmpty) {
      _notes.addAll(existingStorageNotes);
    }
    if (widget.initialOpenNoteIds != null) {
      for (final id in widget.initialOpenNoteIds!) {
        if (!_activeNoteIds.contains(id)) {
          _activeNoteIds.add(id);
        }
      }
    }
    if (widget.initialNote != null) {
      final initialResolved = _findNoteById(_notes, widget.initialNote!.id) ?? widget.initialNote!;
      if (!_notes.any((n) => n.id == initialResolved.id)) {
        _notes.add(initialResolved);
      }
      if (!_activeNoteIds.contains(initialResolved.id)) {
        _activeNoteIds.add(initialResolved.id);
      }
      _selectedNoteId = initialResolved.id;
      _panNotifier.value = Offset(initialResolved.panX, initialResolved.panY);
      _zoomNotifier.value = initialResolved.zoomScale;
      _currentBackground = initialResolved.backgroundType;
      _aiMessages
        ..clear()
        ..addAll(initialResolved.aiChatHistory);
      if (initialResolved.isContentLoaded) {
        FloatingBarsSpatialCoordinator.instance.importNoteBarStates(
          initialResolved.contextualBarStates,
          notify: false,
        );
      }
    } else if (_notes.isNotEmpty) {
      final first = _notes.first;
      if (!_activeNoteIds.contains(first.id)) {
        _activeNoteIds.add(first.id);
      }
      _selectedNoteId = first.id;
      _panNotifier.value = Offset(first.panX, first.panY);
      _zoomNotifier.value = first.zoomScale;
      _currentBackground = first.backgroundType;
      _aiMessages
        ..clear()
        ..addAll(first.aiChatHistory);
      if (first.isContentLoaded) {
        FloatingBarsSpatialCoordinator.instance.importNoteBarStates(
          first.contextualBarStates,
          notify: false,
        );
      }
    }
    final initialSettings = SettingsService.instance.currentSettings;
    _settings = initialSettings;
    PenSlotsController.instance.initialize(initialSettings);
    final savedModel = AiModelDiscoveryService.instance.resolveById(
      initialSettings.selectedAiModelId,
    );
    if (savedModel != null) {
      _activeAiModel = savedModel;
    }
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      AiModelDiscoveryService.instance.refreshModels(initialSettings).then((_) {
        if (!mounted) return;
        final refreshed = AiModelDiscoveryService.instance.resolveById(
          SettingsService.instance.currentSettings.selectedAiModelId,
        );
        if (refreshed != null) {
          _activeAiModel = refreshed;
        }
        _aiChatRevisionNotifier.value++;
      });
    });
    final initialEraserMode = EraserMode.values.firstWhere(
      (m) => m.name == initialSettings.lastEraserMode,
      orElse: () => EraserMode.stroke,
    );
    _eraserConfig = EraserConfig(
      mode: initialEraserMode,
      radius: initialSettings.lastEraserRadius,
      eraseHighlighterOnly: initialSettings.lastEraseHighlighterOnly,
    );
    _panNotifier.addListener(() {
      final note = _currentNote;
      if (note != null) {
        final next = _panNotifier.value;
        if (note.panX != next.dx || note.panY != next.dy) {
          note.panX = next.dx;
          note.panY = next.dy;
          _cameraDirtyForCurrentNote = true;
        }
      }
    });
    _zoomNotifier.addListener(() {
      final note = _currentNote;
      if (note != null) {
        final next = _zoomNotifier.value;
        if (note.zoomScale != next) {
          note.zoomScale = next;
          _cameraDirtyForCurrentNote = true;
        }
      }
    });
    _loadSavedSettings();

    _laserEngine.init(this);
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);

    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _bounceController.addListener(() {
      if (_bounceAnimation != null) {
        _panNotifier.value = _bounceAnimation!.value;
      }
    });

    // Configurar e Iniciar Servidor do Dev Hub fora do caminho crítico do Frame 1
    DevHubServer.instance.onInjectStrokes = (count) {
      _injectStressTestStrokes(count);
    };
    DevHubServer.instance.onForceGc = () {
      final note = _currentNote;
      note?.pictureCache.clear();
      setState(() {
        _strokesVersion++;
        _committedStrokesNotifier.value++;
      });
    };
    Future<void>.delayed(const Duration(seconds: 1), () {
      if (mounted) {
        DevHubServer.instance.start();
      }
    });

    // Sincronizar métricas do conNotes com o Dev Hub (10x por segundo apenas se houver clientes conectados)
    _telemetrySyncTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final note = _currentNote;
      if (note != null && DevHubServer.instance.hasClients) {
        // Usar contadores cacheados (zero-iteration, O(1))
        DevHubServer.instance.strokeCount = note.strokeCount;
        DevHubServer.instance.pointCount = note.pointCount;
        DevHubServer.instance.activeTilesCount = note.pictureCache.totalTilesCount;
        DevHubServer.instance.gpuTexturesCount = note.pictureCache.gpuTexturesCount;
      }
    });

    // Observador Dinâmico de Temas para atualização em 0ms de traços e UI
    MoscaroThemeController.instance.addListener(_handleThemeChanged);
    CanvasHistoryController.instance.addListener(_handleRemoteSyncUpdate);
    FloatingToolbarDockController.instance.addListener(_handleDockStateChanged);
    ScreenWakelockService.instance.syncWithSetting(_settings.keepScreenAwake);
  }

  void _handleDockStateChanged() {
    if (!mounted) return;
    if (FloatingToolbarDockController.instance.state.isMinimized) {
      if (_isCardsSubBarVisible || _isPenSubBarVisible || _isGridMenuOpen || _isMeasurementSubBarVisible) {
        setState(() {
          _isCardsSubBarVisible = false;
          _isPenSubBarVisible = false;
          _isGridMenuOpen = false;
          _isMeasurementSubBarVisible = false;
        });
      }
    }
  }

  void _handleRemoteSyncUpdate() {
    if (!mounted) return;
    setState(() {
      _strokesVersion++;
      _committedStrokesNotifier.value++;
    });
  }

  void _prewarmNoteById(String noteId) {
    final note = _findNoteById(_notes, noteId) ??
        _findNoteById(WorkspaceStorageService.instance.allNotes, noteId);
    if (note == null) return;
    if (note.isContentLoaded) {
      note.prewarmCanvasIndices();
      return;
    }
    unawaited(
      WorkspaceStorageService.instance.ensureNoteLoaded(note).then((hydrated) {
        if (!mounted) return;
        hydrated.prewarmCanvasIndices();
      }),
    );
  }

  void _scheduleAdjacentTabsPrewarm() {
    if (_selectedNoteId == null || _activeNoteIds.length <= 1) return;
    final idx = _activeNoteIds.indexOf(_selectedNoteId!);
    if (idx == -1) return;
    final neighbors = <String>[];
    if (idx + 1 < _activeNoteIds.length) neighbors.add(_activeNoteIds[idx + 1]);
    if (idx - 1 >= 0) neighbors.add(_activeNoteIds[idx - 1]);
    if (neighbors.isEmpty) return;

    Future<void>.delayed(const Duration(milliseconds: 300), () async {
      for (final id in neighbors) {
        if (!mounted) return;
        _prewarmNoteById(id);
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    });
  }

  final GlobalKey _canvasSnapshotKey = GlobalKey();
  AnimationController? _noteSwitchController;
  ui.Image? _outgoingNoteSnapshot;
  Offset _noteSwitchEnterOffset = Offset.zero;

  void _switchToNote(NoteDocument targetNote) {
    if (_selectedNoteId == targetNote.id && targetNote.isContentLoaded) {
      return;
    }
    final int oldTabIndex =
        _selectedNoteId != null ? _activeNoteIds.indexOf(_selectedNoteId!) : -1;
    final int newTabIndex = _activeNoteIds.indexOf(targetNote.id);
    if (oldTabIndex != -1 && newTabIndex != -1) {
      _noteSwitchEnterOffset =
          newTabIndex > oldTabIndex ? const Offset(48.0, 0.0) : const Offset(-48.0, 0.0);
    } else {
      final int oldNoteIndex =
          _selectedNoteId != null ? _notes.indexWhere((n) => n.id == _selectedNoteId) : -1;
      final int newNoteIndex = _notes.indexWhere((n) => n.id == targetNote.id);
      if (oldNoteIndex != -1 && newNoteIndex != -1) {
        _noteSwitchEnterOffset =
            newNoteIndex > oldNoteIndex ? const Offset(0.0, 32.0) : const Offset(0.0, -32.0);
      } else {
        _noteSwitchEnterOffset = const Offset(0.0, 32.0);
      }
    }
    _noteSwitchController ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _noteSwitchController!.forward(from: 0.0);
    _aiStreamSubscription?.cancel();
    _aiStreamSubscription = null;
    _isAiStreaming = false;
    final previousNote = _currentNote;
    if (previousNote != null) {
      _syncContextualBarStatesToNote(previousNote);
      final aiChanged = _syncAiMessagesToNote(previousNote, true);
      if (previousNote.isContentLoaded && (aiChanged || _cameraDirtyForCurrentNote)) {
        WorkspaceStorageService.instance.scheduleAutoSave(previousNote);
      }
    }
    _cameraDirtyForCurrentNote = false;
    if (!_notes.any((n) => n.id == targetNote.id)) {
      _notes.add(targetNote);
    }
    if (!_activeNoteIds.contains(targetNote.id)) {
      _activeNoteIds.add(targetNote.id);
    }
    _selectedNoteId = targetNote.id;
    _selectedCardId = null;
    _selectionState = SelectionState.empty();

    _panNotifier.value = Offset(targetNote.panX, targetNote.panY);
    _zoomNotifier.value = targetNote.zoomScale;
    _currentBackground = targetNote.backgroundType;
    _aiMessages
      ..clear()
      ..addAll(targetNote.aiChatHistory);
    _strokesVersion++;
    _committedStrokesNotifier.value++;
    _selectionUpdateNotifier.value++;
    _undoManager.clear();

    // Lazy Tab Hydration: se a aba ainda era apenas metadados do índice, hidrata fora da main thread
    // e atualiza o Canvas assim que os strokes/cards chegarem (~15–30ms).
    _hydrateNoteIfNeeded(targetNote);

    final activeIdsSnapshot = List<String>.from(_activeNoteIds);
    Future.microtask(() {
      AppSessionService.instance.saveSession(
        activeScreen: 'canvas',
        lastActiveNoteId: targetNote.id,
        lastActiveNotePath: targetNote.filePath,
        selectedTabNoteId: targetNote.id,
        openTabNoteIds: activeIdsSnapshot,
      );

      FamilySyncController.instance.broadcastHandoffState(
        noteId: targetNote.id,
        noteTitle: targetNote.title,
        panX: targetNote.panX,
        panY: targetNote.panY,
        zoom: targetNote.zoomScale,
      );
    });
  }

  @override
  void didUpdateWidget(covariant CanvasHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialOpenNoteIds != null) {
      _activeNoteIds
        ..clear()
        ..addAll(widget.initialOpenNoteIds!);
    }
    if (widget.initialNote != null) {
      if (!_activeNoteIds.contains(widget.initialNote!.id)) {
        _activeNoteIds.add(widget.initialNote!.id);
      }
      if (widget.initialNote?.id != _selectedNoteId) {
        setState(() {
          _switchToNote(widget.initialNote!);
        });
      }
    }
  }

  void _handleThemeChanged() {
    _currentNote?.pictureCache.invalidatePictures();
    _strokesVersion++;
    _committedStrokesNotifier.value++;
    _activeStrokeUpdateNotifier.value++;
    _canvasUpdateNotifier.value++;
    if (mounted) {
      setState(() {});
    }
  }

  void _checkAndAnimatePanToSafeZone() {
    final currentPan = _panNotifier.value;
    final targetX = math.min(0.0, currentPan.dx);
    final targetY = math.min(0.0, currentPan.dy);
    if (targetX != currentPan.dx || targetY != currentPan.dy) {
      _bounceController.stop();
      _bounceAnimation = Tween<Offset>(
        begin: currentPan,
        end: Offset(targetX, targetY),
      ).animate(CurvedAnimation(
        parent: _bounceController,
        curve: Curves.easeOutCubic,
      ));
      _bounceController.forward(from: 0.0);
    }
  }

  void _scheduleBounceCheck() {
    _scrollBounceTimer?.cancel();
    _scrollBounceTimer = Timer(const Duration(milliseconds: 90), () {
      _checkAndAnimatePanToSafeZone();
    });
  }

  /// Injeção em lotes assíncronos adaptativos: distribui o trabalho pesado em fatias
  /// de tempo (2.5 ms por frame) para manter a UI responsiva a 144 FPS.
  bool _isInjecting = false;
  void _injectStressTestStrokes(int count) {
    final note = _currentNote;
    if (note == null || _isInjecting) return;

    _isInjecting = true;
    final random = math.Random();
    final center = -_panOffset / _zoomScale + const Offset(500, 300);
    int injected = 0;

    void injectSlice() {
      if (!mounted || injected >= count) {
        _isInjecting = false;
        return;
      }

      final newStrokes = <InkStroke>[];
      final stopwatch = Stopwatch()..start();

      while (injected + newStrokes.length < count && stopwatch.elapsedMicroseconds < 2500) {
        final startX = center.dx + (random.nextDouble() - 0.5) * 6000;
        final startY = center.dy + (random.nextDouble() - 0.5) * 5000;
        final pts = <StrokePoint>[];

        double minX = double.infinity, minY = double.infinity;
        double maxX = double.negativeInfinity, maxY = double.negativeInfinity;

        for (int j = 0; j < 15; j++) {
          final dx = startX + j * 4 + random.nextDouble() * 2;
          final dy = startY + math.sin(j * 0.5) * 20;
          pts.add(StrokePoint(point: Offset(dx, dy), pressure: 0.5));
          if (dx < minX) minX = dx;
          if (dy < minY) minY = dy;
          if (dx > maxX) maxX = dx;
          if (dy > maxY) maxY = dy;
        }

        const pad = 2.5 * 1.5;
        newStrokes.add(InkStroke(
          id: 'stress_${_globalCounter++}',
          points: pts,
          color: const Color(0xFF00E1FF),
          strokeWidth: 2.5,
          toolType: InkToolType.technical,
          enablePressure: false,
          boundingBox: Rect.fromLTRB(minX - pad, minY - pad, maxX + pad, maxY + pad),
        ));
      }

      if (newStrokes.isNotEmpty) {
        note.addAllStrokes(newStrokes);
        injected += newStrokes.length;
        _strokesVersion++;
        _committedStrokesNotifier.value++;
      }

      SchedulerBinding.instance.addPostFrameCallback((_) {
        injectSlice();
      });
    }

    injectSlice();
  }

  /// Ingestão adaptativa fatiada no tempo (2.5ms por frame) com prévia Picture instantânea
  void _ingestStrokesAdaptively(NoteDocument note, List<InkStroke> newStrokes) {
    if (newStrokes.length <= 200) {
      note.addAllStrokes(newStrokes);
      _strokesVersion++;
      _committedStrokesNotifier.value++;
      return;
    }

    // Para lotes grandes (> 200 traços):
    // 1. Renderização visual instantânea via camada transitória Picture O(1)
    _transientPictureCache.setStrokes(newStrokes);
    _transientUpdateNotifier.value++;

    // 2. Ingestão adaptativa em background (fatias de 2.5ms por frame)
    int cursor = 0;
    void processSlice() {
      if (!mounted) {
        _transientPictureCache.clear();
        return;
      }

      final sw = Stopwatch()..start();
      final slice = <InkStroke>[];
      while (cursor < newStrokes.length && sw.elapsedMicroseconds < 2500) {
        slice.add(newStrokes[cursor++]);
      }

      if (slice.isNotEmpty) {
        note.addAllStrokes(slice);
        _strokesVersion++;
        _committedStrokesNotifier.value++;
      }

      if (cursor < newStrokes.length) {
        SchedulerBinding.instance.addPostFrameCallback((_) => processSlice());
      } else {
        // Ingestão completa: limpa a camada transitória pois todos os traços já residem nos tiles
        _transientPictureCache.clear();
        _transientUpdateNotifier.value++;
        _committedStrokesNotifier.value++;
      }
    }

    SchedulerBinding.instance.addPostFrameCallback((_) => processSlice());
  }

  void _checkPendingHighlightTarget() {
    final targetCardId =
        HomeAiChatController.instance.consumePendingHighlightCardId();
    final targetRect =
        HomeAiChatController.instance.consumePendingHighlightRect();
    final note = _currentNote;
    if (note == null || !mounted) return;

    if (targetCardId != null) {
      final card = note.cards.cast<CanvasCardModel?>().firstWhere(
            (c) => c?.id == targetCardId,
            orElse: () => null,
          );
      if (card != null) {
        final size = MediaQuery.of(context).size;
        final zoom = _zoomNotifier.value;
        final cardCenterX = card.x + card.width / 2;
        final cardCenterY = card.y + card.height / 2;
        _panNotifier.value = Offset(
          size.width / 2 - cardCenterX * zoom,
          size.height / 2 - cardCenterY * zoom,
        );
        setState(() {
          _selectedCardId = card.id;
        });
        return;
      }
    }

    if (targetRect != null) {
      final size = MediaQuery.of(context).size;
      final zoom = _zoomNotifier.value;
      _panNotifier.value = Offset(
        size.width / 2 - targetRect.center.dx * zoom,
        size.height / 2 - targetRect.center.dy * zoom,
      );
    }
  }

  @override
  void dispose() {
    _syncAiMessagesToNote(_currentNote, true);
    if (_currentNote != null) {
      WorkspaceStorageService.instance.queueAutosave(_currentNote!);
    }
    WorkspaceStorageService.instance.flushPendingSaves();
    _noteSwitchController?.dispose();
    _outgoingNoteSnapshot?.dispose();
    _outgoingNoteSnapshot = null;
    WidgetsBinding.instance.removeObserver(this);
    _aiStreamSubscription?.cancel();
    DevHubServer.instance.onInjectStrokes = null;
    DevHubServer.instance.onForceGc = null;
    MoscaroThemeController.instance.removeListener(_handleThemeChanged);
    CanvasHistoryController.instance.removeListener(_handleRemoteSyncUpdate);
    FamilySyncController.instance.onRemoteNoteMetaUpdated = null;
    FloatingToolbarDockController.instance.removeListener(_handleDockStateChanged);
    SettingsService.instance.settingsNotifier.removeListener(_handleThemeChanged);
    ScreenWakelockService.instance.disable();
    _laserEngine.dispose();
    _bounceController.dispose();
    _telemetrySyncTimer?.cancel();
    _interactionTimer?.cancel();
    _drawAndHoldTimer?.cancel();
    _scrollBounceTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _dragPictureCache.dispose();
    _transientPictureCache.dispose();
    _pendingErasures.clear();
    _pendingEraserSamples.clear();
    _pendingEraserSweptBox = null;
    _pendingEraserNote = null;
    if (FloatingBarsSpatialCoordinator.instance.onPersistentStateChanged ==
        _handleContextualBarPersistentStateChanged) {
      FloatingBarsSpatialCoordinator.instance.onPersistentStateChanged = null;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      _flushPendingEraserBatch();
      final now = DateTime.now();
      final shouldPersist = _lastLifecyclePersistAt == null ||
          now.difference(_lastLifecyclePersistAt!).inMilliseconds > 500;
      if (shouldPersist) {
        _lastLifecyclePersistAt = now;
        _syncAiMessagesToNote(_currentNote, !_isAiStreaming);
        if (_currentNote != null) {
          WorkspaceStorageService.instance.queueAutosave(_currentNote!);
        }
        AppSessionService.instance.saveSession(
          activeScreen: 'canvas',
          lastActiveNoteId: _selectedNoteId,
          lastActiveNotePath: _currentNote?.filePath,
          selectedTabNoteId: _selectedNoteId,
          openTabNoteIds: List<String>.from(_activeNoteIds),
        );
        WorkspaceStorageService.instance.flushPendingSaves();
      }
      ScreenWakelockService.instance.releaseOnPause();
      _drawAndHoldTimer?.cancel();
      if (Platform.isAndroid || Platform.isIOS) {
        FamilySyncController.instance.onAppPaused();
      }
    } else if (state == AppLifecycleState.resumed) {
      ScreenWakelockService.instance.resumeOnAppResume();
      if (Platform.isAndroid || Platform.isIOS) {
        FamilySyncController.instance.onAppResumed();
      }
    }
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      // F12 -> Abrir Dev Hub em janela separada
      if (event.logicalKey == LogicalKeyboardKey.f12) {
        DevHubServer.instance.openInBrowser();
        return true;
      }

      // F2 -> Alternar modo de depuração visual dos cards
      if (event.logicalKey == LogicalKeyboardKey.f2) {
        setState(() {
          _isDebugCardsOverlayVisible = !_isDebugCardsOverlayVisible;
          CardsTelemetryController.instance.isOverlayActive = _isDebugCardsOverlayVisible;
        });
        return true;
      }

      // Se a tela de configurações estiver aberta, não intercepta atalhos de canvas (Ctrl+V, Ctrl+C, etc.), exceto Escape e Ctrl+,
      if (_isSettingsOpen) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _isSettingsOpen = false;
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.comma && HardwareKeyboard.instance.isControlPressed) {
          _isSettingsOpen = false;
          return true;
        }
        return false;
      }

      // Se estiver editando página inline na barra do PDF, repassa 100% dos eventos para o campo de texto
      if (PdfCardFloatingPill.isEditingAnyPageInline) {
        return false;
      }

      // Se algum popover da barra flutuante estiver aberto, nunca intercepta atalhos de canvas (Backspace, Delete, etc.)
      if (CardFormatFloatingPill.hasActivePopover) {
        if (event.logicalKey != LogicalKeyboardKey.escape) {
          return false;
        }
      }

      // Se estiver editando texto de bloco ou título de card, não intercepta teclas de edição (Backspace, etc.)
      if (globalIsEditingText) {
        if (event.logicalKey != LogicalKeyboardKey.escape) {
          return false;
        }
      }

      final primaryFocus = FocusManager.instance.primaryFocus;
      final isEditingField = primaryFocus != null &&
          (primaryFocus.context?.widget is EditableText ||
              primaryFocus.context?.findAncestorWidgetOfExactType<EditableText>() != null ||
              primaryFocus.context?.findAncestorWidgetOfExactType<TextField>() != null ||
              (primaryFocus.hasFocus &&
                  (primaryFocus.debugLabel?.contains('EditableText') == true ||
                      primaryFocus.debugLabel?.contains('TextField') == true)));

      if (isEditingField) {
        if (event.logicalKey != LogicalKeyboardKey.escape) {
          return false;
        }
      }

      if (event.logicalKey == LogicalKeyboardKey.delete || event.logicalKey == LogicalKeyboardKey.backspace) {
        if (_selectedCardId != null || _selectionState.hasSelection) {
          _deleteSelection();
          return true;
        }
      }

      final isCtrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
      final isAlt = HardwareKeyboard.instance.isAltPressed;
      if (isCtrl) {
        if (event.logicalKey == LogicalKeyboardKey.keyA) {
          _selectAll();
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyZ) {
          final isShift = HardwareKeyboard.instance.isShiftPressed;
          if (isShift) {
            _redo();
          } else {
            _undo();
          }
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyY) {
          _redo();
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.comma) {
          _isSettingsOpen = !_isSettingsOpen;
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyC) {
          _copy();
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyV) {
          _paste();
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyD) {
          _duplicateSelectedStrokes();
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyM) {
          _toggleCasMathSelection();
          return true;
        }
      } else if (!isAlt) {
        // Atalhos de Ferramentas e Presets de Caneta (1-4, E, P, S, L)
        if (event.logicalKey == LogicalKeyboardKey.digit1) {
          if (_penSlots.isNotEmpty) {
            setState(() {
              PenSlotsController.instance.selectSlot(_penSlots[0].id);
              _activeTool = 'pen';
              _selectionState = SelectionState.empty();
            });
            return true;
          }
        } else if (event.logicalKey == LogicalKeyboardKey.digit2) {
          if (_penSlots.length > 1) {
            setState(() {
              PenSlotsController.instance.selectSlot(_penSlots[1].id);
              _activeTool = 'pen';
              _selectionState = SelectionState.empty();
            });
            return true;
          }
        } else if (event.logicalKey == LogicalKeyboardKey.digit3) {
          if (_penSlots.length > 2) {
            setState(() {
              PenSlotsController.instance.selectSlot(_penSlots[2].id);
              _activeTool = 'pen';
              _selectionState = SelectionState.empty();
            });
            return true;
          }
        } else if (event.logicalKey == LogicalKeyboardKey.digit4) {
          if (_penSlots.length > 3) {
            setState(() {
              PenSlotsController.instance.selectSlot(_penSlots[3].id);
              _activeTool = 'pen';
              _selectionState = SelectionState.empty();
            });
            return true;
          }
        } else if (event.logicalKey == LogicalKeyboardKey.keyE) {
          setState(() {
            _activeTool = 'eraser';
            _isPenSubBarVisible = false;
            _selectionState = SelectionState.empty();
          });
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyP) {
          setState(() {
            _activeTool = 'pen';
            _selectionState = SelectionState.empty();
          });
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyS) {
          setState(() {
            _activeTool = 'select';
            _isPenSubBarVisible = false;
          });
          return true;
        } else if (event.logicalKey == LogicalKeyboardKey.keyL) {
          setState(() {
            _activeTool = 'laser';
            _isPenSubBarVisible = false;
            _selectionState = SelectionState.empty();
          });
          return true;
        }
      }
    }
    return false;
  }

  PenSlotPreset get _activePenPreset {
    return _penSlots.firstWhere((s) => s.id == _activeSlotId, orElse: () => _penSlots.first);
  }

  Future<void> _addNewNote(
    String title, {
    NoteType noteType = NoteType.canvas,
  }) async {
    final doc = await WorkspaceStorageService.instance.createNote(
      title: title,
      noteType: noteType,
    );
    if (!mounted) return;
    setState(() {
      _switchToNote(doc);
    });
  }

  NoteDocument? get _currentNote {
    if (_selectedNoteId == null) return null;
    final local = _findNoteById(_notes, _selectedNoteId!);
    if (local != null) return local;

    final allStorage = WorkspaceStorageService.instance.allNotes;
    final fromStorage = _findNoteById(allStorage, _selectedNoteId!);
    if (fromStorage != null) {
      if (!_notes.any((n) => n.id == fromStorage.id)) {
        _notes.add(fromStorage);
      }
      return fromStorage;
    }
    return null;
  }

  NoteDocument? _findNoteById(List<NoteDocument> list, String id) {
    for (final note in list) {
      if (note.id == id) return note;
      final found = _findNoteById(note.children, id);
      if (found != null) return found;
    }
    return null;
  }

  void _undo() {
    final note = _currentNote;
    if (note == null) return;
    
    DevHubServer.instance.logAction('Desfazer (Undo)');

    setState(() {
      _undoManager.undo(note);
      _strokesVersion++;
      _committedStrokesNotifier.value++;
      _selectionState = SelectionState.empty();
    });
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  void _redo() {
    final note = _currentNote;
    if (note == null) return;

    DevHubServer.instance.logAction('Refazer (Redo)');

    setState(() {
      _undoManager.redo(note);
      _strokesVersion++;
      _committedStrokesNotifier.value++;
      _selectionState = SelectionState.empty();
    });
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  void _copy() {
    final note = _currentNote;
    if (note == null) return;
    CanvasClipboardService.instance.copy(
      note: note,
      selectionState: _selectionState,
      selectedCardId: _selectedCardId,
    );
  }

  void _cut() {
    _copy();
    _deleteSelection();
  }

  void _duplicate() {
    _copy();
    _paste();
  }

  Future<bool> _tryPasteMediaIntoSelectedTextCard(NoteDocument note) async {
    if (_selectedCardId == null || _selectionState.hasSelection) return false;
    if (CanvasClipboardService.instance.hasInternalClipboard) return false;
    if (MarkdownLatexBlockView.activeBlockViewState != null &&
        MarkdownLatexBlockView.activeBlockViewState!.isEditing) {
      return false;
    }

    final idx = note.cards.indexWhere((c) => c.id == _selectedCardId);
    if (idx == -1) return false;
    final selectedCard = note.cards[idx];
    if (selectedCard.cardType != CardType.textLatex ||
        selectedCard.isPinned ||
        selectedCard.isCollapsed) {
      return false;
    }

    String? mediaBlockSnippet;

    try {
      // 1. Verifica imagem bitmap direta no clipboard do sistema
      final clipboardImage = await Pasteboard.image;
      if (clipboardImage != null && clipboardImage.isNotEmpty) {
        final compressed = await MediaCompressionService.compressImageBytes(clipboardImage);
        if (compressed != null) {
          mediaBlockSnippet = '![Imagem Colada](${compressed.dataUri})';
        }
      }

      // 2. Fallback: arquivos de imagem ou SVG copiados no sistema
      if (mediaBlockSnippet == null) {
        final files = await Pasteboard.files();
        for (final filePath in files) {
          final lower = filePath.toLowerCase();
          final file = File(filePath);
          if (!file.existsSync()) continue;
          if (lower.endsWith('.png') ||
              lower.endsWith('.jpg') ||
              lower.endsWith('.jpeg') ||
              lower.endsWith('.webp') ||
              lower.endsWith('.gif')) {
            final bytes = await file.readAsBytes();
            final compressed = await MediaCompressionService.compressImageBytes(bytes);
            if (compressed != null) {
              mediaBlockSnippet = '![Imagem Colada](${compressed.dataUri})';
              break;
            }
          } else if (lower.endsWith('.svg')) {
            final rawSvg = await file.readAsString();
            final svgMatch = RegExp(r'<svg[\s\S]*?<\/svg>', caseSensitive: false).firstMatch(rawSvg);
            final cleanSvg = (svgMatch != null ? svgMatch.group(0)! : rawSvg).trim();
            if (cleanSvg.isNotEmpty) {
              mediaBlockSnippet = '```svg\n$cleanSvg\n```';
              break;
            }
          }
        }
      }

      // 3. Fallback: texto SVG (<svg ou ```svg) ou data URI de imagem no clipboard
      if (mediaBlockSnippet == null) {
        final clipData = await Clipboard.getData(Clipboard.kTextPlain);
        final rawText = (clipData?.text ?? await Pasteboard.text)?.trim();
        if (rawText != null && rawText.isNotEmpty) {
          if (rawText.startsWith('<svg') ||
              rawText.startsWith('```svg') ||
              (rawText.contains('<svg') && rawText.contains('</svg>'))) {
            final svgMatch = RegExp(r'<svg[\s\S]*?<\/svg>', caseSensitive: false).firstMatch(rawText);
            String cleanSvg = svgMatch != null ? svgMatch.group(0)!.trim() : rawText;
            if (cleanSvg.startsWith('```svg')) {
              cleanSvg = cleanSvg.substring(6).trim();
            }
            if (cleanSvg.endsWith('```')) {
              cleanSvg = cleanSvg.substring(0, cleanSvg.length - 3).trim();
            }
            if (cleanSvg.isNotEmpty) {
              mediaBlockSnippet = '```svg\n$cleanSvg\n```';
            }
          } else if (rawText.startsWith('data:image/')) {
            mediaBlockSnippet = '![Imagem Colada]($rawText)';
          }
        }
      }
    } catch (e) {
      debugPrint('[_tryPasteMediaIntoSelectedTextCard] Erro ao ler mídia do clipboard: $e');
    }

    if (mediaBlockSnippet == null) return false;

    final placeholderRegex = RegExp(r'!\[[^\]]*\]\(\s*\)');
    final String updatedContent;
    if (placeholderRegex.hasMatch(selectedCard.content)) {
      updatedContent = selectedCard.content.replaceFirst(placeholderRegex, mediaBlockSnippet);
    } else if (selectedCard.content.trim().isEmpty) {
      updatedContent = mediaBlockSnippet;
    } else {
      updatedContent = '${selectedCard.content}\n---\n$mediaBlockSnippet';
    }

    final updatedTemp = selectedCard.copyWith(content: updatedContent);
    final calculatedMin = updatedTemp.calculateMinHeight();
    final updatedCard = updatedTemp.copyWith(
      height: selectedCard.isAutoFitHeight
          ? calculatedMin
          : math.max(selectedCard.height, calculatedMin),
    );

    _undoManager.pushCommand(
      UpdateCardCommand(
        cardId: selectedCard.id,
        previousCard: selectedCard,
        newCard: updatedCard,
      ),
      execute: true,
      note: note,
    );

    WorkspaceStorageService.instance.scheduleAutoSave(note);
    DevHubServer.instance.logAction('Colar Mídia no Card de Texto (${selectedCard.id})');

    if (mounted) {
      setState(() {
        _activeTool = 'select';
        _isPenSubBarVisible = false;
        _canvasUpdateNotifier.value++;
      });
    }
    return true;
  }

  Future<void> _paste() async {
    final note = _currentNote;
    if (note == null) return;

    // Se um card de texto estiver selecionado (sem edição de campo de texto ativa),
    // insere mídia/SVG do clipboard diretamente dentro dele.
    final pastedInsideTextCard = await _tryPasteMediaIntoSelectedTextCard(note);
    if (pastedInsideTextCard) return;

    final hadInternal = CanvasClipboardService.instance.hasInternalClipboard;
    final viewportSize = MediaQuery.sizeOf(context);
    final mousePos = _mousePosNotifier.value ?? Offset(viewportSize.width / 2, viewportSize.height / 2);
    final canvasMousePos = (mousePos - _panOffset) / _zoomScale;

    final result = await CanvasClipboardService.instance.paste(
      note: note,
      canvasMousePos: canvasMousePos,
      zoomScale: _zoomScale,
      viewportSize: viewportSize,
      selectionType: _selectionType,
      undoManager: _undoManager,
      ingestStrokesAdaptively: _ingestStrokesAdaptively,
    );

    if (result != null && mounted) {
      if (!hadInternal && result.pastedCards.length == 1) {
        final pasted = result.pastedCards.first;
        if (pasted.cardType == CardType.media &&
            pasted.lockAspectRatio &&
            pasted.originalAspectRatio != null &&
            pasted.originalAspectRatio! > 0) {
          pasted.height = (pasted.width / pasted.originalAspectRatio!) + CanvasCardModel.mediaHeaderHeight;
        }
      }
      setState(() {
        _strokesVersion++;
        _committedStrokesNotifier.value++;
        _activeTool = 'select';
        _isPenSubBarVisible = false;
        _selectedCardId = result.singleSelectedCardId;
        _selectionState = result.newSelectionState;
      });
      _selectionUpdateNotifier.value++;
    }
  }
  void _duplicateSelectedStrokes() {
    final note = _currentNote;
    if (note == null || !_selectionState.hasSelection) return;

    final selectedStrokes = _selectionState.selectedStrokeIds
        .map((id) => note.getStroke(id))
        .whereType<InkStroke>()
        .toList();
    if (selectedStrokes.isEmpty) return;

    DevHubServer.instance.logAction('Duplicar (${selectedStrokes.length} traços)');

    const offset = Offset(20, 20);
    final nowMicro = DateTime.now().microsecondsSinceEpoch;
    final allNewStrokes = <InkStroke>[];
    final allNewSelectedIds = <String>{};

    for (var i = 0; i < selectedStrokes.length; i++) {
      final s = selectedStrokes[i];
      final newId = '${nowMicro}_${_globalCounter++}_${s.id}';

      final clone = InkStroke(
        id: newId,
        points: s.points, // Flyweight
        transform: s.transform + offset, // Deslocamento visual O(1)
        color: s.color,
        strokeWidth: s.strokeWidth,
        toolType: s.toolType,
        enablePressure: s.enablePressure,
        boundingBox: s.boundingBox?.shift(offset),
        cachedPath: s.cachedPath,
        cachedRawPoints: s.cachedRawPoints,
      );

      allNewStrokes.add(clone);
      allNewSelectedIds.add(newId);
    }

    _ingestStrokesAdaptively(note, allNewStrokes);
    _undoManager.pushCommand(DuplicateStrokesCommand(allNewStrokes), execute: false, note: note);

    setState(() {
      _strokesVersion++;
      _committedStrokesNotifier.value++;
      _selectionState = _selectionState.copyWith(
        selectedStrokeIds: allNewSelectedIds,
        bounds: _selectionState.bounds?.shift(offset),
      );
      _selectionUpdateNotifier.value++;
    });
  }

  void _rotateSelectedStrokesBy(double radians) {
    final note = _currentNote;
    if (note == null || !_selectionState.hasSelection) return;

    final bounds = _selectionState.bounds!;
    final pivot = bounds.center;
    final cosA = math.cos(radians);
    final sinA = math.sin(radians);

    final originalStrokes = <InkStroke>[];
    final updatedStrokes = <InkStroke>[];

    for (final id in _selectionState.selectedStrokeIds) {
      final s = note.getStroke(id);
      if (s != null) {
        final newPoints = <StrokePoint>[];
        for (final p in s.points) {
          final localP = p.point + s.transform;
          final dx = localP.dx - pivot.dx;
          final dy = localP.dy - pivot.dy;
          final newX = pivot.dx + dx * cosA - dy * sinA;
          final newY = pivot.dy + dx * sinA + dy * cosA;
          newPoints.add(StrokePoint(point: Offset(newX, newY), pressure: p.pressure, tilt: p.tilt));
        }

        final newBounds = SelectionGeometry.computePointsBounds(newPoints, s.strokeWidth);
        final Path newCachedPath;
        if (s.toolType == InkToolType.fountain || s.enablePressure) {
          newCachedPath = FreehandOutlineRenderer.generateOutlinePath(
            newPoints,
            baseWidth: s.strokeWidth,
            isTapered: s.toolType == InkToolType.fountain,
          );
        } else {
          newCachedPath = InkStroke.buildCatmullRomPath(newPoints);
        }

        final transformed = s.copyWith(
          points: newPoints,
          transform: Offset.zero,
          boundingBox: newBounds,
          cachedPath: newCachedPath,
        )..cachedRawPoints = null;

        originalStrokes.add(s);
        updatedStrokes.add(transformed);
      }
    }

    if (updatedStrokes.isEmpty) return;

    _undoManager.pushCommand(
      MoveStrokesCommand(originalStrokes: originalStrokes, updatedStrokes: updatedStrokes),
      execute: true,
      note: note,
    );

    final newCombinedBounds = SelectionGeometry.computeCombinedBounds(updatedStrokes);

    setState(() {
      _strokesVersion++;
      _committedStrokesNotifier.value++;
      _dragPictureCache.invalidate();
      _selectionState = _selectionState.copyWith(
        activeHandle: SelectionHandleType.none,
        rotationAngle: 0.0,
        bounds: newCombinedBounds,
      );
      _selectionUpdateNotifier.value++;
    });
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  void _onRotatePanStart(DragStartDetails details) {
    if (!_selectionState.hasSelection) return;
    _setInteracting();
    final bounds = _selectionState.bounds!;
    _dragPictureCache.update(_currentNote!, _selectionState.selectedStrokeIds);
    _selectionState = _selectionState.copyWith(
      activeHandle: SelectionHandleType.rotation,
      transformPivot: bounds.center,
      rotationAngle: 0.0,
    );
    _committedStrokesNotifier.value++;
    _selectionUpdateNotifier.value++;
  }

  void _onRotatePanUpdate(DragUpdateDetails details) {
    if (!_selectionState.hasSelection || _selectionState.activeHandle != SelectionHandleType.rotation) return;
    _setInteracting();
    final canvasCenter = _selectionState.transformPivot ?? _selectionState.bounds!.center;
    final screenCenter = canvasCenter * _zoomScale + _panOffset;
    final currentPos = details.globalPosition;

    const initialAngle = -math.pi / 2.0; // Posição 12h
    final currentAngle = math.atan2(currentPos.dy - screenCenter.dy, currentPos.dx - screenCenter.dx);
    final rawRotation = currentAngle - initialAngle;
    final snappedRotation = SelectionGeometry.snapAngle(rawRotation);

    _selectionState = _selectionState.copyWith(
      rotationAngle: snappedRotation,
    );
    _selectionUpdateNotifier.value++;
  }

  void _onRotatePanEnd(DragEndDetails details) {
    if (!_selectionState.hasSelection || _selectionState.activeHandle != SelectionHandleType.rotation) return;
    final rot = _selectionState.rotationAngle;
    if (rot.abs() > 0.01) {
      _rotateSelectedStrokesBy(rot);
    } else {
      setState(() {
        _selectionState = _selectionState.copyWith(
          activeHandle: SelectionHandleType.none,
          rotationAngle: 0.0,
        );
        _committedStrokesNotifier.value++;
        _selectionUpdateNotifier.value++;
      });
    }
  }

  void _changeSelectedStrokesColor(Color newColor) {
    final note = _currentNote;
    if (note == null || !_selectionState.hasSelection) return;

    final previousColors = <String, Color>{};
    final newColors = <String, Color>{};
    for (final id in _selectionState.selectedStrokeIds) {
      final stroke = note.getStroke(id);
      if (stroke != null) {
        previousColors[id] = stroke.color;
        newColors[id] = newColor;
      }
    }

    setState(() {
      _undoManager.pushCommand(ChangeColorCommand(previousColors: previousColors, newColors: newColors), execute: true, note: note);
      _strokesVersion++;
      _committedStrokesNotifier.value++;
    });
  }

  void _scaleSelectedStrokesWidth(double delta) {
    final note = _currentNote;
    if (note == null || !_selectionState.hasSelection) return;

    final originalStrokes = <InkStroke>[];
    final updatedStrokes = <InkStroke>[];

    for (final id in _selectionState.selectedStrokeIds) {
      final stroke = note.getStroke(id);
      if (stroke != null) {
        final newWidth = (stroke.strokeWidth + delta).clamp(1.0, 32.0);
        if (newWidth == stroke.strokeWidth) continue;
        final Path? newCachedPath =
            (stroke.toolType == InkToolType.fountain || stroke.enablePressure) && !stroke.isShape
                ? FreehandOutlineRenderer.generateOutlinePath(
                    stroke.points,
                    baseWidth: newWidth,
                    isTapered: stroke.toolType == InkToolType.fountain,
                  )
                : stroke.cachedPath;
        final nextStroke = stroke.copyWith(
          strokeWidth: newWidth,
          boundingBox: SelectionGeometry.computePointsBounds(stroke.points, newWidth).shift(stroke.transform),
          cachedPath: newCachedPath,
        );
        originalStrokes.add(stroke);
        updatedStrokes.add(nextStroke);
      }
    }
    if (updatedStrokes.isEmpty) return;
    _undoManager.pushCommand(
      MoveStrokesCommand(originalStrokes: originalStrokes, updatedStrokes: updatedStrokes),
      execute: true,
      note: note,
    );
    setState(() {
      _strokesVersion++;
      _committedStrokesNotifier.value++;
      _dragPictureCache.invalidate();
      _selectionUpdateNotifier.value++;
    });
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  void _deleteSelection() {
    final note = _currentNote;
    if (note == null) return;

    final commands = <UndoCommand>[];

    // 1. Delete standalone active card
    if (_selectedCardId != null && !_selectionState.hasSelection) {
      final target = note.cards.cast<CanvasCardModel?>().firstWhere((c) => c?.id == _selectedCardId, orElse: () => null);
      if (target != null) {
        final attachedIds = target.allAttachedStrokeIds;
        final attachedStrokes = note.strokes
            .where((s) => attachedIds.contains(s.id) || s.parentCardId == target.id)
            .toList();
        if (attachedStrokes.isNotEmpty) {
          commands.add(RemoveStrokesCommand(attachedStrokes));
        }
        commands.add(RemoveCardCommand(target));
      }
    } 
    // 2. Delete multi-selection
    else if (_selectionState.hasSelection) {
      final strokeIdsToDelete = <String>{..._selectionState.selectedStrokeIds};
      for (final cardId in _selectionState.selectedCardIds) {
        final target = note.cards.cast<CanvasCardModel?>().firstWhere((c) => c?.id == cardId, orElse: () => null);
        if (target != null) {
          strokeIdsToDelete.addAll(target.allAttachedStrokeIds);
          for (final s in note.strokes) {
            if (s.parentCardId == target.id) {
              strokeIdsToDelete.add(s.id);
            }
          }
          commands.add(RemoveCardCommand(target));
        }
      }

      final selectedStrokes = strokeIdsToDelete.map((id) => note.getStroke(id)).whereType<InkStroke>().toList();
      if (selectedStrokes.isNotEmpty) {
        commands.add(RemoveStrokesCommand(selectedStrokes));
      }
    }

    if (commands.isEmpty) return;

    DevHubServer.instance.logAction('Deletar Seleção (${commands.length} ações)');

    final finalCommand = commands.length == 1 ? commands.first : BatchCommand(commands);

    setState(() {
      _undoManager.pushCommand(finalCommand, execute: true, note: note);
      _strokesVersion++;
      _committedStrokesNotifier.value++;
      _selectionState = SelectionState.empty();
      _selectedCardId = null;
      _selectionUpdateNotifier.value++;
    });
    
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  void _deselect() {
    if (_selectionState.hasSelection || _selectionState.isSelectingArea || _selectedCardId != null) {
      setState(() {
        _selectionState = SelectionState.empty();
        _selectedCardId = null;
      });
    }
  }

  CanvasCardModel? _findCardAtPoint(List<CanvasCardModel> cards, Offset canvasPoint, String? selectedCardId) {
    final match = CardsTelemetryController.detectCardZone(
      cards: cards,
      selectedCardId: selectedCardId,
      canvasPoint: canvasPoint,
    );
    return match.card;
  }

  void _selectAll() {
    final note = _currentNote;
    if (note == null) return;
    if (note.strokes.isEmpty && note.cards.isEmpty) return;

    setState(() {
      final allStrokeIds = note.strokes.map((s) => s.id).toSet();
      final allCardIds = note.cards.map((c) => c.id).toSet();
      
      Rect? combinedBounds;
      if (note.strokes.isNotEmpty) {
        combinedBounds = SelectionGeometry.computeCombinedBounds(note.strokes);
      }
      
      // We could compute bounds for cards too if we want a unified bounding box
      if (note.cards.isNotEmpty) {
        double left = double.infinity, top = double.infinity;
        double right = -double.infinity, bottom = -double.infinity;
        for (final c in note.cards) {
          if (c.x < left) left = c.x;
          if (c.y < top) top = c.y;
          if (c.x + c.width > right) right = c.x + c.width;
          if (c.y + c.height > bottom) bottom = c.y + c.height;
        }
        final cardsRect = Rect.fromLTRB(left, top, right, bottom);
        if (combinedBounds != null) {
          combinedBounds = combinedBounds.expandToInclude(cardsRect);
        } else {
          combinedBounds = cardsRect;
        }
      }

      _activeTool = 'select';
      _isPenSubBarVisible = false;
      _selectionState = SelectionState(
        type: _selectionType,
        selectedStrokeIds: allStrokeIds,
        selectedCardIds: allCardIds,
        bounds: combinedBounds,
      );

      // We might want to keep the single _selectedCardId for backward compatibility
      // of showing the single card floating bar, or maybe clear it if multiple are selected.
      if (allCardIds.length == 1) {
        _selectedCardId = allCardIds.first;
      } else {
        _selectedCardId = null; 
      }
    });

    if (note.strokes.isNotEmpty || note.cards.isNotEmpty) {
      _selectionUpdateNotifier.value++;
    }
  }

  Future<void> _insertPdfCardFromPath(String path, Offset canvasPoint) async {
    final note = _currentNote;
    if (note == null) return;

    final baseId = 'card_pdf_${DateTime.now().millisecondsSinceEpoch}';
    final fileName = path.split(Platform.pathSeparator).last.replaceAll('.pdf', '');

    try {
      String effectivePath = path;
      String? casBlobHash;
      try {
        final sourceFile = File(path);
        if (sourceFile.existsSync()) {
          final manifest = await BlobCasService.instance.ingestFile(sourceFile);
          if (manifest != null) {
            casBlobHash = manifest.blobHash;
            final casFile = BlobCasService.instance.getBlobFile(manifest.blobHash);
            if (casFile != null && casFile.existsSync()) {
              effectivePath = casFile.path;
            }
          }
        }
      } catch (_) {}

      final doc = await PdfDocumentService.instance.loadDocument(effectivePath);
      final totalPages = doc.pages.length;

      // Tamanho dinâmico de inserção baseado no nível de zoom atual do canvas
      // Proporcional aos outros cards (ex: card de mídia com 420px; PDF como documento completo em 840px = 2x mídia)
      const visualDesiredWidth = 840.0;
      final currentZoom = (_zoomScale > 0) ? _zoomScale : 1.0;
      final zoomScaledWidth = visualDesiredWidth / currentZoom;
      final targetWidth = zoomScaledWidth.clamp(320.0, 4200.0);

      final cardsToAdd = <CanvasCardModel>[];

      final page1 = doc.pages.isNotEmpty ? doc.pages[0] : null;
      final ratio = (page1 != null && page1.width > 0 && page1.height > 0)
          ? (page1.width / page1.height)
          : (1.0 / 1.4142);
      final pageHeight = targetWidth / ratio;

      cardsToAdd.add(CanvasCardModel(
        id: baseId,
        cardType: CardType.pdf,
        title: fileName.isNotEmpty ? fileName : 'Documento PDF',
        pdfPath: effectivePath,
        casBlobHash: casBlobHash,
        pdfDisplayMode: PdfDisplayMode.singlePage,
        currentPdfPage: 1,
        totalPdfPages: totalPages,
        originalAspectRatio: ratio,
        pdfPageGap: 56.0,
        x: canvasPoint.dx,
        y: canvasPoint.dy,
        width: targetWidth,
        height: pageHeight + 28.0,
      ));

      for (final card in cardsToAdd) {
        _undoManager.pushCommand(
          AddCardCommand(card),
          execute: true,
          note: note,
        );
      }

      setState(() {
        _selectedCardId = cardsToAdd.first.id;
        _activeTool = 'select';
        _activeCardPreset = null;
        _isCardsSubBarVisible = false;
      });

      WorkspaceStorageService.instance.scheduleAutoSave(note);
      DevHubServer.instance.logAction('Novo Card de PDF ($fileName, $totalPages págs separadas, larg: ${targetWidth.round()}px)');
    } catch (e) {
      debugPrint('[CanvasScaffold] Erro ao carregar PDF para criar cards: $e');
      const visualDesiredWidth = 840.0;
      final currentZoom = (_zoomScale > 0) ? _zoomScale : 1.0;
      final zoomScaledWidth = visualDesiredWidth / currentZoom;
      final targetWidth = zoomScaledWidth.clamp(320.0, 4200.0);
      final fallbackCard = CanvasCardModel(
        id: baseId,
        cardType: CardType.pdf,
        title: fileName.isNotEmpty ? fileName : 'Documento PDF',
        pdfPath: path,
        pdfDisplayMode: PdfDisplayMode.singlePage,
        currentPdfPage: 1,
        totalPdfPages: 1,
        x: canvasPoint.dx,
        y: canvasPoint.dy,
        width: targetWidth,
        height: targetWidth / (1.0 / 1.4142),
      );
      _undoManager.pushCommand(
        AddCardCommand(fallbackCard),
        execute: true,
        note: note,
      );
      setState(() {
        _selectedCardId = fallbackCard.id;
        _activeTool = 'select';
        _activeCardPreset = null;
        _isCardsSubBarVisible = false;
      });
      WorkspaceStorageService.instance.scheduleAutoSave(note);
    }
  }

  Future<void> _insertMediaCardFromPath(String path, Offset canvasPoint) async {
    final note = _currentNote;
    if (note == null) return;
    setState(() {
      _pendingMediaCanvasPoint = canvasPoint;
    });
    try {
      final bytes = await File(path).readAsBytes();
      final compressed = await MediaCompressionService.compressImageBytes(
        bytes,
        maxDimension: 2048,
        quality: 85,
      );
      if (compressed != null) {
        final id = 'card_media_${DateTime.now().millisecondsSinceEpoch}';
        final viewportSize = mounted ? MediaQuery.sizeOf(context) : null;
        final cardSize = CanvasCardModel.computeViewportMediaSize(
          aspectRatio: compressed.aspectRatio,
          zoomScale: _zoomScale,
          viewportSize: viewportSize,
        );
        final newCard = CanvasCardModel(
          id: id,
          cardType: CardType.media,
          title: 'Mídia',
          mediaData: compressed.dataUri,
          originalAspectRatio: compressed.aspectRatio,
          lockAspectRatio: true,
          x: canvasPoint.dx,
          y: canvasPoint.dy,
          width: cardSize.width,
          height: cardSize.height,
        );
        _undoManager.pushCommand(
          AddCardCommand(newCard),
          execute: true,
          note: note,
        );
        setState(() {
          _selectedCardId = newCard.id;
          _activeTool = 'select';
          _activeCardPreset = null;
          _isCardsSubBarVisible = false;
        });
        WorkspaceStorageService.instance.scheduleAutoSave(note);
        DevHubServer.instance.logAction('Novo Card de Mídia (${compressed.byteSize ~/ 1024} KB)');
      }
    } catch (e) {
      debugPrint('[_insertMediaCardFromPath] Erro ao carregar mídia: $e');
    } finally {
      if (mounted) {
        setState(() {
          _pendingMediaCanvasPoint = null;
        });
      }
    }
  }

  Future<void> _insertCardAtPosition(Offset canvasPoint, {CardTypePreset? preset}) async {
    final note = _currentNote;
    if (note == null) return;

    if (preset == CardTypePreset.table) {
      final newCard = CanvasCardModel(
        id: 'card_table_${DateTime.now().millisecondsSinceEpoch}',
        cardType: CardType.table,
        title: 'Tabela / Planilha',
        x: canvasPoint.dx,
        y: canvasPoint.dy,
        width: 360.0,
        height: 220.0,
        tableData: TableCardData.initial(),
      );
      _undoManager.pushCommand(
        AddCardCommand(newCard),
        execute: true,
        note: note,
      );
      _canvasUpdateNotifier.value++;
      setState(() {
        _selectedCardId = newCard.id;
      });
      WorkspaceStorageService.instance.scheduleAutoSave(note);
      return;
    }

    if (preset == CardTypePreset.graph) {
      final newCard = CanvasCardModel(
        id: 'card_graph_${DateTime.now().millisecondsSinceEpoch}',
        cardType: CardType.graph,
        title: 'Gráfico STEM',
        x: canvasPoint.dx,
        y: canvasPoint.dy,
        width: 520.0,
        height: 380.0,
        graphData: GraphCardData.initial(),
      );
      _undoManager.pushCommand(
        AddCardCommand(newCard),
        execute: true,
        note: note,
      );
      setState(() {
        _selectedCardId = newCard.id;
        _activeTool = 'select';
        _activeCardPreset = null;
        _isCardsSubBarVisible = false;
      });
      _canvasUpdateNotifier.value++;
      WorkspaceStorageService.instance.scheduleAutoSave(note);
      return;
    }

    if (preset == CardTypePreset.pdf) {
      try {
        final result = await FilePickerPlatform.instance.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf'],
        );
        if (result.isNotEmpty) {
          final path = result.first.path;
          if (path != null) {
            await _insertPdfCardFromPath(path, canvasPoint);
          }
        }
      } catch (e) {
        debugPrint('[_insertCardAtPosition] Erro ao selecionar PDF: $e');
      }
      return;
    }

    if (preset == CardTypePreset.media) {
      try {
        final path = await MediaSourcePickerSheet.show(context, title: 'Adicionar Imagem ou Foto');
        if (path != null) {
          await _insertMediaCardFromPath(path, canvasPoint);
        }
      } catch (e) {
        debugPrint('[_insertCardAtPosition] Erro ao selecionar mídia: $e');
      }
      return;
    }

    final id = 'card_${DateTime.now().millisecondsSinceEpoch}';
    const title = 'Card STEM';
    const double width = 360.0;
    const double height = 320.0;

    final newCard = CanvasCardModel(
      id: id,
      x: canvasPoint.dx,
      y: canvasPoint.dy,
      width: width,
      height: height,
      title: title,
      content: '',
    );

    _undoManager.pushCommand(
      AddCardCommand(newCard),
      execute: true,
      note: note,
    );

    setState(() {
      _selectedCardId = newCard.id;
      _activeTool = 'select';
      _activeCardPreset = null;
      _isCardsSubBarVisible = false;
    });

    WorkspaceStorageService.instance.scheduleAutoSave(note);
    DevHubServer.instance.logAction('Novo Card (${newCard.title})');
  }

  bool get _canPopHierarchical =>
      !_isSettingsOpen &&
      !_isGridMenuOpen &&
      !_isCardsSubBarVisible &&
      !_isMeasurementSubBarVisible &&
      !_isSidebarOpen &&
      !_isAIOpen &&
      !(FocusManager.instance.primaryFocus?.hasFocus ?? false) &&
      !globalIsEditingText &&
      _selectedCardId == null &&
      !_selectionState.hasSelection;

  void _handleHierarchicalPop() {
    // Camada 1: Modais, configuracoes e sub-menus de ferramentas
    if (_isSettingsOpen) {
      _isSettingsOpen = false;
      return;
    }
    if (_isGridMenuOpen) {
      _isGridMenuOpen = false;
      return;
    }
    if (_isCardsSubBarVisible) {
      setState(() {
        _isCardsSubBarVisible = false;
        _activeCardPreset = null;
      });
      return;
    }
    if (_isMeasurementSubBarVisible) {
      _isMeasurementSubBarVisible = false;
      return;
    }

    // Camada 2: Sidebars abertas
    if (_isSidebarOpen) {
      _isSidebarOpen = false;
      return;
    }
    if (_isAIOpen) {
      _isAIOpen = false;
      return;
    }

    // Camada 3: Foco de texto/IME ativo e selecoes de cards/tracos no canvas
    final bool hasActiveFocus =
        (FocusManager.instance.primaryFocus?.hasFocus ?? false) || globalIsEditingText;
    if (hasActiveFocus) {
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      globalIsEditingText = false;
      return;
    }
    if (_selectedCardId != null || _selectionState.hasSelection) {
      _deselect();
      return;
    }

    // Camada 4: Saida do canvas (salvamento automatico e pop)
    if (_currentNote != null) {
      WorkspaceStorageService.instance.scheduleAutoSave(_currentNote!);
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final note = _currentNote;
    final Map<String, String> noteTitles = {
      for (final n in _notes) n.id: n.title,
      for (final n in _notes) ..._flattenTitles(n)
    };

    final bool canUndo = note != null && _undoManager.canUndo(note);
    final bool canRedo = note != null && _undoManager.canRedo(note);

    final keyboardBottomInset = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboardBottomInset > 0) {
      if (_selectedCardId != null && _keyboardPanShift == 0.0) {
        final card = note?.cards.cast<CanvasCardModel?>().firstWhere(
              (c) => c?.id == _selectedCardId,
              orElse: () => null,
            );
        if (card != null) {
          final cardScreenBottom = card.y * _zoomScale + _panOffset.dy + (card.height + 60.0) * _zoomScale;
          final visibleBoundary = MediaQuery.sizeOf(context).height - keyboardBottomInset - 24.0;
          if (cardScreenBottom > visibleBoundary) {
            final shift = cardScreenBottom - visibleBoundary;
            _keyboardPanShift = shift;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _panNotifier.value = Offset(_panOffset.dx, _panOffset.dy - shift);
              }
            });
          }
        }
      }
    } else if (keyboardBottomInset == 0 && _keyboardPanShift > 0) {
      final restoreShift = _keyboardPanShift;
      _keyboardPanShift = 0.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _panNotifier.value = Offset(_panOffset.dx, _panOffset.dy + restoreShift);
        }
      });
    }

    return PopScope(
      canPop: _canPopHierarchical,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          if (_currentNote != null) {
            WorkspaceStorageService.instance.scheduleAutoSave(_currentNote!);
          }
          return;
        }
        _handleHierarchicalPop();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.comma, control: true): () {
            _isSettingsOpen = !_isSettingsOpen;
            _isSettingsOpenNotifier.value = _isSettingsOpen;
          },
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_isGraphPopoverOpen) {
              setState(() {
                _isGraphPopoverOpen = false;
                _graphPopoverInitialExpression = null;
                _graphPopoverInitialData = null;
              });
            } else if (_isSettingsOpen) {
              _isSettingsOpen = false;
              _isSettingsOpenNotifier.value = false;
            } else {
              _deselect();
            }
          },
        },
        child: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent || event is KeyRepeatEvent) {
              // Se o foco estiver em um campo de texto (Sidebar de IA, cards, settings, etc.),
              // ignore completamente o atalho para que o backspace/delete atue apenas no campo de texto.
              final primaryFocus = FocusManager.instance.primaryFocus;
              final isEditingText = globalIsEditingText ||
                  (primaryFocus != null &&
                      (primaryFocus.context?.widget is EditableText ||
                       primaryFocus.context?.findAncestorWidgetOfExactType<EditableText>() != null ||
                       primaryFocus.context?.findAncestorWidgetOfExactType<TextField>() != null ||
                       (primaryFocus.hasFocus &&
                           (primaryFocus.debugLabel?.contains('EditableText') == true ||
                            primaryFocus.debugLabel?.contains('TextField') == true))));

              if (isEditingText) {
                return KeyEventResult.ignored;
              }

              if (event.logicalKey == LogicalKeyboardKey.delete || event.logicalKey == LogicalKeyboardKey.backspace) {
                if (_selectedCardId != null || _selectionState.hasSelection) {
                  _deleteSelection();
                  return KeyEventResult.handled;
                }
              }
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
            resizeToAvoidBottomInset: false,
          body: DragTarget<Object>(
            onWillAcceptWithDetails: (details) => details.data is AiMessage || details.data is AiMediaDragData,
            onAcceptWithDetails: (details) {
              final data = details.data;
              if (data is AiMessage) {
                _handleInsertAiMessageIntoCanvas(data, details.offset);
              } else if (data is AiMediaDragData) {
                _handleInsertAiMediaIntoCanvas(data, details.offset);
              }
            },
            builder: (context, candidateData, rejectedData) {
              return Stack(
                children: [
              // 1. Fundo do Canvas Infinito & Traços (Isolado com RepaintBoundary)
              Builder(
                builder: (context) {
                  final canvasBody = RepaintBoundary(
                    key: _canvasRepaintBoundaryKey,
                child: MouseRegion(
                cursor: _activeTool == 'laser' ? SystemMouseCursors.none : MouseCursor.defer,
                onHover: (event) {
                  _mousePosNotifier.value = event.localPosition;
                  if (_activeTool == 'laser') {
                    final rawCanvasPoint = (event.localPosition - _panOffset) / _zoomScale;
                    _laserEngine.updateHoverPosition(rawCanvasPoint);
                  }
                },
                onExit: (_) {
                  _mousePosNotifier.value = null;
                  if (_activeTool == 'laser') {
                    _laserEngine.updateHoverPosition(null);
                  }
                },
                child: DropTarget(
                  onDragDone: (detail) async {
                    final localPos = detail.localPosition;
                    final canvasPoint = (localPos - _panOffset) / _zoomScale;
                    for (final file in detail.files) {
                      final name = file.name.toLowerCase();
                      String path = file.path;
                      if (path.isEmpty || !File(path).existsSync()) {
                        try {
                          final bytes = await file.readAsBytes();
                          if (bytes.isNotEmpty) {
                            final tempDir = await getTemporaryDirectory();
                            final safeName = file.name
                                .split(RegExp(r'[/\\]'))
                                .last
                                .replaceAll(RegExp(r'[^\w\.\-]'), '_');
                            final tempFile = File('${tempDir.path}/drop_${DateTime.now().millisecondsSinceEpoch}_$safeName');
                            await tempFile.writeAsBytes(bytes);
                            path = tempFile.path;
                          }
                        } catch (e) {
                          debugPrint('[CanvasScaffold] Erro ao ler bytes do arquivo arrastado: $e');
                        }
                      }
                      final lower = path.toLowerCase();
                      if (name.endsWith('.pdf') || lower.endsWith('.pdf')) {
                        await _insertPdfCardFromPath(path, canvasPoint);
                        break;
                      } else if (name.endsWith('.png') || name.endsWith('.jpg') || name.endsWith('.jpeg') || name.endsWith('.webp') || name.endsWith('.gif') ||
                                 lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp') || lower.endsWith('.gif')) {
                        await _insertMediaCardFromPath(path, canvasPoint);
                        break;
                      }
                    }
                  },
                  child: CanvasInputRouter(
                    canvasContext: this,
                    activePenPreset: _activePenPreset,
                    activeStrokeUpdateNotifier: _activeStrokeUpdateNotifier,
                    selectionUpdateNotifier: _selectionUpdateNotifier,
                    panNotifier: _panNotifier,
                    zoomNotifier: _zoomNotifier,
                    dragPictureCache: _dragPictureCache,
                    isSelectingArea: _isSelectingAreaForAi || _isSelectingAreaForCas,
                    isHoveringGraphPlotArea: _isHoveringGraphPlotArea,
                    onScheduleBounceCheck: _scheduleBounceCheck,
                    onCommitStroke: (newStroke) {
                      final n = _currentNote;
                      if (n != null) {
                        final strokeToAdd = newStroke;
                        bool cardAttachmentChanged = false;

                        // Se o traço veio explicitamente com parentCardId (ex: draw-over em mídia), anexa ao card correspondente
                        if (strokeToAdd.parentCardId != null && n.cards.isNotEmpty) {
                          final cardIdx = n.cards.indexWhere((c) => c.id == strokeToAdd.parentCardId);
                          if (cardIdx >= 0) {
                            final card = n.cards[cardIdx];
                            if (card.cardType != CardType.pdf && !card.attachedStrokeIds.contains(strokeToAdd.id)) {
                              n.cards[cardIdx] = card.copyWith(
                                attachedStrokeIds: [...card.attachedStrokeIds, strokeToAdd.id],
                              );
                              cardAttachmentChanged = true;
                            }
                          }
                        }

                        n.addStroke(strokeToAdd);
                        _undoManager.pushCommand(
                          AddStrokeCommand(strokeToAdd),
                          execute: false,
                          note: n,
                        );
                        _strokesVersion++;
                        _committedStrokesNotifier.value++;
                        if (cardAttachmentChanged) {
                          setState(() {});
                        }
                        WorkspaceStorageService.instance.scheduleAutoSave(n);
                      }
                    },
                    builder: (context, getActiveStroke) {
                      final canvasLayer = RepaintBoundary(
                        key: _canvasSnapshotKey,
                        child: CanvasLayerStack(
                          note: _currentNote,
                          openNoteIds: _activeNoteIds.toSet(),
                          backgroundType: _currentBackground,
                          isSettingsOpen: _isSettingsOpen,
                          settings: _settings,
                          panNotifier: _panNotifier,
                          zoomNotifier: _zoomNotifier,
                          mousePosNotifier: _mousePosNotifier,
                          isInteractingNotifier: _isInteractingNotifier,
                          committedStrokesNotifier: _committedStrokesNotifier,
                          activeStrokeUpdateNotifier: _activeStrokeUpdateNotifier,
                          selectionUpdateNotifier: _selectionUpdateNotifier,
                          transientUpdateNotifier: _transientUpdateNotifier,
                          rulerUpdateNotifier: _rulerUpdateNotifier,
                          getActiveStroke: getActiveStroke,
                          selectionState: _selectionState,
                          getSelectionState: () => _selectionState,
                      strokesVersion: _strokesVersion,
                      transientPictureCache: _transientPictureCache,
                      dragPictureCache: _dragPictureCache,
                      laserEngine: _laserEngine,
                      rulerState: _rulerState,
                      protractorState: _protractorState,
                      selectedCardId: _selectedCardId,
                      activeTool: _activeTool,
                      eraserRadius: _eraserConfig.radius,
                      onSyncCardStrokes: _handleSyncCardStrokes,
                      onUpdateCard: (updated) {
                        final n = _currentNote;
                        if (n != null) {
                          final idx = n.cards.indexWhere((c) => c.id == updated.id);
                          if (idx != -1) {
                            final prev = n.cards[idx];
                            final deltaX = updated.x - prev.x;
                            final deltaY = updated.y - prev.y;
                            final angleDelta = updated.rotation - prev.rotation;
                            final isMedia = updated.cardType == CardType.media;
                            final scaleX = prev.width > 0 ? (updated.width / prev.width) : 1.0;
                            final prevMediaH = math.max(1.0, prev.height - 28.0);
                            final updatedMediaH = math.max(1.0, updated.height - 28.0);
                            final scaleY = isMedia
                                ? (updatedMediaH / prevMediaH)
                                : (prev.height > 0 ? (updated.height / prev.height) : 1.0);
                            final turnsDelta = (updated.imageRotationQuarterTurns - prev.imageRotationQuarterTurns) % 4;
                            final flipHChanged = updated.isFlippedHorizontal != prev.isFlippedHorizontal;
                            final flipVChanged = updated.isFlippedVertical != prev.isFlippedVertical;
                            final attachedIds = {...prev.allAttachedStrokeIds, ...updated.allAttachedStrokeIds};
                            final mediaCenter = isMedia
                                ? Offset(updated.x + updated.width / 2.0, updated.y + 28.0 + updatedMediaH / 2.0)
                                : updated.center;

                            bool strokesChanged = false;
                            final newStrokes = List.of(n.strokes);

                            // Auto-migra traços legados em mídia que ainda não possuíam normalizedPoints
                            if (isMedia && attachedIds.isNotEmpty) {
                              final prevRect = CardCoordinateMapper.getContentRect(prev);
                              if (prevRect != null) {
                                for (int i = 0; i < newStrokes.length; i++) {
                                  final s = newStrokes[i];
                                  if (attachedIds.contains(s.id) &&
                                      (s.normalizedPoints == null || s.normalizedPoints!.isEmpty) &&
                                      s.points.isNotEmpty) {
                                    final normPts = s.points
                                        .map(
                                          (sp) => StrokePoint(
                                            point: CardCoordinateMapper.canvasToNormalized(
                                              sp.point + s.transform,
                                              prevRect,
                                              quarterTurns: prev.imageRotationQuarterTurns,
                                              flipH: prev.isFlippedHorizontal,
                                              flipV: prev.isFlippedVertical,
                                            ),
                                            pressure: sp.pressure,
                                            tilt: sp.tilt,
                                          ),
                                        )
                                        .toList();
                                    newStrokes[i] = s.copyWith(
                                      parentCardId: updated.id,
                                      normalizedPoints: normPts,
                                    );
                                    strokesChanged = true;
                                  }
                                }
                              }
                            }

                            // Se for Rotação Interna de 90° (Quarter Turns)
                            if (turnsDelta != 0 && attachedIds.isNotEmpty) {
                              final quarterAngle = turnsDelta * math.pi / 2;
                              final center = mediaCenter;
                              for (int i = 0; i < newStrokes.length; i++) {
                                final s = newStrokes[i];
                                if (attachedIds.contains(s.id)) {
                                  final updatedPoints = s.points.map((p) => p.rotateAround(center, quarterAngle)).toList();
                                  final newBounds = updatedPoints.isNotEmpty
                                      ? SelectionGeometry.computePointsBounds(updatedPoints, s.strokeWidth).shift(s.transform)
                                      : null;
                                  newStrokes[i] = s.copyWith(
                                    points: updatedPoints,
                                    boundingBox: newBounds,
                                  )..cachedPath = null;
                                  strokesChanged = true;
                                }
                              }
                            } else if ((flipHChanged || flipVChanged) && attachedIds.isNotEmpty) {
                              // Se for Espelhamento Horizontal ou Vertical (Flips)
                              final center = mediaCenter;
                              for (int i = 0; i < newStrokes.length; i++) {
                                final s = newStrokes[i];
                                if (attachedIds.contains(s.id)) {
                                  final updatedPoints = s.points.map((p) {
                                    double px = p.point.dx;
                                    double py = p.point.dy;
                                    if (flipHChanged) px = 2 * center.dx - px;
                                    if (flipVChanged) py = 2 * center.dy - py;
                                    return StrokePoint(
                                      point: Offset(px, py),
                                      pressure: p.pressure,
                                      tilt: p.tilt,
                                    );
                                  }).toList();

                                  final newBounds = updatedPoints.isNotEmpty
                                      ? SelectionGeometry.computePointsBounds(updatedPoints, s.strokeWidth).shift(s.transform)
                                      : null;
                                  newStrokes[i] = s.copyWith(
                                    points: updatedPoints,
                                    boundingBox: newBounds,
                                  )..cachedPath = null;
                                  strokesChanged = true;
                                }
                              }
                            } else {
                              // Caso normal: Arraste (Translação), Resize ou Rotação livre

                              // 1. Translação (quando o card é arrastado)
                              if (deltaX != 0 || deltaY != 0) {
                                final deltaOffset = Offset(deltaX, deltaY);
                                for (int i = 0; i < newStrokes.length; i++) {
                                  final s = newStrokes[i];
                                  if (s.parentCardId == updated.id) {
                                    final newTrans = s.transform + deltaOffset;
                                    newStrokes[i] = s.copyWith(
                                      transform: newTrans,
                                      boundingBox: s.boundingBox?.shift(deltaOffset),
                                    );
                                    strokesChanged = true;
                                  } else if (attachedIds.contains(s.id)) {
                                    final updatedPoints = s.points.map((p) => p.translate(deltaOffset.dx, deltaOffset.dy)).toList();
                                    newStrokes[i] = s.copyWith(
                                      points: updatedPoints,
                                      boundingBox: s.boundingBox?.shift(deltaOffset),
                                    );
                                    strokesChanged = true;
                                  }
                                }
                              }

                              // 2. Redimensionamento / Scale (Bake proporcional a partir da origem do card)
                              if ((scaleX != 1.0 || scaleY != 1.0) && attachedIds.isNotEmpty) {
                                final originX = updated.x;
                                final originY = isMedia ? (updated.y + 28.0) : updated.y;
                                for (int i = 0; i < newStrokes.length; i++) {
                                  final s = newStrokes[i];
                                  if (attachedIds.contains(s.id)) {
                                    final updatedPoints = s.points.map((p) {
                                      final nx = originX + (p.point.dx - originX) * scaleX;
                                      final ny = originY + (p.point.dy - originY) * scaleY;
                                      return StrokePoint(
                                        point: Offset(nx, ny),
                                        pressure: p.pressure,
                                        tilt: p.tilt,
                                      );
                                    }).toList();

                                    final newBounds = updatedPoints.isNotEmpty
                                        ? SelectionGeometry.computePointsBounds(updatedPoints, s.strokeWidth).shift(s.transform)
                                        : null;
                                    newStrokes[i] = s.copyWith(
                                      points: updatedPoints,
                                      boundingBox: newBounds,
                                    )..cachedPath = null;
                                    strokesChanged = true;
                                  }
                                }
                              }

                              // 3. Rotação livre do card (ao redor do centro do card)
                              if (angleDelta != 0 && attachedIds.isNotEmpty) {
                                final center = updated.center;
                                for (int i = 0; i < newStrokes.length; i++) {
                                  final s = newStrokes[i];
                                  if (attachedIds.contains(s.id)) {
                                    final updatedPoints = s.points.map((p) => p.rotateAround(center, angleDelta)).toList();
                                    final newBounds = updatedPoints.isNotEmpty
                                        ? SelectionGeometry.computePointsBounds(updatedPoints, s.strokeWidth).shift(s.transform)
                                        : null;
                                    newStrokes[i] = s.copyWith(
                                      points: updatedPoints,
                                      boundingBox: newBounds,
                                    )..cachedPath = null;
                                    strokesChanged = true;
                                  }
                                }
                              }
                            }

                            if (strokesChanged) {
                              n.updateAllStrokes(newStrokes);
                              _strokesVersion++;
                              _strokeUpdateNotifier.value++;
                              _canvasUpdateNotifier.value++;
                            }

                            if ((updated.x != prev.x || updated.y != prev.y) &&
                                HardwareKeyboard.instance.isAltPressed) {
                              final screenSize = MediaQuery.sizeOf(context);
                              final safeZoom = _zoomScale <= 0 ? 1.0 : _zoomScale;
                              final viewportWorld = Rect.fromLTWH(
                                -_panOffset.dx / safeZoom,
                                -_panOffset.dy / safeZoom,
                                screenSize.width / safeZoom,
                                screenSize.height / safeZoom,
                              );
                              final visibleCards = n.cards.where((c) {
                                final r = Rect.fromLTWH(c.x, c.y, c.width, c.height);
                                return viewportWorld.overlaps(r);
                              }).toList();
                              final snap = CanvasSnapGuides.computeSnap(
                                movingCard: updated,
                                rawX: updated.x,
                                rawY: updated.y,
                                otherCards: visibleCards,
                              );
                              updated = updated.copyWith(x: snap.x, y: snap.y);
                              _snapGuidesNotifier.value = (
                                x: snap.verticalGuideX,
                                y: snap.horizontalGuideY,
                              );
                              _snapGuideClearTimer?.cancel();
                              _snapGuideClearTimer = Timer(
                                const Duration(milliseconds: 450),
                                () {
                                  if (mounted &&
                                      (_snapGuidesNotifier.value.x != null ||
                                          _snapGuidesNotifier.value.y != null)) {
                                    _snapGuidesNotifier.value =
                                        (x: null, y: null);
                                  }
                                },
                              );
                            }

                            _undoManager.pushCommand(
                              UpdateCardCommand(cardId: updated.id, previousCard: prev, newCard: updated),
                              execute: true,
                              note: n,
                            );
                            setState(() {});
                            _canvasUpdateNotifier.value++;
                            WorkspaceStorageService.instance.scheduleAutoSave(n);
                          }
                        }
                      },
                      onSelectCard: (cardId) {
                        if (_selectedCardId == cardId) return;
                        setState(() {
                          _selectedCardId = cardId;
                          _selectionState = SelectionState.empty();
                        });
                      },
                      onDeleteCard: (cardId) {
                        final n = _currentNote;
                        if (n != null) {
                          final target = n.cards.cast<CanvasCardModel?>().firstWhere((c) => c?.id == cardId, orElse: () => null);
                          if (target != null) {
                            final attachedIds = target.allAttachedStrokeIds;
                            final strokesToRemove = n.strokes
                                .where((s) => attachedIds.contains(s.id) || s.parentCardId == cardId)
                                .toList();
                            final cmds = <UndoCommand>[
                              if (strokesToRemove.isNotEmpty) RemoveStrokesCommand(strokesToRemove),
                              RemoveCardCommand(target),
                            ];
                            _undoManager.pushCommand(
                              cmds.length == 1 ? cmds.first : BatchCommand(cmds),
                              execute: true,
                              note: n,
                            );
                            if (strokesToRemove.isNotEmpty) {
                              _strokesVersion++;
                              _strokeUpdateNotifier.value++;
                              _canvasUpdateNotifier.value++;
                            }
                            setState(() {
                              if (_selectedCardId == cardId) _selectedCardId = null;
                            });
                            WorkspaceStorageService.instance.scheduleAutoSave(n);
                          }
                        }
                      },
                      onDuplicateCard: (card) {
                        final n = _currentNote;
                        if (n != null) {
                          final now = DateTime.now().millisecondsSinceEpoch;
                          final newAttachedIds = <String>[];
                          final clonedStrokes = <InkStroke>[];
                          
                          if (card.attachedStrokeIds.isNotEmpty) {
                            for (int i = 0; i < card.attachedStrokeIds.length; i++) {
                              final oldId = card.attachedStrokeIds[i];
                              final originalStroke = n.getStroke(oldId);
                              if (originalStroke != null) {
                                final newStrokeId = 'stroke_${now}_$i';
                                newAttachedIds.add(newStrokeId);
                                final shiftedPoints = originalStroke.points.map((p) => p.translate(30.0, 30.0)).toList();
                                final shiftedBounds = originalStroke.boundingBox?.shift(const Offset(30.0, 30.0));
                                clonedStrokes.add(originalStroke.copyWith(
                                  id: newStrokeId,
                                  points: shiftedPoints,
                                  boundingBox: shiftedBounds,
                                  parentCardId: 'card_$now',
                                ));
                              }
                            }
                          }

                          final dup = card.copyWith(
                            id: 'card_$now',
                            x: card.x + 30,
                            y: card.y + 30,
                            attachedStrokeIds: newAttachedIds,
                          );

                          if (clonedStrokes.isNotEmpty) {
                            n.addAllStrokes(clonedStrokes);
                            for (final s in clonedStrokes) {
                              _undoManager.pushCommand(AddStrokeCommand(s), execute: false, note: n);
                            }
                            _strokesVersion++;
                            _strokeUpdateNotifier.value++;
                            _canvasUpdateNotifier.value++;
                          }

                          _undoManager.pushCommand(
                            AddCardCommand(dup),
                            execute: true,
                            note: n,
                          );
                          _canvasUpdateNotifier.value++;
                          setState(() {
                            _selectedCardId = dup.id;
                          });
                          WorkspaceStorageService.instance.scheduleAutoSave(n);
                        }
                      },
                      onRulerStateChanged: (newState) {
                        setState(() {
                          _rulerState = newState;
                        });
                        _rulerUpdateNotifier.value++;
                      },
                      onProtractorStateChanged: (newState) {
                        setState(() {
                          _protractorState = newState;
                        });
                        _rulerUpdateNotifier.value++;
                      },
                      onCloseRuler: () {
                        setState(() {
                          _rulerState = _rulerState.copyWith(isVisible: false);
                        });
                        _rulerUpdateNotifier.value++;
                      },
                      onCloseProtractor: () {
                        setState(() {
                          _protractorState = _protractorState.copyWith(isVisible: false);
                        });
                        _rulerUpdateNotifier.value++;
                      },
                      onSolveWithAi: _handleSolveCardWithAi,
                      onAskAiText: _handleAskAiFromText,
                      onExtractLatex: _handleExtractLatexFromCard,
                      onAddCard: _handleAddCard,
                      onJumpToPdfSource: _handleJumpToPdfSource,
                      onDragPositionPreview: (card, rawX, rawY) {
                        if (rawX == null || rawY == null) {
                          _lastSnapPreviewPos = null;
                          _lastSnapPreviewMs = 0;
                          if (_snapGuidesNotifier.value.x != null ||
                              _snapGuidesNotifier.value.y != null) {
                            _snapGuidesNotifier.value = (x: null, y: null);
                          }
                          return;
                        }
                        final isAltPressed =
                            HardwareKeyboard.instance.isAltPressed;
                        if (!isAltPressed) {
                          if (_snapGuidesNotifier.value.x != null ||
                              _snapGuidesNotifier.value.y != null) {
                            _snapGuidesNotifier.value = (x: null, y: null);
                          }
                          return;
                        }

                        final n = _currentNote;
                        if (n == null) return;
                        final screenSize = MediaQuery.sizeOf(context);
                        final safeZoom = _zoomScale <= 0 ? 1.0 : _zoomScale;
                        final viewportWorld = Rect.fromLTWH(
                          -_panOffset.dx / safeZoom,
                          -_panOffset.dy / safeZoom,
                          screenSize.width / safeZoom,
                          screenSize.height / safeZoom,
                        );
                        final visibleCards = n.cards.where((c) {
                          final r = Rect.fromLTWH(c.x, c.y, c.width, c.height);
                          return viewportWorld.overlaps(r);
                        }).toList();
                        final snap = CanvasSnapGuides.computeSnap(
                          movingCard: card,
                          rawX: rawX,
                          rawY: rawY,
                          otherCards: visibleCards,
                        );
                        if (_snapGuidesNotifier.value.x != snap.verticalGuideX ||
                            _snapGuidesNotifier.value.y != snap.horizontalGuideY) {
                          _snapGuidesNotifier.value = (
                            x: snap.verticalGuideX,
                            y: snap.horizontalGuideY,
                          );
                        }
                      },
                      onHoverGraphPlotAreaChanged: (hovering) {
                        if (_isHoveringGraphPlotArea != hovering) {
                          if (WidgetsBinding.instance.schedulerPhase !=
                              SchedulerPhase.idle) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted &&
                                  _isHoveringGraphPlotArea != hovering) {
                                setState(
                                    () => _isHoveringGraphPlotArea = hovering);
                              }
                            });
                          } else {
                            setState(() => _isHoveringGraphPlotArea = hovering);
                          }
                        }
                      },
                    ),
                  );
                  final controller = _noteSwitchController;
                  if (controller == null) return canvasLayer;
                  return AnimatedBuilder(
                    animation: controller,
                    child: canvasLayer,
                    builder: (context, child) {
                      if (!controller.isAnimating || child == null) {
                        return child ?? const SizedBox.shrink();
                      }
                      final t = Curves.easeOutQuart.transform(controller.value);
                      return Opacity(
                        opacity: (0.78 + 0.22 * t).clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: _noteSwitchEnterOffset * (1.0 - t),
                          child: child,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        );
                  if (_currentNote?.noteType == NoteType.splitMedia) {
                    return SplitMediaNoteView(
                        note: _currentNote!,
                        canvasChild: canvasBody,
                        isEraserActive: _activeTool == 'eraser',
                        activePenColor: _activePenPreset.color,
                        activePenWidth: _activePenPreset.strokeWidth,
                        onCanvasContentReplaced: () {
                          final n = _currentNote;
                          if (n == null) return;
                          _panNotifier.value = Offset(n.panX, n.panY);
                          _zoomNotifier.value = n.zoomScale;
                          _selectionState = const SelectionState();
                          _selectedCardId = null;
                          _strokesVersion++;
                          _committedStrokesNotifier.value++;
                          setState(() {});
                        },
                        onScheduleSave: () {
                          final n = _currentNote;
                          if (n != null) {
                            WorkspaceStorageService.instance.scheduleAutoSave(n);
                          }
                        },
                        onInsertSnapshotImage: (snapPath) {
                          final pt =
                              (-_panOffset + const Offset(180, 180)) / _zoomScale;
                          _insertMediaCardFromPath(snapPath, pt);
                        },
                      );
                  }
                  return canvasBody;
                },
              ),

              // 2. Barra de Ações Rápidas da Seleção (Flutuante sobre a Bounding Box - Reativa a Coordinator, Selection e Pan/Zoom)
              ListenableBuilder(
                listenable: Listenable.merge([
                  _selectionUpdateNotifier,
                  FloatingBarsSpatialCoordinator.instance,
                  FloatingToolbarDockController.instance,
                ]),
                builder: (context, _) {
                  if (!_selectionState.hasSelection || _currentNote == null || _selectionState.bounds == null) {
                    FloatingBarsSpatialCoordinator.instance.clearActiveBar('stroke_selection');
                    return const SizedBox.shrink();
                  }
                  final effectiveBounds = _selectionState.transformBounds ??
                      (_selectionState.isDraggingSelection
                          ? _selectionState.bounds!.shift(_selectionState.dragOffset)
                          : _selectionState.bounds!);

                  final initZoom = _zoomNotifier.value <= 0 ? 1.0 : _zoomNotifier.value;
                  final initPan = _panNotifier.value;
                  final canvasBox = _currentNote?.noteType == NoteType.splitMedia
                      ? (_canvasRepaintBoundaryKey.currentContext?.findRenderObject() as RenderBox?)
                      : null;
                  final canvasOrigin = (canvasBox != null && canvasBox.hasSize)
                      ? canvasBox.localToGlobal(Offset.zero)
                      : Offset.zero;
                  final targetScreenRect = Rect.fromLTRB(
                    effectiveBounds.left * initZoom + initPan.dx + canvasOrigin.dx,
                    effectiveBounds.top * initZoom + initPan.dy + canvasOrigin.dy,
                    effectiveBounds.right * initZoom + initPan.dx + canvasOrigin.dx,
                    effectiveBounds.bottom * initZoom + initPan.dy + canvasOrigin.dy,
                  );

                  final coordinator = FloatingBarsSpatialCoordinator.instance;
                  final isDetached = coordinator.isCategoryDetached('stroke_selection');
                  final direction = coordinator.getCategoryAxis('stroke_selection');
                  const barEstimatedSize = Size(250, 48);
                  final barSize = direction == Axis.horizontal
                      ? barEstimatedSize
                      : Size(barEstimatedSize.height, barEstimatedSize.width);

                  final initialPlacement = coordinator.resolveContextualBar(
                    categoryKey: 'stroke_selection',
                    targetElementScreenAABB: targetScreenRect,
                    contextualBarSize: barSize,
                  );

                  final isCategoryDragging = coordinator.isCategoryDragging('stroke_selection');
                  final isEvadingStroke = FloatingToolbarDockController.instance.state.isEvadingStroke;

                  final barChild = RepaintBoundary(
                      child: IgnorePointer(
                        ignoring: isEvadingStroke,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 120),
                          opacity: isEvadingStroke ? 0.18 : 1.0,
                          child: AnimatedScale(
                            duration: const Duration(milliseconds: 140),
                            scale: isCategoryDragging ? 1.025 : (isEvadingStroke ? 0.985 : 1.0),
                            curve: Curves.easeOutCubic,
                            child: _selectionState.selectedCardIds.isNotEmpty
                                ? BulkSelectionDock(
                                    selectedCards: _currentNote?.cards
                                            .where((c) => _selectionState.selectedCardIds.contains(c.id))
                                            .toList() ??
                                        const [],
                                    selectedStrokeCount: _selectionState.selectedStrokeIds.length,
                                    availableColors: _penSlots.map((s) => s.color).toSet().toList(),
                                    direction: initialPlacement.effectiveAxis,
                                    isDetached: isDetached,
                                    isEvadingStroke: isEvadingStroke,
                                    onDragStart: (details) => coordinator.startCategoryDrag(
                                      'stroke_selection',
                                      coordinator.getBarScreenRect('stroke_selection')?.topLeft ?? initialPlacement.screenOffset,
                                      cursorGlobalPosition: details.globalPosition,
                                      targetElementScreenAABB: targetScreenRect,
                                    ),
                                    onDragUpdate: (details) {
                                      coordinator.updateCategoryDragWithCursor(
                                        'stroke_selection',
                                        details.globalPosition,
                                        barSize,
                                      );
                                    },
                                    onDragEnd: (details) => coordinator.endCategoryDrag('stroke_selection'),
                                    onToggleAxis: ([gripCenter]) => coordinator.toggleCategoryAxis('stroke_selection', gripCenter: gripCenter),
                                    onReattach: () => coordinator.reattachCategory('stroke_selection'),
                                    onReset: () => coordinator.resetCategory('stroke_selection'),
                                    onDuplicateAll: _duplicateSelectedStrokes,
                                    onDeleteAll: _deleteSelection,
                                    onDeselect: _deselect,
                                    onChangeStrokesColor: _changeSelectedStrokesColor,
                                    onRotateStrokes90: () => _rotateSelectedStrokesBy(math.pi / 2.0),
                                    onScaleStrokesWidth: _scaleSelectedStrokesWidth,
                                    onAskAi: _settings.enableAiSelectionActions
                                        ? () {
                                            _isAIOpen = true;
                                            _handleSubmitAiPrompt('O que significa ou como resolver o conteúdo selecionado?');
                                          }
                                        : null,
                                    onPlotMath: () => _handlePlotLassoSelection(targetScreenRect),
                                    onCardsMutated: () {
                                      _canvasUpdateNotifier.value++;
                                      if (mounted) setState(() {});
                                      final note = _currentNote;
                                      if (note != null) {
                                        WorkspaceStorageService.instance.scheduleAutoSave(note);
                                      }
                                    },
                                  )
                                : SelectionActionBar(
                              availableColors: _penSlots.map((s) => s.color).toSet().toList(),
                              onDuplicate: _duplicateSelectedStrokes,
                              onChangeColor: _changeSelectedStrokesColor,
                              onRotate90: () => _rotateSelectedStrokesBy(math.pi / 2.0),
                              onRotatePanStart: _onRotatePanStart,
                              onRotatePanUpdate: _onRotatePanUpdate,
                              onRotatePanEnd: _onRotatePanEnd,
                              onDelete: _deleteSelection,
                              onDeselect: _deselect,
                              direction: initialPlacement.effectiveAxis,
                              isDetached: isDetached,
                              isEvadingStroke: isEvadingStroke,
                              openPopoversUpward: initialPlacement.openPopoversUpward,
                              openPopoversLeftward: initialPlacement.openPopoversLeftward,
                              onToggleAxis: ([gripCenter]) => coordinator.toggleCategoryAxis('stroke_selection', gripCenter: gripCenter),
                              onReattach: () => coordinator.reattachCategory('stroke_selection'),
                              onReset: () => coordinator.resetCategory('stroke_selection'),
                              onDragStart: (details) => coordinator.startCategoryDrag(
                                'stroke_selection',
                                coordinator.getBarScreenRect('stroke_selection')?.topLeft ?? initialPlacement.screenOffset,
                                cursorGlobalPosition: details.globalPosition,
                                targetElementScreenAABB: targetScreenRect,
                              ),
                              onDragEnd: (details) => coordinator.endCategoryDrag('stroke_selection'),
                              onDragUpdate: (details) {
                                coordinator.updateCategoryDragWithCursor(
                                  'stroke_selection',
                                  details.globalPosition,
                                  barSize,
                                );
                              },
                              onScaleStrokeWidth: _scaleSelectedStrokesWidth,
                              onAskAi: _settings.enableAiSelectionActions
                                  ? () {
                                      _isAIOpen = true;
                                      _handleSubmitAiPrompt('O que significa ou como resolver o conteúdo selecionado?');
                                    }
                                  : null,
                              onPlotMath: () => _handlePlotLassoSelection(targetScreenRect),
                              onCasMath: () {
                                _handleCasRegionSelected(
                                  MathRegionSelection(
                                    screenRect: targetScreenRect,
                                    isLasso: false,
                                    screenLassoPoints: const <Offset>[],
                                  ),
                                );
                              },
                              isPlottingMath: _isPlottingLasso,
                            ),
                          ),
                        ),
                      ),
                    );
                  return ListenableBuilder(
                    listenable: Listenable.merge([
                      _panNotifier,
                      _zoomNotifier,
                      coordinator.dragTransformVersion,
                    ]),
                    child: barChild,
                    builder: (context, staticBarChild) {
                      final liveZoom = _zoomNotifier.value <= 0 ? 1.0 : _zoomNotifier.value;
                      final livePan = _panNotifier.value;
                      final bool isTransformTick =
                          _lastSelectionBarPan != livePan || _lastSelectionBarZoom != liveZoom;
                      _lastSelectionBarPan = livePan;
                      _lastSelectionBarZoom = liveZoom;

                      final liveRect = Rect.fromLTRB(
                        effectiveBounds.left * liveZoom + livePan.dx + canvasOrigin.dx,
                        effectiveBounds.top * liveZoom + livePan.dy + canvasOrigin.dy,
                        effectiveBounds.right * liveZoom + livePan.dx + canvasOrigin.dx,
                        effectiveBounds.bottom * liveZoom + livePan.dy + canvasOrigin.dy,
                      );
                      final livePlacement = coordinator.resolveContextualBar(
                        categoryKey: 'stroke_selection',
                        targetElementScreenAABB: liveRect,
                        contextualBarSize: barSize,
                      );
                      if (livePlacement.isHiddenOffscreen) {
                        return const SizedBox.shrink();
                      }
                      final isCategoryDragging = coordinator.isCategoryDragging('stroke_selection');
                      return AnimatedPositioned(
                        duration: (isCategoryDragging || _isInteractingNotifier.value || isTransformTick)
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                        top: livePlacement.screenOffset.dy,
                        left: livePlacement.screenOffset.dx,
                        child: staticBarChild!,
                      );
                    },
                  );
                },
              ),

              ValueListenableBuilder<({double? x, double? y})>(
                valueListenable: _snapGuidesNotifier,
                builder: (context, guides, _) {
                  if (guides.x == null && guides.y == null) {
                    return const SizedBox.shrink();
                  }
                  return Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: CanvasSnapGuidesPainter(
                          verticalGuideX: guides.x,
                          horizontalGuideY: guides.y,
                          panOffset: _panOffset,
                          zoomScale: _zoomScale,
                          accentColor: MoscaroThemeController
                              .instance.currentTheme.accentPrimary,
                        ),
                      ),
                    ),
                  );
                },
              ),

              // 2.6 Barra Contextual Flutuante do Card de Tabela / Planilha
              ListenableBuilder(
                listenable: Listenable.merge([
                  _selectedCardIdNotifier,
                  _canvasUpdateNotifier,
                  FloatingBarsSpatialCoordinator.instance,
                  FloatingToolbarDockController.instance,
                ]),
                builder: (context, _) {
                  final selId = _selectedCardIdNotifier.value;
                  final note = _currentNote;
                  if (selId == null || note == null) {
                    return const SizedBox.shrink();
                  }
                  final card = note.cards.cast<CanvasCardModel?>().firstWhere(
                        (c) => c?.id == selId,
                        orElse: () => null,
                      );
                  if (card == null || card.cardType != CardType.table) {
                    return const SizedBox.shrink();
                  }
                  if ((_selectionState.selectedCardIds.length + _selectionState.selectedStrokeIds.length) > 1) {
                    return const SizedBox.shrink();
                  }
                  final tableData = card.tableData ?? TableCardData.initial();
                  final initZoom = _zoomNotifier.value <= 0 ? 1.0 : _zoomNotifier.value;
                  final initPan = _panNotifier.value;
                  final canvasBox = _currentNote?.noteType == NoteType.splitMedia
                      ? (_canvasRepaintBoundaryKey.currentContext?.findRenderObject() as RenderBox?)
                      : null;
                  final canvasOrigin = (canvasBox != null && canvasBox.hasSize)
                      ? canvasBox.localToGlobal(Offset.zero)
                      : Offset.zero;
                  final cardScreenAABB = Rect.fromLTWH(
                    card.x * initZoom + initPan.dx + canvasOrigin.dx,
                    card.y * initZoom + initPan.dy + canvasOrigin.dy,
                    card.width * initZoom,
                    card.height * initZoom,
                  );
                  final coordinator = FloatingBarsSpatialCoordinator.instance;
                  const categoryKey = 'table_card';
                  final isDetached = coordinator.isCategoryDetached(categoryKey);
                  final direction = coordinator.getCategoryAxis(categoryKey);
                  final isEvadingStroke =
                      FloatingToolbarDockController.instance.state.isEvadingStroke;
                  final barSize = coordinator.getBarSize(categoryKey, direction);
                  final placement = coordinator.resolveContextualBar(
                    categoryKey: categoryKey,
                    targetElementScreenAABB: cardScreenAABB,
                    contextualBarSize: barSize,
                  );
                  final tableBarChild = MoscaroMorphContainer(
                      isVisible: true,
                      originOffset: direction == Axis.horizontal
                          ? Offset(0, placement.screenOffset.dy < cardScreenAABB.top ? 36 : -36)
                          : Offset(placement.screenOffset.dx < cardScreenAABB.left ? 36 : -36, 0),
                      scaleAlignment: direction == Axis.horizontal
                          ? (placement.screenOffset.dy < cardScreenAABB.top
                              ? Alignment.bottomCenter
                              : Alignment.topCenter)
                          : (placement.screenOffset.dx < cardScreenAABB.left
                              ? Alignment.centerRight
                              : Alignment.centerLeft),
                      builder: (context, v) => TableCardContextualBar(
                      data: tableData,
                      direction: direction,
                      isDetached: isDetached,
                      isEvadingStroke: isEvadingStroke,
                      openPopoversUpward: placement.openPopoversUpward,
                      openPopoversLeftward: placement.openPopoversLeftward,
                      onToggleAxis: ([gripCenter]) => coordinator
                          .toggleCategoryAxis(categoryKey, gripCenter: gripCenter),
                      onReattach: () => coordinator.reattachCategory(categoryKey),
                      onReset: () => coordinator.resetCategory(categoryKey),
                      onDragStart: (details) => coordinator.startCategoryDrag(
                        categoryKey,
                        coordinator.getBarScreenRect(categoryKey)?.topLeft ?? placement.screenOffset,
                        cursorGlobalPosition: details.globalPosition,
                        targetElementScreenAABB: cardScreenAABB,
                      ),
                      onDragEnd: (_) => coordinator.endCategoryDrag(categoryKey),
                      onDragUpdate: (details) =>
                          coordinator.updateCategoryDragWithCursor(
                        categoryKey,
                        details.globalPosition,
                        barSize,
                      ),
                      onChanged: (nextTable) {
                        final idx = note.cards.indexWhere((c) => c.id == card.id);
                        if (idx != -1) {
                          setState(() {
                            note.cards[idx] = card.copyWith(tableData: nextTable);
                          });
                          _canvasUpdateNotifier.value++;
                          WorkspaceStorageService.instance.scheduleAutoSave(note);
                        }
                      },
                      onPlotColumns: (points, regressionDegree) {
                        final series = GraphSeries(
                          id: 'series_table_${DateTime.now().millisecondsSinceEpoch}',
                          expression: '',
                          mode: GraphMode.pointTable2d,
                          points: points,
                          regressionDegree: regressionDegree,
                        );
                        final gData = GraphCardData.initial().copyWith(
                          series: [series],
                        );
                        setState(() {
                          _graphPopoverInitialExpression = null;
                          _graphPopoverInitialData = gData;
                          _isGraphPopoverOpen = true;
                        });
                      },
                    ),
                    );
                  return ListenableBuilder(
                    listenable: Listenable.merge([
                      _panNotifier,
                      _zoomNotifier,
                      coordinator.dragTransformVersion,
                    ]),
                    child: tableBarChild,
                    builder: (context, staticTableBar) {
                      final liveZoom = _zoomNotifier.value <= 0 ? 1.0 : _zoomNotifier.value;
                      final livePan = _panNotifier.value;
                      final liveAABB = Rect.fromLTWH(
                        card.x * liveZoom + livePan.dx + canvasOrigin.dx,
                        card.y * liveZoom + livePan.dy + canvasOrigin.dy,
                        card.width * liveZoom,
                        card.height * liveZoom,
                      );
                      final livePlacement = coordinator.resolveContextualBar(
                        categoryKey: categoryKey,
                        targetElementScreenAABB: liveAABB,
                        contextualBarSize: barSize,
                      );
                      if (livePlacement.isHiddenOffscreen) {
                        return const SizedBox.shrink();
                      }
                      return Positioned(
                        left: livePlacement.screenOffset.dx,
                        top: livePlacement.screenOffset.dy,
                        child: staticTableBar!,
                      );
                    },
                  );
                },
              ),

              // 2.5 Barra Contextual Flutuante do Card de Gráfico 2D/3D
              ListenableBuilder(
                listenable: Listenable.merge([
                  _selectedCardIdNotifier,
                  _canvasUpdateNotifier,
                  FloatingBarsSpatialCoordinator.instance,
                  FloatingToolbarDockController.instance,
                ]),
                builder: (context, _) {
                  final n = _currentNote;
                  final selId = _selectedCardId;
                  if (n == null || selId == null) {
                    FloatingBarsSpatialCoordinator.instance.clearActiveBar('graph_card');
                    return const SizedBox.shrink();
                  }
                  final card = n.cards.cast<CanvasCardModel?>().firstWhere(
                        (c) => c?.id == selId,
                        orElse: () => null,
                      );
                  if (card == null || card.type != CardType.graph || card.isCollapsed) {
                    FloatingBarsSpatialCoordinator.instance.clearActiveBar('graph_card');
                    return const SizedBox.shrink();
                  }

                  final coordinator = FloatingBarsSpatialCoordinator.instance;
                  const categoryKey = 'graph_card';
                  final isDetached = coordinator.isCategoryDetached(categoryKey);
                  final direction = coordinator.getCategoryAxis(categoryKey);
                  final isEvadingStroke = FloatingToolbarDockController.instance.state.isEvadingStroke;
                  const barEstimatedSize = Size(340, 44);
                  final barSize = direction == Axis.horizontal
                      ? barEstimatedSize
                      : Size(barEstimatedSize.height, barEstimatedSize.width);

                  final initZoom = _zoomNotifier.value <= 0 ? 1.0 : _zoomNotifier.value;
                  final initPan = _panNotifier.value;
                  final canvasBox = _currentNote?.noteType == NoteType.splitMedia
                      ? (_canvasRepaintBoundaryKey.currentContext?.findRenderObject() as RenderBox?)
                      : null;
                  final canvasOrigin = (canvasBox != null && canvasBox.hasSize)
                      ? canvasBox.localToGlobal(Offset.zero)
                      : Offset.zero;
                  final cardScreenAABB = Rect.fromLTWH(
                    card.x * initZoom + initPan.dx + canvasOrigin.dx,
                    card.y * initZoom + initPan.dy + canvasOrigin.dy,
                    card.width * initZoom,
                    card.height * initZoom,
                  );

                  final placement = coordinator.resolveContextualBar(
                    categoryKey: categoryKey,
                    targetElementScreenAABB: cardScreenAABB,
                    contextualBarSize: barSize,
                    ownerCardId: card.id,
                  );

                  if ((_selectionState.selectedCardIds.length + _selectionState.selectedStrokeIds.length) > 1) {
                    return const SizedBox.shrink();
                  }
                  final graphData = card.graphData ?? GraphCardData.initial();

                  final graphBarChild = MoscaroMorphContainer(
                      isVisible: true,
                      originOffset: placement.effectiveAxis == Axis.horizontal
                          ? Offset(0, placement.screenOffset.dy < cardScreenAABB.top ? 36 : -36)
                          : Offset(placement.screenOffset.dx < cardScreenAABB.left ? 36 : -36, 0),
                      scaleAlignment: placement.effectiveAxis == Axis.horizontal
                          ? (placement.screenOffset.dy < cardScreenAABB.top
                              ? Alignment.bottomCenter
                              : Alignment.topCenter)
                          : (placement.screenOffset.dx < cardScreenAABB.left
                              ? Alignment.centerRight
                              : Alignment.centerLeft),
                      builder: (context, v) => GraphCardContextualBar(
                        key: ValueKey('graph_ctx_bar_${card.id}'),
                        data: graphData,
                        categoryKey: categoryKey,
                        direction: placement.effectiveAxis,
                        isDetached: isDetached,
                        isEvadingStroke: isEvadingStroke,
                        openPopoversUpward: placement.openPopoversUpward,
                        openPopoversLeftward: placement.openPopoversLeftward,
                        screenOffset: placement.screenOffset,
                        onToggleAxis: ([gripCenter]) => coordinator.toggleCategoryAxis(categoryKey, gripCenter: gripCenter),
                        onRotate: (clockwise, [gripCenter]) => coordinator.rotateCategory(
                          categoryKey: categoryKey,
                          clockwise: clockwise,
                          gripCenter: gripCenter,
                        ),
                        onReattach: () => coordinator.reattachCategory(categoryKey),
                        onReset: () => coordinator.resetCategory(categoryKey),
                        onDragStart: (details) => coordinator.startCategoryDrag(
                          categoryKey,
                          coordinator.getBarScreenRect(categoryKey)?.topLeft ?? placement.screenOffset,
                          cursorGlobalPosition: details.globalPosition,
                          targetElementScreenAABB: cardScreenAABB,
                        ),
                        onDragEnd: (details) => coordinator.endCategoryDrag(categoryKey),
                        onDragUpdate: (details) => coordinator.updateCategoryDragWithCursor(
                          categoryKey,
                          details.globalPosition,
                          barSize,
                        ),
                        onChanged: (nextData) => _updateGraphCardData(card, nextData),
                        onOpenPresets: () {
                          setState(() {
                            _graphPopoverInitialData = graphData;
                            _graphPopoverInitialExpression = null;
                            _isGraphPopoverOpen = true;
                          });
                        },
                        onOpenTable: () {
                          setState(() {
                            _graphPopoverInitialData = graphData;
                            _graphPopoverInitialExpression = null;
                            _isGraphPopoverOpen = true;
                          });
                        },
                        onDelete: () {
                          _undoManager.pushCommand(
                            RemoveCardCommand(card),
                            execute: true,
                            note: n,
                          );
                          setState(() {
                            if (_selectedCardId == card.id) _selectedCardId = null;
                          });
                          _canvasUpdateNotifier.value++;
                          WorkspaceStorageService.instance.scheduleAutoSave(n);
                        },
                      ),
                    );

                  return ListenableBuilder(
                    listenable: Listenable.merge([
                      _panNotifier,
                      _zoomNotifier,
                      coordinator.dragTransformVersion,
                    ]),
                    child: graphBarChild,
                    builder: (context, staticGraphBar) {
                      final liveZoom = _zoomNotifier.value <= 0 ? 1.0 : _zoomNotifier.value;
                      final livePan = _panNotifier.value;
                      final bool isTransformTick =
                          _lastGraphBarPan != livePan || _lastGraphBarZoom != liveZoom;
                      _lastGraphBarPan = livePan;
                      _lastGraphBarZoom = liveZoom;

                      final liveAABB = Rect.fromLTWH(
                        card.x * liveZoom + livePan.dx + canvasOrigin.dx,
                        card.y * liveZoom + livePan.dy + canvasOrigin.dy,
                        card.width * liveZoom,
                        card.height * liveZoom,
                      );
                      final livePlacement = coordinator.resolveContextualBar(
                        categoryKey: categoryKey,
                        targetElementScreenAABB: liveAABB,
                        contextualBarSize: barSize,
                        ownerCardId: card.id,
                      );
                      if (livePlacement.isHiddenOffscreen) {
                        return const SizedBox.shrink();
                      }
                      final isCategoryDragging = coordinator.isCategoryDragging(categoryKey);
                      return AnimatedPositioned(
                        duration: (isCategoryDragging || _isInteractingNotifier.value || isTransformTick)
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                        left: livePlacement.screenOffset.dx,
                        top: livePlacement.screenOffset.dy,
                        child: staticGraphBar!,
                      );
                    },
                  );
                },
              ),

              // --- UI Overlays Isolados (Zero Rebuild do Canvas) ---
              Positioned.fill(
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    _isAIOpenNotifier,
                    _isSidebarOpenNotifier,
                    _isSettingsOpenNotifier,
                    _isGridMenuOpenNotifier,
                    _isCardsSubBarVisibleNotifier,
                    _isPenSubBarVisibleNotifier,
                    _activeToolNotifier,
                    _selectedCardIdNotifier,
                    _activeSettingsCategoryNotifier,
                  ]),
                  builder: (context, _) {
                    return Stack(
                      children: [
                        // 3. Visualização de Configurações (SettingsOverlayView no Canvas com Fundo Unificado e Transição Moscaro v2)
                        SettingsOverlayView(
                          isOpen: _isSettingsOpen,
                          leftOffset: _isSidebarOpen ? 348 : 0,
                          activeCategory: _activeSettingsCategory,
                          settings: _settings,
                          onUpdateSettings: _updateSettings,
                          onResetCategory: _resetSettingsCategory,
                        ),

              // 4. TabBar Superior (Alternância fluida entre Abas de Notas e Abas de Configurações)
              Positioned(
                top: MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
                    ? math.max(10.0, MediaQuery.paddingOf(context).top + 6.0)
                    : 48.0,
                left: _isSettingsOpen ? 8 : (_isSidebarOpen && MediaQuery.sizeOf(context).width >= 900 ? 348 : 16),
                right: _isSettingsOpen ? 8 : 16,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0.0, -0.35),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      );
                    },
                    child: _isSettingsOpen
                        ? SettingsTabBar(
                            key: const ValueKey('settings_tab_bar'),
                            activeCategory: _activeSettingsCategory,
                            onSelectCategory: (cat) {
                              _activeSettingsCategory = cat;
                            },
                            onBackToNotes: () {
                              _isSettingsOpen = false;
                            },
                          )
                        : NoteTabBar(
                            key: const ValueKey('note_tab_bar'),
                            activeNoteIds: List<String>.from(_activeNoteIds),
                            noteTitles: noteTitles,
                            selectedNoteId: _selectedNoteId,
                            isSidebarOpen: _isSidebarOpen,
                            isMinimapOpen: _isMinimapOpen,
                            onToggleMinimap: () {
                              setState(() {
                                _isMinimapOpen = !_isMinimapOpen;
                              });
                            },
                            onBackToHome: () {
                              _syncAiMessagesToNote(_currentNote, true);
                              final closingNote = _currentNote;
                              if (closingNote != null) {
                                WorkspaceStorageService.instance.queueAutosave(closingNote);
                                unawaited(WorkspaceStorageService.instance.flushPendingSaves());
                              }
                              widget.onBackToHome?.call(_activeNoteIds);
                            },
                            onOpenSettings: () {
                              _isSettingsOpen = true;
                            },
                            onSelectNote: (noteId) {
                              final note = _findNoteById(_notes, noteId) ?? _findNoteById(WorkspaceStorageService.instance.allNotes, noteId);
                              if (note != null) {
                                if (_selectedNoteId == note.id && note.isContentLoaded) return;
                                setState(() {
                                  _switchToNote(note);
                                });
                              }
                            },
                            onHoverNote: _prewarmNoteById,
                            onReorderTabs: (oldIndex, newIndex) {
                              setState(() {
                                final movedId = _activeNoteIds.removeAt(oldIndex);
                                _activeNoteIds.insert(newIndex, movedId);
                              });
                              AppSessionService.instance.saveSession(
                                activeScreen: 'canvas',
                                lastActiveNoteId: _selectedNoteId,
                                lastActiveNotePath: _currentNote?.filePath,
                                selectedTabNoteId: _selectedNoteId,
                                openTabNoteIds: List<String>.from(_activeNoteIds),
                              );
                            },
                            onCloseNote: (noteId) {
                              setState(() {
                                _activeNoteIds.remove(noteId);
                                if (_selectedNoteId == noteId) {
                                  final newSelectedId = _activeNoteIds.isNotEmpty ? _activeNoteIds.last : null;
                                  if (newSelectedId != null) {
                                    final note = _findNoteById(_notes, newSelectedId) ?? _findNoteById(WorkspaceStorageService.instance.allNotes, newSelectedId);
                                    if (note != null) {
                                      _switchToNote(note);
                                    } else {
                                      _selectedNoteId = null;
                                    }
                                  } else {
                                    _selectedNoteId = null;
                                  }
                                }
                                _selectionState = SelectionState.empty();
                              });
                              AppSessionService.instance.saveSession(
                                activeScreen: 'canvas',
                                lastActiveNoteId: _selectedNoteId,
                                lastActiveNotePath: _currentNote?.filePath,
                                selectedTabNoteId: _selectedNoteId,
                                openTabNoteIds: List<String>.from(_activeNoteIds),
                              );
                              if (_activeNoteIds.isEmpty) {
                                widget.onBackToHome?.call(_activeNoteIds);
                              }
                            },
                            onAddNote: () async {
                              final noteType =
                                  await showNoteTypePickerDialog(context);
                              if (noteType == null || !mounted) return;
                              await _addNewNote(
                                noteType == NoteType.splitMedia
                                    ? "Tela Dividida ${_notes.length + 1}"
                                    : "Nova Nota ${_notes.length + 1}",
                                noteType: noteType,
                              );
                            },
                            onAddNoteWithContext: (btnCtx) async {
                              final noteType =
                                  await showNoteTypePickerDialog(btnCtx);
                              if (noteType == null || !mounted) return;
                              await _addNewNote(
                                noteType == NoteType.splitMedia
                                    ? "Tela Dividida ${_notes.length + 1}"
                                    : "Nova Nota ${_notes.length + 1}",
                                noteType: noteType,
                              );
                            },
                            onToggleSidebar: () {
                              setState(() {
                                _isSidebarOpen = !_isSidebarOpen;
                                if (_isSidebarOpen && MediaQuery.sizeOf(context).width < 600) {
                                  _isAIOpen = false;
                                }
                              });
                            },
                          ),
                  ),
                ),
              ),

              // 4.4 Minimapa Espacial Retrátil (Estilo VS Code Minimap em 2D)
              if (_isMinimapOpen && !_isSettingsOpen)
                Positioned(
                  top: 76,
                  bottom: 20,
                  right: _isAIOpen ? (SettingsService.instance.currentSettings.aiSidebarWidth + 36.0) : 20.0,
                  child: CanvasMinimapWidget(
                    note: _currentNote,
                    panNotifier: _panNotifier,
                    zoomNotifier: _zoomNotifier,
                    committedStrokesNotifier: _committedStrokesNotifier,
                    viewportSize: MediaQuery.sizeOf(context),
                    onClose: () => setState(() => _isMinimapOpen = false),
                    onJumpToWorldPoint: (worldPoint) {
                      _setInteracting();
                      final size = MediaQuery.sizeOf(context);
                      final zoom = _zoomNotifier.value.clamp(0.05, 10.0);
                      _panNotifier.value = Offset(
                        math.min(0.0, size.width / 2.0 - worldPoint.dx * zoom),
                        math.min(0.0, size.height / 2.0 - worldPoint.dy * zoom),
                      );
                    },
                  ),
                ),

              // 4.5 Barreira transparente para fechar o Menu do Grid ao clicar fora
              if (_isGridMenuOpen)
                Positioned.fill(
                  key: const ValueKey('grid_menu_barrier'),
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () {
                      _isGridMenuOpen = false;
                    },
                    child: Container(color: Colors.transparent),
                  ),
                ),

              // 5 e 7. Sub-Barras Flutuantes e ToolbarPill encapsuladas em MovableToolbarContainer (144Hz Zero-Rebuild)
              Positioned.fill(
                key: const ValueKey('movable_toolbar_layer'),
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    _activeToolNotifier,
                    _isPenSubBarVisibleNotifier,
                    _isGridMenuOpenNotifier,
                    _isCardsSubBarVisibleNotifier,
                    _isMeasurementSubBarVisibleNotifier,
                    _selectionUpdateNotifier,
                    _rulerUpdateNotifier,
                    _isSidebarOpenNotifier,
                    _isAIOpenNotifier,
                    _aiSidebarWidthNotifier,
                    _isAiSidebarResizingNotifier,
                    SettingsService.instance.settingsNotifier,
                  ]),
                  builder: (context, _) {
                    final isAnySubBarVisible = !_isSettingsOpen &&
                        !_isGridMenuOpen &&
                        ((_activeTool == 'pen' && _isPenSubBarVisible) ||
                            _activeTool == 'select' ||
                            _activeTool == 'eraser' ||
                            _activeTool == 'shapes' ||
                            _isMeasurementSubBarVisible ||
                            _rulerState.isVisible ||
                            _protractorState.isVisible ||
                            _isCardsSubBarVisible);

                    double? activeToolAnchorOffsetY;
                    if (isAnySubBarVisible) {
                      if (_activeTool == 'pen') {
                        activeToolAnchorOffsetY = 110.0;
                      } else if (_activeTool == 'eraser') {
                        activeToolAnchorOffsetY = 150.0;
                      } else if (_activeTool == 'shapes') {
                        activeToolAnchorOffsetY = 190.0;
                      } else if (_activeTool == 'select') {
                        activeToolAnchorOffsetY = 230.0;
                      } else if (_isMeasurementSubBarVisible || _rulerState.isVisible || _protractorState.isVisible) {
                        activeToolAnchorOffsetY = 310.0;
                      } else if (_isCardsSubBarVisible) {
                        activeToolAnchorOffsetY = 350.0;
                      }
                    }

                    return Stack(
                      children: [
                        // Indicador de Carregamento Assíncrono de Mídia (Moscaro Loading Pulse)
                        if (_pendingMediaCanvasPoint != null)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: ValueListenableBuilder<Offset>(
                                valueListenable: _panNotifier,
                                builder: (context, pan, _) {
                                  return ValueListenableBuilder<double>(
                                    valueListenable: _zoomNotifier,
                                    builder: (context, zoom, _) {
                                      final screenPos = pan + _pendingMediaCanvasPoint! * zoom;
                                      return Stack(
                                        children: [
                                          Positioned(
                                            left: screenPos.dx,
                                            top: screenPos.dy,
                                            child: Transform.scale(
                                              scale: zoom.clamp(0.6, 1.3),
                                              alignment: Alignment.topLeft,
                                              child: const CanvasMediaLoadingPulse(),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  );
                                },
                              ),
                            ),
                          ),

                        // Overlay de Diagnóstico Visual dos Cards (Pressione F2 para ocultar/exibir)
                        if (_currentNote != null && _isDebugCardsOverlayVisible)
                          Positioned.fill(
                            child: ListenableBuilder(
                              listenable: Listenable.merge([_panNotifier, _zoomNotifier, _mousePosNotifier]),
                              builder: (context, _) => CardsDebugOverlay(
                                cards: _currentNote!.cards,
                                selectedCardId: _selectedCardId,
                                panOffset: _panOffset,
                                zoomScale: _zoomScale,
                                mousePos: _mousePosNotifier.value,
                                isVisible: _isDebugCardsOverlayVisible,
                              ),
                            ),
                          ),

                        // Ghost Preview magnético de encaixe para barras contextuais (Card Bars & Seleção)
                        const ContextualBarGhostPreview(),

                        // MovableToolbarContainer (Toolbar Principal + Sub-Barras acopladas com Ghost Snap)
                        if (!_isSettingsOpen)
                          ListenableBuilder(
                            listenable: Listenable.merge([
                              _isAIOpenNotifier,
                              _aiSidebarWidthNotifier,
                              _isAiSidebarResizingNotifier,
                            ]),
                            builder: (context, _) => MovableToolbarContainer(
                            dockController: FloatingToolbarDockController.instance,
                            viewportSize: MediaQuery.sizeOf(context),
                            leftSafeInset: (_isSidebarOpen ? math.min(376.0, MediaQuery.sizeOf(context).width * 0.85) : 12.0) +
                                MediaQuery.paddingOf(context).left,
                            rightSafeInset: (_isAIOpen ? math.min(_aiSidebarWidthNotifier.value + 36.0, MediaQuery.sizeOf(context).width * 0.85) : 12.0) +
                                MediaQuery.paddingOf(context).right,
                            bottomSafeInset: math.max(16.0, MediaQuery.paddingOf(context).bottom + 8.0) +
                                MediaQuery.viewInsetsOf(context).bottom,
                            isSidebarResizing: _isAiSidebarResizingNotifier.value,
                            isSubBarVisible: (_activeTool == 'pen' && _isPenSubBarVisible) ||
                                _activeTool == 'select' ||
                                _activeTool == 'eraser' ||
                                _activeTool == 'shapes' ||
                                _isMeasurementSubBarVisible ||
                                _rulerState.isVisible ||
                                _protractorState.isVisible,
                            isSecondarySubBarVisible: _isCardsSubBarVisible,
                            secondarySubBarBuilder: (context, direction, [orientation]) => CardsSubBar(
                              key: const ValueKey('cards_sub_bar'),
                              isVisible: true,
                              direction: direction,
                              activePreset: _activeCardPreset,
                              onSelectPreset: (preset) {
                                setState(() {
                                  _activeCardPreset = preset;
                                  _activeTool = 'card_insert';
                                  _isCardsSubBarVisible = false;
                                });
                              },
                            ),
                            subBarAnchorOffsetY: activeToolAnchorOffsetY,
                            isGridMenuOpen: _isGridMenuOpen,
                            gridMenuBuilder: (context, [Axis? axis]) => AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              reverseDuration: const Duration(milliseconds: 150),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              child: _isGridMenuOpen
                                  ? CanvasBackgroundSubBar(
                                      key: const ValueKey('grid_menu_open'),
                                      currentBackground: _currentBackground,
                                      gridSpacing: _currentNote?.gridSpacing ?? _settings.gridSpacing,
                                      onSelectGridSpacing: (spacing) {
                                        setState(() {
                                          _currentNote?.gridSpacing = spacing;
                                        });
                                        if (_currentNote != null) {
                                          WorkspaceStorageService.instance.scheduleAutoSave(_currentNote!);
                                          FamilySyncController.instance.broadcastNoteMetaUpdated(_currentNote!);
                                        }
                                      },
                                      direction: axis ?? FloatingToolbarDockController.instance.value.axis,
                                      onClose: () => setState(() => _isGridMenuOpen = false),
                                      onSelectBackground: (newBg) {
                                        setState(() {
                                          _currentBackground = newBg;
                                          _currentNote?.backgroundType = newBg;
                                        });
                                        if (_currentNote != null) {
                                          WorkspaceStorageService.instance.scheduleAutoSave(_currentNote!);
                                          FamilySyncController.instance.broadcastNoteMetaUpdated(_currentNote!);
                                        }
                                      },
                                    )
                                  : const SizedBox.shrink(key: ValueKey('grid_menu_closed')),
                            ),
                            subBarBuilder: (context, direction, [orientation]) {
                              final effectiveOrientation = orientation ?? BarOrientation.fromAxis(direction);
                              final isH = effectiveOrientation.axis == Axis.horizontal;
                              final textDirection = effectiveOrientation == BarOrientation.deg180 ? TextDirection.rtl : TextDirection.ltr;
                              final verticalDirection = effectiveOrientation == BarOrientation.deg270 ? VerticalDirection.up : VerticalDirection.down;
                              return Flex(
                                key: ValueKey(
                                  'sub_${_activeTool}_${_isPenSubBarVisible}_${_isMeasurementSubBarVisible}',
                                ),
                                direction: isH ? Axis.horizontal : Axis.vertical,
                                textDirection: textDirection,
                                verticalDirection: verticalDirection,
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // 1. Sub-Barra de Slots de Caneta
                                  if (_activeTool == 'pen' && _isPenSubBarVisible)
                                    PenSlotsSubBar(
                                      isVisible: true,
                                      direction: direction,
                                      orientation: effectiveOrientation,
                                      presets: _penSlots,
                                      activePresetId: _activeSlotId,
                                      onSelectPreset: (preset) {
                                        setState(() {
                                          PenSlotsController.instance.selectSlot(preset.id);
                                          _activeTool = 'pen';
                                          _selectionState = SelectionState.empty();
                                        });
                                      },
                                      onUpdatePreset: (updated) {
                                        PenSlotsController.instance.updateSlot(updated);
                                        setState(() {});
                                      },
                                      onReorderSlots: (oldIndex, newIndex) {
                                        PenSlotsController.instance.reorderSlots(oldIndex, newIndex);
                                        setState(() {});
                                      },
                                      onAddNewSlot: () {
                                        PenSlotsController.instance.addNewSlot();
                                        setState(() {
                                          _activeTool = 'pen';
                                          _selectionState = SelectionState.empty();
                                        });
                                      },
                                      onDeleteSlot: (slotId) {
                                        PenSlotsController.instance.deleteSlot(slotId);
                                        setState(() {});
                                      },
                                    ),

                                  // 2. Sub-Barra de Seleção
                                  if (_activeTool == 'select')
                                    SelectionSubBar(
                                      isVisible: true,
                                      direction: direction,
                                      activeType: _selectionType,
                                      onSelectType: (newType) {
                                        setState(() {
                                          _selectionType = newType;
                                          _selectionState = SelectionState.empty();
                                        });
                                      },
                                    ),

                                  // 3. Sub-Barra da Borracha
                                  if (_activeTool == 'eraser')
                                    EraserSubBar(
                                      isVisible: true,
                                      direction: direction,
                                      activeMode: _eraserConfig.mode,
                                      radius: _eraserConfig.radius,
                                      eraseHighlighterOnly: _eraserConfig.eraseHighlighterOnly,
                                      onSelectMode: (mode) {
                                        setState(() {
                                          _eraserConfig = _eraserConfig.copyWith(mode: mode);
                                          _settings = _settings.copyWith(lastEraserMode: mode.name);
                                        });
                                        SettingsService.instance.saveSettings(_settings);
                                      },
                                      onChangeRadius: (rad) {
                                        setState(() {
                                          _eraserConfig = _eraserConfig.copyWith(radius: rad);
                                          _settings = _settings.copyWith(lastEraserRadius: rad);
                                        });
                                        SettingsService.instance.saveSettings(_settings);
                                      },
                                      onToggleHighlighterOnly: (val) {
                                        setState(() {
                                          _eraserConfig = _eraserConfig.copyWith(eraseHighlighterOnly: val);
                                          _settings = _settings.copyWith(lastEraseHighlighterOnly: val);
                                        });
                                        SettingsService.instance.saveSettings(_settings);
                                      },
                                    ),

                                  // 4. Sub-Barra de Formas Geométricas
                                  if (_activeTool == 'shapes')
                                    ShapesSubBar(
                                      isVisible: true,
                                      direction: direction,
                                      activeShape: _activeShapeType,
                                      onSelectShape: (shape) {
                                        setState(() {
                                          _activeShapeType = shape;
                                        });
                                      },
                                    ),

                                  // 5. Sub-Barra de Instrumentos de Medição STEM
                                  if (_isMeasurementSubBarVisible || _rulerState.isVisible || _protractorState.isVisible)
                                    RulerSubBar(
                                      isVisible: true,
                                      direction: direction,
                                      activeTool: _activeMeasurementTool,
                                      onSelectTool: (tool) {
                                        setState(() {
                                          _activeMeasurementTool = tool;
                                          final viewportCenter = (-_panOffset + Offset(MediaQuery.of(context).size.width / 2, MediaQuery.of(context).size.height / 2)) / _zoomScale;
                                          if (tool == MeasurementToolType.ruler) {
                                            _protractorState = _protractorState.copyWith(isVisible: false);
                                            _rulerState = _rulerState.copyWith(
                                              isVisible: true,
                                              center: _rulerState.isVisible ? null : viewportCenter,
                                            );
                                          } else {
                                            _rulerState = _rulerState.copyWith(isVisible: false);
                                            _protractorState = _protractorState.copyWith(
                                              isVisible: true,
                                              center: _protractorState.isVisible ? null : viewportCenter,
                                            );
                                          }
                                        });
                                        _rulerUpdateNotifier.value++;
                                      },
                                    ),
                                ],
                              );
                            },
                            toolbarBuilder: (context, direction, isMinimized, onDragStart, onDragUpdate, onDragEnd, onToggleAxis, onToggleMinimize, onDoubleTapGrip, {onRotate, orientation}) {
                              return ToolbarPill(
                                currentBackground: _currentBackground,
                                direction: direction,
                                orientation: orientation,
                                onRotate: onRotate,
                                isMinimized: isMinimized,
                                onToggleAxis: onToggleAxis,
                                onToggleMinimize: onToggleMinimize,
                                onDragStart: onDragStart,
                                onDragUpdate: onDragUpdate,
                                onDragEnd: onDragEnd,
                                onDoubleTapGrip: onDoubleTapGrip,
                                currentPenWidth: _activePenPreset.strokeWidth,
                                currentEraserRadius: _eraserConfig.radius,
                                onScrubPenWidth: (delta) {
                                  final active = _activePenPreset;
                                  final updated = active.copyWith(strokeWidth: (active.strokeWidth + delta).clamp(1.0, 32.0));
                                  PenSlotsController.instance.updateSlot(updated);
                                  setState(() {});
                                },
                                onScrubEraserRadius: (delta) {
                                  setState(() {
                                    final newRad = (_eraserConfig.radius + delta).clamp(4.0, 80.0);
                                    _eraserConfig = _eraserConfig.copyWith(radius: newRad);
                                    _settings = _settings.copyWith(lastEraserRadius: newRad);
                                  });
                                  SettingsService.instance.saveSettings(_settings);
                                },
                                isAIOpen: _isAIOpen,
                                isPenActive: _activeTool == 'pen',
                                isEraserActive: _activeTool == 'eraser',
                                isShapesActive: _activeTool == 'shapes',
                                isSelectActive: _activeTool == 'select',
                                isLaserActive: _activeTool == 'laser',
                                isRulerActive: _isMeasurementSubBarVisible || _rulerState.isVisible || _protractorState.isVisible,
                                isCardsActive: _isCardsSubBarVisible || _activeCardPreset != null,
                                isCasMathActive: _isSelectingAreaForCas || _activeCasRecognition != null,
                                onToggleCasMath: _toggleCasMathSelection,
                                onToggleCards: () {
                                  _isCardsSubBarVisible = !_isCardsSubBarVisible;
                                  if (!_isCardsSubBarVisible) _activeCardPreset = null;
                                  _isPenSubBarVisible = false;
                                  _isGridMenuOpen = false;
                                  _isMeasurementSubBarVisible = false;
                                },
                                selectionType: _selectionType,
                                activePenPreset: _activePenPreset,
                                canUndo: canUndo,
                                canRedo: canRedo,
                                onUndo: _undo,
                                onRedo: _redo,
                                isGridMenuOpen: _isGridMenuOpen,
                                onToggleGridMenu: () {
                                  final next = !_isGridMenuOpen;
                                  _isGridMenuOpen = next;
                                  if (next) {
                                    _isPenSubBarVisible = false;
                                    _isCardsSubBarVisible = false;
                                    _isMeasurementSubBarVisible = false;
                                  }
                                },
                                onToggleRuler: () {
                                  setState(() {
                                    final bool isAnyMeasurementActive = _rulerState.isVisible || _protractorState.isVisible;
                                    if (isAnyMeasurementActive) {
                                      _isMeasurementSubBarVisible = false;
                                      _rulerState = _rulerState.copyWith(isVisible: false);
                                      _protractorState = _protractorState.copyWith(isVisible: false);
                                    } else {
                                      _isMeasurementSubBarVisible = true;
                                      _isPenSubBarVisible = false;
                                      _isCardsSubBarVisible = false;
                                      _isGridMenuOpen = false;
                                      final viewportCenter = (-_panOffset + Offset(MediaQuery.of(context).size.width / 2, MediaQuery.of(context).size.height / 2)) / _zoomScale;
                                      if (_activeMeasurementTool == MeasurementToolType.ruler) {
                                        _protractorState = _protractorState.copyWith(isVisible: false);
                                        _rulerState = _rulerState.copyWith(isVisible: true, center: viewportCenter);
                                      } else {
                                        _rulerState = _rulerState.copyWith(isVisible: false);
                                        _protractorState = _protractorState.copyWith(isVisible: true, center: viewportCenter);
                                      }
                                    }
                                  });
                                  _rulerUpdateNotifier.value++;
                                },
                                onBackgroundChanged: (newBg) {
                                  setState(() {
                                    _currentBackground = newBg;
                                    _currentNote?.backgroundType = newBg;
                                  });
                                  if (_currentNote != null) {
                                    WorkspaceStorageService.instance.scheduleAutoSave(_currentNote!);
                                    FamilySyncController.instance.broadcastNoteMetaUpdated(_currentNote!);
                                  }
                                },
                                onSelectPen: () {
                                  setState(() {
                                    _activeTool = 'pen';
                                    _isPenSubBarVisible = true;
                                    _isGridMenuOpen = false;
                                    _selectionState = SelectionState.empty();
                                  });
                                  _selectionUpdateNotifier.value++;
                                },
                                onSelectEraser: () {
                                  setState(() {
                                    _activeTool = 'eraser';
                                    _isPenSubBarVisible = false;
                                    _isGridMenuOpen = false;
                                    _selectionState = SelectionState.empty();
                                  });
                                  _selectionUpdateNotifier.value++;
                                },
                                onSelectShapes: () {
                                  setState(() {
                                    _activeTool = 'shapes';
                                    _isPenSubBarVisible = false;
                                    _isGridMenuOpen = false;
                                    _selectionState = SelectionState.empty();
                                  });
                                  _selectionUpdateNotifier.value++;
                                },
                                onSelectTool: () {
                                  setState(() {
                                    _activeTool = 'select';
                                    _isPenSubBarVisible = false;
                                    _isGridMenuOpen = false;
                                    _selectionState = SelectionState.empty();
                                  });
                                  _selectionUpdateNotifier.value++;
                                },
                                onSelectLaser: () {
                                  setState(() {
                                    _activeTool = 'laser';
                                    _isPenSubBarVisible = false;
                                    _isGridMenuOpen = false;
                                    _selectionState = SelectionState.empty();
                                  });
                                  _selectionUpdateNotifier.value++;
                                },
                                onToggleAI: () {
                                  final nextOpen = !_isAIOpen;
                                  final shouldCloseSidebar = nextOpen && _isSidebarOpen && MediaQuery.sizeOf(context).width < 600;
                                  if (shouldCloseSidebar) {
                                    setState(() {
                                      _isAIOpen = nextOpen;
                                      _isSidebarOpen = false;
                                    });
                                  } else {
                                    _isAIOpen = nextOpen;
                                  }
                                  _isAIOpenNotifier.value = nextOpen;
                                },
                              );
                            },
                          ),
                          ),
                      ],
                    );
                  },
                ),
              ),

              // 8. Sidebar Esquerda de Notas & Cadernos
              NoteSidebar(
                isOpen: _isSidebarOpen,
                selectedNoteId: _selectedNoteId,
                onClose: () {
                  setState(() {
                    _isSidebarOpen = false;
                  });
                },
                onSelectNote: (selectedNote) {
                  setState(() {
                    _switchToNote(selectedNote);
                    if (MediaQuery.sizeOf(context).width < 600) {
                      _isSidebarOpen = false;
                    }
                  });
                },
                onAddNote: () async {
                  final noteType = await showNoteTypePickerDialog(context);
                  if (noteType == null || !mounted) return;
                  await _addNewNote(
                    noteType == NoteType.splitMedia
                        ? "Tela Dividida ${_notes.length + 1}"
                        : "Nova Nota ${_notes.length + 1}",
                    noteType: noteType,
                  );
                },
                onNotesDeleted: (deletedIds) {
                  setState(() {
                    _activeNoteIds.removeWhere((id) => deletedIds.contains(id));
                    if (_selectedNoteId != null &&
                        deletedIds.contains(_selectedNoteId)) {
                      final newSelectedId =
                          _activeNoteIds.isNotEmpty ? _activeNoteIds.last : null;
                      if (newSelectedId != null) {
                        final nextNote = _findNoteById(_notes, newSelectedId) ??
                            _findNoteById(
                              WorkspaceStorageService.instance.allNotes,
                              newSelectedId,
                            );
                        if (nextNote != null) {
                          _switchToNote(nextNote);
                        } else {
                          _selectedNoteId = null;
                        }
                      } else {
                        _selectedNoteId = null;
                      }
                    }
                    _selectionState = SelectionState.empty();
                  });
                  AppSessionService.instance.saveSession(
                    activeScreen: 'canvas',
                    lastActiveNoteId: _selectedNoteId,
                    lastActiveNotePath: _currentNote?.filePath,
                    selectedTabNoteId: _selectedNoteId,
                    openTabNoteIds: List<String>.from(_activeNoteIds),
                  );
                },
              ),

              // 7. Painel Lateral Direito da IA (Isolado de rebuilds da raiz e ferramentas)
              ListenableBuilder(
                listenable: Listenable.merge([_isAIOpenNotifier, _aiChatRevisionNotifier]),
                builder: (context, _) => AiSidebar(
                  key: _aiSidebarKey,
                  isOpen: _isAIOpen,
                  onWidthChanged: (w) => _aiSidebarWidthNotifier.value = w,
                  onResizingChanged: (r) => _isAiSidebarResizingNotifier.value = r,
                  onClose: () {
                    _isAIOpen = false;
                    _isAIOpenNotifier.value = false;
                  },
                  messages: _aiMessages,
                  isStreaming: _isAiStreaming,
                  activeModel: _activeAiModel,
                  activeScope: _activeAiScope,
                  availableNoteTitles: _notes.map((n) => n.title).toList(),
                  onSelectModel: (m) {
                    _activeAiModel = m;
                    SettingsService.instance.updateSettings(
                      SettingsService.instance.currentSettings.copyWith(
                        selectedAiModelId: m.id,
                      ),
                    );
                    _aiChatRevisionNotifier.value++;
                  },
                  onSelectScope: (s) {
                    _activeAiScope = s;
                    _aiChatRevisionNotifier.value++;
                  },
                  onSubmitPrompt: _handleSubmitAiPrompt,
                  onClearChat: () {
                    _aiStreamSubscription?.cancel();
                    _aiStreamSubscription = null;
                    _isAiStreaming = false;
                    _aiMessages.clear();
                    final activeNote = _currentNote;
                    if (activeNote != null) {
                      activeNote.aiChatHistory.clear();
                      activeNote.updatedAt = DateTime.now();
                      unawaited(WorkspaceStorageService.instance.saveNoteNow(activeNote, broadcastSync: false));
                    }
                    _aiChatRevisionNotifier.value++;
                  },
                  onInsertIntoCanvas: (msg) {
                    _handleInsertAiMessageIntoCanvas(msg);
                  },
                  onInsertMediaIntoCanvas: (mediaData) {
                    _handleInsertAiMediaIntoCanvas(mediaData);
                  },
                  onOpenSettings: () {
                    setState(() {
                      _isSettingsOpen = true;
                      _activeSettingsCategory = SettingsCategory.ai;
                    });
                  },
                  onSelectCanvasArea: _startAreaCaptureForAi,
                ),
              ),

              // Overlay de Seleção de Área do Canvas para IA
              if (_isSelectingAreaForAi)
                Positioned.fill(
                  child: CanvasAreaSelectionOverlay(
                    onAreaSelected: _handleAreaSelectedForAi,
                    onCancel: () {
                      setState(() {
                        _isSelectingAreaForAi = false;
                      });
                    },
                  ),
                ),

              // Overlay de Seleção Matemática para Motor CAS Local
              if (_isSelectingAreaForCas)
                Positioned.fill(
                  child: MathRegionSelectionOverlay(
                    onRegionSelected: _handleCasRegionSelected,
                    onCancel: () {
                      setState(() {
                        _isSelectingAreaForCas = false;
                      });
                    },
                  ),
                ),

              // Popover Moscaro v2 do Motor CAS Local
              if (_activeCasRecognition != null)
                _buildPositionedCasPopover(context),

              // Popover Moscaro v2 do Plotador de Gráficos 2D/3D
              if (_isGraphPopoverOpen)
                Positioned.fill(
                  child: Stack(
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          setState(() {
                            _isGraphPopoverOpen = false;
                            _graphPopoverInitialExpression = null;
                            _graphPopoverInitialData = null;
                          });
                        },
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.28),
                        ),
                      ),
                      Center(
                        child: GraphPlotterPopover(
                          initialData: _graphPopoverInitialData,
                          initialExpression: _graphPopoverInitialExpression,
                          onPinToCanvas: _handlePinGraphToCanvas,
                          onExportPng: _handleExportGraphPng,
                          onClose: () {
                            setState(() {
                              _isGraphPopoverOpen = false;
                              _graphPopoverInitialExpression = null;
                              _graphPopoverInitialData = null;
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                ),

              // 9. Barra de Título Customizada Moscaro (Frameless Window Header com Suíte Dev sob kDebugMode)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: MoscaroWindowTitleBar(
                  onHotReload: () {
                    VmServiceClient.instance.hotReload();
                  },
                  onHotRestart: () async {
                    final didRestart = await VmServiceClient.instance.hotRestart();
                    if (!didRestart) {
                      WidgetsBinding.instance.reassembleApplication();
                      DevHubServer.instance.logAction('Para compilar arquivos em disco, pressione "R" no terminal do flutter run.');
                    }
                  },
                  onToggleFps: () {
                    DiagnosticsOverrideController.instance.cycleHudMode();
                  },
                  isFpsActive: DiagnosticsOverrideController.instance.hudMode != PerformanceHudDisplayMode.off,
                  isDebugCardsActive: _isDebugCardsOverlayVisible,
                  onToggleDebugCards: () {
                    setState(() {
                      _isDebugCardsOverlayVisible = !_isDebugCardsOverlayVisible;
                      CardsTelemetryController.instance.isOverlayActive = _isDebugCardsOverlayVisible;
                    });
                  },
                  onOpenDevHub: () {
                    DevHubServer.instance.openInBrowser();
                  },
                ),
              ),

              // 10. MiniHUD de Performance (FPS, 1% Low, Latência de UI e Raster)
              const PerformanceDebugHud(),

              // 11. Toast Efêmero de Zoom (Moscaro v2 liquid glass)
              Positioned(
                bottom: 24.0,
                right: 24.0,
                child: EphemeralZoomToast(zoomNotifier: _zoomNotifier),
              ),
            ],
          );
        },
      ),
    ),
  ],
);
            },
          ),
        ),
      ),
    ),
  );
}

  Future<String?> _renderSelectedStrokesToBase64() async {
    final note = _currentNote;
    if (note == null || !_selectionState.hasSelection || _selectionState.bounds == null) return null;

    final selectedIds = _selectionState.selectedStrokeIds;
    final selectedStrokes = note.strokes.where((s) => selectedIds.contains(s.id)).toList();
    if (selectedStrokes.isEmpty) return null;

    final bounds = _selectionState.bounds!;
    const padding = 28.0;
    final paddedBounds = bounds.inflate(padding);

    const maxDimension = 1600.0;
    final maxPadded = math.max(paddedBounds.width, paddedBounds.height);
    final scale = maxPadded > maxDimension ? maxDimension / maxPadded : 1.0;

    final targetWidth = math.max(200.0, (paddedBounds.width * scale).roundToDouble());
    final targetHeight = math.max(200.0, (paddedBounds.height * scale).roundToDouble());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, targetWidth, targetHeight));

    // Fundo escuro matching o canvas para que traços brancos e neon fiquem nítidos para a Visão da IA
    canvas.drawRect(
      Rect.fromLTWH(0, 0, targetWidth, targetHeight),
      Paint()..color = const Color(0xFF0D0E12),
    );
    canvas.scale(scale, scale);
    canvas.translate(-paddedBounds.left, -paddedBounds.top);

    final reusablePaint = Paint();
    for (final stroke in selectedStrokes) {
      if (stroke.points.isEmpty) continue;
      StrokePictureCache.drawSingleStroke(canvas, stroke, reusablePaint);
    }

    final picture = recorder.endRecording();
    final img = await picture.toImage(targetWidth.round(), targetHeight.round());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return null;
    return base64Encode(byteData.buffer.asUint8List());
  }

  Future<String?> _renderNoteStrokesToBase64(NoteDocument note) async {
    if (note.strokes.isEmpty) return null;

    final allPoints = <Offset>[];
    for (final s in note.strokes) {
      for (final p in s.points) {
        allPoints.add(p.point);
      }
    }
    if (allPoints.isEmpty) return null;

    double minX = double.infinity, minY = double.infinity, maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final p in allPoints) {
      if (p.dx < minX) minX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy > maxY) maxY = p.dy;
    }

    final rawBounds = Rect.fromLTRB(minX, minY, maxX, maxY);
    const padding = 36.0;
    final paddedBounds = rawBounds.inflate(padding);

    // Escala proporcional com limite de até 1920px no maior eixo para que nenhum traço seja cortado fora
    const maxDimension = 1920.0;
    final maxPadded = math.max(paddedBounds.width, paddedBounds.height);
    final scale = maxPadded > maxDimension ? maxDimension / maxPadded : 1.0;

    final targetWidth = math.max(240.0, (paddedBounds.width * scale).roundToDouble());
    final targetHeight = math.max(240.0, (paddedBounds.height * scale).roundToDouble());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, targetWidth, targetHeight));

    // Fundo escuro matching o canvas para que traços brancos e neon fiquem nítidos para a Visão da IA
    canvas.drawRect(
      Rect.fromLTWH(0, 0, targetWidth, targetHeight),
      Paint()..color = const Color(0xFF0D0E12),
    );
    canvas.scale(scale, scale);
    canvas.translate(-paddedBounds.left, -paddedBounds.top);

    final reusablePaint = Paint();
    for (final stroke in note.strokes) {
      if (stroke.points.isEmpty) continue;
      StrokePictureCache.drawSingleStroke(canvas, stroke, reusablePaint);
    }

    final picture = recorder.endRecording();
    final img = await picture.toImage(targetWidth.round(), targetHeight.round());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return null;
    return base64Encode(byteData.buffer.asUint8List());
  }

  Future<void> _handleSubmitAiPrompt(String promptText, [List<String>? userAttachedImagesBase64]) async {
    if (promptText.trim().isEmpty && (userAttachedImagesBase64 == null || userAttachedImagesBase64.isEmpty)) return;

    final promptNote = _currentNote;

    final userMsg = AiMessage(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      role: AiMessageRole.user,
      content: promptText.trim(),
      timestamp: DateTime.now(),
      attachedImagesBase64: userAttachedImagesBase64 ?? const [],
    );

    final assistantMsgId = (DateTime.now().millisecondsSinceEpoch + 1).toString();
    final assistantMsg = AiMessage(
      id: assistantMsgId,
      role: AiMessageRole.assistant,
      content: '',
      timestamp: DateTime.now(),
      isStreaming: true,
      modelName: _activeAiModel.displayName,
    );

    _aiMessages.add(userMsg);
    _aiMessages.add(assistantMsg);
    _isAiStreaming = true;
    _aiChatRevisionNotifier.value++;
    if (promptNote != null) {
      _syncAiMessagesToNote(promptNote);
      WorkspaceStorageService.instance.scheduleAutoSave(promptNote);
    }

    // Constrói o contexto com base nos elementos selecionados, notas mencionadas (@) e grau de consciência ativo
    String scopeContext = '';
    final imagesList = <String>[];
    final hasUserAttachedImages = userAttachedImagesBase64 != null && userAttachedImagesBase64.isNotEmpty;
    if (hasUserAttachedImages) {
      imagesList.addAll(userAttachedImagesBase64);
      scopeContext +=
          'O usuário enviou ${userAttachedImagesBase64.length} imagem(ns) em anexo (captura de área do canvas / imagem anexada). '
          'Analise com atenção TODO o conteúdo visual desta(s) imagem(ns), incluindo qualquer caligrafia, cálculo ou rascunho manuscrito.\n';
    }

    final note = _currentNote;

    // 1. Processamento de Menções @nome_da_nota no prompt
    final mentionMatches = RegExp(r'@([a-zA-Z0-9_\-]+)').allMatches(promptText);
    if (mentionMatches.isNotEmpty) {
      final mentionedTitles = mentionMatches.map((m) => m.group(1)!.replaceAll('_', ' ').toLowerCase()).toSet();
      for (final n in _notes) {
        final nTitleLower = n.title.toLowerCase();
        final nTitleSanitized = n.title.replaceAll(' ', '_').toLowerCase();
        if (mentionedTitles.contains(nTitleLower) || mentionedTitles.contains(nTitleSanitized)) {
          scopeContext += '\n--- NOTA MENCIONADA: [${n.title}] ---\n';
          if (n.cards.isNotEmpty) {
            scopeContext += 'Cards na nota:\n${n.cards.map((c) => '[${c.title}]: ${c.content}').join('\n')}\n';
          }
          if (n.strokes.isNotEmpty) {
            final strokeImg = await _renderNoteStrokesToBase64(n);
            if (strokeImg != null) {
              imagesList.add(strokeImg);
              scopeContext += '(Traços desenhados na nota [${n.title}] incluídos como imagem em anexo)\n';
            }
          }
        }
      }
    }

    // 2. Processamento dos Escopos Ativos
    if (_selectionState.hasSelection && note != null) {
      final selectedIds = _selectionState.selectedStrokeIds;
      final selectedStrokes = note.strokes.where((s) => selectedIds.contains(s.id)).toList();
      if (selectedStrokes.isNotEmpty) {
        final img = await _renderSelectedStrokesToBase64();
        if (img != null) imagesList.add(img);
        scopeContext += '\nImagem em anexo com a caligrafia/desenho selecionado pelo usuário no canvas. Interprete o conteúdo como a mensagem/dúvida do usuário e responda diretamente a ela.';
      }
      if (_selectedCardId != null) {
        final card = note.cards.cast<CanvasCardModel?>().firstWhere((c) => c?.id == _selectedCardId, orElse: () => null);
        if (card != null) {
          scopeContext += '\nCard selecionado:\n[${card.title}]:\n${card.content}';
        }
      }
    } else if (_activeAiScope == AiScopeType.activeNote && note != null) {
      scopeContext += '\n--- NOTA ATIVA ATUAL: [${note.title}] ---\n';
      if (note.cards.isNotEmpty) {
        final deepContextEnabled = SettingsService.instance.settings.enableDeepNoteContext;
        for (final c in note.cards) {
          if (c.cardType == CardType.pdf && c.pdfPath != null) {
            scopeContext += '\n[Documento PDF: ${c.title}]\n';
            if (deepContextEnabled) {
              try {
                final totalPages = math.min(c.totalPdfPages, 20);
                for (int p = 1; p <= totalPages; p++) {
                  final pageText = await PdfDocumentService.instance.loadPageText(c.pdfPath!, p);
                  if (pageText != null && pageText.fullText.trim().isNotEmpty) {
                    scopeContext += 'Página $p:\n${pageText.fullText}\n';
                  }
                }
              } catch (e) {
                debugPrint('[DeepContext] Erro ao extrair texto do PDF: $e');
              }
            } else {
              try {
                final pageText = await PdfDocumentService.instance.loadPageText(c.pdfPath!, c.currentPdfPage);
                if (pageText != null && pageText.fullText.trim().isNotEmpty) {
                  scopeContext += 'Página atual (${c.currentPdfPage}):\n${pageText.fullText}\n';
                }
              } catch (_) {}
            }
          } else if (c.cardType == CardType.media && c.mediaData != null && c.mediaData!.isNotEmpty) {
            if (deepContextEnabled && !hasUserAttachedImages && !imagesList.contains(c.mediaData!)) {
              imagesList.add(c.mediaData!);
              scopeContext += '\n[Card de Imagem/Mídia anexado ao Canvas incluído para análise visual]\n';
            }
          } else if (c.content.isNotEmpty) {
            scopeContext += '\nCard [${c.title}]:\n${c.content}\n';
          }
        }
      }
      if (note.strokes.isNotEmpty && !hasUserAttachedImages) {
        final strokeImg = await _renderNoteStrokesToBase64(note);
        if (strokeImg != null) {
          imagesList.add(strokeImg);
          scopeContext += '(Traços e caligrafia manuscrita da nota atual incluídos como imagem em anexo. Leia e interprete os traços desenhados)\n';
        }
      }
    } else if (_activeAiScope == AiScopeType.currentNotebook && note != null) {
      final currentDir = note.filePath != null ? File(note.filePath!).parent.path : null;
      final notebookNotes = currentDir != null
          ? _notes.where((n) => n.filePath != null && File(n.filePath!).parent.path == currentDir).toList()
          : <NoteDocument>[note];
      final notebookName = currentDir != null
          ? currentDir.split(Platform.pathSeparator).last
          : 'Caderno Atual';
      scopeContext += '\n--- CADERNO ATUAL: [$notebookName] (${notebookNotes.length} notas) ---\n';
      for (final n in notebookNotes) {
        scopeContext += '\nNota: [${n.title}]\n';
        if (n.cards.isNotEmpty) {
          final deepContextEnabled = SettingsService.instance.settings.enableDeepNoteContext;
          for (final c in n.cards) {
            if (c.cardType == CardType.pdf && c.pdfPath != null) {
              scopeContext += '- [Documento PDF em ${n.title}: ${c.title}]\n';
              if (deepContextEnabled) {
                try {
                  final totalPages = math.min(c.totalPdfPages, 20);
                  for (int p = 1; p <= totalPages; p++) {
                    final pageText = await PdfDocumentService.instance.loadPageText(c.pdfPath!, p);
                    if (pageText != null && pageText.fullText.trim().isNotEmpty) {
                      scopeContext += '  Página $p:\n${pageText.fullText}\n';
                    }
                  }
                } catch (_) {}
              } else {
                try {
                  final pageText = await PdfDocumentService.instance.loadPageText(c.pdfPath!, c.currentPdfPage);
                  if (pageText != null && pageText.fullText.trim().isNotEmpty) {
                    scopeContext += '  Página atual (${c.currentPdfPage}):\n${pageText.fullText}\n';
                  }
                } catch (_) {}
              }
            } else if (c.cardType == CardType.media && c.mediaData != null && c.mediaData!.isNotEmpty) {
              if (!hasUserAttachedImages && !imagesList.contains(c.mediaData!)) {
                imagesList.add(c.mediaData!);
                scopeContext += '- [Imagem/Mídia em ${n.title}]: ${c.title}\n';
              }
            } else if (c.content.isNotEmpty) {
              scopeContext += '- [${c.title}]: ${c.content}\n';
            }
          }
        }
        if (n.strokes.isNotEmpty && !hasUserAttachedImages) {
          final strokeImg = await _renderNoteStrokesToBase64(n);
          if (strokeImg != null) {
            imagesList.add(strokeImg);
            scopeContext += '(Traços e caligrafia manuscrita da nota [${n.title}] incluídos como imagem em anexo.)\n';
          }
        }
      }
    } else if (_activeAiScope == AiScopeType.allNotes) {
      scopeContext += '\n--- CADERNO COMPLETO / TODAS AS NOTAS (${_notes.length} notas) ---\n';
      for (final n in _notes) {
        scopeContext += '\nNota: [${n.title}]\n';
        if (n.cards.isNotEmpty) {
          scopeContext += 'Cards:\n${n.cards.map((c) => '- [${c.title}]: ${c.content}').join('\n')}\n';
        }
        if (n.strokes.isNotEmpty) {
          final strokeImg = await _renderNoteStrokesToBase64(n);
          if (strokeImg != null) {
            imagesList.add(strokeImg);
            scopeContext += '(Traços e caligrafia manuscrita desta nota incluídos como imagem em anexo.)\n';
          }
        }
      }
    }

    final buffer = StringBuffer();
    int lastUiUpdate = 0;

    _aiStreamSubscription?.cancel();
    _aiStreamSubscription = AiServiceBridge.instance.streamPrompt(
      userPrompt: promptText,
      model: _activeAiModel,
      scopeContext: scopeContext,
      imagesBase64: imagesList,
      conversationHistory: _aiMessages.where((m) => m.id != assistantMsgId && m.id != userMsg.id).toList(),
    ).listen(
      (chunk) {
        buffer.write(chunk);
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastUiUpdate > 80) {
          lastUiUpdate = now;
          if (_currentNote?.id == promptNote?.id) {
            final index = _aiMessages.indexWhere((m) => m.id == assistantMsgId);
            if (index != -1) {
              _aiMessages[index] = _aiMessages[index].copyWith(
                content: buffer.toString(),
                isStreaming: true,
              );
            }
            _aiChatRevisionNotifier.value++;
          }
          if (promptNote != null) {
            final hIdx = promptNote.aiChatHistory.indexWhere((m) => m.id == assistantMsgId);
            if (hIdx != -1) {
              promptNote.aiChatHistory[hIdx] = promptNote.aiChatHistory[hIdx].copyWith(
                content: buffer.toString(),
                isStreaming: true,
              );
            }
            WorkspaceStorageService.instance.scheduleAutoSave(promptNote);
          }
        }
      },
      onError: (err) {
        _aiStreamSubscription = null;
        if (_currentNote?.id == promptNote?.id) {
          final index = _aiMessages.indexWhere((m) => m.id == assistantMsgId);
          if (index != -1) {
            _aiMessages[index] = _aiMessages[index].copyWith(
              errorMessage: err.toString(),
              isStreaming: false,
            );
          }
          _isAiStreaming = false;
          _aiChatRevisionNotifier.value++;
        }
        final saveTarget = promptNote ?? _currentNote;
        if (saveTarget != null) {
          final hIdx = saveTarget.aiChatHistory.indexWhere((m) => m.id == assistantMsgId);
          if (hIdx != -1) {
            saveTarget.aiChatHistory[hIdx] = saveTarget.aiChatHistory[hIdx].copyWith(
              errorMessage: err.toString(),
              isStreaming: false,
            );
          } else {
            _syncAiMessagesToNote(saveTarget, true);
          }
          saveTarget.updatedAt = DateTime.now();
          unawaited(WorkspaceStorageService.instance.saveNoteNow(saveTarget, broadcastSync: false));
        }
      },
      onDone: () {
        _aiStreamSubscription = null;
        if (_currentNote?.id == promptNote?.id) {
          final index = _aiMessages.indexWhere((m) => m.id == assistantMsgId);
          if (index != -1) {
            _aiMessages[index] = _aiMessages[index].copyWith(
              content: buffer.toString(),
              isStreaming: false,
            );
          }
          _isAiStreaming = false;
          _aiChatRevisionNotifier.value++;
        }
        final saveTarget = promptNote ?? _currentNote;
        if (saveTarget != null) {
          final hIdx = saveTarget.aiChatHistory.indexWhere((m) => m.id == assistantMsgId);
          if (hIdx != -1) {
            saveTarget.aiChatHistory[hIdx] = saveTarget.aiChatHistory[hIdx].copyWith(
              content: buffer.toString(),
              isStreaming: false,
            );
          } else {
            _syncAiMessagesToNote(saveTarget, true);
          }
          saveTarget.updatedAt = DateTime.now();
          unawaited(WorkspaceStorageService.instance.saveNoteNow(saveTarget, broadcastSync: false));
        }
      },
    );
  }

  /// Inicia a seleção de área do canvas através do overlay
  void _startAreaCaptureForAi() {
    setState(() {
      _isSelectingAreaForAi = true;
    });
  }

  /// Captura a área demarcada na tela através do RepaintBoundary e anexa na AiSidebar
  Future<void> _handleAreaSelectedForAi(Rect screenRect) async {
    setState(() {
      _isSelectingAreaForAi = false;
    });

    try {
      final boundary = _canvasRepaintBoundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;

      final pixelRatio = MediaQuery.of(context).devicePixelRatio.clamp(1.0, 2.0);
      final fullImage = await boundary.toImage(pixelRatio: pixelRatio);

      final cropRect = Rect.fromLTWH(
        screenRect.left * pixelRatio,
        screenRect.top * pixelRatio,
        screenRect.width * pixelRatio,
        screenRect.height * pixelRatio,
      );

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final dstRect = Rect.fromLTWH(
        0,
        0,
        screenRect.width * pixelRatio,
        screenRect.height * pixelRatio,
      );
      canvas.drawRect(dstRect, Paint()..color = const Color(0xFF0D0E12));
      canvas.drawImageRect(
        fullImage,
        cropRect,
        dstRect,
        Paint(),
      );
      final picture = recorder.endRecording();
      final croppedImage = await picture.toImage(
        cropRect.width.round(),
        cropRect.height.round(),
      );

      final byteData = await croppedImage.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();
      final base64String = 'data:image/png;base64,${base64Encode(bytes)}';

      setState(() {
        _isAIOpen = true;
      });

      // Anexa imagem no chat da IA (campo de texto permanece limpo sem prompt injetado)
      _aiSidebarKey.currentState?.attachImage(
        bytes: bytes,
        base64: base64String,
      );
    } catch (e) {
      debugPrint('[_handleAreaSelectedForAi] Erro ao capturar área: $e');
    }
  }

  /// Ação no card de mídia: Enviar imagem diretamente para o painel de IA resolver o exercício
  void _handleSolveCardWithAi(CanvasCardModel card, {String? defaultPrompt, bool? clearPrompt}) {
    final mediaData = card.mediaData;
    if (mediaData == null || mediaData.isEmpty) return;

    try {
      Uint8List? bytes;
      if (mediaData.startsWith('data:')) {
        final comma = mediaData.indexOf(',');
        if (comma != -1) {
          bytes = base64Decode(mediaData.substring(comma + 1));
        }
      } else {
        final file = File(mediaData);
        if (file.existsSync()) {
          bytes = file.readAsBytesSync();
        }
      }

      if (bytes != null) {
        setState(() {
          _isAIOpen = true;
        });
        final isCropCard = card.id.startsWith('crop_');
        final prompt = isCropCard
            ? null
            : (defaultPrompt ?? 'Resolva este exercício passo a passo detalhando todas as fórmulas e deduções em KaTeX:');
        final shouldClear = clearPrompt ?? isCropCard;

        _aiSidebarKey.currentState?.attachImage(
          bytes: bytes,
          base64: mediaData,
          defaultPrompt: prompt,
          clearPrompt: shouldClear,
        );
      }
    } catch (e) {
      debugPrint('[_handleSolveCardWithAi] Erro ao anexar imagem do card: $e');
    }
  }

  /// Ação no card de mídia: OCR / Extrair LaTeX e criar card de texto adjacente
  void _handleExtractLatexFromCard(CanvasCardModel card) {
    final note = _currentNote;
    if (note == null) return;
    CanvasMediaOcrService.instance.extractLatexFromCard(
      card: card,
      note: note,
      activeAiModel: _activeAiModel,
      undoManager: _undoManager,
      onCardCreated: () {
        setState(() {});
      },
      onCardUpdated: () {
        setState(() {});
      },
    );
  }

  /// Ação: Abrir painel de IA com texto de referência citado
  void _handleAskAiFromText(String text) {
    if (text.trim().isEmpty) return;
    setState(() {
      _isAIOpen = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _aiSidebarKey.currentState?.attachTextReference(text);
    });
  }

  /// Ação: Inserir card diretamente no Canvas e garantir enquadramento na viewport visível
  void _handleAddCard(CanvasCardModel card) {
    final note = _currentNote;
    if (note == null) return;

    _undoManager.pushCommand(
      AddCardCommand(card),
      execute: true,
      note: note,
    );

    // Ajusta o pan do Canvas suavemente caso o novo card esteja ultrapassando a borda direita da tela
    final screenSize = MediaQuery.of(context).size;
    final cardScreenLeft = card.x * _zoomScale + _panOffset.dx;
    final cardScreenRight = (card.x + card.width) * _zoomScale + _panOffset.dx;
    final cardScreenTop = card.y * _zoomScale + _panOffset.dy;

    double newPanX = _panOffset.dx;
    double newPanY = _panOffset.dy;
    const margin = 40.0;

    // Se o card está saindo pela direita da tela, faz apenas o nudge horizontal necessário
    if (cardScreenRight > screenSize.width - margin) {
      newPanX -= (cardScreenRight - (screenSize.width - margin));
    } else if (cardScreenLeft < margin) {
      newPanX += (margin - cardScreenLeft);
    }

    // Só ajusta Y se o topo do card estiver totalmente invisível fora do topo ou base
    if (cardScreenTop < margin) {
      newPanY += (margin - cardScreenTop);
    } else if (cardScreenTop > screenSize.height - margin) {
      newPanY -= (cardScreenTop - (screenSize.height - margin - 100.0));
    }

    if (newPanX != _panOffset.dx || newPanY != _panOffset.dy) {
      _panNotifier.value = Offset(newPanX, newPanY);
    }

    setState(() {
      _selectedCardId = card.id;
      _activeTool = 'select';
    });

    _canvasUpdateNotifier.value++;
    WorkspaceStorageService.instance.scheduleAutoSave(note);
    DevHubServer.instance.logAction('Card criado no Canvas (${card.title})');
  }

  void _handleJumpToPdfSource(String masterCardId, int pageNumber, String? text, [CanvasCardModel? sourceCard]) {
    final note = _currentNote;
    if (note == null) return;
    final cardIdx = note.cards.indexWhere((c) => c.id == masterCardId || c.sourceMasterCardId == masterCardId);
    if (cardIdx == -1) return;
    final targetCard = note.cards[cardIdx];

    // Atualiza a pagina ativa do PDF se for diferente
    if (targetCard.currentPdfPage != pageNumber) {
      final updated = targetCard.copyWith(currentPdfPage: pageNumber);
      final newMinH = updated.calculateMinHeight();
      note.cards[cardIdx] = updated.copyWith(height: newMinH);
    }

    setState(() {
      _selectedCardId = targetCard.id;
      _selectionState = SelectionState.empty();
    });

    final size = MediaQuery.of(context).size;
    final card = sourceCard ??
        note.cards.cast<CanvasCardModel?>().firstWhere(
              (c) => c != null && c.sourceMasterCardId == masterCardId && c.sourcePageNumber == pageNumber,
              orElse: () => null,
            );

    final normX = card?.sourceBoundsX ?? 0.5;
    final normY = card?.sourceBoundsY ?? 0.5;
    final normW = card?.sourceBoundsWidth ?? 0.0;
    final normH = card?.sourceBoundsHeight ?? 0.0;

    double pageY = targetCard.y;
    double pageH = targetCard.height;
    if (targetCard.pdfDisplayMode != PdfDisplayMode.singlePage) {
      final gap = targetCard.pdfPageGap > 0 ? targetCard.pdfPageGap : 56.0;
      final ratio = (targetCard.originalAspectRatio != null && targetCard.originalAspectRatio! > 0)
          ? targetCard.originalAspectRatio!
          : (1.0 / 1.4142);
      pageH = targetCard.width / ratio;
      pageY = targetCard.y + 60.0 + (pageNumber - 1) * (pageH + gap);
    }

    // Coordenada global exata do trecho de origem no canvas
    final targetFocusX = targetCard.x + (normX + normW / 2.0) * targetCard.width;
    final targetFocusY = pageY + (normY + normH / 2.0) * pageH;

    final targetPanX = math.min(0.0, size.width / 2.0 - targetFocusX * _zoomScale);
    final targetPanY = math.min(0.0, size.height / 2.0 - targetFocusY * _zoomScale);
    _panNotifier.value = Offset(targetPanX, targetPanY);
    _canvasUpdateNotifier.value++;

    // Ativa imediatamente o highlight visual luminoso do texto original no PDF
    PdfProvenanceHighlightController.instance.triggerHighlight(
      cardId: targetCard.id,
      pageNumber: pageNumber,
      text: text,
      normalizedBounds: (card?.sourceBoundsX != null && card?.sourceBoundsY != null)
          ? Rect.fromLTWH(
              card!.sourceBoundsX!,
              card.sourceBoundsY!,
              card.sourceBoundsWidth ?? 0.2,
              card.sourceBoundsHeight ?? 0.05,
            )
          : null,
    );

    WorkspaceStorageService.instance.scheduleAutoSave(note);
    DevHubServer.instance.logAction('Redirecionado para PDF ($masterCardId, Pagina $pageNumber, Foco [$normX, $normY])');
  }

  void _handleInsertAiMessageIntoCanvas(AiMessage message, [Offset? screenPosition]) {
    final note = _currentNote;
    if (note == null) return;

    final size = MediaQuery.of(context).size;
    final targetScreen = screenPosition ?? Offset(size.width / 2 - 190, size.height / 2 - 130);
    final worldX = (targetScreen.dx - _panOffset.dx) / _zoomScale;
    final worldY = (targetScreen.dy - _panOffset.dy) / _zoomScale;

    // Limpa tags de sugestões dinâmicas para não poluir o conteúdo do Card no Canvas
    final cleanContent = message.content
        .replaceAll(RegExp(r'\[(?:SUGESTOES|SUGESTÕES):\s*.*?\]', caseSensitive: false), '')
        .trim();

    // Formata em blocos estruturais e usa a estimativa calibrada inicial;
    // no primeiro frame o RenderBox do CanvasCardWidget crava a altura real exata ao pixel.
    final blocks = CanvasCardModel.splitContentIntoBlocks(cleanContent);
    const double cardWidth = 440.0;
    final formattedContent = blocks.join('\n---\n');

    String cardTitle = 'Resposta IA';
    final msgIdx = _aiMessages.indexWhere((m) => m.id == message.id);
    if (msgIdx > 0) {
      for (var i = msgIdx - 1; i >= 0; i--) {
        if (_aiMessages[i].role == AiMessageRole.user &&
            _aiMessages[i].content.trim().isNotEmpty) {
          final rawPrompt = _aiMessages[i].content.trim().replaceAll(RegExp(r'\s+'), ' ');
          cardTitle = rawPrompt.length > 52
              ? '${rawPrompt.substring(0, 49)}...'
              : rawPrompt;
          break;
        }
      }
    }

    final tempCard = CanvasCardModel(
      id: 'card_ai_${DateTime.now().millisecondsSinceEpoch}',
      title: cardTitle,
      x: worldX,
      y: worldY,
      width: cardWidth,
      height: 160.0,
      content: formattedContent,
      isAutoFitHeight: true,
    );

    final initialHeight = tempCard.calculateMinHeight();
    final newCard = tempCard.copyWith(
      height: initialHeight,
      isAutoFitHeight: true,
    );

    _undoManager.pushCommand(
      AddCardCommand(newCard),
      execute: true,
      note: note,
    );

    setState(() {
      _selectedCardId = newCard.id;
    });
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  void _toggleCasMathSelection() {
    setState(() {
      final isOpen = _activeCasRecognition != null || _isSelectingAreaForCas;
      if (isOpen) {
        _isSelectingAreaForCas = false;
        _isRecognizingCas = false;
        _activeCasSelection = null;
        _activeCasRecognition = null;
      } else {
        _isSelectingAreaForCas = false;
        _isSelectingAreaForAi = false;
        _activeCasSelection = null;
        _activeCasRecognition = const MathRecognitionResult(
          latex: '',
          confidence: 1.0,
          source: MathRecognitionSource.manual,
          canvasBounds: Rect.zero,
        );
        _isPenSubBarVisible = false;
        _isCardsSubBarVisible = false;
        _isGridMenuOpen = false;
        _isMeasurementSubBarVisible = false;
      }
    });
  }

  Future<({Uint8List rgba, int width, int height})?> _captureCanvasRegionRgba(Rect screenRect) async {
    try {
      final boundary = _canvasRepaintBoundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;

      final pixelRatio = MediaQuery.of(context).devicePixelRatio.clamp(1.0, 2.0);
      final fullImage = await boundary.toImage(pixelRatio: pixelRatio);

      final double cropW = (screenRect.width * pixelRatio).clamp(1.0, fullImage.width.toDouble()).toDouble();
      final double cropH = (screenRect.height * pixelRatio).clamp(1.0, fullImage.height.toDouble()).toDouble();
      final double cropLeft = (screenRect.left * pixelRatio).clamp(0.0, math.max(0.0, fullImage.width - cropW)).toDouble();
      final double cropTop = (screenRect.top * pixelRatio).clamp(0.0, math.max(0.0, fullImage.height - cropH)).toDouble();

      // Preserve high resolution (up to 1280px edge) so small punctuation like `.` and `,` stays crisp
      const double maxEdge = 1280.0;
      final double scale = math.min(1.0, maxEdge / math.max(cropW, cropH));
      final int outW = (cropW * scale).round().clamp(1, 1280);
      final int outH = (cropH * scale).round().clamp(1, 1280);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        fullImage,
        Rect.fromLTWH(cropLeft, cropTop, cropW, cropH),
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final cropped = await picture.toImage(outW, outH);
      fullImage.dispose();

      final byteData = await cropped.toByteData(format: ui.ImageByteFormat.rawRgba);
      cropped.dispose();
      if (byteData == null) return null;
      return (rgba: byteData.buffer.asUint8List(), width: outW, height: outH);
    } catch (_) {
      return null;
    }
  }

  Future<void> _handleCasRegionSelected(
    MathRegionSelection selection, {
    bool forceVisionAi = false,
  }) async {
    final note = _currentNote;
    final screen = MediaQuery.sizeOf(context);
    final selRect = selection.screenRect;
    const double popW = 440.0;
    const double popH = 420.0;
    double left = selRect.right + 14.0;
    if (left + popW > screen.width - 16.0) {
      left = (selRect.left - popW - 14.0).clamp(16.0, math.max(16.0, screen.width - popW - 16.0));
    }
    final double top = selRect.top.clamp(56.0, math.max(56.0, screen.height - popH - 16.0));
    final safeZoom = _zoomScale <= 0 ? 1.0 : _zoomScale;
    final placeholderBounds = Rect.fromLTRB(
      (selRect.left - _panOffset.dx) / safeZoom,
      (selRect.top - _panOffset.dy) / safeZoom,
      (selRect.right - _panOffset.dx) / safeZoom,
      (selRect.bottom - _panOffset.dy) / safeZoom,
    );

    setState(() {
      _isSelectingAreaForCas = false;
      _isRecognizingCas = true;
      _activeCasSelection = selection;
      _activeCasRecognition = MathRecognitionResult(
        latex: '',
        confidence: 0.0,
        source: MathRecognitionSource.handwriting,
        canvasBounds: placeholderBounds,
        engine: 'loading',
      );
      _casPopoverOffset ??= Offset(left, top);
      _casPopoverOffsetNotifier.value ??= _casPopoverOffset;
    });

    final recognition = await MathRegionRecognizerService.recognizeRegion(
      selection: selection,
      cards: note?.cards ?? const [],
      strokes: note?.strokes ?? const [],
      panOffset: _panOffset,
      zoomScale: _zoomScale,
      captureRegionRgba: () => _captureCanvasRegionRgba(selection.screenRect),
      forceVisionAi: forceVisionAi,
    );
    if (!mounted) return;
    setState(() {
      _isRecognizingCas = false;
      _activeCasRecognition = recognition;
    });
  }

  Future<void> _rescanActiveCasSelection({bool forceVisionAi = false}) async {
    final baseSelection = _activeCasSelection;
    if (baseSelection == null) return;
    final canvasBounds = _activeCasRecognition?.canvasBounds;
    if (canvasBounds == null || canvasBounds.isEmpty) {
      await _handleCasRegionSelected(baseSelection, forceVisionAi: forceVisionAi);
      return;
    }
    final safeZoom = _zoomScale <= 0 ? 1.0 : _zoomScale;
    final updatedScreenRect = Rect.fromLTRB(
      canvasBounds.left * safeZoom + _panOffset.dx,
      canvasBounds.top * safeZoom + _panOffset.dy,
      canvasBounds.right * safeZoom + _panOffset.dx,
      canvasBounds.bottom * safeZoom + _panOffset.dy,
    );
    final updatedSelection = MathRegionSelection(
      screenRect: updatedScreenRect,
      screenLassoPoints: baseSelection.screenLassoPoints,
      isLasso: false,
    );
    await _handleCasRegionSelected(
      updatedSelection,
      forceVisionAi: forceVisionAi,
    );
  }

  Future<void> _handlePlotLassoSelection(Rect screenRect) async {
    if (_isPlottingLasso) return;
    setState(() => _isPlottingLasso = true);
    try {
      final note = _currentNote;
      final selection = MathRegionSelection(
        screenRect: screenRect,
        screenLassoPoints: const [],
        isLasso: false,
      );
      final recognition = await MathRegionRecognizerService.recognizeRegion(
        selection: selection,
        cards: note?.cards ?? const [],
        strokes: note?.strokes ?? const [],
        panOffset: _panOffset,
        zoomScale: _zoomScale,
        captureRegionRgba: () => _captureCanvasRegionRgba(screenRect),
      );
      if (!mounted) return;
      final expr = recognition.latex.trim();
      setState(() {
        _graphPopoverInitialExpression = expr.isNotEmpty ? expr : null;
        _graphPopoverInitialData = null;
        _isGraphPopoverOpen = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isPlottingLasso = false);
      }
    }
  }

  Widget _buildPositionedCasPopover(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    const double popW = 440.0;
    const double popH = 420.0;
    final initialPos = _casPopoverOffsetNotifier.value ?? _casPopoverOffset ?? const Offset(80, 80);

    return ValueListenableBuilder<Offset?>(
      valueListenable: _casPopoverOffsetNotifier,
      child: RepaintBoundary(
        child: MathSolverPopover(
          recognition: _activeCasRecognition!,
          isRecognizing: _isRecognizingCas,
          onRescan: _activeCasSelection == null
              ? null
              : () => _rescanActiveCasSelection(),
          onCropCanvasRegion: () {
            setState(() {
              _isSelectingAreaForCas = true;
              _isRecognizingCas = false;
              _activeCasSelection = null;
              _activeCasRecognition = null;
            });
          },
          onRefineWithAi: _activeCasSelection == null
              ? null
              : () => _rescanActiveCasSelection(forceVisionAi: true),
          onDragDelta: (delta) {
            final cur = _casPopoverOffsetNotifier.value ?? initialPos;
            final next = Offset(
              (cur.dx + delta.dx).clamp(8.0, math.max(8.0, screen.width - popW - 8.0)),
              (cur.dy + delta.dy).clamp(40.0, math.max(40.0, screen.height - popH - 8.0)),
            );
            _casPopoverOffset = next;
            _casPopoverOffsetNotifier.value = next;
          },
          onClose: () {
            setState(() {
              _isRecognizingCas = false;
              _activeCasSelection = null;
              _activeCasRecognition = null;
              _casPopoverOffset = null;
              _casPopoverOffsetNotifier.value = null;
            });
          },
          onPlotExpression: (expr) {
            setState(() {
              _graphPopoverInitialExpression = expr.isNotEmpty ? expr : null;
              _graphPopoverInitialData = null;
              _isGraphPopoverOpen = true;
            });
          },
          onInsertCard: _handleInsertCasCard,
        ),
      ),
      builder: (context, posValue, child) {
        final pos = posValue ?? initialPos;
        return Positioned(
          left: pos.dx,
          top: pos.dy,
          child: child!,
        );
      },
    );
  }

  void _handleInsertCasCard({
    required String title,
    required String content,
    required bool isFullResolution,
  }) {
    final note = _currentNote;
    final rec = _activeCasRecognition;
    if (note == null) return;

    final double worldX = rec != null
        ? rec.canvasBounds.right + 28.0
        : (-_panOffset.dx + 200.0) / (_zoomScale <= 0 ? 1.0 : _zoomScale);
    final double worldY = rec != null
        ? rec.canvasBounds.top
        : (-_panOffset.dy + 200.0) / (_zoomScale <= 0 ? 1.0 : _zoomScale);

    final double cardWidth = isFullResolution ? 420.0 : 320.0;
    final tempCard = CanvasCardModel(
      id: 'card_cas_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      x: worldX,
      y: worldY,
      width: cardWidth,
      height: 140.0,
      content: content,
      isAutoFitHeight: true,
    );
    final newCard = tempCard.copyWith(
      height: tempCard.calculateMinHeight(),
      isAutoFitHeight: true,
    );

    _undoManager.pushCommand(
      AddCardCommand(newCard),
      execute: true,
      note: note,
    );

    setState(() {
      _selectedCardId = newCard.id;
      _activeCasSelection = null;
      _activeCasRecognition = null;
    });
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  void _updateGraphCardData(CanvasCardModel card, GraphCardData nextData) {
    final note = _currentNote;
    if (note == null) return;
    final idx = note.cards.indexWhere((c) => c.id == card.id);
    if (idx == -1) return;
    final updated = note.cards[idx].copyWith(graphData: nextData);
    note.cards[idx] = updated;
    setState(() {});
    _canvasUpdateNotifier.value++;
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  void _handlePinGraphToCanvas(GraphCardData data) {
    final note = _currentNote;
    if (note == null) return;

    final screenSize = MediaQuery.sizeOf(context);
    final safeZoom = _zoomScale <= 0 ? 1.0 : _zoomScale;
    const double cardW = 540.0;
    const double cardH = 380.0;
    final centerCanvas = Offset(
      (screenSize.width / 2.0 - _panOffset.dx) / safeZoom,
      (screenSize.height / 2.0 - _panOffset.dy) / safeZoom,
    );

    final newCard = CanvasCardModel(
      id: 'card_graph_${DateTime.now().millisecondsSinceEpoch}',
      cardType: CardType.graph,
      title: data.is3D ? 'Gráfico 3D STEM' : 'Gráfico 2D STEM',
      x: math.max(0.0, centerCanvas.dx - cardW / 2.0),
      y: math.max(0.0, centerCanvas.dy - cardH / 2.0),
      width: cardW,
      height: cardH,
      graphData: data,
    );

    _undoManager.pushCommand(
      AddCardCommand(newCard),
      execute: true,
      note: note,
    );

    setState(() {
      _selectedCardId = newCard.id;
      _activeTool = 'select';
      _isGraphPopoverOpen = false;
      _graphPopoverInitialExpression = null;
      _graphPopoverInitialData = null;
    });
    _canvasUpdateNotifier.value++;
    WorkspaceStorageService.instance.scheduleAutoSave(note);
    DevHubServer.instance.logAction('Card Gráfico 2D/3D fixado no Canvas (${newCard.title})');
  }

  Future<void> _handleExportGraphPng(Uint8List pngBytes) async {
    final note = _currentNote;
    if (note == null || pngBytes.isEmpty) return;

    final compressed = await MediaCompressionService.compressImageBytes(
      pngBytes,
      maxDimension: 2048,
      quality: 90,
    );
    if (compressed == null || !mounted) return;

    final screenSize = MediaQuery.sizeOf(context);
    final safeZoom = _zoomScale <= 0 ? 1.0 : _zoomScale;
    final centerCanvas = Offset(
      (screenSize.width / 2.0 - _panOffset.dx) / safeZoom,
      (screenSize.height / 2.0 - _panOffset.dy) / safeZoom,
    );
    const double targetWidth = 440.0;
    final double targetHeight = (compressed.aspectRatio > 0
            ? (targetWidth / compressed.aspectRatio)
            : 300.0) +
        CanvasCardModel.mediaHeaderHeight;

    final newCard = CanvasCardModel(
      id: 'card_graph_png_${DateTime.now().millisecondsSinceEpoch}',
      cardType: CardType.media,
      title: 'Gráfico Exportado (PNG)',
      mediaData: compressed.dataUri,
      originalAspectRatio: compressed.aspectRatio,
      lockAspectRatio: true,
      x: math.max(0.0, centerCanvas.dx - targetWidth / 2.0),
      y: math.max(0.0, centerCanvas.dy - targetHeight / 2.0),
      width: targetWidth,
      height: targetHeight,
    );

    _undoManager.pushCommand(
      AddCardCommand(newCard),
      execute: true,
      note: note,
    );

    setState(() {
      _selectedCardId = newCard.id;
      _activeTool = 'select';
      _isGraphPopoverOpen = false;
      _graphPopoverInitialExpression = null;
      _graphPopoverInitialData = null;
    });
    _canvasUpdateNotifier.value++;
    WorkspaceStorageService.instance.scheduleAutoSave(note);
    DevHubServer.instance.logAction('PNG de gráfico inserido no Canvas (${compressed.byteSize ~/ 1024} KB)');
  }

  GraphCardData _parseAiGraphPayload(String raw) {
    try {
      final decoded = jsonDecode(raw.trim());
      if (decoded is Map<String, dynamic>) {
        final is3D = decoded['is3D'] == true;
        final expr = decoded['expression']?.toString().trim();
        final exprs = (decoded['expressions'] as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (exprs != null && exprs.isNotEmpty) {
          final base = GraphCardData.initial(
            expression: exprs.first,
            is3D: is3D,
          );
          if (exprs.length == 1) return base;
          final extra = <GraphSeries>[];
          for (var i = 1; i < exprs.length; i++) {
            extra.add(
              GraphCardData.initial(
                expression: exprs[i],
                is3D: is3D,
              ).series.first,
            );
          }
          return base.copyWith(series: [...base.series, ...extra]);
        }
        if (expr != null && expr.isNotEmpty) {
          return GraphCardData.initial(expression: expr, is3D: is3D);
        }
      }
    } catch (_) {}
    return GraphCardData.initial(expression: raw.trim());
  }

  void _handleInsertAiMediaIntoCanvas(AiMediaDragData mediaData, [Offset? screenPosition]) {
    final note = _currentNote;
    if (note == null) return;

    final size = MediaQuery.of(context).size;
    final targetScreen = screenPosition ?? Offset(size.width / 2 - 180, size.height / 2 - 140);
    final worldX = (targetScreen.dx - _panOffset.dx) / _zoomScale;
    final worldY = (targetScreen.dy - _panOffset.dy) / _zoomScale;

    CanvasCardModel newCard;

    if (mediaData.mediaType == 'graph') {
      final graphData = _parseAiGraphPayload(mediaData.rawContent);
      newCard = CanvasCardModel(
        id: 'card_graph_${DateTime.now().millisecondsSinceEpoch}',
        title: mediaData.title.isNotEmpty ? mediaData.title : 'Gráfico STEM',
        x: worldX,
        y: worldY,
        width: 460,
        height: 360,
        cardType: CardType.graph,
        content: '',
        graphData: graphData,
      );
    } else if (mediaData.mediaType == 'table') {
      final parsedTable =
          TableMarkdownParser.parse(mediaData.rawContent) ?? TableCardData.initial();
      final double tableW = TableMarkdownParser.estimateWidth(parsedTable);
      final double tableH = (TableMarkdownParser.estimateHeight(parsedTable) +
              CanvasCardModel.textHeaderHeight +
              12.0)
          .clamp(180.0, 460.0);
      newCard = CanvasCardModel(
        id: 'card_table_${DateTime.now().millisecondsSinceEpoch}',
        title: mediaData.title.isNotEmpty ? mediaData.title : 'Tabela Nativa',
        x: worldX,
        y: worldY,
        width: tableW,
        height: tableH,
        cardType: CardType.table,
        content: '',
        tableData: parsedTable,
      );
    } else if (mediaData.mediaType == 'mermaid') {
      // Mermaid: Card de Texto vivo e editável com auto-fit exato
      final tempCard = CanvasCardModel(
        id: 'card_mermaid_${DateTime.now().millisecondsSinceEpoch}',
        title: mediaData.title.isNotEmpty ? mediaData.title : 'Diagrama Mermaid',
        x: worldX,
        y: worldY,
        width: 440,
        height: 200,
        content: mediaData.rawContent,
        isAutoFitHeight: true,
      );
      final calculatedH = tempCard.calculateMinHeight();
      newCard = tempCard.copyWith(height: calculatedH, isAutoFitHeight: true);
    } else {
      // SVG ou Imagem: Card de Mídia puro com proporção exata da área útil e 0px de sobra
      String raw = mediaData.rawContent.trim();
      final svgBlockMatch = RegExp(r'<svg[\s\S]*?<\/svg>', caseSensitive: false).firstMatch(raw);
      if (svgBlockMatch != null) {
        raw = svgBlockMatch.group(0)!.trim();
      } else {
        if (raw.startsWith('```svg') || raw.startsWith('```xml')) {
          raw = raw.substring(6);
        } else if (raw.startsWith('```')) {
          raw = raw.substring(3);
        }
        if (raw.endsWith('```')) {
          raw = raw.substring(0, raw.length - 3);
        }
        raw = raw.trim();
      }

      double? aspectRatio;

      // 1. Extração do aspect ratio a partir do atributo viewBox="minX minY width height"
      final vbMatch = RegExp(
        r'''viewBox\s*=\s*["']\s*([-\d.]+)[,\s]+([-\d.]+)[,\s]+([-\d.]+)[,\s]+([-\d.]+)\s*["']''',
        caseSensitive: false,
      ).firstMatch(raw);

      if (vbMatch != null) {
        final vbW = double.tryParse(vbMatch.group(3) ?? '');
        final vbH = double.tryParse(vbMatch.group(4) ?? '');
        if (vbW != null && vbH != null && vbW > 0 && vbH > 0) {
          aspectRatio = vbW / vbH;
        }
      }

      // 2. Fallback: extração a partir dos atributos width="..." e height="..."
      if (aspectRatio == null) {
        final svgTagMatch = RegExp(r'<svg\b([^>]*)>', caseSensitive: false).firstMatch(raw);
        final attrs = svgTagMatch != null ? svgTagMatch.group(1)! : raw;
        final wMatch = RegExp(r'''\bwidth\s*=\s*["']\s*([\d.]+)(?:px|pt|mm|cm|in)?\s*["']''', caseSensitive: false).firstMatch(attrs);
        final hMatch = RegExp(r'''\bheight\s*=\s*["']\s*([\d.]+)(?:px|pt|mm|cm|in)?\s*["']''', caseSensitive: false).firstMatch(attrs);
        if (wMatch != null && hMatch != null) {
          final w = double.tryParse(wMatch.group(1) ?? '');
          final h = double.tryParse(hMatch.group(1) ?? '');
          if (w != null && h != null && w > 0 && h > 0) {
            aspectRatio = w / h;
            if (svgTagMatch != null && !RegExp(r'\bviewBox\s*=', caseSensitive: false).hasMatch(attrs)) {
              raw = raw.replaceFirstMapped(
                RegExp(r'<svg\b', caseSensitive: false),
                (m) => '${m.group(0)} viewBox="0 0 $w $h"',
              );
            }
          }
        }
      }

      final double resolvedAspectRatio = (aspectRatio != null && aspectRatio > 0) ? aspectRatio : (4.0 / 3.0);

      // Largura base de 420.0 (ou 340.0 se for vertical extremo) e altura útil compensando o cabeçalho de mídia
      double cardWidth = 420.0;
      if (resolvedAspectRatio < 0.7) {
        cardWidth = 340.0;
      }
      final double cardHeight = (cardWidth / resolvedAspectRatio) + CanvasCardModel.mediaHeaderHeight;

      newCard = CanvasCardModel(
        id: 'card_media_${DateTime.now().millisecondsSinceEpoch}',
        cardType: CardType.media,
        title: mediaData.title.isNotEmpty ? mediaData.title : 'Mídia da IA',
        x: worldX,
        y: worldY,
        width: cardWidth,
        height: math.max(CanvasCardModel.mediaHeaderHeight + 60.0, cardHeight),
        originalAspectRatio: resolvedAspectRatio,
        lockAspectRatio: true,
        mediaFit: BoxFit.fill,
        mediaData: raw,
      );
    }

    _undoManager.pushCommand(
      AddCardCommand(newCard),
      execute: true,
      note: note,
    );

    setState(() {
      _selectedCardId = newCard.id;
    });
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  Offset? _lastEraseCanvasPoint;

  void _flushPendingEraserBatch() {
    if (!mounted) {
      _pendingEraserSamples.clear();
      _pendingEraserSweptBox = null;
      _pendingEraserNote = null;
      return;
    }
    final note = _pendingEraserNote;
    final sweptBox = _pendingEraserSweptBox;
    if (note == null || sweptBox == null || _pendingEraserSamples.isEmpty) {
      _pendingEraserSamples.clear();
      _pendingEraserSweptBox = null;
      _pendingEraserNote = null;
      return;
    }
    final samples = List<Offset>.from(_pendingEraserSamples, growable: false);
    final radius = _pendingEraserRadius;
    final mode = _pendingEraserMode;
    _pendingEraserSamples.clear();
    _pendingEraserSweptBox = null;
    _pendingEraserNote = null;
    _eraseStrokesInBatch(note, samples, sweptBox, radius, mode: mode);
  }

  void _eraseStrokesNear(Offset canvasPoint, {EraserMode? mode}) {
    final note = _currentNote;
    if (note == null) return;

    final eraserRadius = _eraserConfig.radius / _zoomScale;
    final prevPoint = _lastEraseCanvasPoint;
    _lastEraseCanvasPoint = canvasPoint;

    final samplePoints = <Offset>[canvasPoint];
    Rect sweptBox = Rect.fromCircle(center: canvasPoint, radius: eraserRadius);

    if (prevPoint != null) {
      final delta = canvasPoint - prevPoint;
      final dist = delta.distance;
      final stepDist = math.max(2.0, eraserRadius * 0.55);
      if (dist > stepDist) {
        samplePoints.clear();
        final steps = (dist / stepDist).ceil().clamp(1, 24);
        for (int i = 1; i <= steps; i++) {
          final t = i / steps;
          samplePoints.add(Offset(prevPoint.dx + delta.dx * t, prevPoint.dy + delta.dy * t));
        }
        sweptBox = Rect.fromPoints(prevPoint, canvasPoint).inflate(eraserRadius);
      }
    }

    if (_pendingEraserNote != null &&
        (!identical(_pendingEraserNote, note) || _pendingEraserMode != mode)) {
      _flushPendingEraserBatch();
    }

    _pendingEraserNote = note;
    _pendingEraserRadius = eraserRadius;
    _pendingEraserMode = mode;
    _pendingEraserSamples.addAll(samplePoints);
    _pendingEraserSweptBox = _pendingEraserSweptBox == null
        ? sweptBox
        : _pendingEraserSweptBox!.expandToInclude(sweptBox);

    if (_eraserBatchScheduled) return;
    _eraserBatchScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _eraserBatchScheduled = false;
      _flushPendingEraserBatch();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _eraseStrokesInBatch(
    NoteDocument note,
    List<Offset> samplePoints,
    Rect sweptBox,
    double eraserRadius, {
    EraserMode? mode,
  }) {
    final candidateIds = note.spatialIndex.queryRect(sweptBox).toSet();

    // Inclui traços ancorados no card/página sob o cursor (que podem ter sido movidos/redimensionados)
    final Map<String, InkStroke> remappedAnchored = {};
    for (final pt in samplePoints) {
      final hit = CardCoordinateMapper.hitTestCardContent(pt, note.cards);
      if (hit != null) {
        final card = hit.card;
        final isMedia = card.cardType == CardType.media;
        final ids = (card.cardType == CardType.pdf && hit.pageNumber != null)
            ? (card.pageAttachedStrokeIds[hit.pageNumber!] ?? const <String>[])
            : card.attachedStrokeIds;
        for (final id in ids) {
          candidateIds.add(id);
          final orig = note.getStroke(id);
          if (orig != null &&
              orig.normalizedPoints != null &&
              orig.normalizedPoints!.isNotEmpty &&
              !remappedAnchored.containsKey(id)) {
            final currentPts = orig.normalizedPoints!
                .map(
                  (sp) => StrokePoint(
                    point: hit.contentRect.topLeft +
                        CardCoordinateMapper.normalizedToLocal(
                          sp.point,
                          hit.contentRect.size,
                          quarterTurns: isMedia ? card.imageRotationQuarterTurns : 0,
                          flipH: isMedia ? card.isFlippedHorizontal : false,
                          flipV: isMedia ? card.isFlippedVertical : false,
                        ),
                    pressure: sp.pressure,
                    tilt: sp.tilt,
                  ),
                )
                .toList();
            remappedAnchored[id] = orig.copyWith(points: currentPts, transform: Offset.zero);
          }
        }
      }
    }

    if (candidateIds.isEmpty) return;

    final candidateStrokes = <InkStroke>[];
    final highlighterOnly = _eraserConfig.eraseHighlighterOnly;
    for (final id in candidateIds) {
      final s = remappedAnchored[id] ?? note.getStroke(id);
      if (s != null && (!highlighterOnly || s.toolType == InkToolType.highlighter)) {
        candidateStrokes.add(s);
      }
    }

    if (candidateStrokes.isEmpty) return;

    final eraserRadiusSq = eraserRadius * eraserRadius;
    final effectiveMode = mode ?? _eraserConfig.mode;

    if (effectiveMode == EraserMode.stroke) {
      // 1. Borracha de Traço Inteiro em Lote
      final toRemove = <InkStroke>[];
      for (final stroke in candidateStrokes) {
        bool hit = false;
        for (final pt in samplePoints) {
          if (SelectionGeometry.isPointNearStroke(pt, stroke, eraserRadius)) {
            hit = true;
            break;
          }
        }
        if (hit) {
          toRemove.add(stroke);
        }
      }

      if (toRemove.isNotEmpty) {
        note.removeStrokes(toRemove);
        final removedIds = <String>{};
        for (final s in toRemove) {
          _pendingErasures[s.id] = s;
          removedIds.add(s.id);
        }
        bool anyCardUpdated = false;
        for (int cIdx = 0; cIdx < note.cards.length; cIdx++) {
          var c = note.cards[cIdx];
          bool changed = false;
          if (c.attachedStrokeIds.any(removedIds.contains)) {
            c = c.copyWith(
              attachedStrokeIds: c.attachedStrokeIds.where((id) => !removedIds.contains(id)).toList(),
            );
            changed = true;
          }
          if (c.pageAttachedStrokeIds.isNotEmpty) {
            final nextPages = <int, List<String>>{};
            bool pageChanged = false;
            c.pageAttachedStrokeIds.forEach((p, ids) {
              if (ids.any(removedIds.contains)) {
                pageChanged = true;
                final filtered = ids.where((id) => !removedIds.contains(id)).toList();
                if (filtered.isNotEmpty) nextPages[p] = filtered;
              } else {
                nextPages[p] = ids;
              }
            });
            if (pageChanged) {
              c = c.copyWith(pageAttachedStrokeIds: nextPages);
              changed = true;
            }
          }
          if (changed) {
            note.cards[cIdx] = c;
            anyCardUpdated = true;
          }
        }
        _strokesVersion++;
        _committedStrokesNotifier.value++;
        if (anyCardUpdated || toRemove.any((s) => s.parentCardId != null)) {
          _canvasUpdateNotifier.value++;
          if (mounted) setState(() {});
        }
      }
    } else {
      // 2. Borracha de Precisão / Segmentação em Lote
      final removedOld = <InkStroke>[];
      final addedNew = <InkStroke>[];

      for (final stroke in candidateStrokes) {
        bool nearAny = false;
        for (final pt in samplePoints) {
          if (SelectionGeometry.isPointNearStroke(pt, stroke, eraserRadius)) {
            nearAny = true;
            break;
          }
        }
        if (!nearAny) continue;

        final segments = <List<StrokePoint>>[];
        var currentSegment = <StrokePoint>[];

        for (final p in stroke.points) {
          bool pointCut = false;
          final pWorld = p.point + stroke.transform;
          for (final pt in samplePoints) {
            if ((pWorld - pt).distanceSquared < eraserRadiusSq) {
              pointCut = true;
              break;
            }
          }
          if (!pointCut) {
            currentSegment.add(p);
          } else {
            if (currentSegment.isNotEmpty) {
              segments.add(currentSegment);
              currentSegment = <StrokePoint>[];
            }
          }
        }
        if (currentSegment.isNotEmpty) {
          segments.add(currentSegment);
        }

        if (segments.length == 1 && segments[0].length == stroke.points.length) {
          continue;
        }

        removedOld.add(stroke);

        CanvasCardModel? parentCard;
        Rect? parentContentRect;
        if (stroke.parentCardId != null) {
          for (final c in note.cards) {
            if (c.id == stroke.parentCardId) {
              parentCard = c;
              parentContentRect = CardCoordinateMapper.getContentRect(c, pageNumber: stroke.parentPageNumber);
              break;
            }
          }
        }

        for (final seg in segments) {
          if (seg.isEmpty) continue;
          final newId = '${stroke.id}_seg_${_globalCounter++}';
          final bounds = SelectionGeometry.computePointsBounds(seg, stroke.strokeWidth).shift(stroke.transform);
          List<StrokePoint>? segNormPts;
          if (parentCard != null && parentContentRect != null) {
            final isMedia = parentCard.cardType == CardType.media;
            segNormPts = seg
                .map(
                  (sp) => StrokePoint(
                    point: CardCoordinateMapper.canvasToNormalized(
                      sp.point + stroke.transform,
                      parentContentRect!,
                      quarterTurns: isMedia ? parentCard!.imageRotationQuarterTurns : 0,
                      flipH: isMedia ? parentCard!.isFlippedHorizontal : false,
                      flipV: isMedia ? parentCard!.isFlippedVertical : false,
                    ),
                    pressure: sp.pressure,
                    tilt: sp.tilt,
                  ),
                )
                .toList();
          } else if (stroke.normalizedPoints != null) {
            segNormPts = const <StrokePoint>[];
          }
          addedNew.add(
            stroke.copyWith(
              id: newId,
              points: seg,
              boundingBox: bounds,
              normalizedPoints: segNormPts,
            )
              ..cachedPath = null
              ..cachedRawPoints = null,
          );
        }
      }

      if (removedOld.isNotEmpty) {
        note.removeStrokes(removedOld);
        if (addedNew.isNotEmpty) {
          note.addAllStrokes(addedNew);
        }
        final removedIds = removedOld.map((s) => s.id).toSet();
        for (final s in removedOld) {
          _pendingErasures[s.id] = s;
        }
        bool anyCardUpdated = false;
        for (int cIdx = 0; cIdx < note.cards.length; cIdx++) {
          var c = note.cards[cIdx];
          bool changed = false;
          if (c.attachedStrokeIds.any(removedIds.contains)) {
            final survivingAttachedIds = c.attachedStrokeIds.where((id) => !removedIds.contains(id)).toList();
            final newSegmentsForThisCard = addedNew.where((s) => s.parentCardId == c.id).map((s) => s.id);
            c = c.copyWith(
              attachedStrokeIds: [...survivingAttachedIds, ...newSegmentsForThisCard],
            );
            changed = true;
          }
          if (c.pageAttachedStrokeIds.isNotEmpty) {
            final nextPages = <int, List<String>>{};
            bool pageChanged = false;
            c.pageAttachedStrokeIds.forEach((p, ids) {
              if (ids.any(removedIds.contains)) {
                pageChanged = true;
                final filtered = ids.where((id) => !removedIds.contains(id)).toList();
                final newSegsForPage = addedNew
                    .where((s) => s.parentCardId == c.id && s.parentPageNumber == p)
                    .map((s) => s.id)
                    .toList();
                final merged = [...filtered, ...newSegsForPage];
                if (merged.isNotEmpty) nextPages[p] = merged;
              } else {
                nextPages[p] = ids;
              }
            });
            if (pageChanged) {
              c = c.copyWith(pageAttachedStrokeIds: nextPages);
              changed = true;
            }
          }
          if (changed) {
            note.cards[cIdx] = c;
            anyCardUpdated = true;
          }
        }
        _strokesVersion++;
        _committedStrokesNotifier.value++;
        if (anyCardUpdated || removedOld.any((s) => s.parentCardId != null)) {
          _canvasUpdateNotifier.value++;
          if (mounted) setState(() {});
        }
      }
    }
  }

  @override
  CanvasCardModel? findCardAtPoint(Offset canvasPoint) {
    final note = _currentNote;
    if (note == null) return null;
    return _findCardAtPoint(note.cards, canvasPoint, _selectedCardId);
  }

  @override
  void attachStrokeToCard(String cardId, String strokeId) {
    final note = _currentNote;
    if (note == null) return;
    final idx = note.cards.indexWhere((c) => c.id == cardId);
    if (idx == -1) return;

    final sIdx = note.strokes.indexWhere((s) => s.id == strokeId);
    if (sIdx == -1) return;
    final stroke = note.strokes[sIdx];
    final card = note.cards[idx];

    final firstPt = stroke.points.isNotEmpty ? stroke.points.first.point : Offset.zero;
    final hit = CardCoordinateMapper.hitTestCardContent(firstPt, [card]);
    final targetRect = hit?.contentRect ?? CardCoordinateMapper.getContentRect(card, pageNumber: hit?.pageNumber);
    final pageNum = hit?.pageNumber;

    List<StrokePoint>? normPts;
    if (targetRect != null && stroke.points.isNotEmpty) {
      final isMedia = card.cardType == CardType.media;
      normPts = stroke.points
          .map(
            (sp) => StrokePoint(
              point: CardCoordinateMapper.canvasToNormalized(
                sp.point,
                targetRect,
                quarterTurns: isMedia ? card.imageRotationQuarterTurns : 0,
                flipH: isMedia ? card.isFlippedHorizontal : false,
                flipV: isMedia ? card.isFlippedVertical : false,
              ),
              pressure: sp.pressure,
              tilt: sp.tilt,
            ),
          )
          .toList();
    }

    if (card.cardType == CardType.pdf && pageNum != null) {
      final updatedPageMap = Map<int, List<String>>.from(card.pageAttachedStrokeIds);
      final pageList = List<String>.from(updatedPageMap[pageNum] ?? const []);
      if (!pageList.contains(strokeId)) {
        pageList.add(strokeId);
        updatedPageMap[pageNum] = pageList;
        note.cards[idx] = card.copyWith(pageAttachedStrokeIds: updatedPageMap);
      }
    } else if (!card.attachedStrokeIds.contains(strokeId)) {
      final updatedList = List<String>.from(card.attachedStrokeIds)..add(strokeId);
      note.cards[idx] = card.copyWith(attachedStrokeIds: updatedList);
    }

    note.updateStroke(
      stroke.copyWith(
        parentCardId: cardId,
        parentPageNumber: pageNum,
        normalizedPoints: normPts,
      ),
    );

    _strokesVersion++;
    _committedStrokesNotifier.value++;
    _canvasUpdateNotifier.value++;
    if (mounted) setState(() {});
    WorkspaceStorageService.instance.scheduleAutoSave(note);
  }

  @override
  void eraseStrokesNear(Offset canvasPoint, {EraserMode? mode}) => _eraseStrokesNear(canvasPoint, mode: mode);

  @override
  Color? sampleColorAt(Offset canvasPoint) {
    final note = _currentNote;
    if (note == null) return null;
    final candidateIds = note.spatialIndex.queryPoint(canvasPoint, 24.0 / _zoomScale);
    final candidateStrokes = candidateIds
        .map((id) => note.getStroke(id))
        .whereType<InkStroke>()
        .toList();
    for (final stroke in candidateStrokes.reversed) {
      if (SelectionGeometry.isPointNearStroke(canvasPoint, stroke, 16.0 / _zoomScale)) {
        final sampled = stroke.color;
        final active = PenSlotsController.instance.activePreset;
        PenSlotsController.instance.updateSlot(active.copyWith(color: sampled));
        setState(() {});
        return sampled;
      }
    }
    final card = _findCardAtPoint(note.cards, canvasPoint, _selectedCardId);
    if (card != null) {
      final cardColor = card.customGlassColor ?? card.highlightColor ?? card.textColor;
      if (cardColor != null) {
        final active = PenSlotsController.instance.activePreset;
        PenSlotsController.instance.updateSlot(active.copyWith(color: cardColor));
        setState(() {});
        return cardColor;
      }
    }
    return null;
  }

  @override
  void scheduleEraseCommit() {
    _flushPendingEraserBatch();
    _lastEraseCanvasPoint = null;
    final note = _currentNote;
    if (note != null) _scheduleEraseCommit(note);
  }

  @override
  void updateRulerState(StemRulerState state) {
    _rulerState = state;
    _rulerUpdateNotifier.value++;
  }

  @override
  void updateProtractorState(StemProtractorState state) {
    _protractorState = state;
    _rulerUpdateNotifier.value++;
  }

  @override
  void updateMousePos(Offset? pos) {
    _pendingMousePos = pos;
    if (pos == null) {
      _hasPendingMousePosUpdate = false;
      if (_mousePosNotifier.value != null) {
        _mousePosNotifier.value = null;
      }
      return;
    }
    _hasPendingMousePosUpdate = true;
    if (_mousePosFrameScheduled) return;
    _mousePosFrameScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _mousePosFrameScheduled = false;
      if (!mounted || !_hasPendingMousePosUpdate) return;
      _hasPendingMousePosUpdate = false;
      final nextPos = _pendingMousePos;
      if (_mousePosNotifier.value != nextPos) {
        _mousePosNotifier.value = nextPos;
      }
    });
  }

  /// Uma passada de borracha pode receber centenas de eventos por segundo.
  /// Agrupar as mutações elimina rebuilds e comandos de undo redundantes.
  void _scheduleEraseCommit(NoteDocument note) {
    if (_eraseCommitScheduled) return;
    _eraseCommitScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _eraseCommitScheduled = false;
      if (!mounted || _pendingErasures.isEmpty) return;
      final erased = _pendingErasures.values.toList(growable: false);
      _pendingErasures.clear();
      _undoManager.pushCommand(RemoveStrokesCommand(erased), execute: false, note: note);
      incrementStrokesVersion();
      WorkspaceStorageService.instance.scheduleAutoSave(note);
    });
  }

  Map<String, String> _flattenTitles(NoteDocument doc) {
    final Map<String, String> titles = {};
    for (final child in doc.children) {
      titles[child.id] = child.title;
      titles.addAll(_flattenTitles(child));
    }
    return titles;
  }

  // --- Implementação de Suporte a Caneta e Mesas (CanvasInputContext) ---
  @override
  double get eraserRadius => 24.0;

  @override
  bool get isPalmRejectionEnabled => true;

  @override
  void onStylusHover({Offset? position, double? pressure, double? tilt, double? distance}) {
    if (position != null) {
      _mousePosNotifier.value = position;
    }
  }

  @override
  void onBarrelButtonPressed({required bool isPressed, Offset? position}) {}

  @override
  void onInvertedStylusChanged({required bool isInverted}) {}

  @override
  void onPalmContactRejected({required Offset position, required double contactSize}) {}

  bool _isLightboxOpen = false;

  @override
  void openMediaLightbox(String cardId) async {
    if (_isLightboxOpen) return;
    _isLightboxOpen = true;
    try {
      final n = _currentNote;
      if (n == null) return;
      final card = n.cards.cast<CanvasCardModel?>().firstWhere(
        (c) => c?.id == cardId,
        orElse: () => null,
      );
      if (card == null || card.cardType != CardType.media) return;

      final attached = card.attachedStrokeIds.isNotEmpty
          ? n.strokes.where((s) => card.attachedStrokeIds.contains(s.id)).toList()
          : <InkStroke>[];

      final finalStrokes = await MediaLightboxModal.show(
        context,
        mediaData: card.mediaData,
        title: card.title.isNotEmpty ? card.title : 'Visualização de Mídia',
        initialStrokes: attached,
        cardX: card.x,
        cardY: card.y + 28.0,
        cardWidth: card.width,
        cardHeight: math.max(1.0, card.height - 28.0),
        parentCardId: card.id,
      );

      if (finalStrokes != null) {
        _handleSyncCardStrokes(finalStrokes, card.id);
      }
    } finally {
      _isLightboxOpen = false;
    }
  }

  void _handleSyncCardStrokes(List<InkStroke> finalStrokes, String cardId) {
    final n = _currentNote;
    if (n != null) {
      final idx = n.cards.indexWhere((c) => c.id == cardId);
      if (idx != -1) {
        final card = n.cards[idx];
        final oldAttachedIds = card.attachedStrokeIds.toSet();
        final oldStrokes = n.strokes.where((s) => oldAttachedIds.contains(s.id)).toList();

        // Remove os traços antigos deste card do documento
        n.removeAllStrokes(oldAttachedIds);
        // Adiciona os traços finais vindos do Lightbox
        n.addAllStrokes(finalStrokes);

        final newAttachedIds = finalStrokes.map((s) => s.id).toList();
        n.cards[idx] = card.copyWith(
          attachedStrokeIds: newAttachedIds,
        );

        _undoManager.pushCommand(
          SyncCardStrokesCommand(
            cardId: cardId,
            oldStrokes: oldStrokes,
            newStrokes: finalStrokes,
          ),
          execute: false,
          note: n,
        );

        _strokesVersion++;
        _strokeUpdateNotifier.value++;
        _committedStrokesNotifier.value++;
        _canvasUpdateNotifier.value++;
        setState(() {});
        WorkspaceStorageService.instance.scheduleAutoSave(n);
      }
    }
  }

  @override
  void undo() => _undo();

  @override
  void redo() => _redo();

  @override
  void onLongPressCanvas({required Offset screenPoint, required Offset canvasPoint}) {
    final note = _currentNote;
    final hasSelection = _selectionState.hasSelection || _selectedCardId != null;
    final hasClipboard = CanvasClipboardService.instance.hasInternalClipboard;

    final items = <MoscaroGlassMenuItem<String>>[
      if (hasClipboard)
        const MoscaroGlassMenuItem(
          value: 'paste',
          label: 'Colar',
          svgIconName: 'paste',
        ),
      if (hasSelection) ...[
        const MoscaroGlassMenuItem(
          value: 'copy',
          label: 'Copiar',
          svgIconName: 'copy',
        ),
        const MoscaroGlassMenuItem(
          value: 'cut',
          label: 'Cortar',
          svgIconName: 'cut',
        ),
        const MoscaroGlassMenuItem(
          value: 'duplicate',
          label: 'Duplicar',
          svgIconName: 'duplicate',
        ),
      ],
      const MoscaroGlassMenuItem(
        value: 'insert_text',
        label: 'Card de Texto',
        svgIconName: 'card',
      ),
      const MoscaroGlassMenuItem(
        value: 'insert_media',
        label: 'Inserir Mídia',
        svgIconName: 'camera',
      ),
      if (note != null && (note.cards.isNotEmpty || note.strokes.isNotEmpty))
        const MoscaroGlassMenuItem(
          value: 'select_all',
          label: 'Selecionar Tudo',
          svgIconName: 'select',
        ),
    ];

    MoscaroGlassPopupMenu.showAtPosition<String>(
      context: context,
      position: screenPoint,
      items: items,
      onSelected: (action) {
        switch (action) {
          case 'paste':
            _paste();
            break;
          case 'copy':
            _copy();
            break;
          case 'cut':
            _cut();
            break;
          case 'duplicate':
            _duplicate();
            break;
          case 'insert_text':
            _insertCardAtPosition(canvasPoint, preset: CardTypePreset.generalMarkdownLatex);
            break;
          case 'insert_media':
            _insertCardAtPosition(canvasPoint, preset: CardTypePreset.media);
            break;
          case 'select_all':
            _selectAll();
            break;
        }
      },
    );
  }

  @override
  void onTripleSwipeGesture() {
    setState(() {
      _isCardsSubBarVisible = !_isCardsSubBarVisible;
      if (_isCardsSubBarVisible) {
        _isPenSubBarVisible = false;
        _isGridMenuOpen = false;
        _isMeasurementSubBarVisible = false;
      }
    });
  }
}
