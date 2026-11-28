import 'dart:ui' show Color, Offset;

/// Modos de plotagem suportados pelo Plotador de Graficos 2D e 3D.
enum GraphMode {
  explicit2d,
  parametric2d,
  polar2d,
  implicit2d,
  inequality2d,
  vectorField2d,
  surface3d,
  parametric3d,
  vectorField3d,
  pointTable2d;

  bool get is3D =>
      this == GraphMode.surface3d ||
      this == GraphMode.parametric3d ||
      this == GraphMode.vectorField3d;

  static GraphMode fromName(String? name) {
    if (name == null) return GraphMode.explicit2d;
    for (final mode in GraphMode.values) {
      if (mode.name == name) return mode;
    }
    return GraphMode.explicit2d;
  }
}

/// Estilo de traco para curvas 2D/3D.
enum GraphLineStyle {
  solid,
  dashed,
  dotted;

  static GraphLineStyle fromName(String? name) {
    if (name == null) return GraphLineStyle.solid;
    for (final style in GraphLineStyle.values) {
      if (style.name == name) return style;
    }
    return GraphLineStyle.solid;
  }
}

/// Tipo de ponto notavel detectado automaticamente em curvas 2D.
enum GraphNotablePointKind {
  root,
  localMin,
  localMax,
  yIntercept,
  intersection,
}

/// Serie individual de expressao matematica, curva, campo ou tabela de pontos.
class GraphSeries {
  final String id;
  final String expression;
  final String? resolvedExpression;
  final String? expressionY;
  final String? expressionZ;
  final GraphMode mode;
  final int colorValue;
  final double strokeWidth;
  final GraphLineStyle lineStyle;
  final bool isVisible;
  final double? domainMin;
  final double? domainMax;
  final String? inequalityOp;
  final bool showDerivative;
  final List<Offset> points;
  final int regressionDegree;

  const GraphSeries({
    required this.id,
    required this.expression,
    this.resolvedExpression,
    this.expressionY,
    this.expressionZ,
    this.mode = GraphMode.explicit2d,
    this.colorValue = 0xFF00E1FF,
    this.strokeWidth = 2.4,
    this.lineStyle = GraphLineStyle.solid,
    this.isVisible = true,
    this.domainMin,
    this.domainMax,
    this.inequalityOp,
    this.showDerivative = false,
    this.points = const [],
    this.regressionDegree = 1,
  });

  Color get color => Color(colorValue);

  String get effectiveExpression =>
      (resolvedExpression != null && resolvedExpression!.trim().isNotEmpty)
          ? resolvedExpression!
          : expression;

  GraphSeries copyWith({
    String? id,
    String? expression,
    String? resolvedExpression,
    bool clearResolvedExpression = false,
    String? expressionY,
    bool clearExpressionY = false,
    String? expressionZ,
    bool clearExpressionZ = false,
    GraphMode? mode,
    int? colorValue,
    double? strokeWidth,
    GraphLineStyle? lineStyle,
    bool? isVisible,
    double? domainMin,
    bool clearDomainMin = false,
    double? domainMax,
    bool clearDomainMax = false,
    String? inequalityOp,
    bool clearInequalityOp = false,
    bool? showDerivative,
    List<Offset>? points,
    int? regressionDegree,
  }) {
    return GraphSeries(
      id: id ?? this.id,
      expression: expression ?? this.expression,
      resolvedExpression: clearResolvedExpression
          ? null
          : (resolvedExpression ?? this.resolvedExpression),
      expressionY: clearExpressionY ? null : (expressionY ?? this.expressionY),
      expressionZ: clearExpressionZ ? null : (expressionZ ?? this.expressionZ),
      mode: mode ?? this.mode,
      colorValue: colorValue ?? this.colorValue,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      lineStyle: lineStyle ?? this.lineStyle,
      isVisible: isVisible ?? this.isVisible,
      domainMin: clearDomainMin ? null : (domainMin ?? this.domainMin),
      domainMax: clearDomainMax ? null : (domainMax ?? this.domainMax),
      inequalityOp:
          clearInequalityOp ? null : (inequalityOp ?? this.inequalityOp),
      showDerivative: showDerivative ?? this.showDerivative,
      points: points ?? this.points,
      regressionDegree: regressionDegree ?? this.regressionDegree,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'expression': expression,
      if (resolvedExpression != null) 'resolvedExpression': resolvedExpression,
      'expressionY': expressionY,
      'expressionZ': expressionZ,
      'mode': mode.name,
      'colorValue': colorValue,
      'strokeWidth': strokeWidth,
      'lineStyle': lineStyle.name,
      'isVisible': isVisible,
      'domainMin': domainMin,
      'domainMax': domainMax,
      'inequalityOp': inequalityOp,
      'showDerivative': showDerivative,
      'points': points.map((p) => [p.dx, p.dy]).toList(),
      'regressionDegree': regressionDegree,
    };
  }

  factory GraphSeries.fromJson(Map<String, dynamic> json) {
    final rawPoints = json['points'] as List<dynamic>? ?? const [];
    final parsedPoints = <Offset>[];
    for (final item in rawPoints) {
      if (item is List && item.length >= 2) {
        final dx = (item[0] as num?)?.toDouble();
        final dy = (item[1] as num?)?.toDouble();
        if (dx != null && dy != null) {
          parsedPoints.add(Offset(dx, dy));
        }
      } else if (item is Map) {
        final dx = (item['x'] as num?)?.toDouble();
        final dy = (item['y'] as num?)?.toDouble();
        if (dx != null && dy != null) {
          parsedPoints.add(Offset(dx, dy));
        }
      }
    }

    return GraphSeries(
      id: (json['id'] as String?) ?? 'series_1',
      expression: (json['expression'] as String?) ?? '',
      resolvedExpression: json['resolvedExpression'] as String?,
      expressionY: json['expressionY'] as String?,
      expressionZ: json['expressionZ'] as String?,
      mode: GraphMode.fromName(json['mode'] as String?),
      colorValue: (json['colorValue'] as int?) ?? 0xFF00E1FF,
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 2.4,
      lineStyle: GraphLineStyle.fromName(json['lineStyle'] as String?),
      isVisible: (json['isVisible'] as bool?) ?? true,
      domainMin: (json['domainMin'] as num?)?.toDouble(),
      domainMax: (json['domainMax'] as num?)?.toDouble(),
      inequalityOp: json['inequalityOp'] as String?,
      showDerivative: (json['showDerivative'] as bool?) ?? false,
      points: parsedPoints,
      regressionDegree: (json['regressionDegree'] as int?) ?? 1,
    );
  }
}

/// Controle deslizante de parametro livre detectado nas expressoes (ex: a, b, k).
class GraphParameterSlider {
  final String name;
  final double value;
  final double min;
  final double max;
  final double step;
  final bool isAnimating;

  const GraphParameterSlider({
    required this.name,
    this.value = 1.0,
    this.min = -10.0,
    this.max = 10.0,
    this.step = 0.1,
    this.isAnimating = false,
  });

  GraphParameterSlider copyWith({
    String? name,
    double? value,
    double? min,
    double? max,
    double? step,
    bool? isAnimating,
  }) {
    return GraphParameterSlider(
      name: name ?? this.name,
      value: value ?? this.value,
      min: min ?? this.min,
      max: max ?? this.max,
      step: step ?? this.step,
      isAnimating: isAnimating ?? this.isAnimating,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'value': value,
      'min': min,
      'max': max,
      'step': step,
      'isAnimating': isAnimating,
    };
  }

  factory GraphParameterSlider.fromJson(Map<String, dynamic> json) {
    return GraphParameterSlider(
      name: (json['name'] as String?) ?? 'a',
      value: (json['value'] as num?)?.toDouble() ?? 1.0,
      min: (json['min'] as num?)?.toDouble() ?? -10.0,
      max: (json['max'] as num?)?.toDouble() ?? 10.0,
      step: (json['step'] as num?)?.toDouble() ?? 0.1,
      isAnimating: (json['isAnimating'] as bool?) ?? false,
    );
  }
}

/// Janela de visualizacao e opcoes visuais do plano cartesiano 2D.
class GraphViewport2D {
  final double xMin;
  final double xMax;
  final double yMin;
  final double yMax;
  final bool usePiScale;
  final bool showGrid;
  final bool showAxes;
  final bool showNotablePoints;
  final bool showTangentLine;

  const GraphViewport2D({
    this.xMin = -10.0,
    this.xMax = 10.0,
    this.yMin = -6.5,
    this.yMax = 6.5,
    this.usePiScale = false,
    this.showGrid = true,
    this.showAxes = true,
    this.showNotablePoints = true,
    this.showTangentLine = true,
  });

  double get width => (xMax - xMin).abs() < 1e-9 ? 1.0 : (xMax - xMin);
  double get height => (yMax - yMin).abs() < 1e-9 ? 1.0 : (yMax - yMin);

  GraphViewport2D copyWith({
    double? xMin,
    double? xMax,
    double? yMin,
    double? yMax,
    bool? usePiScale,
    bool? showGrid,
    bool? showAxes,
    bool? showNotablePoints,
    bool? showTangentLine,
  }) {
    return GraphViewport2D(
      xMin: xMin ?? this.xMin,
      xMax: xMax ?? this.xMax,
      yMin: yMin ?? this.yMin,
      yMax: yMax ?? this.yMax,
      usePiScale: usePiScale ?? this.usePiScale,
      showGrid: showGrid ?? this.showGrid,
      showAxes: showAxes ?? this.showAxes,
      showNotablePoints: showNotablePoints ?? this.showNotablePoints,
      showTangentLine: showTangentLine ?? this.showTangentLine,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'xMin': xMin,
      'xMax': xMax,
      'yMin': yMin,
      'yMax': yMax,
      'usePiScale': usePiScale,
      'showGrid': showGrid,
      'showAxes': showAxes,
      'showNotablePoints': showNotablePoints,
      'showTangentLine': showTangentLine,
    };
  }

  factory GraphViewport2D.fromJson(Map<String, dynamic> json) {
    return GraphViewport2D(
      xMin: (json['xMin'] as num?)?.toDouble() ?? -10.0,
      xMax: (json['xMax'] as num?)?.toDouble() ?? 10.0,
      yMin: (json['yMin'] as num?)?.toDouble() ?? -6.5,
      yMax: (json['yMax'] as num?)?.toDouble() ?? 6.5,
      usePiScale: (json['usePiScale'] as bool?) ?? false,
      showGrid: (json['showGrid'] as bool?) ?? true,
      showAxes: (json['showAxes'] as bool?) ?? true,
      showNotablePoints: (json['showNotablePoints'] as bool?) ?? true,
      showTangentLine: (json['showTangentLine'] as bool?) ?? true,
    );
  }
}

/// Camera orbital e dominio espacial para graficos 3D.
class GraphCamera3D {
  final double yaw;
  final double pitch;
  final double zoom;
  final double xMin;
  final double xMax;
  final double yMin;
  final double yMax;
  final bool showWireframe;
  final bool showContours;
  final bool showAxes;
  final bool showTangentPlane;

  const GraphCamera3D({
    this.yaw = 0.65,
    this.pitch = 0.48,
    this.zoom = 1.0,
    this.xMin = -5.0,
    this.xMax = 5.0,
    this.yMin = -5.0,
    this.yMax = 5.0,
    this.showWireframe = true,
    this.showContours = true,
    this.showAxes = true,
    this.showTangentPlane = false,
  });

  GraphCamera3D copyWith({
    double? yaw,
    double? pitch,
    double? zoom,
    double? xMin,
    double? xMax,
    double? yMin,
    double? yMax,
    bool? showWireframe,
    bool? showContours,
    bool? showAxes,
    bool? showTangentPlane,
  }) {
    return GraphCamera3D(
      yaw: yaw ?? this.yaw,
      pitch: pitch ?? this.pitch,
      zoom: zoom ?? this.zoom,
      xMin: xMin ?? this.xMin,
      xMax: xMax ?? this.xMax,
      yMin: yMin ?? this.yMin,
      yMax: yMax ?? this.yMax,
      showWireframe: showWireframe ?? this.showWireframe,
      showContours: showContours ?? this.showContours,
      showAxes: showAxes ?? this.showAxes,
      showTangentPlane: showTangentPlane ?? this.showTangentPlane,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'yaw': yaw,
      'pitch': pitch,
      'zoom': zoom,
      'xMin': xMin,
      'xMax': xMax,
      'yMin': yMin,
      'yMax': yMax,
      'showWireframe': showWireframe,
      'showContours': showContours,
      'showAxes': showAxes,
      'showTangentPlane': showTangentPlane,
    };
  }

  factory GraphCamera3D.fromJson(Map<String, dynamic> json) {
    return GraphCamera3D(
      yaw: (json['yaw'] as num?)?.toDouble() ?? 0.65,
      pitch: (json['pitch'] as num?)?.toDouble() ?? 0.48,
      zoom: (json['zoom'] as num?)?.toDouble() ?? 1.0,
      xMin: (json['xMin'] as num?)?.toDouble() ?? -5.0,
      xMax: (json['xMax'] as num?)?.toDouble() ?? 5.0,
      yMin: (json['yMin'] as num?)?.toDouble() ?? -5.0,
      yMax: (json['yMax'] as num?)?.toDouble() ?? 5.0,
      showWireframe: (json['showWireframe'] as bool?) ?? true,
      showContours: (json['showContours'] as bool?) ?? true,
      showAxes: (json['showAxes'] as bool?) ?? true,
      showTangentPlane: (json['showTangentPlane'] as bool?) ?? false,
    );
  }
}

/// Regiao de integral definida [a, b] sombreada sob uma curva 2D.
class GraphIntegralRegion {
  final String seriesId;
  final double a;
  final double b;
  final double? value;

  const GraphIntegralRegion({
    required this.seriesId,
    required this.a,
    required this.b,
    this.value,
  });

  GraphIntegralRegion copyWith({
    String? seriesId,
    double? a,
    double? b,
    double? value,
    bool clearValue = false,
  }) {
    return GraphIntegralRegion(
      seriesId: seriesId ?? this.seriesId,
      a: a ?? this.a,
      b: b ?? this.b,
      value: clearValue ? null : (value ?? this.value),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'seriesId': seriesId,
      'a': a,
      'b': b,
      'value': value,
    };
  }

  factory GraphIntegralRegion.fromJson(Map<String, dynamic> json) {
    return GraphIntegralRegion(
      seriesId: (json['seriesId'] as String?) ?? '',
      a: (json['a'] as num?)?.toDouble() ?? 0.0,
      b: (json['b'] as num?)?.toDouble() ?? 1.0,
      value: (json['value'] as num?)?.toDouble(),
    );
  }
}

/// Ponto selecionado/inspecionado pelo usuario sobre uma curva 2D ou superficie 3D.
class GraphInspectedPoint {
  final String seriesId;
  final double x;
  final double y;
  final double? z;
  final double? derivative;
  final double? secondDerivative;

  const GraphInspectedPoint({
    required this.seriesId,
    required this.x,
    required this.y,
    this.z,
    this.derivative,
    this.secondDerivative,
  });

  GraphInspectedPoint copyWith({
    String? seriesId,
    double? x,
    double? y,
    double? z,
    bool clearZ = false,
    double? derivative,
    bool clearDerivative = false,
    double? secondDerivative,
    bool clearSecondDerivative = false,
  }) {
    return GraphInspectedPoint(
      seriesId: seriesId ?? this.seriesId,
      x: x ?? this.x,
      y: y ?? this.y,
      z: clearZ ? null : (z ?? this.z),
      derivative: clearDerivative ? null : (derivative ?? this.derivative),
      secondDerivative: clearSecondDerivative
          ? null
          : (secondDerivative ?? this.secondDerivative),
    );
  }
}

/// Estado completo persistivel de um card de grafico interativo no canvas.
class GraphCardData {
  final bool is3D;
  final List<GraphSeries> series;
  final List<GraphParameterSlider> sliders;
  final GraphViewport2D viewport2D;
  final GraphCamera3D camera3D;
  final GraphIntegralRegion? integralRegion;
  final bool showEquationsPanel;

  const GraphCardData({
    this.is3D = false,
    this.series = const [],
    this.sliders = const [],
    this.viewport2D = const GraphViewport2D(),
    this.camera3D = const GraphCamera3D(),
    this.integralRegion,
    this.showEquationsPanel = true,
  });

  factory GraphCardData.initial({
    String? expression,
    bool is3D = false,
  }) {
    var expr = (expression != null && expression.trim().isNotEmpty)
        ? expression.trim()
        : (is3D ? 'sin(sqrt(x^2 + y^2))' : 'sin(x)');
    var effectiveIs3D = is3D;
    var mode = effectiveIs3D ? GraphMode.surface3d : GraphMode.explicit2d;
    String? inequalityOp;
    GraphIntegralRegion? integralRegion;

    // 1. Detecta integral definida: \int_{a}^{b} expr dx  ou  \int_a^b expr dx
    final intMatch = RegExp(
      r'^\\int\s*_\s*(?:\{([^}]+)\}|([^\s\^]+))\s*\^\s*(?:\{([^}]+)\}|([^\s]+))\s+(.+?)\s*d\s*[a-zA-Z]\s*$',
    ).firstMatch(expr);
    if (!effectiveIs3D && intMatch != null) {
      final rawA = (intMatch.group(1) ?? intMatch.group(2) ?? '0').trim();
      final rawB = (intMatch.group(3) ?? intMatch.group(4) ?? '1').trim();
      final integrand = (intMatch.group(5) ?? '').trim();
      final a = double.tryParse(rawA.replaceAll(',', '.'));
      final b = double.tryParse(rawB.replaceAll(',', '.'));
      if (a != null && b != null && integrand.isNotEmpty) {
        expr = integrand;
        integralRegion = GraphIntegralRegion(
          seriesId: 'series_1',
          a: a,
          b: b,
        );
      }
    }

    // 2. Detecta inequações (ex: y < x^2, y \le sin(x)) fora de piecewise
    if (!effectiveIs3D &&
        integralRegion == null &&
        !(expr.startsWith('{') && expr.endsWith('}'))) {
      final normalizedIneq = expr
          .replaceAll(r'\leqslant', '<=')
          .replaceAll(r'\geqslant', '>=')
          .replaceAll(r'\le', '<=')
          .replaceAll(r'\ge', '>=');
      final ineqMatch =
          RegExp(r'^(.+?)\s*(<=|>=|<|>)\s*(.+)$').firstMatch(normalizedIneq);
      if (ineqMatch != null) {
        final lhs = ineqMatch.group(1)!.trim();
        final op = ineqMatch.group(2)!;
        final rhs = ineqMatch.group(3)!.trim();
        if (lhs == 'y' || lhs == 'f(x)') {
          mode = GraphMode.inequality2d;
          inequalityOp = op;
          expr = rhs;
        } else {
          mode = GraphMode.inequality2d;
          inequalityOp = op;
        }
      }
    }

    if (integralRegion == null &&
        mode != GraphMode.inequality2d &&
        expr.contains('=')) {
      final parts = expr.split('=');
      if (parts.length == 2) {
        final lhs = parts[0].trim();
        final rhs = parts[1].trim();
        final is2VarFn = RegExp(r'^[a-zA-Z]\s*\(\s*x\s*,\s*y\s*\)$').hasMatch(lhs);
        if (lhs == 'z' || is2VarFn) {
          expr = rhs;
          effectiveIs3D = true;
          mode = GraphMode.surface3d;
        } else if (!effectiveIs3D && (lhs == 'y' || lhs == 'f(x)')) {
          expr = rhs;
        } else if (!effectiveIs3D && (rhs == 'y' || rhs == 'f(x)')) {
          expr = lhs;
        } else if (!effectiveIs3D) {
          mode = GraphMode.implicit2d;
        }
      } else if (!effectiveIs3D) {
        mode = GraphMode.implicit2d;
      }
    }

    // Se ainda estiver em explicit2d mas a expressão usa x e y (ex: f(x,y) sem prefixo), promove para 3D.
    if (!effectiveIs3D &&
        mode == GraphMode.explicit2d &&
        RegExp(r'\bx\b').hasMatch(expr) &&
        RegExp(r'\by\b').hasMatch(expr)) {
      effectiveIs3D = true;
      mode = GraphMode.surface3d;
    }

    return GraphCardData(
      is3D: effectiveIs3D,
      series: [
        GraphSeries(
          id: 'series_1',
          expression: expr,
          mode: mode,
          colorValue: 0xFF00E1FF,
          strokeWidth: 2.4,
          lineStyle: GraphLineStyle.solid,
          isVisible: true,
          inequalityOp: inequalityOp,
        ),
      ],
      sliders: const [],
      viewport2D: const GraphViewport2D(),
      camera3D: const GraphCamera3D(),
      integralRegion: integralRegion,
      showEquationsPanel: true,
    );
  }

  GraphCardData copyWith({
    bool? is3D,
    List<GraphSeries>? series,
    List<GraphParameterSlider>? sliders,
    GraphViewport2D? viewport2D,
    GraphCamera3D? camera3D,
    GraphIntegralRegion? integralRegion,
    bool clearIntegralRegion = false,
    bool? showEquationsPanel,
  }) {
    return GraphCardData(
      is3D: is3D ?? this.is3D,
      series: series ?? this.series,
      sliders: sliders ?? this.sliders,
      viewport2D: viewport2D ?? this.viewport2D,
      camera3D: camera3D ?? this.camera3D,
      integralRegion: clearIntegralRegion
          ? null
          : (integralRegion ?? this.integralRegion),
      showEquationsPanel: showEquationsPanel ?? this.showEquationsPanel,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'is3D': is3D,
      'series': series.map((s) => s.toJson()).toList(),
      'sliders': sliders.map((s) => s.toJson()).toList(),
      'viewport2D': viewport2D.toJson(),
      'camera3D': camera3D.toJson(),
      'integralRegion': integralRegion?.toJson(),
      'showEquationsPanel': showEquationsPanel,
    };
  }

  factory GraphCardData.fromJson(Map<String, dynamic> json) {
    final rawSeries = json['series'] as List<dynamic>? ?? const [];
    final rawSliders = json['sliders'] as List<dynamic>? ?? const [];
    final rawViewport = json['viewport2D'] as Map<String, dynamic>?;
    final rawCamera = json['camera3D'] as Map<String, dynamic>?;
    final rawIntegral = json['integralRegion'] as Map<String, dynamic>?;

    return GraphCardData(
      is3D: (json['is3D'] as bool?) ?? false,
      series: rawSeries
          .whereType<Map<String, dynamic>>()
          .map(GraphSeries.fromJson)
          .toList(),
      sliders: rawSliders
          .whereType<Map<String, dynamic>>()
          .map(GraphParameterSlider.fromJson)
          .toList(),
      viewport2D: rawViewport != null
          ? GraphViewport2D.fromJson(rawViewport)
          : const GraphViewport2D(),
      camera3D: rawCamera != null
          ? GraphCamera3D.fromJson(rawCamera)
          : const GraphCamera3D(),
      integralRegion: rawIntegral != null
          ? GraphIntegralRegion.fromJson(rawIntegral)
          : null,
      showEquationsPanel: (json['showEquationsPanel'] as bool?) ?? true,
    );
  }
}

/// Ponto vetorial 3D leve para geometria e projecao do plotador.
class GraphVec3 {
  final double x;
  final double y;
  final double z;

  const GraphVec3(this.x, this.y, this.z);

  GraphVec3 operator +(GraphVec3 other) =>
      GraphVec3(x + other.x, y + other.y, z + other.z);

  GraphVec3 operator -(GraphVec3 other) =>
      GraphVec3(x - other.x, y - other.y, z - other.z);

  GraphVec3 operator *(double s) => GraphVec3(x * s, y * s, z * s);

  double dot(GraphVec3 other) => x * other.x + y * other.y + z * other.z;

  GraphVec3 cross(GraphVec3 other) => GraphVec3(
        y * other.z - z * other.y,
        z * other.x - x * other.z,
        x * other.y - y * other.x,
      );
}

/// Segmento gerado pelo Marching Squares para curvas implicitas e curvas de nivel.
class GraphImplicitSegment {
  final Offset start;
  final Offset end;
  final double level;

  const GraphImplicitSegment({
    required this.start,
    required this.end,
    this.level = 0.0,
  });
}

/// Vetor 2D posicionado no plano (usado em campos vetoriais 2D).
class GraphVector2D {
  final double x;
  final double y;
  final double dx;
  final double dy;
  final double magnitude;

  const GraphVector2D({
    required this.x,
    required this.y,
    required this.dx,
    required this.dy,
    required this.magnitude,
  });
}

/// Vetor 3D posicionado no espaco (usado em campos vetoriais 3D).
class GraphVector3D {
  final GraphVec3 origin;
  final GraphVec3 direction;
  final double magnitude;

  const GraphVector3D({
    required this.origin,
    required this.direction,
    required this.magnitude,
  });
}

/// Ponto notavel detectado (raiz, extremo local, intercepto ou intersecao).
class GraphNotablePoint {
  final String seriesId;
  final String? otherSeriesId;
  final GraphNotablePointKind kind;
  final double x;
  final double y;
  final String label;

  const GraphNotablePoint({
    required this.seriesId,
    this.otherSeriesId,
    required this.kind,
    required this.x,
    required this.y,
    required this.label,
  });
}

/// Resultado de amostragem de curva explicita 2D (incluindo derivada opcional).
class GraphExplicit2DData {
  final List<double> xs;
  final List<double?> ys;
  final List<double?> dy;

  const GraphExplicit2DData({
    required this.xs,
    required this.ys,
    this.dy = const [],
  });
}

/// Resultado de regressao polinomial ajustada a uma tabela de pontos.
class GraphRegressionResult {
  final int degree;
  final List<double> coefficients;
  final double rSquared;
  final String equationLabel;
  final List<Offset> curvePoints;

  const GraphRegressionResult({
    required this.degree,
    required this.coefficients,
    required this.rSquared,
    required this.equationLabel,
    required this.curvePoints,
  });
}

/// Resultado de malha 3D z = f(x, y) com curvas de nivel projetadas no plano XY.
class GraphSurface3DData {
  final int gridN;
  final List<double> xs;
  final List<double> ys;
  final List<List<double?>> zGrid;
  final double zMin;
  final double zMax;
  final List<GraphImplicitSegment> contours;

  const GraphSurface3DData({
    required this.gridN,
    required this.xs,
    required this.ys,
    required this.zGrid,
    required this.zMin,
    required this.zMax,
    this.contours = const [],
  });
}

/// Plano tangente a uma superficie z = f(x, y) em (x0, y0, z0).
class GraphTangentPlane3D {
  final double x0;
  final double y0;
  final double z0;
  final double dfdx;
  final double dfdy;

  const GraphTangentPlane3D({
    required this.x0,
    required this.y0,
    required this.z0,
    required this.dfdx,
    required this.dfdy,
  });

  double evaluate(double x, double y) =>
      z0 + dfdx * (x - x0) + dfdy * (y - y0);
}
