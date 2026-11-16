import 'package:flutter/material.dart';
import '../models/card_annotation_models.dart';

/// Camada modular que renderiza e permite editar/arrastar [AnchoredTextNote]s
/// em coordenadas normalizadas [0.0 .. 1.0] sobre uma Imagem ou página de PDF.
class AnchoredTextNoteOverlay extends StatelessWidget {
  final List<AnchoredTextNote> notes;
  final ValueChanged<AnchoredTextNote> onUpdateNote;
  final ValueChanged<String> onDeleteNote;

  const AnchoredTextNoteOverlay({
    super.key,
    required this.notes,
    required this.onUpdateNote,
    required this.onDeleteNote,
  });

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        if (w <= 0 || h <= 0) return const SizedBox.shrink();

        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (final note in notes)
              _AnchoredTextNoteItem(
                key: ValueKey('anchored_note_${note.id}'),
                note: note,
                containerWidth: w,
                containerHeight: h,
                onUpdate: onUpdateNote,
                onDelete: () => onDeleteNote(note.id),
              ),
          ],
        );
      },
    );
  }
}

class _AnchoredTextNoteItem extends StatefulWidget {
  final AnchoredTextNote note;
  final double containerWidth;
  final double containerHeight;
  final ValueChanged<AnchoredTextNote> onUpdate;
  final VoidCallback onDelete;

  const _AnchoredTextNoteItem({
    super.key,
    required this.note,
    required this.containerWidth,
    required this.containerHeight,
    required this.onUpdate,
    required this.onDelete,
  });

  @override
  State<_AnchoredTextNoteItem> createState() => _AnchoredTextNoteItemState();
}

class _AnchoredTextNoteItemState extends State<_AnchoredTextNoteItem> {
  bool _isEditing = false;
  late TextEditingController _controller;
  late FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.note.text);
    _focusNode = FocusNode();
    _focusNode.addListener(_onFocusChange);
    if (widget.note.text.isEmpty) {
      _isEditing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _AnchoredTextNoteItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.note.text != widget.note.text && !_isEditing) {
      _controller.text = widget.note.text;
    }
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus && _isEditing) {
      _commit();
    }
  }

  void _commit() {
    final trimmed = _controller.text.trim();
    if (mounted) {
      setState(() => _isEditing = false);
    }
    if (trimmed.isEmpty) {
      widget.onDelete();
    } else if (trimmed != widget.note.text) {
      widget.onUpdate(widget.note.copyWith(text: trimmed));
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = (widget.note.relX * widget.containerWidth).clamp(0.0, widget.containerWidth - 40.0);
    final top = (widget.note.relY * widget.containerHeight).clamp(0.0, widget.containerHeight - 24.0);
    final boxWidth = (widget.note.relWidth * widget.containerWidth).clamp(80.0, widget.containerWidth);
    final accent = Theme.of(context).colorScheme.primary;

    return Positioned(
      left: left,
      top: top,
      width: boxWidth,
      child: GestureDetector(
        onDoubleTap: () {
          setState(() => _isEditing = true);
          _focusNode.requestFocus();
        },
        onPanUpdate: _isEditing
            ? null
            : (details) {
                final nextRelX = ((left + details.delta.dx) / widget.containerWidth).clamp(0.0, 0.92);
                final nextRelY = ((top + details.delta.dy) / widget.containerHeight).clamp(0.0, 0.92);
                widget.onUpdate(widget.note.copyWith(relX: nextRelX, relY: nextRelY));
              },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: _isEditing
                ? Colors.black.withValues(alpha: 0.55)
                : Colors.black.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _isEditing ? accent : Colors.white.withValues(alpha: 0.18),
              width: _isEditing ? 1.2 : 0.8,
            ),
          ),
          child: _isEditing
              ? TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  maxLines: null,
                  style: TextStyle(
                    color: Color(widget.note.colorValue),
                    fontSize: widget.note.fontSize,
                    height: 1.25,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                  ),
                  onSubmitted: (_) => _commit(),
                )
              : Text(
                  widget.note.text,
                  style: TextStyle(
                    color: Color(widget.note.colorValue),
                    fontSize: widget.note.fontSize,
                    height: 1.25,
                  ),
                ),
        ),
      ),
    );
  }
}
