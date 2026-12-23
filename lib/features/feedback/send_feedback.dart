import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/constants/sizes.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/services/page_render_service.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// v1.4 R3, V14-I: Send feedback (Settings) and "Report a problem with
/// this page" (Enhance and viewer ⋮): a new email to the support address
/// (Remote Config `support_email`), the version in the subject, the phone,
/// Android version and app language at the top of the body. A page is
/// attached only when the user ticks "Attach this page" (they are often IDs
/// and private papers). Never linked to the rating prompt.
Future<void> sendFeedback(BuildContext context, {ScanPage? page, ScanMode mode = ScanMode.document}) async {
  var attach = false;
  if (page != null) {
    final go = await _AttachSheet.show(context);
    if (go == null || !context.mounted) return;
    attach = go;
  }
  final to = FirebaseServices.instance.supportEmail;
  final share = getIt<ShareService>();
  final language = Localizations.localeOf(context).toLanguageTag();
  final info = await PackageInfo.fromPlatform();
  final phone = await share.phone();
  final body = [
    if (phone != null) ...['Phone: ${phone.model}', 'Android: ${phone.android}'],
    'App language: $language',
    '',
    '',
  ].join('\n');
  File? file;
  if (attach && page != null) {
    final out = getIt<FileStore>().exportPath('feedback_${newId()}/page.jpg');
    try {
      final path = await getIt<PageRenderService>().renderExportPage(
        page,
        size: RenderSize.standard,
        outputPath: out,
        jpegQuality: Limits.standardJpegQuality,
        card: PageRenderService.isCard(mode),
      );
      file = File(path);
    } on Object {
      // The email still opens, without the page.
    }
  }
  final opened = await share.composeEmail(
    to: to,
    subject: 'FD Scanner feedback – ${info.version} (${info.buildNumber})',
    body: body,
    files: [?file],
  );
  FirebaseServices.instance.event(UsageEvent.feedbackOpen, {'from': page == null ? 'settings' : 'page', 'attached': '${file != null}'});
  if (!opened && context.mounted) await _NoEmailSheet.show(context, to);
}

/// The page's own question: attach it or not (off until ticked).
class _AttachSheet extends StatefulWidget {
  const _AttachSheet();

  /// True: attach the page; false: don't; null: closed.
  static Future<bool?> show(BuildContext context) => AppBottomSheet.show<bool>(context, builder: (_) => const _AttachSheet());

  @override
  State<_AttachSheet> createState() => _AttachSheetState();
}

class _AttachSheetState extends State<_AttachSheet> {
  bool _attach = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AppBottomSheet(
      title: l.reportPageProblem,
      subtitle: l.settingsFeedbackSub,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            value: _attach,
            onChanged: (v) => setState(() => _attach = v ?? false),
            title: Text(l.feedbackAttachPage),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: Space.x3),
          PrimaryButton(
            label: l.settingsFeedback,
            icon: AppIcons.feedback,
            onPressed: () => Navigator.of(context).pop(_attach),
          ),
        ],
      ),
    );
  }
}

/// No email app: the address to copy.
class _NoEmailSheet extends StatelessWidget {
  const _NoEmailSheet({required this.address});

  final String address;

  static Future<void> show(BuildContext context, String address) =>
      AppBottomSheet.show<void>(context, builder: (_) => _NoEmailSheet(address: address));

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    return AppBottomSheet(
      title: l.feedbackNoEmail,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: Space.x4, vertical: 14),
            decoration: BoxDecoration(color: c.surface2, borderRadius: Radii.mdR),
            child: SelectableText(address, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: Space.x4),
          PrimaryButton(
            label: l.commonCopy,
            icon: AppIcons.copy,
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: address));
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}
