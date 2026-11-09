# Relatório de Handoff — Fase 2: Insets de Sistema, IME & Teclado Virtual

## 1. Observation

A investigação do código-fonte do conNotes e da documentação de auditoria (`MOBILE_TOUCH_AUDIT_REPORT.md` e `fase6_implementacao_fixes_mobile_touch.md`) revelou as seguintes evidências concretas:

### 1.1 C-05: Floating Bars, Sub-Pills e Bottom Sheet Sobrepostos pelo IME
1. **`app/lib/widgets/ai_sidebar.dart` (Linhas 245–252)**:
   ```dart
   final bottomMargin = isMobile ? 14.0 : 24.0;
   return AnimatedPositioned(
     duration: _isResizing ? Duration.zero : const Duration(milliseconds: 260),
     curve: Curves.easeInOutCubic,
     right: widget.isOpen ? rightMargin : -(effectiveWidth + 60.0),
     top: topMargin,
     bottom: bottomMargin,
     ...
   ```
   A margem inferior `bottomMargin` é estática (14.0dp no mobile). Ao focar no `PromptInputBox` (L490–503), o teclado virtual do Android/iOS (280–340dp) sobe e cobre totalmente o campo de digitação, sem que a gaveta seja elevada.

2. **`app/lib/widgets/note_sidebar.dart` (Linhas 204–211)**:
   ```dart
   final bottomMargin = isMobile ? 14.0 : 24.0;
   return AnimatedPositioned(
     duration: const Duration(milliseconds: 350),
     curve: Curves.easeInOutCubic,
     left: (widget.isOpen && _animateOpen) ? leftMargin : -(sidebarWidth + 60.0),
     top: topMargin,
     bottom: bottomMargin,
     ...
   ```
   Similarmente, `bottomMargin` não considera `MediaQuery.viewInsetsOf(context).bottom`. Ao buscar notas ou renomear inline, o teclado cobre a base da lista.

3. **`app/lib/controllers/floating_bars_spatial_coordinator.dart` (Linhas 59, 703, 786–793)**:
   - Linha 59: `static const double bottomSafeInset = 16.0;`
   - Linha 703:
     ```dart
     final visibleCanvasRect = Rect.fromLTRB(
       _leftSafeInset,
       topSafeInset,
       math.max(_leftSafeInset + 100, _viewportSize.width - _rightSafeInset),
       math.max(topSafeInset + 100, _viewportSize.height - bottomSafeInset),
     );
     ```
   - Linha 790–793:
     ```dart
     double resolvedY = desiredY.clamp(
       minY,
       math.max(minY, visibleCanvasRect.bottom - effectiveBarSize.height),
     );
     ```
   Como `bottomSafeInset` é estático em `16.0`, o clamping de qualquer barra contextual ativa (`card_format`, `pdf_card`, `media_card`, `stroke_selection`) permite que ela repouse abaixo de `viewport.height - 16.0`, ficando atrás do teclado quando o usuário edita texto ou fórmulas no card.

4. **`app/lib/widgets/modals/media_source_picker_sheet.dart` (Linha 148)**:
   ```dart
   margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
   ```
   Em dispositivos móveis compactos, o bottom sheet modal não soma `viewInsets.bottom` nem `padding.bottom`, colidindo com a barra de navegação e teclado.

---

### 1.2 C-09: Safe Area / Edge-to-Edge e Insets de Navegação
1. **`app/lib/widgets/movable_toolbar_container.dart` (Linhas 136–140, 172–177)**:
   ```dart
   final topSafeInset = FloatingBarsSpatialCoordinator.topSafeInset;
   const bottomSafeInset = FloatingBarsSpatialCoordinator.bottomSafeInset;

   final usableW = math.max(1.0, widget.viewportSize.width - widget.leftSafeInset - widget.rightSafeInset - _mainPillSize.width);
   final usableH = math.max(1.0, widget.viewportSize.height - topSafeInset - bottomSafeInset - _mainPillSize.height);
   ...
   case ToolbarDockZone.bottomCenter:
     pillX = widget.leftSafeInset + (dockState.normalizedPosition.dx * usableW);
     pillY = isEdgeTab
         ? (widget.viewportSize.height - _mainPillSize.height)
         : (widget.viewportSize.height - bottomSafeInset - _mainPillSize.height);
   ```
   O widget utiliza `const bottomSafeInset = 16.0`. Em dispositivos Android com barra de navegação tradicional de 3 botões (48dp) ou barra gestual (24–34dp), a barra ancorada na base colide diretamente com os botões do sistema operacional. Além disso, `MovableToolbarContainer` não possui o parâmetro opcional `bottomSafeInset` em seu construtor (L41–54).

2. **`app/lib/widgets/canvas_input_router.dart` (Linhas 555–580, 1425–1445)**:
   - Toques capacitivos (`PointerDeviceKind.touch`) nos primeiros 16dp laterais (zona de navegação gestual do Android 10+ e iOS) não são discriminados. Um gesto de voltar do sistema começa gerando um `PointerDown` que pode iniciar um Pan ou traço espúrio.
   - Na linha 1425 (`onPointerCancel`), quando o sistema operacional Android captura o gesto e despacha um evento de cancelamento, o código não invoca `_inkHandler.cancelActiveStroke()`, deixando resíduos de traços inacabados.

3. **Compensação de Cutouts / Punch-Hole em Modo Paisagem (`canvas_scaffold.dart:2801–2803`, `ai_sidebar.dart:241`, `note_sidebar.dart:200`)**:
   - `canvas_scaffold.dart:2802–2803`:
     ```dart
     leftSafeInset: _isSidebarOpen ? math.min(376.0, MediaQuery.sizeOf(context).width * 0.85) : 12.0,
     rightSafeInset: _isAIOpen ? math.min(_aiSidebarWidthNotifier.value + 36.0, MediaQuery.sizeOf(context).width * 0.85) : 12.0,
     ```
     Não soma `MediaQuery.paddingOf(context).left` nem `right`.
   - `ai_sidebar.dart:241`: `final rightMargin = isMobile ? 12.0 : 24.0;`
   - `note_sidebar.dart:200`: `final leftMargin = isMobile ? 12.0 : 24.0;`
   Ao rotacionar para o modo paisagem no Galaxy S24 Ultra, as barras e gavetas encostam diretamente na câmera frontal perfurada.

---

### 1.3 M-06: Focus / Desfoque de Text Note no Canvas em Mobile
1. **`app/lib/widgets/canvas_input_router.dart` (Linhas 837–845)**:
   ```dart
   // 3. Se o clique foi no vazio (fora de qualquer card e fora da barra), desmarca o card imediatamente
   if (!isOverFloatingBar && !isDrawOverMediaCard && cardUnderPointer == null && ctx.selectedCardId != null) {
     FocusManager.instance.primaryFocus?.unfocus();
     ctx.selectCard(null);
     if (ctx.selectionState.selectedCardIds.isNotEmpty) {
       ctx.updateSelectionState(SelectionState.empty());
     }
     globalIsHoveringFloatingPill = false;
   }
   ```
   Apenas invoca `FocusManager.instance.primaryFocus?.unfocus();` se `ctx.selectedCardId != null`. Se o card já perdeu a seleção formal ou se um campo de texto interno estiver focado sem `selectedCardId` sincronizado, o foco não é desfeito. Além disso, não envia o sinal explícito `SystemChannels.textInput.invokeMethod('TextInput.hide');`, deixando o teclado ativo em dispositivos móveis.

2. **`app/lib/widgets/markdown_latex_block_view.dart` (Linhas 262–273)**:
   ```dart
   @override
   void didUpdateWidget(MarkdownLatexBlockView oldWidget) {
     super.didUpdateWidget(oldWidget);
     if (oldWidget.isSelected && !widget.isSelected) {
       _isInteractingWithSlashPopover = false;
       if (_showSlashMenu || _slashOverlayController.isShowing) {
         _setSlashMenuState(false, query: '');
       }
       if (_activeMediaBlockIndex != null) {
         deselectMediaBlock();
       }
     }
   }
   ```
   Quando o widget perde a seleção (`!widget.isSelected`), `_blockFocusNode` e `_mediaBlockFocusNode` NÃO são desfeitos com `.unfocus()`. Como consequência, `_syncGlobalEditingFocus` (L258) mantém `globalIsEditingText = true`, o teclado virtual permanece aberto e `canvas_scaffold.dart:1977` trava atalhos do canvas (`if (isEditingText) return KeyEventResult.ignored;`).

3. **`app/lib/widgets/canvas_card_widget.dart` (Linhas 437–446, 1422–1424)**:
   Na perda de seleção ou fechamento de pílula, se `_isEditingTitle` estiver ativo, o `_titleFocusNode` não é limpo e `globalIsEditingText` permanece `true`.

---

### 1.4 M-07: Comportamento de Hardware Back Button no Android & `resizeToAvoidBottomInset: false`
1. **`app/lib/widgets/canvas_scaffold.dart` (Linhas 1991)**:
   ```dart
   child: Scaffold(
     body: DragTarget<Object>(
   ```
   O `Scaffold` raiz não possui `resizeToAvoidBottomInset: false`. O padrão do Flutter é `true`, o que força a contração abrupta da viewport do canvas infinito quando o teclado virtual abre, distorcendo o sistema de coordenadas e sacudindo o viewport.

2. **`app/lib/widgets/canvas_scaffold.dart` (Ausência de `PopScope`)**:
   Não existe nenhum `PopScope` em `canvas_scaffold.dart`. No Android, ao acionar o botão físico de Voltar ou o gesto de voltar da borda, o Flutter fecha sumariamente a tela do canvas (`CanvasHomeScreen`), sem fechar primeiro modais abertos, sidebars, sub-barras, focos de edição de texto ou desmarcar seleções ativas.

---

## 2. Logic Chain

1. **Da Observação 1.1 para C-05**:
   - `AiSidebar` e `NoteSidebar` utilizam `AnimatedPositioned` ancorados na base com `bottomMargin` constante.
   - `FloatingBarsSpatialCoordinator` calcula o limite inferior das barras contextuais com `bottomSafeInset = 16.0` fixo.
   - Quando o IME surge na tela, ele sobrepõe qualquer elemento posicionado nos `300dp` inferiores.
   - Logo, tanto as gavetas quanto as barras flutuantes contextuais precisam incorporar reativamente `MediaQuery.viewInsetsOf(context).bottom` à sua margem inferior e ao clamping espacial do coordenador.

2. **Da Observação 1.2 para C-09**:
   - A barra de navegação do Android com 3 botões ocupa 48dp, enquanto a barra gestual ocupa ~24-34dp.
   - Um recuo de 16dp fixo desenha a Toolbar principal e as sub-barras exatamente sobre os botões do sistema operacional.
   - Gestos capacitivos de borda iniciam toques na lateral da tela; sem um deadband de 16dp nos insets de sistema e sem tratamento de `cancelActiveStroke` no `onPointerCancel`, gestos de sistema produzem riscos indesejados no caderno.
   - Logo, o recuo inferior deve ser `math.max(16.0, MediaQuery.paddingOf(context).bottom + 8.0) + viewInsets.bottom`, e `canvas_input_router.dart` deve respeitar os insets de gestos e cancelar traços em `onPointerCancel`.

3. **Da Observação 1.3 para M-06**:
   - O desfoque ao tocar fora do card de texto depende de `canvas_input_router.dart` e do ciclo de vida de `MarkdownLatexBlockView` e `CanvasCardWidget`.
   - Se `didUpdateWidget` não chama `.unfocus()` ao desmarcar o card, o FocusNode continua ativo no FocusManager e `globalIsEditingText` permanece verdadeiro.
   - O teclado virtual continua aberto consumindo espaço da tela e bloqueando a interação.
   - Logo, desmarcar o card ou tocar no canvas vazio deve forçar incondicionalmente o desfoque de `FocusManager.instance.primaryFocus`, o encerramento do IME via `SystemChannels.textInput.invokeMethod('TextInput.hide')` e a redefinição de `globalIsEditingText = false`.

4. **Da Observação 1.4 para M-07**:
   - Um canvas infinito possui rolagem e zoom vetorial próprios gerenciados por matrizes afins (`panOffset` e `zoomScale`). Redimensionar o Scaffold externo quebra a geometria visual da tela e causa redesenhos custosos de texturas GPU.
   - O botão físico Voltar do Android é esperado como um desempilhador em camadas: fecha sub-elementos primeiro, depois desmarca seleções, depois desfaz o foco e só então sai da tela.
   - Logo, `Scaffold(resizeToAvoidBottomInset: false)` é mandatório, e a inclusão de um `PopScope` hierárquico resolverá a integridade da navegação no Android.

---

## 3. Caveats

1. **Retrocompatibilidade de Testes**:
   - `FloatingBarsSpatialCoordinator.bottomSafeInset` é referenciado como constante em alguns testes e widgets (`const bottomSafe = FloatingBarsSpatialCoordinator.bottomSafeInset;`). Ao convertê-lo em getter dinâmico (`static double get bottomSafeInset => instance._bottomSafeInset;`), as referências que utilizavam `const` devem ser alteradas para `final`.
   - O método `updateViewportAndPrimaryRect` deve receber `double? bottomSafeInset` com fallback para `16.0`, preservando testes unitários existentes que não passam esse parâmetro.
2. **Ambiente Flutter na VM**:
   - O binário `flutter` não está no PATH desta VM, embora `cargo` (Rust) e `graphify` estejam plenamente operacionais. A implementação deve seguir estritamente as assinaturas dos tipos do Flutter 3.22+ (`PopScope`, `MediaQuery.viewInsetsOf`, `MediaQuery.paddingOf`, `MediaQuery.systemGestureInsetsOf`).
3. **Escopo Delimitado**:
   - As correções de `NoteTabBar` (clamp 196px) e `ModalBarrier` pertencem à Fase 3, e a compressão em Isolate pertence à Fase 4. Não devem ser antecipadas nesta fase para evitar regressões.

---

## 4. Conclusion & Estratégia Cirúrgica para o Worker

Abaixo está o roteiro de alteração cirúrgica arquivo por arquivo que o Worker da Fase 2 deve aplicar:

### 4.1 Arquivo: `app/lib/controllers/floating_bars_spatial_coordinator.dart`
- **Linha 59**:
  *Antes*:
  ```dart
  static const double bottomSafeInset = 16.0;
  ```
  *Depois*:
  ```dart
  double _bottomSafeInset = 16.0;
  static double get bottomSafeInset => instance._bottomSafeInset;
  ```
- **Linha 645 (`updateViewportAndPrimaryRect`)**:
  *Antes*:
  ```dart
  void updateViewportAndPrimaryRect({
    required Size viewportSize,
    required Rect primaryClusterRect,
    required double leftSafeInset,
    required double rightSafeInset,
  }) {
    final layoutChanged = _viewportSize != viewportSize ||
        _leftSafeInset != leftSafeInset ||
        _rightSafeInset != rightSafeInset;
  ```
  *Depois*:
  ```dart
  void updateViewportAndPrimaryRect({
    required Size viewportSize,
    required Rect primaryClusterRect,
    required double leftSafeInset,
    required double rightSafeInset,
    double? bottomSafeInset,
  }) {
    final effectiveBottomSafe = bottomSafeInset ?? 16.0;
    final layoutChanged = _viewportSize != viewportSize ||
        _leftSafeInset != leftSafeInset ||
        _rightSafeInset != rightSafeInset ||
        _bottomSafeInset != effectiveBottomSafe;
    final clusterChanged = _primaryToolbarClusterRect != primaryClusterRect;
    ...
    _viewportSize = viewportSize;
    _primaryToolbarClusterRect = primaryClusterRect;
    _leftSafeInset = leftSafeInset;
    _rightSafeInset = rightSafeInset;
    _bottomSafeInset = effectiveBottomSafe;
  ```

---

### 4.2 Arquivo: `app/lib/widgets/movable_toolbar_container.dart`
- **Linhas 41–54 (Construtor)**:
  Adicionar parâmetro opcional `this.bottomSafeInset,` no construtor e o campo `final double? bottomSafeInset;`.
- **Linha 107–117 (`_notifySpatialCoordinator`)**:
  Repassar o `bottomSafeInset` dinâmico:
  ```dart
  void _notifySpatialCoordinator(Offset topLeft, Size size) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final effectiveBottom = widget.bottomSafeInset ??
          (math.max(16.0, MediaQuery.paddingOf(context).bottom + 8.0) +
           MediaQuery.viewInsetsOf(context).bottom);
      FloatingBarsSpatialCoordinator.instance.updateViewportAndPrimaryRect(
        viewportSize: widget.viewportSize,
        primaryClusterRect: Rect.fromLTWH(topLeft.dx, topLeft.dy, size.width, size.height),
        leftSafeInset: widget.leftSafeInset,
        rightSafeInset: widget.rightSafeInset,
        bottomSafeInset: effectiveBottom,
      );
    });
  }
  ```
- **Linha 137 & 412**:
  Trocar `const bottomSafeInset = FloatingBarsSpatialCoordinator.bottomSafeInset;` por:
  ```dart
  final double bottomSafeInset = widget.bottomSafeInset ??
      (math.max(16.0, MediaQuery.paddingOf(context).bottom + 8.0) +
       MediaQuery.viewInsetsOf(context).bottom);
  ```

---

### 4.3 Arquivo: `app/lib/widgets/canvas_contextual_bar_shell.dart`
- **Linha 421**:
  Trocar `const bottomSafe = FloatingBarsSpatialCoordinator.bottomSafeInset;` por:
  ```dart
  final double bottomSafe = FloatingBarsSpatialCoordinator.bottomSafeInset;
  ```

---

### 4.4 Arquivo: `app/lib/widgets/ai_sidebar.dart`
- **Linhas 241–252**:
  *Antes*:
  ```dart
  final rightMargin = isMobile ? 12.0 : 24.0;
  final topMargin = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
      ? math.max(12.0, MediaQuery.paddingOf(context).top + 6.0)
      : (isMobile ? 14.0 : 48.0);
  final bottomMargin = isMobile ? 14.0 : 24.0;
  ```
  *Depois*:
  ```dart
  final padding = MediaQuery.paddingOf(context);
  final viewInsets = MediaQuery.viewInsetsOf(context);
  final rightMargin = (isMobile ? 12.0 : 24.0) + padding.right;
  final topMargin = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
      ? math.max(12.0, padding.top + 6.0)
      : (isMobile ? 14.0 : 48.0);
  final bottomMargin = (isMobile ? 14.0 : 24.0) +
      viewInsets.bottom +
      (isMobile && viewInsets.bottom == 0 ? padding.bottom : 0.0);
  ```

---

### 4.5 Arquivo: `app/lib/widgets/note_sidebar.dart`
- **Linhas 200–211**:
  *Antes*:
  ```dart
  final leftMargin = isMobile ? 12.0 : 24.0;
  final topMargin = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
      ? math.max(12.0, MediaQuery.paddingOf(context).top + 6.0)
      : (isMobile ? 14.0 : 48.0);
  final bottomMargin = isMobile ? 14.0 : 24.0;
  ```
  *Depois*:
  ```dart
  final padding = MediaQuery.paddingOf(context);
  final viewInsets = MediaQuery.viewInsetsOf(context);
  final leftMargin = (isMobile ? 12.0 : 24.0) + padding.left;
  final topMargin = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar
      ? math.max(12.0, padding.top + 6.0)
      : (isMobile ? 14.0 : 48.0);
  final bottomMargin = (isMobile ? 14.0 : 24.0) +
      viewInsets.bottom +
      (isMobile && viewInsets.bottom == 0 ? padding.bottom : 0.0);
  ```

---

### 4.6 Arquivo: `app/lib/widgets/canvas_scaffold.dart`
- **Linhas 1991 (`Scaffold`)**:
  Adicionar `resizeToAvoidBottomInset: false,`:
  ```dart
  child: Scaffold(
    resizeToAvoidBottomInset: false,
    body: DragTarget<Object>(
  ```
- **Linha 1990 (Envolver com `PopScope`)**:
  Criar a lógica de desempilhamento hierárquico no `_CanvasHomeScreenState`:
  ```dart
  bool get _canPopHierarchical =>
      !_isSettingsOpen &&
      !_isSidebarOpen &&
      !_isAIOpen &&
      !_isGridMenuOpen &&
      _selectedCardId == null &&
      !_selectionState.hasSelection &&
      !(FocusManager.instance.primaryFocus?.hasFocus ?? false);

  void _handleHierarchicalPop() {
    if (_isSettingsOpen) {
      setState(() => _isSettingsOpen = false);
      return;
    }
    if (_isSidebarOpen) {
      setState(() => _isSidebarOpen = false);
      return;
    }
    if (_isAIOpen) {
      setState(() => _isAIOpen = false);
      return;
    }
    if (_isGridMenuOpen) {
      setState(() => _isGridMenuOpen = false);
      return;
    }
    if (FocusManager.instance.primaryFocus?.hasFocus ?? false) {
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      globalIsEditingText = false;
      return;
    }
    if (_selectedCardId != null || _selectionState.hasSelection) {
      _deselect();
      return;
    }
    Navigator.of(context).maybePop();
  }
  ```
  E envolver o `Focus` que envolve o `Scaffold`:
  ```dart
  return PopScope(
    canPop: _canPopHierarchical,
    onPopInvokedWithResult: (didPop, result) {
      if (didPop) return;
      _handleHierarchicalPop();
    },
    child: Focus(
      ...
  ```
- **Linhas 2800–2804 (`MovableToolbarContainer`)**:
  Incluir insets de punch-hole e bottomSafeInset dinâmico:
  ```dart
  final systemPadding = MediaQuery.paddingOf(context);
  final systemViewInsets = MediaQuery.viewInsetsOf(context);
  final dynamicBottomSafe = math.max(16.0, systemPadding.bottom + 8.0) + systemViewInsets.bottom;
  ...
  MovableToolbarContainer(
    dockController: FloatingToolbarDockController.instance,
    viewportSize: MediaQuery.sizeOf(context),
    leftSafeInset: (_isSidebarOpen ? math.min(376.0, MediaQuery.sizeOf(context).width * 0.85) : 12.0) + systemPadding.left,
    rightSafeInset: (_isAIOpen ? math.min(_aiSidebarWidthNotifier.value + 36.0, MediaQuery.sizeOf(context).width * 0.85) : 12.0) + systemPadding.right,
    bottomSafeInset: dynamicBottomSafe,
  ```

---

### 4.7 Arquivo: `app/lib/widgets/canvas_input_router.dart`
- **Linhas 555–580 (`onPointerDown`)**:
  Proteção contra toques na margem de gestos do sistema (16dp laterais e base):
  ```dart
  if (event.kind == PointerDeviceKind.touch) {
    final media = MediaQuery.sizeOf(context);
    final gestureInsets = MediaQuery.systemGestureInsetsOf(context);
    const minEdgeMargin = 16.0;
    final isNearLeftEdge = event.localPosition.dx <= math.max(minEdgeMargin, gestureInsets.left);
    final isNearRightEdge = event.localPosition.dx >= (media.width - math.max(minEdgeMargin, gestureInsets.right));
    final isNearBottomEdge = event.localPosition.dy >= (media.height - math.max(20.0, gestureInsets.bottom));
    if (isNearLeftEdge || isNearRightEdge || isNearBottomEdge) {
      // Ignora início prematuro de gestos no canvas para permitir navegação do sistema
      return;
    }
    ...
  ```
- **Linhas 837–845 (`onPointerDown` - toque no vazio para desfocar card e fechar teclado)**:
  ```dart
  final bool hasActiveFocus = (FocusManager.instance.primaryFocus?.hasFocus ?? false) || globalIsEditingText;
  if (!isOverFloatingBar && !isDrawOverMediaCard && cardUnderPointer == null && (ctx.selectedCardId != null || hasActiveFocus)) {
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    globalIsEditingText = false;
    if (ctx.selectedCardId != null) {
      ctx.selectCard(null);
    }
    if (ctx.selectionState.selectedCardIds.isNotEmpty) {
      ctx.updateSelectionState(SelectionState.empty());
    }
    globalIsHoveringFloatingPill = false;
  }
  ```
- **Linhas 1425–1445 (`onPointerCancel`)**:
  Adicionar cancelamento imediato de traço caso o sistema tenha cancelado o ponteiro (ex: acionamento do Back/Home gesture):
  ```dart
  if (_inkHandler.isDrawing) {
    _inkHandler.cancelActiveStroke();
  }
  ```

---

### 4.8 Arquivo: `app/lib/widgets/markdown_latex_block_view.dart`
- **Linhas 264–272 (`didUpdateWidget`)**:
  Desfocar focus nodes e ocultar teclado quando o card perde a seleção:
  ```dart
  if (oldWidget.isSelected && !widget.isSelected) {
    _blockFocusNode.unfocus();
    _mediaBlockFocusNode.unfocus();
    globalIsEditingText = false;
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    _isInteractingWithSlashPopover = false;
    if (_showSlashMenu || _slashOverlayController.isShowing) {
      _setSlashMenuState(false, query: '');
    }
    if (_activeMediaBlockIndex != null) {
      deselectMediaBlock();
    }
  }
  ```

---

### 4.9 Arquivo: `app/lib/widgets/modals/media_source_picker_sheet.dart`
- **Linha 148**:
  ```dart
  final padding = MediaQuery.paddingOf(context);
  final viewInsets = MediaQuery.viewInsetsOf(context);
  ...
  margin: EdgeInsets.only(
    left: 16,
    right: 16,
    top: 24,
    bottom: 24 + padding.bottom + viewInsets.bottom,
  ),
  ```

---

## 5. Verification Method

Para verificar e validar as alterações de forma independente:

1. **Rust Core Tests**:
   - Comando: `cd /home/antigravity/otaldeEnzo/conNotes/connotes_core && cargo test`
   - Critério: Todos os 28 testes devem continuar passando com status `ok`.

2. **Inspeção de Sintaxe e Imports do Flutter**:
   - Verificar que `package:flutter/services.dart` (`SystemChannels`) e `dart:math` estão importados onde foram utilizados.
   - Conferir que não há referências remanescentes a `const` para `FloatingBarsSpatialCoordinator.bottomSafeInset`.

3. **Atualização e Integridade do Grafo Graphify**:
   - Comando: `export PATH="$HOME/.local/bin:$PATH" && graphify update .`
   - Critério: Grafo deve sincronizar sem erros de AST.
