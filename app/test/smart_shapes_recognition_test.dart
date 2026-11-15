import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/widgets/ink_models.dart';
import '../lib/widgets/smart_shapes.dart';

List<StrokePoint> _buildPolygonStroke(
  List<Offset> vertices, {
  int pointsPerEdge = 25,
  double jitter = 0.0,
  double endGapRatio = 0.0,
  double overshootRatio = 0.0,
  int cornerClusterPoints = 0,
  int seed = 42,
}) {
  final rng = math.Random(seed);
  final pts = <StrokePoint>[];
  final m = vertices.length;

  for (int i = 0; i < m; i++) {
    final a = vertices[i];
    final b = vertices[(i + 1) % m];

    // Simula desaceleração da caneta nos cantos (agrupamento de amostras)
    for (int c = 0; c < cornerClusterPoints; c++) {
      final jx = jitter > 0 ? (rng.nextDouble() * 2 - 1) * jitter * 0.5 : 0.0;
      final jy = jitter > 0 ? (rng.nextDouble() * 2 - 1) * jitter * 0.5 : 0.0;
      pts.add(StrokePoint(point: a + Offset(jx, jy), pressure: 0.7));
    }

    final isLastEdge = (i == m - 1);
    final maxT = isLastEdge ? (1.0 - endGapRatio + overshootRatio) : 1.0;

    for (int k = 0; k < pointsPerEdge; k++) {
      final t = (k / pointsPerEdge) * maxT;
      if (t > 1.0 && !isLastEdge) break;
      final base = Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t);
      final jx = jitter > 0 ? (rng.nextDouble() * 2 - 1) * jitter : 0.0;
      final jy = jitter > 0 ? (rng.nextDouble() * 2 - 1) * jitter : 0.0;
      pts.add(StrokePoint(point: base + Offset(jx, jy), pressure: 0.6));
    }
  }

  if (endGapRatio == 0.0 && overshootRatio == 0.0) {
    pts.add(StrokePoint(point: vertices.first, pressure: 0.6));
  }

  return pts;
}

Rect _computeBounds(List<StrokePoint> pts) {
  double minX = double.infinity, minY = double.infinity;
  double maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  for (final p in pts) {
    if (p.point.dx < minX) minX = p.point.dx;
    if (p.point.dy < minY) minY = p.point.dy;
    if (p.point.dx > maxX) maxX = p.point.dx;
    if (p.point.dy > maxY) maxY = p.point.dy;
  }
  return Rect.fromLTRB(minX, minY, maxX, maxY);
}

void main() {
  group('SmartShapeEngine - Reconhecimento de Variantes de Triângulos', () {
    test('Triângulo Equilátero (apontando para cima, baixo, esquerda, direita e com desaceleração nos vértices)', () {
      const side = 160.0;
      final h = side * math.sqrt(3) / 2;

      // 1. Apontando para cima
      final eqUp = [
        const Offset(200, 100),
        Offset(200 + side / 2, 100 + h),
        Offset(200 - side / 2, 100 + h),
      ];
      final strokeUp = _buildPolygonStroke(
        eqUp,
        pointsPerEdge: 30,
        jitter: 1.5,
        cornerClusterPoints: 8,
        endGapRatio: 0.06,
      );
      expect(SmartShapeEngine.recognizeDrawnShape(strokeUp), equals(ShapeType.triangle));

      // 2. Apontando para baixo
      final eqDown = [
        const Offset(120, 100),
        const Offset(280, 100),
        Offset(200, 100 + h),
      ];
      final strokeDown = _buildPolygonStroke(
        eqDown,
        pointsPerEdge: 28,
        jitter: 1.8,
        cornerClusterPoints: 6,
        overshootRatio: 0.05,
      );
      expect(SmartShapeEngine.recognizeDrawnShape(strokeDown), equals(ShapeType.triangle));

      // 3. Apontando para a direita
      final eqRight = [
        const Offset(100, 120),
        Offset(100 + h, 200),
        const Offset(100, 280),
      ];
      final strokeRight = _buildPolygonStroke(
        eqRight,
        pointsPerEdge: 25,
        jitter: 1.2,
        cornerClusterPoints: 5,
      );
      expect(SmartShapeEngine.recognizeDrawnShape(strokeRight), equals(ShapeType.triangle));

      // 4. Apontando para a esquerda
      final eqLeft = [
        Offset(100 + h, 120),
        Offset(100 + h, 280),
        const Offset(100, 200),
      ];
      final strokeLeft = _buildPolygonStroke(
        eqLeft,
        pointsPerEdge: 25,
        jitter: 1.4,
        endGapRatio: 0.08,
      );
      expect(SmartShapeEngine.recognizeDrawnShape(strokeLeft), equals(ShapeType.triangle));
    });

    test('Triângulo Isósceles (alto/estreito e largo/obtuso)', () {
      // Alto e agudo
      final isoTall = [
        const Offset(200, 50),
        const Offset(250, 260),
        const Offset(150, 260),
      ];
      final strokeTall = _buildPolygonStroke(isoTall, jitter: 1.5, cornerClusterPoints: 6);
      expect(SmartShapeEngine.recognizeDrawnShape(strokeTall), equals(ShapeType.triangle));

      // Largo e obtuso (ângulo do topo ~120°)
      final isoWide = [
        const Offset(250, 150),
        const Offset(400, 235),
        const Offset(100, 235),
      ];
      final strokeWide = _buildPolygonStroke(isoWide, jitter: 1.2, cornerClusterPoints: 5);
      expect(SmartShapeEngine.recognizeDrawnShape(strokeWide), equals(ShapeType.triangle));
    });

    test('Triângulo Escaleno e Inclinado preserva reconhecimento como triângulo (nunca retângulo)', () {
      final scalene = [
        const Offset(140, 90),
        const Offset(340, 220),
        const Offset(90, 260),
      ];
      final strokeScalene = _buildPolygonStroke(
        scalene,
        jitter: 1.6,
        cornerClusterPoints: 7,
        endGapRatio: 0.05,
      );
      final recognized = SmartShapeEngine.recognizeDrawnShape(strokeScalene);
      expect(recognized, isIn([ShapeType.triangle, ShapeType.triangleRight]));

      final path = SmartShapeEngine.generateRecognizedPath(
        recognized!,
        strokeScalene,
        _computeBounds(strokeScalene),
      );
      final sampled = SmartShapeEngine.samplePathPoints(path, spacing: 4.0);
      expect(sampled.length, greaterThan(10));
    });

    test('Triângulo Retângulo nos 4 quadrantes', () {
      // Inferior esquerdo
      final rtBL = [
        const Offset(100, 100),
        const Offset(100, 260),
        const Offset(260, 260),
      ];
      expect(
        SmartShapeEngine.recognizeDrawnShape(_buildPolygonStroke(rtBL, jitter: 1.2, cornerClusterPoints: 6)),
        equals(ShapeType.triangleRight),
      );

      // Inferior direito
      final rtBR = [
        const Offset(260, 100),
        const Offset(260, 260),
        const Offset(100, 260),
      ];
      expect(
        SmartShapeEngine.recognizeDrawnShape(_buildPolygonStroke(rtBR, jitter: 1.2, cornerClusterPoints: 6)),
        equals(ShapeType.triangleRight),
      );

      // Superior esquerdo
      final rtTL = [
        const Offset(100, 260),
        const Offset(100, 100),
        const Offset(260, 100),
      ];
      expect(
        SmartShapeEngine.recognizeDrawnShape(_buildPolygonStroke(rtTL, jitter: 1.2, cornerClusterPoints: 6)),
        equals(ShapeType.triangleRight),
      );

      // Superior direito
      final rtTR = [
        const Offset(100, 100),
        const Offset(260, 100),
        const Offset(260, 260),
      ];
      expect(
        SmartShapeEngine.recognizeDrawnShape(_buildPolygonStroke(rtTR, jitter: 1.2, cornerClusterPoints: 6)),
        equals(ShapeType.triangleRight),
      );
    });

    test('Demais formas continuam reconhecidas com precisão (Retângulo, Losango, Círculo, Hexágono)', () {
      final rect = [
        const Offset(100, 100),
        const Offset(300, 100),
        const Offset(300, 220),
        const Offset(100, 220),
      ];
      expect(
        SmartShapeEngine.recognizeDrawnShape(_buildPolygonStroke(rect, jitter: 1.2, cornerClusterPoints: 5)),
        equals(ShapeType.rectangle),
      );

      final diamond = [
        const Offset(200, 80),
        const Offset(310, 180),
        const Offset(200, 280),
        const Offset(90, 180),
      ];
      expect(
        SmartShapeEngine.recognizeDrawnShape(_buildPolygonStroke(diamond, jitter: 1.0, cornerClusterPoints: 4)),
        equals(ShapeType.diamond),
      );

      final hex = List.generate(6, (i) {
        final a = (i / 6.0) * 2 * math.pi;
        return Offset(200 + 100 * math.cos(a), 200 + 100 * math.sin(a));
      });
      expect(
        SmartShapeEngine.recognizeDrawnShape(_buildPolygonStroke(hex, pointsPerEdge: 20, jitter: 0.8)),
        equals(ShapeType.hexagon),
      );

      final circlePts = List.generate(80, (i) {
        final a = (i / 80.0) * 2 * math.pi;
        return StrokePoint(point: Offset(200 + 90 * math.cos(a), 200 + 90 * math.sin(a)));
      });
      expect(SmartShapeEngine.recognizeDrawnShape(circlePts), equals(ShapeType.circle));

      // Elipse horizontal achatada (2.5:1) com jitter manual
      final rng = math.Random(99);
      final ellipseHoriz = List.generate(90, (i) {
        final a = (i / 90.0) * 2 * math.pi;
        final jx = (rng.nextDouble() * 2 - 1) * 2.0;
        final jy = (rng.nextDouble() * 2 - 1) * 2.0;
        return StrokePoint(point: Offset(250 + 150 * math.cos(a) + jx, 200 + 60 * math.sin(a) + jy));
      });
      expect(SmartShapeEngine.recognizeDrawnShape(ellipseHoriz), equals(ShapeType.ellipse));

      // Elipse vertical (1:2.2) com jitter manual
      final ellipseVert = List.generate(90, (i) {
        final a = (i / 90.0) * 2 * math.pi;
        final jx = (rng.nextDouble() * 2 - 1) * 2.0;
        final jy = (rng.nextDouble() * 2 - 1) * 2.0;
        return StrokePoint(point: Offset(200 + 55 * math.cos(a) + jx, 200 + 125 * math.sin(a) + jy));
      });
      expect(SmartShapeEngine.recognizeDrawnShape(ellipseVert), equals(ShapeType.ellipse));
    });
  });
}
