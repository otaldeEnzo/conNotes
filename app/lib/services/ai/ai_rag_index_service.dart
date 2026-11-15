import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import '../../models/ai_rag_settings.dart';
import '../../widgets/note_models.dart';
import '../../widgets/settings_models.dart';
import 'handwriting_indexer_service.dart';

/// Motor híbrido de RAG (BM25 Local + Embeddings Opcionais na Nuvem) com indexação debounced.
class AiRagIndexService {
  static final AiRagIndexService instance = AiRagIndexService._();
  AiRagIndexService._();

  final Map<String, List<AiRagChunk>> _chunksByNoteId = {};
  final Map<String, int> _noteHashById = {};
  final Map<String, Timer> _debounceByNoteId = {};
  AiRagMode _mode = AiRagMode.localBm25;

  AiRagMode get mode => _mode;
  void setMode(AiRagMode value) => _mode = value;

  int get indexedNotesCount => _chunksByNoteId.length;
  int get indexedChunksCount =>
      _chunksByNoteId.values.fold(0, (sum, list) => sum + list.length);

  Future<void> reindexAll(
    List<NoteDocument> notes, {
    AppSettingsState? settings,
  }) async {
    _noteHashById.clear();
    _chunksByNoteId.clear();
    await ensureWorkspaceIndexed(notes, settings: settings);
  }

  /// Agenda a indexação incremental de uma única nota (3s de debounce).
  void scheduleNoteIndex(NoteDocument note, {AppSettingsState? settings}) {
    _debounceByNoteId[note.id]?.cancel();
    _debounceByNoteId[note.id] = Timer(const Duration(seconds: 3), () {
      indexNoteNow(note, settings: settings);
    });
  }

  /// Indexa imediatamente uma nota caso seu conteúdo tenha mudado.
  Future<void> indexNoteNow(
    NoteDocument note, {
    AppSettingsState? settings,
  }) async {
    final rawText = _extractNoteText(note);
    final hash = rawText.hashCode;
    if (_noteHashById[note.id] == hash && _chunksByNoteId.containsKey(note.id)) {
      return;
    }
    _noteHashById[note.id] = hash;

    final noteId = note.id;
    final noteTitle = note.title;
    final chunks = await Isolate.run(
      () => _buildChunksIsolate(noteId, noteTitle, rawText),
    );

    if (_mode == AiRagMode.cloudHybrid && settings != null) {
      final enriched = <AiRagChunk>[];
      for (final chunk in chunks) {
        final emb = await _fetchEmbeddingIfConfigured(chunk.content, settings);
        enriched.add(chunk.copyWith(embedding: emb));
      }
      _chunksByNoteId[note.id] = enriched;
    } else {
      _chunksByNoteId[note.id] = chunks;
    }
  }

  /// Indexa uma lista de notas sob demanda (apenas as que mudaram).
  Future<void> ensureWorkspaceIndexed(
    List<NoteDocument> notes, {
    AppSettingsState? settings,
  }) async {
    for (final note in notes) {
      await indexNoteNow(note, settings: settings);
    }
  }

  /// Busca os top-K trechos mais relevantes em todo o workspace.
  Future<List<AiRagSearchResult>> search(
    String query, {
    int topK = 4,
    AppSettingsState? settings,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || _chunksByNoteId.isEmpty) return const [];

    List<double>? queryEmbedding;
    if (_mode == AiRagMode.cloudHybrid && settings != null) {
      queryEmbedding = await _fetchEmbeddingIfConfigured(trimmed, settings);
    }

    final allChunks = _chunksByNoteId.values.expand((c) => c).toList();
    return Isolate.run(
      () => _rankChunksIsolate(allChunks, trimmed, queryEmbedding, topK),
    );
  }

  String _extractNoteText(NoteDocument note) {
    final buffer = StringBuffer();
    buffer.writeln(note.title);
    for (final card in note.cards) {
      if (card.content.trim().isNotEmpty) {
        buffer.writeln(card.content.trim());
      }
    }
    final handwriting =
        HandwritingIndexerService.instance.getRecognizedText(note.id);
    if (handwriting.isNotEmpty) {
      buffer.writeln(handwriting);
    }
    return buffer.toString();
  }

  Future<List<double>?> _fetchEmbeddingIfConfigured(
    String text,
    AppSettingsState settings,
  ) async {
    try {
      if (settings.enableGemini &&
          settings.geminiApiKey.trim().startsWith('AIzaSy')) {
        final key = settings.geminiApiKey.trim();
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/text-embedding-004:embedContent?key=$key',
        );
        final res = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'content': {
                  'parts': [
                    {'text': text}
                  ]
                }
              }),
            )
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          final map = jsonDecode(res.body) as Map<String, dynamic>;
          final values =
              (map['embedding'] as Map<String, dynamic>?)?['values'] as List?;
          return values?.map((e) => (e as num).toDouble()).toList();
        }
      }
    } catch (_) {}
    return null;
  }

  static List<AiRagChunk> _buildChunksIsolate(
    String noteId,
    String noteTitle,
    String fullText,
  ) {
    final cleaned = fullText.trim();
    if (cleaned.isEmpty) return const [];
    const maxLen = 450;
    final paragraphs = cleaned.split(RegExp(r'\n+'));
    final chunks = <AiRagChunk>[];
    final current = StringBuffer();
    int idx = 0;

    void flush() {
      final text = current.toString().trim();
      if (text.isEmpty) return;
      chunks.add(AiRagChunk(
        chunkId: '${noteId}_$idx',
        noteId: noteId,
        noteTitle: noteTitle,
        content: text,
        contentHash: text.hashCode,
      ));
      idx++;
      current.clear();
    }

    for (final p in paragraphs) {
      if (current.length + p.length > maxLen && current.isNotEmpty) {
        flush();
      }
      current.writeln(p);
    }
    flush();
    return chunks;
  }

  static List<AiRagSearchResult> _rankChunksIsolate(
    List<AiRagChunk> chunks,
    String query,
    List<double>? queryEmbedding,
    int topK,
  ) {
    final queryTerms = _tokenize(query);
    if (queryTerms.isEmpty) return const [];

    final docTokens = <List<String>>[];
    final df = <String, int>{};
    double totalLen = 0;

    for (final chunk in chunks) {
      final tokens = _tokenize('${chunk.noteTitle} ${chunk.content}');
      docTokens.add(tokens);
      totalLen += tokens.length;
      for (final unique in tokens.toSet()) {
        df[unique] = (df[unique] ?? 0) + 1;
      }
    }

    final avgDl = chunks.isEmpty ? 1.0 : totalLen / chunks.length;
    const k1 = 1.5;
    const b = 0.75;
    final n = chunks.length;

    final results = <AiRagSearchResult>[];
    for (int i = 0; i < chunks.length; i++) {
      final chunk = chunks[i];
      final tokens = docTokens[i];
      if (tokens.isEmpty) continue;

      final tf = <String, int>{};
      for (final t in tokens) {
        tf[t] = (tf[t] ?? 0) + 1;
      }

      double bm25 = 0.0;
      for (final q in queryTerms) {
        final f = tf[q] ?? 0;
        if (f == 0) continue;
        final nq = df[q] ?? 0;
        final idf = math.log(1.0 + (n - nq + 0.5) / (nq + 0.5));
        final num = f * (k1 + 1.0);
        final den = f + k1 * (1.0 - b + b * (tokens.length / avgDl));
        bm25 += idf * (num / den);
      }

      // Bônus se o termo aparece diretamente no título da nota
      final lowerTitle = chunk.noteTitle.toLowerCase();
      for (final q in queryTerms) {
        if (lowerTitle.contains(q)) {
          bm25 += 1.5;
        }
      }

      double finalScore = bm25;
      if (queryEmbedding != null && chunk.embedding != null) {
        final cos = _cosineSimilarity(queryEmbedding, chunk.embedding!);
        finalScore = (bm25 * 0.6) + (cos * 4.0);
      }

      if (finalScore > 0.05) {
        results.add(AiRagSearchResult(chunk: chunk, score: finalScore));
      }
    }

    results.sort((a, b) => b.score.compareTo(a.score));
    return results.take(topK).toList();
  }

  static List<String> _tokenize(String input) {
    return input
        .toLowerCase()
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((t) => t.length >= 2)
        .toList();
  }

  static double _cosineSimilarity(List<double> a, List<double> b) {
    final len = math.min(a.length, b.length);
    if (len == 0) return 0.0;
    double dot = 0.0, normA = 0.0, normB = 0.0;
    for (int i = 0; i < len; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA == 0.0 || normB == 0.0) return 0.0;
    return dot / (math.sqrt(normA) * math.sqrt(normB));
  }
}
