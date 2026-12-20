import 'dart:async';
import 'dart:io';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/app_router.dart';
import 'package:flash_dox/core/constants/app_info.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/shared/widgets/app_bottom_sheet.dart';
import 'package:flash_dox/shared/widgets/buttons.dart';
import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

/// How long "Later" hides the sheet for the same version.
const softUpdateSnooze = Duration(days: 3);

/// Whether to offer the "New update available" sheet: Play has a newer
/// version that can be downloaded in the background (a flexible update),
/// and the user didn't tap "Later" for this version in the last
/// [softUpdateSnooze]. A newer version than the one put off is offered at
/// once.
bool softUpdateDue({
  required bool enabled,
  required UpdateAvailability availability,
  required bool flexibleAllowed,
  required int? availableCode,
  required int? laterCode,
  required DateTime? laterAt,
  required DateTime now,
}) {
  if (!enabled || availability != UpdateAvailability.updateAvailable || !flexibleAllowed) return false;
  if (laterCode == null || laterAt == null) return true;
  if (availableCode != null && availableCode > laterCode) return true;
  return now.difference(laterAt) >= softUpdateSnooze;
}

/// The optional update (Google Play's flexible update): a bottom sheet with
/// Update and Later on Home; Update downloads in the background while the
/// app keeps working, then a snack bar offers Restart to install it. On by
/// default; Remote Config `soft_update_enabled` = false turns it off. The
/// force update ([FirebaseServices.updateRequired]) comes first.
abstract final class SoftUpdate {
  static bool _checked = false;
  static bool _downloading = false;
  // Lives as long as the app: a download may finish on any screen.
  // ignore: cancel_subscriptions
  static StreamSubscription<InstallStatus>? _installs;

  /// Remote Config `soft_update_enabled`; true unless the console sets it
  /// (a missing or never-fetched value counts as on).
  static bool get _enabled {
    if (!FirebaseServices.instance.ready) return true;
    try {
      final v = FirebaseRemoteConfig.instance.getValue('soft_update_enabled');
      return v.source == ValueSource.valueStatic || v.asBool();
    } on Object {
      return true;
    }
  }

  /// Once per app start, from Home: asks Play and shows the sheet when due.
  /// [onHome] says whether Home is on screen with nothing over it: the sheet
  /// never shows in the middle of a scan.
  static Future<void> offerOnce(bool Function() onHome) async {
    if (_checked || !Platform.isAndroid) return;
    _checked = true;
    try {
      final info = await InAppUpdate.checkForUpdate().timeout(const Duration(seconds: 6));
      // An update downloaded earlier and not installed yet: offer Restart.
      if (info.installStatus == InstallStatus.downloaded) {
        _offerRestart();
        return;
      }
      final prefs = getIt<PrefsService>();
      final due = softUpdateDue(
        enabled: _enabled && !FirebaseServices.instance.updateRequired,
        availability: info.updateAvailability,
        flexibleAllowed: info.flexibleUpdateAllowed,
        availableCode: info.availableVersionCode,
        laterCode: prefs.softUpdateLaterCode,
        laterAt: prefs.softUpdateLaterAt,
        now: DateTime.now(),
      );
      PerfLog.tagged('UPDATE', {'available': info.availableVersionCode, 'flexible': info.flexibleUpdateAllowed, 'offer': due});
      if (!due) return;
      final ctx = rootNavigatorKey.currentContext;
      if (!onHome() || ctx == null || !ctx.mounted) {
        _checked = false; // asked again the next time Home shows
        return;
      }
      final update = await AppBottomSheet.show<bool>(ctx, builder: (_) => const _SoftUpdateSheet());
      if (update ?? false) {
        await _download();
      } else {
        await prefs.setSoftUpdateLater(info.availableVersionCode ?? 0, DateTime.now());
      }
    } on Object catch (e) {
      // Not installed from Play (debug, sideloaded), offline, or Play busy.
      debugPrint('[update] soft check: $e');
    }
  }

  static Future<void> _download() async {
    if (_downloading) return;
    _downloading = true;
    _installs ??= InAppUpdate.installUpdateListener.listen((s) {
      if (s == InstallStatus.downloaded) _offerRestart();
    });
    try {
      final r = await InAppUpdate.startFlexibleUpdate();
      if (r == AppUpdateResult.inAppUpdateFailed) await _openStore();
    } on Object catch (e) {
      debugPrint('[update] flexible: $e');
      await _openStore();
    } finally {
      _downloading = false;
    }
  }

  static bool _restartShown = false;

  /// "Update downloaded · Restart", over whatever screen is open.
  static void _offerRestart() {
    if (_restartShown) return;
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    _restartShown = true;
    final l = ctx.l10n;
    ScaffoldMessenger.of(ctx)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l.updateDownloaded),
          duration: const Duration(days: 1),
          action: SnackBarAction(
            label: l.updateRestart,
            onPressed: () => InAppUpdate.completeFlexibleUpdate().catchError((Object e) => debugPrint('[update] install: $e')),
          ),
        ),
      ).closed.then((_) => _restartShown = false);
  }

  static Future<void> _openStore() async {
    try {
      await launchUrl(Uri.parse(AppInfo.playStoreUrl), mode: LaunchMode.externalApplication);
    } on Object catch (e) {
      debugPrint('[update] store: $e');
    }
  }
}

class _SoftUpdateSheet extends StatelessWidget {
  const _SoftUpdateSheet();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AppBottomSheet(
      title: l.updateSoftTitle,
      subtitle: l.updateSoftBody,
      child: Row(
        children: [
          Expanded(child: SecondaryButton(label: l.updateSoftLater, onPressed: () => Navigator.of(context).pop(false))),
          const SizedBox(width: 12),
          Expanded(child: PrimaryButton(label: l.updateSoftUpdate, onPressed: () => Navigator.of(context).pop(true))),
        ],
      ),
    );
  }
}
