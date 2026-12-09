import 'dart:async';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/export/domain/entities/export_options.dart';
import 'package:flash_dox/features/export/domain/usecases/export_document.dart';
import 'package:flash_dox/features/export/presentation/bloc/export_bloc.dart';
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

/// The viewer's two pills (U2-19): WhatsApp (when installed) and Share,
/// exactly equal, side by side; Share alone takes the whole width.
class SharePills extends StatelessWidget {
  const SharePills({required this.onShare, required this.onWhatsApp, required this.whatsApp, super.key});

  final VoidCallback? onShare;
  final VoidCallback? onWhatsApp;

  /// WhatsApp (or WhatsApp Business) is installed.
  final bool whatsApp;

  static const double height = 50;
  static const Color whatsAppGreen = Color(0xFF1F7A4D);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Row(
      children: [
        if (whatsApp) ...[
          Expanded(
            child: SizedBox(
              height: height,
              child: FilledButton.icon(
                onPressed: onWhatsApp,
                style: FilledButton.styleFrom(
                  backgroundColor: whatsAppGreen,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.chat_rounded, size: 20),
                label: FitText(l.viewerWhatsApp, maxLines: 1),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: PrimaryButton(
            label: l.viewerShare,
            icon: AppIcons.share,
            height: height,
            onPressed: onShare,
          ),
        ),
      ],
    );
  }
}
