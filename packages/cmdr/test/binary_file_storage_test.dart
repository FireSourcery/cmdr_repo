import 'dart:io';
import 'dart:typed_data';

import 'package:cmdr/file_storage/binary_file_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// One segment at 0x0 holding 01 02 03 04, then EOF.
const _fixture = ':0400000001020304F2\n:00000001FF\n';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('binary_file_storage_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  File fileOf(String name, String contents) => File('${dir.path}/$name')..writeAsStringSync(contents);

  test('a hex file parses into its segments by address', () async {
    final storage = HexFileStorage();

    await storage.openContents(Future.value(fileOf('image.hex', _fixture)));

    expect(storage.contentsBuffer, {
      0: [1, 2, 3, 4],
    });
    expect(storage.bytesTotal, 4);
  });

  test('the segments are of the file being opened only: a parse that fails leaves none, not the previous file\'s', () async {
    final storage = HexFileStorage()..contentsBuffer = {0x08004000: Uint8List(16)};

    await expectLater(storage.openContents(Future.value(fileOf('broken.hex', ':not intel hex'))), throwsA(anything));

    expect(storage.segments, isEmpty);
    expect(storage.bytesTotal, 0);
  });
}
