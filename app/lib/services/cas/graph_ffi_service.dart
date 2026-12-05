import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Offset;
import 'package:ffi/ffi.dart';
import '../../models/graph_models.dart';

typedef _ConnotesCasPlotJsonNative = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8> requestJson,
);
typedef _ConnotesCasPlotJsonDart = ffi.Pointer<Utf8> Function(
  ffi.Pointer<Utf8> requestJson,
);

typedef _ConnotesFreeStringNative = ffi.Void Function(ffi.Pointer<Utf8> ptr);
typedef _ConnotesFreeStringDart = void Function(ffi.Pointer<Utf8> ptr);

/// Servico FFI de plotagem matematica (2D e 3D) com fallback numerico completo
/// em Dart puro (parser/avaliador AST, piecewise, derivadas, Simpson, raizes,
/// extremos, Marching Squares, malha 3D, contornos, plano tangente e regressao).
class GraphFfiService {
  GraphFfiService._() {
    _initNativeSymbols();
  }

  static final GraphFfiService instance = GraphFfiService._();

  _ConnotesCasPlotJsonDart? _plotJsonFn;
  _ConnotesFreeStringDart? _freeStringFn;

  bool get isNativePlotAvailable =>
      _plotJsonFn != null && _freeStringFn != null;

  void _initNativeSymbols() {
    try {
      final ffi.DynamicLibrary lib;
      if (Platform.isWindows) {
        lib = ffi.DynamicLibrary.open('connotes_core.dll');
      } else if (Platform.isMacOS) {
        lib = ffi.DynamicLibrary.open('libconnotes_core.dylib');
      } else if (Platform.isIOS) {
        lib = ffi.DynamicLibrary.process();
      } else {
        lib = ffi.DynamicLibrary.open('libconnotes_core.so');
      }
      _plotJsonFn = lib
          .lookup<ffi.NativeFunction<_ConnotesCasPlotJsonNative>>(
            'connotes_cas_plot_json',
          )
          .asFunction<_ConnotesCasPlotJsonDart>();
      _freeStringFn = lib
          .lookup<ffi.NativeFunction<_ConnotesFreeStringNative>>(
            'connotes_free_string',
          )
          .asFunction<_ConnotesFreeStringDart>();
    } catch (_) {
      _plotJsonFn = null;
      _freeStringFn = null;
    }
  }

  Map<String, dynamic>? _callNativePlotJson(Map<String, dynamic> request) {
    final plotFn = _plotJsonFn;
    final freeFn = _freeStringFn;
    if (plotFn == null || freeFn == null) return null;

    final reqPtr = jsonEncode(request).toNativeUtf8();
    try {
      final resPtr = plotFn(reqPtr);
      if (resPtr == ffi.nullptr) return null;
      try {
        final raw = resPtr.toDartString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> && decoded['ok'] == true) {
          return decoded;
        }
        return null;
      } finally {
        freeFn(resPtr);
      }
    } catch (_) {
      return null;
    } finally {
      calloc.free(reqPtr);
    }
  }

  // ---------------------------------------------------------------------------
  // API Publica de Avaliacao 2D
  // ---------------------------------------------------------------------------

  /// Avalia uma funcao explicita y = f(x) (e opcionalmente f'(x)).
  GraphExplicit2DData evaluateExplicit2D({
    required String expression,
    required double xMin,
    required double xMax,
    int steps = 360,
    Map<String, double> params = const {},
    bool includeDerivative = false,
  }) {
    final clean = _normalizeInequalityExpr(_stripAssignmentPrefix(expression));
    if (clean.isEmpty || steps < 2 || xMax <= xMin) {
      return const GraphExplicit2DData(xs: [], ys: [], dy: []);
    }

    final indepVar = _inferExplicitIndependentVar(clean);
    final nativeResp = _callNativePlotJson({
      'mode': 'explicit2d',
      'expression': clean,
      'var': indepVar,
      'x_min': xMin,
      'x_max': xMax,
      'steps': steps,
      'params': params,
      'include_derivative': includeDerivative,
    });
    if (nativeResp != null && nativeResp['xs'] is List && nativeResp['ys'] is List) {
      final xs = (nativeResp['xs'] as List)
          .map((e) => (e as num).toDouble())
          .toList();
      final ys = (nativeResp['ys'] as List)
          .map((e) => e == null ? null : (e as num).toDouble())
          .toList();
      final dy = nativeResp['dy'] is List
          ? (nativeResp['dy'] as List)
              .map((e) => e == null ? null : (e as num).toDouble())
              .toList()
          : <double?>[];
      return GraphExplicit2DData(xs: xs, ys: ys, dy: dy);
    }

    final ast = _MathParser.tryParse(clean);
    if (ast == null) {
      return const GraphExplicit2DData(xs: [], ys: [], dy: []);
    }

    final xs = List<double>.filled(steps, 0.0);
    final ys = List<double?>.filled(steps, null);
    final dy = includeDerivative ? List<double?>.filled(steps, null) : <double?>[];

    final dx = (xMax - xMin) / (steps - 1);
    final h = math.max(1e-5, (xMax - xMin) * 1e-4);
    final env = Map<String, double>.from(params);

    for (var i = 0; i < steps; i++) {
      final x = xMin + i * dx;
      xs[i] = x;
      env[indepVar] = x;
      final y = _finiteOrNull(ast.eval(env));
      ys[i] = y;
      if (includeDerivative) {
        env[indepVar] = x + h;
        final fp = _finiteOrNull(ast.eval(env));
        env[indepVar] = x - h;
        final fm = _finiteOrNull(ast.eval(env));
        if (fp != null && fm != null) {
          dy[i] = _finiteOrNull((fp - fm) / (2.0 * h));
        }
      }
    }

    return GraphExplicit2DData(xs: xs, ys: ys, dy: dy);
  }

  /// Avalia uma curva parametrica 2D (x(t), y(t)).
  List<Offset?> evaluateParametric2D({
    required String expressionX,
    required String expressionY,
    double tMin = -2 * math.pi,
    double tMax = 2 * math.pi,
    int steps = 400,
    Map<String, double> params = const {},
  }) {
    final cleanX = _stripAssignmentPrefix(expressionX);
    final cleanY = _stripAssignmentPrefix(expressionY);
    if (cleanX.isEmpty || cleanY.isEmpty || steps < 2 || tMax <= tMin) {
      return const [];
    }

    final nativeResp = _callNativePlotJson({
      'mode': 'parametric2d',
      'expression': cleanX,
      'expression_y': cleanY,
      't_min': tMin,
      't_max': tMax,
      'steps': steps,
      'params': params,
    });
    if (nativeResp != null && nativeResp['points'] is List) {
      return (nativeResp['points'] as List).map<Offset?>((item) {
        if (item is List && item.length >= 2 && item[0] != null && item[1] != null) {
          return Offset((item[0] as num).toDouble(), (item[1] as num).toDouble());
        }
        return null;
      }).toList();
    }

    final astX = _MathParser.tryParse(cleanX);
    final astY = _MathParser.tryParse(cleanY);
    if (astX == null || astY == null) return const [];

    final result = List<Offset?>.filled(steps, null);
    final dt = (tMax - tMin) / (steps - 1);
    final env = Map<String, double>.from(params);

    for (var i = 0; i < steps; i++) {
      final t = tMin + i * dt;
      env['t'] = t;
      env['theta'] = t;
      final x = _finiteOrNull(astX.eval(env));
      final y = _finiteOrNull(astY.eval(env));
      if (x != null && y != null) {
        result[i] = Offset(x, y);
      }
    }
    return result;
  }

  /// Avalia uma curva polar r = f(theta) (ou f(t)) e converte para (x, y).
  List<Offset?> evaluatePolar2D({
    required String expression,
    double thetaMin = 0.0,
    double thetaMax = 2 * math.pi,
    int steps = 400,
    Map<String, double> params = const {},
  }) {
    final clean = _normalizeInequalityExpr(_stripAssignmentPrefix(expression));
    if (clean.isEmpty || steps < 2 || thetaMax <= thetaMin) {
      return const [];
    }

    final nativeResp = _callNativePlotJson({
      'mode': 'polar2d',
      'expression': clean,
      't_min': thetaMin,
      't_max': thetaMax,
      'steps': steps,
      'params': params,
    });
    if (nativeResp != null && nativeResp['points'] is List) {
      return (nativeResp['points'] as List).map<Offset?>((item) {
        if (item is List && item.length >= 2 && item[0] != null && item[1] != null) {
          return Offset((item[0] as num).toDouble(), (item[1] as num).toDouble());
        }
        return null;
      }).toList();
    }

    final ast = _MathParser.tryParse(clean);
    if (ast == null) return const [];

    final result = List<Offset?>.filled(steps, null);
    final dTheta = (thetaMax - thetaMin) / (steps - 1);
    final env = Map<String, double>.from(params);

    for (var i = 0; i < steps; i++) {
      final theta = thetaMin + i * dTheta;
      env['theta'] = theta;
      env['t'] = theta;
      env['x'] = theta;
      final r = _finiteOrNull(ast.eval(env));
      if (r != null) {
        final px = _finiteOrNull(r * math.cos(theta));
        final py = _finiteOrNull(r * math.sin(theta));
        if (px != null && py != null) {
          result[i] = Offset(px, py);
        }
      }
    }
    return result;
  }

  /// Avalia uma equacao implicita F(x, y) = 0 via Marching Squares 2D.
  List<GraphImplicitSegment> evaluateImplicit2D({
    required String expression,
    required double xMin,
    required double xMax,
    required double yMin,
    required double yMax,
    int gridN = 64,
    Map<String, double> params = const {},
  }) {
    final normalized = _normalizeImplicitExpression(expression);
    if (normalized.isEmpty || gridN < 4 || xMax <= xMin || yMax <= yMin) {
      return const [];
    }

    final nativeResp = _callNativePlotJson({
      'mode': 'implicit2d',
      'expression': normalized,
      'x_min': xMin,
      'x_max': xMax,
      'y_min': yMin,
      'y_max': yMax,
      'grid_n': gridN,
      'params': params,
    });
    if (nativeResp != null && nativeResp['segments'] is List) {
      final segs = <GraphImplicitSegment>[];
      for (final s in nativeResp['segments'] as List) {
        if (s is List && s.length >= 4) {
          segs.add(GraphImplicitSegment(
            start: Offset((s[0] as num).toDouble(), (s[1] as num).toDouble()),
            end: Offset((s[2] as num).toDouble(), (s[3] as num).toDouble()),
          ));
        }
      }
      return segs;
    }

    final ast = _MathParser.tryParse(normalized);
    if (ast == null) return const [];

    final xs = List<double>.generate(
      gridN + 1,
      (i) => xMin + (xMax - xMin) * i / gridN,
    );
    final ys = List<double>.generate(
      gridN + 1,
      (j) => yMin + (yMax - yMin) * j / gridN,
    );

    final values = List<List<double?>>.generate(
      gridN + 1,
      (_) => List<double?>.filled(gridN + 1, null),
    );
    final env = Map<String, double>.from(params);

    for (var j = 0; j <= gridN; j++) {
      env['y'] = ys[j];
      for (var i = 0; i <= gridN; i++) {
        env['x'] = xs[i];
        values[j][i] = _finiteOrNull(ast.eval(env));
      }
    }

    return _marchingSquares(xs: xs, ys: ys, values: values, level: 0.0);
  }

  /// Avalia um campo vetorial 2D F(x, y) = (P(x, y), Q(x, y)).
  List<GraphVector2D> evaluateVectorField2D({
    required String expressionX,
    required String expressionY,
    required double xMin,
    required double xMax,
    required double yMin,
    required double yMax,
    int gridN = 14,
    Map<String, double> params = const {},
  }) {
    final cleanX = _stripAssignmentPrefix(expressionX);
    final cleanY = _stripAssignmentPrefix(expressionY);
    if (cleanX.isEmpty || cleanY.isEmpty || gridN < 2) return const [];

    final nativeResp = _callNativePlotJson({
      'mode': 'vectorField2d',
      'expression': cleanX,
      'expression_y': cleanY,
      'x_min': xMin,
      'x_max': xMax,
      'y_min': yMin,
      'y_max': yMax,
      'grid_n': gridN,
      'params': params,
    });
    if (nativeResp != null && nativeResp['vectors'] is List) {
      final out = <GraphVector2D>[];
      for (final v in nativeResp['vectors'] as List) {
        if (v is List && v.length >= 4) {
          final dx = (v[2] as num).toDouble();
          final dy = (v[3] as num).toDouble();
          out.add(GraphVector2D(
            x: (v[0] as num).toDouble(),
            y: (v[1] as num).toDouble(),
            dx: dx,
            dy: dy,
            magnitude: math.sqrt(dx * dx + dy * dy),
          ));
        }
      }
      return out;
    }

    final astX = _MathParser.tryParse(cleanX);
    final astY = _MathParser.tryParse(cleanY);
    if (astX == null || astY == null) return const [];

    final out = <GraphVector2D>[];
    final env = Map<String, double>.from(params);

    for (var j = 0; j < gridN; j++) {
      final y = yMin + (yMax - yMin) * (j + 0.5) / gridN;
      env['y'] = y;
      for (var i = 0; i < gridN; i++) {
        final x = xMin + (xMax - xMin) * (i + 0.5) / gridN;
        env['x'] = x;
        final dx = _finiteOrNull(astX.eval(env));
        final dy = _finiteOrNull(astY.eval(env));
        if (dx != null && dy != null) {
          final mag = math.sqrt(dx * dx + dy * dy);
          if (mag.isFinite) {
            out.add(GraphVector2D(
              x: x,
              y: y,
              dx: dx,
              dy: dy,
              magnitude: mag,
            ));
          }
        }
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // API Publica de Avaliacao 3D
  // ---------------------------------------------------------------------------

  /// Avalia uma superficie 3D z = f(x, y) + curvas de nivel (contours) opcionais.
  GraphSurface3DData evaluateSurface3D({
    required String expression,
    required double xMin,
    required double xMax,
    required double yMin,
    required double yMax,
    int gridN = 32,
    int contourLevels = 8,
    Map<String, double> params = const {},
  }) {
    final clean = _normalizeInequalityExpr(_stripAssignmentPrefix(expression));
    if (clean.isEmpty || gridN < 4 || xMax <= xMin || yMax <= yMin) {
      return const GraphSurface3DData(
        gridN: 0,
        xs: [],
        ys: [],
        zGrid: [],
        zMin: -1.0,
        zMax: 1.0,
      );
    }

    final nativeResp = _callNativePlotJson({
      'mode': 'surface3d',
      'expression': clean,
      'x_min': xMin,
      'x_max': xMax,
      'y_min': yMin,
      'y_max': yMax,
      'grid_n': gridN,
      'params': params,
    });
    if (nativeResp != null && nativeResp['z_grid'] is List) {
      final xs = List<double>.generate(
        gridN + 1,
        (i) => xMin + (xMax - xMin) * i / gridN,
      );
      final ys = List<double>.generate(
        gridN + 1,
        (j) => yMin + (yMax - yMin) * j / gridN,
      );
      final rawGrid = nativeResp['z_grid'] as List;
      final zGrid = rawGrid.map<List<double?>>((row) {
        return (row as List)
            .map<double?>((v) => v == null ? null : (v as num).toDouble())
            .toList();
      }).toList();
      final zMin = (nativeResp['z_min'] as num?)?.toDouble() ?? -1.0;
      final zMax = (nativeResp['z_max'] as num?)?.toDouble() ?? 1.0;
      final contours = _extractContours(
        xs: xs,
        ys: ys,
        zGrid: zGrid,
        zMin: zMin,
        zMax: zMax,
        levels: contourLevels,
      );
      return GraphSurface3DData(
        gridN: gridN,
        xs: xs,
        ys: ys,
        zGrid: zGrid,
        zMin: zMin,
        zMax: zMax,
        contours: contours,
      );
    }

    final ast = _MathParser.tryParse(clean);
    if (ast == null) {
      return const GraphSurface3DData(
        gridN: 0,
        xs: [],
        ys: [],
        zGrid: [],
        zMin: -1.0,
        zMax: 1.0,
      );
    }

    final xs = List<double>.generate(
      gridN + 1,
      (i) => xMin + (xMax - xMin) * i / gridN,
    );
    final ys = List<double>.generate(
      gridN + 1,
      (j) => yMin + (yMax - yMin) * j / gridN,
    );
    final zGrid = List<List<double?>>.generate(
      gridN + 1,
      (_) => List<double?>.filled(gridN + 1, null),
    );

    final env = Map<String, double>.from(params);
    var zMin = double.infinity;
    var zMax = double.negativeInfinity;

    for (var j = 0; j <= gridN; j++) {
      env['y'] = ys[j];
      for (var i = 0; i <= gridN; i++) {
        env['x'] = xs[i];
        final z = _finiteOrNull(ast.eval(env));
        zGrid[j][i] = z;
        if (z != null) {
          if (z < zMin) zMin = z;
          if (z > zMax) zMax = z;
        }
      }
    }

    if (!zMin.isFinite || !zMax.isFinite) {
      zMin = -1.0;
      zMax = 1.0;
    } else if ((zMax - zMin).abs() < 1e-9) {
      zMin -= 1.0;
      zMax += 1.0;
    }

    final contours = _extractContours(
      xs: xs,
      ys: ys,
      zGrid: zGrid,
      zMin: zMin,
      zMax: zMax,
      levels: contourLevels,
    );

    return GraphSurface3DData(
      gridN: gridN,
      xs: xs,
      ys: ys,
      zGrid: zGrid,
      zMin: zMin,
      zMax: zMax,
      contours: contours,
    );
  }

  /// Avalia uma curva parametrica 3D (x(t), y(t), z(t)).
  List<GraphVec3?> evaluateParametric3D({
    required String expressionX,
    required String expressionY,
    required String expressionZ,
    double tMin = -2 * math.pi,
    double tMax = 2 * math.pi,
    int steps = 320,
    Map<String, double> params = const {},
  }) {
    final cx = _stripAssignmentPrefix(expressionX);
    final cy = _stripAssignmentPrefix(expressionY);
    final cz = _stripAssignmentPrefix(expressionZ);
    if (cx.isEmpty || cy.isEmpty || cz.isEmpty || steps < 2 || tMax <= tMin) {
      return const [];
    }

    final astX = _MathParser.tryParse(cx);
    final astY = _MathParser.tryParse(cy);
    final astZ = _MathParser.tryParse(cz);
    if (astX == null || astY == null || astZ == null) return const [];

    final out = List<GraphVec3?>.filled(steps, null);
    final dt = (tMax - tMin) / (steps - 1);
    final env = Map<String, double>.from(params);

    for (var i = 0; i < steps; i++) {
      final t = tMin + i * dt;
      env['t'] = t;
      env['u'] = t;
      final x = _finiteOrNull(astX.eval(env));
      final y = _finiteOrNull(astY.eval(env));
      final z = _finiteOrNull(astZ.eval(env));
      if (x != null && y != null && z != null) {
        out[i] = GraphVec3(x, y, z);
      }
    }
    return out;
  }

  /// Avalia um campo vetorial 3D F(x, y, z) = (Fx, Fy, Fz).
  List<GraphVector3D> evaluateVectorField3D({
    required String expressionX,
    required String expressionY,
    required String expressionZ,
    required double xMin,
    required double xMax,
    required double yMin,
    required double yMax,
    double zMin = -3.0,
    double zMax = 3.0,
    int gridN = 5,
    Map<String, double> params = const {},
  }) {
    final cx = _stripAssignmentPrefix(expressionX);
    final cy = _stripAssignmentPrefix(expressionY);
    final cz = _stripAssignmentPrefix(expressionZ);
    if (cx.isEmpty || cy.isEmpty || cz.isEmpty || gridN < 2) return const [];

    final astX = _MathParser.tryParse(cx);
    final astY = _MathParser.tryParse(cy);
    final astZ = _MathParser.tryParse(cz);
    if (astX == null || astY == null || astZ == null) return const [];

    final out = <GraphVector3D>[];
    final env = Map<String, double>.from(params);

    for (var k = 0; k < gridN; k++) {
      final z = zMin + (zMax - zMin) * (k + 0.5) / gridN;
      env['z'] = z;
      for (var j = 0; j < gridN; j++) {
        final y = yMin + (yMax - yMin) * (j + 0.5) / gridN;
        env['y'] = y;
        for (var i = 0; i < gridN; i++) {
          final x = xMin + (xMax - xMin) * (i + 0.5) / gridN;
          env['x'] = x;
          final dx = _finiteOrNull(astX.eval(env));
          final dy = _finiteOrNull(astY.eval(env));
          final dz = _finiteOrNull(astZ.eval(env));
          if (dx != null && dy != null && dz != null) {
            final mag = math.sqrt(dx * dx + dy * dy + dz * dz);
            if (mag.isFinite) {
              out.add(GraphVector3D(
                origin: GraphVec3(x, y, z),
                direction: GraphVec3(dx, dy, dz),
                magnitude: mag,
              ));
            }
          }
        }
      }
    }
    return out;
  }

  /// Calcula o plano tangente a z = f(x, y) em (x0, y0) via derivadas parciais.
  GraphTangentPlane3D? computeTangentPlane3D({
    required String expression,
    required double x0,
    required double y0,
    Map<String, double> params = const {},
  }) {
    final clean = _normalizeInequalityExpr(_stripAssignmentPrefix(expression));
    final ast = _MathParser.tryParse(clean);
    if (ast == null) return null;

    final env = Map<String, double>.from(params);
    env['x'] = x0;
    env['y'] = y0;
    final z0 = _finiteOrNull(ast.eval(env));
    if (z0 == null) return null;

    const h = 1e-4;
    env['x'] = x0 + h;
    env['y'] = y0;
    final fxPlus = _finiteOrNull(ast.eval(env));
    env['x'] = x0 - h;
    final fxMinus = _finiteOrNull(ast.eval(env));

    env['x'] = x0;
    env['y'] = y0 + h;
    final fyPlus = _finiteOrNull(ast.eval(env));
    env['y'] = y0 - h;
    final fyMinus = _finiteOrNull(ast.eval(env));

    if (fxPlus == null || fxMinus == null || fyPlus == null || fyMinus == null) {
      return null;
    }

    return GraphTangentPlane3D(
      x0: x0,
      y0: y0,
      z0: z0,
      dfdx: (fxPlus - fxMinus) / (2 * h),
      dfdy: (fyPlus - fyMinus) / (2 * h),
    );
  }

  // ---------------------------------------------------------------------------
  // Calculo Numerico, Regressao, Parametros Livres, Inspecao & Pontos Notaveis
  // ---------------------------------------------------------------------------

  /// Calcula a integral definida de f(x) em [a, b] via regra de Simpson composta.
  double? computeDefiniteIntegral({
    required String expression,
    required double a,
    required double b,
    int subdivisions = 200,
    Map<String, double> params = const {},
  }) {
    final clean = _normalizeInequalityExpr(_stripAssignmentPrefix(expression));
    final ast = _MathParser.tryParse(clean);
    if (ast == null) return null;
    if ((b - a).abs() < 1e-12) return 0.0;

    final n = subdivisions.isEven ? subdivisions : subdivisions + 1;
    final h = (b - a) / n;
    final env = Map<String, double>.from(params);

    double sum = 0.0;
    for (var i = 0; i <= n; i++) {
      final x = a + i * h;
      env['x'] = x;
      final y = _finiteOrNull(ast.eval(env));
      if (y == null) return null;
      final weight = (i == 0 || i == n) ? 1.0 : (i.isOdd ? 4.0 : 2.0);
      sum += weight * y;
    }
    return _finiteOrNull(sum * h / 3.0);
  }

  /// Avalia uma expressao em um ponto arbitrario com variaveis fornecidas.
  double? evaluateExpression(
    String expression,
    Map<String, double> variables,
  ) {
    final clean = _normalizeInequalityExpr(_stripAssignmentPrefix(expression));
    final ast = _MathParser.tryParse(clean);
    if (ast == null) return null;
    return _finiteOrNull(ast.eval(variables));
  }

  /// Ajusta um polinomio de grau `degree` aos pontos fornecidos (Minimos Quadrados).
  GraphRegressionResult? computeRegression({
    required List<Offset> points,
    int degree = 1,
    double? xMin,
    double? xMax,
    int curveSamples = 160,
  }) {
    if (points.length < 2) return null;
    final d = degree.clamp(1, math.min(6, points.length - 1)).toInt();
    final m = d + 1;

    // Monta sistema normal A * c = b onde c = [c0, c1, ..., cd]
    final aMat = List<List<double>>.generate(
      m,
      (_) => List<double>.filled(m, 0.0),
    );
    final bVec = List<double>.filled(m, 0.0);

    final xPows = List<double>.filled(2 * d + 1, 0.0);
    for (final pt in points) {
      var p = 1.0;
      for (var k = 0; k <= 2 * d; k++) {
        xPows[k] += p;
        p *= pt.dx;
      }
      var py = pt.dy;
      for (var k = 0; k <= d; k++) {
        bVec[k] += py;
        py *= pt.dx;
      }
    }

    for (var row = 0; row < m; row++) {
      for (var col = 0; col < m; col++) {
        aMat[row][col] = xPows[row + col];
      }
    }

    final coeffs = _solveLinearSystem(aMat, bVec);
    if (coeffs == null) return null;

    double evalPoly(double x) {
      var acc = 0.0;
      for (var i = coeffs.length - 1; i >= 0; i--) {
        acc = acc * x + coeffs[i];
      }
      return acc;
    }

    // Coeficiente de determinacao R^2
    final meanY =
        points.fold<double>(0.0, (s, p) => s + p.dy) / points.length;
    var ssTot = 0.0;
    var ssRes = 0.0;
    for (final p in points) {
      final pred = evalPoly(p.dx);
      ssTot += (p.dy - meanY) * (p.dy - meanY);
      ssRes += (p.dy - pred) * (p.dy - pred);
    }
    final r2 = ssTot.abs() < 1e-12 ? 1.0 : (1.0 - ssRes / ssTot).clamp(0.0, 1.0);

    // Amostra curva ajustada
    var minX = xMin ?? points.map((p) => p.dx).reduce(math.min);
    var maxX = xMax ?? points.map((p) => p.dx).reduce(math.max);
    if ((maxX - minX).abs() < 1e-6) {
      minX -= 1.0;
      maxX += 1.0;
    }

    final curve = <Offset>[];
    final steps = math.max(16, curveSamples);
    for (var i = 0; i < steps; i++) {
      final x = minX + (maxX - minX) * i / (steps - 1);
      final y = evalPoly(x);
      if (y.isFinite) {
        curve.add(Offset(x, y));
      }
    }

    return GraphRegressionResult(
      degree: d,
      coefficients: coeffs,
      rSquared: r2,
      equationLabel: _formatPolynomial(coeffs),
      curvePoints: curve,
    );
  }

  static const Set<String> _reservedPlotIdents = <String>{
    'x', 'y', 'z', 't', 'u', 'v', 'r', 'theta',
    'pi', 'e', 'tau',
    'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'atan2',
    'sinh', 'cosh', 'tanh', 'sec', 'csc', 'cot',
    'exp', 'ln', 'log', 'sqrt', 'cbrt', 'abs',
    'floor', 'ceil', 'round', 'sign', 'min', 'max',
    'and', 'or', 'not',
  };

  /// Infere a variavel independente para graficos 2D explicitos:
  /// se `x` nao aparecer, mas houver exatamente 1 variavel livre (ex: `n` ou `t`),
  /// promove essa variavel para o eixo X.
  String _inferExplicitIndependentVar(String expr) {
    final cleaned = _stripAssignmentPrefix(expr)
        .replaceAll(RegExp(r'\\[A-Za-z]+'), ' ');
    final vars = <String>{};
    for (final match in RegExp(r'[A-Za-z_][A-Za-z0-9_]*').allMatches(cleaned)) {
      final token = match.group(0)!;
      final lower = token.toLowerCase();
      if (lower == 'x') return 'x';
      if (!_reservedPlotIdents.contains(lower) &&
          lower != 'dx' &&
          lower != 'dy' &&
          lower != 'dz' &&
          lower != 'dt') {
        vars.add(token);
      } else if (lower == 't' || lower == 'u' || lower == 'theta') {
        vars.add(token);
      }
    }
    return vars.length == 1 ? vars.first : 'x';
  }

  /// Extrai nomes de parametros livres (ex: a, b, k, m) presentes nas series.
  List<String> extractFreeParameters(List<GraphSeries> series) {
    final found = <String>{};
    final identRegex = RegExp(r'[A-Za-z_][A-Za-z0-9_]*');

    void scan(String? expr, {String? promotedIndepVar}) {
      if (expr == null || expr.trim().isEmpty) return;
      final cleaned = _stripAssignmentPrefix(expr)
          .replaceAll(RegExp(r'\\[A-Za-z]+'), ' ');
      for (final match in identRegex.allMatches(cleaned)) {
        final token = match.group(0)!;
        final lower = token.toLowerCase();
        if (promotedIndepVar != null && token == promotedIndepVar) {
          continue;
        }
        if (!_reservedPlotIdents.contains(lower) &&
            lower != 'dx' &&
            lower != 'dy' &&
            lower != 'dz' &&
            lower != 'dt') {
          found.add(token);
        }
      }
    }

    for (final s in series) {
      if (s.mode == GraphMode.pointTable2d) continue;
      String? promoted;
      if (s.mode == GraphMode.explicit2d) {
        final inferred = _inferExplicitIndependentVar(s.expression);
        if (inferred != 'x') {
          promoted = inferred;
        }
      }
      scan(s.expression, promotedIndepVar: promoted);
      scan(s.expressionY);
      scan(s.expressionZ);
    }

    final sorted = found.toList()..sort();
    return sorted;
  }

  String _normalizeInequalityExpr(String expr) {
    final normalized = expr
        .replaceAll(r'\geq', '>=')
        .replaceAll(r'\ge', '>=')
        .replaceAll(r'\leq', '<=')
        .replaceAll(r'\le', '<=')
        .replaceAll(r'\gt', '>')
        .replaceAll(r'\lt', '<');
    for (final op in ['>=', '<=', '>', '<']) {
      final idx = normalized.indexOf(op);
      if (idx > 0) {
        final lhs = normalized.substring(0, idx).trim();
        final rhs = normalized.substring(idx + op.length).trim();
        if (lhs == 'y' || lhs == 'f(x)') return rhs;
        if (rhs.isNotEmpty) return '($lhs) - ($rhs)';
      }
    }
    return expr;
  }

  /// Encontra o ponto mais proximo em qualquer curva 2D visivel dado um ponto
  /// matematico `(targetX, targetY)` e retorna o `GraphInspectedPoint` com
  /// derivada primeira e segunda.
  GraphInspectedPoint? findNearestCurvePoint({
    required List<GraphSeries> series,
    required double targetX,
    required double targetY,
    required GraphViewport2D viewport,
    Map<String, double> params = const {},
    double maxNormalizedDistance = 0.14,
  }) {
    GraphInspectedPoint? best;
    var bestDistSq = maxNormalizedDistance * maxNormalizedDistance;

    final invW = 1.0 / viewport.width;
    final invH = 1.0 / viewport.height;
    final h = math.max(1e-5, viewport.width * 1e-4);

    for (final s in series) {
      if (!s.isVisible) continue;

      if (s.mode == GraphMode.explicit2d || s.mode == GraphMode.inequality2d) {
        final clean = _normalizeInequalityExpr(_stripAssignmentPrefix(s.effectiveExpression));
        final ast = _MathParser.tryParse(clean);
        if (ast == null) continue;

        final domMin = s.domainMin ?? viewport.xMin;
        final domMax = s.domainMax ?? viewport.xMax;
        if (targetX < domMin || targetX > domMax) continue;

        final env = Map<String, double>.from(params)..['x'] = targetX;
        final y = _finiteOrNull(ast.eval(env));
        if (y == null) continue;

        final dyNorm = (y - targetY) * invH;
        final distSq = dyNorm * dyNorm;
        if (distSq < bestDistSq) {
          env['x'] = targetX + h;
          final fp = _finiteOrNull(ast.eval(env));
          env['x'] = targetX - h;
          final fm = _finiteOrNull(ast.eval(env));
          double? d1;
          double? d2;
          if (fp != null && fm != null) {
            d1 = _finiteOrNull((fp - fm) / (2.0 * h));
            d2 = _finiteOrNull((fp - 2.0 * y + fm) / (h * h));
          }
          bestDistSq = distSq;
          best = GraphInspectedPoint(
            seriesId: s.id,
            x: targetX,
            y: y,
            derivative: d1,
            secondDerivative: d2,
          );
        }
      } else if (s.mode == GraphMode.parametric2d) {
        final pts = evaluateParametric2D(
          expressionX: s.expression,
          expressionY: s.expressionY ?? 't',
          tMin: s.domainMin ?? -2 * math.pi,
          tMax: s.domainMax ?? 2 * math.pi,
          steps: 240,
          params: params,
        );
        for (var i = 0; i < pts.length; i++) {
          final p = pts[i];
          if (p == null) continue;
          final dxN = (p.dx - targetX) * invW;
          final dyN = (p.dy - targetY) * invH;
          final dSq = dxN * dxN + dyN * dyN;
          if (dSq < bestDistSq) {
            double? slope;
            if (i > 0 && i < pts.length - 1 && pts[i - 1] != null && pts[i + 1] != null) {
              final ddx = pts[i + 1]!.dx - pts[i - 1]!.dx;
              final ddy = pts[i + 1]!.dy - pts[i - 1]!.dy;
              if (ddx.abs() > 1e-9) slope = _finiteOrNull(ddy / ddx);
            }
            bestDistSq = dSq;
            best = GraphInspectedPoint(
              seriesId: s.id,
              x: p.dx,
              y: p.dy,
              derivative: slope,
            );
          }
        }
      } else if (s.mode == GraphMode.polar2d) {
        final pts = evaluatePolar2D(
          expression: s.expression,
          thetaMin: s.domainMin ?? 0.0,
          thetaMax: s.domainMax ?? 2 * math.pi,
          steps: 240,
          params: params,
        );
        for (final p in pts) {
          if (p == null) continue;
          final dxN = (p.dx - targetX) * invW;
          final dyN = (p.dy - targetY) * invH;
          final dSq = dxN * dxN + dyN * dyN;
          if (dSq < bestDistSq) {
            bestDistSq = dSq;
            best = GraphInspectedPoint(seriesId: s.id, x: p.dx, y: p.dy);
          }
        }
      } else if (s.mode == GraphMode.pointTable2d) {
        for (final p in s.points) {
          final dxN = (p.dx - targetX) * invW;
          final dyN = (p.dy - targetY) * invH;
          final dSq = dxN * dxN + dyN * dyN;
          if (dSq < bestDistSq) {
            bestDistSq = dSq;
            best = GraphInspectedPoint(seriesId: s.id, x: p.dx, y: p.dy);
          }
        }
      }
    }

    return best;
  }

  /// Detecta pontos notaveis (raizes, extremos locais, interceptos em Y e
  /// intersecoes entre series explicitas visiveis) dentro do viewport 2D.
  List<GraphNotablePoint> computeNotablePoints({
    required List<GraphSeries> series,
    required GraphViewport2D viewport,
    Map<String, double> params = const {},
    int samples = 220,
  }) {
    final results = <GraphNotablePoint>[];
    final parsedExplicit = <({GraphSeries series, _ExprNode ast})>[];

    final xMin = viewport.xMin;
    final xMax = viewport.xMax;
    final dx = (xMax - xMin) / samples;
    final h = math.max(1e-5, (xMax - xMin) * 1e-4);

    void addUnique(GraphNotablePoint candidate) {
      if (!candidate.x.isFinite || !candidate.y.isFinite) return;
      if (candidate.x < xMin - 1e-6 || candidate.x > xMax + 1e-6) return;
      if (candidate.y < viewport.yMin - 1e-6 || candidate.y > viewport.yMax + 1e-6) {
        return;
      }
      final tolX = viewport.width * 0.015;
      final tolY = viewport.height * 0.015;
      for (final existing in results) {
        if (existing.kind == candidate.kind &&
            (existing.x - candidate.x).abs() < tolX &&
            (existing.y - candidate.y).abs() < tolY) {
          return;
        }
      }
      results.add(candidate);
    }

    for (final s in series) {
      if (!s.isVisible || s.mode != GraphMode.explicit2d) continue;
      final ast = _MathParser.tryParse(_stripAssignmentPrefix(s.expression));
      if (ast == null) continue;
      parsedExplicit.add((series: s, ast: ast));

      final env = Map<String, double>.from(params);
      double? evalAt(double x) {
        env['x'] = x;
        return _finiteOrNull(ast.eval(env));
      }

      double? derivAt(double x) {
        final fp = evalAt(x + h);
        final fm = evalAt(x - h);
        if (fp == null || fm == null) return null;
        return _finiteOrNull((fp - fm) / (2.0 * h));
      }

      // 1. Intercepto Y (x = 0)
      if (xMin <= 0.0 && xMax >= 0.0) {
        final y0 = evalAt(0.0);
        if (y0 != null) {
          addUnique(GraphNotablePoint(
            seriesId: s.id,
            kind: GraphNotablePointKind.yIntercept,
            x: 0.0,
            y: y0,
            label: '(0, ${_fmt(y0)})',
          ));
        }
      }

      // 2. Raizes e extremos locais por varredura + bissecao
      double? prevX;
      double? prevY;
      double? prevD;

      for (var i = 0; i <= samples; i++) {
        final x = xMin + i * dx;
        final y = evalAt(x);
        final d = derivAt(x);

        if (prevX != null && prevY != null && y != null) {
          // Raiz (mudanca de sinal sem salto assintotico)
          if (prevY * y <= 0.0 && (prevY - y).abs() < viewport.height * 2.0) {
            final rootX = _bisect(evalAt, prevX, x);
            if (rootX != null) {
              final rootY = evalAt(rootX);
              if (rootY != null && rootY.abs() < viewport.height * 0.05) {
                addUnique(GraphNotablePoint(
                  seriesId: s.id,
                  kind: GraphNotablePointKind.root,
                  x: rootX,
                  y: 0.0,
                  label: '(${_fmt(rootX)}, 0)',
                ));
              }
            }
          }
        }

        if (prevX != null && prevD != null && d != null) {
          if (prevD * d < 0.0 && (prevD - d).abs() < 1e4) {
            final extX = _bisect(derivAt, prevX, x);
            if (extX != null) {
              final extY = evalAt(extX);
              if (extY != null) {
                final isMax = prevD > 0.0 && d < 0.0;
                addUnique(GraphNotablePoint(
                  seriesId: s.id,
                  kind: isMax
                      ? GraphNotablePointKind.localMax
                      : GraphNotablePointKind.localMin,
                  x: extX,
                  y: extY,
                  label: '(${_fmt(extX)}, ${_fmt(extY)})',
                ));
              }
            }
          }
        }

        prevX = x;
        prevY = y;
        prevD = d;
      }
    }

    // 3. Intersecoes entre pares de series explicitas
    for (var a = 0; a < parsedExplicit.length; a++) {
      for (var b = a + 1; b < parsedExplicit.length; b++) {
        final sA = parsedExplicit[a];
        final sB = parsedExplicit[b];
        final env = Map<String, double>.from(params);

        double? diffAt(double x) {
          env['x'] = x;
          final ya = _finiteOrNull(sA.ast.eval(env));
          final yb = _finiteOrNull(sB.ast.eval(env));
          if (ya == null || yb == null) return null;
          return ya - yb;
        }

        double? prevX;
        double? prevDiff;
        for (var i = 0; i <= samples; i++) {
          final x = xMin + i * dx;
          final diff = diffAt(x);
          if (prevX != null && prevDiff != null && diff != null) {
            if (prevDiff * diff <= 0.0 &&
                (prevDiff - diff).abs() < viewport.height * 2.0) {
              final ix = _bisect(diffAt, prevX, x);
              if (ix != null) {
                env['x'] = ix;
                final iy = _finiteOrNull(sA.ast.eval(env));
                if (iy != null) {
                  addUnique(GraphNotablePoint(
                    seriesId: sA.series.id,
                    otherSeriesId: sB.series.id,
                    kind: GraphNotablePointKind.intersection,
                    x: ix,
                    y: iy,
                    label: '(${_fmt(ix)}, ${_fmt(iy)})',
                  ));
                }
              }
            }
          }
          prevX = x;
          prevDiff = diff;
        }
      }
    }

    return results;
  }

  // ---------------------------------------------------------------------------
  // Helpers Internos (Marching Squares, Bissecao, Algebra Linear, Formatacao)
  // ---------------------------------------------------------------------------

  List<GraphImplicitSegment> _extractContours({
    required List<double> xs,
    required List<double> ys,
    required List<List<double?>> zGrid,
    required double zMin,
    required double zMax,
    required int levels,
  }) {
    if (levels <= 0 || zMax <= zMin) return const [];
    final all = <GraphImplicitSegment>[];
    for (var k = 1; k <= levels; k++) {
      final level = zMin + (zMax - zMin) * k / (levels + 1);
      all.addAll(_marchingSquares(xs: xs, ys: ys, values: zGrid, level: level));
    }
    return all;
  }

  List<GraphImplicitSegment> _marchingSquares({
    required List<double> xs,
    required List<double> ys,
    required List<List<double?>> values,
    required double level,
  }) {
    final segments = <GraphImplicitSegment>[];
    final rows = ys.length - 1;
    final cols = xs.length - 1;

    Offset interp(double x1, double y1, double v1, double x2, double y2, double v2) {
      final denom = v2 - v1;
      final t = denom.abs() < 1e-12 ? 0.5 : ((level - v1) / denom).clamp(0.0, 1.0);
      return Offset(x1 + t * (x2 - x1), y1 + t * (y2 - y1));
    }

    for (var j = 0; j < rows; j++) {
      final y0 = ys[j];
      final y1 = ys[j + 1];
      for (var i = 0; i < cols; i++) {
        final v00 = values[j][i];
        final v10 = values[j][i + 1];
        final v11 = values[j + 1][i + 1];
        final v01 = values[j + 1][i];
        if (v00 == null || v10 == null || v11 == null || v01 == null) continue;

        final x0 = xs[i];
        final x1 = xs[i + 1];

        var idx = 0;
        if (v00 >= level) idx |= 1;
        if (v10 >= level) idx |= 2;
        if (v11 >= level) idx |= 4;
        if (v01 >= level) idx |= 8;

        if (idx == 0 || idx == 15) continue;

        Offset bottom() => interp(x0, y0, v00, x1, y0, v10);
        Offset right() => interp(x1, y0, v10, x1, y1, v11);
        Offset top() => interp(x0, y1, v01, x1, y1, v11);
        Offset left() => interp(x0, y0, v00, x0, y1, v01);

        void emit(Offset a, Offset b) {
          segments.add(GraphImplicitSegment(start: a, end: b, level: level));
        }

        switch (idx) {
          case 1:
          case 14:
            emit(left(), bottom());
            break;
          case 2:
          case 13:
            emit(bottom(), right());
            break;
          case 3:
          case 12:
            emit(left(), right());
            break;
          case 4:
          case 11:
            emit(right(), top());
            break;
          case 5:
            final center = 0.25 * (v00 + v10 + v11 + v01);
            if (center >= level) {
              emit(left(), top());
              emit(bottom(), right());
            } else {
              emit(left(), bottom());
              emit(right(), top());
            }
            break;
          case 6:
          case 9:
            emit(bottom(), top());
            break;
          case 7:
          case 8:
            emit(left(), top());
            break;
          case 10:
            final center = 0.25 * (v00 + v10 + v11 + v01);
            if (center >= level) {
              emit(left(), bottom());
              emit(right(), top());
            } else {
              emit(left(), top());
              emit(bottom(), right());
            }
            break;
        }
      }
    }

    return segments;
  }

  double? _bisect(double? Function(double) fn, double a, double b) {
    var lo = a;
    var hi = b;
    final initialFlo = fn(lo);
    final initialFhi = fn(hi);
    if (initialFlo == null || initialFhi == null) return null;
    double flo = initialFlo;
    double fhi = initialFhi;
    if (flo.abs() < 1e-9) return lo;
    if (fhi.abs() < 1e-9) return hi;
    if (flo * fhi > 0.0) return null;

    for (var iter = 0; iter < 28; iter++) {
      final mid = 0.5 * (lo + hi);
      final fmid = fn(mid);
      if (fmid == null) return null;
      if (fmid.abs() < 1e-9 || (hi - lo).abs() < 1e-8) return mid;
      if (flo * fmid <= 0.0) {
        hi = mid;
        fhi = fmid;
      } else {
        lo = mid;
        flo = fmid;
      }
    }
    return 0.5 * (lo + hi);
  }

  List<double>? _solveLinearSystem(List<List<double>> a, List<double> b) {
    final n = b.length;
    final mat = List<List<double>>.generate(
      n,
      (i) => [...a[i], b[i]],
    );

    for (var col = 0; col < n; col++) {
      var pivot = col;
      var maxAbs = mat[col][col].abs();
      for (var row = col + 1; row < n; row++) {
        final v = mat[row][col].abs();
        if (v > maxAbs) {
          maxAbs = v;
          pivot = row;
        }
      }
      if (maxAbs < 1e-12) return null;
      if (pivot != col) {
        final tmp = mat[col];
        mat[col] = mat[pivot];
        mat[pivot] = tmp;
      }

      final diag = mat[col][col];
      for (var k = col; k <= n; k++) {
        mat[col][k] /= diag;
      }

      for (var row = 0; row < n; row++) {
        if (row == col) continue;
        final factor = mat[row][col];
        if (factor.abs() < 1e-15) continue;
        for (var k = col; k <= n; k++) {
          mat[row][k] -= factor * mat[col][k];
        }
      }
    }

    return List<double>.generate(n, (i) => mat[i][n]);
  }

  String _formatPolynomial(List<double> coeffs) {
    final buf = StringBuffer('y = ');
    var first = true;
    for (var deg = coeffs.length - 1; deg >= 0; deg--) {
      final c = coeffs[deg];
      if (c.abs() < 1e-6 && coeffs.length > 1) continue;
      if (!first) {
        buf.write(c >= 0 ? ' + ' : ' - ');
      } else if (c < 0) {
        buf.write('-');
      }
      first = false;
      final absC = c.abs();
      final cStr = absC.toStringAsFixed(absC >= 10 ? 2 : 3);
      if (deg == 0) {
        buf.write(cStr);
      } else if (deg == 1) {
        buf.write('${cStr}x');
      } else {
        buf.write('${cStr}x^$deg');
      }
    }
    if (first) buf.write('0');
    return buf.toString();
  }

  static String _stripAssignmentPrefix(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final match = RegExp(
      r'^(?:[fghrxyz]\s*\([^)]*\)|[yrzx])\s*=\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match != null) {
      return match.group(1)!.trim();
    }
    return trimmed;
  }

  static String _normalizeImplicitExpression(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    // Nao dividir se for piecewise com { ... }
    if (trimmed.startsWith('{')) return trimmed;
    final eqIdx = _findTopLevelEquals(trimmed);
    if (eqIdx > 0) {
      final lhs = trimmed.substring(0, eqIdx).trim();
      final rhs = trimmed.substring(eqIdx + 1).trim();
      if (lhs.isNotEmpty && rhs.isNotEmpty) {
        return '($lhs) - ($rhs)';
      }
    }
    return trimmed;
  }

  static int _findTopLevelEquals(String s) {
    var depth = 0;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '(' || ch == '{' || ch == '[') {
        depth++;
      } else if (ch == ')' || ch == '}' || ch == ']') {
        depth--;
      } else if (depth == 0 && ch == '=') {
        final prev = i > 0 ? s[i - 1] : '';
        final next = i + 1 < s.length ? s[i + 1] : '';
        if (prev != '<' && prev != '>' && prev != '!' && prev != '=' && next != '=') {
          return i;
        }
      }
    }
    return -1;
  }

  static double? _finiteOrNull(double v) =>
      (v.isNaN || v.isInfinite || v.abs() > 1e12) ? null : v;

  static String _fmt(double v) {
    if (v.abs() < 1e-6) return '0';
    final rounded = v.roundToDouble();
    if ((v - rounded).abs() < 1e-4) return rounded.toInt().toString();
    return v.toStringAsFixed(2);
  }
}

// =============================================================================
// Parser & Avaliador Matematico Puro em Dart (AST Recursivo + Piecewise)
// =============================================================================

abstract class _ExprNode {
  double eval(Map<String, double> env);
}

class _NumberNode implements _ExprNode {
  final double value;
  const _NumberNode(this.value);
  @override
  double eval(Map<String, double> env) => value;
}

class _VarNode implements _ExprNode {
  final String name;
  const _VarNode(this.name);
  @override
  double eval(Map<String, double> env) {
    final lower = name.toLowerCase();
    if (lower == 'pi' || name == 'π') return math.pi;
    if (lower == 'e') return math.e;
    if (lower == 'tau') return 2.0 * math.pi;
    return env[name] ?? env[lower] ?? double.nan;
  }
}

class _UnaryNode implements _ExprNode {
  final String op;
  final _ExprNode operand;
  const _UnaryNode(this.op, this.operand);
  @override
  double eval(Map<String, double> env) {
    final v = operand.eval(env);
    return op == '-' ? -v : v;
  }
}

class _BinaryNode implements _ExprNode {
  final String op;
  final _ExprNode left;
  final _ExprNode right;
  const _BinaryNode(this.op, this.left, this.right);

  @override
  double eval(Map<String, double> env) {
    final l = left.eval(env);
    final r = right.eval(env);
    switch (op) {
      case '+':
        return l + r;
      case '-':
        return l - r;
      case '*':
        return l * r;
      case '/':
        return r == 0.0 ? double.nan : l / r;
      case '^':
        if (l < 0 && r != r.roundToDouble()) {
          // Raiz cubica ou fracionaria impar
          final inv = 1.0 / r;
          if ((inv - inv.roundToDouble()).abs() < 1e-9 && inv.round().isOdd) {
            return -math.pow(-l, r).toDouble();
          }
        }
        return math.pow(l, r).toDouble();
      default:
        return double.nan;
    }
  }
}

class _CallNode implements _ExprNode {
  final String name;
  final List<_ExprNode> args;
  const _CallNode(this.name, this.args);

  @override
  double eval(Map<String, double> env) {
    if (args.isEmpty) return double.nan;
    final a = args[0].eval(env);
    switch (name) {
      case 'sin':
        return math.sin(a);
      case 'cos':
        return math.cos(a);
      case 'tan':
        return math.tan(a);
      case 'asin':
        return math.asin(a);
      case 'acos':
        return math.acos(a);
      case 'atan':
        return math.atan(a);
      case 'atan2':
        return args.length >= 2 ? math.atan2(a, args[1].eval(env)) : math.atan(a);
      case 'sinh':
        return 0.5 * (math.exp(a) - math.exp(-a));
      case 'cosh':
        return 0.5 * (math.exp(a) + math.exp(-a));
      case 'tanh':
        final ep = math.exp(a);
        final em = math.exp(-a);
        return (ep - em) / (ep + em);
      case 'sec':
        final c = math.cos(a);
        return c.abs() < 1e-12 ? double.nan : 1.0 / c;
      case 'csc':
        final s = math.sin(a);
        return s.abs() < 1e-12 ? double.nan : 1.0 / s;
      case 'cot':
        final t = math.tan(a);
        return t.abs() < 1e-12 ? double.nan : 1.0 / t;
      case 'exp':
        return math.exp(a);
      case 'ln':
        return a <= 0 ? double.nan : math.log(a);
      case 'log':
        if (a <= 0) return double.nan;
        if (args.length >= 2) {
          final base = args[1].eval(env);
          if (base <= 0 || base == 1.0) return double.nan;
          return math.log(a) / math.log(base);
        }
        return math.log(a) / math.ln10;
      case 'sqrt':
        return a < 0 ? double.nan : math.sqrt(a);
      case 'cbrt':
        return a < 0 ? -math.pow(-a, 1.0 / 3.0).toDouble() : math.pow(a, 1.0 / 3.0).toDouble();
      case 'abs':
        return a.abs();
      case 'floor':
        return a.floorToDouble();
      case 'ceil':
        return a.ceilToDouble();
      case 'round':
        return a.roundToDouble();
      case 'sign':
        return a > 0 ? 1.0 : (a < 0 ? -1.0 : 0.0);
      case 'min':
        return args.length >= 2 ? math.min(a, args[1].eval(env)) : a;
      case 'max':
        return args.length >= 2 ? math.max(a, args[1].eval(env)) : a;
      default:
        return double.nan;
    }
  }
}

class _Comparison {
  final _ExprNode left;
  final String op;
  final _ExprNode right;
  const _Comparison(this.left, this.op, this.right);

  bool test(Map<String, double> env) {
    final l = left.eval(env);
    final r = right.eval(env);
    if (l.isNaN || r.isNaN) return false;
    switch (op) {
      case '<':
        return l < r;
      case '<=':
        return l <= r;
      case '>':
        return l > r;
      case '>=':
        return l >= r;
      case '==':
      case '=':
        return (l - r).abs() < 1e-9;
      case '!=':
        return (l - r).abs() >= 1e-9;
      default:
        return false;
    }
  }
}

class _PiecewiseBranch {
  final List<_Comparison>? conditions; // null => ramo padrao (else)
  final _ExprNode expr;
  const _PiecewiseBranch(this.conditions, this.expr);
}

class _PiecewiseNode implements _ExprNode {
  final List<_PiecewiseBranch> branches;
  const _PiecewiseNode(this.branches);

  @override
  double eval(Map<String, double> env) {
    for (final branch in branches) {
      final conds = branch.conditions;
      if (conds == null) {
        return branch.expr.eval(env);
      }
      var allTrue = true;
      for (final c in conds) {
        if (!c.test(env)) {
          allTrue = false;
          break;
        }
      }
      if (allTrue) {
        return branch.expr.eval(env);
      }
    }
    return double.nan;
  }
}

enum _TokType { number, ident, op, lparen, rparen, comma, eof }

class _Token {
  final _TokType type;
  final String text;
  const _Token(this.type, this.text);
}

class _MathParser {
  final List<_Token> _tokens;
  int _pos = 0;

  _MathParser(this._tokens);

  static const Set<String> _functions = {
    'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'atan2',
    'sinh', 'cosh', 'tanh', 'sec', 'csc', 'cot',
    'exp', 'ln', 'log', 'sqrt', 'cbrt', 'abs',
    'floor', 'ceil', 'round', 'sign', 'min', 'max',
  };

  static _ExprNode? tryParse(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    // Suporte a expressoes piecewise: {x < 0: -x, x >= 0: x^2}
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      return _parsePiecewise(trimmed.substring(1, trimmed.length - 1));
    }

    try {
      final tokens = _tokenize(trimmed);
      final parser = _MathParser(tokens);
      final node = parser._parseAddSub();
      if (parser._peek.type != _TokType.eof) return null;
      return node;
    } catch (_) {
      return null;
    }
  }

  static _ExprNode? _parsePiecewise(String inner) {
    final parts = _splitTopLevel(inner, ',');
    if (parts.isEmpty) return null;

    final branches = <_PiecewiseBranch>[];
    for (final rawPart in parts) {
      final part = rawPart.trim();
      if (part.isEmpty) continue;
      final colonIdx = _findTopLevelChar(part, ':');
      if (colonIdx == -1) {
        final expr = tryParse(part);
        if (expr == null) return null;
        branches.add(_PiecewiseBranch(null, expr));
      } else {
        final condStr = part.substring(0, colonIdx).trim();
        final exprStr = part.substring(colonIdx + 1).trim();
        final expr = tryParse(exprStr);
        final conds = _parseConditionChain(condStr);
        if (expr == null || conds == null) return null;
        branches.add(_PiecewiseBranch(conds, expr));
      }
    }
    return branches.isEmpty ? null : _PiecewiseNode(branches);
  }

  static List<_Comparison>? _parseConditionChain(String condStr) {
    final subClauses = condStr.split(RegExp(r'\s*(?:&&|\band\b)\s*', caseSensitive: false));
    final comparisons = <_Comparison>[];
    final opRegex = RegExp(r'(<=|>=|==|!=|<|>|=)');

    for (final clause in subClauses) {
      final trimmed = clause.trim();
      if (trimmed.isEmpty) continue;
      final matches = opRegex.allMatches(trimmed).toList();
      if (matches.isEmpty) return null;

      // Suporta cadeias do tipo -1 <= x <= 1
      final pieces = <String>[];
      final ops = <String>[];
      var last = 0;
      for (final m in matches) {
        pieces.add(trimmed.substring(last, m.start).trim());
        ops.add(m.group(0)!);
        last = m.end;
      }
      pieces.add(trimmed.substring(last).trim());

      final nodes = <_ExprNode>[];
      for (final p in pieces) {
        final n = tryParse(p);
        if (n == null) return null;
        nodes.add(n);
      }

      for (var i = 0; i < ops.length; i++) {
        comparisons.add(_Comparison(nodes[i], ops[i], nodes[i + 1]));
      }
    }
    return comparisons.isEmpty ? null : comparisons;
  }

  static List<String> _splitTopLevel(String s, String sep) {
    final out = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '(' || ch == '{' || ch == '[') {
        depth++;
      } else if (ch == ')' || ch == '}' || ch == ']') {
        depth--;
      } else if (depth == 0 && ch == sep) {
        out.add(s.substring(start, i));
        start = i + 1;
      }
    }
    out.add(s.substring(start));
    return out;
  }

  static int _findTopLevelChar(String s, String target) {
    var depth = 0;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '(' || ch == '{' || ch == '[') {
        depth++;
      } else if (ch == ')' || ch == '}' || ch == ']') {
        depth--;
      } else if (depth == 0 && ch == target) {
        return i;
      }
    }
    return -1;
  }

  static String _normalizeLatexToMath(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return s;

    // Remove delimitadores e comandos de espaçamento LaTeX
    s = s
        .replaceAll(r'\left.', '')
        .replaceAll(r'\right.', '')
        .replaceAll(r'\left', '')
        .replaceAll(r'\right', '')
        .replaceAll(r'\displaystyle', '')
        .replaceAll(r'\textstyle', '')
        .replaceAll(r'\limits', '')
        .replaceAll(r'\nolimits', '')
        .replaceAll(r'\,', ' ')
        .replaceAll(r'\;', ' ')
        .replaceAll(r'\!', '')
        .replaceAll(r'\quad', ' ')
        .replaceAll(r'\qquad', ' ')
        .replaceAll(r'\cdot', '*')
        .replaceAll(r'\times', '*')
        .replaceAll(r'\div', '/')
        .replaceAll(r'\lfloor', 'floor(')
        .replaceAll(r'\rfloor', ')')
        .replaceAll(r'\lceil', 'ceil(')
        .replaceAll(r'\rceil', ')')
        .replaceAll(r'\pi', 'pi')
        .replaceAll(r'\theta', 'theta');

    // \operatorname{Sen} -> sin, etc.
    s = s.replaceAllMapped(
      RegExp(r'\\(?:operatorname|mathrm|text|mathbf|mathit)\{([^}]*)\}'),
      (m) {
        final name = (m.group(1) ?? '').trim().toLowerCase();
        if (name == 'sen') return 'sin';
        if (name == 'tg') return 'tan';
        if (name == 'senh') return 'sinh';
        if (name == 'tgh') return 'tanh';
        return name;
      },
    );

    // Funções com barra invertida: \sin -> sin, \sqrt -> sqrt
    s = s.replaceAllMapped(RegExp(r'\\([a-zA-Z]+)'), (m) {
      final cmd = m.group(1)!;
      if (cmd == 'frac' || cmd == 'dfrac' || cmd == 'tfrac') {
        return r'\frac';
      }
      final lower = cmd.toLowerCase();
      if (lower == 'sen') return 'sin';
      if (lower == 'tg') return 'tan';
      return lower;
    });

    // Converte \frac{num}{den} recursivamente (de dentro para fora)
    while (s.contains(r'\frac')) {
      final idx = s.lastIndexOf(r'\frac');
      final firstOpen = s.indexOf('{', idx + 5);
      if (firstOpen == -1) break;
      final firstClose = _findMatchingBrace(s, firstOpen);
      if (firstClose == -1) break;
      final secondOpen = s.indexOf('{', firstClose + 1);
      if (secondOpen == -1) break;
      final secondClose = _findMatchingBrace(s, secondOpen);
      if (secondClose == -1) break;
      final num = s.substring(firstOpen + 1, firstClose);
      final den = s.substring(secondOpen + 1, secondClose);
      s = '${s.substring(0, idx)}(($num)/($den))${s.substring(secondClose + 1)}';
    }

    // Converte chaves restantes {...} em (...)
    s = s.replaceAll('{', '(').replaceAll('}', ')');
    return s;
  }

  static int _findMatchingBrace(String s, int openIdx) {
    var depth = 0;
    for (var i = openIdx; i < s.length; i++) {
      if (s[i] == '{') depth++;
      if (s[i] == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  static List<_Token> _tokenize(String src) {
    src = _normalizeLatexToMath(src);
    final tokens = <_Token>[];
    var i = 0;
    final len = src.length;

    while (i < len) {
      final ch = src[i];
      if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
        i++;
        continue;
      }

      if (ch == 'π') {
        tokens.add(const _Token(_TokType.ident, 'pi'));
        i++;
        continue;
      }

      if ((ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) || ch == '.') {
        final start = i;
        while (i < len &&
            ((src.codeUnitAt(i) >= 48 && src.codeUnitAt(i) <= 57) ||
                src[i] == '.')) {
          i++;
        }
        if (i < len && (src[i] == 'e' || src[i] == 'E')) {
          final expPos = i;
          i++;
          if (i < len && (src[i] == '+' || src[i] == '-')) i++;
          final digitStart = i;
          while (i < len && src.codeUnitAt(i) >= 48 && src.codeUnitAt(i) <= 57) {
            i++;
          }
          if (i == digitStart) {
            i = expPos; // nao era notacao cientifica (ex: 2e)
          }
        }
        tokens.add(_Token(_TokType.number, src.substring(start, i)));
        continue;
      }

      if (_isIdentStart(ch)) {
        final start = i;
        while (i < len && _isIdentChar(src[i])) {
          i++;
        }
        final ident = src.substring(start, i);
        if (!_functions.contains(ident) &&
            ident != 'pi' &&
            ident != 'e' &&
            ident != 'tau' &&
            ident != 'theta' &&
            ident.length > 1 &&
            RegExp(r'^[a-zA-Z]+$').hasMatch(ident)) {
          for (var k = 0; k < ident.length; k++) {
            tokens.add(_Token(_TokType.ident, ident[k]));
          }
        } else {
          tokens.add(_Token(_TokType.ident, ident));
        }
        continue;
      }

      switch (ch) {
        case '+':
        case '-':
        case '*':
        case '/':
        case '^':
          tokens.add(_Token(_TokType.op, ch));
          i++;
          break;
        case '(':
          tokens.add(const _Token(_TokType.lparen, '('));
          i++;
          break;
        case ')':
          tokens.add(const _Token(_TokType.rparen, ')'));
          i++;
          break;
        case ',':
          tokens.add(const _Token(_TokType.comma, ','));
          i++;
          break;
        case '|':
          // Suporte simples a |expr| -> abs(expr) nao aninhado
          tokens.add(const _Token(_TokType.op, '|'));
          i++;
          break;
        default:
          throw FormatException('Caractere inesperado: $ch');
      }
    }

    tokens.add(const _Token(_TokType.eof, ''));
    return tokens;
  }

  static bool _isIdentStart(String ch) {
    final c = ch.codeUnitAt(0);
    return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95;
  }

  static bool _isIdentChar(String ch) {
    final c = ch.codeUnitAt(0);
    return _isIdentStart(ch) || (c >= 48 && c <= 57);
  }

  _Token get _peek => _tokens[_pos];
  _Token _advance() => _tokens[_pos++];

  _ExprNode _parseAddSub() {
    var node = _parseMulDiv();
    while (_peek.type == _TokType.op &&
        (_peek.text == '+' || _peek.text == '-')) {
      final op = _advance().text;
      final right = _parseMulDiv();
      node = _BinaryNode(op, node, right);
    }
    return node;
  }

  _ExprNode _parseMulDiv() {
    var node = _parseUnary();
    while (true) {
      if (_peek.type == _TokType.op &&
          (_peek.text == '*' || _peek.text == '/')) {
        final op = _advance().text;
        final right = _parseUnary();
        node = _BinaryNode(op, node, right);
      } else if (_peek.type == _TokType.ident ||
          _peek.type == _TokType.lparen ||
          _peek.type == _TokType.number) {
        // Multiplicacao implicita (ex: 2x, 3sin(x), (x+1)(x-1))
        final right = _parseUnary();
        node = _BinaryNode('*', node, right);
      } else {
        break;
      }
    }
    return node;
  }

  _ExprNode _parseUnary() {
    if (_peek.type == _TokType.op && (_peek.text == '+' || _peek.text == '-')) {
      final op = _advance().text;
      return _UnaryNode(op, _parseUnary());
    }
    return _parsePower();
  }

  _ExprNode _parsePower() {
    final base = _parsePrimary();
    if (_peek.type == _TokType.op && _peek.text == '^') {
      _advance();
      final exp = _parseUnary(); // Associativo a direita: 2^3^2 = 2^(3^2)
      return _BinaryNode('^', base, exp);
    }
    return base;
  }

  _ExprNode _parsePrimary() {
    final tok = _peek;

    if (tok.type == _TokType.number) {
      _advance();
      return _NumberNode(double.parse(tok.text));
    }

    if (tok.type == _TokType.ident) {
      _advance();
      final lower = tok.text.toLowerCase();
      if (_functions.contains(lower) && _peek.type == _TokType.lparen) {
        _advance(); // consome '('
        final args = <_ExprNode>[];
        if (_peek.type != _TokType.rparen) {
          args.add(_parseAddSub());
          while (_peek.type == _TokType.comma) {
            _advance();
            args.add(_parseAddSub());
          }
        }
        if (_peek.type != _TokType.rparen) {
          throw const FormatException('Parentese nao fechado');
        }
        _advance(); // consome ')'
        return _CallNode(lower, args);
      }
      return _VarNode(tok.text);
    }

    if (tok.type == _TokType.lparen) {
      _advance();
      final inner = _parseAddSub();
      if (_peek.type != _TokType.rparen) {
        throw const FormatException('Parentese nao fechado');
      }
      _advance();
      return inner;
    }

    if (tok.type == _TokType.op && tok.text == '|') {
      _advance();
      final inner = _parseAddSub();
      if (_peek.type != _TokType.op || _peek.text != '|') {
        throw const FormatException('Barra de modulo nao fechada');
      }
      _advance();
      return _CallNode('abs', [inner]);
    }

    throw FormatException('Token inesperado: ${tok.text}');
  }
}
