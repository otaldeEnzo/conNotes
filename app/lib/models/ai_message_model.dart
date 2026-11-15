import 'package:flutter/foundation.dart';

enum AiMessageRole {
  user,
  assistant,
  system,
}

enum InferredCardType {
  stemText,
  mermaidDiagram,
  plotGraph,
  codeBlock,
}

/// Dados transportados durante o arrasto de uma mídia gerada pela IA (Mermaid, SVG ou Imagem)
class AiMediaDragData {
  final String mediaType; // 'mermaid' | 'svg' | 'image'
  final String rawContent;
  final String title;

  const AiMediaDragData({
    required this.mediaType,
    required this.rawContent,
    required this.title,
  });
}

/// Ação contextual sugerida pela IA abaixo da resposta
class AiDynamicAction {
  final String id;
  final String label;
  final String iconName;

  const AiDynamicAction({
    required this.id,
    required this.label,
    required this.iconName,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'label': label,
      'iconName': iconName,
    };
  }

  factory AiDynamicAction.fromJson(Map<String, dynamic> json) {
    return AiDynamicAction(
      id: json['id'] as String? ?? '',
      label: json['label'] as String? ?? '',
      iconName: json['iconName'] as String? ?? '',
    );
  }
}

/// Modelo de mensagem no histórico do chat da IA
class AiMessage {
  final String id;
  final AiMessageRole role;
  final String content;
  final DateTime timestamp;
  final bool isStreaming;
  final String? modelName;
  final String? errorMessage;
  final List<AiDynamicAction> dynamicActions;
  final List<String> attachedImagesBase64;

  const AiMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.timestamp,
    this.isStreaming = false,
    this.modelName,
    this.errorMessage,
    this.dynamicActions = const [],
    this.attachedImagesBase64 = const [],
  });

  AiMessage copyWith({
    String? id,
    AiMessageRole? role,
    String? content,
    DateTime? timestamp,
    bool? isStreaming,
    String? modelName,
    String? errorMessage,
    List<AiDynamicAction>? dynamicActions,
    List<String>? attachedImagesBase64,
  }) {
    return AiMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      timestamp: timestamp ?? this.timestamp,
      isStreaming: isStreaming ?? this.isStreaming,
      modelName: modelName ?? this.modelName,
      errorMessage: errorMessage ?? this.errorMessage,
      dynamicActions: dynamicActions ?? this.dynamicActions,
      attachedImagesBase64: attachedImagesBase64 ?? this.attachedImagesBase64,
    );
  }

  /// Identifica automaticamente o melhor tipo de Card para o Drag and Drop no Canvas
  InferredCardType get inferredCardType {
    if (content.contains('```mermaid')) {
      return InferredCardType.mermaidDiagram;
    }
    if (content.contains('```python') ||
        content.contains('```dart') ||
        content.contains('```cpp') ||
        content.contains('```rust')) {
      return InferredCardType.codeBlock;
    }
    if (content.contains('f(x)') && content.contains('plot')) {
      return InferredCardType.plotGraph;
    }
    return InferredCardType.stemText;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'role': role.name,
      'content': content,
      'timestamp': timestamp.toIso8601String(),
      'isStreaming': isStreaming,
      'modelName': modelName,
      'errorMessage': errorMessage,
      'dynamicActions': dynamicActions.map((a) => a.toJson()).toList(),
      if (attachedImagesBase64.isNotEmpty)
        'attachedImagesBase64': attachedImagesBase64,
    };
  }

  factory AiMessage.fromJson(Map<String, dynamic> json) {
    return AiMessage(
      id: json['id'] as String? ?? UniqueKey().toString(),
      role: AiMessageRole.values.firstWhere(
        (r) => r.name == json['role'],
        orElse: () => AiMessageRole.assistant,
      ),
      content: json['content'] as String? ?? '',
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse(json['timestamp'] as String) ?? DateTime.now()
          : DateTime.now(),
      isStreaming: json['isStreaming'] as bool? ?? false,
      modelName: json['modelName'] as String?,
      errorMessage: json['errorMessage'] as String?,
      dynamicActions: (json['dynamicActions'] as List<dynamic>?)
              ?.map((a) => AiDynamicAction.fromJson(Map<String, dynamic>.from(a as Map)))
              .toList() ??
          const [],
      attachedImagesBase64: (json['attachedImagesBase64'] as List<dynamic>?)
              ?.cast<String>() ??
          const [],
    );
  }
}
