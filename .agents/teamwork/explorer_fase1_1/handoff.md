# Relatório de Investigação Técnica e Handoff: Fase 1 (Hardening de Gestos & Stylus)

**Data**: 2026-11-09  
**Autor**: Explorer Fase 1 (`explorer_fase1_1`)  
**Destinatário**: Orchestrador / Worker Fase 1  
**Escopo**: C-01, C-02, C-03, M-01, L-02  
**Diretrizes**: Read-Only, Graphify-First, Zero Emojis, Moscaro v2 Tokens  

---

## 1. Observation (Observações Diretas)

Foram inspecionados diretamente os arquivos do projeto `conNotes` sob `app/lib/` e `app/test/` utilizando consultas Graphify e leituras pontuais.

### C-01: Disputa de Gestos e Vazamento de Estado Multi-Touch
- **Arquivo**: `app/lib/widgets/canvas_input_router.dart:1220–1260` e `1301–1305`
- **Código Observado**:
  ```dart
  1228: if (_activeTouchPointers.isEmpty) {
  1229:   _isMultiTouching = false;
  1230:   _hasTriggeredTripleSwipe = false;
  ...
  1256: }
  1257: if (wasMultiTouch) {
  1258:   return;
  1259: }
  ...
  1301: if (_isActionExecuting && _currentActiveAction != null) {
  1302:   final finishedAction = _currentActiveAction!;
  1303:   _isActionExecuting = false;
  1304:   _currentActiveAction = null;
  ```
- **Evidência**: Quando 2 dedos tocam a tela, `_isActionExecuting = true; _currentActiveAction = StylusBarrelAction.pan;` e `wasMultiTouch = true`. Ao levantar o primeiro dedo, a linha 1258 dispara `return`. Ao levantar o segundo dedo, `_activeTouchPointers.isEmpty` é verdadeiro, porém a linha 1258 executa `return` novamente **antes** de alcançar a linha 1301. Como resultado, `_isActionExecuting` permanece `true` e `_currentActiveAction` permanece `StylusBarrelAction.pan` perpetuamente. Toques subsequentes com um dedo para criar elementos, tocar cards ou ferramentas falham porque o roteador considera que o pan ainda está ativo.

### C-02: Palm Rejection & Prioridade Estrita da Caneta (S-Pen / Stylus)
- **Arquivo**: `app/lib/widgets/canvas_input_router.dart:270–305, 545–565, 666–693`
- **Código Observado**:
  - Linha 279: `if (now - _lastStylusTimestampMs < 800)` rejeita toques apenas nos primeiros 800ms, mas não checa se `_inkHandler.isDrawing` está ativo no momento.
  - Linhas 554–557:
    ```dart
    if (_activeTouchPointers.length >= 2) {
      ...
      if (_inkHandler.isDrawing) {
        _inkHandler.cancelActiveStroke();
      }
    ```
    Quando a mão repousa na tela gerando 2 contatos de palma enquanto a S-Pen escreve, o código invoca `_inkHandler.cancelActiveStroke()`, cancelando e apagando o traço da caneta.
  - Linhas 666–680: Se um ponto de contato capacitivo ocorrer (ex: lateral da mão), um `Timer` de 460ms é agendado para `onLongPressCanvas`, abrindo o menu de contexto sobre a escrita e cancelando o traço.
  - Linhas 684–693: Se `isStylusOnlyMode` estiver ativo, o toque da palma inicia `StylusBarrelAction.pan`, sacudindo o canvas enquanto a caneta escreve.

### C-03: Tap Target Size nos Elementos (48x48 dp) & Zoom Contínuo Invariante
- **Arquivos**:
  - `app/lib/handlers/pan_zoom_input_handler.dart:50–55, 96–101`
  - `app/lib/widgets/canvas_input_router.dart:965–970`
  - `app/lib/services/cards_telemetry_controller.dart:150–228`
  - `app/lib/widgets/pdf_corner_resize_handle.dart:189–225`
- **Código Observado**:
  - `pan_zoom_input_handler.dart:96–101`: `newX = newX * 0.12; newY = newY * 0.12;`. A multiplicação frame a frame (120Hz) gera decaimento exponencial $0.12^N$ em direção a zero, colapsando o deslocamento e causando saltos bruscos na borda do canvas.
  - `canvas_input_router.dart:967–969`: `if (centroidDelta.distance >= 0.4) { effectiveCentroid = rawCentroid; }`. Micro-deltas contínuos inferiores a 0.4px em movimentos lentos são descartados cegamente sem acumulação.
  - `cards_telemetry_controller.dart:151–228`: `edgeThickness = 12.0; cornerSize = 24.0; rotationHandleRect = 28.0x28.0; bottomEdgeRect = 24.0;`. As áreas de hit-test são muito inferiores ao padrão ergonômico de 48x48 dp.
  - `pdf_corner_resize_handle.dart:189`: `const hitTargetSize = 28.0;`. Alvo de toque de apenas 28dp.

### M-01: Delay de Arraste na Sidebar de Notas & Inércia / Kinetic Panning
- **Arquivos**:
  - `app/lib/widgets/note_sidebar.dart:690`
  - `app/lib/widgets/canvas_input_router.dart:1025–1035, 1228–1256, 1322–1324`
  - `app/lib/handlers/pan_zoom_input_handler.dart`
- **Código Observado**:
  - `note_sidebar.dart:690`: `delay: const Duration(milliseconds: 280)`. Um repouso de apenas 280ms no polegar durante a rolagem vertical de notas aciona `_isDragging = true`, cancelando a rolagem do `ListView`.
  - `canvas_input_router.dart` e `pan_zoom_input_handler.dart`: Ausência total de `VelocityTracker` e decaimento inercial. Quando o usuário solta o gesto de pan com velocidade no touch, o canvas para instantaneamente sem inércia.

### L-02: Resolução de Traços em 120Hz/240Hz & Feedback Visual de Zoom Transitório (Moscaro v2)
- **Arquivos**:
  - `app/lib/handlers/ink_input_handler.dart:362–380`
  - `app/lib/controllers/floating_bars_spatial_coordinator.dart:936–946`
  - `app/lib/widgets/canvas_scaffold.dart:2745–2780`
- **Código Observado**:
  - `ink_input_handler.dart:363`: `final alpha = 0.36 + 0.49 * velocityFactor;`. O teto máximo de alpha é 0.85, criando defasagem visual de 15% em relação à ponta física da caneta em telas de 120Hz/240Hz.
  - `ink_input_handler.dart:379`: `if (distSq >= 1.8)` descarta microvértices com deslocamento inferior a ~1.34px, apagando pontos finos em índices matemáticos ($x_1$, pontos, acentos).
  - `canvas_scaffold.dart`: Não possui nenhum overlay efêmero de porcentagem de zoom durante gestos de pinça.
  - `floating_bars_spatial_coordinator.dart:936–946`: Mantém uma colisão rígida fantasma de 148x46px (`zoomHudRect`) no canto inferior direito que desvia barras sem utilidade.

---

## 2. Logic Chain (Cadeia Lógica de Raciocínio)

1. **Da observação C-01 para a solução**:
   - Como `wasMultiTouch` força um retorno precoce na linha 1258 de `canvas_input_router.dart`, qualquer saída de gesto multi-touch ignora a redefinição de `_isActionExecuting` e `_currentActiveAction`.
   - Redefinir `_isActionExecuting = false; _currentActiveAction = null;` atomicamente dentro de `if (_activeTouchPointers.isEmpty)` garante que, quando todos os dedos saem da tela, o estado é totalmente zerado, destravando a criação de elementos e seleção.

2. **Da observação C-02 para a solução**:
   - Apoiar a mão na tela é uma ação natural ao escrever com stylus. Se a mão toca a tela enquanto a caneta está escrevendo (`_inkHandler.isDrawing`), cancelar o traço (`cancelActiveStroke()`) ou disparar pan destrói o fluxo do usuário.
   - A **Regra 0 de Prioridade da Caneta** deve: (a) rejeitar qualquer toque capacitivo se `_inkHandler.isDrawing` for true ou `now - _lastStylusTimestampMs < 1200`; (b) nunca invocar `cancelActiveStroke()` por eventos de toque; (c) inibir o temporizador de menu de contexto (Long-Press) durante o uso da caneta.

3. **Da observação C-03 para a solução**:
   - A substituição do decaimento exponencial `newX = newX * 0.12` pela função assintótica logarítmica `30.0 * math.log(1.0 + newX / 30.0)` amortece suavemente a ultrapassagem das bordas sem colapsar a zero.
   - O acumulador EMA $\alpha = 0.85$ no centróide preserva movimentos lentos contínuos sem congelamento.
   - A expansão das áreas de colisão em `CardsTelemetryController` e `PdfCornerResizeHandle` para 48x48 dp atende à ergonomia de toque recomendada (WCAG / Material Touch Guidelines) sem inflar a espessura visual das bordas.

4. **Da observação M-01 para a solução**:
   - Aumentar o atraso do `LongPressDraggable` de 280ms para 450ms em `note_sidebar.dart:690` concede uma janela confortável para a rolagem inercial da lista sem disparar o drag acidentalmente.
   - A introdução de um `VelocityTracker` e rotina de decaimento cinético com fricção ($\sim 0.92$) no `PanZoomInputHandler` proporciona desaceleração fluida ao soltar o pan rápido no touch.

5. **Da observação L-02 para a solução**:
   - Elevar o teto de alpha de 0.85 para 1.0 (`0.36 + 0.64 * velocityFactor`) elimina a defasagem temporal da caneta em telas de 120Hz/240Hz.
   - Reduzir o limiar de espaçamento de `distSq >= 1.8` para `distSq >= 0.9` preserva microdetalhes de fórmulas matemáticas.
   - Criar `EphemeralZoomToast` (novo arquivo isolado, Moscaro v2 liquid glass) conectado ao `_zoomNotifier` em `canvas_scaffold.dart`, com auto-dismiss após 1200ms e `IgnorePointer`, resolve a demanda de feedback visual elegante sem emojis.
   - Remover a caixa fantasma em `floating_bars_spatial_coordinator.dart:936–946` limpa o espaço ocupado indevidamente.

---

## 3. Caveats (Ressalvas e Alertas de Regressão)

### Alerta Crítico de Regressão em Testes Existentes:
1. **`app/test/canvas_touch_engine_m2_test.dart:237–260`**:
   O teste `PanZoomInputHandler.handleMultiTouchTransform applies consistent rubberbanding` possui uma asserção rígida baseada na fórmula antiga:
   ```dart
   // focalInCanvas = (100, 100)
   // rawPan = (300, 300) - (100 * 1.0, 100 * 1.0) = (200, 200)
   // rubberband = 200 * 0.12 = 24.0
   expect(panNotifier.value.dx, closeTo(24.0, 0.001));
   expect(panNotifier.value.dy, closeTo(24.0, 0.001));
   ```
   Com a nova fórmula logarítmica `30.0 * math.log(1.0 + 200 / 30.0)`, o valor calculado é `~61.106`. O Worker **deve atualizar a expectativa deste teste** para o novo valor logarítmico correspondente, caso contrário o teste falhará!

2. **`app/test/sidebars_notes_m4_test.dart:181`**:
   O teste `NoteSidebar integrates LongPressDraggable with 280ms delay and MoscaroSleekScrollbar` possui a seguinte asserção explícita:
   ```dart
   expect(draggable.delay, equals(const Duration(milliseconds: 280)));
   ```
   Ao alterar o delay de `280ms` para `450ms` em `note_sidebar.dart:690`, este teste **irá falhar** a menos que a linha 181 do teste seja atualizada para `const Duration(milliseconds: 450)`.

3. **Ambiente de Execução**:
   O binário `cargo` está disponível e executa 28/28 testes com sucesso em `connotes_core`. Contudo, o Flutter SDK não está configurado no PATH do contêiner Linux atual. Toda a validação estática de Dart/Flutter deve ser realizada através de testes de compilação direcionados ou quando o ambiente Flutter estiver montado pelo runner de CI.

---

## 4. Conclusion (Conclusão e Estratégia Cirúrgica para o Worker)

O Worker deve implementar os seguintes passos cirúrgicos:

### Passo 1: `canvas_input_router.dart` (C-01 e C-02)
- **Localização 1 (C-01)**: Dentro de `_handlePointerUp`, bloco `if (_activeTouchPointers.isEmpty)` (linhas 1228–1235):
  Adicionar a redefinição incondicional:
  ```dart
  _isMultiTouching = false;
  _hasTriggeredTripleSwipe = false;
  _isActionExecuting = false;
  _currentActiveAction = null;
  ```
- **Localização 2 (C-02)**: Em `_isPalmContact` (linhas 270–285):
  Alterar o limiar temporal para 1200ms (`now - _lastStylusTimestampMs < 1200`) e adicionar rejeição imediata se `_inkHandler.isDrawing`:
  ```dart
  if (_inkHandler.isDrawing) {
    widget.canvasContext.onPalmContactRejected(
      position: event.localPosition,
      contactSize: event.size > 0 ? event.size : (event is PointerDownEvent ? event.radiusMajor : 0),
    );
    return true;
  }
  ```
- **Localização 3 (C-02)**: Em `onPointerDown` (linhas 554–557):
  Remover a chamada `_inkHandler.cancelActiveStroke();` ao detectar múltiplos toques se o traço ativo pertence ao stylus.
- **Localização 4 (C-02)**: Em `onPointerDown` (linhas 666–693):
  Condicionar o agendamento de `_longPressTimer` e o início do `StylusBarrelAction.pan` a:
  `!_inkHandler.isDrawing && (DateTime.now().millisecondsSinceEpoch - _lastStylusTimestampMs >= 1200)`.
- **Localização 5 (C-03)**: Em `onPointerMove` (linhas 965–970):
  Substituir o descarte cego por EMA móvel:
  ```dart
  final centroidDelta = rawCentroid - prevCentroid;
  final effectiveCentroid = prevCentroid + centroidDelta * 0.85;
  ```

### Passo 2: `pan_zoom_input_handler.dart` (C-03 e M-01)
- **Localização 1 (C-03)**: Em `handlePanDelta` (linhas 50–55) e `handleMultiTouchTransform` (linhas 96–101):
  Substituir o multiplicador `* 0.12` por:
  ```dart
  if (newX > 0) {
    newX = 30.0 * math.log(1.0 + newX / 30.0);
  }
  if (newY > 0) {
    newY = 30.0 * math.log(1.0 + newY / 30.0);
  }
  ```
- **Localização 2 (M-01)**: Adicionar suporte a inércia cinética de panning com decaimento exponencial amortecido via desaceleração periódica (Ticker/Timer), interrompido ao menor novo toque.

### Passo 3: Hit Targets nos Elementos (C-03)
- **`cards_telemetry_controller.dart:150–225`**:
  Expandir a área de detecção do vértice para `cornerSize = 48.0` e alça de rotação para `width: 48.0, height: 48.0`, com `edgeThickness = 24.0` na detecção tátil.
- **`pdf_corner_resize_handle.dart:189`**:
  Elevar `const hitTargetSize = 48.0;`, mantendo o `_PdfCornerGripPainter` com as linhas decorativas compactas de 24dp alinhadas ao canto.

### Passo 4: `note_sidebar.dart` (M-01)
- **Linha 690**:
  Alterar `delay: const Duration(milliseconds: 280)` para `const Duration(milliseconds: 450)`.

### Passo 5: `ink_input_handler.dart` e Feedback de Zoom (L-02)
- **`ink_input_handler.dart:363`**:
  Elevar teto de alpha: `final alpha = 0.36 + 0.64 * velocityFactor;`.
- **`ink_input_handler.dart:379`**:
  Calibrar limiar de espaçamento para `if (distSq >= 0.9)`.
- **Novo componente `app/lib/widgets/ephemeral_zoom_toast.dart`**:
  Criar componente Moscaro v2 (1 componente por arquivo) com `BackdropFilter`, `MoscaroTokens.glassTint`, raio de pílula, sem emojis, texto percentual formatado e `IgnorePointer`.
- **`canvas_scaffold.dart`**:
  Montar o `EphemeralZoomToast` ouvindo `_zoomNotifier`.
- **`floating_bars_spatial_coordinator.dart:936–946`**:
  Remover a anticolisão contra o retângulo fantasma `zoomHudRect`.

### Passo 6: Atualização dos Testes Afetados
- Atualizar asserção em `app/test/canvas_touch_engine_m2_test.dart:257–258` para o novo valor logarítmico (`closeTo(61.106, 0.05)`).
- Atualizar asserção em `app/test/sidebars_notes_m4_test.dart:181` para `equals(const Duration(milliseconds: 450))`.

---

## 5. Verification Method (Método de Verificação Independente)

1. **Rust Core Tests**:
   Executar no terminal:
   ```bash
   cd /home/antigravity/otaldeEnzo/conNotes/connotes_core && cargo test
   ```
   Critério de sucesso: 28 testes passando (`28 passed; 0 failed`).

2. **Inspeção de Sintaxe e Regras de Estilo**:
   - Sem emojis: verificar ausência de emojis nos arquivos editados (`grep -P "[\x{1F300}-\x{1F9FF}]" ...`).
   - Modularidade: confirmar que `ephemeral_zoom_toast.dart` é um arquivo novo e isolado.
   - Tokens Moscaro v2: confirmar uso de `MoscaroTokens.glassTint`, `MoscaroTokens.borderGlow`, etc.

3. **Sincronização do Grafo de Conhecimento**:
   Após o Worker realizar as alterações cirúrgicas, executar:
   ```bash
   export PATH="$HOME/.local/bin:$PATH" && graphify update .
   ```
