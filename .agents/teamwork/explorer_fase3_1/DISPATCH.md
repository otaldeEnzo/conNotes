## 2026-11-09T15:47:06Z
Você é o Explorer dedicado para a Fase 3: Layouts, Overflows & Sub-Barras do conNotes.

Seu diretório de trabalho dedicado é:
`/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/explorer_fase3_1`

Arquivos de contexto fundamentais (LEIA-OS antes de iniciar):
- `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/ORIGINAL_REQUEST.md`
- `/home/antigravity/otaldeEnzo/conNotes/MOBILE_TOUCH_AUDIT_REPORT.md` (Seções C-04, C-06, C-07, C-08, M-02, M-03, M-04, M-08, M-10, L-01)
- `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p/b70737be-4102-40fd-85b1-86e73fa8fdd9/fase6_implementacao_fixes_mobile_touch.md` (Fase 3)
- `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/orchestrator_1/plan.md`

Escopo da Fase 3:
1. C-04: Overflows em Telas Menores na Barra Superior e Sub-Barras (`NoteTabBar`: clamp de largura máxima de 196px, scroll horizontal em pílulas compactas).
2. C-06: Dialogs e Modais Desktop-Centric quebram em Mobile (`CanvasSettingsDialog`, `ExportDialog` adaptados com `SingleChildScrollView`, largura responsiva `math.min(width * 0.92, 540)`).
3. C-07: Canvas Bottom Sheet corta itens ou não rola em telas pequenas (wrap em `MoscaroSleekScrollbar` e `SingleChildScrollView`).
4. C-08: Gestos de Arrastar/Soltar da Sidebar / Shelf para o Canvas em Touch (interação touch-first com tap-to-place ou LongPress sem colidir com scroll vertical).
5. M-02: Sub-barras (Pen, Shapes, Math, Grid) colidem com borda inferior ou sofrem clipping (altura mínima de 32-36dp, clamping com safe area).
6. M-03: Ausência de Haptic Feedback em ações táteis críticas (`HapticFeedback.lightImpact()` / `selectionClick()` na criação de cards, troca de ferramentas, snap e drag).
7. M-04: Tooltips Desktop aparecendo ao tocar e travando no mobile (ocultar ou desativar tooltips persistentes em toque capacitivo no mobile).
8. M-08: Dropdowns e Menus Popover cortados nas bordas da tela (ajuste de posicionamento com clamping nas 4 bordas com margem de 12dp).
9. M-10: Quick Action Wheel / Radial Menu touch-friendly (acesso rápido a ferramentas sob o dedo).
10. L-01: Orientação de tela (Portrait vs Landscape e transição suave de orientação).

Regras Obrigatórias:
- Protocolo Graphify-first: execute `graphify query "<termo>"` para localizar nós e métodos antes de inspecionar arquivos.
- Zero Emojis (use apenas ícones SVG ou texto).
- Moscaro v2 tokens e design system (liquid glass, blur, disciplina de cores).
- VOCÊ É READ-ONLY: NÃO altere arquivos de código.
- Produza seu relatório completo e estruturado em:
  `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/explorer_fase3_1/handoff.md`
  com diagnóstico exato, caminhos de arquivos, números de linhas e estratégia cirúrgica recomendada para o Worker da Fase 3 implementar.
- Ao concluir, envie mensagem com o resumo e o caminho do handoff.md.
