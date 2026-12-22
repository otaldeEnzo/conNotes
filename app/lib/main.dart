import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'theme/moscaro_v2_tokens.dart';
import 'theme/moscaro_glass_preset.dart';
import 'theme/moscaro_theme_controller.dart';
import 'services/windows_mime_association_service.dart';
import 'services/stylus_native_channel.dart';
import 'ffi/native_bridge.dart';
import 'widgets/canvas_scaffold.dart';
import 'widgets/home/home_scaffold.dart';
import 'widgets/note_models.dart';
import 'services/workspace_storage_service.dart';
import 'services/settings_service.dart';
import 'services/note_ai_summary_service.dart';
import 'services/app_session_service.dart';
import 'services/screen_wakelock_service.dart';
import 'services/window_controls_service.dart';
import 'services/sync/family_sync_controller.dart';
import 'services/cas/cas_ffi_service.dart';
import 'widgets/settings_models.dart';

import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'services/diagnostics_override_controller.dart';
import 'services/performance_telemetry_controller.dart';
import 'widgets/debug/performance_debug_hud.dart';
import 'widgets/debug/performance_diagnostics_modal.dart';
import 'widgets/moscaro_scroll_behavior.dart';

final ValueNotifier<Key> rootKeyNotifier = ValueNotifier(UniqueKey());
final ValueNotifier<bool> performanceOverlayNotifier = ValueNotifier(false);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kDebugMode) {
    PerformanceTelemetryController.instance.initialize();
  }
  // Registro de associação MIME no Registro do Windows fora do caminho crítico de boot/Hot Restart
  unawaited(
    Future<void>.delayed(const Duration(seconds: 2), () {
      WindowsMimeAssociationService.registerMimeAssociation();
    }),
  );
  StylusNativeChannel.instance.initialize();
  final isRustReady = ConnotesNativeBridge.instance.isAvailable;
  debugPrint('[ConNotes] Motor Rust Core inicializado: $isRustReady');

  // Carrega configurações, sessão, shader de vidro e estado da janela em paralelo
  final results = await Future.wait([
    SettingsService.instance.loadSettings(),
    AppSessionService.instance.loadSession(),
    LiquidGlassWidgets.initialize(enablePerformanceMonitor: false),
    if (Platform.isWindows) WindowControlsService.instance.checkIsMaximized(),
  ]);
  final savedSettings = results[0] as AppSettingsState;

  MoscaroTokens.blurSigma = savedSettings.blurSigma;
  MoscaroThemeController.instance.initialize(
    themeId: savedSettings.activeThemeId,
    bgModeId: savedSettings.customBgMode,
    customSolidHex: savedSettings.customBgColorHex,
    customGradStartHex: savedSettings.customGradStartHex,
    customGradEndHex: savedSettings.customGradEndHex,
    textureId: savedSettings.customTextureType,
    imagePath: savedSettings.customImagePath,
    imageOpacity: savedSettings.customImageOpacity,
    customThemes: savedSettings.customThemes,
  );

  // Inicializa o índice leve (`.workspace_index.json` + stat) em ~10ms sem abrir
  // os `.cncanvas` inalterados — garantindo 100% das notas na Home e TODAS as abas na TabBar já no Frame 1!
  await WorkspaceStorageService.instance.initialize(
    customPath: savedSettings.workspaceDirectoryPath,
  );

  // Fast-Path não-bloqueante: dispara a hidratação da 1 nota ativa no Worker Isolate
  // EM PARALELO com o `runApp()`, sem travar o Frame 1 esperando leitura/parse de `.cncanvas` pesados!
  NoteDocument? fastPathNote;
  final savedSession = AppSessionService.instance.currentSession;
  if (savedSettings.startupBehavior == AppStartupBehavior.lastOpenedNote &&
      savedSession != null) {
    final targetId = savedSession.selectedTabNoteId ?? savedSession.lastActiveNoteId;
    if (targetId != null) {
      fastPathNote = WorkspaceStorageService.instance.findNoteById(targetId);
    }
    if (fastPathNote != null) {
      if (!fastPathNote.isContentLoaded) {
        unawaited(WorkspaceStorageService.instance.ensureNoteLoaded(fastPathNote));
      }
    } else if (savedSession.lastActiveNotePath != null &&
        savedSession.lastActiveNotePath!.isNotEmpty) {
      fastPathNote = await WorkspaceStorageService.instance.loadSingleNoteFastPath(
        savedSession.lastActiveNotePath!,
      );
    }
  }

  runApp(
    ValueListenableBuilder<Key>(
      valueListenable: rootKeyNotifier,
      builder: (context, key, _) {
        return ExcludeSemantics(
          child: LiquidGlassWidgets.wrap(
            brightnessResolver: Theme.maybeBrightnessOf,
            child: ConNotesApp(key: key, initialFastPathNote: fastPathNote),
          ),
        );
      },
    ),
  );
}


class ConNotesApp extends StatefulWidget {
  final NoteDocument? initialFastPathNote;

  const ConNotesApp({super.key, this.initialFastPathNote});

  @override
  State<ConNotesApp> createState() => _ConNotesAppState();
}

class _ConNotesAppState extends State<ConNotesApp> with TickerProviderStateMixin, WidgetsBindingObserver {
  NoteDocument? _currentCanvasNote;
  List<String>? _initialOpenTabIds;
  bool _isShowingCanvas = false;
  late AnimationController _transitionController;
  late final AnimationController _entranceController;
  bool _showEntranceOverlay = true;
  late final AppLifecycleListener _lifecycleListener;
  Timer? _windowBoundsSaveTimer;
  Timer? _windowBoundsPollTimer;
  Timer? _backgroundPersistDebounceTimer;
  bool _isPersistingBackground = false;
  bool _isAppInForeground = true;
  String? _lastSavedWindowBoundsKey;

  void _scheduleBackgroundPersistence() {
    _backgroundPersistDebounceTimer?.cancel();
    _backgroundPersistDebounceTimer = Timer(const Duration(milliseconds: 500), () async {
      if (_isPersistingBackground) return;
      _isPersistingBackground = true;
      try {
        if (Platform.isWindows) {
          final b = await WindowControlsService.instance.getWindowBounds();
          if (b != null) await AppSessionService.instance.saveWindowBounds(b);
        }
        if (_isShowingCanvas) {
          final latest = AppSessionService.instance.currentSession;
          await AppSessionService.instance.saveSession(
            activeScreen: 'canvas',
            lastActiveNoteId: latest?.lastActiveNoteId ?? _currentCanvasNote?.id,
            lastActiveNotePath: latest?.lastActiveNotePath ?? _currentCanvasNote?.filePath,
            selectedTabNoteId: latest?.selectedTabNoteId ?? _currentCanvasNote?.id,
            openTabNoteIds: (latest != null && latest.openTabNoteIds.isNotEmpty)
                ? latest.openTabNoteIds
                : _initialOpenTabIds,
          );
        }
        await WorkspaceStorageService.instance.flushPendingSaves();
      } finally {
        _isPersistingBackground = false;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _transitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted && _showEntranceOverlay) {
          setState(() => _showEntranceOverlay = false);
        }
      });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _entranceController.forward();
      }
    });
    _restoreStartupSession();
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 800),
        () => CasFfiService.instance.warmUpHwr(),
      ),
    );
    if (!WorkspaceStorageService.instance.isInitialized &&
        SettingsService.instance.currentSettings.startupBehavior ==
            AppStartupBehavior.lastOpenedNote) {
      WorkspaceStorageService.instance.addListener(_onWorkspaceInitializedForSession);
    }
    if (Platform.isWindows) {
      _windowBoundsPollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        _syncWindowBoundsIfChanged();
      });
    }
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: () async {
        _backgroundPersistDebounceTimer?.cancel();
        if (Platform.isWindows) {
          final bounds = await WindowControlsService.instance.getWindowBounds();
          if (bounds != null) {
            await AppSessionService.instance.saveWindowBounds(bounds);
          }
        }
        if (_isShowingCanvas) {
          final latest = AppSessionService.instance.currentSession;
          await AppSessionService.instance.saveSession(
            activeScreen: 'canvas',
            lastActiveNoteId: latest?.lastActiveNoteId ?? _currentCanvasNote?.id,
            lastActiveNotePath: latest?.lastActiveNotePath ?? _currentCanvasNote?.filePath,
            selectedTabNoteId: latest?.selectedTabNoteId ?? _currentCanvasNote?.id,
            openTabNoteIds: (latest != null && latest.openTabNoteIds.isNotEmpty)
                ? latest.openTabNoteIds
                : _initialOpenTabIds,
          );
        }
        await WorkspaceStorageService.instance.flushPendingSaves();
        return AppExitResponse.exit;
      },
      onHide: () {
        if (_isAppInForeground && mounted) {
          setState(() => _isAppInForeground = false);
        }
        _scheduleBackgroundPersistence();
      },
      onPause: () {
        if (_isAppInForeground && mounted) {
          setState(() => _isAppInForeground = false);
        }
        _scheduleBackgroundPersistence();
        FamilySyncController.instance.transport.onAppPaused();
        ScreenWakelockService.instance.releaseOnPause();
      },
      onResume: () {
        if (!_isAppInForeground && mounted) {
          setState(() => _isAppInForeground = true);
        }
        _backgroundPersistDebounceTimer?.cancel();
        FamilySyncController.instance.transport.onAppResumed();
        ScreenWakelockService.instance.resumeOnAppResume();
      },
      onInactive: () {
        _scheduleBackgroundPersistence();
      },
      onDetach: () {
        _scheduleBackgroundPersistence();
      },
    );
  }

  void _onWorkspaceInitializedForSession() {
    if (!WorkspaceStorageService.instance.isInitialized) return;
    WorkspaceStorageService.instance.removeListener(_onWorkspaceInitializedForSession);
    if (!mounted || _isShowingCanvas) return;
    _restoreStartupSession();
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 800),
        () => CasFfiService.instance.warmUpHwr(),
      ),
    );
    if (_isShowingCanvas && mounted) {
      setState(() {});
    }
  }

  void _restoreStartupSession() {
    final settings = SettingsService.instance.currentSettings;
    if (settings.startupBehavior != AppStartupBehavior.lastOpenedNote) {
      return;
    }

    final session = AppSessionService.instance.currentSession;
    if (session == null) return;

    NoteDocument? targetNote = widget.initialFastPathNote;
    final allNotes = WorkspaceStorageService.instance.allNotes;

    final targetId = session.selectedTabNoteId ?? session.lastActiveNoteId;
    if (targetNote == null && targetId != null && allNotes.isNotEmpty) {
      targetNote = allNotes.cast<NoteDocument?>().firstWhere(
        (n) => n?.id == targetId,
        orElse: () => null,
      );
    }

    if (targetNote == null && allNotes.isNotEmpty && session.openTabNoteIds.isNotEmpty) {
      for (final tabId in session.openTabNoteIds) {
        final match = allNotes.cast<NoteDocument?>().firstWhere((n) => n?.id == tabId, orElse: () => null);
        if (match != null) {
          targetNote = match;
          break;
        }
      }
    }

    if (targetNote != null) {
      _currentCanvasNote = targetNote;
      _initialOpenTabIds = session.openTabNoteIds;
      _isShowingCanvas = true;
      _transitionController.value = 1.0;
    }
  }

  Future<void> _syncWindowBoundsIfChanged() async {
    if (!Platform.isWindows) return;
    final bounds = await WindowControlsService.instance.getWindowBounds();
    if (bounds == null) return;
    final key = '${bounds['x']},${bounds['y']},${bounds['width']},${bounds['height']},${bounds['maximized']}';
    if (key == _lastSavedWindowBoundsKey) return;
    _lastSavedWindowBoundsKey = key;
    await AppSessionService.instance.saveWindowBounds(bounds);
  }

  @override
  void didChangeMetrics() {
    if (!Platform.isWindows) return;
    _windowBoundsSaveTimer?.cancel();
    _windowBoundsSaveTimer = Timer(const Duration(milliseconds: 400), () {
      _syncWindowBoundsIfChanged();
    });
  }

  @override
  void dispose() {
    WorkspaceStorageService.instance.removeListener(_onWorkspaceInitializedForSession);
    _windowBoundsSaveTimer?.cancel();
    _windowBoundsPollTimer?.cancel();
    _backgroundPersistDebounceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _lifecycleListener.dispose();
    _transitionController.dispose();
    _entranceController.dispose();
    super.dispose();
  }

  Future<void> _openNoteInCanvas(NoteDocument note) async {
    if (!note.isContentLoaded) {
      await WorkspaceStorageService.instance.ensureNoteLoaded(note);
    }
    if (!mounted) return;
    setState(() {
      _currentCanvasNote = note;
      final currentOpenIds = _initialOpenTabIds ?? AppSessionService.instance.currentSession?.openTabNoteIds ?? [];
      final updatedList = List<String>.from(currentOpenIds);
      if (!updatedList.contains(note.id)) {
        updatedList.add(note.id);
      }
      _initialOpenTabIds = updatedList;
      _isShowingCanvas = true;
    });
    _transitionController.forward();
  }

  void _createAndOpenNewNote({NoteType noteType = NoteType.canvas}) async {
    final prefix = noteType == NoteType.splitMedia ? 'Tela Dividida' : 'Nota';
    final newNote = await WorkspaceStorageService.instance.createNote(
      title: '$prefix ${WorkspaceStorageService.instance.allNotes.length + 1}',
      noteType: noteType,
    );
    setState(() {
      _currentCanvasNote = newNote;
      final currentOpenIds = _initialOpenTabIds ?? AppSessionService.instance.currentSession?.openTabNoteIds ?? [];
      final updatedList = List<String>.from(currentOpenIds);
      if (!updatedList.contains(newNote.id)) {
        updatedList.add(newNote.id);
      }
      _initialOpenTabIds = updatedList;
      _isShowingCanvas = true;
    });
    _transitionController.forward();
  }

  void _backToHome([List<String>? activeTabIds]) {
    final activeId = AppSessionService.instance.currentSession?.selectedTabNoteId ??
        _currentCanvasNote?.id;
    final noteToSummarize = (activeId != null
            ? WorkspaceStorageService.instance.findNoteById(activeId)
            : null) ??
        _currentCanvasNote;
    if (noteToSummarize != null) {
      _currentCanvasNote = noteToSummarize;
    }
    setState(() {
      if (activeTabIds != null) {
        _initialOpenTabIds = List<String>.from(activeTabIds);
      }
      _isShowingCanvas = false;
    });
    _transitionController.reverse();
    // Dispara a sintetização por IA em background de forma 100% não-bloqueante
    if (noteToSummarize != null) {
      NoteAiSummaryService.instance.summarizeOnClose(noteToSummarize);
    }
    AppSessionService.instance.saveSession(
      activeScreen: 'home',
      openTabNoteIds: _initialOpenTabIds,
      selectedTabNoteId: _currentCanvasNote?.id,
      lastActiveNotePath: _currentCanvasNote?.filePath,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        MoscaroThemeController.instance,
        DiagnosticsOverrideController.instance,
        performanceOverlayNotifier,
      ]),
      builder: (context, _) {
        final isLight = MoscaroTokens.isLight;
        final diag = DiagnosticsOverrideController.instance;

        return MaterialApp(
          title: 'conNotes STEM Canvas',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const MoscaroScrollBehavior(),
          showPerformanceOverlay: diag.showNativeOverlay || performanceOverlayNotifier.value,
          theme: (isLight ? ThemeData.light() : ThemeData.dark()).copyWith(
            scaffoldBackgroundColor: MoscaroTokens.backgroundDeep,
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: GlassPageTransitionsBuilder(),
                TargetPlatform.windows: GlassPageTransitionsBuilder(),
                TargetPlatform.linux: GlassPageTransitionsBuilder(),
                TargetPlatform.macOS: GlassPageTransitionsBuilder(),
                TargetPlatform.iOS: GlassPageTransitionsBuilder(),
              },
            ),
            tooltipTheme: const TooltipThemeData(
              triggerMode: TooltipTriggerMode.manual,
              waitDuration: Duration(milliseconds: 650),
              showDuration: Duration(milliseconds: 1500),
            ),
          ),
          builder: (context, child) {
            return CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.f12): () {
                  diag.cycleHudMode();
                },
              },
              child: Focus(
                autofocus: true,
                child: Stack(
                  children: [
                    if (child != null)
                      ScaleTransition(
                        scale: Tween<double>(begin: 0.93, end: 1.0).animate(
                          CurvedAnimation(
                            parent: _entranceController,
                            curve: Curves.easeOutExpo,
                          ),
                        ),
                        child: child,
                      ),
                    if (_showEntranceOverlay)
                      IgnorePointer(
                        child: AnimatedBuilder(
                          animation: _entranceController,
                          builder: (context, _) {
                            final t = Curves.easeOutCubic.transform(_entranceController.value);
                            final opacity = (1.0 - t).clamp(0.0, 1.0);
                            if (opacity <= 0.001) return const SizedBox.shrink();
                            final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
                            return DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment.center,
                                  radius: 0.55 + (0.95 * t),
                                  colors: [
                                    accent.withValues(alpha: 0.28 * opacity),
                                    MoscaroTokens.backgroundDeep.withValues(alpha: 0.82 * opacity),
                                  ],
                                ),
                              ),
                              child: Center(
                                child: Transform.scale(
                                  scale: 0.85 + (0.35 * t),
                                  child: Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: accent.withValues(alpha: 0.12 * opacity),
                                      border: Border.all(
                                        color: accent.withValues(alpha: 0.65 * opacity),
                                        width: 1.5,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: accent.withValues(alpha: 0.35 * opacity),
                                          blurRadius: 28,
                                          spreadRadius: 4,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    const PerformanceDebugHud(),
                    const PerformanceDiagnosticsModal(),
                  ],
                ),
              ),
            );
          },
          home: GlassTheme(
            data: MoscaroGlassPreset.globalGlassTheme(),
            child: GlassBackdropGroup(
              child: BackdropGroup(
              child: TickerMode(
              enabled: _isAppInForeground,
              child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: const Cubic(0.22, 1.0, 0.36, 1.0),
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              // Não usar FadeTransition (OpacityLayer) sobre superfícies LiquidGlass:
              // no Impeller, OpacityLayer quebra a leitura do backdrop durante a transição
              // e faz os vidros piscarem em preto até animation.value == 1.0.
              return ScaleTransition(
                scale: Tween<double>(begin: 0.97, end: 1.0).animate(animation),
                child: child,
              );
            },
            child: _isShowingCanvas
                ? CanvasHomeScreen(
                    key: const ValueKey('canvas_home_screen_persistent'),
                    initialNote: _currentCanvasNote,
                    initialOpenNoteIds: _initialOpenTabIds,
                    onBackToHome: _backToHome,
                  )
                : HomeScaffold(
                    key: const ValueKey('home_scaffold'),
                    onOpenNote: _openNoteInCanvas,
                    onCreateNote: () => _createAndOpenNewNote(),
                    onCreateSplitMediaNote: () =>
                        _createAndOpenNewNote(noteType: NoteType.splitMedia),
                  ),
            ),
            ),
            ),
          ),
          ),
        );
      },
    );
  }
}
