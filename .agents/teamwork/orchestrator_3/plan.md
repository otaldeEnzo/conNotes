# Execution Plan — Mobile, Touch & Small-Screen Audit

## Objective
Thoroughly audit the conNotes codebase for touch, mobile, and small-screen device defects and improvements, with special emphasis on smartphones (e.g. Samsung Galaxy S24 Ultra with S-Pen/Stylus), tablets, and constrained viewports (<400px width, <600px height) in portrait and landscape orientations.

## Target Priority Areas
1. **Touch & Stylus Interaction (Gestures & Input)**:
   - Finger rejection / Stylus-only drawing default: Verify whether finger touches can accidentally draw ink lines or if fingers are strictly routed to pan/navigation.
   - Pinch-to-zoom 2-finger math: Centroid calculation stability, jitter/jumping elimination, focal point tracking.
   - Drag vs Scroll conflicts: ReorderableNoteList vs smooth scrolling (drag-to-reorder should only activate on long press).
   - Palm rejection and gesture arena prioritization on canvas.
   - Canvas zoom controls (presence/removal of giant zoom widget `[- 30% +]`).

2. **Small Screen Layouts & Overflow Prevention (<400px width, <600px height)**:
   - ToolbarPill and Sub-bars: Excess whitespace, height/thickness (~32-34px toolbar, ~30-32px sub-bars), MainAxisSize.min compliance.
   - NoteTabBar: Centering, smooth horizontal scrolling, prevention of `RenderFlex overflowed` on settings/action buttons.
   - NoteSidebar & AiSidebar: Dynamic responsiveness across portrait (e.g. ~82% width) and landscape (~320px / 42%), backdrop blur, dismiss behavior.
   - Modals, bottom sheets, tool/color pickers, export dialogs under narrow/short viewports.
   - Desktop vs mobile window title bars (MoscaroWindowTitleBar on Windows vs hidden on Android/iOS).
   - Touch targets meeting minimum 44-48dp recommendation.

3. **System Insets, Virtual Keyboard (IME), Native & UX Performance**:
   - Window insets: Status bar, display cutouts/notches, Android gesture navigation bar handling (`MediaQuery.viewPadding`, `SafeArea`).
   - Virtual Keyboard (IME): Keyboard appearance/resize behavior (`resizeToAvoidBottomInset`), inputs being covered, canvas viewport distortion.
   - Camera & Media Capture: Image capture lifecycle, asynchronous compression, resolution of `!_debugLocked` assertion error in Navigator.
   - Native Wakelock: `FLAG_KEEP_SCREEN_ON` implementation in `MainActivity.kt`.
   - Performance: High-DPI texture handling, memory allocation, battery drain considerations.
   - Design System & Rules: Moscaro v2 compliance (liquid glass, blur, active theme), ZERO EMOJIS (SVG icons only), modular architecture (1 component per file).

## Execution Strategy
- **Phase 1: Specialized Codebase Exploration (3 Explorers in parallel)**:
  - `explorer_gestures`: Focus on Area 1 (Touch vs Stylus, Palm Rejection, Pinch-to-zoom math, Canvas events, Drag vs Scroll).
  - `explorer_ui`: Focus on Area 2 (Small screen layouts, Toolbars, Sub-bars, Sidebars, Modals, RenderFlex overflows, Touch targets).
  - `explorer_system_perf`: Focus on Area 3 (System insets, IME virtual keyboard, Camera capture & debugLocked fix, Wakelock, Performance, Moscaro v2 & SVG icons).
- **Phase 2: Aggregation, Cross-Examination & Synthesis**:
  - Review all explorer findings and cross-check against original user requirements and design rules.
  - Classify findings into Crítico, Médio, Baixo / Melhoria de UX.
  - Map each issue to exact file paths, line numbers, root cause, and concrete architectural remedy.
- **Phase 3: Final Delivery & Victory Claim**:
  - Publish `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/orchestrator_3/MOBILE_TOUCH_AUDIT_REPORT.md`.
  - Transmit completion claim to Sentinel (`8835614462871533b0f499f681255a3f`).
