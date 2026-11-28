// «لازم تحدّث اللعبة»: flutter test test/capture_update_test.dart -> build/preview_update_*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/account.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/sounds.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('an old version cannot go online, and practice still works', (tester) async {
    Sfx.muted = true;
    SharedPreferences.setMockInitialValues({'name': 'مهند'});
    await tester.runAsync(() async {
      await (FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'))).load();
      await Wallet.instance.load();
    });
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final c = GameClient();
    await tester.runAsync(() async {
      await c.loadPrefs();
      c.serverUrl = 'ws://localhost:1';
      await Account.instance.load(c);
    });
    addTearDown(() => Account.instance.onMessage({'t': 'hello', 'login': {}}));
    await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(client: c)));
    Future<void> settle([int n = 8]) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    // السيرفر ما قال شي: يدخل عادي
    expect(c.needsUpdate(), isFalse);
    // السيرفر قال نسختي قديمة: ما تطلع رسالة بالقائمة لحالها
    await Account.instance.onMessage({'t': 'hello', 'login': {}, 'update': {'os': 'android', 'min': '9.0.0', 'url': 'https://play.example/x'}});
    await settle();
    expect(find.text('لازم تحدّث اللعبة'), findsNothing);
    final before = Wallet.instance.balance;
    for (final go in [() => c.search(6, 54), c.createRoom, () => c.joinRoom('1234')]) {
      await tester.runAsync(() async => go());
      await settle(2);
      expect(find.text('لازم تحدّث اللعبة'), findsOneWidget);
      expect(c.connecting, isFalse);
      await tester.tap(find.text('بعدين'));
      await settle(2);
      expect(find.text('لازم تحدّث اللعبة'), findsNothing);
    }
    expect(Wallet.instance.balance, before);
    // من زر البحث نفسه: بدون ما تطير العملات
    await tester.tap(find.text('6 لاعبين'));
    await settle();
    await tester.tap(find.text('ابحث'));
    await settle();
    expect(find.text('لازم تحدّث اللعبة'), findsOneWidget);
    await tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final png = await (await ro.toImage(pixelRatio: 1.5)).toByteData(format: ui.ImageByteFormat.png);
      File('build/preview_update.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await tester.tap(find.text('بعدين'));
    await settle(2);
    // التدريب مسموح
    await c.practice(6);
    await settle(2);
    expect(c.room?['practice'], isTrue);
    c.leave();
    await settle(2);
    // السيرفر خفّف الإجبار
    await Account.instance.onMessage({'t': 'hello', 'login': {}});
    expect(c.needsUpdate(), isFalse);
  });

  test('the version and device go with every online entry', () {
    expect(GameClient.versionInfo['v'], appVersion);
    expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(appVersion), isTrue);
  });
}
