import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:localsend_app/config/brand.dart';
import 'package:pub_semver/pub_semver.dart';

class ProjectRelease {
  final String tag;
  final Version version;
  final WindowsUpdate? update;
  ProjectRelease._(this.tag, this.version, this.update);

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
        if (best == null || version > best.version) best = ProjectRelease._(tag, version, WindowsUpdate._find(entry['assets'], tag, version));
      } on FormatException {
        continue;
      }
    }
  }
  return best;
}

// Only check for releases on user request.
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

class WindowsUpdate {
  final Uri uri;
  final int size;
  final String digest;
  final String name;
  WindowsUpdate._(this.uri, this.size, this.digest, this.name);

  static WindowsUpdate? _find(Object? assets, String tag, Version version) {
    if (assets is! List) return null;
    final name = 'localsendup-$version-windows-x64-setup.exe';
    for (final asset in assets) {
      if (asset case {'name': String file, 'size': int length, 'digest': String hash, 'state': 'uploaded'}) {
        if (file == name && length > 0 && length <= 256 * 1024 * 1024 && RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(hash)) {
          return WindowsUpdate._(Uri.https('github.com', '/$projectRepository/releases/download/$tag/$name'), length, hash.substring(7), name);
        }
      }
    }
    return null;
  }

  Future<bool> verified(File file) async => await file.length() == size && (await sha256.bind(file.openRead()).first).toString() == digest;

  // Construct the URL locally and restrict the one redirect to GitHub asset hosts.
  Future<File> download(http.Client client, void Function(double) progress, {Directory? temporary}) async {
    Future<http.StreamedResponse> get(Uri url) => client
        .send(
          http.Request('GET', url)
            ..followRedirects = false
            ..headers['User-Agent'] = appDisplayName,
        )
        .timeout(const Duration(seconds: 25));
    var response = await get(uri);
    if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
      final target = Uri.tryParse(response.headers['location'] ?? '');
      await response.stream.listen(null).cancel();
      if (target == null ||
          target.scheme != 'https' ||
          target.port != 443 ||
          target.userInfo.isNotEmpty ||
          !const {'release-assets.githubusercontent.com', 'objects.githubusercontent.com'}.contains(target.host)) {
        throw const FormatException('Unexpected download host');
      }
      response = await get(target);
    }
    if (response.statusCode != 200 || (response.contentLength != null && response.contentLength != size)) {
      await response.stream.listen(null).cancel();
      throw const FormatException('Invalid release response');
    }
    final dir = await (temporary ?? Directory.systemTemp).createTemp('localsendup-');
    final part = File.fromUri(dir.uri.resolve('update.part'));
    try {
      final output = await part.open(mode: FileMode.write);
      try {
        var bytes = 0;
        var last = -1;
        await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
          bytes += chunk.length;
          if (bytes > size) throw const FormatException('Oversized release');
          await output.writeFrom(chunk);
          final percent = bytes * 100 ~/ size;
          if (percent != last) {
            last = percent;
            progress(bytes / size);
          }
        }
      } finally {
        await output.close();
      }
      if (!await verified(part)) throw const FormatException('Release verification failed');
      return await part.rename(dir.uri.resolve(name).toFilePath());
    } catch (_) {
      if (await part.exists()) await part.delete();
      await dir.delete();
      rethrow;
    }
  }
}
