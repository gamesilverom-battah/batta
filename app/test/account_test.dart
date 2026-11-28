// الحساب من أوله لآخره على السيرفر الحقيقي (node، بدخول تجريبي). الجهاز الثاني اتصال مباشر
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kout/account.dart';
import 'package:kout/friends.dart';
import 'package:kout/net.dart';
import 'package:kout/progress.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

late Process _server;
late int _port;
late Directory _data;

Future<void> _startServer() async {
  _server = await Process.start('node', ['../server/src/server.js'], environment: {'PORT': '$_port', 'DATA_DIR': _data.path, 'TEST_LOGIN': '1', 'GOOGLE_CLIENT_IDS': '', 'PING_MS': '300'});
  _server.stderr.drain<void>();
  final up = Completer<void>();
  _server.stdout.transform(utf8.decoder).listen((s) {
    if (s.contains('listening') && !up.isCompleted) up.complete();
  });
  await up.future.timeout(const Duration(seconds: 15));
}

Future<void> _until(bool Function() ok, [String what = '']) async {
  final end = DateTime.now().add(const Duration(seconds: 20));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timeout $what');
    await Future.delayed(const Duration(milliseconds: 30));
  }
}

/// جهاز ثاني
class _Other {
  final WebSocket ws;
  final msgs = <Map>[];
  _Other(this.ws) {
    ws.listen((r) => msgs.add(jsonDecode(r as String) as Map));
  }
  static Future<_Other> connect() async => _Other(await WebSocket.connect('ws://localhost:$_port'));
  Future<Map> ask(Map m, String t) async {
    final n = msgs.length;
    ws.add(jsonEncode(m));
    await _until(() => msgs.skip(n).any((x) => x['t'] == t), t);
    return msgs.skip(n).firstWhere((x) => x['t'] == t);
  }
}

final _a = Account.instance;

void main() {
  setUpAll(() async {
    final s = await ServerSocket.bind('localhost', 0);
    _port = s.port;
    await s.close();
    _data = await Directory.systemTemp.createTemp('batta-acc');
    await _startServer();
  });
  tearDownAll(() async {
    _server.kill();
    await _server.exitCode;
    await _data.delete(recursive: true);
  });

  test('guest, sign in, save, conflict, one device, sign out, delete and undo', () async {
    SharedPreferences.setMockInitialValues({'name': 'مهند', 'ghawazi': 1500, 'stats': '{"matches":3}', 'onlineStats': '{"matches":3}', 'owned': <String>['bg:sand']});
    await Wallet.instance.load();
    await Progress.instance.load();
    await Friends.instance.load();
    final c = GameClient();
    await c.loadPrefs();
    c.serverUrl = 'ws://localhost:$_port';
    await _a.load(c);
    var user = 'ali';
    _a.debugCredential = (_) async => (idToken: user, authCode: null, redirectUri: null);
    // loadPrefs يرجع عنوان السيرفر الأصلي: نثبته على سيرفر الاختبار
    c.addListener(() => c.serverUrl = 'ws://localhost:$_port');
    c.startFriends();
    await _until(() => _a.canTest, 'hello');
    expect(_a.canGoogle || _a.canApple, isFalse);

    // ضيف سجل دخول بحساب جديد: تقدمه يصير تقدم الحساب
    await _a.signIn('test');
    await _until(() => _a.state == AccountState.on && _a.saved && !_a.working, 'first save');
    expect(Wallet.instance.balance, 1500);
    final myCode = Friends.instance.myCode;

    // كل تغيير ينحفظ لحاله
    var r = _a.rev;
    Wallet.instance.addGhawazi(200);
    await _until(() => _a.rev > r && _a.saved, 'saved');

    // جهاز ثاني ما يدخل وأنا مفتوح
    final other = await _Other.connect();
    expect((await other.ask({'t': 'login', 'provider': 'test', 'idToken': 'ali'}, 'account'))['error'], 'busy');

    // خروج: الجهاز يرجع ضيف جديد باسمه، والتقدم بالحساب
    await _a.signOut();
    await _until(() => !_a.signedIn, 'signed out');
    expect(Wallet.instance.balance, Wallet.startBalance);
    expect(Wallet.instance.owned, isEmpty);
    expect(c.name, 'مهند');
    expect(Friends.instance.myCode, isNot(myCode));

    // ضيف ما سوى شي ورجع دخل: ياخذ تقدمه بدون سؤال
    await _a.signIn('test');
    await _until(() => _a.state == AccountState.on && !_a.working, 'back');
    expect(_a.conflict, isNull);
    expect(Wallet.instance.balance, 1700);
    expect(Wallet.instance.owned, {'bg:sand'});
    expect(Friends.instance.myCode, myCode);
    expect(Progress.instance.value('matches'), 3);

    // ضيف لعب وبعدين دخل: يختار. «إلغاء» يخليه ضيف بتقدمه
    await _a.signOut();
    await _until(() => !_a.signedIn);
    Wallet.instance.addGhawazi(50);
    await Future.delayed(const Duration(milliseconds: 100));
    await _a.signIn('test');
    await _until(() => _a.conflict != null, 'conflict');
    expect((_a.conflict!['save'] as Map)['ghawazi'], 1700);
    await _a.cancelSignIn();
    await Future.delayed(const Duration(milliseconds: 300));
    expect(_a.signedIn, isFalse);
    expect(Wallet.instance.balance, 1050);
    // يختار الحساب
    await _a.signIn('test');
    await _until(() => _a.conflict != null);
    await _a.choose(account: true);
    expect(Wallet.instance.balance, 1700);
    await _a.signOut();
    await _until(() => !_a.signedIn);
    // يختار الجهاز: تقدم الحساب ينمسح
    Wallet.instance.addGhawazi(5);
    await Future.delayed(const Duration(milliseconds: 100));
    await _a.signIn('test');
    await _until(() => _a.conflict != null);
    await _a.choose(account: false);
    await _until(() => _a.saved && _a.state == AccountState.on, 'device chosen');
    expect(Wallet.instance.balance, 1005);

    // السيرفر طفى ورجع: يرجع لحسابه لحاله، واللي تغيّر بدون نت ينحفظ
    r = _a.rev;
    _server.kill();
    await _server.exitCode;
    await _until(() => _a.state == AccountState.waiting, 'down');
    Wallet.instance.addGhawazi(20);
    await Future.delayed(const Duration(milliseconds: 100));
    await _startServer();
    await _until(() => _a.state == AccountState.on, 'up again');
    await _until(() => _a.rev >= r && _a.saved, 'saved offline change'); // (السيرفر طاح فجأة، فممكن رجع حفظة ورا)
    await Future.delayed(const Duration(milliseconds: 1500));
    final file = File('${_data.path}/accounts.json').readAsStringSync();
    expect(file, contains('"ghawazi":1025'));
    expect(file, isNot(contains((await SharedPreferences.getInstance()).getString('accSession')!)));

    // غش: رصيد مستحيل ينقص لحده والجهاز ياخذ الصحيح
    Wallet.instance.addGhawazi(900000);
    await _until(() => Wallet.instance.balance < 10000, 'trimmed');
    expect(Wallet.instance.balance, lessThanOrEqualTo(1025 + 3100));
    await _until(() => _a.saved);
    final kept = Wallet.instance.balance;

    // حذف: الجهاز ينمسح كله، ويقدر يتراجع إذا دخل
    await _a.deleteAccount();
    await _until(() => !_a.signedIn, 'deleted');
    expect(c.name, '');
    expect(Wallet.instance.balance, Wallet.startBalance);
    expect(c.notice, contains('حسابك توقف'));
    c.clearNotice();
    await c.saveName('مهند');
    await _a.signIn('test');
    await _until(() => _a.deleteAt != null, 'pending delete');
    _a.undoDelete();
    await _until(() => _a.deleteAt == null && _a.state == AccountState.on, 'undone');
    if (_a.conflict != null) await _a.choose(account: true);
    await _until(() => Wallet.instance.balance == kept, 'progress back');

    // حساب ثاني ما يشوف تقدم الأول
    await _a.signOut();
    await _until(() => !_a.signedIn);
    user = 'omar';
    await _a.signIn('test');
    await _until(() => _a.state == AccountState.on && _a.saved && !_a.working);
    expect(Wallet.instance.balance, Wallet.startBalance);

    // الجلسة انتهت من السيرفر: يصير ضيف وتقدمه باقي بالجهاز
    r = _a.rev;
    Wallet.instance.addGhawazi(7);
    await _until(() => _a.rev > r && _a.saved);
    final p = await SharedPreferences.getInstance();
    await p.setString('accSession', 'wrong');
    await _a.load(c);
    _a.retry();
    await _until(() => !_a.signedIn, 'session ended');
    expect(Wallet.instance.balance, Wallet.startBalance + 7);
    await other.ws.close();
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a server that never heard of the player does not erase the device', () async {
    expect(Account.untouched({'stats': {}, 'onlineStats': {}, 'owned': [], 'ghawazi': 1000}), isTrue);
    expect(Account.untouched({'stats': {'matches': 1}, 'onlineStats': {}, 'owned': [], 'ghawazi': 1000}), isFalse);
    expect(Account.untouched({'stats': {}, 'onlineStats': {}, 'owned': ['bg:sand'], 'ghawazi': 700}), isFalse);
  });
}
