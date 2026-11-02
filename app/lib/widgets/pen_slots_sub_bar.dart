import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../theme/moscaro_v2_tokens.dart';
import '../theme/moscaro_v2_extension.dart';
import '../theme/stem_ink_theme_adapter.dart';
import 'ink_models.dart';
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
  });

  @override
  State<PenSlotsSubBar> createState() => _PenSlotsSubBarState();
}

class _PenSlotsSubBarState extends State<PenSlotsSubBar> {
  final ScrollController _scrollController = ScrollController();
  OverlayEntry? _editorOverlay;

  @override
  void didUpdateWidget(covariant PenSlotsSubBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isVisible && oldWidget.isVisible) {
      _closeEditor();
    }
  }

  @override
  void dispose() {
    _closeEditor();
    _scrollController.dispose();
    super.dispose();
  }

  void _closeEditor() {
    _editorOverlay?.remove();
    _editorOverlay = null;
  }

  void _openSlotEditor(BuildContext context, PenSlotPreset preset, Offset buttonOffset) {
    _closeEditor();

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
            left: (buttonOffset.dx - 120).clamp(24.0, MediaQuery.of(context).size.width - 320),
            bottom: MediaQuery.of(context).size.height - buttonOffset.dy + 12,
            child: Material(
              color: Colors.transparent,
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
    final isLight = MoscaroTokens.isLight;

    return IgnorePointer(
      ignoring: !widget.isVisible,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        offset: widget.isVisible ? Offset.zero : const Offset(0, 0.4),
        child: AnimatedScale(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          scale: widget.isVisible ? 1.0 : 0.88,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: widget.isVisible ? 1.0 : 0.0,
            child: Container(
              height: widget.direction == Axis.horizontal ? 44 : null,
              width: widget.direction == Axis.horizontal ? null : 44,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              constraints: BoxConstraints(
                maxWidth: widget.direction == Axis.horizontal ? 520 : 64,
                maxHeight: widget.direction == Axis.horizontal ? 64 : 520,
              ),
              child: Flex(
                direction: widget.direction,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Carrossel Reordenável (Drag & Drop) de Slots
                  Flexible(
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
                        child: SingleChildScrollView(
                          controller: _scrollController,
                          scrollDirection: widget.direction,
                          child: Flex(
                            direction: widget.direction,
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
                  SizedBox(
                    width: widget.direction == Axis.horizontal ? 4 : 0,
                    height: widget.direction == Axis.vertical ? 4 : 0,
                  ),
                  Container(
                    width: widget.direction == Axis.horizontal ? 1 : 18,
                    height: widget.direction == Axis.horizontal ? 18 : 1,
                    color: isLight ? Colors.black12 : Colors.white24,
                  ),
                  SizedBox(
                    width: widget.direction == Axis.horizontal ? 4 : 0,
                    height: widget.direction == Axis.vertical ? 4 : 0,
                  ),
                  // Botão Adicionar Novo Slot
                  IconButton(
                    icon: SvgIcon(name: 'plus', size: 16, color: MoscaroTokens.auroraBlue),
                    onPressed: widget.onAddNewSlot,
                    tooltip: 'Novo Slot de Caneta',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  ),
                ],
              ),
            ).moscaroV2(
              borderRadius: MoscaroTokens.radiusPill,
              enableBlur: MoscaroTokens.enableSubBarsBlur,
              padding: EdgeInsets.zero,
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
          onTap: () {
            if (isSelected) {
              final RenderBox box = slotContext.findRenderObject() as RenderBox;
              final offset = box.localToGlobal(Offset.zero);
              _openSlotEditor(context, preset, offset);
            } else {
              _closeEditor();
              widget.onSelectPreset(preset);
            }
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isSelected
                  ? (isLight ? displayColor.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.08))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? displayColor : (isLight ? Colors.black12 : Colors.white12),
                width: isSelected ? 1.5 : 1.0,
              ),
              boxShadow: isSelected
                  ? [BoxShadow(color: displayColor.withValues(alpha: 0.4), blurRadius: 8)]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Ícone SVG da ferramenta adaptado harmonicamente ao tema ativo
                SvgIcon(
                  name: _getToolIconName(preset.toolType),
                  size: 15,
                  color: displayColor,
                ),
                const SizedBox(width: 6),
                // Ponto indicador do diâmetro/espessura
                Container(
                  width: (preset.strokeWidth * 1.5).clamp(3.0, 10.0),
                  height: (preset.strokeWidth * 1.5).clamp(3.0, 10.0),
                  decoration: BoxDecoration(
                    color: displayColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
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
