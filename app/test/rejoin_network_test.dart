// «ترجع للدور؟» والنت مقطوع: سيرفر حقيقي صغير داخل الاختبار، ينفتح وينقفل
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kout/net.dart';
import 'package:kout/progress.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Server {
  final HttpServer http;
  final got = <Map>[];
  final sockets = <WebSocket>[];
  _Server(this.http, {required bool answer}) {
    http.listen((r) async {
      final ws = await WebSocketTransformer.upgrade(r);
      sockets.add(ws);
      ws.listen((raw) {
        final m = jsonDecode(raw as String) as Map;
        got.add(m);
        if (answer && m['t'] == 'rejoinCheck') ws.add(jsonEncode({'t': 'rejoinInfo', 'ok': true, 'code': '1234', 'scores': [0, 0], 'team': 0}));
        if (m['t'] == 'forfeit') ws.add(jsonEncode({'t': 'forfeited'}));
      });
    });
  }
  static Future<_Server> start(int port, {bool answer = true}) async => _Server(await HttpServer.bind('localhost', port), answer: answer);
  Future<void> stop() async {
    for (final s in sockets) {
      await s.close();
    }
    await http.close(force: true);
  }
}

Future<void> _until(bool Function() ok, {int seconds = 15}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timeout');
    await Future.delayed(const Duration(milliseconds: 50));
  }
}

Future<int> _freePort() async {
  final s = await ServerSocket.bind('localhost', 0);
  final p = s.port;
  await s.close();
  return p;
}

Future<GameClient> _client(int port) async {
  SharedPreferences.setMockInitialValues({
    'name': 'مهند',
    'activeGame': jsonEncode({'code': '1234', 'token': 't', 'search': true, 'stake': 160}),
    'stakeRoom': '1234',
    'stakeAmount': 160,
  });
  await Wallet.instance.load();
  await Progress.instance.load();
  final c = GameClient();
  await c.loadPrefs();
  c.serverUrl = 'ws://localhost:$port';
  return c;
}

void main() {
  test('opened with no network: asks as soon as the network is back', () async {
    final port = await _freePort();
    final c = await _client(port);
    c.checkRejoin();
    await Future.delayed(const Duration(seconds: 2));
    expect(c.rejoinOffer, isNull);
    final s = await _Server.start(port);
    await _until(() => c.rejoinOffer != null);
    c.leave();
    await s.stop();
  });

  test('dropped while asking: asks again', () async {
    final port = await _freePort();
    final silent = await _Server.start(port, answer: false);
    final c = await _client(port);
    c.checkRejoin();
    await _until(() => silent.got.any((m) => m['t'] == 'rejoinCheck'));
    await silent.stop();
    final s = await _Server.start(port);
    await _until(() => c.rejoinOffer != null);
    c.leave();
    await s.stop();
  });

  test('dropped while the prompt is open: going back and refusing both still reach the server', () async {
    for (final back in [true, false]) {
      final port = await _freePort();
      final first = await _Server.start(port);
      final c = await _client(port);
      c.checkRejoin();
      await _until(() => c.rejoinOffer != null);
      await first.stop();
      await _until(() => !c.connected);
      final s = await _Server.start(port);
      back ? c.acceptRejoin() : c.declineRejoin();
      await _until(() => s.got.any((m) => m['t'] == (back ? 'join' : 'forfeit')));
      if (!back) {
        await _until(() => !c.connected && !c.hasSavedGame);
      }
      c.leave();
      await s.stop();
    }
  });

  test('starting something new first asks about the unfinished game', () async {
    final port = await _freePort();
    final s = await _Server.start(port);
    final c = await _client(port);
    await c.search(6, 54);
    await _until(() => c.rejoinOffer != null);
    expect(s.got.any((m) => m['t'] == 'search'), isFalse);
    c.leave();
    await s.stop();
  });
}
