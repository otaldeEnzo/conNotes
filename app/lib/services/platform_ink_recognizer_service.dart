import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Resultado bruto retornado pelo canal nativo de escrita à mão
/// (ML Kit Digital Ink no Android, Apple Vision no iOS e macOS).
class PlatformInkResult {
  final String text;
  final List<String> candidates;
  final String engine;

  const PlatformInkResult({
    required this.text,
    required this.candidates,
    required this.engine,
  });
}

/// Ponte de reconhecimento de escrita nativo por plataforma para células de tabela.
///
/// - Android: Google ML Kit Digital Ink Recognition (download sob demanda de idioma).
/// - iOS / macOS: Apple Vision (`VNRecognizeTextRequest`), nativo do SO (0 MB extras).
/// - Windows: tratado diretamente via WinRT no núcleo Rust (`cell_recognizer.rs`).
/// - Linux: sem API nativa — cai automaticamente para Zinnia/DRACULAE em Rust.
class PlatformInkRecognizerService {
  PlatformInkRecognizerService._({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'connotes/native_ink';
  static final PlatformInkRecognizerService instance =
      PlatformInkRecognizerService._();

  @visibleForTesting
  factory PlatformInkRecognizerService.forTesting(MethodChannel channel) {
    return PlatformInkRecognizerService._(channel: channel);
  }

  final MethodChannel _channel;
  bool _warmupTriggered = false;

  /// Retorna `true` nas plataformas que usam o canal nativo `connotes/native_ink`.
  bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  }

  /// Dispara o pré-carregamento/download silencioso do modelo nativo (relevante no Android).
  Future<bool> ensureModelReady({String languageTag = 'pt'}) async {
    if (!isSupportedPlatform) return false;
    if (_warmupTriggered) return true;
    _warmupTriggered = true;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'ensureModelDownloaded',
        <String, dynamic>{'languageTag': languageTag},
      );
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Reconhece traços escritos em uma célula usando o motor nativo da plataforma.
  Future<PlatformInkResult?> recognizeStrokes({
    required List<List<Offset>> strokes,
    required double cellWidth,
    required double cellHeight,
    String? columnHint,
    String languageTag = 'pt',
    @visibleForTesting bool bypassPlatformCheck = false,
  }) async {
    if (!bypassPlatformCheck && !isSupportedPlatform) return null;
    final serialized = strokes
        .where((s) => s.isNotEmpty)
        .map((s) => s.map((p) => <double>[p.dx, p.dy]).toList(growable: false))
        .toList(growable: false);
    if (serialized.isEmpty) return null;

    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'recognizeStrokes',
        <String, dynamic>{
          'strokes': serialized,
          'cellWidth': cellWidth,
          'cellHeight': cellHeight,
          'languageTag': languageTag,
        },
      );
      if (raw == null) return null;

      final engine = (raw['engine'] as String?) ?? 'native_platform_ink';
      final rawCandidates = raw['candidates'] as List<Object?>? ?? const [];
      final filtered = rawCandidates
          .map((c) => applyColumnFilter(c?.toString() ?? '', columnHint))
          .where((c) => c.isNotEmpty)
          .toSet()
          .toList(growable: false);

      if (filtered.isEmpty) return null;
      return PlatformInkResult(
        text: filtered.first,
        candidates: filtered,
        engine: engine,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Aplica a mesma normalização por tipo de coluna de `cell_recognizer.rs`.
  static String applyColumnFilter(String raw, String? columnHint) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (columnHint == 'numeric') {
      final replaced = trimmed
          .replaceAll(',', '.')
          .replaceAll('O', '0')
          .replaceAll('o', '0')
          .replaceAll('l', '1')
          .replaceAll('I', '1');
      final buf = StringBuffer();
      for (final codeUnit in replaced.codeUnits) {
        final ch = String.fromCharCode(codeUnit);
        final isAllowed = (codeUnit >= 48 && codeUnit <= 57) ||
            ch == '.' ||
            ch == '-' ||
            ch == '+' ||
            ch == 'e' ||
            ch == 'E' ||
            ch == '/' ||
            ch == '*' ||
            ch == '^' ||
            ch == '=' ||
            ch == '(' ||
            ch == ')';
        if (isAllowed) {
          buf.write(ch);
        }
      }
      return buf.toString();
    }
    return trimmed;
  }
}
