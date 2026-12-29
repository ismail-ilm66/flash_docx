import 'dart:io';

import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/utils/bytes.dart';
import 'package:flash_dox/core/utils/date_format.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/shared/widgets/app_icon.dart';
import 'package:flash_dox/shared/widgets/app_icons.dart';
import 'package:flash_dox/shared/widgets/page_thumb.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Home / search row: thumb, title, one meta line ("Other · 4 pages ·
/// 1.6 MB · Today · 1:19 PM", round 11, R2-06), ⋮. [compact] (the "Pick a document" sheet)
/// is the same row without ⋮ or selection.
class DocumentTile extends StatelessWidget {
  const DocumentTile({
    required this.document,
    required this.onTap,
    super.key,
    this.onMore,
    this.compact = false,
    this.onLongPress,
    this.selecting = false,
    this.selected = false,
    this.highlight = false,
    this.order,
  });

  final ScanDocument document;
  final VoidCallback onTap;
  final VoidCallback? onMore;
  final bool compact;

  /// Round 10, P1-5: long-press starts selecting; while [selecting], a
  /// checkbox replaces ⋮.
  final VoidCallback? onLongPress;
  final bool selecting;
  final bool selected;

  /// v1.4 R3, V14-K: a PDF just saved, tinted for 2 s.
  final bool highlight;

  /// v1.4 B11-2: a ticked row's place in the selection (1, 2, 3…), shown
  /// in its box instead of the tick.
  final int? order;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = context.l10n;
    final d = document;
    final cover = d.cover;
    final isCard = d.mode == ScanMode.idCard || d.mode == ScanMode.passport;
    // Update 2, U2-18: a PDF file shows its first page, drawn when it was
    // added (next to the file).
    final pdfThumb = d.pdf == null ? null : p.join(p.dirname(d.pdf!.path), 'thumb.jpg');
    // Round 11: the date joins the meta line.
    // R2-01: a cover whose images were lost shows its crop while they are
    // made again ("Preparing…"); the thumbnail box is too small for a chip.
    final preparing = FileStore.isCropStandIn(cover?.thumbPath);
    final meta = [documentMeta(context, d), _when(context, d.updatedAt), if (preparing) l.pagePreparing].join(' · ');
    final ticked = selecting && selected;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedContainer(
        duration: Motion.slow,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          // Round 11, P0-2: selected rows get an amber tint.
          color: ticked || highlight ? c.accentSoft : c.accentSoft.withValues(alpha: 0),
          border: Border(bottom: BorderSide(color: c.border)),
        ),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
            Container(
              width: 52,
              height: 64,
              decoration: BoxDecoration(
                color: c.surface2,
                borderRadius: Radii.smR,
              ),
              alignment: Alignment.center,
              // A locked PDF has no thumbnail (its pages need the password).
              child: d.pdf?.locked ?? false
                  ? AppIcon(AppIcons.lock, size: 22, color: c.muted)
                  : SizedBox(
                      width: isCard ? 42 : 36,
                      height: isCard ? 27 : 48,
                      // R2-09: a PDF's thumbnail is written after its row.
                      child: ValueListenableBuilder<int>(
                        valueListenable: FileStore.pdfThumbs,
                        builder: (context, _, _) => pdfThumb != null && !File(pdfThumb).existsSync()
                            ? Center(child: AppIcon(AppIcons.pdf, size: 22, color: c.muted))
                            : PageImage(
                          path: pdfThumb ?? _shown(cover),
                          cacheKey: pdfThumb ?? cover?.thumbPath ?? cover?.processedPath,
                          cacheWidth: 120,
                          radius: isCard ? 4 : 3,
                        ),
                      ),
                    ),
            ),
                // v1.4 B2-2: a small yellow sparkle on a Flash Magic document.
                if (d.magic)
                  Positioned(
                    top: -4,
                    left: -4,
                    child: Container(
                      key: const ValueKey('magic-badge'),
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: c.bg, width: 1.5)),
                      alignment: Alignment.center,
                      child: AppIcon(AppIcons.sparkle, size: 11, color: c.onAccent),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d.title,
                    style: context.text.titleSmall?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    meta,
                    style: context.text.bodySmall?.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            if (selecting)
              // Filled amber when ticked, an empty grey box when not.
              Semantics(
                checked: selected,
                child: SizedBox(
                  width: Sizes.tap,
                  height: Sizes.tap,
                  child: Center(
                    child: AnimatedContainer(
                      duration: Motion.fast,
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: selected ? c.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: selected ? c.accent : c.muted, width: 1.6),
                      ),
                      child: !selected
                          ? null
                          : order != null
                          ? Center(
                              child: Text(
                                '$order',
                                style: context.text.labelMedium?.copyWith(color: c.onAccent, fontWeight: FontWeight.w800, height: 1),
                              ),
                            )
                          : Icon(Icons.check_rounded, size: 16, color: c.onAccent),
                    ),
                  ),
                ),
              )
            else if (onMore != null)
              IconButton(
                onPressed: onMore,
                icon: AppIcon(AppIcons.more, size: 20, color: c.muted),
                tooltip: l.commonMore,
              ),
          ],
        ),
      ),
    );
  }
}

/// The cover's thumbnail, else its display image if only that is there.
String? _shown(ScanPage? cover) {
  final thumb = cover?.thumbPath;
  if (thumb != null && File(thumb).existsSync()) return thumb;
  return cover?.processedPath ?? thumb;
}

/// R2-06: "Today · 1:19 PM", "Yesterday · 9:30 PM", "10 Dec · 9:30 PM",
/// "10 Dec 2025", in the phone's 12 / 24 hour setting.
String _when(BuildContext context, DateTime d) {
  final l = context.l10n;
  return DateFmt.recent(d, use24: MediaQuery.alwaysUse24HourFormatOf(context), today: l.dateToday, yesterday: l.dateYesterday);
}

String folderLabel(BuildContext context, DocFolder f) {
  final l = context.l10n;
  return switch (f) {
    DocFolder.bills => l.folderBills,
    DocFolder.ids => l.folderIds,
    DocFolder.education => l.folderEducation,
    DocFolder.receipts => l.folderReceipts,
    DocFolder.office => l.folderOffice,
    DocFolder.photos => l.folderPhotos,
    DocFolder.other => l.folderOther,
  };
}

/// "Bills · 2 pages · 840 KB", "IDs · ID card · 2 sides" (feature 3).
String documentMeta(BuildContext context, ScanDocument d) {
  final l = context.l10n;
  final folder = folderLabel(context, d.folder);
  // Update 2, U2-18: "Imported PDF · 12 pages · Locked".
  if (d.pdf case final pdf?) {
    final kind = switch (pdf.source) {
      PdfSource.imported => l.pdfMetaImported,
      PdfSource.merged => l.pdfMetaMerged,
      PdfSource.split => l.pdfMetaSplit,
      _ => l.pdfMetaPdf,
    };
    // A file locked when it came in can't be counted without its password.
    return [kind, if (pdf.pageCount > 0) l.pagesCount(pdf.pageCount), if (pdf.locked) l.pdfMetaLocked].join(' · ');
  }
  if (d.mode != ScanMode.document) {
    final n = d.pages.length;
    // Round 10, P1-8: passport photos are kept as a "Photo sheet".
    if (d.mode == ScanMode.photo) return '$folder · ${l.photoSheetType}';
    return '$folder · ${modeLabel(context, d.mode)} · ${d.mode == ScanMode.idCard ? l.sidesCount(n) : l.pagesCount(n)}';
  }
  // v1.4 B2-2: "Flash Magic · 10 pages · 3.1 MB" until it's edited.
  return [if (d.magic) l.magicToggle else folder, l.pagesCount(d.pages.length), if (d.sizeBytes > 0) formatBytes(d.sizeBytes)].join(' · ');
}

String modeLabel(BuildContext context, ScanMode m) {
  final l = context.l10n;
  return switch (m) {
    ScanMode.document => l.modeDocument,
    ScanMode.idCard => l.modeIdCard,
    ScanMode.passport => l.modePassport,
    ScanMode.photo => l.modePhoto,
  };
}

String activityLabel(BuildContext context, ActivityType t) {
  final l = context.l10n;
  return switch (t) {
    ActivityType.created => l.activityCreated,
    ActivityType.edited => l.activityEdited,
    ActivityType.sharedPdf => l.activitySharedPdf,
    ActivityType.sharedImages => l.activitySharedImages,
    ActivityType.savedToPhone => l.activitySavedToPhone,
    ActivityType.textCopied => l.activityTextCopied,
    ActivityType.printLayout => l.activityPrintLayout,
    ActivityType.signed => l.activitySigned,
    ActivityType.photoSheet => l.activityPhotoSheet,
  };
}

String filterLabel(BuildContext context, FilterType f) {
  final l = context.l10n;
  return switch (f) {
    FilterType.original => l.filterOriginal,
    FilterType.auto => l.filterAuto,
    FilterType.colorBoost => l.filterColorBoost,
    FilterType.grayscale => l.filterGrayscale,
    FilterType.idColor => l.filterIdColor,
    FilterType.bwPrint => l.filterBwPrint,
    FilterType.fdMagic => l.filterFdMagic,
  };
}
