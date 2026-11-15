/// Modo de busca semântica (RAG) escolhido pelo usuário.
enum AiRagMode {
  localBm25,
  cloudHybrid;

  String get label {
    switch (this) {
      case AiRagMode.localBm25:
        return 'Local (BM25 Offline)';
      case AiRagMode.cloudHybrid:
        return 'Híbrido (Local + Embeddings na Nuvem)';
    }
  }
}

/// Bloco de texto indexado de uma nota ou PDF.
class AiRagChunk {
  final String chunkId;
  final String noteId;
  final String noteTitle;
  final String content;
  final int contentHash;
  final List<double>? embedding;

  const AiRagChunk({
    required this.chunkId,
    required this.noteId,
    required this.noteTitle,
    required this.content,
    required this.contentHash,
    this.embedding,
  });

  AiRagChunk copyWith({List<double>? embedding}) {
    return AiRagChunk(
      chunkId: chunkId,
      noteId: noteId,
      noteTitle: noteTitle,
      content: content,
      contentHash: contentHash,
      embedding: embedding ?? this.embedding,
    );
  }

  Map<String, dynamic> toJson() => {
        'chunkId': chunkId,
        'noteId': noteId,
        'noteTitle': noteTitle,
        'content': content,
        'contentHash': contentHash,
        if (embedding != null) 'embedding': embedding,
      };

  factory AiRagChunk.fromJson(Map<String, dynamic> json) {
    return AiRagChunk(
      chunkId: json['chunkId'] as String? ?? '',
      noteId: json['noteId'] as String? ?? '',
      noteTitle: json['noteTitle'] as String? ?? '',
      content: json['content'] as String? ?? '',
      contentHash: json['contentHash'] as int? ?? 0,
      embedding: (json['embedding'] as List<dynamic>?)
          ?.map((e) => (e as num).toDouble())
          .toList(),
    );
  }
}

/// Resultado ranqueado retornado pelo motor de RAG.
class AiRagSearchResult {
  final AiRagChunk chunk;
  final double score;

  const AiRagSearchResult({
    required this.chunk,
    required this.score,
  });
}
