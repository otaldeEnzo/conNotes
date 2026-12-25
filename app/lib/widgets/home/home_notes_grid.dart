import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../services/workspace_storage_service.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_glass_popup_menu.dart';
import '../moscaro_liquid_button.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../note_models.dart';
import '../note_type_picker_dialog.dart';
import '../svg_icon.dart';
import 'home_bulk_action_bar.dart';
import 'home_empty_state.dart';
import 'home_glass_morph_layout.dart';
import 'home_note_preview_pane.dart';
import 'home_notebook_section_header.dart';
import 'home_notebooks_carousel.dart';
import 'home_notes_search_box.dart';
import 'home_stream_note_row.dart';
import 'home_stream_pills_bar.dart';
import 'home_trash_note_row.dart';

/// Seção principal da Biblioteca de Notas da Página Inicial (Stream + Pills em Liquid Glass).
/// Lista apenas as notas por padrão; ao selecionar uma, a cápsula se divide em um morph suave
/// revelando o painel de prévia com metadados e ações.
class HomeNotesGrid extends StatefulWidget {
  final String searchQuery;
  final TextEditingController? searchController;
  final FocusNode? searchFocusNode;
  final ValueChanged<String>? onSearchChanged;
  final ValueChanged<NoteDocument> onNoteSelected;
  final VoidCallback onCreateNotePressed;
  final VoidCallback? onCreateSplitMediaNotePressed;

  const HomeNotesGrid({
    super.key,
    this.searchQuery = '',
    this.searchController,
    this.searchFocusNode,
    this.onSearchChanged,
    required this.onNoteSelected,
    required this.onCreateNotePressed,
    this.onCreateSplitMediaNotePressed,
  });

  @override
  State<HomeNotesGrid> createState() => _HomeNotesGridState();
}

class _HomeNotesGridState extends State<HomeNotesGrid> with SingleTickerProviderStateMixin {
  String? _selectedNotebookId;
  String? _selectedNoteId;
  int _slideDirection = 1;
  int _notebookSlideDirection = 1;
  late AnimationController _morphController;
  final FocusNode _listFocusNode = FocusNode();
  final ScrollController _listScrollController = ScrollController();
  final Set<String> _collapsedSectionIds = <String>{};
  final Set<String> _selectedNoteIds = <String>{};
  final Set<String> _selectedNotebookIds = <String>{};
  String? _lastBulkAnchorNoteId;
  String? _hoveredDropSectionId;

  bool get _isBulkMode =>
      _selectedNoteIds.isNotEmpty || _selectedNotebookIds.isNotEmpty;

  static const String _favoritesSectionId = '__favorites__';
  static const String _independentSectionId = '__independent__';

  @override
  void initState() {
    super.initState();
    _morphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
      reverseDuration: const Duration(milliseconds: 150),
    );
  }

  @override
  void dispose() {
    _morphController.dispose();
    _listFocusNode.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  List<NoteDocument> _applySearchAndSort(List<NoteDocument> notes) {
    final query = widget.searchQuery.trim().toLowerCase();
    final filtered = query.isEmpty
        ? List<NoteDocument>.from(notes)
        : notes.where((note) {
            final matchTitle = note.title.toLowerCase().contains(query);
            final matchTags = note.tags.any((t) => t.toLowerCase().contains(query));
            return matchTitle || matchTags;
          }).toList();
    filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return filtered;
  }

  List<NotebookFolder> _sortedNotebooks(List<NotebookFolder> notebooks) {
    final sorted = List<NotebookFolder>.from(notebooks);
    sorted.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return sorted;
  }

  List<NoteDocument> _filterNotes(List<NoteDocument> allNotes) {
    if (_selectedNotebookId == HomeStreamPillsBar.trashFilterId) {
      return _applySearchAndSort(WorkspaceStorageService.instance.trashNotes);
    }
    List<NoteDocument> baseNotes = allNotes;
    if (_selectedNotebookId == HomeStreamPillsBar.independentFilterId) {
      baseNotes = WorkspaceStorageService.instance.rootNotes;
    } else if (_selectedNotebookId != null) {
      final notebooks = WorkspaceStorageService.instance.notebooks;
      final target = notebooks.cast<NotebookFolder?>().firstWhere(
        (nb) => nb?.id == _selectedNotebookId,
        orElse: () => null,
      );
      if (target != null) {
        baseNotes = target.notes;
      }
    }
    return _applySearchAndSort(baseNotes);
  }

  void _showCreateNoteMenu(BuildContext anchorContext) {
    showNoteTypePickerMenu(
      anchorContext,
      onSelected: (selectedType) {
        if (!mounted) return;
        switch (selectedType) {
          case NoteType.splitMedia:
            (widget.onCreateSplitMediaNotePressed ??
                widget.onCreateNotePressed)();
            break;
          case NoteType.canvas:
          case NoteType.text:
          case NoteType.pdf:
          case NoteType.code:
          case NoteType.simulation:
            widget.onCreateNotePressed();
            break;
        }
      },
    );
  }

  void _toggleSection(String sectionId) {
    setState(() {
      if (_collapsedSectionIds.contains(sectionId)) {
        _collapsedSectionIds.remove(sectionId);
      } else {
        _collapsedSectionIds.add(sectionId);
      }
    });
  }

  void _toggleCollapseAll(List<String> sectionIds) {
    if (sectionIds.isEmpty) return;
    final allCollapsed = sectionIds.every(_collapsedSectionIds.contains);
    setState(() {
      if (allCollapsed) {
        _collapsedSectionIds.removeAll(sectionIds);
      } else {
        _collapsedSectionIds.addAll(sectionIds);
      }
    });
  }

  Future<void> _createNoteInNotebook(String notebookName) async {
    final doc = await WorkspaceStorageService.instance.createNote(
      title: 'Nova Nota',
      targetFolderName: notebookName,
    );
    if (mounted) {
      widget.onNoteSelected(doc);
    }
  }

  void _selectNote(NoteDocument note, List<NoteDocument> filteredNotes) {
    final prevIndex = _selectedNoteId == null
        ? -1
        : filteredNotes.indexWhere((n) => n.id == _selectedNoteId);
    final nextIndex = filteredNotes.indexWhere((n) => n.id == note.id);

    setState(() {
      if (prevIndex != -1 && nextIndex != -1 && nextIndex != prevIndex) {
        _slideDirection = nextIndex > prevIndex ? 1 : -1;
      } else {
        _slideDirection = 1;
      }
      _selectedNoteId = note.id;
    });
    _morphController.forward();

    // Carrega os traços e blocos sob demanda apenas se ainda não estiverem em memória
    if (!note.isContentLoaded) {
      WorkspaceStorageService.instance.ensureNoteLoaded(note).then((_) {
        if (mounted && _selectedNoteId == note.id) {
          setState(() {});
        }
      });
    }
  }

  void _closePreview() {
    _morphController.reverse().whenComplete(() {
      if (mounted && _morphController.value == 0.0) {
        setState(() => _selectedNoteId = null);
      }
    });
  }

  void _moveSelection(int delta, List<NoteDocument> filteredNotes) {
    if (filteredNotes.isEmpty) return;
    final currentIdx = filteredNotes.indexWhere((n) => n.id == _selectedNoteId);
    final nextIdx = currentIdx == -1
        ? 0
        : (currentIdx + delta).clamp(0, filteredNotes.length - 1);
    _selectNote(filteredNotes[nextIdx], filteredNotes);
  }

  void _onFavoriteToggle(NoteDocument note) {
    note.isFavorite = !note.isFavorite;
    WorkspaceStorageService.instance.saveNoteNow(note);
    setState(() {});
  }

  void _onDeleteNote(NoteDocument note) {
    if (_selectedNoteId == note.id) {
      _closePreview();
    }
    WorkspaceStorageService.instance.moveToTrash(note);
  }

  void _onDuplicateNote(NoteDocument note) async {
    final copy = NoteDocument(
      id: 'note_${DateTime.now().millisecondsSinceEpoch}',
      title: '${note.title} (Cópia)',
      tags: List.from(note.tags),
      strokes: List.from(note.strokes),
      cards: List.from(note.cards),
    );
    await WorkspaceStorageService.instance.saveNoteNow(copy);
    await WorkspaceStorageService.instance.scanWorkspace();
    WorkspaceStorageService.instance.notifyNotesListChanged();
  }

  void _onRenameNote(NoteDocument note) {
    _showRenameGlassDialog(
      title: 'Renomear Nota',
      initialValue: note.title,
      hintText: 'Novo título...',
      onSubmit: (newTitle) {
        note.title = newTitle;
        note.updatedAt = DateTime.now();
        WorkspaceStorageService.instance.saveNoteNow(note);
        setState(() {});
      },
    );
  }

  void _onRenameNotebook(NotebookFolder notebook) {
    _showRenameGlassDialog(
      title: 'Renomear Caderno',
      initialValue: notebook.name,
      hintText: 'Novo nome...',
      onSubmit: (newName) {
        WorkspaceStorageService.instance.renameNotebook(notebook, newName);
      },
    );
  }

  void _showRenameGlassDialog({
    required String title,
    required String initialValue,
    required String hintText,
    required ValueChanged<String> onSubmit,
  }) {
    final textController = TextEditingController(text: initialValue);
    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final accent = activeTheme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final isBlurEnabled = activeTheme.enableModalsBlur;
    final effectiveBlur = isBlurEnabled ? activeTheme.blurSigma : 0.0;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'RenameGlassDialog',
      barrierColor: Colors.black.withValues(alpha: 0.36),
      transitionDuration: const Duration(milliseconds: 140),
      transitionBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        );
      },
      pageBuilder: (dialogContext, _, _) {
        void submit() {
          final val = textController.text.trim();
          if (val.isNotEmpty) {
            onSubmit(val);
          }
          Navigator.of(dialogContext).pop();
        }

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        SvgIcon(name: 'pen', size: 15, color: accent),
                        const SizedBox(width: 8),
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: MoscaroTokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isLight
                            ? Colors.black.withValues(alpha: 0.04)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.4),
                          width: 1.0,
                        ),
                      ),
                      child: TextField(
                        controller: textController,
                        autofocus: true,
                        onSubmitted: (_) => submit(),
                        style: TextStyle(
                          fontSize: 13.5,
                          color: MoscaroTokens.textPrimary,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          hintText: hintText,
                          hintStyle: TextStyle(
                            color: MoscaroTokens.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        MoscaroLiquidButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          label: 'Cancelar',
                          height: 34,
                          borderRadius: 17,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          useOwnLayer: true,
                        ),
                        const SizedBox(width: 10),
                        MoscaroLiquidButton(
                          onPressed: submit,
                          label: 'Salvar',
                          isPrimary: true,
                          height: 34,
                          borderRadius: 17,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          useOwnLayer: true,
                        ),
                      ],
                    ),
                  ],
                ).moscaroV2(
                  borderRadius: 22,
                  blurSigma: effectiveBlur,
                  enableBlur: isBlurEnabled && effectiveBlur > 0,
                  backgroundColor: MoscaroTokens.glassTint,
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                  borderColor: isLight
                      ? MoscaroTokens.borderSubtle
                      : accent.withValues(alpha: 0.28),
                  borderWidth: 1.0,
                ),
              ),
            ),
          ),
        );
      },
    ).whenComplete(textController.dispose);
  }

  void _clearBulkSelection() {
    if (!_isBulkMode) return;
    setState(() {
      _selectedNoteIds.clear();
      _selectedNotebookIds.clear();
      _lastBulkAnchorNoteId = null;
    });
  }

  void _toggleBulkNote(NoteDocument note) {
    _listFocusNode.requestFocus();
    setState(() {
      if (_selectedNoteIds.contains(note.id)) {
        _selectedNoteIds.remove(note.id);
      } else {
        _selectedNoteIds.add(note.id);
      }
      _lastBulkAnchorNoteId = note.id;
    });
  }

  void _selectBulkRange(NoteDocument target, List<NoteDocument> orderedNotes) {
    _listFocusNode.requestFocus();
    final anchorId = _lastBulkAnchorNoteId;
    if (anchorId == null) {
      _toggleBulkNote(target);
      return;
    }
    final anchorIdx = orderedNotes.indexWhere((n) => n.id == anchorId);
    final targetIdx = orderedNotes.indexWhere((n) => n.id == target.id);
    if (anchorIdx == -1 || targetIdx == -1) {
      _toggleBulkNote(target);
      return;
    }
    final start = anchorIdx < targetIdx ? anchorIdx : targetIdx;
    final end = anchorIdx < targetIdx ? targetIdx : anchorIdx;
    setState(() {
      for (var i = start; i <= end; i++) {
        _selectedNoteIds.add(orderedNotes[i].id);
      }
      _lastBulkAnchorNoteId = target.id;
    });
  }

  void _toggleBulkNotebook(NotebookFolder nb) {
    _listFocusNode.requestFocus();
    setState(() {
      if (_selectedNotebookIds.contains(nb.id)) {
        _selectedNotebookIds.remove(nb.id);
      } else {
        _selectedNotebookIds.add(nb.id);
      }
    });
  }

  Future<void> _moveDraggedNotesToNotebook(
    NoteDocument dragged,
    String? targetFolderName,
  ) async {
    final allNotes = WorkspaceStorageService.instance.allNotes;
    final toMove = (_selectedNoteIds.contains(dragged.id) &&
            _selectedNoteIds.length > 1)
        ? allNotes.where((n) => _selectedNoteIds.contains(n.id)).toList()
        : <NoteDocument>[dragged];

    for (final note in toMove) {
      await WorkspaceStorageService.instance.moveNoteToNotebook(
        note,
        targetFolderName,
      );
    }
    if (mounted && _selectedNoteIds.contains(dragged.id)) {
      _clearBulkSelection();
    }
  }

  Future<void> _moveDraggedNotesToTrash(NoteDocument dragged) async {
    final allNotes = WorkspaceStorageService.instance.allNotes;
    final toTrash = (_selectedNoteIds.contains(dragged.id) &&
            _selectedNoteIds.length > 1)
        ? allNotes.where((n) => _selectedNoteIds.contains(n.id)).toList()
        : <NoteDocument>[dragged];

    for (final note in toTrash) {
      await WorkspaceStorageService.instance.moveToTrash(note);
      if (_selectedNoteId == note.id) {
        _closePreview();
      }
    }
    if (mounted && _selectedNoteIds.contains(dragged.id)) {
      _clearBulkSelection();
    }
  }

  void _showConfirmGlassDialog({
    required String title,
    required String message,
    required String confirmLabel,
    required VoidCallback onConfirm,
    Color? accentColor,
  }) {
    final isLight = MoscaroTokens.isLight;
    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final isBlurEnabled = activeTheme.enableModalsBlur;
    final effectiveBlur = isBlurEnabled ? activeTheme.blurSigma : 0.0;
    final effectiveAccent = accentColor ?? const Color(0xFFEF4444);

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'ConfirmGlassDialog',
      barrierColor: Colors.black.withValues(alpha: 0.36),
      transitionDuration: const Duration(milliseconds: 140),
      transitionBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        );
      },
      pageBuilder: (dialogContext, _, _) {
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: effectiveAccent.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: effectiveAccent.withValues(alpha: 0.42),
                              width: 0.9,
                            ),
                          ),
                          child: Center(
                            child: SvgIcon(
                              name: 'trash',
                              size: 15,
                              color: effectiveAccent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: MoscaroTokens.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      message,
                      style: TextStyle(
                        fontSize: 13.2,
                        height: 1.45,
                        color: MoscaroTokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        MoscaroLiquidButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          label: 'Cancelar',
                          height: 34,
                          borderRadius: 17,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          useOwnLayer: true,
                        ),
                        const SizedBox(width: 10),
                        MoscaroLiquidButton(
                          onPressed: () {
                            Navigator.of(dialogContext).pop();
                            onConfirm();
                          },
                          iconName: 'trash',
                          label: confirmLabel,
                          height: 34,
                          borderRadius: 17,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          accentColor: effectiveAccent,
                          foregroundColor: effectiveAccent,
                          isSelected: true,
                          useOwnLayer: true,
                        ),
                      ],
                    ),
                  ],
                ).moscaroV2(
                  borderRadius: 22,
                  blurSigma: effectiveBlur,
                  enableBlur: isBlurEnabled && effectiveBlur > 0,
                  backgroundColor: MoscaroTokens.glassTint,
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                  borderColor: isLight
                      ? MoscaroTokens.borderSubtle
                      : effectiveAccent.withValues(alpha: 0.28),
                  borderWidth: 1.0,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _confirmEmptyTrash() {
    final count = WorkspaceStorageService.instance.trashNotes.length;
    if (count == 0) return;

    _showConfirmGlassDialog(
      title: 'Esvaziar lixeira?',
      message:
          '$count nota${count == 1 ? '' : 's'} será${count == 1 ? '' : 'o'} removida${count == 1 ? '' : 's'} permanentemente. Essa ação não pode ser desfeita.',
      confirmLabel: 'Esvaziar',
      onConfirm: () {
        _clearBulkSelection();
        WorkspaceStorageService.instance.emptyTrash();
      },
    );
  }

  void _confirmDeleteTrashNotes(List<NoteDocument> notesToDelete) {
    if (notesToDelete.isEmpty) return;
    final count = notesToDelete.length;

    _showConfirmGlassDialog(
      title: count == 1
          ? 'Excluir nota permanentemente?'
          : 'Excluir $count notas permanentemente?',
      message: count == 1
          ? '"${notesToDelete.first.title}" será removida permanentemente. Essa ação não pode ser desfeita.'
          : '$count notas serão removidas permanentemente da lixeira. Essa ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      onConfirm: () async {
        _clearBulkSelection();
        await WorkspaceStorageService.instance
            .deleteTrashNotesPermanently(notesToDelete);
      },
    );
  }

  Future<void> _restoreTrashNotes(List<NoteDocument> notesToRestore) async {
    if (notesToRestore.isEmpty) return;
    _clearBulkSelection();
    for (final note in notesToRestore) {
      await WorkspaceStorageService.instance.restoreFromTrash(note);
    }
  }

  void _showTrashNoteContextMenu(
    NoteDocument trashNote,
    Offset globalPosition,
    List<NoteDocument> orderedTrashNotes,
  ) {
    final isSelected = _selectedNoteIds.contains(trashNote.id);
    final targets = (isSelected && _selectedNoteIds.length > 1)
        ? orderedTrashNotes
            .where((n) => _selectedNoteIds.contains(n.id))
            .toList()
        : <NoteDocument>[trashNote];
    final multiLabel = targets.length > 1 ? ' (${targets.length})' : '';

    MoscaroGlassPopupMenu.showAtPosition<String>(
      context: context,
      position: globalPosition,
      items: [
        MoscaroGlassMenuItem(
          value: 'select',
          label: isSelected ? 'Desmarcar' : 'Selecionar',
          svgIconName: 'check',
        ),
        MoscaroGlassMenuItem(
          value: 'restore',
          label: 'Restaurar$multiLabel',
          svgIconName: 'restore',
        ),
        const MoscaroGlassMenuItem.divider(value: '_div'),
        MoscaroGlassMenuItem(
          value: 'delete_permanent',
          label: 'Excluir permanentemente$multiLabel',
          svgIconName: 'trash',
          isDestructive: true,
        ),
      ],
      onSelected: (action) {
        switch (action) {
          case 'select':
            _toggleBulkNote(trashNote);
            break;
          case 'restore':
            _restoreTrashNotes(targets);
            break;
          case 'delete_permanent':
            _confirmDeleteTrashNotes(targets);
            break;
        }
      },
    );
  }

  void _confirmBulkDelete() {
    final noteCount = _selectedNoteIds.length;
    final nbCount = _selectedNotebookIds.length;
    if (noteCount == 0 && nbCount == 0) return;

    final parts = <String>[];
    if (noteCount > 0) {
      parts.add(noteCount == 1 ? '1 nota' : '$noteCount notas');
    }
    if (nbCount > 0) {
      parts.add(nbCount == 1 ? '1 caderno' : '$nbCount cadernos');
    }
    final summary = parts.join(' e ');

    _showConfirmGlassDialog(
      title: 'Mover para a lixeira?',
      message: 'Você está prestes a mover $summary para a lixeira.',
      confirmLabel: 'Excluir',
      onConfirm: () async {
        final notesToDelete = WorkspaceStorageService.instance.allNotes
            .where((n) => _selectedNoteIds.contains(n.id))
            .toList();
        final nbsToDelete = WorkspaceStorageService.instance.notebooks
            .where((nb) => _selectedNotebookIds.contains(nb.id))
            .toList();

        final deletingPreviewed = _selectedNoteId != null &&
            notesToDelete.any((n) => n.id == _selectedNoteId);
        if (deletingPreviewed) {
          _closePreview();
        }

        _clearBulkSelection();

        for (final nb in nbsToDelete) {
          await WorkspaceStorageService.instance.deleteNotebookToTrash(nb);
          if (_selectedNotebookId == nb.id && mounted) {
            setState(() => _selectedNotebookId = null);
          }
        }
        for (final note in notesToDelete) {
          await WorkspaceStorageService.instance.moveToTrash(note);
        }
      },
    );
  }

  void _confirmDeleteNotebook(NotebookFolder nb) {
    _showConfirmGlassDialog(
      title: 'Excluir caderno "${nb.name}"?',
      message: nb.notes.isEmpty
          ? 'O caderno vazio será movido para a lixeira.'
          : 'As ${nb.notes.length} notas dentro dele também serão movidas para a lixeira.',
      confirmLabel: 'Excluir',
      onConfirm: () async {
        if (_selectedNoteId != null &&
            nb.notes.any((n) => n.id == _selectedNoteId)) {
          _closePreview();
        }
        if (_selectedNotebookId == nb.id && mounted) {
          setState(() => _selectedNotebookId = null);
        }
        await WorkspaceStorageService.instance.deleteNotebookToTrash(nb);
      },
    );
  }

  void _showNoteContextMenu(NoteDocument note, Offset globalPosition) {
    final isBulkTarget =
        _selectedNoteIds.contains(note.id) && _selectedNoteIds.length > 1;
    final deleteLabel = isBulkTarget
        ? 'Mover para a lixeira (${_selectedNoteIds.length})'
        : 'Mover para a lixeira';

    MoscaroGlassPopupMenu.showAtPosition<String>(
      context: context,
      position: globalPosition,
      items: [
        const MoscaroGlassMenuItem(
          value: 'open',
          label: 'Abrir nota',
          svgIconName: 'arrow_right',
        ),
        MoscaroGlassMenuItem(
          value: 'favorite',
          label: note.isFavorite ? 'Remover favorito' : 'Favoritar',
          svgIconName: 'star',
        ),
        const MoscaroGlassMenuItem(
          value: 'rename',
          label: 'Renomear',
          svgIconName: 'edit',
        ),
        const MoscaroGlassMenuItem(
          value: 'duplicate',
          label: 'Duplicar',
          svgIconName: 'copy',
        ),
        MoscaroGlassMenuItem(
          value: 'select',
          label: _selectedNoteIds.contains(note.id)
              ? 'Desmarcar'
              : 'Selecionar',
          svgIconName: 'check',
        ),
        const MoscaroGlassMenuItem.divider(value: '_div'),
        MoscaroGlassMenuItem(
          value: 'delete',
          label: deleteLabel,
          svgIconName: 'trash',
          isDestructive: true,
        ),
      ],
      onSelected: (action) {
        switch (action) {
          case 'open':
            widget.onNoteSelected(note);
            break;
          case 'favorite':
            _onFavoriteToggle(note);
            break;
          case 'rename':
            _onRenameNote(note);
            break;
          case 'duplicate':
            _onDuplicateNote(note);
            break;
          case 'select':
            _toggleBulkNote(note);
            break;
          case 'delete':
            if (isBulkTarget) {
              _confirmBulkDelete();
            } else {
              _onDeleteNote(note);
            }
            break;
        }
      },
    );
  }

  void _showNotebookContextMenu(NotebookFolder nb, Offset globalPosition) {
    final isCollapsed = _collapsedSectionIds.contains(nb.id);
    MoscaroGlassPopupMenu.showAtPosition<String>(
      context: context,
      position: globalPosition,
      items: [
        const MoscaroGlassMenuItem(
          value: 'new_note',
          label: 'Nova nota aqui',
          svgIconName: 'plus',
        ),
        const MoscaroGlassMenuItem(
          value: 'rename',
          label: 'Renomear caderno',
          svgIconName: 'edit',
        ),
        MoscaroGlassMenuItem(
          value: 'toggle',
          label: isCollapsed ? 'Expandir' : 'Recolher',
          svgIconName: isCollapsed ? 'chevron_down' : 'chevron_up',
        ),
        if (nb.notes.isNotEmpty)
          const MoscaroGlassMenuItem(
            value: 'select_notes',
            label: 'Selecionar notas',
            svgIconName: 'check',
          ),
        MoscaroGlassMenuItem(
          value: 'select_nb',
          label: _selectedNotebookIds.contains(nb.id)
              ? 'Desmarcar caderno'
              : 'Selecionar caderno',
          svgIconName: 'book',
        ),
        const MoscaroGlassMenuItem.divider(value: '_div'),
        const MoscaroGlassMenuItem(
          value: 'delete',
          label: 'Excluir caderno',
          svgIconName: 'trash',
          isDestructive: true,
        ),
      ],
      onSelected: (action) {
        switch (action) {
          case 'new_note':
            _createNoteInNotebook(nb.name);
            break;
          case 'rename':
            _onRenameNotebook(nb);
            break;
          case 'toggle':
            _toggleSection(nb.id);
            break;
          case 'select_notes':
            setState(() {
              for (final n in nb.notes) {
                _selectedNoteIds.add(n.id);
              }
            });
            break;
          case 'select_nb':
            _toggleBulkNotebook(nb);
            break;
          case 'delete':
            _confirmDeleteNotebook(nb);
            break;
        }
      },
    );
  }

  Widget _buildDraggableNoteRow({
    required Key key,
    required NoteDocument note,
    required bool isSelected,
    required double leftIndent,
    required List<NoteDocument> orderedNotes,
  }) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final row = HomeStreamNoteRow(
      note: note,
      leftIndent: leftIndent,
      isSelected: isSelected,
      isBulkMode: _isBulkMode,
      isBulkSelected: _selectedNoteIds.contains(note.id),
      onTap: () => _selectNote(note, orderedNotes),
      onDoubleTap: () => widget.onNoteSelected(note),
      onFavoriteToggle: () => _onFavoriteToggle(note),
      onCtrlTap: () => _toggleBulkNote(note),
      onShiftTap: () => _selectBulkRange(note, orderedNotes),
      onSecondaryTapUp: (details) =>
          _showNoteContextMenu(note, details.globalPosition),
    );

    final draggedCount = (_selectedNoteIds.contains(note.id) &&
            _selectedNoteIds.length > 1)
        ? _selectedNoteIds.length
        : 1;

    return Draggable<NoteDocument>(
      key: key,
      data: note,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        type: MaterialType.transparency,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: MoscaroTokens.glassTint,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withValues(alpha: 0.6), width: 1.0),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgIcon(name: 'pen', size: 13, color: accent),
              const SizedBox(width: 8),
              Text(
                draggedCount > 1
                    ? '$draggedCount notas'
                    : note.title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: MoscaroTokens.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: row),
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: WorkspaceStorageService.instance.notesListNotifier,
      builder: (context, _) {
        final allNotes = WorkspaceStorageService.instance.allNotes;
        final notebooks = _sortedNotebooks(WorkspaceStorageService.instance.notebooks);
        final rootNotes = WorkspaceStorageService.instance.rootNotes;
        final trashNotes = WorkspaceStorageService.instance.trashNotes;
        final filteredNotes = _filterNotes(allNotes);
        final isTrashView =
            _selectedNotebookId == HomeStreamPillsBar.trashFilterId;

        final selectedNote = isTrashView || _selectedNoteId == null
            ? null
            : allNotes.cast<NoteDocument?>().firstWhere(
                (n) => n?.id == _selectedNoteId,
                orElse: () => null,
              );

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (_isBulkMode) {
                _clearBulkSelection();
              } else {
                _closePreview();
              }
            },
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => _moveSelection(1, filteredNotes),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveSelection(-1, filteredNotes),
            const SingleActivator(LogicalKeyboardKey.enter): () {
              if (selectedNote != null) widget.onNoteSelected(selectedNote);
            },
            const SingleActivator(LogicalKeyboardKey.delete): () {
              if (isTrashView) {
                if (_selectedNoteIds.isNotEmpty) {
                  final targets = filteredNotes
                      .where((n) => _selectedNoteIds.contains(n.id))
                      .toList();
                  _confirmDeleteTrashNotes(targets);
                }
              } else if (_isBulkMode) {
                _confirmBulkDelete();
              } else if (selectedNote != null) {
                _onDeleteNote(selectedNote);
              }
            },
          },
          child: Focus(
            focusNode: _listFocusNode,
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: HomeGlassMorphLayout(
                progress: _morphController,
                listChild: _buildListCapsule(
                  allNotes,
                  notebooks,
                  rootNotes,
                  trashNotes,
                  filteredNotes,
                  selectedNote,
                ),
                previewChild: selectedNote == null
                    ? null
                    : HomeNotePreviewPane(
                        note: selectedNote,
                        slideDirection: _slideDirection,
                        onClose: _closePreview,
                        onOpen: () => widget.onNoteSelected(selectedNote),
                        onFavoriteToggle: () => _onFavoriteToggle(selectedNote),
                        onRename: () => _onRenameNote(selectedNote),
                        onDuplicate: () => _onDuplicateNote(selectedNote),
                        onDelete: () => _onDeleteNote(selectedNote),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildListCapsule(
    List<NoteDocument> allNotes,
    List<NotebookFolder> notebooks,
    List<NoteDocument> rootNotes,
    List<NoteDocument> trashNotes,
    List<NoteDocument> filteredNotes,
    NoteDocument? selectedNote,
  ) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isAllView = _selectedNotebookId == null;
    final isTrashView =
        _selectedNotebookId == HomeStreamPillsBar.trashFilterId;
    final isSearching = widget.searchQuery.trim().isNotEmpty;
    const trashAccent = Color(0xFFEF4444);

    final favoriteNotes = isAllView
        ? _applySearchAndSort(allNotes.where((n) => n.isFavorite).toList())
        : const <NoteDocument>[];
    final independentNotes = isAllView
        ? _applySearchAndSort(rootNotes)
        : const <NoteDocument>[];

    final sections = <({
      String id,
      String title,
      String iconName,
      Color? accentColor,
      List<NoteDocument> notes,
      NotebookFolder? notebook,
      String? dropTargetFolderName,
      VoidCallback? onAddNote,
    })>[];

    if (isAllView) {
      if (favoriteNotes.isNotEmpty) {
        sections.add((
          id: _favoritesSectionId,
          title: 'Favoritas',
          iconName: 'star',
          accentColor: accent,
          notes: favoriteNotes,
          notebook: null,
          dropTargetFolderName: null,
          onAddNote: null,
        ));
      }
      for (final nb in notebooks) {
        final nbNotes = _applySearchAndSort(nb.notes);
        if (isSearching && nbNotes.isEmpty) continue;
        sections.add((
          id: nb.id,
          title: nb.name,
          iconName: 'book',
          accentColor: null,
          notes: nbNotes,
          notebook: nb,
          dropTargetFolderName: nb.name,
          onAddNote: () => _createNoteInNotebook(nb.name),
        ));
      }
      if (independentNotes.isNotEmpty) {
        sections.add((
          id: _independentSectionId,
          title: 'Notas Independentes',
          iconName: 'file',
          accentColor: MoscaroTokens.textSecondary,
          notes: independentNotes,
          notebook: null,
          dropTargetFolderName: null,
          onAddNote: widget.onCreateNotePressed,
        ));
      }
    }

    final sectionIds = sections.map((s) => s.id).toList();
    final allCollapsed = sectionIds.isNotEmpty &&
        sectionIds.every(_collapsedSectionIds.contains);

    return RepaintBoundary(
      child: GlassContainer(
        useOwnLayer: false,
        settings: MoscaroGlassPreset.surface(),
        shape: const LiquidRoundedSuperellipse(borderRadius: 24),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabeçalho compacto dentro da cápsula (com busca integrada)
            LayoutBuilder(
              builder: (context, headerConstraints) {
                final isCompactHeader = headerConstraints.maxWidth < 620;
                return Row(
                  children: [
                    SvgIcon(name: 'book', size: 17, color: accent),
                    const SizedBox(width: 8),
                    Text(
                      'Notas',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: MoscaroTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${filteredNotes.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: MoscaroTokens.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    if (widget.searchController != null &&
                        widget.searchFocusNode != null &&
                        widget.onSearchChanged != null) ...[
                      HomeNotesSearchBox(
                        controller: widget.searchController!,
                        focusNode: widget.searchFocusNode!,
                        onChanged: widget.onSearchChanged!,
                        compact: isCompactHeader,
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (isTrashView && trashNotes.isNotEmpty) ...[
                      MoscaroLiquidButton(
                        key: ValueKey(
                          'header_empty_trash_${isCompactHeader ? 'compact' : 'full'}',
                        ),
                        onPressed: _confirmEmptyTrash,
                        iconName: 'trash',
                        label: isCompactHeader ? null : 'Esvaziar Lixeira',
                        width: isCompactHeader ? 32 : null,
                        padding: isCompactHeader ? EdgeInsets.zero : null,
                        isCircle: isCompactHeader,
                        accentColor: trashAccent,
                        foregroundColor: trashAccent,
                        height: 32,
                        borderRadius: 16,
                        useOwnLayer: true,
                        tooltip: 'Esvaziar Lixeira',
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (isAllView && sectionIds.length > 1) ...[
                      MoscaroLiquidButton(
                        key: const ValueKey('header_collapse_all'),
                        onPressed: () => _toggleCollapseAll(sectionIds),
                        iconName: allCollapsed ? 'chevron_down' : 'chevron_up',
                        height: 32,
                        width: 32,
                        padding: EdgeInsets.zero,
                        isCircle: true,
                        useOwnLayer: true,
                        tooltip: allCollapsed ? 'Expandir todos' : 'Colapsar todos',
                      ),
                      const SizedBox(width: 8),
                    ],
                    Builder(
                      builder: (btnContext) => MoscaroLiquidButton(
                        key: ValueKey(
                          'header_new_note_${isCompactHeader ? 'compact' : 'full'}',
                        ),
                        onPressed: () => _showCreateNoteMenu(btnContext),
                        iconName: 'plus',
                        label: isCompactHeader ? null : 'Nova Nota',
                        width: isCompactHeader ? 32 : null,
                        padding: isCompactHeader ? EdgeInsets.zero : null,
                        isCircle: isCompactHeader,
                        isPrimary: true,
                        height: 32,
                        borderRadius: 16,
                        useOwnLayer: true,
                        tooltip: 'Criar Nova Nota',
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),

            // Pílulas de caderno (Unified Glass Pills)
            HomeStreamPillsBar(
              notebooks: notebooks,
              totalNotesCount: allNotes.length,
              independentNotesCount: rootNotes.length,
              trashNotesCount: trashNotes.length,
              selectedNotebookId: _selectedNotebookId,
              onNotebookSelected: (nbId) {
                if (_selectedNotebookId != nbId) {
                  int indexFor(String? id) {
                    if (id == null) return -1;
                    if (id == HomeStreamPillsBar.independentFilterId) {
                      return notebooks.length;
                    }
                    if (id == HomeStreamPillsBar.trashFilterId) {
                      return notebooks.length + 1;
                    }
                    return notebooks.indexWhere((n) => n.id == id);
                  }

                  final oldIdx = indexFor(_selectedNotebookId);
                  final newIdx = indexFor(nbId);
                  final switchingTrash =
                      (_selectedNotebookId == HomeStreamPillsBar.trashFilterId) !=
                          (nbId == HomeStreamPillsBar.trashFilterId);
                  setState(() {
                    _notebookSlideDirection = newIdx >= oldIdx ? 1 : -1;
                    _selectedNotebookId = nbId;
                    if (switchingTrash) {
                      _selectedNoteIds.clear();
                      _selectedNotebookIds.clear();
                      _lastBulkAnchorNoteId = null;
                    }
                  });
                  if (_listScrollController.hasClients) {
                    _listScrollController.jumpTo(0);
                  }
                }
              },
              onCreateNotebookPressed: () =>
                  HomeNotebooksCarousel.showCreateNotebookDialog(context),
              onNotebookSecondaryTapUp: _showNotebookContextMenu,
              onNoteDroppedOnNotebook: _moveDraggedNotesToNotebook,
              onNoteDroppedOnTrash: _moveDraggedNotesToTrash,
            ),
            const SizedBox(height: 14),

            // Lista limpa de notas com MoscaroSleekScrollbar e transição sem OpacityLayer sobre Liquid Glass
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) {
                  final offset = Offset(0.03 * _notebookSlideDirection, 0.0);
                  return SlideTransition(
                    position: Tween<Offset>(begin: offset, end: Offset.zero)
                        .animate(anim),
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.97, end: 1.0).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: filteredNotes.isEmpty
                    ? Center(
                        key: ValueKey('empty_${_selectedNotebookId ?? '__all__'}'),
                        child: isTrashView
                            ? HomeEmptyState(
                                iconName: 'trash',
                                title: isSearching
                                    ? 'Nenhum resultado na lixeira'
                                    : 'Lixeira vazia',
                                description:
                                    'Notas excluídas ou arrastadas para a lixeira aparecerão aqui.',
                              )
                            : HomeEmptyState(
                                title: isSearching
                                    ? 'Nenhum resultado para "${widget.searchQuery}"'
                                    : 'Nenhuma nota neste caderno',
                                description:
                                    'Crie uma nova nota para começar suas anotações.',
                                actionLabel: 'Criar Nova Nota',
                                onActionPressed: widget.onCreateNotePressed,
                              ),
                      )
                    : MoscaroSleekScrollbar(
                        key: ValueKey('list_${_selectedNotebookId ?? '__all__'}'),
                        controller: _listScrollController,
                        thumbVisibility: false,
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context)
                              .copyWith(scrollbars: false),
                          child: isTrashView
                              ? ListView.separated(
                                  controller: _listScrollController,
                                  physics: const ClampingScrollPhysics(),
                                  padding: const EdgeInsets.only(right: 10),
                                  itemCount: filteredNotes.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 6),
                                  itemBuilder: (context, index) {
                                    final trashNote = filteredNotes[index];
                                    return HomeTrashNoteRow(
                                      key: ValueKey('trash_row_${trashNote.id}'),
                                      note: trashNote,
                                      isBulkMode: _isBulkMode,
                                      isBulkSelected:
                                          _selectedNoteIds.contains(trashNote.id),
                                      onRestore: () =>
                                          _restoreTrashNotes([trashNote]),
                                      onToggleBulk: () =>
                                          _toggleBulkNote(trashNote),
                                      onShiftTap: () => _selectBulkRange(
                                        trashNote,
                                        filteredNotes,
                                      ),
                                      onSecondaryTapUp: (details) =>
                                          _showTrashNoteContextMenu(
                                        trashNote,
                                        details.globalPosition,
                                        filteredNotes,
                                      ),
                                    );
                                  },
                                )
                              : isAllView
                                  ? ListView.builder(
                                      controller: _listScrollController,
                                      physics: const ClampingScrollPhysics(),
                                      padding: const EdgeInsets.only(right: 10),
                                      itemCount: sections.length,
                                      itemBuilder: (context, index) {
                                        final section = sections[index];
                                        // Ao buscar, expande automaticamente qualquer caderno com resultados.
                                        final isCollapsed = !isSearching &&
                                            _collapsedSectionIds
                                                .contains(section.id);
                                        final canAcceptDrop =
                                            section.id != _favoritesSectionId;
                                        final nb = section.notebook;
                                        final isDropHovered =
                                            _hoveredDropSectionId == section.id;

                                        final Widget baseSection = AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 120),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: isDropHovered
                                                ? Border.all(
                                                    color: accent.withValues(
                                                      alpha: 0.55,
                                                    ),
                                                    width: 1.1,
                                                  )
                                                : Border.all(
                                                    color: Colors.transparent,
                                                    width: 1.1,
                                                  ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              HomeNotebookSectionHeader(
                                                title: section.title,
                                                count: section.notes.length,
                                                iconName: section.iconName,
                                                accentColor:
                                                    section.accentColor,
                                                isCollapsed: isCollapsed,
                                                isBulkMode: _isBulkMode,
                                                isSelected: nb != null &&
                                                    _selectedNotebookIds
                                                        .contains(nb.id),
                                                isDropTarget: isDropHovered,
                                                onToggleCollapse: () =>
                                                    _toggleSection(section.id),
                                                onAddNote: section.onAddNote,
                                                onBulkToggle: nb == null
                                                    ? null
                                                    : () => _toggleBulkNotebook(
                                                          nb,
                                                        ),
                                                onSecondaryTapUp: nb == null
                                                    ? null
                                                    : (details) =>
                                                        _showNotebookContextMenu(
                                                          nb,
                                                          details
                                                              .globalPosition,
                                                        ),
                                              ),
                                              AnimatedSize(
                                                duration: const Duration(
                                                  milliseconds: 200,
                                                ),
                                                curve: Curves.easeOutCubic,
                                                alignment: Alignment.topCenter,
                                                child: isCollapsed
                                                    ? const SizedBox.shrink()
                                                    : Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .only(
                                                          top: 4,
                                                        ),
                                                        child: section
                                                                .notes.isEmpty
                                                            ? Padding(
                                                                padding:
                                                                    const EdgeInsets
                                                                        .only(
                                                                  left: 34,
                                                                  top: 6,
                                                                  bottom: 6,
                                                                ),
                                                                child: Text(
                                                                  'Sem notas neste caderno',
                                                                  style:
                                                                      TextStyle(
                                                                    fontSize:
                                                                        12,
                                                                    color: MoscaroTokens
                                                                        .textSecondary
                                                                        .withValues(
                                                                      alpha:
                                                                          0.55,
                                                                    ),
                                                                  ),
                                                                ),
                                                              )
                                                            : Column(
                                                                crossAxisAlignment:
                                                                    CrossAxisAlignment
                                                                        .stretch,
                                                                children: [
                                                                  for (final note
                                                                      in section
                                                                          .notes) ...[
                                                                    _buildDraggableNoteRow(
                                                                      key: ValueKey(
                                                                        'stream_row_${section.id}_${note.id}',
                                                                      ),
                                                                      note:
                                                                          note,
                                                                      leftIndent:
                                                                          12.0,
                                                                      isSelected:
                                                                          selectedNote?.id ==
                                                                              note.id,
                                                                      orderedNotes:
                                                                          filteredNotes,
                                                                    ),
                                                                    const SizedBox(
                                                                      height: 3,
                                                                    ),
                                                                  ],
                                                                ],
                                                              ),
                                                      ),
                                              ),
                                            ],
                                          ),
                                        );

                                        return Padding(
                                          key: ValueKey(
                                            'section_${section.id}',
                                          ),
                                          padding: EdgeInsets.only(
                                            bottom: index == sections.length - 1
                                                ? 0
                                                : 10,
                                          ),
                                          child: canAcceptDrop
                                              ? DragTarget<NoteDocument>(
                                                  onWillAcceptWithDetails: (_) {
                                                    if (_hoveredDropSectionId !=
                                                        section.id) {
                                                      setState(() =>
                                                          _hoveredDropSectionId =
                                                              section.id);
                                                    }
                                                    return true;
                                                  },
                                                  onLeave: (_) {
                                                    if (_hoveredDropSectionId ==
                                                        section.id) {
                                                      setState(() =>
                                                          _hoveredDropSectionId =
                                                              null);
                                                    }
                                                  },
                                                  onAcceptWithDetails:
                                                      (details) {
                                                    setState(() =>
                                                        _hoveredDropSectionId =
                                                            null);
                                                    _moveDraggedNotesToNotebook(
                                                      details.data,
                                                      section
                                                          .dropTargetFolderName,
                                                    );
                                                  },
                                                  builder: (_, _, _) =>
                                                      baseSection,
                                                )
                                              : baseSection,
                                        );
                                      },
                                    )
                                  : ListView.separated(
                                  controller: _listScrollController,
                                  physics: const ClampingScrollPhysics(),
                                  padding: const EdgeInsets.only(right: 10),
                                  itemCount: filteredNotes.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 4),
                                  itemBuilder: (context, index) {
                                    final note = filteredNotes[index];
                                    return _buildDraggableNoteRow(
                                      key: ValueKey('stream_row_${note.id}'),
                                      note: note,
                                      leftIndent: 0.0,
                                      isSelected: selectedNote?.id == note.id,
                                      orderedNotes: filteredNotes,
                                    );
                                  },
                                ),
                        ),
                      ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              child: _isBulkMode
                  ? HomeBulkActionBar(
                      selectedNotesCount: _selectedNoteIds.length,
                      selectedNotebooksCount:
                          isTrashView ? 0 : _selectedNotebookIds.length,
                      onSelectAll: () {
                        setState(() {
                          for (final n in filteredNotes) {
                            _selectedNoteIds.add(n.id);
                          }
                        });
                      },
                      onClear: _clearBulkSelection,
                      onRestoreSelected: isTrashView
                          ? () {
                              final targets = filteredNotes
                                  .where((n) => _selectedNoteIds.contains(n.id))
                                  .toList();
                              _restoreTrashNotes(targets);
                            }
                          : null,
                      deleteLabel: isTrashView ? 'Excluir' : 'Excluir',
                      deleteTooltip: isTrashView
                          ? 'Excluir permanentemente notas selecionadas'
                          : 'Mover itens selecionados para a lixeira',
                      onDeleteSelected: isTrashView
                          ? () {
                              final targets = filteredNotes
                                  .where((n) => _selectedNoteIds.contains(n.id))
                                  .toList();
                              _confirmDeleteTrashNotes(targets);
                            }
                          : _confirmBulkDelete,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}
