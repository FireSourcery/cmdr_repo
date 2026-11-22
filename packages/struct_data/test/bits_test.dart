import 'package:struct_data/struct_data.dart';
import 'package:test/test.dart';

enum FlagField(
  @override
  final Bitmask bitmask) with BitField {
  code(Bitmask.bits(0, 4)),
  level(Bitmask.bits(4, 3)),
  fault(Bitmask.bit(7))
  ;

}

enum const Toggle() { a, b, c }

void main() {
  group('Bitmask', () {
    test('shift and width derive the mask', () {
      const mask = Bitmask(4, 3);
      expect(mask.bitmask, 0x70);
      expect(mask.shift, 4);
      expect(mask.width, 3);
    });

    test('byte and bytes address 8-bit granules', () {
      expect(const Bitmask.byte(1).bitmask, 0xFF00);
      expect(const Bitmask.bytes(1, 2).bitmask, 0xFFFF00);
    });

    test('fromWidths packs LSB-first, shifts are cumulative widths', () {
      final masks = Bitmasks.fromWidths([4, 3, 1]).toList();
      expect(masks.map((e) => e.shift), [0, 4, 7]);
      expect(masks.map((e) => e.width), [4, 3, 1]);
      expect(Bitmasks.fromWidths([4, 3, 1]).totalWidth, 8);
    });
  });

  group('Bits field access', () {
    const bits = Bits(0xA5); // 0b1010_0101

    test('bitsAt reads at offset and width', () {
      expect(bits.bitsAt(0, 4), 0x5);
      expect(bits.bitsAt(4, 4), 0xA);
    });

    test('withBitsAt replaces only the masked field', () {
      expect(bits.withBitsAt(4, 4, 0x3), 0x35);
    });

    test('a value wider than the field is truncated by the mask', () {
      expect(const Bits.allZeros().withBitsAt(0, 4, 0x1F), 0xF);
    });

    test('bitAt and boolAt agree', () {
      expect(bits.bitAt(0), 1);
      expect(bits.bitAt(1), 0);
      expect(bits.boolAt(0), isTrue);
      expect(bits.boolAt(1), isFalse);
    });

    test('byteAt and withByteAt address whole bytes', () {
      const word = Bits(0x0201);
      expect(word.byteAt(0), 0x01);
      expect(word.byteAt(1), 0x02);
      expect(word.withByteAt(1, 0xFF), 0xFF01);
    });

    test('bytesAt reads multi-byte fields', () {
      expect(const Bits(0x87654321).bytesAt(1, 2), 0x6543);
    });
  });

  group('Bits construction', () {
    test('allOnes and allZeros', () {
      expect(const Bits.allOnes(), -1);
      expect(const Bits.allZeros(), 0);
    });

    test('ofMap packs each value at its mask', () {
      expect(Bits.ofMap({const Bitmask(0, 4): 5, const Bitmask(4, 3): 2}), 0x25);
    });

    test('ofIndexed sets a bit per element, first element is bit 0', () {
      expect(Bits.ofIndexed([true, false, true]), 5); // 0b101
    });

    test('ofIndexMap uses the enum index, name is discarded', () {
      expect(Bits.ofIndexMap({Toggle.a: true, Toggle.c: true}), 5); // 0b101
    });
  });

  group('alignment, pow2 only', () {
    test('alignUp rounds up to the boundary, aligned is identity', () {
      expect(const Bits(5).alignUp(4), 8);
      expect(const Bits(8).alignUp(4), 8);
    });

    test('alignDown rounds down to the boundary', () {
      expect(const Bits(7).alignDown(4), 4);
    });

    test('isAligned', () {
      expect(const Bits(8).isAligned(4), isTrue);
      expect(const Bits(6).isAligned(4), isFalse);
    });
  });

  group('IntToBits.byteLength', () {
    test('counts significant bytes, zero occupies one byte', () {
      expect(0.byteLength, 1);
      expect(0xFF.byteLength, 1);
      expect(0x100.byteLength, 2);
      expect(0xFFFFFFFF.byteLength, 4);
    });
  });

  group('BitData', () {
    test('MutableBits set operations mutate in place', () {
      final data = BitData.mutable();
      data.setBitsAt(4, 4, 0xA);
      data.setBoolAt(0, true);
      expect(data.bits, 0xA1);
    });

    test('reset clears, reset(true) fills', () {
      final data = BitData.mutable(const Bits(0x5A));
      data.reset();
      expect(data.bits, 0);
      data.reset(true);
      expect(data.bits, -1);
    });

    test('ConstBits rejects mutation', () {
      expect(() => BitData.constant(const Bits(1)).bits = const Bits(2), throwsUnsupportedError);
    });

    test('equality is by bits value, across mutability', () {
      expect(BitData.mutable(const Bits(5)), BitData.constant(const Bits(5)));
    });
  });

  group('BitStruct keyed view', () {
    test('fromMap packs each field at its mask', () {
      final struct = BitStruct<FlagField>.fromMap({FlagField.code: 0xC, FlagField.level: 2, FlagField.fault: 1});
      expect(struct[FlagField.code], 0xC);
      expect(struct[FlagField.level], 2);
      expect(struct[FlagField.fault], 1);
      expect(struct.bits, 0xAC);
    });

    test('withField returns an updated copy, source unchanged', () {
      final struct = BitStruct<FlagField>.value(0);
      final updated = struct.withField(FlagField.level, 5);
      expect(updated[FlagField.level], 5);
      expect(struct.bits, 0);
    });

    test('BitForm.create gives a mutable struct, []= writes through the key', () {
      final struct = BitForm<FlagField>(FlagField.values).create();
      struct[FlagField.code] = 9;
      expect(struct[FlagField.code], 9);
    });

    test('BitForm totalWidth and intMax', () {
      expect(BitForm<FlagField>(FlagField.values).totalWidth, 8);
      expect(BitForm<FlagField>(FlagField.values).intMax, 0xFF);
    });

    test('BitField valueMax follows width', () {
      expect(FlagField.code.valueMax, 0xF);
      expect(FlagField.fault.valueMax, 1);
    });
  });

  group('BitFieldMap', () {
    test('of reads each field from the shared bits', () {
      final map = BitFieldMap<FlagField>.of(FlagField.values, const Bits(0xAC));
      expect(map, {FlagField.code: 0xC, FlagField.level: 2, FlagField.fault: 1});
    });

    test('[]= writes back through the mask', () {
      final map = BitFieldMap<FlagField>.of(FlagField.values);
      map[FlagField.level] = 3;
      expect(map.bits, 0x30);
    });

    test('remove returns the value and zeroes the field', () {
      final map = BitFieldMap<FlagField>.of(FlagField.values, const Bits(0xAC));
      expect(map.remove(FlagField.code), 0xC);
      expect(map[FlagField.code], 0);
    });

    test('constant map rejects writes', () {
      const map = BitFieldMap<FlagField>.constant([FlagField.code], Bits(1));
      expect(() => map[FlagField.code] = 2, throwsUnsupportedError);
    });

    test('firstSetOrNull finds the first non-zero field', () {
      expect(BitFieldMap<FlagField>.of(FlagField.values, const Bits(0x80)).firstSetOrNull, FlagField.fault);
      expect(BitFieldMap<FlagField>.of(FlagField.values).firstSetOrNull, isNull);
    });
  });

  group('BoolMap', () {
    test('of reads one bit per enum index', () {
      final map = BoolMap.of(Toggle.values, const Bits(5)); // 0b101
      expect(map, {Toggle.a: true, Toggle.b: false, Toggle.c: true});
      expect(map.width, 3);
    });

    test('[]= sets the bit at the index', () {
      final map = BoolMap.of(Toggle.values);
      map[Toggle.b] = true;
      expect(map.bits, 2); // 0b010
    });

    test('constant map rejects writes', () {
      const map = BoolMap.constant(Toggle.values, Bits(0));
      expect(() => map[Toggle.a] = true, throwsUnsupportedError);
    });
  });

  group('BitsMap.of runtime dispatch', () {
    test('BitField keys build a BitFieldMap when K is the base type', () {
      final map = BitsMap<BitField, int>.of(FlagField.values, 0xAC);
      expect(map, isA<BitFieldMap<BitField>>());
      expect(map[FlagField.level], 2);
    });

    test('plain enum keys build a BoolMap when K is the base type', () {
      final map = BitsMap<Enum, bool>.of(Toggle.values, 5); // 0b101
      expect(map, isA<BoolMap<Enum>>());
      expect(map[Toggle.c], isTrue);
    });

    test('a subtype K builds its BoolMap, carried through (ruling D4)', () {
      final map = BitsMap<Toggle, bool>.of(Toggle.values, 5);
      expect(map, isA<BoolMap<Toggle>>());
      expect(map[Toggle.c], isTrue);
    });

    test('BitField keys with a subtype K are an ArgumentError naming BitFieldMap.of, not a TypeError', () {
      expect(
        () => BitsMap<FlagField, int>.of(FlagField.values),
        throwsA(isA<ArgumentError>().having((e) => '${e.message}', 'message', contains('BitFieldMap.of'))),
      );
      expect(BitFieldMap.of(FlagField.values, const Bits.allZeros()), isA<BitFieldMap<FlagField>>()); // the bound-carrying path
    });
  });
}
