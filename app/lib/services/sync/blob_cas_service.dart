import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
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
  final Map<String, Set<int>> _receivedChunkIndices = {};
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
    if (!await chunksRoot.exists()) return;

    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    try {
      final entities = await chunksRoot.list().toList();
      for (final entity in entities) {
        if (entity is Directory) {
          final stat = await entity.stat();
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
    if (_blobsDir == null || !await _blobsDir!.exists()) return;

    try {
      final entities = await _blobsDir!.list().toList();
      for (final entity in entities) {
        if (entity is File) {
          final hash = p.basename(entity.path);
          final stat = await entity.stat();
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

  /// Importa bytes brutos (PDF ou imagem Base64 decodificada) para o armazenamento central CAS.
  Future<SyncBlobManifest?> ingestBytes(Uint8List bytes) async {
    if (_blobsDir == null || bytes.isEmpty) return null;

    try {
      final metadataMap = ConnotesNativeBridge.instance.syncSliceBlob(bytes);
      final String blobHash;
      final int sizeBytes;
      final int chunkCount;
      final List<String> chunkHashes;

      if (metadataMap != null && metadataMap['blob_hash'] != null) {
        blobHash = metadataMap['blob_hash'] as String;
        sizeBytes = (metadataMap['size_bytes'] as num?)?.toInt() ?? bytes.length;
        chunkCount = (metadataMap['chunk_count'] as num?)?.toInt() ?? 1;
        chunkHashes = (metadataMap['chunk_hashes'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [];
      } else {
        // Fallback em Dart puro caso símbolos FFI não estejam disponíveis
        blobHash = sha256.convert(bytes).toString();
        sizeBytes = bytes.length;
        chunkCount = (bytes.length / (16 * 1024)).ceil().clamp(1, 1000000);
        chunkHashes = const [];
      }

      final targetFile = File(p.join(_blobsDir!.path, blobHash));
      if (!targetFile.existsSync()) {
        await targetFile.writeAsBytes(bytes, flush: true);
      }

      final manifest = SyncBlobManifest(
        blobHash: blobHash,
        sizeBytes: sizeBytes,
        chunkCount: chunkCount,
        chunkHashes: chunkHashes,
        isCachedLocally: true,
        downloadProgress: 1.0,
      );

      _manifestCache[blobHash] = manifest;
      return manifest;
    } catch (e) {
      debugPrint('[BlobCasService] Erro ao ingerir bytes CAS: $e');
      return null;
    }
  }

  /// Importa um arquivo local pesado (PDF ou imagem), calcula seu hash BLAKE3 no Rust
  /// e o move/copia para o armazenamento central do CAS.
  Future<SyncBlobManifest?> ingestFile(File sourceFile) async {
    if (_blobsDir == null || !sourceFile.existsSync()) return null;

    try {
      final bytes = await sourceFile.readAsBytes();
      return await ingestBytes(bytes);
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

    final received = _receivedChunkIndices.putIfAbsent(blobHash, () {
      return tempDir
          .listSync()
          .whereType<File>()
          .map((f) => int.tryParse(p.basenameWithoutExtension(f.path)))
          .whereType<int>()
          .toSet();
    });
    received.add(chunkIndex);

    // Atualiza progresso
    final progress = (received.length / totalChunks).clamp(0.0, 1.0);
    downloadProgressNotifier.value = {
      ...downloadProgressNotifier.value,
      blobHash: progress,
    };

    if (received.length >= totalChunks) {
      // Todos os blocos chegaram: remonta o arquivo original em streaming (sem carregar tudo na RAM)
      final finalFile = File(p.join(_blobsDir!.path, blobHash));
      final tmpFile = File('${finalFile.path}.tmp');
      final sink = tmpFile.openWrite();
      int totalBytes = 0;
      try {
        for (int i = 0; i < totalChunks; i++) {
          final part = File(p.join(tempDir.path, '$i.part'));
          if (!await part.exists()) {
            await sink.close();
            if (await tmpFile.exists()) await tmpFile.delete();
            return false;
          }
          final chunkBytes = await part.readAsBytes();
          totalBytes += chunkBytes.length;
          sink.add(chunkBytes);
        }
        await sink.flush();
        await sink.close();
        try {
          await tmpFile.rename(finalFile.path);
        } on FileSystemException {
          await tmpFile.copy(finalFile.path);
          if (await tmpFile.exists()) await tmpFile.delete();
        }
      } catch (e) {
        try {
          await sink.close();
        } catch (_) {}
        if (await tmpFile.exists()) {
          try {
            await tmpFile.delete();
          } catch (_) {}
        }
        rethrow;
      }

      // Limpa chunks temporários e índice em memória
      _receivedChunkIndices.remove(blobHash);
      await tempDir.delete(recursive: true);

      _manifestCache[blobHash] = SyncBlobManifest(
        blobHash: blobHash,
        sizeBytes: totalBytes,
        chunkCount: totalChunks,
        isCachedLocally: true,
        downloadProgress: 1.0,
      );

      return true;
    }

    return false;
  }
}
