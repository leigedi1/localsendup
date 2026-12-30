import 'dart:convert';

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
}
