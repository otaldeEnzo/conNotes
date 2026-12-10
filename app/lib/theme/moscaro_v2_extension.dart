import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../services/diagnostics_override_controller.dart';
import 'moscaro_theme_controller.dart';
import 'moscaro_glass_preset.dart';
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

  /// Resolve settings and layer ownership for nested glass controls so children
  /// inside `.moscaroV2()` reuse the parent backdrop blur without stacked layers.
  static ({
    LiquidGlassSettings settings,
    bool useOwnLayer,
    bool allowElevation,
  }) resolveNestedLayer(
    BuildContext context,
    LiquidGlassSettings settings, {
    bool? useOwnLayerOverride,
  }) {
    final inherited =
        context.dependOnInheritedWidgetOfExactType<InheritedLiquidGlass>();
    final bool avoidsRefraction = inherited?.avoidsRefraction ?? false;
    final bool ancestorBlur = inherited?.isBlurProvidedByAncestor ?? false;
    final bool insideGlassContainer = avoidsRefraction || ancestorBlur;
    final bool ownLayer = useOwnLayerOverride ?? !insideGlassContainer;
    final bool elevate = !ownLayer && ancestorBlur;
    final resolvedSettings = (elevate && !avoidsRefraction)
        ? settings.copyWith(blur: inherited!.settings.blur)
        : settings;
    return (
      settings: resolvedSettings,
      useOwnLayer: ownLayer,
      allowElevation: elevate,
    );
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

    final superellipseShape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(borderRadius),
    );

    Widget styledBox = Container(
      padding: padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: useLiquidGlass
          ? null
          : BoxDecoration(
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
        final bool hasShadow = customShadows != null || isLight;
        final Color fgBorderColor = borderColor ??
            (isLight
                ? Colors.black.withValues(alpha: 0.09)
                : Colors.white.withValues(alpha: 0.14));
        final double fgBorderWidth = borderColor != null ? borderWidth : 1.0;

        final surfaceQuality = activeTheme.liquidGlassEconomy
            ? GlassQuality.standard
            : GlassQuality.premium;
        final surfaceSettings = MoscaroGlassPreset.surface(
          glassColor: effectiveBgColor,
          visibility: clampedVisibility,
        );
        Widget glass = AdaptiveGlass(
          useOwnLayer: useOwnLayer,
          quality: surfaceQuality,
          allowElevation: false,
          shape: LiquidRoundedSuperellipse(
            borderRadius: borderRadius,
          ),
          settings: surfaceSettings,
          child: InheritedLiquidGlass(
            settings: surfaceSettings,
            quality: surfaceQuality,
            isBlurProvidedByAncestor: true,
            avoidsRefraction: true,
            child: styledBox,
          ),
        );

        // Borda vetorial anti-aliased sobreposta com a mesma geometria superellipse
        // para superfícies independentes (ou quando borderColor explícita é passada),
        // preservando a fusão líquida contínua em grupos LiquidGlassBlendGroup (useOwnLayer: false).
        if (useOwnLayer || borderColor != null) {
          glass = DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(borderRadius),
                side: BorderSide(
                  color: fgBorderColor,
                  width: fgBorderWidth,
                ),
              ),
            ),
            child: glass,
          );
        }

        if (hasShadow) {
          return RepaintBoundary(
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: superellipseShape,
                shadows: customShadows ?? defaultShadows,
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

