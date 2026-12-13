// البحث يفتح صفحته على طول بدون ما ينتظر السيرفر، والرجوع منها يرجع للقائمة
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/net.dart';
import 'package:kout/sounds.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('search shows the search screen before the server answers', () async {
    Sfx.muted = true;
    SharedPreferences.setMockInitialValues({});
    await Wallet.instance.load();
    final c = GameClient()
      ..serverUrl = 'ws://127.0.0.1:1'
      ..name = 'مهند';
    await c.search(4, 34);
    expect(c.searching, isTrue, reason: 'صفحة البحث على طول');
    expect(c.mode, 4);
    expect(c.seats.length, 4);
    expect(c.seats.first['name'], 'مهند');
    expect(c.started, isFalse);
    c.leave();
    expect(c.room, isNull);
    expect(c.searching, isFalse);
  });
}
