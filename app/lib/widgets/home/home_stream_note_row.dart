import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../note_models.dart';
import '../svg_icon.dart';

/// Linha limpa de nota para o layout Stream + Pills.
/// Quando selecionada, renderiza um realce em Liquid Glass (GlassContainer).
/// 1 clique seleciona/abre o morph da prévia; duplo clique abre a nota direto.
class HomeStreamNoteRow extends StatefulWidget {
  final NoteDocument note;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  const HomeStreamNoteRow({
    super.key,
    required this.note,
    required this.isSelected,
    required this.onTap,
    required this.onDoubleTap,
  });

  @override
  State<HomeStreamNoteRow> createState() => _HomeStreamNoteRowState();
}

class _HomeStreamNoteRowState extends State<HomeStreamNoteRow> {
  bool _isHovered = false;
  DateTime? _lastTapAt;

  void _handleTap() {
    final now = DateTime.now();
    final isDoubleTap = _lastTapAt != null &&
        now.difference(_lastTapAt!) <= const Duration(milliseconds: 320);

    if (isDoubleTap) {
      _lastTapAt = null;
      widget.onDoubleTap();
      return;
    }

    _lastTapAt = now;
    widget.onTap();
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inMinutes < 2) return 'Agora';
    if (diff.inMinutes < 60) return 'Há ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Há ${diff.inHours} h';
    if (diff.inDays < 7) return 'Há ${diff.inDays} d';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month';
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isSplit = widget.note.noteType == NoteType.splitMedia;

    final rowContent = Row(
      children: [
        SvgIcon(
          name: isSplit ? 'axis_rotate' : 'pen',
          size: 15,
          color: widget.isSelected
              ? accent
              : (isLight ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            widget.note.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w500,
              color: widget.isSelected
                  ? (isLight ? const Color(0xFF0F172A) : Colors.white)
                  : MoscaroTokens.textPrimary,
            ),
          ),
        ),
        if (widget.note.isFavorite) ...[
          SvgIcon(
            name: 'star',
            size: 12,
            color: accent.withValues(alpha: 0.85),
          ),
          const SizedBox(width: 10),
        ],
        Text(
          _formatDate(widget.note.updatedAt),
          style: TextStyle(
            fontSize: 12,
            color: widget.isSelected
                ? accent.withValues(alpha: 0.92)
                : MoscaroTokens.textSecondary,
          ),
        ),
      ],
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: _handleTap,
        child: widget.isSelected
            ? GlassContainer(
                settings: MoscaroGlassPreset.surface(),
                shape: const LiquidRoundedSuperellipse(borderRadius: 14),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: rowContent,
              )
            : AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: _isHovered
                      ? (isLight ? const Color(0x0A0F172A) : const Color(0x0DFFFFFF))
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: rowContent,
              ),
      ),
    );
  }
}
