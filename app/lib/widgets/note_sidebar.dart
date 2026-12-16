import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_glass_preset.dart';
import 'moscaro_liquid_button.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'sidebar_animated_collection.dart';
import 'toolbar_recessed_group.dart';
import 'moscaro_window_title_bar.dart';
import 'note_models.dart';
import 'note_type_picker_dialog.dart';
import 'notebook_customization_dialog.dart';
import 'svg_icon.dart';
import '../services/workspace_storage_service.dart';
import '../models/canvas_card_model.dart';

enum NoteDropZone { before, inside, after }

/// Sidebar Esquerda com Hierarquia de Cadernos, Pastas e Notas .cncanvas (100% Moscaro v2 Adaptativo).
class NoteSidebar extends StatefulWidget {
  final bool isOpen;
  final String? selectedNoteId;
  final ValueChanged<NoteDocument> onSelectNote;
  final VoidCallback? onAddNote;
  final VoidCallback? onClose;
  final ValueChanged<List<String>>? onNotesDeleted;

  const NoteSidebar({
    super.key,
    required this.isOpen,
    this.selectedNoteId,
    required this.onSelectNote,
    this.onAddNote,
    this.onClose,
    this.onNotesDeleted,
  });

  /// Calcula a largura responsiva da sidebar conforme dimensões e orientação da tela.
  static double calculateSidebarWidth(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    final screenWidth = media.width;
    final screenHeight = media.height;
    final isPortrait = screenHeight >= screenWidth;

    if (screenWidth < 600 || (isPortrait && screenWidth < 700)) {
      // Mobile Portrait: 82% of screen width (leaves visible backdrop for tap to dismiss)
      return screenWidth * 0.82;
    } else if (!isPortrait && screenHeight < 600) {
      // Mobile Landscape: min(320.0, screenWidth * 0.42)
      return math.min(320.0, screenWidth * 0.42);
    } else if (screenWidth < 900) {
      // Intermediate (small tablets / foldables)
      return math.min(340.0, screenWidth * 0.45);
    } else {
      // Desktop / Large Tablet: Standard width
      return 340.0;
    }
  }

  @override
  State<NoteSidebar> createState() => _NoteSidebarState();
}

class _NoteSidebarState extends State<NoteSidebar> with SingleTickerProviderStateMixin {
  final Set<String> _expandedFolderIds = {};
  bool _notebookSortAsc = true;
  final Set<String> _expandedNoteIds = {};
  bool _isSelectionMode = false;
  final Set<String> _selectedNoteIds = {};
  bool _isTrashExpanded = false;
  String _searchQuery = '';
  DateTime? _lastNoteTapAt;
  String? _lastNoteTapId;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _treeScrollController = ScrollController();

  // Estado de Renomeação Inline por Duplo Clique
  String? _editingNoteId;
  final TextEditingController _inlineRenameController = TextEditingController();
  final FocusNode _inlineRenameFocusNode = FocusNode();

  // Estado de Drag & Drop
  bool _isDragging = false;
  String? _dropHoverTargetId;
  NoteDropZone? _dropHoverZone;
  bool _isTrashHovered = false;

  // Overlay Menu à Direita da Sidebar
  OverlayEntry? _activeMenuOverlay;
  bool _keepMounted = false;
  String? _lastAutoExpandedNoteId;
  late final SingleSpringController _slideSpring;
  late final Listenable _sidebarMergedListenable = Listenable.merge([
    WorkspaceStorageService.instance,
    MoscaroThemeController.instance,
  ]);

  @override
  void initState() {
    super.initState();
    _keepMounted = widget.isOpen;
    _slideSpring = SingleSpringController(
      vsync: this,
      spring: GlassSpring.snappy(duration: const Duration(milliseconds: 420)),
      initialValue: widget.isOpen ? 1.0 : 0.0,
    )..addListener(_onSlideSpringTick);
    _searchFocusNode.addListener(_syncEditingTextFocus);
    _inlineRenameFocusNode.addListener(_syncEditingTextFocus);
    _expandAncestorsOfSelectedNote(WorkspaceStorageService.instance);
  }

  bool _noteTreeContains(NoteDocument note, String targetId) {
    if (note.id == targetId) return true;
    for (final child in note.children) {
      if (_noteTreeContains(child, targetId)) return true;
    }
    return false;
  }

  bool _notebookContainsNote(NotebookFolder folder, String targetId) {
    for (final n in folder.notes) {
      if (_noteTreeContains(n, targetId)) return true;
    }
    for (final sub in folder.subFolders) {
      if (_notebookContainsNote(sub, targetId)) return true;
    }
    return false;
  }

  bool _expandNoteAncestors(NoteDocument note, String targetId) {
    for (final child in note.children) {
      if (child.id == targetId || _expandNoteAncestors(child, targetId)) {
        _expandedNoteIds.add(note.id);
        return true;
      }
    }
    return false;
  }

  bool _expandFolderAncestors(NotebookFolder folder, String targetId) {
    for (final n in folder.notes) {
      if (n.id == targetId || _expandNoteAncestors(n, targetId)) {
        _expandedFolderIds.add(folder.id);
        return true;
      }
    }
    for (final sub in folder.subFolders) {
      if (_expandFolderAncestors(sub, targetId)) {
        _expandedFolderIds.add(folder.id);
        return true;
      }
    }
    return false;
  }

  void _expandAncestorsOfSelectedNote(WorkspaceStorageService storage) {
    final targetId = widget.selectedNoteId;
    if (targetId == null || _lastAutoExpandedNoteId == targetId) return;
    bool found = false;
    for (final folder in storage.notebooks) {
      if (_expandFolderAncestors(folder, targetId)) {
        found = true;
      }
    }
    for (final note in storage.rootNotes) {
      if (_expandNoteAncestors(note, targetId)) {
        found = true;
      }
    }
    if (found || storage.notebooks.isNotEmpty || storage.rootNotes.isNotEmpty) {
      _lastAutoExpandedNoteId = targetId;
    }
  }

  void _onSlideSpringTick() {
    if (!widget.isOpen && _keepMounted && _slideSpring.value <= 0.01) {
      if (mounted) {
        setState(() => _keepMounted = false);
      }
    }
  }

  void _syncEditingTextFocus() {
    globalIsEditingText = _searchFocusNode.hasFocus || _inlineRenameFocusNode.hasFocus;
  }

  bool _isDescendant(NoteDocument parent, String targetId) {
    for (final child in parent.children) {
      if (child.id == targetId || _isDescendant(child, targetId)) {
        return true;
      }
    }
    return false;
  }

  @override
  void didUpdateWidget(NoteSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final economy = MoscaroThemeController.instance.currentTheme.liquidGlassEconomy;
    _slideSpring.spring = economy
        ? GlassSpring.smooth(duration: const Duration(milliseconds: 280))
        : GlassSpring.snappy(duration: const Duration(milliseconds: 420));
    if (oldWidget.selectedNoteId != widget.selectedNoteId) {
      _expandAncestorsOfSelectedNote(WorkspaceStorageService.instance);
    }
    if (!oldWidget.isOpen && widget.isOpen) {
      _expandAncestorsOfSelectedNote(WorkspaceStorageService.instance);
      _keepMounted = true;
      _slideSpring.animateTo(1.0);
    } else if (oldWidget.isOpen && !widget.isOpen) {
      _slideSpring.animateTo(0.0);
      _closeActiveMenu();
      if (_searchFocusNode.hasFocus) _searchFocusNode.unfocus();
      if (_inlineRenameFocusNode.hasFocus) _inlineRenameFocusNode.unfocus();
      globalIsEditingText = false;
    }
  }

  @override
  void dispose() {
    _closeActiveMenu();
    _slideSpring.removeListener(_onSlideSpringTick);
    _slideSpring.dispose();
    if (_searchFocusNode.hasFocus || _inlineRenameFocusNode.hasFocus) {
      globalIsEditingText = false;
    }
    _searchFocusNode.removeListener(_syncEditingTextFocus);
    _inlineRenameFocusNode.removeListener(_syncEditingTextFocus);
    _searchFocusNode.dispose();
    _searchController.dispose();
    _treeScrollController.dispose();
    _inlineRenameController.dispose();
    _inlineRenameFocusNode.dispose();
    super.dispose();
  }

  void _closeActiveMenu() {
    _activeMenuOverlay?.remove();
    _activeMenuOverlay = null;
  }

  void _startInlineRename(NoteDocument note) {
    _closeActiveMenu();
    setState(() {
      _editingNoteId = note.id;
      _inlineRenameController.text = note.title;
      _inlineRenameController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: note.title.length,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inlineRenameFocusNode.requestFocus();
    });
  }

  Future<void> _commitInlineRename(NoteDocument note, WorkspaceStorageService storage) async {
    if (_editingNoteId != note.id) return;
    final newTitle = _inlineRenameController.text.trim();
    setState(() {
      _editingNoteId = null;
    });

    if (newTitle.isNotEmpty && newTitle != note.title) {
      await storage.renameNote(note, newTitle);
      if (widget.selectedNoteId == note.id) {
        widget.onSelectNote(note);
      }
    }
  }

  double _calculateSidebarWidth(BuildContext context) => NoteSidebar.calculateSidebarWidth(context);

  @override
  Widget build(BuildContext context) {
    if (!widget.isOpen && !_keepMounted) {
      return const SizedBox.shrink();
    }

    return ListenableBuilder(
      listenable: _sidebarMergedListenable,
      builder: (context, _) {
        final storage = WorkspaceStorageService.instance;
        _expandAncestorsOfSelectedNote(storage);
        final isLight = MoscaroTokens.isLight;
        final textPrimary = MoscaroTokens.textPrimary;
        final textSecondary = MoscaroTokens.textSecondary;
        final iconColor = MoscaroTokens.iconInactive;
        final themeAccent = MoscaroTokens.auroraBlue;

        final sidebarWidth = _calculateSidebarWidth(context);
        final media = MediaQuery.sizeOf(context);
        final isMobile = media.width < 600 || media.height < 600;
        final padding = MediaQuery.paddingOf(context);
        final viewInsets = MediaQuery.viewInsetsOf(context);
        final leftMargin = (isMobile ? 12.0 : 24.0) + padding.left;
        final topMargin = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
            ? math.max(12.0, padding.top + 6.0)
            : (isMobile ? 14.0 : 48.0);
        final bottomMargin = (isMobile ? 14.0 : 24.0) +
            viewInsets.bottom +
            (isMobile && viewInsets.bottom == 0 ? padding.bottom : 0.0);

        final sidebarPanel = RepaintBoundary(
          child: TapRegion(
            groupId: 'note_sidebar_region',
            onTapOutside: (_) {
              if (widget.isOpen && _activeMenuOverlay == null) {
                widget.onClose?.call();
              }
            },
            child: SizedBox(
              width: sidebarWidth,
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Header e Botões de Ação em Cápsula Recuada
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    width: 28,
                                    height: 28,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: themeAccent.withValues(alpha: isLight ? 0.12 : 0.16),
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(
                                        color: themeAccent.withValues(alpha: 0.35),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: SvgIcon(name: 'book', size: 15, color: themeAccent),
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Text(
                                      'Cadernos & Notas',
                                      style: TextStyle(
                                        color: textPrimary,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14.5,
                                        letterSpacing: 0.15,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ToolbarRecessedGroup(
                              isHorizontal: true,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildHeaderIconButton(
                                    icon: 'folder',
                                    color: themeAccent,
                                    tooltip: 'Novo Caderno / Disciplina',
                                    onPressed: _showCreateNotebookDialog,
                                  ),
                                  const SizedBox(width: 2),
                                  Builder(
                                    builder: (btnCtx) => _buildHeaderIconButton(
                                      icon: 'plus',
                                      color: textPrimary,
                                      tooltip: 'Nova Nota',
                                      onPressed: () async {
                                        _closeActiveMenu();
                                        final noteType =
                                            await showNoteTypePickerDialog(
                                                btnCtx);
                                        if (noteType == null || !mounted) return;
                                        final note = await storage.createNote(
                                          title: noteType == NoteType.splitMedia
                                              ? 'Tela Dividida ${storage.rootNotes.length + 1}'
                                              : 'Nota ${storage.rootNotes.length + 1}',
                                          noteType: noteType,
                                        );
                                        widget.onSelectNote(note);
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Barra de Busca Recuada com Glow no Foco
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          height: 36,
                          decoration: BoxDecoration(
                            color: isLight
                                ? Colors.black.withValues(alpha: 0.045)
                                : Colors.black.withValues(alpha: 0.24),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _searchFocusNode.hasFocus
                                  ? themeAccent.withValues(alpha: 0.75)
                                  : (isLight
                                      ? Colors.black.withValues(alpha: 0.08)
                                      : Colors.white.withValues(alpha: 0.07)),
                              width: _searchFocusNode.hasFocus ? 1.2 : 0.7,
                            ),
                            boxShadow: _searchFocusNode.hasFocus
                                ? [
                                    BoxShadow(
                                      color: themeAccent.withValues(alpha: 0.16),
                                      blurRadius: 10,
                                      spreadRadius: -2,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Row(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 11, right: 8),
                                child: SvgIcon(
                                  name: 'search',
                                  size: 14,
                                  color: _searchFocusNode.hasFocus ? themeAccent : iconColor,
                                ),
                              ),
                              Expanded(
                                child: TextField(
                                  controller: _searchController,
                                  focusNode: _searchFocusNode,
                                  onChanged: (val) =>
                                      setState(() => _searchQuery = val.trim().toLowerCase()),
                                  style: TextStyle(color: textPrimary, fontSize: 12.5),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: 'Buscar cadernos ou notas...',
                                    hintStyle: TextStyle(
                                      color: textSecondary.withValues(alpha: 0.55),
                                      fontSize: 12,
                                    ),
                                    border: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                                  ),
                                ),
                              ),
                              if (_searchQuery.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(right: 5),
                                  child: MoscaroLiquidButton(
                                    width: 24,
                                    height: 24,
                                    padding: EdgeInsets.zero,
                                    isCircle: true,
                                    iconName: 'close',
                                    iconSize: 11,
                                    tooltip: 'Limpar busca',
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          height: 0.8,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.transparent,
                                (isLight ? Colors.black : Colors.white).withValues(alpha: 0.1),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Lista de Cadernos e Notas
                        Expanded(
                          child: _buildNotebooksAndNotesTree(storage),
                        ),
                        const SizedBox(height: 8),

                        // Lixeira Local (.trash/) com Alvo de Soltura DragTarget
                        _buildTrashSection(storage),
                      ],
                    ),
                  ),
                  // Reflexo especular superior sutil (Moscaro v2)
                  Positioned(
                    top: 0,
                    left: 20,
                    right: 20,
                    height: 1.0,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              Colors.white.withValues(alpha: isLight ? 0.45 : 0.18),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ).moscaroV2(
                borderRadius: MoscaroTokens.radiusPanel,
                enableBlur: MoscaroTokens.enableSidebarBlur,
                padding: EdgeInsets.zero,
              ),
            ),
          ),
        );

        final content = Positioned(
          left: leftMargin,
          top: topMargin,
          bottom: bottomMargin,
          child: ListenableBuilder(
            listenable: _slideSpring,
            child: sidebarPanel,
            builder: (context, child) {
              final double t = _slideSpring.value;
              final double dx = -(leftMargin + sidebarWidth + 60.0) * (1.0 - t);
              return Transform.translate(
                offset: Offset(dx, 0.0),
                child: child,
              );
            },
          ),
        );

        if (isMobile && widget.isOpen) {
          return Positioned.fill(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ModalBarrier(
                    dismissible: true,
                    color: Colors.black.withValues(alpha: 0.35),
                    onDismiss: () => widget.onClose?.call(),
                  ),
                ),
                content,
              ],
            ),
          );
        }

        return content;
      },
    );
  }

  Widget _buildHeaderIconButton({
    required String icon,
    required Color color,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return MoscaroLiquidButton(
      width: 28,
      height: 28,
      padding: EdgeInsets.zero,
      isCircle: true,
      iconName: icon,
      iconSize: 14.5,
      foregroundColor: color,
      accentColor: color,
      tooltip: tooltip,
      onPressed: onPressed,
    );
  }

  Widget _buildNotebooksAndNotesTree(WorkspaceStorageService storage) {
    final notebooks = List<NotebookFolder>.from(storage.notebooks)
      ..sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        final cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return _notebookSortAsc ? cmp : -cmp;
      });
    final rootNotes = storage.rootNotes;

    final filteredNotebooks = notebooks.where((nb) {
      if (_searchQuery.isEmpty) return true;
      final matchesSelf = nb.name.toLowerCase().contains(_searchQuery);
      final matchesNotes = nb.notes.any((n) => n.title.toLowerCase().contains(_searchQuery));
      return matchesSelf || matchesNotes;
    }).toList();

    final filteredRootNotes = rootNotes.where((n) {
      if (_searchQuery.isEmpty) return true;
      return n.title.toLowerCase().contains(_searchQuery);
    }).toList();

    if (filteredNotebooks.isEmpty && filteredRootNotes.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgIcon(name: 'file', size: 32, color: Colors.white.withValues(alpha: 0.2)),
            const SizedBox(height: 10),
            Text(
              _searchQuery.isNotEmpty ? 'Nenhuma nota encontrada' : 'Nenhum caderno criado',
              style: TextStyle(color: MoscaroTokens.textSecondary.withValues(alpha: 0.6), fontSize: 12),
            ),
          ],
        ),
      );
    }

    return DragTarget<NoteDocument>(
      onWillAcceptWithDetails: (details) => true,
      onAcceptWithDetails: (details) async {
        await storage.moveNoteToNotebook(details.data, null);
        setState(() {
          _isDragging = false;
          _dropHoverTargetId = null;
          _dropHoverZone = null;
        });
      },
      builder: (context, candidateData, rejectedData) {
        return MoscaroSleekScrollbar(
          controller: _treeScrollController,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: ListView(
              controller: _treeScrollController,
              primary: false,
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              children: [
                // 1. Cadernos / Disciplinas (cresce e diminui suavemente)
                AnimatedSize(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: filteredNotebooks.isEmpty
                      ? const SizedBox.shrink()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: 4, right: 2, bottom: 6),
                              child: Row(
                                children: [
                                  Text(
                                    'CADERNOS',
                                    style: TextStyle(
                                      color: MoscaroTokens.textSecondary.withValues(alpha: 0.65),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                  const Spacer(),
                                  ToolbarRecessedGroup(
                                    isHorizontal: true,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Tooltip(
                                          message: _expandedFolderIds.isEmpty
                                              ? 'Expandir todos os cadernos'
                                              : 'Recolher todos os cadernos',
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(999),
                                            hoverColor: MoscaroTokens.isLight
                                                ? Colors.black.withValues(alpha: 0.06)
                                                : Colors.white.withValues(alpha: 0.08),
                                            onTap: () {
                                              _closeActiveMenu();
                                              setState(() {
                                                if (_expandedFolderIds.isEmpty) {
                                                  void addAll(List<NotebookFolder> list) {
                                                    for (final f in list) {
                                                      _expandedFolderIds.add(f.id);
                                                      addAll(f.subFolders);
                                                    }
                                                  }
                                                  addAll(storage.notebooks);
                                                } else {
                                                  _expandedFolderIds.clear();
                                                }
                                              });
                                            },
                                            child: SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: Center(
                                                child: SvgIcon(
                                                  name: _expandedFolderIds.isEmpty
                                                      ? 'chevron_down'
                                                      : 'chevron_up',
                                                  size: 12,
                                                  color: MoscaroTokens.textSecondary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Tooltip(
                                          message: _notebookSortAsc
                                              ? 'Ordenação: A → Z'
                                              : 'Ordenação: Z → A',
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(999),
                                            hoverColor: MoscaroTokens.isLight
                                                ? Colors.black.withValues(alpha: 0.06)
                                                : Colors.white.withValues(alpha: 0.08),
                                            onTap: () {
                                              _closeActiveMenu();
                                              setState(() => _notebookSortAsc = !_notebookSortAsc);
                                            },
                                            child: SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: Center(
                                                child: SvgIcon(
                                                  name: _notebookSortAsc
                                                      ? 'chevron_down'
                                                      : 'chevron_up',
                                                  size: 12,
                                                  color: _notebookSortAsc
                                                      ? MoscaroTokens.textSecondary
                                                      : MoscaroTokens.auroraBlue,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SidebarAnimatedCollection<NotebookFolder>(
                              items: filteredNotebooks,
                              keyExtractor: (nb) => nb.id,
                              itemBuilder: (context, notebook) =>
                                  _buildNotebookItem(notebook, storage),
                            ),
                          ],
                        ),
                ),

                // 2. Notas Independentes (cresce e diminui suavemente)
                AnimatedSize(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: filteredRootNotes.isEmpty
                      ? const SizedBox.shrink()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 10),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                              child: Text(
                                'NOTAS INDEPENDENTES',
                                style: TextStyle(
                                  color: MoscaroTokens.textSecondary.withValues(alpha: 0.6),
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                            SidebarAnimatedCollection<NoteDocument>(
                              items: filteredRootNotes,
                              keyExtractor: (n) => n.id,
                              itemBuilder: (context, note) =>
                                  _buildDraggableNoteItem(note, storage, indent: 0),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNotebookItem(
    NotebookFolder notebook,
    WorkspaceStorageService storage, {
    int depth = 0,
  }) {
    final isExpanded = _expandedFolderIds.contains(notebook.id);
    final isLight = MoscaroTokens.isLight;
    final themeAccent = MoscaroTokens.auroraBlue;

    return DragTarget<NoteDocument>(
      onWillAcceptWithDetails: (details) => true,
      onAcceptWithDetails: (details) async {
        await storage.moveNoteToNotebook(details.data, notebook.name);
        setState(() {
          _isDragging = false;
          _expandedFolderIds.add(notebook.id);
          _dropHoverTargetId = null;
        });
      },
      builder: (context, candidateData, rejectedData) {
        final isHoveredByDrag = _isDragging && candidateData.isNotEmpty;

        final bool useLiquid = MoscaroGlassQuality.current != GlassQuality.minimal;
        final bool containsSelected = widget.selectedNoteId != null &&
            _notebookContainsNote(notebook, widget.selectedNoteId!);
        final bool isHighlighted = isExpanded || containsSelected || isHoveredByDrag;
        final Widget notebookRowContent = InkWell(
          onTap: () {
            _closeActiveMenu();
            setState(() {
              if (isExpanded) {
                _expandedFolderIds.remove(notebook.id);
              } else {
                _expandedFolderIds.add(notebook.id);
              }
            });
          },
          borderRadius: BorderRadius.circular(18),
          hoverColor: isHighlighted
              ? Colors.transparent
              : (isLight
                  ? Colors.black.withValues(alpha: 0.045)
                  : Colors.white.withValues(alpha: 0.055)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                AnimatedRotation(
                  turns: isExpanded ? 0.25 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: SvgIcon(
                    name: 'chevron_right',
                    size: 12,
                    color: notebook.color.withValues(alpha: 0.85),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 3,
                  height: 14,
                  decoration: BoxDecoration(
                    color: notebook.color,
                    borderRadius: BorderRadius.circular(2),
                    boxShadow: isExpanded
                        ? [
                            BoxShadow(
                              color: notebook.color.withValues(alpha: 0.45),
                              blurRadius: 6,
                            ),
                          ]
                        : null,
                  ),
                ),
                const SizedBox(width: 7),
                SvgIcon(
                  name: notebook.iconKey,
                  size: 14.5,
                  color: notebook.color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          notebook.name,
                          style: TextStyle(
                            color: MoscaroTokens.textPrimary,
                            fontSize: 12.5,
                            fontWeight: isExpanded ? FontWeight.w600 : FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (notebook.isPinned) ...[
                        const SizedBox(width: 5),
                        Tooltip(
                          message: 'Fixado no topo',
                          child: SvgIcon(
                            name: 'pin',
                            size: 10.5,
                            color: themeAccent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (notebook.notes.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: isLight
                          ? Colors.black.withValues(alpha: 0.05)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${notebook.notes.length}',
                      style: TextStyle(
                        color: MoscaroTokens.textSecondary.withValues(alpha: 0.75),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                // Botão + (Adicionar Nota ao Caderno)
                Builder(
                  builder: (btnCtx) => MoscaroLiquidButton(
                    width: 22,
                    height: 22,
                    padding: EdgeInsets.zero,
                    isCircle: true,
                    iconName: 'plus',
                    iconSize: 11.5,
                    foregroundColor: MoscaroTokens.textSecondary,
                    tooltip: 'Nova Nota neste Caderno',
                    onPressed: () async {
                      _closeActiveMenu();
                      final noteType = await showNoteTypePickerDialog(btnCtx);
                      if (noteType == null || !mounted) return;
                      final note = await storage.createNote(
                        title: noteType == NoteType.splitMedia
                            ? 'Tela Dividida ${notebook.notes.length + 1}'
                            : 'Nota ${notebook.notes.length + 1}',
                        targetFolderName: notebook.name,
                        noteType: noteType,
                      );
                      setState(() {
                        _expandedFolderIds.add(notebook.id);
                      });
                      widget.onSelectNote(note);
                    },
                  ),
                ),
                const SizedBox(width: 4),
                Builder(
                  builder: (btnCtx) => MoscaroLiquidButton(
                    width: 22,
                    height: 22,
                    padding: EdgeInsets.zero,
                    isCircle: true,
                    iconName: 'more_vertical',
                    iconSize: 12.5,
                    foregroundColor: MoscaroTokens.textSecondary.withValues(alpha: 0.8),
                    tooltip: 'Opções do Caderno',
                    onPressed: () {
                      final box = btnCtx.findRenderObject() as RenderBox?;
                      final pos = box != null
                          ? box.localToGlobal(Offset(box.size.width, 0))
                          : const Offset(340, 120);
                      _openNotebookContextMenu(
                        notebook,
                        storage,
                        pos,
                        depth: depth,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );

        final Widget notebookHeaderSurface = (isHighlighted && useLiquid)
            ? Builder(
                builder: (glassCtx) {
                  final resolved = MoscaroGlassQuality.resolveNestedLayer(
                    glassCtx,
                    MoscaroGlassPreset.activeLens(
                      tintColor: isHoveredByDrag ? themeAccent : notebook.color,
                      tintOpacity: isHoveredByDrag
                          ? (isLight ? 0.24 : 0.26)
                          : (containsSelected
                              ? (isLight ? 0.16 : 0.20)
                              : (isLight ? 0.11 : 0.13)),
                    ).copyWith(
                      thickness: 14.0,
                      fresnelStrength: 0.45,
                      rimLight: 0.38,
                      chromaticAberration: 0.0,
                    ),
                  );
                  return Container(
                    height: 36,
                    margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                    child: AdaptiveGlass(
                      useOwnLayer: resolved.useOwnLayer,
                      allowElevation: resolved.allowElevation,
                      shape: const LiquidRoundedSuperellipse(
                        borderRadius: 18.0,
                      ),
                      settings: resolved.settings,
                      quality: resolved.quality,
                      child: notebookRowContent,
                    ),
                  );
                },
              )
            : AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                height: 36,
                margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                decoration: BoxDecoration(
                  color: isHoveredByDrag
                      ? themeAccent.withValues(alpha: isLight ? 0.12 : 0.16)
                      : (containsSelected
                          ? notebook.color.withValues(alpha: isLight ? 0.12 : 0.16)
                          : (isExpanded
                              ? (isLight
                                  ? Colors.black.withValues(alpha: 0.035)
                                  : Colors.white.withValues(alpha: 0.045))
                              : Colors.transparent)),
                  borderRadius: BorderRadius.circular(18),
                  border: isHoveredByDrag
                      ? Border.all(color: themeAccent, width: 1.4)
                      : (containsSelected
                          ? Border.all(
                              color: notebook.color.withValues(alpha: 0.55),
                              width: 1.0,
                            )
                          : (notebook.isPinned
                              ? Border.all(
                                  color: themeAccent.withValues(alpha: 0.3),
                                  width: 0.8,
                                )
                              : null)),
                ),
                child: notebookRowContent,
              );

        return Container(
          margin: EdgeInsets.only(left: depth * 12.0, bottom: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cabeçalho do Caderno com Liquid Glass quando expandido ou em drag-hover
              GestureDetector(
                onSecondaryTapDown: (details) => _openNotebookContextMenu(
                  notebook,
                  storage,
                  details.globalPosition,
                  depth: depth,
                ),
                child: notebookHeaderSurface,
              ),

              // Sub-notas e subcadernos com animação de crescimento/encolhimento
              AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: !isExpanded
                    ? const SizedBox.shrink()
                    : AnimatedOpacity(
                        opacity: isExpanded ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 180),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10, top: 3, bottom: 2),
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: notebook.color.withValues(alpha: 0.25),
                                  width: 1.2,
                                ),
                              ),
                            ),
                            padding: const EdgeInsets.only(left: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (notebook.notes.isEmpty && notebook.subFolders.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                                    child: Text(
                                      'Caderno vazio. Clique no + para criar.',
                                      style: TextStyle(
                                        color: MoscaroTokens.textSecondary.withValues(alpha: 0.5),
                                        fontSize: 11,
                                      ),
                                    ),
                                  )
                                else ...[
                                  if (notebook.subFolders.isNotEmpty)
                                    SidebarAnimatedCollection<NotebookFolder>(
                                      items: notebook.subFolders,
                                      keyExtractor: (sub) => sub.id,
                                      itemBuilder: (context, sub) =>
                                          _buildNotebookItem(sub, storage, depth: depth + 1),
                                    ),
                                  if (notebook.notes.isNotEmpty)
                                    SidebarAnimatedCollection<NoteDocument>(
                                      items: notebook.notes,
                                      keyExtractor: (n) => n.id,
                                      itemBuilder: (context, note) => _buildDraggableNoteItem(
                                        note,
                                        storage,
                                        indent: 2,
                                        folderName: notebook.name,
                                        folderColor: notebook.color,
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGlassDialogShell({required Widget child, double maxWidth = 380}) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: child,
        ).moscaroV2(borderRadius: 20),
      ),
    );
  }

  void _openNotebookContextMenu(
    NotebookFolder notebook,
    WorkspaceStorageService storage,
    Offset offset, {
    int depth = 0,
  }) {
    _closeActiveMenu();
    final overlay = Overlay.of(context);
    final size = MediaQuery.of(context).size;
    final isLight = MoscaroTokens.isLight;
    final themeAccent = MoscaroTokens.auroraBlue;
    final glassTint = MoscaroTokens.glassTint;
    final blur = (MoscaroTokens.enableSidebarBlur && MoscaroTokens.blurSigma > 0)
        ? MoscaroTokens.blurSigma
        : 0.0;

    final double left = offset.dx.clamp(16.0, size.width - 230.0);
    final double top = offset.dy.clamp(24.0, size.height - 230.0);

    _activeMenuOverlay = OverlayEntry(
      builder: (ctx) {
        Widget menuContent = Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) {},
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildMenuItem(
                  icon: 'pin',
                  iconColor: themeAccent,
                  label: notebook.isPinned ? 'Desafixar do topo' : 'Fixar no topo',
                  onTap: () async {
                    _closeActiveMenu();
                    await storage.updateNotebookMeta(
                      notebook,
                      isPinned: !notebook.isPinned,
                    );
                  },
                ),
                const SizedBox(height: 2),
                _buildMenuItem(
                  icon: 'edit',
                  iconColor: themeAccent,
                  label: 'Renomear',
                  onTap: () {
                    _closeActiveMenu();
                    _showRenameNotebookDialog(notebook, storage);
                  },
                ),
                if (depth < 3) ...[
                  const SizedBox(height: 2),
                  _buildMenuItem(
                    icon: 'folder',
                    iconColor: themeAccent,
                    label: 'Novo subcaderno',
                    onTap: () {
                      _closeActiveMenu();
                      _showCreateSubNotebookDialog(notebook, storage);
                    },
                  ),
                ],
                const SizedBox(height: 2),
                _buildMenuItem(
                  icon: 'palette',
                  iconColor: themeAccent,
                  label: 'Personalizar cor e ícone',
                  onTap: () {
                    _closeActiveMenu();
                    showDialog(
                      context: context,
                      builder: (_) => NotebookCustomizationDialog(
                        notebook: notebook,
                        onSave: (color, iconKey) => storage.updateNotebookMeta(
                          notebook,
                          color: color,
                          iconKey: iconKey,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 2),
                _buildMenuItem(
                  icon: 'trash',
                  iconColor: Colors.redAccent,
                  label: 'Excluir caderno',
                  onTap: () {
                    _closeActiveMenu();
                    _confirmDeleteNotebook(notebook, storage);
                  },
                ),
              ],
            ),
          ),
        );

        Widget container = SizedBox(
          width: 210,
          child: menuContent,
        ).moscaroV2(borderRadius: 14);

        return TapRegion(
          groupId: 'note_sidebar_region',
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeActiveMenu,
                ),
              ),
              Positioned(
                left: left,
                top: top,
                child: Material(
                  color: Colors.transparent,
                  child: container,
                ),
              ),
            ],
          ),
        );
      },
    );
    overlay.insert(_activeMenuOverlay!);
  }

  void _showRenameNotebookDialog(NotebookFolder notebook, WorkspaceStorageService storage) {
    final ctrl = TextEditingController(text: notebook.name);
    final accent = MoscaroTokens.auroraBlue;
    showDialog(
      context: context,
      builder: (ctx) => _buildGlassDialogShell(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SvgIcon(name: 'edit', size: 18, color: accent),
                const SizedBox(width: 8),
                Text(
                  'Renomear Caderno',
                  style: TextStyle(
                    color: MoscaroTokens.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: ctrl,
              autofocus: true,
              style: TextStyle(color: MoscaroTokens.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Nome do caderno',
                hintStyle: TextStyle(color: MoscaroTokens.textSecondary.withValues(alpha: 0.6), fontSize: 12),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.05),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: accent, width: 1.4),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              onSubmitted: (_) async {
                await storage.renameNotebook(notebook, ctrl.text);
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Cancelar', style: TextStyle(color: MoscaroTokens.textSecondary)),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () async {
                    await storage.renameNotebook(notebook, ctrl.text);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Salvar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showCreateSubNotebookDialog(NotebookFolder parent, WorkspaceStorageService storage) {
    final ctrl = TextEditingController();
    final accent = MoscaroTokens.auroraBlue;
    showDialog(
      context: context,
      builder: (ctx) => _buildGlassDialogShell(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SvgIcon(name: 'folder', size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Novo Subcaderno em "${parent.name}"',
                    style: TextStyle(
                      color: MoscaroTokens.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: ctrl,
              autofocus: true,
              style: TextStyle(color: MoscaroTokens.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Nome do subcaderno',
                hintStyle: TextStyle(color: MoscaroTokens.textSecondary.withValues(alpha: 0.6), fontSize: 12),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.05),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: accent, width: 1.4),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              onSubmitted: (_) async {
                final name = ctrl.text.trim();
                if (name.isNotEmpty) {
                  await storage.createSubNotebook(parent, name);
                  setState(() => _expandedFolderIds.add(parent.id));
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Cancelar', style: TextStyle(color: MoscaroTokens.textSecondary)),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () async {
                    final name = ctrl.text.trim();
                    if (name.isNotEmpty) {
                      await storage.createSubNotebook(parent, name);
                      setState(() => _expandedFolderIds.add(parent.id));
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Criar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeleteNotebook(NotebookFolder notebook, WorkspaceStorageService storage) {
    showDialog(
      context: context,
      builder: (ctx) => _buildGlassDialogShell(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SvgIcon(name: 'trash', size: 18, color: Colors.redAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Excluir "${notebook.name}"?',
                    style: TextStyle(
                      color: MoscaroTokens.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'O caderno será removido e todas as suas notas serão movidas para a Lixeira.',
              style: TextStyle(color: MoscaroTokens.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Cancelar', style: TextStyle(color: MoscaroTokens.textSecondary)),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () async {
                    await storage.deleteNotebookToTrash(notebook);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Mover para Lixeira'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDraggableNoteItem(
    NoteDocument note,
    WorkspaceStorageService storage, {
    double indent = 0,
    String? folderName,
    Color? folderColor,
  }) {
    final isHoverTarget = _isDragging && _dropHoverTargetId == note.id;
    final isExpanded = _expandedNoteIds.contains(note.id);
    final hasChildren = note.children.isNotEmpty;
    final isEditing = _editingNoteId == note.id;
    final themeAccent = MoscaroTokens.auroraBlue;

    if (isEditing) {
      return _buildEditingPill(note, storage, indent: indent);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Indicador de inserção superior suave
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOutCubic,
          height: (isHoverTarget && _dropHoverZone == NoteDropZone.before) ? 3.0 : 0.0,
          margin: EdgeInsets.only(left: indent + 6, right: 6, bottom: 2),
          decoration: BoxDecoration(
            color: themeAccent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),

        // A Nota em si com DragTarget suave
        Builder(
          builder: (itemContext) => DragTarget<NoteDocument>(
            onWillAcceptWithDetails: (details) =>
                details.data.id != note.id && !_isDescendant(details.data, note.id),
            onMove: (details) {
              final renderBox = itemContext.findRenderObject() as RenderBox?;
              if (renderBox != null) {
                final localPos = renderBox.globalToLocal(details.offset);
                final height = renderBox.size.height > 0 ? renderBox.size.height : 38.0;
                final relativeY = (localPos.dy / height).clamp(0.0, 1.0);

                NoteDropZone zone = NoteDropZone.inside;
                if (relativeY < 0.25) {
                  zone = NoteDropZone.before;
                } else if (relativeY > 0.75) {
                  zone = NoteDropZone.after;
                }

                if (_dropHoverTargetId != note.id || _dropHoverZone != zone) {
                  setState(() {
                    _dropHoverTargetId = note.id;
                    _dropHoverZone = zone;
                  });
                }
              }
            },
            onLeave: (data) {
              if (_dropHoverTargetId == note.id) {
                setState(() {
                  _dropHoverTargetId = null;
                  _dropHoverZone = null;
                });
              }
            },
            onAcceptWithDetails: (details) async {
              final dragged = details.data;
              if (_dropHoverZone == NoteDropZone.inside) {
                // Tornar Subnota
                await storage.nestNoteAsSubnote(dragged, note);
                setState(() {
                  _expandedNoteIds.add(note.id);
                });
              } else {
                // Reordenar antes ou depois
                final isBefore = _dropHoverZone == NoteDropZone.before;
                await storage.reorderNote(dragged, note, isBefore, targetFolderName: folderName);
              }
              setState(() {
                _isDragging = false;
                _dropHoverTargetId = null;
                _dropHoverZone = null;
              });
            },
            builder: (context, candidateData, rejectedData) {
              final isInsideDrop = isHoverTarget && _dropHoverZone == NoteDropZone.inside;

              return LongPressDraggable<NoteDocument>(
                data: note,
                delay: const Duration(milliseconds: 160),
                hapticFeedbackOnStart: true,
                onDragStarted: () {
                  _closeActiveMenu();
                  setState(() => _isDragging = true);
                },
                onDragEnd: (_) => setState(() {
                  _isDragging = false;
                  _dropHoverTargetId = null;
                  _dropHoverZone = null;
                }),
                onDraggableCanceled: (_, __) => setState(() {
                  _isDragging = false;
                  _dropHoverTargetId = null;
                  _dropHoverZone = null;
                }),
                feedback: Material(
                  color: Colors.transparent,
                  child: SizedBox(
                    width: math.min(280.0, _calculateSidebarWidth(context) - 36),
                    child: _buildNotePill(note, storage, indent: 0, isGhost: true),
                  ),
                ),
                childWhenDragging: Opacity(
                  opacity: 0.2,
                  child: _buildNotePill(note, storage, indent: indent),
                ),
                child: _buildNotePill(
                  note,
                  storage,
                  indent: indent,
                  folderColor: folderColor,
                  isSubnoteHighlight: isInsideDrop,
                  hasChildren: hasChildren,
                  isExpanded: isExpanded,
                  onToggleExpand: () {
                    _closeActiveMenu();
                    setState(() {
                      if (isExpanded) {
                        _expandedNoteIds.remove(note.id);
                      } else {
                        _expandedNoteIds.add(note.id);
                      }
                    });
                  },
                ),
              );
            },
          ),
        ),

        // Subnotas aninhadas (árvore recursiva com animação suave)
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: (hasChildren && isExpanded)
              ? SidebarAnimatedCollection<NoteDocument>(
                  items: note.children,
                  keyExtractor: (c) => c.id,
                  itemBuilder: (context, child) => _buildDraggableNoteItem(
                    child,
                    storage,
                    indent: indent + 14,
                    folderName: folderName,
                    folderColor: folderColor,
                  ),
                )
              : const SizedBox.shrink(),
        ),

        // Indicador de inserção inferior suave
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOutCubic,
          height: (isHoverTarget && _dropHoverZone == NoteDropZone.after) ? 3.0 : 0.0,
          margin: EdgeInsets.only(left: indent + 6, right: 6, top: 2),
          decoration: BoxDecoration(
            color: themeAccent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ],
    );
  }

  Widget _buildEditingPill(NoteDocument note, WorkspaceStorageService storage, {double indent = 0}) {
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final themeAccent = MoscaroTokens.auroraBlue;
    final glassTint = MoscaroTokens.glassTint;

    return TapRegion(
      onTapOutside: (_) => _commitInlineRename(note, storage),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16.0, sigmaY: 16.0),
          child: Container(
            height: 38,
            margin: EdgeInsets.only(left: indent, bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: isLight ? Colors.white.withValues(alpha: 0.92) : glassTint,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: themeAccent.withValues(alpha: 0.8), width: 1.2),
            ),
            child: Row(
              children: [
                SvgIcon(name: 'file', size: 14, color: themeAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _inlineRenameController,
                    focusNode: _inlineRenameFocusNode,
                    autofocus: true,
                    style: TextStyle(color: textPrimary, fontSize: 12.5, fontWeight: FontWeight.bold),
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      border: InputBorder.none,
                    ),
                    onSubmitted: (_) => _commitInlineRename(note, storage),
                  ),
                ),
                IconButton(
                  icon: SvgIcon(name: 'check', size: 15, color: themeAccent),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                  tooltip: 'Salvar Nome',
                  onPressed: () => _commitInlineRename(note, storage),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotePill(
    NoteDocument note,
    WorkspaceStorageService storage, {
    double indent = 0,
    Color? folderColor,
    bool isGhost = false,
    bool isSubnoteHighlight = false,
    bool hasChildren = false,
    bool isExpanded = false,
    VoidCallback? onToggleExpand,
  }) {
    final isLight = MoscaroTokens.isLight;
    final themeAccent = MoscaroTokens.auroraBlue;
    final Color noteAccent = folderColor != null
        ? Color.lerp(folderColor, Colors.white, isLight ? 0.25 : 0.45)!
        : themeAccent;
    final isSelected = widget.selectedNoteId != null && widget.selectedNoteId == note.id;
    final bool useLiquid = MoscaroGlassQuality.current != GlassQuality.minimal;

    final Color textColor = (isSelected || isGhost)
        ? (isLight ? Colors.black : Colors.white)
        : MoscaroTokens.textPrimary;

    final FontWeight fontWeight = (isSelected || isGhost) ? FontWeight.w600 : FontWeight.w400;
    final Color iconColor = (isSelected || isGhost)
        ? noteAccent
        : MoscaroTokens.textSecondary.withValues(alpha: 0.72);

    final Widget noteInteractiveRow = GestureDetector(
      onSecondaryTapUp: (details) {
        _showMoscaroRightOverlayMenu(
          context,
          note,
          WorkspaceStorageService.instance,
          anchorDy: details.globalPosition.dy,
        );
      },
      child: InkWell(
        onTap: () {
          _closeActiveMenu();
          if (_isSelectionMode) {
            setState(() {
              if (_selectedNoteIds.contains(note.id)) {
                _selectedNoteIds.remove(note.id);
              } else {
                _selectedNoteIds.add(note.id);
              }
            });
            return;
          }
          final now = DateTime.now();
          final isDoubleTap = _lastNoteTapId == note.id &&
              _lastNoteTapAt != null &&
              now.difference(_lastNoteTapAt!).inMilliseconds < 320;
          if (isDoubleTap) {
            _lastNoteTapId = null;
            _lastNoteTapAt = null;
            _startInlineRename(note);
            return;
          }
          _lastNoteTapId = note.id;
          _lastNoteTapAt = now;
          widget.onSelectNote(note);
        },
        borderRadius: BorderRadius.circular(14),
        hoverColor: isSelected
            ? Colors.transparent
            : (isLight
                ? Colors.black.withValues(alpha: 0.045)
                : Colors.white.withValues(alpha: 0.055)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              if (_isSelectionMode)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: _selectedNoteIds.contains(note.id)
                          ? themeAccent
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _selectedNoteIds.contains(note.id)
                            ? themeAccent
                            : MoscaroTokens.iconInactive,
                        width: 1.4,
                      ),
                    ),
                    child: _selectedNoteIds.contains(note.id)
                        ? const Center(
                            child: SvgIcon(
                              name: 'check',
                              size: 11,
                              color: Colors.black,
                            ),
                          )
                        : null,
                  ),
                ),
              if (hasChildren)
                InkWell(
                  onTap: onToggleExpand,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: AnimatedRotation(
                      turns: isExpanded ? 0.25 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: SvgIcon(
                        name: 'chevron_right',
                        size: 12,
                        color: isSelected ? noteAccent : MoscaroTokens.auroraBlue,
                      ),
                    ),
                  ),
                )
              else
                SvgIcon(name: 'file', size: 13.5, color: iconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  note.title,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 12.5,
                    fontWeight: fontWeight,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Gatilho do Menu Moscaro à Direita da Sidebar
              _buildMoscaroMenuTrigger(note, storage),
            ],
          ),
        ),
      ),
    );

    final Widget pillContainer = (isSelected && !isGhost && useLiquid)
        ? Container(
            height: 36,
            margin: EdgeInsets.only(left: indent + 2, right: 2, top: 2, bottom: 2),
            child: Builder(
              builder: (glassCtx) {
                final resolved = MoscaroGlassQuality.resolveNestedLayer(
                  glassCtx,
                  MoscaroGlassPreset.activeLens(
                    tintColor: noteAccent,
                    tintOpacity: isLight ? 0.22 : 0.26,
                  ).copyWith(
                    thickness: 14.0,
                    fresnelStrength: 0.45,
                    rimLight: 0.38,
                    chromaticAberration: 0.0,
                  ),
                );
                return AdaptiveGlass(
                  useOwnLayer: resolved.useOwnLayer,
                  allowElevation: resolved.allowElevation,
                  shape: const LiquidRoundedSuperellipse(
                    borderRadius: 18.0,
                  ),
                  settings: resolved.settings,
                  quality: resolved.quality,
                  child: noteInteractiveRow,
                );
              },
            ),
          )
        : AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            height: 36,
            margin: isGhost ? EdgeInsets.zero : EdgeInsets.only(left: indent + 2, right: 2, top: 2, bottom: 2),
            decoration: BoxDecoration(
              color: isGhost
                  ? Color.alphaBlend(
                      themeAccent.withValues(alpha: isLight ? 0.14 : 0.18),
                      MoscaroTokens.glassTint.withValues(alpha: isLight ? 0.88 : 0.78),
                    )
                  : (isSubnoteHighlight
                      ? themeAccent.withValues(alpha: isLight ? 0.12 : 0.16)
                      : (isSelected
                          ? themeAccent.withValues(alpha: isLight ? 0.14 : 0.18)
                          : Colors.transparent)),
              borderRadius: BorderRadius.circular(14),
              border: (isGhost || isSubnoteHighlight || isSelected)
                  ? Border.all(
                      color: themeAccent.withValues(alpha: isGhost ? 0.85 : 0.75),
                      width: 1.2,
                    )
                  : null,
              boxShadow: isGhost
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                      BoxShadow(
                        color: themeAccent.withValues(alpha: 0.25),
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
            child: noteInteractiveRow,
          );

    if (isGhost) {
      final blur = (MoscaroTokens.enableSidebarBlur && MoscaroTokens.blurSigma > 0)
          ? MoscaroTokens.blurSigma
          : 0.0;
      if (blur > 0) {
        return pillContainer.moscaroV2(
          borderRadius: 10,
          enableBlur: true,
          padding: EdgeInsets.zero,
        );
      }
    }

    return pillContainer;
  }

  Widget _buildMoscaroMenuTrigger(NoteDocument note, WorkspaceStorageService storage) {
    return Builder(
      builder: (btnContext) {
        return IconButton(
          icon: SvgIcon(name: 'more_vertical', size: 16, color: MoscaroTokens.iconInactive),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          tooltip: 'Opções da Nota',
          onPressed: () {
            _showMoscaroRightOverlayMenu(btnContext, note, storage);
          },
        );
      },
    );
  }

  void _showMoscaroRightOverlayMenu(
    BuildContext btnContext,
    NoteDocument note,
    WorkspaceStorageService storage, {
    double? anchorDy,
  }) {
    _closeActiveMenu();

    final RenderBox renderBox = btnContext.findRenderObject() as RenderBox;
    final offset = renderBox.localToGlobal(Offset.zero);
    final size = MediaQuery.of(context).size;
    final isLight = MoscaroTokens.isLight;
    final themeAccent = MoscaroTokens.auroraBlue;
    final glassTint = MoscaroTokens.glassTint;
    final blur = (MoscaroTokens.enableSidebarBlur && MoscaroTokens.blurSigma > 0)
        ? MoscaroTokens.blurSigma
        : 0.0;

    // Posicionar à direita da sidebar (Sidebar 340px + 24px margem + 8px gap = 372px)
    final double left = 372.0;
    final double top = (anchorDy ?? offset.dy).clamp(24.0, size.height - 180.0);

    _activeMenuOverlay = OverlayEntry(
      builder: (ctx) {
        Widget content = Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) {},
          child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Abrir no Navegador
              _buildMenuItem(
                icon: 'globe',
                iconColor: themeAccent,
                label: 'Abrir no Navegador',
                onTap: () {
                  _closeActiveMenu();
                  storage.openInBrowser(note);
                },
              ),
              const SizedBox(height: 2),
              // 2. Renomear
              _buildMenuItem(
                icon: 'edit',
                iconColor: themeAccent,
                label: 'Renomear',
                onTap: () {
                  _closeActiveMenu();
                  _startInlineRename(note);
                },
              ),
              const SizedBox(height: 2),
              _buildMenuItem(
                icon: 'check_square',
                iconColor: themeAccent,
                label: 'Selecionar Várias',
                onTap: () {
                  _closeActiveMenu();
                  setState(() {
                    _isSelectionMode = true;
                    _selectedNoteIds.add(note.id);
                  });
                },
              ),
              if (storage.findParentNote(note.id) != null) ...[
                const SizedBox(height: 2),
                _buildMenuItem(
                  icon: 'file',
                  iconColor: themeAccent,
                  label: 'Promover a Nota Principal',
                  onTap: () async {
                    _closeActiveMenu();
                    await storage.promoteSubnote(note);
                  },
                ),
              ],
              const SizedBox(height: 2),
              Divider(
                height: 8,
                thickness: 0.8,
                color: isLight ? Colors.black12 : Colors.white12,
              ),
              const SizedBox(height: 2),
              // 3. Mover para Lixeira
              _buildMenuItem(
                icon: 'trash',
                iconColor: const Color(0xFFFF007A),
                label: 'Mover para Lixeira',
                labelColor: const Color(0xFFFF007A),
                onTap: () {
                  _closeActiveMenu();
                  if (_selectedNoteIds.isNotEmpty) {
                    final idsToDelete = {..._selectedNoteIds, note.id};
                    final docsToDelete = storage.allNotes
                        .where((n) => idsToDelete.contains(n.id))
                        .toList();
                    setState(() {
                      _selectedNoteIds.clear();
                    });
                    if (docsToDelete.isNotEmpty) {
                      widget.onNotesDeleted?.call(
                        docsToDelete.map((d) => d.id).toList(),
                      );
                      storage.moveMultipleToTrash(docsToDelete);
                    } else {
                      widget.onNotesDeleted?.call([note.id]);
                      storage.moveToTrash(note);
                    }
                  } else {
                    widget.onNotesDeleted?.call([note.id]);
                    storage.moveToTrash(note);
                  }
                },
              ),
            ],
          ),
        ),
        );

        return TapRegion(
          groupId: 'note_sidebar_region',
          child: Stack(
            children: [
            // Barreira Invisível para fechar ao clicar em qualquer lugar fora (Sem piscar em branco)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closeActiveMenu,
              ),
            ),
            Positioned(
              left: left,
              top: top,
              child: Material(
                color: Colors.transparent,
                child: SizedBox(
                  width: 195,
                  child: content,
                ).moscaroV2(borderRadius: 14),
              ),
            ),
          ],
          ),
        );
      },
    );

    Overlay.of(context).insert(_activeMenuOverlay!);
  }

  Widget _buildMenuItem({
    required String icon,
    required Color iconColor,
    required String label,
    Color? labelColor,
    required VoidCallback onTap,
  }) {
    final textPrimary = labelColor ?? MoscaroTokens.textPrimary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      hoverColor: MoscaroTokens.auroraBlue.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            SvgIcon(name: icon, size: 15, color: iconColor),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrashSection(WorkspaceStorageService storage) {
    final isExpanded = _isTrashExpanded;
    final trashCount = storage.trashNotes.length;

    return DragTarget<NoteDocument>(
      onWillAcceptWithDetails: (details) => true,
      onAcceptWithDetails: (details) async {
        await storage.moveToTrash(details.data);
        setState(() {
          _isDragging = false;
          _isTrashHovered = false;
        });
      },
      builder: (context, candidateData, rejectedData) {
        final isHovered = (_isDragging && candidateData.isNotEmpty) || _isTrashHovered;
        final isLight = MoscaroTokens.isLight;
        final bool useLiquid = MoscaroGlassQuality.current != GlassQuality.minimal;
        const trashAccent = Color(0xFFFF007A);

        final Widget trashBody = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () {
                _closeActiveMenu();
                setState(() => _isTrashExpanded = !_isTrashExpanded);
              },
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: isExpanded ? 0.25 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: SvgIcon(
                        name: 'chevron_right',
                        size: 12.5,
                        color: MoscaroTokens.textSecondary.withValues(alpha: 0.75),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const SvgIcon(name: 'trash', size: 14.5, color: trashAccent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isHovered ? 'Soltar para apagar' : 'Lixeira ($trashCount)',
                        style: TextStyle(
                          color: isHovered ? trashAccent : MoscaroTokens.textSecondary,
                          fontSize: 12,
                          fontWeight: isHovered ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (trashCount > 0 && !isHovered)
                      MoscaroLiquidButton(
                        height: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        label: 'Esvaziar',
                        fontSize: 11,
                        accentColor: trashAccent,
                        foregroundColor: trashAccent,
                        onPressed: () => storage.emptyTrash(),
                      ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: !isExpanded
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: storage.trashNotes.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Text(
                                  'Lixeira vazia',
                                  style: TextStyle(
                                    color: MoscaroTokens.textSecondary.withValues(alpha: 0.5),
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            )
                          : SidebarAnimatedCollection<NoteDocument>(
                              items: storage.trashNotes,
                              keyExtractor: (n) => n.filePath ?? n.id,
                              itemBuilder: (context, trashNote) => Container(
                                margin: const EdgeInsets.only(bottom: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  color: isLight
                                      ? Colors.black.withValues(alpha: 0.035)
                                      : Colors.white.withValues(alpha: 0.04),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    SvgIcon(
                                      name: 'file',
                                      size: 13,
                                      color: MoscaroTokens.textSecondary.withValues(alpha: 0.6),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        trashNote.title,
                                        style: TextStyle(
                                          color: MoscaroTokens.textSecondary,
                                          fontSize: 11.5,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    MoscaroLiquidButton(
                                      width: 24,
                                      height: 24,
                                      padding: EdgeInsets.zero,
                                      isCircle: true,
                                      iconName: 'restore',
                                      iconSize: 13,
                                      accentColor: MoscaroTokens.auroraBlue,
                                      foregroundColor: MoscaroTokens.auroraBlue,
                                      tooltip: 'Restaurar Nota',
                                      onPressed: () => storage.restoreFromTrash(trashNote),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
            ),
          ],
        );

        if (useLiquid) {
          return Builder(
            builder: (glassCtx) {
              final LiquidGlassSettings targetSettings = (isHovered || isExpanded)
                  ? MoscaroGlassPreset.activeLens(
                      tintColor: trashAccent,
                      tintOpacity: isHovered
                          ? (isLight ? 0.24 : 0.28)
                          : (isLight ? 0.14 : 0.16),
                    )
                  : MoscaroGlassPreset.buttonSurface(
                      tintColor: null,
                      isHovered: false,
                    );
              final resolved = MoscaroGlassQuality.resolveNestedLayer(
                glassCtx,
                targetSettings,
              );
              return AdaptiveGlass(
                useOwnLayer: resolved.useOwnLayer,
                allowElevation: resolved.allowElevation,
                shape: const LiquidRoundedSuperellipse(borderRadius: 14),
                settings: resolved.settings,
                quality: resolved.quality,
                child: trashBody,
              );
            },
          );
        }

        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: isHovered
                ? trashAccent.withValues(alpha: 0.15)
                : (isLight
                    ? Colors.black.withValues(alpha: 0.045)
                    : Colors.black.withValues(alpha: 0.22)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isHovered
                  ? trashAccent
                  : (isLight
                      ? Colors.black.withValues(alpha: 0.07)
                      : Colors.white.withValues(alpha: 0.065)),
              width: isHovered ? 1.4 : 0.7,
            ),
            boxShadow: isHovered
                ? [
                    BoxShadow(
                      color: trashAccent.withValues(alpha: 0.24),
                      blurRadius: 12,
                      spreadRadius: -2,
                    ),
                  ]
                : null,
          ),
          child: trashBody,
        );
      },
    );
  }

  void _showCreateNotebookDialog() {
    _closeActiveMenu();
    final controller = TextEditingController();
    Color selectedColor = MoscaroTokens.auroraBlue;
    String selectedIcon = 'book';

    final colors = [
      const Color(0xFF00E1FF),
      const Color(0xFFFF007A),
      const Color(0xFFA855F7),
      const Color(0xFF10B981),
      const Color(0xFFF59E0B),
    ];

    final icons = ['book', 'atom', 'code', 'circuit', 'math'];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => _buildGlassDialogShell(
          maxWidth: 420,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SvgIcon(name: 'folder', size: 22, color: MoscaroTokens.auroraBlue),
                    const SizedBox(width: 10),
                    const Text('Novo Caderno / Disciplina', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Ex: Cálculo III, Física, Algoritmos...',
                    hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: MoscaroTokens.auroraBlue, width: 1.4),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 18),
                // Seletor de Cores
                const Text('Cor de Destaque:', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Row(
                  children: colors.map((c) {
                    final isSel = selectedColor == c;
                    return GestureDetector(
                      onTap: () => setDialogState(() => selectedColor = c),
                      child: Container(
                        margin: const EdgeInsets.only(right: 12),
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: isSel ? Border.all(color: Colors.white, width: 2.5) : null,
                          boxShadow: isSel ? [BoxShadow(color: c.withValues(alpha: 0.6), blurRadius: 10, spreadRadius: 1)] : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                // Seletor de Ícone
                const Text('Ícone Temático:', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Row(
                  children: icons.map((ic) {
                    final isSel = selectedIcon == ic;
                    return GestureDetector(
                      onTap: () => setDialogState(() => selectedIcon = ic),
                      child: Container(
                        margin: const EdgeInsets.only(right: 10),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: isSel ? selectedColor : Colors.white12),
                        ),
                        child: SvgIcon(name: ic, size: 20, color: isSel ? selectedColor : Colors.white70),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Cancelar', style: TextStyle(color: Colors.white54, fontWeight: FontWeight.w500)),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: () async {
                        final name = controller.text.trim();
                        if (name.isNotEmpty) {
                          await WorkspaceStorageService.instance.createNotebook(
                            name,
                            color: selectedColor,
                            iconKey: selectedIcon,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: MoscaroTokens.auroraBlue,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 6,
                        shadowColor: MoscaroTokens.auroraBlue.withValues(alpha: 0.5),
                      ),
                      child: const Text('Criar Caderno', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
  }
}
