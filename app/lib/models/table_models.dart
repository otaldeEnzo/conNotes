/// Dados de uma célula individual da Planilha Científica Híbrida.
class TableCellData {
  final String rawInput;
  final String displayValue;
  final bool hasError;
  final String? errorMessage;

  const TableCellData({
    this.rawInput = '',
    this.displayValue = '',
    this.hasError = false,
    this.errorMessage,
  });

  bool get isFormula => rawInput.trim().startsWith('=');

  double? get numericValue => double.tryParse(displayValue.trim());

  TableCellData copyWith({
    String? rawInput,
    String? displayValue,
    bool? hasError,
    String? errorMessage,
    bool clearError = false,
  }) {
    return TableCellData(
      rawInput: rawInput ?? this.rawInput,
      displayValue: displayValue ?? this.displayValue,
      hasError: clearError ? false : (hasError ?? this.hasError),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'rawInput': rawInput,
      'displayValue': displayValue,
      if (hasError) 'hasError': true,
      if (errorMessage != null) 'errorMessage': errorMessage,
    };
  }

  factory TableCellData.fromJson(Map<String, dynamic> json) {
    final raw = (json['rawInput'] as String?) ?? '';
    return TableCellData(
      rawInput: raw,
      displayValue: (json['displayValue'] as String?) ?? raw,
      hasError: (json['hasError'] as bool?) ?? false,
      errorMessage: json['errorMessage'] as String?,
    );
  }
}

/// Estado completo de um Card de Tabela / Planilha Científica.
class TableCardData {
  final List<String> columns;
  final List<List<TableCellData>> rows;
  final List<double?> columnWidths;
  final int selectedColX;
  final int selectedColY;

  const TableCardData({
    required this.columns,
    required this.rows,
    this.columnWidths = const [],
    this.selectedColX = 0,
    this.selectedColY = 1,
  });

  factory TableCardData.initial({int rowCount = 4, int colCount = 3}) {
    final cols = List<String>.generate(
      colCount,
      (i) => String.fromCharCode(65 + (i % 26)),
    );
    final rows = List<List<TableCellData>>.generate(
      rowCount,
      (_) => List<TableCellData>.generate(
        colCount,
        (_) => const TableCellData(),
      ),
    );
    return TableCardData(
      columns: cols,
      rows: rows,
      selectedColX: 0,
      selectedColY: colCount > 1 ? 1 : 0,
    );
  }

  TableCardData copyWith({
    List<String>? columns,
    List<List<TableCellData>>? rows,
    List<double?>? columnWidths,
    int? selectedColX,
    int? selectedColY,
  }) {
    return TableCardData(
      columns: columns ?? this.columns,
      rows: rows ?? this.rows,
      columnWidths: columnWidths ?? this.columnWidths,
      selectedColX: selectedColX ?? this.selectedColX,
      selectedColY: selectedColY ?? this.selectedColY,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'columns': columns,
      'rows': rows.map((r) => r.map((c) => c.toJson()).toList()).toList(),
      if (columnWidths.any((w) => w != null)) 'columnWidths': columnWidths,
      'selectedColX': selectedColX,
      'selectedColY': selectedColY,
    };
  }

  factory TableCardData.fromJson(Map<String, dynamic> json) {
    final rawCols = (json['columns'] as List<dynamic>? ?? const ['A', 'B', 'C'])
        .map((e) => e.toString())
        .toList();
    final rawRows = (json['rows'] as List<dynamic>? ?? const []).map((r) {
      final list = r as List<dynamic>? ?? const [];
      return list
          .map((c) => TableCellData.fromJson(Map<String, dynamic>.from(c as Map)))
          .toList();
    }).toList();
    final rawWidths = (json['columnWidths'] as List<dynamic>? ?? const [])
        .map((e) => (e as num?)?.toDouble())
        .toList();

    return TableCardData(
      columns: rawCols.isEmpty ? const ['A', 'B', 'C'] : rawCols,
      rows: rawRows.isEmpty ? TableCardData.initial().rows : rawRows,
      columnWidths: rawWidths,
      selectedColX: (json['selectedColX'] as num?)?.toInt() ?? 0,
      selectedColY: (json['selectedColY'] as num?)?.toInt() ?? 1,
    );
  }
}
