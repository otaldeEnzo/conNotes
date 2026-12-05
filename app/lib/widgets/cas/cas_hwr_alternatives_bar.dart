import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../svg_icon.dart';

/// Barra de alternativas Top-3 do Beam Search no padrao Moscaro v2.
/// Permite trocar a interpretacao LaTeX reconhecida com 1 toque sem
/// precisar redesenhar ou acionar IA na nuvem.
class CasHwrAlternativesBar extends StatelessWidget {
  final String activeLatex;
  final String primaryLatex;
  final List<String> alternatives;
  final Color accent;
  final bool isLight;
  final ValueChanged<String> onSelect;

  const CasHwrAlternativesBar({
    super.key,
    required this.activeLatex,
    required this.primaryLatex,
    required this.alternatives,
    required this.accent,
    required this.isLight,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final options = <String>[
      if (primaryLatex.trim().isNotEmpty) primaryLatex.trim(),
      ...alternatives.map((e) => e.trim()).where((e) => e.isNotEmpty),
    ];
    final unique = <String>[];
    for (final opt in options) {
      if (!unique.contains(opt)) {
        unique.add(opt);
      }
      if (unique.length >= 4) break;
    }

    // Exibe apenas quando ha pelo menos 1 alternativa diferente da principal
    if (unique.length < 2) {
      return const SizedBox.shrink();
    }

    final normalizedActive = activeLatex.trim();

    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SvgIcon(
                name: 'sparkles',
                size: 11.5,
                color: MoscaroTokens.iconInactive,
              ),
              const SizedBox(width: 5),
              Text(
                'Alternativas de reconhecimento (1 toque)',
                style: TextStyle(
                  color: MoscaroTokens.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (int i = 0; i < unique.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  _AlternativePill(
                    latex: unique[i],
                    selected: unique[i] == normalizedActive,
                    accent: accent,
                    isLight: isLight,
                    onTap: () => onSelect(unique[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlternativePill extends StatefulWidget {
  final String latex;
  final bool selected;
  final Color accent;
  final bool isLight;
  final VoidCallback onTap;

  const _AlternativePill({
    required this.latex,
    required this.selected,
    required this.accent,
    required this.isLight,
    required this.onTap,
  });

  @override
  State<_AlternativePill> createState() => _AlternativePillState();
}

class _AlternativePillState extends State<_AlternativePill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = widget.selected || _hovered;
    final bgColor = widget.selected
        ? widget.accent.withValues(alpha: 0.18)
        : (_hovered
            ? widget.accent.withValues(alpha: 0.09)
            : (widget.isLight
                ? Colors.black.withValues(alpha: 0.04)
                : Colors.white.withValues(alpha: 0.05)));
    final borderColor = highlighted
        ? widget.accent.withValues(alpha: widget.selected ? 0.72 : 0.42)
        : (widget.isLight
            ? MoscaroTokens.borderSubtle
            : MoscaroTokens.borderGlow);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: borderColor,
              width: widget.selected ? 1.0 : 0.75,
            ),
          ),
          child: Math.tex(
            widget.latex,
            textStyle: TextStyle(
              color: widget.selected
                  ? MoscaroTokens.textPrimary
                  : MoscaroTokens.textSecondary,
              fontSize: 12.5,
            ),
            onErrorFallback: (_) => Text(
              widget.latex,
              style: TextStyle(
                color: widget.selected
                    ? MoscaroTokens.textPrimary
                    : MoscaroTokens.textSecondary,
                fontSize: 11.5,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
