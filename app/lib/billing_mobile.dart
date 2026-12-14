import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'billing.dart';

/// أندرويد بس (الآيفون بعدين مع StoreKit)
BillingBackend? createBillingBackend() =>
    !Platform.environment.containsKey('FLUTTER_TEST') && defaultTargetPlatform == TargetPlatform.android ? _Play() : null;

class _Play implements BillingBackend {
  final _iap = InAppPurchase.instance;
  final Map<String, ProductDetails> _details = {};
  final _purchases = StreamController<StorePurchase>.broadcast();
  final _failed = StreamController<String>.broadcast();

  _Play() {
    _iap.purchaseStream.listen((list) async {
      for (final p in list) {
        switch (p.status) {
          case PurchaseStatus.purchased || PurchaseStatus.restored:
            _purchases.add(StorePurchase(p.productID, p.verificationData.serverVerificationData, p));
          case PurchaseStatus.pending:
            break; // الدفع معلّق (مثلاً كاش): يرجع purchased لما يكتمل
          case PurchaseStatus.error || PurchaseStatus.canceled:
            _failed.add(p.productID);
            if (p.pendingCompletePurchase) await _iap.completePurchase(p);
        }
      }
    }, onError: (_) {});
  }

  @override
  Stream<StorePurchase> get purchases => _purchases.stream;
  @override
  Stream<String> get failed => _failed.stream;

  @override
  Future<Map<String, String>> prices(Set<String> ids) async {
    if (!await _iap.isAvailable()) return {};
    final r = await _iap.queryProductDetails(ids);
    for (final d in r.productDetails) {
      _details[d.id] = d;
    }
    return {for (final d in r.productDetails) d.id: d.price};
  }

  @override
  Future<bool> buy(String product, {required bool consumable}) async {
    final d = _details[product];
    if (d == null) return false;
    final param = PurchaseParam(productDetails: d);
    // الاستهلاكي ما ينصرف على طول: ينتظر السيرفر يتأكد أول (finish)
    return consumable ? _iap.buyConsumable(purchaseParam: param, autoConsume: false) : _iap.buyNonConsumable(purchaseParam: param);
  }

  @override
  Future<void> restore() => _iap.restorePurchases();

  @override
  Future<void> finish(StorePurchase p, {required bool consumable}) async {
    final raw = p.raw as PurchaseDetails;
    if (consumable) {
      await _iap.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>().consumePurchase(raw);
    }
    if (raw.pendingCompletePurchase) await _iap.completePurchase(raw);
  }
}
