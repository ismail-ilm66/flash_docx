import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flash_dox/core/utils/bytes.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/export/domain/entities/export_options.dart';
import 'package:flash_dox/features/export/domain/usecases/export_document.dart';
import 'package:flash_dox/features/export/presentation/bloc/export_bloc.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/reduce/data/reduce_service.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fpdart/fpdart.dart';

/// v1.4 R3, V14-G: over this, "Too large for email" asks first (most email
/// apps stop at 20–25 MB).
const int emailLimitBytes = 20 * 1000 * 1000;

/// "Reduce and email": the share screen's Max file size at this.
const int emailReduceBytes = 15 * 1000 * 1000;

/// The user's choice on "Too large for email" (null: cancelled).
enum EmailSizeChoice { reduce, full }

/// v1.4 B1-2: the Email button shows only with Remote Config
/// `email_button_enabled` on and an email app installed.
Future<bool> emailButtonShown() async =>
    FirebaseServices.instance.emailButtonEnabled && await getIt<ShareService>().email();

/// B1-2: no email app opened; the Share sheet opens instead. Debug builds
/// add the exception's class.
void Function(String? error) emailFallbackNotice(BuildContext context) {
  final messenger = ScaffoldMessenger.of(context);
  final text = context.l10n.shareEmailFallback;
  return (error) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(kDebugMode && error != null ? '$text (${error.split(':').first})' : text)));
}

/// V14-G: the scan with the user's share settings (as WhatsApp,
/// [ExportBloc.defaultsFor]), or the share screen's [options], attached in
/// the email app with the name as the subject. Over [emailLimitBytes] the
/// user chooses first: a copy made to [emailReduceBytes], or full size.
/// True when the email app opened.
Future<bool> shareToEmail(BuildContext context, ScanDocument doc, {ExportOptions? options, String? password}) async {
  final o = options ?? ExportBloc.defaultsFor(getIt<PrefsService>(), doc).copyWith(format: ExportFormat.pdf);
  final export = getIt<ExportDocument>();
  final fallback = emailFallbackNotice(context);
  final progress = _Progress(context);
  var prepared = await export.prepare(doc, o);
  var sent = o;
  if (prepared.getRight().toNullable() case final ready? when ready.bytes > emailLimitBytes) {
    progress.close();
    if (!context.mounted) return false;
    final choice = await askEmailSize(context, ready.bytes, images: o.isImage, canReduce: ExportDocument.canShrink(doc, o));
    if (choice == null || !context.mounted) return false;
    progress.open();
    if (choice == EmailSizeChoice.reduce) {
      sent = o.copyWith(maxBytes: emailReduceBytes);
      prepared = await _reduced(export, doc, sent);
    }
  }
  final result = await prepared.fold(
    (f) async => Left<Failure, Unit>(f),
    (ready) => export.deliver(doc, ready.files, sent, ExportTarget.email, password: password, onEmailFallback: fallback),
  );
  progress.close();
  if (!context.mounted) return result.isRight();
  return result.fold((f) {
    if (f is! CancelledFailure) context.showSnack(failureMessage(context, f), error: true);
    return false;
  }, (_) => true);
}

/// Max file size as the share screen does it: black and white when colour
/// can't fit, else the smallest it can be.
Future<Either<Failure, PreparedExport>> _reduced(ExportDocument export, ScanDocument doc, ExportOptions o) async {
  var options = o;
  var r = await export.prepare(doc, options);
  if (r.getLeft().toNullable() case ShrinkFailure(:final canTryGrayscale) when canTryGrayscale) {
    options = options.copyWith(grayscaleToFit: true);
    r = await export.prepare(doc, options);
  }
  if (r.getLeft().toNullable() case ShrinkFailure(:final smallestBytes)) {
    r = await export.prepare(doc, options.copyWith(maxBytes: smallestBytes + 4000));
  }
  return r;
}

/// V14-G: a PDF file (the PDF viewer) into the email app; over the limit,
/// "Reduce and email" makes a copy at [emailReduceBytes] with Reduce
/// size's PDF path. The file in the library is never changed.
Future<Either<Failure, Unit>> emailPdfFile(BuildContext context, File file, String name) async {
  final fallback = emailFallbackNotice(context);
  var send = file;
  final bytes = file.lengthSync();
  if (bytes > emailLimitBytes) {
    final choice = await askEmailSize(context, bytes, images: false, canReduce: true);
    if (choice == null || !context.mounted) return const Left(CancelledFailure());
    if (choice == EmailSizeChoice.reduce) {
      final progress = _Progress(context);
      final r = await getIt<ReduceService>().pdf(file.path, maxBytes: emailReduceBytes, anyway: true);
      progress.close();
      final small = r.toNullable()?.files.firstOrNull;
      if (small == null) return Left(r.getLeft().toNullable() ?? const PdfFailure('reduce'));
      // Attached under the PDF's own name.
      final out = File(getIt<FileStore>().exportPath('pdf_${newId()}/${PdfLibrary.safeName(name)}.pdf'));
      await out.parent.create(recursive: true);
      send = await File(small).rename(out.path);
    }
  }
  return getIt<ShareService>().sendToEmail([send], subject: name, onFallback: fallback);
}

/// "Too large for email" (design "v1.4 · Email · PDF too large"). Back or
/// a swipe down cancels.
Future<EmailSizeChoice?> askEmailSize(BuildContext context, int bytes, {required bool images, required bool canReduce}) async {
  final choice = await AppBottomSheet.show<EmailSizeChoice>(
    context,
    builder: (ctx) => _TooLargeSheet(bytes: bytes, images: images, canReduce: canReduce),
  );
  FirebaseServices.instance.event(UsageEvent.emailTooLarge, {'choice': choice?.name ?? 'cancel'});
  return choice;
}

class _TooLargeSheet extends StatelessWidget {
  const _TooLargeSheet({required this.bytes, required this.images, required this.canReduce});

  final int bytes;
  final bool images;
  final bool canReduce;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final size = formatBytes(bytes);
    return AppBottomSheet(
      title: l.shareEmailTooLargeTitle,
      subtitle: images ? l.shareEmailTooLargeBodyImages(size) : l.shareEmailTooLargeBody(size),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canReduce) ...[
            Container(
              padding: const EdgeInsets.all(Space.x4),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: Radii.lgR,
                border: Border.all(color: c.accent),
              ),
              child: Row(
                children: [
                  AppIcon(AppIcons.shrink, size: 22, color: c.text),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.shareEmailReduce, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(l.shareEmailReduceSub, style: context.text.bodySmall?.copyWith(color: c.muted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.x2),
                  Text(
                    l.shareEmailRecommended,
                    style: context.text.labelSmall?.copyWith(color: c.muted, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.x4),
            PrimaryButton(
              label: l.shareEmailReduce,
              icon: AppIcons.mail,
              onPressed: () => Navigator.of(context).pop(EmailSizeChoice.reduce),
            ),
            const SizedBox(height: 10),
          ],
          SecondaryButton(
            label: l.shareEmailFullSize,
            onPressed: () => Navigator.of(context).pop(EmailSizeChoice.full),
          ),
        ],
      ),
    );
  }
}

/// "Preparing…" over everything while the file is made.
class _Progress {
  _Progress(BuildContext context) : _nav = Navigator.of(context, rootNavigator: true), _label = context.l10n.sharePreparing {
    open();
  }

  final NavigatorState _nav;
  final String _label;
  bool _shown = false;

  void open() {
    if (_shown) return;
    _shown = true;
    unawaited(
      showDialog<void>(
        context: _nav.context,
        barrierDismissible: false,
        useRootNavigator: true,
        builder: (_) => PopScope(canPop: false, child: ProgressOverlay(label: _label)),
      ),
    );
  }

  void close() {
    if (!_shown) return;
    _shown = false;
    _nav.pop();
  }
}
