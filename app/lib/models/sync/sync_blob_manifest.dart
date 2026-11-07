/// Representa os metadados de um anexo no Content-Addressed Storage (CAS)
class SyncBlobManifest {
  final String blobHash;
  final int sizeBytes;
  final int chunkCount;
  final List<String> chunkHashes;
  final bool isCachedLocally;
  final double downloadProgress;

  const SyncBlobManifest({
    required this.blobHash,
    required this.sizeBytes,
    required this.chunkCount,
    this.chunkHashes = const [],
    this.isCachedLocally = false,
    this.downloadProgress = 0.0,
  });

  factory SyncBlobManifest.fromJson(Map<String, dynamic> json) {
    return SyncBlobManifest(
      blobHash: json['blob_hash'] as String? ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      chunkCount: (json['chunk_count'] as num?)?.toInt() ?? 0,
      chunkHashes: (json['chunk_hashes'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      isCachedLocally: json['is_cached_locally'] as bool? ?? false,
      downloadProgress:
          (json['download_progress'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'blob_hash': blobHash,
      'size_bytes': sizeBytes,
      'chunk_count': chunkCount,
      'chunk_hashes': chunkHashes,
      'is_cached_locally': isCachedLocally,
      'download_progress': downloadProgress,
    };
  }

  SyncBlobManifest copyWith({
    String? blobHash,
    int? sizeBytes,
    int? chunkCount,
    List<String>? chunkHashes,
    bool? isCachedLocally,
    double? downloadProgress,
  }) {
    return SyncBlobManifest(
      blobHash: blobHash ?? this.blobHash,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      chunkCount: chunkCount ?? this.chunkCount,
      chunkHashes: chunkHashes ?? this.chunkHashes,
      isCachedLocally: isCachedLocally ?? this.isCachedLocally,
      downloadProgress: downloadProgress ?? this.downloadProgress,
    );
  }
}
