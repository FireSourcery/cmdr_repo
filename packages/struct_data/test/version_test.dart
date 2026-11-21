import 'package:struct_data/struct_data.dart';
import 'package:test/test.dart';

void main() {
  group('VersionStandard packing', () {
    const version = VersionStandard(9, 1, 2, 3);

    // (optional << 24) | (major << 16) | (minor << 8) | fix — fix is byte 0
    test('char8 packs optional.major.minor.fix MSB to LSB', () {
      expect(version.bits, (9 << 24) | (1 << 16) | (2 << 8) | 3);
    });

    test('field accessors read back each byte', () {
      expect(version.optional, 9);
      expect(version.major, 1);
      expect(version.minor, 2);
      expect(version.fix, 3);
    });

    test('numbers lists MSB first', () {
      expect(version.numbers, [9, 1, 2, 3]);
    });

    test('value round-trips', () {
      expect(VersionStandard.value(version.bits), version);
    });

    test('byteLength is 4 for char8 fields, 8 past 4 bytes', () {
      expect(version.byteLength, 4);
      expect(const Version.withType(VersionFieldStandard.values, value: 0x10000000000).byteLength, 8);
    });
  });

  group('toStringAsVersion', () {
    const version = VersionStandard(9, 1, 2, 3);

    test('msb first with dot separator', () {
      expect(version.toStringAsVersion(), '9.1.2.3');
      expect(version.toString(), '9.1.2.3');
    });

    test('with wrappers and separator', () {
      expect(version.toStringAsVersion('v', '', '.'), 'v9.1.2.3');
    });
  });

  group('Version.parse', () {
    test('3 numbers: optional defaults to 0', () {
      expect(Version.parse('1.2.3'), Version(0, 1, 2, 3));
    });

    test('4 numbers fill optional.major.minor.fix', () {
      expect(Version.parse('9.1.2.3'), Version(9, 1, 2, 3));
    });

    test('round-trips toStringAsVersion', () {
      final version = Version(9, 1, 2, 3);
      expect(Version.parse(version.toStringAsVersion()), version);
    });
  });

  group('equality and ordering', () {
    test('equality is name and bits', () {
      expect(const VersionStandard(0, 1, 2, 3) == const VersionStandard(0, 1, 2, 3), isTrue);
      expect(const VersionStandard(0, 1, 2, 3, name: 'A') == const VersionStandard(0, 1, 2, 3, name: 'B'), isFalse);
    });

    test('ordering compares bits only, major outweighs minor', () {
      expect(const VersionStandard(0, 1, 2, 3) < const VersionStandard(0, 2, 0, 0), isTrue);
      expect(const VersionStandard(0, 1, 3, 0) > const VersionStandard(0, 1, 2, 9), isTrue);
      expect(const VersionStandard(0, 1, 2, 3) <= const VersionStandard(0, 1, 2, 3, name: 'other'), isTrue);
    });
  });

  group('copyWith', () {
    test('replaces named fields, keeps the rest', () {
      final updated = const VersionStandard(9, 1, 2, 3).copyWith(minor: 7);
      expect(updated.numbers, [9, 1, 7, 3]);
      expect(updated.name, 'Version');
    });
  });

  group('json', () {
    const version = VersionStandard(9, 1, 2, 3);

    test('toJson carries name, packed value, and numbers', () {
      expect(version.toJson(), {'name': 'Version', 'value': version.bits, 'description': [9, 1, 2, 3]});
    });

    test('toJsonVerbose serializes per field', () {
      expect(version.toJsonVerbose(), {'fix': 3, 'minor': 2, 'major': 1, 'optional': 9});
    });
  });
}
