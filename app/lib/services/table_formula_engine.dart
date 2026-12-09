import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/table_models.dart';
import 'cas/graph_ffi_service.dart';
import 'settings_service.dart';
import '../widgets/settings_models.dart';

/// Motor híbrido de avaliação de fórmulas para o Card de Tabela / Planilha Científica.
/// Suporta agregações (=SUM, =AVG, =MIN, =MAX, =COUNT), referências de célula (=A1, =A1:B4),
/// detecção de ciclos (#CYCLE!) e expressões matemáticas via avaliador numérico.
class TableFormulaEngine {
  static final RegExp _cellRefRegex = RegExp(r'\b([A-Za-z]+)([1-9][0-9]*)\b');
  static final RegExp _aggRegex = RegExp(
    r'^(SUM|AVG|AVERAGE|MIN|MAX|COUNT)\s*\(\s*([A-Za-z]+[1-9][0-9]*)\s*:\s*([A-Za-z]+[1-9][0-9]*)\s*\)$',
    caseSensitive: false,
  );

  /// Recalcula todas as células da tabela e retorna um novo [TableCardData].
  static TableCardData evaluateTable(TableCardData data) {
    final rowCount = data.rows.length;
    final colCount = data.columns.length;
    final cache = <String, String>{};
    final errors = <String, String>{};
    final visiting = <String>{};

    String cellKey(int r, int c) => '$r:$c';

    ({int row, int col})? parseRef(String ref) {
      final m = RegExp(r'^([A-Za-z]+)([1-9][0-9]*)$').firstMatch(ref.trim());
      if (m == null) return null;
      final colLetters = m.group(1)!.toUpperCase();
      final rowNum = int.tryParse(m.group(2)!);
      if (rowNum == null) return null;
      var colIdx = 0;
      for (var i = 0; i < colLetters.length; i++) {
        colIdx = colIdx * 26 + (colLetters.codeUnitAt(i) - 64);
      }
      colIdx -= 1;
      final rowIdx = rowNum - 1;
      if (rowIdx < 0 || rowIdx >= rowCount || colIdx < 0 || colIdx >= colCount) {
        return null;
      }
      return (row: rowIdx, col: colIdx);
    }

    String evalCell(int r, int c) {
      final key = cellKey(r, c);
      if (cache.containsKey(key)) return cache[key]!;
      if (visiting.contains(key)) {
        errors[key] = '#CYCLE!';
        return '#CYCLE!';
      }

      final raw = data.rows[r][c].rawInput.trim();
      if (!raw.startsWith('=')) {
        cache[key] = raw;
        return raw;
      }

      visiting.add(key);
      final expr = raw.substring(1).trim();
      String result;

      try {
        final aggMatch = _aggRegex.firstMatch(expr);
        if (aggMatch != null) {
          final fn = aggMatch.group(1)!.toUpperCase();
          final start = parseRef(aggMatch.group(2)!);
          final end = parseRef(aggMatch.group(3)!);
          if (start == null || end == null) {
            errors[key] = '#REF!';
            result = '#REF!';
          } else {
            final rMin = math.min(start.row, end.row);
            final rMax = math.max(start.row, end.row);
            final cMin = math.min(start.col, end.col);
            final cMax = math.max(start.col, end.col);
            final vals = <double>[];
            var cycleHit = false;
            for (var rr = rMin; rr <= rMax; rr++) {
              for (var cc = cMin; cc <= cMax; cc++) {
                final vStr = evalCell(rr, cc);
                if (vStr == '#CYCLE!') {
                  cycleHit = true;
                  break;
                }
                final v = _tryParseCellNumber(vStr);
                if (v != null && v.isFinite) vals.add(v);
              }
              if (cycleHit) break;
            }
            if (cycleHit) {
              errors[key] = '#CYCLE!';
              result = '#CYCLE!';
            } else {
              result = _formatNumber(_computeAggregate(fn, vals));
            }
          }
        } else {
          var substituted = expr;
          var refError = false;
          var cycleError = false;

          substituted = substituted.replaceAllMapped(_cellRefRegex, (m) {
            final pos = parseRef(m.group(0)!);
            if (pos == null) {
              refError = true;
              return '0';
            }
            final vStr = evalCell(pos.row, pos.col);
            if (vStr == '#CYCLE!') {
              cycleError = true;
              return '0';
            }
            final v = _tryParseCellNumber(vStr);
            if (v == null) {
              refError = true;
              return '0';
            }
            return '($v)';
          });

          if (cycleError) {
            errors[key] = '#CYCLE!';
            result = '#CYCLE!';
          } else if (refError) {
            errors[key] = '#REF!';
            result = '#REF!';
          } else {
            final normalized = substituted.replaceAllMapped(
              RegExp(r'(\d),(\d)'),
              (m) => '${m.group(1)}.${m.group(2)}',
            );
            final res = GraphFfiService.instance.evaluateExplicit2D(
              expression: normalized,
              xMin: 0.0,
              xMax: 1.0,
            );
            if (res.ys.isNotEmpty &&
                res.ys.first != null &&
                res.ys.first!.isFinite) {
              result = _formatNumber(res.ys.first!);
            } else {
              final mathPrefixMatch = RegExp(
                r'^([0-9.,+\-*/^()\s]+?)(\s+[A-Za-zÀ-ÿ].*)$',
              ).firstMatch(expr);
              if (mathPrefixMatch != null) {
                final mathPart = mathPrefixMatch
                    .group(1)!
                    .trim()
                    .replaceAllMapped(
                      RegExp(r'(\d),(\d)'),
                      (m) => '${m.group(1)}.${m.group(2)}',
                    );
                final suffix = mathPrefixMatch.group(2)!.trim();
                final prefixRes = GraphFfiService.instance.evaluateExplicit2D(
                  expression: mathPart,
                  xMin: 0.0,
                  xMax: 1.0,
                );
                if (prefixRes.ys.isNotEmpty &&
                    prefixRes.ys.first != null &&
                    prefixRes.ys.first!.isFinite) {
                  result = '${_formatNumber(prefixRes.ys.first!)} $suffix';
                } else {
                  errors[key] = '#ERR!';
                  result = '#ERR!';
                }
              } else {
                errors[key] = '#ERR!';
                result = '#ERR!';
              }
            }
          }
        }
      } catch (_) {
        errors[key] = '#ERR!';
        result = '#ERR!';
      } finally {
        visiting.remove(key);
      }

      cache[key] = result;
      return result;
    }

    final nextRows = <List<TableCellData>>[];
    for (var r = 0; r < rowCount; r++) {
      final rowCells = <TableCellData>[];
      for (var c = 0; c < colCount; c++) {
        final cell = data.rows[r][c];
        final val = evalCell(r, c);
        final err = errors[cellKey(r, c)];
        rowCells.add(
          cell.copyWith(
            displayValue: val,
            hasError: err != null,
            errorMessage: err,
            clearError: err == null,
          ),
        );
      }
      nextRows.add(rowCells);
    }

    return data.copyWith(rows: nextRows);
  }

  static double _computeAggregate(String fn, List<double> vals) {
    if (vals.isEmpty) return 0.0;
    switch (fn) {
      case 'SUM':
        return vals.fold(0.0, (a, b) => a + b);
      case 'AVG':
      case 'AVERAGE':
        return vals.fold(0.0, (a, b) => a + b) / vals.length;
      case 'MIN':
        return vals.reduce(math.min);
      case 'MAX':
        return vals.reduce(math.max);
      case 'COUNT':
        return vals.length.toDouble();
      default:
        return 0.0;
    }
  }

  static String _formatNumber(double v) {
    if (!v.isFinite) return '#ERR!';
    if ((v - v.roundToDouble()).abs() < 1e-9) {
      return v.round().toString();
    }
    return double.parse(v.toStringAsFixed(6)).toString();
  }

  /// Extrai pares (X, Y) numéricos das colunas selecionadas para plotagem/regressão.
  static List<Offset> extractPointPairs(TableCardData data) {
    if (data.rows.isEmpty || data.columns.isEmpty) return const [];
    final cx = data.selectedColX.clamp(0, data.columns.length - 1);
    final cy = data.selectedColY.clamp(0, data.columns.length - 1);
    final points = <Offset>[];
    for (final row in data.rows) {
      if (cx >= row.length || cy >= row.length) continue;
      final x = row[cx].numericValue;
      final y = row[cy].numericValue;
      if (x != null && y != null && x.isFinite && y.isFinite) {
        points.add(Offset(x, y));
      }
    }
    return points;
  }

  static double? _tryParseCellNumber(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (SettingsService.instance.currentSettings.decimalSeparator ==
        DecimalSeparatorMode.comma) {
      return double.tryParse(trimmed.replaceAll(',', '.'));
    }
    return double.tryParse(trimmed);
  }
}
