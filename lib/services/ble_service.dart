// lib/services/ble_service.dart
import 'dart:async';
import 'package:flutter/services.dart';
import '../models/ble_models.dart';

class NativeBleService {
  static const MethodChannel _methodChannel = MethodChannel('com.example.bluetoothCloneApp/ble_methods');
  static const EventChannel _scanEventChannel = EventChannel('com.example.bluetoothCloneApp/ble_scan');
  static const EventChannel _stateEventChannel = EventChannel('com.example.bluetoothCloneApp/ble_state');
  static const EventChannel _connectionEventChannel = EventChannel('com.example.bluetoothCloneApp/ble_connection');

  Stream<BleDevice>? _scanStream;
  Stream<bool>? _stateStream;
  Stream<String>? _connectionStream;

  Stream<BleDevice> get scanResults {
    _scanStream ??= _scanEventChannel.receiveBroadcastStream().map((event) => BleDevice.fromMap(event as Map));
    return _scanStream!;
  }

  Stream<bool> get stateStream {
    _stateStream ??= _stateEventChannel.receiveBroadcastStream().map((event) => event as bool);
    return _stateStream!;
  }

  Stream<String> get connectionStream {
    _connectionStream ??= _connectionEventChannel.receiveBroadcastStream().map((event) => event as String);
    return _connectionStream!;
  }

  Future<void> startScan() async => await _methodChannel.invokeMethod('startScan');
  Future<void> stopScan() async => await _methodChannel.invokeMethod('stopScan');

  Future<bool> isBluetoothEnabled() async => await _methodChannel.invokeMethod<bool>('isBluetoothEnabled') ?? false;
  Future<void> requestBluetoothEnable() async => await _methodChannel.invokeMethod('requestBluetoothEnable');

  Future<List<BleDevice>> getBondedDevices() async {
    final List result = await _methodChannel.invokeMethod('getBondedDevices');
    return result.map((d) => BleDevice.fromMap(d as Map)).toList();
  }

  Future<void> connectToDevice(String deviceId) async => await _methodChannel.invokeMethod('connectToDevice', {'deviceId': deviceId});
  Future<void> disconnectDevice() async => await _methodChannel.invokeMethod('disconnectDevice');

  Future<bool> pairDevice(String deviceId) async {
    return await _methodChannel.invokeMethod<bool>('pairDevice', {'deviceId': deviceId}) ?? false;
  }

  Future<List<BleService>> discoverServices(String deviceId) async {
    final List result = await _methodChannel.invokeMethod('discoverServices', {'deviceId': deviceId});
    return result.map((s) => BleService.fromMap(s as Map)).toList();
  }

  Future<bool> startCloning(List<BleService> services) async {
    final List<Map<String, dynamic>> servicesMap = services.map((s) => s.toMap()).toList();
    return await _methodChannel.invokeMethod<bool>('startCloning', {'services': servicesMap}) ?? false;
  }

  Future<void> stopCloning() async => await _methodChannel.invokeMethod('stopCloning');
}
