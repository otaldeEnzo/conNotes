import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Serviço seguro para manter a tela do dispositivo ligada durante sessões ativas de anotação.
/// Funciona de forma resiliente via MethodChannel ou fallback sem dependências pesadas,
/// incorporando timeout de inatividade de 5 minutos e gerenciamento de ciclo de vida.
class ScreenWakelockService {
  static final ScreenWakelockService instance = ScreenWakelockService._();
  ScreenWakelockService._();

  static const MethodChannel _channel = MethodChannel('connotes/wakelock');
  static const Duration inactivityTimeout = Duration(minutes: 5);

  bool _isEnabled = false;
  bool _userSettingKeepAwake = true;
  Timer? _inactivityTimer;

  bool get isEnabled => _isEnabled;
  bool get userSettingKeepAwake => _userSettingKeepAwake;

  /// Ativa a permanência da tela ligada (Wakelock).
  Future<void> enable() async {
    if (_isEnabled) return;
    try {
      await _channel.invokeMethod<void>('enable');
      _isEnabled = true;
    } on MissingPluginException {
      // Silencioso em plataformas desktop (Windows/Linux/macOS) sem canal nativo de wakelock
      _isEnabled = true;
    } catch (e) {
      _isEnabled = false;
      debugPrint('[ScreenWakelockService] Wakelock enable (fallback/noop): $e');
    }
  }

  /// Desativa a permanência da tela ligada.
  Future<void> disable() async {
    if (!_isEnabled) return;
    _isEnabled = false;
    try {
      await _channel.invokeMethod<void>('disable');
    } on MissingPluginException {
      // Silencioso em plataformas desktop (Windows/Linux/macOS) sem canal nativo de wakelock
    } catch (e) {
      debugPrint('[ScreenWakelockService] Wakelock disable (fallback/noop): $e');
    }
  }

  /// Registra atividade interativa do usuário (toque, caneta, digitação, pan),
  /// reiniciando a contagem do temporizador de inatividade de 5 minutos.
  void reportUserActivity() {
    if (!_userSettingKeepAwake) return;
    _inactivityTimer?.cancel();
    if (!_isEnabled) {
      enable();
    }
    _inactivityTimer = Timer(inactivityTimeout, () {
      disable();
    });
  }

  /// Libera o Wakelock imediatamente quando o aplicativo for pausado ou entrar em segundo plano.
  void releaseOnPause() {
    _inactivityTimer?.cancel();
    disable();
  }

  /// Retoma o monitoramento de atividade quando o aplicativo voltar ao primeiro plano.
  void resumeOnAppResume() {
    if (_userSettingKeepAwake) {
      reportUserActivity();
    }
  }

  /// Sincroniza o estado do Wakelock com a preferência do usuário.
  Future<void> syncWithSetting(bool keepScreenAwake) async {
    _userSettingKeepAwake = keepScreenAwake;
    if (keepScreenAwake) {
      reportUserActivity();
    } else {
      _inactivityTimer?.cancel();
      await disable();
    }
  }
}
