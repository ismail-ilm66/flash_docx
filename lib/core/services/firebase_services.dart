import 'dart:async';
import 'dart:io';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum UsageEvent {
  scanCompleted('scan_completed'),
  exportCompleted('export_completed'),
  ocrCompleted('ocr_completed'),
  rewardEarned('reward_earned')
  ;

  const UsageEvent(this.key);
  final String key;
}

bool requiresPlayUpdate({
  required int installed,
  required int minimum,
  required int available,
}) => installed > 0 && installed < minimum && available >= minimum;

/// Android-only services. The document pipeline can run before initialization.
class FirebaseServices extends ChangeNotifier {
  static final instance = FirebaseServices();
  static const _maxAge = Duration(hours: 24);
  bool ready = false;
  bool analytics = false;
  bool diagnostics = false;
  bool highQualityAds = false;
  // On unless Remote Config turns it off.
  bool bannerAds = true;
  // A native ad in Home's Recent after every this many files; 0 = none.
  int recentAdEvery = 6;
  bool updateRequired = false;
  bool immediateAllowed = false;
  bool updateInProgress = false;
  bool saving = false;
  int _revision = 0;
  Timer? _expiry;
  FirebaseRemoteConfig? _config;

  Future<void>? _startup;
  Future<void> start() => _startup ??= _initialize();

  Future<void> _initialize() async {
    if (!Platform.isAndroid) return;
    try {
      await Firebase.initializeApp();
      final prefs = await SharedPreferences.getInstance();
      analytics = prefs.getBool('usage_analytics') ?? true;
      diagnostics = prefs.getBool('crash_reporting') ?? true;
      // Remote policy also works when an optional measurement SDK fails.
      unawaited(_initializeMeasurement());
      final config = _config = FirebaseRemoteConfig.instance;
      await config.setDefaults(const {
        'banner_ads_enabled': true,
        'recent_ad_every': 6,
        'rewarded_ads_enabled': false,
        'high_quality_export_rewarded': false,
        'force_update_enabled': false,
        'min_supported_android_build': 0,
      });
      await config.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 4),
          minimumFetchInterval: const Duration(minutes: 5),
        ),
      );
      config.onConfigUpdated.listen((_) async {
        try {
          await config.activate();
          await _evaluate();
        } catch (_) {}
      }, onError: (Object _) {});
      await refresh();
    } catch (_) {
      // Owner configuration can be absent on local builds.
    }
  }

  Future<void> _initializeMeasurement() async {
    try {
      await Future.wait([_applyAnalytics(analytics), _applyDiagnostics(diagnostics)]);
      ready = true;
      notifyListeners();
    } catch (_) {
      // The scanner and update check are independent of telemetry.
    }
  }

  Future<void> refresh() async {
    final config = _config;
    if (config == null) return;
    try {
      await config.fetchAndActivate();
    } catch (_) {
      // A recent activated policy remains usable during a transient failure.
    }
    await _evaluate();
  }

  Future<void> _evaluate() async {
    final config = _config!;
    final revision = ++_revision;
    final age = DateTime.now().difference(config.lastFetchTime);
    final fresh = !age.isNegative && age < _maxAge;
    _expiry?.cancel();
    if (fresh) _expiry = Timer(_maxAge - age, () => unawaited(_evaluate()));
    // The last activated value, even when stale: turning banners off must
    // stick on a phone that hasn't fetched for a while.
    bannerAds = config.getBool('banner_ads_enabled');
    recentAdEvery = config.getInt('recent_ad_every');
    highQualityAds =
        fresh &&
        config.getBool('rewarded_ads_enabled') &&
        config.getBool('high_quality_export_rewarded');
    var required = false;
    var immediate = false;
    var inProgress = false;
    final minimum = config.getInt('min_supported_android_build');
    if (fresh && config.getBool('force_update_enabled') && minimum > 0) {
      try {
        final info = await PackageInfo.fromPlatform();
        final installed = int.tryParse(info.buildNumber) ?? 0;
        if (installed > 0 && installed < minimum) {
          final play = await InAppUpdate.checkForUpdate().timeout(
            const Duration(seconds: 4),
          );
          inProgress =
              play.updateAvailability ==
              UpdateAvailability.developerTriggeredUpdateInProgress;
          required =
              (inProgress ||
                  play.updateAvailability ==
                      UpdateAvailability.updateAvailable) &&
              requiresPlayUpdate(
                installed: installed,
                minimum: minimum,
                available: play.availableVersionCode ?? 0,
              );
          immediate = inProgress || play.immediateUpdateAllowed;
        }
      } catch (_) {
        // Play may be offline or this installation may be ineligible.
      }
    }
    if (revision != _revision) return;
    updateRequired = required;
    immediateAllowed = immediate;
    updateInProgress = required && inProgress;
    notifyListeners();
  }

  Future<void> _applyAnalytics(bool enabled) async {
    // The app preference controls collection. UMP owns consent signals, which
    // can be more restrictive and persist across launches.
    await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(enabled);
  }

  Future<void> _applyDiagnostics(bool enabled) async {
    final sdk = FirebaseCrashlytics.instance;
    if (!sdk.isCrashlyticsCollectionEnabled) await sdk.deleteUnsentReports();
    await sdk.setCrashlyticsCollectionEnabled(enabled);
    if (!enabled) await sdk.deleteUnsentReports();
  }

  Future<void> setPreference({
    required bool usage,
    required bool enabled,
  }) async {
    if (saving || !ready) return;
    saving = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (usage) {
        await _applyAnalytics(enabled);
        await prefs.setBool('usage_analytics', enabled);
        analytics = enabled;
      } else {
        await _applyDiagnostics(enabled);
        await prefs.setBool('crash_reporting', enabled);
        diagnostics = enabled;
      }
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  void event(UsageEvent event) {
    if (ready && analytics) {
      FirebaseAnalytics.instance.logEvent(name: event.key).ignore();
    }
  }

  void error(Object error, StackTrace stack, {required bool fatal}) {
    if (ready && diagnostics) {
      // FileSystemException and PlatformException messages often contain paths.
      FirebaseCrashlytics.instance
          .recordError(error.runtimeType.toString(), stack, fatal: fatal)
          .ignore();
    }
  }
}
