import 'dart:typed_data';

import 'package:struct_data/struct_data.dart';
import 'package:test/test.dart';

/// Device memory image read and written in bounded slices.
class _MemImage(final Uint8List bytes) with Sliceable<Uint8List> {
  @override
  int get totalLength => bytes.length;
  @override
  Uint8List slice(int start, int end) => Uint8List.sublistView(bytes, start, end);
}

void main() {
  group('Slicer', () {
    (int, int) range(int start, int end) => (start, end);

    test('slices cover the whole range exactly once, in order', () {
      expect(Slicer(range, 80).slices(32), [(0, 32), (32, 64), (64, 80)]);
    });

    test('the last slice carries the remainder', () {
      expect(Slicer(range, 80).slices(32).last, (64, 80));
    });

    test('an exact multiple has no partial slice', () {
      expect(Slicer(range, 64).slices(32), [(0, 32), (32, 64)]);
    });

    test('a zero-length range yields no slices', () {
      expect(Slicer(range, 0).slices(32), isEmpty);
    });

    test('a slice length past the range yields the range whole', () {
      expect(Slicer(range, 10).slices(32), [(0, 10)]);
    });

    test('RecordSlices seeds the same partition from a record', () {
      expect((start: 0, end: 80).slices((s, e) => (start: s, end: e), 80, 32), [(start: 0, end: 32), (start: 32, end: 64), (start: 64, end: 80)]);
    });
  });

  group('Sliceable', () {
    final image = _MemImage(Uint8List.fromList(List.generate(80, (i) => i)));

    test('slice sizes are the bound, then the remainder', () {
      expect(image.slices(32).map((e) => e.length), [32, 32, 16]);
    });

    test('concatenated slices rebuild the image, each byte exactly once', () {
      expect(image.slices(32).expand((e) => e), image.bytes);
    });

    test('a zero-length image yields no slices', () {
      expect(_MemImage(Uint8List(0)).slices(32), isEmpty);
    });
  });

  group('TypedDataSlices.typedSlices', () {
    final data = Uint8List.fromList(List.generate(80, (i) => i));

    test('slices cover the data exactly once, in order', () {
      final slices = data.typedSlices(32).toList();
      expect(slices.map((e) => e.length), [32, 32, 16]);
      expect(slices.map((e) => e.offsetInBytes), [0, 32, 64]);
      expect(slices.expand((e) => e), data);
    });

    test('slices are zero-copy views: a write through a slice lands in the data', () {
      final copy = Uint8List.fromList(data);
      copy.typedSlices(32).last[0] = 0xEE;
      expect(copy[64], 0xEE);
    });

    test('slice length is in elements of the list type', () {
      expect(Uint16List(5).typedSlices(2).map((e) => e.length), [2, 2, 1]);
    });

    test('empty data yields no slices', () {
      expect(Uint8List(0).typedSlices(32), isEmpty);
    });

    test('a slice length below one throws RangeError', () {
      expect(() => data.typedSlices(0).toList(), throwsRangeError);
    });
  });
}
