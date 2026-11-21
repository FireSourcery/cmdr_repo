import 'dart:typed_data';

import 'package:struct_data/struct_data.dart';
import 'package:test/test.dart';

enum SerialNumberField(
  @override
  final int offset) with TypedField<Uint8>, WordField<Uint8> {
  sn0(0),
  sn1(1),
  sn2(2),
  sn3(3)
  ;

}

void main() {
  const serialNumber = Version.withType(SerialNumberField.values, name: 'Serial Number');

  group('WordStruct', () {
    test('default Version fields are all zero', () {
      expect(serialNumber[SerialNumberField.sn0], 0);
      expect(serialNumber[SerialNumberField.sn1], 0);
      expect(serialNumber[SerialNumberField.sn2], 0);
      expect(serialNumber[SerialNumberField.sn3], 0);
      expect(serialNumber.toStringAsVersion(), '0.0.0.0');
    });

    test('copyWithData replaces underlying word', () {
      final updated = serialNumber.copyWithData(WordStruct(12345678 as Word));
      expect(updated.toStringAsVersion(), '0.188.97.78');
    });

    test('withField chains produce correct field values', () {
      final updated = serialNumber.withField(.sn0, 1).withField(.sn1, 2).withField(.sn2, 3).withField(.sn3, 4);
      expect(updated[.sn0], 1);
      expect(updated[.sn1], 2);
      expect(updated[.sn2], 3);
      expect(updated[.sn3], 4);
      expect(updated.toStringAsVersion(), '4.3.2.1');
    });

    test('toJsonVerbose serializes all fields', () {
      final json = serialNumber.toJsonVerbose();
      expect(json, {'sn0': 0, 'sn1': 0, 'sn2': 0, 'sn3': 0});
    });
  });

  group('Word construction', () {
    test('of8s composes LSB first', () {
      expect(const Word.of8s(0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08), 0x0807060504030201);
    });

    test('of16s composes LSB first', () {
      expect(const Word.of16s(0x1111, 0x2222, 0x3333, 0x4444), 0x4444333322221111);
    });

    test('of32s composes LSB first', () {
      expect(const Word.of32s(0xAABBCCDD, 0x11223344), 0x11223344AABBCCDD);
    });

    test('omitted upper segments are zero', () {
      expect(const Word.of8s(0x7F), 0x7F);
      expect(const Word.of32s(0xAABBCCDD), 0xAABBCCDD);
    });
  });

  group('Word byte accessors', () {
    const word = Word(0x0807060504030201);

    test('byte0..byte7 index from the LSB', () {
      expect([word.byte0, word.byte1, word.byte2, word.byte3, word.byte4, word.byte5, word.byte6, word.byte7], [1, 2, 3, 4, 5, 6, 7, 8]);
    });

    test('byte(index) agrees', () {
      expect(word.byte(4), 5);
    });
  });

  group('Word bytes conversion', () {
    test('toBytes defaults to little endian, always 8 bytes', () {
      expect(const Word(0x0102).toBytes(), [0x02, 0x01, 0, 0, 0, 0, 0, 0]);
    });

    test('Word.bytes round-trips toBytes', () {
      const word = Word(0x0807060504030201);
      expect(Word.bytes(word.toBytes()), word);
    });

    test('big endian of 8 bytes treats the first byte as the 64-bit MSB', () {
      expect(Word.bytes(Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 1]), Endian.big), 1);
    });

    // the constructor comment's `<int>[1]` -> 0x0100'0000'0000'0000 describes left-alignment;
    // [SizedWord.valueAt] right-aligns a short big endian read, so the value stays the given bytes'
    test('a short big endian list is right-aligned, first byte most significant of the given bytes', () {
      expect(Word.bytes(Uint8List.fromList([1]), Endian.big), 1);
      expect(Word.bytes(Uint8List.fromList([0xAA, 0xBB, 0xCC]), Endian.big), 0xAABBCC);
    });

    test('toBytesAs trims to byteLength, little trims trailing, big trims leading', () {
      expect(const Word(0x0102).toBytesAs(Endian.little), [0x02, 0x01]);
      expect(const Word(0x0102).toBytesAs(Endian.big), [0x01, 0x02]);
    });

    test('toBytesAs with explicit length pads the significant bytes', () {
      expect(const Word(0x01).toBytesAs(Endian.little, 4), [1, 0, 0, 0]);
    });
  });

  group('Word chars', () {
    test('string round-trips through asString', () {
      expect(Word.string('KELLY').asString(), 'KELLY');
    });

    test('string stores the first char in the low byte', () {
      expect(Word.string('A1'), 0x3141);
    });

    test('charOfCode and withCharAsCode map code units', () {
      expect(const Word(0x3141).charOfCode(0), 'A');
      expect(const Word(0).withCharAsCode(0, '1'), 0x31);
    });
  });

  group('SizedWord', () {
    final data = ByteData.sublistView(Uint8List.fromList([0xAA, 0xBB, 0xCC, 0xDD]));

    test('valueAt reads non-pow2 sizes, little endian', () {
      expect(data.valueAt(1, 3), 0xDDCCBB);
      expect(data.valueAt(1, 2), 0xCCBB);
    });

    test('valueAt big endian keeps the first byte most significant', () {
      expect(data.valueAt(0, 3, Endian.big), 0xAABBCC);
    });

    test('toInt of a short view does not sign extend', () {
      expect(Uint8List.fromList([1, 0]).toInt(), 1);
      expect(Uint8List.fromList([0xFF, 0xFF]).toInt(), 0xFFFF);
    });

    test('toInt of 8 bytes is the full signed word', () {
      expect(Uint8List.fromList(List.filled(8, 0xFF)).toInt(), -1);
    });
  });
}
