import 'dart:async';

import 'package:flutter/foundation.dart';

import 'billing_stub.dart' if (dart.library.io) 'billing_mobile.dart';
import 'friends.dart';
import 'wallet.dart';

/// منتجات Google Play (نفس الأسماء بـ Play Console و server/src/play.js) → الغرض بالمتجر
const billingProducts = {
  'table_blue': 'table:blue', 'table_maroon': 'table:maroon', 'table_black': 'table:black',
  'bg_sand': 'bg:sand', 'bg_navy': 'bg:navy', 'bg_wood': 'bg:wood',
  'name_change': 'name',
};
const nameChangeProduct = 'name_change';
String? productFor(String kind, String id) {
  for (final e in billingProducts.entries) {
    if (e.value == '$kind:$id') return e.key;
  }
  return null;
}

/// شراء وصل من المتجر وينتظر السيرفر يتأكد منه
class StorePurchase {
  final String product, token;
  final Object raw; // الشراء الأصلي (عشان نخلّصه بعدين)
  const StorePurchase(this.product, this.token, this.raw);
}

/// متجر الجوال (Google Play). الاختبارات تحط واحد وهمي، والموقع ما فيه
abstract class BillingBackend {
  /// الأسعار بعملة اللاعب (ما يرجع إلا المنتجات الموجودة بالمتجر). فاضي = المتجر مو شغّال
  Future<Map<String, String>> prices(Set<String> ids);
  Stream<StorePurchase> get purchases;
  Stream<String> get failed; // منتج انلغى شراه أو فشل
  Future<bool> buy(String product, {required bool consumable});
  Future<void> restore();
  /// بعد ما السيرفر تأكد: نخلّص الشراء (والاستهلاكي ينصرف عشان ينشرى مرة ثانية)
  Future<void> finish(StorePurchase p, {required bool consumable});
}

/// الشراء بالدولار: المتجر يبيع، والسيرفر يتأكد من Google، وبعدها بس ياخذ اللاعب الغرض
class Billing extends ChangeNotifier {
  Billing._();
  static final instance = Billing._();

  BillingBackend? backend = createBillingBackend();
  Map<String, String> prices = {};
  final Set<String> busy = {}; // منتجات قاعد يشتريها
  final Set<String> _asked = {}; // اشتراها الحين بنفسه (مو مشتريات قديمة ترجع): بس هذي تطلع لها رسالة لو فشلت
  final Map<String, StorePurchase> _waiting = {}; // token → ينتظر السيرفر
  String? message; // رسالة للاعب (تنقرى وتنمسح)
  bool _started = false;
  final List<StreamSubscription> _subs = [];
  Timer? _retry;

  bool get available => backend != null && prices.isNotEmpty;
  String? price(String product) => prices[product];

  Future<void> start() async {
    if (_started || backend == null) return;
    _started = true;
    _subs.add(backend!.purchases.listen(_onPurchase));
    _subs.add(backend!.failed.listen((p) {
      busy.remove(p);
      _asked.remove(p);
      notifyListeners();
    }));
    try {
      prices = await backend!.prices(billingProducts.keys.toSet());
    } catch (_) {
      prices = {};
    }
    notifyListeners();
    // مشتريات قديمة (جهاز جديد، أو السيرفر ما رد آخر مرة): ترجع من جديد وتنعرض على السيرفر
    try {
      await backend!.restore();
    } catch (_) {}
  }

  Future<void> buy(String product) async {
    if (!available || busy.contains(product)) return;
    busy.add(product);
    _asked.add(product);
    notifyListeners();
    final ok = await backend!.buy(product, consumable: product == nameChangeProduct).catchError((_) => false);
    if (!ok) {
      busy.remove(product);
      _asked.remove(product);
      notifyListeners();
    }
  }

  void _onPurchase(StorePurchase p) {
    _waiting[p.token] = p;
    busy.add(p.product);
    notifyListeners();
    _check(p);
  }

  void _check(StorePurchase p) => Friends.instance.send({'t': 'purchase', 'product': p.product, 'token': p.token});

  /// رد السيرفر على شراء
  Future<void> onServer(Map<String, dynamic> m) async {
    final p = _waiting[m['token']];
    if (p == null) return;
    if (m['ok'] == true) {
      _waiting.remove(p.token);
      busy.remove(p.product);
      _asked.remove(p.product);
      await Wallet.instance.grantPaid(billingProducts[p.product]!);
      await backend?.finish(p, consumable: p.product == nameChangeProduct);
    } else if (m['error'] == 'retry' || m['error'] == 'off') {
      // السيرفر ما قدر يسأل Google: نحاول بعد شوي (الشراء ما ينخلص لين يتأكد)
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 20), () => _waiting.values.forEach(_check));
      return;
    } else {
      _waiting.remove(p.token);
      busy.remove(p.product);
      if (_asked.remove(p.product)) message = m['error'] == 'pending' ? 'الدفع معلّق، يوصلك الغرض أول ما يكتمل' : 'ما قدرنا نتأكد من الشراء';
    }
    notifyListeners();
  }

  /// النت رجع: اللي ينتظرون يتأكدون من جديد
  void reconnected() => _waiting.values.forEach(_check);

  @visibleForTesting
  void reset() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _retry?.cancel();
    _started = false;
    prices = {};
    busy.clear();
    _asked.clear();
    _waiting.clear();
    message = null;
  }
}
