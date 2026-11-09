# Handoff Report: Milestone 5 — Native Wakelock in Android (`FLAG_KEEP_SCREEN_ON`)

## 1. Observation

### 1.1 Existing Android Activity Analysis
- **File**: `app/android/app/src/main/kotlin/com/connotes/connotes_app/MainActivity.kt`
- **Lines 1–29**:
  ```kotlin
  package com.connotes.connotes_app

  import android.content.Context
  import android.net.wifi.WifiManager
  import android.os.Bundle
  import io.flutter.embedding.android.FlutterActivity

  class MainActivity : FlutterActivity() {
      private var multicastLock: WifiManager.MulticastLock? = null

      override fun onCreate(savedInstanceState: Bundle?) {
          super.onCreate(savedInstanceState)
          try {
              val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
              multicastLock = wifi?.createMulticastLock("connotes_sync_multicast")?.apply {
                  setReferenceCounted(true)
                  acquire()
              }
          } catch (_: Exception) {}
      }

      override fun onDestroy() {
          try {
              multicastLock?.release()
          } catch (_: Exception) {}
          super.onDestroy()
      }
  }
  ```
- *Observation*:
  `MainActivity` extends `io.flutter.embedding.android.FlutterActivity`. It currently manages a `WifiManager.MulticastLock` for local LAN sync (`connotes_sync_multicast`). It does **not** override `configureFlutterEngine(flutterEngine: FlutterEngine)`, nor does it register any `MethodChannel`. Consequently, any platform channel invocations from Flutter targeted at wakelock management fail silently or throw `MissingPluginException`.

### 1.2 Dart Platform Channel Caller Analysis
- **File**: `app/lib/services/screen_wakelock_service.dart`
- **Lines 1–47**:
  ```dart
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
  ```
- *Observation*:
  - **Exact Channel Name**: `'connotes/wakelock'`
  - **Exact Method Invocations**:
    - `'enable'` -> `_channel.invokeMethod<void>('enable');`
    - `'disable'` -> `_channel.invokeMethod<void>('disable');`
  - **Internal state**: `bool _isEnabled` tracking active status.
  - **Safety**: Wrapped in `try / catch` so unsupported desktop/web platforms or unregistered channels log a debug message without crashing the UI.

### 1.3 Dart Invocation Sites Analysis
- **File**: `app/lib/widgets/canvas_scaffold.dart`
  - Line 490 (in `_applyMergedSettings`):
    ```dart
    ScreenWakelockService.instance.syncWithSetting(mergedSettings.keepScreenAwake);
    ```
  - Line 627 (in `initState` / setup):
    ```dart
    ScreenWakelockService.instance.syncWithSetting(_settings.keepScreenAwake);
    ```
  - Line 885 (in `dispose`):
    ```dart
    ScreenWakelockService.instance.disable();
    ```
- **File**: `app/lib/models/settings_models.dart` & `app/lib/widgets/settings_models.dart`
  - Defines `keepScreenAwake: bool` (defaulting to `true` or user setting) in `AppSettingsState`.
- *Observation*: The Dart architecture is already fully wired and calls `ScreenWakelockService.instance` automatically during lifecycle transitions and user settings updates. Only the native Android bridge in `MainActivity.kt` is missing.

### 1.4 Android Manifest & Gradle Dependency Analysis
- **File**: `app/android/app/src/main/AndroidManifest.xml`
- **File**: `app/android/app/build.gradle.kts`
- *Observation*:
  - `FLAG_KEEP_SCREEN_ON` is an Android Window flag (`android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON`).
  - According to official Android developer guidelines:
    > "Unlike wake locks (`PowerManager.WakeLock`), which require the `WAKE_LOCK` permission, `FLAG_KEEP_SCREEN_ON` does not require any special permission in `AndroidManifest.xml`."
  - Using `window.addFlags(FLAG_KEEP_SCREEN_ON)` and `window.clearFlags(FLAG_KEEP_SCREEN_ON)` requires **zero** external Gradle plugins or dependencies (such as `wakelock_plus` or third-party wrappers), ensuring 100% build reliability and zero dependency conflicts.

---

## 2. Logic Chain

1. **Root Cause**:
   - The user reported that the Samsung Galaxy S24 Ultra screen turns off due to system inactivity during study/note-taking sessions.
   - `ScreenWakelockService` correctly invokes `_channel.invokeMethod<void>('enable')` on `'connotes/wakelock'`.
   - However, `MainActivity.kt` lacked the `MethodChannel` handler. In the absence of a registered handler, the method call threw `MissingPluginException` (caught safely in Dart as a noop), so the Android `Window` never received the `FLAG_KEEP_SCREEN_ON` flag.

2. **Why `FLAG_KEEP_SCREEN_ON` is the Ideal Solution**:
   - **No Manifest Permissions**: Does not require `android.permission.WAKE_LOCK`, keeping the app's permission footprint minimal and compliant with Google Play policy.
   - **Automatic Lifecycle Management**: The Android operating system automatically clears the wake lock when the user switches apps, receives a phone call, or moves the app to the background. When returning to `conNotes`, the window flag is re-applied, preventing battery drainage in the background.
   - **Zero Gradle / Binary Bloat**: Standard Android framework API available since API Level 1 (`android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON`).

3. **MethodChannel Contract Design**:
   - Channel: `"connotes/wakelock"`
   - Handled methods:
     - `"enable"`:
       ```kotlin
       window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
       result.success(true)
       ```
     - `"disable"`:
       ```kotlin
       window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
       result.success(true)
       ```
     - `"toggle"`:
       Parses arguments (`call.arguments as? Boolean` or `call.argument<Boolean>("enable")`). If true, adds flag; if false, clears flag. Returns `result.success(true)`.
     - `"isEnabled"`:
       Queries current window attributes:
       ```kotlin
       val flags = window.attributes.flags
       val isKeepOn = (flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0
       result.success(isKeepOn)
       ```
     - Catch-all (`else`):
       ```kotlin
       result.notImplemented()
       ```
   - Threading: Flutter method calls run on Android's Main (UI) thread by default, which is the required thread for modifying `Window` flags. All calls are wrapped in `try { ... } catch (e: Exception) { result.error(...) }` to guarantee complete runtime resilience.

---

## 3. Caveats

- **Foreground Only**: `FLAG_KEEP_SCREEN_ON` applies only while `MainActivity` is the active window in the foreground. If the user minimizes the app or turns off the screen manually with the power button, the screen stays off. This is the intended behavior for note-taking apps and protects device battery health.
- **Cross-Platform Compatibility**: On desktop (Linux, Windows, macOS) and Web, `ScreenWakelockService`'s existing try/catch fallback ensures safe execution without errors.
- **No Caveats or Breaking Changes**: This change is purely additive, native, and has zero impact on other platforms or existing codebase components.

---

## 4. Conclusion & Proposed Implementation

### 4.1 Exact Code Proposal for `MainActivity.kt`
- **Target File**: `app/android/app/src/main/kotlin/com/connotes/connotes_app/MainActivity.kt`

#### Before:
```kotlin
package com.connotes.connotes_app

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("connotes_sync_multicast")?.apply {
                setReferenceCounted(true)
                acquire()
            }
        } catch (_: Exception) {}
    }

    override fun onDestroy() {
        try {
            multicastLock?.release()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
```

#### After:
```kotlin
package com.connotes.connotes_app

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    companion object {
        private const val WAKELOCK_CHANNEL = "connotes/wakelock"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("connotes_sync_multicast")?.apply {
                setReferenceCounted(true)
                acquire()
            }
        } catch (_: Exception) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WAKELOCK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "enable" -> {
                    try {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WAKELOCK_ERROR", "Failed to enable FLAG_KEEP_SCREEN_ON: ${e.message}", null)
                    }
                }
                "disable" -> {
                    try {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WAKELOCK_ERROR", "Failed to clear FLAG_KEEP_SCREEN_ON: ${e.message}", null)
                    }
                }
                "toggle" -> {
                    try {
                        val shouldEnable = when (val args = call.arguments) {
                            is Boolean -> args
                            is Map<*, *> -> (args["enable"] as? Boolean) ?: false
                            else -> false
                        }
                        if (shouldEnable) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WAKELOCK_ERROR", "Failed to toggle FLAG_KEEP_SCREEN_ON: ${e.message}", null)
                    }
                }
                "isEnabled" -> {
                    try {
                        val flags = window.attributes.flags
                        val isKeepOn = (flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0
                        result.success(isKeepOn)
                    } catch (e: Exception) {
                        result.error("WAKELOCK_ERROR", "Failed to inspect FLAG_KEEP_SCREEN_ON: ${e.message}", null)
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onDestroy() {
        try {
            multicastLock?.release()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
```

### 4.2 Proposed Unit Test for `ScreenWakelockService`
- **File**: `app/test/wakelock_native_channel_m5_test.dart`
- Verifies that `ScreenWakelockService` calls `enable` and `disable` over `connotes/wakelock` correctly, testing both successful method calls and error handling:
```dart
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/services/screen_wakelock_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('connotes/wakelock');
  final List<MethodCall> log = <MethodCall>[];

  setUp(() {
    log.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      log.add(methodCall);
      switch (methodCall.method) {
        case 'enable':
        case 'disable':
        case 'toggle':
          return true;
        case 'isEnabled':
          return true;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('ScreenWakelockService calls enable and disable via MethodChannel', () async {
    final service = ScreenWakelockService.instance;

    // Initially disabled
    await service.disable();
    expect(service.isEnabled, isFalse);

    // Enable
    await service.enable();
    expect(service.isEnabled, isTrue);
    expect(log.map((c) => c.method), contains('enable'));

    // Enable again (idempotent, does not duplicate channel calls)
    final countBefore = log.length;
    await service.enable();
    expect(log.length, equals(countBefore));

    // Disable
    await service.disable();
    expect(service.isEnabled, isFalse);
    expect(log.last.method, equals('disable'));

    // syncWithSetting
    await service.syncWithSetting(true);
    expect(service.isEnabled, isTrue);
    expect(log.last.method, equals('enable'));

    await service.syncWithSetting(false);
    expect(service.isEnabled, isFalse);
    expect(log.last.method, equals('disable'));
  });
}
```

---

## 5. Verification Method

1. **Static Code Inspection**:
   - Verify `MainActivity.kt` imports:
     - `android.view.WindowManager`
     - `io.flutter.embedding.android.FlutterActivity`
     - `io.flutter.embedding.engine.FlutterEngine`
     - `io.flutter.plugin.common.MethodChannel`
   - Verify `configureFlutterEngine` overrides `super.configureFlutterEngine(flutterEngine)` and sets handler on `"connotes/wakelock"`.
   - Verify `"enable"`, `"disable"`, `"toggle"`, and `"isEnabled"` branches.

2. **Android Runtime Verification (e.g. Samsung Galaxy S24 Ultra)**:
   - Run `conNotes` on Android device.
   - Open note on Canvas.
   - Leave device idle on desk without touching for 3 minutes (longer than typical 30s-1m screen timeout).
   - Expected Result: Display remains continuously illuminated at active brightness with no screen dimming or timeout lock.
   - Toggle "Keep Screen Awake" off in Settings (`keepScreenAwake = false`).
   - Leave device idle.
   - Expected Result: Device dims and turns off normally at standard OS screen timeout interval.

3. **Unit Test Verification**:
   - Run `wakelock_native_channel_m5_test.dart` to verify MethodChannel invocation contract.

4. **Invalidation Conditions**:
   - Screen turns off during an active session when `keepScreenAwake` is enabled.
   - Gradle build fails due to added dependencies (no dependencies must be added).
   - Calling wakelock methods throws uncaught exceptions or freezes the Android UI thread.
