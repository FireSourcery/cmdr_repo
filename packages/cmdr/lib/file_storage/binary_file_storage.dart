import 'dart:io';
import 'dart:typed_data';

// import 'package:path/path.dart';
import 'package:intel_hex/intel_hex.dart';

import 'file_storage.dart';

/// general type as interface/dependency
/// [Address->Segment] map
abstract mixin class FirmwareFileStorage implements FileStorage<Map<int, Uint8List>> {
  // extension(file!.path)
  factory FirmwareFileStorage.type(String fileExtension) {
    return switch (fileExtension) {
      '.hex' => HexFileStorage(),
      // '.bin' => Uint8List.fromList(encoded.codeUnits),
      String() => throw UnimplementedError(),
    } as FirmwareFileStorage;
  }

  @override
  Object? parseContents(Map<int, Uint8List> contents) => contentsBuffer = contents;
  @override
  Map<int, Uint8List> buildContents();

  Map<int, Uint8List> contentsBuffer = const {}; // buffer if needed
  // alternatively as static
  int get bytesTotal => contentsBuffer.values.fold<int>(0, (previousValue, element) => previousValue + element.length);

  Iterable<MapEntry<int, Uint8List>> get segments => contentsBuffer.entries;
}

/// hex codec
class const HexFileCodec() extends FileStringCodec<List<MemorySegment>> {
  @override
  List<MemorySegment> decode(String encoded) => IntelHexFile.fromString(encoded).segments;
  @override
  String encode(List<MemorySegment> input) => throw UnimplementedError();
}

class const HexFileMapCodec() extends FileCodec<Map<int, Uint8List>, List<MemorySegment>> {
  @override
  Map<int, Uint8List> decode(List<MemorySegment> contents) => {for (final e in contents) e.address: e.slice()};
  @override
  List<MemorySegment> encode(Map<int, Uint8List> decoded) => decoded.entries.map((e) => MemorySegment.fromBytes(address: e.key, data: e.value)).toList();
}

class HexFileStorage({super.defaultName, super.extensions = const ['hex']}) extends FileStorage<Map<int, Uint8List>> with FirmwareFileStorage {
  @override
  Codec<Map<int, Uint8List>, String> get stringCodec => const HexFileMapCodec().fuse(const HexFileCodec());

  /// The segments are of the file being opened only: a parse that fails leaves none, not the previous file's.
  @override
  Future<Object?> openContents(Future<File?> file) {
    contentsBuffer = const {};
    return super.openContents(file);
  }

  @override
  Map<int, Uint8List> buildContents() => throw UnimplementedError();
}
