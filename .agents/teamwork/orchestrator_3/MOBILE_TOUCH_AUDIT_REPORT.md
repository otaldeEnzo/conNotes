# Relatório Consolidado de Auditoria: Touch, Mobile e Telas Reduzidas (conNotes)

**Data de Conclusão**: 2026-11-09  
**Orquestrador**: Project Orchestrator (`orchestrator_3`)  
**Equipe de Investigação**: 
- `explorer_touch_gestures` (Especialista em Gestos Touch, Stylus, Rejeição de Palma e Matemática de Zoom)
- `explorer_touch_ui` (Especialista em Responsividade, Layouts Compactos <400x600px e Prevenção de Overflows)
- `explorer_touch_system_perf` (Especialista em Insets de Sistema, Teclado Virtual IME, Câmera/Mídia, Wakelock e Performance)  
**Alvo**: conNotes (Flutter + Rust/Wgpu Canvas Híbrido STEM)  
**Dispositivos de Referência**: Samsung Galaxy S24 Ultra (Android 14+, One UI, tela QHD+ 3120x1440, S-Pen Stylus), Tablets Android, iPads, Windows Desktop e Telas com Viewports Reduzidos (<400px largura, <600px altura) em orientações Retrato e Paisagem.

---

## 1. Sumário Executivo

A auditoria integrada da base de código do conNotes identificou um total de **26 vulnerabilidades, defeitos e oportunidades de melhoria** distribuídos entre a camada de gestos, a interface de usuário adaptativa, a integração com o sistema operacional e a arquitetura de desempenho gráfico.

### Métricas de Severidade
- **Crítico (Critical)**: **10 problemas**. Defeitos que causam travamento de estado de gestos, congelamento da Thread Principal (UI Freeze), sobreposição total de campos de entrada pelo teclado virtual (IME), colisões diretas com a barra de navegação do Android, quebras matemáticas no zoom e estouros de layout (`RenderFlex overflowed`) em componentes essenciais.
- **Médio (Medium)**: **10 problemas**. Defeitos de ergonomia, áreas fantasmas de colisão, excesso de espessura em barras flutuantes, colisões de títulos no desktop Windows, conflito entre rolagem e arraste, vazamentos de memória de textura GPU e consumo de bateria em repouso.
- **Baixo / Melhoria de UX & Regras (Low/UX)**: **6 problemas**. Áreas de clique (hit-targets) abaixo do padrão ergonômico de 44–48dp, perda de microdetalhes em escrita matemática rápida, ausência de chave de configuração para o wakelock, presença de emojis em telemetria e violações de modularidade (arquivos monolíticos).

---

## 2. Matriz Resumida de Vulnerabilidades e Defeitos

| ID | Categoria | Severidade | Arquivo(s) e Linhas | Descrição Resumida |
|---|---|---|---|---|
| **C-01** | Gestos / Touch | **Crítico** | `canvas_input_router.dart:1222–1271` | Vazamento de estado `_isActionExecuting` no `onPointerUp` em multi-touch trava o canvas em modo Pan perpétuo. |
| **C-02** | Gestos / Stylus | **Crítico** | `canvas_input_router.dart:270–305, 545–565, 673–689` | Falta de isolamento estrito entre S-Pen e palma: mão apoiada na tela move o canvas, abre menu de contexto ou cancela o traço ativo. |
| **C-03** | Matemática / Zoom | **Crítico** | `pan_zoom_input_handler.dart:55–72`, `canvas_input_router.dart:965–980` | Decaimento geométrico violento ($0.12^N$) no rubberband e estagnação em micropassos (<0.4px) provocam tremores e saltos no pinch-to-zoom. |
| **C-04** | UI / Layout | **Crítico** | `note_tab_bar.dart:147–159, 170–179, 183–284` | `RenderFlex overflowed` no botão de configurações (`settings`) da `NoteTabBar` em telas estreitas (<380px) por clamp rígido em 160px. |
| **C-05** | IME / Teclado | **Crítico** | `ai_sidebar.dart:245–253, 490–503`, `note_sidebar.dart:204–211` | Abertura do teclado virtual (IME) no celular cobre 100% da caixa de entrada `PromptInputBox` e campo de busca por margem estática de 14px. |
| **C-06** | UI / Interação | **Crítico** | `note_sidebar.dart:206–224`, `ai_sidebar.dart:247–262` | Toques fora das gavetas no mobile vazam para o canvas desenhando tinta acidentalmente; ausência de gesto swipe-to-dismiss. |
| **C-07** | UI / Layout | **Crítico** | `card_format_floating_pill.dart:362–384` | Pílula de formatação com 15 botões excede 500px sem scroll horizontal, estourando a tela no mobile portrait na seleção de texto. |
| **C-08** | UI / Modais | **Crítico** | `theme_color_picker_dialog.dart:116`, `device_pairing_modal.dart:200`, `home_notebooks_carousel.dart:71` | Modais com colunas verticais sem scroll estouram a tela (`RenderFlex overflowed`) em modo paisagem (<400px altura) e com teclado ativo. |
| **C-09** | Sistema / Insets | **Crítico** | `floating_bars_spatial_coordinator.dart:57–60`, `movable_toolbar_container.dart:136–177` | `bottomSafeInset` estático em 16.0 colide diretamente com a barra de navegação de 3 botões (48dp) e pílula de gestos do Android. |
| **C-10** | Câmera / Mídia | **Crítico** | `prompt_input_box.dart:205–223` | `base64Encode` de imagens de alta resolução (12-50MP do S24 Ultra) na UI Thread sem compressão paralisa o app e arrisca Crash OOM. |
| **M-01** | Gestos / Rolagem | **Médio** | `note_sidebar.dart:688–720` | Delay de arraste muito curto (280ms) intercepta a rolagem vertical de notas, confundindo rolagem casual com drag & drop. |
| **M-02** | UI / Espacial | **Médio** | `floating_bars_spatial_coordinator.dart:935–946` | Retângulo fantasma residual de 148x46px do botão de zoom removido desvia indevidamente barras contextuais no canto inferior direito. |
| **M-03** | UI / Toolbar | **Médio** | `toolbar_pill.dart:348–361` | Espaço vazio ocioso à direita dos botões da `ToolbarPill` causado por `SingleChildScrollView` dentro de `ConstrainedBox(maxWidth: 680)`. |
| **M-04** | UI / Espessura | **Médio** | `shapes_sub_bar.dart:132–136`, `ruler_sub_bar.dart:34–38` | Sub-barras com espessura fixa de 44px ocupam área excessiva em telas compactas e modo paisagem (meta é 30–32px). |
| **M-05** | UI / Desktop | **Médio** | `home_scaffold.dart:162–168, 285–298` | Barra de título (`MoscaroWindowTitleBar` de 38px) colide e sobrepõe a `HomeNavigationBar` no Windows Desktop por `SafeArea.top == 0`. |
| **M-06** | Sistema / Cutouts | **Médio** | `canvas_scaffold.dart:2801–2802`, `note_sidebar.dart:198–205`, `ai_sidebar.dart:238–246` | Margens laterais estáticas (12-16px) fazem toolbar e sidebars colidirem com o punch-hole da câmera frontal no Galaxy S24 Ultra em paisagem. |
| **M-07** | IME / Scaffold | **Médio** | `canvas_scaffold.dart:1990` | Falta de `resizeToAvoidBottomInset: false` no `Scaffold` reduz bruscamente a altura do canvas quando o teclado abre, gerando conflito com o pan shift. |
| **M-08** | UI / Espacial | **Médio** | `floating_bars_spatial_coordinator.dart:126–137` | Barras contextuais horizontais (`pdf_card` 540dp, `card_format` 460dp) excedem a largura utilizável de celulares em modo retrato (384-411dp). |
| **M-09** | Performance | **Médio** | `canvas_layers.dart:366–370`, `home_devices_card.dart:25–33` | Cache de texturas GPU com 128 texturas (512MB VRAM) sobrecarrega celulares Android; loop de animação contínuo em repouso gasta bateria. |
| **M-10** | UI / Navegação | **Médio** | `home_navigation_bar.dart:40–57, 183` | Caixa de busca com largura fixa de 240px estoura em telas < 600px e o `SegmentedTabBar` colide sobre a busca e a logomarca. |
| **L-01** | Ergonomia / Touch | **Baixo/UX** | Múltiplos (`toolbar_pill.dart:581`, `eraser_sub_bar.dart:104`, etc.) | Touch targets inferiores a 44dp (14px a 22px) em botões de ação e fechar abas provocam toques acidentais com os dedos. |
| **L-02** | Gestos / Precisão | **Baixo/UX** | `ink_input_handler.dart:363, 379` | Suavização limitada a alpha 0.85 produz defasagem da caneta em 120Hz/240Hz; descarte rígido de 1.8px apaga microvértices STEM. |
| **L-03** | Sistema / Bateria | **Baixo/UX** | `settings_page_view.dart`, `settings_models.dart:279` | Falta de interruptor (Switch) na tela de Configurações para o usuário desativar o Wakelock nativo (`FLAG_KEEP_SCREEN_ON`) e poupar bateria. |
| **L-04** | Regras / Ícones | **Baixo/Regra** | `ai_sidebar.dart:348, 367, 374` | Uso de `Icon(Icons...)` do Material Icons em vez de `SvgIcon`, violando a regra de ícones vetoriais exclusivos do projeto. |
| **L-05** | Regras / Emojis | **Baixo/Regra** | `dev_hub_server.dart:338, 340, 351, 362, 589–650, 835` | 13 caracteres emojis encontrados no código HTML/Markdown do servidor DevHub, violando a regra estrita de ZERO EMOJIS. |
| **L-06** | Arquitetura | **Baixo/Regra** | `canvas_layers.dart` (1.232L, 9 classes), `canvas_scaffold.dart` (4.558L) | Violação da diretriz de 1 componente por arquivo em módulos centrais de renderização. |

---

## 3. Análise Técnica Aprofundada dos Defeitos

### Parte I: Defeitos Críticos (Critical)

#### C-01: Vazamento de Estado em `onPointerUp` no Multi-Touch
- **Arquivo**: `app/lib/widgets/canvas_input_router.dart:1222–1271`
- **Mecanismo da Falha**: Quando o usuário toca dois dedos para pan/zoom, o primeiro dedo ativa `_isActionExecuting = true; _currentActiveAction = StylusBarrelAction.pan;`. No levantamento do primeiro dedo, `wasMultiTouch == true`, disparando um `return` imediato. Quando o segundo dedo levanta, `_activeTouchPointers.isEmpty` é alcançado, porém a função novamente retorna antes de alcançar o reset nas linhas 1285–1300.
- **Impacto no Usuário**: O roteador de entrada fica travado indefinidamente no estado `_isActionExecuting = true`. Toques subsequentes com um dedo para selecionar ferramentas, tocar na toolbar ou acionar menus são ignorados ou tratados como continuação de pan.
- **Correção Recomendada**: Inserir a limpeza atômica de `_currentActiveAction` e `_isActionExecuting` dentro do bloco `if (_activeTouchPointers.isEmpty)`.

#### C-02: Conflito de Palma vs. Caneta: Movimento Involuntário e Cancelamento de Traço
- **Arquivo**: `app/lib/widgets/canvas_input_router.dart:270–305, 545–565, 673–689`
- **Mecanismo da Falha**: Ao apoiar a lateral da mão antes de tocar o S-Pen no vidro (ou após pausa >800ms), o raio inicial do toque (14–22px) é menor que os limiares de `_isPalmContact` (26px), sendo interpretado como dedo único. Isso ativa o modo Pan e agenda o temporizador de Long-Press (460ms). Quando a S-Pen inicia a escrita:
  1. Qualquer microdeslocamento da palma chama `handlePanDelta`, sacudindo a tela sob a caneta.
  2. Se a mão repousar por 460ms, o menu de contexto abre sobre a escrita.
  3. Se um segundo ponto da palma encostar, `_activeTouchPointers.length >= 2` é acionado e executa `_inkHandler.cancelActiveStroke()`, apagando o traço da S-Pen.
- **Impacto no Usuário**: Experiência frustrante ao escrever no Galaxy S24 Ultra ou tablet, com traços sendo apagados misteriosamente e a tela saltando durante a escrita.
- **Correção Recomendada**: Implementar a **Regra 0 de Prioridade da Caneta**: se `_inkHandler.isDrawing` estiver ativo ou a caneta foi detectada na sessão, rejeitar categoricamente qualquer toque capacitivo simultâneo como palma e cancelar o temporizador de Long-Press imediatamente.

#### C-03: Decaimento Geométrico ($0.12^N$) e Estagnação no Pinch-to-Zoom
- **Arquivo**: `app/lib/handlers/pan_zoom_input_handler.dart:55–72`, `app/lib/widgets/canvas_input_router.dart:965–980`
- **Mecanismo da Falha**: Em `pan_zoom_input_handler.dart`, ao ultrapassar a borda (0,0), o cálculo executa `newX = newX * 0.12`. Como `newX` é reatribuído a cada frame de animação (120Hz), o deslocamento sofre decaimento exponencial ($0.12^N$), colapsando para zero em frações de segundo. Além disso, o deadband fixo em `0.4px` no `canvas_input_router.dart` descarta microdeslocamentos contínuos de dois dedos sem acumulador, congelando o zoom em movimentos lentos.
- **Impacto no Usuário**: Tremor brusco nas bordas do canvas e incapacidade de realizar zoom fino milimétrico.
- **Correção Recomendada**: Substituir a multiplicação por uma função assintótica logarítmica suave (`30.0 * math.log(1.0 + newX / 30.0)`) e aplicar filtro EMA contínuo no centróide.

#### C-04: `RenderFlex overflowed` no Botão de Configurações da `NoteTabBar`
- **Arquivo**: `app/lib/widgets/note_tab_bar.dart:147–159, 170–179, 183–284`
- **Mecanismo da Falha**: A largura calculada possui clamp inferior em `160.0px`. No entanto, os itens estruturais mínimos da barra (Home, Menu Notas, divisores, botão Nova Nota e Configurações) mais o padding interno do design system exigem **188px**. Em telas de smartphones estreitos (<380px) ou quando não há abas abertas, o widget lança:
  `A RenderFlex overflowed by 28.0 pixels on the right` sobre o botão de configurações.
- **Impacto no Usuário**: Botão de configurações cortado ou inacessível; tarja zebrada amarela e preta de erro do Flutter visível no topo da tela.
- **Correção Recomendada**: Elevar o clamp mínimo para 196px, reduzir espaçamentos no mobile de 8px para 4px e adicionar `TextOverflow.ellipsis` no rótulo de notas vazias.

#### C-05: Teclado Virtual (IME) Cobre a Entrada de Texto na `AiSidebar`
- **Arquivo**: `app/lib/widgets/ai_sidebar.dart:245–253, 490–503`, `app/lib/widgets/note_sidebar.dart:204–211`
- **Mecanismo da Falha**: A gaveta utiliza `AnimatedPositioned(bottom: 14.0)` sem somar `MediaQuery.viewInsetsOf(context).bottom`. Ao tocar na caixa de texto `PromptInputBox`, o teclado sobe 300px, cobrindo totalmente o campo de digitação. O usuário digita às cegas sem ver o que está escrevendo.
- **Impacto no Usuário**: Impossibilidade prática de interagir com o assistente de IA em smartphones em modo retrato e paisagem.
- **Correção Recomendada**: Somar dinamicamente `MediaQuery.viewInsetsOf(context).bottom` à margem inferior da gaveta.

#### C-06: Vazamento de Toques Fora das Gavetas para o Canvas
- **Arquivo**: `app/lib/widgets/note_sidebar.dart:206–224`, `app/lib/widgets/ai_sidebar.dart:247–262`
- **Mecanismo da Falha**: As sidebars utilizam `TapRegion(onTapOutside: ...)` que detecta o clique fora mas não consome o evento de ponteiro na árvore de renderização. O toque nos 18% restantes da tela fecha a gaveta, mas simultaneamente passa para o canvas, gerando riscos de caneta indesejados ou seleções acidentais.
- **Impacto no Usuário**: Desenhos e marcas acidentais no caderno toda vez que o usuário fecha uma barra lateral tocando fora.
- **Correção Recomendada**: No mobile, exibir um `Positioned.fill` com `ModalBarrier` escurecido e translúcido (`color: Colors.black.withValues(alpha: 0.40)`) que consome o toque e fecha a gaveta de forma limpa, além de suportar arraste horizontal (swipe-to-dismiss).

#### C-07: Estouro Horizontal na Pílula de Formatação (`CardFormatFloatingPill`)
- **Arquivo**: `app/lib/widgets/card_format_floating_pill.dart:362–384`
- **Mecanismo da Falha**: Ao selecionar um card de texto/fórmula, a pílula de formatação renderiza até 15 botões totalizando mais de 500px em um `Flex(direction: Axis.horizontal)` sem `SingleChildScrollView`. Em smartphones com largura de 360–412px, ocorre estouro horizontal (`RenderFlex overflowed by 100+ pixels on the right`).
- **Impacto no Usuário**: Ferramentas de negrito, itálico, alinhamento e cores cortadas da tela.
- **Correção Recomendada**: Envolver o conteúdo interno em `SingleChildScrollView` horizontal com física bouncing e restrição vinculada a `MediaQuery.sizeOf(context).width - 24.0`.

#### C-08: Estouro Vertical de Modais em Modo Paisagem e com Teclado Ativo
- **Arquivos**: `app/lib/widgets/theme_color_picker_dialog.dart:116`, `app/lib/widgets/sync/device_pairing_modal.dart:200`, `app/lib/widgets/home/home_notebooks_carousel.dart:71`, `app/lib/widgets/note_sidebar.dart:1255`, `app/lib/widgets/modals/media_source_picker_sheet.dart:153`
- **Mecanismo da Falha**: Diálogos com colunas fixas superiores a 350px de altura sem rolagem estouram quando a tela é girada para paisagem (altura útil de 360–390px) ou quando o teclado virtual é ativado para preencher campos de texto (código HEX, PIN de pareamento, título de matéria).
- **Impacto no Usuário**: Diálogos inutilizáveis em modo paisagem, botões de confirmação e cancelamento empurrados para fora da tela.
- **Correção Recomendada**: Adicionar `SingleChildScrollView(physics: BouncingScrollPhysics())` em todos os corpos de diálogo e limitar a altura máxima com `constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height - 32.0)`.

#### C-09: Colisão de Barra Docked com a Barra de Navegação do Android
- **Arquivo**: `app/lib/controllers/floating_bars_spatial_coordinator.dart:57–60`, `app/lib/widgets/movable_toolbar_container.dart:136–177`
- **Mecanismo da Falha**: O cálculo de ancoragem inferior utiliza `bottomSafeInset = 16.0` fixo. No Android com barra de navegação tradicional de 3 botões (48dp) ou navegação por gestos (24–34dp), a Toolbar principal e as sub-barras ancoradas na base são desenhadas diretamente sobre os botões do sistema operacional.
- **Impacto no Usuário**: Toques nas ferramentas inferiores acionam involuntariamente os botões Voltar e Home do Android.
- **Correção Recomendada**: Tornar o recuo inferior dinâmico: `math.max(16.0, MediaQuery.paddingOf(context).bottom + 8.0)`.

#### C-10: Ingestão de Câmera sem Compressão Paralisa a UI Thread
- **Arquivo**: `app/lib/widgets/prompt_input_box.dart:205–223`
- **Mecanismo da Falha**: Fotos capturadas pela câmera do S24 Ultra (5MB a 25MB) são lidas e convertidas para base64 diretamente na thread de interface do Flutter (`base64Encode(bytes)`) sem invocar o `MediaCompressionService`.
- **Impacto no Usuário**: Congelamento da interface por 1 a 2 segundos, risco imediato de crash por esgotamento de memória (OOM) e timeouts no envio para as APIs de IA.
- **Correção Recomendada**: Processar os bytes via `MediaCompressionService.compressImageBytes` em Isolate de segundo plano com micro-indicador pulsante (`CanvasMediaLoadingPulse`).

---

### Parte II: Defeitos e Inconsistências Médias (Medium)

#### M-01: Conflito de Arraste vs. Rolagem na Lista de Notas
- **Arquivo**: `app/lib/widgets/note_sidebar.dart:688–720`
- **Problema**: `LongPressDraggable` configurado com delay de apenas `280ms`. Ao tentar rolar a lista de notas com o polegar, uma hesitação casual de 280ms ativa o modo de reordenação, cancelando a rolagem do `ListView`.
- **Solução**: Ajustar o atraso para `450ms` em dispositivos touch mobile.

#### M-02: Caixa Fantasma de Zoom no Coordenador Espacial
- **Arquivo**: `app/lib/controllers/floating_bars_spatial_coordinator.dart:935–946`
- **Problema**: O `ZoomHudPill` foi removido do canvas, mas o coordenador espacial ainda reserva uma caixa rígida fantasma de 148x46px no canto inferior direito, desviando barras de cards e seleção sem motivo.
- **Solução**: Remover o bloco de anticolisão contra `zoomHudRect` e introduzir toast efêmero `EphemeralZoomToast`.

#### M-03: Espaço Ocioso à Direita da `ToolbarPill`
- **Arquivo**: `app/lib/widgets/toolbar_pill.dart:348–361`
- **Problema**: `SingleChildScrollView` dentro de `ConstrainedBox(maxWidth: 680)` força a pílula a esticar até a largura máxima em vez de se ajustar ao tamanho dos botões.
- **Solução**: Aplicar `IntrinsicWidth` ou encapsular em `Flex(mainAxisSize: MainAxisSize.min)` sem expansão máxima forçada.

#### M-04: Sub-Barras `ShapesSubBar` e `RulerSubBar` Excessivamente Espessas (44px)
- **Arquivo**: `app/lib/widgets/shapes_sub_bar.dart:132–136`, `app/lib/widgets/ruler_sub_bar.dart:34–38`
- **Problema**: Sub-barras possuem altura fixa de 44px e ocupam metade da tela em modo paisagem no smartphone.
- **Solução**: Reduzir altura para 32px e padding para `EdgeInsets.symmetric(horizontal: 6, vertical: 2)` padronizando com `EraserSubBar`.

#### M-05: Colisão da Barra de Título no Windows Desktop
- **Arquivo**: `app/lib/widgets/home/home_scaffold.dart:162–168, 285–298`
- **Problema**: No Windows desktop, `SafeArea.top` é 0. A barra de janelas de 38px sobrepõe os 22px superiores da `HomeNavigationBar`.
- **Solução**: Adicionar padding superior de 48px no desktop quando a barra customizada estiver visível.

#### M-06: Colisão com Punch-Hole da Câmera em Paisagem
- **Arquivo**: `app/lib/widgets/canvas_scaffold.dart:2801–2802`, `note_sidebar.dart:198–205`, `ai_sidebar.dart:238–246`
- **Problema**: Margens laterais fixas em 12-16px fazem toolbar e sidebars colidirem com o furo da câmera frontal do S24 Ultra ao girar para paisagem.
- **Solução**: Somar `MediaQuery.paddingOf(context).left` e `right` aos recuos laterais.

#### M-07: Ausência de `resizeToAvoidBottomInset: false` no Canvas Scaffold
- **Arquivo**: `app/lib/widgets/canvas_scaffold.dart:1990`
- **Problema**: O Scaffold reduz bruscamente a viewport do canvas infinito quando o teclado abre, conflitando com a rolagem suave customizada.
- **Solução**: Definir `resizeToAvoidBottomInset: false`.

#### M-08: Estouro de Largura de Barras Contextuais em Celulares Portrait
- **Arquivo**: `app/lib/controllers/floating_bars_spatial_coordinator.dart:126–137`
- **Problema**: Barras como `pdf_card` (540dp) e `card_format` (460dp) excedem a largura de 411dp do S24 Ultra em modo retrato.
- **Solução**: Alternar automaticamente para orientação vertical quando `viewportSize.width < 500`.

#### M-09: Limite Excessivo de Texturas de GPU em Dispositivos Móveis
- **Arquivo**: `app/lib/widgets/canvas_layers.dart:366–370`, `app/lib/widgets/home/home_devices_card.dart:25–33`
- **Problema**: `_maxGpuTextures = 128` consome 512MB de VRAM, elevando o risco de encerramento pelo OOM Killer do Android; animações em repouso drenam bateria.
- **Solução**: Limitar a 32 texturas no mobile (128MB VRAM) e pausar animações quando a tela estiver estática.

#### M-10: Quebra de Layout na `HomeNavigationBar` no Mobile
- **Arquivo**: `app/lib/widgets/home/home_navigation_bar.dart:40–57, 183`
- **Problema**: Caixa de busca de 240px estoura em telas estreitas e o `SegmentedTabBar` colide com o logotipo.
- **Solução**: Converter a busca em botão ícone compacto em telas < 600px.

---

### Parte III: Baixo / Melhorias de UX e Conformidade de Regras (Low / UX)

#### L-01: Touch Targets < 44dp
- **Arquivos**: `toolbar_pill.dart:581` (22x22px), `eraser_sub_bar.dart:104` (20px), `pen_slots_sub_bar.dart:265` (19px), `note_tab_bar.dart:443` (botão de fechar aba 14x14px).
- **Problema**: Dificuldade de acionamento com o dedo, provocando erros de toque frequentes.
- **Solução**: Expandir o envelope interativo transparente com `HitTestBehavior.opaque` para no mínimo 44x44dp sem alterar a estética visual compacta.

#### L-02: Latência de Caneta e Descarte Rígido de Microvértices STEM
- **Arquivo**: `app/lib/handlers/ink_input_handler.dart:363, 379`
- **Problema**: Alpha máximo de 0.85 produz defasagem visual em telas de 120Hz/240Hz, e o descarte com `distSq < 1.8` elimina pontos finos em equações ($x_1$, pontos, acentos).
- **Solução**: Elevar alpha para até 1.0 em canetas técnicas e calibrar o descarte adaptativo para `distSq < 0.9`.

#### L-03: Falta de Interruptor para Wakelock nas Configurações
- **Arquivo**: `app/lib/widgets/settings_page_view.dart`, `app/lib/widgets/settings_models.dart:279`
- **Problema**: O serviço nativo mantém a tela sempre acesa sem opção para o usuário desativar e economizar bateria.
- **Solução**: Adicionar um `Switch` Moscaro v2 nas Configurações ("Manter Tela Acesa durante anotações").

#### L-04: Eliminação de Ícones Não Conformes (`Icon(Icons...)`)
- **Arquivo**: `app/lib/widgets/ai_sidebar.dart:348, 367, 374`
- **Problema**: Uso de ícones do Material Design em desacordo com as regras de design do projeto.
- **Solução**: Substituir por `SvgIcon(name: 'sidebar')`, `SvgIcon(name: 'trash')`, `SvgIcon(name: 'close')`.

#### L-05: Emojis no Servidor DevHub
- **Arquivo**: `app/lib/dev_hub/dev_hub_server.dart:338, 340, 351, 362, 589–650, 835`
- **Problema**: 13 emojis em strings HTML/Markdown geradas pelo servidor DevHub.
- **Solução**: Substituir todos os emojis por rótulos textuais limpos ou SVGs embutidos.

#### L-06: Modularidade (1 Componente por Arquivo)
- **Arquivo**: `app/lib/widgets/canvas_layers.dart` (9 classes públicas em 1.232 linhas), `canvas_scaffold.dart` (4.558 linhas).
- **Problema**: Arquivos com múltiplas responsabilidades violando a regra de modularidade estrita.
- **Solução**: Extrair renderizadores e painters para arquivos individuais dedicados.

---

## 4. Roteiro Priorizado de Implementação (Roadmap)

Recomenda-se a execução do plano corretivo em 4 fases sequenciais bem delimitadas:

```
┌────────────────────────────────────────────────────────────────────────┐
│ Fase 1: Hardening de Gestos & Stylus (C-01, C-02, C-03, M-01, L-02)    │
│ → Reset atômico do Multi-Touch, Regra 0 de Palma, Zoom Invariante       │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
┌───────────────────────────────────▼────────────────────────────────────┐
│ Fase 2: Insets de Sistema, IME & Teclado (C-05, C-09, M-06, M-07)      │
│ → Área segura Android (3 botões/gestos), elevação dinâmica de sidebars │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
┌───────────────────────────────────▼────────────────────────────────────┐
│ Fase 3: Layouts, Overflows & Sub-Barras (C-04, C-06, C-07, C-08, M-03) │
│ → NoteTabBar 196px clamp, CardFormat scroll, ToolbarPill IntrinsicW    │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
┌───────────────────────────────────▼────────────────────────────────────┐
│ Fase 4: Mídia, Wakelock, Performance & Regras (C-10, M-05, M-09, L-03) │
│ → Isolate de câmera, Switch de Wakelock, 32 texturas GPU, Zero Emojis  │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 5. Protocolo de Verificação Independente

Para validação completa de todas as correções:
1. **Motor Rust & FFI Core**: Executar `cd connotes_core && cargo test` (28 testes aprovados).
2. **Análise Estática Flutter**: Executar `flutter analyze` em todos os widgets modificados.
3. **Simulação de Viewport Touch no WidgetTester**:
   - Teste de `NoteTabBar` em 360x600 sem overflow.
   - Teste de `ToolbarPill` com `MainAxisSize.min` estrito sem espaço ocioso.
   - Teste de `AiSidebar` com `viewInsets.bottom = 300` confirmando que a caixa de prompt permanece visível.
4. **Sincronização Graphify**: Executar `export PATH="$HOME/.local/bin:$PATH" && graphify update .`.
