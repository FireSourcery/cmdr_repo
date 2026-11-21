import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'file_storage.dart';

// app side extends FileStorage can mixin instead of creating controller
abstract mixin class FileStorageNotifier<T>() implements FileStorage<T> {
  // FileStorage<T> fileStorage;

  /// ValueNotifiers for caller update
  // async values are available once after resolving future. continuous updates use ValueNotifier
  final ValueNotifier<File?> fileNotifier = ValueNotifier(null);
  set file(File? value) => fileNotifier.value = value;
  File? get file => fileNotifier.value;
  String? get filePath => file?.path;

  // final ValueNotifier<FileStorageStatus> statusNotifier = ValueNotifier(FileStorageStatus.ok);
  final ValueNotifier<String?> statusNotifier = ValueNotifier(null);
  String get status => statusNotifier.value ?? 'Ok';
  set status(String value) => statusNotifier.value = value;

  // normalized progress to 0-1
  final ValueNotifier<double> progressNotifier = ValueNotifier(0);
  set progress(double value) => progressNotifier.value = value;
  double get progress => progressNotifier.value;

  void dispose() {
    fileNotifier.dispose();
    statusNotifier.dispose();
    progressNotifier.dispose();
  }

  /// async state notifiers for FutureBuilder, pick open and pick save
  Future<File?> _pickedFile = Future.value(null);
  Future<File?> get pickedFile => _pickedFile;
  Future<String> get pickedFileName => _pickedFile.then((value) => value?.path ?? 'No file selected');
  set pickedFile(Future<File?> value) => (_pickedFile = value).then((value) => file = value); // also updates associated views listening to fileNotifier

  Future<dynamic>? operationCompleted; // return of function pass to processWithNotify
  @protected
  Completer<void> userConfirmation = Completer();
  Future<void> get userConfirmed => userConfirmation.future;
  void initUserConfirmation() => userConfirmation = Completer<void>();
  void confirm() => userConfirmation.complete(); // once per [initUserConfirmation]: a second call throws StateError

  // Future<Result<R>> processWithNotify1<R>(Future<R> Function() operation) async {
  //   statusNotifier.value = null;
  //   try {
  //     return await operation().then(Result.value);
  //   } on Exception catch (e) {
  //     statusNotifier.value = e.toString();
  //   } catch (e) {
  //     statusNotifier.value = 'Unknown Error: $e';
  //   } finally {}
  //   return Result.error('Operation Failed');
  // }

  // process with notify, async status,
  // statusNotifier carries the stage text; the returned future carries the outcome, a thrown error included
  Future<R> processWithNotify<R>(Future<R> Function() operation) async {
    // status = FileStorageStatus.ok;
    statusNotifier.value = null;
    return operationCompleted = operation();
  }

  // full sequence for future builder
  // returns null for no file selected
  // await file resolve file set
  // dispatch fileNotifier update after parsing
  // a failed open or parse leaves no file set, as a cancelled pick does; the error continues to the caller
  // bypass pickedFile setter, it notifies before parse completes, making the post-parse notify a no-op on the same File
  Future<R> _processOpen<R>(Future<R> Function() operation) async {
    try {
      return await processWithNotify<R>(operation);
    } catch (_) {
      _pickedFile = Future.value(null);
      rethrow;
    } finally {
      file = await pickedFile;
    }
  }

  Future<T?> openWithNotify(Future<File?> value) async => _processOpen<T?>(() async => await openAsync(_pickedFile = value));
  Future<Object?> openParseWithNotify(Future<File?> value) async => _processOpen<Object?>(() async => await openContents(_pickedFile = value));

  Future<File?> saveWithNotify(Future<File?> value, T contents) async => processWithNotify<File?>(() async => await saveAsync(pickedFile = value, contents));
  Future<File?> saveBuildWithNotify(Future<File?> value) async => processWithNotify<File?>(() async => await saveContents(pickedFile = value));
}

///
/// with View State
///
// class FileStorageController<T> extends FileStorage<T> with FileStorageNotifier<T> {
//   // FileStorageController(super.fileCodec);
//   FileStorageController.on(FileStorage<T> fileStorage)
//       : _fromContents = fileStorage.fromContents,
//         _toContents = fileStorage.toContents,
//         super(extensions: fileStorage.extensions, defaultName: fileStorage.defaultName);
  
//   // FileStorage<T> fileStorage;

//   @override 
//   FileCodec<T, dynamic> get fileCodec => throw UnimplementedError();

//   final Object? Function(T contents)? _fromContents;
//   final T Function()? _toContents;

//   @override
//   Object? fromContents(T contents) => _fromContents?.call(contents);
//   @override
//   T toContents() => _toContents?.call() ?? (throw UnimplementedError());
  
// }
