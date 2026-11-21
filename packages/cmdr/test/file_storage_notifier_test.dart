import 'dart:io';

import 'package:cmdr/file_storage/file_storage.dart';
import 'package:cmdr/file_storage/file_storage_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

class _Storage() extends FileStorage<String> with FileStorageNotifier<String> {
  this : super(extensions: ['txt'], defaultName: 'report');

  @override
  Codec<String, String> get stringCodec => const _IdentityCodec();

  @override
  String buildContents() => '';

  @override
  Object? parseContents(String contents) => contents;
}

class const _IdentityCodec() extends Codec<String, String> {
  @override
  Converter<String, String> get decoder => const _IdentityConverter();

  @override
  Converter<String, String> get encoder => const _IdentityConverter();
}

class const _IdentityConverter() extends Converter<String, String> {
  @override
  String convert(String input) => input;
}

/// Parses any contents but 'unparsable'.
class _ParsingStorage() extends _Storage {
  @override
  Object? parseContents(String contents) => (contents == 'unparsable') ? throw const FormatException('unparsable') : contents;
}

void main() {
  group('FileStorageNotifier', () {
    test('setting status updates statusNotifier', () {
      final storage = _Storage()..status = 'Saved';

      expect(storage.statusNotifier.value, 'Saved');
      expect(storage.status, 'Saved');
    });

    test('confirm completes userConfirmed, once per initUserConfirmation', () async {
      final storage = _Storage()..confirm();

      await expectLater(storage.userConfirmed, completes);
      expect(storage.confirm, throwsStateError);
    });

    test('processWithNotify passes an error to its caller, and the status keeps the stage', () async {
      final storage = _Storage();

      await expectLater(
        storage.processWithNotify<String>(() async {
          storage.status = 'Erasing...';
          throw Exception('erase failed');
        }),
        throwsException,
      );
      expect(storage.statusNotifier.value, 'Erasing...');
    });

    group('openParseWithNotify', () {
      late Directory dir;

      setUp(() => dir = Directory.systemTemp.createTempSync('file_storage_notifier_test'));
      tearDown(() => dir.deleteSync(recursive: true));

      File fileOf(String name, String contents) => File('${dir.path}/$name')..writeAsStringSync(contents);

      test('a parsed open sets the file', () async {
        final storage = _ParsingStorage();
        final file = fileOf('good.txt', 'good');

        expect(await storage.openParseWithNotify(Future.value(file)), 'good');
        expect(storage.file?.path, file.path);
      });

      test('a cancelled pick clears the previously parsed file', () async {
        final storage = _ParsingStorage();
        await storage.openParseWithNotify(Future.value(fileOf('good.txt', 'good')));

        expect(await storage.openParseWithNotify(Future.value(null)), isNull);
        expect(storage.file, isNull);
      });

      test('a failed parse leaves no file set, and the error continues to the caller', () async {
        final storage = _ParsingStorage();

        await expectLater(storage.openParseWithNotify(Future.value(fileOf('broken.txt', 'unparsable'))), throwsFormatException);

        expect(storage.file, isNull);
        expect(await storage.pickedFile, isNull);
      });

      test('a failed parse clears the previously parsed file, as a cancelled pick does', () async {
        final storage = _ParsingStorage();
        await storage.openParseWithNotify(Future.value(fileOf('good.txt', 'good')));

        await expectLater(storage.openParseWithNotify(Future.value(fileOf('broken.txt', 'unparsable'))), throwsFormatException);

        expect(storage.file, isNull);
      });
    });

    test('dispose releases its notifiers', () {
      final storage = _Storage()..dispose();

      for (final notifier in [storage.fileNotifier, storage.statusNotifier, storage.progressNotifier]) {
        expect(() => notifier.addListener(() {}), throwsFlutterError);
      }
    });
  });
}
