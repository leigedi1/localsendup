import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/native/airhand.dart';

void main() {
  final fingerprint = 'A' * 64;
  final online = <String, Object>{'action': 'online', 'port': 53317, 'account': 7, 'name': 'PC', 'fingerprint': fingerprint};
  final peer = <String, Object>{'port': 44001, 'name': 'Phone', 'fingerprint': 'B' * 64, 'state': 'direct'};
  final reply = <String, Object>{
    'v': 1,
    'status': 'online',
    'account': 7,
    'username': 'User_1',
    'peers': [peer],
  };
  AirhandReply? decode(Object input) => decodeAirhandReply(utf8.encode(jsonEncode(input)), 123, fingerprint);

  test('Only known local commands with exact fields are sent', () {
    for (final action in ['login', 'register', 'status', 'disconnect', 'stop']) {
      expect(validAirhandRequest({'action': action}), isTrue);
      expect(validAirhandRequest({'action': action, 'extra': 'unused'}), isFalse);
    }
    expect(validAirhandRequest(online), isTrue);
    expect(validAirhandRequest({...online, 'url': 'other'}), isFalse);
    expect(validAirhandRequest({...online, 'name': 'user\nerror'}), isFalse);
    expect(validAirhandRequest({...online, 'account': 0}), isFalse);
    expect(validAirhandRequest({...online, 'port': 65536}), isFalse);
    expect(validAirhandRequest({'action': 'debug'}), isFalse);
  });
  test('Malformed frames never return raw messages or unsupported fields', () {
    for (final key in ['endpoint', 'token', 'debug', 'server', 'ip', 'url']) {
      expect(decode({...reply, key: 'ignored'}), isNull);
      expect(
        decode({
          ...reply,
          'peers': [
            {...peer, key: 'ignored'},
          ],
        }),
        isNull,
      );
    }
    expect(decodeAirhandReply([255], 123, fingerprint), isNull);
    expect(decodeAirhandReply(utf8.encode('not JSON'), 123, fingerprint), isNull);
    expect(decode({...reply, 'peers': List.filled(17, peer)}), isNull);
    expect(decode({...reply, 'username': 'error / extra text'}), isNull);
    expect(decode({...reply, 'account': 0}), isNull);
    expect(decode({...reply, 'status': 'login'}), isNull);
    final failed = decode({...reply, 'status': 'error'})!;
    expect(failed.status, 'error');
    expect(failed.peers, isEmpty);
    expect(decode({...reply, 'status': 'ready'}), isNull);
  });
  test('Parsed peers expose only a pinned local tunnel and matching process ID', () {
    final response = decode(reply)!;
    expect(response.pid, 123);
    expect(response.peers.single.device.ip, '127.0.0.1');
    expect(response.peers.single.device.https, isTrue);
    expect(response.peers.single.device.fingerprint, peer['fingerprint']);
    expect(
      decode({
        ...reply,
        'peers': [
          {...peer, 'name': 'PC\u202eevil'},
        ],
      })!.peers,
      isEmpty,
    );
    expect(
      decode({
        ...reply,
        'peers': [
          {...peer, 'state': 'failed'},
        ],
      })!.peers,
      isEmpty,
    );
    expect(decode({...reply, 'account': 0, 'status': 'login', 'username': '', 'peers': []})!.account, 0);
  });
}
