import 'dart:convert';
import 'dart:math' as math;
import '../models/table_models.dart';
import 'table_formula_engine.dart';

/// Utilitário puro para detectar, converter e serializar tabelas nativas
/// (`TableCardData`) a partir de Markdown (`| col | ... |`) ou blocos ````table`.
class TableMarkdownParser {
  TableMarkdownParser._();

  static final RegExp _separatorCellRegex = RegExp(r'^:?-+:?$');

  /// Verifica se uma linha corresponde ao separador de cabeçalho Markdown (`| --- | :---: |`).
  static bool isTableSeparatorLine(String line) {
    final trimmed = line.trim();
    if (!trimmed.contains('|') || !trimmed.contains('-')) return false;
    final cells = _splitPipeRow(trimmed);
    if (cells.isEmpty) return false;
    for (final cell in cells) {
      final cleaned = cell.trim();
      if (cleaned.isEmpty || !_separatorCellRegex.hasMatch(cleaned)) {
        return false;
      }
    }
    return true;
  }

  /// Verifica se uma linha parece ser uma linha de tabela Markdown com delimitadores `|`.
  static bool isTableRowLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || !trimmed.contains('|')) return false;
    // Evita confundir expressões matemáticas com valor absoluto (`|x| = 5`) com linha de tabela
    final pipeCount = '|'.allMatches(trimmed).length;
    if (trimmed.startsWith('|') && !trimmed.endsWith('|') && pipeCount <= 2) {
      return false;
    }
    if (pipeCount < 2 && !trimmed.startsWith('|') && !trimmed.endsWith('|')) {
      return false;
    }
    return _splitPipeRow(trimmed).isNotEmpty;
  }

  /// Verifica se um bloco de texto já segmentado é um bloco cercado ````table`.
  static bool isFencedTableBlock(String block) {
    final trimmed = block.trim();
    return trimmed.startsWith('```table');
  }

  /// Verifica se um bloco de texto representa uma tabela nativa (Markdown ou ````table`).
  static bool isNativeTableBlock(String block) {
    final trimmed = block.trim();
    if (trimmed.isEmpty) return false;
    if (isFencedTableBlock(trimmed)) return true;

    final lines = trimmed
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) return false;
    return isTableRowLine(lines[0]) && isTableSeparatorLine(lines[1]);
  }

  /// Converte um bloco Markdown ou ````table` em `TableCardData` já avaliado pelo motor de fórmulas.
  static TableCardData? parse(String rawBlock) {
    var trimmed = rawBlock.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('```table')) {
      trimmed = trimmed
          .replaceFirst(RegExp(r'^```table[^\n]*\n?'), '')
          .replaceFirst(RegExp(r'\n?```\s*$'), '')
          .trim();
    }
    if (trimmed.isEmpty) return null;

    TableCardData? parsed;
    if (trimmed.startsWith('{')) {
      parsed = _tryParseJson(trimmed);
    }
    parsed ??= _tryParseMarkdownPipeTable(trimmed);
    if (parsed == null) return null;

    return TableFormulaEngine.evaluateTable(parsed);
  }

  /// Serializa `TableCardData` de volta para tabela Markdown preservando `rawInput` (incluindo fórmulas).
  static String toMarkdownBlock(TableCardData data) {
    final colCount = data.columns.length;
    if (colCount == 0) return '';

    String escapeCell(String text) {
      return text
          .replaceAll('\r\n', ' ')
          .replaceAll('\n', ' ')
          .replaceAll('|', r'\|')
          .trim();
    }

    final buffer = StringBuffer();
    buffer.writeln('| ${data.columns.map(escapeCell).join(' | ')} |');
    buffer.writeln('| ${List.filled(colCount, '---').join(' | ')} |');

    for (final row in data.rows) {
      final cells = <String>[];
      for (var c = 0; c < colCount; c++) {
        final raw = c < row.length ? row[c].rawInput : '';
        cells.add(escapeCell(raw));
      }
      buffer.writeln('| ${cells.join(' | ')} |');
    }

    return buffer.toString().trimRight();
  }

  static final RegExp _lineBreakRegex = RegExp(r'<br\s*/?>|\n', caseSensitive: false);

  /// Estima a altura de uma linha de tabela considerando quebras `<br>`, frações LaTeX e `fontSize`.
  static double estimateRowHeight(
    List<String> cellTexts, {
    double fontSize = 12.0,
  }) {
    final effectiveFont = fontSize.clamp(9.0, 28.0);
    double maxRowH = math.max(28.0, effectiveFont * 2.25);

    for (final text in cellTexts) {
      final trimmed = text.trim();
      if (trimmed.isEmpty) continue;
      final lines = trimmed.split(_lineBreakRegex).length;
      final hasTallMath = trimmed.contains(r'\frac') ||
          trimmed.contains(r'\dfrac') ||
          trimmed.contains(r'\sum') ||
          trimmed.contains(r'\int');
      final double lineStep = effectiveFont * (hasTallMath ? 2.05 : 1.48);
      final double candidate = lines * lineStep + (hasTallMath ? 14.0 : 10.0);
      if (candidate > maxRowH) {
        maxRowH = candidate;
      }
    }
    return maxRowH;
  }

  /// Estima a altura ideal em pixels para renderizar a tabela embutida sem cortes.
  static double estimateHeight(TableCardData data, {double fontSize = 12.0}) {
    double totalHeight = estimateRowHeight(data.columns, fontSize: fontSize);
    for (final row in data.rows) {
      totalHeight += estimateRowHeight(
        row.map((c) => c.displayValue).toList(),
        fontSize: fontSize,
      );
    }
    return (totalHeight + 16.0).clamp(112.0, 560.0);
  }

  /// Estima a largura mínima confortável para a tabela.
  static double estimateWidth(TableCardData data) {
    final cols = math.max(1, data.columns.length);
    return (34.0 + cols * 108.0).clamp(280.0, 760.0);
  }

  static TableCardData? _tryParseJson(String jsonSource) {
    try {
      final decoded = jsonDecode(jsonSource);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);

      final rawColumns = (map['columns'] as List?)
              ?.map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList() ??
          const <String>[];

      final rawRowsList = map['rows'] as List? ?? const [];
      final rows = <List<TableCellData>>[];
      int maxCols = rawColumns.length;

      for (final rawRow in rawRowsList) {
        if (rawRow is! List) continue;
        maxCols = math.max(maxCols, rawRow.length);
        final rowCells = <TableCellData>[];
        for (final cell in rawRow) {
          if (cell is Map) {
            rowCells.add(TableCellData.fromJson(Map<String, dynamic>.from(cell)));
          } else {
            final text = cell?.toString() ?? '';
            rowCells.add(TableCellData(rawInput: text, displayValue: text));
          }
        }
        rows.add(rowCells);
      }

      if (maxCols == 0) return null;

      final columns = List<String>.generate(
        maxCols,
        (i) => i < rawColumns.length
            ? rawColumns[i]
            : String.fromCharCode(65 + (i % 26)),
      );

      final normalizedRows = rows.isEmpty
          ? [List<TableCellData>.generate(maxCols, (_) => const TableCellData())]
          : rows
              .map(
                (r) => List<TableCellData>.generate(
                  maxCols,
                  (c) => c < r.length ? r[c] : const TableCellData(),
                ),
              )
              .toList();

      final rawWidths = (map['columnWidths'] as List?)
              ?.map((e) => (e as num?)?.toDouble())
              .toList() ??
          const <double?>[];

      return TableCardData(
        columns: columns,
        rows: normalizedRows,
        columnWidths: rawWidths,
        selectedColX: (map['selectedColX'] as num?)?.toInt().clamp(0, maxCols - 1) ?? 0,
        selectedColY: (map['selectedColY'] as num?)?.toInt().clamp(0, maxCols - 1) ??
            (maxCols > 1 ? 1 : 0),
      );
    } catch (_) {
      return null;
    }
  }

  static TableCardData? _tryParseMarkdownPipeTable(String source) {
    final lines = source
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) return null;
    if (!isTableRowLine(lines[0]) || !isTableSeparatorLine(lines[1])) {
      return null;
    }

    final headerCells = _splitPipeRow(lines[0]).map(_unescapeCell).toList();
    if (headerCells.isEmpty) return null;

    final colCount = headerCells.length;
    final rows = <List<TableCellData>>[];

    for (var i = 2; i < lines.length; i++) {
      if (!lines[i].contains('|')) break;
      final parsedCells = _splitPipeRow(lines[i]).map(_unescapeCell).toList();
      final rowCells = List<TableCellData>.generate(colCount, (c) {
        final raw = c < parsedCells.length ? parsedCells[c] : '';
        return TableCellData(rawInput: raw, displayValue: raw);
      });
      rows.add(rowCells);
    }

    if (rows.isEmpty) {
      rows.add(List<TableCellData>.generate(colCount, (_) => const TableCellData()));
    }

    return TableCardData(
      columns: headerCells,
      rows: rows,
      selectedColX: 0,
      selectedColY: colCount > 1 ? 1 : 0,
    );
  }

  static List<String> _splitPipeRow(String line) {
    final cells = <String>[];
    final current = StringBuffer();
    bool escaped = false;

    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (escaped) {
        current.write(ch);
        escaped = false;
        continue;
      }
      if (ch == r'\' && i + 1 < line.length && line[i + 1] == '|') {
        escaped = true;
        continue;
      }
      if (ch == '|') {
        cells.add(current.toString().trim());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    cells.add(current.toString().trim());

    if (cells.isNotEmpty && line.trimLeft().startsWith('|') && cells.first.isEmpty) {
      cells.removeAt(0);
    }
    if (cells.isNotEmpty && line.trimRight().endsWith('|') && cells.last.isEmpty) {
      cells.removeLast();
    }
    return cells;
  }

  static String _unescapeCell(String cell) {
    return cell.replaceAll(r'\|', '|').trim();
  }
}
