import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:synchronized/synchronized.dart';
import 'package:universal_ble/universal_ble.dart';

import '../base/link.dart';

/// A UART-style GATT service: the host writes [rx], the device notifies on [tx]. One characteristic may serve as both.
typedef BleUartService = ({String service, String rx, String tx});

///
/// Bluetooth LE link over a [BleUartService], by universal_ble.
///
/// A frame larger than one write goes out in MTU-sized chunks; the receiving end reassembles a byte stream, as from a
/// serial port.
///
class BleLink({
  /// View/selection buffer — the device chosen by the user before connecting, as [SerialLink.portConfigName].
  var String? deviceId,
  var BleUartService uart = BleLink.nordicUart,
}) implements Link {
  /// The Nordic UART Service.
  static const BleUartService nordicUart = (service: '6e400001-b5a3-f393-e0a9-e50e24dcca9e', rx: '6e400002-b5a3-f393-e0a9-e50e24dcca9e', tx: '6e400003-b5a3-f393-e0a9-e50e24dcca9e');

  static const Duration connectTimeout = Duration(seconds: 10);

  /// The largest ATT MTU asked for; the platform answers what the link negotiated.
  static const int _mtuRequest = 247;

  /// The ATT MTU every link supports (Bluetooth Core, Vol 3 Part F 3.2.8); used where the platform cannot report one.
  static const int _mtuMin = 23;

  /// The ATT write header within each MTU.
  static const int _attHeader = 3;

  String? _sessionId;
  StreamController<Uint8List>? _rx;
  StreamSubscription<Uint8List>? _notifications;
  StreamSubscription<bool>? _connection;
  int _chunkLength = _mtuMin - _attHeader;
  bool _writeWithoutResponse = false;
  final Lock _sendLock = Lock(); // one frame's chunks are not interleaved with another's

  @override
  String? get portActiveName => _sessionId;

  /// The TX notifications. Ends when the device drops the link, so the reader closes as on a pulled cable.
  @override
  Stream<Uint8List>? get streamIn => _rx?.stream;

  @override
  bool get isConnected => _sessionId != null;

  @override
  final ValueNotifier<LinkStatus> status = ValueNotifier(const LinkDisconnected());

  @override
  Future<LinkStatus> connect() async {
    if (deviceId == null) return status.value = const LinkError('No Device Selected');
    await _close(); // each connect is a new session

    final String id = deviceId!;
    try {
      await UniversalBle.connect(id, timeout: connectTimeout);
      _sessionId = id;
      final BleCharacteristic? rx = _characteristicOf(await UniversalBle.discoverServices(id), uart.rx);
      if (rx == null) return status.value = LinkError('No UART Service on $id');

      _writeWithoutResponse = rx.properties.contains(CharacteristicProperty.writeWithoutResponse);
      _chunkLength = await _mtuOf(id) - _attHeader;
      _rx = StreamController<Uint8List>();
      _notifications = UniversalBle.characteristicValueStream(id, uart.tx, serviceId: uart.service).listen(_rx!.add);
      _connection = UniversalBle.connectionStream(id).listen((connected) {
        if (!connected) _rx?.close();
      });
      await UniversalBle.subscribeNotifications(id, uart.service, uart.tx);
      return status.value = LinkConnected(id);
    } on Exception catch (e) {
      return status.value = LinkError('$e');
    } finally {
      if (!status.value.isConnected) await _close(); // a session that did not open frees its device
    }
  }

  @override
  LinkStatus disconnect() {
    if (!isConnected) return const LinkDisconnected('Not Connected');

    final String id = _sessionId!;
    unawaited(_close());
    return status.value = LinkDisconnected(id);
  }

  BleCharacteristic? _characteristicOf(List<BleService> services, String uuid) => services
      .where((service) => BleUuidParser.compareStrings(service.uuid, uart.service))
      .expand((service) => service.characteristics)
      .where((characteristic) => BleUuidParser.compareStrings(characteristic.uuid, uuid))
      .firstOrNull;

  /// Web cannot report the MTU.
  static Future<int> _mtuOf(String id) async {
    try {
      return await UniversalBle.requestMtu(id, _mtuRequest);
    } on UniversalBleException {
      return _mtuMin;
    }
  }

  /// Ends the session. [isConnected] reads false at once; the device's disconnect completes after.
  Future<void> _close() async {
    final String? id = _sessionId;
    _sessionId = null;
    _rx?.close(); // not awaited: a stream never listened to completes its close only once listened
    _rx = null;
    await _connection?.cancel();
    _connection = null;
    await _notifications?.cancel();
    _notifications = null;
    if (id != null) await UniversalBle.disconnect(id);
  }

  @override
  Future<void> dispose() => _close();

  /// A notify link pushes: what arrives is on [streamIn].
  @override
  Future<Uint8List?> recv([int? byteCount]) async => null;

  @override
  Future<void> send(Uint8List bytes) => _sendLock.synchronized(() async {
    for (var start = 0; start < bytes.length; start += _chunkLength) {
      await UniversalBle.write(_sessionId!, uart.service, uart.rx, Uint8List.sublistView(bytes, start, min(start + _chunkLength, bytes.length)), withoutResponse: _writeWithoutResponse);
    }
  });

  /// Nothing is buffered on the host: notifications go straight to [streamIn].
  @override
  void flushInput() {}

  @override
  void flushOutput() {}
}
