import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/split_media_canvas_binding_model.dart';
import '../../models/split_media_item_model.dart';
import '../../theme/moscaro_theme_controller.dart';
import '../../theme/moscaro_v2_extension.dart';
import '../../theme/moscaro_v2_tokens.dart';
import '../moscaro_liquid_button.dart';
import '../moscaro_liquid_pill_selector.dart';
import '../svg_icon.dart';

/// Controles flutuantes compactos (`moscaro-v2`) da nota de Tela Dividida.
class SplitMediaToolbar extends StatelessWidget {
  final SplitMediaItemModel? activeMedia;
  final int currentPageIndex;
  final bool isPlaylistOpen;
  final bool isMediaOnLeft;
  final bool isVerticalSplit;
  final bool isCropMode;
  final bool isAnnotateMediaMode;
  final bool invertMediaColors;
  final SplitMediaFocusMode focusMode;
  final int mediaCount;
  final VoidCallback onTogglePlaylist;
  final VoidCallback onAddMedia;
  final VoidCallback? onPrevPage;
  final VoidCallback? onNextPage;
  final ValueChanged<int>? onSelectPage;
  final VoidCallback? onOpenThumbnails;
  final VoidCallback onSwapSides;
  final VoidCallback onToggleOrientation;
  final ValueChanged<SplitMediaFocusMode> onChangeFocusMode;
  final VoidCallback? onCaptureSnapshotToCanvas;
  final VoidCallback? onToggleAnnotateMedia;
  final VoidCallback? onToggleInvertMedia;
  final VoidCallback? onClearCurrentCanvas;

  const SplitMediaToolbar({
    super.key,
    required this.activeMedia,
    required this.currentPageIndex,
    required this.isPlaylistOpen,
    required this.isMediaOnLeft,
    required this.isVerticalSplit,
    this.isCropMode = false,
    this.isAnnotateMediaMode = false,
    this.invertMediaColors = false,
    required this.focusMode,
    required this.mediaCount,
    required this.onTogglePlaylist,
    required this.onAddMedia,
    required this.onPrevPage,
    required this.onNextPage,
    this.onSelectPage,
    this.onOpenThumbnails,
    required this.onSwapSides,
    required this.onToggleOrientation,
    required this.onChangeFocusMode,
    required this.onCaptureSnapshotToCanvas,
    this.onToggleAnnotateMedia,
    this.onToggleInvertMedia,
    required this.onClearCurrentCanvas,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 6),
      child: Row(
        children: [
          // Pílula flutuante esquerda: Mídias + Paginação + Captura
          Container(
            height: MoscaroTokens.pillHeight,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildPillGroup([
                  MoscaroLiquidButton(
                    onPressed: onTogglePlaylist,
                    isSelected: isPlaylistOpen,
                    iconName: 'folder',
                    label: '$mediaCount',
                    height: 30,
                    borderRadius: 15,
                    tooltip: 'Mídias da nota',
                  ),
                  const SizedBox(width: 2),
                  MoscaroLiquidButton(
                    onPressed: onAddMedia,
                    isPrimary: mediaCount == 0,
                    iconName: 'plus',
                    width: 30,
                    height: 30,
                    isCircle: true,
                    tooltip: 'Adicionar PDF, imagem ou vídeo',
                  ),
                ]),
                if (activeMedia != null && activeMedia!.isPaginated) ...[
                  const SizedBox(width: 4),
                  _buildPillGroup([
                    MoscaroLiquidButton(
                      onPressed: onPrevPage,
                      iconName: 'arrow_left',
                      width: 30,
                      height: 30,
                      isCircle: true,
                      tooltip: 'Página anterior (PageUp)',
                    ),
                    _InlinePageIndicator(
                      currentPageIndex: currentPageIndex,
                      totalPages: activeMedia!.totalPages,
                      accent: accent,
                      onSelectPage: onSelectPage,
                      onDoubleTap: onOpenThumbnails ?? onTogglePlaylist,
                    ),
                    MoscaroLiquidButton(
                      onPressed: onNextPage,
                      width: 30,
                      height: 30,
                      isCircle: true,
                      tooltip: 'Próxima página (PageDown)',
                      child: Transform.rotate(
                        angle: 3.14159265,
                        child: SvgIcon(
                          name: 'arrow_left',
                          size: 13,
                          color: onNextPage != null
                              ? MoscaroTokens.textPrimary
                              : MoscaroTokens.iconInactive.withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                  ]),
                ],
                if (activeMedia != null && onCaptureSnapshotToCanvas != null) ...[
                  const SizedBox(width: 4),
                  _buildPillGroup([
                    if (onToggleAnnotateMedia != null) ...[
                      MoscaroLiquidButton(
                        onPressed: onToggleAnnotateMedia,
                        isSelected: isAnnotateMediaMode,
                        iconName: 'brush',
                        width: 30,
                        height: 30,
                        isCircle: true,
                        tooltip: isAnnotateMediaMode
                            ? 'Desativar escrita na mídia'
                            : 'Escrever / anotar sobre a mídia',
                      ),
                      const SizedBox(width: 2),
                    ],
                    MoscaroLiquidButton(
                      onPressed: onCaptureSnapshotToCanvas,
                      isSelected: isCropMode,
                      iconName: 'card',
                      width: 30,
                      height: 30,
                      isCircle: true,
                      tooltip: isCropMode
                          ? 'Cancelar recorte'
                          : 'Recortar região da mídia para o canvas',
                    ),
                    if (onToggleInvertMedia != null) ...[
                      const SizedBox(width: 2),
                      MoscaroLiquidButton(
                        onPressed: onToggleInvertMedia,
                        isSelected: invertMediaColors,
                        iconName: 'palette',
                        width: 30,
                        height: 30,
                        isCircle: true,
                        tooltip: 'Inverter cores da mídia (Modo Escuro)',
                      ),
                    ],
                  ]),
                ],
              ],
            ),
          ).moscaroV2(
            borderRadius: MoscaroTokens.radiusPill,
            padding: EdgeInsets.zero,
          ),
          const Spacer(),
          // Pílula flutuante direita: Layout & Foco
          Container(
            height: MoscaroTokens.pillHeight,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildPillGroup([
                  MoscaroLiquidButton(
                    onPressed: onToggleOrientation,
                    iconName: 'rotate',
                    width: 30,
                    height: 30,
                    isCircle: true,
                    isSelected: isVerticalSplit,
                    tooltip: 'Alternar orientação (Lado a Lado / Topo e Base)',
                  ),
                  const SizedBox(width: 2),
                  MoscaroLiquidButton(
                    onPressed: onSwapSides,
                    iconName: 'axis_rotate',
                    width: 30,
                    height: 30,
                    isCircle: true,
                    isSelected: !isMediaOnLeft,
                    tooltip: 'Inverter lados',
                  ),
                ]),
                const SizedBox(width: 4),
                MoscaroLiquidPillSelector<SplitMediaFocusMode>(
                  items: const [
                    MoscaroLiquidPillItem(
                      value: SplitMediaFocusMode.mediaOnly,
                      label: 'Mídia',
                    ),
                    MoscaroLiquidPillItem(
                      value: SplitMediaFocusMode.split,
                      label: 'Dividido',
                    ),
                    MoscaroLiquidPillItem(
                      value: SplitMediaFocusMode.canvasOnly,
                      label: 'Canvas',
                    ),
                  ],
                  selectedValue: focusMode,
                  onSelected: onChangeFocusMode,
                  itemExtent: 64,
                  crossAxisExtent: 30,
                  borderRadius: 15,
                  fontSize: 11.5,
                ),
                if (onClearCurrentCanvas != null) ...[
                  const SizedBox(width: 4),
                  _buildPillGroup([
                    MoscaroLiquidButton(
                      onPressed: onClearCurrentCanvas,
                      iconName: 'trash',
                      width: 30,
                      height: 30,
                      isCircle: true,
                      tooltip: 'Limpar canvas desta página',
                    ),
                  ]),
                ],
              ],
            ),
          ).moscaroV2(
            borderRadius: MoscaroTokens.radiusPill,
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }

  Widget _buildPillGroup(List<Widget> children) {
    final isLight = MoscaroTokens.isLight;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      decoration: BoxDecoration(
        color: (isLight ? Colors.black : Colors.black)
            .withValues(alpha: isLight ? 0.06 : 0.22),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}

class _InlinePageIndicator extends StatefulWidget {
  final int currentPageIndex;
  final int totalPages;
  final Color accent;
  final ValueChanged<int>? onSelectPage;
  final VoidCallback onDoubleTap;

  const _InlinePageIndicator({
    required this.currentPageIndex,
    required this.totalPages,
    required this.accent,
    required this.onSelectPage,
    required this.onDoubleTap,
  });

  @override
  State<_InlinePageIndicator> createState() => _InlinePageIndicatorState();
}

class _InlinePageIndicatorState extends State<_InlinePageIndicator> {
  bool _isEditing = false;
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode()..addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus && _isEditing) {
      setState(() => _isEditing = false);
    }
  }

  void _startEditing() {
    if (widget.onSelectPage == null) return;
    _controller.text = '${widget.currentPageIndex + 1}';
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
    setState(() => _isEditing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  void _submit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed != null && widget.onSelectPage != null) {
      final clamped = (parsed - 1).clamp(0, widget.totalPages - 1);
      widget.onSelectPage!(clamped);
    }
    if (mounted) setState(() => _isEditing = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_isEditing) {
      return Container(
        width: 54,
        height: 26,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: widget.accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: widget.accent.withValues(alpha: 0.55),
          ),
        ),
        child: TextField(
          controller: _controller,
          focusNode: _focusNode,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: widget.accent,
          ),
          decoration: const InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
          onSubmitted: (_) => _submit(),
        ),
      );
    }

    return Tooltip(
      message: 'Clique: digitar página • Duplo clique: miniaturas',
      child: GestureDetector(
        onTap: _startEditing,
        onDoubleTap: widget.onDoubleTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '${widget.currentPageIndex + 1}/${widget.totalPages}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: widget.accent,
            ),
          ),
        ),
      ),
    );
  }
}
