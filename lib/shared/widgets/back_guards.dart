import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/shared/widgets/app_dialog.dart';
import 'package:flash_dox/shared/widgets/buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Android back on Home (round 11 standing rule): "Press back again to
/// exit" for 2 s; a second Back within that time leaves the app.
class LeaveAppGuard extends StatelessWidget {
  const LeaveAppGuard({required this.child, super.key});

  final Widget child;

  /// Set while Home has its own use for Back (selection or search mode):
  /// Back calls it instead.
  static VoidCallback? interceptor;

  static DateTime? _lastBack;

  /// How long the second Back may wait.
  static const window = Duration(seconds: 2);

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final intercept = interceptor;
        if (intercept != null) return intercept();
        final now = DateTime.now();
        final last = _lastBack;
        if (last != null && now.difference(last) < window) {
          _lastBack = null;
          await SystemNavigator.pop();
          return;
        }
        _lastBack = now;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.backPressAgain),
              duration: window,
              persist: false,
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            ),
          );
      },
      child: child,
    );
  }
}

/// "Discard 8 scans?" · Discard (red) · Keep editing (round 7, P0-3).
/// Resolves true to discard; tapping outside keeps the scan.
Future<bool> confirmDiscardScan(BuildContext context, int pageCount) {
  final l = context.l10n;
  return AppDialog.confirm(
    context,
    title: l.discardScanTitle(pageCount),
    body: '',
    confirmLabel: l.discardScan,
    cancelLabel: l.keepEditing,
    destructive: true,
  );
}

/// What to do with the pages of a scan the user is leaving (round 11d,
/// P0-26).
enum KeepPages { save, discard }

/// "Keep your 5 pages?" · Save as document (default) · Discard (red) ·
/// Cancel. Null for Cancel or tapping outside: the user stays.
Future<KeepPages?> askKeepPages(BuildContext context, int pageCount) {
  final l = context.l10n;
  return showDialog<KeepPages>(
    context: context,
    builder: (ctx) => AppDialog(
      title: l.keepPagesTitle(pageCount),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimaryButton(label: l.keepPagesSave, onPressed: () => Navigator.of(ctx).pop(KeepPages.save)),
          const SizedBox(height: Space.x2),
          SecondaryButton(label: l.discardScan, destructive: true, onPressed: () => Navigator.of(ctx).pop(KeepPages.discard)),
          const SizedBox(height: Space.x1),
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(l.commonCancel)),
        ],
      ),
    ),
  );
}

/// Wraps a screen that holds an unsaved scan. Back (Android), ✕ and the
/// iOS swipe all go through [onDiscard]; when [guard] is false the
/// screen pops normally.
class DiscardScanGuard extends StatelessWidget {
  const DiscardScanGuard({
    required this.guard,
    required this.pageCount,
    required this.onDiscard,
    required this.child,
    super.key,
    this.onBack,
  });

  final bool guard;
  final int pageCount;
  final VoidCallback onDiscard;
  final Widget child;

  /// Round 11d: asks its own question instead of "Discard?" (the camera's
  /// "Keep your 5 pages?").
  final Future<void> Function()? onBack;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !guard,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (onBack != null) return onBack!();
        if (await confirmDiscardScan(context, pageCount)) onDiscard();
      },
      child: child,
    );
  }
}
