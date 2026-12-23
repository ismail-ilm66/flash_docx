import 'dart:async';

import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';

/// Where a share went (the `share` event's `target`).
enum ShareTarget { whatsapp, email, share, save }

/// v1.4 R3, V14-J: Google Play's own rating dialog, after the
/// `review_after_shares`-th (Remote Config, default 2) successful share or
/// save, the next time Home or the viewer is shown. Then at most once per
/// 30 days and only after another successful share; never more than 3
/// times. Never on the first app open or in a session that had an error,
/// and never with a question or stars of our own. Play decides whether it
/// really appears.
abstract final class ReviewPrompt {
  static const maxAsks = 3;
  static const wait = Duration(days: 30);

  static PrefsService? _prefs;
  static bool _sessionError = false;
  static bool _asking = false;

  /// Calls the Play API (replaced in tests).
  @visibleForTesting
  static Future<void> Function() request = InAppReview.instance.requestReview;

  /// At start-up: counts the app open.
  static Future<void> init(PrefsService prefs) async {
    _prefs = prefs;
    _sessionError = false;
    await prefs.addAppOpen();
  }

  /// An uncaught error this session: no prompt until the next start.
  static void sessionError() => _sessionError = true;

  /// A file reached [target] (the user picked an app, or it was saved).
  /// v1.4 B1-2: from the Share sheet, the [app] picked (package name only)
  /// and its [appGroup] (email, whatsapp, drive, other).
  static void shareSucceeded(ShareTarget target, {String? app, String? appGroup}) {
    FirebaseServices.instance.event(UsageEvent.share, {'target': target.name, 'app': ?app, 'app_group': ?appGroup});
    final prefs = _prefs;
    if (prefs != null) unawaited(prefs.addShareSuccess());
  }

  /// The rules above, for [now].
  static bool due(PrefsService prefs, {required int afterShares, required DateTime now, bool sessionError = false}) {
    if (sessionError || prefs.appOpens <= 1) return false;
    final shares = prefs.shareSuccessCount;
    if (shares < afterShares || prefs.reviewAskedCount >= maxAsks) return false;
    final last = prefs.reviewLastAsked;
    if (last == null) return true;
    return now.difference(last) >= wait && shares > prefs.reviewSharesAtAsk;
  }

  /// Home or the viewer is on screen: asks Play when due.
  static Future<void> maybeAsk() async {
    final prefs = _prefs;
    if (prefs == null || _asking) return;
    if (!due(prefs, afterShares: FirebaseServices.instance.reviewAfterShares, now: DateTime.now(), sessionError: _sessionError)) return;
    _asking = true;
    try {
      await ask(prefs);
    } finally {
      _asking = false;
    }
  }

  /// Asks now (also the test switch). Whatever Play does, it counts as
  /// asked; nothing is shown in its place.
  static Future<void> ask(PrefsService prefs) async {
    await prefs.setReviewAsked(DateTime.now());
    final count = prefs.reviewAskedCount;
    PerfLog.tagged('REVIEW', words: 'asked', {'count': count, 'shares': prefs.shareSuccessCount});
    FirebaseServices.instance.event(UsageEvent.reviewPrompt, {'count': count});
    try {
      await request();
    } on Object {
      // Not installed from Play, or Play said no: nothing to show.
    }
  }
}
