import 'dart:convert';
import '../../models/ai_provider_models.dart';
import '../../widgets/note_models.dart';
import '../ai_service_bridge.dart';
import '../workspace_storage_service.dart';

/// Serviço que usa a IA para organizar notas existentes em cadernos e tags.
class AiWorkspaceOrganizerService {
  static final AiWorkspaceOrganizerService instance =
      AiWorkspaceOrganizerService._();
  AiWorkspaceOrganizerService._();

  static final RegExp _organizeIntentRegex = RegExp(
    r'\b(organize|organizar|categorize|categorizar|agrupe|agrupar)\b.*\b(notas?|cadernos?|tags?)\b',
    caseSensitive: false,
  );

  bool isOrganizeRequest(String prompt) =>
      _organizeIntentRegex.hasMatch(prompt.trim());

  Future<String> organizeNotes({
    required List<NoteDocument> notes,
    required AiModelDefinition model,
  }) async {
    if (notes.isEmpty) {
      return 'Não há notas no workspace para organizar.';
    }

    final summaryList = notes.take(40).map((n) {
      final preview = n.cards
          .map((c) => c.content.trim())
          .where((s) => s.isNotEmpty)
          .take(2)
          .join(' ')
          .replaceAll('\n', ' ');
      final shortPreview =
          preview.length > 140 ? '${preview.substring(0, 140)}...' : preview;
      return '{"id":"${n.id}","title":"${n.title}","preview":"$shortPreview"}';
    }).join(',\n');

    final existingFolders = WorkspaceStorageService.instance.notebooks
        .map((f) => f.name)
        .where((name) => name.trim().isNotEmpty)
        .toList();

    final prompt =
        'Cadernos já existentes no workspace: ${existingFolders.isEmpty ? "nenhum" : existingFolders.join(", ")}.\n'
        'REGRA: Sempre reutilize um caderno já existente quando a nota pertencer a essa matéria/área (ex: Física 2 -> Física; Cálculo 3 -> Matemática ou Cálculo já existente). Só sugira um caderno novo se nenhum existente fizer sentido.\n\n'
        'Analise as notas abaixo e retorne APENAS um JSON válido (array) no formato:\n'
        '[{"id":"...","folder":"Nome do Caderno","tags":["tag1","tag2"]}]\n'
        'Notas:\n[$summaryList]';

    final buffer = StringBuffer();
    await for (final chunk in AiServiceBridge.instance.streamPrompt(
      userPrompt: prompt,
      model: model,
      customSystemPrompt:
          'Você é um organizador de conhecimento STEM. Retorne exclusivamente JSON válido, sem markdown.',
    )) {
      buffer.write(chunk);
    }

    final raw = buffer
        .toString()
        .replaceAll('```json', '')
        .replaceAll('```', '')
        .trim();

    final decoded = jsonDecode(raw) as List<dynamic>;
    int updatedCount = 0;
    final folderNames = <String>{};

    for (final item in decoded) {
      final map = item as Map<String, dynamic>;
      final id = map['id'] as String? ?? '';
      final folder = (map['folder'] as String? ?? '').trim();
      final tags =
          (map['tags'] as List<dynamic>?)?.cast<String>() ?? const <String>[];

      final note = WorkspaceStorageService.instance.findNoteById(id);
      if (note == null) continue;

      if (tags.isNotEmpty) {
        note.tags = {...note.tags, ...tags}.toList();
      }
      if (folder.isNotEmpty) {
        folderNames.add(folder);
        await WorkspaceStorageService.instance.moveNoteToNotebook(note, folder);
      } else {
        await WorkspaceStorageService.instance.saveNoteNow(note);
      }
      updatedCount++;
    }

    return 'Organizei **$updatedCount nota(s)** em **${folderNames.length} caderno(s)** (${folderNames.join(", ")}) e atualizei suas tags automaticamente.';
  }
}
