import 'dart:async';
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
        job = _start(page, out, card: card, priority: lane);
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

  _FinishJob _start(ScanPage page, String out, {required bool card, required JobPriority priority}) {
    final key = _files.resultKey(page.originalPath, page.edits);
    // An older look of this page that hasn't started is not needed now.
    for (final j in _jobs.values) {
      if (j.pageId == page.id && j.key != key) {
        j
          ..dropped = true
          ..cancel.cancel();
        PerfLog.page(page.id, j.key, 'stale', detail: 'dropped, a newer look queued');
      }
    }
    final cancel = CancelToken();
    final look = PreviewCache.lookCovers(page.edits) ? _files.lookPath(page.id, page.originalPath, page.edits) : null;
    final thumb = thumbPath(page);
    final s = spec;
    late final _FinishJob job;
    Future<FinishedPage> run() async {
      PerfLog.page(page.id, key, 'queued', detail: '${priority == JobPriority.interactive ? 'now' : 'later'} ${s.size.name}');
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
    job = _FinishJob(page.id, key, priority, cancel, future);
    return _jobs[out] = job;
  }

  /// The cleaned base the default size is made from.
  int get _baseEdge => _bases.longEdgeFor(high: spec.size == RenderSize.full ? true : null);

  /// The page was deleted: its queued jobs go.
  void cancel(String pageId) {
    for (final j in [..._jobs.values]) {
      if (j.pageId != pageId) continue;
      j
        ..dropped = true
        ..cancel.cancel();
    }
    _bases.cancel(pageId);
  }
}

class _FinishJob {
  _FinishJob(this.pageId, this.key, this.priority, this.cancel, this.future);
  final String pageId;
  final String key;
  final JobPriority priority;
  final CancelToken cancel;
  final Future<FinishedPage> future;

  /// Cancelled to be queued again interactive (waiters re-join).
  bool promoted = false;

  /// Cancelled for good (a newer look, or the page deleted).
  bool dropped = false;
}
