import 'dart:typed_data';

import 'package:cmdr/connection/mot_connection/mot_packet.dart';
import 'package:cmdr/connection/mot_connection/mot_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

MemWriteRequestValues _write(int size, {int? dataLength}) => (address: 0x100, size: size, config: 3, data: Uint8List.fromList(List.generate(dataLength ?? size, (i) => i + 1)));

void main() {
  group('MemWriteRequest.build', () {
    late Uint8List buffer;
    setUp(() => buffer = Uint8List(64));

    test('a 16-byte write succeeds in a buffer left dirty by a 32-byte read', () {
      MemReadRequest.cast(buffer).build((address: 0, size: 32, config: 0));

      final meta = MemWriteRequest.cast(buffer).build(_write(16));

      expect(meta.length, 16 + 8);
      expect(buffer[4], 16);
      expect(buffer.sublist(8, 24), List.generate(16, (i) => i + 1));
    });

    test('an oversize request throws an ArgumentError naming the size', () {
      expect(
        () => MemWriteRequest.cast(buffer).build(_write(20)),
        throwsA(isA<ArgumentError>().having((e) => e is RangeError, 'is RangeError', false).having((e) => e.toString(), 'message', contains('20'))),
      );
    });

    test('data shorter than size throws RangeError from the copy', () {
      expect(() => MemWriteRequest.cast(buffer).build(_write(8, dataLength: 4)), throwsRangeError);
    });

    test('data longer than size writes only size bytes', () {
      final meta = MemWriteRequest.cast(buffer).build(_write(4, dataLength: 16));

      expect(meta.length, 4 + 8);
      expect(buffer.sublist(8, 13), [1, 2, 3, 4, 0]);
    });
  });

  group('Mem wire bounds', () {
    test('read slices by the payload max, write by the write max', () {
      expect(MemReadRequest.sizeMax, 32);
      expect(MemWriteRequest.sizeMax, 16);
      expect(DataModeData.sizeMax, 32);
    });
  });

  group('MemReadRequestValues.slices', () {
    test('slices cover [address, address + size) exactly once, config carried', () {
      final slices = (address: 0x1000, size: 80, config: 3).slices.toList();
      expect(slices.map((e) => e.address), [0x1000, 0x1020, 0x1040]);
      expect(slices.map((e) => e.size), [32, 32, 16]);
      expect(slices.every((e) => e.config == 3), isTrue);
    });

    test('each slice begins where the previous ended, sizes sum to the range', () {
      final slices = (address: 0x1000, size: 80, config: 0).slices.toList();
      for (var i = 1; i < slices.length; i++) {
        expect(slices[i].address, slices[i - 1].address + slices[i - 1].size);
      }
      expect(slices.fold(0, (sum, e) => sum + e.size), 80);
    });

    test('an exact multiple has no partial slice', () {
      expect((address: 0, size: 64, config: 0).slices.map((e) => e.size), [32, 32]);
    });

    test('a size within one packet is a single request', () {
      expect((address: 0x1000, size: 20, config: 0).slices, [(address: 0x1000, size: 20, config: 0)]);
    });

    test('zero size yields no requests', () {
      expect((address: 0, size: 0, config: 0).slices, isEmpty);
    });
  });

  group('MemWriteRequestValues.slices', () {
    Uint8List image(int length) => Uint8List.fromList(List.generate(length, (i) => i));

    test('slice sizes are the write bound, then the remainder; addresses advance by the bound', () {
      final slices = (address: 0x2000, size: 40, config: 1, data: image(40)).slices.toList();
      expect(slices.map((e) => e.size), [16, 16, 8]);
      expect(slices.map((e) => e.address), [0x2000, 0x2010, 0x2020]);
    });

    test('the first size bytes of each slice data rebuild the image exactly once', () {
      final data = image(40);
      final slices = (address: 0, size: 40, config: 0, data: data).slices;
      expect(slices.expand((e) => e.data.take(e.size)), data);
    });

    test('every slice builds a packet, trailing data past size stays unread', () {
      final buffer = Uint8List(64);
      for (final slice in (address: 0, size: 40, config: 0, data: image(40)).slices) {
        expect(MemWriteRequest.cast(buffer).build(slice).length, slice.size + 8);
      }
    });

    test('zero size yields no requests', () {
      expect((address: 0, size: 0, config: 0, data: Uint8List(0)).slices, isEmpty);
    });
  });
}
