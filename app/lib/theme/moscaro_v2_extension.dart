import 'dart:ui' as ui;
import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import '../services/diagnostics_override_controller.dart';
import 'moscaro_theme_controller.dart';
import 'moscaro_v2_tokens.dart';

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
  }) {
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
        color: effectiveBgColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: effectiveBorderColor,
          width: borderWidth,
        ),
        boxShadow: customShadows ?? defaultShadows,
      ),
      child: this,
    );

    if (computedBlur > 0) {
      if (useLiquidGlass) {
        final double lgBlur = activeTheme.liquidGlassBlur.clamp(0.0, 25.0);
        final double lgLens = activeTheme.liquidGlassLens.clamp(0.0, 30.0);
        final double lgLight = activeTheme.liquidGlassLightStrength.clamp(0.0, 1.0);
        return RepaintBoundary(
          child: DrawBackdrop(
            backdrop: nativeBackdrop,
            shape: () => RoundedRectangle(borderRadius),
            quality: activeTheme.liquidGlassEconomy
                ? GlassQuality.plain
                : GlassQuality.liquid,
            highlight: lgLight > 0.01
                ? () => Highlight(alpha: lgLight, width: 0.7)
                : null,
            effects: (scope) {
              if (activeTheme.liquidGlassVibrancy) {
                scope.vibrancy();
              }
              if (lgBlur > 0) {
                scope.blur(lgBlur);
              }
              if (lgLens > 0) {
                scope.lens(lgLens, lgLens * 2.5);
              }
            },
            child: styledBox,
          ),
        );
      }
      final filter = getCachedBlurFilter(computedBlur);
      return RepaintBoundary(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: BackdropFilter.grouped(
            filter: filter,
            child: styledBox,
          ),
        ),
      );
    }

    return ClipRRect(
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

