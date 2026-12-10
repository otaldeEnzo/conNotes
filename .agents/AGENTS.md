# Project Behavioral & Design Rules

## Iconography Rule
- **No Emojis**: Never use emojis anywhere in the application (UI, icons, labels, defaults, modals, toolbars, sidebars, or headers).
- **SVG Icons Only**: Use vector SVG elements (`svg { ... }` or icon components from `src/icons.rs` / Flutter `SvgIcon`) for all iconography, status indicators, tabs, buttons, and note type identifiers.

## Visual Design & Aesthetics Rule (Moscaro Modern Standard & Active Theme)
- **Moscaro Aesthetic & Active Theme Standard**: All generated UI, layouts, modals, popovers, floating bars, sub-bars, sidebars, note views, and custom scrollbars must adhere to the **Moscaro v2** modern aesthetic integrated with the **currently active theme** (`MoscaroThemeController.instance.currentTheme`).
- **Core Visual Guidelines**:
  - **Dynamic Liquid Glass Backdrop**: Base surfaces, floating action bars, sub-pills, and modal containers must use the theme's translucent glass tint (`MoscaroTokens.glassTint` / `theme.glassColor`) with backdrop blur (`BackdropFilter` with `MoscaroTokens.blurSigma`).
  - **Theme Accent Discipline**: Never use the accent color (`themeAccent` / `accentPrimary`) as the background of entire bars or large panels. The accent color is strictly reserved for active states, selected items, glowing indicators, focal icons, and interactive hover highlights.
  - **Glowing Borders & Contrast**: Borders must use subtle neutral borders (`isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow`), elevating to the glowing accent color (`themeAccent` / `borderGlowActive`) only when the element is actively focused or selected.
  - **Deep Shadows**: Soft, dark ambient drop shadows (`Colors.black.withValues(alpha: ...)`) giving elevation without artificial coloring halos.
  - **Smooth Geometry**: Rounded panel corners (`14px` to `24px`), pill-shaped toolbars (`30px` radius, `36px` height), and rounded micro-action buttons (`6px` to `12px`).
  - **Adaptive Contrast (WCAG AAA)**: Always use `MoscaroTokens.textPrimary`, `MoscaroTokens.textSecondary`, and `MoscaroTokens.iconInactive` to dynamically adapt typography and icons between dark and light themes.
  - **Custom Sleek Scrollbars**: Always wrap scrollable areas in `MoscaroSleekScrollbar`.
  - **Universal Liquid Glass Buttons Rule**: Every button in the entire application (toolbars, sub-bars, Motor CAS, Settings, modals, popovers, dialogs, cards) MUST use `MoscaroLiquidButton` (or `MoscaroLiquidPillSelector` for exclusive segmented choices) backed by `MoscaroGlassPreset`, so that all buttons automatically render as Liquid Glass whenever Liquid Glass is enabled in Settings and fall back cleanly when disabled. Never create raw flat `Container`/`InkWell` buttons that bypass `MoscaroGlassPreset`.

## Planning & Review Workflow Rule
- **No Auto-Execution on Artifact Feedback**: When the user adds comments/feedback to an implementation plan (or clicks to proceed with comments attached), NEVER jump directly to code implementation.
- **Review & Alignment Phase**:
  1. Carefully read and incorporate the user's feedback into an updated version of the plan artifact.
  2. Actively judge the feasibility of each suggested idea. If an idea conflicts with the current architecture, creates performance bottlenecks (e.g. infinite canvas rendering, memory leaks, touch event lag), or introduces technical debt, explicitly alert the user with technical trade-offs and alternative solutions.
  3. Wait for the user's explicit final confirmation on the updated plan before writing any production code.
