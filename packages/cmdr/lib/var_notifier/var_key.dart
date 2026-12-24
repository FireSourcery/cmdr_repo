import 'package:flutter/foundation.dart';
import 'package:struct_data/struct_data.dart';

import 'var_notifier.dart';

/// [VarKey] is an immutable key for [VarNotifier].
/// immutable properties of a VarNotifier
/// == and hash from ValueKey
@immutable
abstract mixin class const VarKey<V>() implements ValueKey<int> {
  @override
  int get value; // int id of the key, NOT the value of associated Var
  int get id => value;

  // the varNotifier type parameter
  TypeKey<V> get viewType;

  /// Data numeric conversion, resolved with [references]: what the codec needs and a const key cannot carry. The cache
  /// holding the notifier passes its own ([VarCache.references]); a key family narrows the type with `covariant`.
  BinaryCodec<V> buildViewer(Object? references);

  // value stringifier
  String stringify<V1>(V1 value);
  // String stringify(V value);

  /// create with V type
  VarNotifier<V> create(Object? references) => VarNotifier<V>.ofKey(this, references);

  // optionally override with subtype
  VarStatus varStatusOf(int code); // should only be one. instances shared

  /// Service properties
  // should not be both, that would be real-time loopback
  bool get isPolling; // polling, all readable. Processed by read stream
  bool get isPushing; // pushing, selected writable, other writable updated on change, processed by write stream

  VarReadWriteAccess get access;
  bool get isReadOnly => (access == VarReadWriteAccess.readOnly);
  bool get isWriteOnly => (access == VarReadWriteAccess.writeOnly);
  bool get isReadWrite => (access == VarReadWriteAccess.readWrite);

  List<VarKey>? get dependents;

  /// Text View properties
  String get label; // Key label
  String? get suffix;
  String? get tip;

  @override
  String toString() => '[$runtimeType<$value>]$label<${viewType.type}>';

  // strictly by id. disregard subtype and generic type
  @override
  bool operator ==(Object other) => other is VarKey && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

enum VarReadWriteAccess {
  disabled,
  readOnly,
  writeOnly,
  readWrite;

  factory VarReadWriteAccess.from(bool isReadable, bool isWritable) {
    return switch ((isReadable, isWritable)) {
      (false, true) => VarReadWriteAccess.writeOnly,
      (true, false) => VarReadWriteAccess.readOnly,
      (true, true) => VarReadWriteAccess.readWrite,
      (false, false) => VarReadWriteAccess.disabled,
    };
  }

  bool get isWritable => this != readOnly;
  bool get isReadable => this != writeOnly;
}

/// [VarStatus]
abstract mixin class const VarStatus() {
  factory VarStatus.defaultOf(int code) = _VarStatus;

  int get code;
  String get message;
  Enum? get enumId; // null or meta default
  bool get isSuccess;
  bool get isError;
}

class const _VarStatus(
  @override
  final int code) extends VarStatus {
  @override
  Enum? get enumId => VarStatusDefault.values.elementAtOrNull(code) ?? VarStatusUnknown.unknown;
  @override
  bool get isError => code != 0;
  @override
  bool get isSuccess => code == 0;
  @override
  String get message => enumId?.name ?? 'VarStatus: $code';
}

// mixin on enum to implement the Status interface
abstract mixin class VarEnumStatus() implements VarStatus, Enum {
  @override
  int get code => index;
  @override
  String get message => name;
  @override
  Enum get enumId => this;
}

// generalize as system status, 0 -> ok, -1 -> error
enum VarStatusDefault() with VarStatus, VarEnumStatus {
  success,
  error;

  @override
  bool get isSuccess => code == 0;
  @override
  bool get isError => code != 0;
}

// enum VarStatusOkDefault with VarStatusOk, VarEnumStatus { ok }
// enum VarStatusErrorDefault with VarStatusError, VarEnumStatus { error, unknown }
enum VarStatusUnknown() with VarStatus, VarEnumStatus {
  unknown;

  @override
  int get code => -1;
  @override
  bool get isError => true;
  @override
  bool get isSuccess => false;
}

// enum VarHandlerStatus with VarStatus, VarEnumStatus { unknownId, outOfRange, noResponse,
//   @override
//   int get code => -1; }

// extension VarMinMaxs on Iterable<VarKey> {
//   Iterable<({num min, num max})?> get viewMinMaxs => map((e) => e.viewer?.numLimits);
//   Iterable<num> get viewMaxs => viewMinMaxs.map((e) => e?.max).nonNulls;
//   Iterable<num> get viewMins => viewMinMaxs.map((e) => e?.min).nonNulls;
//   num get viewMax => viewMaxs.max;
//   num get viewMin => viewMins.min;
// }

// status combines with async state, split/include response status
// sealed class VarState<V> {}

// class VarData<V> extends VarState<V> {
//   final V value;
// }

// class VarPending<V> extends VarState<V> {
//   final V pendingValue;
// }

// class VarError<V> extends VarState<V> {
//   final Object error;
// }

// class VarStale<V> extends VarState<V> {
//   final V lastValue;
// }  // poll timeout
