import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ads.dart';
import 'age.dart';

// معرّفات Google التجريبية (إعلانات اختبار بدون دخل)
const _testAndroid = 'ca-app-pub-3940256099942544/5224354917', _testIos = 'ca-app-pub-3940256099942544/1712485313';
// الحقيقية من client-ids.json، وتنستخدم بنسخة المتجر بس (--dart-define=REAL_ADS=true):
// تجربة الإعلانات الحقيقية بأنفسنا ممكن توقف حساب AdMob
const _real = bool.fromEnvironment('REAL_ADS');
const _android = String.fromEnvironment('ADMOB_ANDROID_REWARDED'), _ios = String.fromEnvironment('ADMOB_IOS_REWARDED');

AdsBackend? createAdsBackend() => !Platform.environment.containsKey('FLUTTER_TEST') && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) ? _AdMob() : null;

class _AdMob implements AdsBackend {
  RewardedAd? _ad;
  bool _ready = false;

  @override
  Future<bool> init(AgeGroup age) async {
    final minor = age != AgeGroup.adult;
    // الموافقة: تطلع رسالتها بس للي لازم (أوروبا مثلاً، وإذن التتبّع بالآيفون) حسب اللي مضبوط بـ AdMob
    final consent = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      // أقل من 18: ما تطلع رسالة موافقة ولا تخصيص (قانون أوروبا للقاصرين)
      ConsentRequestParameters(tagForUnderAgeOfConsent: minor),
      () async {
        await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
        if (!consent.isCompleted) consent.complete();
      },
      (_) {
        if (!consent.isCompleted) consent.complete();
      },
    );
    await consent.future.timeout(const Duration(minutes: 2), onTimeout: () {});
    if (!await ConsentInformation.instance.canRequestAds()) return false;
    if (!_ready) {
      // محتوى نظيف، والأطفال (أقل من 13) إعلانات آمنة للأطفال، والقاصرين بدون تخصيص
      await MobileAds.instance.updateRequestConfiguration(RequestConfiguration(
        maxAdContentRating: age == AgeGroup.child ? MaxAdContentRating.g : MaxAdContentRating.pg,
        ageRestrictedTreatment: switch (age) { AgeGroup.child => AgeRestrictedTreatment.child, AgeGroup.minor => AgeRestrictedTreatment.teen, _ => AgeRestrictedTreatment.unspecified },
      ));
      await MobileAds.instance.initialize();
      _ready = true;
    }
    return true;
  }

  @override
  Future<bool> load(AgeGroup age) {
    final done = Completer<bool>();
    RewardedAd.load(
      adUnitId: defaultTargetPlatform == TargetPlatform.iOS ? (_real && _ios.isNotEmpty ? _ios : _testIos) : (_real && _android.isNotEmpty ? _android : _testAndroid),
      request: AdRequest(nonPersonalizedAds: age != AgeGroup.adult),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _ad?.dispose();
          _ad = ad;
          if (!done.isCompleted) done.complete(true);
        },
        onAdFailedToLoad: (_) {
          if (!done.isCompleted) done.complete(false);
        },
      ),
    );
    return done.future.timeout(const Duration(minutes: 1), onTimeout: () => false);
  }

  @override
  Future<bool> show() {
    final ad = _ad;
    _ad = null;
    if (ad == null) return Future.value(false);
    final done = Completer<bool>();
    var earned = false;
    void end() {
      ad.dispose();
      if (!done.isCompleted) done.complete(earned);
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (_) => end(),
      onAdFailedToShowFullScreenContent: (_, _) => end(),
    );
    ad.show(onUserEarnedReward: (_, _) => earned = true);
    return done.future;
  }

  @override
  Future<bool> needsPrivacyButton() async => await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() == PrivacyOptionsRequirementStatus.required;

  @override
  Future<void> showPrivacyOptions() => ConsentForm.showPrivacyOptionsForm((_) {});
}
