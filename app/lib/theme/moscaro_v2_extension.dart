import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../services/diagnostics_override_controller.dart';
import 'moscaro_theme_controller.dart';
import 'moscaro_v2_tokens.dart';

/// Helper centralizado para determinar a qualidade de vidro ativa (`GlassQuality`)
/// respeitando a escolha do usuário entre Frosted (`minimal`), Economia (`standard`) e Liquid (`premium`).
abstract final class MoscaroGlassQuality {
  static GlassQuality get current {
    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final bool useLiquid = activeTheme.enableLiquidGlass;
    if (!useLiquid) return GlassQuality.minimal;
    return activeTheme.liquidGlassEconomy
        ? GlassQuality.standard
        : GlassQuality.premium;
  }
}

/// Gerenciador Singleton de Shaders GLSL de Alta Performance (Dual Kawase Blur).
/// Shader Manager Singleton para carregar o Dual Kawase Shader em GPUs suportadas.
class MoscaroBlurShaderManager {
  static final MoscaroBlurShaderManager instance = MoscaroBlurShaderManager._();
  MoscaroBlurShaderManager._();

  ui.FragmentProgram? _program;

  Future<void> init() async {
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/dual_kawase_blur.frag');
    } catch (_) {
      // Fallback gracioso para ImageFilter.blur nativo caso a plataforma não suporte shaders de fragmento
    }
  }

  ui.FragmentShader? createShader() {
    if (_program == null) return null;
    return _program!.fragmentShader();
  }
}

/// Design System Centralizado `moscaro-v2`
/// Extensão universal aplicável a qualquer componente Flutter com suporte a Dark & Light Glass e aceleração Dual Kawase.
extension MoscaroV2Extension on Widget {
  Widget moscaroV2({
    double borderRadius = MoscaroTokens.radiusPanel,
    double? blurSigma,
    bool enableBlur = true,
    Color? backgroundColor,
    Color? borderColor,
    double borderWidth = MoscaroTokens.borderWidthSubtle,
    EdgeInsetsGeometry? padding,
    List<BoxShadow>? customShadows,
    BackdropKey? backdropGroupKey,
    double visibility = 1.0,
    bool useOwnLayer = true,
  }) {
    final double clampedVisibility = visibility.clamp(0.0, 1.0);
    final bool bypass = DiagnosticsOverrideController.instance.bypassBackdropFilter;
    final effectiveBlurSigma = blurSigma ?? MoscaroTokens.blurSigma;
    final double computedBlur = (!bypass && enableBlur && effectiveBlurSigma > 0) ? effectiveBlurSigma : 0.0;
    final isLight = MoscaroTokens.isLight;

    final activeTheme = MoscaroThemeController.instance.currentTheme;
    final bool useLiquidGlass = computedBlur > 0 && activeTheme.enableLiquidGlass;
    final effectiveBgColor = backgroundColor ??
        (useLiquidGlass
            ? MoscaroTokens.glassTint.withValues(
                alpha: (MoscaroTokens.glassTint.a * (activeTheme.liquidGlassOpacity / 0.24)).clamp(0.02, 0.85),
              )
            : MoscaroTokens.glassTint);
    final effectiveBorderColor = borderColor ?? (isLight ? MoscaroTokens.borderSubtle : MoscaroTokens.borderGlow);

    final defaultShadows = [
      BoxShadow(
        color: isLight
            ? const Color(0x180F172A)
            : Colors.black.withValues(alpha: 0.45),
        blurRadius: isLight ? 20 : 24,
        spreadRadius: -2,
        offset: isLight ? const Offset(0, 8) : const Offset(0, 12),
      ),
    ];

    Widget styledBox = Container(
      padding: padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: useLiquidGlass ? Colors.transparent : effectiveBgColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: useLiquidGlass && borderColor == null
            ? null
            : Border.all(
                color: effectiveBorderColor,
                width: borderWidth,
              ),
        boxShadow: useLiquidGlass ? null : (customShadows ?? defaultShadows),
      ),
      child: this,
    );

    if (computedBlur > 0) {
      if (useLiquidGlass) {
        final double lgBlur = activeTheme.liquidGlassBlur.clamp(0.0, 25.0);
        final double lgLens = activeTheme.liquidGlassLens.clamp(0.0, 30.0);
        final double lgLight = activeTheme.liquidGlassLightStrength.clamp(0.0, 1.0);
        final bool hasShaderBackdrop = ui.ImageFilter.isShaderFilterSupported;
        final bool hasShadow = customShadows != null || isLight;
        final Widget glass = AdaptiveGlass(
              useOwnLayer: useOwnLayer,
              quality: activeTheme.liquidGlassEconomy
                  ? GlassQuality.standard
                  : GlassQuality.premium,
              allowElevation: false,
              shape: LiquidRoundedSuperellipse(
                borderRadius: borderRadius,
              ),
              settings: LiquidGlassSettings(
                visibility: clampedVisibility,
                blur: hasShaderBackdrop
                    ? (lgBlur * 0.3).clamp(2.0, 5.5)
                    : (lgBlur * 0.6).clamp(4.0, 12.0),
                thickness: activeTheme.liquidGlassEconomy
                    ? 12.0
                    : lgLens.clamp(18.0, 32.0),
                glassColor: effectiveBgColor,
                lightIntensity: lgLight.clamp(0.55, 1.0),
                ambientStrength: activeTheme.liquidGlassEconomy ? 0.15 : 0.35,
                ambientRim: activeTheme.liquidGlassEconomy ? 0.15 : 0.35,
                chromaticAberration: activeTheme.liquidGlassEconomy ? 0.0 : 0.025,
                refractiveIndex: activeTheme.liquidGlassEconomy ? 1.15 : 1.35,
                saturation: activeTheme.liquidGlassVibrancy ? 1.25 : 1.0,
                bodyMode: GlassBodyMode.clear,
              ),
              child: styledBox,
            );
        if (hasShadow) {
          return RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(borderRadius),
                boxShadow: customShadows ?? defaultShadows,
              ),
              child: glass,
            ),
          );
        }
        return glass;
      }
      final filter = getCachedBlurFilter(computedBlur);
      Widget frosted = RepaintBoundary(
        child: ClipRRect(
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(borderRadius),
          child: BackdropFilter.grouped(
            filter: filter,
            child: styledBox,
          ),
        ),
      );
      if (clampedVisibility < 1.0) {
        frosted = Opacity(opacity: clampedVisibility, child: frosted);
      }
      return frosted;
    }

    return ClipRRect(
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(borderRadius),
      child: styledBox,
    );
  }

  static final Map<int, ui.ImageFilter> _blurFilterCache = {};

  static ui.ImageFilter getCachedBlurFilter(double blur) {
    final key = (blur * 10).round();
    return _blurFilterCache.putIfAbsent(
      key,
      () => ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
    );
  }
}

