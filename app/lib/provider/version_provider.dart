import 'package:package_info_plus/package_info_plus.dart';
import 'package:refena_flutter/refena_flutter.dart';

class VersionData {
  final String version;
  final String buildNumber;
  // The first Windows beta shipped with the numeric package version 0.0.1+1.
  bool get _initialBeta => version == '0.0.1' && buildNumber == '1';
  String get releaseVersion => _initialBeta ? '0.0.1-beta' : version;
  String get combinedString => _initialBeta ? '0.0.1beta' : '$version ($buildNumber)';

  VersionData({
    required this.version,
    required this.buildNumber,
  });
}

final versionProvider = FutureProvider((ref) async {
  final info = await PackageInfo.fromPlatform();
  return VersionData(
    version: info.version,
    buildNumber: info.buildNumber,
  );
}, debugLabel: 'VersionProvider');
