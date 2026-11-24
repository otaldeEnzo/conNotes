import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/services/screen_wakelock_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('connotes/wakelock');
  final List<MethodCall> log = <MethodCall>[];
  bool throwErrorOnChannel = false;

  setUp(() {
    log.clear();
    throwErrorOnChannel = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      if (throwErrorOnChannel) {
        throw PlatformException(
          code: 'UNAVAILABLE',
          message: 'Wakelock channel unavailable',
        );
      }
      log.add(methodCall);
      switch (methodCall.method) {
        case 'enable':
        case 'disable':
        case 'toggle':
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

  group('ScreenWakelockService Native MethodChannel Tests', () {
    test('calls enable and disable via connotes/wakelock channel', () async {
      final service = ScreenWakelockService.instance;

      // Ensure disabled baseline
      await service.disable();
      expect(service.isEnabled, isFalse);
      log.clear();

      // Enable wakelock
      await service.enable();
      expect(service.isEnabled, isTrue);
      expect(log.length, equals(1));
      expect(log.first.method, equals('enable'));

      // Enable again (must be idempotent - no extra platform call)
      await service.enable();
      expect(service.isEnabled, isTrue);
      expect(log.length, equals(1));

      // Disable wakelock
      await service.disable();
      expect(service.isEnabled, isFalse);
      expect(log.length, equals(2));
      expect(log.last.method, equals('disable'));

      // Disable again (must be idempotent - no extra platform call)
      await service.disable();
      expect(service.isEnabled, isFalse);
      expect(log.length, equals(2));
    });

    test('syncWithSetting properly routes to enable or disable', () async {
      final service = ScreenWakelockService.instance;

      // Ensure disabled baseline
      await service.disable();
      log.clear();

      // syncWithSetting(true) -> should call enable
      await service.syncWithSetting(true);
      expect(service.isEnabled, isTrue);
      expect(log.length, equals(1));
      expect(log.last.method, equals('enable'));

      // syncWithSetting(false) -> should call disable
      await service.syncWithSetting(false);
      expect(service.isEnabled, isFalse);
      expect(log.length, equals(2));
      expect(log.last.method, equals('disable'));
    });

    test('handles channel exceptions gracefully without unhandled crashes', () async {
      final service = ScreenWakelockService.instance;

      // Set baseline to false
      await service.disable();
      log.clear();

      // Configure mock to throw PlatformException
      throwErrorOnChannel = true;

      // enable should catch gracefully and keep isEnabled false on PlatformException
      await expectLater(service.enable(), completes);
      expect(service.isEnabled, isFalse);

      // disable should catch gracefully
      await expectLater(service.disable(), completes);
      expect(service.isEnabled, isFalse);
    });

    test('reportUserActivity resets inactivity timer and enables wakelock if userSettingKeepAwake', () async {
      final service = ScreenWakelockService.instance;
      await service.syncWithSetting(true);
      await service.disable();
      expect(service.isEnabled, isFalse);

      service.reportUserActivity();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(service.isEnabled, isTrue);

      service.releaseOnPause();
      expect(service.isEnabled, isFalse);

      service.resumeOnAppResume();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(service.isEnabled, isTrue);

      await service.syncWithSetting(false);
      expect(service.isEnabled, isFalse);

      // When setting is false, reportUserActivity should not re-enable
      service.reportUserActivity();
      expect(service.isEnabled, isFalse);
    });
  });
}
