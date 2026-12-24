import 'package:cmdr/var_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_service_io.dart';

/// Records the references each of its codecs was built with.
class const _RecordingKey(super.value, {@override final List<VarKey>? dependents}) extends FakeVarKey {
  static final List<Object?> builtWith = [];

  @override
  BinaryCodec<int> buildViewer(Object? references) {
    builtWith.add(references);
    return BinaryCodec.identity;
  }
}

/// A key family that reads its references as an `int`.
class const _TypedKey(super.value) extends FakeVarKey {
  @override
  BinaryCodec<int> buildViewer(covariant int references) => BinaryCodec.identity;
}

void main() {
  group('VarCache.deallocate', () {
    test('returns true when it removes a var, false when there is none', () {
      final cache = VarCache.preallocate(const [FakeVarKey(1)]);

      expect(cache.deallocate(const FakeVarKey(1)), isTrue);
      expect(cache.contains(const FakeVarKey(1)), isFalse);
      expect(cache.deallocate(const FakeVarKey(1)), isFalse);
    });
  });

  group('VarCache.references', () {
    setUp(_RecordingKey.builtWith.clear);

    test('reach every codec the cache builds: preallocate, resolve, allocate', () {
      VarCache.preallocate(const [_RecordingKey(1)], references: 'board')
        ..resolve(const _RecordingKey(2))
        ..allocate(const _RecordingKey(3));

      expect(_RecordingKey.builtWith, ['board', 'board', 'board']);
    });

    test('reach every codec the cache rebuilds: reinitAll, reinitDependentsOf', () {
      const dependent = _RecordingKey(1);
      final cache = VarCache.preallocate(const [dependent, _RecordingKey(2, dependents: [dependent])], references: 'board');
      _RecordingKey.builtWith.clear();

      cache.reinitAll();
      expect(_RecordingKey.builtWith, ['board', 'board']);

      cache.reinitDependentsOf(const _RecordingKey(2, dependents: [dependent]));
      expect(_RecordingKey.builtWith, ['board', 'board', 'board']);
    });

    test('a cache with no references builds a key that needs none', () {
      VarCache().resolve(const _RecordingKey(1));

      expect(_RecordingKey.builtWith, [null]);
    });

    test('a cache built with another family\'s references throws at its first codec', () {
      expect(() => VarCache.preallocate(const [_TypedKey(1)], references: 'board'), throwsA(isA<TypeError>()));
      expect(() => VarCache().resolve(const _TypedKey(1)), throwsA(isA<TypeError>()));
    });
  });
}
