import 'dart:typed_data';

import 'package:cmdr/connection/base/link.dart';
import 'package:cmdr/connection/base/protocol.dart';
import 'package:cmdr/connection/mot_connection/mot_packet.dart';
import 'package:cmdr/connection/mot_connection/mot_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_link.dart';

const MotPacketCodec _codec = MotPacketCodec();
const Duration _timeout = Duration(milliseconds: 50);
final Matcher _unexpectedRx = isA<ProtocolException>().having((e) => e.message, 'message', 'Unexpected Rx');
final Matcher _noMatchingRx = isA<ProtocolException>().having((e) => e.message, 'message', 'No matching socket');

/// A [Protocol] that keeps what reaches its error path.
class _RecordingProtocol(super.link, super.codec) extends Protocol {
  final List<Object> errors = [];

  @override
  void onError(Object error) => errors.add(error);
}

VersionResponseValues _version(int protocol) => (protocol: protocol, library: 0, firmware: 0);

Uint8List _versionFrame(int protocol, {int sequence = 0}) {
  final PacketBuffer frame = PacketBuffer(_codec);
  frame.buildHeader(MotPacketRequestId.MOT_PACKET_VERSION, VersionResponse.cast(Uint8List.sublistView(frame.storage, _codec.dataFormat.headerLength)).build(_version(protocol)), sequence);
  return Uint8List.fromList(frame.bytes);
}

Uint8List _controlFrame(PacketControlId id) => Uint8List.fromList((PacketBuffer(_codec)..buildControl(id)).bytes);

/// The device's STOP answer: a uint16 Status padded to sizeof(MotPacket_StopResp_T), 4 under `aligned(4)`.
Uint8List _stopFrame(int status) {
  final PacketBuffer frame = PacketBuffer(_codec);
  frame.storage.setUint16(_codec.dataFormat.headerLength, status, Endian.little);
  frame.buildHeader(MotPacketRequestId.MOT_PACKET_STOP_ALL, const PayloadMeta(4));
  return Uint8List.fromList(frame.bytes);
}

int _idOf(Uint8List frame) => frame[1];

void main() {
  late FakeLink link;
  late _RecordingProtocol protocol;
  late MotProtocolSocket socket;

  setUp(() {
    link = FakeLink();
    protocol = _RecordingProtocol(link, _codec)..begin();
    socket = MotProtocolSocket(protocol);
  });
  tearDown(() => link.dispose());

  test('a response arriving after its request timed out does not complete the next request', () async {
    link.onSend = (_) => link.unread.add(_versionFrame(1)); // answered, but still in the port when the request gives up
    expect(await socket.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout), isNull);

    link.onSend = (_) => link.receive(_versionFrame(2));
    expect(await socket.version(), _version(2));
  });

  test('an answer short a byte costs its own request only: the frame in progress expires before the next answer', () async {
    link.onSend = (_) => link.receive(Uint8List.sublistView(_versionFrame(1), 0, _versionFrame(1).length - 1)); // one byte lost on the wire
    expect(await socket.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: const Duration(milliseconds: 300)), isNull); // past the transformer's frameIdleTimeout

    link.onSend = (_) => link.receive(_versionFrame(2));
    expect(await socket.version(), _version(2));
  });

  test('a stray packet while idle reaches the error callback and does not throw', () async {
    protocol.mapRequestResponse(MotPacketRequestId.MOT_PACKET_VERSION, socket);

    link
      ..receive(_versionFrame(1))
      ..receive(_versionFrame(2));
    await pumpEventQueue();

    expect(protocol.errors, [_unexpectedRx, _unexpectedRx]);
  });

  test('a data mode step with no response sends no ACK', () async {
    protocol.mapSync(socket);
    link.onSend = (_) => link.receive(_controlFrame(MotPacketControlId.MOT_PACKET_SYNC_ACK));
    expect(await socket.writeDataModeStream(Uint8List(4)).toList(), [4]);

    link.onSend = null;
    expect(await socket.endDataModeWrite(), isNull);
    await pumpEventQueue();

    expect(link.sent.map(_idOf), [MotPacketRequestId.MOT_PACKET_DATA_MODE_DATA.intId]);
  });

  test('ping and a concurrent request do not share the latch', () async {
    link.onSend = (bytes) => link.receive(_idOf(bytes) == MotPacketControlId.MOT_PACKET_PING.intId ? _controlFrame(MotPacketControlId.MOT_PACKET_PING) : _versionFrame(3));

    final Future<VersionResponseValues?> version = socket.version();
    final Future<PacketControlId?> ping = socket.pingDefault();

    expect(await version, _version(3));
    expect(await ping, MotPacketControlId.MOT_PACKET_PING);
    expect(protocol.errors, isEmpty);
  });

  group('response routing', () {
    test('responses interleaved across two outstanding sockets land on the right ones', () async {
      final MotProtocolSocket socketB = MotProtocolSocket(protocol);

      final Future<VersionResponseValues?> version = socket.version();
      final Future<int?> stop = socketB.stopMotors();
      await pumpEventQueue();
      expect(link.sent, hasLength(2));

      link
        ..receive(_stopFrame(0x1234)) // the second request's answer first
        ..receive(_versionFrame(5));

      expect(await stop, 0x1234);
      expect(await version, _version(5));
      expect(protocol.errors, isEmpty);
    });

    test('a timeout on one socket leaves the answer another socket is still receiving', () async {
      final MotProtocolSocket socketB = MotProtocolSocket(protocol);

      final Future<VersionResponseValues?> unanswered = socket.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout); // times out at 50 ms
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final Future<int?> stop = socketB.stopMotors();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final Uint8List answer = _stopFrame(0x1234);
      link.receive(Uint8List.sublistView(answer, 0, 5)); // 40 ms: the first read of the answer
      await Future<void>.delayed(const Duration(milliseconds: 20));
      link.receive(Uint8List.sublistView(answer, 5)); // 60 ms: the rest, after the other socket's timeout

      expect(await unanswered, isNull);
      expect(await stop, 0x1234);
    });

    test('a response under an id no socket requested is dropped, and the request times out to null', () async {
      link.onSend = (_) => link.receive(_stopFrame(0)); // a STOP answer to a VERSION request
      expect(await socket.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout), isNull);

      expect(protocol.errors, [_noMatchingRx]);
    });

    test('two sockets outstanding on one id, no echo: the most recent request takes the answer, the first times out', () async {
      final MotProtocolSocket socketB = MotProtocolSocket(protocol);

      final Future<VersionResponseValues?> first = socket.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout);
      await pumpEventQueue();
      final Future<VersionResponseValues?> second = socketB.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout);
      await pumpEventQueue();

      link.receive(_versionFrame(7)); // sequence 0: a device that does not echo

      expect(await second, _version(7)); // the unsequenced slot: the most recent socket wins
      expect(await first, isNull);
      expect(protocol.errors, isEmpty);
    });

    test('echoed sequences resolve two outstanding requests on one id, oldest answered first', () async {
      final MotProtocolSocket socketB = MotProtocolSocket(protocol);

      final Future<VersionResponseValues?> first = socket.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout);
      await pumpEventQueue();
      final Future<VersionResponseValues?> second = socketB.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout);
      await pumpEventQueue();

      final int seqOfFirst = link.sent[0][3]; // the Sequence byte each request went out with
      final int seqOfSecond = link.sent[1][3];
      expect(seqOfFirst, isNot(0));
      expect(seqOfFirst, isNot(seqOfSecond));

      link
        ..receive(_versionFrame(1, sequence: seqOfFirst))
        ..receive(_versionFrame(2, sequence: seqOfSecond));

      expect(await first, _version(1)); // lands on its own socket, not "most recent"
      expect(await second, _version(2));
      expect(protocol.errors, isEmpty);
    });

    test("a response carrying another exchange's sequence is dropped, and the request times out to null", () async {
      final Future<VersionResponseValues?> request = socket.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout);
      await pumpEventQueue();

      link.receive(_versionFrame(9, sequence: link.sent[0][3] + 1)); // a late answer to an earlier request

      expect(await request, isNull);
      expect(protocol.errors, [_unexpectedRx]);
    });
  });

  group('the link status', () {
    late List<LinkStatus> statuses;
    setUp(() {
      statuses = [];
      link.status.addListener(() => statuses.add(link.status.value));
    });

    test('a read error is reported, disconnects the link, and notifies once', () async {
      link.receiveError(Exception('unplugged'));
      await pumpEventQueue();

      expect(protocol.errors, [isA<Exception>()]);
      expect(statuses, [isA<LinkDisconnected>()]);
      expect(link.isConnected, isFalse);
    });

    test('a failed write is reported, and disconnects the link', () async {
      link.onSend = (_) => throw Exception('write failed');
      expect(await socket.requestResponse(MotPacketRequestId.MOT_PACKET_VERSION, null, timeout: _timeout), isNull);

      expect(protocol.errors, [isA<Exception>()]);
      expect(statuses, [isA<LinkDisconnected>()]);
    });

    test('the end of the link stream disconnects the link', () async {
      await link.dispose();
      await pumpEventQueue();

      expect(statuses, [isA<LinkDisconnected>()]);
    });

    test('after end, the end of the link stream leaves the link connected', () async {
      protocol.end();
      await link.dispose();
      await pumpEventQueue();

      expect(statuses, isEmpty);
    });

    test('a corrupt frame is reported, and the link stays connected', () async {
      link.receive(_versionFrame(1)..[4] ^= 0xFF);
      await pumpEventQueue();

      expect(protocol.errors, [PacketStatusException.checksum]);
      expect(statuses, isEmpty);
    });

    test('connect completes with the status it publishes', () async {
      link.disconnect();

      await expectLater(link.connect(), completion(isA<LinkConnected>()));
      expect(statuses, [isA<LinkDisconnected>(), isA<LinkConnected>()]);
    });

    test('a reconnect moves the status back, and the next session is watched', () async {
      link.receiveError(Exception('unplugged'));
      await pumpEventQueue();
      await link.connect();
      protocol.begin();
      link.receiveError(Exception('unplugged'));
      await pumpEventQueue();

      expect(statuses, [isA<LinkDisconnected>(), isA<LinkConnected>(), isA<LinkDisconnected>()]);
    });
  });
}
