// «شاهد إعلان»: شبكة إعلانات وهمية. الصور: build/preview_ads_*.png
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kout/ads.dart';
import 'package:kout/age.dart';
import 'package:kout/main.dart';
import 'package:kout/net.dart';
import 'package:kout/sounds.dart';
import 'package:kout/wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fake implements AdsBackend {
  bool allowed = true, fill = true, earn = true, button = false, crash = false;
  int inits = 0, loads = 0, shows = 0, options = 0;
  Completer<void>? hold;
  AgeGroup? age;
  @override
  Future<bool> init(AgeGroup a) async {
    inits++;
    age = a;
    if (crash) throw Exception('no plugin');
    return allowed;
  }

  @override
  Future<bool> load(AgeGroup a) async {
    loads++;
    if (crash) throw Exception('x');
    return fill;
  }

  @override
  Future<bool> show() async {
    shows++;
    if (hold != null) await hold!.future;
    return earn;
  }

  @override
  Future<bool> needsPrivacyButton() async => button;
  @override
  Future<void> showPrivacyOptions() async => options++;
}

final _ads = Ads.instance;

Future<void> _fresh({int? year = 1990}) async {
  SharedPreferences.setMockInitialValues({'name': 'مهند', 'birthYear': ?year});
  await Wallet.instance.load();
  await Age.instance.load();
}

void main() {
  tearDown(() => _ads.debugReset(null));

  test('no backend (web): nothing ever shows', () async {
    await _fresh();
    _ads.debugReset(null);
    await _ads.start();
    expect(_ads.visible, isFalse);
    expect(await _ads.show(), isFalse);
  });

  test('no ads before we know the age; each age gets its kind of ads', () async {
    await _fresh(year: null);
    final b = _Fake();
    _ads.debugReset(b);
    await _ads.start();
    expect(b.inits, 0);
    final y = DateTime.now().year;
    for (final (born, want) in [(y - 30, AgeGroup.adult), (y - 18, AgeGroup.minor), (y - 15, AgeGroup.minor), (y - 13, AgeGroup.child), (y - 9, AgeGroup.child)]) {
      await _fresh(year: born);
      _ads.debugReset(b);
      await _ads.start();
      expect(b.age, want, reason: 'مواليد $born');
    }
  });

  test('the birth year is asked once and never changes', () async {
    await _fresh(year: null);
    expect(Age.instance.known, isFalse);
    await Age.instance.set(2000);
    await Age.instance.set(1950);
    expect(Age.instance.year, 2000);
    expect(Age.years().first, DateTime.now().year - 5);
  });

  test('the box shows only when an ad is ready, and the reward only when it is finished', () async {
    await _fresh();
    final b = _Fake();
    _ads.debugReset(b);
    expect(_ads.visible, isFalse);
    await _ads.start();
    await _ads.start();
    expect(b.inits, 1);
    expect(_ads.visible, isTrue);
    b.earn = false; // قفله قبل ما يكمل
    expect(await _ads.show(), isFalse);
    expect(_ads.visible, isFalse, reason: 'لين يجهز اللي بعده');
    await _ads.load();
    b.earn = true;
    expect(await _ads.show(), isTrue);
    expect(await _ads.show(), isFalse, reason: 'ما فيه إعلان ثاني جاهز');
    expect(b.shows, 2);
  });

  test('tapping twice shows one ad', () async {
    await _fresh();
    final b = _Fake()..hold = Completer();
    _ads.debugReset(b);
    await _ads.start();
    final first = _ads.show(), second = _ads.show();
    expect(await second, isFalse);
    b.hold!.complete();
    expect(await first, isTrue);
    expect(b.shows, 1);
  });

  test('no ad, no consent or an error: hidden, and it tries again later', () async {
    for (final setup in [(_Fake b) => b.fill = false, (_Fake b) => b.allowed = false, (_Fake b) => b.crash = true]) {
      await _fresh();
      fakeAsync((async) {
        final b = _Fake();
        setup(b);
        _ads.debugReset(b);
        _ads.start();
        async.flushMicrotasks();
        expect(_ads.visible, isFalse);
        // يحاول بمهل تزيد، مو كل شوي
        async.elapse(const Duration(minutes: 10));
        expect(b.inits + b.loads, inInclusiveRange(4, 9));
        b
          ..fill = true
          ..allowed = true
          ..crash = false;
        async.elapse(const Duration(minutes: 11));
        expect(_ads.visible, isTrue);
        _ads.debugReset(null);
      });
    }
  });

  test('five a day, then the box shows the time left and no ad is loaded', () async {
    await _fresh();
    final b = _Fake(), t0 = DateTime.now();
    _ads.debugReset(b);
    await _ads.start();
    for (var i = 0; i < Wallet.adsPerDay; i++) {
      expect(await _ads.show(), isTrue);
      await Wallet.instance.claimAd(now: t0);
      await _ads.load();
    }
    expect(Wallet.instance.balance, Wallet.startBalance + Wallet.adsPerDay * Wallet.adReward);
    final loads = b.loads;
    await _ads.load();
    _ads.check();
    expect(b.loads, loads);
    expect(_ads.ready, isFalse);
    expect(_ads.visible, isTrue, reason: 'تطلع بالوقت الباقي');
  });

  test('an ad older than an hour is replaced', () async {
    await _fresh();
    final b = _Fake();
    _ads.debugReset(b);
    await _ads.start();
    _ads.check(now: DateTime.now().add(const Duration(minutes: 30)));
    expect(b.loads, 1);
    _ads.check(now: DateTime.now().add(const Duration(minutes: 56)));
    await Future.delayed(Duration.zero);
    expect(b.loads, 2);
    expect(_ads.ready, isTrue);
  });

  test('the ids file is complete and is the one Android reads', () {
    final ids = jsonDecode(File('client-ids.json').readAsStringSync()) as Map;
    for (final os in ['ANDROID', 'IOS']) {
      expect(ids['ADMOB_${os}_APP_ID'], matches(r'^ca-app-pub-\d{16}~\d{10}$'));
      expect(ids['ADMOB_${os}_REWARDED'], matches(r'^ca-app-pub-\d{16}/\d{10}$'));
    }
    // معرّفات الجهازين من نفس حساب app-ads.txt، وسكربت التجربة ما يعرض إعلانات حقيقية
    final pub = (ids['ADMOB_PUBLISHER_ID'] as String).replaceFirst('pub-', '');
    for (final os in ['ANDROID', 'IOS']) {
      expect(ids['ADMOB_${os}_APP_ID'], startsWith('ca-app-pub-$pub~'));
      expect(ids['ADMOB_${os}_REWARDED'], startsWith('ca-app-pub-$pub/'));
    }
    expect(ids['ADMOB_ANDROID_APP_ID'], isNot(ids['ADMOB_IOS_APP_ID']));
    expect(Wallet.adReward, 75); // نفس الجايزة المكتوبة بـ AdMob
    expect(File('../build-apk.ps1').readAsStringSync(), isNot(contains('REAL_ADS')));
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), contains(r'${admobAppId}'));
  });

  testWidgets('the menu: hidden, ready, and the reward lands', (tester) async {
    Sfx.muted = true;
    await tester.runAsync(() async {
      await _fresh();
      await (FontLoader('ElMessiri')..addFont(rootBundle.load('assets/fonts/ElMessiri-Bold.ttf'))).load();
      final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    });
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    _ads.debugReset(null);
    await tester.pumpWidget(RepaintBoundary(key: const ValueKey('shot'), child: KoutApp(client: GameClient()..name = 'مهند')));
    Future<void> settle(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String out) => tester.runAsync(() async {
          final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
          final png = await (await ro.toImage(pixelRatio: 1.5)).toByteData(format: ui.ImageByteFormat.png);
          File(out).writeAsBytesSync(png!.buffer.asUint8List());
        });

    await settle(6);
    expect(find.text('شاهد إعلان'), findsNothing);
    await shot('build/preview_ads_none.png');
    final b = _Fake()..button = true;
    _ads.debugReset(b);
    _ads.start();
    await settle(3);
    expect(find.text('شاهد إعلان'), findsOneWidget);
    await shot('build/preview_ads_ready.png');
    await tester.tap(find.text('شاهد إعلان'));
    await settle(40);
    expect(b.shows, 1);
    expect(Wallet.instance.balance, Wallet.startBalance + Wallet.adReward);
    // زر خيارات الإعلانات (وين ما يلزم)
    await tester.tap(find.byIcon(Icons.settings));
    await settle(6);
    await tester.tap(find.text('خيارات الإعلانات'));
    await settle(2);
    expect(b.options, 1);
    _ads.debugReset(null);
    await tester.pumpWidget(const SizedBox());
    await settle(30);
  });
}
