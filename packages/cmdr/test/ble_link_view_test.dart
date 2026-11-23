import 'package:cmdr/connection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

import 'fakes/fake_ble_platform.dart';

/// Pins the scan and the pick: named devices are listed nearest first, and a tap selects one for [BleLink.connect].
void main() {
  late FakeBlePlatform platform;
  late BleLinkConfigController controller;

  setUp(() {
    UniversalBle.setInstance(platform = FakeBlePlatform());
    controller = BleLinkConfigController(BleLink());
  });
  tearDown(() => controller.dispose());

  Widget app(List<Widget> children) => MaterialApp(home: Scaffold(body: Column(children: children)));

  testWidgets('a scan lists the named devices nearest first; the unnamed are left out', (tester) async {
    await tester.pumpWidget(app([BleLinkView.device(controller), Expanded(child: BleLinkView.devices(controller))]));
    await tester.tap(find.byTooltip('Scan for devices'));
    await tester.pump();

    platform.updateScanResult(BleDevice(deviceId: 'aa:00:00:00:00:01', name: 'Far', rssi: -90));
    platform.updateScanResult(BleDevice(deviceId: 'aa:00:00:00:00:02', name: 'Near', rssi: -40));
    platform.updateScanResult(BleDevice(deviceId: 'aa:00:00:00:00:03', name: null, rssi: -30));
    await tester.pump();

    expect(platform.scanning, isTrue);
    expect(find.byTooltip('Stop scan'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Near')).dy, lessThan(tester.getTopLeft(find.text('Far')).dy));
    expect(find.text('aa:00:00:00:00:03'), findsNothing);
  });

  testWidgets('a pick selects the device, ends the scan, and is reported', (tester) async {
    BleDevice? picked;
    await tester.pumpWidget(app([BleLinkView.device(controller), Expanded(child: BleLinkView.devices(controller, onSelected: (device) => picked = device))]));
    await tester.tap(find.byTooltip('Scan for devices'));
    await tester.pump();
    platform.updateScanResult(BleDevice(deviceId: 'aa:00:00:00:00:02', name: 'Kelly', rssi: -40));
    await tester.pump();

    await tester.tap(find.text('Kelly'));
    await tester.pump();

    expect(controller.bleLink.deviceId, 'aa:00:00:00:00:02');
    expect(picked?.deviceId, 'aa:00:00:00:00:02');
    expect(platform.scanning, isFalse);
    expect(find.widgetWithText(InputDecorator, 'Kelly'), findsNWidgets(2)); // the field, and the list row
  });
}
