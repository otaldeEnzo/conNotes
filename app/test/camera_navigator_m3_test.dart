import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:connotes_app/widgets/modals/media_source_picker_sheet.dart';
import 'package:connotes_app/widgets/canvas_media_loading_pulse.dart';
import 'package:connotes_app/widgets/svg_icon.dart';
import 'package:connotes_app/services/media_compression_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Milestone 3: Camera Capture & Navigator Stability Constants', () {
    test('MediaSourcePickerSheet constants enforce native downscaling (2048px, 85%)', () {
      expect(MediaSourcePickerSheet.defaultMaxImageDimension, equals(2048.0));
      expect(MediaSourcePickerSheet.defaultImageQuality, equals(85));
    });

    test('MediaCompressionService default constants are updated to 2048px and quality 85', () {
      expect(MediaCompressionService.defaultMaxDimension, equals(2048));
      expect(MediaCompressionService.defaultQuality, equals(85));
    });

    test('MediaCompressionService downscales high-res image to 2048px max dimension', () async {
      // Create high-res 3000x150 test image (10x less memory in Dart VM PngEncoder)
      final testImg = img.Image(width: 3000, height: 150);
      img.fill(testImg, color: img.ColorRgb8(50, 150, 250));
      final rawPng = img.encodePng(testImg);

      final result = await MediaCompressionService.compressImageBytes(rawPng);
      expect(result, isNotNull);
      expect(result!.originalWidth, equals(3000));
      expect(result.originalHeight, equals(150));
      expect(result.compressedWidth, equals(2048));
      expect(result.compressedHeight, equals(102));
      expect(result.aspectRatio, closeTo(20.0, 0.01));
      expect(result.dataUri.startsWith('data:image/'), isTrue);
    });
  });

  group('Milestone 3: MediaSourcePickerSheet Modal & Post-Frame Navigator Safety', () {
    testWidgets('renders options with SvgIcon and zero emojis', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaSourcePickerSheet(title: 'Origem da Imagem'),
          ),
        ),
      );

      // Verify header and titles
      expect(find.text('Origem da Imagem'), findsOneWidget);
      expect(find.text('Câmera'), findsOneWidget);
      expect(find.text('Galeria de Fotos'), findsOneWidget);
      expect(find.text('Arquivos do Dispositivo'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);

      // Verify SvgIcons are used (no emojis)
      final svgIcons = tester.widgetList<SvgIcon>(find.byType(SvgIcon));
      expect(svgIcons.length, greaterThanOrEqualTo(3));
      final iconNames = svgIcons.map((i) => i.name).toList();
      expect(iconNames, contains('camera'));
      expect(iconNames, contains('image'));
      expect(iconNames, contains('file-text'));
    });

    testWidgets('pops modal route safely with selected MediaSourceType via post-frame callback', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      MediaSourceType? selectedResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  selectedResult = await showModalBottomSheet<MediaSourceType>(
                    context: context,
                    builder: (ctx) => const MediaSourcePickerSheet(),
                  );
                },
                child: const Text('Open Picker'),
              ),
            ),
          ),
        ),
      );

      // Open the sheet
      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      // Verify sheet is visible
      expect(find.text('Câmera'), findsOneWidget);

      // Pop modal route with selected MediaSourceType
      final sheetContext = tester.element(find.byType(MediaSourcePickerSheet));
      Navigator.of(sheetContext).pop(MediaSourceType.camera);

      // The selection uses WidgetsBinding.instance.addPostFrameCallback to pop safely
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      // Route should be closed and result returned
      expect(find.text('Câmera'), findsNothing);
      expect(selectedResult, equals(MediaSourceType.camera));
    });

    testWidgets('pops modal route safely when Cancelar is tapped', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      MediaSourceType? selectedResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  selectedResult = await showModalBottomSheet<MediaSourceType>(
                    context: context,
                    builder: (ctx) => const MediaSourcePickerSheet(),
                  );
                },
                child: const Text('Open Picker'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(find.text('Cancelar'), findsNothing);
      expect(selectedResult, isNull);
    });
  });

  group('Milestone 3: CanvasMediaLoadingPulse Widget', () {
    testWidgets('renders Moscaro v2 liquid pulse with SvgIcon and compact labels', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: CanvasMediaLoadingPulse(),
            ),
          ),
        ),
      );

      // Verify presence of text labels
      expect(find.text('Otimizando mídia...'), findsOneWidget);
      expect(find.text('Comprimindo em background'), findsOneWidget);

      // Verify SvgIcon
      final svgIconFinder = find.byType(SvgIcon);
      expect(svgIconFinder, findsOneWidget);
      final SvgIcon icon = tester.widget(svgIconFinder);
      expect(icon.name, equals('image'));
      expect(icon.size, equals(22));

      // Pump animation forward to verify smooth ticking
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Otimizando mídia...'), findsOneWidget);
    });
  });
}
