import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import 'selection_models.dart';
import 'svg_icon.dart';

/// Sub-Barra Flutuante de Seleção (Vidro Líquido Moscaro v2).
/// Surge centralizada acima da Toolbar quando a ferramenta de seleção está ativa.
class SelectionSubBar extends StatelessWidget {
  final bool isVisible;
  final SelectionType activeType;
  final ValueChanged<SelectionType> onSelectType;
  final Axis direction;

  const SelectionSubBar({
    super.key,
    required this.isVisible,
    required this.activeType,
    required this.onSelectType,
    this.direction = Axis.horizontal,
  });

  @override
  Widget build(BuildContext context) {
    final isHorizontal = direction == Axis.horizontal;

    return IgnorePointer(
      ignoring: !isVisible,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 100),
        opacity: isVisible ? 1.0 : 0.0,
        child: Container(
                height: isHorizontal ? 32 : null,
                width: isHorizontal ? null : 32,
                padding: isHorizontal
                    ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                    : const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                child: Flex(
                  direction: direction,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 1. Botão Retângulo
                    _SelectionTypeButton(
                      type: SelectionType.rectangle,
                      label: 'Retângulo',
                      assetName: 'select_rect',
                      isSelected: activeType == SelectionType.rectangle,
                      isHorizontal: isHorizontal,
                      onTap: () => onSelectType(SelectionType.rectangle),
                    ),
                    SizedBox(width: isHorizontal ? 4 : 0, height: isHorizontal ? 0 : 4),

                    Container(
                      width: isHorizontal ? 1 : 16,
                      height: isHorizontal ? 16 : 1,
                      color: Colors.white12,
                    ),
                    SizedBox(width: isHorizontal ? 4 : 0, height: isHorizontal ? 0 : 4),

                    // 2. Botão Laço Livre
                    _SelectionTypeButton(
                      type: SelectionType.lasso,
                      label: 'Laço',
                      assetName: 'select_lasso',
                      isSelected: activeType == SelectionType.lasso,
                      isHorizontal: isHorizontal,
                      onTap: () => onSelectType(SelectionType.lasso),
                    ),
                  ],
                ),
              ).moscaroV2(
                borderRadius: MoscaroTokens.radiusPill,
                padding: EdgeInsets.zero,
                useOwnLayer: false,
              ),
          ),
        );
  }
}

class _SelectionTypeButton extends StatefulWidget {
  final SelectionType type;
  final String label;
  final String assetName;
  final bool isSelected;
  final bool isHorizontal;
  final VoidCallback onTap;

  const _SelectionTypeButton({
    required this.type,
    required this.label,
    required this.assetName,
    required this.isSelected,
    this.isHorizontal = true,
    required this.onTap,
  });

  @override
  State<_SelectionTypeButton> createState() => _SelectionTypeButtonState();
}

class _SelectionTypeButtonState extends State<_SelectionTypeButton> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final double scale = _isPressed ? 0.92 : (_isHovered ? 1.04 : 1.0);

    return Tooltip(
      message: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () {
            if (_isPressed) setState(() => _isPressed = false);
          },
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: widget.isHorizontal
                  ? const EdgeInsets.symmetric(horizontal: 8, vertical: 2)
                  : const EdgeInsets.all(4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: widget.isSelected
                    ? MoscaroTokens.auroraBlue.withValues(alpha: 0.18)
                    : (_isHovered ? Colors.white.withValues(alpha: 0.06) : Colors.transparent),
                border: Border.all(
                  color: widget.isSelected ? MoscaroTokens.auroraBlue : Colors.transparent,
                  width: 1.0,
                ),
                boxShadow: widget.isSelected
                    ? [
                        BoxShadow(
                          color: MoscaroTokens.auroraBlue.withValues(alpha: 0.3),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgIcon(
                    assetName: widget.assetName,
                    size: 14,
                    color: widget.isSelected ? MoscaroTokens.auroraBlue : Colors.white70,
                  ),
                  if (widget.isHorizontal) ...[
                    const SizedBox(width: 4),
                    Text(
                      widget.label,
                      style: TextStyle(
                        color: widget.isSelected ? Colors.white : Colors.white60,
                        fontSize: 11.5,
                        fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
