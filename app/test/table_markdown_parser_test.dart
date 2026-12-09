import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/models/canvas_card_model.dart';
import 'package:connotes_app/services/table_markdown_parser.dart';
import 'package:connotes_app/widgets/table/table_card_widget.dart';
import 'package:connotes_app/widgets/table/table_rich_cell_view.dart';

void main() {
  group('TableMarkdownParser', () {
    test('parses standard Markdown pipe table and evaluates formulas', () {
      const md = '''
| Item | Valor |
| :--- | ---: |
| A | 10 |
| B | 20 |
| Total | =SUM(B1:B2) |
''';

      expect(TableMarkdownParser.isNativeTableBlock(md), isTrue);

      final parsed = TableMarkdownParser.parse(md);
      expect(parsed, isNotNull);
      expect(parsed!.columns, ['Item', 'Valor']);
      expect(parsed.rows.length, 3);
      expect(parsed.rows[0][0].displayValue, 'A');
      expect(parsed.rows[2][1].rawInput, '=SUM(B1:B2)');
      expect(parsed.rows[2][1].displayValue, '30');
    });

    test('parses fenced ```table JSON block', () {
      const fenced = '''
```table
{
  "columns": ["t (s)", "v (m/s)"],
  "rows": [
    ["0", "0"],
    ["2", "9.8"]
  ]
}
```''';

      expect(TableMarkdownParser.isNativeTableBlock(fenced), isTrue);
      final parsed = TableMarkdownParser.parse(fenced);
      expect(parsed, isNotNull);
      expect(parsed!.columns, ['t (s)', 'v (m/s)']);
      expect(parsed.rows.length, 2);
      expect(parsed.rows[1][1].displayValue, '9.8');
    });

    test('serializes back to Markdown preserving raw formulas', () {
      const md = '''
| X | Y |
| --- | --- |
| 4 | =A1*2 |
''';
      final parsed = TableMarkdownParser.parse(md)!;
      final serialized = TableMarkdownParser.toMarkdownBlock(parsed);
      expect(serialized, contains('| X | Y |'));
      expect(serialized, contains('| 4 | =A1*2 |'));
    });

    test('does not misclassify isolated single-line math abs expression as table', () {
      expect(TableMarkdownParser.isTableRowLine('|x| = 5'), isFalse);
      expect(TableMarkdownParser.isNativeTableBlock('|x| = 5'), isFalse);
    });
  });

  group('CanvasCardModel mixed response with table', () {
    test('splits mixed AI response keeping table as atomic block in single card', () {
      const aiResponse = '''
## Resumo Comparativo
Veja os dados abaixo:

| Grandeza | Unidade |
| --- | --- |
| Força | N |
| Energia | J |

\$\$F = m \\cdot a\$\$
''';

      final blocks = CanvasCardModel.splitContentIntoBlocks(aiResponse);
      expect(blocks.length, 4);
      expect(blocks[0], '## Resumo Comparativo');
      expect(blocks[1], 'Veja os dados abaixo:');
      expect(TableMarkdownParser.isNativeTableBlock(blocks[2]), isTrue);
      expect(blocks[3], r'$$F = m \cdot a$$');

      final card = CanvasCardModel(
        id: 'card_test',
        title: 'Resumo',
        x: 0,
        y: 0,
        width: 440,
        height: 160,
        content: blocks.join('\n---\n'),
        isAutoFitHeight: true,
      );
      expect(card.calculateMinHeight(), greaterThan(220.0));
      expect(card.calculateMinWidth(), greaterThanOrEqualTo(380.0));
    });
  });

  group('TableRichCellView & TableCardWidget typography/LaTeX', () {
    testWidgets('renders multiple inline LaTeX expressions, bold and <br> in cells and headers',
        (tester) async {
      const md = r'''
| Forma | Centroide $(\bar{x}, \bar{y})$ |
| --- | --- |
| **Retângulo**<br>(base $b$, altura $h$) | $\bar{x} = \frac{b}{2}$<br>$\bar{y} = \frac{h}{2}$ |
''';
      final data = TableMarkdownParser.parse(md)!;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 640,
              height: 220,
              child: TableCardWidget(
                data: data,
                isSelected: false,
                fontFamily: 'Georgia',
                fontSize: 16.0,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Deve renderizar widgets Math.tex reais para cabeçalho e células (sem mostrar <br> ou ** crus)
      expect(find.byType(Math), findsWidgets);
      expect(find.byType(TableRichCellView), findsWidgets);
      expect(find.textContaining('<br>'), findsNothing);
      expect(find.textContaining('**Retângulo**'), findsNothing);
    });

    test('estimateHeight scales with <br>, \\frac and fontSize', () {
      const simpleMd = '''
| A | B |
| --- | --- |
| 1 | 2 |
| 3 | 4 |
''';
      const tallMd = r'''
| Forma | Centroide |
| --- | --- |
| **Retângulo**<br>(base $b$, altura $h$) | $\bar{x} = \frac{b}{2}$<br>$\bar{y} = \frac{h}{2}$ |
| **Triângulo**<br>(base $b$, altura $h$) | $\bar{x} = \frac{b}{3}$<br>$\bar{y} = \frac{h}{3}$ |
''';
      final simpleData = TableMarkdownParser.parse(simpleMd)!;
      final tallData = TableMarkdownParser.parse(tallMd)!;

      expect(
        TableMarkdownParser.estimateHeight(tallData, fontSize: 12.0),
        greaterThan(TableMarkdownParser.estimateHeight(simpleData, fontSize: 12.0)),
      );
      expect(
        TableMarkdownParser.estimateHeight(tallData, fontSize: 18.0),
        greaterThan(TableMarkdownParser.estimateHeight(tallData, fontSize: 12.0)),
      );
    });
  });
}
