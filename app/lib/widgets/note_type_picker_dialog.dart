import 'package:flutter/material.dart';
import '../models/note_type_registry.dart';
import 'moscaro_glass_popup_menu.dart';
import 'note_models.dart';

Offset _resolveAnchorMenuPosition(BuildContext anchorContext) {
  final renderBox = anchorContext.findRenderObject() as RenderBox?;
  final overlayBox =
      Overlay.of(anchorContext).context.findRenderObject() as RenderBox?;

  if (renderBox != null && overlayBox != null) {
    final anchorPos = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    return Offset(
      anchorPos.dx,
      anchorPos.dy + renderBox.size.height + 6,
    );
  }
  return const Offset(100, 60);
}

/// Exibe o menu Liquid Glass de tipos de nota ancorado ao botão de criação
/// e retorna o [NoteType] escolhido (ou `null` se fechado).
Future<NoteType?> showNoteTypePickerDialog(
  BuildContext anchorContext, {
  List<NoteTypeMenuOption> options = kCreatableNoteTypes,
}) {
  final enabledOptions = options.where((o) => o.isEnabled).toList();
  if (enabledOptions.isEmpty) return Future.value(null);

  return MoscaroGlassPopupMenu.showAtPosition<NoteType>(
    context: anchorContext,
    position: _resolveAnchorMenuPosition(anchorContext),
    items: [
      for (final opt in enabledOptions)
        MoscaroGlassMenuItem<NoteType>(
          value: opt.type,
          label: opt.label,
          svgIconName: opt.svgIconName,
        ),
    ],
  );
}

/// Variante com callback direto do mesmo menu Liquid Glass de tipos de nota.
void showNoteTypePickerMenu(
  BuildContext anchorContext, {
  required ValueChanged<NoteType> onSelected,
  List<NoteTypeMenuOption> options = kCreatableNoteTypes,
}) {
  final enabledOptions = options.where((o) => o.isEnabled).toList();
  if (enabledOptions.isEmpty) return;

  MoscaroGlassPopupMenu.showAtPosition<NoteType>(
    context: anchorContext,
    position: _resolveAnchorMenuPosition(anchorContext),
    items: [
      for (final opt in enabledOptions)
        MoscaroGlassMenuItem<NoteType>(
          value: opt.type,
          label: opt.label,
          svgIconName: opt.svgIconName,
        ),
    ],
    onSelected: onSelected,
  );
}
