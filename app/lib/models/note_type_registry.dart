import '../widgets/note_models.dart';

/// Definição declarativa de um tipo de nota criável pelos menus do conNotes.
/// Para disponibilizar um novo tipo de nota no menu "+ Nova Nota", basta
/// adicionar uma entrada em [kCreatableNoteTypes].
class NoteTypeMenuOption {
  final NoteType type;
  final String label;
  final String svgIconName;
  final bool isEnabled;

  const NoteTypeMenuOption({
    required this.type,
    required this.label,
    required this.svgIconName,
    this.isEnabled = true,
  });
}

/// Catálogo central de tipos de nota exibidos no menu expansível de criação.
const List<NoteTypeMenuOption> kCreatableNoteTypes = [
  NoteTypeMenuOption(
    type: NoteType.canvas,
    label: 'Canvas Infinito',
    svgIconName: 'pen_tool',
  ),
  NoteTypeMenuOption(
    type: NoteType.splitMedia,
    label: 'Tela Dividida',
    svgIconName: 'axis_rotate',
  ),
];
