import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_glass_preset.dart';

/// Componente de Controle Deslizante (Slider) estilizado no padrão Moscaro v2 Pro Max.
class SettingsSliderTile extends StatefulWidget {
  final String title;
  final String description;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String Function(double)? formatValue;
  final ValueChanged<double> onChanged;

  const SettingsSliderTile({
    super.key,
    required this.title,
    required this.description,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    this.formatValue,
    required this.onChanged,
  });

  @override
  State<SettingsSliderTile> createState() => _SettingsSliderTileState();
}

class _SettingsSliderTileState extends State<SettingsSliderTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final textPrimary = MoscaroTokens.textPrimary;
    final textSecondary = MoscaroTokens.textSecondary;

    final displayStr = widget.formatValue != null
        ? widget.formatValue!(widget.value)
        : widget.value.toStringAsFixed(1);

    final minStr = widget.formatValue != null ? widget.formatValue!(widget.min) : widget.min.toStringAsFixed(0);
    final maxStr = widget.formatValue != null ? widget.formatValue!(widget.max) : widget.max.toStringAsFixed(0);

    final valueBadgeText = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Text(
        displayStr,
        style: TextStyle(
          color: textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          fontFamily: 'monospace',
        ),
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.description,
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                theme.enableLiquidGlass
                    ? AdaptiveGlass(
                        shape: const LiquidRoundedSuperellipse(borderRadius: 20),
                        settings: MoscaroGlassPreset.activeLens(
                          tintColor: accent,
                        ),
                        quality: MoscaroGlassQuality.current,
                        child: valueBadgeText,
                      )
                    : Container(
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.45),
                            width: 1.0,
                          ),
                        ),
                        child: valueBadgeText,
                      ),
              ],
            ),
            const SizedBox(height: 12),
            GlassSlider(
              value: widget.value.clamp(widget.min, widget.max),
              min: widget.min,
              max: widget.max,
              divisions: widget.divisions,
              onChanged: widget.onChanged,
              activeColor: accent,
              quality: MoscaroGlassQuality.current,
              useOwnLayer: false,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    minStr,
                    style: TextStyle(
                      color: textSecondary.withValues(alpha: 0.6),
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                  Text(
                    maxStr,
                    style: TextStyle(
                      color: textSecondary.withValues(alpha: 0.6),
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ).moscaroV2(
          borderRadius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          borderColor: _isHovered
              ? accent.withValues(alpha: 0.45)
              : (isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow),
          borderWidth: 1.1,
        ),
      ),
    );
  }
}
