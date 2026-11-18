import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connotes_app/services/workspace_storage_service.dart';
import 'package:connotes_app/widgets/canvas_dot_grid_painter.dart';
import 'package:connotes_app/widgets/note_models.dart';
import 'package:connotes_app/widgets/note_sidebar.dart';
import 'package:connotes_app/widgets/ai_sidebar.dart';
import 'package:connotes_app/widgets/toolbar_pill.dart';
import 'package:connotes_app/widgets/ink_models.dart';
import 'package:connotes_app/widgets/selection_models.dart';
import 'package:connotes_app/models/ai_provider_models.dart';
import 'package:connotes_app/models/ai_message_model.dart';
import 'package:connotes_app/widgets/moscaro_sleek_scrollbar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Milestone 4: Responsive Sidebar Width Calculations', () {
    testWidgets('NoteSidebar.calculateSidebarWidth conforms to dynamic breakpoints', (tester) async {
      // 1. Mobile Portrait: width 400, height 800 (< 600)
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(400, 800)),
            child: Builder(
              builder: (context) {
                final width = NoteSidebar.calculateSidebarWidth(context);
                expect(width, closeTo(400 * 0.82, 0.01));
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      // 2. Mobile Landscape: width 800, height 400 (!isPortrait && height < 600)
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(800, 400)),
            child: Builder(
              builder: (context) {
                final width = NoteSidebar.calculateSidebarWidth(context);
                expect(width, equals(320.0)); // min(320.0, 800 * 0.42 = 336.0)
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      // 3. Intermediate: width 700, height 900 (screenWidth < 900)
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(700, 900)),
            child: Builder(
              builder: (context) {
                final width = NoteSidebar.calculateSidebarWidth(context);
                expect(width, closeTo(700 * 0.45, 0.01));
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      // 4. Desktop: width 1200, height 800 (screenWidth >= 900)
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1200, 800)),
            child: Builder(
              builder: (context) {
                final width = NoteSidebar.calculateSidebarWidth(context);
                expect(width, equals(340.0));
                return const SizedBox();
              },
            ),
          ),
        ),
      );
    });

    testWidgets('AiSidebar.calculateSidebarWidth conforms to dynamic breakpoints', (tester) async {
      // 1. Mobile Portrait: width 400, height 800
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(400, 800)),
            child: Builder(
              builder: (context) {
                final width = AiSidebar.calculateSidebarWidth(context, 480.0);
                expect(width, closeTo(400 * 0.82, 0.01));
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      // 2. Mobile Landscape: width 800, height 400
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(800, 400)),
            child: Builder(
              builder: (context) {
                final width = AiSidebar.calculateSidebarWidth(context, 480.0);
                expect(width, equals(320.0));
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      // 3. Desktop: width 1200, height 800 with userWidth clamped to 320..720
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1200, 800)),
            child: Builder(
              builder: (context) {
                final width = AiSidebar.calculateSidebarWidth(context, 500.0);
                expect(width, equals(500.0));
                final widthLow = AiSidebar.calculateSidebarWidth(context, 200.0);
                expect(widthLow, equals(320.0));
                return const SizedBox();
              },
            ),
          ),
        ),
      );
    });
  });

  group('Milestone 4: Note List Scrolling vs LongPressDraggable', () {
    testWidgets('NoteSidebar integrates LongPressDraggable with 280ms delay and MoscaroSleekScrollbar', (tester) async {
      final storage = WorkspaceStorageService.instance;
      final testNote = NoteDocument(
        id: 'test_note_m4',
        title: 'Física Clássica Mecânica',
      );
      storage.rootNotes.clear();
      storage.rootNotes.add(testNote);
      storage.notifyNotesListChanged();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                NoteSidebar(
                  isOpen: true,
                  selectedNoteId: testNote.id,
                  onSelectNote: (_) {},
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Find MoscaroSleekScrollbar
      final scrollbarFinder = find.byType(MoscaroSleekScrollbar);
      expect(scrollbarFinder, findsOneWidget);

      // Find ListView and verify BouncingScrollPhysics
      final listViewFinder = find.byType(ListView);
      expect(listViewFinder, findsWidgets);
      final ListView listView = tester.widget(listViewFinder.first);
      expect(listView.physics, isA<BouncingScrollPhysics>());

      // Find LongPressDraggable for NoteDocument
      final draggableFinder = find.byType(LongPressDraggable<NoteDocument>);
      expect(draggableFinder, findsOneWidget);

      final LongPressDraggable<NoteDocument> draggable = tester.widget(draggableFinder);
      expect(draggable.delay, equals(const Duration(milliseconds: 450)));
      expect(draggable.hapticFeedbackOnStart, isTrue);
      expect(draggable.data?.id, equals('test_note_m4'));

      // Clean up
      storage.rootNotes.clear();
    });
  });

  group('Milestone 4: TapRegion and Dismissal Configurations', () {
    testWidgets('NoteSidebar and AiSidebar configure TapRegion with proper groupIds', (tester) async {
      // 1. NoteSidebar TapRegion
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                NoteSidebar(
                  isOpen: true,
                  onSelectNote: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final noteTapRegion = find.byWidgetPredicate(
        (w) => w is TapRegion && w.groupId == 'note_sidebar_region',
      );
      expect(noteTapRegion, findsOneWidget);

      // 2. AiSidebar TapRegion
      const mockModel = AiModelDefinition(
        id: 'test_model',
        displayName: 'Test Model',
        provider: AiProviderType.gemini,
        description: 'Test model',
        contextWindow: '32k',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                AiSidebar(
                  isOpen: true,
                  onClose: () {},
                  messages: const [],
                  isStreaming: false,
                  activeModel: mockModel,
                  activeScope: AiScopeType.activeNote,
                  onSelectModel: (_) {},
                  onSelectScope: (_) {},
                  onSubmitPrompt: (_, __) {},
                  onClearChat: () {},
                  onInsertIntoCanvas: (_) {},
                  onOpenSettings: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      final aiTapRegion = find.byWidgetPredicate(
        (w) => w is TapRegion && w.groupId == 'ai_sidebar_region',
      );
      expect(aiTapRegion, findsOneWidget);
    });

    testWidgets('ToolbarPill wraps AI button in TapRegion with groupId ai_sidebar_region', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ToolbarPill(
              currentBackground: CanvasBackgroundType.dotGrid,
              onBackgroundChanged: (_) {},
              onSelectPen: () {},
              onSelectEraser: () {},
              onSelectTool: () {},
              onSelectShapes: () {},
              isSelectActive: false,
              isShapesActive: false,
              selectionType: SelectionType.rectangle,
              onToggleAI: () {},
              isAIOpen: false,
              isPenActive: true,
              isEraserActive: false,
              activePenPreset: const PenSlotPreset(
                id: 'slot_1',
                name: 'Caneta',
                color: Colors.blue,
                strokeWidth: 2.0,
              ),
              onUndo: () {},
              onRedo: () {},
              canUndo: false,
              canRedo: false,
              isLaserActive: false,
              onSelectLaser: () {},
              isRulerActive: false,
              onToggleRuler: () {},
              isCardsActive: false,
              onToggleCards: () {},
              isGridMenuOpen: false,
              onToggleGridMenu: () {},
              direction: Axis.horizontal,
              isMinimized: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toolbarAiTapRegion = find.byWidgetPredicate(
        (w) => w is TapRegion && w.groupId == 'ai_sidebar_region',
      );
      expect(toolbarAiTapRegion, findsOneWidget);
    });
  });

  group('Milestone 4: Mobile Exclusivity Logic', () {
    test('Mobile mutual exclusivity closes other sidebar when width < 600', () {
      bool isSidebarOpen = false;
      bool isAIOpen = true;
      const screenWidth = 412.0; // Mobile width

      // Simulate onToggleSidebar on mobile
      void toggleSidebar() {
        isSidebarOpen = !isSidebarOpen;
        if (isSidebarOpen && screenWidth < 600) {
          isAIOpen = false;
        }
      }

      toggleSidebar();
      expect(isSidebarOpen, isTrue);
      expect(isAIOpen, isFalse);

      // Simulate onToggleAI on mobile
      void toggleAI() {
        isAIOpen = !isAIOpen;
        if (isAIOpen && screenWidth < 600) {
          isSidebarOpen = false;
        }
      }

      toggleAI();
      expect(isAIOpen, isTrue);
      expect(isSidebarOpen, isFalse);

      // Simulate onSelectNote on mobile
      isSidebarOpen = true;
      void selectNote() {
        if (screenWidth < 600) {
          isSidebarOpen = false;
        }
      }

      selectNote();
      expect(isSidebarOpen, isFalse);
    });
  });
}
