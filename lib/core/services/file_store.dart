import 'dart:convert';
import 'dart:io';

import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Owns the on-disk layout:
///
/// ```text
/// <app documents>/flashdox/docs/<docId>/original/<pageId>.jpg
/// <app documents>/flashdox/docs/<docId>/processed/<pageId>.jpg   # cache
/// <app documents>/flashdox/docs/<docId>/thumb/<pageId>.jpg       # cache
/// <app documents>/flashdox/docs/<docId>/export/<pageId>_<size>_<key>.jpg  # export page renders (cache)
/// <app documents>/flashdox/draft/<pageId>.jpg                     # originals of a scan not saved yet
/// <temp>/flashdox_export/                                        # cleared on launch
/// <temp>/flashdox_capture/                                       # camera shots awaiting a document,
///                                                                # editor previews, cleaned bases
/// ```
@lazySingleton
class FileStore {
  late final Directory _root;
  late final Directory _exportTemp;
  late final Directory _captureTemp;
  late final Directory _draftDir;

  /// Round 6 moved export page renders into the document folders; this temp
  /// folder (older builds) is removed on launch.
  late final Directory _legacyExportCache;

  Directory get root => _root;
  Directory get exportTemp => _exportTemp;
  Directory get captureTemp => _captureTemp;

  /// Round 7, P0-3: page originals live here until their scan is saved, so
  /// a draft survives the app being killed (temp is cleared on launch).
  Directory get draftDir => _draftDir;

  @PostConstruct(preResolve: true)
  Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    final tmp = await getTemporaryDirectory();
    _root = Directory(p.join(docs.path, 'flashdox'));
    _exportTemp = Directory(p.join(tmp.path, 'flashdox_export'));
    _captureTemp = Directory(p.join(tmp.path, 'flashdox_capture'));
    _draftDir = Directory(p.join(_root.path, 'draft'));
    _legacyExportCache = Directory(p.join(tmp.path, 'flashdox_export_cache'));
    // Round 11c, section 0: the [FD-PERF] log lives with the app's files.
    PerfLog.init(p.join(_root.path, 'perf.log'));
    await Future.wait([
      Directory(p.join(_root.path, 'docs')).create(recursive: true),
      _exportTemp.create(recursive: true),
      _captureTemp.create(recursive: true),
      _draftDir.create(recursive: true),
    ]);
  }

  Directory docDir(String docId) =>
      Directory(p.join(_root.path, 'docs', docId));

  String originalPath(String docId, String pageId) =>
      p.join(docDir(docId).path, 'original', '$pageId.jpg');
  String processedPath(String docId, String pageId) =>
      p.join(docDir(docId).path, 'processed', '$pageId.jpg');
  String thumbPath(String docId, String pageId) =>
      p.join(docDir(docId).path, 'thumb', '$pageId.jpg');

  /// OCR image cache, keyed by the crop/rotation so a new crop invalidates it.
  String ocrPath(String docId, String pageId, int cropKey) =>
      p.join(docDir(docId).path, 'processed', '${pageId}_ocr_$cropKey.jpg');

  /// Removes stale OCR images for [pageId] other than [keep].
  Future<void> pruneOcrImages(
    String docId,
    String pageId, {
    String? keep,
  }) async {
    final dir = Directory(p.join(docDir(docId).path, 'processed'));
    if (!dir.existsSync()) return;
    await for (final f in dir.list()) {
      if (f is File &&
          p.basename(f.path).startsWith('${pageId}_ocr_') &&
          f.path != keep) {
        await f.delete();
      }
    }
  }

  /// Editor base preview (upright, uncropped, preview size) for a page. Keyed
  /// by the original's path so a retake or a moved original gets a new one.
  String basePreviewPath(String pageId, String originalPath) =>
      p.join(_captureTemp.path, 'base_${pageId}_${_stamp(originalPath)}.jpg');

  /// Cropped + rotated page at preview size, reused while switching filters.
  String workPath(
    String pageId,
    String originalPath,
    PageEdits edits,
  ) => p.join(
    _captureTemp.path,
    'work_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey)}.jpg',
  );

  /// The Auto filter of the page's cleaned preview (round 6; before that, of
  /// the [workPath] page), round 11c a JPEG q95 (A4): Auto, Colour Boost and Grayscale
  /// previews all start from it.
  String autoBasePath(
    String pageId,
    String originalPath,
    PageEdits edits,
  ) => p.join(
    _captureTemp.path,
    'auto_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey, edits.penMarks, DebugSwitches.textClean)}.jpg',
  );

  /// Round 6, P0-2: the page cropped, turned and cleaned once at
  /// [longEdge] (export size); round 11c a JPEG q95, no longer PNG (A4:
  /// a 2000 px PNG took seconds to write and read). [card]: the ID colour
  /// strength.
  String cleanBasePath(
    String pageId,
    String originalPath,
    PageEdits edits, {
    required int longEdge,
    required bool card,
  }) => p.join(
    _captureTemp.path,
    'clean_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey, longEdge, card)}.jpg',
  );

  /// The cleaned base at preview size, written with it: Enhance's filters
  /// start from this.
  String cleanPreviewPath(
    String pageId,
    String originalPath,
    PageEdits edits, {
    required bool card,
  }) => p.join(
    _captureTemp.path,
    'cleanprev_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey, card)}.jpg',
  );

  /// Enhance preview for one filter (sliders are applied live, not baked).
  String lookPath(
    String pageId,
    String originalPath,
    PageEdits edits,
  ) => p.join(
    _captureTemp.path,
    'look_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey, edits.filter, edits.fingersRemoved, edits.penMarks, DebugSwitches.textClean)}.jpg',
  );

  /// Round 11, P1-11: the fingers found on one crop / rotation of a page
  /// (temporary, until the user taps Remove).
  String fingerMaskTempPath(
    String pageId,
    String originalPath,
    PageEdits edits,
  ) => p.join(
    _captureTemp.path,
    'fingers_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey)}.png',
  );

  /// Round 11m, P0-49: the finger mask and outline (JSON, `[]` for none)
  /// found in the job that makes a page's cleaned base, next to its 1200 px
  /// copy ([cleanPreviewPath]): Enhance only reads them.
  static String fingerMaskFor(String cleanPreviewPath) => '$cleanPreviewPath.fingers.png';
  static String fingerOutlineFor(String cleanPreviewPath) => '$cleanPreviewPath.fingers.json';

  /// Keeps a finger mask the page now uses (Remove was tapped): it must
  /// outlive the capture temp folder. Returns its new path.
  Future<String> keepFingerMask(String pageId, String tempPath) async {
    final out = p.join(_root.path, 'fingers', '${pageId}_${newId()}.png');
    await File(out).parent.create(recursive: true);
    await File(tempPath).copy(out);
    return out;
  }

  /// The fast crop-only placeholder (P0-4) for one crop / rotation.
  String quickPath(
    String pageId,
    String originalPath,
    PageEdits edits,
  ) => p.join(
    _captureTemp.path,
    'quick_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey)}.jpg',
  );

  /// One 160 px filter thumbnail for Enhance's filter strip.
  String stripPath(
    String pageId,
    String originalPath,
    PageEdits edits,
    FilterType filter,
  ) => p.join(
    _captureTemp.path,
    'strip_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey, DebugSwitches.textClean)}_${filter.name}.jpg',
  );

  /// Sign a document (feature 4): the page without its overlays, which the
  /// screen draws as movable boxes instead.
  String signBasePath(String pageId, String originalPath, PageEdits edits) => p.join(
    _captureTemp.path,
    'sign_${pageId}_${Object.hash(_stamp(originalPath), edits.copyWith(overlays: const []))}.jpg',
  );

  /// One page rendered for export at one size and JPEG quality (P0-4).
  /// Shared by every export of the same look, so a page-size or format change
  /// doesn't re-render. Kept with the document (round 6: made right after
  /// Done, so the first Share only builds the PDF, also after a relaunch);
  /// the name must be the same on every run, so no `Object.hash` here.
  String exportPagePath(
    String docId,
    String pageId,
    String originalPath,
    PageEdits edits, {
    required String sizeKey,
    required int jpegQuality,
  }) {
    final f = File(originalPath);
    final st = f.existsSync() ? f.statSync() : null;
    final version = '${st?.size}|${st?.modified.microsecondsSinceEpoch}';
    final key = stableKey('$version|${jsonEncode(edits.toJson())}|$sizeKey|$jpegQuality');
    return p.join(docDir(docId).path, 'export', '${pageId}_${sizeKey}_$key.jpg');
  }

  /// Round 11d, P0-23: the standard export page made while the scan is
  /// still being taken (no document yet), keyed like [exportPagePath]
  /// without the document. Share and Done copy it instead of rendering.
  String warmExportPath(
    String pageId,
    String originalPath,
    PageEdits edits, {
    required String sizeKey,
    required int jpegQuality,
  }) {
    final f = File(originalPath);
    final st = f.existsSync() ? f.statSync() : null;
    final version = '${st?.size}|${st?.modified.microsecondsSinceEpoch}';
    // v1.5: which engine renders Auto / FD Magic (Remote Config switch).
    final key = stableKey('$version|${jsonEncode(edits.toJson())}|$sizeKey|$jpegQuality|${DebugSwitches.textClean}');
    return p.join(_captureTemp.path, 'warmexport_${pageId}_$key.jpg');
  }

  /// Round 11h, P0-34 / P0-37: the key of one result of a page: its
  /// original (size and time, like [exportPagePath]) and all its edits. The
  /// same on every launch, so a cache file is found by name. R2-01: the
  /// [renderVersion] is part of it, so new work never reuses a result of
  /// an older pipeline; saved pages keep their images (stored by path).
  String resultKey(String originalPath, PageEdits edits) {
    final f = File(originalPath);
    final st = f.existsSync() ? f.statSync() : null;
    // v1.5: the Remote Config switch back to the old Auto changes the look.
    return stableKey('r$renderVersion${DebugSwitches.textClean ? '' : 'old'}|${st?.size}|${st?.modified.microsecondsSinceEpoch}|${jsonEncode(edits.toJson())}');
  }

  /// R2-01: a saved page whose images are missing shows its crop (no
  /// filter, 600 px) from here until they are made again.
  String cropStandInPath(String docId, String pageId) => p.join(docDir(docId).path, 'thumb', '${pageId}_crop.jpg');

  static bool isCropStandIn(String? path) => path != null && path.endsWith('_crop.jpg');

  /// R2-09: goes up when a PDF file's thumbnail is written after its row
  /// (the row doesn't change, so Home's tile listens to this).
  static final pdfThumbs = ValueNotifier<int>(0);

  /// Round 11h, P0-34: a page's viewer caches by (page, result key, size):
  /// the display image and the 240 px thumbnail. The same look always has
  /// the same names, so it is never rendered again for a stale page list;
  /// another look has other names, so Flutter never shows an old image.
  ({String processed, String thumb}) viewerCachePaths(String docId, String pageId, String originalPath, PageEdits edits) {
    final k = resultKey(originalPath, edits);
    return (
      processed: p.join(docDir(docId).path, 'processed', '${pageId}_k${k}_full.jpg'),
      thumb: p.join(docDir(docId).path, 'thumb', '${pageId}_k${k}_240.jpg'),
    );
  }

  /// Round 11h, P0-37: the 240 px thumbnail made with a page's finished
  /// result (one filter run), before the page belongs to a document.
  String finishedThumbPath(String pageId, String originalPath, PageEdits edits) =>
      p.join(_captureTemp.path, 'fthumb_${pageId}_${resultKey(originalPath, edits)}.jpg');

  /// Round 11h, P0-37: Enhance's quick 1200 px image of one filter, shown
  /// until the finished result (made at the export size) is there.
  String quickLookPath(String pageId, String originalPath, PageEdits edits) => p.join(
    _captureTemp.path,
    'qlook_${pageId}_${Object.hash(_stamp(originalPath), edits.geometryKey, edits.filter, edits.fingersRemoved, edits.penMarks, DebugSwitches.textClean)}.jpg',
  );

  /// Removes a page's other export renders of [sizeKey] (an older look).
  Future<void> pruneExportPages(String docId, String pageId, String sizeKey, {required String keep}) async {
    final dir = Directory(p.join(docDir(docId).path, 'export'));
    if (!dir.existsSync()) return;
    await for (final f in dir.list()) {
      if (f is! File || f.path == keep) continue;
      if (p.basename(f.path).startsWith('${pageId}_${sizeKey}_')) {
        await f.delete().catchError((_) => f);
      }
    }
  }

  /// FNV-1a (64-bit) of [s] as 16 hex digits: a file-name key that, unlike
  /// `Object.hash`, is the same on every launch.
  static String stableKey(String s) {
    var h = (0xcbf29ce4 << 32) | 0x84222325; // the FNV offset basis
    for (final b in utf8.encode(s)) {
      h ^= b;
      h *= 0x100000001b3;
    }
    String hex(int v) => v.toRadixString(16).padLeft(8, '0');
    return '${hex(h >>> 32)}${hex(h & 0xffffffff)}';
  }

  /// Identifies one version of an original by its size and modification
  /// time, not its path: Done moves the file into the document folder
  /// (`adoptOriginal`, a rename keeps both), and the previews made while
  /// editing must still match it there. Names also carry the page id, and a
  /// retake over the same file changes the stamp.
  int _stamp(String originalPath) {
    final f = File(originalPath);
    if (!f.existsSync()) return 0;
    final st = f.statSync();
    return Object.hash(st.size, st.modified.microsecondsSinceEpoch);
  }

  /// True when [path] already lives inside the document's folder.
  bool isInDoc(String docId, String path) =>
      p.isWithin(docDir(docId).path, path);

  /// New, never-before-used file names for a page's viewer caches. A fresh
  /// name means Flutter's image cache can never show a stale render, so
  /// nothing has to be evicted. Old versions are removed by [pruneCaches].
  ({String processed, String thumb}) newCachePaths(
    String docId,
    String pageId,
  ) {
    final v = DateTime.now().microsecondsSinceEpoch;
    return (
      processed: p.join(docDir(docId).path, 'processed', '${pageId}_v$v.jpg'),
      thumb: p.join(docDir(docId).path, 'thumb', '${pageId}_v$v.jpg'),
    );
  }

  /// Deletes a page's cache files except [keep] (legacy fixed names too).
  Future<void> pruneCaches(
    String docId,
    String pageId, {
    Set<String> keep = const {},
  }) async {
    for (final sub in ['processed', 'thumb']) {
      final dir = Directory(p.join(docDir(docId).path, sub));
      if (!dir.existsSync()) continue;
      await for (final f in dir.list()) {
        if (f is! File || keep.contains(f.path)) continue;
        final name = p.basename(f.path);
        if (name == '$pageId.jpg' || name == '${pageId}_crop.jpg' || name.startsWith('${pageId}_v') || name.startsWith('${pageId}_k')) {
          await f.delete().catchError((_) => f);
        }
      }
    }
  }

  /// A fresh path for a raw capture / import before it belongs to a document.
  String newCapturePath(String id) => p.join(_captureTemp.path, '$id.jpg');

  /// Where a scanned page's original waits for its document (round 7,
  /// P0-3): outside temp, so the draft can be continued after a restart.
  String newOriginalPath(String id) => p.join(_draftDir.path, '$id.jpg');

  String exportPath(String fileName) => p.join(_exportTemp.path, fileName);

  /// After the share sheet or save closes (round 6, P0-3): removes the
  /// folders holding [paths] inside the export temp folder (a staging or
  /// `out_` folder). Files elsewhere, such as cached page renders, are left
  /// alone.
  Future<void> discardExportFiles(Iterable<String> paths) async {
    final dirs = {
      for (final f in paths)
        if (p.isWithin(_exportTemp.path, f)) p.dirname(f),
    };
    for (final d in dirs) {
      if (!p.isWithin(_exportTemp.path, d)) continue; // never the root
      try {
        await Directory(d).delete(recursive: true);
      } on FileSystemException {
        // Already gone, or still open somewhere: launch clears it anyway.
      }
    }
  }

  Future<void> ensureDocDirs(String docId) async {
    final d = docDir(docId);
    await Future.wait([
      Directory(p.join(d.path, 'original')).create(recursive: true),
      Directory(p.join(d.path, 'processed')).create(recursive: true),
      Directory(p.join(d.path, 'thumb')).create(recursive: true),
    ]);
  }

  /// Moves a capture into a document's `original` folder. Falls back to copy
  /// when a rename across filesystems fails.
  Future<String> adoptOriginal({
    required String sourcePath,
    required String docId,
    required String pageId,
  }) async {
    await ensureDocDirs(docId);
    final target = originalPath(docId, pageId);
    final src = File(sourcePath);
    try {
      await src.rename(target);
    } on FileSystemException {
      await src.copy(target);
      await src.delete().catchError((_) => src);
    }
    return target;
  }

  Future<void> deleteDoc(String docId) async {
    final d = docDir(docId);
    if (d.existsSync()) await d.delete(recursive: true);
  }

  Future<void> deletePageFiles(String docId, String pageId) async {
    final original = File(originalPath(docId, pageId));
    if (original.existsSync()) await original.delete();
    await pruneCaches(docId, pageId);
    final exports = Directory(p.join(docDir(docId).path, 'export'));
    if (exports.existsSync()) {
      await for (final f in exports.list()) {
        if (f is File && p.basename(f.path).startsWith('${pageId}_')) {
          await f.delete().catchError((_) => f);
        }
      }
    }
    await pruneOcrImages(docId, pageId);
    final masks = Directory(p.join(_root.path, 'fingers'));
    if (masks.existsSync()) {
      await for (final f in masks.list()) {
        if (f is File && p.basename(f.path).startsWith('${pageId}_')) {
          await f.delete().catchError((_) => f);
        }
      }
    }
  }

  Future<void> deleteFile(String? path) async {
    if (path == null) return;
    final f = File(path);
    if (f.existsSync()) await f.delete();
  }

  /// Bumped when the look of a rendered page changes (round 8: the border
  /// clean-up; 9, round 11: shadow vs object rule, bent pages; 10, round
  /// 11f / reference round 12: shadows, specks, coloured borders; 11, R2-10:
  /// colour protection on Auto and Colour boost; 12, R2-03 / R2-04: faint
  /// text protection, ink colour lift; 13, owner's 20 Dec reference: colour
  /// areas filled by blur instead of inpaint; 14, v1.5: Auto and FD Magic
  /// clean text and background apart; 15, v1.5 Build 2.4.12: Colour boost
  /// too, and Auto's stress-test tuning). R2-01:
  /// part of [resultKey] only. Saved pages keep the look they were made
  /// with until the user edits them; nothing is deleted on an update.
  static const int renderVersion = 15;

  /// Export temp + the documents' export page caches (Settings → Clear
  /// temp). R2-01: the pages' display images and thumbnails stay: they
  /// are the document as it was made.
  Future<void> clearCaches() async {
    await clearExportTemp();
    final docs = Directory(p.join(_root.path, 'docs'));
    if (!docs.existsSync()) return;
    await for (final doc in docs.list()) {
      if (doc is! Directory) continue;
      for (final sub in ['export']) {
        final d = Directory(p.join(doc.path, sub));
        if (d.existsSync()) {
          await d.delete(recursive: true);
          await d.create();
        }
      }
    }
  }

  Future<void> clearExportTemp() async {
    for (final dir in [_exportTemp, _captureTemp]) {
      if (dir.existsSync()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
    }
    if (_legacyExportCache.existsSync()) {
      await _legacyExportCache.delete(recursive: true);
    }
  }

  Future<int> usedBytes() async {
    var total = 0;
    if (!_root.existsSync()) return 0;
    await for (final e in _root.list(recursive: true, followLinks: false)) {
      if (e is File) total += await e.length();
    }
    return total;
  }
}
