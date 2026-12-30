import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/network/online_session.dart';

void main() {
  test('sanitizeOnlineAlias trims, removes control chars, and caps at 64 runes', () {
    expect(sanitizeOnlineAlias('  \n\t\r  '), 'Android');
    expect(sanitizeOnlineAlias('Tablet\u0000\u0007 Name'), 'Tablet Name');
    final longName = '设备' * 40;
    expect(sanitizeOnlineAlias(longName).runes.length, 64);
    expect(sanitizeOnlineAlias('My PC'), 'My PC');
  });
}
