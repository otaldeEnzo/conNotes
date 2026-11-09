# Execution Plan — Mobile, Touch & Small-Screen Audit

## Objective
Audit the conNotes codebase for touch, mobile, and small-screen device defects and improvements, with a special focus on smartphones (e.g. Samsung Galaxy S24 Ultra with S-Pen/Stylus), tablets, and constrained viewports (<400px width, <600px height).

## Target Priority Areas
1. **Gestures & Input Handling**:
   - Stylus vs Finger touch differentiation (strict palm rejection, finger pan/zoom vs stylus drawing).
   - Centroid calculation in two-finger pinch-to-zoom (eliminating jitter/jumps).
   - Touch drag vs scroll conflicts (e.g., note list drag-to-reorder vs smooth list scroll).
   - Canvas gesture arena interactions.

2. **UI Responsiveness & Layout Boundaries (<400x600px)**:
   - ToolbarPill and Sub-bars sizing (excess whitespace, overly thick bars, MainAxisSize.min compliance).
   - Top TabBar centering, horizontal scroll, and RenderFlex overflow fixes.
   - Dynamic sidebars (NoteSidebar & AiSidebar) sizing across portrait and landscape orientations.
   - Dialogs, modais, popovers, and floating widgets under small screens.
   - Desktop vs mobile window headers (e.g. MoscaroWindowTitleBar on Windows vs hidden on Android/iOS).

3. **System Insets, Keyboard (IME) & Touch UX Ergonomics**:
   - Inset handling for notches, display cutouts, and Android gesture navigation bars.
   - Virtual keyboard (IME) resize and overlay handling without breaking canvas or overlay pills.
   - Native wakelock integration (FLAG_KEEP_SCREEN_ON in MainActivity.kt).
   - Touch targets meeting 44-48px minimum guidelines.
   - Haptic feedback on tool/action changes, one-handed usability.

4. **Performance & Native Graphics Lifecycle**:
   - Camera photo capture, async compression, and resolution of Navigator `!_debugLocked` assertion error.
   - Wgpu texture lifecycle, memory management on high-DPI displays.
   - Image rendering/caching efficiency, battery drain, and steady frame rates.

## Multi-Agent Execution Strategy
- **Phase 1: Specialized Codebase Exploration**:
  - Dispatch 3 specialized Explorers with non-overlapping focus areas.
  - Explorer 1 (`explorer_gestures_canvas`): Gestures, Stylus vs Touch, Pinch-to-zoom math, Canvas events, Rust/Wgpu bridge interactions.
  - Explorer 2 (`explorer_ui_responsiveness`): UI components, toolbars, sub-bars, sidebars, modals, viewports <400x600px, overflow risks.
  - Explorer 3 (`explorer_system_performance`): System insets, IME, Camera capture, Wakelock, Native integration, Hit-targets, Performance.
- **Phase 2: Aggregation & Synthesis**:
  - Review all explorer findings and cross-check against original user requirements and design rules.
  - Classify findings into Crítico, Médio, Baixo / Melhoria de UX.
  - Map each issue to exact file paths, line numbers, root cause, and concrete architectural remedy.
- **Phase 3: Final Delivery & Victory Claim**:
  - Publish `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/orchestrator_2/MOBILE_TOUCH_AUDIT_REPORT.md`.
  - Transmit completion claim to Sentinel (`429e566c07010de8b8aa025700cabf9f`).
