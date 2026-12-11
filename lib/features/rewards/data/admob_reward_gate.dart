import 'dart:async';

import 'package:flash_dox/core/services/ad_sdk.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/features/rewards/domain/reward_gate.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:injectable/injectable.dart';

/// Rewarded video for high-quality export. Off unless Remote Config turns on
/// both `rewarded_ads_enabled` and `high_quality_export_rewarded`.
@LazySingleton(as: RewardGate)
class AdMobRewardGate implements RewardGate {
  AdMobRewardGate() {
    AdSdk.consentChanges.addListener(() {
      _generation++;
      _discard();
    });
  }

  static bool get enabled =>
      AdSdk.rewardedConfigured && FirebaseServices.instance.highQualityAds;

  Future<void>? _loading;
  RewardedAd? _ad;
  late DateTime _loadedAt;
  bool _showing = false;
  int _generation = 0;

  @override
  Future<void> privacyOptions() => AdSdk.privacyOptions();

  @override
  Future<void> initialize() => AdSdk.consent();

  void _discard() {
    _ad?.dispose().ignore();
    _ad = null;
  }

  Future<void> _load() async {
    final generation = _generation;
    if (!enabled || !await AdSdk.ready()) return;
    if (!enabled || generation != _generation || !await AdSdk.canRequestAds()) {
      return;
    }
    final loaded = Completer<void>();
    var expired = false;
    await RewardedAd.load(
      adUnitId: AdSdk.rewardedUnit,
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
  bool get hasVideo =>
      enabled &&
      _ad != null &&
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
      if (!enabled || !await AdSdk.canRequestAds()) {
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
