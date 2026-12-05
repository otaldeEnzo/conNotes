import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../ffi/native_bridge.dart';
import '../../models/cas_models.dart';
import '../handwriting_recognizer_service.dart';
import 'math_hwr_model_manager.dart';

/// Servico FFI de alto nivel para avaliacao simbolica/numerica (CAS)
/// e reconhecimento offline de escrita/imagem matematica (HWR via ONNX Runtime) em Rust.
class CasFfiService {
  CasFfiService._();
  static final CasFfiService instance = CasFfiService._();

  bool get isNativeAvailable => ConnotesNativeBridge.instance.isCasSymbolsAvailable;

  CasSolveResult solve({
    required String expression,
    CasOperation operation = CasOperation.auto,
    String variable = 'x',
    CasAngleMode angleMode = CasAngleMode.rad,
  }) {
    final trimmed = expression.trim();
    if (trimmed.isEmpty) {
      return const CasSolveResult(
        success: false,
        parsedLatex: '',
        resultLatex: '',
        resultPlain: '',
        resolvedOperation: 'auto',
        error: 'Digite ou selecione uma expressao matematica.',
      );
    }

    final payload = <String, dynamic>{
      'expression': trimmed,
      'operation': operation.name,
      'variable': variable,
      'angle_mode': angleMode.name,
    };

    final jsonMap = ConnotesNativeBridge.instance.casSolve(payload);
    if (jsonMap != null) {
      return CasSolveResult.fromJson(jsonMap);
    }

    return _pureDartArithmeticFallback(trimmed);
  }

  Future<MathRecognitionResult> recognizeStrokes(
    List<List<Offset>> strokes, {
    required Rect canvasBounds,
  }) async {
    if (strokes.isEmpty) {
      return MathRecognitionResult(
        latex: '',
        confidence: 0.0,
        source: MathRecognitionSource.manual,
        canvasBounds: canvasBounds,
        engine: 'empty',
      );
    }

    await HandwritingRecognizerService.instance.ensureModelLoaded();
    final modelDir = await MathHwrModelManager.instance
        .getBestModelDirectoryForStrokes();
    final serialized = strokes
        .map((stroke) => stroke.map((pt) => [pt.dx, pt.dy]).toList())
        .toList();

    final resp = await Isolate.run(() {
      return ConnotesNativeBridge.instance.hwrRecognizeStrokes({
        'strokes': serialized,
        if (modelDir != null) 'model_dir': modelDir,
      });
    });

    return _mapHwrResponse(
      resp,
      source: MathRecognitionSource.handwriting,
      canvasBounds: canvasBounds,
    );
  }

  Future<MathRecognitionResult> recognizeRgbaImage(
    Uint8List rgbaBytes,
    int width,
    int height, {
    required Rect canvasBounds,
  }) async {
    if (rgbaBytes.isEmpty || width <= 0 || height <= 0) {
      return MathRecognitionResult(
        latex: '',
        confidence: 0.0,
        source: MathRecognitionSource.manual,
        canvasBounds: canvasBounds,
        engine: 'empty',
      );
    }

    await HandwritingRecognizerService.instance.ensureModelLoaded();
    final modelDir = await MathHwrModelManager.instance
        .getBestModelDirectoryForImage();
    final b64 = base64Encode(rgbaBytes);

    final resp = await Isolate.run(() {
      return ConnotesNativeBridge.instance.hwrRecognizeStrokes({
        'strokes': const <List<List<double>>>[],
        'image_rgba_base64': b64,
        'image_width': width,
        'image_height': height,
        if (modelDir != null) 'model_dir': modelDir,
      });
    });

    return _mapHwrResponse(
      resp,
      source: MathRecognitionSource.image,
      canvasBounds: canvasBounds,
    );
  }

  MathRecognitionResult _mapHwrResponse(
    Map<String, dynamic>? resp, {
    required MathRecognitionSource source,
    required Rect canvasBounds,
  }) {
    if (resp != null) {
      final rawAlts = resp['alternatives'];
      final alternatives = rawAlts is List
          ? rawAlts.whereType<String>().where((s) => s.trim().isNotEmpty).toList()
          : const <String>[];
      return MathRecognitionResult(
        latex: resp['latex'] as String? ?? '',
        confidence: (resp['confidence'] as num?)?.toDouble() ?? 0.5,
        source: source,
        detectedDegrees: resp['detected_degrees'] as bool? ?? false,
        detectedGeometry: resp['detected_geometry'] as String?,
        canvasBounds: canvasBounds,
        engine: resp['engine'] as String? ?? 'rust_stroke_tier_a',
        alternatives: alternatives,
        error: resp['error'] as String?,
      );
    }

    return MathRecognitionResult(
      latex: '',
      confidence: 0.0,
      source: source,
      canvasBounds: canvasBounds,
      engine: 'dart_fallback',
    );
  }

  /// Fallback minimo usado apenas quando a biblioteca nativa Rust nao esta carregada
  /// (ex: testes headless sem DLL).
  CasSolveResult _pureDartArithmeticFallback(String expr) {
    final hasDeg = expr.contains('°') || expr.contains(r'\circ');
    final clean = expr.replaceAll(' ', '');
    final basic = RegExp(r'^(-?\d+(?:\.\d+)?)([\+\-\*/\^])(-?\d+(?:\.\d+)?)$').firstMatch(clean);
    if (basic != null) {
      final a = double.tryParse(basic.group(1)!);
      final op = basic.group(2)!;
      final b = double.tryParse(basic.group(3)!);
      if (a != null && b != null) {
        double? val;
        if (op == '+') val = a + b;
        if (op == '-') val = a - b;
        if (op == '*') val = a * b;
        if (op == '/' && b.abs() > 1e-12) val = a / b;
        if (op == '^') val = math.pow(a, b).toDouble();
        if (val != null) {
          final text = val == val.roundToDouble() ? val.round().toString() : val.toString();
          return CasSolveResult(
            success: true,
            parsedLatex: expr,
            resultLatex: text,
            resultPlain: text,
            numericValue: text,
            resolvedOperation: 'evaluate',
            detectedDegrees: hasDeg,
            steps: [
              CasStep(
                title: 'Avaliacao aritmetica',
                latex: '$expr = $text',
                explanation: 'Modo fallback Dart (motor nativo indisponivel)',
              ),
            ],
          );
        }
      }
    }

    return CasSolveResult(
      success: false,
      parsedLatex: expr,
      resultLatex: '',
      resultPlain: '',
      resolvedOperation: 'error',
      detectedDegrees: hasDeg,
      error: 'Motor nativo connotes_core indisponivel para avaliacao simbolica completa.',
    );
  }
}
