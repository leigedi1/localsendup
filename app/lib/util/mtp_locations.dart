import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:localsend_app/util/native/mtp.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remember paths, never WPD object IDs: they are only valid for one connection.
class MtpLocations {
  final String _key;
  MtpLocations(String deviceId) : _key = 'ls_mtp_${sha256.convert(utf8.encode(deviceId.toLowerCase()))}';

  Future<List<String>> phone() async {
    final data = (await SharedPreferences.getInstance()).getStringList(_key) ?? [];
    return data.length <= 128 && data.every((name) => name.isNotEmpty) ? data : [];
  }

  Future<String?> pc() async => (await SharedPreferences.getInstance()).getString('${_key}_pc');

  Future<void> rememberPhone(List<String> folders) async {
    await (await SharedPreferences.getInstance()).setStringList(_key, folders);
  }

  Future<void> rememberPc(String path) async {
    await (await SharedPreferences.getInstance()).setString('${_key}_pc', path);
  }
}

bool validMtpFolderName(String name, Iterable<MtpObject> siblings) =>
    name.isNotEmpty &&
    name.length <= 255 &&
    utf8.encode(name).length <= 255 &&
    safeMtpName(name) == name &&
    !siblings.any((object) => object.name.toLowerCase() == name.toLowerCase());

MtpObject? matchMtpDirectory(List<MtpObject> items, String name, {required bool storage}) {
  final matches = items.where((item) => item.kind == (storage ? 2 : 1) && item.name == name);
  return matches.length == 1 ? matches.first : null;
}
