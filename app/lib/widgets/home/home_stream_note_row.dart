import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../note_models.dart';
import '../svg_icon.dart';

/// Linha limpa de nota para o layout Stream + Pills.
/// Quando selecionada para prévia, renderiza um realce em Liquid Glass (GlassContainer).
/// 1 clique seleciona/abre o morph da prévia instantaneamente (0ms);
/// duplo clique abre a nota direto; `Ctrl+Clique`/`Shift+Clique` fazem bulk select;
/// clique direito abre o menu de contexto.
class HomeStreamNoteRow extends StatefulWidget {
  final NoteDocument note;
  final bool isSelected;
  final bool isBulkMode;
  final bool isBulkSelected;
  final double leftIndent;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback? onFavoriteToggle;
  final VoidCallback? onCtrlTap;
  final VoidCallback? onShiftTap;
  final ValueChanged<TapUpDetails>? onSecondaryTapUp;

  const HomeStreamNoteRow({
    super.key,
    required this.note,
    required this.isSelected,
    this.isBulkMode = false,
    this.isBulkSelected = false,
    this.leftIndent = 0.0,
    required this.onTap,
    required this.onDoubleTap,
    this.onFavoriteToggle,
    this.onCtrlTap,
    this.onShiftTap,
    this.onSecondaryTapUp,
  });

  @override
  State<HomeStreamNoteRow> createState() => _HomeStreamNoteRowState();
}

class _HomeStreamNoteRowState extends State<HomeStreamNoteRow> {
  bool _isHovered = false;
  DateTime? _lastTapAt;

  void _handleTap() {
    final kb = HardwareKeyboard.instance;
    if (widget.onShiftTap != null && kb.isShiftPressed) {
      _lastTapAt = null;
      widget.onShiftTap!();
      return;
    }
    if (widget.onCtrlTap != null &&
        (kb.isControlPressed || kb.isMetaPressed || widget.isBulkMode)) {
      _lastTapAt = null;
      widget.onCtrlTap!();
      return;
    }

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
    final showStarButton = widget.onFavoriteToggle != null &&
        !widget.isBulkMode &&
        (_isHovered || widget.note.isFavorite);

    final rowContent = Row(
      children: [
        if (widget.isBulkMode) ...[
          AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: widget.isBulkSelected ? accent : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(
                color: widget.isBulkSelected
                    ? accent
                    : MoscaroTokens.textSecondary.withValues(alpha: 0.45),
                width: 1.2,
              ),
            ),
            child: widget.isBulkSelected
                ? Center(
                    child: SvgIcon(
                      name: 'check',
                      size: 10,
                      color: isLight ? Colors.white : Colors.black,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 10),
        ],
        SvgIcon(
          name: isSplit ? 'axis_rotate' : 'pen',
          size: 14.5,
          color: (widget.isSelected || widget.isBulkSelected)
              ? accent
              : (isLight ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            widget.note.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: (widget.isSelected || widget.isBulkSelected)
                  ? FontWeight.w600
                  : FontWeight.w500,
              color: (widget.isSelected || widget.isBulkSelected)
                  ? (isLight ? const Color(0xFF0F172A) : Colors.white)
                  : MoscaroTokens.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 16),
        if (showStarButton) ...[
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onFavoriteToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: SvgIcon(
                  name: 'star',
                  size: 12.5,
                  color: widget.note.isFavorite
                      ? accent.withValues(alpha: 0.92)
                      : MoscaroTokens.textSecondary.withValues(alpha: 0.45),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ] else if (widget.note.isFavorite) ...[
          SvgIcon(
            name: 'star',
            size: 12,
            color: accent.withValues(alpha: 0.85),
          ),
          const SizedBox(width: 10),
        ],
        SizedBox(
          width: 68,
          child: Text(
            _formatDate(widget.note.updatedAt),
            textAlign: TextAlign.right,
            maxLines: 1,
            style: TextStyle(
              fontSize: 12,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: (widget.isSelected || widget.isBulkSelected)
                  ? accent.withValues(alpha: 0.92)
                  : MoscaroTokens.textSecondary,
            ),
          ),
        ),
      ],
    );

    final horizontalLeft = 12.0 + widget.leftIndent;
    final bool useGlassHighlight = widget.isSelected && !widget.isBulkMode;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        onSecondaryTapUp: widget.onSecondaryTapUp,
        child: useGlassHighlight
            ? GlassContainer(
                useOwnLayer: false,
                settings: MoscaroGlassPreset.surface(),
                shape: const LiquidRoundedSuperellipse(borderRadius: 14),
                padding: EdgeInsets.fromLTRB(horizontalLeft, 10, 12, 10),
                child: rowContent,
              )
            : AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.fromLTRB(horizontalLeft, 10, 12, 10),
                decoration: BoxDecoration(
                  color: widget.isBulkSelected
                      ? accent.withValues(alpha: isLight ? 0.12 : 0.16)
                      : (_isHovered
                          ? (isLight
                              ? const Color(0x0A0F172A)
                              : const Color(0x0DFFFFFF))
                          : Colors.transparent),
                  borderRadius: BorderRadius.circular(14),
                  border: widget.isBulkSelected
                      ? Border.all(
                          color: accent.withValues(alpha: 0.45),
                          width: 0.9,
                        )
                      : null,
                ),
                child: rowContent,
              ),
      ),
    );
  }
}
