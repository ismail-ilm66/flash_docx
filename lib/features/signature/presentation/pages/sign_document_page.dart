import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_theme.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/editor/data/services/preview_cache.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_job_sheet.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_navigation.dart';
import 'package:flash_dox/features/signature/data/signature_store.dart';
import 'package:flash_dox/features/signature/presentation/widgets/ink.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

/// Opens Sign a document; the first time, My signature comes first.
Future<void> openSignFlow(BuildContext context, String documentId, {String? pageId}) async {
  if (!getIt<SignatureStore>().saved.value) {
    final made = await context.push<bool>(Routes.signature);
    if (made != true || !context.mounted) return;
  }
  await context.push(Routes.sign(documentId, pageId: pageId));
}

/// "05 Nov 2026".
String dateStampText(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
}

/// The date stamp as a transparent PNG in the app's font, so it's placed,
/// inked and exported exactly like a signature.
Future<Uint8List> renderDateStamp(String text) async {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: const TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 72, fontWeight: FontWeight.w600, color: Colors.black),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  const pad = 8.0;
  final rec = ui.PictureRecorder();
  tp.paint(Canvas(rec), const Offset(pad, pad));
  final img = await rec.endRecording().toImage((tp.width + pad * 2).ceil(), (tp.height + pad * 2).ceil());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  tp.dispose();
  return data!.buffer.asUint8List();
}

/// [base] with [overlays] in their inks, as a PNG: what the viewer shows
/// for a just-signed page until its merged image is made (round 11b, F3).
Future<Uint8List> composeSigned(String base, List<PageOverlay> overlays) async {
  Future<ui.Image> decode(String path) async {
    final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  final page = await decode(base);
  final w = page.width.toDouble();
  final h = page.height.toDouble();
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)..drawImage(page, Offset.zero, Paint());
  for (final o in overlays) {
    final img = await decode(o.imagePath);
    final color = inkColor(o.ink);
    final box = Rect.fromLTWH(o.left * w, o.top * h, o.width * w, o.height * h);
    // BoxFit.contain, like the on-screen box; turned around its centre
    // (round 11d, P1-16).
    final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    final fit = applyBoxFit(BoxFit.contain, src.size, box.size);
    canvas
      ..save()
      ..translate(box.center.dx, box.center.dy)
      ..rotate(o.rotation * math.pi / 180)
      ..translate(-box.center.dx, -box.center.dy);
    final dst = Alignment.center.inscribe(fit.destination, box);
    canvas.drawImageRect(
      img,
      src,
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = color == null ? null : ColorFilter.mode(color, BlendMode.srcIn),
    );
    canvas.restore();
    img.dispose();
  }
  final out = await rec.endRecording().toImage(page.width, page.height);
  page.dispose();
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  out.dispose();
  return data!.buffer.asUint8List();
}

Future<Size> _pngSize(String path) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  final frame = await codec.getNextFrame();
  final size = Size(frame.image.width.toDouble(), frame.image.height.toDouble());
  frame.image.dispose();
  codec.dispose();
  return size;
}

/// Sign a document (feature 4, artboard *Sign document*): place the saved
/// signature and date stamps on the pages. Overlays live in each page's
/// edits; Done saves them, the viewer re-renders, the export composites.
class SignDocumentPage extends StatefulWidget {
  const SignDocumentPage({required this.documentId, super.key, this.initialPageId, this.pdf});

  /// Update 2, U2-16: signing a PDF file. Its pages are drawn by the PDF
  /// engine, [documentId] is a scratch id for the overlay files, and Done
  /// stamps the overlays into a new file "… – signed".
  factory SignDocumentPage.pdf(PdfInput input, {Key? key}) => SignDocumentPage(documentId: 'pdfsign_${newId()}', pdf: input, key: key);

  final String documentId;
  final String? initialPageId;
  final PdfInput? pdf;

  @override
  State<SignDocumentPage> createState() => _SignDocumentPageState();
}

class _SignDocumentPageState extends State<SignDocumentPage> {
  final SignatureStore _store = getIt<SignatureStore>();
  final FileStore _files = getIt<FileStore>();

  ScanDocument? _doc;
  int _index = 0;

  /// Working copy of each page's overlays.
  final Map<String, List<PageOverlay>> _overlays = {};

  /// The page without overlays, and its aspect (width / height).
  final Map<String, String> _base = {};
  final Map<String, double> _aspect = {};

  String? _selected;
  late InkColor _ink = _store.defaultInk;
  bool _saving = false;

  /// Overlay files created on this screen; deleted again if not saved.
  final Set<String> _created = {};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// U2-16: the PDF to draw from (an unlocked copy for a locked one) and
  /// its page sizes.
  String? _pdfDraw;
  List<Size> _pdfSizes = const [];

  Future<ScanDocument?> _loadPdf(PdfInput input) async {
    final engine = getIt<PdfEngine>();
    try {
      var path = input.path;
      if (input.password != null) {
        path = await getIt<PdfLibrary>().workFile('sign');
        await engine.decrypt(input.path, password: input.password!, out: path);
      }
      _pdfDraw = path;
      _pdfSizes = await engine.sizes(path);
    } on PdfException catch (e) {
      if (mounted) context.showSnack(pdfErrorMessage(context, e.error), error: true);
      return null;
    }
    final now = DateTime.now();
    return ScanDocument(
      id: widget.documentId,
      title: input.name,
      mode: ScanMode.document,
      createdAt: now,
      updatedAt: now,
      pages: [
        for (var i = 0; i < _pdfSizes.length; i++)
          ScanPage(id: 'pdf_$i', documentId: widget.documentId, originalPath: '', edits: const PageEdits(), order: i),
      ],
    );
  }

  int _pdfIndex(ScanPage page) => int.parse(page.id.substring(4));

  Future<void> _load() async {
    final pdf = widget.pdf;
    final doc = pdf != null ? await _loadPdf(pdf) : (await getIt<GetDocument>()(widget.documentId)).toNullable();
    if (pdf != null && doc == null) {
      if (mounted) context.pop();
      return;
    }
    if (!mounted || doc == null) return;
    final pages = doc.sortedPages;
    setState(() {
      _doc = doc;
      _index = math.max(0, pages.indexWhere((p) => p.id == widget.initialPageId));
      for (final pg in pages) {
        _overlays[pg.id] = [...pg.edits.overlays];
      }
    });
    await _ensureBase(pages[_index]);
  }

  ScanPage? get _page => _doc?.sortedPages[_index];

  Future<void> _ensureBase(ScanPage page) async {
    if (_base.containsKey(page.id)) return;
    final draw = _pdfDraw;
    if (draw != null) {
      final i = _pdfIndex(page);
      final out = p.join(p.dirname(await getIt<PdfLibrary>().workFile('signbase')), 'p$i.jpg');
      try {
        await getIt<PdfEngine>().render(draw, i, width: 1200, out: out);
      } on PdfException {
        return;
      }
      if (!mounted) return;
      final s = _pdfSizes[i];
      setState(() {
        _base[page.id] = out;
        _aspect[page.id] = s.width / s.height;
      });
      return;
    }
    final out = _files.signBasePath(page.id, page.originalPath, page.edits);
    if (!File(out).existsSync()) {
      await getIt<ImageProcessor>().render(
        page.originalPath,
        page.edits.copyWith(overlays: const []),
        size: RenderSize.preview,
        outputPath: out,
        jpegQuality: 85,
        priority: JobPriority.interactive,
      );
    }
    final size = await _pngSize(out);
    if (!mounted) return;
    setState(() {
      _base[page.id] = out;
      _aspect[page.id] = size.width / size.height;
    });
  }

  void _goTo(int i) {
    final pages = _doc!.sortedPages;
    if (i < 0 || i >= pages.length) return;
    setState(() {
      _index = i;
      _selected = null;
    });
    unawaited(_ensureBase(pages[i]));
  }

  /// "Sign all pages": a signature is placed and some page has none.
  bool get _canSignAll {
    final pages = _doc?.pages ?? const <ScanPage>[];
    if (pages.length < 2) return false;
    bool signed(ScanPage p) => (_overlays[p.id] ?? const []).any((o) => o.kind == OverlayKind.signature);
    return pages.any(signed) && !pages.every(signed);
  }

  bool get _changed {
    for (final pg in _doc?.pages ?? const <ScanPage>[]) {
      final now = _overlays[pg.id] ?? const [];
      if (now.length != pg.edits.overlays.length) return true;
      for (var i = 0; i < now.length; i++) {
        if (now[i] != pg.edits.overlays[i]) return true;
      }
    }
    return false;
  }

  void _update(PageOverlay o) {
    final page = _page!;
    setState(() => _overlays[page.id] = [for (final x in _overlays[page.id]!) x.id == o.id ? o : x]);
    // Update 2, U2-17: the next stamp of this kind goes here too.
    unawaited(_store.rememberPlacement(o));
  }

  void _remove(String id) {
    final page = _page!;
    setState(() {
      _overlays[page.id] = [..._overlays[page.id]!.where((x) => x.id != id)];
      if (_selected == id) _selected = null;
    });
  }

  /// Adds an overlay [widthFraction] of the page wide, keeping the PNG's
  /// shape, at ([left], [bottom]) in page fractions. Update 2, U2-17: where
  /// the last stamp of this kind was placed (centre, width, turn), when
  /// there is one.
  Future<void> _add(OverlayKind kind, String path, {required double widthFraction, required double left, required double bottom}) async {
    final page = _page!;
    final o = _placed(
      kind,
      path,
      await _pngSize(path),
      _aspect[page.id] ?? 0.707,
      fallback: (width: widthFraction, left: left, bottom: bottom),
    );
    _created.add(path);
    if (!mounted) return;
    setState(() {
      _overlays[page.id] = [..._overlays[page.id]!, o];
      _selected = o.id;
    });
    unawaited(_store.rememberPlacement(o));
  }

  /// A new overlay of [kind] for a page of [pageAspect] (width / height):
  /// at the last placement, else at [fallback]. Its height comes from the
  /// image's shape and the page's, never an old height fraction (it would
  /// stretch on a landscape or Letter page); the box stays inside the page.
  PageOverlay _placed(
    OverlayKind kind,
    String path,
    Size png,
    double pageAspect, {
    required ({double width, double left, double bottom}) fallback,
  }) {
    final last = _store.placementFor(kind);
    final w = (last?.width ?? fallback.width).clamp(0.05, 1.0);
    final h = math.min((w * pageAspect) * png.height / png.width, 1.0);
    final left = last == null ? fallback.left : last.cx - w / 2;
    final top = last == null ? 1 - fallback.bottom - h : last.cy - h / 2;
    return PageOverlay(
      id: newId(),
      kind: kind,
      imagePath: path,
      left: left.clamp(0, 1 - w),
      top: top.clamp(0, math.max(0, 1 - h)),
      width: w,
      height: h,
      rotation: last?.rotation ?? 0,
      ink: kind == OverlayKind.date && _ink == InkColor.original ? InkColor.black : _ink,
    );
  }

  /// Update 2, U2-17: the signature, at its current placement, on every
  /// page that has none yet. Undo for 5 s.
  Future<void> _signAll() async {
    final doc = _doc;
    final page = _page;
    if (doc == null || page == null) return;
    final sel = _overlays[page.id]?.where((o) => o.id == _selected && o.kind == OverlayKind.signature).firstOrNull;
    final source = sel ?? _overlays.values.expand((l) => l).where((o) => o.kind == OverlayKind.signature).lastOrNull;
    if (source == null) return;
    await _store.rememberPlacement(source);
    final png = await _pngSize(source.imagePath);
    final before = {for (final e in _overlays.entries) e.key: [...e.value]};
    var signed = 0;
    for (final pg in doc.sortedPages) {
      if (_overlays[pg.id]!.any((o) => o.kind == OverlayKind.signature)) continue;
      final aspect = await _aspectOf(pg);
      if (!mounted) return;
      final o = _placed(OverlayKind.signature, source.imagePath, png, aspect, fallback: (width: 0.38, left: 0.08, bottom: 0.1))
          .copyWith(ink: source.ink);
      _overlays[pg.id] = [..._overlays[pg.id]!, o];
      signed++;
    }
    if (!mounted) return;
    setState(() {});
    if (signed == 0) return;
    final l = context.l10n;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            l.signSignedPages(doc.pages.where((p) => _overlays[p.id]!.any((o) => o.kind == OverlayKind.signature)).length),
          ),
          duration: const Duration(seconds: 5),
          persist: false, // Flutter keeps snacks with an action open otherwise.
          action: SnackBarAction(
            label: l.commonUndo,
            onPressed: () {
              if (!mounted) return;
              setState(() {
                _overlays
                  ..clear()
                  ..addAll(before);
                _selected = null;
              });
            },
          ),
        ),
      );
  }

  /// [page]'s shape (width / height): known once its picture is drawn, else
  /// read from its saved display image, else drawn now.
  Future<double> _aspectOf(ScanPage page) async {
    final known = _aspect[page.id];
    if (known != null) return known;
    if (_pdfDraw != null) {
      final s = _pdfSizes[_pdfIndex(page)];
      return _aspect[page.id] = s.width / s.height;
    }
    for (final path in [page.thumbPath, page.processedPath]) {
      if (path != null && File(path).existsSync()) {
        final s = await _pngSize(path);
        return _aspect[page.id] = s.width / s.height;
      }
    }
    await _ensureBase(page);
    return _aspect[page.id] ?? 0.707;
  }

  Future<void> _addSignature() async {
    if (!_store.saved.value) {
      final made = await context.push<bool>(Routes.signature);
      if (made != true || !mounted) return;
      setState(() => _ink = _store.defaultInk);
    }
    final path = await _store.adoptInto(widget.documentId);
    await _add(OverlayKind.signature, path, widthFraction: 0.38, left: 0.08, bottom: 0.1);
  }

  Future<void> _addDate() async {
    final png = await renderDateStamp(dateStampText(DateTime.now()));
    final path = await _store.adoptInto(widget.documentId, png: png);
    await _add(OverlayKind.date, path, widthFraction: 0.28, left: 0.6, bottom: 0.11);
  }

  void _setInk(InkColor ink) {
    setState(() => _ink = ink);
    final sel = _overlays[_page?.id]?.where((o) => o.id == _selected).firstOrNull;
    if (sel != null && !(sel.kind == OverlayKind.date && ink == InkColor.original)) _update(sel.copyWith(ink: ink));
  }

  /// U2-16: the overlays stamped into a new PDF, each as a PNG in its ink,
  /// in the box it fills on screen (BoxFit.contain), turned around its
  /// centre. The original's text stays text.
  Future<void> _donePdf(PdfInput input) async {
    final doc = _doc!;
    final stamps = <PdfStamp>[];
    final dir = Directory(p.join(_files.docDir(widget.documentId).path, 'inked'));
    await dir.create(recursive: true);
    for (final pg in doc.sortedPages) {
      final i = _pdfIndex(pg);
      final pageAspect = _pdfSizes[i].width / _pdfSizes[i].height;
      for (final o in _overlays[pg.id]!) {
        final inked = p.join(dir.path, '${o.id}.png');
        final size = await _writeInked(o, inked);
        // The contained image's box, as fractions of the page.
        final boxW = o.width * pageAspect;
        final boxH = o.height;
        final scale = math.min(boxW / size.width, boxH / size.height);
        final w = size.width * scale / pageAspect;
        final h = size.height * scale;
        stamps.add(
          PdfStamp(
            page: i,
            png: inked,
            left: o.left + (o.width - w) / 2,
            top: o.top + (o.height - h) / 2,
            width: w,
            height: h,
            rotation: o.rotation,
          ),
        );
      }
    }
    if (!mounted) return;
    final l = context.l10n;
    final title = PdfLibrary.withSuffix(input.name, l.pdfSuffixSigned);
    final out = await getIt<PdfLibrary>().workFile(title);
    if (!mounted) return;
    final job = getIt<PdfEngine>().stamp(input.path, stamps: stamps, out: out, password: input.password, inPages: _pdfSizes.length);
    final r = await runPdfJob(context, job, label: (c, d, t) => c.l10n.pdfProgressSigning(d, t));
    if (!mounted) return;
    if (r.value == null) {
      setState(() => _saving = false);
      return;
    }
    await _dropScratch();
    if (!mounted) return;
    await saveToolResult(context, out, title: title, source: PdfSource.signed, folder: input.document?.folder, replace: true);
  }

  /// [o]'s picture in its ink, as a PNG at [out]; its pixel size.
  static Future<Size> _writeInked(PageOverlay o, String out) async {
    final codec = await ui.instantiateImageCodec(await File(o.imagePath).readAsBytes());
    final img = (await codec.getNextFrame()).image;
    codec.dispose();
    final color = inkColor(o.ink);
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImage(img, Offset.zero, Paint()..colorFilter = color == null ? null : ColorFilter.mode(color, BlendMode.srcIn));
    final inked = await rec.endRecording().toImage(img.width, img.height);
    final size = Size(img.width.toDouble(), img.height.toDouble());
    img.dispose();
    final data = await inked.toByteData(format: ui.ImageByteFormat.png);
    inked.dispose();
    await File(out).writeAsBytes(data!.buffer.asUint8List());
    return size;
  }

  /// U2-16: the scratch folder of a PDF signing (overlay files, inked PNGs)
  /// and the drawing copies.
  Future<void> _dropScratch() async {
    final draw = _pdfDraw;
    if (draw != null) await getIt<PdfEngine>().closeRenderer(draw);
    try {
      final d = _files.docDir(widget.documentId);
      if (d.existsSync()) await d.delete(recursive: true);
    } on FileSystemException {
      // Cleared with the app's temp files later.
    }
  }

  Future<void> _done() async {
    final doc = _doc!;
    final pdf = widget.pdf;
    if (pdf != null) {
      if (!_changed) return _cancel();
      setState(() => _saving = true);
      return _donePdf(pdf);
    }
    if (!_changed) {
      await _cleanUp(keep: {for (final pg in doc.pages) ...pg.edits.overlays.map((o) => o.imagePath)});
      if (mounted) context.pop();
      return;
    }
    setState(() => _saving = true);
    final changed = [
      for (final pg in doc.pages)
        if (_overlays[pg.id]!.length != pg.edits.overlays.length || !_sameOverlays(_overlays[pg.id]!, pg.edits.overlays))
          // A new preview and thumbnail render with the overlays (in the
          // background isolate, from the viewer); the text doesn't change.
          pg.copyWith(edits: pg.edits.copyWith(overlays: _overlays[pg.id]!), processedPath: null, thumbPath: null),
    ];
    // Round 11b, F3: the viewer shows each signed page at once, drawn here
    // from what's in memory, until its merged image is ready.
    final previews = getIt<PreviewCache>();
    await Future.wait([
      for (final pg in changed)
        if (_base[pg.id] case final base?)
          () async {
            try {
              final out = _files.newCapturePath('signed_${pg.id}_${newId()}').replaceAll('.jpg', '.png');
              await File(out).writeAsBytes(await composeSigned(base, pg.edits.overlays));
              previews.handOff(pg.id, pg.edits, out);
            } on Object catch (e) {
              debugPrint('[sign] quick page: $e');
            }
          }(),
    ]);
    final r = await getIt<UpdatePages>()(changed);
    if (!mounted) return;
    if (r.isLeft()) {
      setState(() => _saving = false);
      context.showSnack(context.l10n.errorGeneric, error: true);
      return;
    }
    await getIt<LogActivity>()(doc.id, ActivityType.signed);
    await _cleanUp(keep: {for (final list in _overlays.values) ...list.map((o) => o.imagePath)});
    if (mounted) context.pop();
  }

  static bool _sameOverlays(List<PageOverlay> a, List<PageOverlay> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Deletes overlay files nothing points to any more.
  Future<void> _cleanUp({required Set<String> keep}) async {
    final dir = Directory(p.join(_files.docDir(widget.documentId).path, 'overlays'));
    if (!dir.existsSync()) return;
    await for (final f in dir.list()) {
      if (f is File && !keep.contains(f.path)) await f.delete();
    }
  }

  Future<void> _cancel() async {
    final doc = _doc;
    if (widget.pdf != null) {
      await _dropScratch();
      if (mounted) context.pop();
      return;
    }
    if (doc != null) {
      await _cleanUp(keep: {for (final pg in doc.pages) ...pg.edits.overlays.map((o) => o.imagePath)});
    }
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final doc = _doc;
    final page = _page;
    final pages = doc?.sortedPages ?? const <ScanPage>[];
    final base = page == null ? null : _base[page.id];
    final overlays = page == null ? const <PageOverlay>[] : _overlays[page.id]!;
    final selected = overlays.where((o) => o.id == _selected).firstOrNull;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) unawaited(_cancel());
      },
      child: AppScaffold(
        topBar: AppTopBar(
          leading: TopBarLeading.close,
          onLeading: _saving ? null : _cancel,
          title: l.signTitle,
          subtitle: pages.length > 1 ? l.pageOfTotal(_index + 1, pages.length) : null,
          actions: [TopBarTextAction(label: l.enhanceDone, onPressed: doc == null || _saving ? null : _done)],
        ),
        body: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: ColoredBox(
                    color: c.stage,
                    child: Column(
                      children: [
                        Expanded(
                          child: base == null
                              ? const Center(child: CircularProgressIndicator())
                              : Padding(
                                  padding: const EdgeInsets.fromLTRB(Space.x6, Space.x5, Space.x6, Space.x3),
                                  child: Center(
                                    child: AspectRatio(
                                      aspectRatio: _aspect[page!.id]!,
                                      child: _PageWithOverlays(
                                        image: base,
                                        overlays: overlays,
                                        selected: _selected,
                                        onSelect: (id) => setState(() => _selected = id),
                                        onChanged: _update,
                                        onRemove: _remove,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: Space.x3),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (pages.length > 1)
                                IconButton(
                                  tooltip: l.signPrevPage,
                                  onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
                                  icon: AppIcon(AppIcons.back, size: 18, color: c.text),
                                ),
                              Flexible(
                                child: Container(
                                  constraints: const BoxConstraints(minHeight: 30),
                                  padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 4),
                                  decoration: BoxDecoration(color: c.chip, borderRadius: Radii.pillR),
                                  child: Center(
                                    widthFactor: 1,
                                    child: FitText(
                                      l.signHint,
                                      style: context.text.labelMedium?.copyWith(fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ),
                              ),
                              if (pages.length > 1)
                                IconButton(
                                  tooltip: l.signNextPage,
                                  onPressed: _index < pages.length - 1 ? () => _goTo(_index + 1) : null,
                                  icon: Transform.flip(flipX: true, child: AppIcon(AppIcons.back, size: 18, color: c.text)),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: c.border))),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.x4, 14, Space.x4, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                l.signInk.toUpperCase(),
                                style: context.text.labelSmall?.copyWith(color: c.muted, fontWeight: FontWeight.w700, letterSpacing: 0.5),
                              ),
                              const SizedBox(width: 10),
                              for (final ink in [
                                InkColor.black,
                                InkColor.blue,
                                if (selected?.kind == OverlayKind.signature) InkColor.original,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: Space.x2),
                                  child: Semantics(
                                    button: true,
                                    selected: (selected?.ink ?? _ink) == ink,
                                    label: inkLabel(context, ink),
                                    child: InkResponse(
                                      onTap: () => _setInk(ink),
                                      radius: 22,
                                      child: Container(
                                        width: 36,
                                        height: 36,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: (selected?.ink ?? _ink) == ink ? c.accent : c.border,
                                            width: (selected?.ink ?? _ink) == ink ? 2 : 1,
                                          ),
                                        ),
                                        child: InkSwatch(ink),
                                      ),
                                    ),
                                  ),
                                ),
                              const Spacer(),
                              Flexible(
                                flex: 4,
                                child: TextButton(
                                  onPressed: () async {
                                    final made = await context.push<bool>(Routes.signature);
                                    if ((made ?? false) && mounted) setState(() => _ink = _store.defaultInk);
                                  },
                                  child: FitText(l.signChange, maxLines: 1),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: Space.x3),
                          // Update 2, U2-17: once a signature is placed.
                          if (_canSignAll) ...[
                            SecondaryButton(
                              label: l.signAllPages,
                              icon: AppIcons.pages,
                              dense: true,
                              onPressed: _saving ? null : () => unawaited(_signAll()),
                            ),
                            const SizedBox(height: Space.x2),
                          ],
                          Row(
                            children: [
                              Expanded(
                                child: SecondaryButton(
                                  label: l.signAddDate,
                                  icon: AppIcons.clock,
                                  dense: true,
                                  onPressed: base == null ? null : _addDate,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: PrimaryButton(
                                  label: l.signAddSignature,
                                  icon: AppIcons.signature,
                                  dense: true,
                                  onPressed: base == null ? null : _addSignature,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_saving) ProgressOverlay(label: l.sharePreparing),
          ],
        ),
      ),
    );
  }
}

/// The page with its overlays as movable boxes. Tapping the page clears the
/// selection.
class _PageWithOverlays extends StatelessWidget {
  const _PageWithOverlays({
    required this.image,
    required this.overlays,
    required this.selected,
    required this.onSelect,
    required this.onChanged,
    required this.onRemove,
  });

  final String image;
  final List<PageOverlay> overlays;
  final String? selected;
  final ValueChanged<String?> onSelect;
  final ValueChanged<PageOverlay> onChanged;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => onSelect(null),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 6))],
                  ),
                  // Drawn once (round 11b, F2): moving a signature never
                  // repaints the page.
                  child: RepaintBoundary(child: Image.file(File(image), fit: BoxFit.fill, gaplessPlayback: true)),
                ),
              ),
            ),
            for (final o in overlays)
              OverlayBox(
                key: ValueKey(o.id),
                overlay: o,
                page: size,
                selected: o.id == selected,
                onSelect: () => onSelect(o.id),
                onChanged: onChanged,
                onRemove: () => onRemove(o.id),
              ),
          ],
        );
      },
    );
  }
}

/// A placed signature or date: drag to move, the corner handle to resize
/// (shape kept), ✕ to remove. Positions are page fractions.
///
/// Round 11b, F2: while a finger moves it, only this box changes: the live
/// geometry is a [ValueNotifier] (a [Transform] for moves), and the screen
/// gets the result once, when the finger lifts.
class OverlayBox extends StatefulWidget {
  const OverlayBox({
    required this.overlay,
    required this.page,
    required this.selected,
    required this.onSelect,
    required this.onChanged,
    required this.onRemove,
    super.key,
  });

  final PageOverlay overlay;
  final Size page;
  final bool selected;
  final VoidCallback onSelect;
  final ValueChanged<PageOverlay> onChanged;
  final VoidCallback onRemove;

  @override
  State<OverlayBox> createState() => _OverlayBoxState();
}

class _OverlayBoxState extends State<OverlayBox> {
  late final ValueNotifier<PageOverlay> _live = ValueNotifier(widget.overlay);
  bool _dragging = false;

  /// Room around the box for the ✕ and the resize handle.
  static const _m = 14.0;

  /// Round 11d, P1-16: room above the box for the rotate handle (32 dp,
  /// 24 dp above the top centre).
  static const double _rt = 24.0 + 32;
  static const _minPx = 36.0;

  /// Snap to 0 / 90 / 180 / 270 within this many degrees.
  static const _snap = 4.0;

  // Gesture state, in global coordinates (the box itself turns).
  Offset? _last;
  double _startRotation = 0;
  double _startAngle = 0;
  double _startDistance = 1;
  double _startWidth = 0;
  double _startHeight = 0;
  bool _snapped = false;

  @override
  void didUpdateWidget(OverlayBox old) {
    super.didUpdateWidget(old);
    if (!_dragging && widget.overlay != _live.value) _live.value = widget.overlay;
  }

  @override
  void dispose() {
    _live.dispose();
    super.dispose();
  }

  /// The box centre on screen.
  Offset _centre() {
    final box = context.findRenderObject()! as RenderBox;
    final o = _live.value;
    final page = widget.page;
    return box.localToGlobal(Offset((o.left + o.width / 2) * page.width, (o.top + o.height / 2) * page.height));
  }

  void _begin(Offset global) {
    _dragging = true;
    _last = global;
    final o = _live.value;
    final c = _centre();
    final v = global - c;
    _startRotation = o.rotation;
    _startAngle = math.atan2(v.dy, v.dx);
    _startDistance = math.max(1, v.distance);
    _startWidth = o.width;
    _startHeight = o.height;
    _snapped = _isSnapped(o.rotation);
    if (!widget.selected) widget.onSelect();
  }

  void _end() {
    _dragging = false;
    _last = null;
    if (_live.value != widget.overlay) widget.onChanged(_live.value);
  }

  void _moveTo(Offset global) {
    final last = _last ?? global;
    _last = global;
    final d = global - last;
    final o = _live.value;
    final page = widget.page;
    _live.value = o.copyWith(
      left: (o.left + d.dx / page.width).clamp(0, math.max(0, 1 - o.width)),
      top: (o.top + d.dy / page.height).clamp(0, math.max(0, 1 - o.height)),
    );
  }

  static bool _isSnapped(double deg) {
    final r = ((deg % 360) + 360) % 360;
    final k = (r / 90).round() * 90;
    return (r - k).abs() < 1e-6;
  }

  /// [deg] snapped to a quarter turn when within [_snap]; a light tick when
  /// it first snaps.
  double _withSnap(double deg) {
    final r = ((deg % 360) + 360) % 360;
    final k = (r / 90).round() * 90.0;
    final snapped = (r - k).abs() <= _snap;
    if (snapped && !_snapped) unawaited(HapticFeedback.selectionClick());
    _snapped = snapped;
    return snapped ? k % 360 : r;
  }

  void _turnTo(double deg) => _live.value = _live.value.copyWith(rotation: _withSnap(deg));

  /// The rotate handle: the box turns with the finger around its centre.
  void _rotateBy(Offset global) {
    final v = global - _centre();
    final a = math.atan2(v.dy, v.dx);
    _turnTo(_startRotation + (a - _startAngle) * 180 / math.pi);
  }

  /// The corner handle: the size follows the finger's distance from the
  /// centre, shape kept.
  void _resizeBy(Offset global) {
    final page = widget.page;
    final k = (global - _centre()).distance / _startDistance;
    final o = _live.value;
    final ratio = _startHeight * page.height / math.max(1e-6, _startWidth * page.width);
    final cx = o.left + o.width / 2;
    final cy = o.top + o.height / 2;
    final maxW = math.min(math.min(cx, 1 - cx) * 2 * page.width, math.min(cy, 1 - cy) * 2 * page.height / ratio);
    final nw = (_startWidth * page.width * k).clamp(math.min(_minPx, maxW), math.max(_minPx, maxW));
    final w = nw / page.width;
    final h = nw * ratio / page.height;
    _live.value = o.copyWith(left: cx - w / 2, top: cy - h / 2, width: w, height: h);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final page = widget.page;
    final base = widget.overlay;
    // Drawn once; moves, turns and resizes only re-lay this out.
    final image = RepaintBoundary(
      child: inkedImage(Image.file(File(base.imagePath), fit: BoxFit.contain, gaplessPlayback: true), base.ink),
    );
    return Positioned.fill(
      child: ValueListenableBuilder<PageOverlay>(
        valueListenable: _live,
        child: image,
        builder: (context, o, image) {
          final w = o.width * page.width;
          final h = o.height * page.height;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: o.left * page.width - _m,
                top: o.top * page.height - _rt,
                width: w + _m * 2,
                height: h + _m + _rt,
                // Round 11d, P1-16: turned around the box's centre (the
                // handles turn with it).
                child: Transform.rotate(
                  angle: o.rotation * math.pi / 180,
                  origin: const Offset(0, (_rt - _m) / 2),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: _m,
                        top: _rt,
                        width: w,
                        height: h,
                        child: GestureDetector(
                          onTap: widget.onSelect,
                          // One finger moves it; two fingers also turn it.
                          onScaleStart: (d) {
                            _begin(d.focalPoint);
                            _startRotation = o.rotation;
                          },
                          onScaleUpdate: (d) {
                            _moveTo(d.focalPoint);
                            if (d.pointerCount >= 2) _turnTo(_startRotation + d.rotation * 180 / math.pi);
                          },
                          onScaleEnd: (_) => _end(),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: widget.selected ? Border.all(color: c.accent, width: 2) : null,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Padding(padding: const EdgeInsets.all(2), child: image),
                          ),
                        ),
                      ),
                      if (widget.selected) ...[
                        // ✕ at the top left corner of the box.
                        Positioned(
                          left: 0,
                          top: _rt - _m,
                          child: Semantics(
                            button: true,
                            label: l.signRemove,
                            child: GestureDetector(
                              onTap: widget.onRemove,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: c.surface,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: c.accent, width: 2),
                                ),
                                child: AppIcon(AppIcons.close, size: 14, color: c.text),
                              ),
                            ),
                          ),
                        ),
                        // The rotate handle above the top centre.
                        Positioned(
                          left: _m + w / 2 - 16,
                          top: 0,
                          child: Semantics(
                            label: l.signRotate,
                            child: GestureDetector(
                              onPanStart: (d) => _begin(d.globalPosition),
                              onPanUpdate: (d) => _rotateBy(d.globalPosition),
                              onPanEnd: (_) => _end(),
                              onPanCancel: _end,
                              child: Container(
                                width: 32,
                                height: 32,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: c.surface,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: c.accent, width: 2),
                                ),
                                child: Icon(Icons.rotate_right_rounded, size: 18, color: c.text),
                              ),
                            ),
                          ),
                        ),
                        // The resize handle at the bottom right corner.
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: GestureDetector(
                            onPanStart: (d) => _begin(d.globalPosition),
                            onPanUpdate: (d) => _resizeBy(d.globalPosition),
                            onPanEnd: (_) => _end(),
                            onPanCancel: _end,
                            child: Container(
                              width: 28,
                              height: 28,
                              alignment: Alignment.center,
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
