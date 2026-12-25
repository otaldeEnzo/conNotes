import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../note_models.dart';
import '../svg_icon.dart';

/// Linha de nota dentro da aba Lixeira da Tela Inicial.
/// Suporta hover, seleção individual/bulk (Ctrl+Click, Shift+Click),
/// clique direito (menu de contexto) e botão rápido "Restaurar".
class HomeTrashNoteRow extends StatefulWidget {
  final NoteDocument note;
  final bool isBulkMode;
  final bool isBulkSelected;
  final VoidCallback onRestore;
  final VoidCallback onToggleBulk;
  final VoidCallback onShiftTap;
  final ValueChanged<TapUpDetails> onSecondaryTapUp;

  const HomeTrashNoteRow({
    super.key,
    required this.note,
    required this.isBulkMode,
    required this.isBulkSelected,
    required this.onRestore,
    required this.onToggleBulk,
    required this.onShiftTap,
    required this.onSecondaryTapUp,
  });

  @override
  State<HomeTrashNoteRow> createState() => _HomeTrashNoteRowState();
}

class _HomeTrashNoteRowState extends State<HomeTrashNoteRow> {
  bool _isHovered = false;

  void _handleTap() {
    final kb = HardwareKeyboard.instance;
    if (kb.isShiftPressed) {
      widget.onShiftTap();
      return;
    }
    if (kb.isControlPressed || kb.isMetaPressed || widget.isBulkMode) {
      widget.onToggleBulk();
      return;
    }
    widget.onToggleBulk();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    Color bgColor;
    if (widget.isBulkSelected) {
      bgColor = accent.withValues(alpha: isLight ? 0.14 : 0.18);
    } else if (_isHovered) {
      bgColor = isLight
          ? Colors.black.withValues(alpha: 0.055)
          : Colors.white.withValues(alpha: 0.065);
    } else {
      bgColor = isLight
          ? Colors.black.withValues(alpha: 0.03)
          : Colors.white.withValues(alpha: 0.04);
    }

    final borderColor = widget.isBulkSelected
        ? accent.withValues(alpha: 0.55)
        : (isLight
            ? Colors.black.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.06));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        onSecondaryTapUp: widget.onSecondaryTapUp,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: widget.isBulkSelected ? 1.0 : 0.8,
            ),
          ),
          child: Row(
            children: [
              if (widget.isBulkMode || _isHovered) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onToggleBulk,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: widget.isBulkSelected
                          ? accent
                          : Colors.transparent,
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
                ),
                const SizedBox(width: 10),
              ],
              SvgIcon(
                name: 'file',
                size: 14,
                color: widget.isBulkSelected
                    ? accent
                    : MoscaroTokens.textSecondary.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.note.title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: widget.isBulkSelected
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: MoscaroTokens.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 10),
              MoscaroLiquidButton(
                onPressed: widget.onRestore,
                iconName: 'restore',
                label: 'Restaurar',
                height: 28,
                borderRadius: 14,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                accentColor: accent,
                foregroundColor: accent,
                useOwnLayer: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
