import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Serviço leve e offline para indexação de caligrafia via reconhecedores nativos do SO
/// (Windows Ink no Windows / Google ML Kit Digital Ink no Android e iOS).
class HandwritingIndexerService {
  static final HandwritingIndexerService instance =
      HandwritingIndexerService._();
  HandwritingIndexerService._();

  static const MethodChannel _channel =
      MethodChannel('connotes/native_ink_ocr');

  final Map<String, String> _recognizedTextByNoteId = {};
  final Map<String, int> _strokeCountByNoteId = {};
  final Map<String, Timer> _debounceTimers = {};

  /// Retorna o texto reconhecido em cache para uma nota específica.
  String getRecognizedText(String noteId) =>
      _recognizedTextByNoteId[noteId] ?? '';

  /// Registra texto já reconhecido (ex: via botão Converter Caligrafia ou OCR nativo).
  void setRecognizedText(String noteId, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _recognizedTextByNoteId[noteId] = trimmed;
  }

  /// Agenda o reconhecimento offline com debounce de 3 segundos para não impactar o FPS da caneta.
  void scheduleStrokeIndexing({
    required String noteId,
    required List<List<Map<String, double>>> strokePolylines,
    VoidCallback? onIndexed,
  }) {
    final count = strokePolylines.length;
    if (_strokeCountByNoteId[noteId] == count) return;

    _debounceTimers[noteId]?.cancel();
    _debounceTimers[noteId] = Timer(const Duration(seconds: 3), () async {
      _strokeCountByNoteId[noteId] = count;
      if (strokePolylines.isEmpty) return;
      try {
        final recognized = await _channel.invokeMethod<String>(
          'recognizeInkStrokes',
          {'strokes': strokePolylines},
        );
        if (recognized != null && recognized.trim().isNotEmpty) {
          _recognizedTextByNoteId[noteId] = recognized.trim();
          onIndexed?.call();
        }
      } on MissingPluginException {
        // Canal nativo opcional ainda não registrado na plataforma atual; falha silenciosa.
      } catch (e) {
        debugPrint('[HandwritingIndexerService] Aviso no OCR nativo: $e');
      }
    });
  }
}
