import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../svg_icon.dart';

/// Campo de busca integrado ao cabeçalho da cápsula "Notas" na Tela Inicial.
/// Quando `compact` é `true` (ex.: modo dividido com prévia aberta) e não há busca
/// ativa nem foco, recolhe em um botão circular de lupa.
class HomeNotesSearchBox extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final bool compact;

  const HomeNotesSearchBox({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    this.compact = false,
  });

  @override
  State<HomeNotesSearchBox> createState() => _HomeNotesSearchBoxState();
}

class _HomeNotesSearchBoxState extends State<HomeNotesSearchBox> {
  bool _isFocused = false;
  bool _isExpanded = false;

  @override
  void initState() {
    super.initState();
    _isFocused = widget.focusNode.hasFocus;
    widget.focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void didUpdateWidget(covariant HomeNotesSearchBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
      _isFocused = widget.focusNode.hasFocus;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      widget.controller.addListener(_onTextChange);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChange);
    super.dispose();
  }

  void _onFocusChange() {
    if (!mounted) return;
    setState(() {
      _isFocused = widget.focusNode.hasFocus;
      if (!_isFocused && widget.controller.text.isEmpty) {
        _isExpanded = false;
      }
    });
  }

  void _onTextChange() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final hasText = widget.controller.text.isNotEmpty;

    if (widget.compact && !_isExpanded && !_isFocused && !hasText) {
      return MoscaroLiquidButton(
        onPressed: () {
          setState(() => _isExpanded = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.focusNode.requestFocus();
          });
        },
        iconName: 'search',
        height: 32,
        width: 32,
        padding: EdgeInsets.zero,
        isCircle: true,
        useOwnLayer: true,
        tooltip: 'Buscar notas (Ctrl+K)',
      );
    }

    final double width = widget.compact ? 172 : 230;
    final bool useLiquid = MoscaroGlassQuality.current != GlassQuality.minimal;

    final Widget searchRow = Row(
        children: [
          SvgIcon(
            name: 'search',
            size: 13.5,
            color: _isFocused ? accent : MoscaroTokens.textSecondary.withValues(alpha: 0.7),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: widget.focusNode,
              onChanged: widget.onChanged,
              style: TextStyle(
                fontSize: 12.5,
                color: MoscaroTokens.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: 'Buscar notas, tags...',
                hintStyle: TextStyle(
                  fontSize: 12.5,
                  color: MoscaroTokens.textSecondary.withValues(alpha: 0.6),
                ),
              ),
            ),
          ),
          if (hasText)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () {
                  widget.controller.clear();
                  widget.onChanged('');
                  widget.focusNode.requestFocus();
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: SvgIcon(
                    name: 'x',
                    size: 12,
                    color: MoscaroTokens.textSecondary,
                  ),
                ),
              ),
            )
          else if (!_isFocused && !widget.compact)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: isLight
                    ? Colors.black.withValues(alpha: 0.06)
                    : Colors.white.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                'Ctrl+K',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: MoscaroTokens.textSecondary.withValues(alpha: 0.75),
                ),
              ),
            ),
        ],
      );

    if (useLiquid) {
      return AdaptiveGlass(
        useOwnLayer: true,
        quality: MoscaroGlassQuality.current,
        allowElevation: true,
        isInteractive: true,
        shape: const LiquidRoundedSuperellipse(borderRadius: 16),
        settings: MoscaroGlassPreset.buttonSurface(
          tintColor: _isFocused ? accent : null,
          isHovered: _isFocused,
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          width: width,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          child: searchRow,
        ),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: width,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: isLight
            ? Colors.black.withValues(alpha: _isFocused ? 0.06 : 0.04)
            : Colors.white.withValues(alpha: _isFocused ? 0.08 : 0.045),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isFocused
              ? accent.withValues(alpha: 0.55)
              : (isLight
                  ? Colors.black.withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.08)),
          width: _isFocused ? 1.0 : 0.7,
        ),
      ),
      child: searchRow,
    );
  }
}
