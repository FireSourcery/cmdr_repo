import 'dart:typed_data';

import 'package:cmdr/connection/base/link.dart';
import 'package:cmdr/connection/links/ble_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

import 'fakes/fake_ble_platform.dart';

const String _device = 'aa:bb:cc:dd:ee:ff';
const BleUartService _uart = BleLink.nordicUart;

/// The UART service with RX writable as [rxProperties], TX notifying.
List<BleService> _uartServices([List<CharacteristicProperty> rxProperties = const [CharacteristicProperty.writeWithoutResponse]]) => [
  BleService(_uart.service, [
    BleCharacteristic(_uart.rx, rxProperties, []),
    BleCharacteristic(_uart.tx, [CharacteristicProperty.notify], []),
  ]),
];

Uint8List _bytes(int length, [int from = 0]) => Uint8List.fromList([for (var i = 0; i < length; i++) from + i]);

/// Pins [BleLink] against a fake platform: the session, the notify stream as [Link.streamIn], and the MTU chunking.
void main() {
  late FakeBlePlatform platform;
  late BleLink link;

  Future<BleLink> connected(FakeBlePlatform fake) async {
    UniversalBle.setInstance(platform = fake);
    link = BleLink(deviceId: _device);
    expect(await link.connect(), isA<LinkConnected>());
    return link;
  }

  tearDown(() => link.dispose());

  test('connects the device and subscribes to TX', () async {
    await connected(FakeBlePlatform(services: _uartServices()));

    expect(link.isConnected, isTrue);
    expect(link.status.value, isA<LinkConnected>());
    expect(platform.subscribed, [BleUuidParser.string(_uart.tx)]);
  });

  test('TX notifications are the link input', () async {
    await connected(FakeBlePlatform(services: _uartServices()));
    final received = link.streamIn!.first;

    platform.updateCharacteristicValue(_device, _uart.tx, _bytes(4), null, serviceId: _uart.service);

    expect(await received, _bytes(4));
  });

  test('a frame longer than one write goes out in MTU - 3 chunks, in order, without response where RX allows', () async {
    await connected(FakeBlePlatform(services: _uartServices()));

    await link.send(_bytes(50));

    expect([for (final write in platform.writes) write.value], [_bytes(20), _bytes(20, 20), _bytes(10, 40)]);
    expect(platform.writes.map((write) => write.property), everyElement(BleOutputProperty.withoutResponse));
  });

  test('the chunk follows the negotiated MTU, and RX without write-without-response writes with response', () async {
    await connected(FakeBlePlatform(services: _uartServices([CharacteristicProperty.write]), mtu: 103));

    await link.send(_bytes(150));

    expect(platform.writes.map((write) => write.value.length), [100, 50]);
    expect(platform.writes.map((write) => write.property), everyElement(BleOutputProperty.withResponse));
  });

  test('concurrent frames do not interleave their chunks', () async {
    await connected(FakeBlePlatform(services: _uartServices(), writeDelay: const Duration(milliseconds: 5)));

    await Future.wait([link.send(_bytes(40)), link.send(_bytes(40, 100))]);

    expect([for (final write in platform.writes) write.value], [_bytes(20), _bytes(20, 20), _bytes(20, 100), _bytes(20, 120)]);
  });

  test('the device dropping the link ends the input, as a pulled cable does', () async {
    await connected(FakeBlePlatform(services: _uartServices()));
    final Future<void> done = link.streamIn!.drain<void>();

    platform.updateConnection(_device, false);

    await expectLater(done, completes);
  });

  test('a device without the UART service does not connect, and is let go', () async {
    UniversalBle.setInstance(platform = FakeBlePlatform(services: [BleService('180f', [])]));
    link = BleLink(deviceId: _device);

    expect(await link.connect(), isA<LinkError>());
    expect(link.isConnected, isFalse);
    expect(platform.disconnects, [_device]);
  });

  test('disconnect ends the session and lets the device go', () async {
    await connected(FakeBlePlatform(services: _uartServices()));

    expect(link.disconnect(), isA<LinkDisconnected>());
    expect(link.isConnected, isFalse);
    await pumpEventQueue();
    expect(platform.disconnects, [_device]);
  });

  test('no device selected is an error, before any platform call', () async {
    UniversalBle.setInstance(platform = FakeBlePlatform());
    link = BleLink();

    expect(await link.connect(), isA<LinkError>());
    expect(platform.disconnects, isEmpty);
  });
}
