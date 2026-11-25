import 'dart:math' as math;
import 'dart:ui' show PathMetric;
import 'package:flutter/material.dart';
import '../../models/graph_models.dart';
import '../../services/cas/graph_ffi_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';

/// CustomPainter 2D de alta precisao para o Plotador de Graficos Moscaro v2.
/// Renderiza grade adaptativa (linear e multiplos de pi), eixos, curvas explicitas,
/// parametricas, polares, implicitas (Marching Squares), desigualdades, campos
/// vetoriais 2D, derivada f'(x), regiao de integral definida, tabela de pontos +
/// regressao polinomial, pontos notaveis e ponto inspecionado com reta tangente.
class Graph2DPainter extends CustomPainter {
  final List<GraphSeries> series;
  final GraphViewport2D viewport;
  final Map<String, double> params;
  final GraphIntegralRegion? integralRegion;
  final GraphInspectedPoint? inspectedPoint;
  final List<GraphNotablePoint>? notablePoints;
  final int curveSamples;

  const Graph2DPainter({
    required this.series,
    required this.viewport,
    this.params = const {},
    this.integralRegion,
    this.inspectedPoint,
    this.notablePoints,
    this.curveSamples = 320,
  });

  /// Converte coordenadas matematicas (x, y) para pixels na tela.
  static Offset mathToScreen(
    double x,
    double y,
    GraphViewport2D vp,
    Size size,
  ) {
    final sx = (x - vp.xMin) / vp.width * size.width;
    final sy = (1.0 - (y - vp.yMin) / vp.height) * size.height;
    return Offset(sx, sy);
  }

  /// Converte coordenadas de tela (pixels) para coordenadas matematicas (x, y).
  static Offset screenToMath(
    Offset screenPos,
    GraphViewport2D vp,
    Size size,
  ) {
    final x = vp.xMin + (screenPos.dx / math.max(1.0, size.width)) * vp.width;
    final y =
        vp.yMin + (1.0 - screenPos.dy / math.max(1.0, size.height)) * vp.height;
    return Offset(x, y);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final theme = MoscaroThemeController.instance.currentTheme;
    final isLight = MoscaroTokens.isLight;
    final accent = theme.accentPrimary;

    // 1. Grade adaptativa (major + minor)
    if (viewport.showGrid) {
      _drawGrid(canvas, size, isLight);
    }

    // 2. Eixos coordenados + ticks + rotulos
    if (viewport.showAxes) {
      _drawAxes(canvas, size, isLight);
    }

    // 3. Regiao de integral definida [a, b] (sob a curva)
    if (integralRegion != null) {
      _drawIntegralRegion(canvas, size, integralRegion!, accent);
    }

    // 4. Series visiveis (desigualdades, implicitas, campos, curvas, tabelas)
    final service = GraphFfiService.instance;
    for (final s in series) {
      if (!s.isVisible) continue;
      switch (s.mode) {
        case GraphMode.explicit2d:
          _drawExplicitSeries(canvas, size, s, service);
          break;
        case GraphMode.inequality2d:
          _drawInequalitySeries(canvas, size, s, service);
          break;
        case GraphMode.parametric2d:
          _drawParametricSeries(canvas, size, s, service);
          break;
        case GraphMode.polar2d:
          _drawPolarSeries(canvas, size, s, service);
          break;
        case GraphMode.implicit2d:
          _drawImplicitSeries(canvas, size, s, service);
          break;
        case GraphMode.vectorField2d:
          _drawVectorFieldSeries(canvas, size, s, service, accent);
          break;
        case GraphMode.pointTable2d:
          _drawPointTableSeries(canvas, size, s, service);
          break;
        case GraphMode.surface3d:
        case GraphMode.parametric3d:
        case GraphMode.vectorField3d:
          break;
      }
    }

    // 5. Pontos notaveis (raizes, extremos, interceptos, intersecoes)
    if (viewport.showNotablePoints) {
      final pts = notablePoints ??
          service.computeNotablePoints(
            series: series,
            viewport: viewport,
            params: params,
          );
      _drawNotablePoints(canvas, size, pts, isLight, accent);
    }

    // 6. Ponto inspecionado + reta tangente ao vivo
    if (inspectedPoint != null) {
      _drawInspectedPoint(canvas, size, inspectedPoint!, isLight, accent);
    }

    canvas.restore();
  }

  // ---------------------------------------------------------------------------
  // Grade Adaptativa & Eixos
  // ---------------------------------------------------------------------------

  double _computeNiceStep(double range, double pixelExtent, bool usePi) {
    final targetTicks = (pixelExtent / 76.0).clamp(3.0, 14.0);
    if (usePi) {
      final rawInPi = (range / math.pi) / targetTicks;
      const piSteps = [
        0.125,
        0.25,
        0.5,
        1.0,
        2.0,
        4.0,
        8.0,
        16.0,
      ];
      for (final mult in piSteps) {
        if (mult >= rawInPi) return mult * math.pi;
      }
      return (rawInPi.ceilToDouble()) * math.pi;
    }

    final raw = range / targetTicks;
    if (raw <= 0 || !raw.isFinite) return 1.0;
    final exp = (math.log(raw) / math.ln10).floor();
    final mag = math.pow(10.0, exp).toDouble();
    final norm = raw / mag;
    final nice = norm < 1.5
        ? 1.0
        : (norm < 3.5 ? 2.0 : (norm < 7.5 ? 5.0 : 10.0));
    return nice * mag;
  }

  void _drawGrid(Canvas canvas, Size size, bool isLight) {
    final majorColor = isLight
        ? Colors.black.withValues(alpha: 0.11)
        : Colors.white.withValues(alpha: 0.10);
    final minorColor = isLight
        ? Colors.black.withValues(alpha: 0.045)
        : Colors.white.withValues(alpha: 0.04);

    final majorPaint = Paint()
      ..color = majorColor
      ..strokeWidth = 1.0;
    final minorPaint = Paint()
      ..color = minorColor
      ..strokeWidth = 0.7;

    final stepX = _computeNiceStep(viewport.width, size.width, viewport.usePiScale);
    final stepY = _computeNiceStep(viewport.height, size.height, false);
    final minorDivX = viewport.usePiScale ? 2 : 4;
    const minorDivY = 4;

    // Linhas verticais (minor + major)
    final minorStepX = stepX / minorDivX;
    final firstMinorX = (viewport.xMin / minorStepX).floor() * minorStepX;
    for (var x = firstMinorX; x <= viewport.xMax + minorStepX * 0.5; x += minorStepX) {
      final sx = mathToScreen(x, 0, viewport, size).dx;
      if (sx < -1 || sx > size.width + 1) continue;
      final isMajor = ((x / stepX) - (x / stepX).round()).abs() < 1e-4;
      canvas.drawLine(
        Offset(sx, 0),
        Offset(sx, size.height),
        isMajor ? majorPaint : minorPaint,
      );
    }

    // Linhas horizontais (minor + major)
    final minorStepY = stepY / minorDivY;
    final firstMinorY = (viewport.yMin / minorStepY).floor() * minorStepY;
    for (var y = firstMinorY; y <= viewport.yMax + minorStepY * 0.5; y += minorStepY) {
      final sy = mathToScreen(0, y, viewport, size).dy;
      if (sy < -1 || sy > size.height + 1) continue;
      final isMajor = ((y / stepY) - (y / stepY).round()).abs() < 1e-4;
      canvas.drawLine(
        Offset(0, sy),
        Offset(size.width, sy),
        isMajor ? majorPaint : minorPaint,
      );
    }
  }

  void _drawAxes(Canvas canvas, Size size, bool isLight) {
    final axisColor = isLight
        ? Colors.black.withValues(alpha: 0.48)
        : Colors.white.withValues(alpha: 0.42);
    final labelColor = MoscaroTokens.textSecondary;

    final axisPaint = Paint()
      ..color = axisColor
      ..strokeWidth = 1.4;

    final origin = mathToScreen(0, 0, viewport, size);
    final clampedAxisX = origin.dx.clamp(0.0, size.width);
    final clampedAxisY = origin.dy.clamp(0.0, size.height);

    // Eixo X
    if (origin.dy >= 0 && origin.dy <= size.height) {
      canvas.drawLine(Offset(0, origin.dy), Offset(size.width, origin.dy), axisPaint);
    }
    // Eixo Y
    if (origin.dx >= 0 && origin.dx <= size.width) {
      canvas.drawLine(Offset(origin.dx, 0), Offset(origin.dx, size.height), axisPaint);
    }

    final stepX = _computeNiceStep(viewport.width, size.width, viewport.usePiScale);
    final stepY = _computeNiceStep(viewport.height, size.height, false);

    final textStyle = TextStyle(
      color: labelColor,
      fontSize: 10.5,
      fontWeight: FontWeight.w500,
    );

    // Ticks e rotulos do eixo X
    final firstX = (viewport.xMin / stepX).ceil() * stepX;
    for (var x = firstX; x <= viewport.xMax + stepX * 0.01; x += stepX) {
      if (x.abs() < stepX * 1e-3) continue;
      final sx = mathToScreen(x, 0, viewport, size).dx;
      if (sx < 18 || sx > size.width - 18) continue;

      final label = viewport.usePiScale ? _formatPiTick(x) : _formatNumber(x);
      final tp = _layoutText(label, textStyle);

      final tickY = origin.dy >= 0 && origin.dy <= size.height
          ? origin.dy
          : clampedAxisY;
      canvas.drawLine(
        Offset(sx, tickY - 3),
        Offset(sx, tickY + 3),
        axisPaint,
      );

      final labelY = (tickY + 5 + tp.height <= size.height)
          ? tickY + 5
          : tickY - tp.height - 5;
      tp.paint(canvas, Offset(sx - tp.width * 0.5, labelY));
    }

    // Ticks e rotulos do eixo Y
    final firstY = (viewport.yMin / stepY).ceil() * stepY;
    for (var y = firstY; y <= viewport.yMax + stepY * 0.01; y += stepY) {
      if (y.abs() < stepY * 1e-3) continue;
      final sy = mathToScreen(0, y, viewport, size).dy;
      if (sy < 14 || sy > size.height - 14) continue;

      final label = _formatNumber(y);
      final tp = _layoutText(label, textStyle);

      final tickX = origin.dx >= 0 && origin.dx <= size.width
          ? origin.dx
          : clampedAxisX;
      canvas.drawLine(
        Offset(tickX - 3, sy),
        Offset(tickX + 3, sy),
        axisPaint,
      );

      final labelX = (tickX - tp.width - 6 >= 2)
          ? tickX - tp.width - 6
          : tickX + 6;
      tp.paint(canvas, Offset(labelX, sy - tp.height * 0.5));
    }
  }

  // ---------------------------------------------------------------------------
  // Series 2D
  // ---------------------------------------------------------------------------

  void _drawExplicitSeries(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
  ) {
    final domMin = math.max(viewport.xMin, s.domainMin ?? viewport.xMin);
    final domMax = math.min(viewport.xMax, s.domainMax ?? viewport.xMax);
    if (domMax <= domMin) return;

    final data = service.evaluateExplicit2D(
      expression: s.expression,
      xMin: domMin,
      xMax: domMax,
      steps: curveSamples,
      params: params,
      includeDerivative: s.showDerivative,
    );

    final screenPts = <Offset?>[];
    for (var i = 0; i < data.xs.length; i++) {
      final y = data.ys[i];
      if (y == null) {
        screenPts.add(null);
      } else {
        screenPts.add(mathToScreen(data.xs[i], y, viewport, size));
      }
    }

    _drawPolylineWithStyle(
      canvas: canvas,
      size: size,
      points: screenPts,
      color: s.color,
      strokeWidth: s.strokeWidth,
      style: s.lineStyle,
    );

    // Derivada f'(x) tracejada
    if (s.showDerivative && data.dy.length == data.xs.length) {
      final derivPts = <Offset?>[];
      for (var i = 0; i < data.xs.length; i++) {
        final d = data.dy[i];
        if (d == null) {
          derivPts.add(null);
        } else {
          derivPts.add(mathToScreen(data.xs[i], d, viewport, size));
        }
      }
      _drawPolylineWithStyle(
        canvas: canvas,
        size: size,
        points: derivPts,
        color: s.color.withValues(alpha: 0.72),
        strokeWidth: math.max(1.5, s.strokeWidth * 0.75),
        style: GraphLineStyle.dashed,
      );
    }
  }

  void _drawInequalitySeries(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
  ) {
    final domMin = math.max(viewport.xMin, s.domainMin ?? viewport.xMin);
    final domMax = math.min(viewport.xMax, s.domainMax ?? viewport.xMax);
    if (domMax <= domMin) return;

    final data = service.evaluateExplicit2D(
      expression: s.expression,
      xMin: domMin,
      xMax: domMax,
      steps: curveSamples,
      params: params,
    );

    final op = (s.inequalityOp ?? '<=').trim();
    final shadeBelow = op == '<' || op == '<=';
    final strict = op == '<' || op == '>';
    final edgeY = shadeBelow ? size.height + 2.0 : -2.0;

    final fillPaint = Paint()
      ..color = s.color.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;

    final screenPts = <Offset?>[];
    Path? currentFill;
    Offset? firstPt;
    Offset? lastPt;

    void flushFill() {
      if (currentFill != null && firstPt != null && lastPt != null) {
        currentFill!.lineTo(lastPt!.dx, edgeY);
        currentFill!.lineTo(firstPt!.dx, edgeY);
        currentFill!.close();
        canvas.drawPath(currentFill!, fillPaint);
      }
      currentFill = null;
      firstPt = null;
      lastPt = null;
    }

    for (var i = 0; i < data.xs.length; i++) {
      final y = data.ys[i];
      if (y == null) {
        screenPts.add(null);
        flushFill();
        continue;
      }
      final pt = mathToScreen(data.xs[i], y, viewport, size);
      screenPts.add(pt);

      if (lastPt != null && (pt.dy - lastPt!.dy).abs() > size.height * 1.4) {
        flushFill();
      }

      if (currentFill == null) {
        currentFill = Path()..moveTo(pt.dx, pt.dy);
        firstPt = pt;
      } else {
        currentFill!.lineTo(pt.dx, pt.dy);
      }
      lastPt = pt;
    }
    flushFill();

    _drawPolylineWithStyle(
      canvas: canvas,
      size: size,
      points: screenPts,
      color: s.color,
      strokeWidth: s.strokeWidth,
      style: strict ? GraphLineStyle.dashed : GraphLineStyle.solid,
    );
  }

  void _drawParametricSeries(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
  ) {
    final pts = service.evaluateParametric2D(
      expressionX: s.expression,
      expressionY: s.expressionY ?? 't',
      tMin: s.domainMin ?? -2 * math.pi,
      tMax: s.domainMax ?? 2 * math.pi,
      steps: curveSamples,
      params: params,
    );
    final screenPts = pts
        .map<Offset?>((p) => p == null ? null : mathToScreen(p.dx, p.dy, viewport, size))
        .toList();

    _drawPolylineWithStyle(
      canvas: canvas,
      size: size,
      points: screenPts,
      color: s.color,
      strokeWidth: s.strokeWidth,
      style: s.lineStyle,
    );
  }

  void _drawPolarSeries(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
  ) {
    final pts = service.evaluatePolar2D(
      expression: s.expression,
      thetaMin: s.domainMin ?? 0.0,
      thetaMax: s.domainMax ?? 2 * math.pi,
      steps: curveSamples,
      params: params,
    );
    final screenPts = pts
        .map<Offset?>((p) => p == null ? null : mathToScreen(p.dx, p.dy, viewport, size))
        .toList();

    _drawPolylineWithStyle(
      canvas: canvas,
      size: size,
      points: screenPts,
      color: s.color,
      strokeWidth: s.strokeWidth,
      style: s.lineStyle,
    );
  }

  void _drawImplicitSeries(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
  ) {
    final segs = service.evaluateImplicit2D(
      expression: s.expression,
      xMin: viewport.xMin,
      xMax: viewport.xMax,
      yMin: viewport.yMin,
      yMax: viewport.yMax,
      gridN: 68,
      params: params,
    );

    final paint = Paint()
      ..color = s.color
      ..strokeWidth = s.strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final seg in segs) {
      final p1 = mathToScreen(seg.start.dx, seg.start.dy, viewport, size);
      final p2 = mathToScreen(seg.end.dx, seg.end.dy, viewport, size);
      canvas.drawLine(p1, p2, paint);
    }
  }

  void _drawVectorFieldSeries(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
    Color accent,
  ) {
    final vectors = service.evaluateVectorField2D(
      expressionX: s.expression,
      expressionY: s.expressionY ?? '0',
      xMin: viewport.xMin,
      xMax: viewport.xMax,
      yMin: viewport.yMin,
      yMax: viewport.yMax,
      gridN: 14,
      params: params,
    );
    if (vectors.isEmpty) return;

    var maxMag = 1e-6;
    for (final v in vectors) {
      if (v.magnitude > maxMag) maxMag = v.magnitude;
    }

    final maxArrowPx = math.min(size.width, size.height) / 17.5;
    final paint = Paint()
      ..strokeWidth = math.max(1.3, s.strokeWidth * 0.65)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final v in vectors) {
      if (v.magnitude < 1e-9) continue;
      final t = (v.magnitude / maxMag).clamp(0.0, 1.0);
      final color = Color.lerp(
        accent.withValues(alpha: 0.65),
        MoscaroTokens.auroraPink,
        t,
      )!;
      paint.color = color;

      final start = mathToScreen(v.x, v.y, viewport, size);
      // Direcao em pixels (eixo Y invertido na tela)
      final vx = v.dx / v.magnitude;
      final vy = -v.dy / v.magnitude;
      final len = maxArrowPx * (0.35 + 0.65 * math.sqrt(t));
      final end = Offset(start.dx + vx * len, start.dy + vy * len);

      canvas.drawLine(start, end, paint);

      // Ponta da seta
      const headAngle = 0.48;
      final headLen = math.max(4.5, len * 0.28);
      final angle = math.atan2(vy, vx);
      final left = Offset(
        end.dx - headLen * math.cos(angle - headAngle),
        end.dy - headLen * math.sin(angle - headAngle),
      );
      final right = Offset(
        end.dx - headLen * math.cos(angle + headAngle),
        end.dy - headLen * math.sin(angle + headAngle),
      );
      canvas.drawLine(end, left, paint);
      canvas.drawLine(end, right, paint);
    }
  }

  void _drawPointTableSeries(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
  ) {
    if (s.points.isEmpty) return;

    // Regressao polinomial
    if (s.points.length >= 2) {
      final reg = service.computeRegression(
        points: s.points,
        degree: s.regressionDegree,
        xMin: viewport.xMin,
        xMax: viewport.xMax,
      );
      if (reg != null && reg.curvePoints.isNotEmpty) {
        final screenCurve = reg.curvePoints
            .map<Offset?>((p) => mathToScreen(p.dx, p.dy, viewport, size))
            .toList();
        _drawPolylineWithStyle(
          canvas: canvas,
          size: size,
          points: screenCurve,
          color: s.color.withValues(alpha: 0.85),
          strokeWidth: s.strokeWidth,
          style: GraphLineStyle.dashed,
        );
      }
    }

    // Marcadores de dispersao
    final fillPaint = Paint()
      ..color = s.color
      ..style = PaintingStyle.fill;
    final ringPaint = Paint()
      ..color = MoscaroTokens.isLight ? Colors.white : MoscaroTokens.backgroundDeep
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    for (final p in s.points) {
      final sp = mathToScreen(p.dx, p.dy, viewport, size);
      canvas.drawCircle(sp, 4.6, fillPaint);
      canvas.drawCircle(sp, 4.6, ringPaint);
    }
  }

  // ---------------------------------------------------------------------------
  // Integral Definida, Pontos Notaveis & Ponto Inspecionado
  // ---------------------------------------------------------------------------

  void _drawIntegralRegion(
    Canvas canvas,
    Size size,
    GraphIntegralRegion region,
    Color accent,
  ) {
    GraphSeries? target;
    for (final s in series) {
      if (s.id == region.seriesId && s.isVisible) {
        target = s;
        break;
      }
    }
    if (target == null) return;

    final a = math.min(region.a, region.b);
    final b = math.max(region.a, region.b);
    if ((b - a).abs() < 1e-9) return;

    final data = GraphFfiService.instance.evaluateExplicit2D(
      expression: target.expression,
      xMin: a,
      xMax: b,
      steps: 140,
      params: params,
    );

    final zeroY = mathToScreen(0, 0, viewport, size).dy.clamp(0.0, size.height);
    final fillPaint = Paint()
      ..color = target.color.withValues(alpha: 0.24)
      ..style = PaintingStyle.fill;

    final path = Path();
    var started = false;
    Offset? firstPt;
    Offset? lastPt;

    for (var i = 0; i < data.xs.length; i++) {
      final y = data.ys[i];
      if (y == null) continue;
      final pt = mathToScreen(data.xs[i], y, viewport, size);
      if (!started) {
        path.moveTo(pt.dx, zeroY);
        path.lineTo(pt.dx, pt.dy);
        firstPt = pt;
        started = true;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
      lastPt = pt;
    }

    if (started && firstPt != null && lastPt != null) {
      path.lineTo(lastPt.dx, zeroY);
      path.close();
      canvas.drawPath(path, fillPaint);

      // Limites verticais [a, b]
      final boundPaint = Paint()
        ..color = accent.withValues(alpha: 0.78)
        ..strokeWidth = 1.3;
      canvas.drawLine(Offset(firstPt.dx, zeroY), firstPt, boundPaint);
      canvas.drawLine(Offset(lastPt.dx, zeroY), lastPt, boundPaint);
    }
  }

  void _drawNotablePoints(
    Canvas canvas,
    Size size,
    List<GraphNotablePoint> pts,
    bool isLight,
    Color accent,
  ) {
    final fill = Paint()
      ..color = isLight ? Colors.white : MoscaroTokens.backgroundDeep
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    for (final p in pts) {
      final sp = mathToScreen(p.x, p.y, viewport, size);
      if (sp.dx < 6 || sp.dx > size.width - 6 || sp.dy < 6 || sp.dy > size.height - 6) {
        continue;
      }
      switch (p.kind) {
        case GraphNotablePointKind.root:
          stroke.color = MoscaroTokens.auroraGreen;
          break;
        case GraphNotablePointKind.localMax:
        case GraphNotablePointKind.localMin:
          stroke.color = MoscaroTokens.auroraAmber;
          break;
        case GraphNotablePointKind.intersection:
          stroke.color = MoscaroTokens.auroraPink;
          break;
        case GraphNotablePointKind.yIntercept:
          stroke.color = accent;
          break;
      }
      canvas.drawCircle(sp, 4.2, fill);
      canvas.drawCircle(sp, 4.2, stroke);
    }
  }

  void _drawInspectedPoint(
    Canvas canvas,
    Size size,
    GraphInspectedPoint pt,
    bool isLight,
    Color accent,
  ) {
    final sp = mathToScreen(pt.x, pt.y, viewport, size);
    if (!sp.dx.isFinite || !sp.dy.isFinite) return;

    // Guias tracejadas ate os eixos
    final guidePaint = Paint()
      ..color = accent.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;
    final origin = mathToScreen(0, 0, viewport, size);
    if (origin.dy >= 0 && origin.dy <= size.height) {
      _drawDashedSegment(canvas, sp, Offset(sp.dx, origin.dy), guidePaint, 4, 4);
    }
    if (origin.dx >= 0 && origin.dx <= size.width) {
      _drawDashedSegment(canvas, sp, Offset(origin.dx, sp.dy), guidePaint, 4, 4);
    }

    // Reta tangente ao vivo y = y0 + m * (x - x0)
    if (viewport.showTangentLine && pt.derivative != null && pt.derivative!.isFinite) {
      final m = pt.derivative!;
      final x1 = viewport.xMin;
      final y1 = pt.y + m * (x1 - pt.x);
      final x2 = viewport.xMax;
      final y2 = pt.y + m * (x2 - pt.x);
      final p1 = mathToScreen(x1, y1, viewport, size);
      final p2 = mathToScreen(x2, y2, viewport, size);

      final tangentPaint = Paint()
        ..color = MoscaroTokens.auroraAmber.withValues(alpha: 0.88)
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke;
      _drawDashedSegment(canvas, p1, p2, tangentPaint, 7, 4);
    }

    // Halo e ponto central
    canvas.drawCircle(
      sp,
      9.0,
      Paint()..color = accent.withValues(alpha: 0.24),
    );
    canvas.drawCircle(
      sp,
      4.8,
      Paint()..color = accent,
    );
    canvas.drawCircle(
      sp,
      4.8,
      Paint()
        ..color = isLight ? Colors.white : MoscaroTokens.backgroundDeep
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke,
    );

    // Pill de leitura de coordenadas e derivada
    final buf = StringBuffer('(${_formatNumber(pt.x)}, ${_formatNumber(pt.y)})');
    if (pt.derivative != null && pt.derivative!.isFinite) {
      buf.write("  f'=${_formatNumber(pt.derivative!)}");
    }
    final tp = _layoutText(
      buf.toString(),
      TextStyle(
        color: MoscaroTokens.textPrimary,
        fontSize: 11.0,
        fontWeight: FontWeight.w600,
      ),
    );

    const padH = 8.0;
    const padV = 4.0;
    final boxW = tp.width + padH * 2;
    final boxH = tp.height + padV * 2;
    var bx = sp.dx + 12;
    var by = sp.dy - boxH - 10;
    if (bx + boxW > size.width - 6) bx = sp.dx - boxW - 12;
    if (by < 6) by = sp.dy + 12;
    bx = bx.clamp(6.0, math.max(6.0, size.width - boxW - 6));
    by = by.clamp(6.0, math.max(6.0, size.height - boxH - 6));

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(bx, by, boxW, boxH),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      rrect,
      Paint()..color = MoscaroTokens.glassTint.withValues(alpha: 0.92),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = accent.withValues(alpha: 0.55)
        ..strokeWidth = 1.0
        ..style = PaintingStyle.stroke,
    );
    tp.paint(canvas, Offset(bx + padH, by + padV));
  }

  // ---------------------------------------------------------------------------
  // Utilitarios de Traco (Solid / Dashed / Dotted + Quebra de Descontinuidades)
  // ---------------------------------------------------------------------------

  void _drawPolylineWithStyle({
    required Canvas canvas,
    required Size size,
    required List<Offset?> points,
    required Color color,
    required double strokeWidth,
    required GraphLineStyle style,
  }) {
    if (points.length < 2) return;

    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final maxJump = size.height * 1.45;
    final path = Path();
    var hasMove = false;
    Offset? prev;

    for (final pt in points) {
      if (pt == null || !pt.dx.isFinite || !pt.dy.isFinite) {
        hasMove = false;
        prev = null;
        continue;
      }
      if (pt.dy < -size.height * 4 || pt.dy > size.height * 5) {
        hasMove = false;
        prev = null;
        continue;
      }
      if (!hasMove) {
        path.moveTo(pt.dx, pt.dy);
        hasMove = true;
      } else if (prev != null && (pt.dy - prev.dy).abs() > maxJump) {
        // Quebra de assintota / descontinuidade
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
      prev = pt;
    }

    if (style == GraphLineStyle.solid) {
      canvas.drawPath(path, paint);
      return;
    }

    final dashLen = style == GraphLineStyle.dashed ? 8.0 : 2.2;
    final gapLen = style == GraphLineStyle.dashed ? 5.0 : 5.0;
    final dashedPath = _buildDashedPath(path, dashLen, gapLen);
    canvas.drawPath(dashedPath, paint);
  }

  Path _buildDashedPath(Path source, double dashLen, double gapLen) {
    final dest = Path();
    for (final PathMetric metric in source.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = math.min(dist + dashLen, metric.length);
        dest.addPath(metric.extractPath(dist, next), Offset.zero);
        dist += dashLen + gapLen;
      }
    }
    return dest;
  }

  void _drawDashedSegment(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint,
    double dashLen,
    double gapLen,
  ) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 1e-3) return;
    final ux = dx / dist;
    final uy = dy / dist;
    var pos = 0.0;
    while (pos < dist) {
      final end = math.min(pos + dashLen, dist);
      canvas.drawLine(
        Offset(a.dx + ux * pos, a.dy + uy * pos),
        Offset(a.dx + ux * end, a.dy + uy * end),
        paint,
      );
      pos += dashLen + gapLen;
    }
  }

  TextPainter _layoutText(String text, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
    tp.layout();
    return tp;
  }

  static String _formatNumber(double v) {
    if (v.abs() < 1e-6) return '0';
    if (v.abs() >= 10000 || (v.abs() > 0 && v.abs() < 1e-3)) {
      return v.toStringAsExponential(1);
    }
    final r = v.roundToDouble();
    if ((v - r).abs() < 1e-4) return r.toInt().toString();
    final s = v.toStringAsFixed(2);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  static String _formatPiTick(double x) {
    final mult = x / math.pi;
    if (mult.abs() < 1e-4) return '0';
    final sign = mult < 0 ? '-' : '';
    final absM = mult.abs();
    final rInt = absM.round();
    if ((absM - rInt).abs() < 1e-3) {
      return rInt == 1 ? '$signπ' : '$sign${rInt}π';
    }
    for (final den in const [2, 3, 4, 6, 8]) {
      final numVal = absM * den;
      final numInt = numVal.round();
      if ((numVal - numInt).abs() < 1e-2) {
        final numStr = numInt == 1 ? '' : '$numInt';
        return '$sign${numStr}π/$den';
      }
    }
    return '${_formatNumber(mult)}π';
  }

  @override
  bool shouldRepaint(covariant Graph2DPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.viewport != viewport ||
        oldDelegate.params != params ||
        oldDelegate.integralRegion != integralRegion ||
        oldDelegate.inspectedPoint != inspectedPoint ||
        oldDelegate.notablePoints != notablePoints ||
        oldDelegate.curveSamples != curveSamples;
  }
}
