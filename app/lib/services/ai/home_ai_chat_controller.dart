import 'dart:ui' show Rect;
import 'package:flutter/foundation.dart';
import '../../models/ai_chat_thread_model.dart';
import '../../models/ai_provider_models.dart';
import '../../models/home_ai_attachment.dart';
import '../../widgets/note_models.dart';
import '../settings_service.dart';
import '../sync/family_sync_controller.dart';
import '../workspace_storage_service.dart';
import 'ai_chat_history_service.dart';
import 'ai_model_discovery_service.dart';
import 'ai_note_editor_service.dart';
import 'ai_note_generator_service.dart';
import 'ai_rag_index_service.dart';
import 'ai_workspace_organizer_service.dart';

class HomeAiMessageItem {
  final String id;
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final List<String> referencedNoteTitles;
  final List<HomeAiAttachment> attachments;

  const HomeAiMessageItem({
    required this.id,
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.referencedNoteTitles = const [],
    this.attachments = const [],
  });
}

/// Controlador singleton para o Chat Global da Home, permitindo geração contínua em background
/// mesmo quando o usuário alterna para outra aba (ex: Notas & Dispositivos).
class HomeAiChatController extends ChangeNotifier {
  static final HomeAiChatController instance = HomeAiChatController._();
  HomeAiChatController._();

  final List<HomeAiMessageItem> messages = [
    HomeAiMessageItem(
      id: 'init_1',
      text:
          'Olá! Sou o assistente de inteligência conNotes. Tenho acesso ao contexto e fórmulas das notas do seu workspace. Como posso ajudar hoje?',
      isUser: false,
      timestamp: DateTime.now(),
    ),
  ];

  bool isProcessing = false;
  int _generationToken = 0;

  void cancelGeneration() {
    if (!isProcessing) return;
    _generationToken++;
    isProcessing = false;
    notifyListeners();
  }
  bool includeAllNotes = true;
  String activeThreadId = 'home_global_default';
  List<AiChatThread> globalThreads = [];
  final List<NoteDocument> pinnedNotes = [];
  AiModelDefinition activeModel = AiModelDefinition.allModels.first;
  bool _initialized = false;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;

    final savedId = SettingsService.instance.currentSettings.selectedAiModelId;
    final resolved = AiModelDiscoveryService.instance.resolveById(savedId);
    if (resolved != null) {
      activeModel = resolved;
    }

    await AiChatHistoryService.instance.ensureLoaded();
    globalThreads = AiChatHistoryService.instance.getGlobalThreads();
    FamilySyncController.instance.onRemoteHomeAiThreadUpdated = (threadMap) async {
      try {
        final remote = AiChatThread.fromJson(threadMap);
        final merged = await AiChatHistoryService.instance.mergeRemoteThread(remote);
        if (merged == null) return;
        globalThreads = AiChatHistoryService.instance.getGlobalThreads();
        if (activeThreadId == merged.id) {
          messages
            ..clear()
            ..addAll(merged.messages.map((m) => HomeAiMessageItem(
                  id: m.id,
                  text: m.text,
                  isUser: m.isUser,
                  timestamp: m.timestamp,
                  referencedNoteTitles: m.referencedNoteTitles,
                )));
        }
        notifyListeners();
      } catch (_) {}
    };
    if (globalThreads.isNotEmpty && globalThreads.first.messages.isNotEmpty) {
      activeThreadId = globalThreads.first.id;
      messages
        ..clear()
        ..addAll(globalThreads.first.messages.map((m) => HomeAiMessageItem(
              id: m.id,
              text: m.text,
              isUser: m.isUser,
              timestamp: m.timestamp,
              referencedNoteTitles: m.referencedNoteTitles,
            )));
    }
    notifyListeners();
  }

  void setModel(AiModelDefinition model) {
    activeModel = model;
    SettingsService.instance.updateSettings(
      SettingsService.instance.currentSettings
          .copyWith(selectedAiModelId: model.id),
    );
    notifyListeners();
  }

  void startNewThread() {
    activeThreadId = 'home_global_${DateTime.now().millisecondsSinceEpoch}';
    messages
      ..clear()
      ..add(HomeAiMessageItem(
        id: 'init_${DateTime.now().millisecondsSinceEpoch}',
        text:
            'Nova conversa iniciada! Pergunte sobre qualquer nota, peça para editar uma nota existente ou gerar uma nova nota estruturada.',
        isUser: false,
        timestamp: DateTime.now(),
      ));
    notifyListeners();
  }

  void switchToThread(AiChatThread thread) {
    activeThreadId = thread.id;
    messages
      ..clear()
      ..addAll(thread.messages.map((m) => HomeAiMessageItem(
            id: m.id,
            text: m.text,
            isUser: m.isUser,
            timestamp: m.timestamp,
            referencedNoteTitles: m.referencedNoteTitles,
          )));
    notifyListeners();
  }

  Future<void> editAndResend(
    String messageId,
    String newText, {
    ValueChanged<NoteDocument>? onOpenNoteRequested,
  }) async {
    final idx = messages.indexWhere((m) => m.id == messageId);
    if (idx == -1 || isProcessing) return;
    messages.removeRange(idx, messages.length);
    notifyListeners();
    await sendMessage(newText, onOpenNoteRequested: onOpenNoteRequested);
  }

  String? pendingHighlightCardId;
  Rect? pendingHighlightRect;

  String? consumePendingHighlightCardId() {
    final id = pendingHighlightCardId;
    pendingHighlightCardId = null;
    return id;
  }

  Rect? consumePendingHighlightRect() {
    final r = pendingHighlightRect;
    pendingHighlightRect = null;
    return r;
  }

  final List<HomeAiAttachment> pendingAttachments = [];

  void addAttachments(List<HomeAiAttachment> items) {
    pendingAttachments.addAll(items);
    notifyListeners();
  }

  void removeAttachment(String id) {
    pendingAttachments.removeWhere((a) => a.id == id);
    notifyListeners();
  }

  void clearAttachments() {
    pendingAttachments.clear();
    notifyListeners();
  }

  Future<void> sendMessage(
    String text, {
    ValueChanged<NoteDocument>? onOpenNoteRequested,
  }) async {
    final query = text.trim();
    if ((query.isEmpty && pendingAttachments.isEmpty) || isProcessing) return;

    final currentAttachments = List<HomeAiAttachment>.from(pendingAttachments);
    pendingAttachments.clear();

    final userMsg = HomeAiMessageItem(
      id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
      text: query,
      isUser: true,
      timestamp: DateTime.now(),
      attachments: currentAttachments,
    );

    messages.add(userMsg);
    final int activeToken = ++_generationToken;
    isProcessing = true;
    notifyListeners();

    await AiChatHistoryService.instance.appendMessage(
      threadId: activeThreadId,
      defaultTitle: query.length > 28 ? '${query.substring(0, 28)}...' : query,
      message: AiChatHistoryMessage(
        id: userMsg.id,
        isUser: true,
        text: userMsg.text,
        timestamp: userMsg.timestamp,
      ),
    );

    try {
      final allNotes = WorkspaceStorageService.instance.allNotes;
      final settings = SettingsService.instance.currentSettings;

      // 1. Organização automática de cadernos e tags
      if (AiWorkspaceOrganizerService.instance.isOrganizeRequest(query)) {
        final summary = await AiWorkspaceOrganizerService.instance.organizeNotes(
          notes: allNotes,
          model: activeModel,
        );
        await _appendAssistantReply(summary, const [], query);
        return;
      }

      final scopeNotes = (!includeAllNotes && pinnedNotes.isNotEmpty)
          ? pinnedNotes
          : allNotes;

      await AiRagIndexService.instance.ensureWorkspaceIndexed(
        scopeNotes,
        settings: settings,
      );
      final ragHits = await AiRagIndexService.instance.search(
        query,
        topK: 6,
        settings: settings,
      );

      final referencedTitles = <String>{
        ...pinnedNotes.map((n) => n.title),
        ...ragHits.map((r) => r.chunk.noteTitle),
      }.toList();

      final contextBuffer = StringBuffer();
      if (allNotes.isNotEmpty) {
        final catalog = allNotes
            .map((n) =>
                n.tags.isEmpty ? n.title : '${n.title} (${n.tags.join(", ")})')
            .join(' | ');
        contextBuffer.writeln(
            '[Catálogo do Workspace (${allNotes.length} notas): $catalog]\n');
      }

      for (final pinned in pinnedNotes) {
        if (pinned.cards.isNotEmpty) {
          contextBuffer.writeln('[Nota Fixada: ${pinned.title} (id: ${pinned.id})]');
          for (final card in pinned.cards) {
            final cText = card.content.trim();
            if (cText.isNotEmpty) {
              contextBuffer.writeln('[REF:${pinned.id}:${card.id}] $cText');
            }
          }
          contextBuffer.writeln();
        }
        if (pinned.strokes.isNotEmpty) {
          Rect? bounds;
          for (final s in pinned.strokes) {
            final b = s.boundingBox;
            if (b != null) {
              bounds = bounds == null ? b : bounds.expandToInclude(b);
            }
          }
          if (bounds != null) {
            contextBuffer.writeln(
                '[REF:${pinned.id}:rect:${bounds.left.round()},${bounds.top.round()},${bounds.width.round()},${bounds.height.round()}] Área de riscos manuscritos (${pinned.strokes.length} traços).');
          }
        }
      }

      for (final hit in ragHits) {
        contextBuffer.writeln(
            '[Trecho de "${hit.chunk.noteTitle}" | REF:${hit.chunk.noteId}:]\n${hit.chunk.content}\n');
      }

      contextBuffer.writeln(
          '[Instrução de Citação: Quando citar um erro ou trecho específico de uma nota, use a marcação inline [[texto curto do trecho|noteId|cardId]] usando o noteId e cardId fornecidos em REF para que o usuário possa clicar e ir direto ao ponto.]\n');

      final conversationAttachments = <HomeAiAttachment>[
        for (final m in messages) ...m.attachments,
      ];
      if (conversationAttachments.isNotEmpty) {
        final names = conversationAttachments
            .map((a) => '${a.name} (${a.isPdf ? "PDF" : "Imagem"})')
            .join(', ');
        contextBuffer.writeln('[Arquivos anexados na conversa: $names]\n');
      }

      final imagesBase64 = currentAttachments
          .where((a) => a.isImage && a.base64Data != null && a.base64Data!.trim().isNotEmpty)
          .map((a) {
            var raw = a.base64Data!.trim();
            final commaIdx = raw.indexOf(',');
            if (raw.startsWith('data:') && commaIdx != -1) {
              raw = raw.substring(commaIdx + 1);
            }
            return raw.replaceAll(RegExp(r'\s+'), '');
          })
          .where((b64) => b64.isNotEmpty)
          .toList();

      final ragContext =
          contextBuffer.isEmpty ? null : contextBuffer.toString().trim();

      final result = await AiNoteGeneratorService.instance.generateWithPrompt(
        query.isEmpty ? 'Analise os arquivos anexados.' : query,
        ragContext: ragContext,
        imagesBase64: imagesBase64,
        attachments: conversationAttachments,
      );

      if (result.createdNote != null &&
          !referencedTitles.contains(result.createdNote!.title)) {
        referencedTitles.insert(0, result.createdNote!.title);
      }

      // Se o usuário pediu explicitamente para adicionar/editar uma nota fixada
      final lower = query.toLowerCase();
      if ((lower.contains('adicione na nota') ||
              lower.contains('edite a nota') ||
              lower.contains('atualize a nota')) &&
          pinnedNotes.isNotEmpty &&
          result.responseText.isNotEmpty) {
        final edited = await AiNoteEditorService.instance.appendContentToNote(
          note: pinnedNotes.first,
          rawMarkdown: result.responseText,
        );
        onOpenNoteRequested?.call(edited);
      } else if (result.createdNote != null) {
        onOpenNoteRequested?.call(result.createdNote!);
      }

      if (activeToken != _generationToken) return;
      await _appendAssistantReply(
        result.responseText.isNotEmpty
            ? result.responseText
            : 'Não foi possível gerar resposta. Verifique suas chaves de API nas configurações.',
        referencedTitles,
        query,
      );
    } catch (e) {
      if (activeToken != _generationToken) return;
      messages.add(HomeAiMessageItem(
        id: 'ai_err_${DateTime.now().millisecondsSinceEpoch}',
        text: 'Erro ao consultar a IA: $e',
        isUser: false,
        timestamp: DateTime.now(),
      ));
      isProcessing = false;
      notifyListeners();
    }
  }

  Future<void> _appendAssistantReply(
    String text,
    List<String> referencedTitles,
    String query,
  ) async {
    final aiMsg = HomeAiMessageItem(
      id: 'ai_${DateTime.now().millisecondsSinceEpoch}',
      text: text,
      isUser: false,
      timestamp: DateTime.now(),
      referencedNoteTitles: referencedTitles,
    );

    final updatedThread = await AiChatHistoryService.instance.appendMessage(
      threadId: activeThreadId,
      defaultTitle: query.length > 28 ? '${query.substring(0, 28)}...' : query,
      message: AiChatHistoryMessage(
        id: aiMsg.id,
        isUser: false,
        text: aiMsg.text,
        timestamp: aiMsg.timestamp,
        referencedNoteTitles: aiMsg.referencedNoteTitles,
      ),
    );
    globalThreads = AiChatHistoryService.instance.getGlobalThreads();
    FamilySyncController.instance.broadcastHomeAiThreadUpdated(updatedThread.toJson());
    messages.add(aiMsg);
    isProcessing = false;
    notifyListeners();
  }
}
