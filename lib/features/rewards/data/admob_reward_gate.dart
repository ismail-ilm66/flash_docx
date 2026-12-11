import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/flavor.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/features/rewards/domain/reward_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:injectable/injectable.dart';

@LazySingleton(as: RewardGate)
class AdMobRewardGate implements RewardGate {
  static final ValueNotifier<bool> privacyRequired = ValueNotifier(false);
  static const _productionUnit = String.fromEnvironment(
    'ADMOB_REWARDED_UNIT_ID',
  );
  static const _testUnit = 'ca-app-pub-3940256099942544/5224354917';
  static bool get configured =>
      Platform.isAndroid && (FlavorConfig.isDev || _productionUnit.isNotEmpty);
  static bool get enabled =>
      configured && FirebaseServices.instance.highQualityAds;

  Future<void>? _consent;
  Future<InitializationStatus>? _sdk;
  Future<void>? _loading;
  RewardedAd? _ad;
  late DateTime _loadedAt;
  bool _showing = false;
  int _generation = 0;

  static Future<void> _updatePrivacyEntry() async {
    privacyRequired.value =
        await ConsentInformation.instance
            .getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
  }

  @override
  Future<void> privacyOptions() async {
    _generation++;
    _discard();
    var failed = false;
    await ConsentForm.showPrivacyOptionsForm((error) => failed = error != null);
    await _updatePrivacyEntry();
    if (failed) throw StateError('Privacy form unavailable');
  }

  @override
  Future<void> initialize() async {
    if (!configured) return;
    await (_consent ??= _refreshConsent());
  }

  Future<void> _refreshConsent() async {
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
    await _updatePrivacyEntry();
  }

  void _discard() {
    _ad?.dispose().ignore();
    _ad = null;
  }

  Future<void> _load() async {
    final generation = _generation;
    await initialize();
    if (!enabled || !await ConsentInformation.instance.canRequestAds()) return;
    await (_sdk ??= MobileAds.instance.initialize());
    if (!enabled ||
        generation != _generation ||
        !await ConsentInformation.instance.canRequestAds()) {
      return;
    }
    final loaded = Completer<void>();
    var expired = false;
    await RewardedAd.load(
      adUnitId: FlavorConfig.isDev ? _testUnit : _productionUnit,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          if (expired || !enabled || generation != _generation) {
            ad.dispose().ignore();
          } else {
            _ad = ad;
            _loadedAt = DateTime.now();
          }
          loaded.complete();
        },
        onAdFailedToLoad: (_) => loaded.complete(),
      ),
    );
    await loaded.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => expired = true,
    );
  }

  @override
  bool get hasVideo => enabled && _ad != null &&
      DateTime.now().difference(_loadedAt) < const Duration(minutes: 55);

  @override
  void preload() {
    if (!enabled || _showing) return;
    if (hasVideo) return;
    _discard();
    (_loading ??= _load().whenComplete(() => _loading = null)).ignore();
  }

  @override
  Future<RewardResult> unlock(PremiumFeature feature) async {
    if (_showing) return RewardResult.cancelled;
    if (!enabled || feature != PremiumFeature.highQualityExport) {
      return RewardResult.granted;
    }
    preload();
    _showing = true;
    RewardedAd? ad;
    try {
      await _loading?.timeout(const Duration(seconds: 6));
      if (!enabled || !await ConsentInformation.instance.canRequestAds()) {
        return RewardResult.granted;
      }
      ad = _ad;
      _ad = null;
      if (ad == null) return RewardResult.granted;
      final result = Completer<RewardResult>();
      var earned = false;
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (_) => result.complete(
          earned ? RewardResult.granted : RewardResult.cancelled,
        ),
        onAdFailedToShowFullScreenContent: (_, _) =>
            result.complete(RewardResult.granted),
      );
      await ad.show(
        onUserEarnedReward: (_, _) {
          if (!earned) FirebaseServices.instance.event(UsageEvent.rewardEarned);
          earned = true;
        },
      );
      return await result.future;
    } catch (_) {
      return RewardResult.granted;
    } finally {
      ad?.dispose().ignore();
      _showing = false;
    }
  }
}
