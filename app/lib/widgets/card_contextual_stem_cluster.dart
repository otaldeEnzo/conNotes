import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'svg_icon.dart';

/// Cluster contextual animado para inserção rápida de expressões STEM (LaTeX)
/// ou cores de marca-texto dinâmicas a partir do tema ativo.
class CardContextualStemCluster extends StatelessWidget {
  final bool isLatex;
  final bool hasSelection;
  final Axis direction;
  final Function(String snippet)? onInsertSnippet;
  final Function(Color? color)? onApplyHighlightColor;

  const CardContextualStemCluster({
    super.key,
    required this.isLatex,
    required this.hasSelection,
    this.direction = Axis.horizontal,
    this.onInsertSnippet,
    this.onApplyHighlightColor,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final divider = Container(
          width: direction == Axis.horizontal ? 1 : 16,
          height: direction == Axis.horizontal ? 16 : 1,
          color: theme.accentPrimary.withValues(alpha: 0.45),
        );

        return AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 140),
            opacity: 1.0,
            child: Flex(
              direction: direction,
              mainAxisSize: MainAxisSize.min,
              children: [
                divider,
                SizedBox(
                  width: direction == Axis.horizontal ? 6 : 0,
                  height: direction == Axis.vertical ? 6 : 0,
                ),
                if (hasSelection)
                  ..._buildHighlightQuickActions(theme)
                else
                  ..._buildLatexQuickActions(theme),
                SizedBox(
                  width: direction == Axis.horizontal ? 6 : 0,
                  height: direction == Axis.vertical ? 6 : 0,
                ),
                divider,
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildLatexQuickActions(dynamic theme) {
    final actions = [
      (mathStr: r'\frac{a}{b}', snippet: r'\frac{a}{b}', tooltip: 'Fração'),
      (mathStr: r'\sqrt{x}', snippet: r'\sqrt{x}', tooltip: 'Raiz quadrada'),
      (mathStr: r'\sum', snippet: r'\sum_{i=1}^{n}', tooltip: 'Somatório'),
      (mathStr: r'\int', snippet: r'\int_{a}^{b}', tooltip: 'Integral'),
      (mathStr: r'x^2', snippet: r'^{2}', tooltip: 'Sobrescrito (Potência)'),
      (mathStr: r'x_i', snippet: r'_{i}', tooltip: 'Subscrito (Índice)'),
    ];

    final isHorizontal = direction == Axis.horizontal;

    return actions.map((act) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.0, vertical: 2.0),
        child: Tooltip(
          message: act.tooltip,
          child: InkWell(
            onTap: () => onInsertSnippet?.call(act.snippet),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              width: isHorizontal ? null : 28,
              height: 28,
              constraints: isHorizontal ? const BoxConstraints(minWidth: 26) : null,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                color: Colors.transparent,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Math.tex(
                  act.mathStr,
                  textStyle: TextStyle(
                    color: MoscaroTokens.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  onErrorFallback: (_) => Text(
                    act.mathStr,
                    style: TextStyle(
                      color: MoscaroTokens.textPrimary,
                      fontSize: 11,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _buildHighlightQuickActions(dynamic theme) {
    final colors = [
      theme.calloutWarningColor,
      theme.calloutConceptColor,
      theme.calloutTipColor,
      theme.calloutTheoremColor,
    ];

    return [
      ...colors.map((c) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3.0, vertical: 2.0),
          child: GestureDetector(
            onTap: () => onApplyHighlightColor?.call(c),
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: c.withValues(alpha: 0.65),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1.2),
              ),
            ),
          ),
        );
      }),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.0),
        child: Tooltip(
          message: 'Remover marca-texto',
          child: InkWell(
            onTap: () => onApplyHighlightColor?.call(null),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(3.0),
              child: SvgIcon(name: 'trash', size: 12, color: MoscaroTokens.iconInactive),
            ),
          ),
        ),
      ),
    ];
  }
}
