import 'dart:convert';
import 'dart:io';

import 'package:localsend_app/util/shared_preferences/shared_preferences_file.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late File file;
  late SharedPreferencesFile store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('localsendup-settings-');
    file = File('${directory.path}/settings.json');
    store = SharedPreferencesFile(filePath: file.path);
  });

  tearDown(() => directory.deleteSync(recursive: true));

  test('Cleared values stay gone after writing another preference and reopening', () async {
    file.writeAsStringSync('{"flutter.old":"stale"}');
    expect(await store.getAll(), {'flutter.old': 'stale'});
    await store.clear();
    expect(await store.getAll(), isEmpty);
    await store.setValue('Bool', 'flutter.new', true);
    expect(await SharedPreferencesFile(filePath: file.path).getAll(), {'flutter.new': true});
  });

  test('An empty portable file starts a new profile', () async {
    file.createSync();
    expect(await store.getAll(), isEmpty);
    await store.setValue('Int', 'flutter.version', 4);
    await store.remove('flutter.version');
    expect(jsonDecode(file.readAsStringSync()), isEmpty);
  });

  test('Malformed settings are kept for recovery', () async {
    const broken = '{"flutter.alias":';
    file.writeAsStringSync(broken);
    await expectLater(store.getAll(), throwsFormatException);
    expect(file.readAsStringSync(), broken);
  });

  test('A failed write does not change the cached preferences', () async {
    await store.setValue('String', 'flutter.name', 'old');
    file.deleteSync();
    Directory(file.path).createSync();
    await expectLater(store.setValue('String', 'flutter.name', 'new'), throwsA(isA<FileSystemException>()));
    expect(await store.getAll(), {'flutter.name': 'old'});
  });

  test('No-op updates leave the existing file untouched', () async {
    const contents = '{ "flutter.name": "old" }';
    file.writeAsStringSync(contents);
    await store.setValue('String', 'flutter.name', 'old');
    await store.remove('flutter.missing');
    expect(file.readAsStringSync(), contents);
  });
}
