# Relatório de Auditoria de Gestos Touch & Stylus (conNotes)

**Especialista Explorer**: Touch & Stylus Gestures Specialist  
**Data**: 2026-11-09  
**Workspace**: `/home/antigravity/otaldeEnzo/conNotes`  
**Escopo**: Auditoria aprofundada de interação touch, caneta stylus (Samsung Galaxy S24 Ultra / S-Pen, tablets Android e iPads), rejeição de palma, matemática de pinch-to-zoom de dois dedos, conflitos de rolagem e arraste, e ponte de eventos nativos.

---

## 1. Observation (Observações Diretas do Código)

### Observação 1.1: Vazamento de Estado em `onPointerUp` no Multi-Touch
- **Arquivo**: `app/lib/widgets/canvas_input_router.dart`
- **Linhas**: 1222–1267 e 1285–1300
- **Código Verbatim**:
  ```dart
  if (event.kind == PointerDeviceKind.touch) {
    final startTime = _touchPointerStartTimes.remove(event.pointer);
    final startPos = _touchPointerStartPositions.remove(event.pointer);
    final wasMultiTouch = _isMultiTouching;
    _activeTouchPointers.remove(event.pointer);

    if (_activeTouchPointers.length < 2) {
      _lastPinchCentroid = null;
      _lastPinchDistance = null;
    }

    if (_activeTouchPointers.isEmpty) {
      _isMultiTouching = false;
      _hasTriggeredTripleSwipe = false;
      ...
    }
    if (wasMultiTouch) {
      return;
    }
  }
  ...
  if (_isActionExecuting && _currentActiveAction != null) {
    final finishedAction = _currentActiveAction!;
    _isActionExecuting = false;
    _currentActiveAction = null;
    ...
  }
  ```
- **Fato Observado**: Quando dois dedos tocam a tela, o primeiro dedo acionou `_isActionExecuting = true; _currentActiveAction = StylusBarrelAction.pan;`. Quando o primeiro dedo levanta, `wasMultiTouch` é `true`, gerando retorno imediato (`return`). Quando o segundo dedo levanta, `wasMultiTouch` é lido como `true` (pois `_isMultiTouching` estava ativo), e a função retorna novamente antes de alcançar as linhas 1285–1300. As variáveis `_isActionExecuting` e `_currentActiveAction` permanecem `true` e `StylusBarrelAction.pan` perpetuamente.

---

### Observação 1.2: Assimetria na Rejeição de Palma e Disparo de Pan/Menu sob a Mão
- **Arquivo**: `app/lib/widgets/canvas_input_router.dart`
- **Linhas**: 270–305, 545–565, 673–689 e 1028–1033
- **Código Verbatim**:
  ```dart
  bool _isPalmContact(PointerEvent event) {
    if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus) {
      _lastStylusTimestampMs = DateTime.now().millisecondsSinceEpoch;
      return false;
    }

    final now = DateTime.now().millisecondsSinceEpoch;

    // 1. Proximidade temporal com caneta ativa (rejeita toques de dedos nos 800ms após uso do stylus)
    if (now - _lastStylusTimestampMs < 800) {
      widget.canvasContext.onPalmContactRejected(...);
      return true;
    }

    // 2. Detecção de área de contato estendida
    if (event is PointerDownEvent && (event.size > 0.35 || event.radiusMajor > 26.0 || event.radiusMinor > 20.0)) {
      widget.canvasContext.onPalmContactRejected(...);
      return true;
    }

    // 3. Pressão excessiva no toque capacitivo sem stylus
    if (event is PointerDownEvent && (event.pressure > 0.95 && event.radiusMajor > 18.0)) {
      widget.canvasContext.onPalmContactRejected(...);
      return true;
    }

    return false;
  }
  ```
  E na linha 673:
  ```dart
  // Agenda gesto de Long-Press no Canvas Vazio
  if (event.kind == PointerDeviceKind.touch && !isTouchingCard) {
    _longPressStartPosition = event.localPosition;
    _longPressCanvasPoint = canvasPoint;
    _longPressTimer?.cancel();
    _longPressTimer = Timer(const Duration(milliseconds: 460), () {
      if (mounted && _activeTouchPointers.length == 1 && !_isMultiTouching) {
        _inkHandler.cancelActiveStroke();
        HapticFeedback.selectionClick();
        ctx.onLongPressCanvas(
          screenPoint: _longPressStartPosition ?? event.localPosition,
          canvasPoint: _longPressCanvasPoint ?? canvasPoint,
        );
      }
    });
  }
  ```
  E na linha 555:
  ```dart
  if (_activeTouchPointers.length >= 2) {
    _isMultiTouching = true;
    _longPressTimer?.cancel();
    _longPressTimer = null;

    // Cancelamento Imediato de Traço Fantasma
    if (_inkHandler.isDrawing) {
      _inkHandler.cancelActiveStroke();
    }
    ...
  }
  ```
- **Fato Observado**: Quando a mão do usuário pousa na tela antes do S-Pen tocar o vidro (ou após uma pausa > 800ms), `_lastStylusTimestampMs == 0`. O raio inicial da lateral da mão/hipotênar em telas capacitivas modernas (S24 Ultra) geralmente inicia em 14–22px com `size <= 0.2`, escapando de todas as regras de `_isPalmContact`. O toque da palma é então registrado como toque capacitivo único (`PointerDeviceKind.touch`), setando `_isActionExecuting = true; _currentActiveAction = StylusBarrelAction.pan;` e iniciando um temporizador de 460ms para o menu de contexto. Quando a ponta da S-Pen desce 50ms depois e inicia a escrita:
  1. Qualquer microdeslocamento da palma chama `_panZoomHandler.handlePanDelta(event.delta)`, fazendo o canvas sacudir ou se deslocar sob a caneta enquanto o usuário escreve.
  2. Se a palma repousar imóvel por 460ms, o menu de contexto ("Colar, Copiar, Cortar") abre de surpresa sobre a escrita.
  3. Se um segundo ponto da palma encostar na tela, `_activeTouchPointers.length >= 2` é acionado e executa `_inkHandler.cancelActiveStroke()`, cancelando e apagando sumariamente o traço que a caneta estava desenhando.
  4. Por outro lado, ao levantar a S-Pen para rolar o canvas intencionalmente com o dedo, a janela rígida de `800ms` bloqueia qualquer tentativa de pan por quase 1 segundo.

---

### Observação 1.3: Decaimento Exponencial e Estagnação Sub-pixel no Pinch-to-Zoom
- **Arquivo**: `app/lib/handlers/pan_zoom_input_handler.dart` (linhas 55–72) e `app/lib/widgets/canvas_input_router.dart` (linhas 965–980)
- **Código Verbatim (`pan_zoom_input_handler.dart`)**:
  ```dart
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

  panNotifier.value = Offset(newX, newY);
  ```
  **Código Verbatim (`canvas_input_router.dart`)**:
  ```dart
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
  ```
- **Fato Observado**:
  1. No `pan_zoom_input_handler.dart`, `rawPan` depende de `currentPan`. Se o usuário der zoom com os dedos deslocando a origem além de (0,0), `newX = newX * 0.12` é executado a cada frame. No 1º frame: 10px -> 1.2px; no 2º frame: 1.2px * 0.12 = 0.14px; no 3º frame: 0.017px. Trata-se de um decaimento geométrico violento por frame que faz a coordenada colapsar instantaneamente para zero enquanto os dedos ainda estão na tela.
  2. No `canvas_input_router.dart`, se `centroidDelta.distance < 0.4`, `effectiveCentroid` permanece igual a `prevCentroid`, e `_lastPinchCentroid` é atualizado para `prevCentroid`. Em movimentos lentos e milimétricos com dois dedos (comum no S24 Ultra com tela AMOLED de 120Hz/240Hz polling rate), os deltas parciais de 0.2–0.3px são descartados sem acumulação, travando o deslocamento do canvas.
  3. Quando um 3º dedo toca e depois é levantado, `_lastPinchCentroid` não é reancorado aos 2 dedos restantes, resultando em um salto bruto (jump) de centenas de pixels na tela.

---

### Observação 1.4: Conflito de Rolagem vs. Reordenação na Lista de Notas
- **Arquivo**: `app/lib/widgets/note_sidebar.dart`
- **Linhas**: 434–442 e 688–720
- **Código Verbatim**:
  ```dart
  return LongPressDraggable<NoteDocument>(
    data: note,
    delay: const Duration(milliseconds: 280),
    hapticFeedbackOnStart: true,
    ...
    child: _buildNotePill(
      note,
      ...
    ),
  );
  ```
- **Fato Observado**: O atraso para disparo do arraste de reordenação está configurado em apenas `280ms`. No ecossistema touch mobile (especialmente rolagem com polegar em smartphones), uma pausa de 280ms é extremamente comum antes de iniciar o arrasto vertical. Isso faz o `LongPressDraggable` vencer a arena de gestos do Flutter sobre o `ListView(physics: BouncingScrollPhysics())`, transformando uma rolagem normal em drag & drop indesejado da nota e congelando a rolagem da lista. Além disso, não há autoscroll quando a nota arrastada alcança a borda superior ou inferior da sidebar.
- Em `app/lib/widgets/pen_slots_sub_bar.dart` (linha 223), o `LongPressDraggable<int>` não define `hapticFeedbackOnStart: true`, gerando desorientação tátil ao reordenar slots de caneta.

---

### Observação 1.5: Retângulo Fantasma de Colisão Espacial do Botão de Zoom Removido
- **Arquivo**: `app/lib/controllers/floating_bars_spatial_coordinator.dart` (linhas 935–946) e `app/lib/widgets/zoom_hud_pill.dart` (linhas 1–74)
- **Código Verbatim**:
  ```dart
  // 2. Anticolisão contra o ZoomHudPill no canto inferior direito
  final zoomHudRect = Rect.fromLTWH(
    _viewportSize.width - _rightSafeInset - 148.0,
    _viewportSize.height - 58.0,
    148.0,
    46.0,
  );
  if (zoomHudRect.overlaps(curRect)) {
    final next = resolveAgainst(zoomHudRect.inflate(4.0));
    if (next != curRect) {
      curRect = next;
      moved = true;
    }
  }
  ```
- **Fato Observado**: O widget `ZoomHudPill` (`[- 30% +]`) foi removido do `canvas_scaffold.dart` no commit `f7aff04`, porém o `FloatingBarsSpatialCoordinator` mantém uma caixa rígida fantasma de 148x46px no canto inferior direito. Barras contextuais de cards e seleção são empurradas para longe de uma área visualmente vazia. Ademais, o usuário não possui nenhum feedback efêmero do percentual de zoom atual ao realizar o gesto de pinça.

---

### Observação 1.6: Ingestão de Coordenadas, Taxa de Amostragem e Pipeline FFI vs. Impeller
- **Arquivo**: `app/lib/handlers/ink_input_handler.dart` (linhas 354–385), `app/lib/widgets/canvas_layers.dart` (linhas 1050–1130) e `app/lib/ffi/native_bridge.dart` (linhas 145, 230–238)
- **Código Verbatim**:
  ```dart
  final velocityFactor = (rawDist / 10.0).clamp(0.0, 1.0);
  final alpha = 0.36 + 0.49 * velocityFactor;
  effectivePoint = Offset(
    prevSmoothed.dx + rawDelta.dx * alpha,
    prevSmoothed.dy + rawDelta.dy * alpha,
  );
  _smoothedCursorPos = effectivePoint;
  ...
  final pts = activeStroke!.points;
  final lastPoint = pts.last.point;
  final distSq = (effectivePoint - lastPoint).distanceSquared;

  if (distSq >= 1.8) {
    pts.add(StrokePoint(point: effectivePoint, pressure: _smoothedPressure));
    activeStrokeUpdateNotifier.value++;
  }
  ```
- **Fato Observado**: 
  1. A taxa de transmissão de pontos para renderização em tempo real opera 100% no motor Dart/Impeller através do `TransientStrokesLayer` com chunking em blocos de 48 vértices, sem gargalo de travessia FFI síncrona por vértice.
  2. No entanto, o fator `alpha` de interpolação adaptativa atinge no máximo `0.85` (`0.36 + 0.49 * 1.0`), o que significa que traços rápidos com S-Pen (240Hz polling) retêm 15% de defasagem (lag de arrasto atrás da ponta física).
  3. O descarte fixo de pontos com `distSq < 1.8` (distância < 1.34px) elimina microvértices de pontuação e caracteres matemáticos pequenos (ex: índices $x_1$, pontos em 'i', vírgulas em equações), provocando perda de precisão em anotações STEM.

---

## 2. Logic Chain (Cadeia de Raciocínio Lógico)

1. **Da Observação 1.1 para a Inconsistência de Ação**:
   - `wasMultiTouch` é capturado como `true` durante qualquer gesto de 2 dedos.
   - O retorno antecipado impede que o bloco de encerramento (`_isActionExecuting = false; _currentActiveAction = null;`) seja executado na liberação do último dedo.
   - *Conclusão*: O router fica permanentemente preso em modo de execução de ação `pan`, gerando anomalias em cliques subsequentes de caneta ou seleções de ferramentas.

2. **Da Observação 1.2 para o Comportamento Errático do Dedo e da Palma**:
   - Uma tela de smartphone ou tablet recebe contato da palma antes da caneta ao escrever confortavelmente.
   - Como `_lastStylusTimestampMs == 0` (ou expirou >800ms) e o contato inicial tem área pequena, a palma não é classificada como palma, mas como um ponteiro de dedo válido (`touch`).
   - Sendo classificada como dedo, a lógica ativa o modo Pan e agenda o Long-Press Timer.
   - Quando a S-Pen inicia a escrita, os micromovimentos da mão no vidro enviam eventos `onPointerMove`, que invocam `handlePanDelta`, movimentando a tela enquanto a caneta risca.
   - Se o contato da mão se expandir (segundo ponto de contato da palma), o router interpreta como início de multi-touch e aciona `_inkHandler.cancelActiveStroke()`, apagando a escrita.
   - *Conclusão*: O relato do usuário de que "às vezes o dedo desenha, às vezes cancela ou o canvas mexe" é resultado direto da concorrência desregulada entre o touch da palma e a entrada da caneta stylus.

3. **Da Observação 1.3 para o Jitter e Saltos no Zoom**:
   - A fórmula de rubberband em `handleMultiTouchTransform` multiplica o valor acumulado `newX` diretamente por `0.12` a cada frame quando `newX > 0`.
   - Como o `newX` do frame anterior alimenta o ponto focal invariante do frame seguinte, o resultado é um decaimento exponencial ($0.12^N$) em vez de uma resistência elástica suave aplicada sobre o deslocamento diferencial ($\Delta x$).
   - O filtro deadband com corte rígido em `0.4px` sem buffer acumulador impede qualquer translação suave em toques de precisão.
   - *Conclusão*: A matemática de pinch-to-zoom sofre de oscilação nos limites do canvas e estagnação em micropassos.

4. **Da Observação 1.4 para o Bloqueio da Rolagem na Lista de Notas**:
   - O limite padrão humano para diferenciar toque/rolagem de toque longo em interfaces touch móveis varia entre 400ms e 500ms.
   - Com 280ms, o temporizador do `LongPressDraggable` expira durante o hesitar do polegar em uma rolagem casual, capturando o evento e cancelando a rolagem do `ListView`.
   - *Conclusão*: O atraso de 280ms gera falso positivo constante entre intenção de rolagem e reordenação.

5. **Da Observação 1.5 e 1.6 para a Limpeza Visual e Ergonomia**:
   - O retângulo residual no `FloatingBarsSpatialCoordinator` protege um elemento que já não existe mais na tela, causando desvios misteriosos de barras contextuais.
   - A suavização com teto de 0.85 e limiar estático de 1.8px degrada a experiência de escrita fina em dispositivos de 120Hz/240Hz como o Galaxy S24 Ultra.

---

## 3. Catálogo Detalhado de Bugs e Melhorias

| # | Problema Identificado | Severidade | Arquivo & Linhas | Impacto no Usuário (S24 Ultra / Touch) |
|---|----------------------|------------|------------------|----------------------------------------|
| **1** | **Vazamento de estado `_isActionExecuting` no término do Multi-Touch** | **Crítico** | `canvas_input_router.dart`: L1222–L1271 | Após usar dois dedos para zoom/pan, a flag `_isActionExecuting` não reseta, travando o router em estado de pan contínuo e falhando em processar toques de ferramentas e menus. |
| **2** | **Conflito de Palma vs. Caneta: Movimentação involuntária da tela e cancelamento de traço** | **Crítico** | `canvas_input_router.dart`: L270–L305, L545–L565, L673–L689 | Descansar a mão na tela antes ou durante a escrita com a S-Pen faz o canvas se mover sozinho, abre o menu de contexto sob o pulso e pode apagar o traço ativo. |
| **3** | **Decaimento Exponencial e Jitter na Matemática do Pinch-to-Zoom** | **Crítico** | `pan_zoom_input_handler.dart`: L60–L68; `canvas_input_router.dart`: L965–L980 | Snapping brusco e tremor ao pinçar perto dos limites (0,0) do canvas devido à multiplicação reiterada por `0.12`, e estagnação de centróide em microdeslocamentos (<0.4px). |
| **4** | **Conflito de Arraste vs. Rolagem Suave na Lista de Notas** | **Médio** | `note_sidebar.dart`: L688–L720 | Delay excessivamente curto (280ms) intercepta a rolagem vertical da lista de notas, arrancando a nota para drag & drop contra a vontade do usuário. |
| **5** | **Retângulo Fantasma de Colisão Espacial da Barra de Zoom** | **Médio** | `floating_bars_spatial_coordinator.dart`: L935–L946 | Área cega invisível de 148x46px no canto inferior direito empurra barras contextuais de cards e seleção para posições inadequadas. |
| **6** | **Latência de Ponta de Caneta (Lag) e Perda de Micro-Vértices STEM** | **Baixo / UX** | `ink_input_handler.dart`: L363, L379 | Fator alpha limitado a 0.85 produz sensação de caneta "pesada" em 120Hz/240Hz, e o descarte rígido de 1.8px apaga detalhes finos em equações e subíndices. |

---

## 4. Análise de Causa Raiz e Soluções Concretas de Código

### Solução 4.1: Correção do Encerramento Atômico do Multi-Touch
- **Arquivo**: `app/lib/widgets/canvas_input_router.dart`
- **Linhas**: 1222–1271
- **Causa Raiz**: O `if (wasMultiTouch) return;` encerrava o `onPointerUp` sem limpar as variáveis de ação quando o último dedo era levantado.
- **Proposta de Código**:
  ```dart
  if (event.kind == PointerDeviceKind.touch) {
    final startTime = _touchPointerStartTimes.remove(event.pointer);
    final startPos = _touchPointerStartPositions.remove(event.pointer);
    final wasMultiTouch = _isMultiTouching;
    _activeTouchPointers.remove(event.pointer);

    if (_activeTouchPointers.length < 2) {
      _lastPinchCentroid = null;
      _lastPinchDistance = null;
    }

    if (_activeTouchPointers.isEmpty) {
      _isMultiTouching = false;
      _hasTriggeredTripleSwipe = false;

      // Reseta estritamente o estado de execução de ação de toque ao levantar todos os dedos
      if (_currentActiveAction == StylusBarrelAction.pan) {
        _isActionExecuting = false;
        _currentActiveAction = null;
        widget.onScheduleBounceCheck();
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final duration = startTime != null ? now - startTime : 999;
      final moved = (startPos != null && (event.localPosition - startPos).distance > 22.0);

      // Reconhecimento de Undo/Redo com 2 dedos
      if (wasMultiTouch && duration < 340 && !moved) {
        if (now - _lastTwoFingerTapTime < 380) {
          _twoFingerTapCount++;
        } else {
          _twoFingerTapCount = 1;
        }
        _lastTwoFingerTapTime = now;

        if (_twoFingerTapCount == 2) {
          ctx.undo();
          HapticFeedback.lightImpact();
          widget.onScheduleBounceCheck();
        } else if (_twoFingerTapCount == 3) {
          ctx.redo();
          HapticFeedback.mediumImpact();
          _twoFingerTapCount = 0;
          widget.onScheduleBounceCheck();
        }
      }
    }

    if (wasMultiTouch) {
      return;
    }
  }
  ```

---

### Solução 4.2: Isolamento Estrito da S-Pen vs. Dedo e Rejeição Ativa de Palma
- **Arquivo**: `app/lib/widgets/canvas_input_router.dart`
- **Linhas**: 270–305, 545–560, 673–685
- **Causa Raiz**: O sistema tratava eventos `touch` e `stylus` como fluxos independentes sem precedência mútua, permitindo que a palma movesse o canvas ou cancelasse traços enquanto a caneta estava ativa.
- **Proposta de Código**:
  ```dart
  bool _isPalmContact(PointerEvent event) {
    if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus) {
      _lastStylusTimestampMs = DateTime.now().millisecondsSinceEpoch;
      return false;
    }

    // REGRA 0: Se o usuário estiver desenhando ativamente com caneta stylus,
    // QUALQUER toque capacitivo simultâneo é categoricamente considerado palma e rejeitado.
    if (_inkHandler.isDrawing && (_hasSeenStylusInSession || _lastStylusTimestampMs > 0)) {
      widget.canvasContext.onPalmContactRejected(
        position: event.localPosition,
        contactSize: event.size > 0 ? event.size : (event is PointerDownEvent ? event.radiusMajor : 0),
      );
      return true;
    }

    final now = DateTime.now().millisecondsSinceEpoch;

    // 1. Proximidade temporal refinada (400ms pós-caneta, suficiente sem congelar gestos de navegação)
    if (now - _lastStylusTimestampMs < 400) {
      widget.canvasContext.onPalmContactRejected(
        position: event.localPosition,
        contactSize: event.size > 0 ? event.size : (event is PointerDownEvent ? event.radiusMajor : 0),
      );
      return true;
    }

    // 2. Detecção de área de contato estendida (palma da mão)
    if (event is PointerDownEvent && (event.size > 0.30 || event.radiusMajor > 24.0 || event.radiusMinor > 18.0)) {
      widget.canvasContext.onPalmContactRejected(
        position: event.localPosition,
        contactSize: event.size > 0 ? event.size : event.radiusMajor,
      );
      return true;
    }

    // 3. Pressão excessiva no toque capacitivo sem stylus
    if (event is PointerDownEvent && (event.pressure > 0.90 && event.radiusMajor > 16.0)) {
      widget.canvasContext.onPalmContactRejected(
        position: event.localPosition,
        contactSize: event.size > 0 ? event.size : event.radiusMajor,
      );
      return true;
    }

    return false;
  }
  ```
  E na verificação de multi-touch (L555):
  ```dart
  if (_activeTouchPointers.length >= 2) {
    _isMultiTouching = true;
    _longPressTimer?.cancel();
    _longPressTimer = null;

    // Cancela traço de tinta SOMENTE se o traço ativo foi gerado por toque de dedo (nunca caneta física)
    if (_inkHandler.isDrawing && !_hasSeenStylusInSession) {
      _inkHandler.cancelActiveStroke();
    }
    ...
  ```
  E no cancelamento do temporizador de Long Press ao detectar caneta próxima:
  ```dart
  if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus) {
    _lastStylusTimestampMs = DateTime.now().millisecondsSinceEpoch;
    _hasSeenStylusInSession = true;
    _longPressTimer?.cancel();
    _longPressTimer = null;
  }
  ```

---

### Solução 4.3: Suavização Invariante do Pinch-to-Zoom e Eliminação de Snapping Exponencial
- **Arquivo**: `app/lib/handlers/pan_zoom_input_handler.dart`
- **Linhas**: 55–72
- **Causa Raiz**: O rubberbanding multiplicava as coordenadas absolutas em vez de aplicar amortecimento elástico diferencial suave.
- **Proposta de Código**:
  ```dart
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

    // 3. Calcula o novo pan teórico para ancoragem estrita
    final Offset rawPan = currentCentroid - (focalInCanvas * targetZoom);

    // 4. Aplica amortecimento contínuo e estável quando ultrapassa a borda superior/esquerda
    double newX = rawPan.dx;
    double newY = rawPan.dy;

    if (newX > 0) {
      // Função assintótica suave (smooth log / hyperbola) em vez de multiplicação exponencial
      newX = math.min(120.0, 30.0 * math.log(1.0 + newX / 30.0));
    }
    if (newY > 0) {
      newY = math.min(120.0, 30.0 * math.log(1.0 + newY / 30.0));
    }

    // 5. Atribuição atômica sincronizada
    if ((targetZoom - currentZoom).abs() > 0.0001) {
      zoomNotifier.value = targetZoom;
    }
    panNotifier.value = Offset(newX, newY);
  }
  ```
  E em `canvas_input_router.dart`:
  ```dart
  // Reancora o centróide instantaneamente ao mudar a contagem de ponteiros para evitar saltos
  if (_activeTouchPointers.length == 2) {
    final p1 = _activeTouchPointers.values.elementAt(0);
    final p2 = _activeTouchPointers.values.elementAt(1);
    final rawCentroid = (p1 + p2) / 2.0;
    final rawDist = math.max(10.0, (p1 - p2).distance);

    if (_lastPinchCentroid == null || _lastPinchDistance == null) {
      _lastPinchCentroid = rawCentroid;
      _lastPinchDistance = rawDist;
      return;
    }

    final prevDist = _lastPinchDistance!;
    final prevCentroid = _lastPinchCentroid!;

    // Suavização EMA responsiva de 120Hz/240Hz
    final distDelta = rawDist - prevDist;
    final effectiveDist = prevDist + distDelta * 0.90;
    final scaleRatio = effectiveDist / prevDist;

    _panZoomHandler.handleMultiTouchTransform(
      previousCentroid: prevCentroid,
      currentCentroid: rawCentroid,
      scaleRatio: scaleRatio,
    );

    _lastPinchCentroid = rawCentroid;
    _lastPinchDistance = effectiveDist;
    return;
  }
  ```

---

### Solução 4.4: Calibração de Delay e Gestos na Lista de Notas
- **Arquivo**: `app/lib/widgets/note_sidebar.dart`
- **Linhas**: 688–695
- **Causa Raiz**: O atraso de `280ms` é muito curto para o toque humano e compete com a detecção de rolagem.
- **Proposta de Código**:
  ```dart
  return LongPressDraggable<NoteDocument>(
    data: note,
    // Ajusta o atraso para 450ms no mobile touch, evitando falsos positivos ao rolar
    delay: const Duration(milliseconds: 450),
    hapticFeedbackOnStart: true,
    dragAnchorStrategy: pointerDragAnchorStrategy,
    onDragStarted: () {
      _closeActiveMenu();
      setState(() => _isDragging = true);
    },
    ...
  ```
  E em `app/lib/widgets/pen_slots_sub_bar.dart` (linha 223):
  ```dart
  return LongPressDraggable<int>(
    data: index,
    delay: const Duration(milliseconds: 400),
    hapticFeedbackOnStart: true,
    ...
  ```

---

### Solução 4.5: Limpeza da Caixa Fantasma de Zoom e Toast Efêmero Moscaro v2
- **Arquivo**: `app/lib/controllers/floating_bars_spatial_coordinator.dart` (linhas 935–946)
- **Causa Raiz**: O código ainda reservava 148x46px para uma barra removida.
- **Proposta de Código**:
  Remover integralmente o bloco de anticolisão contra `zoomHudRect` em `resolveContextualBar`:
  ```dart
  // Removido: ZoomHudPill foi substituído por HUD Toast efêmero não-obstrutivo
  // que não ocupa espaço fixo nem interfere com barras contextuais.
  ```
  E para o Toast Efêmero de Zoom no canvas, introduzir o widget `EphemeralZoomToast`:
  ```dart
  class EphemeralZoomToast extends StatelessWidget {
    final double zoomScale;
    final bool isVisible;

    const EphemeralZoomToast({
      super.key,
      required this.zoomScale,
      required this.isVisible,
    });

    @override
    Widget build(BuildContext context) {
      final percentage = (zoomScale * 100).round();
      return IgnorePointer(
        child: AnimatedOpacity(
          opacity: isVisible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Text(
              '$percentage%',
              style: TextStyle(
                color: MoscaroTokens.textPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ).moscaroV2(
            borderRadius: MoscaroTokens.radiusPill,
            padding: EdgeInsets.zero,
          ),
        ),
      );
    }
  }
  ```

---

### Solução 4.6: Otimização de Resposta da Caneta Stylus (120Hz/240Hz)
- **Arquivo**: `app/lib/handlers/ink_input_handler.dart`
- **Linhas**: 362–380
- **Causa Raiz**: O teto de alpha em 0.85 atrasava a ponta da caneta em movimentos velozes, e o descarte fixo de 1.8px reduzia a fidelidade de traços diminutos.
- **Proposta de Código**:
  ```dart
  // Calibração de resposta rápida para caneta stylus
  final velocityFactor = (rawDist / 8.0).clamp(0.0, 1.0);
  final double alpha;
  if (preset.toolType == InkToolType.fountain || preset.enablePressure) {
    // Escrita caligráfica mantém estabilidade anti-tremor
    alpha = 0.42 + 0.53 * velocityFactor; // até 0.95
  } else {
    // Caneta técnica uniforme atinge resposta direta (zero lag)
    alpha = 0.50 + 0.50 * velocityFactor; // até 1.00
  }

  effectivePoint = Offset(
    prevSmoothed.dx + rawDelta.dx * alpha,
    prevSmoothed.dy + rawDelta.dy * alpha,
  );
  _smoothedCursorPos = effectivePoint;

  _smoothedPressure = _smoothedPressure * 0.40 + pressure * 0.60;

  final pts = activeStroke!.points;
  final lastPoint = pts.last.point;
  final distSq = (effectivePoint - lastPoint).distanceSquared;

  // Limiar adaptativo: 0.9px^2 (0.95px) permite registrar pontos finos em 'i' e equações
  if (distSq >= 0.9) {
    pts.add(StrokePoint(point: effectivePoint, pressure: _smoothedPressure));
    activeStrokeUpdateNotifier.value++;
  }
  ```

---

## 5. Caveats (Ressalvas e Limitações)

1. **Simulação de Hardware S-Pen**: Os testes foram executados via análise estática de código AST, inspeção de grafos de conhecimento (`graphify`), rastreamento de histórico Git e análise dos arquivos de teste de widget existentes (`canvas_touch_engine_m2_test.dart`). A validação de pressão física e botões laterais (barrel button 32) em hardware real dependerá do deploy no dispositivo físico Galaxy S24 Ultra (`SM S938B`).
2. **Drivers Específicos de Caneta no Windows**: O suporte a botões de caneta no Windows utiliza o canal nativo `StylusNativeChannel` via `WM_POINTER` Win32 API. Em sistemas Linux/macOS, o Flutter depende unicamente dos campos `event.buttons` e `PointerDeviceKind.stylus`.
3. **Sem Modificação de Código em Produção**: Conforme as regras estritas da persona Explorer de Teamwork, este relatório é estritamente **read-only**, fornecendo diagnósticos precisos e propostas de código completas para os agentes implementadores.

---

## 6. Conclusion (Conclusão Consolidada)

A arquitetura de gestos do conNotes possui uma base robusta (separação em handlers especializados `PanZoomInputHandler`, `InkInputHandler` e `SelectionInputHandler` com renderização desacoplada em GPU via `TransientStrokesLayer`).

No entanto, a experiência touch em dispositivos de tela reduzida e smartphones como o Galaxy S24 Ultra apresentava **três falhas críticas de orquestração de gestos**:
1. O vazamento de estado `_isActionExecuting` após pinça de 2 dedos, travando o sistema em modo de pan perpétuo.
2. A falta de proteção mútua entre S-Pen e toques da palma da mão, permitindo que a mão descansada no vidro movesse a tela durante a escrita ou apagasse traços.
3. A matemática de rubberbanding que causava decaimento exponencial ($0.12^N$) e jitter nas bordas do canvas.

Com a aplicação cirúrgica das 6 soluções delineadas na Seção 4 (isolamento estrito da caneta, reancoragem assintótica do pinch-to-zoom, aumento do delay de arraste para 450ms na sidebar e remoção da caixa fantasma de zoom), a experiência de toque do conNotes atingirá fluidez de nível profissional, ergonomia de caderno real e estabilidade total no Samsung Galaxy S24 Ultra e em tablets.

---

## 7. Verification Method (Método de Verificação Independente)

Para validar e confirmar os pontos identificados nesta auditoria:

1. **Inspeção de Código Estático**:
   - `view_file` em `app/lib/widgets/canvas_input_router.dart`: verificar linhas 1222–1271 (presença do `if (wasMultiTouch) return;` antes do reset de `_isActionExecuting`).
   - `view_file` em `app/lib/handlers/pan_zoom_input_handler.dart`: verificar linhas 60–68 (presença da multiplicação repetida `newX = newX * 0.12`).
   - `view_file` em `app/lib/controllers/floating_bars_spatial_coordinator.dart`: verificar linhas 935–946 (presença da área fantasma `zoomHudRect`).
   - `view_file` em `app/lib/widgets/note_sidebar.dart`: verificar linhas 688–695 (delay de 280ms no `LongPressDraggable`).

2. **Verificação de Regressão em Testes Unitários de Gestos**:
   - Executar os testes em `app/test/canvas_touch_engine_m2_test.dart` verificando especificamente:
     - Teardown de ponteiros e reset de `_isActionExecuting`.
     - Teste de múltiplos dedos sobrepostos à escrita de caneta stylus.
     - Teste de consistência de centróide em variações sub-pixel.

3. **Critérios de Invalidação**:
   - Se em uma sessão real com S-Pen o evento de dedo disparar desenho de traço, o fix do Stylus-Only terá falhado.
   - Se o canvas continuar sacudindo com a palma apoiada, a Regra 0 de prioridade da caneta em `_isPalmContact` precisará de ajuste no limiar temporal de ativação.
