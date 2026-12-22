import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../services/workspace_storage_service.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../note_models.dart';
import '../svg_icon.dart';
import 'home_empty_state.dart';
import 'home_glass_morph_layout.dart';
import 'home_note_preview_pane.dart';
import 'home_notebooks_carousel.dart';
import 'home_stream_note_row.dart';
import 'home_stream_pills_bar.dart';

/// Seção principal da Biblioteca de Notas da Página Inicial (Stream + Pills em Liquid Glass).
/// Lista apenas as notas por padrão; ao selecionar uma, a cápsula se divide em um morph suave
/// revelando o painel de prévia com metadados e ações.
class HomeNotesGrid extends StatefulWidget {
  final String searchQuery;
  final ValueChanged<NoteDocument> onNoteSelected;
  final VoidCallback onCreateNotePressed;
  final VoidCallback? onCreateSplitMediaNotePressed;

  const HomeNotesGrid({
    super.key,
    this.searchQuery = '',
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

  List<NoteDocument> _filterNotes(List<NoteDocument> allNotes) {
    List<NoteDocument> baseNotes = allNotes;
    if (_selectedNotebookId != null) {
      final notebooks = WorkspaceStorageService.instance.notebooks;
      final target = notebooks.cast<NotebookFolder?>().firstWhere(
        (nb) => nb?.id == _selectedNotebookId,
        orElse: () => null,
      );
      if (target != null) {
        baseNotes = target.notes;
      }
    }

    if (widget.searchQuery.trim().isEmpty) {
      return baseNotes;
    }

    final query = widget.searchQuery.toLowerCase();
    return baseNotes.where((note) {
      final matchTitle = note.title.toLowerCase().contains(query);
      final matchTags = note.tags.any((t) => t.toLowerCase().contains(query));
      return matchTitle || matchTags;
    }).toList();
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
    final textController = TextEditingController(text: note.title);
    final isLight = MoscaroTokens.isLight;

    showDialog(
      context: context,
      builder: (ctx) {
        final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
        return BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: MoscaroTokens.blurSigma,
            sigmaY: MoscaroTokens.blurSigma,
          ),
          child: AlertDialog(
            backgroundColor: MoscaroTokens.glassTint,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: accent.withValues(alpha: 0.45), width: 1.0),
            ),
            title: Text(
              'Renomear Nota',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: isLight ? const Color(0xFF0F172A) : Colors.white,
              ),
            ),
            content: TextField(
              controller: textController,
              autofocus: true,
              style: TextStyle(color: isLight ? const Color(0xFF0F172A) : Colors.white),
              decoration: InputDecoration(
                hintText: 'Novo título...',
                hintStyle: TextStyle(color: MoscaroTokens.textSecondary),
                filled: true,
                fillColor: isLight ? const Color(0x100F172A) : const Color(0x18FFFFFF),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: accent.withValues(alpha: 0.3)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: accent, width: 1.5),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancelar', style: TextStyle(color: MoscaroTokens.textSecondary)),
              ),
              MoscaroLiquidButton(
                onPressed: () {
                  final newTitle = textController.text.trim();
                  if (newTitle.isNotEmpty) {
                    note.title = newTitle;
                    note.updatedAt = DateTime.now();
                    WorkspaceStorageService.instance.saveNoteNow(note);
                    setState(() {});
                  }
                  Navigator.pop(ctx);
                },
                label: 'Salvar',
                isPrimary: true,
                height: 34,
                borderRadius: 10,
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: WorkspaceStorageService.instance.notesListNotifier,
      builder: (context, _) {
        final allNotes = WorkspaceStorageService.instance.allNotes;
        final notebooks = WorkspaceStorageService.instance.notebooks;
        final filteredNotes = _filterNotes(allNotes);

        final selectedNote = _selectedNoteId == null
            ? null
            : filteredNotes.cast<NoteDocument?>().firstWhere(
                (n) => n?.id == _selectedNoteId,
                orElse: () => null,
              );

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _closePreview,
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => _moveSelection(1, filteredNotes),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _moveSelection(-1, filteredNotes),
            const SingleActivator(LogicalKeyboardKey.enter): () {
              if (selectedNote != null) widget.onNoteSelected(selectedNote);
            },
          },
          child: Focus(
            focusNode: _listFocusNode,
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: HomeGlassMorphLayout(
                progress: _morphController,
                listChild: _buildListCapsule(notebooks, filteredNotes, selectedNote),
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
    List<NotebookFolder> notebooks,
    List<NoteDocument> filteredNotes,
    NoteDocument? selectedNote,
  ) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    return RepaintBoundary(
      child: GlassContainer(
        useOwnLayer: false,
        settings: MoscaroGlassPreset.surface(),
        shape: const LiquidRoundedSuperellipse(borderRadius: 24),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabeçalho compacto dentro da cápsula
          Row(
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
                  color: MoscaroTokens.textSecondary,
                ),
              ),
              const Spacer(),
              if (widget.onCreateSplitMediaNotePressed != null) ...[
                MoscaroLiquidButton(
                  onPressed: widget.onCreateSplitMediaNotePressed,
                  iconName: 'axis_rotate',
                  height: 32,
                  width: 32,
                  padding: EdgeInsets.zero,
                  isCircle: true,
                  tooltip: 'Nova Tela Dividida',
                ),
                const SizedBox(width: 8),
              ],
              MoscaroLiquidButton(
                onPressed: widget.onCreateNotePressed,
                iconName: 'plus',
                label: 'Nova Nota',
                isPrimary: true,
                height: 32,
                borderRadius: 16,
                tooltip: 'Criar Nova Nota',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Pílulas de caderno (Unified Glass Pills)
          HomeStreamPillsBar(
            notebooks: notebooks,
            selectedNotebookId: _selectedNotebookId,
            onNotebookSelected: (nbId) {
              if (_selectedNotebookId != nbId) {
                final oldIdx = _selectedNotebookId == null
                    ? -1
                    : notebooks.indexWhere((n) => n.id == _selectedNotebookId);
                final newIdx = nbId == null
                    ? -1
                    : notebooks.indexWhere((n) => n.id == nbId);
                setState(() {
                  _notebookSlideDirection = newIdx >= oldIdx ? 1 : -1;
                  _selectedNotebookId = nbId;
                });
                if (_listScrollController.hasClients) {
                  _listScrollController.jumpTo(0);
                }
              }
            },
            onCreateNotebookPressed: () => HomeNotebooksCarousel.showCreateNotebookDialog(context),
          ),
          const SizedBox(height: 14),

          // Lista limpa de notas com MoscaroSleekScrollbar e transição animada entre cadernos
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) {
                final offset = Offset(0.035 * _notebookSlideDirection, 0.0);
                return FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: offset, end: Offset.zero).animate(anim),
                    child: child,
                  ),
                );
              },
              child: filteredNotes.isEmpty
                  ? Center(
                      key: ValueKey('empty_${_selectedNotebookId ?? '__all__'}'),
                      child: HomeEmptyState(
                        title: widget.searchQuery.isNotEmpty
                            ? 'Nenhum resultado para "${widget.searchQuery}"'
                            : 'Nenhuma nota neste caderno',
                        description: 'Crie uma nova nota para começar suas anotações.',
                        actionLabel: 'Criar Nova Nota',
                        onActionPressed: widget.onCreateNotePressed,
                      ),
                    )
                  : MoscaroSleekScrollbar(
                      key: ValueKey('list_${_selectedNotebookId ?? '__all__'}'),
                      controller: _listScrollController,
                      thumbVisibility: false,
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                        child: ListView.separated(
                          controller: _listScrollController,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.only(right: 10),
                          itemCount: filteredNotes.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 4),
                          itemBuilder: (context, index) {
                            final note = filteredNotes[index];
                            return HomeStreamNoteRow(
                              key: ValueKey('stream_row_${note.id}'),
                              note: note,
                              isSelected: selectedNote?.id == note.id,
                              onTap: () => _selectNote(note, filteredNotes),
                              onDoubleTap: () => widget.onNoteSelected(note),
                            );
                          },
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}
