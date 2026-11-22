import 'dart:async';

import 'package:meta/meta.dart';
import 'package:synchronized/synchronized.dart';
import 'package:struct_data/packet.dart';

import 'link.dart';

/// Hold Link, Format, and common state
class Protocol(final Link link, final PacketCodec codec) {
  /// Keyed by `(wire byte, sequence)`, not by [PacketId]: a response is its own id and may
  /// share its request's byte, so the two are different objects that must route to the same
  /// socket. Sequence 0 is the unsequenced slot — control frames, a device that does not echo
  /// — where the most recent socket wins. Entries are never unmapped: a stale `(id, sequence)`
  /// routes a late answer to the socket that asked, which drops it by sequence, and the
  /// rolling counter bounds the table at 255 entries per id.
  final Map<(int, int), ProtocolSocket> respSocketMap = {};
  final Lock _lock = Lock();

  /// Per-exchange tag, echoed by the device into its answer — the wire's name for one
  /// outstanding request. Rolls 1..255; 0 stays "unsequenced".
  int _sequence = 0;
  int nextSequence() => _sequence = _sequence % 255 + 1;

  StreamSubscription<Packet>? _packetSubscription; // state for is started
  /// begin Socket Rx, once per link session: each connect opens a new reader, and a [PacketTransformer] binds once.
  /// Errors ahead of the transformer are the link's own; the end of its stream ends the session.
  void begin() {
    _packetSubscription?.cancel();
    _packetSubscription = link.streamIn?.handleError(_onLinkError).transform(codec.transformer).listen(_demux, onError: onError, onDone: link.disconnect);
  }

  void end() {
    _packetSubscription?.cancel();
    _packetSubscription = null;
  }

  /// central distributor for socket streams
  ///
  /// An echoed sequence names its exchange exactly; sequence 0 — a control frame, or a device
  /// that does not echo — falls back to the id's unsequenced slot, the most recent requester.
  //  if sockets implements listen on the transformed stream, although the observer pattern is still implemented,
  //  the check id routine must run for each socket. but a map would not be necessary.
  void _demux(Packet packet) {
    debugLog("RX $packet");
    if (respSocketMap[(packet.idField, packet.header.sequenceField)] ?? respSocketMap[(packet.idField, 0)] case ProtocolSocket socket) {
      socket.add(packet);
    } else {
      onError(const ProtocolException('No matching socket'));
    }
  }

  @protected
  Future<void> trySend(Packet packet) async {
    // A guard, not the old debug assert: a disconnect races the poll and push streams by
    // design, so the link's state is wire state. Throwing fails the exchange at once — in
    // every build mode — instead of sending into a dead port and arming its recv timeout.
    if (!link.isConnected) throw const ProtocolException('Link down');
    try {
      debugLog("TX $packet");
      return await link.send(packet.bytes); // lock buffer, or await on blocking function
    } on TimeoutException {
      debugLog("trySend Timeout");
    } catch (e) {
      _onLinkError(e);
    } finally {}
  }

  /// `listenResponse` - map responseId to socket. Control shapes carry no sequence, so the
  /// unsequenced slot: most recent socket wins.
  void mapResponse(PacketId responseId, ProtocolSocket socket) {
    _lock.synchronized(() {
      respSocketMap[(responseId.intId, 0)] = socket;
    });
  }

  // use the same id if responseId is not defined
  /// Both slots: the exchange's own under [sequence], and the unsequenced fallback for a
  /// device that answers sequence 0.
  void mapRequestResponse(PacketRequestId requestId, ProtocolSocket socket, [int sequence = 0]) {
    respSocketMap[(requestId.responseId, sequence)] = socket;
    respSocketMap[(requestId.responseId, 0)] = socket;
  }

  // sync packets do not carry a sequence: map all sync ids to the socket requesting sync. 1 stateful request active max
  // alternatively send ack to all sockets
  void mapSync(ProtocolSocket socket) {
    _lock.synchronized(() {
      respSocketMap[(codec.ack.intId, 0)] = socket;
      respSocketMap[(codec.nack.intId, 0)] = socket;
      respSocketMap[(codec.abort.intId, 0)] = socket;
    });
  }

  // Future<R?> requestResponse <T, R>(PacketRequestId<T, R> requestId, T requestArgs, {Duration timeout = reqRespTimeoutDefault}) async {
  //   return await sendRequest(requestId, requestArgs).then((value) async => await recvResponse(requestId, reqStateMeta: value));
  // }

  // directly map completer version
  // final Map<PacketId, Completer<Packet>> _pending = {};

  // Future<Packet> request(Packet outgoing, PacketId responseId) {
  //   final completer = Completer<Packet>();
  //   _pending[responseId /* ??outgoing.packetId.responseId */] = completer;
  //   trySend(outgoing);
  //   return completer.future;
  // }

  // Future<Packet> request(PacketId id, Packet outgoing, {Duration timeout}) {
  //   final completer = Completer<Packet>();
  //   _pending[id] = completer;
  //   trySend(outgoing);
  //   return completer.future.timeout(timeout).whenComplete(() => _pending.remove(id));
  // }

  // void _demux(Packet packet) {
  //   final completer = _pending.remove(packet.packetId);
  //   if (completer != null) {
  //     completer.complete(packet);  // data flows through the completer
  //   }
  // }

  /// A failed read or write loses the link: [Link.disconnect] reports it on [Link.status].
  void _onLinkError(Object error) {
    onError(error);
    link.disconnect();
  }

  @protected
  void onError(Object error) {
    switch (error) {
      case ProtocolException():
      // handleProtocolException(error);
      case PacketStatusException.checksum:
      case PacketStatusException.meta:
      // link.flushInput();
      case TimeoutException():
        debugLog("Protocol Timeout");
      case Exception():
        debugLog("Protocol Unnamed Exception");
        debugLog(error);
      default:
        debugLog(error);
    }
  }
}

// a thread of messaging with buffers
class ProtocolSocket implements Sink<Packet> {
  ProtocolSocket._(this.protocol, this.packetBufferIn, this.packetBufferOut);
  ProtocolSocket(this.protocol) : packetBufferIn = PacketBuffer(protocol.codec), packetBufferOut = PacketBuffer(protocol.codec);

  @protected
  final Protocol protocol; // optionally make this mutable
  @protected
  final PacketBuffer packetBufferIn; // alternatively implement lock on buffers
  @protected
  final PacketBuffer packetBufferOut;

  PacketCodec get codec => protocol.codec;

  final Lock _lock = Lock();

  Completer<Packet>? _recved; // sync completer: latches a received packet and calls parse as soon as complete() is called. Null while idle: nothing sent awaits an answer.

  int _txSequence = 0; // the current exchange's wire tag; what an echoing device sends back

  int waitingOnLockCount = 0;
  // ProtocolException status = ProtocolException.ok; // use eventSink

  final Stopwatch timer = Stopwatch()..start();

  //
  static const Duration timeoutDefault = Duration(milliseconds: 500);
  static const Duration rxTimeoutDefault = Duration(milliseconds: 500);
  static const Duration reqRespTimeoutDefault = Duration(milliseconds: 1000);
  static const Duration datagramDelay = Duration(milliseconds: 1);

  /// async function maintains state
  /// locks buffer
  /// returns null on Exception, may occur before reaching parse
  ///
  /// return results as view of packet buffer passed in => no double buffer or memory allocation
  /// receiving buffer unlocks, values returned as view of buffer. caller ensure they are processed, before calling request again.
  ///
  /// Arguments in values, or struct + meta
  /// R - Response Payload Values
  /// T - Request Payload Values
  ///
  /// Caller ensure connection is available
  Future<R?> requestResponse<T, R>(PacketRequestId<T, R> requestId, T requestArgs, {Duration timeout = reqRespTimeoutDefault, ProtocolSyncOptions? syncOptions}) async {
    waitingOnLockCount++;
    try {
      return await _lock.synchronized<R?>(
        () async {
          debugLog('');
          debugLog('--- New Request');
          debugLog('Socket [$hashCode] Request [$requestId] | waiting on lock [$waitingOnLockCount]');

          if (syncOptions != null) {
            return await _requestResponseOptions<T, R>(requestId, requestArgs, syncOptions: syncOptions, timeout: timeout);
          } else {
            return await _requestResponseShort<T, R>(requestId, requestArgs, timeout: timeout);
          }
        },
        timeout: timeout,
      );
    } on TimeoutException catch (e) {
      debugLog(e);
      return null;
    } catch (e) {
      debugLog(e);
      return null;
    } finally {
      debugLog("Socket [$hashCode] Time: ${timer.elapsedMilliseconds}");
      debugLog('--- End Request');
      waitingOnLockCount--;
    }
  }

  /// requestResponse with options
  Future<R?> _requestResponseOptions<T, R>(
    PacketRequestId<T, R> requestId,
    T requestArgs, {
    ProtocolSyncOptions syncOptions = ProtocolSyncOptions.none,
    Duration timeout = reqRespTimeoutDefault,
  }) async {
    if (syncOptions.recvSync) protocol.mapSync(this); // map sync before sending request

    await sendRequest(requestId, requestArgs); //alternatively without waiting

    if (syncOptions.recvSync) {
      if (await recvSync(timeout) != codec.ack) return null;
      // todo handle case of rx nack
      // if (await recvSync() case PacketControlId? id when id != codec.ack)  return Future.error(id ?? TimeoutException());
    }

    final R? response = await recvResponse(requestId, timeout: timeout);

    if (response == null) return null;

    if (syncOptions.sendSync) await sendSync(codec.ack);
    return response;
  }

  /// without options
  Future<R?> _requestResponseShort<T, R>(PacketRequestId<T, R> requestId, T requestArgs, {Duration timeout = reqRespTimeoutDefault}) async {
    return await sendRequest(requestId, requestArgs).then((_) async => await recvResponse(requestId, timeout: timeout));
  }

  /// handle build and send using request side of packet
  // call lock. buffers must lock, if sockets are shared, i.e not uniquely allocated per thread
  // alternatively lock out buffer only
  @protected
  Future<PayloadMeta> sendRequest<V>(PacketRequestId<V, dynamic> packetId, V requestArgs) async {
    _txSequence = protocol.nextSequence();
    protocol.mapRequestResponse(packetId, this, _txSequence); // request always paired with response, so map here
    packetBufferIn.clear();
    _recved = Completer<Packet>.sync(); // arm latch before send; also discards any stale post-completion packet

    final PayloadMeta requestMeta = packetBufferOut.buildRequest(packetId, requestArgs, sequence: _txSequence);
    timer.reset();
    await protocol.trySend(packetBufferOut.view);
    return requestMeta;
  }

  /// using response side
  @protected
  Future<V?> recvResponse<V>(PacketRequestId<dynamic, V> packetId, {Duration timeout = rxTimeoutDefault}) async {
    return await tryRecv<V>(() => packetBufferIn.parseResponse(packetId), timeout);
  }

  ///
  /// [Sync]
  ///

  ///
  Future<PacketControlId?> ping(covariant PacketControlId id, {covariant PacketControlId? respId, Duration timeout = timeoutDefault}) {
    return _lock.synchronized(() async {
      protocol.mapResponse(respId ?? id, this);
      await sendSync(id);
      return recvSync(timeout);
    });
  }

  /// respondSync
  @protected
  Future<void> sendSync(PacketControlId controlId) {
    _recved = Completer<Packet>.sync(); // arm before send: a ping is answered, an ack or nack may pull the next frame
    packetBufferOut.buildControl(controlId);
    return protocol.trySend(packetBufferOut.view);
  }

  @protected
  Future<PacketControlId?> recvSync([Duration timeout = rxTimeoutDefault]) {
    return tryRecv<PacketControlId>(() => packetBufferIn.controlId, timeout);
  }

  /// Run [step] as one exchange: no other request on this socket interleaves with it.
  @protected
  Future<T> synchronized<T>(Future<T> Function() step) => _lock.synchronized(step);

  // Future<void> sendBytes(Uint8List bytes, {PacketId? id, Duration timeout = timeoutDefault}) async {
  //   // protocol.mapRequestResponse(packetId, this);
  //   packetBufferOut.copy(bytes);
  //   await protocol.trySend(packetBufferOut.view);
  // }

  // Uint8List recvBytes(int bytes, {int timeout = -1}) {
  //   // await tryRecv<Uint8List>(() => packetBufferIn.viewAsBytes, Duration(milliseconds: timeout < 0 ? rxTimeoutDefault.inMilliseconds : timeout));
  //   // return packetBufferIn.viewAsBytes;
  // }

  // host side initiated wait
  // Future<V?> expectResponse<V>(PacketRequestId<dynamic, V> packetId, {PayloadMeta? reqStateMeta, Duration timeout = timeoutDefault}) async {
  //   completer = protocol.mapResponse(packetId.responseId ?? packetId, this);
  //   return await completer.timeout(timeout).then((_) => packetBufferIn.parseResponse<V>(packetId, reqStateMeta));
  // }

  // Future<PacketControlId?> expectSync([Duration timeout = timeoutDefault]) {
  //   protocol.mapSync(this);
  //   return recvSync(timeout);
  // }

  // using sync completer to execute parse immediately, although code it is not the final computation.
  @protected
  Future<R?> tryRecv<R>(R? Function() parse, [Duration timeout = rxTimeoutDefault]) async {
    final Completer<Packet>? latch = _recved;
    if (latch == null) return null;
    try {
      return await latch.future.timeout(timeout).then((_) => parse());
    } on TimeoutException {
      debugLog("Socket Recv Response Timeout");
      if (protocol.link.isConnected) protocol.link.flushInput(); // a late response still in the port is not the next request's
      return null;
    } on ProtocolException catch (e) {
      //should be handled by protocol
      debugLog("Unhandled ProtocolException on Socket");
      debugLog(e.message);
      return null;
    } catch (e) {
      debugLog("ProtocolSocket Exception");
      debugLog(e);
      debugLog(packetBufferIn.viewLengthBytes);
      // payload parser may throw if invalid packet passes header parser as valid
      return null;
    } finally {
      // after a packet, re-arm eagerly, before the gap to the next recv, so the next packet of the exchange is latched. after a timeout, idle: a late one is dropped
      _recved = latch.isCompleted ? Completer.sync() : null;
    }
  }

  // pass Packet pointer, ephemeral, full packet view of shared buffer.
  @override
  void add(Packet event) {
    timer.stop();
    // socket table does not unmap. might receive packets following completion, or while idle
    // a sequenced frame answers one exchange: another's tag is a late answer to an earlier
    // request, dropped even while armed. 0 — control frames, no echo — passes.
    if (event.header.sequenceField case final int seq when seq != 0 && seq != _txSequence) {
      protocol.onError(const ProtocolException('Unexpected Rx'));
      return;
    }
    if (_recved case final Completer<Packet> latch when !latch.isCompleted) {
      packetBufferIn.copy(event.bytes); // sets buffer length to packet length, [PacketTransformer] handles max buffer length
      latch.complete(packetBufferIn.view); // latch: caught even if the recv awaits after this
    } else {
      protocol.onError(const ProtocolException('Unexpected Rx')); // dropped: the buffer may still back the last response's views
    }
  }

  @override
  void close() {
    debugLog('Socket Closed');
  }

  /// Must return as stream, so callback can run following each response. This way eliminates additional buffering.
  /// Reducing to Iterable would direct each element to the same packet buffer.
  Stream<(T segmentArgs, R? segmentResponse)> iterativeRequest<T, R>(PacketRequestId<T, R> requestId, Iterable<T> requestSlices, {Duration delay = datagramDelay}) async* {
    for (final segmentArgs in requestSlices) {
      yield (segmentArgs, await requestResponse<T, R>(requestId, segmentArgs));
      await Future.delayed(delay);
    }
  }

  /// extension
  Stream<R?> periodicRequest<T, R>(PacketRequestId<T, R> requestId, T requestArgs, {Duration delay = datagramDelay}) async* {
    while (true) {
      yield await requestResponse<T, R>(requestId, requestArgs);
      await Future.delayed(delay); // todo as byte time
    }
  }

  Stream<(T segmentArgs, R? segmentResponse)> periodicIterativeRequest<T, R>(PacketRequestId<T, R> requestId, Iterable<T> requestSlices, {Duration delay = datagramDelay}) async* {
    while (true) {
      yield* iterativeRequest<T, R>(requestId, requestSlices, delay: delay);
    }
  }

  /// periodic Response/Write
  Stream<R?> periodicUpdate<T, R>(PacketRequestId<T, R> requestId, T Function() requestArgsGetter, {Duration delay = datagramDelay}) async* {
    while (true) {
      yield await requestResponse<T, R>(requestId, requestArgsGetter());
      await Future.delayed(delay); // todo as byte time
    }
  }
}

enum ProtocolSyncOptions() {
  none,
  sendOnly,
  recvOnly,
  sendAndRecv;

  bool get sendSync => switch (this) {
    none => false,
    sendOnly => true,
    recvOnly => false,
    sendAndRecv => true,
  };
  bool get recvSync => switch (this) {
    none => false,
    sendOnly => false,
    recvOnly => true,
    sendAndRecv => true,
  };
}

class const ProtocolException([final String message = "Undefined Protocol Exception", final int? socketId]) implements Exception {}

void debugLog(Object? message) {
  assert(() {
    print(message);
    return true;
  }());
}
