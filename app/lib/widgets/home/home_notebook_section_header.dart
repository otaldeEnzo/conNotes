import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../svg_icon.dart';

/// Cabeçalho recolhível de seção na lista da Tela Inicial (Favoritas, Caderno ou Notas Independentes).
/// Suporta clique direito (context menu), modo bulk select, highlight de drop (drag & drop)
/// e mantém contagem e botão "+" sempre alinhados na borda direita da linha.
class HomeNotebookSectionHeader extends StatefulWidget {
  final String title;
  final int count;
  final String iconName;
  final Color? accentColor;
  final bool isCollapsed;
  final bool isBulkMode;
  final bool isSelected;
  final bool isDropTarget;
  final VoidCallback onToggleCollapse;
  final VoidCallback? onAddNote;
  final VoidCallback? onBulkToggle;
  final ValueChanged<TapUpDetails>? onSecondaryTapUp;

  const HomeNotebookSectionHeader({
    super.key,
    required this.title,
    required this.count,
    required this.iconName,
    this.accentColor,
    required this.isCollapsed,
    this.isBulkMode = false,
    this.isSelected = false,
    this.isDropTarget = false,
    required this.onToggleCollapse,
    this.onAddNote,
    this.onBulkToggle,
    this.onSecondaryTapUp,
  });

  @override
  State<HomeNotebookSectionHeader> createState() =>
      _HomeNotebookSectionHeaderState();
}

class _HomeNotebookSectionHeaderState extends State<HomeNotebookSectionHeader> {
  bool _isHovered = false;

  void _handleTap() {
    final kb = HardwareKeyboard.instance;
    if (widget.onBulkToggle != null &&
        (kb.isControlPressed || kb.isMetaPressed)) {
      widget.onBulkToggle!();
      return;
    }
    widget.onToggleCollapse();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final themeAccent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final effectiveAccent = widget.accentColor ?? themeAccent;

    Color bgColor = Colors.transparent;
    if (widget.isDropTarget) {
      bgColor = themeAccent.withValues(alpha: isLight ? 0.14 : 0.18);
    } else if (widget.isSelected) {
      bgColor = themeAccent.withValues(alpha: isLight ? 0.10 : 0.14);
    } else if (_isHovered) {
      bgColor = isLight ? const Color(0x080F172A) : const Color(0x0AFFFFFF);
    }

    final border = widget.isDropTarget
        ? Border.all(color: themeAccent.withValues(alpha: 0.78), width: 1.2)
        : widget.isSelected
            ? Border.all(color: themeAccent.withValues(alpha: 0.42), width: 0.9)
            : Border.all(color: Colors.transparent, width: 0.9);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        onSecondaryTapUp: widget.onSecondaryTapUp,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: border,
          ),
          child: Row(
            children: [
              if (widget.isBulkMode && widget.onBulkToggle != null) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onBulkToggle,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 130),
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: widget.isSelected
                          ? themeAccent
                          : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.isSelected
                            ? themeAccent
                            : MoscaroTokens.textSecondary.withValues(alpha: 0.45),
                        width: 1.2,
                      ),
                    ),
                    child: widget.isSelected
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
                const SizedBox(width: 8),
              ],
              AnimatedRotation(
                turns: widget.isCollapsed ? -0.25 : 0.0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: SvgIcon(
                  name: 'chevron_down',
                  size: 13,
                  color: MoscaroTokens.textSecondary.withValues(alpha: 0.78),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 2.5,
                height: 13,
                decoration: BoxDecoration(
                  color: effectiveAccent.withValues(
                    alpha: widget.isCollapsed ? 0.45 : 0.85,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              SvgIcon(
                name: widget.iconName,
                size: 13.5,
                color: effectiveAccent.withValues(alpha: 0.9),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: MoscaroTokens.textPrimary.withValues(alpha: 0.92),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${widget.count}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: MoscaroTokens.textSecondary.withValues(alpha: 0.72),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 24,
                height: 24,
                child: widget.onAddNote == null
                    ? const SizedBox.shrink()
                    : AnimatedScale(
                        scale: _isHovered && !widget.isDropTarget ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 140),
                        curve: Curves.easeOutCubic,
                        child: IgnorePointer(
                          ignoring: !_isHovered || widget.isDropTarget,
                          child: MoscaroLiquidButton(
                            onPressed: widget.onAddNote,
                            iconName: 'plus',
                            height: 24,
                            width: 24,
                            padding: EdgeInsets.zero,
                            isCircle: true,
                            useOwnLayer: true,
                            tooltip: 'Nova nota em ${widget.title}',
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
