import 'dart:async';
import 'dart:io';

import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/repositories/document_repository.dart';
import 'package:flash_dox/features/editor/data/services/clean_base_service.dart';
import 'package:flash_dox/features/editor/data/services/page_finisher.dart';
import 'package:flash_dox/features/editor/data/services/preview_cache.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;

/// Builds (and rebuilds) the processed / thumb caches of saved pages and
/// writes the paths back to the DB. Safe to call repeatedly: it skips pages
/// whose cache files already exist. Since round 6 (P0-2) pages are rendered
/// from their cleaned base ([CleanBaseService]), never cleaned again.
@lazySingleton
class PageRenderService {
  PageRenderService(this._processor, this._files, this._repo, this._bases, this._previews, this._finisher, [this._runner]);

  final ImageProcessor _processor;
  final FileStore _files;
  final DocumentRepository _repo;
  final CleanBaseService _bases;
  final PreviewCache _previews;
  final PageFinisher _finisher;
  final IsolateRunner? _runner;

  /// ID / passport pages are cleaned at the ID colour strength.
  static bool isCard(ScanMode m) => m == ScanMode.idCard || m == ScanMode.passport;

  /// Round 11h, P0-34: one cache pass per document at a time. A request
  /// while one runs is kept (the newest only) and done once it ends, so
  /// the passes can't feed each other: before, every cache write changed
  /// the document, the viewer asked for a new pass for it, and that pass
  /// (with the old page list) rendered and deleted the first one's files
  /// again — 700 renders in 35 s.
  final _passes = <String, _Pass>{};

  /// Every page's display image and thumbnail, [first] (the page on
  /// screen) first, then the default Share pages. [idleOnly] (R2-16 §5, the
  /// start-up pass): each full render waits until the heavy worker is idle.
  Future<void> ensureCaches(ScanDocument doc, {String? first, bool idleOnly = false}) {
    final running = _passes[doc.id];
    if (running != null) {
      running.again = (doc: doc, first: first);
      return running.done.future;
    }
    final pass = _passes[doc.id] = _Pass();
    () async {
      ({ScanDocument doc, String? first})? req = (doc: doc, first: first);
      try {
        while (req != null) {
          await _ensureCachesOnce(req.doc, first: req.first, idleOnly: idleOnly && req.doc == doc);
          req = pass.again;
          pass.again = null;
        }
        pass.done.complete();
      } on Object catch (e, s) {
        pass.done.completeError(e, s);
      } finally {
        _passes.remove(doc.id);
      }
    }();
    return pass.done.future;
  }

  Future<void> _ensureCachesOnce(ScanDocument doc, {String? first, bool idleOnly = false}) async {
    final pages = [...doc.sortedPages]..sort((a, b) => (a.id == first ? 0 : 1).compareTo(b.id == first ? 0 : 1));
    final card = isCard(doc.mode);
    await _quickThumbs(pages, card: card);
    // R2-16 §6: one page failing no longer stops the others; the first
    // error is passed on at the end.
    Object? error;
    StackTrace? stack;
    for (final page in pages) {
      if (idleOnly && !_hasCaches(page)) await _runner?.whenIdle();
      try {
        await ensurePageCache(page, card: card, priority: page.id == first ? JobPriority.interactive : JobPriority.background);
      } on Object catch (e, s) {
        error ??= e;
        stack ??= s;
      }
    }
    if (error != null) Error.throwWithStackTrace(error, stack!);
    await warmExportPages(doc, idleOnly: idleOnly);
  }

  /// Round 10, P0-3: documents whose display images are missing (made
  /// before this update, or after the cache was cleared) get them in the
  /// background, most recent first, so opening one never waits.
  /// R2-01: pages whose images went missing (Android, a failed write) get
  /// their crop as a stand-in first, for every document, so Recent never
  /// waits for another document's full render.
  /// R2-16 §5: the quick images on the light worker first, for every
  /// document; the full renders only while the heavy worker is idle.
  Future<void> ensureAllCaches() async {
    final docs = await _repo.watchAll().first;
    for (final doc in docs) {
      if (doc.pages.any((pg) => !_hasCaches(pg))) await _quickThumbs(doc.sortedPages, card: isCard(doc.mode));
    }
    for (final doc in docs) {
      final missing = doc.pages.any((pg) => !_hasCaches(pg));
      if (!missing) continue;
      try {
        await ensureCaches(doc, idleOnly: true);
      } catch (e) {
        debugPrint('[cache] ${doc.id}: $e');
      }
    }
  }

  /// R2-16 §6: `[FD-CACHE] doc=… page=… step=quick|finish|copy fail=…` for
  /// every failure, and `ok ms=…` when an image was made.
  static void _logCache(ScanPage page, String step, {String? fail, Object? error, int? ms}) {
    PerfLog.tagged('CACHE', {
      'doc': PerfLog.shortId(page.documentId),
      'page': PerfLog.shortId(page.id),
      'step': step,
      if (fail != null) 'fail': fail else 'ok': 'yes',
      'ms': ms,
      if (error != null) 'msg': error.toString().replaceAll(RegExp(r'\s+'), ' '),
    });
  }

  /// [p]'s display image and thumbnail for its look, by name (round 11h).
  ({String processed, String thumb}) _cachePaths(ScanPage p) =>
      _files.viewerCachePaths(p.documentId, p.id, p.originalPath, p.edits);

  /// R2-01: stored images that exist are the page, whatever their name (an
  /// edit clears a page's cache paths, `withEdits`, so what's stored is its
  /// look). A page made with an older pipeline keeps it until it is edited.
  bool _hasCaches(ScanPage page) {
    final processed = page.processedPath;
    final thumb = page.thumbPath;
    if (processed == null || thumb == null || FileStore.isCropStandIn(thumb)) return false;
    return File(processed).existsSync() && File(thumb).existsSync();
  }

  /// R2-01: the page had images and lost them (else it was edited or is new).
  static bool _lost(ScanPage page) {
    bool gone(String? path) => path != null && !FileStore.isCropStandIn(path) && !File(path).existsSync();
    return gone(page.processedPath) || gone(page.thumbPath) || FileStore.isCropStandIn(page.thumbPath);
  }

  /// Warm-up renders queued or running, by output path.
  final _warming = <String, ({CancelToken cancel, Future<void> done})>{};

  /// The page JPEGs the default Share (standard quality) embeds, made in the
  /// background once the viewer caches are done: the first Share after a
  /// scan, an edit or a relaunch then only builds the PDF. Documents only
  /// (ID card / passport exports render the card instead). Round 11h: the
  /// page's finished result, copied (it was made with the viewer's image).
  Future<void> warmExportPages(ScanDocument doc, {bool idleOnly = false}) async {
    if (doc.mode != ScanMode.document) return;
    final spec = _finisher.spec;
    for (final page in doc.sortedPages) {
      final out = _files.exportPagePath(
        doc.id,
        page.id,
        page.originalPath,
        page.edits,
        sizeKey: spec.size.name,
        jpegQuality: spec.quality,
      );
      if (File(out).existsSync() || _warming.containsKey(out)) continue;
      if (idleOnly) await _runner?.whenIdle();
      final cancel = CancelToken();
      final done = Completer<void>();
      _warming[out] = (cancel: cancel, done: done.future);
      try {
        // Its own temp name: a Share rendering the same page meanwhile
        // writes `.part.jpg`.
        final tmp = '${p.withoutExtension(out)}.warm.jpg';
        await renderExportPage(
          page,
          size: spec.size,
          outputPath: tmp,
          jpegQuality: spec.quality,
          card: false,
          priority: JobPriority.background,
          cancel: cancel,
        );
        if (!File(out).existsSync()) File(tmp).renameSync(out);
        await _files.pruneExportPages(doc.id, page.id, spec.size.name, keep: out);
      } on JobCancelled {
        // A Share took this page over before the render started.
      } on Object catch (e) {
        debugPrint('[export] warm ${page.id}: $e');
      } finally {
        _warming.remove(out);
        done.complete();
      }
    }
  }

  /// A Share needs the export JPEG at [out] now. A warm-up render of it that
  /// is still queued is dropped (the caller renders it on the interactive
  /// lane instead); one already running is awaited, not done twice (on a
  /// Kirin 710 that's 13 s per page). True when [out] exists afterwards.
  Future<bool> joinWarm(String out) async {
    final w = _warming[out];
    if (w != null) {
      w.cancel.cancel();
      await w.done;
    }
    return File(out).existsSync();
  }

  /// Re-reads the document so cache writes never clobber persisted fields
  /// (order, side) with values from in-memory drafts.
  Future<void> ensureCachesFor(String documentId) async {
    final r = await _repo.get(documentId);
    final doc = r.getOrElse((_) => throw StateError('document $documentId not found'));
    await ensureCaches(doc);
  }

  /// Round 11h, P0-34: one job per page look; a second caller waits for it.
  final _cacheJobs = <String, Future<ScanPage>>{};

  Future<ScanPage> ensurePageCache(ScanPage page, {bool card = false, JobPriority priority = JobPriority.background}) {
    if (_hasCaches(page)) return Future.value(page);
    final paths = _cachePaths(page);
    // (The callback must not return the removed future: it would wait for
    // itself.)
    return _cacheJobs[paths.processed] ??= _makeCachesLogged(page, paths, card: card, priority: priority).whenComplete(() {
      _cacheJobs.remove(paths.processed);
    });
  }

  /// [_makeCaches], with an `[FD-CACHE]` line for its result (R2-16 §6:
  /// the error used to reach only `debugPrint`).
  Future<ScanPage> _makeCachesLogged(
    ScanPage page,
    ({String processed, String thumb}) paths, {
    required bool card,
    required JobPriority priority,
  }) async {
    final sw = Stopwatch()..start();
    final step = PageFinisher.covers(page.edits) ? 'finish' : 'copy';
    try {
      final r = await _makeCaches(page, paths, card: card, priority: priority);
      _logCache(page, step, ms: sw.elapsedMilliseconds);
      return r;
    } on JobCancelled catch (e) {
      _logCache(page, step, fail: 'cancelled', error: e, ms: sw.elapsedMilliseconds);
      rethrow;
    } on Object catch (e) {
      _logCache(page, step, fail: File(page.originalPath).existsSync() ? 'error' : 'original_missing', error: e, ms: sw.elapsedMilliseconds);
      rethrow;
    }
  }

  Future<ScanPage> _makeCaches(
    ScanPage page,
    ({String processed, String thumb}) paths, {
    required bool card,
    required JobPriority priority,
  }) async {
    final has = File(paths.processed).existsSync();
    if (!has || !File(paths.thumb).existsSync()) {
      PerfLog.tagged('PAGE', {'id': PerfLog.shortId(page.id), 'state': 'rebuilt', 'reason': _lost(page) ? 'missing' : 'edited'});
      // Round 10, P0-3: the display image is the finished page. Round 11h,
      // P0-37: the page's one finished result (made while shooting or in
      // Enhance, else now), copied; never filtered again.
      final look = _files.lookPath(page.id, page.originalPath, page.edits);
      await File(paths.processed).parent.create(recursive: true);
      await File(paths.thumb).parent.create(recursive: true);
      if (PageFinisher.covers(page.edits)) {
        final done = _finisher.ready(page) ?? await _finisher.finish(page, card: card, priority: priority);
        if (!has) await File(done.export).copy(paths.processed);
        if (!File(paths.thumb).existsSync()) await File(done.thumb).copy(paths.thumb);
      } else if (PreviewCache.lookCovers(page.edits) && File(look).existsSync()) {
        // Enhance already made this exact page at preview size: copy it and
        // shrink it for the thumbnail.
        if (!has) await File(look).copy(paths.processed);
        if (!File(paths.thumb).existsSync()) await _thumbFrom(paths.processed, paths.thumb, page, priority: priority);
      } else {
        await _processor.renderPageCaches(
          page.originalPath,
          page.edits,
          processedOut: paths.processed,
          thumbOut: paths.thumb,
        );
      }
    }
    final updated = page.copyWith(processedPath: paths.processed, thumbPath: paths.thumb);
    // Only the two cache columns, and only while the page still has this
    // look: a page edited meanwhile keeps its edit (a newer pass makes its
    // images).
    final wrote = (await _repo.setPageCaches(updated)).getOrElse((_) => false);
    PerfLog.page(page.id, _files.resultKey(page.originalPath, page.edits), wrote ? 'viewer' : 'viewer-stale');
    if (wrote) await _files.pruneCaches(page.documentId, page.id, keep: {paths.processed, paths.thumb});
    return updated;
  }

  /// Round 11, P0-7: every page without a thumbnail gets one first, from
  /// what Enhance showed or the finished result, so the viewer never
  /// shows a blank page or a placeholder while the display images are
  /// made. Pages with neither wait for [ensurePageCache].
  ///
  /// R2-01: a saved page whose images are gone shows its crop meanwhile
  /// (600 px, the light worker), never a spinner; its display image is
  /// then made again in the background.
  ///
  /// R2-16 §5/§6: every page with no image gets its crop the way the
  /// editor draws it (`renderQuick` from the work copy, else the original,
  /// on the light worker), as thumbnail and, when that is missing too, as
  /// display image: a new document's cover at once, and old pages whose
  /// paths are null as well as those whose files are gone. With no
  /// original either, any image of the page left in the document's folder.
  Future<void> _quickThumbs(List<ScanPage> pages, {required bool card}) async {
    for (final page in pages) {
      final thumb = page.thumbPath;
      if (thumb != null && File(thumb).existsSync()) continue;
      final sw = Stopwatch()..start();
      try {
        var out = _cachePaths(page).thumb;
        var processed = page.processedPath;
        if (processed != null && !File(processed).existsSync()) processed = null;
        if (!File(out).existsSync()) {
          final finished = _finisher.ready(page)?.thumb;
          final look = _files.lookPath(page.id, page.originalPath, page.edits);
          final shown = _previews.handedOff(page) ?? (PreviewCache.lookCovers(page.edits) && File(look).existsSync() ? look : null);
          if (finished != null) {
            await File(out).parent.create(recursive: true);
            await File(finished).copy(out);
          } else if (shown != null) {
            await _thumbFrom(shown, out, page);
          } else if (File(page.originalPath).existsSync()) {
            out = _files.cropStandInPath(page.documentId, page.id);
            if (!File(out).existsSync()) {
              await File(out).parent.create(recursive: true);
              final work = _files.basePreviewPath(page.id, page.originalPath);
              await _processor.renderQuick(File(work).existsSync() ? work : page.originalPath, page.edits, outputPath: out);
            }
            processed ??= out;
            _logCache(page, 'quick', ms: sw.elapsedMilliseconds);
          } else {
            final left = _leftoverImage(page);
            if (left == null) {
              _logCache(page, 'quick', fail: 'original_missing', error: 'no image of the page left');
              continue;
            }
            out = left;
            processed ??= left;
            _logCache(page, 'quick', fail: 'original_missing', error: 'shown: ${p.basename(left)}');
          }
        }
        await _repo.setPageCaches(page.copyWith(thumbPath: out, processedPath: processed));
      } on Object catch (e) {
        _logCache(page, 'quick', fail: e is JobCancelled ? 'cancelled' : 'error', error: e, ms: sw.elapsedMilliseconds);
      }
    }
  }

  /// R2-16 §6.3: the newest image of [page] still in its document's folder
  /// (`processed/`, `thumb/`, `export/`), or null.
  String? _leftoverImage(ScanPage page) {
    File? best;
    for (final sub in const ['processed', 'export', 'thumb']) {
      final dir = Directory(p.join(_files.docDir(page.documentId).path, sub));
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync().whereType<File>()) {
        final name = p.basename(f.path);
        if (!name.startsWith(page.id) || !name.endsWith('.jpg') || name.contains('.part') || name.contains('.warm')) continue;
        if (best == null || f.lastModifiedSync().isAfter(best.lastModifiedSync())) best = f;
      }
      if (best != null) return best.path;
    }
    return null;
  }

  /// The thumbnail from an already filtered page image: decoded at a
  /// reduced size and shrunk (round 11h, P0-37).
  Future<void> _thumbFrom(String processed, String thumb, ScanPage page, {JobPriority priority = JobPriority.background}) =>
      _processor.thumbnail(processed, outputPath: thumb, priority: priority, pageId: page.id);

  /// How the last [renderExportPage] got its page: `finished` (the one
  /// result, copied) or `rendered` (another size or quality, filtered now).
  String lastSource = 'rendered';

  /// An export page at [size] (round 6, P0-2): from the page's cleaned base,
  /// waiting for it if it's being made (a Share moves it up the queue);
  /// `original` and passport photos straight from the original. High uses
  /// the 3000 px base (2000 on a low-RAM phone).
  Future<String> renderExportPage(
    ScanPage page, {
    required RenderSize size,
    required String outputPath,
    required int jpegQuality,
    required bool card,
    JobPriority priority = JobPriority.interactive,
    CancelToken? cancel,
  }) async {
    if (!CleanBaseService.covers(page.edits)) {
      return renderForExport(
        page,
        size: size,
        outputPath: outputPath,
        jpegQuality: jpegQuality,
        priority: priority,
        cancel: cancel,
      );
    }
    // Round 11d, P0-23: made while the photos were being taken. Round 11h,
    // P0-37: the page's finished result at the default size is the export
    // page as it is (joined, moved up, if it's being made).
    final warm = _files.warmExportPath(page.id, page.originalPath, page.edits, sizeKey: size.name, jpegQuality: jpegQuality);
    final spec = _finisher.spec;
    // The finished result is a JPEG: a PNG export is made as a PNG.
    final jpeg = !outputPath.toLowerCase().endsWith('.png');
    if (jpeg && !File(warm).existsSync() && spec.size == size && spec.quality == jpegQuality) {
      await _finisher.finish(page, card: card, priority: priority);
    }
    if (jpeg && File(warm).existsSync()) {
      File(outputPath).parent.createSync(recursive: true);
      await File(warm).copy(outputPath);
      lastSource = 'finished';
      return outputPath;
    }
    lastSource = 'rendered';
    final base = await _bases.ensure(
      page,
      card: card,
      longEdge: CleanBaseService.longEdgeForExport(size.longEdge),
      priority: priority,
    );
    return _processor.renderFromClean(
      base,
      page.edits,
      outputPath: outputPath,
      maxLongEdge: size.longEdge,
      jpegQuality: jpegQuality,
      priority: priority,
      cancel: cancel,
    );
  }

  /// An ID card / passport side at real size for [dpi], from its cleaned
  /// base (3000 px for 600 DPI).
  Future<String> renderCardSide(
    ScanPage page, {
    required double widthMm,
    required double heightMm,
    required int dpi,
    required String outputPath,
  }) async {
    if (!CleanBaseService.covers(page.edits)) {
      return _processor.renderCard(
        page.originalPath,
        page.edits,
        widthMm: widthMm,
        heightMm: heightMm,
        dpi: dpi,
        outputPath: outputPath,
      );
    }
    final base = await _bases.ensure(
      page,
      card: true,
      longEdge: _bases.longEdgeFor(high: dpi >= 600 ? true : null),
      priority: JobPriority.interactive,
    );
    return _processor.renderCardFromClean(
      base,
      page.edits,
      widthMm: widthMm,
      heightMm: heightMm,
      dpi: dpi,
      outputPath: outputPath,
    );
  }

  /// Renders a page at export resolution to [outputPath]. Interactive lane
  /// by default: someone is waiting on the share sheet, so it goes ahead of
  /// the viewer's background caches.
  Future<String> renderForExport(
    ScanPage page, {
    required RenderSize size,
    required String outputPath,
    required int jpegQuality,
    JobPriority priority = JobPriority.interactive,
    CancelToken? cancel,
  }) {
    return _processor.render(
      page.originalPath,
      page.edits,
      size: size,
      outputPath: outputPath,
      jpegQuality: jpegQuality,
      priority: priority,
      cancel: cancel,
    );
  }
}

class _Pass {
  final done = Completer<void>();
  ({ScanDocument doc, String? first})? again;
}
