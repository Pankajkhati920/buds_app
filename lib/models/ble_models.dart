// lib/models/ble_models.dart
class BleDevice {
  final String id;
  final String? name;
  final int rssi;
  final bool isConnected;

  BleDevice({
    required this.id,
    this.name,
    required this.rssi,
    this.isConnected = false,
  });

  factory BleDevice.fromMap(Map<dynamic, dynamic> map) {
    return BleDevice(
      id: map['id'] as String,
      name: map['name'] as String?,
      rssi: map['rssi'] as int,
      isConnected: map['isConnected'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
          other is BleDevice &&
              runtimeType == other.runtimeType &&
              id == other.id;

  @override
  int get hashCode => id.hashCode;
}

class BleService {
  final String uuid;
  final List<BleCharacteristic> characteristics;

  BleService({
    required this.uuid,
    required this.characteristics,
  });

  factory BleService.fromMap(Map<dynamic, dynamic> map) {
    return BleService(
      uuid: map['uuid'] as String,
      characteristics: (map['characteristics'] as List)
          .map((c) => BleCharacteristic.fromMap(c as Map))
          .toList(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uuid': uuid,
      'characteristics': characteristics.map((c) => c.toMap()).toList(),
    };
  }
}

class BleCharacteristic {
  final String uuid;
  final List<String> properties;
  final List<String> permissions;

  BleCharacteristic({
    required this.uuid,
    required this.properties,
    this.permissions = const [],
  });

  factory BleCharacteristic.fromMap(Map<dynamic, dynamic> map) {
    return BleCharacteristic(
      uuid: map['uuid'] as String,
      properties: List<String>.from(map['properties'] as List),
      permissions: List<String>.from(map['permissions'] as List? ?? []),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uuid': uuid,
      'properties': properties,
      'permissions': permissions,
    };
  }
}

class BleAppError extends Error {
  final String code;
  final String message;
  final String? details;

  BleAppError({
    required this.code,
    required this.message,
    this.details,
  });

  @override
  String toString() => 'BleAppError($code): $message${details != null ? ' - $details' : ''}';
}