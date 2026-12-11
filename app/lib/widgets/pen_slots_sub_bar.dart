import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../controllers/floating_toolbar_dock_controller.dart';
import '../models/bar_orientation.dart';
import '../theme/moscaro_glass_preset.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/toolbar_responsive_metrics.dart';
import 'sub_bar_glass_shell.dart';
import 'toolbar_recessed_group.dart';
import '../theme/moscaro_theme_controller.dart';
import '../theme/stem_ink_theme_adapter.dart';
import 'ink_models.dart';
import 'moscaro_sleek_scrollbar.dart';
import 'precision_color_picker.dart';
import 'svg_icon.dart';

/// Sub-Barra Flutuante de Slots de Canetas Vivas.
/// Agora super compacta e minimalista (sem nomes de texto), com suporte a Drag & Drop para reordenar slots.
class PenSlotsSubBar extends StatefulWidget {
  final bool isVisible;
  final List<PenSlotPreset> presets;
  final String activePresetId;
  final ValueChanged<PenSlotPreset> onSelectPreset;
  final Function(PenSlotPreset updated) onUpdatePreset;
  final Function(int oldIndex, int newIndex) onReorderSlots;
  final VoidCallback onAddNewSlot;
  final ValueChanged<String> onDeleteSlot;
  final Axis direction;
  final BarOrientation orientation;

  const PenSlotsSubBar({
    super.key,
    required this.isVisible,
    required this.presets,
    required this.activePresetId,
    required this.onSelectPreset,
    required this.onUpdatePreset,
    required this.onReorderSlots,
    required this.onAddNewSlot,
    required this.onDeleteSlot,
    this.direction = Axis.horizontal,
    this.orientation = BarOrientation.deg0,
  });

  @override
  State<PenSlotsSubBar> createState() => _PenSlotsSubBarState();
}

class _PenSlotsSubBarState extends State<PenSlotsSubBar> with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  OverlayEntry? _editorOverlay;
  late final SingleSpringController _visibilitySpring;

  @override
  void initState() {
    super.initState();
    _visibilitySpring = SingleSpringController(
      vsync: this,
      spring: GlassSpring.snappy(duration: const Duration(milliseconds: 340)),
      initialValue: widget.isVisible ? 1.0 : 0.0,
    );
    FloatingToolbarDockController.instance.addListener(_handleToolbarStateChange);
  }

  void _handleToolbarStateChange() {
    if (_editorOverlay != null) {
      _closeEditor();
    }
  }

  @override
  void didUpdateWidget(covariant PenSlotsSubBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isVisible != oldWidget.isVisible) {
      final economy = MoscaroThemeController.instance.currentTheme.liquidGlassEconomy;
      _visibilitySpring.spring = economy
          ? GlassSpring.smooth(duration: const Duration(milliseconds: 220))
          : GlassSpring.snappy(duration: const Duration(milliseconds: 340));
      _visibilitySpring.animateTo(widget.isVisible ? 1.0 : 0.0);
    }
    if ((!widget.isVisible && oldWidget.isVisible) || oldWidget.direction != widget.direction) {
      _closeEditor();
    }
  }

  @override
  void dispose() {
    FloatingToolbarDockController.instance.removeListener(_handleToolbarStateChange);
    _closeEditor();
    _visibilitySpring.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _closeEditor() {
    _editorOverlay?.remove();
    _editorOverlay = null;
  }

  void _openSlotEditor(BuildContext context, PenSlotPreset preset, Offset buttonOffset) {
    _closeEditor();

    final isHorizontal = widget.direction == Axis.horizontal;
    final screenSize = MediaQuery.of(context).size;
    const double popoverWidth = 320.0;
    const double popoverHeight = 440.0;
    final double effectiveWidth = popoverWidth < (screenSize.width - 24.0)
        ? popoverWidth
        : (screenSize.width - 24.0).clamp(180.0, popoverWidth);
    final double effectiveHeight = popoverHeight < (screenSize.height - 32.0)
        ? popoverHeight
        : (screenSize.height - 32.0).clamp(180.0, popoverHeight);

    double? left;
    double? right;
    double? top;
    double? bottom;

    if (isHorizontal) {
      final isNearBottom = buttonOffset.dy > (screenSize.height / 2.0);
      final double maxLeft = screenSize.width - effectiveWidth - 12.0;
      left = maxLeft <= 12.0
          ? 12.0
          : (buttonOffset.dx - (effectiveWidth / 2.0)).clamp(12.0, maxLeft);
      if (isNearBottom) {
        final double rawBottom = screenSize.height - buttonOffset.dy + 12.0;
        final double maxBottom = screenSize.height - effectiveHeight - 16.0;
        bottom = maxBottom <= 16.0 ? 16.0 : rawBottom.clamp(16.0, maxBottom);
      } else {
        final double rawTop = buttonOffset.dy + 48.0 + 12.0;
        final double maxTop = screenSize.height - effectiveHeight - 16.0;
        top = maxTop <= 16.0 ? 16.0 : rawTop.clamp(16.0, maxTop);
      }
    } else {
      // No modo vertical, o seletor de cores DEVE abrir DO LADO da sub-barra:
      final isNearRight = buttonOffset.dx > (screenSize.width / 2.0);
      final double maxTop = screenSize.height - effectiveHeight - 16.0;
      top = maxTop <= 16.0
          ? 16.0
          : (buttonOffset.dy - (effectiveHeight / 3.0)).clamp(16.0, maxTop);
      if (isNearRight) {
        final double rawRight = (screenSize.width - buttonOffset.dx) + 16.0;
        final double maxRight = screenSize.width - effectiveWidth - 12.0;
        right = maxRight <= 12.0 ? 12.0 : rawRight.clamp(12.0, maxRight);
      } else {
        final double rawLeft = buttonOffset.dx + 48.0 + 16.0;
        final double maxLeft = screenSize.width - effectiveWidth - 12.0;
        left = maxLeft <= 12.0 ? 12.0 : rawLeft.clamp(12.0, maxLeft);
      }
    }

    _editorOverlay = OverlayEntry(
      builder: (context) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: _closeEditor,
              behavior: HitTestBehavior.translucent,
              child: Container(color: Colors.transparent),
            ),
          ),
          Positioned(
            left: left,
            right: right,
            top: top,
            bottom: bottom,
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: effectiveWidth,
                  maxHeight: effectiveHeight,
                ),
                child: MoscaroSleekScrollbar(
                  thumbVisibility: false,
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: PrecisionColorPicker(
                      initialPreset: preset,
                      canDelete: widget.presets.length > 1,
                      onChange: (updated) {
                        // Salvamento automático contínuo em tempo real (Auto-save)
                        widget.onUpdatePreset(updated);
                      },
                      onDelete: () {
                        widget.onDeleteSlot(preset.id);
                        _closeEditor();
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    Overlay.of(context).insert(_editorOverlay!);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && _scrollController.hasClients) {
      final double newOffset = (_scrollController.offset + event.scrollDelta.dy).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController.animateTo(
        newOffset,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = widget.orientation == BarOrientation.deg180 ? TextDirection.rtl : TextDirection.ltr;
    final verticalDirection = widget.orientation == BarOrientation.deg270 ? VerticalDirection.up : VerticalDirection.down;

    final bool isHorizontal = widget.direction == Axis.horizontal;
    final metrics = ToolbarResponsiveMetrics.of(context);
    final double innerExtent = metrics.subBarInnerExtent;
    return IgnorePointer(
      ignoring: !widget.isVisible,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 100),
        opacity: widget.isVisible ? 1.0 : 0.0,
        child: SubBarGlassShell(
          isHorizontal: isHorizontal,
          enableBlur: MoscaroTokens.enableSubBarsBlur,
          padding: isHorizontal
              ? EdgeInsets.symmetric(horizontal: (4.5 * metrics.scale).clamp(3.0, 5.5), vertical: 2.0)
              : EdgeInsets.symmetric(horizontal: 2.0, vertical: (4.5 * metrics.scale).clamp(3.0, 5.5)),
          child: SizedBox(
            height: isHorizontal ? innerExtent : null,
            width: isHorizontal ? null : innerExtent,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isHorizontal ? 520 : innerExtent,
                maxHeight: isHorizontal ? innerExtent : 520,
              ),
            child: Flex(
              direction: widget.direction,
              textDirection: textDirection,
              verticalDirection: verticalDirection,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Carrossel Reordenável (Drag & Drop) de Slots em Poço Rebaixado
                Flexible(
                  child: ToolbarRecessedGroup(
                    isHorizontal: isHorizontal,
                    child: Listener(
                      onPointerSignal: _handlePointerSignal,
                      child: ScrollConfiguration(
                        behavior: const ScrollBehavior().copyWith(
                          dragDevices: {
                            PointerDeviceKind.touch,
                            PointerDeviceKind.mouse,
                            PointerDeviceKind.trackpad,
                          },
                          scrollbars: false,
                        ),
                        child: MoscaroSleekScrollbar(
                          controller: _scrollController,
                          scrollDirection: widget.direction,
                          thumbVisibility: false,
                          child: SingleChildScrollView(
                            controller: _scrollController,
                            scrollDirection: widget.direction,
                            child: Flex(
                              direction: widget.direction,
                              textDirection: textDirection,
                              verticalDirection: verticalDirection,
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(widget.presets.length, (index) {
                                final preset = widget.presets[index];
                                final isSelected = preset.id == widget.activePresetId;

                                return DragTarget<int>(
                                  onWillAcceptWithDetails: (details) => details.data != index,
                                  onAcceptWithDetails: (details) {
                                    widget.onReorderSlots(details.data, index);
                                  },
                                  builder: (context, candidateData, rejectedData) {
                                    return LongPressDraggable<int>(
                                      data: index,
                                      feedback: Material(
                                        color: Colors.transparent,
                                        child: Opacity(
                                          opacity: 0.8,
                                          child: _buildSlotPill(context, preset, true, isGhost: true),
                                        ),
                                      ),
                                      childWhenDragging: Opacity(
                                        opacity: 0.3,
                                        child: _buildSlotPill(context, preset, isSelected),
                                      ),
                                      child: _buildSlotPill(context, preset, isSelected),
                                    );
                                  },
                                );
                              }),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: isHorizontal ? 5 : 0,
                  height: isHorizontal ? 0 : 5,
                ),
                // Botão Adicionar Novo Slot em Micro-poço
                ToolbarRecessedGroup(
                  isHorizontal: isHorizontal,
                  child: IconButton(
                    icon: SvgIcon(
                      name: 'plus',
                      size: 14,
                      color: MoscaroThemeController.instance.currentTheme.accentPrimary,
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      widget.onAddNewSlot();
                    },
                    tooltip: 'Novo Slot de Caneta',
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints(
                      minWidth: (innerExtent - 2.0).clamp(22.0, 28.0),
                      minHeight: (innerExtent - 2.0).clamp(22.0, 28.0),
                    ),
                  ),
                ),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSlotPill(BuildContext context, PenSlotPreset preset, bool isSelected, {bool isGhost = false}) {
    final isLight = MoscaroTokens.isLight;
    final displayColor = StemInkThemeAdapter.adaptStrokeColor(preset.color, isLightTheme: isLight);

    return Builder(
      builder: (slotContext) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            if (isSelected) {
              final RenderBox box = slotContext.findRenderObject() as RenderBox;
              final offset = box.localToGlobal(Offset.zero);
              _openSlotEditor(context, preset, offset);
            } else {
              _closeEditor();
              widget.onSelectPreset(preset);
            }
          },
          child: GlassGlow(
            glowColor: displayColor.withValues(alpha: 0.35),
            glowRadius: 1.1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              child: () {
                final bool useLiquid = MoscaroGlassQuality.current != GlassQuality.minimal;
                final Widget innerContent = Padding(
                  padding: widget.direction == Axis.horizontal
                      ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                      : const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                  child: widget.direction == Axis.horizontal
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SvgIcon(
                              name: _getToolIconName(preset.toolType),
                              size: 15,
                              color: displayColor,
                            ),
                            const SizedBox(width: 6),
                            Container(
                              width: (preset.strokeWidth * 1.5).clamp(3.0, 10.0),
                              height: (preset.strokeWidth * 1.5).clamp(3.0, 10.0),
                              decoration: BoxDecoration(
                                color: displayColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SvgIcon(
                              name: _getToolIconName(preset.toolType),
                              size: 15,
                              color: displayColor,
                            ),
                            const SizedBox(height: 3),
                            Container(
                              width: (preset.strokeWidth * 1.2).clamp(3.0, 8.0),
                              height: (preset.strokeWidth * 1.2).clamp(3.0, 8.0),
                              decoration: BoxDecoration(
                                color: displayColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                );

                if (useLiquid && isSelected) {
                  return ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
                    child: AdaptiveGlass(
                      shape: const LiquidRoundedSuperellipse(borderRadius: 14),
                      quality: MoscaroGlassQuality.current,
                      useOwnLayer: true,
                      allowElevation: false,
                      settings: MoscaroGlassPreset.activeLens(tintColor: displayColor),
                      child: Center(widthFactor: 1.0, heightFactor: 1.0, child: innerContent),
                    ),
                  );
                }

                return Container(
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: isSelected
                        ? (isLight ? displayColor.withValues(alpha: 0.16) : displayColor.withValues(alpha: 0.18))
                        : Colors.transparent,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: isSelected
                          ? BorderSide(color: displayColor.withValues(alpha: 0.72), width: 1.2)
                          : BorderSide.none,
                    ),
                    shadows: isSelected
                        ? [BoxShadow(color: displayColor.withValues(alpha: 0.28), blurRadius: 8)]
                        : null,
                  ),
                  child: innerContent,
                );
              }(),
            ),
          ),
        );
      },
    );
  }

  String _getToolIconName(InkToolType type) {
    switch (type) {
      case InkToolType.technical:
        return 'pen';
      case InkToolType.fountain:
        return 'edit';
      case InkToolType.pencil:
        return 'pen';
      case InkToolType.highlighter:
        return 'highlighter';
    }
  }
}
