import 'dart:convert';
import 'package:crypto/crypto.dart';

/// Deriva um ID numérico estável de 53 bits (seguro para JSON em todas as plataformas/isolates)
/// a partir de um `deviceId` string.
int deriveStableNodeId(String deviceId) {
  final digest = sha256.convert(utf8.encode(deviceId)).bytes;
  int value = 0;
  for (int i = 0; i < 6; i++) {
    value = (value << 8) | digest[i];
  }
  value = (value << 5) | (digest[6] & 0x1F);
  return value == 0 ? 1 : value;
}

/// Relógio Lógico Híbrido (HLC) monotônico com `send()` e `recv()` causal
/// e proteção de 5 minutos contra drift futuro de relógio.
class SyncHlcClock {
  static const int maxFutureDriftMs = 5 * 60 * 1000;

  final int nodeId;
  int _physicalMs = 0;
  int _logicalCounter = 0;

  SyncHlcClock({required this.nodeId});

  SyncHlcModel get current => SyncHlcModel(
        physicalMs: _physicalMs,
        logicalCounter: _logicalCounter,
        nodeId: nodeId,
      );

  SyncHlcModel send({int? nowMs}) {
    final currentPhysicalMs = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    if (currentPhysicalMs > _physicalMs) {
      _physicalMs = currentPhysicalMs;
      _logicalCounter = 0;
    } else {
      _logicalCounter++;
    }
    return SyncHlcModel(
      physicalMs: _physicalMs,
      logicalCounter: _logicalCounter,
      nodeId: nodeId,
    );
  }

  SyncHlcModel recv(SyncHlcModel remote, {int? nowMs}) {
    final currentPhysicalMs = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final maxAllowedPhysical = currentPhysicalMs + maxFutureDriftMs;
    final boundedRemotePhys = remote.physicalMs > maxAllowedPhysical
        ? maxAllowedPhysical
        : remote.physicalMs;

    int maxPhys = _physicalMs;
    if (boundedRemotePhys > maxPhys) maxPhys = boundedRemotePhys;
    if (currentPhysicalMs > maxPhys) maxPhys = currentPhysicalMs;

    if (maxPhys == _physicalMs && maxPhys == boundedRemotePhys) {
      final maxCounter = _logicalCounter > remote.logicalCounter
          ? _logicalCounter
          : remote.logicalCounter;
      _logicalCounter = maxCounter + 1;
    } else if (maxPhys == _physicalMs) {
      _logicalCounter++;
    } else if (maxPhys == boundedRemotePhys) {
      _logicalCounter = remote.logicalCounter + 1;
    } else {
      _logicalCounter = 0;
    }

    _physicalMs = maxPhys;
    return SyncHlcModel(
      physicalMs: _physicalMs,
      logicalCounter: _logicalCounter,
      nodeId: nodeId,
    );
  }
}

/// Representação tipada do Relógio Lógico Híbrido (HLC) em Dart
class SyncHlcModel implements Comparable<SyncHlcModel> {
  final int physicalMs;
  final int logicalCounter;
  final int nodeId;

  const SyncHlcModel({
    required this.physicalMs,
    required this.logicalCounter,
    required this.nodeId,
  });

  factory SyncHlcModel.fromJson(Map<String, dynamic> json) {
    return SyncHlcModel(
      physicalMs: (json['physical_ms'] as num?)?.toInt() ?? 0,
      logicalCounter: (json['logical_counter'] as num?)?.toInt() ?? 0,
      nodeId: (json['node_id'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'physical_ms': physicalMs,
      'logical_counter': logicalCounter,
      'node_id': nodeId,
    };
  }

  String toCanonicalString() {
    return '${physicalMs.toRadixString(16).padLeft(16, '0')}:'
        '${logicalCounter.toRadixString(16).padLeft(8, '0')}:'
        '${nodeId.toRadixString(16).padLeft(16, '0')}';
  }

  @override
  int compareTo(SyncHlcModel other) {
    final physCmp = physicalMs.compareTo(other.physicalMs);
    if (physCmp != 0) return physCmp;

    final logCmp = logicalCounter.compareTo(other.logicalCounter);
    if (logCmp != 0) return logCmp;

    return nodeId.compareTo(other.nodeId);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncHlcModel &&
          runtimeType == other.runtimeType &&
          physicalMs == other.physicalMs &&
          logicalCounter == other.logicalCounter &&
          nodeId == other.nodeId;

  @override
  int get hashCode =>
      physicalMs.hashCode ^ logicalCounter.hashCode ^ nodeId.hashCode;
}

/// Representa uma operação atômica de sincronização (diff assinado pelo HLC)
class SyncOperationModel {
  final String type;
  final String noteId;
  final Map<String, dynamic> payload;
  final SyncHlcModel hlc;

  const SyncOperationModel({
    required this.type,
    required this.noteId,
    required this.payload,
    required this.hlc,
  });

  factory SyncOperationModel.fromJson(Map<String, dynamic> json) {
    return SyncOperationModel(
      type: json['type'] as String? ?? 'unknown',
      noteId: json['note_id'] as String? ?? '',
      payload: (json['payload'] as Map<String, dynamic>?) ?? {},
      hlc: SyncHlcModel.fromJson(
        (json['hlc'] as Map<String, dynamic>?) ?? {},
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'note_id': noteId,
      'payload': payload,
      'hlc': hlc.toJson(),
    };
  }
}

/// Estado leve de continuidade cross-device ("Continuar de onde parei")
class SessionHandoffState {
  final String deviceId;
  final String deviceName;
  final String noteId;
  final String noteTitle;
  final double panX;
  final double panY;
  final double zoom;
  final int? activePdfPage;
  final DateTime updatedAt;

  const SessionHandoffState({
    required this.deviceId,
    required this.deviceName,
    required this.noteId,
    required this.noteTitle,
    required this.panX,
    required this.panY,
    required this.zoom,
    this.activePdfPage,
    required this.updatedAt,
  });

  factory SessionHandoffState.fromJson(Map<String, dynamic> json) {
    return SessionHandoffState(
      deviceId: json['device_id'] as String? ?? '',
      deviceName: json['device_name'] as String? ?? 'Dispositivo',
      noteId: json['note_id'] as String? ?? '',
      noteTitle: json['note_title'] as String? ?? 'Sem título',
      panX: (json['pan_x'] as num?)?.toDouble() ?? 0.0,
      panY: ((json['pan_y'] ?? json['panY']) as num?)?.toDouble() ?? 0.0,
      zoom: (json['zoom'] as num?)?.toDouble() ?? 1.0,
      activePdfPage: json['active_pdf_page'] as int?,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'device_id': deviceId,
      'device_name': deviceName,
      'note_id': noteId,
      'note_title': noteTitle,
      'pan_x': panX,
      'pan_y': panY,
      'zoom': zoom,
      'active_pdf_page': activePdfPage,
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}
