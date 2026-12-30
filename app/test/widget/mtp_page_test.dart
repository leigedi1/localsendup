import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/pages/mtp_page.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/util/mtp_locations.dart';
import 'package:localsend_app/util/native/mtp.dart';
import 'package:localsend_isolates/model/file_type.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Selection extends SelectedSendingFilesNotifier {
  @override
  List<CrossFile> init() => const [
    CrossFile(
      name: 'pubspec.yaml',
      fileType: FileType.text,
      size: 1,
      thumbnail: null,
      asset: null,
      path: 'pubspec.yaml',
      bytes: null,
      lastModified: null,
      lastAccessed: null,
    ),
  ];
}

class _Copy extends MtpBatch {
  final bool fail;
  _Copy(this.fail);
  @override
  Future<void> copy(List<MtpJob> jobs, void Function(int, int) report) async {
    expect(jobs.single.object, 'folder-2');
    report(0, 0);
    if (fail) throw const MtpError(-1);
    report(0, jobs.single.size);
    completed = 1;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const phone = (id: 'p1', name: 'Phone', kind: 3, size: 480);
  const storage = (id: 'storage-2', name: 'Internal', kind: 2, size: 0);
  const download = (id: 'folder-2', name: 'Download', kind: 1, size: 0);
  const file = (id: 'file', name: 'note.txt', kind: 0, size: 6);

  Future<void> mount(WidgetTester tester, MtpPage page) async {
    await tester.pumpWidget(RefenaScope(child: MaterialApp(home: page)));
    await tester.pumpAndSettle();
  }

  testWidgets('Restore by folder names using new object IDs, never a different phone with the same label', (tester) async {
    final locations = MtpLocations('P1');
    await locations.rememberPhone(['Internal', 'Download']);
    await locations.rememberPc('/tmp/received');
    expect(await MtpLocations('p1').pc(), '/tmp/received');
    expect(await MtpLocations('p2').pc(), isNull);
    final requests = <String>[];
    Future<List<MtpObject>> list(String device, String parent) async {
      requests.add(parent);
      return switch (parent) {
        '' => [storage],
        'storage-2' => [download],
        'folder-2' => [file],
        _ => throw StateError(parent),
      };
    }

    await mount(tester, MtpPage(device: phone, listObjects: list));
    expect(requests, ['', 'storage-2', 'folder-2']);
    expect(find.text(file.name), findsOneWidget);
    await tester.tap(find.byTooltip(t.up.back));
    await tester.pumpAndSettle();
    expect(find.text(file.name), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    requests.clear();
    await mount(tester, MtpPage(device: (id: 'p2', name: phone.name, kind: 3, size: 480), listObjects: list));
    expect(requests, ['']);
    expect(find.text(t.up.mtpPick), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Locked phone can be refreshed and missing directory never falls back to writable storage', (tester) async {
    await MtpLocations('p1').rememberPhone(['Internal', 'Download']);
    bool locked = true;
    await mount(
      tester,
      MtpPage(
        device: phone,
        listObjects: (_, parent) async => locked
            ? []
            : parent.isEmpty
            ? [storage]
            : [file],
      ),
    );
    locked = false;
    await tester.tap(find.byTooltip(t.usb.refresh));
    await tester.pumpAndSettle();
    expect(find.text(t.up.mtpMissing), findsOneWidget);
    expect(find.text(t.up.mtpPick), findsNothing);
    expect(find.text(storage.name), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Create a named folder, reject invalid names, delete empty folders only', (tester) async {
    final children = <MtpObject>[download];
    final operations = <String>[];
    await mount(
      tester,
      MtpPage(
        device: phone,
        listObjects: (_, parent) async => parent.isEmpty
            ? [storage]
            : parent == storage.id
            ? children
            : parent == download.id
            ? [file]
            : [],
        changeFolder: (device, parent, name, id) async {
          expect(device, phone.id);
          expect(parent, storage.id);
          operations.add(name);
          if (id == null) {
            children.add((id: 'added', name: name, kind: 1, size: 0));
          } else {
            children.removeWhere((it) => it.id == id);
          }
        },
      ),
    );
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.create_new_folder_outlined)).onPressed, isNull);
    await tester.tap(find.text(storage.name));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(t.up.mtpCreate));
    await tester.pumpAndSettle();
    for (final name in ['..', 'a/b', 'download', 'aux', 'new.', '文' * 86]) {
      await tester.enterText(find.byType(TextField), name);
      await tester.pump();
      expect(find.text(t.up.mtpInvalid), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, t.up.mtpCreate)).onPressed, isNull);
    }
    await tester.enterText(find.byType(TextField), '照片 2026');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, t.up.mtpCreate));
    await tester.pumpAndSettle();
    expect(find.text('照片 2026'), findsOneWidget);
    await tester.tap(find.byTooltip(t.up.mtpDelete).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, t.up.mtpDelete));
    await tester.pumpAndSettle();
    expect(find.text(t.up.mtpEmptyOnly), findsOneWidget);
    expect(operations, ['照片 2026']);
    await tester.tap(find.byTooltip(t.up.mtpDelete).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, t.up.mtpDelete));
    await tester.pumpAndSettle();
    expect(find.text('照片 2026'), findsNothing);
    expect(operations, ['照片 2026', '照片 2026']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Only a successful upload saves the selected phone destination, including on retry', (tester) async {
    bool fail = true;
    await tester.pumpWidget(
      RefenaScope(
        overrides: [selectedSendingFilesProvider.overrideWithNotifier((_) => _Selection())],
        child: MaterialApp(
          home: MtpPage(
            device: phone,
            newBatch: () => _Copy(fail),
            listObjects: (_, parent) async => parent.isEmpty
                ? [storage]
                : parent == storage.id
                ? [download]
                : [],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final name in [storage.name, download.name]) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }
    final send = tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
    await tester.runAsync(() async {
      send();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text(t.up.check), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(t.up.toPhone)));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text(t.up.retry), findsOneWidget);
    expect(await MtpLocations(phone.id).phone(), isEmpty);
    fail = false;
    await tester.tap(find.text(t.up.retry));
    await tester.pumpAndSettle();
    expect(find.textContaining(t.up.done), findsOneWidget);
    expect(await MtpLocations(phone.id).phone(), [storage.name, download.name]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A stalled WPD listing shows recovery instructions and can finish later', (tester) async {
    final pending = Completer<List<MtpObject>>();
    await tester.pumpWidget(
      RefenaScope(
        child: MaterialApp(
          home: MtpPage(device: phone, listObjects: (_, _) => pending.future),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 21));
    expect(find.text(t.up.mtpWaiting), findsOneWidget);
    pending.complete([storage]);
    await tester.pumpAndSettle();
    expect(find.text(t.up.mtpWaiting), findsNothing);
    expect(find.text(storage.name), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final locale in AppLocale.values) {
    testWidgets('MTP navigates phone and storage and clears selections in ${locale.name}', (tester) async {
      await tester.runAsync(() => LocaleSettings.setLocale(locale));
      await tester.binding.setSurfaceSize(const Size(380, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Future<List<MtpObject>> list(String device, String parent) async {
        return switch ((device, parent)) {
          ('', '') => [(id: 'p', name: 'Phone', kind: 3, size: 480)],
          ('p', '') => [(id: 's', name: 'Internal', kind: 2, size: 0)],
          ('p', 's') => [(id: 'd', name: 'DCIM', kind: 1, size: 0)],
          ('p', 'd') => [
            (id: '1', name: '一.png', kind: 0, size: 800),
            (id: '2', name: '二.png', kind: 0, size: 1000),
          ],
          _ => throw StateError('Unexpected MTP object'),
        };
      }

      await tester.pumpWidget(
        RefenaScope(
          child: MaterialApp(home: MtpPage(listObjects: list)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('USB 480 Mb/s'), findsOneWidget);
      expect(find.text(t.up.mtpPick), findsNothing);
      for (final item in ['Phone', 'Internal', 'DCIM', '一.png', '二.png']) {
        await tester.tap(find.text(item));
        await tester.pumpAndSettle();
      }
      expect(find.text(t.up.mtpPick), findsOneWidget);
      expect(find.text('${t.up.fromPhone} (2)'), findsOneWidget);
      await tester.tap(find.byTooltip(t.up.back));
      await tester.pumpAndSettle();
      expect(find.text('DCIM'), findsOneWidget);
      expect(find.textContaining(t.up.fromPhone), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
