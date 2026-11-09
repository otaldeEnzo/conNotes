# Plano de Orquestração - Implementação Mobile & Touch Fixes (conNotes)

## Visão Geral
Execução das 4 fases sequenciais detalhadas no plano mestre (`fase6_implementacao_fixes_mobile_touch.md`) e relatório de auditoria (`MOBILE_TOUCH_AUDIT_REPORT.md`).

## Estrutura das Fases

### Fase 1: Hardening de Gestos & Stylus
- **Itens**:
  - C-01: Disputa de Gestos na Criação de Elementos (Canvas tap vs drag)
  - C-02: Palm Rejection & Filtragem de Eventos Stylus/Touch (PointerDeviceKind)
  - C-03: Tap Target Size e Área Tátil Mínima nos Elementos (48x48 dp touch target)
  - M-01: Inércia / Kinetic Panning ausente no Infinite Canvas
  - L-02: Zoom via Pinch sem feedback visual de porcentagem
- **Arquivos-chave**:
  - `lib/features/canvas/presentation/widgets/infinite_canvas.dart`
  - `lib/features/canvas/presentation/widgets/canvas_element_widget.dart`
  - `lib/features/canvas/presentation/widgets/canvas_floating_action_bar.dart` ou widgets de hud/overlay
- **Critérios de Validação**:
  - Gestos de stylus não geram elementos acidentais com a palma.
  - Alvos de toque de redimensionamento e seleção possuem área touch expandida.
  - Drag e pan funcionam suavemente sem conflitar com seleção.
  - `flutter test` passa e `dart analyze` sem novos warnings.
  - `graphify update .` executado.

### Fase 2: Insets de Sistema, IME & Teclado Virtual
- **Itens**:
  - C-05: Floating Bars e Bottom Sheet sobrepostos pelo Teclado Virtual / IME
  - C-09: Safe Area / Edge-to-Edge e Insets de Navegação (gesto de voltar e home bar)
  - M-06: Focus / Desfoque de Text Note no Canvas em Mobile
  - M-07: Comportamento de Hardware Back Button no Android
- **Arquivos-chave**:
  - `lib/features/canvas/presentation/widgets/canvas_bottom_sheet.dart`
  - `lib/features/canvas/presentation/widgets/canvas_floating_action_bar.dart`
  - `lib/features/canvas/presentation/widgets/infinite_canvas.dart`
  - `lib/features/canvas/presentation/pages/canvas_page.dart`

### Fase 3: Layouts, Overflows & Sub-Barras
- **Itens**:
  - C-04: Overflows em Telas Menores na Barra Superior e Sub-Barras de Ferramentas
  - C-06: Dialogs e Modais Desktop-Centric quebram em Mobile
  - C-07: Canvas Bottom Sheet corta itens ou não rola em telas pequenas
  - C-08: Gestos de Arrastar/Soltar da Sidebar / Shelf para o Canvas
  - M-02: Sub-barras (Pen, Shapes, Math, Grid) colidem com borda inferior
  - M-03: Ausência de Haptic Feedback em ações táteis críticas
  - M-04: Tooltips Desktop aparecendo ao tocar e travando no mobile
  - M-08: Dropdowns e Menus Popover cortados nas bordas da tela
  - M-10: Quick Action Wheel / Radial Menu touch-friendly
  - L-01: Orientação de tela (Portrait vs Landscape)

### Fase 4: Mídia, Wakelock, Performance & Regras
- **Itens**:
  - C-10: Consumo de Bateria e Wakelock durante anotação contínua
  - M-05: Inserção de Mídia (Câmera / Galeria / Gravação de Áudio) touch-first
  - M-09: Renderização e Descarte de Elementos Fora do Viewport (Culling)
  - L-03: Suporte a Drag & Drop nativo entre apps (Split Screen / Slide Over)
  - L-04: Exportação rápida para Mobile (PDF/PNG share sheet)
  - L-05: Preservação de Estado no Ciclo de Vida Mobile (AppLifecycleState)
  - L-06: Acessibilidade Tátil e Semântica Mobile
- **Finalização**:
  - Validação de testes E2E e unitários.
  - Auditoria final de Zero Emojis e Moscaro v2.
  - Sincronização final do grafo Graphify.
