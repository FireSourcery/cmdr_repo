import 'package:struct_data/struct_data.dart';
import 'package:test/test.dart';

enum const Direction() { reverse, neutral, forward }

enum ModeField(
  @override
  final Bitmask bitmask) with BitField {
  code(Bitmask.bits(0, 4)),
  fault(Bitmask.bit(4))
  ;

}

void main() {
  group('NativeTypeBase storage descriptor', () {
    test('binaryRange follows the type marker', () {
      expect(const NativeTypeBase<Uint8>().binaryRange, (min: 0, max: 0xFF));
      expect(const NativeTypeBase<Int8>().binaryRange, (min: -0x80, max: 0x7F));
      expect(const NativeTypeBase<Uint16>().binaryRange, (min: 0, max: 0xFFFF));
      expect(const NativeTypeBase<Int16>().binaryRange, (min: -0x8000, max: 0x7FFF));
      expect(const NativeTypeBase<Uint32>().binaryRange, (min: 0, max: 0xFFFFFFFF));
      expect(const NativeTypeBase<Int32>().binaryRange, (min: -0x80000000, max: 0x7FFFFFFF));
    });

    test('unspecified type defaults to 32-bit signed', () {
      expect(const NativeTypeBase().binaryRange, (min: -0x80000000, max: 0x7FFFFFFF));
      expect(const NativeTypeBase().byteSize, 4);
    });

    test('byteSize and bitWidth', () {
      expect(const NativeTypeBase<Int16>().byteSize, 2);
      expect(const NativeTypeBase<Int16>().bitWidth, 16);
    });

    test('isSigned from the range, signedOf extends a signed raw word', () {
      expect(const NativeTypeBase<Int16>().isSigned, isTrue);
      expect(const NativeTypeBase<Uint16>().isSigned, isFalse);
      expect(const NativeTypeBase<Int16>().signedOf(0xFFFF), -1);
      expect(const NativeTypeBase<Uint16>().signedOf(0xFFFF), 0xFFFF);
    });
  });

  group('IntFormat', () {
    test('signed decode sign-extends the raw wire word', () {
      expect(const Int16Int().decode(0xFFFF), -1);
      expect(const Int16Int().decode(0x7FFF), 0x7FFF);
    });

    test('unsigned decode passes through', () {
      expect(const Uint16Int().decode(0xFFFF), 0xFFFF);
    });

    test('encode clamps to the binary range', () {
      expect(const Int16Int().encode(40000), 0x7FFF);
      expect(const Int16Int().encode(-40000), -0x8000);
      expect(const Uint16Int().encode(-5), 0);
    });
  });

  group('BoolFormat', () {
    test('range is one bit', () => expect(const BoolFormat().binaryRange, (min: 0, max: 1)));

    test('decode: any non-zero is true', () {
      expect(const BoolFormat().decode(0), isFalse);
      expect(const BoolFormat().decode(2), isTrue);
    });

    test('encode', () {
      expect(const BoolFormat().encode(true), 1);
      expect(const BoolFormat().encode(false), 0);
    });
  });

  group('SignFormat', () {
    test('range is -1..1', () => expect(const SignFormat().binaryRange, (min: -1, max: 1)));

    test('decode extends from one byte', () {
      expect(const SignFormat().decode(0xFF), -1);
      expect(const SignFormat().decode(1), 1);
      expect(const SignFormat().decode(0), 0);
    });

    test('encode maps by sign; zero encodes as 1', () {
      expect(const SignFormat().encode(-7), -1);
      expect(const SignFormat().encode(7), 1);
      expect(const SignFormat().encode(0), 1);
    });
  });

  group('EnumFormat', () {
    const format = EnumFormat<Uint8, Direction>(Direction.values);

    test('range covers the member indices', () => expect(format.binaryRange, (min: 0, max: 2)));

    test('decode by index, unknown falls back to the default member', () {
      expect(format.decode(2), Direction.forward);
      expect(format.decode(9), Direction.reverse);
    });

    test('encode is the index', () => expect(format.encode(Direction.neutral), 1));
  });

  group('EnumOffsetFormat, EnumInt8', () {
    const format = EnumInt8<Direction>(Direction.values, 1);

    test('range is offset around the zero member', () => expect(format.binaryRange, (min: -1, max: 1)));

    test('decode sign-extends per storage type, then offsets', () {
      expect(format.decode(0xFF), Direction.reverse);
      expect(format.decode(0), Direction.neutral);
      expect(format.decode(1), Direction.forward);
    });

    test('encode is index minus zeroIndex', () {
      expect(format.encode(Direction.reverse), -1);
      expect(format.encode(Direction.forward), 1);
    });
  });

  group('BitStructFormat', () {
    const format = BitStructFormat<ModeField>(ModeField.values);

    test('range covers the packed width', () => expect(format.binaryRange, (min: 0, max: 0x1F)));

    test('decode gives keyed access, encode returns the packed value', () {
      final struct = format.decode(0x16);
      expect(struct[ModeField.code], 6);
      expect(struct[ModeField.fault], 1);
      expect(format.encode(struct), 0x16);
    });
  });

  group('Adcu', () {
    test('range is 12-bit', () => expect(const Adcu().binaryRange, (min: 0, max: 4095)));
    test('decode is the count as double', () => expect(const Adcu().decode(4095), 4095.0));
  });

  group('FixedPoint scaling', () {
    test('Fract16 is Q1.15', () {
      expect(const Fract16().scalingFactor, 1 << 15);
      expect(const Fract16().encode(0.5), 0x4000);
      expect(const Fract16().decode(0x4000), 0.5);
      expect(const Fract16().decode(0x8000), -1.0);
    });

    test('Percent16 saturates at the top of the range', () {
      expect(const Percent16().decode(0x8000), 0.5);
      expect(const Percent16().encode(1.0), 0xFFFF);
    });

    test('Accum16 is Q9.7, Accum32 is Q17.15', () {
      expect(const Accum16().decode(128), 1.0);
      expect(const Accum32().decode(1 << 15), 1.0);
    });

    test('valueRange is the binary range over the scale', () {
      expect(const Fract16().valueRange, (min: -0x8000 / 0x8000, max: 0x7FFF / 0x8000));
    });

    test('FixedPoint.n and .d parameterize the scale', () {
      expect(const FixedPoint<Int16>.n(15).encode(0.5), const Fract16().encode(0.5));
      expect(const FixedPoint<Int16>.d(2).encode(1.27), 127);
      expect(const Decimal10<Int16>().decode(15), 1.5);
      expect(const DecimalInv10<Int16>().decode(5), 50.0);
    });

    test('encode rounds to the nearest word and clamps', () {
      expect(const FixedPoint<Int16>.d(1).encode(0.26), 3);
      expect(const Fract16().encode(2.0), 0x7FFF);
      expect(const Fract16().encode(-2.0), -0x8000);
    });
  });

  group('BinaryCodec', () {
    test('identity passes through', () {
      expect(BinaryCodec.identity.decode(7), 7);
      expect(BinaryCodec.identity.encode(7), 7);
    });

    test('byHandlers delegates', () {
      const codec = BinaryCodecByHandlers<String>(decoder: String.fromCharCode, encoder: _codeOf);
      expect(codec.decode(0x41), 'A');
      expect(codec.encode('A'), 0x41);
    });

    test('decodeAsNum delegates for a fractional view, passes raw data for an int view', () {
      expect(const Fract16().decodeAsNum(0x4000), 0.5);
      // V == int skips decode: the raw unsigned word comes back without sign extension
      expect(const Int16Int().decodeAsNum(0xFFFF), 0xFFFF);
    });

    test('encodeAsNum delegates for a fractional view, truncates an int view', () {
      expect(const Fract16().encodeAsNum(0.5), 0x4000);
      expect(const Int16Int().encodeAsNum(2.7), 2);
    });
  });
}

int _codeOf(String view) => view.runes.single;
