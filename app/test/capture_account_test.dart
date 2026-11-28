// معاينة شاشات الحساب: flutter test test/capture_account_test.dart -> build/preview_acc_*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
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

Future<void> _shot(WidgetTester tester, String out) async {
  await tester.runAsync(() async {
    final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    final img = await ro.toImage(pixelRatio: 1.5);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(out).writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Sfx.muted = true;
    await (FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'))).load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });

  testWidgets('account screens', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => Wallet.instance.load());
    final a = Account.instance;
    addTearDown(tester.view.reset);
    for (final (size, name) in const [(Size(390, 844), 'portrait'), (Size(844, 390), 'landscape')]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final c = GameClient()..name = 'مهند';
      await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(key: ValueKey(name), client: c)));
      await _settle(tester);

      // ضيف وتسجيل الدخول مو مفعّل: ما يطلع شي
      a.state = AccountState.guest;
      await tester.tap(find.byIcon(Icons.settings));
      await _settle(tester);
      expect(find.text('تسجيل الخروج'), findsNothing);
      expect(find.textContaining('قريباً'), findsNothing);
      expect(find.textContaining('سجّل دخول'), findsNothing);
      // مفعّل بالسيرفر (آيفون: Apple)
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await a.onMessage({'t': 'hello', 'login': {'google': true, 'apple': true, 'test': true}});
      await _settle(tester);
      expect(find.text('الدخول بـ Apple'), findsOneWidget);
      expect(find.text('الدخول بـ Google'), findsNothing, reason: 'بدون معرّف ما يطلع زر ما يشتغل');
      await _shot(tester, 'build/preview_acc_guest_$name.png');
      debugDefaultTargetPlatformOverride = null;
      // مسجل دخول
      a
        ..state = AccountState.on
        ..providers = ['apple']
        ..saved = true;
      a.notifyListeners();
      await _settle(tester);
      expect(find.textContaining('محفوظ'), findsOneWidget);
      await _shot(tester, 'build/preview_acc_on_$name.png');
      // الحذف: الزر مقفول لين يكتب الكلمة
      await tester.ensureVisible(find.text('حذف الحساب'));
      await tester.tap(find.text('حذف الحساب'));
      await _settle(tester);
      FilledButton del() => tester.widget<FilledButton>(find.ancestor(of: find.text('احذف حسابي'), matching: find.byType(FilledButton)));
      expect(del().onPressed, isNull);
      await tester.enterText(find.byType(TextField).last, 'حذ');
      await tester.pump();
      expect(del().onPressed, isNull);
      await tester.enterText(find.byType(TextField).last, 'حذف');
      await tester.pump();
      expect(del().onPressed, isNotNull);
      await _settle(tester);
      await _shot(tester, 'build/preview_acc_delete_$name.png');
      await tester.tap(find.text('رجوع').last);
      await _settle(tester);
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);

      // أي تقدم تبي؟ ما يقدر يأكد قبل ما يختار
      a.conflict = {'rev': 3, 'save': {'ghawazi': 4200, 'owned': ['char:khalfan', 'bg:sand'], 'onlineStats': {'matches': 60, 'wins': 33, 'rounds': 700}}};
      a.notifyListeners();
      await _settle(tester);
      expect(find.text('أي تقدم تبي؟'), findsOneWidget);
      FilledButton pick() => tester.widget<FilledButton>(find.ancestor(of: find.text('اختر'), matching: find.byType(FilledButton)));
      expect(pick().onPressed, isNull);
      await tester.tap(find.text('تقدم الحساب'));
      await _settle(tester);
      expect(pick().onPressed, isNotNull);
      await _shot(tester, 'build/preview_acc_choice_$name.png');
      a.conflict = null;

      a.deleteAt = DateTime(2026, 12, 8).millisecondsSinceEpoch;
      a.notifyListeners();
      await _settle(tester);
      expect(find.text('رجّع حسابي'), findsOneWidget);
      await _shot(tester, 'build/preview_acc_undo_$name.png');
      a.deleteAt = null;

      a.state = AccountState.busy;
      a.notifyListeners();
      await _settle(tester);
      expect(find.text('حسابك مفتوح على جهاز ثاني'), findsOneWidget);
      await _shot(tester, 'build/preview_acc_busy_$name.png');
      a.state = AccountState.guest;
      await a.onMessage({'t': 'hello', 'login': {}});
      await _settle(tester);
      expect(find.text('حسابك مفتوح على جهاز ثاني'), findsNothing);
    }
  });
}
