// فلتر الأسماء والبلاغ والحظر ورسوم الدخول: flutter test test/capture_moderation_test.dart -> build/preview_mod_*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/bad_names.dart';
import 'package:kout/friends.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/progress_pages.dart';
import 'package:kout/sounds.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// بدون سيرفر: نسجّل البلاغات بس
class _Client extends GameClient {
  final reports = <String>[];
  @override
  void report(int seat, String reason) => reports.add('$seat:$reason');
}

Future<void> _shot(WidgetTester tester, String out) async {
  await tester.runAsync(() async {
    final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    final img = await ro.toImage(pixelRatio: 1.5);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(out).writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Sfx.muted = true;
    await (FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'))).load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });

  test('bad names', () {
    for (final n in ['fuck', 'FuCk you', 'f u c k', 'fuuuck', 'sh1t', 'شرموطة', 'ق ح ب ة', 'كس']) {
      expect(badName(n), isTrue, reason: n);
    }
    for (final n in ['مهند', 'خصيب', 'كسار', 'العنود', 'زبيدة', 'Hassan', 'Cassie', 'نيكول', 'Crisis', 'يوسف 99']) {
      expect(badName(n), isFalse, reason: n);
    }
  });

  testWidgets('a bad name is refused and does not use a free change', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final c = _Client()..name = 'مهند';
    expect(await c.changeName('شرموط'), isFalse);
    expect(c.name, 'مهند');
    expect(c.nameChangesUsed, 0);
    expect(c.notice, isNotNull);
  });

  testWidgets('report and block from the player profile', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(tester.view.reset);
    addTearDown(() => Friends.instance.blocked.clear());
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final c = _Client()
      ..name = 'مهند'
      ..room = {
        't': 'room', 'code': '1234', 'mode': 6, 'started': true, 'you': 0,
        'seats': [
          {'name': 'مهند', 'bot': false, 'connected': true, 'char': 'musabbah'},
          {'name': 'فهد', 'bot': false, 'connected': true, 'char': 'khusaib', 'fc': 'BBBBBB', 'level': 14, 'profile': {'level': 14, 'matches': 40, 'wins': 22}},
        ],
      };
    await tester.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(
        theme: ThemeData.dark().copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'ElMessiri')),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Builder(builder: (ctx) => Scaffold(body: Center(child: TextButton(onPressed: () => showPlayerProfile(ctx, c, 1), child: const Text('open'))))),
        ),
      ),
    ));
    Future<void> open() async {
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await open();
    await _shot(tester, 'build/preview_mod_profile.png');
    await tester.tap(find.text('بلّغ'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _shot(tester, 'build/preview_mod_report.png');
    await tester.tap(find.text('اسم مسيء'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.reports, ['1:name']);

    await open();
    await tester.tap(find.text('احظر'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.seatName(1), 'لاعب محظور');
    expect(c.seatName(0), 'مهند');
    await open();
    expect(find.text('أضفه لأصدقائك'), findsNothing);
    await tester.tap(find.text('إلغاء الحظر'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.seatName(1), 'فهد');
  });

  testWidgets('entry fee page and settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => Wallet.instance.load());
    addTearDown(tester.view.reset);
    for (final (size, name) in const [(Size(390, 844), 'portrait'), (Size(844, 390), 'landscape')]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final c = _Client()..name = 'مهند';
      await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(key: ValueKey(name), client: c)));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byIcon(Icons.settings));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('سياسة الخصوصية'), findsOneWidget);
      await _shot(tester, 'build/preview_mod_settings_$name.png');
      await tester.tapAt(const Offset(5, 5));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('6 لاعبين'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('رسوم الدخول'), findsOneWidget);
      // كم لاعب: ... لين يرد السيرفر، وبعدها الرقم حسب الخيارات
      expect(find.text('...'), findsOneWidget);
      Friends.instance.counts = {'6-54-sig': 14, '6-54-nosig': 3};
      Friends.instance.notifyListeners();
      await tester.pump();
      expect(find.text('14 يلعبون الحين'), findsOneWidget);
      await _shot(tester, 'build/preview_mod_fee_$name.png');
      await tester.tap(find.text('بدون إشارة'));
      await tester.pump();
      expect(find.text('3 يلعبون الحين'), findsOneWidget);
      await tester.tap(find.text('دور على السريع'));
      await tester.pump();
      expect(find.text('0 يلعبون الحين'), findsOneWidget, reason: 'محد يلعب بهالخيارات');
      Friends.instance.counts = null;
    }
  });
}
