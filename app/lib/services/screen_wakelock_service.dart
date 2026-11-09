import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Serviço seguro para manter a tela do dispositivo ligada durante sessões ativas de anotação.
/// Funciona de forma resiliente via MethodChannel ou fallback sem dependências pesadas.
class ScreenWakelockService {
  static final ScreenWakelockService instance = ScreenWakelockService._();
  ScreenWakelockService._();

  static const MethodChannel _channel = MethodChannel('connotes/wakelock');
  bool _isEnabled = false;

  bool get isEnabled => _isEnabled;

  /// Ativa a permanência da tela ligada (Wakelock).
  Future<void> enable() async {
    if (_isEnabled) return;
    _isEnabled = true;
    try {
      await _channel.invokeMethod<void>('enable');
    } catch (e) {
      // Ignora falhas em plataformas onde o canal nativo ainda não foi registrado
      debugPrint('[ScreenWakelockService] Wakelock enable (fallback/noop): $e');
    }
  }

  /// Desativa a permanência da tela ligada.
  Future<void> disable() async {
    if (!_isEnabled) return;
    _isEnabled = false;
    try {
      await _channel.invokeMethod<void>('disable');
    } catch (e) {
      debugPrint('[ScreenWakelockService] Wakelock disable (fallback/noop): $e');
    }
  }

  /// Sincroniza o estado do Wakelock com a preferência do usuário.
  Future<void> syncWithSetting(bool keepScreenAwake) async {
    if (keepScreenAwake) {
      await enable();
    } else {
      await disable();
    }
  }
}
