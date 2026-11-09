import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Servico modular para acionamento do Share Sheet nativo do Android e iOS,
/// com fallback resiliente para desktop.
///
/// Segue a arquitetura modular e a politica de Zero Emojis do conNotes.
class MobileShareService {
  MobileShareService._internal();

  static final MobileShareService instance = MobileShareService._internal();

  static const MethodChannel _channel = MethodChannel('connotes/share');

  /// Verifica se a plataforma atual e um dispositivo movil nativo (Android ou iOS).
  bool get isMobilePlatform {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  /// Aciona a folha de compartilhamento (Share Sheet) nativa para um arquivo local.
  ///
  /// Em plataformas desktop ou caso o canal nativo retorne erro/ausencia de plugin,
  /// o metodo registra aviso diagnostico e retorna false sem provocar excecao.
  Future<bool> shareFile({
    required String filePath,
    String? mimeType,
    String? title,
    String? text,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      debugPrint('[MobileShareService] Arquivo inexistente para compartilhamento: $filePath');
      return false;
    }

    if (!isMobilePlatform) {
      debugPrint('[MobileShareService] Plataforma desktop detectada; compartilhamento direto via Share Sheet indisponivel.');
      return false;
    }

    try {
      final result = await _channel.invokeMethod<bool>('shareFile', {
        'path': filePath,
        'mimeType': mimeType ?? 'application/octet-stream',
        'title': title ?? 'Compartilhar',
        'text': text,
      });
      return result ?? true;
    } on MissingPluginException {
      debugPrint('[MobileShareService] Canal connotes/share nao implementado no host nativo.');
      return false;
    } catch (e) {
      debugPrint('[MobileShareService] Erro ao invocar Share Sheet: $e');
      return false;
    }
  }

  /// Aciona o Share Sheet nativo para compartilhamento de texto simples ou URL.
  Future<bool> shareText({
    required String text,
    String? title,
  }) async {
    if (!isMobilePlatform) {
      debugPrint('[MobileShareService] Compartilhamento de texto em desktop nao suportado.');
      return false;
    }

    try {
      final result = await _channel.invokeMethod<bool>('shareText', {
        'text': text,
        'title': title ?? 'Compartilhar',
      });
      return result ?? true;
    } on MissingPluginException {
      debugPrint('[MobileShareService] Canal connotes/share nao implementado.');
      return false;
    } catch (e) {
      debugPrint('[MobileShareService] Erro ao compartilhar texto: $e');
      return false;
    }
  }
}
