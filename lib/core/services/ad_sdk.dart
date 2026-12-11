import 'dart:async';
import 'dart:io';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flash_dox/app/flavor.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Consent (UMP) and Mobile Ads SDK start-up shared by the Home banner, the
/// native ads in Recent and the rewarded video. Android only: other platforms
/// never request ads.
abstract final class AdSdk {
  static const _bannerUnit = String.fromEnvironment('ADMOB_BANNER_UNIT_ID');
  static const _rewardedUnit = String.fromEnvironment('ADMOB_REWARDED_UNIT_ID');
  static const _nativeUnit = String.fromEnvironment('ADMOB_NATIVE_UNIT_ID');
  // Google's sample units, used by the dev entry point.
  static const _testBanner = 'ca-app-pub-3940256099942544/9214589741';
  static const _testRewarded = 'ca-app-pub-3940256099942544/5224354917';
  static const _testNative = 'ca-app-pub-3940256099942544/2247696110';

  /// Settings shows "Ad privacy choices" while UMP requires it.
  static final ValueNotifier<bool> privacyRequired = ValueNotifier(false);

  /// Bumped when the user changes ad consent, so loaded ads are dropped.
  static final ValueNotifier<int> consentChanges = ValueNotifier(0);

  static String get bannerUnit =>
      FlavorConfig.isDev ? _testBanner : _bannerUnit;
  static String get rewardedUnit =>
      FlavorConfig.isDev ? _testRewarded : _rewardedUnit;
  static bool get bannerConfigured =>
      Platform.isAndroid && bannerUnit.isNotEmpty;
  static bool get rewardedConfigured =>
      Platform.isAndroid && rewardedUnit.isNotEmpty;
  static String get nativeUnit =>
      FlavorConfig.isDev ? _testNative : _nativeUnit;
  static bool get nativeConfigured =>
      Platform.isAndroid && nativeUnit.isNotEmpty;

  static Future<void>? _consent;
  static Future<InitializationStatus>? _sdk;

  /// Refreshes consent once per launch and shows a required form. Never throws.
  static Future<void> consent() {
    if (!bannerConfigured && !rewardedConfigured && !nativeConfigured) {
      return Future.value();
    }
    return _consent ??= _refreshConsent();
  }

  static Future<void> _refreshConsent() async {
    final result = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () {
        ConsentForm.loadAndShowConsentFormIfRequired((_) {
          if (!result.isCompleted) result.complete();
        }).catchError((Object _) {
          if (!result.isCompleted) result.complete();
        });
      },
      (_) {
        if (!result.isCompleted) result.complete();
      },
    );
    await result.future;
    await _grantWhereNotRequired();
    await _updatePrivacyEntry();
  }

  // The manifest denies Analytics' ad signals until consent is known. Where
  // UMP says no consent is needed (outside the EEA, UK and Switzerland) they
  // are granted, so ads and measurement are personalised. In those regions
  // the user's answer in the consent form sets them instead.
  static Future<void> _grantWhereNotRequired() async {
    try {
      if (await ConsentInformation.instance.getConsentStatus() != ConsentStatus.notRequired) return;
      await FirebaseAnalytics.instance.setConsent(
        adStorageConsentGranted: true,
        adUserDataConsentGranted: true,
        adPersonalizationSignalsConsentGranted: true,
      );
    } catch (_) {
      // Firebase may be unconfigured (local builds).
    }
  }

  static Future<void> _updatePrivacyEntry() async {
    try {
      privacyRequired.value =
          await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (_) {}
  }

  /// True once consent allows requests and the SDK is started.
  static Future<bool> ready() async {
    await consent();
    if (!await canRequestAds()) return false;
    try {
      await (_sdk ??= MobileAds.instance.initialize());
      return true;
    } catch (_) {
      _sdk = null;
      return false;
    }
  }

  static Future<bool> canRequestAds() async {
    try {
      return await ConsentInformation.instance.canRequestAds();
    } catch (_) {
      return false;
    }
  }

  static Future<void> privacyOptions() async {
    var failed = false;
    await ConsentForm.showPrivacyOptionsForm((error) => failed = error != null);
    consentChanges.value++;
    await _updatePrivacyEntry();
    if (failed) throw StateError('Privacy form unavailable');
  }
}
