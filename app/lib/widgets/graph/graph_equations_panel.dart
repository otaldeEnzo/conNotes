import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../models/graph_models.dart';
import '../../models/cas_models.dart';
import '../../services/cas/cas_ffi_service.dart';
import '../../services/cas/graph_ffi_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';

/// Painel dinâmico ilimitado de equações, modos de plotagem, estilos e sliders animados.
class GraphEquationsPanel extends StatefulWidget {
  final GraphCardData data;
  final ValueChanged<GraphCardData> onChanged;
  final bool compact;
  final VoidCallback? onClose;

  const GraphEquationsPanel({
    super.key,
    required this.data,
    required this.onChanged,
    this.compact = false,
    this.onClose,
  });

  @override
  State<GraphEquationsPanel> createState() => _GraphEquationsPanelState();
}

class _GraphEquationsPanelState extends State<GraphEquationsPanel> {
  final ScrollController _scrollController = ScrollController();
  final Map<String, TextEditingController> _exprControllers = {};
  final Map<String, TextEditingController> _exprYControllers = {};
  final Map<String, TextEditingController> _exprZControllers = {};
  Timer? _animationTimer;
  final Map<String, int> _animDirections = {};

  static const List<Color> _seriesColors = [
    Color(0xFF00E1FF),
    Color(0xFFA855F7),
    Color(0xFF10B981),
    Color(0xFFFF007A),
    Color(0xFFF59E0B),
    Color(0xFF3B82F6),
    Color(0xFFEF4444),
  ];

  @override
  void initState() {
    super.initState();
    _syncControllers();
    for (var i = 0; i < widget.data.series.length; i++) {
      _resolveSymbolicIfNeeded(i, widget.data.series[i]);
    }
    final initialSliders = _reconcileSliders(widget.data.series);
    if (initialSliders.length != widget.data.sliders.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onChanged(widget.data.copyWith(sliders: initialSliders));
      });
    }
    _syncAnimationLoop();
  }

  @override
  void didUpdateWidget(GraphEquationsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncControllers();
    _syncAnimationLoop();
  }

  @override
  void dispose() {
    _animationTimer?.cancel();
    _scrollController.dispose();
    for (final c in _exprControllers.values) {
      c.dispose();
    }
    for (final c in _exprYControllers.values) {
      c.dispose();
    }
    for (final c in _exprZControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncControllers() {
    final activeIds = widget.data.series.map((s) => s.id).toSet();
    _exprControllers.removeWhere((id, ctrl) {
      if (!activeIds.contains(id)) {
        ctrl.dispose();
        return true;
      }
      return false;
    });
    _exprYControllers.removeWhere((id, ctrl) {
      if (!activeIds.contains(id)) {
        ctrl.dispose();
        return true;
      }
      return false;
    });
    _exprZControllers.removeWhere((id, ctrl) {
      if (!activeIds.contains(id)) {
        ctrl.dispose();
        return true;
      }
      return false;
    });

    for (final s in widget.data.series) {
      final c1 = _exprControllers.putIfAbsent(
        s.id,
        () => TextEditingController(text: s.expression),
      );
      if (c1.text != s.expression) c1.text = s.expression;

      final c2 = _exprYControllers.putIfAbsent(
        s.id,
        () => TextEditingController(text: s.expressionY ?? ''),
      );
      if (c2.text != (s.expressionY ?? '')) c2.text = s.expressionY ?? '';

      final c3 = _exprZControllers.putIfAbsent(
        s.id,
        () => TextEditingController(text: s.expressionZ ?? ''),
      );
      if (c3.text != (s.expressionZ ?? '')) c3.text = s.expressionZ ?? '';
    }
  }

  void _syncAnimationLoop() {
    final hasAnimating = widget.data.sliders.any((s) => s.isAnimating);
    if (hasAnimating && _animationTimer == null) {
      _animationTimer = Timer.periodic(
        const Duration(milliseconds: 33),
        (_) => _tickAnimations(),
      );
    } else if (!hasAnimating && _animationTimer != null) {
      _animationTimer?.cancel();
      _animationTimer = null;
    }
  }

  void _tickAnimations() {
    if (!mounted) return;
    bool changed = false;
    final updatedSliders = widget.data.sliders.map((slider) {
      if (!slider.isAnimating) return slider;
      changed = true;
      final dir = _animDirections.putIfAbsent(slider.name, () => 1);
      final delta = (slider.max - slider.min) * 0.012 * dir;
      double nextVal = slider.value + delta;
      if (nextVal >= slider.max) {
        nextVal = slider.max;
        _animDirections[slider.name] = -1;
      } else if (nextVal <= slider.min) {
        nextVal = slider.min;
        _animDirections[slider.name] = 1;
      }
      return slider.copyWith(value: nextVal);
    }).toList();

    if (changed) {
      widget.onChanged(widget.data.copyWith(sliders: updatedSliders));
    }
  }

  bool _needsSymbolicCasResolution(String expr) {
    final trimmed = expr.trim();
    if (trimmed.isEmpty) return false;
    final hasIndefiniteInt =
        trimmed.contains(r'\int') && !trimmed.contains(r'\int_');
    final hasDerivative = trimmed.contains(r'\frac{d}{d') ||
        trimmed.contains(r'\frac{\partial}{\partial');
    return hasIndefiniteInt || hasDerivative;
  }

  Future<void> _resolveSymbolicIfNeeded(int index, GraphSeries series) async {
    if (!_needsSymbolicCasResolution(series.expression)) {
      if (series.resolvedExpression != null) {
        final next = List<GraphSeries>.from(widget.data.series);
        if (index < next.length && next[index].id == series.id) {
          next[index] = next[index].copyWith(clearResolvedExpression: true);
          widget.onChanged(widget.data.copyWith(series: next));
        }
      }
      return;
    }
    try {
      final res = CasFfiService.instance.solve(
        expression: series.expression,
        operation: CasOperation.auto,
      );
      if (!mounted || !res.success || res.resultLatex.trim().isEmpty) return;
      final next = List<GraphSeries>.from(widget.data.series);
      if (index < next.length &&
          next[index].id == series.id &&
          next[index].expression == series.expression) {
        next[index] = next[index].copyWith(
          resolvedExpression: res.resultLatex.trim(),
        );
        widget.onChanged(widget.data.copyWith(series: next));
      }
    } catch (_) {}
  }

  List<GraphParameterSlider> _reconcileSliders(List<GraphSeries> seriesList) {
    List<String> discovered = const [];
    try {
      discovered = GraphFfiService.instance.extractFreeParameters(seriesList);
    } catch (_) {
      discovered = const [];
    }

    final existingByName = {
      for (final sl in widget.data.sliders) sl.name: sl,
    };

    final nextSliders = <GraphParameterSlider>[];
    for (final name in discovered) {
      if (existingByName.containsKey(name)) {
        nextSliders.add(existingByName[name]!);
      } else {
        nextSliders.add(
          GraphParameterSlider(
            name: name,
            value: 1.0,
            min: -5.0,
            max: 5.0,
            step: 0.1,
          ),
        );
      }
    }
    return nextSliders;
  }

  Future<void> _showModeMenu(
    BuildContext anchorContext,
    int index,
    GraphSeries series,
    GraphMode effectiveMode,
    List<GraphMode> availableModes,
    Color accent,
  ) async {
    final box = anchorContext.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final pos = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.sizeOf(anchorContext);
    final left = pos.dx.clamp(12.0, math.max(12.0, screen.width - 190.0)).toDouble();
    final top = (pos.dy + box.size.height + 4).clamp(
      12.0,
      math.max(12.0, screen.height - (availableModes.length * 34.0 + 24.0)),
    ).toDouble();

    final selected = await showGeneralDialog<GraphMode>(
      context: anchorContext,
      barrierDismissible: true,
      barrierLabel: 'Fechar menu de modo',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (ctx, _, __) {
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: Material(
                type: MaterialType.transparency,
                child: SizedBox(
                  width: 176,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: availableModes.map((m) {
                      final isActive = m == effectiveMode;
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => Navigator.of(ctx).pop(m),
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: isActive
                                ? accent.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isActive ? accent : Colors.transparent,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _modeLabel(m),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11.5,
                                    fontWeight: isActive
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isActive
                                        ? accent
                                        : MoscaroTokens.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ).moscaroV2(
                    borderRadius: 14,
                    borderColor: MoscaroTokens.isLight
                        ? MoscaroTokens.borderSubtle
                        : accent.withValues(alpha: 0.45),
                    padding: const EdgeInsets.all(5),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (selected != null && mounted) {
      _updateSeries(index, series.copyWith(mode: selected));
    }
  }

  void _updateSeries(int index, GraphSeries updated) {
    final nextList = List<GraphSeries>.from(widget.data.series);
    nextList[index] = updated;
    final nextSliders = _reconcileSliders(nextList);
    widget.onChanged(
      widget.data.copyWith(series: nextList, sliders: nextSliders),
    );
  }

  void _addEquation() {
    final nextColor =
        _seriesColors[widget.data.series.length % _seriesColors.length];
    final newSeries = GraphSeries(
      id: 'series_${DateTime.now().microsecondsSinceEpoch}',
      expression: widget.data.is3D ? 'sin(x) * cos(y)' : 'x^2',
      mode: widget.data.is3D ? GraphMode.surface3d : GraphMode.explicit2d,
      colorValue: nextColor.toARGB32(),
    );
    final nextList = [...widget.data.series, newSeries];
    widget.onChanged(
      widget.data.copyWith(
        series: nextList,
        sliders: _reconcileSliders(nextList),
      ),
    );
  }

  void _removeSeries(int index) {
    final nextList = List<GraphSeries>.from(widget.data.series)..removeAt(index);
    widget.onChanged(
      widget.data.copyWith(
        series: nextList,
        sliders: _reconcileSliders(nextList),
      ),
    );
  }

  void _cycleColor(int index, GraphSeries s) {
    final currentIdx = _seriesColors.indexWhere(
      (c) => c.toARGB32() == s.colorValue,
    );
    final nextColor =
        _seriesColors[(currentIdx + 1) % _seriesColors.length];
    _updateSeries(index, s.copyWith(colorValue: nextColor.toARGB32()));
  }

  void _cycleLineStyle(int index, GraphSeries s) {
    final styles = GraphLineStyle.values;
    final nextStyle = styles[(styles.indexOf(s.lineStyle) + 1) % styles.length];
    _updateSeries(index, s.copyWith(lineStyle: nextStyle));
  }

  List<GraphMode> _modesForDimension() {
    if (widget.data.is3D) {
      return const [
        GraphMode.surface3d,
        GraphMode.parametric3d,
        GraphMode.vectorField3d,
      ];
    }
    return const [
      GraphMode.explicit2d,
      GraphMode.parametric2d,
      GraphMode.polar2d,
      GraphMode.implicit2d,
      GraphMode.inequality2d,
      GraphMode.vectorField2d,
      GraphMode.pointTable2d,
    ];
  }

  String _modeLabel(GraphMode mode) {
    switch (mode) {
      case GraphMode.explicit2d:
        return 'y = f(x)';
      case GraphMode.parametric2d:
        return 'Paramétrica';
      case GraphMode.polar2d:
        return 'Polar';
      case GraphMode.implicit2d:
        return 'Implícita';
      case GraphMode.inequality2d:
        return 'Desigualdade';
      case GraphMode.vectorField2d:
        return 'Campo Vetorial';
      case GraphMode.surface3d:
        return 'z = f(x,y)';
      case GraphMode.parametric3d:
        return 'Paramétrica 3D';
      case GraphMode.vectorField3d:
        return 'Campo 3D';
      case GraphMode.pointTable2d:
        return 'Pontos';
    }
  }

  static const List<String> _fnNames = ['f', 'g', 'h', 'k', 'p', 'q', 'u', 'v'];

  String _functionNameForIndex(int index) {
    if (index < _fnNames.length) return _fnNames[index];
    return 'f${index + 1}';
  }

  String _primaryPrefix(GraphMode mode, [int index = 0]) {
    final fn = _functionNameForIndex(index);
    switch (mode) {
      case GraphMode.explicit2d:
        return '$fn(x) =';
      case GraphMode.parametric2d:
      case GraphMode.parametric3d:
        return 'x(t) =';
      case GraphMode.polar2d:
        return 'r(θ) =';
      case GraphMode.implicit2d:
        return '0 =';
      case GraphMode.inequality2d:
        return '$fn(x)';
      case GraphMode.vectorField2d:
      case GraphMode.vectorField3d:
        return 'Vx =';
      case GraphMode.surface3d:
        return '$fn(x,y) =';
      case GraphMode.pointTable2d:
        return 'pts:';
    }
  }

  String _lineStyleLabel(GraphLineStyle style) {
    switch (style) {
      case GraphLineStyle.solid:
        return 'Sólida';
      case GraphLineStyle.dashed:
        return 'Tracejada';
      case GraphLineStyle.dotted:
        return 'Pontilhada';
    }
  }

  bool _needsYExpression(GraphMode mode) =>
      mode == GraphMode.parametric2d ||
      mode == GraphMode.vectorField2d ||
      mode == GraphMode.parametric3d ||
      mode == GraphMode.vectorField3d;

  bool _needsZExpression(GraphMode mode) =>
      mode == GraphMode.parametric3d || mode == GraphMode.vectorField3d;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final isLight = MoscaroTokens.isLight;
        final availableModes = _modesForDimension();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                widget.compact ? 8 : 10,
                widget.compact ? 6 : 8,
                widget.compact ? 8 : 10,
                6,
              ),
              child: Row(
                children: [
                  SvgIcon(name: 'cas_math', size: 14, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Equações (${widget.data.series.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: MoscaroTokens.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: _addEquation,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SvgIcon(name: 'plus', size: 12, color: accent),
                          const SizedBox(width: 4),
                          Text(
                            widget.compact ? 'Adicionar' : 'Adicionar equação',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.onClose != null) ...[
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: widget.onClose,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: SvgIcon(
                          name: 'close',
                          size: 13,
                          color: MoscaroTokens.iconInactive,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: MoscaroTokens.borderSubtle),
            Expanded(
              child: MoscaroSleekScrollbar(
                controller: _scrollController,
                thickness: 3.5,
                child: ListView(
                  controller: _scrollController,
                  padding: EdgeInsets.all(widget.compact ? 6 : 8),
                  children: [
                    for (int i = 0; i < widget.data.series.length; i++)
                      _buildSeriesCard(
                        index: i,
                        series: widget.data.series[i],
                        availableModes: availableModes,
                        accent: accent,
                        isLight: isLight,
                      ),
                    if (widget.data.sliders.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            SvgIcon(name: 'activity', size: 13, color: accent),
                            const SizedBox(width: 6),
                            Text(
                              'Parâmetros Livres',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: MoscaroTokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      for (int i = 0; i < widget.data.sliders.length; i++)
                        _buildSliderTile(
                          index: i,
                          slider: widget.data.sliders[i],
                          accent: accent,
                          isLight: isLight,
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSeriesCard({
    required int index,
    required GraphSeries series,
    required List<GraphMode> availableModes,
    required Color accent,
    required bool isLight,
  }) {
    final seriesColor = Color(series.colorValue);
    final effectiveMode = availableModes.contains(series.mode)
        ? series.mode
        : availableModes.first;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isLight
            ? Colors.black.withValues(alpha: 0.03)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: series.isVisible
              ? seriesColor.withValues(alpha: 0.35)
              : MoscaroTokens.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Tooltip(
                message: 'Alternar cor da série',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _cycleColor(index, series),
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: seriesColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.7),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Builder(
                  builder: (btnCtx) => InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showModeMenu(
                      btnCtx,
                      index,
                      series,
                      effectiveMode,
                      availableModes,
                      accent,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              _modeLabel(effectiveMode),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: MoscaroTokens.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          SvgIcon(
                            name: 'chevron_down',
                            size: 12,
                            color: MoscaroTokens.iconInactive,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: 'Estilo: ${_lineStyleLabel(series.lineStyle)}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _cycleLineStyle(index, series),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: SvgIcon(
                      name: 'stroke_weight',
                      size: 13,
                      color: series.lineStyle == GraphLineStyle.solid
                          ? MoscaroTokens.iconInactive
                          : accent,
                    ),
                  ),
                ),
              ),
              if (effectiveMode == GraphMode.explicit2d)
                Tooltip(
                  message: "Exibir derivada f'(x)",
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _updateSeries(
                      index,
                      series.copyWith(showDerivative: !series.showDerivative),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: series.showDerivative
                            ? accent.withValues(alpha: 0.18)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        "f'",
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: series.showDerivative
                              ? accent
                              : MoscaroTokens.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              Tooltip(
                message: series.isVisible ? 'Ocultar curva' : 'Mostrar curva',
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _updateSeries(
                    index,
                    series.copyWith(isVisible: !series.isVisible),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: SvgIcon(
                      name: series.isVisible ? 'check' : 'minus',
                      size: 13,
                      color: series.isVisible
                          ? accent
                          : MoscaroTokens.textMuted,
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: 'Remover equação',
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _removeSeries(index),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: SvgIcon(
                      name: 'trash',
                      size: 13,
                      color: MoscaroTokens.iconInactive,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (effectiveMode != GraphMode.explicit2d &&
                  effectiveMode != GraphMode.inequality2d &&
                  effectiveMode != GraphMode.implicit2d) ...[
                Text(
                  _primaryPrefix(effectiveMode),
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: seriesColor,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: _buildExprInput(
                  controller: _exprControllers[series.id]!,
                  hint: effectiveMode == GraphMode.pointTable2d
                      ? '(0,0), (1,2), (2,5)'
                      : 'sin(x), x^2 > 1, \\int x dx...',
                  onChanged: (val) {
                    final updated = series.copyWith(expression: val);
                    _updateSeries(index, updated);
                    _resolveSymbolicIfNeeded(index, updated);
                  },
                ),
              ),
            ],
          ),
          if (series.resolvedExpression != null &&
              series.resolvedExpression!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(
                children: [
                  Text(
                    '= ',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Math.tex(
                        series.resolvedExpression!,
                        textStyle: TextStyle(
                          fontSize: 12,
                          color: MoscaroTokens.textSecondary,
                        ),
                        onErrorFallback: (_) => Text(
                          series.resolvedExpression!,
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 11,
                            color: MoscaroTokens.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_needsYExpression(effectiveMode)) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Text(
                  effectiveMode == GraphMode.vectorField2d ||
                          effectiveMode == GraphMode.vectorField3d
                      ? 'Vy ='
                      : 'y(t) =',
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: seriesColor,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildExprInput(
                    controller: _exprYControllers[series.id]!,
                    hint: 'cos(t)',
                    onChanged: (val) =>
                        _updateSeries(index, series.copyWith(expressionY: val)),
                  ),
                ),
              ],
            ),
          ],
          if (_needsZExpression(effectiveMode)) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Text(
                  effectiveMode == GraphMode.vectorField3d ? 'Vz =' : 'z(t) =',
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: seriesColor,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildExprInput(
                    controller: _exprZControllers[series.id]!,
                    hint: 't / 2',
                    onChanged: (val) =>
                        _updateSeries(index, series.copyWith(expressionZ: val)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInequalityOpButton(
    int index,
    GraphSeries series,
    Color accent,
  ) {
    const ops = ['<=', '>=', '<', '>'];
    final current = (series.inequalityOp != null && ops.contains(series.inequalityOp))
        ? series.inequalityOp!
        : '<=';
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () {
        final next = ops[(ops.indexOf(current) + 1) % ops.length];
        _updateSeries(index, series.copyWith(inequalityOp: next));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: accent.withValues(alpha: 0.4)),
        ),
        child: Text(
          current,
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: accent,
          ),
        ),
      ),
    );
  }

  Widget _buildExprInput({
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
  }) {
    return _LatexExprInput(
      controller: controller,
      hint: hint,
      onChanged: onChanged,
    );
  }

  Future<void> _showSliderRangeDialog(
    int index,
    GraphParameterSlider slider,
    Color accent,
  ) async {
    final minCtrl = TextEditingController(text: slider.min.toString());
    final maxCtrl = TextEditingController(text: slider.max.toString());
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Intervalo do parâmetro',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (ctx, _, __) {
        return Center(
          child: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: 240,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Intervalo de ${slider.name}',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: MoscaroTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: minCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 12,
                            color: MoscaroTokens.textPrimary,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Mín',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: maxCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 12,
                            color: MoscaroTokens.textPrimary,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Máx',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(
                          'Cancelar',
                          style: TextStyle(color: MoscaroTokens.textSecondary),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          final newMin = double.tryParse(minCtrl.text.trim());
                          final newMax = double.tryParse(maxCtrl.text.trim());
                          if (newMin != null &&
                              newMax != null &&
                              newMax > newMin) {
                            final next = List<GraphParameterSlider>.from(
                              widget.data.sliders,
                            );
                            next[index] = slider.copyWith(
                              min: newMin,
                              max: newMax,
                              value: slider.value.clamp(newMin, newMax),
                            );
                            widget.onChanged(
                              widget.data.copyWith(sliders: next),
                            );
                          }
                          Navigator.of(ctx).pop();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            'Aplicar',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ).moscaroV2(
                borderRadius: 14,
                borderColor: accent.withValues(alpha: 0.4),
                padding: const EdgeInsets.all(14),
              ),
            ),
          ),
        );
      },
    );
    minCtrl.dispose();
    maxCtrl.dispose();
  }

  Widget _buildSliderTile({
    required int index,
    required GraphParameterSlider slider,
    required Color accent,
    required bool isLight,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: isLight
            ? Colors.black.withValues(alpha: 0.03)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: slider.isAnimating
              ? accent.withValues(alpha: 0.5)
              : MoscaroTokens.borderSubtle,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () {
                  final next = List<GraphParameterSlider>.from(
                    widget.data.sliders,
                  );
                  next[index] = slider.copyWith(
                    isAnimating: !slider.isAnimating,
                  );
                  widget.onChanged(widget.data.copyWith(sliders: next));
                },
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: slider.isAnimating
                        ? accent.withValues(alpha: 0.2)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: slider.isAnimating
                          ? accent
                          : MoscaroTokens.borderSubtle,
                    ),
                  ),
                  child: SvgIcon(
                    name: slider.isAnimating ? 'minus' : 'chevron_right',
                    size: 12,
                    color: slider.isAnimating
                        ? accent
                        : MoscaroTokens.iconInactive,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${slider.name} = ${slider.value.toStringAsFixed(2)}',
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: MoscaroTokens.textPrimary,
                ),
              ),
              const Spacer(),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => _showSliderRangeDialog(index, slider, accent),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(
                    '[${slider.min.toStringAsFixed(1)}, ${slider.max.toStringAsFixed(1)}]',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10,
                      color: accent.withValues(alpha: 0.85),
                      decoration: TextDecoration.underline,
                      decorationColor: accent.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              activeTrackColor: accent,
              inactiveTrackColor: MoscaroTokens.borderSubtle,
              thumbColor: accent,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: slider.value.clamp(slider.min, slider.max),
              min: slider.min,
              max: slider.max,
              onChanged: (val) {
                final next = List<GraphParameterSlider>.from(
                  widget.data.sliders,
                );
                next[index] = slider.copyWith(value: val);
                widget.onChanged(widget.data.copyWith(sliders: next));
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LatexExprInput extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  const _LatexExprInput({
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  @override
  State<_LatexExprInput> createState() => _LatexExprInputState();
}

class _LatexExprInputState extends State<_LatexExprInput> {
  final FocusNode _focusNode = FocusNode();
  bool _isEditing = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  void _handleFocusChange() {
    if (!mounted) return;
    if (_isEditing != _focusNode.hasFocus) {
      setState(() => _isEditing = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text.trim();
    if (_isEditing || text.isEmpty) {
      return TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        autofocus: _isEditing,
        onChanged: widget.onChanged,
        onSubmitted: (_) => _focusNode.unfocus(),
        style: TextStyle(
          fontFamily: 'JetBrains Mono',
          fontSize: 12,
          color: MoscaroTokens.textPrimary,
        ),
        decoration: InputDecoration(
          isDense: true,
          hintText: widget.hint,
          hintStyle: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 11.5,
            color: MoscaroTokens.textMuted,
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          filled: true,
          fillColor: MoscaroTokens.isLight
              ? Colors.white.withValues(alpha: 0.55)
              : Colors.black.withValues(alpha: 0.25),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: MoscaroTokens.borderSubtle),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: MoscaroTokens.borderSubtle),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
              color: MoscaroThemeController.instance.currentTheme.accentPrimary,
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() => _isEditing = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusNode.requestFocus();
        });
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: MoscaroTokens.isLight
              ? Colors.white.withValues(alpha: 0.55)
              : Colors.black.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: MoscaroTokens.borderSubtle),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Math.tex(
            text,
            textStyle: TextStyle(
              fontSize: 13,
              color: MoscaroTokens.textPrimary,
            ),
            onErrorFallback: (_) => Text(
              text,
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 12,
                color: MoscaroTokens.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
