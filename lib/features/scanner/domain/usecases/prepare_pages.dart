import 'dart:async';
import 'dart:io';

import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/image_format_service.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/services/edge_models_service.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/photo/domain/face_locator.dart';
import 'package:flash_dox/features/scanner/data/detect_test_files.dart';
import 'package:flash_dox/features/scanner/data/page_orienter.dart';
import 'package:flash_dox/features/scanner/domain/capture_orientation_log.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flash_dox/features/scanner/domain/entities/scan_mode_rules.dart';
import 'package:fpdart/fpdart.dart';
import 'package:injectable/injectable.dart';

/// The one pipeline every image goes through, whatever its source (camera,
/// Photos, Files, share-in): upright (EXIF) → edge detection → default
/// filter from Settings → draft [ScanPage] ready for Adjust edges.
@injectable
class PreparePages {
  PreparePages(this._processor, this._files, this._prefs, [ImageFormatService? formats, this._testFiles, this._faces, this._runner, this._models, this._orienter]) : _formats = formats ?? ImageFormatService();

  final ImageProcessor _processor;
  final FileStore _files;
  final PrefsService _prefs;
  final ImageFormatService _formats;
  final DetectTestFiles? _testFiles;
  final FaceLocator? _faces;
  final IsolateRunner? _runner;
  final EdgeModelsService? _models;
  final PageOrienter? _orienter;

  FilterType get _defaultFilter =>
      FilterType.values.where((f) => f.name == _prefs.defaultFilter).firstOrNull ??
      FilterType.auto;

  /// [fallbacks] are per-image crops to use when nothing is detected (the
  /// camera's on-screen guide frame in ID / passport modes).
  /// [magic] (v1.4 B2-2): a Flash Magic page: the two corner models decide
  /// first (B2-1), and a page they don't agree on is marked to be checked.
  /// [orient] (v1.4 B21-1): a Document page is turned upright by its text
  /// here; the camera passes false on low-RAM phones and orients later
  /// ([orientLater]).
  Future<Either<Failure, List<ScanPage>>> call(
    List<String> sourcePaths, {
    required ScanMode mode,
    List<CardSide?>? sides,
    List<Quad?>? fallbacks,
    List<CaptureMeta?>? captures,
    List<Quad?>? lives,
    List<Object?>? perfPages,
    List<String>? ids,
    bool copySource = true,
    void Function(int index, AutoEditsResult result)? onPrepared,
    JobPriority priority = JobPriority.interactive,
    bool magic = false,
    bool orient = true,
  }) async {
    final rules = ScanModeRules.of(mode);
    // B2-1: only document pages; cards keep their own frame and snap.
    final models = rules.aspectRatio == null ? await _models?.specFor(magic: magic) : null;
    final filter = _defaultFilter;
    final pages = <ScanPage>[];
    try {
      for (final (i, src) in sourcePaths.indexed) {
        final given = ids != null && i < ids.length ? ids[i] : null;
        final id = given ?? newId();
        // The original is kept byte-for-byte (round 3, A2) unless it needs
        // turning upright (P0-1): moved for camera shots, copied for
        // imports. A retake keeps the page id but gets a fresh file, so the
        // photo it replaces is never overwritten.
        final original = _files.newOriginalPath(given == null ? id : '${id}_${DateTime.now().microsecondsSinceEpoch}');
        final camera = captures != null && i < captures.length && captures[i] != null;
        final perfPage = perfPages != null && i < perfPages.length ? perfPages[i] : null;
        if (!camera) {
          // Round 11j, P0-40: an imported picture becomes an original just
          // like a camera photo (upright, at most 3264 px, a JPEG), copied
          // and decoded on the worker; a HEIC is made a JPEG first.
          String? converted;
          if (ImageFormatService.isHeic(src)) {
            converted = await _formats.toJpeg(src, _files.newCapturePath('heic_$id'));
          }
          try {
            await _processor.importOriginal(converted ?? src, outputPath: original, perfPage: perfPage, priority: priority);
          } finally {
            if (converted != null) File(converted).delete().ignore();
          }
          if (!copySource) File(src).delete().ignore();
        } else if (copySource) {
          await File(src).copy(original);
        } else {
          try {
            await File(src).rename(original);
          } on FileSystemException {
            await File(src).copy(original);
            await File(src).delete().catchError((_) => File(src));
          }
        }
        final isCard = rules.aspectRatio != null;
        // Round 11h, P0-36: ingest may write the orientation tag into the
        // original, which changes its size and time, so every name made from
        // the file afterwards (work copy, bases, looks) differs from one
        // made now. The work copy is written under a temp name and moved to
        // its real name after ingest: before, Adjust edges, the strip and
        // the thumbnails never found it and decoded the camera photo again.
        final workTmp = _files.newCapturePath('work_${id}_${DateTime.now().microsecondsSinceEpoch}');
        final auto = await _processor.ingest(
          original,
          previewOut: workTmp,
          snapAspectRatio: rules.aspectRatio,
          guide: fallbacks != null && i < fallbacks.length ? fallbacks[i] : null,
          outputAspect: rules.aspectRatio,
          // ID colour is the default for cards; documents use the Settings default.
          // v1.4 B21-5: every scan starts from its mode's look: ID colour
          // for ID card / passport, Settings' default for documents (the
          // last filter tapped is no longer remembered).
          filter: isCard ? FilterType.idColor : filter,
          capture: captures != null && i < captures.length ? captures[i] : null,
          live: lives != null && i < lives.length ? lives[i] : null,
          perfPage: perfPage,
          priority: priority,
          detectV2: _prefs.detectTestFiles,
          models: models,
        );
        if (auto.modelMs != null) _models?.recordTiming(auto.modelMs).ignore();
        final work = File(workTmp);
        if (work.existsSync()) {
          final base = _files.basePreviewPath(id, original);
          work.renameSync(base);
          _processor.noteCandidates(base, auto.candidates);
        }
        if (auto.orientation != null) CaptureOrientationLog.record(id, auto.orientation!);
        // R2-08 e: the hidden test switch (off by default).
        if (_prefs.detectTestFiles) {
          _testFiles?.save(original: original, crop: auto.detected ? auto.edits.crop : null, line: auto.detectLine, camera: camera).ignore();
        }
        var edits = auto.edits;
        // Round 11, P1-6: "Auto crop" off: a Document camera shot starts on
        // Adjust edges with the whole photo. Flash Magic always crops.
        if (camera && !isCard && !magic && !_prefs.autoCrop) edits = edits.copyWith(crop: Quad.full());
        if (isCard) {
          edits = edits.copyWith(
            quarterTurns: await _cardTurns(id, original, edits, auto),
          );
        }
        var page = ScanPage(
            id: id,
            documentId: '',
            originalPath: original,
            edits: edits,
            order: i,
            side: sides != null && i < sides.length ? sides[i] : null,
            edgesDetected: auto.detected,
            detectedCrop: auto.edits.crop,
            imported: !camera,
            detectSrc: auto.modelSrc,
            needsCheck: magic && !auto.byModels,
          );
        if (orient && !isCard) {
          page = await _orienter?.apply(page, perfPage: perfPage, exif: PageOrienter.exifFrom(auto.orientation), priority: priority) ?? page;
        }
        pages.add(page);
        onPrepared?.call(i, auto);
      }
      return Right(pages);
    } catch (e) {
      return Left(ImageProcessingFailure(e.toString()));
    }
  }

  /// v1.4 B21-1: low-RAM phones read a camera page's text once the
  /// camera's crops are done.
  bool get orientLater => _orienter?.deferWhileCamera ?? false;

  /// v1.4 B21-1: [page] turned upright by its text (a page prepared with
  /// `orient: false`).
  Future<ScanPage> orientNow(ScanPage page, {Object? perfPage}) async =>
      await _orienter?.apply(page, perfPage: perfPage, priority: JobPriority.background) ?? page;

  /// Round 11b, P0-18 / P0-19: the same pipeline, one image at a time, so
  /// Adjust edges can open at once and show each page as it's ready. A page
  /// that can't be read comes back null.
  /// [firstOrder]: the first picture's place in the scan (after pages
  /// already taken).
  List<Future<ScanPage?>> oneByOne(List<String> sourcePaths, {required ScanMode mode, bool copySource = true, int firstOrder = 0, bool magic = false}) {
    var chain = Future<void>.value();
    // R2-16 §2b: no Enhance work starts until every picture is on Adjust
    // edges.
    final runner = _runner;
    if (sourcePaths.isNotEmpty) runner?.holdEnhance();
    var left = sourcePaths.length;
    void oneDone() {
      if (--left == 0) runner?.releaseEnhance();
    }

    return [
      for (final (j, src) in sourcePaths.indexed)
        () {
          final i = firstOrder + j;
          final done = Completer<ScanPage?>();
          chain = chain.then((_) async {
            // R2-16 §2b: every picture on the now lane, in page order (was:
            // pages 2–N on the later lane, behind Enhance work).
            try {
              final r = await call(
                [src],
                mode: mode,
                copySource: copySource,
                perfPages: [i + 1],
                priority: JobPriority.interactive,
                magic: magic,
              );
              done.complete(r.fold((_) => null, (pages) => pages.single.copyWith(order: i)));
            } finally {
              oneDone();
            }
          });
          return done.future;
        }(),
    ];
  }

  /// R2-10 B: a face on a Document page (a passport, an ID card): its photo
  /// and security print aren't paper, so it is shown on ID colour. R2-16
  /// §2a: checked when Enhance first shows the page, on [cropImage] (its
  /// existing 600 px crop), never before Adjust edges. True when a face
  /// covers at least 1 % of the page.
  Future<bool> faceOnPage(String pageId, String cropImage) async {
    final faces = _faces;
    if (faces == null) return false;
    final sw = Stopwatch()..start();
    final share = await faces.faceShareOnImage(cropImage);
    final found = share != null && share >= 0.01;
    PerfLog.tagged('PAGE', {
      'id': PerfLog.shortId(pageId),
      'face': found ? 'yes' : 'no',
      if (share != null) 'share': share.toStringAsFixed(3),
      if (found) 'default': 'id_colour',
      'ms': sw.elapsedMilliseconds,
    });
    return found;
  }

  /// v1.5: the face on a card page's crop image ([x0, y0, x1, y1]
  /// fractions of it), for ID colour to lift shadows around the photo
  /// without fading it; null when there's none or no face detection.
  Future<List<double>?> photoBoxOnPage(String pageId, String cropImage) async {
    final faces = _faces;
    if (faces == null) return null;
    final sw = Stopwatch()..start();
    final box = await faces.faceBoxOnImage(cropImage);
    PerfLog.tagged('PAGE', {
      'id': PerfLog.shortId(pageId),
      'photo_box': box == null ? 'none' : box.map((v) => v.toStringAsFixed(2)).join(','),
      'ms': sw.elapsedMilliseconds,
    });
    return box;
  }

  /// P0-1: ID / passport cards end up landscape. Round 11c: text
  /// recognition never runs while scanning, so 0° vs 180° is no longer
  /// guessed by reading the card; the user turns an upside-down card.
  Future<int> _cardTurns(String id, String original, PageEdits edits, AutoEditsResult auto) async {
    final crop = edits.crop;
    final w = auto.width;
    final h = auto.height;
    return crop != null && w != null && h != null && crop.avgWidth * w < crop.avgHeight * h ? 1 : 0;
  }

}
