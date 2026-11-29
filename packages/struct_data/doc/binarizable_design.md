# Binarizable model design

Source: `packages/struct_data/lib/src/general/binarizable.dart`, over `struct.dart`, `enumerated.dart`,
`bytes/byte_struct.dart` and `bytes/typed_field.dart`.

A record the device stores or sends, such as a non-volatile segment or a payload, is read on the host by more than one
view: the bytes that travel, the device words, and the values a person edits. This page is the long form of the note
at the head of `binarizable.dart`. It covers three ways to declare the host class, which views each one gets from its
declaration, and which it writes by hand.

The samples compile and run against this package. The `ffi.Struct` constraints are compiler results (Dart 3.13), not
readings of the documentation.

## The views

| View | Type | In code | Read by |
|---|---|---|---|
| Image | `Uint8List`, `ByteData` | `BinarizableData.toByteData`, a `fromByteData` factory | memory reads and writes, payloads, byte files |
| Data map | `Map<K, int>` | `BinarizableData.dataMap` | the codec (`TypedFieldWords.pack`), erase checks (`NvmData.isWritten`) |
| Value map | `Map<K, V>` | `BinarizableData.valueMap`, `StructBase.toMap` | forms (cmdr's `MapFormFields`), tables, CSV and JSON by `Enum.name` |
| Members | fields, getters | the class | code: validity, derived quantities |

- The data map is in device units, one word per field at its own width. The value map is in view units: `V` is
  `double` where a word scales to a fraction, `int` where the word already is the view.
- The two maps also differ in order. The value map follows its key list, which is what a form lays out; the image
  follows the offsets. A declaration that ties them together forces the view into byte order.
- The codec between the image and the data map is `TypedFieldLayout.unpack` and `TypedFieldWords.pack`. It needs only
  offsets and widths, so any declaration that keeps `TypedField` keys shares it.

In the note's terms, "transport" is image to object and back, the "data view map" is the data map, and the "model
view map" is the value map.

## The three declarations

In the diagram, a thick arrow comes from the declaration, and a dashed arrow is a member the class writes, naming
every field.

```mermaid
flowchart LR
  subgraph S1["1 · ffi.Struct"]
    direction TB
    I1["image: the buffer"] ==>|"Struct.create"| O1["struct"]
    O1 -.->|"data keys"| D1["data map"]
    O1 -.->|"value keys"| V1["value map"]
  end
  subgraph S2["2 · ByteStructBase"]
    direction TB
    I2["image: the ByteData"] ==>|"wrap"| O2["record"]
    O2 ==>|"toMap"| D2["data map"]
    O2 -.->|"value keys"| V2["value map"]
  end
  subgraph S3["3 · Enumerated + BinarizableData"]
    direction TB
    O3["model: final fields"] -.->|"dataMap"| D3["data map"]
    D3 ==>|"pack"| I3["image"]
    I3 -.->|"fromByteData"| O3
    O3 ==>|"toMap, through getIn"| V3["value map"]
    V3 -.->|"fromMap"| O3
  end
```

The keys of approaches 1 and 2 can also write: a key with `setIn` sends a value map edit straight into the image.

### 1. `ffi.Struct`: transport only

```dart
@Packed(1)
final class CalibrationStruct extends Struct {
  @Uint16()
  external int gain; // view = word / 10
  @Uint16()
  external int zero;
  @Array(2)
  external Array<Uint16> reserved;
}
```

- **Free.** The image. `Struct.create<CalibrationStruct>(bytes)` casts over a buffer the caller holds, and field
  writes land in it, so that buffer is the image: no `toByteData`, no `fromByteData`, no codec. The members are the
  external fields. Where a separate model class exists, filling the struct from it takes one assignment per field,
  and that is the whole serializer.
- **By hand.** Both maps. They come from key enums whose `getIn` reads a field, viewed from outside:
  `StructForm(keys)(StructData(struct)).toMap()`. A key is one `Field<V>`, so a value map in view units and a data map
  in words take two key sets. The keys implement `Field<V>` directly, because `EnumeratedField.getIn` takes an
  `Enumerated` host and a struct is not one.
- **Constraints.**
  - No mixins. `extends Struct with StructBase<K, V>` passes the analyzer but fails to compile, because the mixin
    application `Struct with StructBase` is an empty struct, which cannot be extended. `implements` compiles, so keyed
    access is either the outside view above or every `StructBase` member written again.
  - No type parameters (`generic_struct_subclass`), so each layout is its own class, with widths fixed by annotation.
  - Declaration order is byte order (`@Packed(1)` pins the offsets), so the view order lives in a key list, not in
    the class.
  - Host byte order only. There is no `Endian` to pass, so a big-endian layout cannot be expressed.
  - Full length only. `Struct.create` throws a `RangeError` on a buffer shorter than the struct, so a partial frame
    or a short segment cannot be viewed ([packet_design.md](packet_design.md), § Parse states).
  - A cast over a received frame aliases that buffer. A struct held past the listener has to be copied first.
  - No `const` instance, so there is no `const` sentinel.

### 2. `ByteStructBase`: transport and data map

```dart
enum CalibrationByteField<B extends NativeType>(@override final int offset) with TypedField<B>, ByteField<B> {
  gain<Uint16>(0),
  zero<Uint16>(2),
}

class CalibrationBytes(super.byteData) extends ByteStructBase<CalibrationByteField> {
  @override
  List<CalibrationByteField> get keys => CalibrationByteField.values;
}
```

- **Free.** The image, because the record wraps a `ByteData` that is the image, with no copy. The data map, because
  `toMap()` reads each `ByteField` (`StructBase`), and `record[key]` and `record[key] = word` give keyed word access.
  `ByteField.testAccess` bounds each key, so `fieldOrNull` reads whichever keys a short buffer covers.
- **By hand.** The value map is a second key set over the byte keys, viewed from outside as in approach 1. A
  `ByteField` is a `Field<int>`, and one key cannot also be a `Field<double>` (`conflicting_generic_interfaces`). For
  the same reason the record cannot mix in a second `StructBase`. The members are getters over `this[key]`.

  ```dart
  enum CalibrationBytesView(final CalibrationByteField word, final double scale) implements Field<double> {
    gain(CalibrationByteField.gain, 0.1),
    zero(CalibrationByteField.zero, 1);

    @override
    double getIn(CalibrationBytes struct) => struct[word] * scale;
    @override
    void setIn(CalibrationBytes struct, double value) => struct[word] = (value / scale).round();
    @override
    bool testAccess(CalibrationBytes struct) => struct.testAccess(word);
  }
  ```
- **Constraints.**
  - The canonical copy is the bytes, and it is mutable. A record over a received buffer aliases it, as in approach 1,
    and an immutable edit copies the `ByteData`.
  - `ByteData` has no `const` constructor, so there is no `const` instance. A sentinel is a `final` instance, compared
    by `StructBase`'s value equality.
  - `[]` reads little-endian. Another byte order goes through `TypedField.getWord(byteData, endian)`.
  - Byte order comes from the offsets and view order from the second key list, so the two are independent.

### 3. `Enumerated` + `BinarizableData`: value map

```dart
/// Declaration order is the view order; offset is the byte order.
enum CalibrationField(@override final int offset) with EnumeratedField<double>, TypedField<Uint16>, BinarizableField<double, Uint16> {
  zero(2),
  gain(0);

  @override
  double getIn(Calibration struct) => switch (this) {
    .gain => struct.gain / 10,
    .zero => struct.zero.toDouble(),
  };
}

class const Calibration({required final int gain, required final int zero}) with Enumerated<CalibrationField>, BinarizableData<CalibrationField, double> {
  static const init = Calibration(gain: 10, zero: 0);

  @override
  String get name => 'Calibration';
  @override
  List<CalibrationField> get keys => CalibrationField.values;

  @override
  Map<CalibrationField, double> get valueMap => toMap().cast<CalibrationField, double>();
  @override
  Map<CalibrationField, int> get dataMap => {.gain: gain, .zero: zero};

  factory Calibration.fromByteData(TypedData data) {
    final words = CalibrationField.values.unpack(data);
    return Calibration(gain: words[CalibrationField.gain]!, zero: words[CalibrationField.zero]!);
  }

  factory Calibration.fromMap(Map<CalibrationField, double> map) {
    return Calibration(gain: (map[CalibrationField.gain]! * 10).round(), zero: map[CalibrationField.zero]!.round());
  }

  Calibration withMap(Map<CalibrationField, double> map) => Calibration.fromMap({...valueMap, ...map});
}
```

- **Free.**
  - The value map: `toMap()` runs through each key's `getIn`, in declaration order, named by `Enum.name`.
  - The members: plain final fields.
  - `const` instances and value equality (`StructBase`), so `init` can serve as `NvmData.initValue`.
  - The image from the data map: `toByteData()` is `dataMap.pack(lengthInBytes, unwrittenByte)`. `NvmData` adds the
    erase pattern and the loaded and written states.
- **By hand.** Three mappings, each naming every field: `dataMap` (fields to words), `fromByteData` (words to fields)
  and `fromMap` (value map to fields). On top of these come the `getIn` arms (fields to view). The two constructors
  cannot move onto the mixin, because they run before there is an instance to call (`binarizable.dart`).
- **Properties.**
  - One key per field. `BinarizableField<V, B>` is `EnumeratedField<V>` and `TypedField<B>` together, so the enum
    lists a field once and both orders stay correct: declaration order for the view, `offset` for the bytes.
  - `B` is per key, so one record can mix widths and the codec follows each.
  - No aliasing. The image is produced on demand, so the model never holds a receive buffer.
  - `unpack` throws a `FormatException` on a buffer shorter than the fields' extent, before any constructor sees it.
  - Byte order is the `Endian` passed to `unpack` and `pack`. `toByteData` packs little-endian.
  - A form's `onSaved` returns a partial value map, and `withMap` merges it onto the current values through
    `fromMap`.

#### Which side is canonical

The class's fields can hold either the device words or the view values. The mixins work with both.

| Fields hold | Conversion lives in | An untouched field, read and written back |
|---|---|---|
| device words | `getIn` and `fromMap`; `dataMap` and `fromByteData` only list the fields | is the same word |
| view values | `dataMap` and `fromByteData` | is re-encoded from the view value. It is exact only where word to view to word is the identity, so a view rounded coarser than the word loses the difference |

#### Composite records

A record whose members are packed structs themselves (`WordStruct` subtypes, each with its own keys) has no single
`V` to key a value map by. It keeps `TypedField` keys to place the members' words and calls `unpack` and `pack`
directly, without `BinarizableData`. Its value map is flattened over the members' own keys.

## Side by side

| | 1 · `ffi.Struct` | 2 · `ByteStructBase` | 3 · `Enumerated` + `BinarizableData` |
|---|---|---|---|
| Canonical copy | the buffer | the `ByteData` | the class's fields |
| Image | free: cast | free: wrap | by hand: `fromByteData`, `dataMap`; the codec is shared |
| Data map | by hand: data keys | free: `toMap` | by hand: `dataMap` |
| Value map | by hand: value keys | by hand: value keys | free: `toMap` through `getIn` |
| Members | free: external fields | by hand: getters | free: final fields |
| Key sets | up to two, beside the struct | two | one |
| Byte order of fields | declaration order | `offset` | `offset` |
| Endian | host only | per access | per `pack` and `unpack` |
| Short buffer | `RangeError` | per key, through `testAccess` | `FormatException` before construction |
| `const` sentinel | no | no | yes |
| Shares a receive buffer | yes | yes | no |
| Mixes in `StructBase` | no: compile error | yes | yes |

## Choosing

```mermaid
flowchart TD
  Q1{"Held past the frame it arrived in?"}
  Q1 -- "no: built or parsed once" --> A1["1 · ffi.Struct"]
  Q1 -- "yes" --> Q2{"Edited in view units?"}
  Q2 -- "yes" --> A3["3 · Enumerated + BinarizableData"]
  Q2 -- "no: the words are the view" --> A2["2 · ByteStructBase"]
```

- Approach 1 is the shape of a `Payload` codec
  ([packet_payload_example.dart](../example/lib/packet_payload_example.dart)). It lives for one frame, and the cast
  is the whole serializer. A big-endian layout, or a buffer read before it is complete, rules it out. The
  descriptors of approaches 2 and 3 handle both.
- Approach 3 is the shape of an editable record. The value map comes free, and the image is produced only when
  written. The cost is the three hand mappings.
- Approach 2 sits between them, with free words and image and a view written by hand. It fits a record shown as raw
  words, or a data layer under a separate view model.

## Parked in the code

Commented-out lines in `binarizable.dart` and `enumerated.dart` carry intent for the key itself, and it applies to
approach 3:

- `TypedField<B> get transport` on `BinarizableField`, and "wrap a transport descriptor instead of implementing it"
  on `EnumeratedField`: the key would hold its byte descriptor instead of being one.
- `BinaryFormat<B, V> get format` on `BinarizableField`, and a `Map<BinarizableField, BinaryFormat>` schema on
  `StructForm`. Where the view value is a format of the word (a scale, a Q-format, an enum), `getIn` and `fromMap`
  would follow from the format instead of being written per class.

Neither is implemented. This page records them as open, not as a design.
