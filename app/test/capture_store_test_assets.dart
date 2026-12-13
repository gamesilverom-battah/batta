// صور المتجر (Google Play): flutter test test/capture_store_test_assets.dart -> build/store/
//   icon_512.png (الأيقونة)، feature_1024x500.png (صورة الغلاف)، screen_1..6.png (لقطات 1080×1920 بعنوان فوق)، screen_7..9_wide.png (بالعرض 1920×1080)
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/avatars.dart';
import 'package:kout/cards.dart';
import 'package:kout/leaderboard.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/progress.dart';
import 'package:kout/sounds.dart';
import 'package:kout/table.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends GameClient {}

const _out = 'build/store';
const _font = 'ElMessiri';

Map<String, dynamic> _view() => {
      'seat': 0, 'players': 6, 'team': 0, 'phase': 'playing', 'round': 2, 'scores': [24, 19], 'khabis': 3, 'turn': 0,
      'hand': ['H-14', 'H-7', 'C-13', 'C-3', 'D-11', 'D-10', 'D-8', 'S-9', 'JB'],
      'handCounts': [9, 8, 8, 8, 9, 9], 'bids': [], 'currentBid': 7, 'buyer': 0, 'majbur': false, 'trump': 'D',
      'madmoon': false, 'bluePlayed': false, 'bawan': false, 'signals': true,
      'trick': [{'seat': 1, 'card': 'C-14'}, {'seat': 2, 'card': 'C-9'}, {'seat': 3, 'card': 'D-13'}, {'seat': 4, 'card': 'C-10'}, {'seat': 5, 'card': 'C-2'}],
      'trickNo': 3, 'tricksWon': [2, 1], 'greyPlayed': true, 'lastTrick': null, 'lastRound': null, 'winner': null, 'winReason': null,
      'legalBids': [], 'legalCards': ['C-13', 'C-3'], 'blueLoses': false, 'canSignal': true, 'canSignalJoker': true, 'hasJoker': true,
      'bawanOffer': false, 'turnMsLeft': 8000, 'history': [],
    };

Map<String, dynamic> _room({bool started = true}) => {
      't': 'room', 'code': '4821', 'mode': 6, 'started': started, 'you': 0, 'isHost': true,
      'seats': [
        for (final (n, ch, lv) in [('مهند', 'musabbah', 23), ('خصيب', 'khusaib', 14), ('بخيت', 'bakheet', null), ('سالم', 'aslam', 57), ('ود عمتيه', 'wadamtih', null), ('حمود', 'bodhirs', 41)])
          {'name': n, 'bot': lv == null, 'connected': true, 'char': ch, 'level': lv},
      ],
    };

Future<ui.Image> _grab(WidgetTester tester, double ratio) async {
  late ui.Image img;
  await tester.runAsync(() async {
    final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    img = await ro.toImage(pixelRatio: ratio);
  });
  return img;
}

Future<void> _save(WidgetTester tester, ui.Image img, String name) async {
  await tester.runAsync(() async {
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _pump(WidgetTester tester, [int ms = 600]) async {
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// شاشة اللعبة بمقاس جوال (390×844، أو 844×390 بالعرض، بدقة 3)
Future<ui.Image> _phone(WidgetTester tester, Widget app, {Future<void> Function()? then, bool wide = false}) async {
  tester.view.physicalSize = (wide ? const Size(844, 390) : const Size(390, 844)) * 3;
  tester.view.devicePixelRatio = 3;
  await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: app));
  await _pump(tester);
  await tester.runAsync(() async {
    final ctx = tester.element(find.byKey(const ValueKey('shot')));
    for (final card in [..._view()['hand'] as List, 'C-14', 'C-9', 'D-13', 'C-10', 'C-2', 'back']) {
      await precacheImage(cardImage(card), ctx);
    }
    await precacheImage(matImage, ctx);
  });
  await _pump(tester);
  if (then != null) await then();
  return _grab(tester, 3);
}

/// اللقطة النهائية 1080×1920 (أو 1920×1080 بالعرض): عنوان فوق، والشاشة تحته بإطار جوال
Future<void> _frame(WidgetTester tester, ui.Image screen, String title, String name, {bool wide = false}) async {
  final w = wide ? 1920.0 : 1080.0, h = wide ? 1080.0 : 1920.0;
  // الجوال: بالطول عرضه 740، وبالعرض طوله 800
  final pw = wide ? 800 * 844 / 390 : 740.0, ph = wide ? 800.0 : 740 * 844 / 390;
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(RepaintBoundary(
    key: const ValueKey('shot'),
    child: Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: w,
        height: h,
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2B2D31), Color(0xFF15161A)]),
        ),
        child: Column(children: [
          SizedBox(height: wide ? 30 : 70),
          SizedBox(
            height: wide ? 150 : 190,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 60),
                child: Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontFamily: _font, fontSize: 74, height: 1.25, color: Color(0xFFFFE08A), fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          SizedBox(height: wide ? 20 : 40),
          Container(
            width: pw,
            height: ph,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(56),
              border: Border.all(color: const Color(0xFF0B0B0D), width: 14),
              boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 50, offset: Offset(0, 20))],
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(42), child: RawImage(image: screen, fit: BoxFit.cover)),
          ),
        ]),
      ),
    ),
  ));
  await tester.pump();
  await _save(tester, await _grab(tester, 1), name);
}

Future<ui.Image> _decode(WidgetTester tester, String file, {int? width}) async {
  late ui.Image img;
  await tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(File(file).readAsBytesSync(), targetWidth: width, targetHeight: width);
    img = (await codec.getNextFrame()).image;
  });
  return img;
}

void main() {
  setUpAll(() async {
    Sfx.muted = true;
    Directory(_out).createSync(recursive: true);
    await (FontLoader(_font)..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'))).load();
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    final icons = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });

  testWidgets('icon 512', (tester) async {
    addTearDown(tester.view.reset);
    final img = await _decode(tester, '../tools/logo-art/logo.png', width: 512);
    await _save(tester, img, 'icon_512.png');
  });

  testWidgets('feature graphic 1024x500', (tester) async {
    addTearDown(tester.view.reset);
    final logo = await _decode(tester, '../tools/logo-art/logo.png', width: 470);
    tester.view.physicalSize = const Size(1024, 500);
    tester.view.devicePixelRatio = 1;
    const chars = ['bakheet', 'wadamtih', 'musabbah', 'bodhirs', 'khusaib'];
    await tester.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          width: 1024,
          height: 500,
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE9EBEE), Color(0xFF9EA2A9), Color(0xFFC9CCD1)], stops: [0, 0.55, 1]),
          ),
          child: Row(children: [
            const SizedBox(width: 20),
            ClipRRect(borderRadius: BorderRadius.circular(0), child: RawImage(image: logo, width: 470, height: 470)),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('لعبة المشترى العماني',
                    style: TextStyle(fontFamily: _font, fontSize: 52, color: Color(0xFF1D1E22), fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                const Text('دور أونلاين مع الشباب',
                    style: TextStyle(fontFamily: _font, fontSize: 28, color: Color(0xFF34363C))),
                const SizedBox(height: 26),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final (i, ch) in chars.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: CharacterAvatar(charId: ch, size: 96, ring: i.isEven ? KoutColors.teamBlue : KoutColors.teamYellow, background: i.isEven ? KoutColors.teamBlue : KoutColors.teamYellow),
                    ),
                ]),
              ]),
            ),
            const SizedBox(width: 10),
          ]),
        ),
      ),
    ));
    await tester.pump();
    await _save(tester, await _grab(tester, 1), 'feature_1024x500.png');
  });

  testWidgets('phone screenshots', (tester) async {
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => Wallet.instance.load());
    await tester.runAsync(() => Progress.instance.load());

    // 1. اللعب
    var c = _Client()
      ..connected = true
      ..room = _room()
      ..view = _view();
    const sent = [['H'], ['S', 'D'], ['C'], ['D', 'H', 'S'], ['J'], ['S']];
    for (var s = 0; s < 6; s++) {
      c.signals[s] = SuitSignal(s, sent[s]);
    }
    await _frame(tester, await _phone(tester, KoutApp(key: const ValueKey('1'), client: c)), 'العب بتّه أونلاين مع أصحابك', 'screen_1.png');

    // 2. الباون: الطاولة ذهبية
    c = _Client()
      ..connected = true
      ..room = _room()
      ..view = (_view()
        ..['bawan'] = true
        ..['currentBid'] = 9
        ..['trick'] = [{'seat': 1, 'card': 'C-14'}, {'seat': 2, 'card': 'C-9'}]);
    await _frame(tester, await _phone(tester, KoutApp(key: const ValueKey('2'), client: c)), 'باون! والطاولة تصير ذهبية', 'screen_2.png');

    // 3. القائمة الرئيسية
    Wallet.instance.giftReady = true;
    Leaderboard.instance.debugSet(LeaderPeriod.day, const [
      LeaderEntry('حمد', 'aslam', 333),
      LeaderEntry('ناصر', 'wadamtih', 252),
      LeaderEntry('مهند', 'musabbah', 216, me: true),
      LeaderEntry('بخيت', 'bakheet', 198),
      LeaderEntry('خالد', 'khusaib', 171),
    ]);
    c = _Client()..name = 'مهند';
    await _frame(tester, await _phone(tester, KoutApp(key: const ValueKey('3'), client: c)), 'هدية كل يوم، وتحديات، ومتصدرين', 'screen_3.png');

    // 4. صفحة الأونلاين
    c = _Client()..name = 'مهند';
    await _frame(
        tester,
        await _phone(tester, KoutApp(key: const ValueKey('4'), client: c), then: () async {
          await tester.tap(find.text('6 لاعبين'));
          await _pump(tester);
        }),
        '4 أو 6 لاعبين، مع إشارة أو بدون',
        'screen_4.png');

    // 5. اختيار الشخصية
    c = _Client()
      ..connected = true
      ..room = (_room(started: false)
        ..['seats'] = [
          {'name': 'مهند', 'bot': false, 'connected': true, 'char': 'bakheet'},
          {'name': 'سالم', 'bot': false, 'connected': true, 'char': 'aslam'},
          {'name': 'خصيب', 'bot': true, 'connected': true, 'char': 'khusaib'},
          null, null, null,
        ]);
    await _frame(
        tester,
        await _phone(tester, KoutApp(key: const ValueKey('5'), client: c), then: () async {
          await tester.tap(find.textContaining('(أنت)'));
          await _pump(tester, 1000);
        }),
        'اختار شخصيتك، وكل واحد بصوته',
        'screen_5.png');

    // 6. المتصدرين
    Leaderboard.instance.debugSet(LeaderPeriod.week, const [
      LeaderEntry('حمد', 'aslam', 2400),
      LeaderEntry('ناصر', 'wadamtih', 2210),
      LeaderEntry('بخيت', 'bakheet', 2020),
      LeaderEntry('مهند', 'musabbah', 1830, me: true),
      LeaderEntry('خالد', 'khusaib', 1640),
      LeaderEntry('عبدالله', 'bodhirs', 1450),
      LeaderEntry('فهد', 'fares', 1260),
      LeaderEntry('سيف', 'medhat', 1070),
      LeaderEntry('هلال', 'sulaiman', 880),
    ]);
    c = _Client()..name = 'مهند';
    await _frame(
        tester,
        await _phone(tester, KoutApp(key: const ValueKey('6'), client: c), then: () async {
          await tester.tap(find.text('متصدرين اليوم').first);
          await _pump(tester);
          await tester.tap(find.text('الأسبوع'));
          await _pump(tester);
        }),
        'تصدّر لاعبين اليوم والأسبوع',
        'screen_6.png');

    // 7-9. بالعرض: اللعب، والباون، والقائمة
    c = _Client()
      ..connected = true
      ..room = _room()
      ..view = _view();
    for (var s = 0; s < 6; s++) {
      c.signals[s] = SuitSignal(s, sent[s]);
    }
    await _frame(tester, await _phone(tester, KoutApp(key: const ValueKey('7'), client: c), wide: true), 'العب بتّه أونلاين مع أصحابك', 'screen_7_wide.png', wide: true);
    c = _Client()
      ..connected = true
      ..room = _room()
      ..view = (_view()
        ..['bawan'] = true
        ..['currentBid'] = 9
        ..['trick'] = [{'seat': 1, 'card': 'C-14'}, {'seat': 2, 'card': 'C-9'}]);
    await _frame(tester, await _phone(tester, KoutApp(key: const ValueKey('8'), client: c), wide: true), 'باون! والطاولة تصير ذهبية', 'screen_8_wide.png', wide: true);
    c = _Client()..name = 'مهند';
    await _frame(tester, await _phone(tester, KoutApp(key: const ValueKey('9'), client: c), wide: true), 'هدية كل يوم، وتحديات، ومتصدرين', 'screen_9_wide.png', wide: true);

    Leaderboard.instance.debugSet(LeaderPeriod.day, const []);
    Leaderboard.instance.debugSet(LeaderPeriod.week, const []);
  });
}
