/// enum data utilities
/// codec using Enum.values
library;

extension EnumByIndex<T extends Enum> on List<T> {
  /// [defaultValue] when [index] names no member, otherwise throws.
  T byIndex(int index, [T? defaultValue]) => byIndexOrNull(index) ?? defaultValue ?? (throw RangeError.index(index, this));

  /// The nearest member when [index] names none.
  T byIndexClamped(int index) => elementAt(index.clamp(0, length - 1));

  /// null when [index] names no member. [elementAtOrNull] alone throws on a negative index.
  T? byIndexOrNull(int index) => (index >= 0) ? elementAtOrNull(index) : null;

  /// [byIndexOrNull] accepting a null [index], for convenience.
  T? resolve(int? index) => (index != null) ? byIndexOrNull(index) : null;

  EnumCodec<T> asCodec() => EnumCodecDefault(this);
}

/// By construction over `Enum.values` there is always a member list, and an `enum` definition cannot be
/// nullable, so V stays `extends Enum`. A nullable *view* is its own codec type over the same member list,
/// not a nullable type argument sniffed with `null is V`.
abstract interface class EnumCodec<V extends Enum> {
  const factory EnumCodec(List<V> values) = EnumCodecDefault<V>;

  List<V> get values;
  V decode(int data);
  int encode(V view);
}

abstract mixin class EnumCodecByIndex<V extends Enum>() implements EnumCodec<V> {
  /// The view of a data value outside [values]; override [decode] for other handling.
  @override
  V decode(int data) => values.byIndex(data, values.first);
  @override
  int encode(V view) => view.index;
}

// in negative to positive order. [-2, -1, 0, 1, 2], zeroIndex == 2
abstract mixin class EnumCodecByOffset<V extends Enum>() implements EnumCodec<V> {
  /// `values[zeroIndex]` — the member of data 0 — as [EnumCodecByIndex.defaultValue] is `values[0]`.
  int get zeroIndex;
  @override
  V decode(int data) => values.byIndex(data + zeroIndex, values.elementAt(zeroIndex));
  @override
  int encode(V view) => view.index - zeroIndex;
}

class const EnumCodecByHandlers<V extends Enum>({
  @override required final List<V> values,
  required final V Function(int data) decoder,
  required final int Function(V view) encoder,
}) implements EnumCodec<V> {
  @override
  V decode(int data) => decoder(data);
  @override
  int encode(V view) => encoder(view);
}

/// concrete
class const EnumCodecDefault<V extends Enum>(@override final List<V> values) with EnumCodecByIndex<V>;

class const EnumCodecOffset<V extends Enum>(@override final List<V> values, @override final int zeroIndex) with EnumCodecByOffset<V>;

class const EnumCodecSign<V extends Enum>(@override final List<V> values) with EnumCodecByOffset<V> {
  @override
  int get zeroIndex => 1; // default to offset of 1 for sign enums with -1, 0, 1 values
}

///
// probably handle by caller. whereType<T>() doesnt resolve at compile time.
class EnumUnionCodec<S extends Enum> {
  const EnumUnionCodec(this.codecs);
  EnumUnionCodec.of(Set<List<S>> codecs) : codecs = {for (var c in codecs) c.first.runtimeType: c};

  final Map<Type, List<S>> codecs;

  List<T> valuesTyped<T extends S>() => codecs[T] as List<T>? ?? (throw UnsupportedError('EnumUnionCodec: No codec for type $T'));

  List<S> get values => codecs.values.expand((e) => e).toList();

  T? resolve<T extends S>(int? data) => valuesTyped<T>().resolve(data);
}

extension EnumCodecResolve<T extends Enum> on EnumCodec<T> {
  T? resolve(int? data) => (data != null) ? decode(data) : null;
}
