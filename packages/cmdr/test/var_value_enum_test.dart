import 'package:cmdr/var_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

enum const Color() {
  red,
  green,
  blue,
}

class _EnumVar() with VarValue<Color> {
  this {
    codec = const EnumFormat<NativeType, Color>(Color.values);
  }
}

class const _NullableColorCodec() implements BinaryCodec<Color?> {
  @override
  Color? decode(int data) => Color.values.byIndexOrNull(data);
  @override
  int encode(Color? view) => view!.index; // null never reaches encode: a null view never pends or commits
}

class _NullableEnumVar() with VarValue<Color?> {
  this {
    codec = const _NullableColorCodec();
  }
}

/// [EnumFormat]'s contract: a device value naming no enum member falls back to the default member
/// (`values.first`), [VarValue.view] does not throw. A nullable V is the honest degrade:
/// null is the out-of-range decode and the synchronized state in one — it never pends, commits or encodes,
/// and a view set to null reverts to the server view.
void main() {
  group('VarValue over an enum codec', () {
    test('view of a known server value is the member', () {
      expect((_EnumVar()..serverData = 1).view, Color.green);
    });

    test('view of an unknown server value falls back to the default member', () {
      expect((_EnumVar()..serverData = 7).view, Color.red);
    });

    test('a num naming no member is refused, a file value is not clamped', () {
      expect(() => _EnumVar()..numView = 7, throwsRangeError);
      expect((_EnumVar()..numView = 2).view, Color.blue);
    });

    test('a pending user view still reads back while the server value is unknown', () {
      expect(
        (_EnumVar()
              ..serverData = 7
              ..view = Color.red)
            .view,
        Color.red,
      );
    });
  });

  group('VarValue over a nullable enum codec', () {
    test('view of a known server value is the member', () {
      expect((_NullableEnumVar()..serverData = 1).view, Color.green);
    });

    test('view of an unknown server value degrades to null, the raw data kept beside it', () {
      final v = _NullableEnumVar()..serverData = 7;
      expect(v.view, isNull);
      expect(v.data, 7);
    });

    test('a pending member still encodes and commits', () {
      final v = _NullableEnumVar()
        ..serverData = 7
        ..view = Color.red;
      expect(v.view, Color.red);
      expect(v.data, Color.red.index);
      v.commitView();
      expect(v.serverData, Color.red.index);
      expect(v.isLastUpdateByData, isTrue);
    });

    test('commitView while synchronized leaves the server value untouched', () {
      final v = _NullableEnumVar()..serverData = 7;
      v.commitView();
      expect(v.serverData, 7);
    });

    test('commitViewOnResponse while synchronized leaves the server value untouched', () {
      final v = _NullableEnumVar()..serverData = 7;
      v.commitViewOnResponse(0);
      expect(v.serverData, 7);
    });

    test('setting the view null reverts to the server view instead of pending a null write', () {
      final v = _NullableEnumVar()
        ..serverData = 1
        ..view = Color.red
        ..view = null;
      expect(v.isLastUpdateByData, isTrue);
      expect(v.data, 1);
      expect(v.view, Color.green);
    });

    test('a num naming no member is refused, not encoded through null', () {
      expect(() => _NullableEnumVar()..numView = 7, throwsRangeError);
    });
  });
}
