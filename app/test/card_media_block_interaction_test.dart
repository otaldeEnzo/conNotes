import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/models/canvas_card_model.dart';
import 'package:connotes_app/widgets/markdown_latex_block_view.dart';
import 'package:connotes_app/widgets/card_contextual_media_cluster.dart';
import 'package:connotes_app/models/ai_message_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Media Block & AI Media Interaction Tests', () {
    testWidgets('1. MarkdownLatexBlockView parses image block correctly', (tester) async {
      final card = CanvasCardModel(
        id: 'card_test',
        x: 0,
        y: 0,
        width: 400,
        height: 300,
        content: 'Texto explicativo\n---\n![Diagrama Exemplo](https://example.com/fig.png)',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarkdownLatexBlockView(
              card: card,
              onContentChanged: (_) {},
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Confirma que o texto da legenda aparece
      expect(find.text('Diagrama Exemplo'), findsOneWidget);
    });

    testWidgets('2. CardContextualMediaCluster expands smoothly when media is active', (tester) async {
      bool changeMediaClicked = false;
      bool lightboxClicked = false;
      bool popOutClicked = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return CardContextualMediaCluster(
                  isMediaActive: true,
                  onChangeMedia: () => changeMediaClicked = true,
                  onOpenLightbox: () => lightboxClicked = true,
                  onPopOutToMediaCard: () => popOutClicked = true,
                );
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Encontra botões do cluster de mídia
      final folderBtn = find.byTooltip('Trocar Mídia (Selecionar Arquivo)');
      final maximizeBtn = find.byTooltip('Visualizar em Tela Cheia (Lightbox)');
      final popOutBtn = find.byTooltip('Destacar para Card de Mídia no Canvas');

      expect(folderBtn, findsOneWidget);
      expect(maximizeBtn, findsOneWidget);
      expect(popOutBtn, findsOneWidget);

      await tester.tap(folderBtn);
      expect(changeMediaClicked, isTrue);

      await tester.tap(maximizeBtn);
      expect(lightboxClicked, isTrue);

      await tester.tap(popOutBtn);
      expect(popOutClicked, isTrue);
    });

    test('3. AiMediaDragData holds valid payload for drag and drop', () {
      const data = AiMediaDragData(
        mediaType: 'svg',
        rawContent: '<svg viewBox="0 0 100 100"></svg>',
        title: 'Geometria Vetorial',
      );

      expect(data.mediaType, equals('svg'));
      expect(data.rawContent, contains('<svg'));
      expect(data.title, equals('Geometria Vetorial'));
    });
  });
}
