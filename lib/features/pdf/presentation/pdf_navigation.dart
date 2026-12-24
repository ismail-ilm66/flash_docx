import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/review_prompt.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flash_dox/core/services/shortcut_service.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/documents/domain/usecases/watch_documents.dart';
import 'package:flash_dox/features/documents/presentation/tools/tool_target.dart';
import 'package:flash_dox/features/documents/presentation/widgets/reorder_sheet.dart';
import 'package:flash_dox/features/export/domain/entities/export_options.dart';
import 'package:flash_dox/features/export/domain/usecases/export_document.dart';
import 'package:flash_dox/features/export/presentation/bloc/export_bloc.dart';
import 'package:flash_dox/features/export/presentation/email_share.dart';
import 'package:flash_dox/features/ocr/domain/text_recognizer.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_inbox.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/password_sheets.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_job_sheet.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_text_page.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_viewer_page.dart';
import 'package:flash_dox/features/reduce/presentation/reduce_size_page.dart';
import 'package:flash_dox/features/scanner/data/import_pipeline.dart';
import 'package:flash_dox/features/scanner/data/import_service.dart';
import 'package:flash_dox/features/signature/presentation/pages/sign_document_page.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:fpdart/fpdart.dart' show Either, Unit;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

/// Update 2, U2-08: the PDF tools.
enum PdfTool { merge, split, pages, pageSize, addPassword, removePassword, sign, toImages, toText, imagesToPdf }

/// The PDF tools hub, with [input] already chosen (from the viewer).
Future<void> openPdfToolsHub(BuildContext context, {PdfInput? input}) => context.push(Routes.pdfTools, extra: input);

/// U2-05: "Open a PDF": the system picker, then the viewer.
Future<void> openPdfFromPhone(BuildContext context) async {
  final files = await PdfInbox.pick();
  final f = files?.firstOrNull;
  if (f == null || !context.mounted) return;
  if (f.error != null) {
    context.showSnack(pdfErrorMessage(context, f.error!), error: true);
    return;
  }
  await context.push(Routes.pdfViewer, extra: PdfViewerArgs(input: PdfInput(path: f.path, name: f.name, pages: 0)));
}

/// U2-06: PDFs another app handed us: one opens the viewer (Back returns
/// to that app); several open Merge with them in the list.
Future<void> openInboxDrop(GoRouter router, BuildContext context, InboxDrop drop, {required bool coldStart}) async {
  final good = [for (final f in drop.files) if (f.error == null) f];
  final bad = drop.files.where((f) => f.error != null).firstOrNull;
  if (bad != null && context.mounted) context.showSnack(pdfErrorMessage(context, bad.error!), error: true);
  if (good.isEmpty) {
    if (coldStart) router.go(Routes.home);
    return;
  }
  final inputs = [for (final f in good) PdfInput(path: f.path, name: f.name, pages: 0)];
  if (drop.merge && inputs.length > 1) {
    if (coldStart) router.go(Routes.home);
    unawaited(router.push(Routes.pdfMerge, extra: inputs));
    return;
  }
  final args = PdfViewerArgs(input: inputs.first, fromOutside: true);
  // Cold start: straight to the viewer, no Home under it (U2-06).
  if (coldStart) {
    router.go(Routes.pdfViewer, extra: args);
  } else {
    unawaited(router.push(Routes.pdfViewer, extra: args));
  }
}

/// U2-08: [tool] on [input], or on a file the user chooses first.
Future<void> openPdfTool(BuildContext context, PdfTool tool, PdfInput? input) async {
  if (tool == PdfTool.imagesToPdf) {
    // The import photos flow (U2-08: not a second one).
    context.go(Routes.home);
    ShortcutService.requestImport();
    return;
  }
  if (tool == PdfTool.merge) {
    await context.push(Routes.pdfMerge, extra: [?input]);
    return;
  }
  // Pages and Sign work on a scan itself.
  final scanOnly = input?.scan;
  if (scanOnly != null && (tool == PdfTool.pages || tool == PdfTool.sign)) return _onScan(context, tool, scanOnly);
  var chosen = input ?? await choosePdf(context, scansAsThemselves: tool == PdfTool.pages || tool == PdfTool.sign);
  if (chosen == null || !context.mounted) return;
  if (chosen.scan != null && chosen.path.isEmpty) return _onScan(context, tool, chosen.scan!);
  if (tool == PdfTool.removePassword) return _removePassword(context, chosen);
  chosen = await readyInput(context, chosen);
  if (chosen == null || !context.mounted) return;
  switch (tool) {
    case PdfTool.split:
      await context.push(Routes.pdfSplit, extra: chosen);
    case PdfTool.pages:
      await context.push(Routes.pdfPages, extra: chosen);
    case PdfTool.sign:
      await context.push(Routes.pdfSign, extra: chosen);
    case PdfTool.toImages:
      await context.push(Routes.pdfToImages, extra: chosen);
    case PdfTool.pageSize:
      await _pageSize(context, chosen);
    case PdfTool.addPassword:
      await _addPassword(context, chosen);
    case PdfTool.toText:
      await _toText(context, chosen);
    case PdfTool.merge || PdfTool.removePassword || PdfTool.imagesToPdf:
      break;
  }
}

Future<void> _onScan(BuildContext context, PdfTool tool, ScanDocument scan) async {
  if (tool == PdfTool.sign) return openSignFlow(context, scan.id);
  // U2-12: a scan keeps its images; its page order changes as the
  // viewer's reorder sheet does.
  final ids = await showReorderSheet(context, scan.sortedPages);
  if (ids == null) return;
  await getIt<ReorderPages>()(scan.id, ids);
}

/// A locked [input] without its password asks for it (null: backed out).
Future<PdfInput?> readyInput(BuildContext context, PdfInput input) async {
  if (input.password != null) return input;
  final engine = getIt<PdfEngine>();
  try {
    final info = await engine.info(input.path);
    var ready = input.copyWith(pages: info.pages, size: info.size);
    if (info.locked) {
      if (!context.mounted) return null;
      final pw = await askPdfPassword(context, input.path);
      if (pw == null) return null;
      final checked = await engine.info(input.path, password: pw);
      ready = ready.copyWith(password: pw, pages: checked.pages);
    }
    return ready;
  } on PdfException catch (e) {
    if (context.mounted) context.showSnack(pdfErrorMessage(context, e.error), error: true);
    return null;
  }
}

/// A tool's output into the library ("(2)" on a clash) and on to [open]
/// it in the viewer (the tool screen is replaced, so Back goes to where
/// the user came from).
Future<ScanDocument?> saveToolResult(
  BuildContext context,
  String out, {
  required String title,
  required PdfSource source,
  DocFolder? folder,
  bool open = true,
  bool replace = false,
  String? snack,
  int? pages,
}) async {
  final r = await getIt<PdfLibrary>().save(out, title: title, source: source, folder: folder, move: true, pages: pages);
  if (!context.mounted) return null;
  return r.fold(
    (f) {
      context.showSnack(context.l10n.pdfErrNoSpace, error: true);
      return null;
    },
    (doc) {
      if (snack != null) context.showSnack(snack);
      if (open) {
        if (replace) {
          context.pushReplacement(Routes.viewer(doc.id));
        } else {
          unawaited(context.push(Routes.viewer(doc.id)));
        }
      }
      return doc;
    },
  );
}

// ---------- choosing a file (U2-08) ----------

/// The tool's input: the Flash Dox tab (saved PDFs and scans, newest first)
/// or the Phone tab (the system picker). A scan is made into a PDF with
/// the share settings, unless [scansAsThemselves] (Pages, Sign).
Future<PdfInput?> choosePdf(BuildContext context, {bool scansAsThemselves = false}) async {
  final picked = await AppBottomSheet.show<Object>(context, builder: (_) => const _ChoosePdfSheet());
  if (picked == null || !context.mounted) return null;
  if (picked is InboxFile) {
    if (picked.error != null) {
      context.showSnack(pdfErrorMessage(context, picked.error!), error: true);
      return null;
    }
    return PdfInput(path: picked.path, name: picked.name, pages: 0);
  }
  final doc = picked as ScanDocument;
  if (doc.isPdfFile) return PdfInput.saved(doc);
  if (scansAsThemselves) return PdfInput(path: '', name: doc.title, pages: doc.pages.length, scan: doc);
  return scanAsPdf(context, doc);
}

/// v1.4 B11-2 (Merge): several at once, in the order they were ticked,
/// at most [max]. Scans become PDFs with the share settings; the Phone tab
/// picks several files too.
Future<List<PdfInput>> choosePdfs(BuildContext context, {int max = 20}) async {
  final picked = await AppBottomSheet.show<List<Object>>(context, builder: (_) => _ChoosePdfSheet(max: max));
  final inputs = <PdfInput>[];
  for (final item in picked ?? const <Object>[]) {
    if (!context.mounted) break;
    switch (item) {
      case InboxFile(:final error?):
        context.showSnack(pdfErrorMessage(context, error), error: true);
      case InboxFile(:final path, :final name):
        inputs.add(PdfInput(path: path, name: name, pages: 0));
      case final ScanDocument doc when doc.isPdfFile:
        inputs.add(PdfInput.saved(doc));
      case final ScanDocument doc:
        if (await scanAsPdf(context, doc) case final input?) inputs.add(input);
    }
  }
  return inputs;
}

/// U2-08: a scan as a PDF, with the user's share settings.
Future<PdfInput?> scanAsPdf(BuildContext context, ScanDocument doc) async {
  final l = context.l10n;
  Future<PdfInput> build() async {
    final options = ExportBloc.defaultsFor(getIt<PrefsService>(), doc).copyWith(format: ExportFormat.pdf);
    final r = await getIt<ExportDocument>().prepare(doc, options);
    final file = r.fold((f) => throw const PdfException(PdfError.noSpace), (p) => p.files.first);
    final out = await getIt<PdfLibrary>().workFile(doc.title);
    await file.copy(out);
    return PdfInput(path: out, name: doc.title, pages: doc.pages.length, size: File(out).lengthSync(), scan: doc);
  }

  final r = await runPdfTask<PdfInput>(context, build(), label: (_, _, _) => l.pdfMakingScanPdf);
  return r.value;
}

/// U2-09 / U2-12: photos through the import pipeline (auto crop, the
/// default filter), built into PDF pages with the share settings.
Future<PdfInput?> photosAsPdf(BuildContext context, List<String> paths) async {
  final l = context.l10n;
  final jobs = getIt<ImportPipeline>().start(paths, mode: ScanMode.document);
  final pages = [
    for (final (i, pg) in (await Future.wait(jobs)).indexed)
      if (pg != null) pg.copyWith(order: i),
  ];
  if (pages.isEmpty || !context.mounted) return null;
  final now = DateTime.now();
  final doc = ScanDocument(id: 'photos_${newId()}', title: l.mergePhotos, mode: ScanMode.document, pages: pages, createdAt: now, updatedAt: now);
  final input = await scanAsPdf(context, doc);
  return input?.copyWith(name: l.mergePhotos);
}

/// The photo picker (or the camera, [camera]), then [photosAsPdf].
Future<PdfInput?> pickPhotosAsPdf(BuildContext context, {bool camera = false}) async {
  final List<String> paths;
  if (camera) {
    final shot = await getIt<ImagePicker>().pickImage(source: ImageSource.camera);
    paths = [?shot?.path];
  } else {
    final r = await getIt<ImportService>().fromGallery();
    if (!context.mounted) return null;
    paths = r.fold((f) {
      if (f is! CancelledFailure) context.showSnack(failureMessage(context, f), error: true);
      return const <String>[];
    }, (p) => p);
  }
  if (paths.isEmpty || !context.mounted) return null;
  return photosAsPdf(context, paths);
}

class _ChoosePdfSheet extends StatefulWidget {
  const _ChoosePdfSheet({this.max});

  /// B11-2: several items, up to [max], returned as a list in tick order;
  /// null picks one.
  final int? max;

  @override
  State<_ChoosePdfSheet> createState() => _ChoosePdfSheetState();
}

class _ChoosePdfSheetState extends State<_ChoosePdfSheet> {
  bool _phone = false;

  /// B11-2: the ticked items, in tick order.
  final _ticked = <ScanDocument>[];

  bool get _multiple => widget.max != null;

  Future<void> _pick() async {
    final files = await PdfInbox.pick(multiple: _multiple);
    if (files == null || files.isEmpty || !mounted) return;
    Navigator.of(context).pop(_multiple ? files.take(widget.max!).toList() : files.first);
  }

  void _tap(ScanDocument d) {
    if (!_multiple) {
      Navigator.of(context).pop(d);
      return;
    }
    setState(() {
      final at = _ticked.indexWhere((t) => t.id == d.id);
      if (at >= 0) {
        _ticked.removeAt(at);
      } else if (_ticked.length < widget.max!) {
        _ticked.add(d);
      }
    });
  }

  int? _order(ScanDocument d) {
    final at = _ticked.indexWhere((t) => t.id == d.id);
    return at < 0 ? null : at + 1;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AppBottomSheet(
      title: _multiple ? l.pdfChooseFilesTitle : l.pdfChooseTitle,
      footer: _multiple && !_phone
          ? PrimaryButton(
              label: l.pdfAddFiles(_ticked.length),
              onPressed: _ticked.isEmpty ? null : () => Navigator.of(context).pop(List<Object>.of(_ticked)),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedPills<bool>(
            values: const [false, true],
            selected: _phone,
            labelOf: (v) => v ? l.pdfTabPhone : l.pdfTabFlashDox,
            onChanged: (v) => setState(() => _phone = v),
          ),
          const SizedBox(height: Space.x4),
          if (_phone) ...[
            Text(l.pdfPhoneBody, style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
            const SizedBox(height: Space.x4),
            PrimaryButton(label: l.pdfPhoneButton, icon: AppIcons.fileOpen, onPressed: _pick),
          ] else
            StreamBuilder<List<ScanDocument>>(
              stream: getIt<WatchDocuments>()(),
              builder: (context, snap) {
                final docs = [
                  for (final d in snap.data ?? const <ScanDocument>[])
                    if (d.isPdfFile || d.pages.isNotEmpty) d,
                ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
                if (snap.hasData && docs.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.x6),
                    child: Text(l.pdfNoDocuments, textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: context.colors.muted)),
                  );
                }
                return Column(
                  children: [
                    for (final d in docs.take(40))
                      DocumentTile(
                        document: d,
                        compact: true,
                        selecting: _multiple,
                        selected: _order(d) != null,
                        order: _order(d),
                        onTap: () => _tap(d),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

// ---------- quick tools (sheets) ----------

/// U2-11: A4 · Letter · Legal · Fit each page, then a new file.
Future<void> _pageSize(BuildContext context, PdfInput input) async {
  final l = context.l10n;
  final size = await AppBottomSheet.show<String>(
    context,
    builder: (ctx) => AppBottomSheet(
      title: l.pageSizeTitle,
      subtitle: l.pageSizeHint,
      child: Column(
        children: [
          for (final (key, label) in [('a4', l.pageSizeA4), ('letter', l.pageSizeLetter), ('legal', l.pageSizeLegal)])
            SheetAction(label: label, leading: const AppIcon(AppIcons.pageSize), onTap: () => Navigator.of(ctx).pop(key)),
          SheetAction(label: l.pageSizeFit, leading: const AppIcon(AppIcons.autoEdges), onTap: () => Navigator.of(ctx).pop('fit')),
        ],
      ),
    ),
  );
  if (size == null || !context.mounted) return;
  final suffix = switch (size) {
    'letter' => l.pageSizeLetter,
    'legal' => l.pageSizeLegal,
    'fit' => l.pageSizeFit,
    _ => l.pageSizeA4,
  };
  final title = PdfLibrary.withSuffix(input.name, suffix);
  final out = await getIt<PdfLibrary>().workFile(title);
  if (!context.mounted) return;
  final job = getIt<PdfEngine>().pageSize(input.path, size: size, out: out, password: input.password, inPages: input.pages);
  final r = await runPdfJob(context, job, label: (c, d, t) => c.l10n.pdfProgressSaving(d, t));
  if (r.value == null || !context.mounted) return;
  await saveToolResult(context, out, title: title, source: PdfSource.resized, folder: input.document?.folder);
}

/// U2-13: a copy locked with a new password (AES-256), saved as
/// "… – locked". The password is never stored or logged.
Future<void> _addPassword(BuildContext context, PdfInput input) async {
  final l = context.l10n;
  final pw = await askNewPdfPassword(context);
  if (pw == null || !context.mounted) return;
  final title = PdfLibrary.withSuffix(input.name, l.pdfSuffixLocked);
  final out = await getIt<PdfLibrary>().workFile(title);
  if (!context.mounted) return;
  final job = getIt<PdfEngine>().lock(input.path, newPassword: pw, out: out, password: input.password, inPages: input.pages);
  final r = await runPdfJob(context, job, label: (c, _, _) => c.l10n.pdfProgressWorking);
  if (r.value == null || !context.mounted) return;
  // A locked file can't be counted without its password; this one is known.
  await saveToolResult(context, out, title: title, source: PdfSource.locked, folder: input.document?.folder, pages: input.pages);
}

/// U2-14: needs the current password; saves an unlocked copy. A file
/// without a password (owner restrictions only) is left alone.
Future<void> _removePassword(BuildContext context, PdfInput input) async {
  final l = context.l10n;
  final engine = getIt<PdfEngine>();
  final PdfInfo info;
  try {
    info = await engine.info(input.path);
  } on PdfException catch (e) {
    if (context.mounted) context.showSnack(pdfErrorMessage(context, e.error), error: true);
    return;
  }
  if (!context.mounted) return;
  if (!info.locked) {
    context.showSnack(l.pdfErrNotLocked);
    return;
  }
  final pw = input.password ??
      await askPdfPassword(context, input.path, title: l.pdfRemovePasswordTitle, body: l.pdfRemovePasswordBody, action: l.pdfRemovePasswordTitle);
  if (pw == null || !context.mounted) return;
  final title = PdfLibrary.withSuffix(input.name, l.pdfSuffixUnlocked);
  final out = await getIt<PdfLibrary>().workFile(title);
  if (!context.mounted) return;
  final r = await runPdfJob(context, engine.unlock(input.path, password: pw, out: out, inPages: info.pages), label: (c, _, _) => c.l10n.pdfProgressWorking);
  if (r.value == null || !context.mounted) return;
  await saveToolResult(context, out, title: title, source: PdfSource.unlocked, folder: input.document?.folder);
}

/// U2-15: each page's text (PdfBox); a page with under 20 characters is a
/// scanned page: drawn at 200 dpi and read with ML Kit. Pages joined with
/// "— Page 3 —" lines, into the Text screen.
Future<void> _toText(BuildContext context, PdfInput input) async {
  final l = context.l10n;
  final engine = getIt<PdfEngine>();
  final progress = StreamController<PdfProgress>.broadcast();
  final watch = Stopwatch()..start();
  var cancelled = false;
  PdfJob<List<String>>? job;
  var ocrPages = 0;

  Future<String> run() async {
    job = engine.text(input.path, password: input.password, inPages: input.pages);
    job!.progress.listen(progress.add);
    final pages = [...await job!.result];
    final scanned = [for (var i = 0; i < pages.length; i++) if (pages[i].trim().length < 20) i];
    if (scanned.isNotEmpty) {
      var path = input.path;
      String? decrypted;
      if (input.password != null) {
        decrypted = await getIt<PdfLibrary>().workFile('text');
        await engine.decrypt(input.path, password: input.password!, out: decrypted);
        path = decrypted;
      }
      final sizes = await engine.sizes(path);
      final dir = p.dirname(await getIt<PdfLibrary>().workFile('ocr'));
      try {
        for (final (n, i) in scanned.indexed) {
          if (cancelled) throw const PdfException(PdfError.cancelled);
          progress.add((done: n + 1, total: scanned.length));
          final w = (sizes[i].width / 72 * 200).round().clamp(600, 2400);
          final jpg = p.join(dir, 'p$i.jpg');
          await engine.render(path, i, width: w, out: jpg, quality: 90);
          final text = await getIt<TextRecognizer>().read(jpg);
          text.fold((_) {}, (t) => pages[i] = t);
          ocrPages++;
          await File(jpg).delete();
        }
      } finally {
        await engine.closeRenderer(path);
        if (decrypted != null) unawaited(File(decrypted).delete().catchError((_) => File(decrypted!)));
      }
    }
    return [
      for (var i = 0; i < pages.length; i++)
        if (pages.length > 1) '${l.toTextPage(i + 1)}\n${pages[i].trim()}' else pages[i].trim(),
    ].join('\n\n');
  }

  final r = await runPdfTask<String>(
    context,
    run(),
    label: (c, d, t) => c.l10n.pdfProgressReading(d, t),
    progress: progress.stream,
    cancel: () async {
      cancelled = true;
      await job?.cancel();
    },
  );
  unawaited(progress.close());
  if (ocrPages > 0) {
    PdfEngine.log('totext', inFiles: [input.path], inPages: input.pages, ms: watch.elapsedMilliseconds, result: r.error == null ? 'ok' : 'error:${r.error!.name}', extra: {'ocr_pages': ocrPages});
  }
  final text = r.value;
  if (text == null || !context.mounted) return;
  await context.push(Routes.pdfText, extra: PdfTextArgs(title: input.name, text: text));
}

/// Update 2: the PDF at [path] to the share sheet (or WhatsApp), as
/// "[name].pdf" (a copy in the export folder, so the name is the one the
/// other app shows).
Future<void> sharePdfFile(BuildContext context, String path, String name, {ShareTarget to = ShareTarget.share}) async {
  final out = File(getIt<FileStore>().exportPath('pdf_${newId()}/${PdfLibrary.safeName(name)}.pdf'));
  await out.parent.create(recursive: true);
  final f = await File(path).copy(out.path);
  if (!context.mounted) return;
  final share = getIt<ShareService>();
  final Either<Failure, Unit> r;
  if (to == ShareTarget.email) {
    // V14-G: "Too large for email" first when it's over 20 MB.
    r = await emailPdfFile(context, f, name);
  } else {
    r = to == ShareTarget.whatsapp ? await share.sendToWhatsApp([f]) : await share.shareFiles([f], subject: name);
  }
  // WhatsApp and the email app read the file after we return.
  if (to == ShareTarget.share) unawaited(f.parent.delete(recursive: true).then((_) {}, onError: (_) {}));
  // B1-2: email falls back to the Share sheet with its own notice.
  if (r.getLeft().toNullable() case final failure? when to == ShareTarget.whatsapp && failure is! CancelledFailure && context.mounted) {
    context.showSnack(context.l10n.pdfErrDamaged, error: true);
  }
}

/// Update 2: a Home tool (Sign, Reduce size's Max file size, Extract
/// text) on a PDF file from the library.
Future<void> openPdfDocumentTool(BuildContext context, ToolTarget tool, ScanDocument doc) async {
  final input = PdfInput.saved(doc);
  switch (tool) {
    case ToolTarget.sign:
      await openPdfTool(context, PdfTool.sign, input);
    case ToolTarget.extractText:
      await openPdfTool(context, PdfTool.toText, input);
    case ToolTarget.shrink:
      await context.push(Routes.reduce, extra: ReducePdf(doc.pdf!.path));
  }
}
