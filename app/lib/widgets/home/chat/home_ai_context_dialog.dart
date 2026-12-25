import 'package:flutter/material.dart';
import '../../../services/ai/home_ai_chat_controller.dart';
import '../../../services/workspace_storage_service.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_extension.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../moscaro_liquid_button.dart';
import '../../moscaro_liquid_pill_selector.dart';
import '../../moscaro_sleek_scrollbar.dart';
import '../../moscaro_smooth_scroll.dart';
import '../../note_models.dart';
import '../../svg_icon.dart';

/// Modal Liquid Glass (Impeller-safe, sem `OpacityLayer`) para configurar o
/// escopo de notas e cadernos enviados como contexto para a IA Global.
Future<void> showHomeAiContextDialog({
  required BuildContext context,
  required HomeAiChatController controller,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'HomeAiContextDialog',
    barrierColor: Colors.black.withValues(alpha: 0.38),
    transitionDuration: const Duration(milliseconds: 140),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return ScaleTransition(
        scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -0.02),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (ctx, _, __) => _HomeAiContextDialogBody(controller: controller),
  );
}

class _HomeAiContextDialogBody extends StatefulWidget {
  final HomeAiChatController controller;

  const _HomeAiContextDialogBody({required this.controller});

  @override
  State<_HomeAiContextDialogBody> createState() =>
      _HomeAiContextDialogBodyState();
}

class _HomeAiContextDialogBodyState extends State<_HomeAiContextDialogBody> {
  final ScrollController _listScrollCtrl = ScrollController();
  final ScrollController _foldersScrollCtrl = ScrollController();
  String _filter = '';

  List<NoteDocument> _flattenFolder(NotebookFolder folder) {
    final result = <NoteDocument>[...folder.notes];
    for (final sub in folder.subFolders) {
      result.addAll(_flattenFolder(sub));
    }
    return result;
  }

  @override
  void dispose() {
    _listScrollCtrl.dispose();
    _foldersScrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final storage = WorkspaceStorageService.instance;
    final allNotes = storage.allNotes;
    final folders = storage.notebooks;
    final ctrl = widget.controller;

    final q = _filter.trim().toLowerCase();
    final filtered = q.isEmpty
        ? allNotes
        : allNotes
            .where((n) =>
                n.title.toLowerCase().contains(q) ||
                n.tags.any((t) => t.toLowerCase().contains(q)))
            .toList();

    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 490, maxHeight: 560),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent.withValues(alpha: isLight ? 0.14 : 0.18),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Center(
                        child: SvgIcon(name: 'ai', size: 15, color: accent),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Contexto da IA Global',
                        style: TextStyle(
                          color: MoscaroTokens.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!ctrl.includeAllNotes) ...[
                      MoscaroLiquidButton(
                        onPressed: () {
                          setState(() {
                            ctrl.pinnedNotes
                              ..clear()
                              ..addAll(allNotes);
                          });
                        },
                        label: 'Todas',
                        height: 26,
                        fontSize: 11,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      if (ctrl.pinnedNotes.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        MoscaroLiquidButton(
                          onPressed: () =>
                              setState(() => ctrl.pinnedNotes.clear()),
                          label: 'Limpar',
                          height: 26,
                          fontSize: 11,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ],
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Center(
                  child: MoscaroLiquidPillSelector<bool>(
                    selectedValue: ctrl.includeAllNotes,
                    itemExtent: 148,
                    crossAxisExtent: 34,
                    fontSize: 12,
                    items: const [
                      MoscaroLiquidPillItem(
                        value: true,
                        label: 'Todas as Notas',
                        iconName: 'database',
                      ),
                      MoscaroLiquidPillItem(
                        value: false,
                        label: 'Selecionadas',
                        iconName: 'book',
                      ),
                    ],
                    onSelected: (value) {
                      setState(() => ctrl.includeAllNotes = value);
                    },
                  ),
                ),
                if (!ctrl.includeAllNotes) ...[
                  if (folders.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 30,
                      child: MoscaroSmoothScroll(
                        controller: _foldersScrollCtrl,
                        scrollDirection: Axis.horizontal,
                        mapVerticalWheelToHorizontal: true,
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context)
                              .copyWith(scrollbars: false),
                          child: ListView.separated(
                            controller: _foldersScrollCtrl,
                            scrollDirection: Axis.horizontal,
                            itemCount: folders.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, i) {
                              final f = folders[i];
                              final folderNotes = _flattenFolder(f);
                              final allInFolder = folderNotes.isNotEmpty &&
                                  folderNotes.every((n) => ctrl.pinnedNotes
                                      .any((p) => p.id == n.id));
                              return MoscaroLiquidButton(
                                onPressed: folderNotes.isEmpty
                                    ? null
                                    : () {
                                        setState(() {
                                          if (allInFolder) {
                                            ctrl.pinnedNotes.removeWhere((p) =>
                                                folderNotes
                                                    .any((n) => n.id == p.id));
                                          } else {
                                            for (final n in folderNotes) {
                                              if (!ctrl.pinnedNotes
                                                  .any((p) => p.id == n.id)) {
                                                ctrl.pinnedNotes.add(n);
                                              }
                                            }
                                          }
                                        });
                                      },
                                label: '${f.name} · ${folderNotes.length}',
                                isSelected: allInFolder,
                                height: 28,
                                fontSize: 11.2,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isLight
                          ? Colors.black.withValues(alpha: 0.04)
                          : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: MoscaroTokens.borderSubtle,
                        width: 0.9,
                      ),
                    ),
                    child: Row(
                      children: [
                        SvgIcon(
                          name: 'search',
                          size: 14,
                          color: MoscaroTokens.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            onChanged: (v) => setState(() => _filter = v),
                            style: TextStyle(
                              color: MoscaroTokens.textPrimary,
                              fontSize: 12.8,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Filtrar notas por título ou tag...',
                              hintStyle: TextStyle(
                                color: MoscaroTokens.textSecondary,
                                fontSize: 12.5,
                              ),
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SizedBox(
                      height: 240,
                      child: MoscaroSleekScrollbar(
                        controller: _listScrollCtrl,
                        child: MoscaroSmoothScroll(
                          controller: _listScrollCtrl,
                          child: ListView.builder(
                            controller: _listScrollCtrl,
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final note = filtered[i];
                              final isPinned = ctrl.pinnedNotes
                                  .any((p) => p.id == note.id);
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  setState(() {
                                    if (isPinned) {
                                      ctrl.pinnedNotes
                                          .removeWhere((p) => p.id == note.id);
                                    } else {
                                      ctrl.pinnedNotes.add(note);
                                    }
                                  });
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7),
                                  child: Row(
                                    children: [
                                      AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 120),
                                        width: 18,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isPinned
                                              ? accent
                                              : Colors.transparent,
                                          border: Border.all(
                                            color: isPinned
                                                ? accent
                                                : MoscaroTokens.textSecondary
                                                    .withValues(alpha: 0.45),
                                            width: 1.3,
                                          ),
                                        ),
                                        child: isPinned
                                            ? const Center(
                                                child: SvgIcon(
                                                  name: 'check',
                                                  size: 11,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : null,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          note.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: MoscaroTokens.textPrimary,
                                            fontSize: 12.8,
                                            fontWeight: isPinned
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'A IA terá acesso automático ao índice RAG de todas as ${allNotes.length} notas ativas do workspace.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.8,
                        height: 1.45,
                        color: MoscaroTokens.textSecondary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: MoscaroLiquidButton(
                    onPressed: () => Navigator.of(context).pop(),
                    label: 'Concluir',
                    isPrimary: true,
                    height: 34,
                    fontSize: 12.5,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                  ),
                ),
              ],
            ),
          ).moscaroV2(
            borderRadius: 22,
            blurSigma: theme.blurSigma,
            enableBlur: theme.enableModalsBlur,
          ),
        ),
      ),
    );
  }
}
