## 2026-11-09T16:42:56Z

Você é o Worker de Implementação para a Fase 4: Mídia, Wakelock, Performance & Regras (C-10, M-05, M-09, L-03, L-04, L-05, L-06) do conNotes.

Seu diretório de trabalho dedicado é:
`/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/worker_fase4_1`

MANDATORY INTEGRITY WARNING:
DO NOT CHEAT. All implementations must be genuine. DO NOT hardcode test results, create dummy/facade implementations, or circumvent the intended task. A teamwork_preview_auditor will independently verify your work. Integrity violations WILL be detected and your work WILL be rejected.

Documentos fundamentais que você DEVE ler antes de editar código:
- `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/ORIGINAL_REQUEST.md`
- Relatório técnico do Explorer da Fase 4: `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/explorer_fase4_1/handoff.md`
- Plano mestre: `/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p/b70737be-4102-40fd-85b1-86e73fa8fdd9/fase6_implementacao_fixes_mobile_touch.md`
- Relatório de auditoria: `/home/antigravity/otaldeEnzo/conNotes/MOBILE_TOUCH_AUDIT_REPORT.md`

Arquivos sob sua titularidade de escrita (write ownership):
- `app/lib/widgets/prompt_input_box.dart` (C-10: compressão em Isolate assíncrono via `MediaCompressionService.compressImageBytes` com micro-indicador pulsante)
- `app/lib/services/screen_wakelock_service.dart` (C-10 / L-03: timeout de inatividade de 5min, `reportUserActivity()`, `releaseOnPause()`, `resumeOnAppResume()`)
- `app/lib/widgets/settings_page_view.dart` (L-03: switch visual para `keepScreenAwake` no padrão Moscaro v2)
- `app/lib/widgets/home/home_scaffold.dart` (M-05: compensação de padding superior de 48px no desktop para evitar colisão com MoscaroWindowTitleBar)
- `app/lib/widgets/canvas_layers.dart` (M-09: limite de VRAM de texturas GPU dinâmico - 32 no mobile e 128 no desktop para prevenir OOM)
- `app/lib/widgets/canvas_scaffold.dart` (L-03 / L-05: drag & drop resiliente em split screen com leitura de bytes e persistência temporária; `WidgetsBindingObserver` com flush de saves e liberação de wakelock no `AppLifecycleState.paused`/`inactive`)
- `app/lib/services/mobile_share_service.dart` (L-04 NOVO ARQUIVO: serviço modular para acionar Share Sheet nativo do Android/iOS com fallback desktop)
- `app/lib/widgets/pdf_card_floating_pill.dart` (L-04: integração com `MobileShareService` para exportação rápida em mobile)
- `app/lib/widgets/zoom_hud_pill.dart` (L-04: purga de `Icon(Icons...)` remanescentes para `SvgIcon`)
- `app/lib/widgets/note_sidebar.dart` (L-04: purga de `Icon(Icons...)` remanescentes para `SvgIcon`)
- `app/lib/dev_hub/dev_hub_server.dart` (L-05: purga dos 13 emojis remanescentes para rótulos textuais limpos `[STATUS: OK]`, etc.)
- `app/lib/main.dart` (L-06: remoção do `ExcludeSemantics` ao redor de `ConNotesApp` na raiz para habilitar TalkBack/VoiceOver)

Regras Inegociáveis:
1. ZERO EMOJIS: Nunca use emojis em código, strings, UI ou logs. Purgação obrigatória de todos os 13 emojis de `dev_hub_server.dart` para zerar emojis em todo o `app/lib/`.
2. Design System Moscaro v2: Glassmorphism (`BackdropFilter`, `MoscaroTokens.glassTint`), disciplina de cores do tema ativo, tokens.
3. Modularidade (1 componente por arquivo em `mobile_share_service.dart`).
4. Verificação de build/testes:
   - Execute os testes de connotes_core (`cd /home/antigravity/otaldeEnzo/conNotes/connotes_core && cargo test`).
   - Execute o script Python de varredura completa anti-emoji em todo o diretório `app/lib/` garantindo ZERO emojis em 100% dos arquivos.
   - Execute a sincronização do Graphify: `export PATH="$HOME/.local/bin:$PATH" && cd /home/antigravity/otaldeEnzo/conNotes && graphify update .`
5. Escreva seu relatório detalhado de handoff em:
   `/home/antigravity/otaldeEnzo/conNotes/.agents/teamwork/worker_fase4_1/handoff.md`
6. Ao concluir, envie uma mensagem concisa ao orquestrador informando o término e o caminho do handoff.md.
