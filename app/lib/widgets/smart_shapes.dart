import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'ink_models.dart';

/// Categorias de Formas Geométricas
enum ShapeCategory {
  lines,     // Linhas & Vetores
  circles,   // Círculos & Elipses
  triangles, // Triângulos
  polygons,  // Polígonos
}

/// Tipos de Formas Geométricas
enum ShapeType {
  line,
  arrow,
  doubleArrow,
  circle,
  ellipse,
  triangle,
  triangleRight,
  rectangle,
  diamond,
  hexagon,
}

/// Motor de Reconhecimento e Geração Geométrica Exata (Smart Shapes)
class SmartShapeEngine {
  /// Gera o Path geométrico exato (com retas puras, arcos suaves e cantos nítidos)
  static Path generateShapePath(ShapeType type, Offset start, Offset end) {
    final path = Path();

    switch (type) {
      case ShapeType.line:
        path.moveTo(start.dx, start.dy);
        path.lineTo(end.dx, end.dy);
        break;

      case ShapeType.arrow:
        path.moveTo(start.dx, start.dy);
        path.lineTo(end.dx, end.dy);

        final dist = (end - start).distance;
        if (dist > 2.0) {
          final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
          final arrowHeadLength = math.min(22.0, math.max(10.0, dist * 0.30));
          final wing1 = end - Offset(math.cos(angle - 0.45) * arrowHeadLength, math.sin(angle - 0.45) * arrowHeadLength);
          final wing2 = end - Offset(math.cos(angle + 0.45) * arrowHeadLength, math.sin(angle + 0.45) * arrowHeadLength);

          path.moveTo(wing1.dx, wing1.dy);
          path.lineTo(end.dx, end.dy);
          path.lineTo(wing2.dx, wing2.dy);
        }
        break;

      case ShapeType.doubleArrow:
        path.moveTo(start.dx, start.dy);
        path.lineTo(end.dx, end.dy);

        final dist = (end - start).distance;
        if (dist > 4.0) {
          final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
          final arrowHeadLength = math.min(20.0, math.max(8.0, dist * 0.25));

          // Ponta em end
          final wing1 = end - Offset(math.cos(angle - 0.45) * arrowHeadLength, math.sin(angle - 0.45) * arrowHeadLength);
          final wing2 = end - Offset(math.cos(angle + 0.45) * arrowHeadLength, math.sin(angle + 0.45) * arrowHeadLength);
          path.moveTo(wing1.dx, wing1.dy);
          path.lineTo(end.dx, end.dy);
          path.lineTo(wing2.dx, wing2.dy);

          // Ponta em start
          final wing3 = start + Offset(math.cos(angle - 0.45) * arrowHeadLength, math.sin(angle - 0.45) * arrowHeadLength);
          final wing4 = start + Offset(math.cos(angle + 0.45) * arrowHeadLength, math.sin(angle + 0.45) * arrowHeadLength);
          path.moveTo(wing3.dx, wing3.dy);
          path.lineTo(start.dx, start.dy);
          path.lineTo(wing4.dx, wing4.dy);
        }
        break;

      case ShapeType.circle:
        final center = (start + end) / 2.0;
        final radius = (end - start).distance / 2.0;
        path.addOval(Rect.fromCircle(center: center, radius: math.max(1.0, radius)));
        break;

      case ShapeType.ellipse:
        final rect = Rect.fromPoints(start, end);
        path.addOval(rect);
        break;

      case ShapeType.triangle:
        final rect = Rect.fromPoints(start, end);
        final apexY = start.dy;
        final baseY = end.dy;
        path.moveTo(rect.center.dx, apexY);
        path.lineTo(rect.right, baseY);
        path.lineTo(rect.left, baseY);
        path.close();
        break;

      case ShapeType.triangleRight:
        path.moveTo(start.dx, start.dy);
        path.lineTo(start.dx, end.dy);
        path.lineTo(end.dx, end.dy);
        path.close();
        break;

      case ShapeType.rectangle:
        path.addRect(Rect.fromPoints(start, end));
        break;

      case ShapeType.diamond:
        final rect = Rect.fromPoints(start, end);
        path.moveTo(rect.center.dx, rect.top);
        path.lineTo(rect.right, rect.center.dy);
        path.lineTo(rect.center.dx, rect.bottom);
        path.lineTo(rect.left, rect.center.dy);
        path.close();
        break;

      case ShapeType.hexagon:
        final center = (start + end) / 2.0;
        final radius = (end - start).distance / 2.0;
        for (int i = 0; i < 6; i++) {
          final theta = (i / 6.0) * 2.0 * math.pi - (math.pi / 6.0);
          final pt = Offset(center.dx + radius * math.cos(theta), center.dy + radius * math.sin(theta));
          if (i == 0) {
            path.moveTo(pt.dx, pt.dy);
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        }
        path.close();
        break;
    }

    return path;
  }

  /// Gera os pontos vetoriais discretos para uma forma geométrica
  static List<StrokePoint> samplePathPoints(Path path, {double spacing = 5.0, double pressure = 1.0}) {
    final points = <StrokePoint>[];
    for (final metric in path.computeMetrics()) {
      final length = metric.length;
      if (length <= 0) continue;
      double dist = 0.0;
      while (dist <= length) {
        final tangent = metric.getTangentForOffset(dist);
        if (tangent != null) {
          points.add(StrokePoint(point: tangent.position, pressure: pressure));
        }
        dist += spacing;
      }
      final lastTangent = metric.getTangentForOffset(length);
      if (lastTangent != null && (points.isEmpty || points.last.point != lastTangent.position)) {
        points.add(StrokePoint(point: lastTangent.position, pressure: pressure));
      }
    }
    return points;
  }

  /// Localiza a ponta real do eixo da seta (o ponto mais distante da origem do traço)
  static Offset findArrowTipPoint(List<StrokePoint> strokePoints) {
    if (strokePoints.isEmpty) return Offset.zero;
    final start = strokePoints.first.point;
    Offset furthest = strokePoints.last.point;
    double maxDistSq = -1.0;
    for (final p in strokePoints) {
      final dSq = (p.point - start).distanceSquared;
      if (dSq > maxDistSq) {
        maxDistSq = dSq;
        furthest = p.point;
      }
    }
    return furthest;
  }

  /// Gera o Path perfeito para uma forma reconhecida a partir do traço livre e de sua orientação original
  static Path generateRecognizedPath(ShapeType type, List<StrokePoint> strokePoints, Rect bounds) {
    if (strokePoints.isEmpty) {
      return generateShapePath(type, bounds.topLeft, bounds.bottomRight);
    }

    if (type == ShapeType.line) {
      return generateShapePath(type, strokePoints.first.point, strokePoints.last.point);
    }

    if (type == ShapeType.arrow || type == ShapeType.doubleArrow) {
      return generateShapePath(type, strokePoints.first.point, findArrowTipPoint(strokePoints));
    }

    final rawOffsets = strokePoints.map((p) => p.point).toList();
    final resampled = _resampleClosedLoop(rawOffsets, targetCount: 120);
    final cornerIndices = _detectCornerIndices(resampled);
    final corners = cornerIndices.map((i) => resampled[i]).toList();

    if (type == ShapeType.triangle || type == ShapeType.triangleRight) {
      final fittedVertices = _extractBestTriangleVertices(corners, resampled, bounds);
      if (fittedVertices.length == 3) {
        final v = _regularizeTriangleVertices(type, fittedVertices, bounds);
        final path = Path()
          ..moveTo(v[0].dx, v[0].dy)
          ..lineTo(v[1].dx, v[1].dy)
          ..lineTo(v[2].dx, v[2].dy)
          ..close();
        return path;
      }

      if (type == ShapeType.triangleRight) {
        return generateShapePath(type, bounds.topLeft, bounds.bottomRight);
      }
      return generateShapePath(type, bounds.topLeft, bounds.bottomRight);
    }

    return generateShapePath(type, bounds.topLeft, bounds.bottomRight);
  }

  /// Gera os pontos para qualquer forma geométrica
  static List<StrokePoint> generateShapePoints(
    ShapeType type,
    Offset start,
    Offset end, {
    double pressure = 1.0,
  }) {
    final path = generateShapePath(type, start, end);
    return samplePathPoints(path, pressure: pressure);
  }

  /// Reconhece automaticamente com alta precisão se um traço corresponde a uma forma geométrica
  static ShapeType? recognizeDrawnShape(List<StrokePoint> strokePoints) {
    if (strokePoints.length < 12) return null;

    final first = strokePoints.first.point;
    final last = strokePoints.last.point;

    // 1. Calcula o comprimento percorrido e bounding box
    double pathLength = 0.0;
    double minX = double.infinity, minY = double.infinity;
    double maxX = double.negativeInfinity, maxY = double.negativeInfinity;

    for (int i = 0; i < strokePoints.length - 1; i++) {
      final p0 = strokePoints[i].point;
      final p1 = strokePoints[i + 1].point;
      pathLength += (p1 - p0).distance;

      if (p0.dx < minX) minX = p0.dx;
      if (p0.dy < minY) minY = p0.dy;
      if (p0.dx > maxX) maxX = p0.dx;
      if (p0.dy > maxY) maxY = p0.dy;
    }
    if (last.dx < minX) minX = last.dx;
    if (last.dy < minY) minY = last.dy;
    if (last.dx > maxX) maxX = last.dx;
    if (last.dy > maxY) maxY = last.dy;

    if (pathLength < 16.0) return null;

    final bounds = Rect.fromLTRB(minX, minY, maxX, maxY);
    final diag = math.sqrt(bounds.width * bounds.width + bounds.height * bounds.height);
    final directDist = (last - first).distance;
    final isClosed = directDist < pathLength * 0.25 || directDist < diag * 0.32;

    // 2. Traço Aberto: Linha Reta vs Seta vs Seta Dupla
    if (!isClosed) {
      final directRatio = directDist / pathLength;

      if (strokePoints.length > 12) {
        final endShaftIdx = (strokePoints.length * 0.70).round();
        final endShaft = strokePoints[endShaftIdx].point;
        final shaftVec = endShaft - first;
        final endHeadVec = last - endShaft;

        final isEndArrow = shaftVec.distance > 8.0 &&
            endHeadVec.distance > 4.0 &&
            (shaftVec.dx * endHeadVec.dx + shaftVec.dy * endHeadVec.dy) /
                    (shaftVec.distance * endHeadVec.distance) <
                -0.20;

        if (isEndArrow) {
          final startShaftIdx = (strokePoints.length * 0.30).round();
          final startShaft = strokePoints[startShaftIdx].point;
          final startHeadVec = first - startShaft;
          final isStartArrow = startHeadVec.distance > 4.0 &&
              (shaftVec.dx * startHeadVec.dx + shaftVec.dy * startHeadVec.dy) /
                      (shaftVec.distance * startHeadVec.distance) >
                  0.20;

          if (isStartArrow) {
            return ShapeType.doubleArrow;
          }
          return ShapeType.arrow;
        }
      }

      if (directRatio > 0.85) {
        return ShapeType.line;
      }
      return null;
    }

    // 3. Traço Fechado: Amostragem Equidistante + Ajuste Geométrico de Polígonos
    final rawOffsets = strokePoints.map((p) => p.point).toList();
    final resampled = _resampleClosedLoop(rawOffsets, targetCount: 120);
    final cornerIndices = _detectCornerIndices(resampled);
    final corners = cornerIndices.map((i) => resampled[i]).toList();
    final cornerCount = corners.length;

    // 3.1 Zero ou 1 canto -> Círculo ou Elipse Suave
    if (cornerCount <= 1) {
      final maxDim = math.max(bounds.width, bounds.height);
      final approxPerimeter = math.pi * maxDim;
      if (maxDim < 8.0 ||
          pathLength > approxPerimeter * 2.6 ||
          pathLength < approxPerimeter * 0.45) {
        return null;
      }

      final ratio = bounds.width / (bounds.height + 0.001);
      if (ratio >= 0.80 && ratio <= 1.25) {
        return ShapeType.circle;
      }
      return ShapeType.ellipse;
    }

    // 3.2 Avaliação Geométrica de Triângulo vs Elipse/Círculo
    final ellipseError = _ellipseFitMeanError(resampled, bounds) / math.max(1.0, diag);
    final bestTri = _extractBestTriangleVertices(corners, resampled, bounds);
    if (bestTri.length == 3) {
      final triError = _polygonFitMeanError(resampled, bestTri) / math.max(1.0, diag);
      final quadVertices = (cornerCount >= 4 && cornerCount <= 5)
          ? _extractBestQuadVertices(corners, resampled)
          : <Offset>[];
      final quadError = quadVertices.length == 4
          ? _polygonFitMeanError(resampled, quadVertices) / math.max(1.0, diag)
          : double.infinity;
      final bestPolyError = math.min(triError, quadError);

      // Se a forma se ajusta melhor a uma elipse/círculo do que a qualquer triângulo ou quadrilátero
      if (cornerCount < 6 && ellipseError < bestPolyError * 0.90 && ellipseError < 0.045) {
        final ratio = bounds.width / (bounds.height + 0.001);
        if (ratio >= 0.80 && ratio <= 1.25) {
          return ShapeType.circle;
        }
        return ShapeType.ellipse;
      }

      if (cornerCount == 3) {
        return _classifyTriangle(bestTri[0], bestTri[1], bestTri[2]);
      }

      if (cornerCount == 2) {
        if (triError < 0.085) {
          return _classifyTriangle(bestTri[0], bestTri[1], bestTri[2]);
        }
      }

      if (cornerCount >= 4 && cornerCount <= 5) {
        final quadVertices = _extractBestQuadVertices(corners, resampled);
        final quadError = quadVertices.length == 4
            ? _polygonFitMeanError(resampled, quadVertices) / math.max(1.0, diag)
            : double.infinity;

        // Se 3 vértices já explicam o contorno quase tão bem quanto 4 (ex: 4º canto é artefato de fechamento ou leve curva),
        // ou se a razão de área preenchida da bounding box é típica de triângulo (~0.5 vs ~1.0 do retângulo)
        final polyArea = _polygonArea(resampled);
        final boxArea = math.max(1.0, bounds.width * bounds.height);
        final areaFillRatio = polyArea / boxArea;

        if (triError < 0.055 && (triError <= quadError * 1.35 || areaFillRatio < 0.64)) {
          return _classifyTriangle(bestTri[0], bestTri[1], bestTri[2]);
        }
      }
    }

    // 3.3 Avaliação de Quadrilátero (Retângulo, Quadrado ou Losango)
    if (cornerCount == 4 || cornerCount == 5) {
      final quad = _extractBestQuadVertices(corners, resampled);
      if (quad.length == 4) {
        if (_isDiamondShape(quad, bounds)) {
          return ShapeType.diamond;
        }
        return ShapeType.rectangle;
      }
    }

    // 3.4 Hexágono
    if (cornerCount == 6) {
      return ShapeType.hexagon;
    }

    // 3.5 Mais de 5 cantos ou contorno suave com falsos picos -> Testa circularidade e razão de área
    final polyArea = _polygonArea(resampled);
    final circularity = (4.0 * math.pi * polyArea) / (pathLength * pathLength);
    if (circularity > 0.68) {
      final ratio = bounds.width / (bounds.height + 0.001);
      if (ratio >= 0.80 && ratio <= 1.25) {
        return ShapeType.circle;
      }
      return ShapeType.ellipse;
    }

    // Se a área preenchida na bounding box for próxima de metade (~0.5), verifica se é triângulo
    final boxArea = math.max(1.0, bounds.width * bounds.height);
    if (bestTri.length == 3 && (polyArea / boxArea) < 0.62) {
      final triError = _polygonFitMeanError(resampled, bestTri) / math.max(1.0, diag);
      if (triError < 0.075) {
        return _classifyTriangle(bestTri[0], bestTri[1], bestTri[2]);
      }
    }

    return ShapeType.rectangle;
  }

  /// Reamostra o contorno fechado em N pontos equidistantes no espaço 2D,
  /// removendo rabiscos/ganchos de início e fim e unificando a junção do loop.
  static List<Offset> _resampleClosedLoop(List<Offset> rawPts, {int targetCount = 120}) {
    if (rawPts.length < 4) return List<Offset>.from(rawPts);

    // Calcula comprimento total
    double totalLen = 0.0;
    for (int i = 0; i < rawPts.length - 1; i++) {
      totalLen += (rawPts[i + 1] - rawPts[i]).distance;
    }
    if (totalLen < 8.0) return List<Offset>.from(rawPts);

    // Verifica se o início e o fim se cruzam (overshoot) ou têm pequena folga
    // Procura a menor distância entre os primeiros 15% e os últimos 15% do traço
    int trimStart = 0;
    int trimEnd = rawPts.length - 1;
    final margin = math.max(2, (rawPts.length * 0.16).round());
    if (rawPts.length > margin * 3) {
      double bestDistSq = double.infinity;
      for (int i = 0; i <= margin; i++) {
        for (int j = rawPts.length - 1 - margin; j < rawPts.length; j++) {
          final dSq = (rawPts[i] - rawPts[j]).distanceSquared;
          if (dSq < bestDistSq) {
            bestDistSq = dSq;
            trimStart = i;
            trimEnd = j;
          }
        }
      }
    }

    final trimmed = rawPts.sublist(trimStart, trimEnd + 1);
    if (trimmed.length < 4) return List<Offset>.from(rawPts);

    // Fecha o ciclo suavemente conectando o último ponto ao primeiro
    final loopPts = List<Offset>.from(trimmed);
    if ((loopPts.last - loopPts.first).distance > 0.5) {
      loopPts.add(loopPts.first);
    }

    final cumDist = <double>[0.0];
    double loopLen = 0.0;
    for (int i = 0; i < loopPts.length - 1; i++) {
      loopLen += (loopPts[i + 1] - loopPts[i]).distance;
      cumDist.add(loopLen);
    }

    if (loopLen < 8.0) return trimmed;

    final step = loopLen / targetCount;
    final resampled = <Offset>[];
    int segIdx = 0;

    for (int k = 0; k < targetCount; k++) {
      final targetD = k * step;
      while (segIdx < cumDist.length - 2 && cumDist[segIdx + 1] < targetD) {
        segIdx++;
      }
      final segStartD = cumDist[segIdx];
      final segEndD = cumDist[segIdx + 1];
      final segLen = segEndD - segStartD;
      final t = segLen > 1e-6 ? ((targetD - segStartD) / segLen).clamp(0.0, 1.0) : 0.0;
      final p0 = loopPts[segIdx];
      final p1 = loopPts[segIdx + 1];
      resampled.add(Offset(p0.dx + (p1.dx - p0.dx) * t, p0.dy + (p1.dy - p0.dy) * t));
    }

    return resampled;
  }

  /// Detecta os índices dos cantos vivos (sharp corners) ao longo do contorno reamostrado
  static List<int> _detectCornerIndices(List<Offset> pts) {
    if (pts.length < 12) return [];

    final int n = pts.length;
    final int window = math.max(3, (n / 15).round()); // ~8 amostras em 120 pontos (~6.6% do perímetro)
    final List<double> turnAngles = List.filled(n, 0.0);

    for (int i = 0; i < n; i++) {
      final prevIdx = (i - window + n) % n;
      final nextIdx = (i + window) % n;

      final v1 = pts[i] - pts[prevIdx];
      final v2 = pts[nextIdx] - pts[i];
      final d1 = v1.distance;
      final d2 = v2.distance;

      if (d1 > 0.5 && d2 > 0.5) {
        final dot = (v1.dx * v2.dx + v1.dy * v2.dy) / (d1 * d2);
        final clampedDot = dot.clamp(-1.0, 1.0);
        turnAngles[i] = math.acos(clampedDot);
      }
    }

    const minCornerAngle = 0.45; // ~26 graus de deflexão angular (captura tanto ângulos obtusos ~135° quanto agudos)
    final minDistanceBetweenCorners = (n / 10.0).round(); // ~10% do perímetro
    final List<int> candidateIndices = [];

    for (int i = 0; i < n; i++) {
      final angle = turnAngles[i];
      if (angle < minCornerAngle) continue;

      bool isPeak = true;
      for (int w = 1; w <= window; w++) {
        final pIdx = (i - w + n) % n;
        final nIdx = (i + w) % n;
        if (turnAngles[pIdx] > angle || turnAngles[nIdx] > angle) {
          isPeak = false;
          break;
        }
      }

      if (isPeak) {
        candidateIndices.add(i);
      }
    }

    // Ordena candidatos pelo maior ângulo de curvatura para priorizar vértices reais sobre artefatos
    candidateIndices.sort((a, b) => turnAngles[b].compareTo(turnAngles[a]));

    final List<int> selected = [];
    for (final idx in candidateIndices) {
      bool tooClose = false;
      for (final existing in selected) {
        final diff = (idx - existing).abs();
        final cyclicDiff = math.min(diff, n - diff);
        if (cyclicDiff < minDistanceBetweenCorners) {
          tooClose = true;
          break;
        }
      }
      if (!tooClose) {
        selected.add(idx);
      }
    }

    // Retorna em ordem de percurso no contorno
    selected.sort();

    // Remove falsos cantos colineares (onde o vértice está muito próximo do segmento entre seus vizinhos)
    if (selected.length >= 4) {
      final filtered = <int>[];
      for (int i = 0; i < selected.length; i++) {
        final prev = pts[selected[(i - 1 + selected.length) % selected.length]];
        final curr = pts[selected[i]];
        final next = pts[selected[(i + 1) % selected.length]];
        final chordLen = (next - prev).distance;
        final height = _pointToSegmentDist(curr, prev, next);
        // Se a altura do vértice em relação à corda vizinha for relevante, mantém
        if (chordLen < 1.0 || height / chordLen > 0.085) {
          filtered.add(selected[i]);
        }
      }
      if (filtered.length >= 3) {
        return filtered;
      }
    }

    return selected;
  }

  /// Extrai os 3 melhores vértices de um triângulo a partir dos cantos detectados ou extremos do contorno
  static List<Offset> _extractBestTriangleVertices(
    List<Offset> corners,
    List<Offset> resampled,
    Rect bounds,
  ) {
    if (corners.length == 3) {
      return corners;
    }

    if (corners.length > 3 && corners.length <= 7) {
      // Testa todas as combinações de 3 cantos e escolhe a que minimiza o erro de ajuste ao contorno
      double bestError = double.infinity;
      List<Offset> bestTri = corners.sublist(0, 3);
      final m = corners.length;
      for (int i = 0; i < m - 2; i++) {
        for (int j = i + 1; j < m - 1; j++) {
          for (int k = j + 1; k < m; k++) {
            final candidate = [corners[i], corners[j], corners[k]];
            final area = _polygonArea(candidate);
            if (area < bounds.width * bounds.height * 0.12) continue;
            final err = _polygonFitMeanError(resampled, candidate);
            if (err < bestError) {
              bestError = err;
              bestTri = candidate;
            }
          }
        }
      }
      return bestTri;
    }

    // Caso apenas 2 cantos tenham sido detectados (ex: ponto inicial começou exatamente no 3º vértice sem fechar ângulo)
    if (corners.length == 2 && resampled.isNotEmpty) {
      final c0 = corners[0];
      final c1 = corners[1];
      Offset furthest = resampled.first;
      double maxDist = -1.0;
      for (final p in resampled) {
        final d = _pointToSegmentDist(p, c0, c1);
        if (d > maxDist) {
          maxDist = d;
          furthest = p;
        }
      }
      if (maxDist > math.min(bounds.width, bounds.height) * 0.25) {
        return [c0, c1, furthest];
      }
    }

    return [];
  }

  /// Extrai os 4 melhores vértices de um quadrilátero quando há 4 ou 5 cantos
  static List<Offset> _extractBestQuadVertices(List<Offset> corners, List<Offset> resampled) {
    if (corners.length == 4) return corners;
    if (corners.length == 5) {
      double bestError = double.infinity;
      List<Offset> bestQuad = corners.sublist(0, 4);
      for (int skip = 0; skip < 5; skip++) {
        final candidate = <Offset>[];
        for (int i = 0; i < 5; i++) {
          if (i != skip) candidate.add(corners[i]);
        }
        final err = _polygonFitMeanError(resampled, candidate);
        if (err < bestError) {
          bestError = err;
          bestQuad = candidate;
        }
      }
      return bestQuad;
    }
    return [];
  }

  /// Classifica o triângulo entre triangleRight (se possuir um ângulo de ~90° que não seja o ápice de um triângulo isósceles de base nivelada)
  /// ou triangle (equilátero/isósceles/escaleno)
  static ShapeType _classifyTriangle(Offset a, Offset b, Offset c) {
    final v = [a, b, c];
    for (int i = 0; i < 3; i++) {
      final prev = v[(i + 2) % 3];
      final curr = v[i];
      final next = v[(i + 1) % 3];
      if (_isRightAngle(prev, curr, next)) {
        // Se os dois lados que saem de `curr` têm comprimentos quase iguais (isósceles)
        // E a base oposta (`prev` -> `next`) é horizontal ou vertical (ex: telhado/pirâmide larga),
        // o usuário desenhou um triângulo isósceles apontando para cima/baixo/lados, não um triângulo retângulo de canto.
        final d1 = (prev - curr).distance;
        final d2 = (next - curr).distance;
        final baseVec = next - prev;
        final baseAngle = math.atan2(baseVec.dy, baseVec.dx);
        final isSymmetricApex = (d1 - d2).abs() / math.max(1.0, math.max(d1, d2)) <= 0.16;
        if (isSymmetricApex && _isNearAxis(baseAngle, maxDeg: 12.0)) {
          return ShapeType.triangle;
        }
        return ShapeType.triangleRight;
      }
    }
    return ShapeType.triangle;
  }

  /// Regulariza e escala os vértices reais do triângulo para `bounds`, preservando a variante desenhada
  /// (equilátero, isósceles, escaleno, retângulo, apontando para cima, baixo, esquerda, direita ou inclinado).
  static List<Offset> _regularizeTriangleVertices(
    ShapeType type,
    List<Offset> rawVertices,
    Rect targetBounds,
  ) {
    var v = List<Offset>.from(rawVertices);

    // 1. Calcula o bounding box original dos 3 vértices
    double minX = math.min(v[0].dx, math.min(v[1].dx, v[2].dx));
    double maxX = math.max(v[0].dx, math.max(v[1].dx, v[2].dx));
    double minY = math.min(v[0].dy, math.min(v[1].dy, v[2].dy));
    double maxY = math.max(v[0].dy, math.max(v[1].dy, v[2].dy));
    final origW = math.max(1.0, maxX - minX);
    final origH = math.max(1.0, maxY - minY);
    final diag = math.sqrt(origW * origW + origH * origH);

    // 2. Se for um triângulo retângulo, garante ortogonalidade limpa no vértice de 90°
    if (type == ShapeType.triangleRight) {
      int rightIdx = 0;
      double bestCos = 1.0;
      for (int i = 0; i < 3; i++) {
        final prev = v[(i + 2) % 3];
        final curr = v[i];
        final next = v[(i + 1) % 3];
        final d1 = (prev - curr).distance;
        final d2 = (next - curr).distance;
        if (d1 > 1.0 && d2 > 1.0) {
          final cosVal = ((prev.dx - curr.dx) * (next.dx - curr.dx) +
                  (prev.dy - curr.dy) * (next.dy - curr.dy))
              .abs() /
              (d1 * d2);
          if (cosVal < bestCos) {
            bestCos = cosVal;
            rightIdx = i;
          }
        }
      }

      final rightV = v[rightIdx];
      final p1 = v[(rightIdx + 1) % 3];
      final p2 = v[(rightIdx + 2) % 3];

      // Se os catetos forem quase alinhados aos eixos (< 15 graus), alinha exatamente aos eixos
      final vec1 = p1 - rightV;
      final vec2 = p2 - rightV;
      final angle1 = math.atan2(vec1.dy, vec1.dx);
      final angle2 = math.atan2(vec2.dy, vec2.dx);

      bool snappedAxes = false;
      if (_isNearAxis(angle1, maxDeg: 16.0) || _isNearAxis(angle2, maxDeg: 16.0)) {
        // Determina qual ponto é mais horizontal e qual é mais vertical a partir de rightV
        if (vec1.dx.abs() * vec2.dy.abs() >= vec1.dy.abs() * vec2.dx.abs()) {
          v[(rightIdx + 1) % 3] = Offset(p1.dx, rightV.dy);
          v[(rightIdx + 2) % 3] = Offset(rightV.dx, p2.dy);
        } else {
          v[(rightIdx + 1) % 3] = Offset(rightV.dx, p1.dy);
          v[(rightIdx + 2) % 3] = Offset(p2.dx, rightV.dy);
        }
        snappedAxes = true;
      }

      if (!snappedAxes && vec1.distance > 1.0 && vec2.distance > 1.0) {
        // Projetar p2 perpendicularmente a vec1 mantendo o comprimento original
        final u1 = vec1 / vec1.distance;
        final perp = Offset(-u1.dy, u1.dx);
        final sign = (vec2.dx * perp.dx + vec2.dy * perp.dy) >= 0 ? 1.0 : -1.0;
        v[(rightIdx + 2) % 3] = rightV + perp * (vec2.distance * sign);
      }
    } else {
      // 3. Para triângulos gerais (equilátero, isósceles, escaleno):
      // 3.1 Se uma das arestas for quase horizontal ou vertical (< 10°), nivela essa base
      int? snappedBaseIdx;
      for (int i = 0; i < 3; i++) {
        final a = v[i];
        final b = v[(i + 1) % 3];
        final edge = b - a;
        if (edge.distance < 4.0) continue;
        final angleDeg = math.atan2(edge.dy, edge.dx).abs() * 180.0 / math.pi;
        if (angleDeg <= 10.0 || (180.0 - angleDeg).abs() <= 10.0) {
          final midY = (a.dy + b.dy) / 2.0;
          v[i] = Offset(a.dx, midY);
          v[(i + 1) % 3] = Offset(b.dx, midY);
          snappedBaseIdx = i;
          break;
        } else if ((90.0 - angleDeg).abs() <= 10.0) {
          final midX = (a.dx + b.dx) / 2.0;
          v[i] = Offset(midX, a.dy);
          v[(i + 1) % 3] = Offset(midX, b.dy);
          snappedBaseIdx = i;
          break;
        }
      }

      // 3.2 Verifica se os 3 lados são próximos (intenção de Triângulo Equilátero: diferença < 18%)
      final d01 = (v[1] - v[0]).distance;
      final d12 = (v[2] - v[1]).distance;
      final d20 = (v[0] - v[2]).distance;
      final maxSide = math.max(d01, math.max(d12, d20));
      final minSide = math.min(d01, math.min(d12, d20));

      if (maxSide > 4.0 && (maxSide - minSide) / maxSide <= 0.18) {
        // Ajusta o ápice para formar um triângulo equilátero exato sobre a base nivelada (ou a primeira aresta)
        final baseIdx = snappedBaseIdx ?? 0;
        final b0 = v[baseIdx];
        final b1 = v[(baseIdx + 1) % 3];
        final apexIdx = (baseIdx + 2) % 3;
        final apex = v[apexIdx];
        final baseVec = b1 - b0;
        final baseLen = baseVec.distance;
        if (baseLen > 4.0) {
          final mid = (b0 + b1) / 2.0;
          final u = baseVec / baseLen;
          final perp = Offset(-u.dy, u.dx);
          final toApex = apex - mid;
          final sign = (toApex.dx * perp.dx + toApex.dy * perp.dy) >= 0 ? 1.0 : -1.0;
          final eqHeight = baseLen * (math.sqrt(3.0) / 2.0);
          v[apexIdx] = mid + perp * (eqHeight * sign);
        }
      } else {
        // 3.3 Se for Isósceles (dois lados com comprimentos dentro de 14%), centraliza o ápice na mediatriz da base
        final pairs = [
          [0, 1, 2, (d12 - d20).abs() / math.max(d12, d20)], // base 0-1, ápice 2
          [1, 2, 0, (d20 - d01).abs() / math.max(d20, d01)], // base 1-2, ápice 0
          [2, 0, 1, (d01 - d12).abs() / math.max(d01, d12)], // base 2-0, ápice 1
        ];
        // Prioriza a base já nivelada se ela também for simétrica, senão a mais simétrica
        pairs.sort((a, b) => (a[3] as double).compareTo(b[3] as double));
        final best = pairs.first;
        if ((best[3] as double) <= 0.14) {
          final b0 = v[best[0] as int];
          final b1 = v[best[1] as int];
          final apexIdx = best[2] as int;
          final apex = v[apexIdx];
          final baseVec = b1 - b0;
          final baseLen = baseVec.distance;
          if (baseLen > 4.0) {
            final mid = (b0 + b1) / 2.0;
            final u = baseVec / baseLen;
            final perp = Offset(-u.dy, u.dx);
            final toApex = apex - mid;
            final projPerp = toApex.dx * perp.dx + toApex.dy * perp.dy;
            v[apexIdx] = mid + perp * projPerp;
          }
        }
      }
    }

    // 4. Mapeia os vértices regularizados proporcionalmente para `targetBounds` (suporta redimensionamento após o snap)
    // Se targetBounds for o próprio drawnBounds inicial e o triângulo acabou de ser regularizado,
    // preserva a proporção geométrica se não houve arraste significativo.
    double regMinX = math.min(v[0].dx, math.min(v[1].dx, v[2].dx));
    double regMaxX = math.max(v[0].dx, math.max(v[1].dx, v[2].dx));
    double regMinY = math.min(v[0].dy, math.min(v[1].dy, v[2].dy));
    double regMaxY = math.max(v[0].dy, math.max(v[1].dy, v[2].dy));
    final regW = math.max(1.0, regMaxX - regMinX);
    final regH = math.max(1.0, regMaxY - regMinY);

    final isInitialSnap = (targetBounds.width - origW).abs() < diag * 0.15 &&
        (targetBounds.height - origH).abs() < diag * 0.15;

    if (isInitialSnap) {
      // Centraliza no centro do targetBounds mantendo as proporções regularizadas exatas
      final regCenter = Offset((regMinX + regMaxX) / 2.0, (regMinY + regMaxY) / 2.0);
      final shift = targetBounds.center - regCenter;
      return v.map((p) => p + shift).toList();
    }

    return v.map((p) {
      final nx = (p.dx - regMinX) / regW;
      final ny = (p.dy - regMinY) / regH;
      return Offset(
        targetBounds.left + nx * targetBounds.width,
        targetBounds.top + ny * targetBounds.height,
      );
    }).toList();
  }

  static bool _isNearAxis(double angleRad, {double maxDeg = 15.0}) {
    final deg = (angleRad.abs() * 180.0 / math.pi) % 90.0;
    return deg <= maxDeg || (90.0 - deg) <= maxDeg;
  }

  /// Verifica se um quadrilátero é um losango (vértices próximos aos pontos médios das bordas do bounding box)
  static bool _isDiamondShape(List<Offset> quad, Rect bounds) {
    if (quad.length != 4) return false;
    final center = bounds.center;
    final topMost = quad.reduce((a, b) => a.dy < b.dy ? a : b);
    final bottomMost = quad.reduce((a, b) => a.dy > b.dy ? a : b);
    final leftMost = quad.reduce((a, b) => a.dx < b.dx ? a : b);
    final rightMost = quad.reduce((a, b) => a.dx > b.dx ? a : b);

    return (topMost.dx - center.dx).abs() < bounds.width * 0.22 &&
        (bottomMost.dx - center.dx).abs() < bounds.width * 0.22 &&
        (leftMost.dy - center.dy).abs() < bounds.height * 0.22 &&
        (rightMost.dy - center.dy).abs() < bounds.height * 0.22;
  }

  /// Calcula a distância média aproximada dos pontos amostrados à elipse inscrita em `bounds`
  static double _ellipseFitMeanError(List<Offset> samples, Rect bounds) {
    if (samples.isEmpty) return double.infinity;
    final rx = math.max(1.0, bounds.width / 2.0);
    final ry = math.max(1.0, bounds.height / 2.0);
    final cx = bounds.center.dx;
    final cy = bounds.center.dy;

    double totalDist = 0.0;
    for (final p in samples) {
      final dx = p.dx - cx;
      final dy = p.dy - cy;
      final norm = math.sqrt((dx * dx) / (rx * rx) + (dy * dy) / (ry * ry));
      if (norm > 1e-6) {
        // Distância radial aproximada até a borda da elipse
        final rPoint = math.sqrt(dx * dx + dy * dy);
        final rEllipse = rPoint / norm;
        totalDist += (rPoint - rEllipse).abs();
      } else {
        totalDist += math.min(rx, ry);
      }
    }
    return totalDist / samples.length;
  }

  /// Calcula a distância média dos pontos amostrados às arestas do polígono fechado `vertices`
  static double _polygonFitMeanError(List<Offset> samples, List<Offset> vertices) {
    if (samples.isEmpty || vertices.length < 2) return double.infinity;
    double totalDist = 0.0;
    final int m = vertices.length;
    for (final p in samples) {
      double minDist = double.infinity;
      for (int i = 0; i < m; i++) {
        final a = vertices[i];
        final b = vertices[(i + 1) % m];
        final d = _pointToSegmentDist(p, a, b);
        if (d < minDist) minDist = d;
      }
      totalDist += minDist;
    }
    return totalDist / samples.length;
  }

  /// Calcula a distância perpendicular de um ponto P ao segmento AB
  static double _pointToSegmentDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lenSq = ab.distanceSquared;
    if (lenSq < 1e-6) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq).clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }

  /// Calcula a área absoluta de um polígono (Fórmula de Shoelace)
  static double _polygonArea(List<Offset> pts) {
    if (pts.length < 3) return 0.0;
    double sum = 0.0;
    for (int i = 0; i < pts.length; i++) {
      final p0 = pts[i];
      final p1 = pts[(i + 1) % pts.length];
      sum += (p0.dx * p1.dy) - (p1.dx * p0.dy);
    }
    return sum.abs() * 0.5;
  }

  /// Verifica se o ângulo no vértice B entre (A-B) e (C-B) é aproximadamente 90° (78° a 102°)
  static bool _isRightAngle(Offset a, Offset b, Offset c) {
    final v1 = a - b;
    final v2 = c - b;
    final d1 = v1.distance;
    final d2 = v2.distance;
    if (d1 < 2.0 || d2 < 2.0) return false;

    final cosTheta = (v1.dx * v2.dx + v1.dy * v2.dy) / (d1 * d2);
    return cosTheta.abs() <= 0.21;
  }
}
