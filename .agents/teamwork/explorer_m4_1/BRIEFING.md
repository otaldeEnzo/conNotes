# BRIEFING — 2026-11-09T05:37:30Z

## Mission
Analyze and formulate exact proposals for Milestone 4: Ergonomics of Sidebars (dynamic responsive widths) & Note List (scrolling vs delayed drag reorder).

## 🔒 My Identity
- Archetype: explorer
- Roles: technical exploration, codebase investigation, architectural synthesis
- Working directory: /home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/explorer_m4_1/
- Original parent: 046854e07d8fe9a77dc06ddf4e8edb4a
- Milestone: Milestone 4 - Ergonomics of Sidebars & Note List

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Graphify protocol first for codebase navigation
- No emojis anywhere in any code, UI, or text
- SVG icons only
- Moscaro v2 design system rules
- 1 component per file

## Current Parent
- Conversation ID: 046854e07d8fe9a77dc06ddf4e8edb4a
- Updated: 2026-11-09T05:37:30Z

## Investigation State
- **Explored paths**:
  - `app/lib/widgets/note_sidebar.dart`: Full analysis of `NoteSidebar`, positioning, fixed width 340, `ListView`, `Draggable<NoteDocument>` at line 649, `_buildNotePill`, `TapRegion`.
  - `app/lib/widgets/ai_sidebar.dart`: Full analysis of `AiSidebar`, positioning, resize handle, fixed/settings width 480, `_buildSidebarContainer`, lack of `TapRegion`.
  - `app/lib/widgets/canvas_scaffold.dart`: Full analysis of sidebar layout, `onToggleAI`, `onToggleSidebar`, `onSelectNote`, safe insets (`leftSafeInset`, `rightSafeInset`).
  - `app/lib/widgets/toolbar_pill.dart`: AI action button and integration with `TapRegion`.
  - `app/lib/widgets/note_tab_bar.dart`: Note sidebar toggle button sharing `note_sidebar_region`.
- **Key findings**:
  - `NoteSidebar` and `AiSidebar` have rigid widths (340px and 480px default) and hardcoded offsets (`left: 24`, `right: 24`), causing severe screen overflow or complete occlusion on mobile portrait devices (like S24 Ultra ~412px wide).
  - Note list cannot scroll vertically with touch on mobile because `_buildDraggableNoteItem` in `note_sidebar.dart:649` uses `Draggable<NoteDocument>`, which immediately intercepts the gesture arena upon any pointer movement.
  - Using `LongPressDraggable<NoteDocument>` with `delay: const Duration(milliseconds: 280)` and `hapticFeedbackOnStart: true` cleanly resolves the conflict, restoring fluid native scrolling while maintaining full drag-to-reorder, nesting, and trash functionality upon long-press.
  - Adding `TapRegion(groupId: 'ai_sidebar_region')` to `AiSidebar` and `toolbar_pill.dart` gives `AiSidebar` identical tap-outside-to-dismiss behavior as `NoteSidebar`.
  - Mutual exclusivity and auto-dismiss on note selection on mobile (`< 600px`) creates a clean mobile UX.
- **Unexplored areas**: None for Milestone 4. Investigation is complete.

## Key Decisions Made
- Formulate exact before/after code replacements for `note_sidebar.dart`, `ai_sidebar.dart`, `canvas_scaffold.dart`, and `toolbar_pill.dart`.

## Artifact Index
- DISPATCH.md — incoming dispatch instructions
- BRIEFING.md — persistent working memory
- progress.md — task heartbeat
- handoff.md — final comprehensive report with full technical findings and code diffs
