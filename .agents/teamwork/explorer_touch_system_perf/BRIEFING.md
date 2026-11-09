# BRIEFING — 2026-11-09T14:05:00Z

## Mission
Thorough audit of conNotes codebase for system insets, virtual keyboard (IME), camera capture lifecycle, native platform integrations (wakelock), performance/memory, and rule compliance (Moscaro v2, zero-emojis, 1 component per file) on mobile devices (e.g. Samsung Galaxy S24 Ultra, Android, iOS).

## 🔒 My Identity
- Archetype: explorer
- Roles: System Insets, IME, Camera, Native & Performance Specialist Explorer
- Working directory: /home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/explorer_touch_system_perf
- Original parent: 383221296272b30155b879a035d560da
- Milestone: mobile-touch-system-perf-audit

## 🔒 Key Constraints
- Read-only investigation — do NOT implement production code
- Graphify-first mandatory protocol for code discovery
- View files strictly within identified line ranges; single view per file when possible
- Write handoff report following 5-component protocol in working directory
- Communicate via send_message to orchestrator parent

## Current Parent
- Conversation ID: 383221296272b30155b879a035d560da
- Updated: 2026-11-09T14:05:00Z

## Investigation State
- **Explored paths**:
  - `app/android/app/src/main/kotlin/com/connotes/connotes_app/MainActivity.kt`
  - `app/lib/widgets/canvas_scaffold.dart`
  - `app/lib/widgets/home/home_scaffold.dart`
  - `app/lib/widgets/movable_toolbar_container.dart`
  - `app/lib/controllers/floating_bars_spatial_coordinator.dart`
  - `app/lib/widgets/note_sidebar.dart`
  - `app/lib/widgets/ai_sidebar.dart`
  - `app/lib/widgets/prompt_input_box.dart`
  - `app/lib/widgets/modals/media_source_picker_sheet.dart`
  - `app/lib/services/media_compression_service.dart`
  - `app/lib/widgets/media_card_floating_pill.dart`
  - `app/lib/widgets/markdown_latex_block_view.dart`
  - `app/lib/services/screen_wakelock_service.dart`
  - `app/lib/widgets/canvas_layers.dart`
  - `app/lib/widgets/toolbar_pill.dart`
  - `app/lib/widgets/eraser_sub_bar.dart`
  - `app/lib/widgets/cards_sub_bar.dart`
  - `app/lib/widgets/pen_slots_sub_bar.dart`
  - `app/lib/widgets/note_tab_bar.dart`
  - `app/lib/widgets/laser_pointer.dart`
  - `app/lib/widgets/home/home_devices_card.dart`
  - `app/lib/dev_hub/dev_hub_server.dart`
  - `connotes_core/src/renderer/mod.rs`, `grid_pipeline.rs`, `ffi.rs`
- **Key findings**:
  1. System Inset / Display Cutout collisions: `bottomSafeInset` hardcoded to 16.0; Android 3-button (48dp) and gesture nav (24-34dp) overlap bottom-docked toolbar. Left/right safe insets hardcoded to 12.0 in `MovableToolbarContainer`, `NoteSidebar`, `AiSidebar`, colliding with camera punch-hole cutout in landscape.
  2. Virtual Keyboard (IME): `Scaffold` in `canvas_scaffold.dart` lacks `resizeToAvoidBottomInset: false`, squishing canvas. `AiSidebar` lacks `viewInsets.bottom` lift, causing virtual keyboard to completely cover `PromptInputBox`.
  3. Camera & Media: `PromptInputBox` bypasses `MediaCompressionService` and base64-encodes 12-50MP raw camera photos on UI thread, causing freeze and high memory. `MediaCardFloatingPill` and `MarkdownLatexBlockView` lack micro-loading indicators during compression. Cancel button in `MediaSourcePickerSheet` pops without post-frame callback.
  4. Native Wakelock: Implemented in `MainActivity.kt` and `ScreenWakelockService`, but `keepScreenAwake` has NO UI toggle in settings, preventing users from disabling it to save battery.
  5. Performance & Memory: `_maxGpuTextures = 128` (512MB VRAM) in `StrokePictureCache` is too high for mobile devices. Contextual bar widths (pdf: 540px, format: 460px) exceed 411px portrait width on S24 Ultra. Idle animation in `home_devices_card.dart` runs continuously.
  6. Rule Compliance: 13 emojis found in `dev_hub_server.dart`. Modularity violated in `canvas_layers.dart` (9 public classes) and `canvas_scaffold.dart` (4,558 lines).
- **Unexplored areas**: None within the assigned audit scope.

## Key Decisions Made
- All 6 investigation areas thoroughly audited with precise line numbers, root cause, and concrete proposed Moscaro v2 code snippets.

## Artifact Index
- DISPATCH.md — incoming dispatch instructions
- progress.md — liveness heartbeat
- handoff.md — final audit report
