import 'dart:io';

/// Use the same Cargo debug build as the current test run on all desktop hosts.
File rustTestLibrary() {
  final target = Platform.environment['CARGO_TARGET_DIR'] ?? '../../target';
  final library = Platform.isWindows
      ? 'rust_lib_localsend_app.dll'
      : Platform.isMacOS
      ? 'librust_lib_localsend_app.dylib'
      : 'librust_lib_localsend_app.so';
  return File('$target/debug/$library').absolute;
}
