// التدريب بدون نت: السيرفر على منفذ ما فيه أحد
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/local_practice.dart';
import 'package:kout/net.dart';
import 'package:kout/progress.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _active = {'code': '1234', 'token': 't', 'search': true, 'stake': 160};

Future<GameClient> _client({bool pending = false}) async {
  SharedPreferences.setMockInitialValues({
    'name': 'مهند',
    'char': 'aslam',
    if (pending) ...{'activeGame': jsonEncode(_active), 'stakeRoom': '1234', 'stakeAmount': 160, 'ghawazi': 840},
  });
  await Wallet.instance.load();
  await Progress.instance.load();
  final c = GameClient();
  await c.loadPrefs();
  c.serverUrl = 'ws://localhost:1'; // ما فيه سيرفر
  return c;
}

Future<void> _until(bool Function() ok, {int seconds = 10}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timeout');
    await Future.delayed(const Duration(milliseconds: 30));
  }
}

void main() {
  for (final (mode, signals) in [(6, true), (4, false), (6, false), (4, true)]) {
    test('a whole practice match and a rematch: $mode players, signals $signals', () {
      fakeAsync((async) {
        Map? room, view;
        String? error;
        var messages = 0;
        final p = LocalPractice(
          mode: mode,
          signals: signals,
          code: 'x',
          name: 'مهند',
          char: 'aslam',
          send: (raw) {
            messages++;
            final m = jsonDecode(raw) as Map;
            if (m['t'] == 'room') room = m;
            if (m['t'] == 'state') view = m['view'] as Map;
            if (m['t'] == 'error') error = m['msg'] as String;
          },
        )..start();
        final seats = room!['seats'] as List;
        expect(seats.length, mode);
        expect(seats.where((s) => s['bot'] == true).length, mode - 1);
        expect({for (final s in seats) s['char']}.length, mode, reason: 'كل شخصية مرة وحدة');
        expect(seats[0]['char'], 'aslam');
        for (var match = 0; match < 2; match++) {
          var moves = 0;
          for (var i = 0; i < 30000 && view!['phase'] != 'matchEnd'; i++) {
            async.elapse(const Duration(milliseconds: 300));
            final v = view!;
            final bids = v['legalBids'] as List, cards = v['legalCards'] as List;
            if (bids.isNotEmpty) {
              p.handle({'t': 'bid', 'value': bids.first});
              moves++;
            } else if (v['phase'] == 'trump' && v['buyer'] == 0) {
              p.handle({'t': 'trump', 'suit': 'H'});
            } else if (v['bawanOffer'] == true) {
              p.handle({'t': 'bawan', 'accept': false});
            } else if (cards.isNotEmpty) {
              if (v['canSignal'] == true && moves.isEven) p.handle({'t': 'signal', 'suits': ['D']});
              p.handle({'t': 'play', 'card': cards.first});
              moves++;
            }
            expect(error, isNull);
          }
          expect(view!['phase'], 'matchEnd');
          expect(moves, greaterThan(5));
          if (match == 0) {
            p.handle({'t': 'rematch'});
            expect(view!['round'], 1);
          }
        }
        p.handle({'t': 'play', 'card': 'H-2'});
        expect(error, isNotNull, reason: 'حركة غير مسموحة');
        // بدون وقت: إذا دوري وما لعبت، ما يلعب عني أحد
        p.handle({'t': 'rematch'});
        async.elapse(const Duration(minutes: 10));
        final waiting = messages;
        async.elapse(const Duration(minutes: 10));
        expect(messages, waiting);
        p.dispose();
      });
    });
  }

  test('practice starts with no server, does not touch ghawazi, and ends on leaving', () async {
    final c = await _client();
    final before = Wallet.instance.balance;
    await c.practice(6);
    await _until(() => c.view != null);
    expect(c.connected, isTrue);
    expect(c.seats.length, 6);
    // ننتظر دورنا بالمزايدة ونزايد
    await _until(() => (c.view!['legalBids'] as List).isNotEmpty || c.view!['phase'] != 'bidding', seconds: 15);
    if ((c.view!['legalBids'] as List).isNotEmpty) {
      c.bid((c.view!['legalBids'] as List).first as Object);
      await _until(() => (c.view!['bids'] as List).any((b) => b['seat'] == 0) || c.view!['phase'] != 'bidding');
    }
    expect(c.error, isNull);
    c.leave();
    await Future.delayed(const Duration(seconds: 3));
    expect(c.room, isNull, reason: 'بعد الطلعة ما يكمل التدريب لحاله');
    expect(Wallet.instance.balance, before);
    expect(c.hasSavedGame, isFalse);
  });

  test('with an unfinished game and no network, practice works and the unfinished game is kept', () async {
    final c = await _client(pending: true);
    c.checkRejoin(); // القائمة تحاول وما فيه نت
    await c.practice(4);
    await _until(() => c.view != null);
    expect(c.room?['practice'], isTrue);
    await Future.delayed(const Duration(seconds: 4));
    expect(c.room?['practice'], isTrue, reason: 'محاولات الاتصال ما تقطع التدريب');
    c.leave();
    await Future.delayed(const Duration(milliseconds: 50));
    expect(c.hasSavedGame, isTrue);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('activeGame'), isNotNull);
    expect(p.getInt('stakeAmount'), 160, reason: 'رسوم الدور المعلّق ما تضيع');
  });
}
