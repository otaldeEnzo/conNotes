import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'svg_icon.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';

class SlashCommandItem {
  final String key;
  final String title;
  final String subtitle;
  final String iconName;
  final String snippet;

  const SlashCommandItem({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.iconName,
    required this.snippet,
  });
}

/// Menu Flutuante de Comandos Rápidos ("Slash Commands" `/`) no padrão Moscaro Glass v2.
class CardSlashCommandPopover extends StatefulWidget {
  static bool hasActivePopover = false;
  static bool isHovering = false;

  final String query;
  final ValueChanged<SlashCommandItem> onSelectCommand;
  final VoidCallback onClose;
  final bool isLight;
  final Color themeAccent;
  final Color textPrimary;
  final double blur;

  const CardSlashCommandPopover({
    super.key,
    required this.query,
    required this.onSelectCommand,
    required this.onClose,
    required this.isLight,
    required this.themeAccent,
    required this.textPrimary,
    required this.blur,
  });

  @override
  State<CardSlashCommandPopover> createState() => _CardSlashCommandPopoverState();
}

class _CardSlashCommandPopoverState extends State<CardSlashCommandPopover> {
  final ScrollController _scrollController = ScrollController();
  int? _hoveredIndex;
  bool _isCloseHovered = false;

  static const List<SlashCommandItem> _allCommands = [
    SlashCommandItem(
      key: 'ia ai assistente prompt pergunta resolver gerar',
      title: 'Pedir à IA STEM (/ai)',
      subtitle: 'Gera deduções, fórmulas LaTeX ou explicações',
      iconName: 'ai',
      snippet: '> [!TIP]\n> IA: Digite sua dúvida ou use a Sidebar de IA para gerar novos cards.',
    ),
    SlashCommandItem(
      key: 'imagem img midia media foto ilustracao figura svg upload arquivo',
      title: 'Inserir Imagem / Mídia (/imagem)',
      subtitle: 'Escolhe arquivo PNG, JPG, WEBP, SVG ou cola com Ctrl+V',
      iconName: 'image',
      snippet: '![Imagem]()',
    ),
    SlashCommandItem(
      key: 'dica tip insight sugestao',
      title: 'Callout Dica / Insight',
      subtitle: 'Caixa de destaque com ícone e borda ciano',
      iconName: 'brush',
      snippet: '> [!TIP]\n> Insira a dica ou insight STEM aqui.',
    ),
    SlashCommandItem(
      key: 'conceito concept definicao teoria',
      title: 'Callout Conceito / Definição',
      subtitle: 'Conceitos fundamentais com borda esmeralda',
      iconName: 'book',
      snippet: '> [!CONCEPT]\n> Definição formal do conceito científico.',
    ),
    SlashCommandItem(
      key: 'teorema theorem formula lei',
      title: 'Callout Teorema / Fórmula',
      subtitle: 'Definição matemática com borda púrpura',
      iconName: 'shapes',
      snippet: '> [!THEOREM]\n> Para todo triângulo retângulo: \$a^2 + b^2 = c^2\$.',
    ),
    SlashCommandItem(
      key: 'aviso warning atencao alerta cuidado erro',
      title: 'Callout Atenção / Alerta',
      subtitle: 'Avisos e pontos críticos com borda âmbar',
      iconName: 'settings',
      snippet: '> [!WARNING]\n> Cuidado com as condições de contorno e singularidades.',
    ),
    SlashCommandItem(
      key: 'math formula latex equacao integral',
      title: 'Equação LaTeX STEM',
      subtitle: 'Bloco de fórmula matemática centralizada',
      iconName: 'atom',
      snippet: '\$\$\n\\int_0^\\infty e^{-x^2} dx = \\frac{\\sqrt{\\pi}}{2}\n\$\$',
    ),
    SlashCommandItem(
      key: 'mermaid fluxograma diagrama mapa processo',
      title: 'Diagrama Mermaid',
      subtitle: 'Fluxograma ou mapa de processos vetorial',
      iconName: 'layers',
      snippet: '```mermaid\ngraph TD\n  A[Início] --> B{Condição}\n  B -- Sim --> C[Resultado]\n  B -- Não --> D[Repetir]\n```',
    ),
    SlashCommandItem(
      key: 'codigo code python dart cpp rust',
      title: 'Bloco de Código',
      subtitle: 'Bloco de programação com syntax highlight',
      iconName: 'code',
      snippet: '```dart\nvoid main() {\n  print("conNotes STEM");\n}\n```',
    ),
    SlashCommandItem(
      key: 'tarefas checklist todo afazeres',
      title: 'Lista de Tarefas (Checklist)',
      subtitle: 'Checklist interativa com barra de progresso',
      iconName: 'check',
      snippet: '- [ ] Primeira Tarefa\n- [ ] Segunda Tarefa',
    ),
    SlashCommandItem(
      key: 'h1 titulo1 titulo grande',
      title: 'Título 1 (H1)',
      subtitle: 'Cabeçalho principal grande de seção',
      iconName: 'file_text',
      snippet: '# ',
    ),
    SlashCommandItem(
      key: 'h2 titulo2 subtitulo medio',
      title: 'Título 2 (H2)',
      subtitle: 'Subtítulo médio de documento',
      iconName: 'file_text',
      snippet: '## ',
    ),
    SlashCommandItem(
      key: 'h3 titulo3 topico pequeno',
      title: 'Título 3 (H3)',
      subtitle: 'Subtítulo pequeno e tópicos',
      iconName: 'file_text',
      snippet: '### ',
    ),
    SlashCommandItem(
      key: 'citacao quote destaque',
      title: 'Citação / Destaque',
      subtitle: 'Bloco de citação estilizado',
      iconName: 'card',
      snippet: '> "A imaginação é mais importante que o conhecimento." - Einstein',
    ),
  ];

  List<SlashCommandItem> get _filteredCommands {
    final q = widget.query.toLowerCase().replaceAll('/', '').trim();
    if (q.isEmpty) return _allCommands;
    return _allCommands.where((cmd) {
      return cmd.key.contains(q) ||
          cmd.title.toLowerCase().contains(q) ||
          cmd.subtitle.toLowerCase().contains(q);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    CardSlashCommandPopover.hasActivePopover = true;
  }

  @override
  void didUpdateWidget(CardSlashCommandPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    CardSlashCommandPopover.hasActivePopover = true;
    if (oldWidget.query != widget.query) {
      _hoveredIndex = null;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0.0);
      }
    }
  }

  @override
  void dispose() {
    CardSlashCommandPopover.hasActivePopover = false;
    CardSlashCommandPopover.isHovering = false;
    _scrollController.dispose();
    super.dispose();
  }

  void _handlePointerScroll(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
        final scrollEvent = resolved as PointerScrollEvent;
        if (_scrollController.hasClients) {
          final maxExtent = _scrollController.position.maxScrollExtent;
          final newOffset = (_scrollController.offset + scrollEvent.scrollDelta.dy)
              .clamp(0.0, maxExtent);
          if (newOffset != _scrollController.offset) {
            _scrollController.jumpTo(newOffset);
          }
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final activeTheme = MoscaroThemeController.instance.currentTheme;
        final isLight = widget.isLight;
        final themeAccent = activeTheme.accentPrimary;
        final textPrimary = widget.textPrimary;
        final textSecondary = MoscaroTokens.textSecondary;
        final effectiveBlur = widget.blur > 0 ? widget.blur : MoscaroTokens.blurSigma;

        final filtered = _filteredCommands;

        final content = Material(
          type: MaterialType.transparency,
          child: Container(
            width: 316,
            constraints: const BoxConstraints(maxHeight: 278),
            decoration: BoxDecoration(
              color: isLight
                  ? const Color(0xFFFFFFFF).withValues(alpha: 0.94)
                  : MoscaroTokens.glassTint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isLight
                    ? themeAccent.withValues(alpha: 0.35)
                    : MoscaroTokens.borderGlow,
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: isLight
                      ? Colors.black.withValues(alpha: 0.12)
                      : Colors.black.withValues(alpha: 0.50),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
                if (!isLight)
                  BoxShadow(
                    color: themeAccent.withValues(alpha: 0.18),
                    blurRadius: 14,
                  ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Cabeçalho do Popover Moscaro v2
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: themeAccent.withValues(alpha: isLight ? 0.08 : 0.14),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          SvgIcon(name: 'sparkles', size: 13, color: themeAccent),
                          const SizedBox(width: 6),
                          Text(
                            'Comandos Rápidos (/)',
                            style: TextStyle(
                              color: themeAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) => setState(() => _isCloseHovered = true),
                        onExit: (_) => setState(() => _isCloseHovered = false),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onClose,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            padding: const EdgeInsets.all(4.0),
                            decoration: BoxDecoration(
                              color: _isCloseHovered
                                  ? themeAccent.withValues(alpha: isLight ? 0.14 : 0.22)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: SvgIcon(
                              name: 'close',
                              size: 13,
                              color: _isCloseHovered ? themeAccent : textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  height: 1.0,
                  color: isLight
                      ? themeAccent.withValues(alpha: 0.15)
                      : themeAccent.withValues(alpha: 0.25),
                ),

                // Lista de Comandos com MoscaroSleekScrollbar + Absorção Total de Scroll
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Center(
                      child: Text(
                        'Nenhum comando encontrado',
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: 218,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerSignal: _handlePointerScroll,
                      child: MoscaroSleekScrollbar(
                        controller: _scrollController,
                        thumbVisibility: true,
                        padding: const EdgeInsets.only(right: 2, top: 4, bottom: 4),
                        child: ListView.builder(
                          controller: _scrollController,
                          physics: const ClampingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
                          itemCount: filtered.length,
                          itemBuilder: (ctx, index) {
                            final item = filtered[index];
                            final isHovered = _hoveredIndex == index;

                            return MouseRegion(
                              cursor: SystemMouseCursors.click,
                              onEnter: (_) {
                                if (_hoveredIndex != index) {
                                  setState(() => _hoveredIndex = index);
                                }
                              },
                              onExit: (_) {
                                if (_hoveredIndex == index) {
                                  setState(() => _hoveredIndex = null);
                                }
                              },
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => widget.onSelectCommand(item),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  margin: const EdgeInsets.symmetric(vertical: 1.5),
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6.5),
                                  decoration: BoxDecoration(
                                    color: isHovered
                                        ? themeAccent.withValues(alpha: isLight ? 0.10 : 0.18)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: isHovered
                                          ? themeAccent.withValues(alpha: isLight ? 0.28 : 0.42)
                                          : Colors.transparent,
                                      width: 0.9,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(milliseconds: 120),
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: themeAccent.withValues(
                                            alpha: isHovered
                                                ? (isLight ? 0.16 : 0.26)
                                                : (isLight ? 0.08 : 0.15),
                                          ),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: themeAccent.withValues(
                                              alpha: isHovered
                                                  ? (isLight ? 0.35 : 0.55)
                                                  : (isLight ? 0.20 : 0.35),
                                            ),
                                          ),
                                        ),
                                        child: SvgIcon(
                                          name: item.iconName,
                                          size: 15,
                                          color: themeAccent,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.title,
                                              style: TextStyle(
                                                color: isHovered ? themeAccent : textPrimary,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            Text(
                                              item.subtitle,
                                              style: TextStyle(
                                                color: textSecondary,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );

        return MouseRegion(
          onEnter: (_) => CardSlashCommandPopover.isHovering = true,
          onExit: (_) => CardSlashCommandPopover.isHovering = false,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerSignal: _handlePointerScroll,
            onPointerDown: (_) {
              // Consome pointer-down para impedir que cliques em áreas neutras vazem para o canvas/card
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: effectiveBlur > 0
                  ? BackdropFilter(
                      filter: ImageFilter.blur(
                        sigmaX: effectiveBlur,
                        sigmaY: effectiveBlur,
                      ),
                      child: content,
                    )
                  : content,
            ),
          ),
        );
      },
    );
  }
}
