# BRIEFING — 2026-11-09T15:26:00Z

## Mission
Investigar e mapear com precisão cirúrgica a implementação dos fixes de Insets de Sistema, IME & Teclado Virtual (C-05, C-09, M-06, M-07) para a Fase 2 do conNotes.

## 🔒 My Identity
- Archetype: explorer
- Roles: investigation, synthesis
- Working directory: /home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/explorer_fase2_1
- Original parent: d1aef1d4f70eb87aa1678bed825c6654
- Milestone: Fase 2 - Insets de Sistema, IME & Teclado Virtual

## 🔒 Key Constraints
- Read-only investigation — do NOT implement
- Graphify-first protocol
- Zero emojis (SVG icons only)
- Moscaro v2 tokens and design system compliance
- Produce structured 5-component handoff.md

## Current Parent
- Conversation ID: d1aef1d4f70eb87aa1678bed825c6654
- Updated: 2026-11-09T15:26:00Z

## Investigation State
- **Explored paths**:
  - `app/lib/controllers/floating_bars_spatial_coordinator.dart` (L48-L180, L645-L820)
  - `app/lib/widgets/movable_toolbar_container.dart` (L28-L180)
  - `app/lib/widgets/ai_sidebar.dart` (L230-L270, L480-L520)
  - `app/lib/widgets/note_sidebar.dart` (L190-L235)
  - `app/lib/widgets/canvas_scaffold.dart` (L1960-L2030, L2795-L2835)
  - `app/lib/widgets/canvas_input_router.dart` (L525-L580, L600-L760, L820-L865, L1420-L1460)
  - `app/lib/widgets/markdown_latex_block_view.dart` (L250-L300)
  - `app/lib/widgets/canvas_card_widget.dart` (L423-L455, L1360-L1430)
  - `app/lib/widgets/modals/media_source_picker_sheet.dart` (L25-L70, L130-L180)
  - `connotes_core` (cargo test - 28/28 passing)
- **Key findings**:
  - C-05: `bottomSafeInset` estático em `FloatingBarsSpatialCoordinator:59` (16.0) causa sobreposição das barras contextuais ao abrir teclado virtual; `AiSidebar:245` e `NoteSidebar:204` utilizam `bottomMargin` estático sem somar `viewInsetsOf(context).bottom`.
  - C-09: Recuo inferior de `MovableToolbarContainer` e `FloatingBarsSpatialCoordinator` deve ser dinâmico (`math.max(16.0, padding.bottom + 8.0) + insets.bottom`); proteção lateral de 16dp em `canvas_input_router.dart` necessária para gestos de borda do Android/iOS, e cancelamento de traço em `onPointerCancel`. Cutouts em paisagem resolvidos somando `padding.left` e `padding.right` em `canvas_scaffold.dart:2802`, `ai_sidebar.dart:241` e `note_sidebar.dart:200`.
  - M-06: Desfoque de Text Note no toque fora falha quando `selectedCardId` é nulo ou desassociado do focus node; `markdown_latex_block_view.dart:didUpdateWidget` não desfoca `_blockFocusNode` ao desselecionar. Ajustar `canvas_input_router.dart:838` e `markdown_latex_block_view.dart:264` para desfocar e ocultar teclado via `TextInput.hide`.
  - M-07: `Scaffold` em `canvas_scaffold.dart:1991` carece de `resizeToAvoidBottomInset: false`; falta `PopScope` com pilha de desempilhamento hierárquico (fechar overlays -> desfocar texto/IME -> desselecionar -> pop de rota).
- **Unexplored areas**: None for Phase 2.

## Key Decisions Made
- Mapeamento cirúrgico de todas as 4 frentes da Fase 2 concluído.
- Garantida 100% de retrocompatibilidade com testes existentes mantendo parâmetros padrão opcionais.

## Artifact Index
- DISPATCH.md — Initial dispatch instructions
- progress.md — Liveness and progress tracker
- handoff.md — Final analysis report for Worker Fase 2
