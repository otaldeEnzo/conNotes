import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/graph_models.dart';
import '../../services/cas/graph_ffi_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';

/// CustomPainter 3D orbital com Painter's Algorithm (z-sorting de quads),
/// colormap por altura adaptado ao tema ativo, wireframe opcional, curvas de
/// nivel projetadas no plano XY, curvas parametricas 3D, campos vetoriais 3D,
/// plano tangente no ponto inspecionado e caixa delimitadora com eixos (X, Y, Z).
class Graph3DPainter extends CustomPainter {
  final List<GraphSeries> series;
  final GraphCamera3D camera;
  final Map<String, double> params;
  final GraphInspectedPoint? inspectedPoint;
  final int surfaceGridN;

  const Graph3DPainter({
    required this.series,
    required this.camera,
    this.params = const {},
    this.inspectedPoint,
    this.surfaceGridN = 28,
  });

  /// Projeta um ponto normalizado 3D `[-1, 1]^3` para coordenadas 2D de tela
  /// junto com a profundidade de camera `depth` (usada no z-sorting).
  static ({Offset screen, double depth}) projectNormalized(
    GraphVec3 p,
    GraphCamera3D camera,
    Size size,
  ) {
    final cy = math.cos(camera.yaw);
    final sy = math.sin(camera.yaw);
    final cp = math.cos(camera.pitch);
    final sp = math.sin(camera.pitch);

    // Rotacao orbital: yaw em torno de Z, depois pitch em torno do eixo horizontal
    final rx = p.x * cy - p.y * sy;
    final ry = p.x * sy + p.y * cy;
    final rz = p.z;

    final sx3 = rx;
    final sy3 = ry * sp + rz * cp;
    final depth = ry * cp - rz * sp;

    const cameraDist = 4.2;
    final perspective = cameraDist / (cameraDist - depth).clamp(0.8, 12.0);
    final scale = math.min(size.width, size.height) * 0.34 * camera.zoom * perspective;

    final cx = size.width * 0.5;
    final cyScreen = size.height * 0.52;
    return (
      screen: Offset(cx + sx3 * scale, cyScreen - sy3 * scale),
      depth: depth,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final theme = MoscaroThemeController.instance.currentTheme;
    final isLight = MoscaroTokens.isLight;
    final accentPrimary = theme.accentPrimary;
    final accentSecondary = theme.accentSecondary;

    final service = GraphFfiService.instance;

    // 1. Pre-avalia superficies 3D para determinar escala Z unificada
    final surfaces = <({GraphSeries series, GraphSurface3DData data})>[];
    var globalZMin = double.infinity;
    var globalZMax = double.negativeInfinity;

    for (final s in series) {
      if (!s.isVisible || s.mode != GraphMode.surface3d) continue;
      final data = service.evaluateSurface3D(
        expression: s.expression,
        xMin: camera.xMin,
        xMax: camera.xMax,
        yMin: camera.yMin,
        yMax: camera.yMax,
        gridN: surfaceGridN,
        contourLevels: camera.showContours ? 8 : 0,
        params: params,
      );
      if (data.gridN > 0) {
        surfaces.add((series: s, data: data));
        if (data.zMin < globalZMin) globalZMin = data.zMin;
        if (data.zMax > globalZMax) globalZMax = data.zMax;
      }
    }

    if (!globalZMin.isFinite || !globalZMax.isFinite) {
      globalZMin = -2.0;
      globalZMax = 2.0;
    } else if ((globalZMax - globalZMin).abs() < 1e-6) {
      globalZMin -= 1.0;
      globalZMax += 1.0;
    }

    GraphVec3 toNorm(double x, double y, double z) {
      final nx = ((x - camera.xMin) / math.max(1e-6, camera.xMax - camera.xMin)) * 2.0 - 1.0;
      final ny = ((y - camera.yMin) / math.max(1e-6, camera.yMax - camera.yMin)) * 2.0 - 1.0;
      final nz = ((z - globalZMin) / math.max(1e-6, globalZMax - globalZMin)) * 1.6 - 0.8;
      return GraphVec3(nx, ny, nz.clamp(-1.3, 1.3));
    }

    // 2. Caixa delimitadora + grade de chao + eixos (X, Y, Z)
    if (camera.showAxes) {
      _drawBoundingBoxAndAxes(canvas, size, isLight, globalZMin, globalZMax);
    }

    // 3. Curvas de nivel (contours) projetadas no plano inferior XY (z = -0.8)
    if (camera.showContours) {
      for (final item in surfaces) {
        _drawContoursOnFloor(
          canvas: canvas,
          size: size,
          contours: item.data.contours,
          zMin: globalZMin,
          zMax: globalZMax,
          toNorm: toNorm,
          accentPrimary: accentPrimary,
          accentSecondary: accentSecondary,
        );
      }
    }

    // 4. Superficies 3D com Painter's Algorithm (z-sorting de quads)
    final allQuads = <_SurfaceQuad>[];
    for (final item in surfaces) {
      _collectSurfaceQuads(
        item.data,
        toNorm,
        size,
        globalZMin,
        globalZMax,
        accentPrimary,
        accentSecondary,
        allQuads,
      );
    }
    allQuads.sort((a, b) => a.depth.compareTo(b.depth));

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final wirePaint = Paint()
      ..color = isLight
          ? Colors.black.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.15)
      ..strokeWidth = 0.65
      ..style = PaintingStyle.stroke;

    for (final q in allQuads) {
      final path = Path()
        ..moveTo(q.p0.dx, q.p0.dy)
        ..lineTo(q.p1.dx, q.p1.dy)
        ..lineTo(q.p2.dx, q.p2.dy)
        ..lineTo(q.p3.dx, q.p3.dy)
        ..close();

      fillPaint.color = q.color;
      canvas.drawPath(path, fillPaint);

      if (camera.showWireframe) {
        canvas.drawPath(path, wirePaint);
      }
    }

    // 5. Curvas parametricas 3D e campos vetoriais 3D
    for (final s in series) {
      if (!s.isVisible) continue;
      if (s.mode == GraphMode.parametric3d) {
        _drawParametric3D(canvas, size, s, service, toNorm);
      } else if (s.mode == GraphMode.vectorField3d) {
        _drawVectorField3D(
          canvas,
          size,
          s,
          service,
          toNorm,
          globalZMin,
          globalZMax,
          accentPrimary,
        );
      }
    }

    // 6. Plano tangente no ponto inspecionado
    if (camera.showTangentPlane && inspectedPoint != null) {
      _drawTangentPlane(
        canvas: canvas,
        size: size,
        pt: inspectedPoint!,
        surfaces: surfaces,
        service: service,
        toNorm: toNorm,
        accent: accentPrimary,
      );
    }

    canvas.restore();
  }

  // ---------------------------------------------------------------------------
  // Caixa Delimitadora & Eixos (X, Y, Z)
  // ---------------------------------------------------------------------------

  void _drawBoundingBoxAndAxes(
    Canvas canvas,
    Size size,
    bool isLight,
    double zMin,
    double zMax,
  ) {
    final boxColor = isLight
        ? Colors.black.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.16);
    final floorGridColor = isLight
        ? Colors.black.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.07);

    final boxPaint = Paint()
      ..color = boxColor
      ..strokeWidth = 1.0;
    final gridPaint = Paint()
      ..color = floorGridColor
      ..strokeWidth = 0.7;

    Offset proj(double x, double y, double z) =>
        projectNormalized(GraphVec3(x, y, z), camera, size).screen;

    // Grade no chao (z = -0.8)
    const steps = 4;
    for (var i = 0; i <= steps; i++) {
      final t = -1.0 + 2.0 * i / steps;
      canvas.drawLine(proj(t, -1.0, -0.8), proj(t, 1.0, -0.8), gridPaint);
      canvas.drawLine(proj(-1.0, t, -0.8), proj(1.0, t, -0.8), gridPaint);
    }

    // Arestas da caixa [-1,1] x [-1,1] x [-0.8,0.8]
    const corners = [
      GraphVec3(-1, -1, -0.8),
      GraphVec3(1, -1, -0.8),
      GraphVec3(1, 1, -0.8),
      GraphVec3(-1, 1, -0.8),
      GraphVec3(-1, -1, 0.8),
      GraphVec3(1, -1, 0.8),
      GraphVec3(1, 1, 0.8),
      GraphVec3(-1, 1, 0.8),
    ];
    final projected = corners
        .map((c) => projectNormalized(c, camera, size).screen)
        .toList();

    const edges = [
      [0, 1], [1, 2], [2, 3], [3, 0], // base
      [4, 5], [5, 6], [6, 7], [7, 4], // topo
      [0, 4], [1, 5], [2, 6], [3, 7], // colunas
    ];
    for (final e in edges) {
      canvas.drawLine(projected[e[0]], projected[e[1]], boxPaint);
    }

    // Eixos destacados (X, Y, Z) a partir do canto (-1, -1, -0.8)
    final origin = projected[0];
    final xEnd = projected[1];
    final yEnd = projected[3];
    final zEnd = projected[4];

    canvas.drawLine(
      origin,
      xEnd,
      Paint()
        ..color = MoscaroTokens.auroraPink.withValues(alpha: 0.78)
        ..strokeWidth = 1.8,
    );
    canvas.drawLine(
      origin,
      yEnd,
      Paint()
        ..color = MoscaroTokens.auroraGreen.withValues(alpha: 0.78)
        ..strokeWidth = 1.8,
    );
    canvas.drawLine(
      origin,
      zEnd,
      Paint()
        ..color = MoscaroTokens.auroraBlue.withValues(alpha: 0.78)
        ..strokeWidth = 1.8,
    );

    _drawAxisLabel(canvas, xEnd, 'X [${_fmt(camera.xMax)}]', MoscaroTokens.auroraPink);
    _drawAxisLabel(canvas, yEnd, 'Y [${_fmt(camera.yMax)}]', MoscaroTokens.auroraGreen);
    _drawAxisLabel(canvas, zEnd, 'Z [${_fmt(zMax)}]', MoscaroTokens.auroraBlue);
    _drawAxisLabel(
      canvas,
      origin,
      '(${_fmt(camera.xMin)}, ${_fmt(camera.yMin)}, ${_fmt(zMin)})',
      MoscaroTokens.textMuted,
    );
  }

  void _drawAxisLabel(Canvas canvas, Offset pos, String text, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 10.0,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, Offset(pos.dx + 4, pos.dy - tp.height * 0.5));
  }

  // ---------------------------------------------------------------------------
  // Superficie 3D (Quads + Iluminacao Difusa + Colormap Tematico)
  // ---------------------------------------------------------------------------

  void _collectSurfaceQuads(
    GraphSurface3DData data,
    GraphVec3 Function(double, double, double) toNorm,
    Size size,
    double zMin,
    double zMax,
    Color accentPrimary,
    Color accentSecondary,
    List<_SurfaceQuad> out,
  ) {
    final n = data.gridN;
    final lightDir = const GraphVec3(0.45, -0.35, 0.82);

    for (var j = 0; j < n; j++) {
      final y0 = data.ys[j];
      final y1 = data.ys[j + 1];
      for (var i = 0; i < n; i++) {
        final z00 = data.zGrid[j][i];
        final z10 = data.zGrid[j][i + 1];
        final z11 = data.zGrid[j + 1][i + 1];
        final z01 = data.zGrid[j + 1][i];
        if (z00 == null || z10 == null || z11 == null || z01 == null) continue;

        final x0 = data.xs[i];
        final x1 = data.xs[i + 1];

        final v0 = toNorm(x0, y0, z00);
        final v1 = toNorm(x1, y0, z10);
        final v2 = toNorm(x1, y1, z11);
        final v3 = toNorm(x0, y1, z01);

        final p0 = projectNormalized(v0, camera, size);
        final p1 = projectNormalized(v1, camera, size);
        final p2 = projectNormalized(v2, camera, size);
        final p3 = projectNormalized(v3, camera, size);

        final avgDepth = 0.25 * (p0.depth + p1.depth + p2.depth + p3.depth);
        final avgZ = 0.25 * (z00 + z10 + z11 + z01);
        final heightT = ((avgZ - zMin) / math.max(1e-6, zMax - zMin)).clamp(0.0, 1.0);

        // Normal aproximada para iluminacao difusa suave
        final e1 = v1 - v0;
        final e2 = v3 - v0;
        final normal = e1.cross(e2);
        final nLen = math.sqrt(
          normal.x * normal.x + normal.y * normal.y + normal.z * normal.z,
        );
        var shade = 0.85;
        if (nLen > 1e-6) {
          final ndotl = ((normal.x * lightDir.x +
                      normal.y * lightDir.y +
                      normal.z * lightDir.z) /
                  nLen)
              .abs();
          shade = 0.58 + 0.42 * ndotl;
        }

        final baseColor = _heightColormap(heightT, accentPrimary, accentSecondary);
        final shadedColor = Color.fromARGB(
          (0.86 * 255).round(),
          (baseColor.r * 255 * shade).round().clamp(0, 255),
          (baseColor.g * 255 * shade).round().clamp(0, 255),
          (baseColor.b * 255 * shade).round().clamp(0, 255),
        );

        out.add(_SurfaceQuad(
          p0: p0.screen,
          p1: p1.screen,
          p2: p2.screen,
          p3: p3.screen,
          depth: avgDepth,
          color: shadedColor,
        ));
      }
    }
  }

  Color _heightColormap(double t, Color accentPrimary, Color accentSecondary) {
    final lowColor = Color.lerp(
      MoscaroTokens.backgroundSurface,
      accentSecondary,
      0.72,
    )!;
    final midColor = accentPrimary;
    final highColor = Color.lerp(accentPrimary, Colors.white, 0.55)!;

    if (t < 0.55) {
      return Color.lerp(lowColor, midColor, t / 0.55)!;
    }
    return Color.lerp(midColor, highColor, (t - 0.55) / 0.45)!;
  }

  // ---------------------------------------------------------------------------
  // Curvas de Nivel (Contours), Parametricas 3D, Campos 3D & Plano Tangente
  // ---------------------------------------------------------------------------

  void _drawContoursOnFloor({
    required Canvas canvas,
    required Size size,
    required List<GraphImplicitSegment> contours,
    required double zMin,
    required double zMax,
    required GraphVec3 Function(double, double, double) toNorm,
    required Color accentPrimary,
    required Color accentSecondary,
  }) {
    if (contours.isEmpty) return;
    final paint = Paint()
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    for (final seg in contours) {
      final t = ((seg.level - zMin) / math.max(1e-6, zMax - zMin)).clamp(0.0, 1.0);
      paint.color = _heightColormap(t, accentPrimary, accentSecondary)
          .withValues(alpha: 0.62);

      final n1 = toNorm(seg.start.dx, seg.start.dy, zMin);
      final n2 = toNorm(seg.end.dx, seg.end.dy, zMin);
      final p1 = projectNormalized(GraphVec3(n1.x, n1.y, -0.8), camera, size).screen;
      final p2 = projectNormalized(GraphVec3(n2.x, n2.y, -0.8), camera, size).screen;
      canvas.drawLine(p1, p2, paint);
    }
  }

  void _drawParametric3D(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
    GraphVec3 Function(double, double, double) toNorm,
  ) {
    final pts = service.evaluateParametric3D(
      expressionX: s.expression,
      expressionY: s.expressionY ?? 'sin(t)',
      expressionZ: s.expressionZ ?? 't / 4',
      tMin: s.domainMin ?? -2 * math.pi,
      tMax: s.domainMax ?? 2 * math.pi,
      steps: 280,
      params: params,
    );
    if (pts.length < 2) return;

    final paint = Paint()
      ..color = s.color
      ..strokeWidth = s.strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final path = Path();
    var started = false;
    for (final v in pts) {
      if (v == null) {
        started = false;
        continue;
      }
      final p = projectNormalized(toNorm(v.x, v.y, v.z), camera, size).screen;
      if (!started) {
        path.moveTo(p.dx, p.dy);
        started = true;
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(path, paint);
  }

  void _drawVectorField3D(
    Canvas canvas,
    Size size,
    GraphSeries s,
    GraphFfiService service,
    GraphVec3 Function(double, double, double) toNorm,
    double zMin,
    double zMax,
    Color accent,
  ) {
    final vectors = service.evaluateVectorField3D(
      expressionX: s.expression,
      expressionY: s.expressionY ?? '0',
      expressionZ: s.expressionZ ?? '0',
      xMin: camera.xMin,
      xMax: camera.xMax,
      yMin: camera.yMin,
      yMax: camera.yMax,
      zMin: zMin,
      zMax: zMax,
      gridN: 5,
      params: params,
    );
    if (vectors.isEmpty) return;

    var maxMag = 1e-6;
    for (final v in vectors) {
      if (v.magnitude > maxMag) maxMag = v.magnitude;
    }

    final spanX = (camera.xMax - camera.xMin) / 6.5;
    final spanY = (camera.yMax - camera.yMin) / 6.5;
    final spanZ = (zMax - zMin) / 6.5;

    final paint = Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    for (final v in vectors) {
      if (v.magnitude < 1e-9) continue;
      final t = (v.magnitude / maxMag).clamp(0.0, 1.0);
      paint.color = Color.lerp(accent, MoscaroTokens.auroraPink, t)!
          .withValues(alpha: 0.85);

      final scale = 0.4 + 0.6 * math.sqrt(t);
      final tip = GraphVec3(
        v.origin.x + (v.direction.x / v.magnitude) * spanX * scale,
        v.origin.y + (v.direction.y / v.magnitude) * spanY * scale,
        v.origin.z + (v.direction.z / v.magnitude) * spanZ * scale,
      );

      final pStart = projectNormalized(
        toNorm(v.origin.x, v.origin.y, v.origin.z),
        camera,
        size,
      ).screen;
      final pEnd = projectNormalized(
        toNorm(tip.x, tip.y, tip.z),
        camera,
        size,
      ).screen;

      canvas.drawLine(pStart, pEnd, paint);
      canvas.drawCircle(pEnd, 2.2, Paint()..color = paint.color);
    }
  }

  void _drawTangentPlane({
    required Canvas canvas,
    required Size size,
    required GraphInspectedPoint pt,
    required List<({GraphSeries series, GraphSurface3DData data})> surfaces,
    required GraphFfiService service,
    required GraphVec3 Function(double, double, double) toNorm,
    required Color accent,
  }) {
    GraphSeries? target;
    for (final item in surfaces) {
      if (item.series.id == pt.seriesId) {
        target = item.series;
        break;
      }
    }
    target ??= surfaces.isNotEmpty ? surfaces.first.series : null;
    if (target == null) return;

    final plane = service.computeTangentPlane3D(
      expression: target.expression,
      x0: pt.x,
      y0: pt.y,
      params: params,
    );
    if (plane == null) return;

    final dx = (camera.xMax - camera.xMin) * 0.14;
    final dy = (camera.yMax - camera.yMin) * 0.14;

    final corners = [
      (plane.x0 - dx, plane.y0 - dy),
      (plane.x0 + dx, plane.y0 - dy),
      (plane.x0 + dx, plane.y0 + dy),
      (plane.x0 - dx, plane.y0 + dy),
    ].map((c) {
      final z = plane.evaluate(c.$1, c.$2);
      return projectNormalized(toNorm(c.$1, c.$2, z), camera, size).screen;
    }).toList();

    final path = Path()
      ..moveTo(corners[0].dx, corners[0].dy)
      ..lineTo(corners[1].dx, corners[1].dy)
      ..lineTo(corners[2].dx, corners[2].dy)
      ..lineTo(corners[3].dx, corners[3].dy)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = MoscaroTokens.auroraAmber.withValues(alpha: 0.28)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = MoscaroTokens.auroraAmber.withValues(alpha: 0.92)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke,
    );

    final center = projectNormalized(
      toNorm(plane.x0, plane.y0, plane.z0),
      camera,
      size,
    ).screen;
    canvas.drawCircle(center, 4.5, Paint()..color = accent);
  }

  static String _fmt(double v) {
    if (v.abs() < 1e-6) return '0';
    final r = v.roundToDouble();
    if ((v - r).abs() < 1e-3) return r.toInt().toString();
    return v.toStringAsFixed(1);
  }

  @override
  bool shouldRepaint(covariant Graph3DPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.camera != camera ||
        oldDelegate.params != params ||
        oldDelegate.inspectedPoint != inspectedPoint ||
        oldDelegate.surfaceGridN != surfaceGridN;
  }
}

class _SurfaceQuad {
  final Offset p0;
  final Offset p1;
  final Offset p2;
  final Offset p3;
  final double depth;
  final Color color;

  const _SurfaceQuad({
    required this.p0,
    required this.p1,
    required this.p2,
    required this.p3,
    required this.depth,
    required this.color,
  });
}
