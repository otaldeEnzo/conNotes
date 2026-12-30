import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../../models/ai_chat_thread_model.dart';

/// Serviço local-first de persistência do histórico de conversas da IA (por nota e global).
class AiChatHistoryService {
  static final AiChatHistoryService instance = AiChatHistoryService._();
  AiChatHistoryService._();

  final Map<String, AiChatThread> _threadsById = {};
  bool _isLoaded = false;
  Timer? _saveDebounce;

  static const String _fileName = 'ai_chat_history.json';
  static const int _maxMessagesPerThread = 120;

  Future<File> _getHistoryFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  /// Carrega o histórico do disco uma única vez.
  Future<void> ensureLoaded() async {
    if (_isLoaded) return;
    _isLoaded = true;
    try {
      final file = await _getHistoryFile();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;

      final decoded = raw.length > 32768
          ? await Isolate.run(() => jsonDecode(raw) as List<dynamic>)
          : jsonDecode(raw) as List<dynamic>;

      for (final item in decoded) {
        final thread = AiChatThread.fromJson(item as Map<String, dynamic>);
        if (thread.id.isNotEmpty) {
          _threadsById[thread.id] = thread;
        }
      }
    } catch (e) {
      debugPrint('[AiChatHistoryService] Erro ao carregar histórico: $e');
    }
  }

  /// Retorna a thread associada a uma nota específica (ou null se não existir).
  AiChatThread? getThreadForNote(String noteId) {
    for (final thread in _threadsById.values) {
      if (thread.noteId == noteId) return thread;
    }
    return null;
  }

  /// Retorna todas as threads globais (Home), ordenadas da mais recente para a mais antiga.
  List<AiChatThread> getGlobalThreads() {
    final globals = _threadsById.values.where((t) => t.isGlobal).toList();
    globals.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return globals;
  }

  /// Adiciona uma mensagem a uma thread existente ou cria uma nova.
  Future<AiChatThread> appendMessage({
    required String threadId,
    String? noteId,
    required String defaultTitle,
    required AiChatHistoryMessage message,
  }) async {
    await ensureLoaded();
    final existing = _threadsById[threadId];
    final currentMessages = List<AiChatHistoryMessage>.from(
      existing?.messages ?? const [],
    )..add(message);

    // Mantém o histórico leve limitando às mensagens mais recentes
    if (currentMessages.length > _maxMessagesPerThread) {
      currentMessages.removeRange(
        0,
        currentMessages.length - _maxMessagesPerThread,
      );
    }

    final updated = (existing ??
            AiChatThread(
              id: threadId,
              noteId: noteId,
              title: defaultTitle,
              updatedAt: DateTime.now(),
            ))
        .copyWith(
      updatedAt: DateTime.now(),
      messages: currentMessages,
    );

    _threadsById[threadId] = updated;
    _scheduleSave();
    return updated;
  }

  /// Mescla uma thread global recebida via sincronização multi-dispositivo (CRDT Union por ID de mensagem).
  Future<AiChatThread?> mergeRemoteThread(AiChatThread remote) async {
    await ensureLoaded();
    if (remote.id.isEmpty) return null;
    final existing = _threadsById[remote.id];
    if (existing == null) {
      _threadsById[remote.id] = remote;
      _scheduleSave();
      return remote;
    }

    final mergedMap = <String, AiChatHistoryMessage>{
      for (final m in existing.messages) m.id: m,
    };
    bool changed = false;
    for (final m in remote.messages) {
      if (!mergedMap.containsKey(m.id)) {
        mergedMap[m.id] = m;
        changed = true;
      }
    }
    if (!changed && !remote.updatedAt.isAfter(existing.updatedAt)) {
      return null;
    }

    final mergedMessages = mergedMap.values.toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    if (mergedMessages.length > _maxMessagesPerThread) {
      mergedMessages.removeRange(0, mergedMessages.length - _maxMessagesPerThread);
    }

    final updated = existing.copyWith(
      title: remote.updatedAt.isAfter(existing.updatedAt) && remote.title.isNotEmpty
          ? remote.title
          : existing.title,
      updatedAt: remote.updatedAt.isAfter(existing.updatedAt)
          ? remote.updatedAt
          : existing.updatedAt,
      messages: mergedMessages,
    );
    _threadsById[remote.id] = updated;
    _scheduleSave();
    return updated;
  }

  /// Remove uma thread específica.
  Future<void> deleteThread(String threadId) async {
    await ensureLoaded();
    _threadsById.remove(threadId);
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 600), _flushToDisk);
  }

  Future<void> _flushToDisk() async {
    try {
      final file = await _getHistoryFile();
      final payload = _threadsById.values.map((t) => t.toJson()).toList();
      final encoded = payload.length > 20
          ? await Isolate.run(() => jsonEncode(payload))
          : jsonEncode(payload);
      await file.writeAsString(encoded, flush: true);
    } catch (e) {
      debugPrint('[AiChatHistoryService] Erro ao salvar histórico: $e');
    }
  }
}
