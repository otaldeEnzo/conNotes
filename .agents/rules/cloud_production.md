# Protocolo de Produção em Nuvem (Cloud Agents)

Este repositório adota um fluxo híbrido onde **toda a implementação, lógica, testes e refatorações ocorrem na nuvem**, reservando a máquina local do desenvolvedor exclusivamente para o teste visual do executável Windows.

## 1. Disciplina de Branches
- **Branch Principal (`main`)**: É a âncora imutável de código estável. Agentes em nuvem NUNCA devem fazer commits ou pushes diretos na `main` sem que a branch de trabalho tenha sido testada e aprovada.
- **Branches de Trabalho**: Crie ou opere em branches dedicadas (`feat/<nome-da-tarefa>`, `fix/<nome>` ou `agent/<nome>`).
- **Commits Claros**: Use mensagens convencionais (`feat:`, `fix:`, `refactor:`, `test:`).

## 2. Portão de Qualidade em Nuvem (Quality Gate)
Como o container na nuvem roda em modo headless (sem monitor físico):
- **Obrigatoriedade de Testes**: Toda nova lógica, ajuste de layout ou correção de bug DEVE ser validada com testes automatizados em `app/test/`.
- **Comandos Mandatórios antes de Concluir**:
  1. `cd app && flutter analyze` (deve retornar 0 erros).
  2. `flutter test` nos testes relevantes (deve passar 100%).
- **Graphify**: Sincronize o grafo com `graphify update .` antes de finalizar.

## 3. Diretrizes de Design & Código
- **ZERO Emojis**: Rigorosamente proibido o uso de caracteres emojis em UI, textos ou ícones. Use exclusivamente `SvgIcon`.
- **Moscaro v2 Standard**: Respeite os tokens de tema ativos (`MoscaroTokens`, `MoscaroThemeController`).
- **Arquitetura Modular**: 1 componente por arquivo.

## 4. Entrega e Handoff para Teste Visual
Ao concluir a tarefa na nuvem:
- Suba as alterações para o GitHub (`git push origin <branch>`).
- Apresente um resumo executivo claro indicando:
  1. O que foi implementado/corrigido.
  2. Quais testes automatizados passaram.
  3. Instruções precisas do que o desenvolvedor deve observar e testar visualmente no executável Windows.
