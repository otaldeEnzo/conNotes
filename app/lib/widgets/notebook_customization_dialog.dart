import 'package:flutter/material.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'note_models.dart';
import 'svg_icon.dart';

/// Diálogo Moscaro v2 (Liquid Glass) para personalizar cor e ícone SVG de um caderno.
class NotebookCustomizationDialog extends StatefulWidget {
  final NotebookFolder notebook;
  final void Function(Color color, String iconKey) onSave;

  const NotebookCustomizationDialog({
    super.key,
    required this.notebook,
    required this.onSave,
  });

  @override
  State<NotebookCustomizationDialog> createState() =>
      _NotebookCustomizationDialogState();
}

class _NotebookCustomizationDialogState
    extends State<NotebookCustomizationDialog> {
  late Color _selectedColor;
  late String _selectedIconKey;

  static const _colors = <Color>[
    Color(0xFF00E1FF),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFF3B82F6),
    Color(0xFF14B8A6),
  ];

  static const _icons = <String>[
    'book',
    'math',
    'atom',
    'code',
    'circuit',
    'layers',
    'sparkles',
  ];

  @override
  void initState() {
    super.initState();
    _selectedColor = widget.notebook.color;
    _selectedIconKey = widget.notebook.iconKey;
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final accent = theme.accentPrimary;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SizedBox(
        width: 360,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SvgIcon(name: _selectedIconKey, size: 18, color: _selectedColor),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Personalizar "${widget.notebook.name}"',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Cor do caderno',
                  style: TextStyle(
                    color: MoscaroTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final c in _colors)
                      GestureDetector(
                        onTap: () => setState(() => _selectedColor = c),
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _selectedColor.toARGB32() == c.toARGB32()
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 2.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Ícone temático',
                  style: TextStyle(
                    color: MoscaroTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final iconKey in _icons)
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _selectedIconKey = iconKey),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _selectedIconKey == iconKey
                                ? accent.withValues(alpha: 0.22)
                                : (isLight
                                    ? Colors.black.withValues(alpha: 0.05)
                                    : Colors.white.withValues(alpha: 0.06)),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _selectedIconKey == iconKey
                                  ? accent
                                  : (isLight
                                      ? Colors.black12
                                      : Colors.white.withValues(alpha: 0.12)),
                            ),
                          ),
                          child: SvgIcon(
                            name: iconKey,
                            size: 18,
                            color: _selectedIconKey == iconKey
                                ? accent
                                : textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        'Cancelar',
                        style: TextStyle(color: MoscaroTokens.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () {
                        widget.onSave(_selectedColor, _selectedIconKey);
                        Navigator.of(context).pop();
                      },
                      child: const Text('Salvar'),
                    ),
                  ],
                ),
              ],
            ),
          ).moscaroV2(borderRadius: 20),
        ),
      );
  }
}
