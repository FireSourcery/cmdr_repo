import 'dart:typed_data';

import 'package:struct_data/struct_data.dart';
import 'package:test/test.dart';

enum PointField<V extends NativeType>(
  @override
  final int offset) with TypedField<V>, ByteField<V> {
  x<Uint16>(0),
  y<Uint16>(2),
  z<Uint8>(4)
  ;

}

void main() {
  group('TypedField', () {
    test('size derives from the type marker', () {
      expect(PointField.x.size, 2);
      expect(PointField.z.size, 1);
      expect(const ByteField<Uint32>(0).size, 4);
      expect(const ByteField<Int64>(0).size, 8);
    });

    test('end is offset + size', () {
      expect(PointField.y.end, 4);
      expect(PointField.z.end, 5);
    });

    test('valueMax follows the width', () {
      expect(PointField.x.valueMax, 0xFFFF);
      expect(PointField.z.valueMax, 0xFF);
    });
  });

  group('ByteData word access', () {
    test('setWordAt defaults to little endian', () {
      final data = ByteData(2)..setWordAt<Uint16>(0, 0x1234);
      expect(Uint8List.sublistView(data), [0x34, 0x12]);
    });

    test('setWordAt big endian reverses the bytes', () {
      final data = ByteData(2)..setWordAt<Uint16>(0, 0x1234, Endian.big);
      expect(Uint8List.sublistView(data), [0x12, 0x34]);
    });

    test('signed markers sign-extend, unsigned do not', () {
      final data = ByteData.sublistView(Uint8List.fromList([0xFF, 0xFF]));
      expect(data.wordAt<Int16>(0), -1);
      expect(data.wordAt<Uint16>(0), 0xFFFF);
    });

    test('Uint64 all ones reads as -1, Dart int is signed 64', () {
      final data = ByteData.sublistView(Uint8List.fromList(List.filled(8, 0xFF)));
      expect(data.wordAt<Uint64>(0), -1);
    });

    test('wordOrNullAt is null past the view', () {
      final data = ByteData(3);
      expect(data.wordOrNullAt<Uint16>(0), 0);
      expect(data.wordOrNullAt<Uint16>(2), isNull);
    });

    test('setWordOrNotAt reports instead of throwing', () {
      final data = ByteData(3);
      expect(data.setWordOrNotAt<Uint16>(0, 1), isTrue);
      expect(data.setWordOrNotAt<Uint16>(2, 1), isFalse);
    });
  });

  group('TypedFieldLayout', () {
    test('lengthInBytes is the extent of the declared fields', () {
      expect(PointField.values.lengthInBytes, 5);
      expect([const ByteField<Uint16>(0), const ByteField<Uint32>(4)].lengthInBytes, 8);
    });

    test('unpack reads each field at its own offset and width', () {
      final data = Uint8List.fromList([0x34, 0x12, 0x78, 0x56, 0x09]);
      expect(PointField.values.unpack(data), {PointField.x: 0x1234, PointField.y: 0x5678, PointField.z: 0x09});
    });

    test('unpack of a short buffer throws FormatException', () {
      expect(() => PointField.values.unpack(Uint8List(4)), throwsFormatException);
    });

    test('pack leaves bytes no key covers at the unwritten fill, 0xFF matches erased flash', () {
      final bytes = {PointField.x: 0x1234, PointField.z: 0x09}.pack(5);
      expect(bytes, [0x34, 0x12, 0xFF, 0xFF, 0x09]);
    });

    test('pack with zero fill', () {
      final bytes = {PointField.x: 0x1234, PointField.z: 0x09}.pack(5, 0x00);
      expect(bytes, [0x34, 0x12, 0x00, 0x00, 0x09]);
    });

    test('unpack(pack) round-trips the map', () {
      final map = {PointField.x: 0xBEEF, PointField.y: 0x0102, PointField.z: 0x7F};
      expect(PointField.values.unpack(map.pack(PointField.values.lengthInBytes)), map);
    });
  });

  group('ByteStruct keyed view', () {
    test('ByteForm.size sums the field sizes', () {
      expect(ByteForm<PointField>(PointField.values).size, 5);
    });

    test('create gives a zeroed struct, []= and [] go through the key', () {
      final struct = ByteForm<PointField>(PointField.values).create();
      struct[PointField.y] = 0xABCD;
      expect(struct[PointField.y], 0xABCD);
      expect(struct[PointField.x], 0);
      expect(struct.size, 5);
    });

    test('testAccess bounds a key against the view', () {
      final struct = ByteForm<PointField>(PointField.values).cast(ByteData(4));
      expect(struct.testAccess(PointField.x), isTrue);
      expect(struct.testAccess(PointField.z), isFalse);
    });

    test('getInOrNull and setInOrNot bound the access', () {
      final data = ByteData(4);
      expect(PointField.z.getInOrNull(data), isNull);
      expect(PointField.z.setInOrNot(data, 1), isFalse);
      expect(PointField.x.getInOrNull(data), 0);
      expect(PointField.x.setInOrNot(data, 7), isTrue);
    });
  });

  group('TypedDataBuffer', () {
    test('starts empty with the allocated capacity', () {
      final buffer = TypedDataBuffer(8);
      expect(buffer.isEmpty, isTrue);
      expect(buffer.length, 0);
      expect(buffer.lengthMax, 8);
    });

    test('add appends at the current length, addByte appends one', () {
      final buffer = TypedDataBuffer(8)
        ..add(Uint8List.fromList([1, 2]))
        ..addByte(3);
      expect(buffer.length, 3);
      expect(buffer.viewLengthBytes, [1, 2, 3]);
    });

    test('copy restarts at the offset and sets the length', () {
      final buffer = TypedDataBuffer(8)..copy(Uint8List.fromList([1, 2, 3]));
      buffer.copy(Uint8List.fromList([9]), 1);
      expect(buffer.length, 2);
      expect(buffer.viewLengthBytes, [1, 9]);
    });

    test('takeBytes returns the view and clears', () {
      final buffer = TypedDataBuffer(8)..add(Uint8List.fromList([1, 2]));
      expect(buffer.takeBytes(), [1, 2]);
      expect(buffer.isEmpty, isTrue);
    });

    test('toBytes copies the full backing length', () {
      final buffer = TypedDataBuffer(4)..add(Uint8List.fromList([1, 2]));
      expect(buffer.toBytes(), [1, 2, 0, 0]);
    });
  });
}
