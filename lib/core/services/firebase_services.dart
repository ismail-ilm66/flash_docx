import 'dart:async';
import 'dart:io';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flash_dox/core/constants/app_info.dart';
import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

enum UsageEvent {
  scanCompleted('scan_completed'),
  exportCompleted('export_completed'),
  ocrCompleted('ocr_completed'),
  rewardEarned('reward_earned'),

  /// v1.4 R3: a share or save reached its target (`target`).
  share('share'),
  emailTooLarge('email_too_large'),
  feedbackOpen('feedback_open'),
  reviewPrompt('review_prompt'),

  /// v1.4 B2-1: one page's detection with the corner models (`src`
  /// models / fallback, `adjusted`), at Next on Adjust edges.
  detectResult('detect_result'),

  /// v1.4 B2-2: a Flash Magic run (`pages`, `by_models`, `needs_check`,
  /// `ms_total`, `device_low_ram`).
  magicRun('magic_run'),

  /// v1.4 B2-2: pages Magic finished by itself whose corners the user
  /// changed later in the same session (`pages`).
  magicCorrected('magic_corrected'),

  /// v1.4 B23-2: a filter picked on Enhance (`filter`).
  filterSelected('filter_selected')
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
  bool highQualityAds = false;
  // A native ad in Home's Recent after every this many files; 0 = none.
  int recentAdEvery = 3;
  bool updateRequired = false;
  bool immediateAllowed = false;
  bool updateInProgress = false;
  int _revision = 0;
  Timer? _expiry;
  FirebaseRemoteConfig? _config;

  Future<void>? _startup;
  Future<void> start() => _startup ??= _initialize();

  Future<void> _initialize() async {
    if (!Platform.isAndroid) return;
    try {
      await Firebase.initializeApp();
      // Remote policy also works when an optional measurement SDK fails.
      unawaited(_initializeMeasurement());
      final config = _config = FirebaseRemoteConfig.instance;
      await config.setDefaults(const {
        'recent_ad_every': 3,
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
      await _startMeasurement();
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
    // The last activated value, even when stale: turning list ads off must
    // stick on a phone that hasn't fetched for a while.
    recentAdEvery = config.getInt('recent_ad_every');
    // v1.5 P2-6/7/8: the text-aware Auto / FD Magic, or the old ones.
    DebugSwitches.setTextClean(textCleanEnabled);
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

  // Analytics and crash reports are always on; enabling them also clears an
  // off state the SDKs persisted from an earlier build. UMP still owns the
  // consent signals, which can restrict what Analytics stores.
  Future<void> _startMeasurement() => Future.wait([
    FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true),
    FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true),
  ]);

  void event(UsageEvent event, [Map<String, Object>? parameters]) {
    if (ready) {
      FirebaseAnalytics.instance.logEvent(name: event.key, parameters: parameters).ignore();
    }
  }

  /// A Remote Config value the console has set (null when it never set
  /// it, or before the first fetch).
  RemoteConfigValue? _remote(String key) {
    final config = _config;
    if (config == null) return null;
    try {
      final v = config.getValue(key);
      return v.source == ValueSource.valueStatic ? null : v;
    } on Object {
      return null;
    }
  }

  /// v1.4 R3, V14-I: where Send feedback goes (the Play listing's contact
  /// address unless Remote Config `support_email` says otherwise).
  String get supportEmail {
    final v = _remote('support_email')?.asString().trim() ?? '';
    return v.contains('@') ? v : AppInfo.supportEmail;
  }

  /// v1.4 B1-2: Remote Config `email_button_enabled` (default false): the
  /// Email button in the viewers and on the share screen. Send feedback
  /// doesn't depend on it.
  bool get emailButtonEnabled => emailButtonForTests ?? _remote('email_button_enabled')?.asBool() ?? false;

  @visibleForTesting
  bool? emailButtonForTests;

  /// v1.4 B2-1: Remote Config `edge_model_enabled` (default true): the
  /// corner models may run at all (off switches them off for everyone).
  bool get edgeModelEnabled => edgeModelsForTests ?? _remote('edge_model_enabled')?.asBool() ?? true;

  /// v1.4 B2-1: Remote Config `edge_model_rollout_percent` (default 10):
  /// a phone is in when `hash(app instance id) % 100 <` this.
  int get edgeModelRolloutPercent => (_remote('edge_model_rollout_percent')?.asInt() ?? 10).clamp(0, 100);

  /// v1.4 B2-1: Remote Config `edge_model_normal_flow` (default false):
  /// normal scanning uses the two-model detection too.
  bool get edgeModelNormalFlow => _remote('edge_model_normal_flow')?.asBool() ?? false;

  /// v1.4 B2-2: Remote Config `flash_magic_enabled` (default false): Flash
  /// Magic is offered (Home card, camera switch).
  bool get flashMagicEnabled => flashMagicForTests ?? _remote('flash_magic_enabled')?.asBool() ?? false;

  /// v1.4 B23-2: Remote Config `fd_magic_filter_enabled` (default true
  /// for internal testing): the "✦ FD Magic" filter is offered.
  bool get fdMagicFilterEnabled => fdMagicFilterForTests ?? _remote('fd_magic_filter_enabled')?.asBool() ?? true;

  @visibleForTesting
  bool? fdMagicFilterForTests;

  /// v1.5 P2-6/7/8: Remote Config `text_clean_enabled` (default true):
  /// Auto and FD Magic clean text and background apart. False brings back
  /// the R2 Auto and the 29 Dec FD Magic (a safety switch).
  bool get textCleanEnabled => _remote('text_clean_enabled')?.asBool() ?? true;

  /// v1.5 P1-5: Remote Config `short_shutter_enabled` (default true): when
  /// auto-exposure is slower than 1/50 s, the photo is taken at ~1/60 s
  /// with more ISO (same brightness, less shake blur).
  bool get shortShutterEnabled => _remote('short_shutter_enabled')?.asBool() ?? true;

  @visibleForTesting
  bool? edgeModelsForTests;

  @visibleForTesting
  bool? flashMagicForTests;

  /// v1.4 B2-1: Firebase Analytics' app instance id (the rollout bucket),
  /// or null before Firebase is up.
  Future<String?> appInstanceId() async {
    if (!ready) return null;
    try {
      return await FirebaseAnalytics.instance.appInstanceId;
    } on Object {
      return null;
    }
  }

  /// v1.4 R3, V14-J: Remote Config `review_after_shares` (default 2).
  int get reviewAfterShares {
    final v = _remote('review_after_shares')?.asInt() ?? 0;
    return v > 0 ? v : 2;
  }

  void error(Object error, StackTrace stack, {required bool fatal}) {
    if (ready) {
      // FileSystemException and PlatformException messages often contain paths.
      FirebaseCrashlytics.instance
          .recordError(error.runtimeType.toString(), stack, fatal: fatal)
          .ignore();
    }
  }
}
