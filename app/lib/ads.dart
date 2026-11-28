import 'dart:async';

import 'package:flutter/foundation.dart';

import 'ads_stub.dart' if (dart.library.io) 'ads_mobile.dart';
import 'age.dart';
import 'wallet.dart';

/// شبكة الإعلانات (AdMob بالتطبيق، وما فيه شي بالموقع). الاختبارات تحط وحدة وهمية
abstract class AdsBackend {
  /// يسأل عن الموافقة (إذا لازم) ويجهّز الشبكة حسب العمر. false = ما نقدر نطلب إعلانات
  Future<bool> init(AgeGroup age);

  /// يحمّل إعلان بجايزة. true = جاهز
  Future<bool> load(AgeGroup age);

  /// يعرض الإعلان الجاهز. true = شافه لين الجايزة
  Future<bool> show();

  /// لازم نعطي اللاعب زر يغيّر موافقته؟
  Future<bool> needsPrivacyButton();
  Future<void> showPrivacyOptions();
}

/// «شاهد إعلان»: الخانة تطلع بس لما يكون الإعلان جاهز (أو خلصت إعلانات اليوم فتطلع بالوقت الباقي)
class Ads extends ChangeNotifier {
  Ads._();
  static final instance = Ads._();

  AdsBackend? backend = createAdsBackend();
  bool active = false; // الشبكة شغّالة
  bool ready = false; // فيه إعلان محمّل
  bool privacyButton = false;
  bool _starting = false, _loading = false, _showing = false;
  DateTime? _loadedAt;
  int _fails = 0;
  Timer? _retry;

  static const maxAge = Duration(minutes: 55); // إعلان AdMob يخلص بعد ساعة

  bool get visible => active && (ready || Wallet.instance.adsLeft() <= 0);

  /// أول ما توصل القائمة (مرة وحدة، وإذا فشلت بدون نت تنعاد)
  Future<void> start() async {
    if (active || _starting || backend == null || !Age.instance.known) return; // نعرف عمره أول
    _starting = true;
    try {
      active = await backend!.init(Age.instance.group());
      if (active) privacyButton = await backend!.needsPrivacyButton();
    } catch (_) {
      active = false;
    }
    _starting = false;
    if (active) {
      notifyListeners();
      await load();
    } else {
      _later(start);
    }
  }

  // تزيد المدة مع كل فشل: 30 ثانية، دقيقة، ... لين 10 دقايق
  void _later(Future<void> Function() run) {
    _fails++;
    final s = (30 * (1 << (_fails - 1).clamp(0, 5))).clamp(30, 600);
    _retry?.cancel();
    _retry = Timer(Duration(seconds: s), run);
  }

  Future<void> load({DateTime? now}) async {
    if (!active || ready || _loading || _showing || Wallet.instance.adsLeft(now) <= 0) return;
    _loading = true;
    var ok = false;
    try {
      ok = await backend!.load(Age.instance.group());
    } catch (_) {}
    _loading = false;
    ready = ok;
    if (ok) {
      _fails = 0;
      _loadedAt = now ?? DateTime.now();
    } else {
      _later(load);
    }
    notifyListeners();
  }

  /// الخانة تسأل كل شوي: إعلان قديم يتبدّل، وإذا رجعت إعلانات اليوم نحمّل
  void check({DateTime? now}) {
    if (!active || _showing) return;
    final t = now ?? DateTime.now();
    if (ready && t.difference(_loadedAt!) > maxAge) {
      ready = false;
      notifyListeners();
    }
    if (!ready && !(_retry?.isActive ?? false)) load(now: now);
  }

  /// يعرض الإعلان، ويرجّع true إذا كمّله
  Future<bool> show() async {
    if (!ready || _showing) return false;
    _showing = true;
    var earned = false;
    try {
      earned = await backend!.show();
    } catch (_) {}
    _showing = false;
    ready = false;
    notifyListeners();
    // اللي بعده يتحمل بعد ما تنحسب الجايزة
    Timer(const Duration(seconds: 2), load);
    return earned;
  }

  Future<void> privacyOptions() async {
    try {
      await backend?.showPrivacyOptions();
    } catch (_) {}
  }

  @visibleForTesting
  void debugReset(AdsBackend? b) {
    _retry?.cancel();
    backend = b;
    active = ready = privacyButton = _starting = _loading = _showing = false;
    _fails = 0;
    _loadedAt = null;
    notifyListeners();
  }
}
