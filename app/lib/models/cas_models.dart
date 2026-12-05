import 'package:flutter/material.dart';

/// Operacoes suportadas pelo Motor CAS Local em Rust.
enum CasOperation {
  auto,
  solve,
  simplify,
  differentiate,
  integrate,
  limit,
  evaluate,
  factor,
  expand,
}

/// Modo angular usado pelo Motor CAS Local.
enum CasAngleMode {
  rad,
  deg,
}

/// Um passo estruturado na resolucao passo a passo do CAS.
class CasStep {
  final String title;
  final String latex;
  final String explanation;

  const CasStep({
    required this.title,
    required this.latex,
    required this.explanation,
  });

  factory CasStep.fromJson(Map<String, dynamic> json) {
    return CasStep(
      title: json['title'] as String? ?? '',
      latex: json['latex'] as String? ?? '',
      explanation: json['explanation'] as String? ?? '',
    );
  }
}

/// Resposta completa do Motor CAS Local.
class CasSolveResult {
  final bool success;
  final String parsedLatex;
  final String resultLatex;
  final String resultPlain;
  final String? numericValue;
  final String resolvedOperation;
  final bool detectedDegrees;
  final bool usedNumericFallback;
  final List<String> detectedVariables;
  final List<CasStep> steps;
  final String? error;

  const CasSolveResult({
    required this.success,
    required this.parsedLatex,
    required this.resultLatex,
    required this.resultPlain,
    this.numericValue,
    required this.resolvedOperation,
    this.detectedDegrees = false,
    this.usedNumericFallback = false,
    this.detectedVariables = const [],
    this.steps = const [],
    this.error,
  });

  factory CasSolveResult.fromJson(Map<String, dynamic> json) {
    final rawSteps = json['steps'] as List<dynamic>? ?? const [];
    final rawVars = json['detected_variables'] as List<dynamic>? ?? const [];
    return CasSolveResult(
      success: json['success'] as bool? ?? false,
      parsedLatex: json['parsed_latex'] as String? ?? '',
      resultLatex: json['result_latex'] as String? ?? '',
      resultPlain: json['result_plain'] as String? ?? '',
      numericValue: json['numeric_value'] as String?,
      resolvedOperation: json['resolved_operation'] as String? ?? 'auto',
      detectedDegrees: json['detected_degrees'] as bool? ?? false,
      usedNumericFallback: json['used_numeric_fallback'] as bool? ?? false,
      detectedVariables: rawVars.whereType<String>().toList(),
      steps: rawSteps
          .whereType<Map<String, dynamic>>()
          .map(CasStep.fromJson)
          .toList(),
      error: json['error'] as String?,
    );
  }
}

/// Regiao selecionada na tela pelo usuario para o Motor CAS.
class MathRegionSelection {
  final Rect screenRect;
  final List<Offset> screenLassoPoints;
  final bool isLasso;

  const MathRegionSelection({
    required this.screenRect,
    this.screenLassoPoints = const [],
    this.isLasso = false,
  });
}

/// Origem do reconhecimento matematico na regiao selecionada.
enum MathRecognitionSource {
  card,
  handwriting,
  image,
  mixed,
  manual,
}

/// Resultado da identificacao de expressao em uma regiao do canvas.
class MathRecognitionResult {
  final String latex;
  final double confidence;
  final MathRecognitionSource source;
  final bool detectedDegrees;
  final String? detectedGeometry;
  final Rect canvasBounds;
  final String engine;
  final List<String> alternatives;
  final String? error;

  const MathRecognitionResult({
    required this.latex,
    required this.confidence,
    required this.source,
    this.detectedDegrees = false,
    this.detectedGeometry,
    required this.canvasBounds,
    this.engine = 'rust_stroke_tier_a',
    this.alternatives = const [],
    this.error,
  });
}
