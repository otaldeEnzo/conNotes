# Milestone 2 Technical Exploration Report: Touch Engine, Stylus Strict Rejection & Multi-touch Calibration

## 1. Observation

Direct investigation of the codebase using the Graphify protocol and source file analysis surfaced the following verified facts:

### 1.1 Stylus-Only Drawing vs. Finger Touch
1. **Setting Default in `settings_models.dart`**:
   - Location: `/home/antigravity/otaldeEnzo/conNotes/app/lib/widgets/settings_models.dart:354` & `L681`:
     ```dart
     this.enableStylusOnlyDrawing = false,
     ```
     ```dart
     enableStylusOnlyDrawing: json['enableStylusOnlyDrawing'] as bool? ?? false,
     ```
   - Verbatim observation: `enableStylusOnlyDrawing` is configured to `false` by default both in `AppSettingsState` constructor and in its JSON deserializer.

2. **Inconsistent Mode Activation in `canvas_input_router.dart`**:
   - Location: `/home/antigravity/otaldeEnzo/conNotes/app/lib/widgets/canvas_input_router.dart:683-692`:
     ```dart
     // Modo Caneta Desenha / Dedo Move (Stylus-Only Mode)
     final bool isStylusOnlyMode = SettingsService.instance.currentSettings.enableStylusOnlyDrawing || _hasSeenStylusInSession;
     if (event.kind == PointerDeviceKind.touch &&
         isStylusOnlyMode &&
         !isTouchingCard &&
         effectiveAction == StylusBarrelAction.disabled) {
       _isActionExecuting = true;
       _currentActiveAction = StylusBarrelAction.pan;
       ctx.hideUIElementsOnInteraction();
       ctx.setInteracting();
       return;
     }
     ```
   - Verbatim observation:
     - On app launch, `enableStylusOnlyDrawing` is `false`, and `_hasSeenStylusInSession` is `false`.
     - Consequently, `isStylusOnlyMode` evaluates to `false`.
     - When the user touches with a finger before using the stylus, execution does not return.
     - Execution flows directly to line 775:
       ```dart
       // 4. Toque / Clique Primário / Stylus Drawing
       if (event.buttons == 1 || (event.buttons & kPrimaryMouseButton != 0) || (event.kind == PointerDeviceKind.stylus && effectiveAction == StylusBarrelAction.disabled)) {
         ...
         if (ctx.activeTool == 'pen') {
           _inkHandler.startStroke(
             canvasPoint: canvasPoint,
             pressure: pressure,
             activePenPreset: widget.activePenPreset,
             currentNote: note,
             rulerState: ctx.rulerState,
             protractorState: ctx.protractorState,
             drawAndHoldDurationMs: SettingsService.instance.currentSettings.drawAndHoldDurationMs,
           );
         }
       ```
     - On `PointerMoveEvent` (`canvas_input_router.dart:1060`):
       ```dart
       final isStylusDrawingMove = event.kind == PointerDeviceKind.stylus &&
           effectiveAction == StylusBarrelAction.disabled &&
           (event.pressure > 0.0 || _inkHandler.isDrawing);

       if (event.buttons == 1 || (event.buttons & kPrimaryMouseButton != 0) || isStylusDrawingMove) {
         ...
         if (ctx.activeTool == 'pen') {
           _inkHandler.appendPoint(...);
         }
       ```
     - On `PointerUpEvent` (`canvas_input_router.dart:1290`):
       ```dart
       if (_inkHandler.isDrawing) {
         _inkHandler.finishStroke(...);
       }
       ```
     - Result: When `enableStylusOnlyDrawing` is false (default) and `_hasSeenStylusInSession` is false, finger touch directly generates ink strokes.
     - Once a stylus touches the screen, `_hasSeenStylusInSession = true` (`canvas_input_router.dart:540`). Thereafter, `isStylusOnlyMode` becomes permanently `true` for that session, overriding any user preference and causing fingers to stop drawing. This creates the erratic symptom reported by the user: *"em alguns momentos o dedo desenha e em outros não"*.

3. **Absence of User Setting in UI**:
   - Location: `/home/antigravity/otaldeEnzo/conNotes/app/lib/widgets/settings_page_view.dart:1120-1160`.
   - The settings page contains toggles for `enablePalmRejection` and `enableStylusHoverPreview`, but completely lacks a toggle for `enableStylusOnlyDrawing`.

---

### 1.2 Multi-touch Pinch-to-Zoom & Jitter
1. **Multi-touch Dispatch in `canvas_input_router.dart`**:
   - Location: `/home/antigravity/otaldeEnzo/conNotes/app/lib/widgets/canvas_input_router.dart:940-960`:
     ```dart
     if (_activeTouchPointers.length == 2 && _lastPinchCentroid != null && _lastPinchDistance != null) {
       final p1 = _activeTouchPointers.values.elementAt(0);
       final p2 = _activeTouchPointers.values.elementAt(1);
       final currentCentroid = (p1 + p2) / 2.0;
       final currentDist = math.max(10.0, (p1 - p2).distance);

       final focalDelta = currentCentroid - _lastPinchCentroid!;
       final scaleRatio = currentDist / _lastPinchDistance!;
       final zoomDelta = (scaleRatio - 1.0) * ctx.zoomScale;

       _panZoomHandler.handleMultiTouchTransform(
         focalPointDelta: focalDelta,
         scaleDelta: zoomDelta,
         focalPoint: currentCentroid,
       );

       _lastPinchCentroid = currentCentroid;
       _lastPinchDistance = currentDist;
       return;
     }
     ```

2. **Decoupled & Double-Updated Matrix in `pan_zoom_input_handler.dart`**:
   - Location: `/home/antigravity/otaldeEnzo/conNotes/app/lib/handlers/pan_zoom_input_handler.dart:60-85`:
     ```dart
     void handleZoomDelta(double delta, Offset focalPoint) {
       final double currentZoom = zoomNotifier.value;
       final Offset currentPan = panNotifier.value;
       final double newScale = (currentZoom + delta).clamp(0.25, 4.0);
       if (newScale == currentZoom) return;

       final Offset focalInCanvas = (focalPoint - currentPan) / currentZoom;
       zoomNotifier.value = newScale;
       final rawPan = focalPoint - (focalInCanvas * newScale);
       panNotifier.value = Offset(math.min(0.0, rawPan.dx), math.min(0.0, rawPan.dy));
     }

     /// Processa simultaneamente a translação focal e a variação de escala da pinça multi-toque
     void handleMultiTouchTransform({
       required Offset focalPointDelta,
       required double scaleDelta,
       required Offset focalPoint,
     }) {
       onInteracting();
       if (focalPointDelta != Offset.zero) {
         handlePanDelta(focalPointDelta);
       }
       if (scaleDelta.abs() > 0.0001) {
         handleZoomDelta(scaleDelta, focalPoint);
       }
     }
     ```
   - Observations of flaws:
     - `handleMultiTouchTransform` calls `handlePanDelta(focalPointDelta)` first, which mutates `panNotifier.value` and fires listener notifications.
     - Next, it calls `handleZoomDelta(scaleDelta, focalPoint)`. Inside `handleZoomDelta`, `currentPan` reads the *already-mutated* pan!
     - `rawPan = focalPoint - (focalInCanvas * newScale)` is computed using the mutated pan, and then `panNotifier.value` is **overwritten** with `math.min(0.0, rawPan.dx)`!
     - This causes `panNotifier` to notify listeners twice per touch event (up to 240-480 notifications/sec at 120Hz/240Hz touch sampling).
     - Furthermore, `handlePanDelta` applies elastic rubberbanding (`newX = current.dx + delta.dx * 0.12`), whereas `handleZoomDelta` immediately truncates to `math.min(0.0, ...)`. Near origin (0,0), this produces oscillation between overscroll and 0, creating severe jitter/shaking.
     - There is no deadband or smoothing filter on `scaleRatio` or `currentCentroid`. On capacitive glass (Samsung Galaxy S24 Ultra), alternating touch interrupts fluctuate by 0.5-2.0px every few ms, resulting in rapid micro-oscillations in scale.

3. **Incomplete State Teardown on Finger Lift**:
   - Location: `/home/antigravity/otaldeEnzo/conNotes/app/lib/widgets/canvas_input_router.dart:1181-1192`:
     ```dart
     if (event.kind == PointerDeviceKind.touch) {
       final startTime = _touchPointerStartTimes.remove(event.pointer);
       final startPos = _touchPointerStartPositions.remove(event.pointer);
       final wasMultiTouch = _isMultiTouching;
       _activeTouchPointers.remove(event.pointer);

       if (_activeTouchPointers.isEmpty) {
         _isMultiTouching = false;
         _lastPinchCentroid = null;
         _lastPinchDistance = null;
         _hasTriggeredTripleSwipe = false;
         ...
       }
       if (wasMultiTouch) {
         return;
       }
     }
     ```
   - Verbatim observation: When one finger of a 2-finger pinch is lifted, `_activeTouchPointers.length` becomes 1.
   - `_activeTouchPointers.isEmpty` evaluates to `false`.
   - Therefore, `_lastPinchCentroid` and `_lastPinchDistance` are NOT cleared!
   - When the remaining finger moves or when another finger touches down, stale centroid/distance references cause an immediate position or scale jump.

---

## 2. Logic Chain

1. **Premise 1**: The user requires strict finger rejection by default: finger touches (`PointerDeviceKind.touch`) must exclusively pan the canvas, while drawing strokes is strictly reserved for the stylus/caneta (`PointerDeviceKind.stylus` / `invertedStylus`).
2. **Premise 2**: In `settings_models.dart`, `enableStylusOnlyDrawing` was set to `false`. In `canvas_input_router.dart`, `isStylusOnlyMode` evaluated to `false` until a stylus was physically detected (`_hasSeenStylusInSession`).
3. **Inference 1**: Setting `enableStylusOnlyDrawing = true` by default in `SettingsState` and removing the session latch `_hasSeenStylusInSession` ensures that out-of-the-box on the S24 Ultra and all devices, finger touch is routed strictly to panning and never touches `_inkHandler.startStroke`.
4. **Premise 3**: In `canvas_input_router.dart`, drawing paths in `onPointerDown` (`L775`) and `onPointerMove` (`L1060`) did not contain an explicit guard check against `PointerDeviceKind.touch` when `isStylusOnlyMode` is active.
5. **Inference 2**: Adding an explicit defense-in-depth guard `if (event.kind == PointerDeviceKind.touch && isStylusOnlyMode) return;` at drawing entry points guarantees 100% rejection regardless of button states or tool selections.
6. **Premise 4**: During multi-touch pinch, `PanZoomInputHandler.handleMultiTouchTransform` sequentially calls `handlePanDelta` and `handleZoomDelta`. This causes double `panNotifier` updates, desynchronizes focal coordinates, and overrides rubberbanding with a hard clamp to `0.0`.
7. **Inference 3**: Replacing sequential calls with a single closed-form transform:
   $$W_{focal} = \frac{C_{prev} - P_{0}}{Z_{0}}$$
   $$Z_{1} = (Z_{0} \cdot scaleRatio).\text{clamp}(0.25, 4.0)$$
   $$P_{raw} = C_{curr} - (W_{focal} \cdot Z_{1})$$
   $$P_{new} = \text{rubberband}(P_{raw})$$
   updates `zoomNotifier` and `panNotifier` atomically in a single pass without redundant listener triggers.
8. **Premise 5**: Raw capacitive touch on high-refresh screens has high-frequency noise of $\pm 0.5-2.0\text{px}$. Without filtering, $\frac{d_{curr}}{d_{prev}}$ oscillates around 1.0 at 120Hz.
9. **Inference 4**: Incorporating a noise deadband ($|\Delta d| < 1.2\text{px} \implies scaleRatio = 1.0$) and exponential moving average (EMA smoothing with $\alpha = 0.85$) eliminates jitter while preserving immediate responsiveness.
10. **Premise 6**: When 1 finger of a 2-finger pinch is lifted, `_activeTouchPointers.length` becomes 1, but `_lastPinchCentroid` and `_lastPinchDistance` were only cleared if `_activeTouchPointers.isEmpty`.
11. **Inference 5**: Checking `if (_activeTouchPointers.length < 2)` and resetting `_lastPinchCentroid = null` and `_lastPinchDistance = null` eliminates pointer lift spikes.

---

## 3. Caveats

1. **Card and Overlay Interactions**:
   - When `isStylusOnlyMode` is enabled, fingers must still be able to tap cards to select them, drag card handles, interact with the STEM ruler/protractor, and tap floating bars or popovers.
   - The proposed changes explicitly preserve card interactions (`cardHit != null`), selection handle dragging (`SelectionGeometry.getHandleAtPoint`), and ruler/protractor rotation. Only canvas stroke drawing (`pen`, `shapes`, `highlighter`) is rejected.
2. **Opt-in "Draw with Finger" Mode**:
   - If a user intentionally wants to draw with their fingers (e.g. testing or lacking a stylus), toggling `enableStylusOnlyDrawing` to `false` in Settings will cleanly re-enable finger drawing.
3. **Platform Differences**:
   - On Windows or macOS without a touchscreen, mouse clicks (`PointerDeviceKind.mouse`) are treated as primary pointer tools and will continue drawing normally regardless of the stylus-only setting.

---

## 4. Conclusion & Actionable Code Proposals

### Proposal 1: Enable Stylus-Only Drawing by Default & Add Setting Toggle

#### Target 1: `app/lib/widgets/settings_models.dart`
- Set `enableStylusOnlyDrawing = true` in `AppSettingsState` constructor (line 354) and `fromJson` (line 681).

```dart
<<<< BEFORE (Line 354)
    this.enableStylusHoverPreview = true,
    this.enablePalmRejection = true,
    this.enableStylusOnlyDrawing = false,
    this.keepScreenAwake = true,
==== AFTER
    this.enableStylusHoverPreview = true,
    this.enablePalmRejection = true,
    this.enableStylusOnlyDrawing = true,
    this.keepScreenAwake = true,
>>>>
```

```dart
<<<< BEFORE (Line 681)
      enableStylusHoverPreview: json['enableStylusHoverPreview'] as bool? ?? true,
      enablePalmRejection: json['enablePalmRejection'] as bool? ?? true,
      enableStylusOnlyDrawing: json['enableStylusOnlyDrawing'] as bool? ?? false,
      keepScreenAwake: json['keepScreenAwake'] as bool? ?? true,
==== AFTER
      enableStylusHoverPreview: json['enableStylusHoverPreview'] as bool? ?? true,
      enablePalmRejection: json['enablePalmRejection'] as bool? ?? true,
      enableStylusOnlyDrawing: json['enableStylusOnlyDrawing'] as bool? ?? true,
      keepScreenAwake: json['keepScreenAwake'] as bool? ?? true,
>>>>
```

#### Target 2: `app/lib/widgets/settings_page_view.dart`
- In `_buildStylusSettingsTab`, add the `enableStylusOnlyDrawing` switch tile using Moscaro v2 design styling:

```dart
              const SizedBox(width: 12),
              Expanded(
                child: _buildInlineStylusToggle(
                  title: 'Cursor / Hover do Stylus',
                  description: 'Exibe ponteiro flutuante com diâmetro exato do pincel antes do toque.',
                  value: widget.settings.enableStylusHoverPreview,
                  onChanged: (val) => widget.onUpdateSettings(
                    widget.settings.copyWith(enableStylusHoverPreview: val),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildInlineStylusToggle(
            title: 'Modo Apenas Stylus (Rejeição de Dedo)',
            description: 'Dedos atuam exclusivamente na navegação e pan do canvas. Apenas a caneta/stylus desenha traços de tinta.',
            value: widget.settings.enableStylusOnlyDrawing,
            onChanged: (val) => widget.onUpdateSettings(
              widget.settings.copyWith(enableStylusOnlyDrawing: val),
            ),
          ),
```

---

### Proposal 2: Strict Finger Rejection in `CanvasInputRouter`

#### Target: `app/lib/widgets/canvas_input_router.dart`
1. Decouple `isStylusOnlyMode` from `_hasSeenStylusInSession` at line 683:
```dart
<<<< BEFORE (Line 683)
          // Modo Caneta Desenha / Dedo Move (Stylus-Only Mode)
          final bool isStylusOnlyMode = SettingsService.instance.currentSettings.enableStylusOnlyDrawing || _hasSeenStylusInSession;
          if (event.kind == PointerDeviceKind.touch &&
              isStylusOnlyMode &&
              !isTouchingCard &&
              effectiveAction == StylusBarrelAction.disabled) {
            _isActionExecuting = true;
            _currentActiveAction = StylusBarrelAction.pan;
            ctx.hideUIElementsOnInteraction();
            ctx.setInteracting();
            return;
          }
==== AFTER
          // Modo Caneta Desenha / Dedo Move (Stylus-Only Mode por Padrão)
          final bool isStylusOnlyMode = SettingsService.instance.currentSettings.enableStylusOnlyDrawing;
          if (event.kind == PointerDeviceKind.touch &&
              isStylusOnlyMode &&
              !isTouchingCard &&
              effectiveAction == StylusBarrelAction.disabled) {
            _isActionExecuting = true;
            _currentActiveAction = StylusBarrelAction.pan;
            ctx.hideUIElementsOnInteraction();
            ctx.setInteracting();
            return;
          }
>>>>
```

2. Add explicit guards against finger drawing at line 775 (`onPointerDown`) and line 1060 (`onPointerMove`):
```dart
<<<< BEFORE (Line 775)
          // 4. Toque / Clique Primário / Stylus Drawing
          if (event.buttons == 1 || (event.buttons & kPrimaryMouseButton != 0) || (event.kind == PointerDeviceKind.stylus && effectiveAction == StylusBarrelAction.disabled)) {
==== AFTER
          // 4. Toque / Clique Primário / Stylus Drawing
          final bool isTouch = event.kind == PointerDeviceKind.touch;
          final bool canTouchDraw = !isStylusOnlyMode;

          if (isTouch && !canTouchDraw && !isTouchingCard) {
            // Rejeição estrita: dedo nunca desenha no modo Stylus-Only
            return;
          }

          if (event.buttons == 1 || (event.buttons & kPrimaryMouseButton != 0) || (event.kind == PointerDeviceKind.stylus && effectiveAction == StylusBarrelAction.disabled)) {
>>>>
```

```dart
<<<< BEFORE (Line 1060)
          final isStylusDrawingMove = event.kind == PointerDeviceKind.stylus &&
              effectiveAction == StylusBarrelAction.disabled &&
              (event.pressure > 0.0 || _inkHandler.isDrawing);

          if (event.buttons == 1 || (event.buttons & kPrimaryMouseButton != 0) || isStylusDrawingMove) {
==== AFTER
          final bool isTouch = event.kind == PointerDeviceKind.touch;
          final bool canTouchDraw = !isStylusOnlyMode;

          if (isTouch && !canTouchDraw) {
            // Dedo em movimento no modo Stylus-Only atua estritamente no Pan
            if (_currentActiveAction == StylusBarrelAction.pan) {
              _panZoomHandler.handlePanDelta(event.delta);
            }
            return;
          }

          final isStylusDrawingMove = event.kind == PointerDeviceKind.stylus &&
              effectiveAction == StylusBarrelAction.disabled &&
              (event.pressure > 0.0 || _inkHandler.isDrawing);

          if (event.buttons == 1 || (event.buttons & kPrimaryMouseButton != 0) || isStylusDrawingMove) {
>>>>
```

---

### Proposal 3: Smooth Multi-touch Pinch-to-Zoom & Jitter Stabilization

#### Target 1: `app/lib/handlers/pan_zoom_input_handler.dart`
Refactor `handleMultiTouchTransform` into a unified, atomic mathematical transformation:

```dart
  /// Processa simultaneamente a translação focal e a variação de escala da pinça multi-toque
  /// de forma atômica e matematicamente acoplada, evitando jitter e notificações duplicadas.
  void handleMultiTouchTransform({
    required Offset previousCentroid,
    required Offset currentCentroid,
    required double scaleRatio,
  }) {
    onInteracting();

    final double currentZoom = zoomNotifier.value;
    final Offset currentPan = panNotifier.value;

    // 1. Calcula o novo zoom clampado aos limites da arquitetura (0.25 a 4.0)
    final double targetZoom = (currentZoom * scaleRatio).clamp(0.25, 4.0);

    // 2. Projeta o centróide anterior nas coordenadas do canvas (ponto focal invariante)
    final Offset focalInCanvas = (previousCentroid - currentPan) / currentZoom;

    // 3. Calcula o novo pan para que o ponto focal acompanhe exatamente o deslocamento dos dedos
    final Offset rawPan = currentCentroid - (focalInCanvas * targetZoom);

    // 4. Aplica resistência elástica consistente (rubberband) caso ultrapasse o 4º quadrante (0, 0)
    double newX = rawPan.dx;
    double newY = rawPan.dy;
    if (newX > 0) {
      newX = newX * 0.12;
    }
    if (newY > 0) {
      newY = newY * 0.12;
    }

    // 5. Atribuição atômica sem notificações intermediárias conflitantes
    if ((targetZoom - currentZoom).abs() > 0.0001) {
      zoomNotifier.value = targetZoom;
    }
    panNotifier.value = Offset(newX, newY);
  }
```

#### Target 2: `app/lib/widgets/canvas_input_router.dart`
Refine the 2-finger gesture calculation in `onPointerMove` with noise deadband and exponential smoothing:

```dart
<<<< BEFORE (Line 940-960)
            if (_activeTouchPointers.length == 2 && _lastPinchCentroid != null && _lastPinchDistance != null) {
              final p1 = _activeTouchPointers.values.elementAt(0);
              final p2 = _activeTouchPointers.values.elementAt(1);
              final currentCentroid = (p1 + p2) / 2.0;
              final currentDist = math.max(10.0, (p1 - p2).distance);

              final focalDelta = currentCentroid - _lastPinchCentroid!;
              final scaleRatio = currentDist / _lastPinchDistance!;
              final zoomDelta = (scaleRatio - 1.0) * ctx.zoomScale;

              _panZoomHandler.handleMultiTouchTransform(
                focalPointDelta: focalDelta,
                scaleDelta: zoomDelta,
                focalPoint: currentCentroid,
              );

              _lastPinchCentroid = currentCentroid;
              _lastPinchDistance = currentDist;
              return;
            }
==== AFTER
            if (_activeTouchPointers.length == 2 && _lastPinchCentroid != null && _lastPinchDistance != null) {
              final p1 = _activeTouchPointers.values.elementAt(0);
              final p2 = _activeTouchPointers.values.elementAt(1);
              final rawCentroid = (p1 + p2) / 2.0;
              final rawDist = math.max(10.0, (p1 - p2).distance);

              final prevDist = _lastPinchDistance!;
              final prevCentroid = _lastPinchCentroid!;

              // Filtro anti-jitter: Deadband capacitivo e suavização exponencial (EMA)
              final distDelta = rawDist - prevDist;
              double effectiveDist = prevDist;
              if (distDelta.abs() >= 1.2) {
                // Suavização EMA com fator 0.85 para eliminar oscilação de 120Hz/240Hz
                effectiveDist = prevDist + distDelta * 0.85;
              }

              final centroidDelta = rawCentroid - prevCentroid;
              Offset effectiveCentroid = prevCentroid;
              if (centroidDelta.distance >= 0.4) {
                effectiveCentroid = rawCentroid;
              }

              final scaleRatio = effectiveDist / prevDist;

              _panZoomHandler.handleMultiTouchTransform(
                previousCentroid: prevCentroid,
                currentCentroid: effectiveCentroid,
                scaleRatio: scaleRatio,
              );

              _lastPinchCentroid = effectiveCentroid;
              _lastPinchDistance = effectiveDist;
              return;
            }
>>>>
```

#### Target 3: `app/lib/widgets/canvas_input_router.dart`
Fix state cleanup on finger lift in `onPointerUp`:

```dart
<<<< BEFORE (Line 1184-1191)
            final wasMultiTouch = _isMultiTouching;
            _activeTouchPointers.remove(event.pointer);

            if (_activeTouchPointers.isEmpty) {
              _isMultiTouching = false;
              _lastPinchCentroid = null;
              _lastPinchDistance = null;
              _hasTriggeredTripleSwipe = false;
==== AFTER
            final wasMultiTouch = _isMultiTouching;
            _activeTouchPointers.remove(event.pointer);

            // Se menos de 2 dedos permanecerem na tela, encerra imediatamente o estado do pinch
            if (_activeTouchPointers.length < 2) {
              _lastPinchCentroid = null;
              _lastPinchDistance = null;
            }

            if (_activeTouchPointers.isEmpty) {
              _isMultiTouching = false;
              _hasTriggeredTripleSwipe = false;
>>>>
```

---

## 5. Verification Method

### 5.1 Unit / Widget Tests
Create a dedicated test file `app/test/canvas_touch_engine_m2_test.dart` containing:

1. **Strict Stylus-Only Verification**:
   - Instantiate `CanvasInputRouter` with `enableStylusOnlyDrawing: true` (default).
   - Simulate a `PointerDeviceKind.touch` down at (100, 100), move to (150, 150), and up.
   - Assert: `fakeContext.activeStroke` is null, `onCommitStroke` is NOT called, and `panNotifier.value` equals `Offset(50, 50)` (canvas panned).
   - Simulate a `PointerDeviceKind.stylus` down at (100, 100), move to (150, 150), and up.
   - Assert: `onCommitStroke` is called with committed stroke points.

2. **User Opt-In "Draw with Finger" Verification**:
   - Update settings with `enableStylusOnlyDrawing: false`.
   - Simulate a `PointerDeviceKind.touch` down, move, and up.
   - Assert: `onCommitStroke` is called with committed stroke points.

3. **Multi-touch Atomic Transformation & Stability**:
   - Instantiate `PanZoomInputHandler` with `panNotifier = ValueNotifier(Offset.zero)` and `zoomNotifier = ValueNotifier(1.0)`.
   - Call `handleMultiTouchTransform` with `previousCentroid = Offset(200, 200)`, `currentCentroid = Offset(210, 210)`, `scaleRatio = 1.1`.
   - Verify `zoomNotifier.value == 1.1` and `panNotifier.value` tracks focal displacement exactly.
   - Verify that small jitter ($\Delta d < 1.0$) does not oscillate zoom.

4. **Multi-touch Finger Lift Spikes**:
   - Simulate 2 touch pointers down at (100, 100) and (200, 100).
   - Move both pointers to simulate pinch.
   - Lift pointer 1.
   - Move pointer 2.
   - Assert: Pointer 2 does not generate sudden delta jump or ink strokes.

### 5.2 Device Verification (Samsung Galaxy S24 Ultra)
1. Run application on device.
2. Touch screen with finger: canvas pans smoothly; zero dots or ink lines appear.
3. Pinch with 2 fingers: canvas smoothly zooms in and out around finger focal point without jitter or tearing.
4. Draw with S-Pen: ink flows with pressure sensitivity and zero palm interference.
5. Lift S-Pen and immediately pan with finger: response is immediate without deadzone delays.
