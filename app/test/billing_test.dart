// الشراء بالدولار: متجر Google Play وهمي، والسيرفر يتأكد قبل ما ياخذ اللاعب الغرض. الصورة: build/preview_store_billing.png
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/billing.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/sounds.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fake implements BillingBackend {
  final _p = StreamController<StorePurchase>.broadcast(), _f = StreamController<String>.broadcast();
  final bought = <String>[], finished = <String>[];
  bool cancel = false;
  int n = 0;
  @override
  Future<Map<String, String>> prices(Set<String> ids) async => {for (final id in ids) id: id.startsWith('name') ? 'OMR 0.390' : 'OMR 0.190'};
  @override
  Stream<StorePurchase> get purchases => _p.stream;
  @override
  Stream<String> get failed => _f.stream;
  @override
  Future<bool> buy(String product, {required bool consumable}) async {
    bought.add(product);
    scheduleMicrotask(() => cancel ? _f.add(product) : _p.add(StorePurchase(product, 'token-${n++}', product)));
    return true;
  }

  @override
  Future<void> restore() async {}
  @override
  Future<void> finish(StorePurchase p, {required bool consumable}) async => finished.add(p.product);
}

class _Client extends GameClient {}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _Fake fake;
  setUp(() async {
    Sfx.muted = true;
    SharedPreferences.setMockInitialValues({});
    await Wallet.instance.load();
    Billing.instance.reset();
    fake = _Fake();
    Billing.instance.backend = fake;
    await Billing.instance.start();
  });

  test('a colour is only given after the server confirms it', () async {
    final b = Billing.instance, w = Wallet.instance;
    expect(b.available, true);
    expect(b.price('table_black'), 'OMR 0.190');
    await b.buy('table_black');
    await _settle();
    expect(w.owns('table', 'black'), false); // ينتظر السيرفر
    expect(b.busy, contains('table_black'));
    await b.onServer({'t': 'purchased', 'product': 'table_black', 'token': 'token-0', 'ok': true, 'grant': 'table:black'});
    expect(w.owns('table', 'black'), true);
    expect(w.table, 'black');
    expect(fake.finished, ['table_black']);
    expect(b.busy, isEmpty);
  });

  test('a refused purchase gives nothing and tells the player', () async {
    final b = Billing.instance;
    await b.buy('bg_wood');
    await _settle();
    await b.onServer({'t': 'purchased', 'token': 'token-0', 'ok': false, 'error': 'invalid'});
    expect(Wallet.instance.owns('bg', 'wood'), false);
    expect(fake.finished, isEmpty);
    expect(b.message, 'ما قدرنا نتأكد من الشراء');
  });

  test('server could not reach Google: the purchase waits and is not finished', () async {
    final b = Billing.instance;
    await b.buy('bg_navy');
    await _settle();
    await b.onServer({'t': 'purchased', 'token': 'token-0', 'ok': false, 'error': 'retry'});
    expect(fake.finished, isEmpty);
    expect(b.busy, contains('bg_navy'));
    await b.onServer({'t': 'purchased', 'token': 'token-0', 'ok': true});
    expect(Wallet.instance.owns('bg', 'navy'), true);
  });

  test('cancelled in the Play sheet: nothing happens', () async {
    fake.cancel = true;
    await Billing.instance.buy('table_blue');
    await _settle();
    expect(Billing.instance.busy, isEmpty);
    expect(Wallet.instance.owns('table', 'blue'), false);
  });

  test('a bought name change is used for the next change after the free ones', () async {
    final c = _Client()..name = 'مهند';
    c.nameChangesUsed = GameClient.freeNameChanges;
    expect(await c.changeName('سالم'), false);
    await Billing.instance.buy(nameChangeProduct);
    await _settle();
    await Billing.instance.onServer({'t': 'purchased', 'token': 'token-0', 'ok': true});
    expect(Wallet.instance.nameCredits, 1);
    expect(fake.finished, [nameChangeProduct]);
    expect(await c.changeName('سالم'), true);
    expect(c.name, 'سالم');
    expect(Wallet.instance.nameCredits, 0);
    expect(await c.changeName('خالد'), false);
  });

  testWidgets('store shows Google Play prices', (tester) async {
    final f = FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'));
    await tester.runAsync(() => f.load());
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    final icons = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await tester.runAsync(() => (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load());
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    Wallet.instance
      ..owned.add('table:blue')
      ..table = 'blue';
    Billing.instance.busy.add('bg_navy');
    await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(client: _Client()..name = 'مهند')));
    await tester.pump(const Duration(milliseconds: 400));
    final store = find.text('المتجر');
    await tester.ensureVisible(store);
    await tester.tap(store);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('OMR 0.190'), findsWidgets);
    await tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final img = await ro.toImage(pixelRatio: 1);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/preview_store_billing.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
