# Original User Request

## 2026-11-09T04:31:48Z

desenvolva agentes para implementar o plano

Contexto do Projeto e Plano Aprovado:
O usuário deseja implementar o plano completo de refinamento em:
`/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p/b70737be-4102-40fd-85b1-86e73fa8fdd9/fase5_refinamento_touch_mobile_connotes.md`

Resumo dos 9 itens e problemas relatados pelo usuário após testes práticos no Samsung Galaxy S24 Ultra (Android) e Windows:
1. **Toolbar e Sub-barras**:
   - ToolbarPill possui espaço vazio ocioso sobrando à direita dos botões e está muito grossa;
   - Sub-barras (EraserSubBar, PenSubBar, CardsSubBar, SelectionSubBar) muito altas/espessas, ocupando metade da tela;
   - Reduzir espessura para ~32-34px e sub-barras para ~30-32px com ícones compactos e MainAxisSize.min estrito (zero espaço livre sobrando).
2. **Remoção do Botão de Zoom**:
   - O widget de zoom `[- 30% +]` no topo direito do canvas está gigante e deve ser removido do Canvas (zoom é natural via pinch-to-zoom 2 dedos).
3. **TabBar Superior**:
   - Centralizar na tela, permitir scroll horizontal fluido (SingleChildScrollView com BouncingScrollPhysics) e corrigir o erro de `RenderFlex overflowed` no botão de configurações.
4. **Title Bar no Windows**:
   - Restaurar a `MoscaroWindowTitleBar` no Windows com os controles de janela (minimizar, maximizar, fechar), mantendo-a oculta apenas no Android e iOS.
5. **Rejeição Estrita do Dedo (Stylus-Only por Padrão)**:
   - Dedo NUNCA deve desenhar traços de tinta; toques com dedo atuam exclusivamente no Pan/navegação. Apenas a Stylus/Caneta desenha.
   - Refinar o cálculo do centróide do pinch-to-zoom de 2 dedos para eliminar saltos/jitter.
6. **Captura de Foto da Câmera & Erro `!_debugLocked`**:
   - Ao tirar foto com a câmera do celular, ocorre lentidão e a falha `Failed assertion: line 5909 pos 12: '!_debugLocked': is not true` no Navigator.
   - Envolver o pop da rota em post-frame callback seguro e comprimir fotos em background de forma assíncrona com micro-indicador de carregamento.
7. **Sidebars Dinâmicas no Mobile (Retrato e Paisagem)**:
   - Dimensionar NoteSidebar e AiSidebar dinamicamente (ex: 82% da largura em modo retrato, 320px/42% em modo paisagem).
8. **Lista de Notas (Scroll vs Reordenação)**:
   - Arrastar na lista de notas deve rolar suavemente a lista; reordenação de nota deve ser ativada apenas após pressionar e segurar (Long Press).
9. **Manter Tela Acesa (Wakelock Nativo)**:
   - Adicionar o handler nativo em `MainActivity.kt` no Android manipulando `FLAG_KEEP_SCREEN_ON` para manter a tela do celular acesa durante o uso.

Regras Críticas do Repositório:
- Sem Emojis: Proibido o uso de emojis na interface; usar apenas vetores SVG (`SvgIcon`).
- Design System: Moscaro v2 com liquid glassmorphism, blur e acentos do tema ativo.
- Protocolo Graphify: Rodar `export PATH="$HOME/.local/bin:$PATH" && graphify update .` após modificações no código-fonte.
- Arquitetura Modular: 1 componente por arquivo.
