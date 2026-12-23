import 'dart:async';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flash_dox/core/utils/bytes.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/export/domain/entities/export_options.dart';
import 'package:flash_dox/features/export/domain/entities/page_footer.dart';
import 'package:flash_dox/features/export/domain/usecases/export_document.dart';
import 'package:flash_dox/features/export/presentation/bloc/export_bloc.dart';
import 'package:flash_dox/features/export/presentation/email_share.dart';
import 'package:flash_dox/features/export/presentation/image_size_sheet.dart';
import 'package:flash_dox/features/export/presentation/max_size_sheet.dart';
import 'package:flash_dox/features/pdf/presentation/password_sheets.dart';
import 'package:flash_dox/features/rewards/domain/reward_gate.dart';
import 'package:flash_dox/features/rewards/presentation/unlock_dialog.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Share / save bottom sheet (§11). Starts building the default export as
/// soon as it opens (P0-4).
///
/// [pageIds] (round 11, P0-13): share only these pages to start with.
Future<void> showShareSheet(
  BuildContext context,
  ScanDocument doc, {
  ExportOptions Function(ExportOptions defaults)? options,
  Set<String>? pageIds,
}) {
  getIt<RewardGate>().preload();
  return AppBottomSheet.show<void>(
    context,
    builder: (_) => BlocProvider(
      create: (_) {
        final bloc = getIt<ExportBloc>(param1: doc);
        if (options != null) {
          bloc.add(ExportOptionsChanged(options(bloc.state.options)));
        }
        if (pageIds != null) bloc.add(ExportPagesChanged(pageIds));
        return bloc..add(const ExportSheetOpened());
      },
      child: const SharePanel(),
    ),
  );
}

/// The share options. In the sheet by default; [inline] lays them out on a
/// page instead (passport photo, single photo) and stays put when done.
/// Needs an [ExportBloc] above it.
class SharePanel extends StatefulWidget {
  const SharePanel({super.key, this.inline = false});

  final bool inline;

  @override
  State<SharePanel> createState() => _SharePanelState();
}

class _SharePanelState extends State<SharePanel> {
  late final TextEditingController _name;

  /// Update 2, U2-13: off each time Share opens.
  final _protect = ValueNotifier<bool>(false);


  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: context.read<ExportBloc>().state.options.fileName,
    );
    _protect.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _protect.dispose();
    super.dispose();
  }

  void _update(ExportOptions o) =>
      context.read<ExportBloc>().add(ExportOptionsChanged(o));

  Future<void> _go(ExportTarget target) async {
    if (target == ExportTarget.share) PerfLog.begin('share_open');
    if (target == ExportTarget.saveToPhone && !await readyToSave(context)) return;
    if (!mounted) return;
    final bloc = context.read<ExportBloc>();
    _update(bloc.state.options.copyWith(fileName: _name.text));
    final needed = bloc.state.requiredUnlock;
    if (needed != null) {
      final ok = await showUnlockDialog(context, needed);
      if (!ok || !mounted) return;
      bloc.add(ExportFeatureUnlocked(needed));
    }
    String? password;
    if (_protect.value && !bloc.state.options.isImage) {
      password = await askNewPdfPassword(context);
      if (password == null || !mounted) return;
    }
    if (target == ExportTarget.email) {
      // V14-G: these settings, "Too large for email" first when needed.
      final sent = await shareToEmail(context, bloc.state.document, options: bloc.state.options, password: password);
      if (sent && mounted && !widget.inline) Navigator.of(context).pop();
      return;
    }
    bloc.add(ExportRequested(target, password: password));
  }

  /// Round 11d (design ShareMore): the rest of the options in a sheet; the
  /// choices are kept for next time per scan type (ExportBloc).
  Future<void> _openMore(BuildContext context) {
    final bloc = context.read<ExportBloc>();
    final l = context.l10n;
    return AppBottomSheet.show<void>(
      context,
      builder: (sheet) => BlocProvider.value(
        value: bloc,
        child: BlocBuilder<ExportBloc, ExportState>(
          builder: (ctx, s) => AppBottomSheet(
            title: l.shareMoreOptions,
            footer: PrimaryButton(label: l.commonDone, onPressed: () => Navigator.of(sheet).pop()),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _moreOptions(ctx, s)),
          ),
        ),
      ),
    );
  }

  List<Widget> _moreOptions(BuildContext context, ExportState s) {
    final l = context.l10n;
    final o = s.options;
    const gap = SizedBox(height: 18);
    final photo = s.document.mode == ScanMode.photo;
    // Update 2, U2-13: "Password protect" turns the share into a PDF.
    final protect = ValueListenableBuilder<bool>(
      valueListenable: _protect,
      builder: (context, on, _) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l.exportPasswordProtect, style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w800)),
        subtitle: Text(l.exportPasswordProtectHint, style: context.text.labelSmall?.copyWith(fontSize: 11, color: context.colors.muted)),
        value: on,
        onChanged: (v) {
          _protect.value = v;
          if (v && o.isImage) _update(o.copyWith(format: ExportFormat.pdf));
        },
      ),
    );
    String perPage(ExportQuality q) =>
        l.shareQualityPerPage(formatBytes(ExportDocument.estimatePageBytes(o.copyWith(quality: q))));
    final layoutShown = s.document.mode.supportsPrintLayout && s.document.pages.length >= 2;
    return [
      if (!o.isImage) ...[
        SectionLabel(l.sharePageSize, padding: const EdgeInsets.only(bottom: Space.x2)),
        for (final p in PdfPageSize.values)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x2),
            child: _PageSizeOption(
              size: p,
              label: switch (p) {
                PdfPageSize.auto => l.sharePageAutoRecommended,
                PdfPageSize.a4 => l.sharePageA4,
                PdfPageSize.letter => l.sharePageLetter,
                PdfPageSize.fit => l.sharePageFit,
              },
              hint: p == PdfPageSize.fit ? l.sharePageFitHint : null,
              selected: o.pageSize == p,
              onTap: () => _update(o.copyWith(pageSize: p)),
            ),
          ),
        const SizedBox(height: Space.x2),
      ],
      // Images as JPG (smaller) or PNG (lossless).
      if (o.isImage && !photo) ...[
        SectionLabel(l.shareImageType, padding: const EdgeInsets.only(bottom: Space.x2)),
        SegmentedPills<ExportFormat>(
          values: const [ExportFormat.jpg, ExportFormat.png],
          selected: o.format,
          labelOf: (f) => f == ExportFormat.png ? l.sharePng : l.shareJpg,
          onChanged: (f) => _update(o.copyWith(format: f)),
        ),
        gap,
      ],
      if (layoutShown) ...[
        SectionLabel(l.shareLayout, padding: const EdgeInsets.only(bottom: Space.x2)),
        SegmentedPills<ExportLayout>(
          values: ExportLayout.values,
          selected: o.layout,
          labelOf: (v) => v == ExportLayout.oneImage ? l.shareLayoutOneImage : l.shareLayoutSeparate,
          onChanged: (v) => _update(o.copyWith(layout: v)),
        ),
        gap,
      ],
      if (!photo) ...[
        SectionLabel(l.shareQuality, padding: const EdgeInsets.only(bottom: Space.x2)),
        for (final q in const [ExportQuality.small, ExportQuality.standard, ExportQuality.high])
          Padding(
            padding: const EdgeInsets.only(bottom: Space.x2),
            child: OptionCard(
              height: 56,
              title: qualityLabel(context, q),
              subtitle: perPage(q),
              selected: o.quality == q,
              gated: q == ExportQuality.high && !s.unlocked.contains(PremiumFeature.highQualityExport),
              onTap: () => _update(o.copyWith(quality: q)),
            ),
          ),
        const SizedBox(height: Space.x2),
      ],
      // Passport photo: the exact pixels an online form asks for.
      if (photo) ...[
        _SettingRow(
          title: l.shareImageSize,
          hint: l.shareImageSizeHint,
          value: imageSizeLabel(context, o.hasPixelSize ? (width: o.pixelWidth!, height: o.pixelHeight!) : null),
          onTap: () async {
            final e = s.document.cover?.edits;
            final picked = await showImageSizeSheet(
              context,
              current: o.hasPixelSize ? (width: o.pixelWidth!, height: o.pixelHeight!) : null,
              widthMm: e?.photoWidthMm ?? 35,
              heightMm: e?.photoHeightMm ?? 45,
            );
            if (picked == null || !context.mounted) return;
            final cur = context.read<ExportBloc>().state.options;
            _update(cur.copyWith(pixelWidth: picked.size?.width, pixelHeight: picked.size?.height));
          },
        ),
        const SizedBox(height: Space.x3),
      ],
      if (ExportDocument.canShrink(s.document, o)) ...[
        _SettingRow(
          title: l.shareMaxSize,
          hint: l.shareMaxSizeHint,
          value: maxSizeLabel(context, o.maxBytes),
          onTap: () async {
            final picked = await showMaxSizeSheet(context, o.maxBytes, photo: photo);
            if (picked == null || !context.mounted) return;
            final cur = context.read<ExportBloc>().state.options;
            _update(cur.copyWith(maxBytes: picked.bytes, grayscaleToFit: false));
          },
        ),
        const SizedBox(height: Space.x3),
      ],
      // Round 10, P1-6: the same switch as in Settings.
      if (PageFooter.appliesTo(s.document))
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(l.shareFooter, style: context.text.titleSmall?.copyWith(fontSize: 14, fontWeight: FontWeight.w800)),
          value: o.footer,
          onChanged: (v) {
            _update(o.copyWith(footer: v));
            unawaited(getIt<PrefsService>().setExportFooter(v));
          },
        ),
      if (!photo) protect,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    return BlocConsumer<ExportBloc, ExportState>(
      listenWhen: (a, b) => a.status != b.status || a.document != b.document || a.prep?.failure != b.prep?.failure,
      listener: (context, s) {
        // Round 11g, P0-32: a page couldn't be enhanced (twice): ask.
        if (s.prep?.failure case final PageEnhanceFailure f) {
          unawaited(_askAboutPage(context, f));
          return;
        }
        // Other pages picked: the name's "(p. 3, 7)" changed.
        if (s.options.fileName != _name.text && s.status is ExportIdle) {
          _name.text = s.options.fileName;
        }
        final st = s.status;
        if (st is ExportDone) {
          if (st.target == ExportTarget.saveToPhone) {
            showSaved(context);
          }
          if (!widget.inline) Navigator.of(context).pop();
        } else if (st is ExportFailed) {
          final f = st.failure;
          context.showSnack(
            f is PermissionFailure
                ? l.errorPermission
                : failureMessage(context, f),
            error: true,
          );
        }
      },
      builder: (context, s) {
        final o = s.options;
        final working = s.status is ExportWorking;
        final prep = s.prep;
        // "Preparing… 2/3 pages" while the file builds in the background;
        // Share stays tappable and waits for it.
        final preparing = prep != null && !prep.ready && prep.done < prep.total;
        final pageCount = s.document.pages.length;
        String formatName(ExportFormat f) => switch (f) {
          ExportFormat.pdf => l.sharePdf,
          ExportFormat.jpg => l.shareJpg,
          ExportFormat.png => l.sharePng,
        };
        final isIdCard = s.document.mode == ScanMode.idCard;
        String formatLabel(ExportFormat f) => isIdCard && f == ExportFormat.jpg ? l.shareImages : formatName(f);
        // Round 11d (design ShareMore): the main screen has only what most
        // people change; everything else is under "More options ›".
        final photo = s.document.mode == ScanMode.photo;
        final main = [
          for (final f in photo ? const [ExportFormat.jpg, ExportFormat.png] : isIdCard ? const [ExportFormat.jpg, ExportFormat.pdf] : const [ExportFormat.pdf, ExportFormat.jpg])
            // U2-13: a password-protected share is a PDF.
            if (!(_protect.value && f == ExportFormat.jpg)) f,
        ];
        bool chosen(ExportFormat f) => !photo && f == ExportFormat.jpg ? o.isImage : o.format == f;
        final summary = [
          if (!o.isImage) _pageSizeShort(context, o.pageSize),
          if (!photo) o.quality == ExportQuality.standard ? l.shareSummaryStandard : qualityLabel(context, o.quality),
          if (ExportDocument.canShrink(s.document, o)) o.maxBytes == null ? l.shareSummaryNoLimit : maxSizeLabel(context, o.maxBytes),
          if (_protect.value) l.exportPasswordProtect,
        ].join(' · ');
        final top = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (final (i, f) in main.indexed) ...[
                  if (i > 0) const SizedBox(width: Space.x2),
                  Expanded(
                    child: OptionCard(
                      height: 64,
                      titleSize: 17,
                      title: formatLabel(f == ExportFormat.jpg && !photo ? ExportFormat.jpg : f),
                      subtitle: f == ExportFormat.pdf ? l.shareOneFile : l.shareImagesCount(pageCount),
                      selected: chosen(f),
                      gated: f == ExportFormat.png && !s.unlocked.contains(PremiumFeature.pngExport),
                      onTap: () => _update(o.copyWith(format: !photo && f == ExportFormat.jpg && o.isImage ? o.format : f)),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Space.x3),
            TextField(
              controller: _name,
              textInputAction: TextInputAction.done,
              style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                labelText: l.shareFileName,
                suffixText: '.${o.extension}',
                suffixStyle: context.text.bodyMedium?.copyWith(color: c.muted, fontWeight: FontWeight.w600),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.borderStrong)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.borderStrong)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.accent, width: 1.5)),
              ),
            ),
            // Round 11, P0-13: "Pages: All (10) ›" / "Pages: 2 of 10".
            if (s.all.pages.length > 1) ...[
              const SizedBox(height: Space.x3),
              _SettingRow(
                title: l.sharePages,
                value: s.somePages ? l.sharePagesSome(pageCount, s.all.pages.length) : l.sharePagesAll(s.all.pages.length),
                onTap: () async {
                  final bloc = context.read<ExportBloc>();
                  _update(bloc.state.options.copyWith(fileName: _name.text));
                  final picked = await showPagePicker(
                    context,
                    s.all.sortedPages,
                    {for (final p in s.document.pages) p.id},
                  );
                  if (picked != null && mounted) bloc.add(ExportPagesChanged(picked));
                },
              ),
            ],
            const SizedBox(height: Space.x3),
            MoreOptionsRow(summary: summary, onTap: () => _openMore(context)),
          ],
        );
        final bottom = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (preparing || working) ...[
              LinearProgressIndicator(
                value: prep == null || prep.done == 0 || prep.ready ? null : prep.done / prep.total,
                borderRadius: Radii.pillR,
              ),
              const SizedBox(height: Space.x2),
              Text(
                !preparing
                    ? l.sharePreparing
                    : ExportDocument.shrinks(s.document, o) && prep.done >= pageCount
                    ? l.shareShrinking
                    : l.sharePreparingPages((prep.done + 1).clamp(1, pageCount), pageCount),
                style: context.text.bodySmall?.copyWith(color: c.muted),
              ),
              const SizedBox(height: Space.x3),
            ],
            if (!preparing && !working && prep != null) ..._result(context, prep, o),
            // V14-G: Email, when the phone has an email app.
            FutureBuilder<bool>(
              future: getIt<ShareService>().email(),
              builder: (context, email) => email.data ?? false
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SecondaryButton(
                        label: l.viewerEmail,
                        icon: AppIcons.mail,
                        dense: true,
                        onPressed: working ? null : () => _go(ExportTarget.email),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: l.shareSaveToPhone,
                    icon: AppIcons.save,
                    dense: true,
                    onPressed: working ? null : () => _go(ExportTarget.saveToPhone),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PrimaryButton(
                    label: l.shareButtonFormat(formatLabel(o.format)),
                    icon: AppIcons.share,
                    loading: working,
                    onPressed: working ? null : () => _go(ExportTarget.share),
                  ),
                ),
              ],
            ),
          ],
        );
        if (widget.inline) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [top, const SizedBox(height: 22), bottom],
          );
        }
        return AppBottomSheet(
          title: l.shareTitle,
          subtitle: '${s.document.title} · ${l.pagesCount(pageCount)}',
          footer: bottom,
          child: top,
        );
      },
    );
  }
}

/// Round 11g, P0-32: "Page 2 couldn't be enhanced. [Retry] [Use without
/// filter]". Never an unfiltered page without asking.
Future<void> _askAboutPage(BuildContext context, PageEnhanceFailure f) async {
  final l = context.l10n;
  final bloc = context.read<ExportBloc>();
  final retry = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AppDialog(
      title: l.sharePageFailed(f.page),
      body: l.sharePageFailedBody,
      primaryLabel: l.commonRetry,
      onPrimary: () => Navigator.of(ctx).pop(true),
      secondaryLabel: l.sharePageWithoutFilter,
      onSecondary: () => Navigator.of(ctx).pop(false),
    ),
  );
  bloc.add(ExportFailedPageChosen(f.pageId, withoutFilter: retry == false));
}

/// Max file size outcome above the buttons: the final size, a readability
/// warning, or why it couldn't fit (with the black and white offer).
List<Widget> _result(BuildContext context, ExportPrep prep, ExportOptions o) {
  final l = context.l10n;
  final c = context.colors;
  final f = prep.failure;
  Widget line(String text, {Color? color, FontWeight? weight}) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x3),
    child: Text(
      text,
      style: context.text.bodySmall?.copyWith(
        color: color ?? c.muted,
        fontWeight: weight,
      ),
    ),
  );
  if (f is ShrinkFailure) {
    return [
      line(
        o.format == ExportFormat.pdf
            ? failureMessage(context, f)
            : l.sharePhotoCantFit(formatBytes(f.targetBytes)),
        color: c.danger,
        weight: FontWeight.w600,
      ),
      if (f.canTryGrayscale)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.x3),
          child: SecondaryButton(
            label: l.shareMakeGrayscale,
            dense: true,
            onPressed: () => context.read<ExportBloc>().add(
              ExportOptionsChanged(o.copyWith(grayscaleToFit: true)),
            ),
          ),
        ),
    ];
  }
  if (prep.bytes == null) return const [];
  return [
    line(
      l.shareReadySize(formatBytes(prep.bytes!)),
      color: c.text,
      weight: FontWeight.w700,
    ),
    if (prep.hardToRead) line(l.shareHardToRead),
  ];
}

/// "Max file size · Under 500 KB ›" (artboard *Export*).
/// A setting that opens its own sheet: title, hint, current value ›
/// (artboard *Export*: Max file size; also Image size for photos).
class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.title,
    required this.value,
    required this.onTap,
    this.hint,
  });
  final String title;
  final String? hint;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.fromLTRB(14, Space.x2, 12, Space.x2),
        decoration: BoxDecoration(
          border: Border.all(color: c.borderStrong),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FitText(
                    title,
                    textAlign: TextAlign.start,
                    style: context.text.titleSmall?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (hint != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      hint!,
                      style: context.text.labelSmall?.copyWith(
                        fontSize: 11,
                        color: c.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: FitText(
                value,
                textAlign: TextAlign.end,
                style: context.text.labelLarge?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: c.accentText,
                ),
              ),
            ),
            const SizedBox(width: 4),
            AppIcon(AppIcons.chevronRight, size: 16, color: c.accentText),
          ],
        ),
      ),
    );
  }
}

/// A page size with a small icon of its shape (round 10, P1-1).
class _PageSizeOption extends StatelessWidget {
  const _PageSizeOption({required this.size, required this.label, required this.selected, required this.onTap, this.hint});
  final PdfPageSize size;
  final String label;
  final String? hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.accentText : c.text;
    return Material(
      color: selected ? c.accentSoft : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? c.accent : c.borderStrong, width: selected ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              SizedBox(width: 22, height: 26, child: CustomPaint(painter: _PageShapePainter(size, fg))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: fg)),
                    if (hint != null)
                      Text(hint!, style: context.text.labelSmall?.copyWith(fontSize: 11, color: c.muted)),
                  ],
                ),
              ),
              if (selected) AppIcon(AppIcons.check, size: 18, color: c.accentText),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageShapePainter extends CustomPainter {
  const _PageShapePainter(this.size, this.color);
  final PdfPageSize size;
  final Color color;

  @override
  void paint(Canvas canvas, Size box) {
    // A4 1 : 1.414, Letter 1 : 1.294; Auto is A4 that fills, Same as scan a
    // freer shape (a receipt).
    final aspect = switch (size) {
      PdfPageSize.letter => 1 / 1.294,
      PdfPageSize.fit => 1 / 1.9,
      _ => 1 / 1.414,
    };
    final h = box.height;
    final w = h * aspect;
    final r = Rect.fromLTWH((box.width - w) / 2, 0, w, h);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), stroke);
    if (size == PdfPageSize.auto) {
      // The image filling the page.
      canvas.drawRect(r.deflate(3), Paint()..color = color.withValues(alpha: 0.35));
    }
  }

  @override
  bool shouldRepaint(covariant _PageShapePainter old) => old.size != size || old.color != color;
}

/// Round 11, P0-13: which pages to share. A grid of the pages with check
/// boxes (all ticked to start), Select all / None, "2 of 10 selected" and
/// Done. Resolves the picked ids, or null when closed without Done.
Future<Set<String>?> showPagePicker(BuildContext context, List<ScanPage> pages, Set<String> selected) =>
    Navigator.of(context, rootNavigator: true).push<Set<String>>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _PagePicker(pages: pages, initial: selected)),
    );

class _PagePicker extends StatefulWidget {
  const _PagePicker({required this.pages, required this.initial});
  final List<ScanPage> pages;
  final Set<String> initial;

  @override
  State<_PagePicker> createState() => _PagePickerState();
}

class _PagePickerState extends State<_PagePicker> {
  late final Set<String> _on = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final all = _on.length == widget.pages.length;
    return AppScaffold(
      topBar: AppTopBar(
        leading: TopBarLeading.close,
        title: l.pagePickerSelected(_on.length, widget.pages.length),
        actions: [
          TopBarTextAction(
            label: l.commonDone,
            onPressed: _on.isEmpty ? null : () => Navigator.of(context).pop(_on),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, 0),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: all ? null : () => setState(() => _on.addAll(widget.pages.map((p) => p.id))),
                    child: FitText(l.homeSelectAll, maxLines: 1),
                  ),
                ),
                const SizedBox(width: Space.x2),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _on.isEmpty ? null : () => setState(_on.clear),
                    child: FitText(l.pagePickerNone, maxLines: 1),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(Space.x4),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 120,
                mainAxisSpacing: Space.x4,
                crossAxisSpacing: Space.x3,
                childAspectRatio: 0.7,
              ),
              itemCount: widget.pages.length,
              itemBuilder: (context, i) {
                final p = widget.pages[i];
                final on = _on.contains(p.id);
                void toggle() => setState(() => on ? _on.remove(p.id) : _on.add(p.id));
                return Semantics(
                  checked: on,
                  label: l.pageOfTotal(i + 1, widget.pages.length),
                  child: GestureDetector(
                    onTap: toggle,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: LayoutBuilder(
                            builder: (_, box) => Center(
                              child: PageThumb(
                                path: p.listImagePath,
                                number: i + 1,
                                selected: on,
                                size: box.maxWidth * 0.86,
                                cacheKey: p.thumbPath,
                                onTap: toggle,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 2,
                          right: 2,
                          child: IgnorePointer(
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: on ? c.accent : c.surface,
                                border: Border.all(color: on ? c.accent : c.borderStrong, width: 1.5),
                              ),
                              child: on ? Icon(Icons.check_rounded, size: 16, color: c.onAccent) : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// "Smaller file" · "Standard" · "Best for printing" (round 11d).
String qualityLabel(BuildContext context, ExportQuality q) => switch (q) {
  ExportQuality.small => context.l10n.shareQualitySmall,
  ExportQuality.standard => context.l10n.shareQualityStandard,
  ExportQuality.high => context.l10n.shareQualityHigh,
};

String _pageSizeShort(BuildContext context, PdfPageSize p) => switch (p) {
  PdfPageSize.auto => context.l10n.sharePageAuto,
  PdfPageSize.a4 => context.l10n.sharePageA4,
  PdfPageSize.letter => context.l10n.sharePageLetter,
  PdfPageSize.fit => context.l10n.sharePageFit,
};
