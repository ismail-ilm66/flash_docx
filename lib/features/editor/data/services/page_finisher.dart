import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flash_dox/core/constants/sizes.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/services/clean_base_service.dart';
import 'package:flash_dox/features/editor/data/services/preview_cache.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// One finished page: the export JPEG, its 240 px thumbnail and (when the
/// look is the whole page) Enhance's 1200 px image, all from one run.
typedef FinishedPage = ({String export, String thumb, String? look});

/// Round 11h, P0-37: every page's filter runs ONCE, at the export size of
/// the default quality (Smaller 1200, Standard 1600, Best 2000 px), from
/// its cleaned base. Enhance's image, the viewer's display image and
/// thumbnail and the PDF page are that one result (shrunk, or as it is).
///
/// One job per page and result key, joined by whoever needs it next
/// (pipeline-ahead while shooting, Enhance, the viewer, Share); a caller
/// that is waiting ([JobPriority.interactive]) moves a queued job to the
/// front. A queued job for an older look of the page is dropped when a
/// newer one starts (round 11h, P0-35).
@lazySingleton
class PageFinisher {
  PageFinisher(this._processor, this._files, this._bases, this._prefs);

  final ImageProcessor _processor;
  final FileStore _files;
  final CleanBaseService _bases;
  final PrefsService _prefs;

  /// The default export size and JPEG quality (Settings → Quality).
  ({RenderSize size, int quality}) get spec => specFor(_prefs.defaultQuality);

  static ({RenderSize size, int quality}) specFor(String? quality) => switch (quality) {
    'high' => (size: RenderSize.full, quality: Limits.highJpegQuality),
    'small' => (size: RenderSize.preview, quality: Limits.smallJpegQuality),
    _ => (size: RenderSize.standard, quality: Limits.standardJpegQuality),
  };

  /// Pages finished here: every filter but Original, and not passport
  /// photos (their own finish).
  static bool covers(PageEdits e) => CleanBaseService.covers(e);

  /// Where [page]'s finished export JPEG is (made or not) for [size] and
  /// [quality]; the default ones when not given.
  String exportPath(ScanPage page, {RenderSize? size, int? quality}) {
    final s = spec;
    return _files.warmExportPath(
      page.id,
      page.originalPath,
      page.edits,
      sizeKey: (size ?? s.size).name,
      jpegQuality: quality ?? s.quality,
    );
  }

  String thumbPath(ScanPage page) => _files.finishedThumbPath(page.id, page.originalPath, page.edits);

  /// [page]'s finished result at the default size, if it is on disk.
  FinishedPage? ready(ScanPage page) {
    if (!covers(page.edits)) return null;
    final export = exportPath(page);
    final thumb = thumbPath(page);
    if (!File(export).existsSync() || !File(thumb).existsSync()) return null;
    final look = _files.lookPath(page.id, page.originalPath, page.edits);
    return (export: export, thumb: thumb, look: File(look).existsSync() ? look : null);
  }

  final _jobs = <String, _FinishJob>{};

  /// v1.4 B2-2: [page]'s cleaned base (the warp), made now if needed: the
  /// magic screen ticks "Straightened" when it is there.
  Future<String> base(ScanPage page, {required bool card}) =>
      _bases.ensure(page, card: card, longEdge: _baseEdge, priority: JobPriority.interactive);

  /// [page]'s finished result at the default size, made if needed (its
  /// cleaned base first). Throws [JobCancelled] when a newer look of the
  /// page replaced it before it started, or the page was deleted.
  Future<FinishedPage> finish(ScanPage page, {required bool card, JobPriority priority = JobPriority.background}) async {
    if (!covers(page.edits)) throw ArgumentError('page ${page.id}: not finished from a cleaned base');
    final out = exportPath(page);
    var lane = priority;
    // Someone is waiting: a base still queued behind other work moves up
    // too (the job below waits for it).
    if (priority == JobPriority.interactive && ready(page) == null) {
      _bases
          .ensure(page, card: card, longEdge: _baseEdge, priority: JobPriority.interactive)
          .then((_) {}, onError: (Object _) {})
          .ignore();
    }
    while (true) {
      final done = ready(page);
      if (done != null) return done;
      var job = _jobs[out];
      if (job == null) {
        // Round 11n, P0-50: the page was only turned while its result was
        // being made: that run finishes and is turned (not stopped and made
        // again).
        final turning = _runningTurnSource(page);
        if (turning != null) {
          try {
            await turning.future;
          } on Object {
            // Stopped or failed: made below.
          }
          continue;
        }
        final turned = _turnedFrom(page);
        if (turned != null) {
          final done = await _turned(page, turned, lane);
          if (done != null) return done;
        }
        job = _jobs[out] ?? _start(page, out, card: card, priority: lane);
      } else if (lane == JobPriority.interactive && job.priority == JobPriority.background) {
        // Leaves the queue at once if it hasn't started (one already on
        // the worker just finishes); the loop queues it again on the
        // interactive lane and the others join that.
        job
          ..promoted = true
          ..cancel.cancel();
      }
      try {
        return await job.future;
      } on JobCancelled {
        if (job.dropped || !job.promoted) rethrow;
        lane = JobPriority.interactive;
      }
    }
  }

  /// Round 11i, P0-38: [page] was only turned on Adjust edges (same crop,
  /// look and sliders) since its result was finished: that result, turned,
  /// is this one. No second warp, clean-up or filter run.
  _FinishJob? _runningTurnSource(ScanPage page) {
    final flat = page.edits.copyWith(quarterTurns: 0);
    for (final j in _jobs.values) {
      if (j.pageId == page.id && !j.dropped && j.edits != page.edits && j.edits.copyWith(quarterTurns: 0) == flat) return j;
    }
    return null;
  }

  ({ScanPage before, FinishedPage done, int turns})? _turnedFrom(ScanPage page) {
    final e = page.edits;
    for (var d = 1; d < 4; d++) {
      final before = page.withEdits(e.copyWith(quarterTurns: e.normalizedTurns - d));
      final done = ready(before);
      if (done != null) return (before: before, done: done, turns: d);
    }
    return null;
  }

  Future<FinishedPage?> _turned(ScanPage page, ({ScanPage before, FinishedPage done, int turns}) from, JobPriority priority) async {
    final (:before, :done, turns: d) = from;
    final e = page.edits;
    final look = PreviewCache.lookCovers(e) ? _files.lookPath(page.id, page.originalPath, e) : null;
    final key = _files.resultKey(page.originalPath, e);
    try {
      await _processor.turnImages({done.export: exportPath(page)}, turns: d, jpegQuality: spec.quality, priority: priority);
      await _processor.turnImages({
        done.thumb: thumbPath(page),
        if (look != null && done.look != null) done.look!: look,
      }, turns: d, jpegQuality: Limits.displayJpegQuality, priority: priority);
    } on Object catch (err) {
      debugPrint('[finish] turn ${page.id}: $err');
      return null;
    }
    PerfLog.page(page.id, key, 'finished', detail: 'turned $d from ${_files.resultKey(page.originalPath, before.edits)}');
    return ready(page);
  }

  _FinishJob _start(ScanPage page, String out, {required bool card, required JobPriority priority}) {
    final key = _files.resultKey(page.originalPath, page.edits);
    // An older look of this page is not needed now (round 11n, P0-50: it
    // stops even if it is running), unless it only differs by a turn.
    final flat = page.edits.copyWith(quarterTurns: 0);
    for (final j in _jobs.values) {
      if (j.pageId == page.id && j.key != key && j.edits.copyWith(quarterTurns: 0) != flat) {
        j
          ..dropped = true
          // Round 11n, P0-50: outdated: stops even if it is running.
          ..cancel.abort();
        PerfLog.page(page.id, j.key, 'stale', detail: 'dropped, a newer look queued');
      }
    }
    final cancel = CancelToken();
    final look = PreviewCache.lookCovers(page.edits) ? _files.lookPath(page.id, page.originalPath, page.edits) : null;
    final thumb = thumbPath(page);
    final s = spec;
    late final _FinishJob job;
    Future<FinishedPage> run() async {
      // Round 11i, P0-38: what the key was made from, so a log shows why a
      // page was made again.
      final e = page.edits;
      PerfLog.page(
        page.id,
        key,
        'queued',
        detail: '${priority == JobPriority.interactive ? 'now' : 'later'} ${s.size.name} '
            'filter=${e.filter.name} turns=${e.normalizedTurns}${e.cornersFixed ? ' fixed' : ''} '
            'crop=${FileStore.stableKey('${e.crop?.toJson()}').substring(0, 6)}${e.hasSliders ? ' sliders' : ''}${e.fingersRemoved ? ' nofingers' : ''}',
      );
      final base = await _bases.ensure(page, card: card, longEdge: _baseEdge, priority: priority);
      if (cancel.isCancelled) throw const JobCancelled();
      PerfLog.page(page.id, key, 'base');
      await _processor.renderFinished(
        base,
        page.edits,
        longEdge: s.size.longEdge ?? _bases.longEdgeFor(high: true),
        jpegQuality: s.quality,
        exportOut: out,
        thumbOut: thumb,
        lookOut: look,
        priority: priority,
        cancel: cancel,
        pageId: page.id,
      );
      PerfLog.page(page.id, key, 'finished', detail: s.size.name);
      PerfLog.memory(PerfLog.pageNumber(page.id), at: 'finished');
      return (export: out, thumb: thumb, look: look);
    }

    final future = Future<FinishedPage>.sync(run).whenComplete(() {
      if (identical(_jobs[out], job)) _jobs.remove(out);
    });
    // Nobody may be listening when a dropped job fails.
    future.ignore();
    job = _FinishJob(page.id, key, page.edits, priority, cancel, future);
    return _jobs[out] = job;
  }

  /// v1.4 B22-6: the fingers found when [page]'s cleaned base was made:
  /// their mask and outlines (empty: none), or null if not looked for.
  ({String mask, List<List<Pt>> outline})? fingersOf(ScanPage page, {required bool card}) {
    final preview = _bases.previewPath(page, card: card);
    final outline = readOutline(FileStore.fingerOutlineFor(preview));
    return outline == null ? null : (mask: FileStore.fingerMaskFor(preview), outline: outline);
  }

  /// Reads a finger outline file (FileStore.fingerOutlinePath): null if not looked for yet, an
  /// empty list if none were found.
  static List<List<Pt>>? readOutline(String path) {
    final f = File(path);
    if (!f.existsSync()) return null;
    try {
      return [
        for (final o in jsonDecode(f.readAsStringSync()) as List)
          [for (final p in o as List) Pt(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())],
      ];
    } on Object {
      return null;
    }
  }

  /// The cleaned base the default size is made from.
  int get _baseEdge => _bases.longEdgeFor(high: spec.size == RenderSize.full ? true : null);

  /// The page was deleted: its queued jobs go.
  void cancel(String pageId) {
    for (final j in [..._jobs.values]) {
      if (j.pageId != pageId) continue;
      j
        ..dropped = true
        ..cancel.abort();
    }
    _bases.cancel(pageId);
  }
}

class _FinishJob {
  _FinishJob(this.pageId, this.key, this.edits, this.priority, this.cancel, this.future);
  final String pageId;
  final String key;
  final PageEdits edits;
  final JobPriority priority;
  final CancelToken cancel;
  final Future<FinishedPage> future;

  /// Cancelled to be queued again interactive (waiters re-join).
  bool promoted = false;

  /// Cancelled for good (a newer look, or the page deleted).
  bool dropped = false;
}
