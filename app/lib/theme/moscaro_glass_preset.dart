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
              .clamp(0.02, 0.28),
        );

    return LiquidGlassSettings(
      visibility: visibility.clamp(0.0, 1.0),
      blur: hasShaderBackdrop
          ? (lgBlur * 0.36).clamp(2.8, 7.0)
          : (lgBlur * 0.65).clamp(5.0, 14.0),
      thickness: isEconomy ? 10.0 : lgLens.clamp(10.0, 14.0),
      glassColor: effectiveGlassColor,
      // No Impeller (iOS 27), lightIntensity/ambientStrength > 0 ativam o bloco
      // legado de specular duro (multiplicado por 3x * thicknessScale), criando o
      // contorno branco grosseiro e serrilhado em 1x DPR. Zerá-los deixa o rimLight
      // nativo do iOS 27 + fresnel suave cuidarem da borda com suavidade.
      lightIntensity: 0.0,
      ambientStrength: 0.0,
      ambientRim: 0.0,
      fresnelStrength: isLight ? 0.14 : 0.18,
      rimShade: 0.0,
      rimLight: (lgLight * (isLight ? 0.24 : 0.28)).clamp(0.12, 0.28),
      chromaticAberration: isEconomy ? 0.0 : 0.012,
      refractiveIndex: isEconomy ? 1.08 : 1.14,
      specularSharpness: GlassSpecularSharpness.soft,
      saturation: activeTheme.liquidGlassVibrancy ? 1.26 : 1.0,
      bodyMode: GlassBodyMode.clear,
    );
  }

  /// Parâmetros unificados para todas as lentes/botões ativos em vidro colorido de ponta a ponta.
  ///
  /// Calibrado para contornos finos e translúcidos (sem glare branco estourado em fundos escuros
  /// e sem aspecto leitoso quando a cor ativa é branca ou muito clara).
  static LiquidGlassSettings activeLens({
    required Color tintColor,
    double? tintOpacity,
  }) {
    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final bool isLight = MoscaroTokens.isLight;
    final bool isEconomy = activeTheme.liquidGlassEconomy;
    final bool isVeryBrightTint = tintColor.computeLuminance() > 0.72;
    final double baseAlpha = tintOpacity ?? (isLight ? 0.16 : 0.14);
    final double alpha = (isVeryBrightTint ? (baseAlpha * 0.45) : baseAlpha)
        .clamp(0.05, 0.28);

    return LiquidGlassSettings.ios26Indicator.copyWith(
      glassColor: tintColor.withValues(alpha: alpha),
      blur: isEconomy ? 1.0 : 1.5,
      refractiveIndex: isEconomy ? 1.12 : 1.17,
      chromaticAberration: isEconomy ? 0.0 : (isVeryBrightTint ? 0.008 : 0.015),
      thickness: isEconomy ? 14.0 : (isVeryBrightTint ? 16.0 : 22.0),
      lightIntensity: isVeryBrightTint ? 0.0 : 0.16,
      ambientStrength: isVeryBrightTint ? 0.0 : 0.06,
      ambientRim: 0.0,
      fresnelStrength: isVeryBrightTint ? 0.22 : 0.45,
      rimShade: 0.0,
      rimLight: isVeryBrightTint ? 0.28 : 0.52,
      specularSharpness: GlassSpecularSharpness.soft,
      saturation: activeTheme.liquidGlassVibrancy ? 1.22 : 1.0,
      bodyMode: GlassBodyMode.clear,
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
        ? (isHovered ? 0.20 : 0.13)
        : (isLight ? (isHovered ? 0.07 : 0.03) : (isHovered ? 0.09 : 0.04));

    return LiquidGlassSettings.ios26Indicator.copyWith(
      blur: isEconomy ? 1.0 : 1.5,
      thickness: isEconomy ? 14.0 : 22.0,
      glassColor: baseTint.withValues(alpha: alpha),
      lightIntensity: isHovered ? 0.24 : 0.16,
      ambientStrength: isHovered ? 0.10 : 0.06,
      ambientRim: 0.0,
      fresnelStrength: isHovered ? 0.58 : 0.45,
      rimShade: 0.0,
      rimLight: isHovered ? 0.68 : 0.52,
      chromaticAberration: isEconomy ? 0.0 : 0.015,
      refractiveIndex: isEconomy ? 1.12 : 1.17,
      specularSharpness: GlassSpecularSharpness.soft,
      saturation: activeTheme.liquidGlassVibrancy ? 1.22 : 1.0,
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
    final bool hasShaderBackdrop = ui.ImageFilter.isShaderFilterSupported;

    return GlassThemeData.simple(
      style: GlassStyle.ios27,
      quality: MoscaroGlassQuality.current,
      brightness: isLight ? Brightness.light : Brightness.dark,
      blur: hasShaderBackdrop
          ? (lgBlur * 0.3).clamp(2.0, 5.5)
          : (lgBlur * 0.6).clamp(4.0, 12.0),
      thickness: isEconomy ? 10.0 : lgLens.clamp(10.0, 14.0),
      chromaticAberration: isEconomy ? 0.0 : 0.008,
      lightIntensity: 0.0,
      ambientStrength: 0.0,
      refractiveIndex: isEconomy ? 1.08 : 1.12,
      saturation: activeTheme.liquidGlassVibrancy ? 1.25 : 1.0,
    );
  }
}
