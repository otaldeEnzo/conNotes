import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../models/split_media_canvas_binding_model.dart';
import '../../models/split_media_item_model.dart';
import '../../services/split_media_storage_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../note_models.dart';
import 'split_media_pane.dart';
import 'split_media_playlist_drawer.dart';
import 'split_media_thumbnail_preview_dialog.dart';
import 'split_media_toolbar.dart';

/// Visualização principal da nota de Tela Dividida (Canvas + Mídia).
/// Gerencia múltiplas mídias reordenáveis e vincula 1:1 cada página de PDF a um canvas dedicado.
class SplitMediaNoteView extends StatefulWidget {
  final NoteDocument note;
  final Widget canvasChild;
  final VoidCallback onCanvasContentReplaced;
  final VoidCallback onScheduleSave;
  final ValueChanged<String>? onInsertSnapshotImage;
  final bool isEraserActive;
  final Color activePenColor;
  final double activePenWidth;

  const SplitMediaNoteView({
    super.key,
    required this.note,
    required this.canvasChild,
    required this.onCanvasContentReplaced,
    required this.onScheduleSave,
    this.onInsertSnapshotImage,
    this.isEraserActive = false,
    this.activePenColor = const Color(0xFF00E1FF),
    this.activePenWidth = 2.5,
  });

  @override
  State<SplitMediaNoteView> createState() => _SplitMediaNoteViewState();
}

class _SplitMediaNoteViewState extends State<SplitMediaNoteView> {
  final GlobalKey<SplitMediaPaneState> _mediaPaneKey = GlobalKey();
  bool _isPlaylistOpen = false;
  bool _isDraggingDivider = false;
  bool _userOverrodeOrientation = false;
  bool _isCropMode = false;
  bool _isAnnotateMediaMode = false;
  String? _activeBindingKey;

  SplitMediaNoteState get _state {
    widget.note.splitMediaState ??= SplitMediaNoteState();
    return widget.note.splitMediaState!;
  }

  @override
  void initState() {
    super.initState();
    _syncActiveBindingFromState(notifyCanvas: false);
  }

  @override
  void didUpdateWidget(covariant SplitMediaNoteView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.note.id != widget.note.id) {
      _activeBindingKey = null;
      _syncActiveBindingFromState(notifyCanvas: false);
    }
  }

  /// Salva os strokes/cards atuais do [NoteDocument] de volta no binding anterior.
  void _flushCurrentNoteToBinding() {
    if (_activeBindingKey == null) return;
    final existing = _state.canvasBindings[_activeBindingKey!];
    if (existing == null) return;
    existing.strokes
      ..clear()
      ..addAll(widget.note.strokes);
    existing.cards
      ..clear()
      ..addAll(widget.note.cards);
    existing.panX = widget.note.panX;
    existing.panY = widget.note.panY;
    existing.zoomScale = widget.note.zoomScale;
    existing.backgroundType = widget.note.backgroundType;
    existing.gridSpacing = widget.note.gridSpacing;
  }

  /// Carrega o binding correspondente à mídia e página atual para o [NoteDocument].
  void _syncActiveBindingFromState({bool notifyCanvas = true}) {
    final active = _state.activeMedia;
    if (active == null) {
      _activeBindingKey = null;
      return;
    }

    final pageIndex = active.isPaginated ? active.lastPageIndex : 0;
    final nextKey = SplitMediaCanvasBindingModel.makeKey(active.id, pageIndex);
    if (_activeBindingKey == nextKey) return;

    _flushCurrentNoteToBinding();

    final binding = _state.getOrCreateBinding(
      active.id,
      pageIndex,
      defaultBg: widget.note.backgroundType,
      defaultGridSpacing: widget.note.gridSpacing,
    );

    _activeBindingKey = nextKey;
    widget.note.clearStrokes();
    widget.note.addAllStrokes(binding.strokes);
    widget.note.cards
      ..clear()
      ..addAll(binding.cards);
    widget.note.panX = binding.panX;
    widget.note.panY = binding.panY;
    widget.note.zoomScale = binding.zoomScale;

    if (notifyCanvas) {
      widget.onCanvasContentReplaced();
    }
  }

  Future<void> _pickAndAddMedia() async {
    final result = await FilePickerPlatform.instance.pickFiles(
      type: FileType.custom,
      allowedExtensions: const [
        'pdf',
        'png',
        'jpg',
        'jpeg',
        'webp',
        'gif',
        'mp4',
        'mkv',
        'mov',
        'webm',
        'mp3',
        'wav',
        'm4a',
      ],
    );
    if (result.isEmpty) return;

    _flushCurrentNoteToBinding();

    for (final picked in result) {
      final path = picked.path;
      if (path == null || path.isEmpty) continue;
      final item = await SplitMediaStorageService.instance.importMediaFile(
        sourcePath: path,
        noteId: widget.note.id,
        orderIndex: _state.mediaItems.length,
        noteFilePath: widget.note.filePath,
      );
      _state.mediaItems.add(item);
      _state.activeMediaId ??= item.id;
    }

    setState(() {
      _syncActiveBindingFromState();
    });
    widget.onScheduleSave();
  }

  void _selectMedia(String mediaId) {
    if (_state.activeMediaId == mediaId) return;
    setState(() {
      _state.activeMediaId = mediaId;
      _syncActiveBindingFromState();
    });
    widget.onScheduleSave();
  }

  void _changePdfPage(int newPageIndex) {
    final active = _state.activeMedia;
    if (active == null || !active.isPaginated) return;
    final clamped = newPageIndex.clamp(0, active.totalPages - 1);
    if (clamped == active.lastPageIndex) return;

    setState(() {
      active.lastPageIndex = clamped;
      _syncActiveBindingFromState();
    });
    widget.onScheduleSave();
  }

  void _reorderMedia(int oldIndex, int newIndex) {
    setState(() {
      _state.reorderMedia(oldIndex, newIndex);
    });
    widget.onScheduleSave();
  }

  void _removeMedia(String mediaId) {
    setState(() {
      _state.removeMedia(mediaId);
      _activeBindingKey = null;
      _syncActiveBindingFromState();
    });
    widget.onScheduleSave();
  }

  void _swapSides() {
    setState(() {
      _state.isMediaOnLeft = !_state.isMediaOnLeft;
    });
    widget.onScheduleSave();
  }

  void _toggleOrientation() {
    setState(() {
      _userOverrodeOrientation = true;
      _state.isVerticalSplit = !_state.isVerticalSplit;
    });
    widget.onScheduleSave();
  }

  void _changeFocusMode(SplitMediaFocusMode mode) {
    setState(() {
      _state.focusMode = mode;
    });
    widget.onScheduleSave();
  }

  Future<void> _saveCroppedBytesToCanvas(List<int> pngBytes) async {
    if (pngBytes.isEmpty) return;
    final dir = await SplitMediaStorageService.instance.getNoteMediaDirectory(
      widget.note.id,
      noteFilePath: widget.note.filePath,
    );
    final snapPath = p.join(
      dir.path,
      'snapshot_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(snapPath).writeAsBytes(pngBytes, flush: true);

    widget.onInsertSnapshotImage?.call(snapPath);
    widget.onScheduleSave();
  }

  void _toggleCropMode() {
    setState(() {
      _isCropMode = !_isCropMode;
      if (_isCropMode) _isAnnotateMediaMode = false;
    });
  }

  void _toggleAnnotateMediaMode() {
    setState(() {
      _isAnnotateMediaMode = !_isAnnotateMediaMode;
      if (_isAnnotateMediaMode) _isCropMode = false;
    });
  }

  void _toggleInvertMedia() {
    setState(() {
      _state.invertMediaColors = !_state.invertMediaColors;
    });
    widget.onScheduleSave();
  }

  void _clearCurrentPageCanvas() {
    setState(() {
      widget.note.clearStrokes();
      widget.note.cards.clear();
      _flushCurrentNoteToBinding();
    });
    widget.onCanvasContentReplaced();
    widget.onScheduleSave();
  }

  double _snapRatio(double raw) {
    const snapPoints = [0.3, 0.5, 0.7];
    for (final point in snapPoints) {
      if ((raw - point).abs() < 0.025) return point;
    }
    return raw.clamp(0.2, 0.8);
  }

  @override
  Widget build(BuildContext context) {
    final activeMedia = _state.activeMedia;
    final currentPage = activeMedia != null && activeMedia.isPaginated
        ? activeMedia.lastPageIndex
        : 0;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.pageUp): () {
          if (activeMedia != null && activeMedia.isPaginated && currentPage > 0) {
            _changePdfPage(currentPage - 1);
          }
        },
        const SingleActivator(LogicalKeyboardKey.pageDown): () {
          if (activeMedia != null &&
              activeMedia.isPaginated &&
              currentPage + 1 < activeMedia.totalPages) {
            _changePdfPage(currentPage + 1);
          }
        },
      },
      // IMPORTANTE (Liquid Glass / GlassBackdropGroup):
      // A área de mídia + canvas DEVE ser pintada ANTES do SplitMediaToolbar na árvore
      // (primeiro filho do Stack), caso contrário o primeiro BackdropFilter do grupo
      // captura o backdrop antes do canvas ser pintado e desativa a refração em todas
      // as barras e sidebars Liquid Glass da tela.
      child: Stack(
        children: [
          AnimatedPadding(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.fromLTRB(
              _isPlaylistOpen ? 302 : MoscaroTokens.screenMargin,
              MoscaroTokens.screenMargin + MoscaroTokens.pillHeight + 8,
              MoscaroTokens.screenMargin,
              MoscaroTokens.screenMargin,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return _buildSplitArea(
                  constraints.maxWidth,
                  constraints.maxHeight,
                  activeMedia,
                  currentPage,
                );
              },
            ),
          ),
          if (_isPlaylistOpen)
            Positioned(
              top: MoscaroTokens.screenMargin + MoscaroTokens.pillHeight + 8,
              bottom: MoscaroTokens.screenMargin,
              left: MoscaroTokens.screenMargin,
              width: 280,
              child: SplitMediaPlaylistDrawer(
                items: _state.mediaItems,
                activeMediaId: activeMedia?.id,
                onSelectMedia: _selectMedia,
                onReorderMedia: _reorderMedia,
                onRemoveMedia: _removeMedia,
                onAddMedia: _pickAndAddMedia,
                onClose: () => setState(() => _isPlaylistOpen = false),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SplitMediaToolbar(
              activeMedia: activeMedia,
              currentPageIndex: currentPage,
              isPlaylistOpen: _isPlaylistOpen,
              isMediaOnLeft: _state.isMediaOnLeft,
              isVerticalSplit: _state.isVerticalSplit,
              isCropMode: _isCropMode,
              isAnnotateMediaMode: _isAnnotateMediaMode,
              invertMediaColors: _state.invertMediaColors,
              focusMode: _state.focusMode,
              mediaCount: _state.mediaItems.length,
              onTogglePlaylist: () =>
                  setState(() => _isPlaylistOpen = !_isPlaylistOpen),
              onAddMedia: _pickAndAddMedia,
              onPrevPage: activeMedia != null &&
                      activeMedia.isPaginated &&
                      currentPage > 0
                  ? () => _changePdfPage(currentPage - 1)
                  : null,
              onNextPage: activeMedia != null &&
                      activeMedia.isPaginated &&
                      currentPage + 1 < activeMedia.totalPages
                  ? () => _changePdfPage(currentPage + 1)
                  : null,
              onSelectPage: activeMedia != null && activeMedia.isPaginated
                  ? _changePdfPage
                  : null,
              onOpenThumbnails: () async {
                final sel = await showSplitMediaThumbnailPreviewDialog(
                  context: context,
                  mediaItems: _state.mediaItems,
                  activeMediaId: activeMedia?.id,
                  currentPageIndex: currentPage,
                );
                if (sel == null || !mounted) return;
                _selectMedia(sel.mediaId);
                _changePdfPage(sel.pageIndex);
              },
              onSwapSides: _swapSides,
              onToggleOrientation: _toggleOrientation,
              onChangeFocusMode: _changeFocusMode,
              onCaptureSnapshotToCanvas:
                  activeMedia != null && widget.onInsertSnapshotImage != null
                      ? _toggleCropMode
                      : null,
              onToggleAnnotateMedia:
                  activeMedia != null ? _toggleAnnotateMediaMode : null,
              onToggleInvertMedia:
                  activeMedia != null ? _toggleInvertMedia : null,
              onClearCurrentCanvas:
                  activeMedia != null ? _clearCurrentPageCanvas : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSplitArea(
    double totalWidth,
    double totalHeight,
    SplitMediaItemModel? activeMedia,
    int currentPage,
  ) {
    final isLight = MoscaroTokens.isLight;
    final boxBorder = Border.all(
      color: (isLight ? Colors.black : Colors.white).withValues(alpha: 0.10),
      width: 1.0,
    );

    final mediaWidget = RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(MoscaroTokens.radiusPanel),
          border: boxBorder,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(MoscaroTokens.radiusPanel - 1),
          child: SplitMediaPane(
            key: _mediaPaneKey,
            media: activeMedia,
            currentPageIndex: currentPage,
            onPageCountDetected: (count) {
              if (activeMedia != null) {
                setState(() => activeMedia.totalPages = count);
                widget.onScheduleSave();
              }
            },
            onPageChanged: _changePdfPage,
            onLandscapeDetected: (isLandscape) {
              if (!_userOverrodeOrientation &&
                  isLandscape &&
                  !_state.isVerticalSplit) {
                setState(() {
                  _state.isVerticalSplit = true;
                  _state.splitRatio = 0.42;
                });
                widget.onScheduleSave();
              }
            },
            onAddMedia: _pickAndAddMedia,
            isCropMode: _isCropMode,
            isAnnotateMediaMode: _isAnnotateMediaMode,
            invertMediaColors: _state.invertMediaColors,
            mediaStrokes: activeMedia != null
                ? _state
                    .getOrCreateBinding(
                      activeMedia.id,
                      currentPage,
                    )
                    .mediaStrokes
                : const [],
            isEraserActive: widget.isEraserActive,
            activePenColor: widget.activePenColor,
            activePenWidth: widget.activePenWidth,
            onMediaStrokesChanged: widget.onScheduleSave,
            onCropCompleted: _saveCroppedBytesToCanvas,
            onCancelCrop: () {
              if (mounted) setState(() => _isCropMode = false);
            },
          ),
        ),
      ),
    );

    final canvasWidget = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MoscaroTokens.radiusPanel),
        border: boxBorder,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MoscaroTokens.radiusPanel - 1),
        child: widget.canvasChild,
      ),
    );

    Widget modeContent;
    if (_state.focusMode == SplitMediaFocusMode.mediaOnly) {
      modeContent = KeyedSubtree(
        key: const ValueKey(SplitMediaFocusMode.mediaOnly),
        child: mediaWidget,
      );
    } else if (_state.focusMode == SplitMediaFocusMode.canvasOnly) {
      modeContent = KeyedSubtree(
        key: const ValueKey(SplitMediaFocusMode.canvasOnly),
        child: canvasWidget,
      );
    } else {
      const dividerThickness = 14.0;
      final ratio = _state.splitRatio.clamp(0.2, 0.8);

      if (_state.isVerticalSplit) {
        final available =
            (totalHeight - dividerThickness).clamp(200.0, double.infinity);
        final topHeight =
            available * (_state.isMediaOnLeft ? ratio : (1.0 - ratio));
        final topChild = _state.isMediaOnLeft ? mediaWidget : canvasWidget;
        final bottomChild = _state.isMediaOnLeft ? canvasWidget : mediaWidget;

        modeContent = KeyedSubtree(
          key: const ValueKey('split_vertical'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedContainer(
                duration: _isDraggingDivider
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                height: topHeight,
                child: topChild,
              ),
              _buildVerticalDraggableDivider(available),
              Expanded(child: bottomChild),
            ],
          ),
        );
      } else {
        final available =
            (totalWidth - dividerThickness).clamp(200.0, double.infinity);
        final leftWidth =
            available * (_state.isMediaOnLeft ? ratio : (1.0 - ratio));

        final leftChild = _state.isMediaOnLeft ? mediaWidget : canvasWidget;
        final rightChild = _state.isMediaOnLeft ? canvasWidget : mediaWidget;

        modeContent = KeyedSubtree(
          key: const ValueKey('split_horizontal'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedContainer(
                duration: _isDraggingDivider
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: leftWidth,
                child: leftChild,
              ),
              _buildDraggableDivider(available),
              Expanded(
                child: rightChild,
              ),
            ],
          ),
        );
      }
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1.0).animate(animation),
          child: child,
        ),
      ),
      child: modeContent,
    );
  }

  Widget _buildVerticalDraggableDivider(double availableHeight) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isLight = MoscaroTokens.isLight;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) => setState(() => _isDraggingDivider = true),
        onVerticalDragUpdate: (details) {
          final deltaRatio = details.delta.dy / availableHeight;
          setState(() {
            final next = _state.isMediaOnLeft
                ? _state.splitRatio + deltaRatio
                : _state.splitRatio - deltaRatio;
            _state.splitRatio = next.clamp(0.2, 0.8);
          });
        },
        onVerticalDragEnd: (_) {
          setState(() {
            _isDraggingDivider = false;
            _state.splitRatio = _snapRatio(_state.splitRatio);
          });
          widget.onScheduleSave();
        },
        child: SizedBox(
          height: 14,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              height: _isDraggingDivider ? 4 : 3,
              width: _isDraggingDivider ? 56 : 40,
              decoration: BoxDecoration(
                color: _isDraggingDivider
                    ? accent
                    : (isLight ? Colors.black : Colors.white)
                        .withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(4),
                boxShadow: _isDraggingDivider
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.45),
                          blurRadius: 10,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDraggableDivider(double availableWidth) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isLight = MoscaroTokens.isLight;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => setState(() => _isDraggingDivider = true),
        onHorizontalDragUpdate: (details) {
          final deltaRatio = details.delta.dx / availableWidth;
          setState(() {
            final next = _state.isMediaOnLeft
                ? _state.splitRatio + deltaRatio
                : _state.splitRatio - deltaRatio;
            _state.splitRatio = next.clamp(0.2, 0.8);
          });
        },
        onHorizontalDragEnd: (_) {
          setState(() {
            _isDraggingDivider = false;
            _state.splitRatio = _snapRatio(_state.splitRatio);
          });
          widget.onScheduleSave();
        },
        child: SizedBox(
          width: 14,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: _isDraggingDivider ? 4 : 3,
              height: _isDraggingDivider ? 56 : 40,
              decoration: BoxDecoration(
                color: _isDraggingDivider
                    ? accent
                    : (isLight ? Colors.black : Colors.white)
                        .withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(4),
                boxShadow: _isDraggingDivider
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.45),
                          blurRadius: 10,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
