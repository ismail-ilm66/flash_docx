import 'dart:async';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/export/domain/entities/export_options.dart';
import 'package:flash_dox/features/export/domain/usecases/export_document.dart';
import 'package:flash_dox/features/export/presentation/bloc/export_bloc.dart';
import 'package:flash_dox/features/export/presentation/email_share.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:fpdart/fpdart.dart';

/// Update 2, U2-19: the scan as a PDF, with the user's share settings
/// (quality, page size), straight into WhatsApp's chat picker.
Future<void> shareToWhatsApp(BuildContext context, ScanDocument doc) async {
  final options = ExportBloc.defaultsFor(getIt<PrefsService>(), doc).copyWith(format: ExportFormat.pdf);
  final export = getIt<ExportDocument>();
  final nav = Navigator.of(context, rootNavigator: true);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (ctx) => PopScope(canPop: false, child: ProgressOverlay(label: ctx.l10n.sharePreparing)),
    ),
  );
  final prepared = await export.prepare(doc, options);
  final result = await prepared.fold(
    (f) async => Left<Failure, Unit>(f),
    (p) => export.deliver(doc, p.files, options, ExportTarget.whatsapp),
  );
  nav.pop();
  if (!context.mounted) return;
  result.fold(
    (f) {
      if (f is! CancelledFailure) context.showSnack(failureMessage(context, f), error: true);
    },
    (_) {},
  );
}

/// Which quick share apps the phone has (WhatsApp, U2-19; an email app,
/// V14-G); asked once each.
Future<({bool whatsApp, bool email})> quickShareApps() async {
  final share = getIt<ShareService>();
  final (wa, email) = await (share.whatsApp(), emailButtonShown()).wait;
  return (whatsApp: wa != null, email: email);
}

/// The viewer's share pills, exactly equal, side by side: Email (V14-G,
/// when an email app is installed), WhatsApp in the middle (U2-19, when
/// installed), Share; Share alone takes the whole width.
class SharePills extends StatelessWidget {
  const SharePills({
    required this.onShare,
    required this.onWhatsApp,
    required this.whatsApp,
    this.onEmail,
    this.email = false,
    super.key,
  });

  final VoidCallback? onShare;
  final VoidCallback? onWhatsApp;
  final VoidCallback? onEmail;

  /// WhatsApp (or WhatsApp Business) is installed.
  final bool whatsApp;

  /// An email app is installed.
  final bool email;

  static const double height = 50;
  static const Color whatsAppGreen = Color(0xFF1F7A4D);

  /// A plain envelope on red: any email app, never a mail app's logo.
  static const Color emailRed = Color(0xFFD93025);

  /// Three pills: icon size, gap and side padding (design "v1.4 · Viewer ·
  /// Email quick share": 8 px apart, 14 px text).
  static const double _icon = 16;
  static const double _iconGap = 4;
  static const double _pad = 4;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final three = email && whatsApp;
    final gap = three ? 8.0 : 12.0;
    return LayoutBuilder(
      builder: (context, box) {
        // Every label stays whole: when one can't sit next to its icon
        // (a narrow phone, a large system font), all three drop the icon.
        final style = DefaultTextStyle.of(context).style.merge(_Pill.textStyle(context));
        final scaler = MediaQuery.textScalerOf(context);
        final width = (box.maxWidth - gap * 2) / 3;
        bool fits(String label) {
          final tp = TextPainter(text: TextSpan(text: label, style: style), textScaler: scaler, textDirection: Directionality.of(context), maxLines: 1)..layout();
          final ok = tp.width + _icon + _iconGap + _pad * 2 <= width;
          tp.dispose();
          return ok;
        }

        final icons = !three || [l.viewerEmail, l.viewerWhatsApp, l.viewerShare].every(fits);
        final pills = <Widget>[
          if (email)
            _Pill(label: l.viewerEmail, icon: icons ? const AppIcon(AppIcons.mail, size: _icon, color: Colors.white) : null, color: emailRed, onColor: Colors.white, onPressed: onEmail),
          if (whatsApp)
            _Pill(label: l.viewerWhatsApp, icon: icons ? Icon(Icons.chat_rounded, size: three ? _icon : 20) : null, color: whatsAppGreen, onColor: Colors.white, onPressed: onWhatsApp, padding: three ? _pad : 12),
          // Two or one: Share as before.
          if (three)
            _Pill(label: l.viewerShare, icon: icons ? AppIcon(AppIcons.share, size: _icon, color: c.onAccent) : null, color: c.accent, onColor: c.onAccent, onPressed: onShare)
          else
            PrimaryButton(label: l.viewerShare, icon: AppIcons.share, height: height, onPressed: onShare),
        ];
        return Row(
          children: [
            for (final (i, pill) in pills.indexed) ...[
              if (i > 0) SizedBox(width: gap),
              Expanded(child: pill),
            ],
          ],
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.icon, required this.color, required this.onColor, required this.onPressed, this.padding = SharePills._pad});

  final String label;
  final Widget? icon;
  final Color color;
  final Color onColor;
  final VoidCallback? onPressed;
  final double padding;

  static TextStyle? textStyle(BuildContext context) => context.text.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w800);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: SharePills.height,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: onColor,
        disabledBackgroundColor: color.withValues(alpha: 0.4),
        disabledForegroundColor: onColor.withValues(alpha: 0.6),
        shape: const StadiumBorder(),
        padding: EdgeInsets.symmetric(horizontal: padding),
        textStyle: textStyle(context),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon case final icon?) ...[icon, const SizedBox(width: SharePills._iconGap)],
          Flexible(child: FitText(label, maxLines: 1)),
        ],
      ),
    ),
  );
}
