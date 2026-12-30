import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:localsend_app/provider/version_provider.dart';
import 'package:localsend_app/util/github_releases.dart';
import 'package:pub_semver/pub_semver.dart';

void main() {
  Map<String, Object> release(String tag, {bool draft = false, bool preview = false}) => {
    'draft': draft,
    'prerelease': preview,
    'tag_name': tag,
    'html_url': 'https://invalid.example/',
  };

  final beta = Version.parse(VersionData(version: '0.0.1', buildNumber: '1').releaseVersion);
  test('Windows beta recognizes legacy tags, later betas and stable promotion', () {
    expect(latestCompatibleRelease([release('v0.0.1beta')], beta)!.version, beta);
    expect(latestCompatibleRelease([release('0.0.1beta2', preview: true)], beta)!.version, greaterThan(beta));
    final next = latestCompatibleRelease([release('v0.0.2-beta.1', preview: true)], beta)!;
    expect(next.version, greaterThan(beta));
    expect(next.page.toString(), 'https://github.com/leigedi1/localsendup/releases/tag/v0.0.2-beta.1');
    expect(latestCompatibleRelease([release('v0.0.1')], beta)!.version, greaterThan(beta));
    expect(VersionData(version: '0.0.1', buildNumber: '2').releaseVersion, '0.0.1');
  });

  test('Stable updates ignore drafts, invalid tags and previews and sort numerically', () {
    final result = latestCompatibleRelease([
      release('v1.10.0'),
      release('1.9.9'),
      release('v2.0.0-beta.1'),
      release('3.0.0', preview: true),
      release('4.0.0', draft: true),
      release('9.0.0/../something'),
      null,
    ], Version(1, 0, 0));
    expect(result!.page.toString(), 'https://github.com/leigedi1/localsendup/releases/tag/v1.10.0');
  });

  test('Only the public project release feed is requested; an empty repository has no release', () async {
    final result = await checkReleases(
      beta,
      client: MockClient((request) async {
        expect(request.url.toString(), 'https://api.github.com/repos/leigedi1/localsendup/releases?per_page=100');
        expect(request.headers.containsKey('Authorization'), isFalse);
        expect(request.followRedirects, isFalse);
        return http.Response(jsonEncode([]), 200);
      }),
    );
    expect(result, isNull);
  });

  test('Network errors are distinct from having the latest release', () async {
    await expectLater(checkReleases(beta, client: MockClient((_) async => http.Response('', 403))), throwsA(isA<http.ClientException>()));
    await expectLater(checkReleases(beta, client: MockClient((_) async => http.Response('{}', 200))), throwsFormatException);
  });

  group('Windows release download', () {
    const name = 'localsendup-0.0.2-beta.2-windows-x64-setup.exe';
    final data = utf8.encode('test payload');
    final asset = {
      'name': name,
      'size': data.length,
      'state': 'uploaded',
      'digest': 'sha256:${sha256.convert(data)}',
      'browser_download_url': 'https://invalid.example/bad',
    };
    WindowsUpdate? parse(Map<String, Object> value) => latestCompatibleRelease([
      {
        ...release('v0.0.2-beta.2', preview: true),
        'assets': [value],
      },
    ], beta)!.update;
    final update = parse(asset)!;
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('lsu-test-');
    });
    tearDown(() async {
      await dir.delete(recursive: true);
    });
    test('requires matching filename and SHA-256', () {
      for (final value in [
        {'name': '../$name'},
        {'digest': 'sha256:invalid'},
        {'size': 0},
        {'state': 'failed'},
      ]) {
        expect(parse({...asset, ...value}), isNull);
      }
    });
    test('only uses the project URL and verifies the file again after download', () async {
      final client = MockClient((req) async {
        expect(req.followRedirects, isFalse);
        if (req.url.host == 'github.com') {
          expect(req.url.path, '/leigedi1/localsendup/releases/download/v0.0.2-beta.2/$name');
          return http.Response('', 302, headers: {'location': 'https://release-assets.githubusercontent.com/test'});
        }
        expect(req.url.host, 'release-assets.githubusercontent.com');
        return http.Response.bytes(data, 200);
      });
      final progress = <double>[];
      final file = await update.download(client, progress.add, temporary: dir);
      expect(progress.last, 1);
      expect(await update.verified(file), isTrue);
      await file.writeAsBytes(data.reversed.toList());
      expect(await update.verified(file), isFalse);
    });
    test('rejects untrusted redirects, truncation and changed bytes with no leftover files', () async {
      for (final response in [
        http.Response('', 302, headers: {'location': 'https://invalid.example/file'}),
        http.Response('', 302, headers: {'location': 'http://release-assets.githubusercontent.com/file'}),
        http.Response.bytes([0], 200),
        http.Response.bytes(data.reversed.toList(), 200),
      ]) {
        final client = MockClient((_) async => response);
        await expectLater(update.download(client, (_) {}, temporary: dir), throwsFormatException);
        expect(dir.listSync(), isEmpty);
      }
    });
  });

  group('Android release and mirror fallback', () {
    const apkName = 'localsendup-1.0.3-android-arm64.apk';
    const exeName = 'localsendup-1.0.3-windows-x64-setup.exe';
    final apkData = utf8.encode('android apk payload');
    final exeData = utf8.encode('windows exe payload');
    final apkSha = sha256.convert(apkData).toString();
    final exeSha = sha256.convert(exeData).toString();
    final apkAsset = {
      'name': apkName,
      'size': apkData.length,
      'state': 'uploaded',
      'digest': 'sha256:$apkSha',
    };
    final exeAsset = {
      'name': exeName,
      'size': exeData.length,
      'state': 'uploaded',
      'digest': 'sha256:$exeSha',
    };

    test('extracts both Windows and Android assets from GitHub release', () {
      final rel = latestCompatibleRelease([
        {
          ...release('v1.0.3'),
          'assets': [exeAsset, apkAsset],
        },
      ], Version(1, 0, 2))!;
      expect(rel.update?.name, exeName);
      expect(rel.androidUpdate?.name, apkName);
      expect(rel.androidUpdate?.digest, apkSha);
      expect(rel.androidUpdate?.fallbackUri?.host, 'local.wole110.me');
    });

    test('rejects invalid Android asset metadata', () {
      for (final override in [
        {'name': 'localsendup-1.0.3-android-armv7.apk'},
        {'digest': 'sha256:bad'},
        {'size': 0},
        {'state': 'starter'},
      ]) {
        final rel = latestCompatibleRelease([
          {
            ...release('v1.0.3'),
            'assets': [
              {...apkAsset, ...override},
            ],
          },
        ], Version(1, 0, 2))!;
        expect(rel.androidUpdate, isNull);
      }
    });

    test('checkMirrorRelease parses official mirror JSON and verifies fallback download', () async {
      final rel = (await checkMirrorRelease(
        Version(1, 0, 2),
        client: MockClient((req) async {
          expect(req.url.toString(), 'https://local.wole110.me/latest.json');
          return http.Response(
            jsonEncode({
              'tag': 'v1.0.3',
              'assets': [
                {'name': exeName, 'size': exeData.length, 'sha256': exeSha},
                {'name': apkName, 'size': apkData.length, 'sha256': apkSha},
              ],
            }),
            200,
          );
        }),
      ))!;
      expect(rel.version, Version(1, 0, 3));
      expect(rel.androidUpdate?.uri.host, 'local.wole110.me');
      expect(rel.androidUpdate?.fallbackUri?.host, 'github.com');

      final dir = await Directory.systemTemp.createTemp('lsu-mirror-');
      try {
        final client = MockClient((req) async {
          expect(req.url.host, 'local.wole110.me');
          expect(req.url.path, '/$apkName');
          return http.Response.bytes(apkData, 200);
        });
        final file = await rel.androidUpdate!.download(client, (_) {}, temporary: dir);
        expect(await rel.androidUpdate!.verified(file), isTrue);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
