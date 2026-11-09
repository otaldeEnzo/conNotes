# Plan: conNotes Touch, Mobile & Windows Title Bar Refinements

## Architecture & Context
This project is `conNotes`, a hybrid Flutter + Rust/wgpu note-taking application adhering strictly to the **Moscaro v2** design system (liquid glassmorphism, blur, active theme accents, no emojis, 1 component per file).
Testing on Samsung Galaxy S24 Ultra (`SM S938B`) and Windows highlighted 9 specific usability and stability improvements.

## Milestones Breakdown

### Milestone 1: Geometry & Visual Optimization
- **Scope**:
  1. ToolbarPill compact styling: remove empty dead space on the right, use `MainAxisSize.min`, reduce height to ~32-34px on mobile, compact icons (16px) & micro-padding (4px).
  2. Sub-bars compact styling: `EraserSubBar`, `PenSubBar`, `CardsSubBar`, `SelectionSubBar` reduced to ~30-32px height, replace long text labels with SVG icons / compact chips.
  3. Zoom pill removal: remove the large `[- 30% +]` widget from the canvas; maintain optional subtle temporary toast/HUD if needed, or rely purely on pinch-to-zoom.
  4. TabBar superior: wrap tabs in `SingleChildScrollView(scrollDirection: Axis.horizontal, physics: BouncingScrollPhysics())`, center when tabs fit, fix `RenderFlex overflowed` on settings button.
  5. Windows Title Bar: fix `isPlatformUsingNativeTitleBar` so Windows restores `MoscaroWindowTitleBar` with window controls (minimize, maximize, close), hiding title bar only on Android and iOS.

### Milestone 2: Touch Engine & Stylus Strict Rejection
- **Scope**:
  1. Strict Finger Rejection (Stylus-Only drawing by default): If `PointerDeviceKind.touch`, 1-finger touch events must strictly navigate/pan the canvas and never insert stroke ink points. Stylus is required for drawing.
  2. Smooth Multi-touch Pinch-to-Zoom: Refine 2-finger centroid and scale interpolation to eliminate jitter / sudden scale jumps.

### Milestone 3: Camera Capture & Navigator Stability
- **Scope**:
  1. Safe Route Pop: Fix `!_debugLocked` assertion error when returning from camera activity in Android by wrapping modal dismiss / pop in safe post-frame callback (`WidgetsBinding.instance.addPostFrameCallback`) or safe transition handling.
  2. Async Compression & Micro-indicator: Background compression (compute/isolate) for high-res images (50/200MP from S24 Ultra) with discrete loading pulse on canvas before card instantiation.

### Milestone 4: Ergonomics of Sidebars & Note List
- **Scope**:
  1. Responsive Sidebar Widths: Dynamically size `NoteSidebar` and `AiSidebar` on mobile (Portrait: ~82% width with backdrop blur and tap outside to dismiss; Landscape: min(320px, 42% width)).
  2. Note List Scrolling vs Reordering: Scrolling with finger is smooth and normal; note reordering is activated strictly upon Long Press.

### Milestone 5: Native Wakelock in Android
- **Scope**:
  1. Implement MethodChannel("connotes/wakelock") handler in `android/app/src/main/kotlin/.../MainActivity.kt` using `FLAG_KEEP_SCREEN_ON` (`window.addFlags` / `window.clearFlags`).

## Quality & Compliance Gates
- Build & static analysis check: `flutter analyze` must pass with 0 errors.
- Graphify knowledge graph sync: `export PATH="$HOME/.local/bin:$PATH" && graphify update .`.
- No emojis anywhere; vector SVG only.
- 1 component per file.
