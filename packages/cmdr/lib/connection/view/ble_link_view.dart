import 'dart:async';

import 'package:flutter/material.dart';
import 'package:universal_ble/universal_ble.dart';

import '../links/ble_link.dart';

///
/// BleLinkView
///
class BleLinkConfigController(final BleLink bleLink) with ChangeNotifier {
  final Map<String, BleDevice> _found = {};
  StreamSubscription<BleDevice>? _scan;

  /// The device picked this session; its name is known only from the scan.
  BleDevice? selected;

  /// Why the last scan stopped short: the adapter is off, absent or denied.
  String? scanError;

  bool get isScanning => _scan != null;

  /// The named devices seen this scan, nearest first. A UART bridge advertises its name; the unnamed are other people's.
  List<BleDevice> get devices => _found.values.toList()..sort((a, b) => (b.rssi ?? _rssiUnknown).compareTo(a.rssi ?? _rssiUnknown));
  static const int _rssiUnknown = -127;

  Future<void> startScan() async {
    _found.clear();
    scanError = null;
    _scan = UniversalBle.scanStream.where((device) => device.name?.isNotEmpty ?? false).listen((device) {
      _found[device.deviceId] = device;
      notifyListeners();
    });
    notifyListeners();
    try {
      await UniversalBle.startScan();
    } on Exception catch (e) {
      scanError = '$e';
      await stopScan();
    }
  }

  Future<void> stopScan() async {
    if (!isScanning) return;
    final Future<void> ended = _endScan();
    notifyListeners();
    await ended;
  }

  Future<void> _endScan() async {
    final StreamSubscription<BleDevice>? scan = _scan;
    _scan = null;
    await UniversalBle.stopScan();
    await scan?.cancel();
  }

  /// Connecting while scanning is advised against on every platform, so a pick ends the scan.
  Future<void> select(BleDevice device) {
    selected = device;
    bleLink.deviceId = device.deviceId;
    notifyListeners();
    return stopScan();
  }

  @override
  void dispose() {
    if (isScanning) unawaited(_endScan());
    super.dispose();
  }
}

///
/// BleLinkView
///
abstract class const BleLinkView._inner(final BleLinkConfigController configController, {super.key}) extends StatelessWidget {
  const factory BleLinkView.device(BleLinkConfigController configController) = BleLinkDeviceView;
  const factory BleLinkView.devices(BleLinkConfigController configController, {ValueChanged<BleDevice>? onSelected}) = BleLinkDevicesView;

  BleLink get bleLink => configController.bleLink;
}

/// The selected device, and the scan that finds one.
class const BleLinkDeviceView(super.configController, {super.key}) extends BleLinkView {
  this : super._inner();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: configController,
      builder: (context, child) => Row(
        children: [
          Expanded(
            child: InputDecorator(
              decoration: InputDecoration(labelText: 'Device', isDense: false, errorText: configController.scanError),
              child: Text(configController.selected?.name ?? bleLink.deviceId ?? 'No Device Selected'),
            ),
          ),
          if (configController.isScanning)
            IconButton(icon: const Icon(Icons.stop), tooltip: 'Stop scan', onPressed: configController.stopScan)
          else
            IconButton(icon: const Icon(Icons.bluetooth_searching), tooltip: 'Scan for devices', onPressed: configController.startScan),
        ],
      ),
    );
  }
}

/// The devices the scan found; a tap picks one.
class const BleLinkDevicesView(super.configController, {final ValueChanged<BleDevice>? onSelected, super.key}) extends BleLinkView {
  this : super._inner();

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: const InputDecoration(labelText: 'Devices'),
      child: ListenableBuilder(
        listenable: configController,
        builder: (context, child) => ListView(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          children: switch (configController.devices) {
            [] => [ListTile(dense: true, enabled: false, title: Text(configController.isScanning ? 'Scanning…' : 'Scan to find devices'))],
            final devices => [
              for (final device in devices)
                ListTile(
                  dense: true,
                  title: Text(device.name ?? device.deviceId),
                  subtitle: Text(device.deviceId),
                  trailing: Text('${device.rssi ?? ''} dBm'),
                  selected: device.deviceId == bleLink.deviceId,
                  onTap: () {
                    configController.select(device);
                    onSelected?.call(device);
                  },
                ),
            ],
          },
        ),
      ),
    );
  }
}
