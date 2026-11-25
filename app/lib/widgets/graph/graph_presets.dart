import 'dart:math' as math;
import '../../models/graph_models.dart';

/// Definição de um preset STEM pronto para o Plotador de Gráficos 2D/3D.
class GraphPreset {
  final String id;
  final String name;
  final String category;
  final String formulaPreview;
  final String iconName;
  final bool is3D;
  final GraphCardData Function() buildData;

  const GraphPreset({
    required this.id,
    required this.name,
    required this.category,
    required this.formulaPreview,
    required this.iconName,
    required this.is3D,
    required this.buildData,
  });
}

/// Catálogo oficial de presets STEM 2D e 3D do conNotes.
class GraphPresets {
  GraphPresets._();

  static final List<GraphPreset> all = [
    GraphPreset(
      id: 'sinc',
      name: 'Função Sinc',
      category: 'Análise',
      formulaPreview: 'sin(x) / x',
      iconName: 'activity',
      is3D: false,
      buildData: () => GraphCardData(
        is3D: false,
        series: [
          GraphSeries(
            id: 'preset_sinc',
            expression: 'sin(x)/x',
            mode: GraphMode.explicit2d,
            colorValue: 0xFF00E1FF,
          ),
        ],
        sliders: const [],
        viewport2D: const GraphViewport2D(
          xMin: -12.0,
          xMax: 12.0,
          yMin: -0.5,
          yMax: 1.4,
          usePiScale: true,
        ),
        camera3D: const GraphCamera3D(),
      ),
    ),
    GraphPreset(
      id: 'gaussian',
      name: 'Gaussiana',
      category: 'Estatística',
      formulaPreview: 'exp(-x^2 / (2 * a^2))',
      iconName: 'activity',
      is3D: false,
      buildData: () => GraphCardData(
        is3D: false,
        series: [
          GraphSeries(
            id: 'preset_gaussian',
            expression: 'exp(-x^2 / (2 * a^2))',
            mode: GraphMode.explicit2d,
            colorValue: 0xFFA855F7,
          ),
        ],
        sliders: const [
          GraphParameterSlider(
            name: 'a',
            value: 1.0,
            min: 0.2,
            max: 3.0,
            step: 0.1,
          ),
        ],
        viewport2D: const GraphViewport2D(
          xMin: -6.0,
          xMax: 6.0,
          yMin: -0.3,
          yMax: 1.4,
        ),
        camera3D: const GraphCamera3D(),
      ),
    ),
    GraphPreset(
      id: 'lissajous',
      name: 'Curva de Lissajous',
      category: 'Paramétrica',
      formulaPreview: '(sin(3*t + a), sin(2*t))',
      iconName: 'atom',
      is3D: false,
      buildData: () => GraphCardData(
        is3D: false,
        series: [
          GraphSeries(
            id: 'preset_lissajous',
            expression: 'sin(3*t + a)',
            expressionY: 'sin(2*t)',
            mode: GraphMode.parametric2d,
            colorValue: 0xFF10B981,
            domainMin: 0.0,
            domainMax: 2.0 * math.pi,
          ),
        ],
        sliders: const [
          GraphParameterSlider(
            name: 'a',
            value: 0.5,
            min: 0.0,
            max: 6.28,
            step: 0.05,
          ),
        ],
        viewport2D: const GraphViewport2D(
          xMin: -1.6,
          xMax: 1.6,
          yMin: -1.6,
          yMax: 1.6,
        ),
        camera3D: const GraphCamera3D(),
      ),
    ),
    GraphPreset(
      id: 'polar_rose',
      name: 'Rosa Polar',
      category: 'Polar',
      formulaPreview: 'r(θ) = cos(k * θ)',
      iconName: 'target',
      is3D: false,
      buildData: () => GraphCardData(
        is3D: false,
        series: [
          GraphSeries(
            id: 'preset_polar_rose',
            expression: 'cos(k * t)',
            mode: GraphMode.polar2d,
            colorValue: 0xFFFF007A,
            domainMin: 0.0,
            domainMax: 2.0 * math.pi,
          ),
        ],
        sliders: const [
          GraphParameterSlider(
            name: 'k',
            value: 4.0,
            min: 1.0,
            max: 8.0,
            step: 1.0,
          ),
        ],
        viewport2D: const GraphViewport2D(
          xMin: -1.6,
          xMax: 1.6,
          yMin: -1.6,
          yMax: 1.6,
        ),
        camera3D: const GraphCamera3D(),
      ),
    ),
    GraphPreset(
      id: 'rotational_field',
      name: 'Campo Rotacional',
      category: 'Cálculo Vetorial',
      formulaPreview: 'F(x, y) = (-y, x)',
      iconName: 'move',
      is3D: false,
      buildData: () => GraphCardData(
        is3D: false,
        series: [
          GraphSeries(
            id: 'preset_rot_field',
            expression: '-y',
            expressionY: 'x',
            mode: GraphMode.vectorField2d,
            colorValue: 0xFFF59E0B,
          ),
        ],
        sliders: const [],
        viewport2D: const GraphViewport2D(
          xMin: -5.0,
          xMax: 5.0,
          yMin: -5.0,
          yMax: 5.0,
        ),
        camera3D: const GraphCamera3D(),
      ),
    ),
    GraphPreset(
      id: 'saddle_3d',
      name: 'Sela Hiperbólica',
      category: 'Superfície 3D',
      formulaPreview: 'z = x^2 - y^2',
      iconName: 'cube',
      is3D: true,
      buildData: () => GraphCardData(
        is3D: true,
        series: [
          GraphSeries(
            id: 'preset_saddle',
            expression: 'x^2 - y^2',
            mode: GraphMode.surface3d,
            colorValue: 0xFF00E1FF,
          ),
        ],
        sliders: const [],
        viewport2D: const GraphViewport2D(),
        camera3D: const GraphCamera3D(
          yaw: 0.65,
          pitch: 0.48,
          zoom: 1.0,
          xMin: -3.0,
          xMax: 3.0,
          yMin: -3.0,
          yMax: 3.0,
        ),
      ),
    ),
    GraphPreset(
      id: 'wave_3d',
      name: 'Onda Radial 3D',
      category: 'Superfície 3D',
      formulaPreview: 'sin(sqrt(x^2+y^2)) / sqrt(x^2+y^2)',
      iconName: 'globe',
      is3D: true,
      buildData: () => GraphCardData(
        is3D: true,
        series: [
          GraphSeries(
            id: 'preset_wave_3d',
            expression: 'sin(sqrt(x^2 + y^2)) / sqrt(x^2 + y^2)',
            mode: GraphMode.surface3d,
            colorValue: 0xFFA855F7,
          ),
        ],
        sliders: const [],
        viewport2D: const GraphViewport2D(),
        camera3D: const GraphCamera3D(
          yaw: 0.72,
          pitch: 0.55,
          zoom: 1.05,
          xMin: -8.0,
          xMax: 8.0,
          yMin: -8.0,
          yMax: 8.0,
        ),
      ),
    ),
  ];

  static List<GraphPreset> get presets2D =>
      all.where((p) => !p.is3D).toList(growable: false);

  static List<GraphPreset> get presets3D =>
      all.where((p) => p.is3D).toList(growable: false);
}
