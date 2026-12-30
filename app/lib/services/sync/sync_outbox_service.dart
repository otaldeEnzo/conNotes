import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../models/sync/sync_operation_model.dart';

/// Entrada persistente da fila de saída (outbox) para entrega confiável multi-dispositivo.
class SyncOutboxEntry {
  final String key;
  final SyncOperationModel operation;
  final int enqueuedAtMs;
  int attempts;
  int lastAttemptMs;

  SyncOutboxEntry({
    required this.key,
    required this.operation,
    required this.enqueuedAtMs,
    this.attempts = 0,
    this.lastAttemptMs = 0,
  });

  factory SyncOutboxEntry.fromJson(Map<String, dynamic> json) {
    final opMap = Map<String, dynamic>.from(json['op'] as Map);
    return SyncOutboxEntry(
      key: json['key'] as String,
      operation: SyncOperationModel.fromJson(opMap),
      enqueuedAtMs: (json['enqueued_at_ms'] as num?)?.toInt() ?? 0,
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      lastAttemptMs: (json['last_attempt_ms'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'op': operation.toJson(),
        'enqueued_at_ms': enqueuedAtMs,
        'attempts': attempts,
        'last_attempt_ms': lastAttemptMs,
      };
}

/// Fila offline persistida em `.sync/outbox.jsonl` para garantir entrega de operações
/// mesmo após quedas de Wi-Fi, suspensão mobile ou reinício do aplicativo.
class SyncOutboxService {
  static const int maxEntries = 200;
  static const int maxEntryJsonBytes = 64 * 1024; // 64 KB por operação (nunca guarda snapshots gigantes)
  static const int maxAgeMs = 7 * 24 * 3600 * 1000; // 7 dias
  static const int maxAttempts = 8;

  final Map<String, SyncOutboxEntry> _entries = {};
  String? _workspacePath;
  bool _dirty = false;
  bool _isFlushing = false;
  bool _isPersisting = false;
  bool _persistRequested = false;

  int get pendingCount => _entries.length;
  List<SyncOutboxEntry> get pendingEntries => _entries.values.toList(growable: false);

  File? get _outboxFile {
    final wp = _workspacePath;
    if (wp == null || wp.isEmpty) return null;
    return File(p.join(wp, '.sync', 'outbox.jsonl'));
  }

  Future<void> init(String workspacePath) async {
    _workspacePath = workspacePath;
    _entries.clear();

    final file = _outboxFile;
    if (file == null || !file.existsSync()) return;

    try {
      // Proteção contra outbox corrompida/inchada de versões anteriores (> 5 MB)
      if (await file.length() > 5 * 1024 * 1024) {
        debugPrint('[SyncOutboxService] outbox.jsonl acima do limite seguro; limpando arquivo legado.');
        await file.delete();
        return;
      }
      final tmpFile = File('${file.path}.tmp');
      if (tmpFile.existsSync()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
    } catch (_) {}

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    try {
      final lines = await file.readAsLines();
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final decoded = jsonDecode(trimmed) as Map<String, dynamic>;
          final entry = SyncOutboxEntry.fromJson(decoded);
          if (nowMs - entry.enqueuedAtMs <= maxAgeMs && entry.attempts < maxAttempts) {
            _entries[entry.key] = entry;
          }
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[SyncOutboxService] Erro ao carregar outbox: $e');
    }
  }

  /// Enfileira uma operação crítica leve para reenvio quando houver transporte disponível.
  /// Snapshots completos pesados (`noteUpserted` > 64 KB) são ignorados aqui pois o
  /// `syncSummary` reconcilia notas faltantes automaticamente sem explodir memória/disco.
  Future<void> enqueue(SyncOperationModel op) async {
    final key = op.hlc.toCanonicalString();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (_entries.containsKey(key)) return;

    // Nunca armazena snapshots pesados de notas no outbox em RAM/disco
    if (op.type == 'noteUpserted') {
      final estimatedBytes = utf8.encode(jsonEncode(op.toJson())).length;
      if (estimatedBytes > maxEntryJsonBytes) {
        return;
      }
    }

    _entries[key] = SyncOutboxEntry(
      key: key,
      operation: op,
      enqueuedAtMs: nowMs,
      attempts: 1,
      lastAttemptMs: nowMs,
    );

    if (_entries.length > maxEntries) {
      final sorted = _entries.values.toList()
        ..sort((a, b) => a.enqueuedAtMs.compareTo(b.enqueuedAtMs));
      final overflow = _entries.length - maxEntries;
      for (int i = 0; i < overflow; i++) {
        _entries.remove(sorted[i].key);
      }
    }

    _dirty = true;
    await _persist();
  }

  /// Remove uma operação confirmada ou entregue com sucesso.
  Future<void> markDelivered(String hlcCanonicalKey) async {
    if (_entries.remove(hlcCanonicalKey) != null) {
      _dirty = true;
      await _persist();
    }
  }

  /// Remove operações obsoletas (ex: nota já sincronizada via `syncSummary`).
  Future<void> pruneForNote(String noteId) async {
    final keysToRemove = _entries.entries
        .where((e) => e.value.operation.noteId == noteId && e.value.operation.type == 'noteUpserted')
        .map((e) => e.key)
        .toList(growable: false);
    if (keysToRemove.isEmpty) return;
    for (final k in keysToRemove) {
      _entries.remove(k);
    }
    _dirty = true;
    await _persist();
  }

  /// Tenta reenviar todas as operações pendentes elegíveis usando [sender].
  Future<int> flush(Future<bool> Function(SyncOperationModel op) sender) async {
    if (_isFlushing || _entries.isEmpty) return 0;
    _isFlushing = true;
    int delivered = 0;

    try {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final snapshot = _entries.values.toList(growable: false);

      for (final entry in snapshot) {
        if (nowMs - entry.enqueuedAtMs > maxAgeMs || entry.attempts >= maxAttempts) {
          _entries.remove(entry.key);
          _dirty = true;
          continue;
        }

        // Backoff simples por tentativas: 0s, 5s, 10s, 20s, 40s, 60s...
        final backoffMs = (5000 * (1 << (entry.attempts - 1).clamp(0, 4))).clamp(5000, 60000);
        if (entry.lastAttemptMs > 0 && nowMs - entry.lastAttemptMs < backoffMs) {
          continue;
        }

        entry.attempts++;
        entry.lastAttemptMs = nowMs;
        final ok = await sender(entry.operation);
        if (ok) {
          _entries.remove(entry.key);
          delivered++;
        }
        _dirty = true;
      }

      if (_dirty) {
        await _persist();
      }
    } finally {
      _isFlushing = false;
    }
    return delivered;
  }

  Future<void> clear() async {
    _entries.clear();
    _dirty = true;
    await _persist();
  }

  Future<void> _persist() async {
    if (_isPersisting) {
      _persistRequested = true;
      return;
    }
    _isPersisting = true;
    try {
      do {
        _persistRequested = false;
        final file = _outboxFile;
        if (file == null) return;
        try {
          final dir = file.parent;
          if (!dir.existsSync()) {
            await dir.create(recursive: true);
          }
          final buffer = StringBuffer();
          for (final entry in _entries.values) {
            buffer.writeln(jsonEncode(entry.toJson()));
          }
          final content = buffer.toString();
          final tmpFile = File('${file.path}.tmp');
          await tmpFile.writeAsString(content, flush: true);
          try {
            if (Platform.isWindows && file.existsSync()) {
              await file.delete();
            }
            await tmpFile.rename(file.path);
          } on FileSystemException {
            // Fallback seguro caso Windows mantenha lock transitório no arquivo
            await file.writeAsString(content, flush: true);
            if (tmpFile.existsSync()) {
              try {
                await tmpFile.delete();
              } catch (_) {}
            }
          }
          _dirty = false;
        } catch (e) {
          debugPrint('[SyncOutboxService] Erro ao persistir outbox: $e');
        }
      } while (_persistRequested);
    } finally {
      _isPersisting = false;
    }
  }
}
