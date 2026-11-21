import 'package:struct_data/struct_data.dart';
import 'package:test/test.dart';

enum const Color() { red, green, blue }

void main() {
  group('IndexMap with nullable values', () {
    final map = IndexMap<Color, int?>.filled(Color.values, null);

    test('[] returns null', () => expect(map[Color.red], isNull));
    test('toString', () => expect(map.toString(), '{Color.red: null, Color.green: null, Color.blue: null}'));
  });

  test('mapByName builds a non-nullable EnumMap', () {
    final map = EnumMapFactory(Color.values).mapByName<int>({'red': 1, 'green': 2, 'blue': 3});
    expect(map, {Color.red: 1, Color.green: 2, Color.blue: 3});
  });

  group('IndexMap', () {
    test('of pairs keys with values in order', () {
      final map = IndexMap.of(Color.values, [1, 2, 3]);
      expect(map.values, [1, 2, 3]);
      expect(map[Color.green], 2);
    });

    test('[]= writes through the index', () {
      final map = IndexMap.of(Color.values, [1, 2, 3]);
      map[Color.blue] = 9;
      expect(map[Color.blue], 9);
    });

    test('keys are fixed: remove of a non-nullable value is unsupported', () {
      expect(() => IndexMap.of(Color.values, [1, 2, 3]).remove(Color.red), throwsUnsupportedError);
    });

    test('clear resets nullable values to null, keys stay', () {
      final map = IndexMap<Color, int?>.of(Color.values, [1, 2, 3])..clear();
      expect(map.keys, Color.values);
      expect(map.values, [null, null, null]);
    });
  });

  group('EnumMapFactory from string keys', () {
    test('fromMapByName resolves every member by name', () {
      expect(EnumMapFactory(Color.values).fromMapByName<int>({'red': 1, 'green': 2, 'blue': 3}), {Color.red: 1, Color.green: 2, Color.blue: 3});
    });

    test('a missing key throws FormatException for a non-nullable value type', () {
      expect(() => EnumMapFactory(Color.values).fromMapByName<int>({'red': 1}), throwsFormatException);
    });

    test('a missing key is null for a nullable value type', () {
      expect(EnumMapFactory(Color.values).fromMapByName<int?>({'red': 1}), {Color.red: 1, Color.green: null, Color.blue: null});
    });

    test('fromJson rejects mismatched value types', () {
      expect(() => EnumMapFactory(Color.values).fromJson<int>({'red': 1, 'green': 'x', 'blue': 3}), throwsFormatException);
    });

    test('excess keys are ignored', () {
      expect(EnumMapFactory(Color.values).fromMapByName<int>({'red': 1, 'green': 2, 'blue': 3, 'white': 9}), {Color.red: 1, Color.green: 2, Color.blue: 3});
    });
  });

  group('EnumMapByName serialization', () {
    test('toMapByName and toJson key by Enum.name', () {
      expect({Color.red: 1, Color.blue: 3}.toJson(), {'red': 1, 'blue': 3});
    });

    test('addMapByName fills only named existing keys', () {
      final map = {Color.red: 1, Color.green: 2};
      map.addMapByName({'green': 9, 'blue': 7});
      expect(map, {Color.red: 1, Color.green: 9});
    });

    test('round-trips fromMapByName(toMapByName)', () {
      final map = {Color.red: 1, Color.green: 2, Color.blue: 3};
      expect(EnumMapFactory(Color.values).fromMapByName<int>(map.toMapByName()), map);
    });
  });
}
