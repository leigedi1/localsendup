import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

typedef MtpObject = ({String id, String name, int kind, int size});
typedef MtpJob = ({String device, String object, String path, String name, bool upload, int size});
typedef _Row = Void Function(Pointer<Utf16>, Pointer<Utf16>, Int32, Uint64);
typedef _Progress = Void Function(Uint32, Uint64, Uint64);
typedef _ListNative = Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<NativeFunction<_Row>>);

final class _FileJob extends Struct {
  external Pointer<Utf16> object;
  external Pointer<Utf16> path;
  external Pointer<Utf16> name;
  @Uint64()
  external int size;
}

typedef _CopyNative =
    Int32 Function(Pointer<Utf16>, Pointer<_FileJob>, Uint32, Int32, Pointer<Int32>, Pointer<Uint32>, Pointer<NativeFunction<_Progress>>);
typedef _CopyDart = int Function(Pointer<Utf16>, Pointer<_FileJob>, int, int, Pointer<Int32>, Pointer<Uint32>, Pointer<NativeFunction<_Progress>>);

final _library = DynamicLibrary.executable();
String _wideName(Pointer<Utf16> text) => text.toDartString();

Future<List<MtpObject>> mtpList([String device = '', String parent = '']) => Isolate.run(
  () => using((arena) {
    final list = _library.lookupFunction<_ListNative, int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<NativeFunction<_Row>>)>('LsuMtpList');
    final objects = <MtpObject>[];
    final row = NativeCallable<_Row>.isolateLocal((Pointer<Utf16> id, Pointer<Utf16> name, int kind, int size) {
      objects.add((id: _wideName(id), name: _wideName(name), kind: kind, size: size));
    });
    try {
      final hr = list(device.toNativeUtf16(allocator: arena), parent.toNativeUtf16(allocator: arena), row.nativeFunction);
      if (hr < 0) throw MtpError(hr);
      objects.sort((a, b) => a.kind == b.kind ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : b.kind.compareTo(a.kind));
      return objects;
    } finally {
      row.close();
    }
  }),
);

class MtpError implements Exception {
  final int result;
  const MtpError(this.result);
  @override
  String toString() => 'WPD 0x${result.toUnsigned(32).toRadixString(16)}';
}

(int, int) _transfer(List<MtpJob> jobs, int cancel, SendPort port) => using((arena) {
  final copy = _library.lookupFunction<_CopyNative, _CopyDart>('LsuMtpBatch');
  Pointer<Utf16> text(String value) => value.toNativeUtf16(allocator: arena);
  final data = arena<_FileJob>(jobs.length);
  final completed = arena<Uint32>();
  for (int i = 0; i < jobs.length; i++) {
    final job = jobs[i];
    data[i]
      ..object = text(job.object)
      ..path = text(job.path)
      ..name = text(job.name)
      ..size = job.size;
  }
  final timer = Stopwatch()..start();
  final listener = NativeCallable<_Progress>.isolateLocal((int index, int bytes, int size) {
    if (timer.elapsedMilliseconds >= 100 || index == 0 && bytes == 0) {
      port.send((index, bytes));
      timer.reset();
    }
  });
  try {
    final result = copy(
      text(jobs.first.device),
      data,
      jobs.length,
      jobs.first.upload ? 1 : 0,
      Pointer.fromAddress(cancel),
      completed,
      listener.nativeFunction,
    );
    return (result, completed.value);
  } finally {
    listener.close();
  }
});

// Keep the isolate closure outside copy(). A closure created alongside the
// ReceivePort listener can share its context and capture a page (and timers).
Future<(int, int)> _runTransfer(List<MtpJob> jobs, int address, SendPort port) => Isolate.run(() => _transfer(jobs, address, port));

typedef _FolderNative = Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>);
typedef _FolderDart = int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>);

Future<void> mtpFolder(String device, String parent, String name, String? deleteId) => Isolate.run(
  () => using((arena) {
    final change = _library.lookupFunction<_FolderNative, _FolderDart>('LsuMtpFolder');
    Pointer<Utf16> text(String s) => s.toNativeUtf16(allocator: arena);
    final result = change(text(device), text(parent), text(name), deleteId == null ? nullptr : text(deleteId));
    if (result < 0) throw MtpError(result);
  }),
);

class MtpBatch {
  Pointer<Int32>? _current;
  bool cancelled = false;
  void cancel() {
    cancelled = true;
    final flag = _current;
    if (flag != null) _library.lookupFunction<Void Function(Pointer<Int32>), void Function(Pointer<Int32>)>('LsuMtpCancel')(flag);
  }

  int completed = 0;
  Future<void> copy(List<MtpJob> jobs, void Function(int, int) report) async {
    if (jobs.isEmpty || jobs.any((j) => j.device != jobs.first.device || j.upload != jobs.first.upload)) throw ArgumentError('Mixed MTP batch');
    if (cancelled || _current != null) throw StateError('MTP batch unavailable');
    completed = 0;
    final flag = calloc<Int32>();
    _current = flag;
    final events = ReceivePort();
    final subscription = events.listen((value) {
      if (value case (int index, int bytes)) report(index, bytes);
    });
    final address = flag.address;
    final port = events.sendPort;
    try {
      final (result, count) = await _runTransfer(List<MtpJob>.of(jobs), address, port);
      completed = count;
      if (result < 0) throw MtpError(result);
      if (count != jobs.length) throw StateError('Incomplete MTP batch');
    } finally {
      _current = null;
      events.close();
      calloc.free(flag);
      await subscription.cancel();
    }
  }
}

// Portable device object names are untrusted, including reserved DOS names,
// alternate streams, drive letters, relative path components and separators.
String safeMtpName(String raw) {
  var name = raw.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').trim().replaceFirst(RegExp(r'[. ]+$'), '');
  if (name.isEmpty) name = 'file';
  if (RegExp(r'^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³]) *(?:\.|$)', caseSensitive: false).hasMatch(name)) name = '_$name';
  return name;
}

String uniqueMtpName(String name, Set<String> used) {
  final safe = safeMtpName(name);
  final stem = p.basenameWithoutExtension(safe);
  final ext = p.extension(safe);
  var candidate = safe;
  for (int i = 1; !used.add(candidate.toLowerCase()); i++) {
    candidate = '$stem ($i)$ext';
  }
  return candidate;
}

Future<String> downloadTarget(String folder, String raw, Set<String> reserved) async {
  while (true) {
    final path = p.join(folder, uniqueMtpName(raw, reserved));
    if (await FileSystemEntity.type(path, followLinks: false) == FileSystemEntityType.notFound &&
        await FileSystemEntity.type('$path.lsu-part', followLinks: false) == FileSystemEntityType.notFound) {
      return path;
    }
  }
}
