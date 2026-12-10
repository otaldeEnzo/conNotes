import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_theme_controller.dart';

/// Visualizador Moderno da Tabela de Atalhos de Teclado e Gestos do conNotes (UI/UX Pro Max).
class SettingsShortcutsView extends StatelessWidget {
  const SettingsShortcutsView({super.key});

  static const List<Map<String, String>> _shortcuts = [
    {'keys': 'Ctrl + Z', 'desc': 'Desfazer último traço ou alteração'},
    {'keys': 'Ctrl + Y', 'desc': 'Refazer última ação desfeita'},
    {'keys': 'Ctrl + ,', 'desc': 'Abrir / Fechar tela de Configurações'},
    {'keys': 'Esc', 'desc': 'Fechar sub-barras, menus ou desmarcar seleção'},
    {'keys': 'Shift + Arrastar', 'desc': 'Desenhar linha reta perfeitamente alinhada'},
    {'keys': 'Ctrl + Arrastar', 'desc': 'Desenhar vetor / seta direcionada'},
    {'keys': 'Draw & Hold', 'desc': 'Reconhecer e converter traço em forma perfeita'},
    {'keys': 'Clique Meio', 'desc': 'Pan / Navegação rápida pelo Canvas infinito'},
    {'keys': 'Ctrl + Scroll', 'desc': 'Zoom in / Zoom out focado no cursor'},
    {'keys': 'Duplo Clique', 'desc': 'Digitar inclinação numérica exata da Régua'},
  ];

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;
    final isLight = MoscaroTokens.isLight;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 580;

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _shortcuts.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: isWide ? 2 : 1,
            mainAxisExtent: 68,
            crossAxisSpacing: 12,
            mainAxisSpacing: 10,
          ),
          itemBuilder: (context, index) {
            final item = _shortcuts[index];
            return Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: isLight
                        ? accent.withValues(alpha: 0.1)
                        : Colors.black.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.45),
                      width: 1.1,
                    ),
                  ),
                  child: Text(
                    item['keys']!,
                    style: TextStyle(
                      color: accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    item['desc']!,
                    style: TextStyle(
                      color: MoscaroTokens.textSecondary,
                      fontSize: 12,
                      height: 1.3,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ).moscaroV2(
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            );
          },
        );
      },
    );
  }
}
