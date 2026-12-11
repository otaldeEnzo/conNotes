import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/theme_models.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/moscaro_v2_tokens.dart';
import 'canvas_layers.dart';

enum CanvasBackgroundType { dotGrid, pautado, isometric, emBranco }

/// Engine de Renderização 2D do Canvas Infinito com suporte a Pautas de Caderno,
/// Grid Isométrico Rígido, Temas Dinâmicos e Texturas Procedurais STEM.
class CanvasDotGridPainter extends CustomPainter {
  static Float32List _rawPointsBuffer = Float32List(16384 * 2);
  static Float32List _linesBuffer = Float32List(16384 * 4);
  static Float32List _majorLinesBuffer = Float32List(4096 * 4);
  static final Paint _dotPaint = Paint()..strokeCap = StrokeCap.round;
  static final Paint _bgPaint = Paint();
  static final Paint _linePaint = Paint();
  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Path _evenRectsPath = Path();
  static final Path _oddRectsPath = Path();
  static ui.Shader? _cachedBgShader;
  static int? _cachedBgShaderHash;

  static void _ensureRawPointsBufferSize(int requiredFloats) {
    if (_rawPointsBuffer.length < requiredFloats) {
      int newLen = _rawPointsBuffer.length * 2;
      while (newLen < requiredFloats) {
        newLen *= 2;
      }
      _rawPointsBuffer = Float32List(newLen);
    }
  }

  static void _ensureLinesBufferSize(int requiredFloats) {
    if (_linesBuffer.length < requiredFloats) {
      int newLen = _linesBuffer.length * 2;
      while (newLen < requiredFloats) {
        newLen *= 2;
      }
      _linesBuffer = Float32List(newLen);
    }
  }

  static void _ensureMajorLinesBufferSize(int requiredFloats) {
    if (_majorLinesBuffer.length < requiredFloats) {
      int newLen = _majorLinesBuffer.length * 2;
      while (newLen < requiredFloats) {
        newLen *= 2;
      }
      _majorLinesBuffer = Float32List(newLen);
    }
  }
  final Offset panOffset;
  final double zoomScale;
  final ValueNotifier<Offset>? panNotifier;
  final ValueNotifier<double>? zoomNotifier;
  final MoscaroThemeController? themeController;
  final Offset? mousePosition;
  final CanvasBackgroundType backgroundType;
  final CanvasBackgroundType? previousBackgroundType;
  final ValueNotifier<double>? transitionNotifier;
  final ValueNotifier<double>? spacingNotifier;
  final bool isDrawing;
  final double gridSpacing;
  final bool enableMouseGlow;
  final double mouseGlowRadius;
  final ThemeDefinition theme;
  final CanvasBackgroundMode backgroundMode;
  final Color customSolidColor;
  final Color customGradientStart;
  final Color customGradientEnd;
  final CanvasTextureType textureType;

  CanvasDotGridPainter({
    required this.panOffset,
    required this.zoomScale,
    this.panNotifier,
    this.zoomNotifier,
    this.themeController,
    required this.mousePosition,
    required this.backgroundType,
    this.previousBackgroundType,
    this.transitionNotifier,
    this.spacingNotifier,
    this.isDrawing = false,
    this.gridSpacing = 28.0,
    this.enableMouseGlow = true,
    this.mouseGlowRadius = 120.0,
    this.theme = ThemeDefinition.moscaroCyan,
    this.backgroundMode = CanvasBackgroundMode.preset,
    this.customSolidColor = const Color(0xFF070B14),
    this.customGradientStart = const Color(0xFF0C1B2E),
    this.customGradientEnd = const Color(0xFF060B12),
    this.textureType = CanvasTextureType.none,
    super.repaint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final effPan = panNotifier?.value ?? panOffset;
    final effZoom = zoomNotifier?.value ?? zoomScale;
    final effTheme = themeController?.currentTheme ?? theme;
    final effBgModeSetting = themeController?.backgroundMode ?? backgroundMode;
    final effSolidColor = themeController?.customSolidColor ?? customSolidColor;
    final effGradStart = themeController?.customGradientStart ?? customGradientStart;
    final effGradEnd = themeController?.customGradientEnd ?? customGradientEnd;
    final effTexture = themeController?.textureType ?? textureType;

    // 1. Fundo do Canvas (Suporte a Cor Sólida, Gradiente, Wallpapers STEM, Imagem ou Preset Oficial)
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);

    final effectiveBgMode = effTheme.isCustom ? effTheme.bgMode : effBgModeSetting;

    if (effectiveBgMode == CanvasBackgroundMode.solidColor) {
      _bgPaint.shader = null;
      _bgPaint.color = effTheme.isCustom ? effTheme.backgroundSurface : effSolidColor;
      canvas.drawRect(rect, _bgPaint);
    } else if (effectiveBgMode == CanvasBackgroundMode.customImage) {
      // Deixa a camada do painter transparente para que a imagem do disco (Renderizada na Camada 0) fique visível
      _bgPaint.shader = null;
      _bgPaint.color = Colors.transparent;
      canvas.drawRect(rect, _bgPaint);
    } else if (effectiveBgMode == CanvasBackgroundMode.stemWallpaper) {
      _paintStemWallpaperBackground(canvas, rect, effTheme);
    } else if (effectiveBgMode == CanvasBackgroundMode.gradient ||
        (effTheme.gradientColors != null && effTheme.gradientColors!.length >= 2 && effTheme.isCustom) ||
        effTheme.bgMode == CanvasBackgroundMode.gradient) {
      final colorsHash = effTheme.gradientColors != null ? Object.hashAll(effTheme.gradientColors!) : 0;
      final hash = Object.hash(
        size.width,
        size.height,
        effTheme.isCustom ? effTheme.customId : effTheme.preset,
        effectiveBgMode,
        effGradStart.toARGB32(),
        effGradEnd.toARGB32(),
        colorsHash,
      );
      if (_cachedBgShaderHash != hash || _cachedBgShader == null) {
        final List<Color> colors = (effTheme.gradientColors != null && effTheme.gradientColors!.length >= 2)
            ? effTheme.gradientColors!
            : (effTheme.effectiveGradientColors.length >= 2
                ? effTheme.effectiveGradientColors
                : [effGradStart, effGradEnd]);
        
        final List<double> stops = (effTheme.gradientStops != null && effTheme.gradientStops!.length == colors.length)
            ? effTheme.gradientStops!
            : (effTheme.effectiveGradientStops.length == colors.length
                ? effTheme.effectiveGradientStops
                : [
                    for (int i = 0; i < colors.length; i++) i / (colors.length - 1)
                  ]);

        _cachedBgShader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
          stops: stops,
        ).createShader(rect);
        _cachedBgShaderHash = hash;
      }
      _bgPaint.shader = _cachedBgShader;
      canvas.drawRect(rect, _bgPaint);
    } else {
      final hash = Object.hash(
        size.width,
        size.height,
        effTheme.isCustom ? effTheme.customId : effTheme.preset,
        effTheme.backgroundDeep.toARGB32(),
        effTheme.backgroundSurface.toARGB32(),
        'radial',
      );
      if (_cachedBgShaderHash != hash || _cachedBgShader == null) {
        _cachedBgShader = RadialGradient(
          center: Alignment.center,
          radius: 1.4,
          colors: [effTheme.backgroundDeep, effTheme.backgroundSurface],
          stops: const [0.0, 1.0],
        ).createShader(rect);
        _cachedBgShaderHash = hash;
      }
      _bgPaint.shader = _cachedBgShader;
      canvas.drawRect(rect, _bgPaint);
    }

    // Salva o estado do Canvas e aplica a transformação mundial (World Space)
    canvas.save();
    canvas.translate(effPan.dx, effPan.dy);
    canvas.scale(effZoom);

    final double worldLeft = -effPan.dx / effZoom;
    final double worldTop = -effPan.dy / effZoom;
    final double worldRight = (size.width - effPan.dx) / effZoom;
    final double worldBottom = (size.height - effPan.dy) / effZoom;
    final double effSpacing = spacingNotifier?.value ?? gridSpacing;
    final double t = (transitionNotifier?.value ?? 1.0).clamp(0.0, 1.0);
    final CanvasBackgroundType? prevType = previousBackgroundType;

    void paintPatternForType(CanvasBackgroundType type, double alpha) {
      if (alpha <= 0.005) return;
      final bool needsLayer = alpha < 0.995;
      if (needsLayer) {
        canvas.saveLayer(
          null,
          Paint()..color = Color.fromARGB((alpha * 255).round(), 255, 255, 255),
        );
      }
      if (effTexture != CanvasTextureType.none && type != CanvasBackgroundType.emBranco) {
        _paintTextureOverlay(canvas, worldLeft, worldTop, worldRight, worldBottom, effTexture, effTheme);
      }
      if (type == CanvasBackgroundType.dotGrid) {
        _paintDotGrid(canvas, worldLeft, worldTop, worldRight, worldBottom, effZoom, effTheme, effSpacing);
      } else if (type == CanvasBackgroundType.pautado) {
        _paintPautadoNotebook(canvas, worldLeft, worldTop, worldRight, worldBottom, effZoom, effTheme, effSpacing);
      } else if (type == CanvasBackgroundType.isometric) {
        _paintIsometricLattice(canvas, worldLeft, worldTop, worldRight, worldBottom, effZoom, effTheme, effSpacing);
      }
      if (type != CanvasBackgroundType.emBranco) {
        _paintNotebookMarginAndHeader(canvas, worldLeft, worldTop, worldRight, worldBottom, effZoom, effTheme);
        _paintOriginBoundaries(canvas, worldLeft, worldTop, worldRight, worldBottom, effZoom, effTheme);
      }
      if (needsLayer) {
        canvas.restore();
      }
    }

    if (prevType != null && prevType != backgroundType && t < 1.0) {
      paintPatternForType(prevType, 1.0 - t);
      paintPatternForType(backgroundType, t);
    } else {
      paintPatternForType(backgroundType, 1.0);
    }

    canvas.restore();
  }

  void _paintTextureOverlay(
    Canvas canvas,
    double left,
    double top,
    double right,
    double bottom,
    CanvasTextureType effTexture,
    ThemeDefinition effTheme,
  ) {
    switch (effTexture) {
      case CanvasTextureType.graphPaper:
        const double minorSpacing = 8.0;
        const double majorSpacing = 40.0;
        final minorColor = effTheme.accentPrimary.withValues(alpha: 0.05);
        final majorColor = effTheme.accentPrimary.withValues(alpha: 0.15);

        final startX = (left / minorSpacing).floor() * minorSpacing;
        final startY = (top / minorSpacing).floor() * minorSpacing;

        int minorCount = 0;
        int majorCount = 0;

        for (double x = startX; x <= right; x += minorSpacing) {
          final isMajor = (x.round() % majorSpacing.round()).abs() < 0.5;
          if (isMajor) {
            if (majorCount + 4 > _majorLinesBuffer.length) {
              _ensureMajorLinesBufferSize(_majorLinesBuffer.length * 2);
            }
            _majorLinesBuffer[majorCount++] = x;
            _majorLinesBuffer[majorCount++] = top;
            _majorLinesBuffer[majorCount++] = x;
            _majorLinesBuffer[majorCount++] = bottom;
          } else {
            if (minorCount + 4 > _linesBuffer.length) {
              _ensureLinesBufferSize(_linesBuffer.length * 2);
            }
            _linesBuffer[minorCount++] = x;
            _linesBuffer[minorCount++] = top;
            _linesBuffer[minorCount++] = x;
            _linesBuffer[minorCount++] = bottom;
          }
        }
        for (double y = startY; y <= bottom; y += minorSpacing) {
          final isMajor = (y.round() % majorSpacing.round()).abs() < 0.5;
          if (isMajor) {
            if (majorCount + 4 > _majorLinesBuffer.length) {
              _ensureMajorLinesBufferSize(_majorLinesBuffer.length * 2);
            }
            _majorLinesBuffer[majorCount++] = left;
            _majorLinesBuffer[majorCount++] = y;
            _majorLinesBuffer[majorCount++] = right;
            _majorLinesBuffer[majorCount++] = y;
          } else {
            if (minorCount + 4 > _linesBuffer.length) {
              _ensureLinesBufferSize(_linesBuffer.length * 2);
            }
            _linesBuffer[minorCount++] = left;
            _linesBuffer[minorCount++] = y;
            _linesBuffer[minorCount++] = right;
            _linesBuffer[minorCount++] = y;
          }
        }

        if (minorCount > 0) {
          _linePaint
            ..color = minorColor
            ..strokeWidth = 0.5;
          canvas.drawRawPoints(
            ui.PointMode.lines,
            Float32List.sublistView(_linesBuffer, 0, minorCount),
            _linePaint,
          );
        }
        if (majorCount > 0) {
          _linePaint
            ..color = majorColor
            ..strokeWidth = 0.9;
          canvas.drawRawPoints(
            ui.PointMode.lines,
            Float32List.sublistView(_majorLinesBuffer, 0, majorCount),
            _linePaint,
          );
        }
        break;

      case CanvasTextureType.blueprintCloth:
        const double spacing = 16.0;
        _linePaint
          ..color = effTheme.accentPrimary.withValues(alpha: 0.06)
          ..strokeWidth = 0.6;
        final startX = (left / spacing).floor() * spacing;
        final startY = (top / spacing).floor() * spacing;
        int count = 0;
        for (double x = startX; x <= right; x += spacing) {
          if (count + 4 > _linesBuffer.length) {
            _ensureLinesBufferSize(_linesBuffer.length * 2);
          }
          _linesBuffer[count++] = x;
          _linesBuffer[count++] = top;
          _linesBuffer[count++] = x;
          _linesBuffer[count++] = bottom;
        }
        for (double y = startY; y <= bottom; y += spacing) {
          if (count + 4 > _linesBuffer.length) {
            _ensureLinesBufferSize(_linesBuffer.length * 2);
          }
          _linesBuffer[count++] = left;
          _linesBuffer[count++] = y;
          _linesBuffer[count++] = right;
          _linesBuffer[count++] = y;
        }
        if (count > 0) {
          canvas.drawRawPoints(
            ui.PointMode.lines,
            Float32List.sublistView(_linesBuffer, 0, count),
            _linePaint,
          );
        }
        break;

      case CanvasTextureType.carbonFiber:
        const double step = 20.0;
        final color1 = Colors.white.withValues(alpha: 0.02);
        final color2 = Colors.black.withValues(alpha: 0.2);
        final startX = (left / step).floor() * step;
        final startY = (top / step).floor() * step;
        _evenRectsPath.reset();
        _oddRectsPath.reset();
        for (double x = startX; x <= right; x += step) {
          for (double y = startY; y <= bottom; y += step) {
            final isEven = ((x / step).round() + (y / step).round()) % 2 == 0;
            final target = isEven ? _evenRectsPath : _oddRectsPath;
            target.addRect(Rect.fromLTWH(x, y, step * 0.9, step * 0.9));
          }
        }
        _fillPaint.color = color1;
        canvas.drawPath(_evenRectsPath, _fillPaint);
        _fillPaint.color = color2;
        canvas.drawPath(_oddRectsPath, _fillPaint);
        break;

      case CanvasTextureType.analogGrain:
        _dotPaint
          ..color = Colors.white.withValues(alpha: 0.03)
          ..strokeWidth = 1.4;
        const double grainSpacing = 28.0;
        final startX = (left / grainSpacing).floor() * grainSpacing;
        final startY = (top / grainSpacing).floor() * grainSpacing;
        int count = 0;
        for (double x = startX; x <= right; x += grainSpacing) {
          for (double y = startY; y <= bottom; y += grainSpacing) {
            final pseudoRandom = math.sin(x * 12.9898 + y * 78.233) * 43758.5453;
            final offsetX = (pseudoRandom - pseudoRandom.floor()) * 12.0;
            final offsetY = ((pseudoRandom * 2.0) - (pseudoRandom * 2.0).floor()) * 12.0;
            if (count + 2 > _rawPointsBuffer.length) {
              _ensureRawPointsBufferSize(math.max(_rawPointsBuffer.length * 2, count + 2));
            }
            _rawPointsBuffer[count++] = x + offsetX;
            _rawPointsBuffer[count++] = y + offsetY;
          }
        }
        if (count > 0) {
          canvas.drawRawPoints(
            ui.PointMode.points,
            Float32List.sublistView(_rawPointsBuffer, 0, count),
            _dotPaint,
          );
        }
        break;

      case CanvasTextureType.none:
        break;
    }
  }

  static String? _cachedWpKey;
  static Size? _cachedWpSize;
  static ui.Picture? _cachedWpPicture;

  void _paintStemWallpaperBackground(Canvas canvas, Rect rect, ThemeDefinition effTheme) {
    final wpId = effTheme.name;
    final key = '${wpId}_${effTheme.backgroundDeep.toARGB32()}_${effTheme.backgroundSurface.toARGB32()}';
    final size = rect.size;

    if (_cachedWpPicture != null && _cachedWpKey == key && _cachedWpSize == size) {
      canvas.drawPicture(_cachedWpPicture!);
      return;
    }

    StrokePictureCache.safeDisposePicture(_cachedWpPicture);
    _cachedWpPicture = null;
    final recorder = ui.PictureRecorder();
    final recCanvas = Canvas(recorder);

    final bgPaint = Paint();
    bgPaint.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [effTheme.backgroundDeep, effTheme.backgroundSurface],
    ).createShader(rect);
    recCanvas.drawRect(rect, bgPaint);

    final overlayPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // 2. Elementos Procedurais do Wallpaper
    if (wpId.contains('Cosmos') || wpId.contains('deep_field')) {
      final starPaint = Paint()..color = Colors.white.withValues(alpha: 0.18);
      for (double i = 0; i < rect.width; i += 75) {
        for (double j = 0; j < rect.height; j += 75) {
          final pseudo = math.sin(i * 91.34 + j * 47.19) * 1000;
          final ox = (pseudo - pseudo.floor()) * 60;
          final oy = ((pseudo * 2.1) - (pseudo * 2.1).floor()) * 60;
          recCanvas.drawCircle(Offset(i + ox, j + oy), 0.9, starPaint);
        }
      }
    } else if (wpId.contains('Circuito') || wpId.contains('quantum_circuits')) {
      overlayPaint.color = MoscaroTokens.auroraBlue.withValues(alpha: 0.08);
      for (double y = 40; y < rect.height; y += 120) {
        recCanvas.drawLine(Offset(0, y), Offset(rect.width, y), overlayPaint);
        recCanvas.drawCircle(Offset(120, y), 3, overlayPaint..style = PaintingStyle.fill);
        recCanvas.drawCircle(Offset(340, y), 3, overlayPaint);
      }
    } else if (wpId.contains('Feynman') || wpId.contains('feynman')) {
      overlayPaint.color = MoscaroTokens.auroraPurple.withValues(alpha: 0.12);
      for (double y = 80; y < rect.height; y += 160) {
        final path = Path()..moveTo(0, y);
        for (double x = 0; x < rect.width; x += 40) {
          path.quadraticBezierTo(x + 10, y - 12, x + 20, y);
          path.quadraticBezierTo(x + 30, y + 12, x + 40, y);
        }
        recCanvas.drawPath(path, overlayPaint..style = PaintingStyle.stroke);
      }
    } else if (wpId.contains('Gravitacional') || wpId.contains('gravity')) {
      overlayPaint.color = MoscaroTokens.auroraBlue.withValues(alpha: 0.07);
      final center = Offset(rect.width / 2, rect.height / 2);
      for (double r = 40; r < rect.width; r += 50) {
        recCanvas.drawOval(Rect.fromCenter(center: center, width: r * 1.6, height: r * 0.8), overlayPaint);
      }
    } else if (wpId.contains('Grafeno') || wpId.contains('graphene')) {
      overlayPaint.color = Colors.white.withValues(alpha: 0.04);
      const side = 24.0;
      final h = side * math.sqrt(3);
      for (double y = 0; y < rect.height; y += h) {
        for (double x = 0; x < rect.width; x += side * 3) {
          recCanvas.drawCircle(Offset(x, y), 1.2, overlayPaint..style = PaintingStyle.fill);
        }
      }
    }

    _cachedWpPicture = recorder.endRecording();
    _cachedWpKey = key;
    _cachedWpSize = size;
    canvas.drawPicture(_cachedWpPicture!);
  }

  /// Renderiza o Dot Grid com LOD dinâmico em coordenadas de mundo e Glow Reativo
  void _paintDotGrid(
    Canvas canvas,
    double left,
    double top,
    double right,
    double bottom,
    double effZoom,
    ThemeDefinition effTheme,
    double effSpacing,
  ) {
    double spacing = effSpacing;
    final scaledSpacing = spacing * effZoom;
    if (scaledSpacing < 14.0) {
      spacing = effSpacing * 2.0;
    } else if (scaledSpacing > 140.0) {
      spacing = effSpacing / 2.0;
    }

    final double startX = (left / spacing).floor() * spacing;
    final double startY = (top / spacing).floor() * spacing;
    final double dotRadius = (1.2 / effZoom).clamp(0.6, 2.2);

    int count = 0;
    for (double x = startX; x <= right + spacing; x += spacing) {
      if (x < 0) continue; // Confinado ao 4º quadrante (x >= 0)
      for (double y = startY; y <= bottom + spacing; y += spacing) {
        if (y < 0) continue; // Confinado ao 4º quadrante (y >= 0)
        if (count + 2 > _rawPointsBuffer.length) {
          _ensureRawPointsBufferSize(math.max(_rawPointsBuffer.length * 2, count + 2));
        }
        _rawPointsBuffer[count++] = x;
        _rawPointsBuffer[count++] = y;
      }
    }

    if (count > 0) {
      _dotPaint
        ..color = effTheme.dotGridColor
        ..strokeWidth = dotRadius * 2;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_rawPointsBuffer, 0, count),
        _dotPaint,
      );
    }
  }

  /// Renderiza o modo Pautado (Linhas horizontais regulares espaçadas a cada 34pt)
  void _paintPautadoNotebook(
    Canvas canvas,
    double left,
    double top,
    double right,
    double bottom,
    double effZoom,
    ThemeDefinition effTheme,
    double effSpacing,
  ) {
    final double lineSpacing = effSpacing * (34.0 / 28.0);
    final double startY = math.max(0.0, (top / lineSpacing).floor() * lineSpacing);
    final double clampedLeft = math.max(0.0, left);

    _linePaint
      ..color = effTheme.gridColor.withValues(alpha: effTheme.gridColor.a > 0.05 ? effTheme.gridColor.a : 0.25)
      ..strokeWidth = 1.0 / effZoom;

    int count = 0;
    for (double y = startY; y <= bottom + lineSpacing; y += lineSpacing) {
      if (y < 0) continue;
      if (count + 4 > _linesBuffer.length) {
        _ensureLinesBufferSize(_linesBuffer.length * 2);
      }
      _linesBuffer[count++] = clampedLeft;
      _linesBuffer[count++] = y;
      _linesBuffer[count++] = right;
      _linesBuffer[count++] = y;
    }

    if (count > 0) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_linesBuffer, 0, count),
        _linePaint,
      );
    }
  }

  /// Renderiza o modo Isométrico Rígido (Grid 3D com triângulos equiláteros e vértices coincidentes a 60°/120°)
  void _paintIsometricLattice(
    Canvas canvas,
    double left,
    double top,
    double right,
    double bottom,
    double effZoom,
    ThemeDefinition effTheme,
    double effSpacing,
  ) {
    final double S = effSpacing * (32.0 / 28.0); // Lado do triângulo equilátero
    final double H = S * (math.sqrt(3) / 2.0); // Altura exata: S * sin(60°) ≈ 27.7128
    const double invSlope = 1.0 / 1.7320508075688772; // dx/dy = 1 / sqrt(3) ≈ 0.57735

    _linePaint
      ..color = effTheme.gridColor.withValues(alpha: effTheme.gridColor.a > 0.05 ? effTheme.gridColor.a * 0.8 : 0.20)
      ..strokeWidth = 0.8 / effZoom;

    int count = 0;
    final double clampedLeft = math.max(0.0, left);

    // 1. Linhas Horizontais (y = j * H)
    final double startY = (top / H).floor() * H;
    for (double y = startY; y <= bottom + H; y += H) {
      if (y < 0) continue;
      if (count + 4 > _linesBuffer.length) {
        _ensureLinesBufferSize(_linesBuffer.length * 2);
      }
      _linesBuffer[count++] = clampedLeft;
      _linesBuffer[count++] = y;
      _linesBuffer[count++] = right;
      _linesBuffer[count++] = y;
    }

    // 2. Linhas Diagonais a +60° (x(y) = x0 + y / sqrt(3)) e -60° (x(y) = x0 - y / sqrt(3))
    // x0 é o intercepto no eixo y=0, espaçado a cada S pixels
    final double minX0 = left - (bottom * invSlope);
    final double maxX0 = right + (bottom * invSlope);
    final double startX0 = (minX0 / S).floor() * S;

    final double effectiveTop = math.max(0.0, top);

    for (double x0 = startX0; x0 <= maxX0 + S; x0 += S) {
      if (count + 8 > _linesBuffer.length) {
        _ensureLinesBufferSize(_linesBuffer.length * 2);
      }
      // Diagonal Descendente (+60°)
      _linesBuffer[count++] = x0 + effectiveTop * invSlope;
      _linesBuffer[count++] = effectiveTop;
      _linesBuffer[count++] = x0 + bottom * invSlope;
      _linesBuffer[count++] = bottom;

      // Diagonal Ascendente (-60°)
      _linesBuffer[count++] = x0 - effectiveTop * invSlope;
      _linesBuffer[count++] = effectiveTop;
      _linesBuffer[count++] = x0 - bottom * invSlope;
      _linesBuffer[count++] = bottom;
    }

    if (count > 0) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(_linesBuffer, 0, count),
        _linePaint,
      );
    }
  }

  /// Pautas Universais de Caderno (Margem Esquerda em X=80 e Cabeçalho em Y=102)
  void _paintNotebookMarginAndHeader(
    Canvas canvas,
    double left,
    double top,
    double right,
    double bottom,
    double effZoom,
    ThemeDefinition effTheme,
  ) {
    const double marginX = 80.0;
    const double headerY = 102.0;

    if (marginX >= left && marginX <= right) {
      _linePaint
        ..color = MoscaroTokens.auroraPink.withValues(alpha: 0.35)
        ..strokeWidth = 1.2 / effZoom;
      canvas.drawLine(
        Offset(marginX, math.max(0.0, top)),
        Offset(marginX, math.max(0.0, bottom)),
        _linePaint,
      );
    }

    if (headerY >= top && headerY <= bottom) {
      _linePaint
        ..color = effTheme.accentPrimary.withValues(alpha: 0.35)
        ..strokeWidth = 1.2 / effZoom;
      canvas.drawLine(
        Offset(math.max(0.0, left), headerY),
        Offset(right, headerY),
        _linePaint,
      );
    }
  }

  /// Delimitação dos Eixos da Origem do 4º Quadrante (X=0 e Y=0)
  void _paintOriginBoundaries(
    Canvas canvas,
    double left,
    double top,
    double right,
    double bottom,
    double effZoom,
    ThemeDefinition effTheme,
  ) {
    _linePaint
      ..color = effTheme.accentPrimary.withValues(alpha: 0.45)
      ..strokeWidth = 1.5 / effZoom;

    if (0.0 >= left && 0.0 <= right) {
      canvas.drawLine(
        Offset(0.0, math.max(0.0, top)),
        Offset(0.0, math.max(0.0, bottom)),
        _linePaint,
      );
    }

    if (0.0 >= top && 0.0 <= bottom) {
      canvas.drawLine(
        Offset(math.max(0.0, left), 0.0),
        Offset(right, 0.0),
        _linePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CanvasDotGridPainter oldDelegate) {
    return oldDelegate.panOffset != panOffset ||
        oldDelegate.zoomScale != zoomScale ||
        oldDelegate.panNotifier != panNotifier ||
        oldDelegate.zoomNotifier != zoomNotifier ||
        oldDelegate.themeController != themeController ||
        oldDelegate.mousePosition != mousePosition ||
        oldDelegate.backgroundType != backgroundType ||
        oldDelegate.previousBackgroundType != previousBackgroundType ||
        oldDelegate.transitionNotifier != transitionNotifier ||
        oldDelegate.spacingNotifier != spacingNotifier ||
        oldDelegate.isDrawing != isDrawing ||
        oldDelegate.gridSpacing != gridSpacing ||
        oldDelegate.enableMouseGlow != enableMouseGlow ||
        oldDelegate.mouseGlowRadius != mouseGlowRadius ||
        oldDelegate.theme != theme ||
        oldDelegate.backgroundMode != backgroundMode ||
        oldDelegate.customSolidColor != customSolidColor ||
        oldDelegate.customGradientStart != customGradientStart ||
        oldDelegate.customGradientEnd != customGradientEnd ||
        oldDelegate.textureType != textureType;
  }
}
