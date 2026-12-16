/// Tipos de mídia suportados na nota de Tela Dividida.
enum SplitMediaType {
  pdf,
  image,
  video,
  audio,
  other;

  /// Infere o tipo de mídia a partir da extensão do arquivo.
  static SplitMediaType fromExtension(String pathOrName) {
    final lower = pathOrName.toLowerCase();
    if (lower.endsWith('.pdf')) return SplitMediaType.pdf;
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp')) {
      return SplitMediaType.image;
    }
    if (lower.endsWith('.mp4') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.avi')) {
      return SplitMediaType.video;
    }
    if (lower.endsWith('.mp3') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.ogg') ||
        lower.endsWith('.flac')) {
      return SplitMediaType.audio;
    }
    return SplitMediaType.other;
  }

  /// Ícone SVG correspondente ao tipo de mídia.
  String get svgIconName => switch (this) {
        SplitMediaType.pdf => 'file',
        SplitMediaType.image => 'image',
        SplitMediaType.video => 'play',
        SplitMediaType.audio => 'volume_2',
        SplitMediaType.other => 'file',
      };
}

/// Representa um item de mídia anexado a uma nota de Tela Dividida.
class SplitMediaItemModel {
  final String id;
  final SplitMediaType type;
  String title;
  String localPath;
  int orderIndex;
  int totalPages;
  int lastPageIndex;
  int lastPositionMs;
  final DateTime addedAt;

  SplitMediaItemModel({
    required this.id,
    required this.type,
    required this.title,
    required this.localPath,
    required this.orderIndex,
    this.totalPages = 1,
    this.lastPageIndex = 0,
    this.lastPositionMs = 0,
    DateTime? addedAt,
  }) : addedAt = addedAt ?? DateTime.now();

  bool get isPaginated => type == SplitMediaType.pdf;

  SplitMediaItemModel copyWith({
    String? id,
    SplitMediaType? type,
    String? title,
    String? localPath,
    int? orderIndex,
    int? totalPages,
    int? lastPageIndex,
    int? lastPositionMs,
    DateTime? addedAt,
  }) {
    return SplitMediaItemModel(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      localPath: localPath ?? this.localPath,
      orderIndex: orderIndex ?? this.orderIndex,
      totalPages: totalPages ?? this.totalPages,
      lastPageIndex: lastPageIndex ?? this.lastPageIndex,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      addedAt: addedAt ?? this.addedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type.name,
      'title': title,
      'localPath': localPath,
      'orderIndex': orderIndex,
      'totalPages': totalPages,
      'lastPageIndex': lastPageIndex,
      'lastPositionMs': lastPositionMs,
      'addedAt': addedAt.toIso8601String(),
    };
  }

  factory SplitMediaItemModel.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'] as String? ?? 'other';
    final parsedType = SplitMediaType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => SplitMediaType.other,
    );
    return SplitMediaItemModel(
      id: json['id'] as String? ?? 'media_${DateTime.now().microsecondsSinceEpoch}',
      type: parsedType,
      title: json['title'] as String? ?? 'Mídia',
      localPath: json['localPath'] as String? ?? '',
      orderIndex: (json['orderIndex'] as num?)?.toInt() ?? 0,
      totalPages: ((json['totalPages'] as num?)?.toInt() ?? 1).clamp(1, 99999),
      lastPageIndex: ((json['lastPageIndex'] as num?)?.toInt() ?? 0).clamp(0, 99998),
      lastPositionMs: (json['lastPositionMs'] as num?)?.toInt() ?? 0,
      addedAt: DateTime.tryParse(json['addedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
