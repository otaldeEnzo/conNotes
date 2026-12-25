import 'package:flutter/material.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../moscaro_liquid_button.dart';
import '../moscaro_smooth_scroll.dart';
import '../note_models.dart';

/// Barra horizontal de pílulas de cadernos em Liquid Glass real (MoscaroLiquidButton).
/// Exibe "Todas", cada caderno do usuário (com contagem discreta), "Independentes"
/// (quando houver notas soltas) e um botão "+" único para criar caderno.
/// Suporta clique direito e drag & drop de notas sobre as pílulas.
class HomeStreamPillsBar extends StatefulWidget {
  static const String independentFilterId = '__independent__';
  static const String trashFilterId = '__trash__';

  final List<NotebookFolder> notebooks;
  final int totalNotesCount;
  final int independentNotesCount;
  final int trashNotesCount;
  final String? selectedNotebookId;
  final ValueChanged<String?> onNotebookSelected;
  final VoidCallback onCreateNotebookPressed;
  final void Function(NotebookFolder nb, Offset globalPosition)?
      onNotebookSecondaryTapUp;
  final void Function(NoteDocument note, String? targetFolderName)?
      onNoteDroppedOnNotebook;
  final ValueChanged<NoteDocument>? onNoteDroppedOnTrash;

  const HomeStreamPillsBar({
    super.key,
    required this.notebooks,
    this.totalNotesCount = 0,
    this.independentNotesCount = 0,
    this.trashNotesCount = 0,
    required this.selectedNotebookId,
    required this.onNotebookSelected,
    required this.onCreateNotebookPressed,
    this.onNotebookSecondaryTapUp,
    this.onNoteDroppedOnNotebook,
    this.onNoteDroppedOnTrash,
  });

  @override
  State<HomeStreamPillsBar> createState() => _HomeStreamPillsBarState();
}

class _HomeStreamPillsBarState extends State<HomeStreamPillsBar> {
  final ScrollController _scrollController = ScrollController();
  String? _hoveredDropTargetId;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Widget _wrapDropTarget({
    required String targetId,
    required String? targetFolderName,
    required Widget child,
  }) {
    if (widget.onNoteDroppedOnNotebook == null) return child;
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isHovered = _hoveredDropTargetId == targetId;

    return DragTarget<NoteDocument>(
      onWillAcceptWithDetails: (_) {
        if (_hoveredDropTargetId != targetId) {
          setState(() => _hoveredDropTargetId = targetId);
        }
        return true;
      },
      onLeave: (_) {
        if (_hoveredDropTargetId == targetId) {
          setState(() => _hoveredDropTargetId = null);
        }
      },
      onAcceptWithDetails: (details) {
        setState(() => _hoveredDropTargetId = null);
        widget.onNoteDroppedOnNotebook?.call(details.data, targetFolderName);
      },
      builder: (context, candidateData, rejectedData) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: isHovered
                ? Border.all(color: accent, width: 1.4)
                : Border.all(color: Colors.transparent, width: 1.4),
          ),
          child: child,
        );
      },
    );
  }

  Widget _wrapTrashDropTarget({required Widget child}) {
    if (widget.onNoteDroppedOnTrash == null) return child;
    const trashAccent = Color(0xFFEF4444);
    final isHovered = _hoveredDropTargetId == HomeStreamPillsBar.trashFilterId;

    return DragTarget<NoteDocument>(
      onWillAcceptWithDetails: (_) {
        if (_hoveredDropTargetId != HomeStreamPillsBar.trashFilterId) {
          setState(() => _hoveredDropTargetId = HomeStreamPillsBar.trashFilterId);
        }
        return true;
      },
      onLeave: (_) {
        if (_hoveredDropTargetId == HomeStreamPillsBar.trashFilterId) {
          setState(() => _hoveredDropTargetId = null);
        }
      },
      onAcceptWithDetails: (details) {
        setState(() => _hoveredDropTargetId = null);
        widget.onNoteDroppedOnTrash?.call(details.data);
      },
      builder: (context, candidateData, rejectedData) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: isHovered
                ? Border.all(color: trashAccent, width: 1.4)
                : Border.all(color: Colors.transparent, width: 1.4),
          ),
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    const trashAccent = Color(0xFFEF4444);

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: MoscaroSmoothScroll(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        mapVerticalWheelToHorizontal: true,
        child: SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          child: Row(
            children: [
              MoscaroLiquidButton(
                onPressed: () => widget.onNotebookSelected(null),
                iconName: 'home',
                label: widget.totalNotesCount > 0
                    ? 'Todas · ${widget.totalNotesCount}'
                    : 'Todas',
                isSelected: widget.selectedNotebookId == null,
                accentColor: accent,
                height: 30,
                borderRadius: 15,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                useOwnLayer: false,
              ),
              const SizedBox(width: 8),
              for (final nb in widget.notebooks) ...[
                _wrapDropTarget(
                  targetId: nb.id,
                  targetFolderName: nb.name,
                  child: GestureDetector(
                    onSecondaryTapUp: widget.onNotebookSecondaryTapUp == null
                        ? null
                        : (details) => widget.onNotebookSecondaryTapUp!(
                              nb,
                              details.globalPosition,
                            ),
                    child: MoscaroLiquidButton(
                      onPressed: () => widget.onNotebookSelected(nb.id),
                      label: '${nb.name} · ${nb.notes.length}',
                      isSelected: widget.selectedNotebookId == nb.id,
                      accentColor: accent,
                      height: 30,
                      borderRadius: 15,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      useOwnLayer: false,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (widget.independentNotesCount > 0) ...[
                _wrapDropTarget(
                  targetId: HomeStreamPillsBar.independentFilterId,
                  targetFolderName: null,
                  child: MoscaroLiquidButton(
                    onPressed: () => widget.onNotebookSelected(
                      HomeStreamPillsBar.independentFilterId,
                    ),
                    label: 'Independentes · ${widget.independentNotesCount}',
                    isSelected: widget.selectedNotebookId ==
                        HomeStreamPillsBar.independentFilterId,
                    accentColor: accent,
                    height: 30,
                    borderRadius: 15,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    useOwnLayer: false,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              MoscaroLiquidButton(
                onPressed: widget.onCreateNotebookPressed,
                iconName: 'plus',
                height: 30,
                width: 30,
                padding: EdgeInsets.zero,
                isCircle: true,
                useOwnLayer: false,
                tooltip: 'Novo Caderno',
              ),
              const SizedBox(width: 10),
              _wrapTrashDropTarget(
                child: MoscaroLiquidButton(
                  onPressed: () => widget.onNotebookSelected(
                    HomeStreamPillsBar.trashFilterId,
                  ),
                  iconName: 'trash',
                  label: widget.trashNotesCount > 0
                      ? 'Lixeira · ${widget.trashNotesCount}'
                      : 'Lixeira',
                  isSelected: widget.selectedNotebookId ==
                      HomeStreamPillsBar.trashFilterId,
                  accentColor: trashAccent,
                  foregroundColor: widget.selectedNotebookId ==
                              HomeStreamPillsBar.trashFilterId ||
                          _hoveredDropTargetId ==
                              HomeStreamPillsBar.trashFilterId
                      ? trashAccent
                      : null,
                  height: 30,
                  borderRadius: 15,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  useOwnLayer: false,
                  tooltip: 'Lixeira (solte notas aqui para excluir)',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
