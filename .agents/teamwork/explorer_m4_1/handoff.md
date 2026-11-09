# Handoff Report: Milestone 4 — Ergonomics of Sidebars & Note List

## 1. Observation

### 1.1 Scope 1: Sidebar Dimensions and Positioning
- **File**: `app/lib/widgets/note_sidebar.dart`
  - Lines 170–190:
    ```dart
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOutCubic,
      left: (widget.isOpen && _animateOpen) ? 24 : -390,
      top: 48,
      bottom: 24,
      ...
      child: SizedBox(
        width: 340,
        child: ClipRRect(
    ```
    *Observation*: `left` is fixed at `24` when open and `-390` when closed. `width` is hardcoded to `340.0`. On a smartphone screen such as the Samsung Galaxy S24 Ultra (`SM-S938B`) with logical width ~412px, `24 + 340 = 364px`, leaving only 48px on the right. On standard 390px (iPhone 14/15/16) or 360px Android devices, this occupies almost the entire screen or causes horizontal overflow. In landscape mode on mobile (logical height ~412px, width ~900px), a 340px width with 48px top margin is not optimized for short vertical height and fails to adapt proportionally.

- **File**: `app/lib/widgets/ai_sidebar.dart`
  - Lines 103–105:
    ```dart
    final settings = SettingsService.instance.settings;
    _widthNotifier = ValueNotifier<double>(settings.aiSidebarWidth);
    widget.onWidthChanged?.call(settings.aiSidebarWidth);
    ```
  - Lines 211–217:
    ```dart
    return AnimatedPositioned(
      duration: _isResizing ? Duration.zero : const Duration(milliseconds: 260),
      curve: Curves.easeInOutCubic,
      right: widget.isOpen ? 24 : -(currentWidth + 60),
      top: 48,
      bottom: 24,
      ...
    ```
  - Line 247:
    ```dart
    return SizedBox(
      width: currentWidth,
      child: Stack(
    ```
  - Lines 518–538:
    ```dart
    Positioned(
      left: -7,
      top: 0,
      bottom: 0,
      width: 14,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          ...
          onHorizontalDragUpdate: (details) {
            ...
            final double newW = (_dragStartWidth + deltaX).clamp(380.0, 840.0);
    ```
    *Observation*: `settings.aiSidebarWidth` defaults to `480.0px` (or clamped between 380px and 840px). On mobile smartphones with logical width ~412px, `480px` exceeds the screen width, clipping the assistant sidebar and breaking usability. The resize handle on the left edge (`clamp(380.0, 840.0)`) is tailored for desktop mouse dragging and conflicts with touch gestures on mobile. Furthermore, `AiSidebar` lacks a `TapRegion` outside-dismiss handler, unlike `NoteSidebar`.

- **File**: `app/lib/widgets/canvas_scaffold.dart`
  - Lines 2673–2675:
    ```dart
    onToggleSidebar: () {
      _isSidebarOpen = !_isSidebarOpen;
    },
    ```
  - Lines 3116–3118:
    ```dart
    onToggleAI: () {
      _isAIOpen = !_isAIOpen;
    },
    ```
  - Lines 3137–3141:
    ```dart
    onSelectNote: (selectedNote) {
      setState(() {
        _switchToNote(selectedNote);
      });
    },
    ```
    *Observation*: Opening both `NoteSidebar` and `AiSidebar` on a mobile screen causes visual overlap. When a user selects a note on mobile, the sidebar remains open, forcing the user to manually dismiss it before seeing their canvas note.

### 1.2 Scope 2: Note List Scrolling vs Reordering
- **File**: `app/lib/widgets/note_sidebar.dart`
  - Lines 387–425:
    ```dart
    return DragTarget<NoteDocument>(
      onWillAcceptWithDetails: (details) => true,
      onAcceptWithDetails: (details) async { ... },
      builder: (context, candidateData, rejectedData) {
        return ListView(
          padding: EdgeInsets.zero,
          children: [
            for (final notebook in filteredNotebooks)
              _buildNotebookItem(notebook, storage),
            ...
            for (final note in filteredRootNotes)
              _buildDraggableNoteItem(note, storage, indent: 0),
          ],
        );
      },
    );
    ```
  - Lines 648–660:
    ```dart
    return Draggable<NoteDocument>(
      data: note,
      onDragStarted: () {
        _closeActiveMenu();
        setState(() => _isDragging = true);
      },
      onDragEnd: (_) => setState(() {
        _isDragging = false;
        _dropHoverTargetId = null;
        _dropHoverZone = null;
      }),
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: 280,
          child: _buildNotePill(note, storage, indent: 0, isGhost: true),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.2,
        child: _buildNotePill(note, storage, indent: indent),
      ),
      child: _buildNotePill(...),
    );
    ```
    *Observation*: Every note in the list is wrapped in `Draggable<NoteDocument>`. In Flutter, `Draggable` uses `ImmediateMultiDragGestureRecognizer`, which intercepts pointer movements immediately upon touch contact and minimal displacement (`kTouchSlop`). Inside a `ListView`, this defeats the `Scrollable`'s `VerticalDragGestureRecognizer`, preventing vertical scrolling when a user swipes vertically over any note card on a touch screen.

---

## 2. Logic Chain

1. **Root Cause of Sidebar Obstruction on Mobile**:
   - `NoteSidebar` imposes a constant `width: 340` and `left: 24`, demanding at least 364px horizontally.
   - `AiSidebar` defaults to `aiSidebarWidth: 480` and minimum clamp `380`, which exceeds typical mobile portrait widths (360px–430px).
   - In portrait mode on a phone, sidebars need to act as ergonomic drawer panels occupying approximately 82% of the screen width (`screenWidth * 0.82`), leaving an 18% visible backdrop of the canvas that allows tapping outside to dismiss.
   - In landscape mode on a phone, vertical space is restricted (~390-412px), while horizontal space is ~800-900px. A width of `math.min(320.0, screenWidth * 0.42)` with compact vertical margins allows comfortable interaction without monopolizing the screen.
   - On desktop and tablet (`screenWidth >= 900`), the sidebars retain their standard width (~320-348px for notes, and user-resizable 320-600px for AI).

2. **Root Cause of Note List Scrolling Failure**:
   - Flutter's gesture arena resolves `ImmediateMultiDragGestureRecognizer` (used by `Draggable`) over `VerticalDragGestureRecognizer` (used by `Scrollable` / `ListView`) whenever a finger moves.
   - Because notes occupy the full width and vertical height of the list, touching anywhere on the list triggers `Draggable` rather than scrolling.
   - Replacing `Draggable<NoteDocument>` with `LongPressDraggable<NoteDocument>` resolves the conflict:
     * Normal dragging gestures immediately pass through to `ListView`, enabling fluid vertical scrolling.
     * Pressing and holding for a short delay (`delay: const Duration(milliseconds: 280)`) with haptic feedback (`hapticFeedbackOnStart: true`) activates drag mode.
     * The rich hierarchical drop logic (`DragTarget<NoteDocument>` for reordering before/after, nesting as subnotes, moving to notebooks, and trashing) is completely preserved.
   - Adding `MoscaroSleekScrollbar` wrapping `ListView` with `BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())` ensures smooth visual and tactile feedback complying with Moscaro v2 design rules.

3. **Inter-Sidebar and Mobile Ergonomics**:
   - On screens with `screenWidth < 600`, opening `NoteSidebar` must close `AiSidebar`, and opening `AiSidebar` must close `NoteSidebar` to avoid dual-overlay clashes.
   - In `canvas_scaffold.dart`, when a note is selected in `onSelectNote`, mobile devices (`screenWidth < 600`) should auto-dismiss `NoteSidebar` so the user directly views the selected canvas note.
   - `AiSidebar` must be wrapped in `TapRegion(groupId: 'ai_sidebar_region')`, and the AI button in `toolbar_pill.dart` must also join `ai_sidebar_region`, replicating the outside-tap-to-dismiss behavior of `NoteSidebar`.

---

## 3. Caveats

- **No Caveats**: The codebase already has well-structured `DragTarget` handlers and `TapRegion` infrastructure. `LongPressDraggable` is a drop-in replacement for `Draggable` in Flutter's widget library with identical type signatures and callbacks (`data`, `onDragStarted`, `onDragEnd`, `feedback`, `childWhenDragging`, `child`).
- Desktop mouse users: A 280ms hold delay for dragging notes prevents accidental drag activation during rapid single-clicks to select notes and double-clicks to rename notes.

---

## 4. Conclusion & Proposed Implementation

### 4.1 Changes in `app/lib/widgets/note_sidebar.dart`

#### A. Imports
Add `dart:math` and `MoscaroWindowTitleBar` / `MoscaroSleekScrollbar`:
```dart
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'moscaro_window_title_bar.dart';
import 'note_models.dart';
import 'svg_icon.dart';
import '../services/workspace_storage_service.dart';
import '../models/canvas_card_model.dart';
```

#### B. Dynamic Width Helper in `_NoteSidebarState`
```dart
  double _calculateSidebarWidth(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    final screenWidth = media.width;
    final screenHeight = media.height;
    final isPortrait = screenHeight >= screenWidth;

    if (screenWidth < 600 || (isPortrait && screenWidth < 700)) {
      // Mobile Portrait: 82% of screen width (leaves visible backdrop for tap to dismiss)
      return screenWidth * 0.82;
    } else if (!isPortrait && screenHeight < 600) {
      // Mobile Landscape: min(320.0, screenWidth * 0.42)
      return math.min(320.0, screenWidth * 0.42);
    } else if (screenWidth < 900) {
      // Intermediate (small tablets / foldables)
      return math.min(340.0, screenWidth * 0.45);
    } else {
      // Desktop / Large Tablet: Standard width
      return 340.0;
    }
  }
```

#### C. Responsive Positioning in `build`
Replace lines 170–191 with:
```dart
        final sidebarWidth = _calculateSidebarWidth(context);
        final media = MediaQuery.sizeOf(context);
        final isMobile = media.width < 600 || media.height < 600;
        final leftMargin = isMobile ? 12.0 : 24.0;
        final topMargin = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
            ? math.max(12.0, MediaQuery.paddingOf(context).top + 6.0)
            : (isMobile ? 14.0 : 48.0);
        final bottomMargin = isMobile ? 14.0 : 24.0;

        return AnimatedPositioned(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOutCubic,
          left: (widget.isOpen && _animateOpen) ? leftMargin : -(sidebarWidth + 60.0),
          top: topMargin,
          bottom: bottomMargin,
          onEnd: () {
            if (!widget.isOpen && mounted && _keepMounted) {
              setState(() => _keepMounted = false);
            }
          },
          child: RepaintBoundary(
            child: TapRegion(
              groupId: 'note_sidebar_region',
              onTapOutside: (_) {
                if (widget.isOpen) {
                  widget.onClose?.call();
                }
              },
              child: SizedBox(
                width: sidebarWidth,
                child: ClipRRect(
```

#### D. Note List Scrolling & Scrollbar in `_buildNotebooksAndNotesTree`
Wrap `ListView` in `MoscaroSleekScrollbar` with `BouncingScrollPhysics`:
```dart
      builder: (context, candidateData, rejectedData) {
        return MoscaroSleekScrollbar(
          child: ListView(
            padding: EdgeInsets.zero,
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            children: [
              // 1. Cadernos / Disciplinas
              for (final notebook in filteredNotebooks)
                _buildNotebookItem(notebook, storage),

              if (filteredRootNotes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Text(
                    'NOTAS INDEPENDENTES',
                    style: TextStyle(
                      color: MoscaroTokens.textSecondary.withValues(alpha: 0.6),
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                for (final note in filteredRootNotes)
                  _buildDraggableNoteItem(note, storage, indent: 0),
              ],
            ],
          ),
        );
      },
```

#### E. LongPressDraggable in `_buildDraggableNoteItem`
Replace `Draggable<NoteDocument>` with `LongPressDraggable<NoteDocument>` (around lines 649–690):
```dart
              return LongPressDraggable<NoteDocument>(
                data: note,
                delay: const Duration(milliseconds: 280),
                hapticFeedbackOnStart: true,
                onDragStarted: () {
                  _closeActiveMenu();
                  setState(() => _isDragging = true);
                },
                onDragEnd: (_) => setState(() {
                  _isDragging = false;
                  _dropHoverTargetId = null;
                  _dropHoverZone = null;
                }),
                onDraggableCanceled: (_, __) => setState(() {
                  _isDragging = false;
                  _dropHoverTargetId = null;
                  _dropHoverZone = null;
                }),
                feedback: Material(
                  color: Colors.transparent,
                  child: SizedBox(
                    width: math.min(280.0, _calculateSidebarWidth(context) - 36),
                    child: _buildNotePill(note, storage, indent: 0, isGhost: true),
                  ),
                ),
                childWhenDragging: Opacity(
                  opacity: 0.2,
                  child: _buildNotePill(note, storage, indent: indent),
                ),
                child: _buildNotePill(
                  note,
                  storage,
                  indent: indent,
                  isSubnoteHighlight: isInsideDrop,
                  hasChildren: hasChildren,
                  isExpanded: isExpanded,
                  onToggleExpand: () {
                    _closeActiveMenu();
                    setState(() {
                      if (isExpanded) {
                        _expandedNoteIds.remove(note.id);
                      } else {
                        _expandedNoteIds.add(note.id);
                      }
                    });
                  },
                ),
              );
```

---

### 4.2 Changes in `app/lib/widgets/ai_sidebar.dart`

#### A. Imports
Add `dart:math` and `MoscaroWindowTitleBar`:
```dart
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'moscaro_window_title_bar.dart';
...
```

#### B. Dynamic Width Helper in `AiSidebarState`
```dart
  double _calculateSidebarWidth(BuildContext context, double userWidth) {
    final media = MediaQuery.sizeOf(context);
    final screenWidth = media.width;
    final screenHeight = media.height;
    final isPortrait = screenHeight >= screenWidth;

    if (screenWidth < 600 || (isPortrait && screenWidth < 700)) {
      // Mobile Portrait: 82% of screen width
      return screenWidth * 0.82;
    } else if (!isPortrait && screenHeight < 600) {
      // Mobile Landscape: min(320.0, screenWidth * 0.42)
      return math.min(320.0, screenWidth * 0.42);
    } else if (screenWidth < 900) {
      // Intermediate
      return math.min(userWidth, screenWidth * 0.45);
    } else {
      // Desktop / Tablet
      return userWidth.clamp(320.0, screenWidth * 0.60);
    }
  }
```

#### C. Responsive Positioning, Margins & TapRegion in `build`
Replace lines 206–234 with:
```dart
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: _widthNotifier,
      builder: (context, userWidth, _) {
        final media = MediaQuery.sizeOf(context);
        final isMobile = media.width < 600 || media.height < 600;
        final effectiveWidth = _calculateSidebarWidth(context, userWidth);
        final rightMargin = isMobile ? 12.0 : 24.0;
        final topMargin = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
            ? math.max(12.0, MediaQuery.paddingOf(context).top + 6.0)
            : (isMobile ? 14.0 : 48.0);
        final bottomMargin = isMobile ? 14.0 : 24.0;

        return AnimatedPositioned(
          duration: _isResizing ? Duration.zero : const Duration(milliseconds: 260),
          curve: Curves.easeInOutCubic,
          right: widget.isOpen ? rightMargin : -(effectiveWidth + 60.0),
          top: topMargin,
          bottom: bottomMargin,
          child: IgnorePointer(
            ignoring: !widget.isOpen,
            child: RepaintBoundary(
              child: TapRegion(
                groupId: 'ai_sidebar_region',
                onTapOutside: (_) {
                  if (widget.isOpen) {
                    widget.onClose();
                  }
                },
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    MoscaroThemeController.instance,
                    SettingsService.instance,
                  ]),
                  builder: (context, _) {
                    return _buildSidebarContainer(effectiveWidth, isMobile: isMobile);
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
```

#### D. Conditional Resize Handle and Expanded Mode Button in `_buildSidebarContainer`
- In `_buildSidebarContainer(double currentWidth, {bool isMobile = false})`:
  Hide the resize handle on mobile:
  ```dart
  if (!isMobile)
    Positioned(
      left: -7,
      top: 0,
      bottom: 0,
      width: 14,
      child: MouseRegion(...),
    ),
  ```
  Hide the expanded mode button on mobile:
  ```dart
  if (!isMobile) ...[
    const SizedBox(width: 4),
    IconButton(
      tooltip: isExpanded ? 'Modo Padrao (480px)' : 'Modo Estudo Amplo (700px)',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      icon: Icon(
        isExpanded ? Icons.view_sidebar_rounded : Icons.open_in_full_rounded,
        color: isExpanded ? accent : textSecondary,
        size: 15,
      ),
      onPressed: () {
        final targetWidth = isExpanded ? 480.0 : 700.0;
        _widthNotifier.value = targetWidth;
        widget.onWidthChanged?.call(targetWidth);
        SettingsService.instance.updateSettings(settings.copyWith(aiSidebarWidth: targetWidth));
      },
    ),
  ],
  ```

---

### 4.3 Changes in `app/lib/widgets/toolbar_pill.dart`

Wrap the AI action button in `TapRegion(groupId: 'ai_sidebar_region')` (lines 456–463):
```dart
              // 7. Botão IA (SVG)
              TapRegion(
                groupId: 'ai_sidebar_region',
                child: _ToolbarActionButton(
                  assetName: 'ai',
                  tooltip: widget.isAIOpen ? 'Fechar IA' : 'Assistente STEM IA',
                  onPressed: widget.onToggleAI,
                  iconSize: iconSize,
                  customActiveColor: widget.isAIOpen ? MoscaroTokens.auroraPurple : null,
                ),
              ),
```

---

### 4.4 Changes in `app/lib/widgets/canvas_scaffold.dart`

#### A. Mobile Mutual Exclusivity and Note Selection Dismissal
- In `onToggleSidebar` (line 2673):
  ```dart
  onToggleSidebar: () {
    setState(() {
      _isSidebarOpen = !_isSidebarOpen;
      if (_isSidebarOpen && MediaQuery.sizeOf(context).width < 600) {
        _isAIOpen = false;
      }
    });
  },
  ```
- In `onToggleAI` (line 3116):
  ```dart
  onToggleAI: () {
    setState(() {
      _isAIOpen = !_isAIOpen;
      if (_isAIOpen && MediaQuery.sizeOf(context).width < 600) {
        _isSidebarOpen = false;
      }
    });
  },
  ```
- In `onSelectNote` for `NoteSidebar` (line 3137):
  ```dart
  onSelectNote: (selectedNote) {
    setState(() {
      _switchToNote(selectedNote);
      if (MediaQuery.sizeOf(context).width < 600) {
        _isSidebarOpen = false;
      }
    });
  },
  ```

---

## 5. Verification Method

1. **Static Syntax & Code Inspection**:
   - Inspect `note_sidebar.dart` to verify that `Draggable` is replaced with `LongPressDraggable` with `delay: const Duration(milliseconds: 280)`.
   - Verify `_calculateSidebarWidth` correctly calculates `screenWidth * 0.82` for portrait (`screenWidth < 600`), `math.min(320.0, screenWidth * 0.42)` for landscape, and standard width on desktop.
   - Inspect `ai_sidebar.dart` for dynamic width and `TapRegion(groupId: 'ai_sidebar_region')`.
   - Inspect `toolbar_pill.dart` for `TapRegion(groupId: 'ai_sidebar_region')`.

2. **Mobile Device Emulation (e.g. Galaxy S24 Ultra - 412x915)**:
   - **Portrait Mode**: Open `NoteSidebar`. It should occupy ~338px with a ~62px visible backdrop on the right. Tapping on the backdrop immediately dismisses the sidebar.
   - **Swipe Scrolling**: Place a finger directly on any note card in the list and swipe up and down. The list must scroll fluidly without initiating a drag or locking pointer position.
   - **Long Press Reordering**: Press and hold on a note for ~300ms. A subtle haptic vibration occurs, and the floating feedback card appears. Dragging before/after another note, into a notebook, or into the trash highlights the destination drop zone.
   - **AI Sidebar in Portrait**: Open `AiSidebar`. It should occupy ~338px with a ~62px visible backdrop on the left. The 700px expand button and left resize handle are hidden. Tapping on the canvas backdrop dismisses the sidebar.
   - **Landscape Mode**: Rotate the device to landscape (e.g. 915x412). Open either sidebar; it occupies ~320px, leaving more than 550px of visible canvas.

3. **Invalidation Conditions**:
   - Swiping vertically on a note card initiates a drag rather than scrolling the list.
   - Sidebars occupy 100% of the screen or overflow horizontally in portrait mode on screens with width < 450px.
   - Tapping outside the sidebar on the backdrop does not dismiss the sidebar.
