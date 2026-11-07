/// Representa um dispositivo membro da Família no enxame P2P Local-First
class SyncDeviceModel {
  final String id;
  final String name;
  final String formFactor; // 'desktop', 'laptop', 'tablet', 'smartphone'
  final String transportType; // 'lan', 'nostrRelay', 'offline'
  final int latencyMs;
  final DateTime lastSeen;
  final bool isCurrentDevice;
  final int addedAtEpoch;
  final String ed25519PublicHex;

  const SyncDeviceModel({
    required this.id,
    required this.name,
    this.formFactor = 'desktop',
    this.transportType = 'lan',
    this.latencyMs = 0,
    required this.lastSeen,
    this.isCurrentDevice = false,
    this.addedAtEpoch = 1,
    required this.ed25519PublicHex,
  });

  factory SyncDeviceModel.fromJson(Map<String, dynamic> json) {
    return SyncDeviceModel(
      id: json['device_id'] as String? ?? json['id'] as String? ?? '',
      name: json['device_name'] as String? ?? json['name'] as String? ?? 'Dispositivo',
      formFactor: json['form_factor'] as String? ?? 'desktop',
      transportType: json['transport_type'] as String? ?? 'lan',
      latencyMs: (json['latency_ms'] as num?)?.toInt() ?? 0,
      lastSeen: json['last_seen'] != null
          ? DateTime.tryParse(json['last_seen'] as String) ?? DateTime.now()
          : DateTime.now(),
      isCurrentDevice: json['is_current_device'] as bool? ?? false,
      addedAtEpoch: (json['added_at_epoch'] as num?)?.toInt() ?? 1,
      ed25519PublicHex: json['ed25519_public_hex'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'device_id': id,
      'device_name': name,
      'form_factor': formFactor,
      'transport_type': transportType,
      'latency_ms': latencyMs,
      'last_seen': lastSeen.toIso8601String(),
      'is_current_device': isCurrentDevice,
      'added_at_epoch': addedAtEpoch,
      'ed25519_public_hex': ed25519PublicHex,
    };
  }

  SyncDeviceModel copyWith({
    String? id,
    String? name,
    String? formFactor,
    String? transportType,
    int? latencyMs,
    DateTime? lastSeen,
    bool? isCurrentDevice,
    int? addedAtEpoch,
    String? ed25519PublicHex,
  }) {
    return SyncDeviceModel(
      id: id ?? this.id,
      name: name ?? this.name,
      formFactor: formFactor ?? this.formFactor,
      transportType: transportType ?? this.transportType,
      latencyMs: latencyMs ?? this.latencyMs,
      lastSeen: lastSeen ?? this.lastSeen,
      isCurrentDevice: isCurrentDevice ?? this.isCurrentDevice,
      addedAtEpoch: addedAtEpoch ?? this.addedAtEpoch,
      ed25519PublicHex: ed25519PublicHex ?? this.ed25519PublicHex,
    );
  }
}
