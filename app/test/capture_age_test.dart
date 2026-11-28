// سنة الميلاد: flutter test test/capture_age_test.dart -> build/preview_age_*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/account.dart';
import 'package:kout/age.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/sounds.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _shot(WidgetTester tester, String out) => tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final png = await (await ro.toImage(pixelRatio: 1.5)).toByteData(format: ui.ImageByteFormat.png);
      File(out).writeAsBytesSync(png!.buffer.asUint8List());
    });

void main() {
  setUpAll(() async {
    Sfx.muted = true;
    TestWidgetsFlutterBinding.ensureInitialized();
    await (FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'))).load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });
  tearDown(() => Age.instance.year = 1990);

  Future<void> settle(WidgetTester tester, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('first time: name and birth year, both needed', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => Age.instance.load());
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final c = GameClient();
    await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(client: c)));
    await settle(tester);
    expect(find.text('سنة ميلادك'), findsOneWidget);
    await _shot(tester, 'build/preview_age_first.png');
    await tester.enterText(find.byType(TextField), 'مهند');
    await tester.tap(find.text('يلا ندخل'));
    await settle(tester, 2);
    expect(c.name, isEmpty);
    await settle(tester);
    expect(find.text('اختر سنة ميلادك'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await settle(tester);
    await tester.tap(find.text('${DateTime.now().year - 7}').last);
    await settle(tester);
    await tester.tap(find.text('يلا ندخل'));
    await settle(tester);
    expect(c.name, 'مهند');
    expect(Age.instance.group(), AgeGroup.child);
    expect(Age.instance.year, DateTime.now().year - 7);
    expect(find.text('سنة ميلادك'), findsNothing);
  });

  testWidgets('players from before are asked once on the menu; under 13 gets no sign-in', (tester) async {
    SharedPreferences.setMockInitialValues({'name': 'مهند'});
    await tester.runAsync(() => Age.instance.load());
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final c = GameClient()..name = 'مهند';
    await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(client: c)));
    await settle(tester);
    expect(find.text('سنة ميلادك'), findsWidgets);
    await _shot(tester, 'build/preview_age_menu.png');
    FilledButton ok() => tester.widget<FilledButton>(find.ancestor(of: find.text('تمام'), matching: find.byType(FilledButton)));
    expect(ok().onPressed, isNull);
    final y = '${DateTime.now().year - 8}'; // رابع سنة بالقائمة (ظاهرة بدون سحب)
    await tester.tap(find.text(y));
    await settle(tester);
    expect(ok().onPressed, isNotNull);
    await _shot(tester, 'build/preview_age_menu_picked.png');
    await tester.tap(find.text('تمام'));
    await settle(tester);
    expect(find.text('سنة ميلادك'), findsNothing);
    expect(Age.instance.child, isTrue);
    // تسجيل الدخول مفعّل بالسيرفر، بس هو أقل من 13
    await Account.instance.onMessage({'t': 'hello', 'login': {'test': true}});
    await tester.tap(find.byIcon(Icons.settings));
    await settle(tester);
    expect(find.textContaining('سجّل دخول'), findsNothing);
    await Account.instance.signIn('test');
    expect(Account.instance.working, isFalse);
    await Account.instance.onMessage({'t': 'hello', 'login': {}});
  });
}
