import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../models/home_ai_attachment.dart';
import '../../../theme/moscaro_theme_controller.dart';
import '../../../theme/moscaro_v2_extension.dart';
import '../../../theme/moscaro_v2_tokens.dart';
import '../../moscaro_liquid_button.dart';
import '../../svg_icon.dart';

/// Barra de escrita (composer) em cápsula Liquid Glass com suporte multi-linha e anexos.
/// `Enter` envia a mensagem; `Shift+Enter` insere nova linha.
class HomeAiComposer extends StatefulWidget {
  final TextEditingController controller;
  final List<HomeAiAttachment> pendingAttachments;
  final bool isProcessing;
  final ValueChanged<String> onSend;
  final VoidCallback? onStop;
  final ValueChanged<List<HomeAiAttachment>> onAddAttachments;
  final ValueChanged<String> onRemoveAttachment;

  const HomeAiComposer({
    super.key,
    required this.controller,
    required this.pendingAttachments,
    required this.isProcessing,
    required this.onSend,
    this.onStop,
    required this.onAddAttachments,
    required this.onRemoveAttachment,
  });

  @override
  State<HomeAiComposer> createState() => _HomeAiComposerState();
}

class _HomeAiComposerState extends State<HomeAiComposer> {
  final FocusNode _inputFocusNode = FocusNode();
  bool _hasFocus = false;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.trim().isNotEmpty;
    widget.controller.addListener(_onTextChanged);
    _inputFocusNode.addListener(_onFocusChanged);
  }

  void _onTextChanged() {
    final next = widget.controller.text.trim().isNotEmpty;
    if (next != _hasText && mounted) {
      setState(() => _hasText = next);
    }
  }

  void _onFocusChanged() {
    if (_hasFocus != _inputFocusNode.hasFocus && mounted) {
      setState(() => _hasFocus = _inputFocusNode.hasFocus);
    }
  }

  Future<void> _pickFiles() async {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif', 'pdf'],
    );
    if (res.isEmpty) return;
    final picked = <HomeAiAttachment>[];
    for (final f in res) {
      final ext = f.name.split('.').last.toLowerCase();
      final isPdf = ext == 'pdf';
      String? b64;
      if (!isPdf) {
        final bytes = await f.readAsBytes();
        b64 = base64Encode(bytes);
      }
      picked.add(HomeAiAttachment(
        id: 'att_${DateTime.now().microsecondsSinceEpoch}_${f.name}',
        name: f.name,
        filePath: f.path,
        base64Data: b64,
        isPdf: isPdf,
      ));
    }
    widget.onAddAttachments(picked);
  }

  void _triggerSend() {
    if (widget.isProcessing) return;
    if (!_hasText && widget.pendingAttachments.isEmpty) return;
    widget.onSend(widget.controller.text);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _inputFocusNode.removeListener(_onFocusChanged);
    _inputFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoscaroThemeController.instance.currentTheme;
    final accent = theme.accentPrimary;
    final isLight = MoscaroTokens.isLight;
    final canSend =
        !widget.isProcessing && (_hasText || widget.pendingAttachments.isNotEmpty);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.pendingAttachments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: widget.pendingAttachments.map((att) {
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isLight ? 0.12 : 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.35),
                      width: 0.9,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgIcon(
                        name: att.isPdf ? 'file' : 'image',
                        size: 12.5,
                        color: accent,
                      ),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Text(
                          att.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: MoscaroTokens.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => widget.onRemoveAttachment(att.id),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: SvgIcon(
                            name: 'close',
                            size: 11.5,
                            color: MoscaroTokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _hasFocus
                  ? accent.withValues(alpha: isLight ? 0.65 : 0.6)
                  : MoscaroTokens.borderSubtle,
              width: 1.0,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 1),
                child: MoscaroLiquidButton(
                  onPressed: _pickFiles,
                  iconName: 'add',
                  iconSize: 15,
                  width: 34,
                  height: 34,
                  isCircle: true,
                  tooltip: 'Anexar imagem ou PDF',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Focus(
                  onKeyEvent: (node, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.enter &&
                        !HardwareKeyboard.instance.isShiftPressed &&
                        !HardwareKeyboard.instance.isControlPressed) {
                      _triggerSend();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _inputFocusNode,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.newline,
                      style: TextStyle(
                        fontSize: 13.8,
                        height: 1.4,
                        color: MoscaroTokens.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText:
                            'Pergunte sobre suas notas, fórmulas ou peça um resumo... (Shift+Enter para nova linha)',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: MoscaroTokens.textSecondary,
                        ),
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 1),
                child: widget.isProcessing && widget.onStop != null
                    ? MoscaroLiquidButton(
                        key: const ValueKey('ai_composer_stop'),
                        onPressed: widget.onStop,
                        iconName: 'stop',
                        iconSize: 13.5,
                        width: 34,
                        height: 34,
                        isCircle: true,
                        isSelected: true,
                        accentColor: const Color(0xFFEF4444),
                        foregroundColor: const Color(0xFFEF4444),
                        tooltip: 'Parar geração',
                      )
                    : MoscaroLiquidButton(
                        key: const ValueKey('ai_composer_send'),
                        onPressed: canSend ? _triggerSend : null,
                        iconName: 'send',
                        iconSize: 14.5,
                        width: 34,
                        height: 34,
                        isCircle: true,
                        isPrimary: canSend,
                        tooltip: 'Enviar mensagem (Enter)',
                      ),
              ),
            ],
          ),
        ).moscaroV2(
          borderRadius: 24,
          blurSigma: theme.blurSigma,
          enableBlur: theme.enableModalsBlur,
        ),
      ],
    );
  }
}
