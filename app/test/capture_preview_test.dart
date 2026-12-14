// صور معاينة لشاشة اللعب (طولي وعرضي) بالخط والأوراق الحقيقية. تشغيل يدوي:
// flutter test test/capture_preview_test.dart  -> build/preview_portrait.png و build/preview_landscape.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/cards.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/sounds.dart';
import 'package:kout/table.dart';
import 'package:kout/wallet.dart';

class _Client extends GameClient {}

Map<String, dynamic> _view() => {
      'seat': 0, 'players': 6, 'team': 0, 'phase': 'playing', 'round': 2, 'scores': [12, 26], 'khabis': 3, 'turn': 0,
      'hand': ['H-14', 'H-7', 'C-13', 'C-3', 'D-11', 'D-10', 'D-8', 'S-9', 'JB'],
      'handCounts': [9, 8, 8, 8, 9, 9], 'bids': [], 'currentBid': 6, 'buyer': 3, 'majbur': false, 'trump': 'D',
      'madmoon': false, 'bluePlayed': false, 'bawan': false,
      'trick': [{'seat': 1, 'card': 'C-14'}, {'seat': 2, 'card': 'C-9'}, {'seat': 3, 'card': 'D-13'}, {'seat': 4, 'card': 'C-10'}, {'seat': 5, 'card': 'C-2'}],
      'trickNo': 3, 'tricksWon': [1, 2], 'greyPlayed': true, 'lastTrick': null, 'lastRound': null, 'winner': null, 'winReason': null,
      'legalBids': [], 'legalCards': ['C-13', 'C-3'], 'blueLoses': false, 'canSignal': true, 'canSignalJoker': true, 'hasJoker': true,
      'bawanOffer': false, 'turnMsLeft': 8000,
      'history': [
        {'round': 1, 'type': 'made', 'team': 1, 'points': 7, 'buyer': 3, 'bid': 7, 'majbur': false, 'scores': [0, 7]},
        {'round': 2, 'type': 'failed', 'team': 0, 'points': 12, 'buyer': 1, 'bid': 6, 'majbur': false, 'scores': [12, 7]},
        {'round': 3, 'type': 'greyPenalty', 'team': 1, 'points': 19, 'offender': 0, 'scores': [12, 26]},
      ],
    };

// المزايدة: 4 طافوا وواحد زايد 7، والدور علي
Map<String, dynamic> _biddingView() => _view()
  ..['phase'] = 'bidding'
  ..['trick'] = []
  ..['trump'] = null
  ..['buyer'] = null
  ..['currentBid'] = 7
  ..['legalCards'] = []
  ..['legalBids'] = [8, 9, 'pass']
  ..['bids'] = [{'seat': 1, 'bid': 'pass'}, {'seat': 2, 'bid': 7}, {'seat': 3, 'bid': 'pass'}, {'seat': 4, 'bid': 'pass'}, {'seat': 5, 'bid': 'pass'}];

/// result: 'made' أو 'failed' يصوّر لحظة نهاية الجولة (الطاولة خضراء/حمراء)
Future<void> _capture(WidgetTester tester, Size size, String out, {String? result, bool bidding = false, bool signals = false, String? throwCard, ({bool won, int amount})? stake, bool noSignals = false, Map<String, dynamic>? patch, int? revealMs, String? framesDir, String? note, Map<String, dynamic>? vote}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  final c = _Client()
    ..connected = true
    ..room = {
      't': 'room', 'code': '1234', 'mode': 6, 'started': true, 'you': 0, 'isHost': true,
      'seats': [
        for (final (n, ch, lv) in [('مهند', 'musabbah', 3), ('خصيب', 'khusaib', 14), ('مرهون', 'marhoon', null), ('بو حمدان', 'buhamdan', 57), ('خلفان', 'khalfan', null), ('ود عمتيه', 'wadamtih', 72)])
          {'name': n, 'bot': lv == null, 'connected': n != 'خصيب', 'char': ch, 'level': lv},
      ],
    }
    ..view = ((bidding ? _biddingView() : _view())..['signals'] = !noSignals..addAll(patch ?? const {}));
  if (note != null) c.seatNote = (text: note, at: DateTime.now());
  // دور أونلاين: التصويت على دور ثاني بنهاية المباراة
  if (vote != null) c.room!..['online'] = true..['vote'] = vote;
  // اختيار الحكم: نبدأ والشاري يختار، وبعدها يوصل الحكم ونصوّر بعد revealMs
  if (revealMs != null) c.view = c.view!..['phase'] = 'trump'..['trump'] = null..['trick'] = []..['legalCards'] = [];
  if (signals) {
    const sent = [['H'], ['S', 'D'], ['C'], ['D', 'H', 'S'], ['J'], ['S']];
    for (var s = 0; s < 6; s++) {
      c.signals[s] = SuitSignal(s, sent[s]);
    }
  }
  await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(client: c)));
  await tester.pump(const Duration(milliseconds: 600));
  // الصور تنقرى من الملفات خارج الوقت الوهمي
  await tester.runAsync(() async {
    final ctx = tester.element(find.byType(KoutApp));
    for (final card in [..._view()['hand'] as List, 'C-14', 'C-9', 'D-13', 'C-10', 'C-2']) {
      await precacheImage(cardImage(card), ctx);
    }
    await precacheImage(cardImage('back'), ctx);
    await precacheImage(matImage, ctx);
  });
  await tester.pump(const Duration(milliseconds: 600));
  // لمستين على ورقة: تنرمى، ونصوّرها وهي طالعة من مكانها باليد
  if (throwCard != null) {
    // الجزء الظاهر من الورقة (يسارها): الوسط تغطيه الورقة اللي بعدها
    Offset visible() => tester.getTopLeft(find.byKey(ValueKey('hand-$throwCard'))) + const Offset(12, 40);
    await tester.tapAt(visible());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(visible());
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 60));
  }
  // نهاية مباراة بغوازي: لقطة والعملات طايرة بين الكومة و«غوازيك»
  if (stake != null) {
    Wallet.instance.balance = stake.won ? 1270 : 840;
    c.view = _view()
      ..['phase'] = 'matchEnd'
      ..['trick'] = []
      ..['legalCards'] = []
      ..['canSignal'] = false
      ..['winner'] = stake.won ? 0 : 1
      ..['winReason'] = 'score'
      ..['scores'] = stake.won ? [54, 31] : [31, 54]
      ..['lastRound'] = {'type': 'made', 'team': stake.won ? 0 : 1, 'points': 7, 'buyer': stake.won ? 0 : 1, 'bid': 7, 'majbur': false, 'tricksWon': [7, 2]};
    c.notifyListeners();
    await tester.pump(const Duration(milliseconds: 16));
    Wallet.instance.matchResult = stake;
    Wallet.instance.notifyListeners();
    for (var i = 0; i < 34; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  if (revealMs != null) {
    c.view = _view()..['trick'] = [];
    c.notifyListeners();
    await tester.pump(const Duration(milliseconds: 16));
    if (framesDir != null) {
      // كل 40ms لقطة لين يخلص (للفيديو)، ونبدأ من قبل الاختيار بشوي
      Directory(framesDir).createSync(recursive: true);
      for (var i = 0; i * 40 <= revealMs; i++) {
        await tester.runAsync(() async {
          final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
          final img = await ro.toImage(pixelRatio: 0.75);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$framesDir/${i.toString().padLeft(3, '0')}.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
        await tester.pump(const Duration(milliseconds: 40));
      }
    } else {
      await tester.pump(Duration(milliseconds: revealMs));
    }
  }
  if (result != null) {
    c.view = _view()
      ..['phase'] = 'roundEnd'
      ..['trick'] = []
      ..['legalCards'] = []
      ..['canSignal'] = false
      ..['lastRound'] = {'type': result, 'team': 1, 'points': 6, 'buyer': 3, 'bid': 6, 'majbur': false, 'tricksWon': [3, 6]};
    c.notifyListeners();
    // الأنميشن يبدأ بأول فريم، وبعدها نروح لوسط التأثير
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 700));
  }
  await tester.runAsync(() async {
    final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    final img = await ro.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(out).writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    Sfx.muted = true;
    final f = FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'));
    await f.load();
    // أيقونات Material من Flutter نفسه (بدونها تطلع مربعات بالصور)
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    final icons = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final m = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await m.load();
    }
  });

  testWidgets('portrait preview', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_portrait.png');
  });

  testWidgets('online match end: vote for another game', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_vote.png', stake: (won: true, amount: 272), vote: {'msLeft': 14000, 'yes': [3], 'no': []});
    await _capture(tester, const Size(390, 844), 'build/preview_vote_waiting.png', stake: (won: true, amount: 272), vote: {'msLeft': 9000, 'yes': [0, 3], 'no': []});
  });

  testWidgets('side buyer marks point at the table (portrait)', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_side_buyer_right.png', patch: {'buyer': 1});
    await _capture(tester, const Size(390, 844), 'build/preview_side_buyer_left.png', patch: {'buyer': 5});
  });

  testWidgets('no signals: bid window has 5, and forced 5', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_bid5.png', bidding: true, noSignals: true,
        patch: {'minBid': 5, 'currentBid': 0, 'bids': [for (var s = 1; s < 6; s++) {'seat': s, 'bid': 'pass'}], 'khabis': 0, 'buyer': null, 'legalBids': ['majbur', 5, 6, 7, 8, 9]});
    expect(find.text('5 مجبور'), findsOneWidget);
    expect(find.text('5'), findsWidgets);
  });

  testWidgets('landscape preview', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(844, 390), 'build/preview_landscape.png');
  });

  // فيديو أنميشن الحكم: build/reveal_frames_l و build/reveal_frames_p
  for (final (size, o) in const [(Size(844, 390), 'l'), (Size(390, 844), 'p')]) {
    testWidgets('trump reveal frames $o', (tester) async {
      addTearDown(tester.view.reset);
      await _capture(tester, size, 'build/preview_reveal_${o}_end.png', revealMs: 2200, framesDir: 'build/reveal_frames_$o');
    });
  }

  // اختيار الحكم: لقطات من الأنميشن (يطلع كبير بالوسط، وبعدها ينزل مكانه)
  for (final ms in [150, 700, 1250, 1500, 1900]) {
    for (final (size, o) in const [(Size(844, 390), 'l'), (Size(390, 844), 'p')]) {
      testWidgets('trump reveal $o $ms', (tester) async {
        addTearDown(tester.view.reset);
        await _capture(tester, size, 'build/preview_reveal_${o}_$ms.png', revealMs: ms);
      });
    }
  }

  testWidgets('my card leaves from the hand', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_throw_portrait.png', throwCard: 'C-3');
    await _capture(tester, const Size(844, 390), 'build/preview_throw_landscape.png', throwCard: 'C-3');
  });

  testWidgets('match end coins', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_stake_win.png', stake: (won: true, amount: 272));
    await _capture(tester, const Size(390, 844), 'build/preview_stake_lose.png', stake: (won: false, amount: 160));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  testWidgets('majbur and madmoon next to me', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_majbur_me.png', patch: {'buyer': 0, 'majbur': true});
    await _capture(tester, const Size(844, 390), 'build/preview_madmoon_me.png', patch: {'buyer': 0, 'madmoon': true});
  });

  testWidgets('a player dropped: note for the others', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_note_portrait.png', note: 'خصيب فصل، والبوت يلعب مكانه');
    await _capture(tester, const Size(844, 390), 'build/preview_note_landscape.png', note: 'فهد دخل مكان خصيب');
  });

  testWidgets('no signals game', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_nosignals_portrait.png', noSignals: true);
    await _capture(tester, const Size(844, 390), 'build/preview_nosignals_landscape.png', noSignals: true);
  });

  testWidgets('pass sign', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(844, 390), 'build/preview_pass_landscape.png', bidding: true);
    await _capture(tester, const Size(390, 844), 'build/preview_pass_portrait.png', bidding: true);
  });

  testWidgets('signals toward the table', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(844, 390), 'build/preview_signals_landscape.png', signals: true);
    await _capture(tester, const Size(390, 844), 'build/preview_signals_portrait.png', signals: true);
  });

  testWidgets('deal into the hand row', (tester) async {
    addTearDown(tester.view.reset);
    for (final (size, name) in const [(Size(844, 390), 'landscape'), (Size(390, 844), 'portrait')]) {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      final c = _Client()
        ..connected = true
        ..room = {
          't': 'room', 'code': '1234', 'mode': 6, 'started': true, 'you': 0, 'isHost': true,
          'seats': [
            for (final (n, ch) in [('مهند', 'musabbah'), ('خصيب', 'khusaib'), ('مرهون', 'marhoon'), ('بو حمدان', 'buhamdan'), ('خلفان التفق', 'khalfan'), ('ود عمتيه', 'wadamtih')])
              {'name': n, 'bot': n != 'مهند', 'connected': true, 'char': ch},
          ],
        }
        ..view = (_biddingView()..['bids'] = []..['legalBids'] = []..['round'] = 1);
      await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(client: c)));
      await tester.runAsync(() async {
        final ctx = tester.element(find.byType(KoutApp));
        await precacheImage(cardImage('back'), ctx);
        await precacheImage(matImage, ctx);
      });
      await tester.pump(const Duration(milliseconds: 16));
      var at = 0;
      for (final ms in const [1000, 1350, 1750]) {
        await tester.pump(Duration(milliseconds: ms - at));
        at = ms;
        await tester.runAsync(() async {
          final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
          final img = await ro.toImage(pixelRatio: 1);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('build/preview_deal_${name}_$ms.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('rounds report', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_rounds_table.png');
    await tester.tap(find.text('من')); // الضغط على النتيجة يفتح النشرة
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final img = await ro.toImage(pixelRatio: 1);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/preview_rounds_sheet.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('winning card gathers the trick', (tester) async {
    addTearDown(tester.view.reset);
    const size = Size(390, 844);
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    final trick = _view()['trick'] as List;
    final c = _Client()
      ..connected = true
      ..room = {
        't': 'room', 'code': '1234', 'mode': 6, 'started': true, 'you': 0, 'isHost': true,
        'seats': [
          for (final (n, ch) in [('مهند', 'musabbah'), ('خصيب', 'khusaib'), ('مرهون', 'marhoon'), ('بو حمدان', 'buhamdan'), ('خلفان التفق', 'khalfan'), ('فارس', 'fares')])
            {'name': n, 'bot': n != 'مهند', 'connected': true, 'char': ch},
        ],
      }
      ..view = _view();
    await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(client: c)));
    await tester.runAsync(() async {
      final ctx = tester.element(find.byType(KoutApp));
      for (final card in [..._view()['hand'] as List, 'C-14', 'C-9', 'D-13', 'C-10', 'C-2', 'S-5']) {
        await precacheImage(cardImage(card), ctx);
      }
      await precacheImage(cardImage('back'), ctx);
      await precacheImage(matImage, ctx);
    });
    await tester.pump(const Duration(milliseconds: 400));
    // أنا آخر واحد ألعب، ورقة بو حمدان (الحكم) تاخذ اللمّة
    c.view = _view()
      ..['trick'] = []
      ..['trickNo'] = 4
      ..['turn'] = 3
      ..['legalCards'] = []
      ..['lastTrick'] = {'cards': [...trick, {'seat': 0, 'card': 'S-5'}], 'winner': 3};
    c.notifyListeners();
    await tester.pump(const Duration(milliseconds: 16));
    var at = 0;
    for (final ms in const [420, 700, 880, 1100]) {
      await tester.pump(Duration(milliseconds: ms - at));
      at = ms;
      await tester.runAsync(() async {
        final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
        final img = await ro.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('build/preview_gather_$ms.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('win / lose table flash', (tester) async {
    addTearDown(tester.view.reset);
    await _capture(tester, const Size(390, 844), 'build/preview_win.png', result: 'made');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox()); // شاشة جديدة للصورة الثانية
    await _capture(tester, const Size(390, 844), 'build/preview_lose.png', result: 'failed');
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('table themes', (tester) async {
    addTearDown(tester.view.reset);
    for (final (t, b) in const [('blue', 'sand'), ('maroon', 'navy'), ('black', 'wood')]) {
      Wallet.instance
        ..table = t
        ..bg = b;
      await tester.pumpWidget(const SizedBox());
      await _capture(tester, const Size(844, 390), 'build/preview_theme_${t}_$b.png');
    }
    Wallet.instance
      ..table = 'grey'
      ..bg = 'mat';
    await tester.pump(const Duration(seconds: 3));
  });
}
