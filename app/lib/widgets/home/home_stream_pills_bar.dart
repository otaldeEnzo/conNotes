import 'package:flutter/material.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../moscaro_liquid_button.dart';
import '../moscaro_smooth_scroll.dart';
import '../note_models.dart';

/// Barra horizontal de pílulas de cadernos em Liquid Glass real (MoscaroLiquidButton).
/// Exibe "Todas", cada caderno do usuário e um botão "+" único para criar caderno.
/// Ao passar o mouse sobre a barra, a roda do mouse rola horizontalmente de forma suave.
class HomeStreamPillsBar extends StatefulWidget {
  final List<NotebookFolder> notebooks;
  final String? selectedNotebookId;
  final ValueChanged<String?> onNotebookSelected;
  final VoidCallback onCreateNotebookPressed;

  const HomeStreamPillsBar({
    super.key,
    required this.notebooks,
    required this.selectedNotebookId,
    required this.onNotebookSelected,
    required this.onCreateNotebookPressed,
  });

  @override
  State<HomeStreamPillsBar> createState() => _HomeStreamPillsBarState();
}

class _HomeStreamPillsBarState extends State<HomeStreamPillsBar> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: MoscaroSmoothScroll(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        mapVerticalWheelToHorizontal: true,
        child: SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          child: Row(
            children: [
              MoscaroLiquidButton(
                onPressed: () => widget.onNotebookSelected(null),
                iconName: 'home',
                label: 'Todas',
                isSelected: widget.selectedNotebookId == null,
                accentColor: accent,
                height: 30,
                borderRadius: 15,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                useOwnLayer: false,
              ),
              const SizedBox(width: 8),
              for (final nb in widget.notebooks) ...[
                MoscaroLiquidButton(
                  onPressed: () => widget.onNotebookSelected(nb.id),
                  label: nb.name,
                  isSelected: widget.selectedNotebookId == nb.id,
                  accentColor: accent,
                  height: 30,
                  borderRadius: 15,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  useOwnLayer: false,
                ),
                const SizedBox(width: 8),
              ],
              MoscaroLiquidButton(
                onPressed: widget.onCreateNotebookPressed,
                iconName: 'plus',
                height: 30,
                width: 30,
                padding: EdgeInsets.zero,
                isCircle: true,
                useOwnLayer: false,
                tooltip: 'Novo Caderno',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
