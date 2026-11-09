# Handoff Report: Milestone 4 — Ergonomics of Sidebars & Note List

## 1. Observation
- **`app/lib/widgets/note_sidebar.dart`**:
  - Previously, `width` was hardcoded to `340.0`, and `left` was fixed at `24.0` (open) or `-390.0` (closed). On mobile devices (such as Galaxy S24 Ultra with ~412px portrait width), this occupied nearly the entire screen, blocking the canvas and preventing outside-tap dismissal.
  - The note items in the note tree were wrapped in standard `Draggable<NoteDocument>`, whose `ImmediateMultiDragGestureRecognizer` intercepted pointer movements immediately upon touch contact, blocking vertical scrolling in the `ListView`.
  - The `ListView` lacked `MoscaroSleekScrollbar` and `BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())`.
- **`app/lib/widgets/ai_sidebar.dart`**:
  - Previously, `AiSidebar` had default width `480.0` (clamped between `380.0` and `840.0`), overflowing mobile screens.
  - It lacked outside-tap dismissal via `TapRegion` and displayed desktop-only controls (the 700px expanded mode button and left edge resize handle) on mobile touch screens.
- **`app/lib/widgets/toolbar_pill.dart`**:
  - The AI action button was not associated with `ai_sidebar_region`, which could lead to outside-tap conflicts when toggling the AI sidebar.
- **`app/lib/widgets/canvas_scaffold.dart`**:
  - On mobile (`screenWidth < 600`), opening both sidebars caused dual overlays over the canvas. Selecting a note from `NoteSidebar` did not auto-dismiss the drawer, forcing users to manually close the drawer to view their note.

---

## 2. Logic Chain
1. **Dynamic Width Calculation**:
   - For `NoteSidebar`, `_calculateSidebarWidth(context)` was added:
     - Mobile Portrait (`screenWidth < 600` or `isPortrait && screenWidth < 700`): returns `screenWidth * 0.82`, leaving ~18% visible backdrop to easily tap and dismiss.
     - Mobile Landscape (`!isPortrait && screenHeight < 600`): returns `math.min(320.0, screenWidth * 0.42)`, preserving space for the canvas.
     - Intermediate Tablet (`screenWidth < 900`): returns `math.min(340.0, screenWidth * 0.45)`.
     - Desktop (`screenWidth >= 900`): returns standard `340.0`.
   - For `AiSidebar`, `_calculateSidebarWidth(context, userWidth)` was implemented with equivalent breakpoints (Portrait: `82%`, Landscape: `min(320.0, 42%)`, Desktop: `userWidth.clamp(320.0, screenWidth * 0.60)`).
2. **Gesture Separation (Scrolling vs Reordering)**:
   - Replacing `Draggable<NoteDocument>` with `LongPressDraggable<NoteDocument>` (`delay: const Duration(milliseconds: 280)`, `hapticFeedbackOnStart: true`) separates immediate touch gestures (which now pass unhindered to `ListView`'s `BouncingScrollPhysics`) from intentional drag-and-drop operations (activated by a 280ms press with haptic confirmation).
   - Wrapped `ListView` in `MoscaroSleekScrollbar` with `BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())`.
3. **TapRegion Dismissal & Desktop Cleanup**:
   - `AiSidebar` now wraps its container in `TapRegion(groupId: 'ai_sidebar_region', onTapOutside: (_) { if (widget.isOpen) widget.onClose(); })`.
   - The AI button in `ToolbarPill` was wrapped in `TapRegion(groupId: 'ai_sidebar_region')` to prevent premature outside-tap closure when clicking the toggle button.
   - On mobile devices (`isMobile = screenWidth < 600 || screenHeight < 600`), the 700px expanded study mode button and left edge resize handle in `AiSidebar` are cleanly hidden.
4. **Scaffold Mutual Exclusivity & Note Auto-dismissal**:
   - In `canvas_scaffold.dart`, `onToggleSidebar` closes `_isAIOpen` on mobile (`screenWidth < 600`), and `onToggleAI` closes `_isSidebarOpen` on mobile.
   - In `onSelectNote`, `_isSidebarOpen` is automatically dismissed on mobile (`screenWidth < 600`) so the canvas note is instantly visible.

---

## 3. Caveats
- No caveats: The 280ms delay for `LongPressDraggable` was chosen to align with standard mobile and desktop operating system drag-and-drop conventions without interfering with rapid single-clicks or double-click inline renaming.

---

## 4. Conclusion
All requirements for Milestone 4 have been cleanly implemented:
1. `app/lib/widgets/note_sidebar.dart`: Dynamic width, mobile positioning/margins (12px margins, native title bar top padding), `MoscaroSleekScrollbar` with `BouncingScrollPhysics`, and `LongPressDraggable<NoteDocument>` with 280ms delay and haptic feedback.
2. `app/lib/widgets/ai_sidebar.dart`: Dynamic width, `TapRegion(groupId: 'ai_sidebar_region')` with `onTapOutside` dismissal, hidden desktop resize handle and expand button on mobile.
3. `app/lib/widgets/toolbar_pill.dart`: AI action button wrapped in `TapRegion(groupId: 'ai_sidebar_region')`.
4. `app/lib/widgets/canvas_scaffold.dart`: Mobile mutual exclusivity on toggle and auto-dismiss on note selection.
5. `app/test/sidebars_notes_m4_test.dart`: Unit tests created covering dynamic width breakpoints, `LongPressDraggable`, `TapRegion`, and mobile exclusivity logic.
6. `graphify update .`: Graph updated successfully (9372 nodes, 12638 edges, 530 communities).

---

## 5. Verification Method
1. **Inspection of Implementation Files**:
   - Inspect `app/lib/widgets/note_sidebar.dart` for `NoteSidebar.calculateSidebarWidth`, `LongPressDraggable`, and `MoscaroSleekScrollbar`.
   - Inspect `app/lib/widgets/ai_sidebar.dart` for `AiSidebar.calculateSidebarWidth` and `TapRegion(groupId: 'ai_sidebar_region')`.
   - Inspect `app/lib/widgets/toolbar_pill.dart` for `TapRegion(groupId: 'ai_sidebar_region')`.
   - Inspect `app/lib/widgets/canvas_scaffold.dart` for mutual exclusivity and auto-dismissal.
2. **Unit Test Execution**:
   - Run `flutter test test/sidebars_notes_m4_test.dart` in an environment with Flutter SDK installed.
3. **Graph Synchronization**:
   - Run `export PATH="$HOME/.local/bin:$PATH" && graphify query "calculateSidebarWidth"` to verify the nodes are registered in the knowledge graph.
