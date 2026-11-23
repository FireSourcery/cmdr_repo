import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

/// Plays one BLE device behind [UniversalBle]: it connects on request, offers [services], and records the writes.
class FakeBlePlatform({
  final List<BleService> services = const [],
  final int mtu = 23,
  /// Each write takes this long, so concurrent sends would interleave if nothing ordered them.
  final Duration writeDelay = Duration.zero,
}) extends UniversalBlePlatform {
  final List<({Uint8List value, BleOutputProperty property})> writes = [];
  final List<String> subscribed = [];
  final List<String> disconnects = [];

  @override
  Future<void> connect(String deviceId, {Duration? connectionTimeout, bool autoConnect = false, ConnectionPlatformConfig? platformConfig}) async =>
      updateConnection(deviceId, true);

  @override
  Future<void> disconnect(String deviceId) async {
    disconnects.add(deviceId);
    updateConnection(deviceId, false);
  }

  @override
  Future<List<BleService>> discoverServices(String deviceId, bool withDescriptors, {DiscoverServicesPlatformConfig? platformConfig}) async => services;

  @override
  Future<void> setNotifiable(String deviceId, String service, String characteristic, BleInputProperty bleInputProperty) async => subscribed.add(characteristic);

  @override
  Future<void> writeValue(String deviceId, String service, String characteristic, Uint8List value, BleOutputProperty bleOutputProperty) async {
    await Future<void>.delayed(writeDelay);
    writes.add((value: Uint8List.fromList(value), property: bleOutputProperty));
  }

  @override
  Future<int> requestMtu(String deviceId, int expectedMtu) async => mtu;

  @override
  Future<BleConnectionState> getConnectionState(String deviceId) async => BleConnectionState.disconnected;

  bool scanning = false;

  @override
  Future<void> startScan({ScanFilter? scanFilter, PlatformConfig? platformConfig}) async => scanning = true;

  @override
  Future<void> stopScan() async => scanning = false;

  @override
  Future<bool> isScanning() async => scanning;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}
