import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../ffi/native_bridge.dart';
import '../../models/sync/sync_blob_manifest.dart';

/// Serviço de gerenciamento de Content-Addressed Storage (CAS) para PDFs e imagens
class BlobCasService {
  static final BlobCasService instance = BlobCasService._internal();
  BlobCasService._internal();

  String? _workspacePath;
  Directory? _blobsDir;

  final Map<String, SyncBlobManifest> _manifestCache = {};
  final ValueNotifier<Map<String, double>> downloadProgressNotifier = ValueNotifier({});

  /// Inicializa o diretório local de blobs em `<workspace>/.sync/blobs/`
  Future<void> init(String workspacePath) async {
    _workspacePath = workspacePath;
    final syncDir = Directory(p.join(workspacePath, '.sync'));
    if (!syncDir.existsSync()) {
      await syncDir.create(recursive: true);
    }

    _blobsDir = Directory(p.join(syncDir.path, 'blobs'));
    if (!_blobsDir!.existsSync()) {
      await _blobsDir!.create(recursive: true);
    }

    // Carrega cache de blobs locais e limpa chunks órfãos > 24h
    await _cleanupStaleChunks();
    await _indexLocalBlobs();
  }

  Future<void> _cleanupStaleChunks() async {
    if (_blobsDir == null) return;
    final chunksRoot = Directory(p.join(_blobsDir!.path, '.chunks'));
    if (!chunksRoot.existsSync()) return;

    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    try {
      for (final entity in chunksRoot.listSync()) {
        if (entity is Directory) {
          final stat = entity.statSync();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete(recursive: true);
          }
        }
      }
    } catch (e) {
      debugPrint('[BlobCasService] Erro ao limpar chunks órfãos: $e');
    }
  }

  Future<void> _indexLocalBlobs() async {
    if (_blobsDir == null || !_blobsDir!.existsSync()) return;

    try {
      final entities = _blobsDir!.listSync();
      for (final entity in entities) {
        if (entity is File) {
          final hash = p.basename(entity.path);
          final stat = entity.statSync();
          _manifestCache[hash] = SyncBlobManifest(
            blobHash: hash,
            sizeBytes: stat.size,
            chunkCount: (stat.size / (64 * 1024)).ceil(),
            isCachedLocally: true,
            downloadProgress: 1.0,
          );
        }
      }
    } catch (e) {
      debugPrint('[BlobCasService] Erro ao indexar blobs: $e');
    }
  }

  /// Importa um arquivo local pesado (PDF ou imagem), calcula seu hash BLAKE3 no Rust
  /// e o move/copia para o armazenamento central do CAS.
  Future<SyncBlobManifest?> ingestFile(File sourceFile) async {
    if (_blobsDir == null || !sourceFile.existsSync()) return null;

    try {
      final bytes = await sourceFile.readAsBytes();
      final metadataMap = ConnotesNativeBridge.instance.syncSliceBlob(bytes);
      if (metadataMap == null) return null;

      final blobHash = metadataMap['blob_hash'] as String;
      final targetFile = File(p.join(_blobsDir!.path, blobHash));

      if (!targetFile.existsSync()) {
        await targetFile.writeAsBytes(bytes, flush: true);
      }

      final manifest = SyncBlobManifest(
        blobHash: blobHash,
        sizeBytes: (metadataMap['size_bytes'] as num?)?.toInt() ?? bytes.length,
        chunkCount: (metadataMap['chunk_count'] as num?)?.toInt() ?? 1,
        chunkHashes: (metadataMap['chunk_hashes'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        isCachedLocally: true,
        downloadProgress: 1.0,
      );

      _manifestCache[blobHash] = manifest;
      return manifest;
    } catch (e) {
      debugPrint('[BlobCasService] Erro ao ingerir arquivo CAS: $e');
      return null;
    }
  }

  /// Retorna o File local se o anexo estiver presente no cache do aparelho
  File? getBlobFile(String blobHash) {
    if (_blobsDir == null) return null;
    final file = File(p.join(_blobsDir!.path, blobHash));
    return file.existsSync() ? file : null;
  }

  /// Verifica se um anexo já foi baixado
  bool hasBlob(String blobHash) {
    return getBlobFile(blobHash) != null;
  }

  /// Retorna os metadados em cache ou cria um registro pendente de download
  SyncBlobManifest getManifest(String blobHash, {int sizeBytes = 0}) {
    return _manifestCache[blobHash] ??
        SyncBlobManifest(
          blobHash: blobHash,
          sizeBytes: sizeBytes,
          chunkCount: (sizeBytes / (64 * 1024)).ceil(),
          isCachedLocally: hasBlob(blobHash),
          downloadProgress: hasBlob(blobHash) ? 1.0 : 0.0,
        );
  }

  /// Salva um chunk recebido da rede e remonta o arquivo quando todos chegarem
  Future<bool> saveChunkAndCheckComplete({
    required String blobHash,
    required int chunkIndex,
    required int totalChunks,
    required Uint8List chunkData,
  }) async {
    if (_blobsDir == null) return false;

    final tempDir = Directory(p.join(_blobsDir!.path, '.chunks', blobHash));
    if (!tempDir.existsSync()) {
      await tempDir.create(recursive: true);
    }

    final chunkFile = File(p.join(tempDir.path, '$chunkIndex.part'));
    await chunkFile.writeAsBytes(chunkData, flush: true);

    // Atualiza progresso
    final parts = tempDir.listSync().whereType<File>().toList();
    final progress = parts.length / totalChunks;
    downloadProgressNotifier.value = {
      ...downloadProgressNotifier.value,
      blobHash: progress,
    };

    if (parts.length >= totalChunks) {
      // Todos os blocos chegaram: remonta o arquivo original
      final finalBuffer = <int>[];
      for (int i = 0; i < totalChunks; i++) {
        final part = File(p.join(tempDir.path, '$i.part'));
        if (part.existsSync()) {
          finalBuffer.addAll(await part.readAsBytes());
        } else {
          return false;
        }
      }

      final finalFile = File(p.join(_blobsDir!.path, blobHash));
      await finalFile.writeAsBytes(finalBuffer, flush: true);

      // Limpa chunks temporários
      await tempDir.delete(recursive: true);

      _manifestCache[blobHash] = SyncBlobManifest(
        blobHash: blobHash,
        sizeBytes: finalBuffer.length,
        chunkCount: totalChunks,
        isCachedLocally: true,
        downloadProgress: 1.0,
      );

      return true;
    }

    return false;
  }
}
