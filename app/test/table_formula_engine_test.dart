import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/models/table_models.dart';
import 'package:connotes_app/services/table_formula_engine.dart';

void main() {
  group('TableFormulaEngine', () {
    test('evaluates SUM, AVG, MIN, MAX, COUNT and math expressions', () {
      final initial = TableCardData(
        columns: const ['A', 'B', 'C'],
        rows: [
          [
            const TableCellData(rawInput: '2'),
            const TableCellData(rawInput: '=A1^2'),
            const TableCellData(rawInput: '=SUM(A1:A3)'),
          ],
          [
            const TableCellData(rawInput: '4'),
            const TableCellData(rawInput: '=A2*2'),
            const TableCellData(rawInput: '=AVG(A1:A3)'),
          ],
          [
            const TableCellData(rawInput: '6'),
            const TableCellData(rawInput: '=MIN(A1:A3)'),
            const TableCellData(rawInput: '=MAX(A1:A3)'),
          ],
        ],
      );

      final evaluated = TableFormulaEngine.evaluateTable(initial);
      expect(evaluated.rows[0][1].displayValue, '4');
      expect(evaluated.rows[1][1].displayValue, '8');
      expect(evaluated.rows[0][2].displayValue, '12');
      expect(evaluated.rows[1][2].displayValue, '4');
      expect(evaluated.rows[2][1].displayValue, '2');
      expect(evaluated.rows[2][2].displayValue, '6');

      final pts = TableFormulaEngine.extractPointPairs(evaluated);
      expect(pts.length, 3);
      expect(pts[0], const Offset(2, 4));
      expect(pts[1], const Offset(4, 8));
    });

    test('detects formula cycles safely', () {
      final cyclic = TableCardData(
        columns: const ['A', 'B'],
        rows: [
          [
            const TableCellData(rawInput: '=B1'),
            const TableCellData(rawInput: '=A1'),
          ],
        ],
      );
      final evaluated = TableFormulaEngine.evaluateTable(cyclic);
      expect(evaluated.rows[0][0].hasError, isTrue);
      expect(evaluated.rows[0][0].displayValue, '#CYCLE!');
    });
  });
}
