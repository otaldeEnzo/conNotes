import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import '../models/split_media_item_model.dart';

/// Gerencia a cópia local e extração de metadados das mídias anexadas a notas de Tela Dividida.
class SplitMediaStorageService {
  SplitMediaStorageService._();
  static final SplitMediaStorageService instance = SplitMediaStorageService._();

  /// Retorna o diretório gerenciado para armazenar mídias de uma nota específica.
  Future<Directory> getNoteMediaDirectory(String noteId, {String? noteFilePath}) async {
    Directory baseDir;
    if (noteFilePath != null && noteFilePath.isNotEmpty) {
      baseDir = Directory(p.join(p.dirname(noteFilePath), '.connotes_media', noteId));
    } else {
      final supportDir = await getApplicationSupportDirectory();
      baseDir = Directory(p.join(supportDir.path, 'split_media', noteId));
    }
    if (!await baseDir.exists()) {
      await baseDir.create(recursive: true);
    }
    return baseDir;
  }

  /// Importa um arquivo local para o diretório gerenciado da nota e cria o [SplitMediaItemModel].
  Future<SplitMediaItemModel> importMediaFile({
    required String sourcePath,
    required String noteId,
    required int orderIndex,
    String? noteFilePath,
  }) async {
    final sourceFile = File(sourcePath);
    final mediaType = SplitMediaType.fromExtension(sourcePath);
    final originalName = p.basename(sourcePath);
    final mediaId = 'media_${DateTime.now().microsecondsSinceEpoch}';

    final destDir = await getNoteMediaDirectory(noteId, noteFilePath: noteFilePath);
    final destFileName = '${mediaId}_$originalName';
    final destPath = p.join(destDir.path, destFileName);

    String finalPath = sourcePath;
    if (await sourceFile.exists()) {
      await sourceFile.copy(destPath);
      finalPath = destPath;
    }

    int totalPages = 1;
    if (mediaType == SplitMediaType.pdf && await File(finalPath).exists()) {
      try {
        final pdfDoc = await PdfDocument.openFile(finalPath);
        totalPages = pdfDoc.pages.length.clamp(1, 99999);
        await pdfDoc.dispose();
      } catch (_) {
        totalPages = 1;
      }
    }

    return SplitMediaItemModel(
      id: mediaId,
      type: mediaType,
      title: p.basenameWithoutExtension(sourcePath),
      localPath: finalPath,
      orderIndex: orderIndex,
      totalPages: totalPages,
      lastPageIndex: 0,
    );
  }
}
