import 'package:connotes_app/services/platform_ink_recognizer_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlatformInkRecognizerService.applyColumnFilter', () {
    test('normalizes decimal comma and common numeric OCR confusions', () {
      expect(
        PlatformInkRecognizerService.applyColumnFilter('12,5', 'numeric'),
        '12.5',
      );
      expect(
        PlatformInkRecognizerService.applyColumnFilter('lO,2', 'numeric'),
        '10.2',
      );
      expect(
        PlatformInkRecognizerService.applyColumnFilter('3.4e-2 m/s', 'numeric'),
        '3.4e-2/',
      );
    });

    test('preserves Portuguese accents and words for text columns', () {
      expect(
        PlatformInkRecognizerService.applyColumnFilter('  Aceleração média  ', 'text'),
        'Aceleração média',
      );
      expect(
        PlatformInkRecognizerService.applyColumnFilter('Física', null),
        'Física',
      );
    });
  });

  group('PlatformInkRecognizerService.recognizeStrokes', () {
    const channel = MethodChannel('connotes/native_ink_test');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('returns filtered candidates from mocked native channel', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'recognizeStrokes');
        return <String, dynamic>{
          'engine': 'android_mlkit_ink',
          'candidates': ['12,5', '12.5', '12,6'],
        };
      });

      final service = PlatformInkRecognizerService.forTesting(channel);
      final result = await service.recognizeStrokes(
        strokes: const [
          [Offset(10, 10), Offset(20, 30)],
        ],
        cellWidth: 120,
        cellHeight: 40,
        columnHint: 'numeric',
        bypassPlatformCheck: true,
      );

      expect(result, isNotNull);
      expect(result!.engine, 'android_mlkit_ink');
      expect(result.text, '12.5');
      expect(result.candidates, ['12.5', '12.6']);
    });

    test('returns null gracefully when native channel returns null', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);

      final service = PlatformInkRecognizerService.forTesting(channel);
      final result = await service.recognizeStrokes(
        strokes: const [
          [Offset(5, 5), Offset(15, 15)],
        ],
        cellWidth: 100,
        cellHeight: 40,
        bypassPlatformCheck: true,
      );

      expect(result, isNull);
    });
  });
}
