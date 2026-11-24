import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Gerencia o diretorio local e download seguro sob demanda de modelos ONNX
/// para HWR matematico via `path_provider` (streaming, .part atomico e allowlist HTTPS).
class MathHwrModelManager {
  MathHwrModelManager._();
  static final MathHwrModelManager instance = MathHwrModelManager._();

  static const String _relativeSubdir = 'models/math_hwr_p2t_1_5';
  static const int _maxFileBytes = 350 * 1024 * 1024;
  static const int _minValidBytes = 1024;
  static const Duration _chunkTimeout = Duration(seconds: 120);

  static const Map<String, String> _modelUrls = {
    'encoder.onnx':
        'https://huggingface.co/breezedeus/pix2text-mfr-1.5/resolve/main/encoder_model.onnx',
    'decoder.onnx':
        'https://huggingface.co/breezedeus/pix2text-mfr-1.5/resolve/main/decoder_model.onnx',
    'tokenizer.json':
        'https://huggingface.co/breezedeus/pix2text-mfr-1.5/resolve/main/tokenizer.json',
  };

  static bool isAllowedModelUri(Uri uri) {
    if (uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'huggingface.co' ||
        host.endsWith('.huggingface.co') ||
        host.endsWith('.hf.co') ||
        host.endsWith('.xethub.hf.co');
  }

  Future<String?> getModelDirectoryPath() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final modelDir = Directory(p.join(supportDir.path, 'models', 'math_hwr_p2t_1_5'));
      if (!await modelDir.exists()) {
        await modelDir.create(recursive: true);
      }
      return modelDir.path;
    } catch (_) {
      return null;
    }
  }

  Future<bool> isOnnxModelInstalled() async {
    final dirPath = await getModelDirectoryPath();
    if (dirPath == null) return false;
    for (final name in _modelUrls.keys) {
      final file = File(p.join(dirPath, name));
      if (!await file.exists()) return false;
      if (await file.length() <= _minValidBytes) return false;
    }
    await _ensureProfileMetadata(dirPath);
    return true;
  }

  Future<void> _ensureProfileMetadata(String dirPath) async {
    try {
      final profileFile = File(p.join(dirPath, 'model_profile.json'));
      if (!await profileFile.exists()) {
        await profileFile.writeAsString('{"profile":"pix2text_mfr"}');
      }
    } catch (_) {}
  }

  Future<bool> downloadModel({
    void Function(double progress, String status)? onProgress,
  }) async {
    final dirPath = await getModelDirectoryPath();
    if (dirPath == null) return false;

    final client = http.Client();
    try {
      final entries = _modelUrls.entries.toList();
      for (int i = 0; i < entries.length; i++) {
        final fileName = entries[i].key;
        final uri = Uri.parse(entries[i].value);
        if (!isAllowedModelUri(uri)) return false;

        final targetPath = p.join(dirPath, fileName);
        final partFile = File('$targetPath.part');
        if (await partFile.exists()) {
          await partFile.delete();
        }

        onProgress?.call(i / entries.length, 'Conectando para $fileName...');
        final ok = await _streamToPartFile(
          client: client,
          uri: uri,
          partFile: partFile,
          onChunk: (received, total) {
            final fileFrac = (total != null && total > 0)
                ? (received / total).clamp(0.0, 1.0)
                : 0.5;
            final overall = (i + fileFrac) / entries.length;
            final mb = (received / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call(overall, 'Baixando $fileName ($mb MB)...');
          },
        );

        if (!ok || await partFile.length() <= _minValidBytes) {
          if (await partFile.exists()) await partFile.delete();
          return false;
        }
        final finalFile = File(targetPath);
        if (await finalFile.exists()) await finalFile.delete();
        await partFile.rename(targetPath);
      }
      await _ensureProfileMetadata(dirPath);
      onProgress?.call(1.0, 'Modelo ONNX pronto');
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  Future<bool> _streamToPartFile({
    required http.Client client,
    required Uri uri,
    required File partFile,
    required void Function(int received, int? total) onChunk,
  }) async {
    Uri current = uri;
    for (int hop = 0; hop < 6; hop++) {
      if (!isAllowedModelUri(current)) return false;
      final req = http.Request('GET', current)..followRedirects = false;
      final resp = await client.send(req).timeout(_chunkTimeout);

      if (resp.statusCode >= 300 && resp.statusCode < 400) {
        final loc = resp.headers['location'];
        if (loc == null || loc.isEmpty) return false;
        current = current.resolve(loc);
        await resp.stream.drain<void>();
        continue;
      }

      if (resp.statusCode != 200) {
        await resp.stream.drain<void>();
        return false;
      }

      final total = resp.contentLength;
      if (total != null && total > _maxFileBytes) {
        await resp.stream.drain<void>();
        return false;
      }

      final sink = partFile.openWrite();
      int received = 0;
      try {
        await for (final chunk in resp.stream.timeout(_chunkTimeout)) {
          received += chunk.length;
          if (received > _maxFileBytes) {
            await sink.close();
            return false;
          }
          sink.add(chunk);
          onChunk(received, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      return true;
    }
    return false;
  }

  Future<String> statusLabel() async {
    final installed = await isOnnxModelInstalled();
    if (installed) {
      return 'Pix2Text MFR 1.5 Local Ativo ($_relativeSubdir)';
    }
    return 'HWR Rust Portatil Ativo (ONNX sob demanda)';
  }
}
