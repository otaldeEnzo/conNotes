import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../note_models.dart';
import '../svg_icon.dart';
import 'home_note_hover_preview.dart';

/// Painel de prévia Liquid Glass exibido após o morph de divisão da lista.
/// Renderiza o preview vetorial real (traços + cards) usando HomeNoteHoverPreview,
/// além do resumo, tags e ações secundárias da nota selecionada.
class HomeNotePreviewPane extends StatelessWidget {
  final NoteDocument note;
  final int slideDirection;
  final VoidCallback onClose;
  final VoidCallback onOpen;
  final VoidCallback onFavoriteToggle;
  final VoidCallback onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  const HomeNotePreviewPane({
    super.key,
    required this.note,
    required this.slideDirection,
    required this.onClose,
    required this.onOpen,
    required this.onFavoriteToggle,
    required this.onRename,
    required this.onDuplicate,
    required this.onDelete,
  });

  String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final min = date.minute.toString().padLeft(2, '0');
    return '$day/$month às $hour:$min';
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final summary = note.aiSummary?.trim() ?? '';

    return RepaintBoundary(
      child: GlassContainer(
        useOwnLayer: false,
        settings: MoscaroGlassPreset.surface(),
        shape: const LiquidRoundedSuperellipse(borderRadius: 24),
        padding: const EdgeInsets.all(20),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 140),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) {
          final offset = Offset(0.0, 0.025 * slideDirection);
          return ScaleTransition(
            scale: Tween<double>(begin: 0.985, end: 1.0).animate(anim),
            child: SlideTransition(
              position: Tween<Offset>(begin: offset, end: Offset.zero).animate(anim),
              child: child,
            ),
          );
        },
        child: Column(
          key: ValueKey('preview_${note.id}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabeçalho: badge de tipo + botão fechar
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isLight ? 0.12 : 0.16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.35),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgIcon(
                        name: note.noteType == NoteType.splitMedia ? 'axis_rotate' : 'pen',
                        size: 12,
                        color: accent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        note.noteType == NoteType.splitMedia ? 'Tela Dividida' : 'Canvas Infinito',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                MoscaroLiquidButton(
                  onPressed: onClose,
                  iconName: 'x',
                  height: 30,
                  width: 30,
                  padding: EdgeInsets.zero,
                  isCircle: true,
                  useOwnLayer: true,
                  tooltip: 'Fechar prévia (Esc)',
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Título e metadados
            Text(
              note.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: MoscaroTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Atualizado em ${_formatDate(note.updatedAt)} · ${note.strokes.length} traços · ${note.cards.length} blocos',
              style: TextStyle(
                fontSize: 12,
                color: MoscaroTokens.textSecondary,
              ),
            ),
            const SizedBox(height: 14),

            // Preview vetorial real do Canvas (isolado em RepaintBoundary)
            Expanded(
              child: RepaintBoundary(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final Widget preview = HomeNoteHoverPreview(
                      note: note,
                      width: constraints.maxWidth,
                      height: constraints.maxHeight,
                      enableGlassWrapper: false,
                    );
                    return preview;
                  },
                ),
              ),
            ),

            if (summary.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                summary,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: MoscaroTokens.textSecondary,
                ),
              ),
            ],

            if (note.tags.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in note.tags.take(8))
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: isLight ? const Color(0x0D0F172A) : const Color(0x12FFFFFF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow,
                        ),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          fontSize: 12,
                          color: MoscaroTokens.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),

            // Ações secundárias + CTA Principal
            GlassBackdropGroup(
              child: Row(
              children: [
                MoscaroLiquidButton(
                  onPressed: onFavoriteToggle,
                  iconName: 'star',
                  isSelected: note.isFavorite,
                  height: 36,
                  width: 36,
                  padding: EdgeInsets.zero,
                  borderRadius: 11,
                  useOwnLayer: true,
                  tooltip: note.isFavorite ? 'Remover favorito' : 'Favoritar',
                ),
                const SizedBox(width: 8),
                MoscaroLiquidButton(
                  onPressed: onRename,
                  iconName: 'edit',
                  height: 36,
                  width: 36,
                  padding: EdgeInsets.zero,
                  borderRadius: 11,
                  useOwnLayer: true,
                  tooltip: 'Renomear',
                ),
                const SizedBox(width: 8),
                MoscaroLiquidButton(
                  onPressed: onDuplicate,
                  iconName: 'copy',
                  height: 36,
                  width: 36,
                  padding: EdgeInsets.zero,
                  borderRadius: 11,
                  useOwnLayer: true,
                  tooltip: 'Duplicar',
                ),
                const SizedBox(width: 8),
                MoscaroLiquidButton(
                  onPressed: onDelete,
                  iconName: 'trash',
                  height: 36,
                  width: 36,
                  padding: EdgeInsets.zero,
                  borderRadius: 11,
                  useOwnLayer: true,
                  tooltip: 'Mover para a lixeira',
                ),
                const Spacer(),
                MoscaroLiquidButton(
                  onPressed: onOpen,
                  iconName: 'arrow_right',
                  label: 'Abrir Nota',
                  isPrimary: true,
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  borderRadius: 19,
                  useOwnLayer: true,
                ),
              ],
            ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}
