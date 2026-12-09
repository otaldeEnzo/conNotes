import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

/// Renderizador de conteúdo rico para células e cabeçalhos de tabelas nativas.
/// Suporta múltiplas expressões LaTeX inline (`$...$`, `\(...\)`), quebras `<br>`,
/// negrito (`**...**`), itálico (`*...*`) e código inline (`` `...` ``),
/// herdando `fontFamily` e `fontSize` do card pai.
class TableRichCellView extends StatelessWidget {
  final String text;
  final String fontFamily;
  final double fontSize;
  final Color textColor;
  final Color? codeBackgroundColor;
  final FontWeight baseFontWeight;

  static final RegExp _lineBreakRegex = RegExp(r'<br\s*/?>|\n', caseSensitive: false);
  static final RegExp _inlineTokenRegex = RegExp(
    r'(\$\$(?:\\\$|[^\$])+\$\$|\$(?:\\\$|[^\$])+\$|\\\((?:\\\)|[\s\S])+?\\\)|`[^`]+`|\*\*[^\*]+\*\*|\*[^\*]+\*)',
  );

  const TableRichCellView({
    super.key,
    required this.text,
    required this.fontFamily,
    required this.fontSize,
    required this.textColor,
    this.codeBackgroundColor,
    this.baseFontWeight = FontWeight.normal,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const SizedBox.shrink();
    }

    final lines = trimmed
        .split(_lineBreakRegex)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (lines.isEmpty) {
      return const SizedBox.shrink();
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const ClampingScrollPhysics(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var idx = 0; idx < lines.length; idx++)
            Padding(
              padding: EdgeInsets.only(bottom: idx + 1 < lines.length ? 2.0 : 0.0),
              child: Text.rich(
                TextSpan(
                  children: _parseInlineSpans(lines[idx]),
                ),
                softWrap: false,
                overflow: TextOverflow.visible,
              ),
            ),
        ],
      ),
    );
  }

  List<InlineSpan> _parseInlineSpans(String line) {
    final spans = <InlineSpan>[];
    final baseStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      fontWeight: baseFontWeight,
      color: textColor,
      height: 1.28,
    );

    int lastEnd = 0;
    for (final match in _inlineTokenRegex.allMatches(line)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(
          text: line.substring(lastEnd, match.start),
          style: baseStyle,
        ));
      }

      final token = match.group(0)!;
      if ((token.startsWith(r'$$') && token.endsWith(r'$$') && token.length > 4) ||
          (token.startsWith(r'$') && token.endsWith(r'$') && token.length > 2) ||
          (token.startsWith(r'\(') && token.endsWith(r'\)') && token.length > 4)) {
        final String tex;
        if (token.startsWith(r'$$')) {
          tex = token.substring(2, token.length - 2).trim();
        } else if (token.startsWith(r'\(')) {
          tex = token.substring(2, token.length - 2).trim();
        } else {
          tex = token.substring(1, token.length - 1).trim();
        }

        if (tex.isNotEmpty) {
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Math.tex(
                tex,
                mathStyle: MathStyle.text,
                textStyle: TextStyle(
                  fontSize: (fontSize * 1.04).clamp(10.0, 32.0),
                  color: textColor,
                ),
                onErrorFallback: (_) => Text(
                  token,
                  style: baseStyle.copyWith(fontFamily: 'JetBrains Mono'),
                ),
              ),
            ),
          );
        }
      } else if (token.startsWith('**') && token.endsWith('**') && token.length > 4) {
        final inner = token.substring(2, token.length - 2);
        spans.addAll(_parseInlineSpansWithWeight(inner, FontWeight.w700, baseStyle));
      } else if (token.startsWith('*') && token.endsWith('*') && token.length > 2) {
        final inner = token.substring(1, token.length - 1);
        spans.add(TextSpan(
          text: inner,
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ));
      } else if (token.startsWith('`') && token.endsWith('`') && token.length > 2) {
        final inner = token.substring(1, token.length - 1);
        spans.add(TextSpan(
          text: inner,
          style: baseStyle.copyWith(
            fontFamily: 'JetBrains Mono',
            fontSize: (fontSize * 0.92).clamp(9.5, 28.0),
            backgroundColor: codeBackgroundColor ?? textColor.withValues(alpha: 0.08),
          ),
        ));
      } else {
        spans.add(TextSpan(text: token, style: baseStyle));
      }

      lastEnd = match.end;
    }

    if (lastEnd < line.length) {
      spans.add(TextSpan(
        text: line.substring(lastEnd),
        style: baseStyle,
      ));
    }

    return spans;
  }

  List<InlineSpan> _parseInlineSpansWithWeight(
    String text,
    FontWeight weight,
    TextStyle baseStyle,
  ) {
    if (!text.contains(r'$') && !text.contains(r'\(')) {
      return [
        TextSpan(
          text: text,
          style: baseStyle.copyWith(fontWeight: weight),
        ),
      ];
    }
    final innerSpans = _parseInlineSpans(text);
    return innerSpans.map((span) {
      if (span is TextSpan) {
        return TextSpan(
          text: span.text,
          children: span.children,
          style: (span.style ?? baseStyle).copyWith(fontWeight: weight),
        );
      }
      return span;
    }).toList();
  }
}
