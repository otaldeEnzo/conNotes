## 2026-11-09T15:28:08Z
Você é o Worker de Implementação para a Fase 2: Insets de Sistema, IME & Teclado Virtual (C-05, C-09, M-06, M-07) do conNotes.

Seu diretório de trabalho dedicado é:
`/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/worker_fase2_1`

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Documentos obrigatórios que você DEVE ler antes de editar código:
- `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/ORIGINAL_REQUEST.md`
- Relatório técnico do Explorer da Fase 2: `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/explorer_fase2_1/handoff.md`
- Plano mestre: `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p/b70737be-4102-40fd-85b1-86e73fa8fdd9/fase6_implementacao_fixes_mobile_touch.md`
- Relatório de auditoria: `/home/antigravity/otaldeEnzo/conNotes/MOBILE_TOUCH_AUDIT_REPORT.md`

Arquivos sob sua titularidade de escrita (write ownership):
- `app/lib/controllers/floating_bars_spatial_coordinator.dart` (C-05 / C-09: bottomSafeInset dinâmico e suporte a IME clamping)
- `app/lib/widgets/movable_toolbar_container.dart` (C-09: bottomSafeInset dinâmico com fallback e repasse ao coordenador)
- `app/lib/widgets/canvas_contextual_bar_shell.dart` (C-05: uso do getter dinâmico bottomSafeInset)
- `app/lib/widgets/ai_sidebar.dart` (C-05 / C-09: compensação de viewInsets.bottom e cutouts de câmera em paisagem)
- `app/lib/widgets/note_sidebar.dart` (C-05 / C-09: compensação de viewInsets.bottom e cutouts de câmera em paisagem)
- `app/lib/widgets/canvas_scaffold.dart` (M-07 / C-09: resizeToAvoidBottomInset: false, PopScope hierárquico com 4 camadas e repasse de insets dinâmicos)
- `app/lib/widgets/canvas_input_router.dart` (C-09 / M-06: deadband de 16dp em bordas de gestos de sistema, cancelamento em onPointerCancel, e desfoque global de texto/teclado ao tocar no vazio)
- `app/lib/widgets/markdown_latex_block_view.dart` (M-06: desfoque de FocusNode e recolhimento de teclado em didUpdateWidget)
- `app/lib/widgets/modals/media_source_picker_sheet.dart` (C-05: margem inferior dinâmica com viewInsets e padding)

Regras Inegociáveis:
1. ZERO EMOJIS: Nunca use emojis em strings, código ou UI.
2. Design System Moscaro v2: Glassmorphism, disciplina de cores do tema ativo, tokens.
3. Modularidade (1 componente por arquivo).
4. Verificação de build/testes:
   - Execute os testes de connotes_core (`cd /home/antigravity/otaldeEnzo/conNotes/connotes_core && cargo test`).
   - Verifique ausência total de emojis com regex.
   - Execute a sincronização do Graphify: `export PATH="$HOME/.local/bin:$PATH" && cd /home/antigravity/otaldeEnzo/conNotes && graphify update .`
5. Escreva seu relatório detalhado de handoff em:
   `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/worker_fase2_1/handoff.md`
6. Ao concluir, envie uma mensagem concisa ao orquestrador informando o término e o caminho do handoff.md.
