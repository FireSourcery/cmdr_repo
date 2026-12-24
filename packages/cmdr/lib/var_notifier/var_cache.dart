import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import 'var_notifier.dart';
import 'var_key.dart';

///
/// [VarCache] - Model of Client Side Entity
///   map views to shared listenable value -
///     keeps views in sync, each Var entry occurs only once in the cache.
///   visible/active on pages
///   Read/Write Vars => use for stream and synced view
///   Write-Only Vars => use to maintain synced view only
///
/// ServiceIO can mixin to this module, still both derive from the same context
///
class VarCache {
  VarCache({this.references}) : _cache = {};

  // stores key in value when using dynamically generated iterable
  VarCache.preallocate(Iterable<VarKey> varKeys, {this.references}) : _cache = {for (final varKey in varKeys) varKey.value: varKey.create(references)};

  /// What the keys' codecs are built with and a const key cannot carry: passed to [VarKey.buildViewer] for every
  /// notifier this cache creates or reinitializes.
  final Object? references;

  // VarCache.fixed(Iterable<VarKey> varKeys) : _cache = Map.unmodifiable({for (final varKey in varKeys) varKey.value: VarNotifier.of(varKey)});

  /// "It is generally not allowed to modify the map (add or remove keys) while
  /// an operation is being performed on the map."
  ///
  /// Preallocation is preferred. This was streams do not need to stop and restart
  /// Otherwise, caller block cache map iteration before allocate/deallocate
  ///
  /// when a Var is remove its listener will no longer received updates, from stream data updates.
  /// view updates still occur - should not _need_ to manually remove listeners,
  ///   although the listeners map is still filled, nothing references the Var itself, will be handled by garbage collection
  /// if an Var of the same id is reinserted into the map. the disconnected listeners, need be remapped to the new Var
  /// Widgets using allocate in build will update automatically
  ///
  // <int, VarNotifier> allows direct access by updateByData
  final Map<int, VarNotifier> _cache; // map key to entire state containing the key
  // final int? lengthMax;

  /// Maps VarKey to VarNotifier
  /// `allocate` the same VarNotifier storage if found. `create if not found`
  ///
  VarNotifier<V> resolve<V>(VarKey<V> varKey) {
    if (_cache is UnmodifiableMapView) return this[varKey]! as VarNotifier<V>; // fixed, throw if not found
    return _cache.putIfAbsent(varKey.value, () => varKey.create(references)) as VarNotifier<V>;
  }

  VarNotifier<V> allocate<V>(VarKey<V> varKey) {
    // if (lengthMax case int max when _cache.length >= max) _cache.remove(_cache.entries.first.key)?.dispose();
    return _cache.putIfAbsent(varKey.value, () => varKey.create(references)) as VarNotifier<V>;
  }

  // in preallocated case, where size is not constrained. deallocate and replace is not necessary
  // remove viewer
  bool deallocate(VarKey varKey) {
    return ((_cache.remove(varKey.value)?..dispose()) != null); // dispose and remove from cache
  }

  /// re run to update VarNotifier reference values
  void reinitAll() => _cache.forEach((_, varEntry) => varEntry.initReferences(references));

  bool get isEmpty => _cache.isEmpty;
  bool contains(VarKey varKey) => _cache.containsKey(varKey.value);
  void zero() => _cache.forEach((_, value) => value.numView = 0);

  void dispose() => _cache.forEach((_, value) => value.dispose());

  ///
  /// Per Instance
  ///
  VarNotifier? operator [](VarKey varKey) => _cache[varKey.value];

  // directely return value. useful for sync update
  @protected
  num valueOf(VarKey varKey) => _cache[varKey.value]?.numView ?? 0;
  @protected
  void setValueOf(VarKey varKey, num value) => _cache[varKey.value]?.numView = value;

  ///
  /// Collective App View
  ///
  // by results of the keys' generative constructor stored in VarNotifier, will not create new keys
  // name as 'keys' creates some conflict on cast<>()
  Iterable<VarKey> get varKeys => _cache.values.map((e) => e.varKey);

  Iterable<VarNotifier> get varEntries => _cache.values;
  Iterable<VarNotifier> varsOf(Iterable<VarKey> keys) => keys.map<VarNotifier?>((e) => this[e]).nonNulls;

  /// Collective Data Read
  Iterable<int> get dataIds => _cache.keys;
  Iterable<int> dataIdsOf(Iterable<VarKey> keys) => varsOf(keys).map((e) => e.dataKey); // use the cached value

  /// Collective Data Write - Individual write use VarController/VarValue Instance
  /// Read-only vars are never sent
  Iterable<(int, int)> get dataPairs => varEntries.writable.map((e) => e.dataPair);
  Iterable<(int, int)> dataPairsOf(Iterable<VarKey> keys) => varsOf(keys).writable.map((e) => e.dataPair);

  ///
  /// Collective Data Read Response - Update by Packet
  ///
  // caller clear varNotifier.lastUpdate to overwrite
  // Prevent sending results of fetch/poll, updateByData is blocked by isUpdatedByView,
  // handle case where value is polling response is received in between mark updateByView and send
  // relevant only when var is read/write; periodic polling AND calls updateByView
  void _updateByData(int id, int value) => _cache[id]?.updateByData(value);
  // if (varNotifier.lastUpdate != VarLastUpdate.byView) varNotifier.updateByData(value); // only update if not updatedByView pending

  // returned values should be lists
  /* [bool overwriteUpdateByView = false] */
  void updateByData(Iterable<int> ids, Iterable<int> valuesIn) {
    assert(valuesIn.length == ids.length); // caller checks packet length, data

    if (valuesIn case List<int> valuesList) {
      for (final (id, value) in ids.mapIndexed((index, id) => (id, valuesList[index]))) {
        _updateByData(id, value);
      }
    } else {
      final iterIds = ids.iterator;
      final iterValues = valuesIn.iterator;
      while (iterIds.moveNext() && iterValues.moveNext()) {
        _updateByData(iterIds.current, iterValues.current);
      }
    }
  }

  ///
  /// Collective Data Write
  ///
  /// awaiting push
  Iterable<VarNotifier> get varsUpdatedByView => varEntries.writable.where((e) => e.hasPendingChanges);
  Iterable<(int, int)> get dataPairsUpdatedByView => varsUpdatedByView.map((e) => e.dataPair);

  /// Update by Response Data
  // handle case where value is updatedByView again in between send and response
  // sync note:
  //  there is a small window for error, if updateByDataResponse does not run to completion.
  //   ...
  //   if (value == varNotifier.dataValue)
  //   -> user function interrupt: set value, set pushPending
  //   clear pushPending
  // if (value == varNotifier.dataValue) varNotifier.lastUpdate = VarLastUpdate.clear; // clear push pending unless value has changed since send
  VarStatus? _updateByDataResponse(int id, int value, int status) => (_cache[id]?..applyWriteResponse(value, status))?.status;

  /// Update Status by mot response to view initiated write, per var status
  /// Returns the first var status that is an error, else success.
  VarStatus updateByDataResponse(Iterable<(int id, int value)> pairs, Iterable<int> statusesIn) {
    assert(statusesIn.length == pairs.length);

    VarStatus? firstError;
    final iterPairs = pairs.iterator;
    final iterStatuses = statusesIn.iterator;
    while (iterPairs.moveNext() && iterStatuses.moveNext()) {
      if (_updateByDataResponse(iterPairs.current.$1, iterPairs.current.$2, iterStatuses.current) case VarStatus status when status.isError) firstError ??= status;
    }
    return firstError ?? VarStatusDefault.success;
  }

  ///
  /// Assigned by VarKey
  ///
  Iterable<VarNotifier> dependentsOf(VarKey key) => varsOf(key.dependents ?? []);

  void updateDependentsOf(VarKey key) {
    for (final varNotifier in dependentsOf(key)) {
      varNotifier.discardUserChanges();
    }
  }

  void reinitDependentsOf(VarKey key) {
    for (final varNotifier in dependentsOf(key)) {
      varNotifier.initReferences(references);
      varNotifier.discardUserChanges();
    }
  }

  ///
  /// Json
  ///
  /// load from json
  /// existing ids only
  void loadFromJson(List<Map<String, Object?>> json) {
    for (final entry in json) {
      if (entry case {'varId': int motVarId, 'varValue': num _, 'dataValue': int _, 'description': String _}) {
        _cache[motVarId]?.loadFromJson(entry);
      } else {
        throw const FormatException('Unexpected JSON');
      }
    }
  }

  List<Map<String, Object?>> toJson() => varEntries.map((e) => e.toJson()).toList();

  @override
  String toString() => describeIdentity(this);

  ///
  /// debug
  ///
  @visibleForTesting
  void printCache() {
    print(this);
    _cache.forEach((key, value) => print('{ ${value.varKey} : $value }'));
  }
}

extension on Iterable<VarNotifier> {
  Iterable<VarNotifier> get writable => where((e) => e.varKey.access.isWritable);
}

///
// / [VarCacheNotifier] - with context of [VarCache]
// / A notifier separate from [VarNotifier.value] [updateByView] updates
// /    UI events as collective
// /    Var selection - e.g. change select with Menu
// /    Submit notifier - e.g. generating dialog
// /    Updating dependents residing in the same VarCache
///
// abstract mixin class VarCacheNotifier implements VarCache, ValueNotifier<VarViewEvent> {
//   // propagateSet
//   // caller provides function via switch case
//   // updateHook
//   void updateDependents(covariant VarKey key);
//   // void syncDependents(VarKey key);

//   // single listener table, notify with id. this way invokes extra notifications
//   //  separate changeNotifier, separate tables for different types of events
//   VarViewEvent _value = VarViewEvent.none;
//   @override
//   VarViewEvent get value => _value;
//   // always update value, even if the same

//   // VarKey get value => _value; alternatively last key

//   @override
//   set value(VarViewEvent newValue) {
//     _value = newValue;
//     notifyListeners();
//   }

//   // passing key
//   void submitEntryAs<T>(VarKey key, T varValue) {
//     this[key]?.updateByViewAs<T>(varValue);
//     updateDependents(key);
//     value = VarViewEvent.submit;
//     //return this[key]
//   }

//   // ValueSetter<T> valueSetterOf<T>(VarKey key) => ((T value) => submitEntryAs<T>(key, value));
// }

// enum VarViewEvent {
//   select,
//   submit,
//   // update,
//   // error,
//   // clear,
//   none
// }
