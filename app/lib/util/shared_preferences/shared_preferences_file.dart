import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

const _beautyEncoder = JsonEncoder.withIndent('  ');
const _encoder = JsonEncoder();

/// Custom implementation of SharedPreferencesStorePlatform
/// that uses a custom file.
class SharedPreferencesFile extends SharedPreferencesStorePlatform {
  final File _file;
  final bool beautify;

  SharedPreferencesFile({
    required String filePath,
    this.beautify = false,
  }) : _file = File(filePath);

  late Map<String, Object> _cache = _getAll();

  bool exists() {
    return _file.existsSync();
  }

  String getPath() {
    return _file.path;
  }

  @override
  Future<bool> clear() {
    return _save({});
  }

  @override
  Future<Map<String, Object>> getAll() async {
    return Map.unmodifiable(_cache);
  }

  Map<String, Object> _getAll() {
    if (!_file.existsSync()) {
      _file.createSync(recursive: true);
    }

    // An empty file explicitly enables portable mode. A malformed non-empty
    // file must not be mistaken for a new profile and overwritten on startup.
    final contents = _file.readAsStringSync();
    if (contents.trim().isEmpty) return {};
    final Object? decoded;
    try {
      decoded = jsonDecode(contents);
    } on FormatException {
      throw FormatException('Invalid JSON in ${_file.path}');
    }
    if (decoded is! Map<String, dynamic> || decoded.containsValue(null)) {
      throw FormatException('Invalid settings in ${_file.path}');
    }
    return Map<String, Object>.from(decoded);
  }

  @override
  Future<bool> remove(String key) {
    if (!_cache.containsKey(key)) return Future.value(true);
    return _save({..._cache}..remove(key));
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (_cache[key] == value) return Future.value(true);
    return _save({..._cache, key: value});
  }

  Future<bool> _save(Map<String, Object> data) async {
    final contents = (beautify ? _beautyEncoder : _encoder).convert(data);
    if (!_file.existsSync()) {
      _file.createSync(recursive: true);
    }
    _file.writeAsStringSync(contents);
    _cache = data;
    return true;
  }
}
