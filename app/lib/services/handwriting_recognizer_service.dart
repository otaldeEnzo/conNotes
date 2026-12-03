import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import '../ffi/native_bridge.dart';

/// Resultado do reconhecimento offline de uma célula de tabela.
class TableCellRecognitionResult {
  final String text;
  final List<String> candidates;
  final String engine;
  final bool usedFallback;

  const TableCellRecognitionResult({
    required this.text,
    required this.candidates,
    required this.engine,
    required this.usedFallback,
  });
}

/// Serviço unificado de reconhecimento de tinta offline (sem redes neurais pesadas/LLMs).
///
/// Padroniza os tempos de debounce por contexto:
/// - [cellCommitDebounce]: 700 ms para substituir tinta por texto em células de tabela.
/// - [formulaPreviewDebounce]: 350 ms para preview silencioso de LaTeX no canvas.
class HandwritingRecognizerService {
  HandwritingRecognizerService._();
  static final HandwritingRecognizerService instance = HandwritingRecognizerService._();

  static const Duration cellCommitDebounce = Duration(milliseconds: 700);
  static const Duration formulaPreviewDebounce = Duration(milliseconds: 350);

  bool? _cachedHasWindowsInk;

  /// Retorna `true` se o Windows possui Handwriting Language Pack instalado (WinRT).
  bool get hasWindowsInk {
    if (!Platform.isWindows) return false;
    return _cachedHasWindowsInk ??= ConnotesNativeBridge.instance.hasWindowsInk();
  }

  /// Indica quando a UI deve exibir guias sutis (Comb Box) dentro da célula
  /// para caracteres separados (Linux, Android ou Windows sem Language Pack).
  bool get needsCombBox => !hasWindowsInk;

  /// Carrega os bytes de um modelo Zinnia `.model` para memória alinhada no núcleo Rust.
  bool initZinniaModel(Uint8List modelBytes) {
    return ConnotesNativeBridge.instance.initZinniaModel(modelBytes);
  }

  /// Reconhece os traços escritos dentro de uma célula de tabela.
  Future<TableCellRecognitionResult?> recognizeTableCell({
    required List<List<Offset>> strokes,
    String? columnHint,
    required double cellWidth,
    required double cellHeight,
  }) async {
    if (strokes.isEmpty) return null;
    final map = ConnotesNativeBridge.instance.recognizeTableCell(
      strokes: strokes,
      columnHint: columnHint,
      cellWidth: cellWidth,
      cellHeight: cellHeight,
    );
    if (map == null) return null;
    final text = (map['text'] as String?)?.trim() ?? '';
    if (text.isEmpty) return null;
    final rawCandidates = map['candidates'] as List<dynamic>? ?? const [];
    return TableCellRecognitionResult(
      text: text,
      candidates: rawCandidates.map((e) => e.toString()).toList(growable: false),
      engine: map['engine'] as String? ?? 'unknown',
      usedFallback: map['used_fallback'] as bool? ?? true,
    );
  }
}
