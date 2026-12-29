import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:localsend_app/config/brand.dart';
import 'package:pub_semver/pub_semver.dart';

class ProjectRelease {
  final String tag;
  final Version version;
  ProjectRelease._(this.tag, this.version);

  Uri get page => Uri.parse('$releasesUrl/tag/$tag');
}

// Accept standard tags and the project's legacy 0.0.1beta naming.
final _tag = RegExp(r'^v?(\d+\.\d+\.\d+)(?:(alpha|beta|rc)(\d*)|(-[0-9A-Za-z.-]+))?$');

ProjectRelease? latestCompatibleRelease(List<dynamic> entries, Version installed) {
  ProjectRelease? best;
  for (final entry in entries) {
    if (entry case {'tag_name': String tag, 'draft': false, 'prerelease': bool preview}) {
      if (tag.length > 100) continue;
      final match = _tag.firstMatch(tag);
      if (match == null) continue;
      final suffix = match[2] == null ? match[4] ?? '' : '-${match[2]}${match[3]!.isEmpty ? '' : '.${match[3]}'}';
      try {
        final version = Version.parse('${match[1]}$suffix');
        if (!installed.isPreRelease && (preview || version.isPreRelease)) continue;
        if (best == null || version > best.version) best = ProjectRelease._(tag, version);
      } on FormatException {
        continue;
      }
    }
  }
  return best;
}

// This request is initiated by the user. Never follow an asset URL supplied
// by the response or start an installer. The release page stays on GitHub.
Future<ProjectRelease?> checkReleases(Version installed, {http.Client? client}) async {
  final connection = client ?? http.Client();
  try {
    final uri = Uri.https('api.github.com', '/repos/$projectRepository/releases', {'per_page': '100'});
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll({'Accept': 'application/vnd.github+json', 'User-Agent': appDisplayName});
    final response = await connection.send(request).then(http.Response.fromStream).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) throw http.ClientException('GitHub HTTP ${response.statusCode}', uri);
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List) throw const FormatException('Invalid releases response');
    return latestCompatibleRelease(data, installed);
  } finally {
    if (client == null) connection.close();
  }
}
