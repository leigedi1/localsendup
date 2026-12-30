import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:localsend_app/config/brand.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/debug/debug_page.dart';
import 'package:localsend_app/provider/version_provider.dart';
import 'package:localsend_app/util/github_releases.dart';
import 'package:localsend_app/util/i18n.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart';
import 'package:localsend_app/util/native/exit_helper.dart';
import 'package:localsend_app/util/native/tray_helper.dart';
import 'package:localsend_app/widget/local_send_logo.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:url_launcher/url_launcher.dart';

part 'contributors.dart';

part 'packagers.dart';

part 'translators.dart';

final _translatorWithGithubRegex = RegExp(r'(.+) \(@([\w\-_]+)\)');

class _CreditsPage extends StatelessWidget {
  const _CreditsPage();

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: Text(t.up.license),
      ),
      body: ResponsiveListView(
        padding: const EdgeInsets.symmetric(horizontal: 15),
        children: [
          const SizedBox(height: 20),
          const Text('LocalSend', textAlign: TextAlign.center),
          Text(
            '© ${DateTime.now().year} Tien Nam Do',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              onPressed: () async {
                await launchUrl(Uri.parse('https://localsend.org'));
              },
              child: const Text('localsend.org'),
            ),
          ),
          const SizedBox(height: 10),

          const SizedBox(height: 20),
          Text(t.aboutPage.author, style: const TextStyle(fontWeight: FontWeight.bold)),
          Text.rich(
            _buildContributor(
              label: 'Tien Nam Do (@Tienisto)',
              primaryColor: primaryColor,
            ),
          ),
          const SizedBox(height: 20),
          Text(t.aboutPage.contributors, style: const TextStyle(fontWeight: FontWeight.bold)),
          ..._contributors.map((contributor) {
            return Text.rich(
              _buildContributor(
                label: contributor,
                primaryColor: primaryColor,
              ),
            );
          }),
          const SizedBox(height: 20),
          Text(t.aboutPage.packagers, style: const TextStyle(fontWeight: FontWeight.bold)),
          Table(
            columnWidths: const {
              0: IntrinsicColumnWidth(),
              1: FlexColumnWidth(),
            },
            children: [
              ..._packagers.entries.map(
                (e) => TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text(e.key),
                    ),
                    Text.rich(
                      TextSpan(
                        children: e.value.mapIndexed(
                          (index, translator) {
                            return _buildContributor(
                              label: translator,
                              primaryColor: primaryColor,
                              newLine: index != 0,
                            );
                          },
                        ).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(t.aboutPage.translators, style: const TextStyle(fontWeight: FontWeight.bold)),
          Table(
            columnWidths: const {
              0: IntrinsicColumnWidth(),
              1: FlexColumnWidth(),
            },
            children: [
              ..._translators.entries.map(
                (e) => TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text(e.key.getLocaleName()),
                    ),
                    Text.rich(
                      TextSpan(
                        children: e.value.mapIndexed(
                          (index, translator) {
                            return _buildContributor(
                              label: translator,
                              primaryColor: primaryColor,
                              newLine: index != 0,
                            );
                          },
                        ).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton(
                onPressed: () async {
                  await launchUrl(Uri.parse('https://localsend.org'));
                },
                child: const Text('Homepage'),
              ),
              TextButton(
                onPressed: () async {
                  await launchUrl(Uri.parse('https://github.com/localsend/localsend'), mode: LaunchMode.externalApplication);
                },
                child: const Text('Source Code (Github)'),
              ),
              TextButton(
                onPressed: () async {
                  await launchUrl(Uri.parse('https://codeberg.org/localsend/localsend'), mode: LaunchMode.externalApplication);
                },
                child: const Text('Source Code (Codeberg)'),
              ),
              TextButton(
                onPressed: () async {
                  await launchUrl(Uri.parse('https://www.apache.org/licenses/LICENSE-2.0'));
                },
                child: const Text('Apache License 2.0'),
              ),
              TextButton(
                onPressed: () async {
                  await context.push(() => const LicensePage());
                },
                child: const Text('License Notices'),
              ),
              TextButton(
                onPressed: () async {
                  await context.push(() => const DebugPage());
                },
                child: const Text('Debugging'),
              ),
            ],
          ),
          const SizedBox(height: 50),
        ],
      ),
    );
  }
}

/// Displays the contributor name and links to their github profile.
InlineSpan _buildContributor({required String label, required Color primaryColor, bool newLine = false}) {
  final newLineStr = newLine ? '\n' : '';

  if (label.startsWith('@')) {
    // Only github name
    return TextSpan(
      text: '$newLineStr$label',
      style: TextStyle(color: primaryColor),
      recognizer: TapGestureRecognizer()
        ..onTap = () async {
          await launchUrl(Uri.parse('https://github.com/${label.substring(1)}'), mode: LaunchMode.externalApplication);
        },
    );
  }

  final match = _translatorWithGithubRegex.firstMatch(label);
  if (match != null) {
    // Full name and github name
    final fullName = match.group(1)!;
    final githubName = match.group(2)!;
    return TextSpan(
      children: [
        TextSpan(text: '$newLineStr$fullName'),
        const TextSpan(text: ' '),
        TextSpan(
          text: '@$githubName',
          style: TextStyle(color: primaryColor),
          recognizer: TapGestureRecognizer()
            ..onTap = () async {
              await launchUrl(Uri.parse('https://github.com/$githubName'), mode: LaunchMode.externalApplication);
            },
        ),
      ],
    );
  }

  // Only full name
  return TextSpan(text: '$newLineStr$label');
}

class AboutPage extends StatelessWidget {
  final bool embedded;
  const AboutPage({this.embedded = false});
  @override
  Widget build(BuildContext context) {
    final version = context.watch(versionProvider).maybeWhen(data: (v) => v, orElse: () => null);
    return Scaffold(
      appBar: AppBar(title: Text(t.aboutPage.title), automaticallyImplyLeading: !embedded),
      body: ResponsiveListView(
        padding: const EdgeInsets.all(24),
        children: [
          const LocalSendLogo(withText: true, size: 96),
          Center(child: Text(version?.combinedString ?? '')),
          const SizedBox(height: 26),
          Text(t.up.about),
          const SizedBox(height: 12),
          ListTile(
            leading: const Icon(Icons.code_rounded),
            title: Text(t.up.project),
            subtitle: const Text(projectRepository),
            trailing: const Icon(Icons.open_in_new_rounded),
            onTap: () async => launchUrl(Uri.parse(projectUrl), mode: LaunchMode.externalApplication),
          ),
          if (Platform.isIOS || Platform.isMacOS)
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(t.settingsTab.other.termsOfUse),
              onTap: () =>
                  launchUrl(Uri.parse('https://www.apple.com/legal/internet-services/itunes/dev/stdeula/'), mode: LaunchMode.externalApplication),
            ),
          if (version != null) _UpdateTile(version.releaseVersion),
          const Divider(height: 36),
          ListTile(
            leading: const Icon(Icons.policy_outlined),
            title: Text(t.settingsTab.other.privacyPolicy),
            onTap: () async => context.push(() => const PrivacyPage()),
          ),
          ListTile(
            leading: const Icon(Icons.code),
            title: Text(t.up.license),
            subtitle: const Text('LocalSend · Apache 2.0'),
            onTap: () async => context.push(() => const _CreditsPage()),
          ),
        ],
      ),
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t.settingsTab.other.privacyPolicy)),
    body: ResponsiveListView(
      padding: const EdgeInsets.all(24),
      children: [
        for (final section in [
          (t.up.privacyLocal, t.up.privacyDetails),
          (t.up.online, t.up.privacyAccount),
          (t.up.storageLocal, t.up.privacyDisk),
          (t.up.checkUpdates, t.up.privacyUpdates),
        ]) ...[
          Text(section.$1, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(section.$2, style: const TextStyle(height: 1.6)),
          const SizedBox(height: 24),
        ],
      ],
    ),
  );
}

class _UpdateTile extends StatefulWidget {
  final String version;
  const _UpdateTile(this.version);

  @override
  State<_UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<_UpdateTile> {
  bool _busy = false;

  Future<void> _check() async {
    if (_busy) return;
    setState(() => _busy = true);
    String message;
    ReleaseUpdate? update;
    var checkFailed = false;
    try {
      final installed = Version.parse(widget.version);
      ProjectRelease? release;
      try {
        release = await checkReleases(installed);
      } catch (_) {
        release = await checkMirrorRelease(installed);
      }
      if (release == null) {
        message = t.up.noRelease;
      } else if (release.version > installed) {
        message = '${t.up.newRelease} · ${release.tag}';
        update = Platform.isWindows
            ? release.update
            : Platform.isAndroid
            ? release.androidUpdate
            : null;
        if (update == null) message += '\n${t.up.missingAsset}';
      } else {
        message = t.up.currentVersion;
      }
    } catch (_) {
      checkFailed = true;
      message = t.up.checkFailed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _DownloadDialog(message, update, showDownloadSiteOnFail: checkFailed),
    );
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.system_update_alt_rounded),
    title: Text(_busy ? t.up.checking : t.up.checkUpdates),
    subtitle: const Text('GitHub Releases'),
    trailing: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right),
    onTap: _busy ? null : _check,
  );
}

class _DownloadDialog extends StatefulWidget {
  final String message;
  final ReleaseUpdate? update;
  final bool showDownloadSiteOnFail;
  const _DownloadDialog(this.message, this.update, {this.showDownloadSiteOnFail = false});
  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  http.Client? _client;
  File? _file;
  bool _failed = false;
  bool _installing = false;
  bool _launchedInstaller = false;
  bool _needsPermission = false;
  double _progress = 0;

  Future<void> _discard(File file) async {
    try {
      await file.delete();
      await file.parent.delete();
    } on FileSystemException {
      /* Windows may still be scanning the installer. */
    }
  }

  @override
  void dispose() {
    _client?.close();
    if (_file != null && !_installing && !_launchedInstaller) unawaited(_discard(_file!));
    super.dispose();
  }

  Future<void> _download() async {
    final update = widget.update!;
    var client = http.Client();
    setState(() {
      _client = client;
      _failed = false;
      _needsPermission = false;
      _launchedInstaller = false;
      _progress = 0;
    });
    try {
      Directory? tempDir;
      if (Platform.isAndroid) {
        final cachePath = await getUpdateCacheDirectoryAndroid();
        if (cachePath == null || cachePath.isEmpty) throw const FileSystemException('Update cache unavailable');
        tempDir = Directory(cachePath);
      }
      File file;
      try {
        file = await update.download(client, (value) {
          if (mounted) setState(() => _progress = value);
        }, temporary: tempDir);
      } catch (_) {
        if (!mounted || update.fallbackUri == null) rethrow;
        client.close();
        client = http.Client();
        setState(() {
          _client = client;
          _progress = 0;
        });
        file = await update.download(
          client,
          (value) {
            if (mounted) setState(() => _progress = value);
          },
          temporary: tempDir,
          useFallback: true,
        );
      }
      if (!mounted) {
        await _discard(file);
        return;
      }
      _file = file;
    } catch (_) {
      _failed = true;
    } finally {
      client.close();
      if (mounted) setState(() => _client = null);
    }
  }

  Future<void> _install() async {
    final file = _file!;
    setState(() {
      _installing = true;
      _needsPermission = false;
    });
    try {
      if (!await widget.update!.verified(file)) throw const FormatException();
      if (!mounted) return;
      if (Platform.isAndroid) {
        final status = await installApkAndroid(file.path);
        if (!mounted) return;
        if (status == 'permission_required') {
          setState(() {
            _installing = false;
            _needsPermission = true;
          });
          return;
        }
        if (status == 'launched') {
          setState(() {
            _installing = false;
            _launchedInstaller = true;
          });
          return;
        }
        throw const FormatException('Unexpected installer status');
      }
      await Process.start(
        file.path,
        const ['/CLOSEAPPLICATIONS'],
        workingDirectory: file.parent.path,
        mode: ProcessStartMode.detached,
      );
      if (mounted) Navigator.pop(context);
      if (Platform.isWindows) {
        await destroyTray();
        await exitApp();
      }
    } catch (_) {
      await _discard(file);
      if (mounted) {
        setState(() {
          _installing = false;
          _file = null;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final downloading = _client != null;
    final platformLabel = Platform.isAndroid ? 'Android ARM64' : 'Windows x64';
    final showSiteButton = (_failed || (widget.update == null && widget.showDownloadSiteOnFail)) && !downloading;
    return PopScope(
      canPop: !_installing,
      child: AlertDialog(
        title: Text(t.up.checkUpdates),
        scrollable: true,
        content: SizedBox(
          width: 350,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.message),
              if (widget.update case final update?) ...[
                const SizedBox(height: 12),
                Text('${(update.size / 1048576).toStringAsFixed(1)} MB  ·  $platformLabel'),
                if (downloading) ...[const SizedBox(height: 12), LinearProgressIndicator(value: _progress), Text('${(_progress * 100).floor()}%')],
                if (_file != null) Text(t.up.updateReady),
                if (_needsPermission) ...[
                  const SizedBox(height: 8),
                  Text(t.up.installPermission, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                ],
                if (_failed) Text(t.up.downloadError, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
        actions: [
          if (showSiteButton)
            TextButton(
              onPressed: () => launchUrl(Uri.parse(downloadSiteUrl), mode: LaunchMode.externalApplication),
              child: Text(t.up.openDownloadPage),
            ),
          TextButton(onPressed: _installing ? null : () => Navigator.pop(context), child: Text(downloading ? t.general.cancel : t.general.close)),
          if (widget.update != null && !downloading)
            FilledButton(
              onPressed: _installing
                  ? null
                  : _file == null
                  ? _download
                  : _install,
              child: Text(_file == null ? t.up.getUpdate : t.up.installUpdate),
            ),
        ],
      ),
    );
  }
}
