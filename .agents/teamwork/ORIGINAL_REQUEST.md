# Original User Request

## 2026-11-09T14:43:02Z

Implementar integralmente o plano de fixes aprovado pelo usuário em:
`ace:///home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p/b70737be-4102-40fd-85b1-86e73fa8fdd9/fase6_implementacao_fixes_mobile_touch.md`
e documentado em:
`/home/antigravity/otaldeEnzo/conNotes/MOBILE_TOUCH_AUDIT_REPORT.md`

Contexto e Diretrizes Estritas do Projeto:
- Workspace: `/home/antigravity/otaldeEnzo/conNotes`.
- O plano está estruturado em 4 fases sequenciais:
  1. Fase 1: Hardening de Gestos & Stylus (C-01, C-02, C-03, M-01, L-02)
     - Reset atômico do multi-touch em `canvas_input_router.dart`.
     - Regra 0 de prioridade da S-Pen vs Palma em `canvas_input_router.dart`.
     - Zoom invariante logarítmico em `pan_zoom_input_handler.dart`.
     - Delay de 450ms em `note_sidebar.dart` para LongPressDraggable.
     - Suavização de traços em 120Hz/240Hz em `ink_input_handler.dart`.
  2. Fase 2: Insets de Sistema, IME & Teclado Virtual (C-05, C-09, M-06, M-07)
     - Recuo dinâmico para a barra de navegação Android em `floating_bars_spatial_coordinator.dart` e `movable_toolbar_container.dart`.
     - Elevação dinâmica das sidebars (`AiSidebar` e `NoteSidebar`) somando `viewInsets.bottom`.
     - Compensação de cutouts/punch-hole em modo paisagem.
     - `resizeToAvoidBottomInset: false` no Scaffold em `canvas_scaffold.dart`.
  3. Fase 3: Layouts, Overflows & Sub-Barras (C-04, C-06, C-07, C-08, M-02, M-03, M-04, M-08, M-10, L-01)
     - Clamp de 196px e compactação de espaçamento na `NoteTabBar`.
     - Barreira modal (`ModalBarrier`) nas sidebars em mobile evitando toques no canvas.
     - Scroll horizontal na `CardFormatFloatingPill`.
     - Diálogos com `SingleChildScrollView` e `maxHeight` em modo paisagem.
     - Remoção de caixa fantasma no coordenador espacial e remoção de espaço ocioso na `ToolbarPill`.
     - Espessura de 32px em `shapes_sub_bar.dart` e `ruler_sub_bar.dart`.
     - Hit-targets de 44dp em botões pequenos.
  4. Fase 4: Mídia, Wakelock, Performance & Regras (C-10, M-05, M-09, L-03, L-04, L-05, L-06)
     - Compressão em Isolate assíncrono para imagens da câmera no `PromptInputBox`.
     - Padding de 48px na barra de título do Windows em `home_scaffold.dart`.
     - Redução para 32 texturas GPU em mobile e pausa de animações em repouso.
     - Switch de Wakelock nas configurações (`settings_page_view.dart` e `settings_models.dart`).
     - Purga total de emojis e substituição de Material Icons por SvgIcon.
     - Modularização de componentes.

Regras Críticas:
- SEM EMOJIS (apenas ícones vetoriais SVG).
- Design System Moscaro v2 (liquid glassmorphism, blur, disciplina de cores do tema ativo).
- Modularidade (1 componente por arquivo).
- Testes automatizados após as alterações e auditoria de vitória no final.
