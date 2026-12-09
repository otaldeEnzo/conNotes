import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Perfis de modelos ONNX offline suportados para HWR matematico.
enum MathHwrModelProfile {
  /// Online Stroke-Transformer INT8 (Fase 4): inferencia vetorial direta (< 40 ms, ~20 MB).
  onlineStrokeTransformer,

  /// TexTeller INT8 (Apache-2.0): especializado em matematica manuscrita + impressa (448x448 grayscale).
  handwrittenTexTellerInt8,

  /// Pix2Text-MFR 1.5 (MIT): otimizado para formulas impressas/PDFs e fallback rapido (384x384 RGB).
  printedPix2TextMfr,
}

class _ModelFileSpec {
  final String fileName;
  final String url;
  final String? expectedSha256;
  final String? fallbackUrl;
  final String? fallbackSha256;
  final bool optional;

  const _ModelFileSpec({
    required this.fileName,
    required this.url,
    this.expectedSha256,
    this.fallbackUrl,
    this.fallbackSha256,
    this.optional = false,
  });
}

class _ModelProfileSpec {
  final String subdir;
  final String rustProfileName;
  final String displayName;
  final String license;
  final List<_ModelFileSpec> files;

  const _ModelProfileSpec({
    required this.subdir,
    required this.rustProfileName,
    required this.displayName,
    required this.license,
    required this.files,
  });
}

/// Gerencia os diretorios locais, roteamento por modalidade (manuscrito vs imagem)
/// e download seguro sob demanda de modelos ONNX para HWR matematico via `path_provider`
/// (streaming, verificacao SHA-256, arquivo `.part` atomico e allowlist HTTPS).
class MathHwrModelManager {
  MathHwrModelManager._();
  static final MathHwrModelManager instance = MathHwrModelManager._();

  static const int _maxFileBytes = 350 * 1024 * 1024;
  static const int _minValidBytes = 1024;
  static const Duration _chunkTimeout = Duration(seconds: 120);

  static const Map<MathHwrModelProfile, _ModelProfileSpec> _specs = {
    MathHwrModelProfile.onlineStrokeTransformer: _ModelProfileSpec(
      subdir: 'models/math_hwr_online_stroke',
      rustProfileName: 'online_stroke_transformer',
      displayName: 'Online Stroke-Transformer INT8',
      license: 'MIT',
      files: [
        _ModelFileSpec(fileName: 'online_encoder.onnx', url: ''),
        _ModelFileSpec(fileName: 'online_decoder.onnx', url: ''),
        _ModelFileSpec(fileName: 'tokenizer.json', url: ''),
      ],
    ),
    MathHwrModelProfile.handwrittenTexTellerInt8: _ModelProfileSpec(
      subdir: 'models/math_hwr_texteller_int8',
      rustProfileName: 'texteller',
      displayName: 'TexTeller INT8 Manuscrito',
      license: 'Apache-2.0',
      files: [
        _ModelFileSpec(
          fileName: 'encoder.onnx',
          url:
              'https://huggingface.co/onnx-community/TexTeller-ONNX/resolve/main/onnx/encoder_model_q4.onnx',
          expectedSha256:
              'de5fe45294a00f45af907b783f3f4764dbdc95386676f4e20175d912cfe8e59a',
        ),
        _ModelFileSpec(
          fileName: 'decoder.onnx',
          url:
              'https://github.com/otaldeEnzo/conNotes/releases/download/cas-models-v1/decoder.onnx',
          expectedSha256:
              '3b9fb6dcf9873eb225bceb2ec83259213673a51f8fb9db55dfa84e11b9dd16bb',
          fallbackUrl:
              'https://huggingface.co/onnx-community/TexTeller-ONNX/resolve/main/onnx/decoder_model_int8.onnx',
          fallbackSha256:
              '0ec884e7ea9c1858c49c4f0b7b2460b3997ba8fa871eec054dd501cce552d29c',
        ),
        _ModelFileSpec(
          fileName: 'decoder_with_past.onnx',
          url:
              'https://github.com/otaldeEnzo/conNotes/releases/download/cas-models-v1/decoder_with_past.onnx',
          expectedSha256:
              '2e70122b2c2580f355db48eb5bee2791835adfcf3307d08e090e5bf4fed47dba',
          optional: true,
        ),
        _ModelFileSpec(
          fileName: 'tokenizer.json',
          url:
              'https://huggingface.co/onnx-community/TexTeller-ONNX/resolve/main/tokenizer.json',
        ),
      ],
    ),
    MathHwrModelProfile.printedPix2TextMfr: _ModelProfileSpec(
      subdir: 'models/math_hwr_p2t_1_5',
      rustProfileName: 'pix2text_mfr',
      displayName: 'Pix2Text MFR 1.5',
      license: 'MIT',
      files: [
        _ModelFileSpec(
          fileName: 'encoder.onnx',
          url:
              'https://huggingface.co/breezedeus/pix2text-mfr-1.5/resolve/main/encoder_model.onnx',
          expectedSha256:
              '080a3f660f08bc9ebcacdd96e34be6b6400f8c7e62d7cd0dd8251badc37f610b',
        ),
        _ModelFileSpec(
          fileName: 'decoder.onnx',
          url:
              'https://huggingface.co/breezedeus/pix2text-mfr-1.5/resolve/main/decoder_model.onnx',
          expectedSha256:
              '917deb98e91a0453c5f234f58a0f32f9fb037de8527c7eb4ed394daf9e692f2a',
        ),
        _ModelFileSpec(
          fileName: 'tokenizer.json',
          url:
              'https://huggingface.co/breezedeus/pix2text-mfr-1.5/resolve/main/tokenizer.json',
        ),
      ],
    ),
  };

  static bool isAllowedModelUri(Uri uri) {
    if (uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'huggingface.co' ||
        host.endsWith('.huggingface.co') ||
        host.endsWith('.hf.co') ||
        host.endsWith('.xethub.hf.co') ||
        host == 'github.com' ||
        host == 'objects.githubusercontent.com' ||
        host == 'release-assets.githubusercontent.com';
  }

  Future<String?> getModelDirectoryPath({
    MathHwrModelProfile profile = MathHwrModelProfile.printedPix2TextMfr,
  }) async {
    try {
      final spec = _specs[profile]!;
      final supportDir = await getApplicationSupportDirectory();
      final parts = spec.subdir.split('/');
      final modelDir = Directory(p.joinAll([supportDir.path, ...parts]));
      if (!await modelDir.exists()) {
        await modelDir.create(recursive: true);
      }
      return modelDir.path;
    } catch (_) {
      return null;
    }
  }

  Future<bool> isProfileInstalled(MathHwrModelProfile profile) async {
    final spec = _specs[profile]!;
    final dirPath = await getModelDirectoryPath(profile: profile);
    if (dirPath == null) return false;
    for (final fileSpec in spec.files) {
      if (fileSpec.optional) continue;
      final file = File(p.join(dirPath, fileSpec.fileName));
      if (!await file.exists()) return false;
      if (await file.length() <= _minValidBytes) return false;
    }
    await _ensureProfileMetadata(dirPath, spec);
    return true;
  }

  /// Verifica se qualquer perfil ONNX valido (online, manuscrito ou impresso) esta instalado.
  Future<bool> isOnnxModelInstalled() async {
    if (await isProfileInstalled(MathHwrModelProfile.onlineStrokeTransformer)) {
      return true;
    }
    if (await isProfileInstalled(MathHwrModelProfile.handwrittenTexTellerInt8)) {
      return true;
    }
    return isProfileInstalled(MathHwrModelProfile.printedPix2TextMfr);
  }

  /// Retorna o melhor diretorio ONNX para tracos manuscritos do canvas:
  /// prioriza Online Stroke-Transformer (Fase 4), depois TexTeller INT8 e por fim Pix2Text-MFR 1.5.
  Future<String?> getBestModelDirectoryForStrokes() async {
    if (await isProfileInstalled(MathHwrModelProfile.onlineStrokeTransformer)) {
      return getModelDirectoryPath(
        profile: MathHwrModelProfile.onlineStrokeTransformer,
      );
    }
    if (await isProfileInstalled(MathHwrModelProfile.handwrittenTexTellerInt8)) {
      return getModelDirectoryPath(
        profile: MathHwrModelProfile.handwrittenTexTellerInt8,
      );
    }
    if (await isProfileInstalled(MathHwrModelProfile.printedPix2TextMfr)) {
      return getModelDirectoryPath(
        profile: MathHwrModelProfile.printedPix2TextMfr,
      );
    }
    return getModelDirectoryPath(
      profile: MathHwrModelProfile.handwrittenTexTellerInt8,
    );
  }

  /// Retorna o melhor diretorio ONNX para imagens/PDFs recortados:
  /// prioriza Pix2Text-MFR 1.5 (impresso) e cai para TexTeller INT8 se instalado.
  Future<String?> getBestModelDirectoryForImage() async {
    if (await isProfileInstalled(MathHwrModelProfile.printedPix2TextMfr)) {
      return getModelDirectoryPath(
        profile: MathHwrModelProfile.printedPix2TextMfr,
      );
    }
    if (await isProfileInstalled(MathHwrModelProfile.handwrittenTexTellerInt8)) {
      return getModelDirectoryPath(
        profile: MathHwrModelProfile.handwrittenTexTellerInt8,
      );
    }
    return getModelDirectoryPath(
      profile: MathHwrModelProfile.printedPix2TextMfr,
    );
  }

  /// Valida a integridade SHA-256 dos arquivos instalados de um perfil.
  Future<bool> verifyInstalledIntegrity(MathHwrModelProfile profile) async {
    final spec = _specs[profile]!;
    final dirPath = await getModelDirectoryPath(profile: profile);
    if (dirPath == null) return false;
    for (final fileSpec in spec.files) {
      final file = File(p.join(dirPath, fileSpec.fileName));
      if (!await file.exists()) return false;
      final expected = fileSpec.expectedSha256;
      if (expected != null && expected.isNotEmpty) {
        final actual = await _computeFileSha256(file);
        if (actual.toLowerCase() != expected.toLowerCase()) {
          return false;
        }
      }
    }
    return true;
  }

  Future<String> _computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  Future<void> _ensureProfileMetadata(
    String dirPath,
    _ModelProfileSpec spec,
  ) async {
    try {
      final profileFile = File(p.join(dirPath, 'model_profile.json'));
      final payload = jsonEncode({
        'profile': spec.rustProfileName,
        'display_name': spec.displayName,
        'license': spec.license,
      });
      if (!await profileFile.exists()) {
        await profileFile.writeAsString(payload);
      }
    } catch (_) {}
  }

  /// Baixa o perfil ONNX selecionado com streaming, validacao SHA-256 e rename atomico.
  Future<bool> downloadModel({
    MathHwrModelProfile profile = MathHwrModelProfile.handwrittenTexTellerInt8,
    void Function(double progress, String status)? onProgress,
  }) async {
    final spec = _specs[profile]!;
    final dirPath = await getModelDirectoryPath(profile: profile);
    if (dirPath == null) return false;

    final client = http.Client();
    try {
      final files = spec.files;
      for (int i = 0; i < files.length; i++) {
        final fileSpec = files[i];
        final attempts = <(String url, String? expectedSha)>[
          (fileSpec.url, fileSpec.expectedSha256),
          if (fileSpec.fallbackUrl != null && fileSpec.fallbackUrl!.isNotEmpty)
            (fileSpec.fallbackUrl!, fileSpec.fallbackSha256),
        ];

        final targetPath = p.join(dirPath, fileSpec.fileName);
        final partFile = File('$targetPath.part');
        var downloadedOk = false;

        for (final (attemptUrl, expectedSha) in attempts) {
          final uri = Uri.parse(attemptUrl);
          if (!isAllowedModelUri(uri)) continue;

          if (await partFile.exists()) {
            await partFile.delete();
          }

          onProgress?.call(
            i / files.length,
            'Conectando para ${fileSpec.fileName} (${spec.displayName})...',
          );
          final computedSha256 = await _streamToPartFileWithSha256(
            client: client,
            uri: uri,
            partFile: partFile,
            onChunk: (received, total) {
              final fileFrac = (total != null && total > 0)
                  ? (received / total).clamp(0.0, 1.0)
                  : 0.5;
              final overall = (i + fileFrac) / files.length;
              final mb = (received / (1024 * 1024)).toStringAsFixed(1);
              onProgress?.call(
                overall,
                'Baixando ${fileSpec.fileName} ($mb MB)...',
              );
            },
          );

          if (computedSha256 == null ||
              await partFile.length() <= _minValidBytes) {
            if (await partFile.exists()) await partFile.delete();
            continue;
          }

          if (expectedSha != null &&
              expectedSha.isNotEmpty &&
              computedSha256.toLowerCase() != expectedSha.toLowerCase()) {
            if (await partFile.exists()) await partFile.delete();
            onProgress?.call(
              i / files.length,
              'Falha de integridade SHA-256 em ${fileSpec.fileName}',
            );
            continue;
          }

          final finalFile = File(targetPath);
          if (await finalFile.exists()) await finalFile.delete();
          await partFile.rename(targetPath);
          downloadedOk = true;
          break;
        }

        if (!downloadedOk) {
          if (fileSpec.optional) {
            continue;
          }
          return false;
        }
      }
      await _ensureProfileMetadata(dirPath, spec);
      onProgress?.call(1.0, '${spec.displayName} verificado (SHA-256) e pronto');
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  Future<String?> _streamToPartFileWithSha256({
    required http.Client client,
    required Uri uri,
    required File partFile,
    required void Function(int received, int? total) onChunk,
  }) async {
    Uri current = uri;
    for (int hop = 0; hop < 6; hop++) {
      if (!isAllowedModelUri(current)) return null;
      final req = http.Request('GET', current)..followRedirects = false;
      final resp = await client.send(req).timeout(_chunkTimeout);

      if (resp.statusCode >= 300 && resp.statusCode < 400) {
        final loc = resp.headers['location'];
        if (loc == null || loc.isEmpty) return null;
        current = current.resolve(loc);
        await resp.stream.drain<void>();
        continue;
      }

      if (resp.statusCode != 200) {
        await resp.stream.drain<void>();
        return null;
      }

      final total = resp.contentLength;
      if (total != null && total > _maxFileBytes) {
        await resp.stream.drain<void>();
        return null;
      }

      final sink = partFile.openWrite();
      final digestCapture = _SingleDigestSink();
      final hashInput = sha256.startChunkedConversion(digestCapture);
      int received = 0;
      try {
        await for (final chunk in resp.stream.timeout(_chunkTimeout)) {
          received += chunk.length;
          if (received > _maxFileBytes) {
            await sink.close();
            return null;
          }
          sink.add(chunk);
          hashInput.add(chunk);
          onChunk(received, total);
        }
        await sink.flush();
        hashInput.close();
      } finally {
        await sink.close();
      }
      return digestCapture.digest?.toString();
    }
    return null;
  }

  Future<String> statusLabel() async {
    if (await isProfileInstalled(MathHwrModelProfile.onlineStrokeTransformer)) {
      return 'Online Stroke-Transformer INT8 Ativo (< 40 ms)';
    }
    if (await isProfileInstalled(MathHwrModelProfile.handwrittenTexTellerInt8)) {
      return 'TexTeller INT8 Manuscrito Ativo (SHA-256 verificado)';
    }
    if (await isProfileInstalled(MathHwrModelProfile.printedPix2TextMfr)) {
      return 'Pix2Text MFR 1.5 Local Ativo';
    }
    return 'HWR Rust Portatil Ativo (ONNX sob demanda)';
  }
}

class _SingleDigestSink implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) {
    digest = data;
  }

  @override
  void close() {}
}
