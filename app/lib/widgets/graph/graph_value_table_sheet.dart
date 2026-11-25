import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/graph_models.dart';
import '../../services/cas/graph_ffi_service.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_sleek_scrollbar.dart';
import '../svg_icon.dart';

/// Tabela compacta `(x, y)` com passo configurável e botão de cópia rápida.
class GraphValueTableSheet extends StatefulWidget {
  final GraphCardData data;
  final VoidCallback? onClose;
  final double initialStep;

  const GraphValueTableSheet({
    super.key,
    required this.data,
    this.onClose,
    this.initialStep = 1.0,
  });

  @override
  State<GraphValueTableSheet> createState() => _GraphValueTableSheetState();
}

class _GraphValueTableSheetState extends State<GraphValueTableSheet> {
  final ScrollController _scrollController = ScrollController();
  late double _step;
  bool _copied = false;
  Timer? _copiedTimer;

  static const List<({String label, double value})> _stepOptions = [
    (label: '0.25', value: 0.25),
    (label: '0.5', value: 0.5),
    (label: '1', value: 1.0),
    (label: '2', value: 2.0),
    (label: 'π/4', value: math.pi / 4.0),
  ];

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep > 0 ? widget.initialStep : 1.0;
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Map<String, double> _buildParamMap() {
    return {
      for (final s in widget.data.sliders) s.name: s.value,
    };
  }

  List<GraphSeries> _eligibleSeries() {
    return widget.data.series
        .where(
          (s) =>
              s.isVisible &&
              s.expression.trim().isNotEmpty &&
              (s.mode == GraphMode.explicit2d ||
                  s.mode == GraphMode.inequality2d),
        )
        .toList(growable: false);
  }

  List<double> _generateXValues() {
    final vp = widget.data.viewport2D;
    final minX = vp.xMin;
    final maxX = vp.xMax;
    if (maxX <= minX || _step <= 0) return const [];

    final start = (minX / _step).ceil() * _step;
    final values = <double>[];
    const int maxRows = 120;
    double x = start;
    while (x <= maxX + 1e-9 && values.length < maxRows) {
      values.add(x.abs() < 1e-10 ? 0.0 : x);
      x += _step;
    }
    return values;
  }

  List<List<double?>> _computeTableValues(
    List<GraphSeries> seriesList,
    List<double> xValues,
  ) {
    if (seriesList.isEmpty || xValues.isEmpty) return const [];
    final params = _buildParamMap();
    final vp = widget.data.viewport2D;

    final sampledBySeries = <GraphExplicit2DData>[];
    for (final s in seriesList) {
      try {
        final data = GraphFfiService.instance.evaluateExplicit2D(
          expression: s.expression,
          xMin: vp.xMin,
          xMax: vp.xMax,
          steps: math.max(200, xValues.length * 4),
          params: params,
        );
        sampledBySeries.add(data);
      } catch (_) {
        sampledBySeries.add(const GraphExplicit2DData(xs: [], ys: []));
      }
    }

    final rows = <List<double?>>[];
    for (final x in xValues) {
      final row = <double?>[];
      for (final data in sampledBySeries) {
        row.add(_interpolateY(data, x));
      }
      rows.add(row);
    }
    return rows;
  }

  double? _interpolateY(GraphExplicit2DData data, double targetX) {
    final len = math.min(data.xs.length, data.ys.length);
    if (len == 0) return null;
    double bestDist = double.infinity;
    double? bestY;
    for (int i = 0; i < len; i++) {
      final px = data.xs[i];
      final py = data.ys[i];
      if (!px.isFinite || py == null || !py.isFinite) continue;
      final d = (px - targetX).abs();
      if (d < bestDist) {
        bestDist = d;
        bestY = py;
      }
      if (i + 1 < len) {
        final nx = data.xs[i + 1];
        final ny = data.ys[i + 1];
        if (nx.isFinite &&
            ny != null &&
            ny.isFinite &&
            ((px <= targetX && nx >= targetX) ||
                (nx <= targetX && px >= targetX))) {
          final span = nx - px;
          if (span.abs() > 1e-12) {
            final t = (targetX - px) / span;
            return py + (ny - py) * t;
          }
        }
      }
    }
    return bestDist <= _step * 0.5 ? bestY : null;
  }

  String _formatNumber(double? value) {
    if (value == null || !value.isFinite) return '—';
    if (value.abs() < 1e-9) return '0';
    final rounded = value.toStringAsFixed(3);
    return rounded.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  Future<void> _copyTable(
    List<GraphSeries> seriesList,
    List<double> xValues,
    List<List<double?>> rows,
  ) async {
    final buffer = StringBuffer();
    buffer.write('x');
    for (int i = 0; i < seriesList.length; i++) {
      buffer.write('\tf${i + 1}(x) [${seriesList[i].expression}]');
    }
    buffer.writeln();
    for (int r = 0; r < xValues.length; r++) {
      buffer.write(_formatNumber(xValues[r]));
      for (int c = 0; c < seriesList.length; c++) {
        buffer.write('\t${_formatNumber(rows[r][c])}');
      }
      buffer.writeln();
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final isLight = MoscaroTokens.isLight;
        final seriesList = _eligibleSeries();
        final xValues = _generateXValues();
        final rows = _computeTableValues(seriesList, xValues);

        return SizedBox(
          width: 300,
          height: 320,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SvgIcon(name: 'table', size: 15, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tabela (x, y)',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: MoscaroTokens.textPrimary,
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: seriesList.isEmpty
                        ? null
                        : () => _copyTable(seriesList, xValues, rows),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _copied
                            ? accent.withValues(alpha: 0.18)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _copied ? accent : MoscaroTokens.borderSubtle,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SvgIcon(
                            name: _copied ? 'check' : 'copy',
                            size: 13,
                            color: _copied ? accent : MoscaroTokens.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _copied ? 'Copiado' : 'Copiar',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color:
                                  _copied ? accent : MoscaroTokens.textSecondary,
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
                          size: 14,
                          color: MoscaroTokens.iconInactive,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    'Passo:',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      color: MoscaroTokens.textMuted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: _stepOptions.map((opt) {
                        final selected = (_step - opt.value).abs() < 1e-6;
                        return InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => setState(() => _step = opt.value),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? accent.withValues(alpha: 0.18)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: selected
                                    ? accent
                                    : MoscaroTokens.borderSubtle,
                              ),
                            ),
                            child: Text(
                              opt.label,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: selected
                                    ? accent
                                    : MoscaroTokens.textSecondary,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: MoscaroTokens.borderSubtle),
              const SizedBox(height: 6),
              if (seriesList.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      'Adicione uma função 2D explícita y = f(x)\npara gerar a tabela de valores.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11.5,
                        color: MoscaroTokens.textMuted,
                      ),
                    ),
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 64,
                        child: Text(
                          'x',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: MoscaroTokens.textSecondary,
                          ),
                        ),
                      ),
                      for (int i = 0; i < seriesList.length; i++)
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: Color(seriesList[i].colorValue),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'f${i + 1}(x)',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: MoscaroTokens.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: MoscaroSleekScrollbar(
                    controller: _scrollController,
                    thickness: 3.5,
                    child: ListView.builder(
                      controller: _scrollController,
                      itemCount: xValues.length,
                      itemBuilder: (context, index) {
                        final isEven = index.isEven;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isEven
                                ? (isLight
                                    ? Colors.black.withValues(alpha: 0.03)
                                    : Colors.white.withValues(alpha: 0.03))
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 64,
                                child: Text(
                                  _formatNumber(xValues[index]),
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 11,
                                    color: MoscaroTokens.textPrimary,
                                  ),
                                ),
                              ),
                              for (int c = 0; c < seriesList.length; c++)
                                Expanded(
                                  child: Text(
                                    _formatNumber(rows[index][c]),
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'JetBrains Mono',
                                      fontSize: 11,
                                      color: MoscaroTokens.textSecondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        ).moscaroV2(
          borderRadius: 16.0,
          enableBlur: MoscaroTokens.enableModalsBlur,
          padding: const EdgeInsets.all(12),
        );
      },
    );
  }
}
