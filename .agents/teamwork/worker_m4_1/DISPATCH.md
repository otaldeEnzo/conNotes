## 2026-11-09T05:39:12Z

You are worker_m4_1, an expert Flutter implementer subagent for Milestone 4 of conNotes: Ergonomics of Sidebars & Note List.

Working Directory: /home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/worker_m4_1/
Project Root: /home/antigravity/otaldeEnzo/conNotes/

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

You MUST read the following authoritative documents first:
1. ORIGINAL_REQUEST.md: /home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/ORIGINAL_REQUEST.md (Items 7 and 8)
2. Explorer Handoff Report with exact code proposals: /home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/explorer_m4_1/handoff.md
3. Plan: /home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/orchestrator_1/plan.md

Your exclusive write-ownership files for Milestone 4:
- app/lib/widgets/note_sidebar.dart
- app/lib/widgets/ai_sidebar.dart
- app/lib/widgets/toolbar_pill.dart
- app/lib/widgets/canvas_scaffold.dart
- app/test/sidebars_notes_m4_test.dart (NEW unit test file)

Your Tasks (follow exact code proposals in explorer handoff):
1. In `app/lib/widgets/note_sidebar.dart`:
   - Add `_calculateSidebarWidth(context)`: Mobile Portrait (`screenWidth < 600` or `isPortrait && screenWidth < 700`) = `screenWidth * 0.82`; Mobile Landscape (`!isPortrait && screenHeight < 600`) = `math.min(320.0, screenWidth * 0.42)`; Desktop = `340.0`.
   - Update positioning and margins for mobile (12px margins, native title bar top padding).
   - In `_buildNotebooksAndNotesTree`, wrap `ListView` in `MoscaroSleekScrollbar` with `BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())`.
   - In `_buildDraggableNoteItem`, replace `Draggable<NoteDocument>` with `LongPressDraggable<NoteDocument>` (`delay: const Duration(milliseconds: 280)`, `hapticFeedbackOnStart: true`) so normal swiping smoothly scrolls the list, and drag reordering requires a long press.
2. In `app/lib/widgets/ai_sidebar.dart`:
   - Add `_calculateSidebarWidth(context, userWidth)` matching dynamic breakpoints (Portrait: `82%`, Landscape: `min(320.0, 42%)`, Desktop: `userWidth.clamp(320.0, screenWidth * 0.60)`).
   - Wrap in `TapRegion(groupId: 'ai_sidebar_region')` with `onTapOutside: (_) => widget.onClose()` for backdrop dismissal.
   - On mobile, hide the desktop drag resize handle and study mode 700px button.
3. In `app/lib/widgets/toolbar_pill.dart`:
   - Wrap the AI action button in `TapRegion(groupId: 'ai_sidebar_region')`.
4. In `app/lib/widgets/canvas_scaffold.dart`:
   - On mobile (`screenWidth < 600`), ensure mutual exclusivity when opening sidebars (opening one closes the other).
   - In `onSelectNote`, auto-dismiss `_isSidebarOpen` on mobile so the user directly sees their note.
5. Unit tests: Create `app/test/sidebars_notes_m4_test.dart` verifying dynamic width calculations, `LongPressDraggable` integration, and `TapRegion` configuration.

MANDATORY RULES:
- No emojis anywhere! Vector SVG (`SvgIcon`) only.
- Moscaro v2 design system: liquid glassmorphism, blur, active theme accents.
- 1 component per file.
- After all edits, execute:
  `cd /home/antigravity/otaldeEnzo/conNotes && export PATH="$HOME/.local/bin:$PATH" && graphify update .`

Deliverable:
Write a full completion report to `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/worker_m4_1/handoff.md`.
Send a completion message back to the orchestrator (conversation ID: 046854e07d8fe9a77dc06ddf4e8edb4a) using send_message.
