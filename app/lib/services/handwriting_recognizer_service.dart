import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../ffi/native_bridge.dart';
import 'platform_ink_recognizer_service.dart';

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
  bool _modelLoaded = false;

  /// Garante que o modelo Zinnia `assets/models/math_crohme.model` esteja carregado em memória
  /// e inicia o aquecimento do reconhecedor nativo da plataforma (Android ML Kit / Apple Vision).
  Future<void> ensureModelLoaded() async {
    if (_modelLoaded) return;
    _modelLoaded = true;
    if (PlatformInkRecognizerService.instance.isSupportedPlatform) {
      unawaited(PlatformInkRecognizerService.instance.ensureModelReady());
    }
    try {
      final data = await rootBundle.load('assets/models/math_crohme.model');
      initZinniaModel(data.buffer.asUint8List());
    } catch (e) {
      debugPrint('[HandwritingRecognizerService] Falha ao carregar math_crohme.model: $e');
    }
  }

  /// Retorna `true` se o Windows possui Handwriting Language Pack instalado (WinRT).
  bool get hasWindowsInk {
    if (!Platform.isWindows) return false;
    return _cachedHasWindowsInk ??= ConnotesNativeBridge.instance.hasWindowsInk();
  }

  /// Retorna `true` se a plataforma atual possui reconhecedor de escrita nativo do SO
  /// (WinRT no Windows, ML Kit no Android, Vision no iOS/macOS).
  bool get hasNativePlatformInk =>
      hasWindowsInk || PlatformInkRecognizerService.instance.isSupportedPlatform;

  /// Indica quando a UI deve exibir guias sutis (Comb Box) dentro da célula
  /// para caracteres separados (Linux ou Windows sem Language Pack).
  bool get needsCombBox => !hasNativePlatformInk;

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
    await ensureModelLoaded();

    if (PlatformInkRecognizerService.instance.isSupportedPlatform) {
      final nativeRes = await PlatformInkRecognizerService.instance.recognizeStrokes(
        strokes: strokes,
        cellWidth: cellWidth,
        cellHeight: cellHeight,
        columnHint: columnHint,
      );
      if (nativeRes != null && nativeRes.text.isNotEmpty) {
        return TableCellRecognitionResult(
          text: nativeRes.text,
          candidates: nativeRes.candidates,
          engine: nativeRes.engine,
          usedFallback: false,
        );
      }
    }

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

  /// Reconhece fórmulas STEM 2D (frações, expoentes, integrais, matrizes)
  /// diretamente via Zinnia + DRACULAE no núcleo Rust (`rust_draculae_v2`), sem ONNX/LLM.
  Future<Map<String, dynamic>?> recognizeFormulaStrokes(
    List<List<Offset>> strokes,
  ) async {
    if (strokes.isEmpty) return null;
    await ensureModelLoaded();
    final serialized = strokes
        .where((s) => s.isNotEmpty)
        .map((s) => s.map((p) => <double>[p.dx, p.dy]).toList(growable: false))
        .toList(growable: false);
    if (serialized.isEmpty) return null;
    return ConnotesNativeBridge.instance.hwrRecognizeStrokes({
      'strokes': serialized,
    });
  }
}
