# Handoff Report — Milestone 1: Geometry & Visual Refinements

**Author**: `explorer_m1_1` (Explorer Subagent)  
**Date**: 2026-11-09T04:40:00Z  
**Target Milestone**: Milestone 1 (Toolbar & Sub-bars compact styling, Zoom Pill removal, TabBar centering/scrolling/overflow fix, Windows Title Bar restoration)  
**Handoff Type**: Hard (Investigation complete with exact file paths, line ranges, root causes, and before/after code proposals)

---

## 1. Observation

Direct observations from AST/Graphify analysis and surgical code inspection:

### 1.1 Toolbar and Sub-bars Sizing & Idle Space
* **`app/lib/widgets/movable_toolbar_container.dart`**:
  * Line 63: `Size _mainPillSize = const Size(540, 48);` initializes with a fixed width of 540px and height of 48px.
  * Lines 344–356:
    ```dart
    return SizedBox(
      width: _mainPillSize.width,
      height: _mainPillSize.height,
      child: InfiniteHitTestStack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 0,
            width: _mainPillSize.width,
            height: _mainPillSize.height,
            child: toolbarWidget,
          ),
    ```
    `Positioned` imposes tight width and height (`width: _mainPillSize.width, height: _mainPillSize.height`) on `toolbarWidget`.
  * Lines 84–91 in `_measureCluster()`:
    ```dart
    final mainBox = _mainPillKey.currentContext?.findRenderObject() as RenderBox?;
    if (mainBox != null && mainBox.hasSize) {
      if ((mainBox.size.width - _mainPillSize.width).abs() > 1.0 ||
          (mainBox.size.height - _mainPillSize.height).abs() > 1.0) {
        _mainPillSize = mainBox.size;
        changed = true;
      }
    }
    ```
    Because parent `Positioned` forced `width: 540` onto `toolbarWidget`, `mainBox.size.width` is always measured as 540px. The toolbar never shrink-wraps to its intrinsic children width, leaving 120–160px of dead space on the right.
* **`app/lib/widgets/toolbar_pill.dart`**:
  * Line 164: `final double barScaleFactor = screenW > 1024 ? 1.0 : (screenW >= 600 ? 0.88 : 0.78);`
  * Line 576: `padding: EdgeInsets.all((6.5 * (widget.iconSize / 20.0)).clamp(3.5, 7.0)),`
  * Total height exceeds 44–48px due to generous container and action pod paddings.
* **Sub-bars (`eraser_sub_bar.dart`, `pen_slots_sub_bar.dart`, `cards_sub_bar.dart`, `selection_sub_bar.dart`)**:
  * `eraser_sub_bar.dart:59`: `height: isHorizontal ? 44 : null, width: isHorizontal ? null : 44`. Mode buttons at lines 69–85 render full text strings `"Traço Inteiro"` and `"Precisão"`.
  * `pen_slots_sub_bar.dart:177`: `height: widget.direction == Axis.horizontal ? 44 : null, width: widget.direction == Axis.horizontal ? null : 44`.
  * `cards_sub_bar.dart:67`: `height: isHorizontal ? 46 : null, width: isHorizontal ? null : 46`. Items render `item['label']` with large horizontal paddings (12px).
  * `selection_sub_bar.dart:33`: `height: isHorizontal ? 44 : null, width: isHorizontal ? null : 44`. Buttons at lines 43–68 render full text `"Área Retangular"` and `"Laço Livre"`.

### 1.2 Zoom Pill Widget on Canvas
* **`app/lib/widgets/canvas_scaffold.dart`**:
  * Lines 2666–2690:
    ```dart
    // 4.1 HUD de Zoom no Topo Superior Direito
    if (!_isSettingsOpen && !_isAIOpen)
      Positioned(
        top: 48,
        right: 24,
        child: ValueListenableBuilder<double>(
          valueListenable: _zoomNotifier,
          builder: (context, zoom, _) {
            return ZoomHudPill(
              zoomScale: zoom,
              onZoomIn: () { ... },
              onZoomOut: () { ... },
              onResetZoom: () { ... },
            );
          },
        ),
      ),
    ```
  * `app/lib/widgets/zoom_hud_pill.dart`: Contains the `[- 30% +]` container widget with 38px height and buttons.

### 1.3 TabBar Superior Layout, Centering & RenderFlex Overflow
* **`app/lib/widgets/canvas_scaffold.dart`**:
  * Lines 2591–2597:
    ```dart
    Positioned(
      top: MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
          ? math.max(10.0, MediaQuery.paddingOf(context).top + 6.0)
          : 48.0,
      left: _isSettingsOpen ? 8 : (_isSidebarOpen ? 348 : 0),
      right: _isSettingsOpen ? 8 : (MediaQuery.sizeOf(context).width < 600 ? 16 : 140),
      child: Center(
        child: AnimatedSwitcher(
    ```
    - Asymmetric `left: 0` vs `right: 16` (or `140`) shifts the TabBar off-center.
    - When `_isSidebarOpen` is true on mobile (screen width ~360-400px), `left: 348` reduces the available width to < 30px, causing the inner `Row` to overflow by ~130px.
* **`app/lib/widgets/note_tab_bar.dart`**:
  * Lines 145–156:
    ```dart
    final screenWidth = MediaQuery.of(context).size.width;
    final double absoluteMaxWidth = (screenWidth * 0.85).clamp(320.0, 950.0);
    ```
    Clamping to minimum 320.0 forces the TabBar to demand at least 320px width regardless of mobile constraints.
  * Line 236:
    `physics: const ClampingScrollPhysics()` instead of `BouncingScrollPhysics()`.

### 1.4 Windows Title Bar Suppression
* **`app/lib/widgets/moscaro_window_title_bar.dart`**:
  * Lines 38–41:
    ```dart
    static bool get isPlatformUsingNativeTitleBar =>
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.windows;
    ```
  * Lines 44–47:
    ```dart
    if (isPlatformUsingNativeTitleBar) {
      return const SizedBox.shrink();
    }
    ```
    Because `TargetPlatform.windows` is included, `isPlatformUsingNativeTitleBar` returns `true` on Windows, completely suppressing the window title bar and caption controls (minimize, maximize, close).

---

## 2. Logic Chain

1. **Toolbar Idle Space & Thickness**:
   - `movable_toolbar_container.dart` sets a hardcoded initial size of `Size(540, 48)` and wraps `toolbarWidget` in `Positioned(left: 0, top: 0, width: _mainPillSize.width, height: _mainPillSize.height)`.
   - By removing the explicit width/height constraints on that `Positioned` widget (or using loose constraints), `ToolbarPill` calculates its intrinsic content size using `MainAxisSize.min`.
   - When `_measureCluster()` executes, `mainBox.size` reflects the true intrinsic size (~380–420px horizontal, ~32–34px vertical on mobile).
   - Downscaling icon sizes (16px on mobile), reducing button padding to 3.5–4px, and tightening container vertical padding brings the toolbar thickness to ~32–34px.

2. **Sub-bar Compactness**:
   - Reducing container heights from 44–46px to 30–32px and trimming vertical padding to 2–3px reduces screen real estate usage by over 30%.
   - Replacing verbose text labels ("Traço Inteiro", "Precisão", "Área Retangular", "Laço Livre") with clean vector SVG icons (`SvgIcon`) accompanied by `Tooltip` (or concise micro-chips) condenses the horizontal footprint while preserving Moscaro v2 ergonomics.

3. **Zoom Pill Removal**:
   - Removing lines 2666–2690 from `canvas_scaffold.dart` cleanly purges the `[- 30% +]` HUD from the canvas overlay stack.
   - Natural navigation is handled entirely via 2-finger pinch-to-zoom on touchscreens and `Ctrl + Wheel` / trackpad on desktop.
   - Spatial anticollision in `floating_bars_spatial_coordinator.dart` can eliminate or ignore the zoom HUD rect.

4. **TabBar Centering, BouncingScrollPhysics & Overflow**:
   - In `canvas_scaffold.dart`: on mobile devices (`screenWidth < 900`), sidebars operate as dynamic overlay drawers; they must not push the TabBar with `left: 348`. Keeping `left: 16, right: 16` symmetrically centers the TabBar across all viewports.
   - In `note_tab_bar.dart`: clamping `absoluteMaxWidth` based on `(screenWidth - 32.0)` avoids forcing 320px on small screens.
   - Using `SingleChildScrollView(scrollDirection: Axis.horizontal, physics: const BouncingScrollPhysics())` ensures smooth horizontal flicking without hard clamping stops.
   - The settings button overflow disappears because `Row` is no longer squashed to 26px width.

5. **Windows Title Bar Restoration**:
   - Removing `defaultTargetPlatform == TargetPlatform.windows` from `isPlatformUsingNativeTitleBar` in `moscaro_window_title_bar.dart` restores the window caption bar and window management controls on Windows immediately, leaving it hidden only on Android and iOS.

---

## 3. Caveats

1. **Tool Rotation & Dock States**:
   When `ToolbarPill` rotates (e.g. docked vertically at left/right edges), `_mainPillSize` swaps width and height. Loose positioning in `Positioned` must accommodate both `isHorizontal` and vertical axis dock states.
2. **Sub-bar Sizing on Narrow Phones**:
   In `eraser_sub_bar.dart`, the continuous slider has a fixed `width: 150`. On narrow phones (< 380px wide), the slider width should adapt (`math.min(100.0, screenW * 0.25)` or micro-slider) to prevent the sub-bar from exceeding viewport bounds.
3. **No Emojis Requirement**:
   All labels and icons must strictly use SVG vectors (`SvgIcon`) and theme tokens (`MoscaroTokens`), zero Unicode emojis.

---

## 4. Conclusion & Exact Implementation Proposals

### Proposal 1: Restore MoscaroWindowTitleBar on Windows
**File**: `app/lib/widgets/moscaro_window_title_bar.dart`  
**Target lines**: 38–41

```dart
<<<< BEFORE
  static bool get isPlatformUsingNativeTitleBar =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.windows;
==== AFTER
  static bool get isPlatformUsingNativeTitleBar =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
>>>>
```

---

### Proposal 2: Remove Zoom Pill Widget from Canvas
**File**: `app/lib/widgets/canvas_scaffold.dart`  
**Target lines**: 2666–2690

```dart
<<<< BEFORE
              // 4.1 HUD de Zoom no Topo Superior Direito
              if (!_isSettingsOpen && !_isAIOpen)
                Positioned(
                  top: 48,
                  right: 24,
                  child: ValueListenableBuilder<double>(
                    valueListenable: _zoomNotifier,
                    builder: (context, zoom, _) {
                      return ZoomHudPill(
                        zoomScale: zoom,
                        onZoomIn: () {
                          final center = Offset(MediaQuery.of(context).size.width / 2, MediaQuery.of(context).size.height / 2);
                          _handleZoomDelta(0.15, center);
                        },
                        onZoomOut: () {
                          final center = Offset(MediaQuery.of(context).size.width / 2, MediaQuery.of(context).size.height / 2);
                          _handleZoomDelta(-0.15, center);
                        },
                        onResetZoom: () {
                          _zoomNotifier.value = 1.0;
                        },
                      );
                    },
                  ),
                ),
==== AFTER
              // 4.1 Zoom Pill removido do Canvas (Zoom via multi-touch pinch-to-zoom ou wheel natural)
>>>>
```

---

### Proposal 3: TabBar Centering, Overflow Fix & BouncingScrollPhysics
**File 1**: `app/lib/widgets/canvas_scaffold.dart`  
**Target lines**: 2591–2597

```dart
<<<< BEFORE
              // 4. TabBar Superior (Alternância fluida entre Abas de Notas e Abas de Configurações)
              Positioned(
                top: MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
                    ? math.max(10.0, MediaQuery.paddingOf(context).top + 6.0)
                    : 48.0,
                left: _isSettingsOpen ? 8 : (_isSidebarOpen ? 348 : 0),
                right: _isSettingsOpen ? 8 : (MediaQuery.sizeOf(context).width < 600 ? 16 : 140),
                child: Center(
==== AFTER
              // 4. TabBar Superior (Centralizada na tela, simétrica e imune a overflows)
              Positioned(
                top: MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
                    ? math.max(10.0, MediaQuery.paddingOf(context).top + 6.0)
                    : 48.0,
                left: _isSettingsOpen ? 8 : (_isSidebarOpen && MediaQuery.sizeOf(context).width >= 900 ? 348 : 16),
                right: _isSettingsOpen ? 8 : 16,
                child: Center(
>>>>
```

**File 2**: `app/lib/widgets/note_tab_bar.dart`  
**Target lines**: 145–156, 233–237

```dart
<<<< BEFORE
        final screenWidth = MediaQuery.of(context).size.width;
        final double absoluteMaxWidth = (screenWidth * 0.85).clamp(320.0, 950.0);

        // Largura uniforme e padronizada para todas as abas (136px + 6px gap)
        final double tabsWidth = widget.activeNoteIds.isEmpty
            ? 130.0
            : widget.activeNoteIds.length * (NoteTabBar.tabItemWidth + 6.0);

        final double homeExtraWidth = widget.onBackToHome != null ? 28.0 : 0.0;
        final double desiredWidth = 120.0 + homeExtraWidth + tabsWidth;
        final double targetWidth = desiredWidth.clamp(170.0, absoluteMaxWidth);
...
                                      child: SingleChildScrollView(
                                        controller: _scrollController,
                                        scrollDirection: Axis.horizontal,
                                        physics: const ClampingScrollPhysics(),
                                        child: Row(
==== AFTER
        final screenWidth = MediaQuery.of(context).size.width;
        final isMobile = screenWidth < 600;
        final double absoluteMaxWidth = isMobile
            ? (screenWidth - 32.0).clamp(160.0, screenWidth)
            : (screenWidth * 0.85).clamp(240.0, 950.0);

        // Largura uniforme e padronizada para todas as abas
        final double tabsWidth = widget.activeNoteIds.isEmpty
            ? 120.0
            : widget.activeNoteIds.length * (NoteTabBar.tabItemWidth + 6.0);

        final double homeExtraWidth = widget.onBackToHome != null ? 28.0 : 0.0;
        final double desiredWidth = 120.0 + homeExtraWidth + tabsWidth;
        final double targetWidth = desiredWidth.clamp(160.0, absoluteMaxWidth);
...
                                      child: SingleChildScrollView(
                                        controller: _scrollController,
                                        scrollDirection: Axis.horizontal,
                                        physics: const BouncingScrollPhysics(),
                                        child: Row(
>>>>
```

---

### Proposal 4: ToolbarPill Auto-Fit & Compact Height
**File 1**: `app/lib/widgets/movable_toolbar_container.dart`  
**Target lines**: 63, 344–356

```dart
<<<< BEFORE
  Size _mainPillSize = const Size(540, 48);
...
      return SizedBox(
        width: _mainPillSize.width,
        height: _mainPillSize.height,
        child: InfiniteHitTestStack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 0,
              width: _mainPillSize.width,
              height: _mainPillSize.height,
              child: toolbarWidget,
            ),
==== AFTER
  Size _mainPillSize = const Size(380, 34);
...
      return SizedBox(
        width: _mainPillSize.width,
        height: _mainPillSize.height,
        child: InfiniteHitTestStack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: toolbarWidget,
            ),
>>>>
```

**File 2**: `app/lib/widgets/toolbar_pill.dart`  
**Target lines**: 164–168, 483–490, 576

```dart
<<<< BEFORE
    final double barScaleFactor = screenW > 1024 ? 1.0 : (screenW >= 600 ? 0.88 : 0.78);
    final double iconSize = (20.0 * barScaleFactor).clamp(14.0, 20.0);
    final double undoRedoIconSize = (18.0 * barScaleFactor).clamp(13.0, 18.0);
    final double dragGripSize = (14.0 * barScaleFactor).clamp(10.0, 14.0);
...
    ).moscaroV2(
      borderRadius: MoscaroTokens.radiusPill,
      padding: EdgeInsets.symmetric(
        horizontal: (5.0 * barScaleFactor).clamp(3.0, 5.0),
        vertical: (3.0 * barScaleFactor).clamp(2.0, 3.0),
      ),
    );
...
    padding: EdgeInsets.all((6.5 * (widget.iconSize / 20.0)).clamp(3.5, 7.0)),
==== AFTER
    final bool isMobile = screenW < 600;
    final double barScaleFactor = screenW > 1024 ? 1.0 : (screenW >= 600 ? 0.88 : 0.74);
    final double iconSize = isMobile ? 16.0 : (20.0 * barScaleFactor).clamp(14.0, 20.0);
    final double undoRedoIconSize = isMobile ? 15.0 : (18.0 * barScaleFactor).clamp(13.0, 18.0);
    final double dragGripSize = isMobile ? 12.0 : (14.0 * barScaleFactor).clamp(10.0, 14.0);
...
    ).moscaroV2(
      borderRadius: MoscaroTokens.radiusPill,
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 3.0 : (5.0 * barScaleFactor).clamp(3.0, 5.0),
        vertical: isMobile ? 2.0 : (3.0 * barScaleFactor).clamp(2.0, 3.0),
      ),
    );
...
    padding: EdgeInsets.all(isMobile ? 3.5 : (6.5 * (widget.iconSize / 20.0)).clamp(3.5, 7.0)),
>>>>
```

---

### Proposal 5: Sub-bars Compact Height (~30–32px) & Icon Chips
**Files**:
1. `app/lib/widgets/eraser_sub_bar.dart`:
   - Change `height: isHorizontal ? 44 : null` to `height: isHorizontal ? 32 : null` and width `32`.
   - Change padding to `EdgeInsets.symmetric(horizontal: 6, vertical: 2)`.
   - In `_buildModeButton`: use compact SVG icons + Tooltip (or compact micro-label with font size 10.5).
   - Constrain continuous slider width to `math.min(100.0, MediaQuery.sizeOf(context).width * 0.28)`.
2. `app/lib/widgets/pen_slots_sub_bar.dart`:
   - Change `height: widget.direction == Axis.horizontal ? 44 : null` to `height: widget.direction == Axis.horizontal ? 32 : null`.
   - Change padding to `EdgeInsets.symmetric(horizontal: 6, vertical: 2)`.
   - In `_buildSlotPill`: margin `EdgeInsets.symmetric(horizontal: 2, vertical: 1)`, padding `EdgeInsets.symmetric(horizontal: 6, vertical: 2)`.
   - Add button constraints: `minWidth: 26, minHeight: 26` with icon size 14.
3. `app/lib/widgets/cards_sub_bar.dart`:
   - Change `height: isHorizontal ? 46 : null` to `height: isHorizontal ? 32 : null`.
   - Change padding to `EdgeInsets.symmetric(horizontal: 6, vertical: 2)`.
   - Item padding: `EdgeInsets.symmetric(horizontal: 6, vertical: 3)`.
   - On mobile (`screenWidth < 600`), render clean SVG icons with Tooltip (`SvgIcon(size: 16)`), preserving full labels on desktop.
4. `app/lib/widgets/selection_sub_bar.dart`:
   - Change `height: isHorizontal ? 44 : null` to `height: isHorizontal ? 32 : null`.
   - Change padding to `EdgeInsets.symmetric(horizontal: 6, vertical: 2)`.
   - Button padding: `EdgeInsets.symmetric(horizontal: 8, vertical: 2)`.
   - Use concise labels ("Retângulo", "Laço") or SVG icons + Tooltips.

---

## 5. Verification Method

1. **Static Inspection**:
   - Check `app/lib/widgets/moscaro_window_title_bar.dart:38-41`: verify `TargetPlatform.windows` is absent.
   - Check `app/lib/widgets/canvas_scaffold.dart`: verify `ZoomHudPill` block is removed from the overlay stack.
   - Check `app/lib/widgets/movable_toolbar_container.dart`: verify `Positioned` for `toolbarWidget` has no tight width/height override.
   - Check sub-bars (`eraser_sub_bar.dart`, `pen_slots_sub_bar.dart`, `cards_sub_bar.dart`, `selection_sub_bar.dart`): verify height is 32px and padding is compact.
2. **Graphify Sync**:
   - After implementer applies edits, run:
     `export PATH="$HOME/.local/bin:$PATH" && graphify update .`
3. **Runtime Invalidation Conditions**:
   - If `ToolbarPill` still shows dead space on the right, ensure no other parent sets a forced width constraint on `_mainPillKey`.
   - If Windows title bar does not show, verify Flutter runner on Windows has `window_manager` or window title bar integration enabled.
   - If settings button overflows, verify `left` and `right` in `canvas_scaffold.dart:2595-2596` are symmetrical (16px).
