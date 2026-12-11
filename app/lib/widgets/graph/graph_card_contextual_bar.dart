import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/bar_orientation.dart';
import '../../models/graph_models.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../theme/moscaro_glass_preset.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../canvas_contextual_bar_shell.dart';
import '../sub_bar_glass_shell.dart';
import '../svg_icon.dart';
import '../toolbar_recessed_group.dart';

enum _GraphSubBarTab { none, sliders, view }

/// Barra contextual flutuante + sub-barra do Card de Gráfico 2D/3D (Moscaro v2).
class GraphCardContextualBar extends StatefulWidget {
  final GraphCardData data;
  final ValueChanged<GraphCardData> onChanged;
  final VoidCallback? onResetCamera;
  final VoidCallback? onOpenTable;
  final VoidCallback? onOpenPresets;
  final VoidCallback? onExportPng;
  final VoidCallback? onDelete;

  // Propriedades encaminhadas ao CanvasContextualBarShell
  final String? categoryKey;
  final Axis direction;
  final BarOrientation? orientation;
  final bool isDetached;
  final bool isEvadingStroke;
  final bool openPopoversUpward;
  final bool openPopoversLeftward;
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;
  final void Function([Offset? gripCenter])? onToggleAxis;
  final void Function(bool clockwise, [Offset? gripCenter])? onRotate;
  final VoidCallback? onReattach;
  final VoidCallback? onDetach;
  final VoidCallback? onReset;
  final Offset? screenOffset;

  const GraphCardContextualBar({
    super.key,
    required this.data,
    required this.onChanged,
    this.onResetCamera,
    this.onOpenTable,
    this.onOpenPresets,
    this.onExportPng,
    this.onDelete,
    this.categoryKey = 'graph_card',
    this.direction = Axis.horizontal,
    this.orientation,
    this.isDetached = false,
    this.isEvadingStroke = false,
    this.openPopoversUpward = false,
    this.openPopoversLeftward = false,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onToggleAxis,
    this.onRotate,
    this.onReattach,
    this.onDetach,
    this.onReset,
    this.screenOffset,
  });

  @override
  State<GraphCardContextualBar> createState() => _GraphCardContextualBarState();
}

class _GraphCardContextualBarState extends State<GraphCardContextualBar> {
  _GraphSubBarTab _activeTab = _GraphSubBarTab.none;
  Timer? _sliderTimer;
  final Map<String, int> _animDir = {};

  @override
  void initState() {
    super.initState();
    _syncSliderLoop();
  }

  @override
  void didUpdateWidget(GraphCardContextualBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSliderLoop();
  }

  @override
  void dispose() {
    _sliderTimer?.cancel();
    super.dispose();
  }

  void _syncSliderLoop() {
    final animating = widget.data.sliders.any((s) => s.isAnimating);
    if (animating && _sliderTimer == null) {
      _sliderTimer = Timer.periodic(
        const Duration(milliseconds: 33),
        (_) => _stepAnimatingSliders(),
      );
    } else if (!animating && _sliderTimer != null) {
      _sliderTimer?.cancel();
      _sliderTimer = null;
    }
  }

  void _stepAnimatingSliders() {
    if (!mounted) return;
    bool changed = false;
    final next = widget.data.sliders.map((sl) {
      if (!sl.isAnimating) return sl;
      changed = true;
      final dir = _animDir.putIfAbsent(sl.name, () => 1);
      final delta = (sl.max - sl.min) * 0.012 * dir;
      double val = sl.value + delta;
      if (val >= sl.max) {
        val = sl.max;
        _animDir[sl.name] = -1;
      } else if (val <= sl.min) {
        val = sl.min;
        _animDir[sl.name] = 1;
      }
      return sl.copyWith(value: val);
    }).toList();
    if (changed) {
      widget.onChanged(widget.data.copyWith(sliders: next));
    }
  }

  void _toggleTab(_GraphSubBarTab tab) {
    setState(() {
      _activeTab = _activeTab == tab ? _GraphSubBarTab.none : tab;
    });
  }

  void _toggleDimension() {
    final nextIs3D = !widget.data.is3D;
    final updatedSeries = widget.data.series.map((s) {
      if (nextIs3D &&
          s.mode != GraphMode.surface3d &&
          s.mode != GraphMode.parametric3d &&
          s.mode != GraphMode.vectorField3d) {
        return s.copyWith(mode: GraphMode.surface3d);
      } else if (!nextIs3D &&
          (s.mode == GraphMode.surface3d ||
              s.mode == GraphMode.parametric3d ||
              s.mode == GraphMode.vectorField3d)) {
        return s.copyWith(mode: GraphMode.explicit2d);
      }
      return s;
    }).toList();
    widget.onChanged(
      widget.data.copyWith(is3D: nextIs3D, series: updatedSeries),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MoscaroThemeController.instance,
      builder: (context, _) {
        final theme = MoscaroThemeController.instance.currentTheme;
        final accent = theme.accentPrimary;
        final isHorizontal =
            (widget.orientation?.axis ?? widget.direction) == Axis.horizontal;

        return CanvasContextualBarShell(
          categoryKey: widget.categoryKey,
          direction: widget.direction,
          orientation: widget.orientation,
          isDetached: widget.isDetached,
          isEvadingStroke: widget.isEvadingStroke,
          openPopoversUpward: widget.openPopoversUpward,
          openPopoversLeftward: widget.openPopoversLeftward,
          onDragStart: widget.onDragStart,
          onDragUpdate: widget.onDragUpdate,
          onDragEnd: widget.onDragEnd,
          onToggleAxis: widget.onToggleAxis,
          onRotate: widget.onRotate,
          onReattach: widget.onReattach,
          onDetach: widget.onDetach,
          onReset: widget.onReset,
          screenOffset: widget.screenOffset,
          secondaryEstimatedSize: _activeTab == _GraphSubBarTab.sliders
              ? const Size(320, 62)
              : const Size(360, 42),
          secondaryAnchorOffsetY: _activeTab == _GraphSubBarTab.sliders
              ? 114.0
              : 148.0,
          secondaryChild: _activeTab == _GraphSubBarTab.none
              ? null
              : _buildSubBar(accent),
          child: Flex(
            direction: isHorizontal ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            children: [
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                activeGlowColor: (_activeTab != _GraphSubBarTab.none || widget.data.is3D || widget.data.showEquationsPanel)
                    ? accent
                    : null,
                child: Flex(
                  direction: isHorizontal ? Axis.horizontal : Axis.vertical,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _BarActionButton(
                      icon: widget.data.is3D ? 'cube' : 'grid',
                      label: isHorizontal ? (widget.data.is3D ? '3D' : '2D') : null,
                      tooltip: 'Alternar entre 2D e 3D (${widget.data.is3D ? "3D" : "2D"})',
                      active: widget.data.is3D,
                      accent: accent,
                      onTap: _toggleDimension,
                    ),
                    _BarActionButton(
                      icon: 'cas_math',
                      tooltip: 'Painel de Equações',
                      active: widget.data.showEquationsPanel,
                      accent: accent,
                      onTap: () => widget.onChanged(
                        widget.data.copyWith(
                          showEquationsPanel: !widget.data.showEquationsPanel,
                        ),
                      ),
                    ),
                    _BarActionButton(
                      icon: 'activity',
                      tooltip: 'Sliders de Parâmetros',
                      active: _activeTab == _GraphSubBarTab.sliders,
                      accent: accent,
                      onTap: () => _toggleTab(_GraphSubBarTab.sliders),
                    ),
                    _BarActionButton(
                      icon: 'layers',
                      tooltip: 'Opções de Visualização',
                      active: _activeTab == _GraphSubBarTab.view,
                      accent: accent,
                      onTap: () => _toggleTab(_GraphSubBarTab.view),
                    ),
                  ],
                ),
              ),
              SizedBox(width: isHorizontal ? 4 : 0, height: isHorizontal ? 0 : 4),
              ToolbarRecessedGroup(
                isHorizontal: isHorizontal,
                child: Flex(
                  direction: isHorizontal ? Axis.horizontal : Axis.vertical,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _BarActionButton(
                      icon: 'refresh',
                      tooltip: 'Resetar Câmera / Viewport',
                      accent: accent,
                      onTap: () {
                        if (widget.onResetCamera != null) {
                          widget.onResetCamera!();
                        } else {
                          widget.onChanged(
                            widget.data.copyWith(
                              viewport2D: const GraphViewport2D(),
                              camera3D: const GraphCamera3D(),
                            ),
                          );
                        }
                      },
                    ),
                    if (widget.onOpenTable != null)
                      _BarActionButton(
                        icon: 'table',
                        tooltip: 'Tabela de Valores (x, y)',
                        accent: accent,
                        onTap: widget.onOpenTable!,
                      ),
                    if (widget.onOpenPresets != null)
                      _BarActionButton(
                        icon: 'sparkles',
                        tooltip: 'Presets STEM',
                        accent: accent,
                        onTap: widget.onOpenPresets!,
                      ),
                    if (widget.onExportPng != null)
                      _BarActionButton(
                        icon: 'download',
                        tooltip: 'Exportar PNG',
                        accent: accent,
                        onTap: widget.onExportPng!,
                      ),
                  ],
                ),
              ),
              if (widget.onDelete != null) ...[
                SizedBox(width: isHorizontal ? 4 : 0, height: isHorizontal ? 0 : 4),
                ToolbarRecessedGroup(
                  isHorizontal: isHorizontal,
                  child: _BarActionButton(
                    icon: 'trash',
                    tooltip: 'Excluir Gráfico',
                    accent: const Color(0xFFEF4444),
                    isDanger: true,
                    onTap: widget.onDelete!,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildSubBar(Color accent) {
    final isHorizontal =
        (widget.orientation?.axis ?? widget.direction) == Axis.horizontal;
    if (_activeTab == _GraphSubBarTab.sliders) {
      return ToolbarRecessedGroup(
        isHorizontal: isHorizontal,
        child: _buildSlidersSubBar(accent),
      ).moscaroV2(
        borderRadius: MoscaroTokens.radiusPill,
        enableBlur: MoscaroTokens.enableSubBarsBlur,
        useOwnLayer: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      );
    }
    return SubBarGlassShell(
      isHorizontal: isHorizontal,
      enableBlur: MoscaroTokens.enableSubBarsBlur,
      child: ToolbarRecessedGroup(
        isHorizontal: isHorizontal,
        child: _buildViewSubBar(accent),
      ),
    );
  }

  Widget _buildSlidersSubBar(Color accent) {
    final sliders = widget.data.sliders;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: sliders.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text(
                'Use parâmetros livres (ex: a, b, k) na equação para criar sliders.',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
                  color: MoscaroTokens.textMuted,
                ),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < sliders.length; i++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          final next = List<GraphParameterSlider>.from(sliders);
                          next[i] = sliders[i].copyWith(
                            isAnimating: !sliders[i].isAnimating,
                          );
                          widget.onChanged(widget.data.copyWith(sliders: next));
                        },
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: sliders[i].isAnimating
                                ? accent.withValues(alpha: 0.18)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: SvgIcon(
                            name: sliders[i].isAnimating
                                ? 'minus'
                                : 'chevron_right',
                            size: 12,
                            color: sliders[i].isAnimating
                                ? accent
                                : MoscaroTokens.iconInactive,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 58,
                        child: Text(
                          '${sliders[i].name}=${sliders[i].value.toStringAsFixed(1)}',
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 11,
                            color: MoscaroTokens.textPrimary,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.5,
                            activeTrackColor: accent,
                            inactiveTrackColor: MoscaroTokens.borderSubtle,
                            thumbColor: accent,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 10,
                            ),
                          ),
                          child: Slider(
                            value: sliders[i].value.clamp(
                              sliders[i].min,
                              sliders[i].max,
                            ),
                            min: sliders[i].min,
                            max: sliders[i].max,
                            onChanged: (val) {
                              final next =
                                  List<GraphParameterSlider>.from(sliders);
                              next[i] = sliders[i].copyWith(value: val);
                              widget.onChanged(
                                widget.data.copyWith(sliders: next),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
    ).moscaroV2(
      borderRadius: MoscaroTokens.radiusPill,
      enableBlur: MoscaroTokens.enableSubBarsBlur,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      useOwnLayer: false,
    );
  }

  Widget _buildViewSubBar(Color accent) {
    final vp = widget.data.viewport2D;
    final cam = widget.data.camera3D;

    final chips = widget.data.is3D
        ? [
            _ViewToggleChip(
              label: 'Wireframe',
              active: cam.showWireframe,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  camera3D: cam.copyWith(showWireframe: !cam.showWireframe),
                ),
              ),
            ),
            _ViewToggleChip(
              label: 'Contornos',
              active: cam.showContours,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  camera3D: cam.copyWith(showContours: !cam.showContours),
                ),
              ),
            ),
            _ViewToggleChip(
              label: 'Eixos',
              active: cam.showAxes,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  camera3D: cam.copyWith(showAxes: !cam.showAxes),
                ),
              ),
            ),
            _ViewToggleChip(
              label: 'Plano Tangente',
              active: cam.showTangentPlane,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  camera3D: cam.copyWith(
                    showTangentPlane: !cam.showTangentPlane,
                  ),
                ),
              ),
            ),
          ]
        : [
            _ViewToggleChip(
              label: 'Grade',
              active: vp.showGrid,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  viewport2D: vp.copyWith(showGrid: !vp.showGrid),
                ),
              ),
            ),
            _ViewToggleChip(
              label: 'Eixos',
              active: vp.showAxes,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  viewport2D: vp.copyWith(showAxes: !vp.showAxes),
                ),
              ),
            ),
            _ViewToggleChip(
              label: 'Escala π',
              active: vp.usePiScale,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  viewport2D: vp.copyWith(usePiScale: !vp.usePiScale),
                ),
              ),
            ),
            _ViewToggleChip(
              label: 'Pontos Notáveis',
              active: vp.showNotablePoints,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  viewport2D: vp.copyWith(
                    showNotablePoints: !vp.showNotablePoints,
                  ),
                ),
              ),
            ),
            _ViewToggleChip(
              label: 'Reta Tangente',
              active: vp.showTangentLine,
              accent: accent,
              onTap: () => widget.onChanged(
                widget.data.copyWith(
                  viewport2D: vp.copyWith(
                    showTangentLine: !vp.showTangentLine,
                  ),
                ),
              ),
            ),
          ];

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: chips,
    ).moscaroV2(
      borderRadius: MoscaroTokens.radiusPill,
      enableBlur: MoscaroTokens.enableSubBarsBlur,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      useOwnLayer: false,
    );
  }
}

class _BarActionButton extends StatelessWidget {
  final String icon;
  final String? label;
  final String tooltip;
  final bool active;
  final bool isDanger;
  final Color accent;
  final VoidCallback onTap;

  const _BarActionButton({
    required this.icon,
    this.label,
    required this.tooltip,
    this.active = false,
    this.isDanger = false,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = MoscaroTokens.isLight;
    final Color activeColor = (!isLight && accent.computeLuminance() < 0.25)
        ? Color.lerp(accent, Colors.white, 0.38)!
        : accent;
    final fg = active
        ? activeColor
        : (isDanger ? const Color(0xFFEF4444) : MoscaroTokens.iconInactive);
    final bool useLiquid = active && MoscaroGlassQuality.current != GlassQuality.minimal;
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: label != null ? 8 : 7,
        vertical: 5,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SvgIcon(name: icon, size: 15, color: fg),
          if (label != null) ...[
            const SizedBox(width: 4),
            Text(
              label!,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ],
      ),
    );

    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: useLiquid
            ? AdaptiveGlass(
                shape: const LiquidRoundedSuperellipse(borderRadius: 12),
                quality: MoscaroGlassQuality.current,
                useOwnLayer: true,
                allowElevation: false,
                settings: MoscaroGlassPreset.activeLens(tintColor: accent),
                child: content,
              )
            : Container(
                decoration: active
                    ? BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: accent.withValues(alpha: 0.45), width: 1),
                      )
                    : null,
                child: content,
              ),
      ),
    );
  }
}

class _ViewToggleChip extends StatelessWidget {
  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  const _ViewToggleChip({
    required this.label,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: (active && MoscaroGlassQuality.current != GlassQuality.minimal)
          ? AdaptiveGlass(
              shape: const LiquidRoundedSuperellipse(borderRadius: 12),
              quality: MoscaroGlassQuality.current,
              useOwnLayer: true,
              allowElevation: false,
              settings: MoscaroGlassPreset.activeLens(tintColor: accent),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: MoscaroTokens.textPrimary,
                  ),
                ),
              ),
            )
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: active ? accent.withValues(alpha: 0.18) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: active
                      ? accent.withValues(alpha: 0.55)
                      : Colors.transparent,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? MoscaroTokens.textPrimary : MoscaroTokens.textSecondary,
                ),
              ),
            ),
    );
  }
}
