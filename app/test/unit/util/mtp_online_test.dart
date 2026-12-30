import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/native/airhand.dart';
import 'package:localsend_app/util/native/mtp.dart';
import 'package:path/path.dart' as p;

void main() {
  test('MTP worker reaches native lookup without sending a UI timer to the isolate', () async {
    final timer = Timer.periodic(const Duration(seconds: 4), (_) {});
    addTearDown(timer.cancel);
    final batch = MtpBatch();
    const file = (device: 'mock', object: 'folder', path: 'test.png', name: 'test.png', upload: true, size: 10);
    // flutter_tester has no runner exports. Reaching the missing symbol proves the
    // real worker started, instead of failing to serialize the UI callback.
    await expectLater(batch.copy([file], (_, _) => timer.cancel()), throwsA(predicate((e) => e.toString().contains('LsuMtpBatch'))));
    expect(timer.isActive, isTrue);
  });
  test('MTP names cannot escape the destination or use device names', () {
    expect(safeMtpName('..'), 'file');
    expect(safeMtpName('AUX.txt'), '_AUX.txt');
    expect(safeMtpName('data:more'), 'data_more');
    expect(safeMtpName('文件.mp4. '), '文件.mp4');
    expect(safeMtpName(r'..\..\folder/a.jpg'), isNot(contains(RegExp(r'[/\\]'))));
    expect(uniqueMtpName('TEST.png', {'test.png', 'test (1).png'}), 'TEST (2).png');
  });
  test('MTP reserves distinct paths for existing, partial and queued files', () async {
    final dir = await Directory.systemTemp.createTemp('lsu-test-');
    addTearDown(() => dir.delete(recursive: true));
    await File(p.join(dir.path, 'a.txt')).writeAsString('first');
    await File(p.join(dir.path, 'a (1).txt.lsu-part')).create();
    final used = <String>{};
    expect(await downloadTarget(dir.path, 'a.txt', used), p.join(dir.path, 'a (2).txt'));
    expect(await downloadTarget(dir.path, 'a.txt', used), p.join(dir.path, 'a (3).txt'));
  });
  test('Online devices use pinned loopback tunnels and reject stale and malformed peers', () {
    final self = 'A' * 64;
    final peer = {'fingerprint': 'B' * 64, 'name': 'PC', 'state': 'direct', 'port': 45000, 'ip': '10.0.0.101'};
    final data = {
      'v': 1,
      'status': 'online',
      'peers': [
        peer,
        {...peer, 'fingerprint': self},
        {...peer, 'fingerprint': 'x'},
        {...peer, 'port': 99999},
        {...peer, 'state': 'pending'},
      ],
    };
    final item = OnlinePeer.parse(data, self).single;
    expect(item.ready, isTrue);
    expect(item.device.ip, '127.0.0.1');
    expect(item.device.https, isTrue);
    expect(item.device.fingerprint, 'B' * 64);
    expect(OnlinePeer.parse({...data, 'status': 'error'}, self), isEmpty);
    expect(OnlinePeer.parse({...data, 'v': 2}, self), isEmpty);
    expect(
      OnlinePeer.parse({
        ...data,
        'peers': [
          {...peer, 'state': 'failed', 'port': 0},
        ],
      }, self).single.ready,
      isFalse,
    );
  });
}
