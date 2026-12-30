import 'dart:convert';
import 'package:crypto/crypto.dart';

class _NoteChunkBuffer {
  final String transferId;
  final String noteId;
  final String expectedHash;
  final int totalChunks;
  final Map<int, String> chunks = {};
  final DateTime createdAt;

  _NoteChunkBuffer({
    required this.transferId,
    required this.noteId,
    required this.expectedHash,
    required this.totalChunks,
  }) : createdAt = DateTime.now();

  bool get isComplete => chunks.length == totalChunks;
}

/// Utilitário para fatiar e remontar snapshots grandes de `noteUpserted` (> 64 KB)
/// ao trafegar por relays Nostr quando não há peer LAN direto disponível.
class SyncNoteChunkService {
  static const int nostrChunkChars = 20 * 1024; // ~20 KB por evento NIP-01
  static const int maxTotalChunks = 512; // Limite defensivo (~10 MB por nota)
  static const Duration bufferTtl = Duration(minutes: 5);

  final Map<String, _NoteChunkBuffer> _buffers = {};

  /// Divide [sealedPayload] em payloads `noteChunk` prontos para envio em relays Nostr.
  List<Map<String, dynamic>> splitSealedNote({
    required String noteId,
    required String sealedPayload,
    int chunkSize = nostrChunkChars,
  }) {
    final hash = sha256.convert(utf8.encode(sealedPayload)).toString();
    final totalChunks = (sealedPayload.length / chunkSize).ceil();
    if (totalChunks <= 0 || totalChunks > maxTotalChunks) {
      return const [];
    }

    final transferId = '${noteId}_${hash.substring(0, 12)}';
    final result = <Map<String, dynamic>>[];
    for (int i = 0; i < totalChunks; i++) {
      final start = i * chunkSize;
      final end = (start + chunkSize < sealedPayload.length)
          ? start + chunkSize
          : sealedPayload.length;
      result.add({
        'transfer_id': transferId,
        'note_id': noteId,
        'payload_hash': hash,
        'chunk_index': i,
        'total_chunks': totalChunks,
        'chunk_data': sealedPayload.substring(start, end),
      });
    }
    return result;
  }

  /// Armazena um `noteChunk` recebido e retorna o `sealedPayload` completo quando validado.
  String? addChunk(Map<String, dynamic> payload) {
    _pruneExpired();

    final transferId = payload['transfer_id'] as String?;
    final noteId = payload['note_id'] as String?;
    final expectedHash = payload['payload_hash'] as String?;
    final chunkIndex = (payload['chunk_index'] as num?)?.toInt();
    final totalChunks = (payload['total_chunks'] as num?)?.toInt();
    final chunkData = payload['chunk_data'] as String?;

    if (transferId == null ||
        transferId.isEmpty ||
        noteId == null ||
        noteId.isEmpty ||
        expectedHash == null ||
        expectedHash.length != 64 ||
        chunkIndex == null ||
        totalChunks == null ||
        chunkData == null ||
        totalChunks <= 0 ||
        totalChunks > maxTotalChunks ||
        chunkIndex < 0 ||
        chunkIndex >= totalChunks) {
      return null;
    }

    final buffer = _buffers.putIfAbsent(
      transferId,
      () => _NoteChunkBuffer(
        transferId: transferId,
        noteId: noteId,
        expectedHash: expectedHash,
        totalChunks: totalChunks,
      ),
    );

    if (buffer.totalChunks != totalChunks || buffer.expectedHash != expectedHash) {
      _buffers.remove(transferId);
      return null;
    }

    buffer.chunks[chunkIndex] = chunkData;
    if (!buffer.isComplete) return null;

    _buffers.remove(transferId);
    final assembled = StringBuffer();
    for (int i = 0; i < totalChunks; i++) {
      final part = buffer.chunks[i];
      if (part == null) return null;
      assembled.write(part);
    }

    final fullPayload = assembled.toString();
    final actualHash = sha256.convert(utf8.encode(fullPayload)).toString();
    if (actualHash != expectedHash) {
      return null;
    }
    return fullPayload;
  }

  void _pruneExpired() {
    final cutoff = DateTime.now().subtract(bufferTtl);
    _buffers.removeWhere((_, buf) => buf.createdAt.isBefore(cutoff));
  }
}
