import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../svg_icon.dart';

/// Barra flutuante Liquid Glass exibida no rodapé da cápsula "Notas"
/// quando há notas ou cadernos selecionados em modo bulk select.
class HomeBulkActionBar extends StatelessWidget {
  final int selectedNotesCount;
  final int selectedNotebooksCount;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;
  final VoidCallback onDeleteSelected;
  final VoidCallback? onRestoreSelected;
  final String deleteLabel;
  final String deleteTooltip;

  const HomeBulkActionBar({
    super.key,
    required this.selectedNotesCount,
    required this.selectedNotebooksCount,
    required this.onSelectAll,
    required this.onClear,
    required this.onDeleteSelected,
    this.onRestoreSelected,
    this.deleteLabel = 'Excluir',
    this.deleteTooltip = 'Excluir itens selecionados',
  });

  String _summaryLabel() {
    final parts = <String>[];
    if (selectedNotesCount > 0) {
      parts.add(
        selectedNotesCount == 1
            ? '1 nota'
            : '$selectedNotesCount notas',
      );
    }
    if (selectedNotebooksCount > 0) {
      parts.add(
        selectedNotebooksCount == 1
            ? '1 caderno'
            : '$selectedNotebooksCount cadernos',
      );
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final accent = MoscaroThemeController.instance.currentTheme.accentPrimary;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: GlassContainer(
        useOwnLayer: false,
        settings: MoscaroGlassPreset.surface(),
        shape: const LiquidRoundedSuperellipse(borderRadius: 16),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.18),
                shape: BoxShape.circle,
                border: Border.all(
                  color: accent.withValues(alpha: 0.55),
                  width: 0.9,
                ),
              ),
              child: Center(
                child: SvgIcon(
                  name: 'check',
                  size: 12,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${_summaryLabel()} selecionados',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: MoscaroTokens.textPrimary,
                ),
              ),
            ),
            MoscaroLiquidButton(
              onPressed: onSelectAll,
              label: 'Tudo',
              height: 28,
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              useOwnLayer: false,
              tooltip: 'Selecionar todas as notas visíveis',
            ),
            if (onRestoreSelected != null) ...[
              const SizedBox(width: 6),
              MoscaroLiquidButton(
                onPressed: onRestoreSelected,
                iconName: 'restore',
                label: 'Restaurar',
                accentColor: accent,
                foregroundColor: accent,
                height: 28,
                borderRadius: 14,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                useOwnLayer: false,
                tooltip: 'Restaurar notas selecionadas',
              ),
            ],
            const SizedBox(width: 6),
            MoscaroLiquidButton(
              onPressed: onClear,
              iconName: 'x',
              height: 28,
              width: 28,
              padding: EdgeInsets.zero,
              isCircle: true,
              useOwnLayer: false,
              tooltip: 'Limpar seleção (Esc)',
            ),
            const SizedBox(width: 6),
            MoscaroLiquidButton(
              onPressed: onDeleteSelected,
              iconName: 'trash',
              label: deleteLabel,
              accentColor: const Color(0xFFEF4444),
              height: 28,
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              useOwnLayer: false,
              tooltip: deleteTooltip,
            ),
          ],
        ),
      ),
    );
  }
}
