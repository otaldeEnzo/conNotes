import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/services/mobile_share_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('connotes/share');
  final List<MethodCall> log = <MethodCall>[];

  setUp(() {
    log.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      log.add(methodCall);
      switch (methodCall.method) {
        case 'shareFile':
        case 'shareText':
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

  group('MobileShareService Tests', () {
    test('shareFile returns false if file does not exist', () async {
      final service = MobileShareService.instance;
      final result = await service.shareFile(
        filePath: '/caminho/inexistente/para/teste_connotes.pdf',
        mimeType: 'application/pdf',
      );
      expect(result, isFalse);
      expect(log, isEmpty);
    });

    test('shareFile handles existing file safely without crashing', () async {
      final service = MobileShareService.instance;
      final tempFile = File('${Directory.systemTemp.path}/test_share_${DateTime.now().millisecondsSinceEpoch}.txt');
      await tempFile.writeAsString('conNotes test data');

      try {
        final result = await service.shareFile(
          filePath: tempFile.path,
          mimeType: 'text/plain',
          title: 'Teste',
        );
        // On Linux host/headless VM, isMobilePlatform is false so returns false gracefully without exception
        if (!service.isMobilePlatform) {
          expect(result, isFalse);
        } else {
          expect(result, isTrue);
          expect(log.length, equals(1));
          expect(log.first.method, equals('shareFile'));
        }
      } finally {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      }
    });

    test('shareText completes gracefully on all platforms', () async {
      final service = MobileShareService.instance;
      final result = await service.shareText(text: 'STEM equation test');
      if (!service.isMobilePlatform) {
        expect(result, isFalse);
      } else {
        expect(result, isTrue);
        expect(log.length, equals(1));
        expect(log.first.method, equals('shareText'));
      }
    });
  });
}
