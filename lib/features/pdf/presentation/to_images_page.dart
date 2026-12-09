import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/save_service.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/page_ranges.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_job_sheet.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

/// Update 2, U2-15: PDF to images. All pages (or some), Standard 150 dpi
/// or High 200 dpi; one page at a time (JPG q90), into a new image
/// document in Flash Dox, with Save to gallery offered after.
class ToImagesPage extends StatefulWidget {
  const ToImagesPage({required this.input, super.key});

  final PdfInput input;

  @override
  State<ToImagesPage> createState() => _ToImagesPageState();
}

class _ToImagesPageState extends State<ToImagesPage> {
  final _field = TextEditingController();
  bool _all = true;
  bool _high = false;
  bool _working = false;

  int get _total => widget.input.pages;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  RangeResult get _parsed => parsePageRanges(_field.text, _total);

  List<int> get _pages => _all ? [for (var i = 0; i < _total; i++) i] : switch (_parsed) {
        RangeOk(:final pages) => pages,
        _ => const [],
      };

  Future<void> _convert() async {
    final l = context.l10n;
    final input = widget.input;
    final pages = _pages;
    final engine = getIt<PdfEngine>();
    final dpi = _high ? 200 : 150;
    final progress = StreamController<PdfProgress>.broadcast();
    final watch = Stopwatch()..start();
    var cancelled = false;
    setState(() => _working = true);

    Future<List<String>> run() async {
      final dir = Directory(p.join(getIt<PdfLibrary>().work.path, 'img_${newId()}'));
      await dir.create(recursive: true);
      var path = input.path;
      if (input.password != null) {
        path = p.join(dir.path, 'unlocked.pdf');
        await engine.decrypt(input.path, password: input.password!, out: path);
      }
      final sizes = await engine.sizes(path);
      final out = <String>[];
      try {
        for (final (n, i) in pages.indexed) {
          if (cancelled) throw const PdfException(PdfError.cancelled);
          progress.add((done: n + 1, total: pages.length));
          final w = (sizes[i].width / 72 * dpi).round().clamp(300, 3400);
          final jpg = p.join(dir.path, 'page_${i + 1}.jpg');
          await engine.render(path, i, width: w, out: jpg, quality: 90);
          out.add(jpg);
        }
      } finally {
        await engine.closeRenderer(path);
      }
      return out;
    }

    final r = await runPdfTask<List<String>>(
      context,
      run(),
      label: (c, d, t) => c.l10n.pdfProgressConverting(d, t),
      progress: progress.stream,
      cancel: () async => cancelled = true,
    );
    unawaited(progress.close());
    PdfEngine.log(
      'toimg',
      inFiles: [input.path],
      inPages: _total,
      outPages: r.value?.length,
      ms: watch.elapsedMilliseconds,
      result: r.error == null ? 'ok' : (r.error == PdfError.cancelled ? 'cancel' : 'error:${r.error!.name}'),
      extra: {'dpi': dpi},
    );
    if (mounted) setState(() => _working = false);
    final images = r.value;
    if (images == null || !mounted) return;
    final doc = await getIt<CreateDocument>()(
      mode: ScanMode.document,
      title: input.name,
      pages: [
        for (final (i, img) in images.indexed)
          ScanPage(id: newId(), documentId: '', originalPath: img, edits: const PageEdits(filter: FilterType.original), order: i),
      ],
    );
    if (!mounted) return;
    doc.fold(
      (f) => context.showSnack(failureMessage(context, f), error: true),
      (d) {
        final messenger = ScaffoldMessenger.of(context);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(l.toImagesDone(images.length)),
              duration: const Duration(seconds: 6),
              persist: false, // Flutter keeps snacks with an action open otherwise.
              action: SnackBarAction(
                label: l.toImagesSaveGallery,
                onPressed: () async {
                  final saved = await getIt<SaveService>().saveImages([for (final pg in d.sortedPages) File(pg.originalPath)]);
                  messenger.showSnackBar(
                    SnackBar(content: Text(saved.isRight() ? l.pmImagesSaved(d.pages.length) : l.pdfErrNoSpace)),
                  );
                },
              ),
            ),
          );
        context.pushReplacement(Routes.viewer(d.id));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final count = _pages.length;
    final err = _all || _field.text.isEmpty
        ? null
        : switch (_parsed) {
            RangeMissingPage(:final page) => l.splitBadPage(page, _total),
            RangeBadInput() => l.splitHint,
            RangeOk() => null,
          };
    return AppScaffold(
      topBar: AppTopBar(title: l.toImagesTitle, subtitle: widget.input.name),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, Space.x6),
        children: [
          SectionLabel(l.pdfInfoPages, padding: const EdgeInsets.only(bottom: Space.x2)),
          SegmentedPills<bool>(
            values: const [true, false],
            selected: _all,
            labelOf: (v) => v ? l.toImagesAll : l.toImagesSome,
            onChanged: (v) => setState(() => _all = v),
          ),
          if (!_all) ...[
            const SizedBox(height: Space.x3),
            TextField(
              controller: _field,
              autofocus: true,
              keyboardType: TextInputType.phone,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: l.splitHint, errorText: err, errorMaxLines: 2),
            ),
          ],
          const SizedBox(height: Space.x6),
          SectionLabel(l.toImagesQuality, padding: const EdgeInsets.only(bottom: Space.x2)),
          SegmentedPills<bool>(
            values: const [false, true],
            selected: _high,
            labelOf: (v) => v ? l.toImagesHigh : l.toImagesStandard,
            onChanged: (v) => setState(() => _high = v),
          ),
        ],
      ),
      bottomBar: DecoratedBox(
        decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.border))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x4),
            child: PrimaryButton(
              label: l.toImagesButton(count),
              icon: AppIcons.image,
              loading: _working,
              onPressed: count == 0 || err != null || _working ? null : _convert,
            ),
          ),
        ),
      ),
    );
  }
}
