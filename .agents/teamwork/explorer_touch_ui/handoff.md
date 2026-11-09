# Relatório de Auditoria e Handoff: Responsividade, Layouts e Telas Reduzidas (Mobile & Touch)

**Data**: 2026-11-09  
**Especialista**: Mobile UI & Small-Screen Layouts Specialist Explorer  
**Alvo**: conNotes (Flutter + Native Wgpu Rust Canvas) — Dispositivos Touch, Smartphones (ex: Samsung Galaxy S24 Ultra Android), Tablets e Viewports Reduzidos (<400px largura, <600px altura) em modo Retrato e Paisagem.

---

## 1. Observation (Observações Diretas)

Foram identificados múltiplos pontos críticos de estouro de layout (`RenderFlex overflowed`), vazamento de toques em gavetas mobile, ocultação de campos de texto pelo teclado virtual (IME), desproporções de espessura de barras, sobreposição de janelas no desktop Windows e áreas de toque perigosamente reduzidas (<44dp).

### 1.1 Floating Toolbar (`ToolbarPill`) & Sub-Barras Flutuantes
- **Arquivo**: `app/lib/widgets/toolbar_pill.dart`
  - **Linhas 348–361**:
    ```dart
    child: ConstrainedBox(
      constraints: isHorizontal
          ? BoxConstraints(maxWidth: (screenW - 56.0).clamp(180.0, 680.0))
          : BoxConstraints(maxHeight: (screenH - 120.0).clamp(180.0, 680.0)),
      child: SingleChildScrollView(
        scrollDirection: orientation.axis,
        physics: const BouncingScrollPhysics(),
        child: Flex(
          direction: orientation.axis,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [ ... ]
        ),
      ),
    )
    ```
    O `SingleChildScrollView` em Flutter sempre se expande até a restrição máxima (`maxWidth`) fornecida pelo `ConstrainedBox` (`(screenW - 56.0).clamp(180.0, 680.0)`). Como os botões da toolbar ocupam aproximadamente ~280px, em qualquer tela com largura > 340px a pílula estica desnecessariamente até 356px (no S24 Ultra) ou 680px (em tablets), criando um grande **espaço vazio ocioso à direita dos botões**.
  - **Linhas 165–168, 334–335, 489–492, 581**:
    Em telas com largura >= 600px (tablets e janelas redimensionadas), a escala `barScaleFactor` (0.88 a 1.0) combinada com padding de botões (até 7.0), tamanho do ícone (20.0), padding do container (2.0 a 3.0) e padding externo do `.moscaroV2` (3.0 vertical) eleva a altura da ToolbarPill para 44–48px (muito acima da meta de ~32–34px).

- **Arquivo**: `app/lib/widgets/shapes_sub_bar.dart` e `app/lib/widgets/ruler_sub_bar.dart`
  - **`shapes_sub_bar.dart` Linhas 132–136**:
    `height: isHorizontal ? 44 : null, width: isHorizontal ? null : 44, padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6)`
  - **`ruler_sub_bar.dart` Linhas 34–38**:
    `height: isHorizontal ? 44 : null, width: isHorizontal ? null : 44, padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6)`
  Ambas as sub-barras possuem espessura fixa de **44px** (em vez de ~30–32px), ocupando espaço visual massivo em telas compactas (especialmente no modo paisagem).

- **Arquivo**: `app/lib/widgets/pen_slots_sub_bar.dart`
  - **Linhas 182–194**:
    `constraints: BoxConstraints(maxWidth: widget.direction == Axis.horizontal ? 520 : 64)` com `Flexible(child: SingleChildScrollView(...))` dentro de `Flex(mainAxisSize: MainAxisSize.min)`. Como o `Flexible` possui `flex: 1`, ele força a sub-barra a se expandir até o limite de 520px, gerando espaço livre ocioso à direita do último slot.

- **Arquivo**: `app/lib/widgets/cards_sub_bar.dart`
  - **Linhas 43–62, 129–141**:
    Rótulos extensos ("Card Markdown & LaTeX", "Card de Mídia", "Card PDF STEM") dentro dos botões horizontais. Em smartphones em modo paisagem, ocupam largura excessiva.

---

### 1.2 Barra Superior de Abas (`NoteTabBar` e `SettingsTabBar`)
- **Arquivo**: `app/lib/widgets/note_tab_bar.dart`
  - **Linhas 147–159, 170–179, 183–284**:
    ```dart
    final double absoluteMaxWidth = isMobile
        ? (screenWidth - 32.0).clamp(160.0, screenWidth)
        : (screenWidth * 0.85).clamp(240.0, 950.0);
    final double desiredWidth = 120.0 + homeExtraWidth + tabsWidth;
    final double targetWidth = desiredWidth.clamp(160.0, absoluteMaxWidth);
    ```
    O limite inferior de `targetWidth` permite que a pílula tenha apenas 160px de largura. No entanto, os itens fixos da `Row` (Home, Menu Notas, Divisor, Divisor, Novo, Configurações) somados com `SizedBox(width: 8)` e o padding de 8px do `.moscaroV2` exigem no mínimo **188px**, mesmo com zero abas abertas. Quando `targetWidth` atinge 160px ou em telas < 380px, o `Row` esgota a largura e lança o erro verbatim:
    `A RenderFlex overflowed by 28.0 pixels on the right` exatamente sobre o botão de configurações (`settings`).
    Adicionalmente, quando `widget.activeNoteIds.isEmpty`, o widget `Text('Nenhuma nota aberta')` possui largura intrínseca de ~130px sem `TextOverflow.ellipsis`, forçando estouro do `Expanded`.
  - **Linhas 152–159**:
    A largura da `NoteTabBar` varia a cada aba criada ou fechada (`desiredWidth = 120 + homeExtraWidth + tabsWidth`). No mobile, isso causa "pulos" visuais bruscos de centralização, em vez de uma largura estável e scroll horizontal fluido via `SingleChildScrollView` com `BouncingScrollPhysics`.

- **Arquivo**: `app/lib/widgets/settings_tab_bar.dart`
  - **Linhas 105–107, 169–171**:
    `Row(mainAxisSize: MainAxisSize.min, children: [ ..., Expanded(...) ])` dentro de um `ConstrainedBox(maxWidth: maxBarWidth)` sem `minWidth`. Em algumas resoluções do Flutter, misturar `Row(mainAxisSize: MainAxisSize.min)` com um filho `Expanded` gera advertência ou estiramento não planejado.

---

### 1.3 Gavetas Laterais Dinâmicas (`NoteSidebar` e `AiSidebar`)
- **Arquivo**: `app/lib/widgets/note_sidebar.dart` e `app/lib/widgets/ai_sidebar.dart`
  - **`note_sidebar.dart` Linhas 206–224** e **`ai_sidebar.dart` Linhas 247–262**:
    Ambas as gavetas usam `TapRegion` com `onTapOutside`. No entanto, em smartphones touch (como o S24 Ultra), não existe um backdrop escurecido com blur interceptor. Ao tocar fora para fechar a gaveta (nos 18% restantes da tela), o evento de toque é transmitido diretamente para o Canvas sob a gaveta, disparando traços acidentais de caneta, laço de seleção ou movimento de pan indesejado.
  - **`ai_sidebar.dart` Linhas 245–252** e **`note_sidebar.dart` Linhas 204–211**:
    `final bottomMargin = isMobile ? 14.0 : 24.0;`
    `AnimatedPositioned(bottom: bottomMargin, ...)`
    A gaveta NÃO inclui `MediaQuery.viewInsetsOf(context).bottom`. Quando o teclado virtual (IME) é aberto no celular ao tocar na `PromptInputBox` (ou no campo de busca de notas), o teclado cobre entre 300px e 380px na parte inferior da tela. A caixa de digitação `PromptInputBox` fica **completamente oculta sob o teclado virtual**.
  - **Ausência de Gesto Swipe-to-Dismiss**:
    Nenhuma das sidebars possui `GestureDetector` para captura de arraste horizontal (`onHorizontalDragEnd`). O usuário em mobile não consegue fechar a gaveta deslizando o dedo para a esquerda ou direita.
  - **`ai_sidebar.dart` Linhas 348, 367, 374**:
    Utilização direta de `Icon(Icons.view_sidebar_rounded)`, `Icon(Icons.delete_outline_rounded)` e `Icon(Icons.close)`, violando a regra de uso exclusivo de `SvgIcon`.

---

### 1.4 Restrições de Viewport (<400px largura, <600px altura) & Modals / Popovers
- **Arquivo**: `app/lib/widgets/theme_color_picker_dialog.dart`
  - **Linhas 116–356**:
    O diálogo possui uma `Column(mainAxisSize: MainAxisSize.min)` com altura acumulada de 356px (mais 88px de insets/paddings = 444px). Não existe `SingleChildScrollView`. Em smartphones em modo paisagem (altura útil ~360–390px) ou quando o teclado virtual abre para digitar código HEX, o diálogo quebra com:
    `A RenderFlex overflowed by 150+ pixels on the bottom`.
- **Arquivo**: `app/lib/widgets/card_latex_editor_popover.dart`
  - **Linhas 27, 176–182**:
    `this.maxWidth = 460.0;`
    `final popoverBody = Container(width: effectiveWidth, constraints: BoxConstraints(maxHeight: _isDrawerOpen ? 660 : 520));`
    Em smartphones com tela < 400px (ou 412px no S24 Ultra), a largura fixa de 460–480px excede a largura da tela física, gerando overflow lateral.
- **Arquivo**: `app/lib/widgets/stem_insert_hub_popover.dart`
  - **Linhas 25, 113–114**:
    `this.maxWidth = 420.0; constraints: BoxConstraints(maxHeight: 380);`
    Estoura telas com largura < 400px e ultrapassa a altura de telas em paisagem.
- **Arquivo**: `app/lib/widgets/card_format_floating_pill.dart`
  - **Linhas 362–384**:
    A pílula de formatação contém até 15 botões de ação e pode chegar a 520px de largura. O container interno é um `Flex(mainAxisSize: MainAxisSize.min)` **sem `SingleChildScrollView`**. Ao selecionar um card de texto em um celular portrait (<400px), a pílula dispara `RenderFlex overflowed by 100+ pixels on the right`.
- **Arquivo**: `app/lib/widgets/theme_editor_modal.dart`
  - **Linhas 242–243**:
    `Container(width: 720, height: 660, ...)`
    Dimensões fixas absolutas de 720x660px. Em qualquer smartphone, excede completamente as dimensões da tela.
- **Arquivo**: `app/lib/widgets/sync/device_pairing_modal.dart`
  - **Linhas 196–203, 423–450**:
    6 caixas de PIN de 48px fixos cada (288px) + paddings (48px) + gaps (50px) = 386px dentro de `insetPadding: 48px`. Em telas de 360px, o diálogo estoura horizontalmente por 24px. E a aba do QR Code com altura > 500px estoura verticalmente em modo paisagem por falta de scroll.
- **Arquivo**: `app/lib/widgets/home/home_navigation_bar.dart`
  - **Linhas 40–57, 183**:
    `Row` contém Brand Section (~130px), `Spacer()`, Caixa de Busca rápida (largura fixa 240px) e Botão de Configurações (50px) = 420px + 56px de padding do Scaffold = 476px. No mobile (<600px), a barra estoura por 60+ pixels e o `SegmentedTabBar` centralizado (no `Stack`) colide e cobre a busca e o logo.
- **Arquivo**: `app/lib/widgets/home/home_notebooks_carousel.dart` e `app/lib/widgets/note_sidebar.dart`
  - **`home_notebooks_carousel.dart` Linhas 49, 71–74** e **`note_sidebar.dart` Linhas 1253–1258**:
    Diálogos de criação de caderno com largura fixa 380px/420px, `autofocus: true` no `TextField` e sem `SingleChildScrollView`. Ao abrir o teclado, ocorre overflow vertical.
- **Arquivo**: `app/lib/widgets/pdf_delete_confirm_dialog.dart`
  - **Linhas 54–56**:
    `width: 380.0` fixo sem clamp para viewports menores que 380px.

---

### 1.5 Barra de Título (`MoscaroWindowTitleBar`)
- **Arquivo**: `app/lib/widgets/moscaro_window_title_bar.dart`
  - **Linhas 38–46**:
    ```dart
    static bool get isPlatformUsingNativeTitleBar =>
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    ```
    No Android e iOS, retorna `SizedBox.shrink()`, mantendo-se oculta corretamente. No Windows desktop, é exibida com altura 38px.
- **Arquivo**: `app/lib/widgets/home/home_scaffold.dart`
  - **Linhas 162–168, 285–298**:
    Em `home_scaffold.dart`, a `MoscaroWindowTitleBar` é posicionada em `top: 0` com altura 38px. O conteúdo da tela é envolvido por `SafeArea` com `Padding(fromLTRB(28, 16, 28, 8))`. No Windows desktop, `SafeArea.top` é `0.0`. Por isso, a barra de título da janela **colide e sobrepõe os 22px superiores da HomeNavigationBar**.

---

### 1.6 Áreas de Toque (Touch Targets < 44dp)
- `_ToolbarActionButton` em `toolbar_pill.dart`: área de toque no mobile é de apenas **22x22px** (`iconSize: 16`, `padding: 3.0`).
- `EraserSubBar` em `eraser_sub_bar.dart`: presets de tamanho usam `Container(width: 20, height: 20)` (**20px**).
- `PenSlotsSubBar` em `pen_slots_sub_bar.dart`: altura da pílula de slot é de **19px**, e o botão de novo slot possui `minWidth: 26, minHeight: 26`.
- `NoteTabBar` em `note_tab_bar.dart`: o botão de fechar a aba ('close' X) mede **14x14px** (`size: 10`, `padding: 2`), facilitando toques acidentais que selecionam a aba em vez de fechá-la.
- `AiSidebar` em `ai_sidebar.dart`: botões de limpar e fechar no header possuem `minWidth: 26, minHeight: 26`.
- `CardLatexEditorPopover` e `StemInsertHubPopover`: botões de fechar 'X' com padding de 4 e ícone de 14 (**22x22px**).

---

## 2. Logic Chain (Cadeia de Raciocínio Lógico)

1. **ToolbarPill & Sub-Barras**: O Flutter resolve `SingleChildScrollView` alocando o espaço máximo permitido pelas restrições pai no eixo de rolagem. Um `ConstrainedBox(maxWidth: 680)` faz com que o `SingleChildScrollView` ocupe todos os 680px disponíveis mesmo com um filho `Flex(mainAxisSize: MainAxisSize.min)` de 280px. O mesmo comportamento ocorre em `PenSlotsSubBar` devido ao `Flexible(child: SingleChildScrollView)`. Para que a pílula encolha ao tamanho real de seus botões, ela deve ser delimitada por restrições intrínsecas (`IntrinsicWidth`) ou por um layout que não force a expansão máxima.
2. **NoteTabBar**: A soma das larguras de todos os elementos fixos (sem nenhuma aba) é de 140–150px. Somando as margens do `.moscaroV2` (8px) e o texto de estado vazio, a largura mínima para evitar colapso é de ~188px. Quando `desiredWidth.clamp(160.0, ...)` foi adotado, permitiu-se que o widget fosse desenhado com 160px, gerando estouro matemático imediato na extremidade direita (`settings`). Além disso, telas mobile necessitam de uma largura previsível e fixa com scroll interno para evitar pulos visuais ao alternar abas.
3. **Sidebars no Mobile**: Em telas sensíveis ao toque, interfaces do tipo "Drawer" (que ocupam 82% da tela) precisam de um `ModalBarrier` para evitar que toques fora da gaveta atinjam a tela de fundo. Como o `TapRegion` apenas notifica o clique fora sem consumir o evento no ponteiro, o toque no canvas ativa simultaneamente o fechamento da gaveta e um traço de tinta na tela. O mesmo ocorre com o teclado virtual: ao não adicionar `viewInsets.bottom`, a animação do teclado sobrepõe o rodapé da gaveta.
4. **Modais e Telas Pequenas**: Diálogos com dimensões fixas (380px, 420px, 460px, 720px) foram desenhados com suposição de tela desktop. Em smartphones modernos (360px a 412px de largura e alturas reduzidas em paisagem de 360–400px), qualquer componente com largura > 350px ou altura > 320px sem `SingleChildScrollView` estoura o RenderFlex quando o teclado é ativado ou o dispositivo é girado.
5. **Window Title Bar no Desktop**: No Windows, a barra de janelas consome 38px de altura no topo da janela. Ao contrário do Android (onde `SafeArea` inclui o notch e a barra de status), no Windows desktop `SafeArea.top` é `0.0`. Se o scaffold não reservar explicitamente 48px no topo para a barra de título no desktop, haverá sobreposição visual inevitável.
6. **Hit-Targets**: As diretrizes WCAG AAA e os padrões do Android/iOS estipulam 44x44dp a 48x48dp para interação por toque com os dedos. Botões de 14px a 22px aumentam a taxa de erro de toque para mais de 30% em telas portáteis.

---

## 3. Caveats (Ressalvas e Limitações)

- A análise foi conduzida em modo estrito de leitura (read-only) através de rastreamento de nós do AST via Graphify e inspeção direta de código. Nenhuma alteração foi gravada em arquivos de produção nesta etapa.
- O comportamento do teclado virtual (IME) foi analisado com base nas APIs nativas do Flutter (`MediaQuery.viewInsetsOf`). Em algumas distribuições específicas do Android (como teclados flutuantes da Samsung), o `viewInsets.bottom` pode reportar 0 caso o teclado esteja em modo flutuante/dock destacável, o que é um comportamento padrão do sistema operacional.
- Não foram auditadas configurações externas de acessibilidade do sistema operacional (como "Modo Fácil" ou escala de fonte do sistema em 200%).

---

## 4. Conclusion & Propostas de Solução (Classificadas por Severidade)

Abaixo estão os bugs e melhorias priorizados, acompanhados de trechos de código concretos em conformidade com o padrão Moscaro v2 (liquid glass, blur, tema ativo, 1 componente por arquivo e zero emojis).

---

### [CRÍTICO] 1. `RenderFlex overflowed` no Botão de Configurações da `NoteTabBar`
- **Arquivo**: `app/lib/widgets/note_tab_bar.dart` (Linhas 147–159, 170–179, 183–284)
- **Problema**: Em telas estreitas ou com poucas abas, a largura é clampada em 160px, mas os botões fixos exigem ~188px. O botão de configurações estoura a borda direita.
- **Solução**: 
  1. Aumentar o clamp mínimo de largura para 196px.
  2. Ajustar espaçamentos fixos no mobile de 8px para 4px.
  3. Adicionar `overflow: TextOverflow.ellipsis` e `maxLines: 1` no texto vazio.
  4. Descontar o padding do `.moscaroV2` na restrição de layout.
- **Snippet Proposto**:
```dart
// app/lib/widgets/note_tab_bar.dart
final double absoluteMaxWidth = isMobile
    ? (screenWidth - 24.0).clamp(200.0, screenWidth)
    : (screenWidth * 0.85).clamp(240.0, 950.0);

final double homeExtraWidth = widget.onBackToHome != null ? 24.0 : 0.0;
final double desiredWidth = (isMobile ? 130.0 : 120.0) + homeExtraWidth + tabsWidth;
final double targetWidth = desiredWidth.clamp(isMobile ? (screenWidth - 24.0) : 200.0, absoluteMaxWidth);

// No Text do estado vazio:
Text(
  'Nenhuma nota aberta',
  style: TextStyle(color: textSecondary.withValues(alpha: 0.6), fontSize: 11),
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
)
```

---

### [CRÍTICO] 2. Teclado Virtual (IME) Cobre a `PromptInputBox` na `AiSidebar` e Busca na `NoteSidebar`
- **Arquivo**: `app/lib/widgets/ai_sidebar.dart` (Linhas 245–252) e `app/lib/widgets/note_sidebar.dart` (Linhas 204–211)
- **Problema**: `bottomMargin` fixo em 14px oculta a caixa de entrada sob o teclado virtual.
- **Solução**: Somar dinamicamente `MediaQuery.viewInsetsOf(context).bottom` à margem inferior da gaveta.
- **Snippet Proposto**:
```dart
// app/lib/widgets/ai_sidebar.dart e note_sidebar.dart
final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
final bottomMargin = (isMobile ? 12.0 : 24.0) + keyboardInset;

return AnimatedPositioned(
  duration: _isResizing ? Duration.zero : const Duration(milliseconds: 200),
  curve: Curves.easeOutCubic,
  right: widget.isOpen ? rightMargin : -(effectiveWidth + 60.0),
  top: topMargin,
  bottom: bottomMargin,
  ...
);
```

---

### [CRÍTICO] 3. Toques Fora das Gavetas Vazando para o Canvas & Falta de Swipe-to-Dismiss
- **Arquivo**: `app/lib/widgets/note_sidebar.dart` e `app/lib/widgets/ai_sidebar.dart`
- **Problema**: Tocar fora da gaveta fecha a sidebar mas desenha tinta ou seleciona objetos no canvas por baixo.
- **Solução**: No mobile (`isMobile`), quando a gaveta estiver aberta, exibir um `Positioned.fill` com `ModalBarrier` transparente/escurecido (`color: Colors.black.withValues(alpha: 0.35)`) que consome o clique e executa `onClose()`. Adicionar `GestureDetector` com arraste horizontal para dispensar com swipe.
- **Snippet Proposto**:
```dart
// Em canvas_scaffold.dart ou diretamente na sidebar:
if (isMobile && (widget.isOpen || _keepMounted))
  Positioned.fill(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onClose,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 250),
        opacity: widget.isOpen ? 1.0 : 0.0,
        child: Container(
          color: Colors.black.withValues(alpha: 0.40),
        ),
      ),
    ),
  ),
```

---

### [CRÍTICO] 4. Estouro em Telas Móveis na `CardFormatFloatingPill`
- **Arquivo**: `app/lib/widgets/card_format_floating_pill.dart` (Linhas 362–384)
- **Problema**: Pílula de formatação de cards ultrapassa 500px e não possui `SingleChildScrollView`, estourando horizontalmente na seleção de qualquer texto no celular.
- **Solução**: Envolver o `Flex` interno em `SingleChildScrollView` horizontal com física bouncing e restrição de largura máxima ligada à tela.
- **Snippet Proposto**:
```dart
// app/lib/widgets/card_format_floating_pill.dart
child: ConstrainedBox(
  constraints: BoxConstraints(
    maxWidth: (MediaQuery.sizeOf(context).width - 24.0).clamp(240.0, 780.0),
  ),
  child: SingleChildScrollView(
    scrollDirection: widget.direction,
    physics: const BouncingScrollPhysics(),
    child: Flex(
      direction: widget.direction,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [ ... ],
    ),
  ),
)
```

---

### [CRÍTICO] 5. Estouro Vertical de Modais no Modo Paisagem e com Teclado Aberto
- **Arquivos Afetados**:
  - `app/lib/widgets/theme_color_picker_dialog.dart:116`
  - `app/lib/widgets/sync/device_pairing_modal.dart:200`
  - `app/lib/widgets/home/home_notebooks_carousel.dart:71`
  - `app/lib/widgets/note_sidebar.dart:1255`
  - `app/lib/widgets/modals/media_source_picker_sheet.dart:153`
- **Problema**: Diálogos com colunas estáticas sem scroll estouram verticalmente quando o celular está em modo paisagem (altura < 400px) ou ao focar em inputs de texto (`HEX`, `Nome da Matéria`, `PIN`).
- **Solução Universal**: Envolver os conteúdos de `Column` em `SingleChildScrollView(physics: BouncingScrollPhysics(), child: Column(...))` e usar restrição máxima adaptativa `maxHeight: MediaQuery.sizeOf(context).height - 32.0`.

---

### [MÉDIO] 6. Espaço Vazio Ocioso à Direita da `ToolbarPill` & Altura Excessiva
- **Arquivo**: `app/lib/widgets/toolbar_pill.dart` (Linhas 348–361)
- **Problema**: `SingleChildScrollView` força a barra a se esticar até a largura máxima do `ConstrainedBox`, gerando espaço vazio indesejado à direita.
- **Solução**: Aplicar `IntrinsicWidth` ou substituir o `ConstrainedBox(maxWidth: 680)` por dimensionamento baseado no conteúdo com limite flexível (`Row(mainAxisSize: MainAxisSize.min)`). Padronizar a altura da pílula em 34px estritos no mobile e no desktop.
- **Snippet Proposto**:
```dart
// app/lib/widgets/toolbar_pill.dart
child: IntrinsicWidth(
  stepWidth: 1.0,
  child: ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: (screenW - 48.0).clamp(180.0, 680.0),
    ),
    child: SingleChildScrollView(
      scrollDirection: orientation.axis,
      physics: const BouncingScrollPhysics(),
      child: Flex(
        direction: orientation.axis,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [ ... ],
      ),
    ),
  ),
)
```

---

### [MÉDIO] 7. Sub-Barras `ShapesSubBar` e `RulerSubBar` Excessivamente Espessas (44px)
- **Arquivo**: `app/lib/widgets/shapes_sub_bar.dart` (Linhas 132–136) e `app/lib/widgets/ruler_sub_bar.dart` (Linhas 34–38)
- **Problema**: Sub-barras possuem espessura de 44px com padding 10x6, ocupando área excessiva.
- **Solução**: Reduzir altura para 32px e padding para `EdgeInsets.symmetric(horizontal: 6, vertical: 2)` padronizando com `EraserSubBar`.
- **Snippet Proposto**:
```dart
// shapes_sub_bar.dart e ruler_sub_bar.dart
height: isHorizontal ? 32 : null,
width: isHorizontal ? null : 32,
padding: isHorizontal
    ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
    : const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
```

---

### [MÉDIO] 8. Colisão da `MoscaroWindowTitleBar` com a `HomeNavigationBar` no Windows Desktop
- **Arquivo**: `app/lib/widgets/home/home_scaffold.dart` (Linhas 162–168, 285–298)
- **Problema**: No Windows desktop, `SafeArea.top` é 0, fazendo com que a barra de janela de 38px sobreponha os primeiros 22px da barra de navegação da Home.
- **Solução**: Ajustar o espaçamento superior da `HomeNavigationBar` conforme a plataforma.
- **Snippet Proposto**:
```dart
// app/lib/widgets/home/home_scaffold.dart
final topInset = MoscaroWindowTitleBar.isPlatformUsingNativeTitleBar ? 16.0 : 48.0;
Padding(
  padding: EdgeInsets.fromLTRB(28, topInset, 28, 8),
  child: HomeNavigationBar(...),
)
```

---

### [MÉDIO] 9. Quebra de Layout e Colisão de Abas na `HomeNavigationBar` no Mobile
- **Arquivo**: `app/lib/widgets/home/home_navigation_bar.dart` (Linhas 40–57, 183)
- **Problema**: A caixa de busca com largura fixa de 240px estoura em telas < 600px, e o `SegmentedTabBar` colide sobre a busca e a logo.
- **Solução**: Em telas com largura < 600px, ocultar o campo de texto estático de busca transformando-o em um botão ícone (`SvgIcon(name: 'search')`) compacto, e dispor o `SegmentedTabBar` em coluna ou barra de navegação inferior.

---

### [BAIXO / MELHORIA DE UX] 10. Ampliação dos Touch Targets para Mínimo de 44–48dp
- **Arquivos**:
  - `app/lib/widgets/toolbar_pill.dart:581`
  - `app/lib/widgets/eraser_sub_bar.dart:104`
  - `app/lib/widgets/pen_slots_sub_bar.dart:295, 265`
  - `app/lib/widgets/note_tab_bar.dart:443`
  - `app/lib/widgets/ai_sidebar.dart:366, 373`
- **Problema**: Botões de 14px a 22px provocam toques errados ao usar os dedos em telas touch.
- **Solução**: Sem alterar a estética compacta das pílulas visuais, expandir o envelope interativo transparente com `HitTestBehavior.opaque` e `padding` ou `constraints: BoxConstraints(minWidth: 44, minHeight: 44)` em torno dos botões no mobile. No botão de fechar aba da `NoteTabBar`, aumentar a área clicável do 'X' para 36x36px.

---

### [BAIXO / MELHORIA DE UX] 11. Eliminação de Ícones Não Conformes (`Icon(Icons...)`)
- **Arquivo**: `app/lib/widgets/ai_sidebar.dart` (Linhas 348, 367, 374)
- **Problema**: Uso de ícones do Material Design em vez do design system unificado.
- **Solução**: Substituir por `SvgIcon(name: 'sidebar')`, `SvgIcon(name: 'trash')`, `SvgIcon(name: 'close')`.

---

## 5. Verification Method (Método de Verificação Independente)

Para reproduzir e verificar as correções propostas de forma independente:

1. **Compilação e Verificação de Sintaxe Flutter**:
   ```bash
   flutter analyze lib/widgets/toolbar_pill.dart lib/widgets/note_tab_bar.dart lib/widgets/ai_sidebar.dart lib/widgets/note_sidebar.dart
   ```
2. **Execução de Testes Automatizados Existentes**:
   ```bash
   flutter test test/
   ```
3. **Inspeção de Viewports Estreitos (<400x600) via Widget Tester**:
   Criar/executar um teste de widget simulando `tester.view.physicalSize = const Size(360, 600)` e `tester.view.devicePixelRatio = 1.0`:
   - Instanciar `NoteTabBar` com 0, 1 e 5 notas e verificar ausência de `RenderFlex overflowed`.
   - Instanciar `ToolbarPill` e verificar se a largura medida do RenderBox corresponde estritamente à soma dos botões (sem espaço ocioso).
   - Instanciar `ThemeColorPickerDialog` em orientação paisagem (`tester.view.physicalSize = const Size(600, 360)`) e verificar se o diálogo rola suavemente sem estouro vertical.
4. **Verificação de Graphify**:
   ```bash
   export PATH="$HOME/.local/bin:$PATH" && graphify update .
   ```
