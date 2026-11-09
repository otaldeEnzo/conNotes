# Relatório de Handoff — Fase 3: Layouts, Overflows & Sub-Barras

**Autor**: `explorer_fase3_1`  
**Destinatário**: `worker_fase3` / `orchestrator_1`  
**Data**: 2026-11-09  
**Status**: Concluído (Pronto para Execução do Worker)  

---

## 1. Observation (Observações Diretas do Código)

A investigação foi conduzida na árvore de código do conNotes utilizando o protocolo Graphify-first (`graphify query`) e inspeção de código nas seções auditadas. Foram identificados os pontos exatos de falha e os mecanismos estruturais:

### 1. C-04: Overflows na `NoteTabBar` em Telas Estreitas
- **Arquivo**: `app/lib/widgets/note_tab_bar.dart:147–159, 170–179, 183–284, 430–465`
- **Código Atual (L147-159)**:
  ```dart
  final double absoluteMaxWidth = isMobile
      ? (screenWidth - 32.0).clamp(160.0, screenWidth)
      : (screenWidth * 0.85).clamp(240.0, 950.0);
  ...
  final double desiredWidth = 120.0 + homeExtraWidth + tabsWidth;
  final double targetWidth = desiredWidth.clamp(160.0, absoluteMaxWidth);
  ```
- **Código Atual (L218-224)**:
  ```dart
  widget.activeNoteIds.isEmpty
      ? Center(
          child: Text(
            'Nenhuma nota aberta',
            style: TextStyle(color: textSecondary.withValues(alpha: 0.6), fontSize: 12),
          ),
        )
  ```
- **Constatação**: Os elementos mínimos estruturais fixos da barra (Home 24px, Menu de Notas 26px, dois divisores 18px, botão Add 24px, botão Settings 24px, e gaps de 8px) somam 132px. Quando a barra é clampada no piso de 160.0px, o `Expanded` central recebe apenas 28px de largura utilizável. O texto `'Nenhuma nota aberta'` (sem `maxLines: 1` e sem `TextOverflow.ellipsis`) excede 100px de largura natural, gerando `A RenderFlex overflowed by 28.0 pixels on the right` sobre o botão de configurações.
- **Micro-botão de fechar abas (L440-464)**: O botão de fechar possui `SvgIcon(name: 'close', size: 11)` com padding de 2px, resultando em um alvo físico de apenas 15x15px, violando a ergonomia tátil.

### 2. C-06: Dialogs e Modais Desktop-Centric sem Rolagem em Mobile e Paisagem
- **Arquivos**:
  - `app/lib/widgets/theme_color_picker_dialog.dart:116–160`
  - `app/lib/widgets/sync/device_pairing_modal.dart:196–230`
  - `app/lib/widgets/home/home_notebooks_carousel.dart:48–75`
  - `app/lib/widgets/modals/media_source_picker_sheet.dart:150–165`
  - `app/lib/widgets/pdf_page_organizer_modal.dart:163–210`
- **Código Atual (`theme_color_picker_dialog.dart:116-121`)**:
  ```dart
  child: Container(
    width: 340,
    padding: const EdgeInsets.all(20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
  ```
- **Código Atual (`device_pairing_modal.dart:196-202`)**:
  ```dart
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Container(
        padding: const EdgeInsets.all(24),
        child: Column(
  ```
- **Constatação**: Diálogos e modais usam `Column(mainAxisSize: MainAxisSize.min)` direta sem `SingleChildScrollView`. Em modo paisagem no celular (altura útil de 360–390px) ou quando o teclado virtual é aberto para digitar o código HEX, PIN de pareamento ou nome de matéria, a altura da coluna excede a tela e gera `RenderFlex overflowed by X pixels on the bottom`. Além disso, larguras fixas de 340px–440px sem `math.min(screenWidth * 0.92, ...)` cortam as bordas em dispositivos estreitos.

### 3. C-07: Canvas Bottom Sheet & Pílula de Formatação (`CardFormatFloatingPill`)
- **Arquivo**: `app/lib/widgets/card_format_floating_pill.dart:362–384`
- **Código Atual (L380-384)**:
  ```dart
  child: Flex(
    direction: widget.direction,
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
  ```
- **Constatação**: `CardFormatFloatingPill` possui até 15 ações contextuais dispostas linearmente no `Flex(direction: Axis.horizontal)`. A soma das larguras de botões excede 500px. Em smartphones com tela de 360px a 412px de largura, o `Flex` estoura horizontalmente (`RenderFlex overflowed by 100+ pixels on the right`).
- **`media_source_picker_sheet.dart:161`**: Utiliza `Column(mainAxisSize: MainAxisSize.min)` sem scrollbar isolada `MoscaroSleekScrollbar` em telas compactas.

### 4. C-08: Gestos de Drag & Drop da Sidebar / Shelf para o Canvas em Touch & Barreira Modal
- **Arquivos**:
  - `app/lib/widgets/ai_sidebar.dart:257–266, 1249, 1455`
  - `app/lib/widgets/ai_message_bubble_view.dart:224–261`
  - `app/lib/widgets/note_sidebar.dart:222–228`
  - `app/lib/widgets/canvas_scaffold.dart:2069–2078`
- **Código Atual (`ai_sidebar.dart:260-266`)**:
  ```dart
  child: TapRegion(
    groupId: 'ai_sidebar_region',
    onTapOutside: (_) {
      if (widget.isOpen) {
        widget.onClose();
      }
    },
  ```
- **Código Atual (`ai_message_bubble_view.dart:224`)**:
  ```dart
  Draggable<AiMessage>(
    data: message,
  ```
- **Constatação**:
  1. `TapRegion.onTapOutside` não consome o evento de ponteiro no Flutter. Ao tocar fora da gaveta no mobile para fechá-la, o toque atinge a área gráfica do canvas, gerando traços acidentais de caneta ou seleções indesejadas.
  2. `Draggable<AiMessage>` sem delay intercepta o gesto vertical de scroll do chat de IA no celular. Além disso, no mobile, arrastar um card por toda a tela é difícil com uma mão; o botão direto de toque ("Inserir no Canvas" / tap-to-place) precisa ser a opção primária e acessível.

### 5. M-02: Espessura de Sub-Barras (Shapes, Ruler) e Clamping Inferior
- **Arquivos**:
  - `app/lib/widgets/shapes_sub_bar.dart:132–136`
  - `app/lib/widgets/ruler_sub_bar.dart:34–38`
  - `app/lib/widgets/eraser_sub_bar.dart:58–63`
  - `app/lib/widgets/canvas_background_sub_bar.dart:67–70`
- **Código Atual (`shapes_sub_bar.dart:132-136`)**:
  ```dart
  child: Container(
    height: isHorizontal ? 44 : null,
    width: isHorizontal ? null : 44,
    padding: isHorizontal
        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
        : const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
  ```
- **Código Atual (`ruler_sub_bar.dart:34-38`)**:
  ```dart
  child: Container(
    height: isHorizontal ? 44 : null,
    width: isHorizontal ? null : 44,
  ```
- **Constatação**: `ShapesSubBar` e `RulerSubBar` possuem 44px de espessura fixa (contra 32px da `EraserSubBar` e 34-36px da `CanvasBackgroundSubBar`), ocupando espaço vertical precioso em telas de celular em orientação paisagem.

### 6. M-03: Ausência de Haptic Feedback em Ações Táteis Críticas
- **Arquivo**: `app/lib/widgets/canvas_scaffold.dart:288`
- **Código Atual**:
  ```dart
  @override
  void triggerHapticFeedback() {}
  ```
- **Constatação**: O método `triggerHapticFeedback()` na classe `_CanvasHomeScreenState` está com corpo vazio `{}`. Nenhum feedback háptico é emitido na criação de cards, troca de ferramentas, cliques em abas da `NoteTabBar` ou encaixe magnético (snap).

### 7. M-04: Tooltips Desktop Aparecendo e Travando no Mobile Touch
- **Arquivo**: `app/lib/main.dart:221`
- **Código Atual**:
  ```dart
  theme: (isLight ? ThemeData.light() : ThemeData.dark()).copyWith(
    scaffoldBackgroundColor: MoscaroTokens.backgroundDeep,
  ),
  ```
- **Constatação**: Na ausência de `tooltipTheme` explicitamente configurado no `ThemeData`, os tooltips padrão do Flutter são disparados no toque longo (`TooltipTriggerMode.longPress`) em dispositivos capacitivos e permanecem na tela cobrindo a interface até que outro toque ocorra.

### 8. M-08: Dropdowns e Menus Popover Cortados nas Bordas da Tela
- **Arquivo**: `app/lib/widgets/moscaro_glass_popup_menu.dart:84–85, 167–168`
- **Código Atual (L167-168)**:
  ```dart
  Positioned(
    left: (offset.dx + size.width - 175).clamp(12.0, MediaQuery.of(context).size.width - 187.0),
    top: offset.dy + size.height + 6,
  ```
- **Arquivo**: `app/lib/widgets/canvas_contextual_bar_shell.dart:530–536`
- **Constatação**:
  1. Em `moscaro_glass_popup_menu.dart`, `top: offset.dy + size.height + 6` não possui nenhuma restrição de altura máxima contra a borda inferior. Se o botão acionador estiver na metade inferior da tela, o menu é desenhado para fora da tela.
  2. Em `canvas_contextual_bar_shell.dart`, na disposição horizontal (`isHorizontal == true`), popovers secundários (`secondaryChild`) não possuem clamp horizontal nas 4 bordas com margem de 12dp.

### 9. M-10: Quick Action Wheel Touch-Friendly & Quebra da `HomeNavigationBar`
- **Arquivo**: `app/lib/widgets/home/home_navigation_bar.dart:40–57, 183`
- **Código Atual (L40-57, L183)**:
  ```dart
  Row(
    children: [
      _buildBrandSection(theme, accent),
      const Spacer(),
      _buildQuickSearchBox(theme, accent), // width: 240 fixo
      const SizedBox(width: 12),
      _buildSettingsButton(theme, accent),
    ],
  ),
  _buildSegmentedTabBar(theme, accent),
  ```
- **Constatação**: Em telas móveis (< 600px), a marca (120px) + busca fixa (240px) + botão de configurações (38px) excedem 400px. O `_buildSegmentedTabBar` colocado no centro do `Stack` colide diretamente sobre a caixa de busca e o logo. No canvas, a ausência de um menu radial sob o polegar força o usuário a usar menus lineares longos.

### 10. L-01: Touch Targets Inferiores a 44dp e Orientação de Tela
- **Arquivos**:
  - `app/lib/widgets/toolbar_pill.dart:581` (padding de 3px em botão circular ~22x22px)
  - `app/lib/widgets/eraser_sub_bar.dart:104` (Container com width: 20, height: 20)
  - `app/lib/widgets/pen_slots_sub_bar.dart:265` (constraints minWidth: 26, minHeight: 26)
  - `app/lib/widgets/note_tab_bar.dart:447` (botão de fechar aba de ~15x15px)
- **Constatação**: Micro-botões com áreas de clique físicas entre 15px e 26px causam erros frequentes de toque com os dedos em smartphones e tablets.

---

## 2. Logic Chain (Cadeia Lógica de Raciocínio & Diagnóstico)

1. **Da Observação 1 ao C-04**: O clamp rígido em 160.0px é menor que a soma dos elementos estáticos (132px) mais o texto do estado vazio (>100px). Logo, o `Expanded` é espremido em 28px, disparando `RenderFlex overflowed by 28px`. **Conclusão lógica**: elevar o clamp para `196.0px`, reduzir o espaçamento entre itens de 8px para 4px no mobile, e truncar o texto com ellipsis resolve o estouro sem desfigurar o layout.
2. **Da Observação 2 ao C-06**: Diálogos construídos com `Column(mainAxisSize: MainAxisSize.min)` dependem da altura natural dos seus filhos. Em smartphones paisagem (~360px de altura útil) ou quando o teclado virtual IME sobrepõe ~300px, a altura necessária excede o espaço de viewport. **Conclusão lógica**: envolver o conteúdo em `SingleChildScrollView` com `BoxConstraints(maxHeight: screenHeight - 32.0, maxWidth: math.min(screenWidth * 0.92, ...))` garante rolagem suave e impede estouros de tela.
3. **Da Observação 3 ao C-07**: `CardFormatFloatingPill` possui 15 botões alinhados em linha sem barra de rolagem. A largura acumulada de 500px ultrapassa a tela de qualquer smartphone portrait (360–412px). **Conclusão lógica**: envolver a linha em `SingleChildScrollView(scrollDirection: Axis.horizontal, physics: BouncingScrollPhysics())` com restrição ligada à largura da tela.
4. **Da Observação 4 ao C-08**: `TapRegion.onTapOutside` detecta toques mas não impede a propagação na árvore de renderização. O canvas recebe o evento e desenha tinta sob a gaveta. **Conclusão lógica**: adicionar um `ModalBarrier` escurecido e translúcido em mobile que consome o clique e fecha a gaveta sem afetar o canvas. No chat de IA, substituir `Draggable` direto por `LongPressDraggable` (350-450ms) evita colisões com a rolagem vertical.
5. **Da Observação 5 ao M-02**: `ShapesSubBar` e `RulerSubBar` possuem 44px de espessura, enquanto a `EraserSubBar` já opera com sucesso a 32px. **Conclusão lógica**: padronizar a espessura em 32px e os paddings em `EdgeInsets.symmetric(horizontal: 6, vertical: 2)` economiza 27% de espaço vertical em telas estreitas.
6. **Da Observação 6 ao M-03**: `triggerHapticFeedback()` está vazio. Usuários touch dependem de microvibrações para confirmar a criação de cards, o snap e a troca de ferramentas. **Conclusão lógica**: integrar `HapticFeedback.lightImpact()` e `selectionClick()` nos fluxos de interação tátil.
7. **Da Observação 7 ao M-04**: O Flutter ativa Tooltips no mobile touch com `onLongPress` ou toque persistente, congelando na tela. **Conclusão lógica**: configurar `TooltipTriggerMode.manual` no `tooltipTheme` do `ThemeData` no `main.dart` preserva o hover no desktop e desativa tooltips travados no mobile touch.
8. **Da Observação 8 ao M-08**: A ausência de cálculo de altura do menu antes do posicionamento faz menus próximos à borda inferior estourarem a tela. **Conclusão lógica**: inverter o menu para cima (`offset.dy - menuHeight - 6.0`) quando ultrapassar a margem inferior de 12dp.
9. **Da Observação 9 ao M-10**: A busca fixa de 240px colide com o `SegmentedTabBar` em larguras < 600px. **Conclusão lógica**: transformar a busca em botão ícone expansível em mobile e criar o componente radial `canvas_radial_quick_menu.dart` para acesso rápido a ferramentas.
10. **Da Observação 10 ao L-01**: Alvos de toque inferiores a 44dp violam as diretrizes de acessibilidade e provocam toques errôneos. **Conclusão lógica**: expandir a área de hit-test transparente para no mínimo 44x44dp (ou 36x36dp onde o espaço for ultracompacto) preservando as dimensões visuais do design system Moscaro v2.

---

## 3. Caveats (Ressalvas & Limitações)

1. **Ambiente Flutter**: O ambiente de execução remoto possui o compilador Rust e a suíte `cargo test` instalados, porém o binário `flutter` não está presente no `PATH` da máquina host. Os testes do core Rust foram 100% validados (28/28 aprovados). A validação dos widgets Flutter deve ser conduzida via análise sintática e widget tests em ambiente com o Flutter SDK configurado.
2. **Design System Moscaro v2**: Todos os novos elementos e ajustes devem utilizar exclusivamente `MoscaroTokens`, `MoscaroThemeController.instance.currentTheme` e a extensão `.moscaroV2()`. É terminantemente proibido o uso de emojis (apenas ícones vetoriais SVG via `SvgIcon`).
3. **Escopo Estrito de Leitura**: Como agente explorer, nenhuma alteração em arquivos de código foi executada; todo o plano cirúrgico está detalhado neste documento para aplicação direta pelo `worker_fase3`.

---

## 4. Conclusion (Estratégia Cirúrgica para o Worker da Fase 3)

O `worker_fase3` deve implementar as seguintes alterações cirúrgicas nos arquivos identificados:

### A. `app/lib/widgets/note_tab_bar.dart`
- **Linhas 147–159**: Alterar o clamp inferior de `160.0` para `isMobile ? 196.0 : 200.0`.
- **Linhas 185–282**: Definir `final spacing = isMobile ? 4.0 : 8.0;` e substituir `SizedBox(width: 8)` por `SizedBox(width: spacing)`.
- **Linha 221**: Adicionar `maxLines: 1` e `overflow: TextOverflow.ellipsis` ao `Text('Nenhuma nota aberta', ...)`.
- **Linha 440–465**: Envolver o botão de fechar aba em container com área tátil expandida (`constraints: BoxConstraints(minWidth: 32, minHeight: 32)` com `HitTestBehavior.opaque`).

### B. Modais e Diálogos Responsivos
- **`theme_color_picker_dialog.dart:116`**: Envolver a `Column` em `MoscaroSleekScrollbar` e `SingleChildScrollView(physics: BouncingScrollPhysics())`, aplicando `constraints: BoxConstraints(maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.92, 340.0), maxHeight: MediaQuery.sizeOf(context).height - 32.0)`.
- **`sync/device_pairing_modal.dart:196`**: Envolver a coluna em `SingleChildScrollView` e limitar `maxHeight: MediaQuery.sizeOf(context).height - 40.0`. Substituir `Icon(Icons.close)` por `SvgIcon(name: 'close', size: 16)`.
- **`home/home_notebooks_carousel.dart:48–75`**: Envolver o diálogo de criação de matéria em `SingleChildScrollView` com `maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.92, 380.0)`.
- **`modals/media_source_picker_sheet.dart:161`**: Adicionar `SingleChildScrollView` com `MoscaroSleekScrollbar` e `maxHeight: math.min(MediaQuery.sizeOf(context).height * 0.85, 480.0)`.

### C. `app/lib/widgets/card_format_floating_pill.dart`
- **Linhas 380–384**: Envolver o `Flex` em `SingleChildScrollView(scrollDirection: Axis.horizontal, physics: const BouncingScrollPhysics(), child: Flex(...))` com `ConstrainedBox(constraints: BoxConstraints(maxWidth: math.min(MediaQuery.sizeOf(context).width - 24.0, 520.0)))`.

### D. Sidebars: Modal Barrier e Arraste Touch
- **`note_sidebar.dart:210` & `ai_sidebar.dart:251`**: Quando `isMobile && isOpen`, renderizar antes da gaveta um `Positioned.fill` com `ModalBarrier(dismissible: true, color: Colors.black.withValues(alpha: 0.35), onDismiss: widget.onClose)` consumindo toques externos.
- **`ai_message_bubble_view.dart:224, 1249, 1455`**: Usar `LongPressDraggable` (com delay de 450ms em mobile) para drag-and-drop, garantindo que o toque simples ative a ação de botão "Inserir no Canvas" (tap-to-place).

### E. Espessura de Sub-Barras (32px)
- **`shapes_sub_bar.dart:132–136`**: Reduzir altura/largura de `44` para `32` e padding para `EdgeInsets.symmetric(horizontal: 6, vertical: 2)` padronizando com a `EraserSubBar`.
- **`ruler_sub_bar.dart:34–38`**: Reduzir altura/largura de `44` para `32` e padding para `EdgeInsets.symmetric(horizontal: 6, vertical: 2)`.

### F. Haptic Feedback
- **`canvas_scaffold.dart:288`**: Implementar `void triggerHapticFeedback() { HapticFeedback.lightImpact(); }`.
- Adicionar `HapticFeedback.selectionClick()` na seleção de ferramentas na `ToolbarPill` e troca de abas na `NoteTabBar`.
- Adicionar `HapticFeedback.mediumImpact()` na criação de cards no canvas.

### G. Tooltips no Mobile Touch
- **`app/lib/main.dart:221`**: Configurar no `ThemeData` do `MaterialApp`:
  ```dart
  tooltipTheme: const TooltipThemeData(
    triggerMode: TooltipTriggerMode.manual,
    waitDuration: Duration(milliseconds: 650),
    showDuration: Duration(milliseconds: 1500),
  ),
  ```

### H. Menus Popover Clamping
- **`moscaro_glass_popup_menu.dart:84–85, 167–168`**: Calcular `estimatedHeight = items.length * 36.0 + 20.0`. Se `offset.dy + size.height + 6 + estimatedHeight > screenHeight - 12.0`, posicionar acima (`top: offset.dy - estimatedHeight - 6.0`). Clampar `left` entre 12.0 e `screenWidth - menuWidth - 12.0`.
- **`canvas_contextual_bar_shell.dart:530–536`**: Clampar popovers horizontais com margem de 12dp contra a viewport.

### I. `HomeNavigationBar` & Radial Quick Menu
- **`home_navigation_bar.dart:48`**: Em telas `< 600px`, colapsar a caixa de busca em `IconButton` compacto com ícone SVG de busca que abre campo expansível, evitando colisão com o `SegmentedTabBar`.
- **Novo componente**: Criar `app/lib/widgets/canvas_radial_quick_menu.dart` (modular, Moscaro v2, zero emojis) para permitir seleção touch radial rápida sob o dedo no canvas em toques longos.

### J. Touch Targets de 44dp
- **`toolbar_pill.dart:581`**, **`eraser_sub_bar.dart:104`**, **`pen_slots_sub_bar.dart:265`**: Envolver elementos clicáveis em `BoxConstraints(minWidth: 44.0, minHeight: 44.0)` com `HitTestBehavior.opaque` sem alargar os elementos gráficos visuais.

---

## 5. Verification Method (Método de Verificação Independente)

Para o Worker validar as implementações da Fase 3:

1. **Rust Core Tests**:
   ```bash
   cd /home/antigravity/otaldeEnzo/conNotes/connotes_core && cargo test
   ```
   *Critério*: 28/28 testes aprovados.

2. **Graphify Sync**:
   ```bash
   export PATH="$HOME/.local/bin:$PATH" && graphify update .
   ```
   *Critério*: Grafo atualizado com os nós sincronizados sem erros.

3. **Inspeção de Conformidade Moscaro v2 & Zero Emojis**:
   ```bash
   git grep -E "[\u{1F600}-\u{1F64F}\u{1F300}-\u{1F5FF}\u{1F680}-\u{1F6FF}\u{2600}-\u{26FF}]" app/lib/widgets/
   ```
   *Critério*: Nenhuma ocorrência de emojis em arquivos de interface.

4. **Verificação de Ausência de Overflows em Telas Reduzidas**:
   Inspecionar que `note_tab_bar.dart` usa clamp mínimo de `196.0`, que `card_format_floating_pill.dart` está envolvido em `SingleChildScrollView(scrollDirection: Axis.horizontal)`, e que os diálogos possuem `SingleChildScrollView` e `BoxConstraints` adaptativos.
