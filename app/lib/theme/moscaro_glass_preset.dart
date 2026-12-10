import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'moscaro_theme_controller.dart';
import 'moscaro_v2_extension.dart';
import 'moscaro_v2_tokens.dart';

/// Fonte única de verdade para todos os parâmetros de Liquid Glass do conNotes.
///
/// Qualquer ajuste feito aqui propaga automaticamente para:
/// - Superfícies `.moscaroV2()` (toolbar, sub-barras, sidebars, popovers, modais, cards)
/// - `MovableToolbarContainer` (`LiquidGlassLayer`)
/// - Lentes ativas deslizantes (`ToolbarPill`, `MoscaroLiquidPillSelector`, `NoteTabBar`)
/// - Widgets nativos da lib (`GlassSlider`, `GlassSwitch`, `GlassButton`, etc.) via `GlassTheme` global
class MoscaroGlassPreset {
  MoscaroGlassPreset._();

  /// Parâmetros unificados para todas as superfícies de vidro (barras, painéis, modais).
  static LiquidGlassSettings surface({
    Color? glassColor,
    double visibility = 1.0,
  }) {
    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final bool isLight = MoscaroTokens.isLight;
    final bool isEconomy = activeTheme.liquidGlassEconomy;
    final double lgBlur = activeTheme.liquidGlassBlur.clamp(0.0, 25.0);
    final double lgLens = activeTheme.liquidGlassLens.clamp(0.0, 30.0);
    final double lgLight = activeTheme.liquidGlassLightStrength.clamp(0.0, 1.0);
    final bool hasShaderBackdrop = ui.ImageFilter.isShaderFilterSupported;

    final Color effectiveGlassColor = glassColor ??
        MoscaroTokens.glassTint.withValues(
          alpha: (MoscaroTokens.glassTint.a * (activeTheme.liquidGlassOpacity / 0.24))
              .clamp(0.02, 0.85),
        );

    return LiquidGlassSettings(
      visibility: visibility.clamp(0.0, 1.0),
      blur: hasShaderBackdrop
          ? (lgBlur * 0.36).clamp(2.8, 7.0)
          : (lgBlur * 0.65).clamp(5.0, 14.0),
      thickness: isEconomy ? 12.0 : lgLens.clamp(26.0, 32.0),
      glassColor: effectiveGlassColor,
      lightIntensity: lgLight.clamp(0.55, 0.85),
      ambientStrength: isLight ? 0.12 : 0.16,
      ambientRim: isLight ? 0.08 : 0.10,
      rimShade: isEconomy ? 0.0 : (isLight ? 0.16 : 0.24),
      rimLight: isLight ? 0.36 : 0.46,
      chromaticAberration: isEconomy ? 0.0 : 0.028,
      refractiveIndex: isEconomy ? 1.14 : 1.26,
      specularSharpness:
          isEconomy ? GlassSpecularSharpness.soft : GlassSpecularSharpness.medium,
      saturation: activeTheme.liquidGlassVibrancy ? 1.30 : 1.0,
      bodyMode: GlassBodyMode.clear,
    );
  }

  /// Parâmetros unificados para todas as lentes/botões ativos em vidro colorido de ponta a ponta.
  ///
  /// Usa base `ios26Indicator` (sem hairline preto) com volume Beer-Lambert colorido
  /// no shader `interactive_indicator.frag` e bordas suaves anti-aliased multi-DPR.
  static LiquidGlassSettings activeLens({
    required Color tintColor,
    double? tintOpacity,
  }) {
    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final bool isLight = MoscaroTokens.isLight;
    final bool isEconomy = activeTheme.liquidGlassEconomy;
    final double alpha = (tintOpacity ?? (isLight ? 0.24 : 0.28)).clamp(0.0, 1.0);

    return LiquidGlassSettings.ios26Indicator.copyWith(
      glassColor: tintColor.withValues(alpha: alpha),
      refractiveIndex: isEconomy ? 1.16 : 1.22,
      chromaticAberration: isEconomy ? 0.0 : 0.04,
      thickness: 28,
      fresnelStrength: 0.75,
      ambientRim: 0.0,
      rimShade: 0.0,
      rimLight: 0.65,
      lightIntensity: 0.85,
      specularSharpness: GlassSpecularSharpness.soft,
    );
  }

  /// Parâmetros unificados para botões Liquid Glass neutros/inativos (ex: Copiar, Plotar, Configurações).
  static LiquidGlassSettings buttonSurface({
    Color? tintColor,
    bool isHovered = false,
  }) {
    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final bool isLight = MoscaroTokens.isLight;
    final bool isEconomy = activeTheme.liquidGlassEconomy;
    final Color baseTint = tintColor ?? (isLight ? Colors.black : Colors.white);
    final double alpha = tintColor != null
        ? (isHovered ? 0.22 : 0.14)
        : (isLight ? (isHovered ? 0.09 : 0.05) : (isHovered ? 0.14 : 0.08));

    return LiquidGlassSettings(
      blur: isEconomy ? 2.0 : 3.5,
      thickness: isEconomy ? 10.0 : 14.0,
      glassColor: baseTint.withValues(alpha: alpha),
      lightIntensity: isHovered ? 0.65 : 0.50,
      ambientStrength: isLight ? 0.08 : 0.10,
      ambientRim: 0.0,
      rimShade: 0.0,
      rimLight: isHovered ? 0.28 : 0.18,
      chromaticAberration: isEconomy ? 0.0 : 0.01,
      refractiveIndex: isEconomy ? 1.12 : 1.16,
      specularSharpness: GlassSpecularSharpness.soft,
      saturation: activeTheme.liquidGlassVibrancy ? 1.18 : 1.0,
      bodyMode: GlassBodyMode.clear,
    );
  }

  /// Tema global injetado na raiz (`main.dart`) para que widgets nativos da biblioteca
  /// (`GlassSlider`, `GlassSwitch`, `GlassButton`, etc.) herdem automaticamente o padrão Moscaro.
  static GlassThemeData globalGlassTheme() {
    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final bool isLight = MoscaroTokens.isLight;
    final bool isEconomy = activeTheme.liquidGlassEconomy;
    final double lgBlur = activeTheme.liquidGlassBlur.clamp(0.0, 25.0);
    final double lgLens = activeTheme.liquidGlassLens.clamp(0.0, 30.0);
    final double lgLight = activeTheme.liquidGlassLightStrength.clamp(0.0, 1.0);
    final bool hasShaderBackdrop = ui.ImageFilter.isShaderFilterSupported;

    return GlassThemeData.simple(
      style: GlassStyle.ios26,
      quality: MoscaroGlassQuality.current,
      brightness: isLight ? Brightness.light : Brightness.dark,
      blur: hasShaderBackdrop
          ? (lgBlur * 0.3).clamp(2.0, 5.5)
          : (lgBlur * 0.6).clamp(4.0, 12.0),
      thickness: isEconomy ? 12.0 : lgLens.clamp(18.0, 30.0),
      chromaticAberration: isEconomy ? 0.0 : 0.012,
      lightIntensity: lgLight.clamp(0.45, 0.72),
      ambientStrength: isLight ? 0.10 : 0.14,
      refractiveIndex: isEconomy ? 1.14 : 1.18,
      saturation: activeTheme.liquidGlassVibrancy ? 1.25 : 1.0,
    );
  }
}
