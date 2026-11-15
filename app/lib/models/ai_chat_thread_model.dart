/// Mensagem serializável de uma thread de chat da IA (sem payloads binários pesados).
class AiChatHistoryMessage {
  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final String? modelId;
  final List<String> referencedNoteTitles;

  const AiChatHistoryMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.modelId,
    this.referencedNoteTitles = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'isUser': isUser,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
        if (modelId != null) 'modelId': modelId,
        if (referencedNoteTitles.isNotEmpty)
          'referencedNoteTitles': referencedNoteTitles,
      };

  factory AiChatHistoryMessage.fromJson(Map<String, dynamic> json) {
    return AiChatHistoryMessage(
      id: json['id'] as String? ?? '',
      isUser: json['isUser'] as bool? ?? false,
      text: json['text'] as String? ?? '',
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
      modelId: json['modelId'] as String?,
      referencedNoteTitles:
          (json['referencedNoteTitles'] as List<dynamic>?)?.cast<String>() ??
              const [],
    );
  }
}

/// Thread de conversa persistente vinculada a uma nota (`noteId != null`) ou global (`noteId == null`).
class AiChatThread {
  final String id;
  final String? noteId;
  final String title;
  final DateTime updatedAt;
  final List<AiChatHistoryMessage> messages;

  const AiChatThread({
    required this.id,
    this.noteId,
    required this.title,
    required this.updatedAt,
    this.messages = const [],
  });

  bool get isGlobal => noteId == null || noteId!.isEmpty;

  AiChatThread copyWith({
    String? title,
    DateTime? updatedAt,
    List<AiChatHistoryMessage>? messages,
  }) {
    return AiChatThread(
      id: id,
      noteId: noteId,
      title: title ?? this.title,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (noteId != null) 'noteId': noteId,
        'title': title,
        'updatedAt': updatedAt.toIso8601String(),
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory AiChatThread.fromJson(Map<String, dynamic> json) {
    final rawMsgs = json['messages'] as List<dynamic>? ?? const [];
    return AiChatThread(
      id: json['id'] as String? ?? '',
      noteId: json['noteId'] as String?,
      title: json['title'] as String? ?? 'Conversa',
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      messages: rawMsgs
          .map((e) => AiChatHistoryMessage.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
