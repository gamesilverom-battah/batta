// النت مقطوع: أطوار الأونلاين بالقائمة تتظلل وما تنفتح، والتدريب يبقى:
// flutter test test/capture_offline_menu_test.dart -> build/preview_offline_*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/friends.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/progress.dart';
import 'package:kout/sounds.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends GameClient {}

void main() {
  setUpAll(() async {
    Sfx.muted = true;
    await (FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'))).load();
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    final icons = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  });

  testWidgets('offline: online modes are shaded and do not open, training still opens', (tester) async {
    addTearDown(tester.view.reset);
    addTearDown(() {
      Friends.instance.offline = false;
      Friends.instance.notifyListeners();
    });
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => Wallet.instance.load());
    await tester.runAsync(() => Progress.instance.load());
    for (final (size, name) in const [(Size(390, 844), 'portrait'), (Size(844, 390), 'landscape')]) {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      Friends.instance.offline = false;
      final c = _Client()..name = 'مهند';
      await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(key: ValueKey(name), client: c)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('ما فيه نت'), findsNothing);
      // ينقطع النت
      Friends.instance.offline = true;
      Friends.instance.notifyListeners();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('ما فيه نت'), findsNWidgets(3));
      await tester.runAsync(() async {
        final img = await tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot'))).toImage(pixelRatio: 2);
        File('build/preview_offline_$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
      // الضغط على 6 لاعبين: ما ينفتح، ورسالة
      await tester.tap(find.text('6 لاعبين'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('يحتاج إنترنت'), findsOneWidget);
      expect(find.text('مع إشارة ميدان'), findsNothing);
      // يرجع النت: يرجع الكرت طبيعي
      Friends.instance.offline = false;
      Friends.instance.notifyListeners();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('ما فيه نت'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    }
  });
}
