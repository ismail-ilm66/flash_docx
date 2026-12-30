// Pure OpenCV steps for the image pipeline. Each function is small and
// synchronous so it can be unit-tested on sample photos and run inside an
// isolate by `OpenCvImageProcessor`.
//
// Ownership rule: a function never disposes a Mat it was given. It returns a
// new Mat the caller owns, or (where documented) the same Mat it received.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/job_abort.dart';
import 'package:flash_dox/core/utils/exif_orientation.dart';
import 'package:flash_dox/core/utils/jpeg_size.dart';
import 'package:flash_dox/core/utils/step_timer.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/models/edge_models.dart';
import 'package:flash_dox/features/editor/data/opencv/text_clean.dart';
import 'package:flash_dox/features/editor/domain/edge_models_spec.dart';
import 'package:flash_dox/features/editor/domain/quad_shape.dart';
import 'package:flash_dox/features/export/domain/entities/page_footer.dart';
import 'package:flash_dox/features/photo/domain/person_masker.dart' show personMaxCover, personMinCover;
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:opencv_dart/opencv.dart' as cv;

export 'package:flash_dox/core/utils/jpeg_size.dart' show jpegSize;
export 'package:flash_dox/features/editor/domain/quad_shape.dart' show cropSaneOn, quadSane, quadSaneOn;

part 'detect_v2.dart';

// ---------------------------------------------------------------------------
// Loading / sizing
// ---------------------------------------------------------------------------

/// Reads an image upright (round 4, P0-1).
///
/// OpenCV is always told to IGNORE the EXIF orientation, and the tag is
/// applied here instead, so a photo can never come back sideways or be
/// rotated twice whatever the OpenCV build does. Ingest bakes the tag into
/// new originals, so for them this is a plain decode; legacy files that
/// still carry a tag are handled the same way.
cv.Mat readUpright(String path, {int flags = cv.IMREAD_COLOR}) {
  final m = cv.imread(path, flags: flags | cv.IMREAD_IGNORE_ORIENTATION);
  if (m.isEmpty) {
    m.dispose();
    throw StateError('Could not decode $path');
  }
  final o = readJpegOrientation(path);
  final out = applyExifOrientation(m, o);
  if (!identical(out, m)) m.dispose();
  return out;
}

/// The EXIF orientation transform, exactly as OpenCV's own
/// `ApplyExifOrientation`. Returns [m] itself for orientation 1.
cv.Mat applyExifOrientation(cv.Mat m, int orientation) {
  switch (orientation) {
    case 2:
      return cv.flip(m, 1);
    case 3:
      return cv.flip(m, -1);
    case 4:
      return cv.flip(m, 0);
    case 5:
      return cv.transpose(m);
    case 6:
    case 7:
    case 8:
      final t = cv.transpose(m);
      final out = cv.flip(
        t,
        orientation == 6
            ? 1
            : orientation == 7
            ? -1
            : 0,
      );
      t.dispose();
      return out;
    default:
      return m;
  }
}

/// Makes a photo upright once, in place (round 5, P0-1): the EXIF tag, then
/// the rotation [captureRotation] works out from what the camera knew
/// ([meta]; null for imports, which get the tag only). The result is an
/// upright JPEG (q95) with no orientation tag; when nothing needs turning
/// the file is left byte-for-byte as it is. Returns the `[orient]` line.
///
/// With [maxLongEdge] (round 6, P0-3: scans keep 3000 px, still ~300 DPI
/// on A4) a larger photo is also shrunk, in the same single re-encode, at
/// [shrunkJpegQuality]: a 16 MP / 4 MB camera file becomes ~1.3 MB.
String normalizeCapture(String path, CaptureMeta? meta, {int? maxLongEdge}) {
  final shown = cropToShown(path, meta)?.label;
  final o = readJpegOrientation(path);
  var size = jpegSize(path);
  if (size == null) {
    final probe = cv.imread(
      path,
      flags: cv.IMREAD_REDUCED_GRAYSCALE_8 | cv.IMREAD_IGNORE_ORIENTATION,
    );
    size = (width: probe.cols, height: probe.rows);
    probe.dispose();
  }
  final rot = captureRotation(
    exif: o,
    width: size.width,
    height: size.height,
    meta: meta,
  );
  final long = math.max(size.width, size.height);
  final shrink = maxLongEdge != null && long > maxLongEdge;
  final report =
      '[orient] exif=$o ${meta ?? 'import'} pixels=${size.width}x${size.height} '
      'final=${rot.turns * 90}°${rot.mirror ? ' mirrored' : ''}'
      '${shrink ? ' shrunk to $maxLongEdge px' : ''}'
      '${shown != null ? ' shown=$shown' : ''}';
  if (o <= 1 && rot.turns == 0 && !rot.mirror && !shrink) return report;
  // A 48 MP+ photo is decoded at half size straight from the JPEG: the
  // full decode alone would be ~150 MB.
  final half = shrink && long ~/ 2 >= maxLongEdge;
  var raw = cv.imread(
    path,
    flags: (half ? cv.IMREAD_REDUCED_COLOR_2 : cv.IMREAD_COLOR) | cv.IMREAD_IGNORE_ORIENTATION,
  );
  if (raw.isEmpty) {
    raw.dispose();
    throw StateError('Could not decode $path');
  }
  if (shrink) {
    final small = fitLongEdge(raw, maxLongEdge);
    if (!identical(small, raw)) raw.dispose();
    raw = small;
  }
  final upright = applyExifOrientation(raw, o);
  if (!identical(upright, raw)) raw.dispose();
  var turned = rotateQuarterTurns(upright, rot.turns);
  if (!identical(turned, upright)) upright.dispose();
  if (rot.mirror) {
    final flipped = cv.flip(turned, 1);
    turned.dispose();
    turned = flipped;
  }
  try {
    final tmp = '$path.baking.jpg';
    writeJpeg(turned, tmp, quality: shrink ? shrunkJpegQuality : 95);
    File(tmp).renameSync(path);
    return report;
  } finally {
    turned.dispose();
  }
}

/// Round 11c, B2: a document photo is kept exactly as the camera saved it
/// (no decode, no re-encode, no shrinking: every page is made at most
/// [pageMax] long anyway). The turn it still needs (from [meta]) goes
/// into its EXIF orientation tag, which every read here applies
/// ([readUpright]). Returns the `[orient]` line.
String tagUpright(String path, CaptureMeta? meta, {String? shown}) {
  final o = readJpegOrientation(path);
  final size = jpegSize(path);
  if (size == null) return '[orient] not a JPEG: kept as is';
  final rot = captureRotation(exif: o, width: size.width, height: size.height, meta: meta);
  final report =
      '[orient] exif=$o ${meta ?? 'import'} pixels=${size.width}x${size.height} '
      'final=${rot.turns * 90}°${rot.mirror ? ' mirrored' : ''} '
      '${shown != null ? '(shown=$shown, then tag)' : '(tag only)'}';
  if (rot.turns == 0 && !rot.mirror) return report;
  writeJpegOrientation(path, composeOrientation(o, rot.turns, mirror: rot.mirror));
  return report;
}

/// The part of a photo [cropToShown] kept: fractions of the camera's
/// portrait view, and the `[orient]` label (`WxH>wxh`).
typedef ShownPart = ({String label, double left, double top, double width, double height});

/// v1.5 (fix list of 30 Dec, P1-3/4): a camera photo cut down to what the
/// preview showed. The preview is the middle of the photo cover-fitted to
/// a box of [CaptureMeta.shownAspect] (width / height, portrait UI), so the
/// photo keeps its middle part of that shape, seen in the camera's
/// portrait view (its EXIF turn, or the sensor turn for an untagged
/// landscape file, as [captureRotation] does).
///
/// A middle part is the same under any turn or flip, so it is cut in the
/// file's own pixels and the file keeps its orientation tag: no full-size
/// turn in memory, and the orientation steps after it see the file as
/// before. A photo of 6000 px or more is decoded at half size (pages are
/// at most [pageMax] long). Written back in place (q95). Returns what was
/// kept, or null when nothing was cut (no aspect, an import, a photo of
/// that shape already, a cut that wouldn't stay portrait, a decode that
/// failed): callers map the guide and the live outline only when it isn't
/// null.
ShownPart? cropToShown(String path, CaptureMeta? meta) {
  final aspect = meta?.shownAspect;
  if (meta == null || aspect == null || aspect <= 0.2 || aspect >= 1) return null;
  final o = readJpegOrientation(path);
  final size = jpegSize(path);
  if (size == null) return null;
  final rawW = size.width;
  final rawH = size.height;
  final turned = orientationSwapsAxes(o) || (o <= 1 && rawW > rawH && (meta.sensorOrientation ~/ 90).isOdd);
  final w = turned ? rawH : rawW;
  final h = turned ? rawW : rawH;
  final own = w / h;
  final cw = own > aspect ? (h * aspect).round() : w;
  final ch = own > aspect ? h : (w / aspect).round();
  // Under 1 % off: the same view; and the cut must stay portrait.
  if ((cw >= w * 0.99 && ch >= h * 0.99) || ch <= cw) return null;
  final half = math.max(rawW, rawH) ~/ 2 >= scanMaxLongEdge * 2;
  final raw = cv.imread(path, flags: (half ? cv.IMREAD_REDUCED_COLOR_2 : cv.IMREAD_COLOR) | cv.IMREAD_IGNORE_ORIENTATION);
  if (raw.isEmpty) {
    raw.dispose();
    return null;
  }
  final k = raw.cols / rawW;
  final rw = ((turned ? ch : cw) * k).round().clamp(1, raw.cols);
  final rh = ((turned ? cw : ch) * k).round().clamp(1, raw.rows);
  final roi = raw.region(cv.Rect((raw.cols - rw) ~/ 2, (raw.rows - rh) ~/ 2, rw, rh));
  try {
    final tmp = '$path.shown.jpg';
    writeJpeg(roi, tmp, quality: 95);
    if (o > 1) writeJpegOrientation(tmp, o);
    File(tmp).renameSync(path);
  } finally {
    roi.dispose();
    raw.dispose();
  }
  return (
    label: '${w}x$h>${cw}x$ch${half ? ' (1/2)' : ''}',
    left: (w - cw) / 2 / w,
    top: (h - ch) / 2 / h,
    width: cw / w,
    height: ch / h,
  );
}

/// [q] (fractions of the whole portrait view) as fractions of the [part]
/// [cropToShown] kept, clamped to it.
Quad quadIntoShown(Quad q, ShownPart part) {
  Pt map(Pt p) => Pt(
    ((p.x - part.left) / part.width).clamp(0.0, 1.0),
    ((p.y - part.top) / part.height).clamp(0.0, 1.0),
  );
  return Quad(tl: map(q.tl), tr: map(q.tr), br: map(q.br), bl: map(q.bl));
}

/// The EXIF orientation that does [exif]'s transform, then [turns]
/// clockwise quarter turns, then a left–right flip if [mirror]: found by
/// trying all eight on a small test image with the same functions the
/// reads use.
int composeOrientation(int exif, int turns, {bool mirror = false}) {
  final probe = cv.Mat.fromList(2, 3, cv.MatType.CV_8UC1, [1, 2, 3, 4, 5, 6]);
  List<int> apply(int o) {
    final a = applyExifOrientation(probe, o);
    final out = [a.rows, ...a.data];
    if (!identical(a, probe)) a.dispose();
    return out;
  }

  try {
    var want = applyExifOrientation(probe, exif);
    final turned = rotateQuarterTurns(want, turns);
    if (!identical(turned, want) && !identical(want, probe)) want.dispose();
    want = turned;
    if (mirror) {
      final f = cv.flip(want, 1);
      if (!identical(want, probe)) want.dispose();
      want = f;
    }
    final target = [want.rows, ...want.data];
    if (!identical(want, probe)) want.dispose();
    for (var o = 1; o <= 8; o++) {
      if (listEquals(apply(o), target)) return o;
    }
    return exif;
  } finally {
    probe.dispose();
  }
}

/// Long edge scans are kept at, and their JPEG quality (round 6, P0-3).
const int scanMaxLongEdge = 3000;
const int shrunkJpegQuality = 90;

/// Round 11j, P0-40: an imported picture's long edge at most (the camera's
/// own ~8 MP photo is 3264 × 2448).
const int importMaxLongEdge = 3264;

/// What kind of picture [path] is, from its first bytes: `jpeg`, `png`,
/// `webp`, `heic` or `other`.
String imageFormat(String path) {
  final List<int> head;
  try {
    final f = File(path).openSync();
    try {
      head = f.readSync(16);
    } finally {
      f.closeSync();
    }
  } on FileSystemException {
    return 'other';
  }
  bool at(int i, String s) => head.length >= i + s.length && String.fromCharCodes(head.sublist(i, i + s.length)) == s;
  if (head.length >= 2 && head[0] == 0xFF && head[1] == 0xD8) return 'jpeg';
  if (head.length >= 4 && head[0] == 0x89 && at(1, 'PNG')) return 'png';
  if (at(0, 'RIFF') && at(8, 'WEBP')) return 'webp';
  if (at(4, 'ftyp') && ['heic', 'heix', 'hevc', 'hevx', 'heim', 'heis', 'mif1', 'msf1', 'avif'].any((b) => at(8, b))) return 'heic';
  return 'other';
}

/// Round 11j, P0-40: an imported picture becomes a page original exactly
/// like a camera photo: upright (its EXIF turn applied to the pixels), at
/// most [importMaxLongEdge] long, a JPEG (q90), a PNG's transparency on
/// white. A large JPEG is decoded at 1/2, 1/4 or 1/8 straight from the
/// file (long edge still 3264–6528 px), never in full. A JPEG that is
/// already upright and small enough is copied as it is. Writes [out]
/// (under a temp name, then renamed) and returns the log fields.
({String format, String input, String output, int reduced, int exif, bool copied}) importOriginal(String src, String out) {
  final format = imageFormat(src);
  final header = format == 'jpeg' ? jpegSize(src) : null;
  final exif = format == 'jpeg' ? readJpegOrientation(src) : 1;
  File(out).parent.createSync(recursive: true);
  if (header != null && exif <= 1 && math.max(header.width, header.height) <= importMaxLongEdge) {
    File(src).copySync(out);
    final size = '${header.width}x${header.height}';
    return (format: format, input: size, output: size, reduced: 1, exif: exif, copied: true);
  }
  var reduced = 1;
  if (header != null) {
    final long = math.max(header.width, header.height);
    while (reduced < 8 && long / (reduced * 2) >= importMaxLongEdge) {
      reduced *= 2;
    }
  }
  const flagsByScale = {1: cv.IMREAD_COLOR, 2: cv.IMREAD_REDUCED_COLOR_2, 4: cv.IMREAD_REDUCED_COLOR_4, 8: cv.IMREAD_REDUCED_COLOR_8};
  cv.Mat img;
  if (format == 'jpeg') {
    img = readUpright(src, flags: flagsByScale[reduced]!);
  } else {
    final raw = cv.imread(src, flags: cv.IMREAD_UNCHANGED);
    if (raw.isEmpty) {
      raw.dispose();
      throw StateError('Could not decode $src ($format)');
    }
    img = _toBgrOnWhite(raw);
    if (!identical(img, raw)) raw.dispose();
  }
  final input = header == null ? '${img.cols}x${img.rows}' : '${header.width}x${header.height}';
  try {
    final sized = fitLongEdge(img, math.min(importMaxLongEdge, math.max(img.cols, img.rows)));
    try {
      final tmp = '$out.part.jpg';
      writeJpeg(sized, tmp, quality: shrunkJpegQuality);
      File(tmp).renameSync(out);
      return (format: format, input: input, output: '${sized.cols}x${sized.rows}', reduced: reduced, exif: exif, copied: false);
    } finally {
      disposeUnless(sized, img);
    }
  } finally {
    img.dispose();
  }
}

/// 8-bit BGR from any decoded picture: grey to colour, 16-bit to 8-bit, and
/// a transparent picture (a PNG screenshot) flattened onto white.
cv.Mat _toBgrOnWhite(cv.Mat raw) {
  var m = raw;
  if (m.type.depth != cv.MatType.CV_8U) {
    final eight = m.convertTo(cv.MatType.CV_8UC(m.channels), alpha: m.type.depth == cv.MatType.CV_16U ? 1 / 257 : 1);
    if (!identical(m, raw)) m.dispose();
    m = eight;
  }
  if (m.channels == 1) {
    final c = cv.cvtColor(m, cv.COLOR_GRAY2BGR);
    if (!identical(m, raw)) m.dispose();
    return c;
  }
  if (m.channels != 4) return m;
  final ch = cv.split(m);
  final alpha = ch[3].convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
  final bgr = cv.merge(cv.VecMat.fromList([ch[0], ch[1], ch[2]]));
  final f = bgr.convertTo(cv.MatType.CV_32FC3);
  final a3 = cv.merge(cv.VecMat.fromList([alpha, alpha, alpha]));
  // out = bgr · α + 255 · (1 − α)
  final inv = a3.convertTo(cv.MatType.CV_32FC3, alpha: -255, beta: 255);
  final kept = cv.multiply(f, a3);
  final blended = cv.add(kept, inv);
  final out = blended.convertTo(cv.MatType.CV_8UC3);
  for (final x in [...ch, alpha, bgr, f, a3, inv, kept, blended]) {
    x.dispose();
  }
  if (!identical(m, raw)) m.dispose();
  return out;
}

/// Imports: the EXIF tag only.
void bakeOrientation(String path) => normalizeCapture(path, null);

/// Decodes at 1/2 or 1/4 scale straight from the JPEG when the photo is far
/// larger than [targetLongEdge] (48–200 MP sensors). Halves or quarters the
/// decode time and peak memory; the result is still ≥ [targetLongEdge].
cv.Mat readUprightAtMost(String path, int targetLongEdge) {
  final size = jpegSize(path);
  var flags = cv.IMREAD_COLOR;
  if (size != null) {
    final long = math.max(size.width, size.height);
    if (long >= targetLongEdge * 4) {
      flags = cv.IMREAD_REDUCED_COLOR_4;
    } else if (long >= targetLongEdge * 2) {
      flags = cv.IMREAD_REDUCED_COLOR_2;
    }
  }
  return readUpright(path, flags: flags);
}

/// Previews only: decodes at 1/2 or 1/4 scale when the CROPPED part of the
/// photo still has ≥ 1.25× [outLongEdge] pixels afterwards. A 12 MP page at
/// 1200 px decodes at 1/2 (a quarter of the pixels), the 600 px placeholder
/// at 1/4. Exports keep the full decode (their output must not change).
cv.Mat readUprightForCrop(String path, Quad? crop, int outLongEdge) {
  final size = jpegSize(path);
  var flags = cv.IMREAD_COLOR;
  if (size != null) {
    // Upright size: EXIF orientations 5–8 swap width and height.
    final swap = readJpegOrientation(path) >= 5;
    final w = swap ? size.height : size.width;
    final h = swap ? size.width : size.height;
    final b = (crop ?? Quad.full()).bounds();
    final cropLong = math.max((b.right - b.left) * w, (b.bottom - b.top) * h);
    final need = outLongEdge * 1.25;
    if (cropLong >= need * 4) {
      flags = cv.IMREAD_REDUCED_COLOR_4;
    } else if (cropLong >= need * 2) {
      flags = cv.IMREAD_REDUCED_COLOR_2;
    }
  }
  return readUpright(path, flags: flags);
}

/// Returns a copy downscaled so the long edge is at most [longEdge], using
/// area averaging. Returns [src] itself (NOT a copy) when it is already small
/// enough; never enlarges and never disposes [src].
cv.Mat fitLongEdge(cv.Mat src, int longEdge) {
  final long = math.max(src.cols, src.rows);
  if (long <= longEdge) return src;
  final k = longEdge / long;
  return cv.resize(
    src,
    (math.max(1, (src.cols * k).round()), math.max(1, (src.rows * k).round())),
    interpolation: cv.INTER_AREA,
  );
}

/// Disposes [m] unless it is the very same object as [keep].
void disposeUnless(cv.Mat m, cv.Mat keep) {
  if (!identical(m, keep)) m.dispose();
}

// ---------------------------------------------------------------------------
// Edge detection — port of `detect_document()` in tool/reference/
// flashdox_reference.py (owner's reference). Keep the two in step.
// ---------------------------------------------------------------------------

const int kDetectLongEdge = 800;
const double kMinAreaFrac = 0.05;

class DetectionReport {
  const DetectionReport({
    required this.quad,
    required this.score,
    required this.elapsed,
    required this.strategy,
    required this.candidates,
    this.ranked = const [],
  });

  /// Normalised corners TL, TR, BR, BL, or null when nothing convincing.
  final Quad? quad;
  final double score;
  final Duration elapsed;

  /// Map that produced the winner: `edges`, `bright`, `lowsat`, or `none`.
  final String strategy;
  final int candidates;

  /// Up to five best candidates, best first (used for magnetic corners).
  final List<Quad> ranked;

  bool get found => quad != null;

  @override
  String toString() =>
      'edges: ${found ? 'found' : 'none'} via $strategy score=${score.toStringAsFixed(3)} '
      'candidates=$candidates in ${elapsed.inMilliseconds} ms';
}

/// A point in pixels.
typedef XY = ({double x, double y});

/// Finds the document in [bgr] (upright BGR, any size).
///
/// [aspectHint] favours the ID-1 (1.585) or ID-3 (1.42) shape. When
/// [searchArea] is given (normalised; the guide frame in ID / passport
/// modes) that area plus a 20 % margin is searched first, then the photo.
///
/// [imported] (gallery, Files, share-in; round 11, P0-5): a page needs paper
/// on 2 sides of the image, not 3, to count as already filling it. With
/// [fillsFrame] false that check is skipped (snap targets want real lines).
/// R2-16 §1.2: checked before the search again (R2-05 undone: an already
/// cropped picture got a box made from its own table lines).
DetectionReport detectDocument(
  cv.Mat bgr, {
  double? aspectHint,
  ({double left, double top, double right, double bottom})? searchArea,
  bool imported = false,
  bool fillsFrame = true,
}) {
  final sw = Stopwatch()..start();
  if (searchArea != null) {
    final mx = (searchArea.right - searchArea.left) * 0.2;
    final my = (searchArea.bottom - searchArea.top) * 0.2;
    final l = (searchArea.left - mx).clamp(0.0, 1.0);
    final t = (searchArea.top - my).clamp(0.0, 1.0);
    final r = (searchArea.right + mx).clamp(0.0, 1.0);
    final b = (searchArea.bottom + my).clamp(0.0, 1.0);
    final rx = (l * bgr.cols).floor();
    final ry = (t * bgr.rows).floor();
    final rw = ((r - l) * bgr.cols).floor();
    final rh = ((b - t) * bgr.rows).floor();
    if (rw > 16 && rh > 16) {
      final roi = bgr.region(cv.Rect(rx, ry, rw, rh));
      final local = roi.clone();
      roi.dispose();
      final inner = _detect(local, aspectHint);
      local.dispose();
      // R2-08 a: checked again before it is returned (on the searched area).
      if (inner.found && quadSaneOn(inner.quad!, rw, rh)) {
        Quad toFull(Quad q) => Quad(
          tl: Pt((rx + q.tl.x * rw) / bgr.cols, (ry + q.tl.y * rh) / bgr.rows),
          tr: Pt((rx + q.tr.x * rw) / bgr.cols, (ry + q.tr.y * rh) / bgr.rows),
          br: Pt((rx + q.br.x * rw) / bgr.cols, (ry + q.br.y * rh) / bgr.rows),
          bl: Pt((rx + q.bl.x * rw) / bgr.cols, (ry + q.bl.y * rh) / bgr.rows),
        );
        sw.stop();
        return DetectionReport(
          quad: toFull(inner.quad!),
          score: inner.score,
          elapsed: sw.elapsed,
          strategy: '${inner.strategy} (guide area)',
          candidates: inner.candidates,
          ranked: inner.ranked.map(toFull).toList(),
        );
      }
    }
  }
  final r = _detect(bgr, aspectHint, imported: imported, fillsFrame: fillsFrame);
  sw.stop();
  // R2-08 a: checked again before it is returned; else the next ranked
  // one; else none ("Couldn't find the edges", the default inset frame).
  final sane = [for (final q in r.ranked) if (quadSaneOn(q, bgr.cols, bgr.rows)) q];
  final keep = r.quad != null && quadSaneOn(r.quad!, bgr.cols, bgr.rows) ? r.quad : (sane.isEmpty ? null : sane.first);
  return DetectionReport(
    quad: keep,
    elapsed: sw.elapsed,
    strategy: keep == null && r.quad != null ? 'none (not sane)' : r.strategy,
    score: keep == null ? 0 : r.score,
    candidates: r.candidates,
    ranked: sane,
  );
}

/// Round 11l, P1-26: where the last [detectDocument] in this isolate spent
/// its time (`fills=… prep=… maps=… hough=N/… contours=N/… score=N/…`), for
/// the `detect` log line.
String detectTrace = '';

DetectionReport _detect(cv.Mat bgr, double? target, {bool imported = false, bool fillsFrame = true}) {
  final hFull = bgr.rows;
  final wFull = bgr.cols;
  final lapSw = Stopwatch()..start();
  final trace = <String>[];
  void lap(String name) {
    trace.add('$name=${lapSw.elapsedMilliseconds}ms');
    lapSw.reset();
    detectTrace = trace.join(' ');
  }
  // Round 11, P0-5: a page that already fills the photo (an import cropped
  // before, or a page shot close up). Detection would only find lines
  // inside it (a header box, a table) and crop wrongly.
  final fills = target == null && fillsFrame && pageFillsFrame(bgr, imported: imported);
  lap('fills');
  if (fills) {
    final full = Quad.full();
    return DetectionReport(
      quad: full,
      score: 1,
      elapsed: Duration.zero,
      strategy: 'fills-frame',
      candidates: 1,
      ranked: [full],
    );
  }
  var scale = kDetectLongEdge / math.max(hFull, wFull);
  final cv.Mat small;
  if (scale < 1) {
    // Truncation like the reference's int(W * scale).
    small = cv.resize(bgr, (
      (wFull * scale).toInt(),
      (hFull * scale).toInt(),
    ), interpolation: cv.INTER_AREA);
  } else {
    small = bgr.clone();
    scale = 1;
  }
  final hi = small.rows;
  final wi = small.cols;
  final h = hi.toDouble();
  final w = wi.toDouble();
  final imgArea = h * w;

  // Gradients for the edge support check (on the blurred grey copy).
  final gray8 = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  final grayBlur = cv.gaussianBlur(gray8, (5, 5), 0);
  gray8.dispose();
  final grayF = grayBlur.convertTo(cv.MatType.CV_32FC1);
  final gxM = cv.sobel(grayF, cv.MatType.CV_32F, 1, 0);
  final gyM = cv.sobel(grayF, cv.MatType.CV_32F, 0, 1);
  final magM = cv.magnitude(gxM, gyM);
  final grads = (gx: _floats(gxM), gy: _floats(gyM), mag: _floats(magM), w: wi, h: hi);
  // Once per photo, on every 4th row and column (round 11c).
  final magThr = math.max(12.0, _percentileOf(_subList(grads.mag, wi, hi), 75));
  for (final m in [grayF, gxM, gyM, magM]) {
    m.dispose();
  }
  final smallBlur = cv.gaussianBlur(small, (5, 5), 0);
  final labSmall = cv.cvtColor(smallBlur, cv.COLOR_BGR2Lab);
  smallBlur.dispose();
  final labData = Uint8List.fromList(labSmall.data);
  labSmall.dispose();

  lap('prep');
  // Round 11l, P1-28: the candidate maps (their big openings took ~2 s on
  // the test phone at 800 px) are built at 500 px with kernels scaled to
  // match, then scaled back up: contours, scoring and the corners stay at
  // the detection size.
  final mapScale = math.min(1.0, kMapLongEdge / math.max(wi, hi));
  final mapSrc = mapScale < 1
      ? cv.resize(small, ((wi * mapScale).round(), (hi * mapScale).round()), interpolation: cv.INTER_AREA)
      : small;
  final maps = [
    for (final (name, m) in _candidateMaps(mapSrc, scale: mapScale))
      (name, mapScale < 1 ? _upNearest(m, wi, hi) : m),
  ];
  if (!identical(mapSrc, small)) mapSrc.dispose();
  small.dispose();
  lap('maps');
  final found = <_Candidate>[];
  final qm = cv.Mat.zeros(hi, wi, cv.MatType.CV_8UC1);
  final both = cv.Mat.zeros(hi, wi, cv.MatType.CV_8UC1);
  // Share of the quad [q] that [area] covers.
  double coverOf(List<XY> q, cv.Mat area) {
    qm.setTo(cv.Scalar.all(0));
    final pts = cv.VecVecPoint.fromList([
      [for (final p in q) cv.Point(p.x.toInt(), p.y.toInt())],
    ]);
    cv.fillPoly(qm, pts, cv.Scalar.all(255));
    pts.dispose();
    cv.bitwiseAND(qm, area, dst: both);
    return cv.countNonZero(both) / math.max(1.0, cv.countNonZero(qm).toDouble());
  }

  int onBorderOf(List<XY> q) {
    final m = 0.02 * math.max(w, h);
    return q.where((p) => p.x < m || p.y < m || p.x > w - 1 - m || p.y > h - 1 - m).length;
  }

  double aspectFactor(List<XY> q) =>
      target == null ? 1 : math.max(0.05, 1.0 - (quadAspect(q) - target).abs() / target * 2.5);

  // Round 11, P0-6: quads from the longest straight lines, scored against
  // the paper-like area (bright OR pale): a white page on a pale folder.
  final byName = {for (final (n, m) in maps) n: m};
  final paper = cv.bitwiseOR(byName['bright']!, byName['lowsat']!);
  for (final raw in _houghQuads(grayBlur, wi, hi)) {
    final q = orderCorners(raw);
    if (!quadSane(q, w, h)) continue;
    final frac = _polyArea(q) / imgArea;
    if (frac > 0.98 || frac < kMinAreaFrac) continue;
    final rect = cornerAnglesScore(q);
    if (rect < 0.55) continue;
    final cover = coverOf(q, paper);
    final pre = math.sqrt(frac) * rect * cover * cover * aspectFactor(q);
    found.add((pre: pre, q: q, onBorder: onBorderOf(q), frac: frac, src: 'hough/lines'));
  }
  paper.dispose();
  grayBlur.dispose();
  lap('hough=${found.length}');
  var contourCount = 0;

  for (final (name, map) in maps) {
    final retr = name == 'edges' ? cv.RETR_LIST : cv.RETR_EXTERNAL;
    final (contours, hierarchy) = cv.findContours(map, retr, cv.CHAIN_APPROX_SIMPLE);
    contourCount += contours.length;
    for (var i = 0; i < contours.length; i++) {
      final c = contours[i];
      final area = cv.contourArea(c);
      if (area < kMinAreaFrac * imgArea) continue;
      final cands = <(String, List<XY>)>[];
      final q0 = _quadFromContour(c);
      if (q0 != null) cands.add(('hull', q0));
      // A region merged with something else (another sheet, a pale table
      // corner): also quads from straight stretches of its outline.
      if (name != 'edges') {
        for (final qq in _lineQuads(c, wi, hi)) {
          cands.add(('lines', qq));
        }
      }
      if (cands.isEmpty) continue;
      final region = cv.Mat.zeros(hi, wi, cv.MatType.CV_8UC1);
      cv.drawContours(region, contours, i, cv.Scalar.all(255), thickness: -1);
      for (final (kind, raw) in cands) {
        var q = orderCorners(raw);
        if (name != 'edges' && kind == 'hull') {
          // Round 8: no longer pushed 2 % outward (it pulled table into the
          // crop); still clipped to the photo like the reference.
          q = [for (final p in q) (x: p.x.clamp(0.0, w - 1), y: p.y.clamp(0.0, h - 1))];
        }
        if (!quadSane(q, w, h)) continue;
        final qa = _polyArea(q);
        final frac = qa / imgArea;
        if (frac > 0.98 || frac < kMinAreaFrac) continue;
        final onBorder = onBorderOf(q);
        final rect = cornerAnglesScore(q);
        if (rect < 0.55) continue;
        final cover = name == 'edges' ? math.min(1.0, area / math.max(1.0, qa)) : coverOf(q, region);
        var pre = math.sqrt(frac) * rect * cover * cover;
        // The edge map has an artificial border line.
        if (name == 'edges') pre *= math.pow(0.45, onBorder).toDouble();
        pre *= aspectFactor(q);
        found.add((pre: pre, q: q, onBorder: onBorder, frac: frac, src: '$name/$kind'));
      }
      region.dispose();
    }
    contours.dispose();
    hierarchy.dispose();
    map.dispose();
  }
  qm.dispose();
  both.dispose();
  lap('contours=$contourCount/${found.length}');

  // Edge support is the expensive part: only the 16 best candidates.
  final order = List.generate(found.length, (i) => i)
    ..sort((a, b) {
      final c = found[b].pre.compareTo(found[a].pre);
      return c != 0 ? c : a - b; // stable, like Python's sorted
    });
  final scored = <({List<XY> q, double score, String src})>[];
  for (final i in order.take(16)) {
    final f = found[i];
    final sup = _edgeSupport(f.q, grads, magThr);
    // 3+ corners on the border is usually the photo frame itself: keep it
    // only when clearly smaller AND its outline follows real edges.
    if (f.onBorder >= 3 && (f.frac > 0.90 || sup.mean < 0.45)) continue;
    var score = f.pre * (0.25 + 0.75 * sup.mean) * (0.6 + 0.4 * sup.min);
    // Straight-line quads must also separate paper from something else.
    if (f.src.startsWith('hough')) score *= 0.3 + 0.7 * _sideContrast(f.q, labData, wi, hi);
    scored.add((q: f.q, score: score, src: f.src));
  }
  lap('score=${scored.length}');

  if (scored.isEmpty) {
    return DetectionReport(
      quad: null,
      score: 0,
      elapsed: Duration.zero,
      strategy: 'none',
      candidates: found.length,
    );
  }
  // The first candidate with the top score wins, as in the reference.
  var best = scored.first;
  for (final s in scored) {
    if (s.score > best.score) best = s;
  }
  final ranked = [...scored]..sort((a, b) => b.score.compareTo(a.score));
  Quad norm(List<XY> q) => Quad(
    tl: Pt(q[0].x / scale / wFull, q[0].y / scale / hFull),
    tr: Pt(q[1].x / scale / wFull, q[1].y / scale / hFull),
    br: Pt(q[2].x / scale / wFull, q[2].y / scale / hFull),
    bl: Pt(q[3].x / scale / wFull, q[3].y / scale / hFull),
  );
  return DetectionReport(
    quad: norm(best.q),
    score: best.score,
    elapsed: Duration.zero,
    strategy: best.src,
    candidates: found.length,
    ranked: ranked.take(5).map((s) => norm(s.q)).toList(),
  );
}

typedef _Candidate = ({double pre, List<XY> q, int onBorder, double frac, String src});

typedef _Grads = ({Float32List gx, Float32List gy, Float32List mag, int w, int h});

/// Reference `page_fills_frame` (round 11, P0-5): the page already fills
/// the photo when 60 %+ of a 3 % strip along a side is paper (bright,
/// > 72 % of the 90th-percentile brightness, and unsaturated, S < 60) on
/// 2 sides for imports, 3 for camera photos.
bool pageFillsFrame(cv.Mat bgr, {bool imported = false}) {
  final s = 800.0 / math.max(bgr.rows, bgr.cols);
  final im = s < 1 ? cv.resize(bgr, (0, 0), fx: s, fy: s, interpolation: cv.INTER_AREA) : bgr;
  final hsv = cv.cvtColor(im, cv.COLOR_BGR2HSV);
  if (!identical(im, bgr)) im.dispose();
  final h = hsv.rows;
  final w = hsv.cols;
  final ch = cv.split(hsv);
  hsv.dispose();
  try {
    final vLim = 0.72 * _pct8(_sub8(ch[2]), 90);
    final v = ch[2].data;
    final sat = ch[1].data;
    bool isPaper(int i) => v[i] > vLim && sat[i] < 60;
    final b = math.max(3, (0.03 * math.min(h, w)).toInt());
    double strip(int x0, int x1, int y0, int y1) {
      var n = 0;
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          if (isPaper(y * w + x)) n++;
        }
      }
      return n / ((x1 - x0) * (y1 - y0));
    }

    final sides = [strip(0, w, 0, b), strip(0, w, h - b, h), strip(0, b, 0, h), strip(w - b, w, 0, h)];
    return sides.where((p) => p >= 0.6).length >= (imported ? 2 : 3);
  } finally {
    ch.dispose();
  }
}

/// Reference `detect_live` (round 11b, P0-15): the same detector as a
/// photo on a small camera frame (scaled to [liveSize] long side if it is
/// bigger). Normalised corners, or null.
Quad? detectLive(cv.Mat smallBgr, {int liveSize = 320}) {
  final long = math.max(smallBgr.rows, smallBgr.cols);
  final m = long > liveSize + 8
      ? cv.resize(smallBgr, (smallBgr.cols * liveSize ~/ long, smallBgr.rows * liveSize ~/ long), interpolation: cv.INTER_AREA)
      : smallBgr;
  try {
    final r = detectDocument(m);
    if (r.quad == null || r.score <= 0) return null;
    return r.quad;
  } finally {
    disposeUnless(m, smallBgr);
  }
}

/// numpy's `round` (half to even), which the reference uses for pixel
/// positions.
int _roundHalfEven(double v) {
  final f = v.floorToDouble();
  final d = v - f;
  if (d > 0.5) return f.toInt() + 1;
  if (d < 0.5) return f.toInt();
  return f.toInt().isEven ? f.toInt() : f.toInt() + 1;
}

/// `np.linspace(a, b, n)`.
List<double> _linspace(double a, double b, int n) {
  final step = (b - a) / (n - 1);
  return [for (var i = 0; i < n; i++) i == n - 1 ? b : a + i * step];
}

/// Reference `_edge_support`: how much of the quad's outline lies on a real
/// edge. Per side, 40 points (corners skipped) look up to 3 px across the
/// side for a strong gradient pointing across it. (mean, min) of the four
/// sides, 0..1: a side along the photo border or across a table gets ~0, a
/// real page edge ~0.6–1.
({double mean, double min}) _edgeSupport(List<XY> q, _Grads g, double thr) {
  final sides = <double>[];
  for (var i = 0; i < 4; i++) {
    final a = q[i];
    final b = q[(i + 1) % 4];
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 8) {
      sides.add(0);
      continue;
    }
    final nx = -dy / len;
    final ny = dx / len;
    var hits = 0;
    var tot = 0;
    for (final f in _linspace(0.08, 0.92, 40)) {
      final px = a.x + dx * f;
      final py = a.y + dy * f;
      tot++;
      for (final off in const [0, -1, 1, -2, 2, -3, 3]) {
        final x = _roundHalfEven(px + nx * off);
        final y = _roundHalfEven(py + ny * off);
        if (x < 0 || x >= g.w || y < 0 || y >= g.h) continue;
        final k = y * g.w + x;
        final m = g.mag[k];
        if (m > thr && ((g.gx[k] * nx + g.gy[k] * ny) / (m + 1e-6)).abs() > 0.75) {
          hits++;
          break;
        }
      }
    }
    sides.add(hits / math.max(1, tot));
  }
  return (mean: sides.reduce((a, b) => a + b) / 4, min: sides.reduce(math.min));
}

/// OpenCV's `isContourConvex` on float points: every turn the same way
/// (a straight or reversed turn is not convex).
bool _isConvex(List<XY> p) {
  final n = p.length;
  var prev = p[(n - 2 + n) % n];
  var cur = p[n - 1];
  var dx0 = cur.x - prev.x;
  var dy0 = cur.y - prev.y;
  var orientation = 0;
  for (var i = 0; i < n; i++) {
    prev = cur;
    cur = p[i];
    final dx = cur.x - prev.x;
    final dy = cur.y - prev.y;
    final dxdy0 = dx * dy0;
    final dydx0 = dy * dx0;
    orientation |= dydx0 > dxdy0 ? 1 : (dydx0 < dxdy0 ? 2 : 3);
    if (orientation == 3) return false;
    dx0 = dx;
    dy0 = dy;
  }
  return true;
}

/// Where the lines through segments [s1] and [s2] meet, or null if parallel.
XY? _lineIntersection((XY, XY) s1, (XY, XY) s2) {
  final (p, p2) = s1;
  final (q, q2) = s2;
  final rx = p2.x - p.x;
  final ry = p2.y - p.y;
  final tx = q2.x - q.x;
  final ty = q2.y - q.y;
  final den = rx * ty - ry * tx;
  if (den.abs() < 1e-6) return null;
  final u = ((q.x - p.x) * ty - (q.y - p.y) * tx) / den;
  return (x: p.x + u * rx, y: p.y + u * ry);
}

/// The corners where 4 lines meet in turn, when all lie within 4 % of the
/// photo and form a convex quad; clipped to the photo.
List<XY>? _quadFromLines(List<(XY, XY)> lines, int w, int h) {
  final mx = 0.04 * w;
  final my = 0.04 * h;
  final pts = <XY>[];
  for (var k = 0; k < 4; k++) {
    final pt = _lineIntersection(lines[k], lines[(k + 1) % 4]);
    if (pt == null || pt.x < -mx || pt.x > w - 1 + mx || pt.y < -my || pt.y > h - 1 + my) return null;
    pts.add(pt);
  }
  if (!_isConvex(pts)) return null;
  return [for (final p in pts) (x: p.x.clamp(0.0, w - 1.0), y: p.y.clamp(0.0, h - 1.0))];
}

/// Every way to pick [k] of [n] indices, in Python's `combinations` order.
Iterable<List<int>> _combinations(int n, int k) sync* {
  if (k > n) return;
  final idx = List.generate(k, (i) => i);
  while (true) {
    yield List.of(idx);
    var i = k - 1;
    while (i >= 0 && idx[i] == i + n - k) {
      i--;
    }
    if (i < 0) return;
    idx[i]++;
    for (var j = i + 1; j < k; j++) {
      idx[j] = idx[j - 1] + 1;
    }
  }
}

/// Reference `_line_quads`: quads from 4 straight stretches of a region's
/// outline, extended until they meet. Finds the page when its region has
/// merged with another sheet behind it (one corner hidden).
List<List<XY>> _lineQuads(cv.VecPoint c, int w, int h, {int maxLines = 9}) {
  final peri = cv.arcLength(c, true);
  final approx = cv.approxPolyDP(c, 0.01 * peri, true);
  final poly = [for (var i = 0; i < approx.length; i++) (x: approx[i].x.toDouble(), y: approx[i].y.toDouble())];
  approx.dispose();
  final n = poly.length;
  if (n < 4) return const [];
  final minLen = 0.10 * math.min(w, h);
  final segs = <(int, (XY, XY), double)>[];
  for (var i = 0; i < n; i++) {
    final a = poly[i];
    final b = poly[(i + 1) % n];
    final len = math.sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y));
    if (len >= minLen) segs.add((i, (a, b), len));
  }
  // Longest first (stable), at most [maxLines], back in outline order.
  final longest = List.generate(segs.length, (i) => i)
    ..sort((a, b) {
      final c = segs[b].$3.compareTo(segs[a].$3);
      return c != 0 ? c : a - b;
    });
  final kept = [for (final i in longest.take(maxLines)) segs[i]]..sort((a, b) => a.$1 - b.$1);
  if (kept.length < 4) return const [];
  return [
    for (final combo in _combinations(kept.length, 4))
      ?_quadFromLines([for (final k in combo) kept[k].$2], w, h),
  ];
}

/// Reference `_hough_quads` (round 11, P0-6): quads from the longest
/// straight lines in the photo, 2 roughly horizontal + 2 roughly vertical,
/// extended until they meet. Finds a white page on a pale folder, where
/// every brightness / colour map merges the two.
List<List<XY>> _houghQuads(cv.Mat grayU8, int w, int h, {int maxPerGroup = 6}) {
  final edges = cv.canny(grayU8, 40, 120);
  final raw = cv.HoughLinesP(edges, 1, math.pi / 180, 60, minLineLength: (0.25 * math.min(w, h)).toInt().toDouble(), maxLineGap: 15);
  edges.dispose();
  try {
    if (raw.isEmpty) return const [];
    final data = raw.isContinuous ? raw.data : raw.clone().data;
    final ints = data.buffer.asInt32List(data.offsetInBytes, raw.rows * 4);
    final hor = <((XY, XY), double)>[];
    final ver = <((XY, XY), double)>[];
    for (var i = 0; i < raw.rows; i++) {
      final x1 = ints[i * 4].toDouble();
      final y1 = ints[i * 4 + 1].toDouble();
      final x2 = ints[i * 4 + 2].toDouble();
      final y2 = ints[i * 4 + 3].toDouble();
      final ang = math.atan2(y2 - y1, x2 - x1) * 180 / math.pi % 180;
      final seg = (((x: x1, y: y1), (x: x2, y: y2)), math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1)));
      if (ang < 35 || ang > 145) {
        hor.add(seg);
      } else if (ang > 55 && ang < 125) {
        ver.add(seg);
      }
    }
    // The longest line of each "track" (lines within 2 % are the same edge).
    List<(XY, XY)> merge(List<((XY, XY), double)> group, {required bool horizontal}) {
      final order = List.generate(group.length, (i) => i)
        ..sort((a, b) {
          final c = group[b].$2.compareTo(group[a].$2);
          return c != 0 ? c : a - b;
        });
      double pos((XY, XY) s) => horizontal ? (s.$1.y + s.$2.y) / 2 : (s.$1.x + s.$2.x) / 2;
      final tol = 0.02 * (horizontal ? h : w);
      final out = <(XY, XY)>[];
      for (final i in order) {
        final g = group[i].$1;
        if (out.every((o) => (pos(g) - pos(o)).abs() > tol)) out.add(g);
        if (out.length >= maxPerGroup) break;
      }
      return out;
    }

    final hs = merge(hor, horizontal: true);
    final vs = merge(ver, horizontal: false);
    if (hs.length < 2 || vs.length < 2) return const [];
    final out = <List<XY>>[];
    for (final hp in _combinations(hs.length, 2)) {
      final t1 = hs[hp[0]];
      final t2 = hs[hp[1]];
      final (top, bot) = (t1.$1.y + t1.$2.y) < (t2.$1.y + t2.$2.y) ? (t1, t2) : (t2, t1);
      for (final vp in _combinations(vs.length, 2)) {
        final v1 = vs[vp[0]];
        final v2 = vs[vp[1]];
        final (lef, rig) = (v1.$1.x + v1.$2.x) < (v2.$1.x + v2.$2.x) ? (v1, v2) : (v2, v1);
        final q = _quadFromLines([top, rig, bot, lef], w, h);
        if (q != null) out.add(q);
      }
    }
    return out;
  } finally {
    raw.dispose();
  }
}

/// Reference `_side_contrast` (round 11, P0-6): mean Lab colour difference
/// (0..1 after /20) between just inside and just outside the quad's sides.
/// A real page edge separates paper from something else; a printed rule
/// inside the page has paper on both sides. [lab] is the blurred small
/// photo in 8-bit Lab, interleaved.
double _sideContrast(List<XY> q, Uint8List lab, int w, int h, {int off = 8}) {
  final cx = (q[0].x + q[1].x + q[2].x + q[3].x) / 4;
  final cy = (q[0].y + q[1].y + q[2].y + q[3].y) / 4;
  final vals = <double>[];
  for (var i = 0; i < 4; i++) {
    final a = q[i];
    final b = q[(i + 1) % 4];
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 8) {
      vals.add(0);
      continue;
    }
    var nx = -dy / len;
    var ny = dx / len;
    // Make n point inwards.
    if ((cx - (a.x + b.x) / 2) * nx + (cy - (a.y + b.y) / 2) * ny < 0) {
      nx = -nx;
      ny = -ny;
    }
    final des = <double>[];
    for (final f in _linspace(0.1, 0.9, 25)) {
      final px = a.x + dx * f;
      final py = a.y + dy * f;
      final xi = (px + nx * off).toInt();
      final yi = (py + ny * off).toInt();
      final xo = (px - nx * off).toInt();
      final yo = (py - ny * off).toInt();
      if (xi < 0 || xi >= w || yi < 0 || yi >= h || xo < 0 || xo >= w || yo < 0 || yo >= h) continue;
      final ki = (yi * w + xi) * 3;
      final ko = (yo * w + xo) * 3;
      var sum = 0.0;
      for (var c = 0; c < 3; c++) {
        final d = (lab[ki + c] - lab[ko + c]).toDouble();
        sum += d * d;
      }
      des.add(math.sqrt(sum));
    }
    if (des.length < 5) {
      vals.add(0); // side on the photo border: unknown
      continue;
    }
    des.sort();
    final mid = des.length ~/ 2;
    final de = des.length.isOdd ? des[mid] : (des[mid - 1] + des[mid]) / 2;
    vals.add(math.min(1.0, de / 20.0));
  }
  return vals.reduce((a, b) => a + b) / 4;
}

/// The three binary maps from the reference: edges, bright regions (Otsu on
/// LAB-L) and low-saturation regions (inverse Otsu on HSV-S).
/// OpenCV's default border for morphology (`morphologyDefaultBorderValue()`,
/// DBL_MAX) leaves the photo edge out of erosion and dilation. dartcv4 passes
/// 0 instead, which ate regions touching the edge and broke parity with the
/// reference there (round 5, P0-4).
final cv.Scalar _neutralBorder = cv.Scalar.all(double.maxFinite);

cv.Mat _morph(cv.Mat src, int op, cv.Mat kernel, {int iterations = 1}) =>
    cv.morphologyEx(
      src,
      op,
      kernel,
      iterations: iterations,
      borderValue: _neutralBorder,
    );

cv.Mat _dilate(cv.Mat src, cv.Mat kernel) =>
    cv.dilate(src, kernel, borderValue: _neutralBorder);

/// The binary maps detection searches, in the reference's order (ties go to
/// the earlier map). Round 5, P0-4 adds "smooth" (the page is the big area
/// with no edges on a busy background) and its combinations with "pale".
@visibleForTesting
List<(String, cv.Mat)> candidateMaps(cv.Mat small) => _candidateMaps(small);

/// Long edge the candidate maps are built at (round 11l, P1-28).
const int kMapLongEdge = 500;

/// [m] (a binary map) at [w] × [h], nearest-neighbour; [m] is freed.
cv.Mat _upNearest(cv.Mat m, int w, int h) {
  final up = cv.resize(m, (w, h), interpolation: cv.INTER_NEAREST);
  m.dispose();
  return up;
}

/// [scale]: the maps' size against the detection size (kernels in pixels
/// are scaled by it, so the maps mean the same at 500 px as at 800).
List<(String, cv.Mat)> _candidateMaps(cv.Mat small, {double scale = 1}) {
  (int, int) ks(int n) {
    final v = math.max(3, (n * scale).round());
    final odd = v.isOdd ? v : v + 1;
    return (odd, odd);
  }

  final gray = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  final lab = cv.cvtColor(small, cv.COLOR_BGR2Lab);
  final hsv = cv.cvtColor(small, cv.COLOR_BGR2HSV);
  final maps = <(String, cv.Mat)>[];

  // A) Edges with thresholds from the median brightness.
  final blur = cv.gaussianBlur(gray, (5, 5), 0);
  final m = _pct8(_sub8(blur), 50);
  final lo = math.max(10.0, 0.66 * m).toInt();
  final hi = math.min(255.0, math.max(40.0, 1.33 * m)).toInt();
  final edges = cv.canny(blur, lo.toDouble(), hi.toDouble());
  final k = cv.getStructuringElement(cv.MORPH_RECT, ks(5));
  final closed = _morph(edges, cv.MORPH_CLOSE, k, iterations: 2);
  final dil = _dilate(closed, k);
  // D) Smooth regions: on busy backgrounds (patterned cloth, wood grain) the
  // page is the big area with almost no edges. Invert the edges and open, so
  // thin gaps in the pattern vanish and the page stays one blob; dilate to
  // give back the rim the edge dilation ate.
  final inverted = cv.bitwiseNOT(dil);
  final k3 = cv.getStructuringElement(cv.MORPH_RECT, ks(15));
  final smoothOpen = _morph(inverted, cv.MORPH_OPEN, k3);
  final smooth = _dilate(smoothOpen, k);
  maps.add(('smooth', smooth));
  // Close shapes that run off the photo (page partly outside the frame).
  cv.rectangle(
    dil,
    cv.Rect(0, 0, dil.cols, dil.rows),
    cv.Scalar.all(255),
    thickness: math.max(1, (2 * scale).round()),
  );
  maps.add(('edges', dil));
  for (final x in [blur, edges, closed, inverted, k3, smoothOpen]) {
    x.dispose();
  }

  final k2 = cv.getStructuringElement(cv.MORPH_RECT, ks(9));
  cv.Mat regions(cv.Mat channel, int type) {
    final b = cv.gaussianBlur(channel, (7, 7), 0);
    final (_, th) = cv.threshold(b, 0, 255, type | cv.THRESH_OTSU);
    final opened = _morph(th, cv.MORPH_OPEN, k2);
    final out = _morph(opened, cv.MORPH_CLOSE, k2, iterations: 2);
    for (final x in [b, th, opened]) {
      x.dispose();
    }
    return out;
  }

  // B) Pale paper / card on a darker surface.
  final labCh = cv.split(lab);
  final bright = regions(labCh[0], cv.THRESH_BINARY);
  maps.add(('bright', bright));
  labCh.dispose();
  // C) White / grey paper on a colourful surface.
  final hsvCh = cv.split(hsv);
  final lowsat = regions(hsvCh[1], cv.THRESH_BINARY_INV);
  maps.add(('lowsat', lowsat));
  hsvCh.dispose();

  // E) Smooth AND pale: on a busy, colourful background the page is the only
  // area that is both. A strong opening (about a tenth of the short side)
  // cuts thin bridges to pale patches of background; the page survives.
  final ko = math.max(15, (math.min(small.rows, small.cols) ~/ 10) | 1);
  final kBig = cv.getStructuringElement(cv.MORPH_ELLIPSE, (ko, ko));
  for (final (name, pale) in [
    ('smooth+lowsat', lowsat),
    ('smooth+bright', bright),
  ]) {
    final both = cv.bitwiseAND(smooth, pale);
    final opened = _morph(both, cv.MORPH_OPEN, kBig);
    maps.add((name, _morph(opened, cv.MORPH_CLOSE, k2, iterations: 2)));
    both.dispose();
    opened.dispose();
  }

  for (final x in [gray, lab, hsv, k, k2, kBig]) {
    x.dispose();
  }
  return maps;
}

/// Convex hull → approxPolyDP at growing ε → else the min-area rectangle when
/// the hull fills it (rounded card corners, slightly bent page).
List<XY>? _quadFromContour(cv.VecPoint c) {
  final hullMat = cv.convexHull(c);
  final hull = cv.VecPoint.fromMat(hullMat);
  hullMat.dispose();
  try {
    final peri = cv.arcLength(hull, true);
    for (final eps in const [0.02, 0.03, 0.04, 0.06, 0.08]) {
      final approx = cv.approxPolyDP(hull, eps * peri, true);
      if (approx.length == 4) {
        final pts = [
          for (var j = 0; j < 4; j++)
            (x: approx[j].x.toDouble(), y: approx[j].y.toDouble()),
        ];
        approx.dispose();
        return pts;
      }
      approx.dispose();
    }
    final box = cv.boxPoints(cv.minAreaRect(hull));
    final pts = [for (var j = 0; j < 4; j++) (x: box[j].x, y: box[j].y)];
    box.dispose();
    if (cv.contourArea(hull) / math.max(1.0, _polyArea(pts)) > 0.90) return pts;
    return null;
  } finally {
    hull.dispose();
  }
}

/// TL, TR, BR, BL. R2-08 a: the 4 points sorted by their angle around
/// their centre (clockwise on screen), then turned so the top-left
/// (smallest x+y) comes first. The reference's argmin(x+y), argmin(y−x)…
/// could pick the same point twice, which made a triangle.
List<XY> orderCorners(List<XY> pts) {
  final cx = pts.fold(0.0, (s, p) => s + p.x) / pts.length;
  final cy = pts.fold(0.0, (s, p) => s + p.y) / pts.length;
  final sorted = [...pts]..sort((a, b) => math.atan2(a.y - cy, a.x - cx).compareTo(math.atan2(b.y - cy, b.x - cx)));
  var first = 0;
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i].x + sorted[i].y < sorted[first].x + sorted[first].y) first = i;
  }
  return [for (var i = 0; i < sorted.length; i++) sorted[(first + i) % sorted.length]];
}

/// 1.0 = perfect rectangle, lower = more skewed.
double cornerAnglesScore(List<XY> q) {
  var sum = 0.0;
  for (var i = 0; i < 4; i++) {
    final a = q[(i + 3) % 4];
    final b = q[i];
    final c = q[(i + 1) % 4];
    final v1x = a.x - b.x;
    final v1y = a.y - b.y;
    final v2x = c.x - b.x;
    final v2y = c.y - b.y;
    final n =
        math.sqrt(v1x * v1x + v1y * v1y) * math.sqrt(v2x * v2x + v2y * v2y) +
        1e-6;
    sum += ((v1x * v2x + v1y * v2y) / n).abs();
  }
  return math.max(0.0, 1.0 - 2.0 * sum / 4);
}

double quadAspect(List<XY> q) {
  double d(XY a, XY b) =>
      math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
  final w = (d(q[1], q[0]) + d(q[2], q[3])) / 2;
  final h = (d(q[3], q[0]) + d(q[2], q[1])) / 2;
  return math.max(w, h) / math.max(1e-6, math.min(w, h));
}

double _polyArea(List<XY> q) {
  var s = 0.0;
  for (var i = 0; i < q.length; i++) {
    final a = q[i];
    final b = q[(i + 1) % q.length];
    s += a.x * b.y - b.x * a.y;
  }
  return s.abs() / 2;
}

/// Exact median of an 8-bit single-channel image (numpy's definition: the
/// mean of the two middle values when the count is even).
double medianOf(cv.Mat gray) {
  final hist = histogram8(gray);
  var n = 0;
  for (final c in hist) {
    n += c;
  }
  if (n == 0) return 0;
  int valueAt(int k) {
    var acc = 0;
    for (var v = 0; v < 256; v++) {
      acc += hist[v];
      if (acc > k) return v;
    }
    return 255;
  }

  if (n.isOdd) return valueAt(n ~/ 2).toDouble();
  return (valueAt(n ~/ 2 - 1) + valueAt(n ~/ 2)) / 2;
}

/// numpy.percentile (linear interpolation) of an 8-bit single channel.
double percentile8(cv.Mat ch, double pct) {
  final hist = histogram8(ch);
  var n = 0;
  for (final c in hist) {
    n += c;
  }
  if (n == 0) return 0;
  final idx = pct / 100 * (n - 1);
  final lo = idx.floor();
  final hi = idx.ceil();
  int valueAt(int k) {
    var acc = 0;
    for (var v = 0; v < 256; v++) {
      acc += hist[v];
      if (acc > k) return v;
    }
    return 255;
  }

  final a = valueAt(lo);
  final b = valueAt(hi);
  return a + (b - a) * (idx - lo);
}

List<int> histogram8(cv.Mat ch) {
  final hist = List<int>.filled(256, 0);
  final cont = ch.isContinuous ? ch : ch.clone();
  final data = cont.data;
  for (var i = 0; i < data.length; i++) {
    hist[data[i]]++;
  }
  if (!identical(cont, ch)) cont.dispose();
  return hist;
}

/// Fallback when nothing is found: the guide frame (ID / passport), else a
/// 5 % inset — never the exact full frame.
Quad fallbackQuad({Quad? guide}) => guide ?? Quad.full(inset: 0.05);

// ---------------------------------------------------------------------------
// Magnetic edges (round 3, P1-3): candidate lines and corners
// ---------------------------------------------------------------------------

/// Long straight lines and likely corners in [bgr], normalised to 0..1.
///
/// On an 800 px copy: Canny (median thresholds) → HoughLinesP (min length 8 %
/// of the short side, max gap 10 px) → segments on the same line merged.
/// Corners are intersections of near-perpendicular lines that lie near both
/// segments, plus the corners of the top five detected quads.
///
/// [ranked]: the page candidates ingest already found on this image (round
/// 11l, P1-25: detecting them again took 2–4.6 s on the test phone).
({List<(Pt, Pt)> lines, List<Pt> corners, List<Pt> pageCorners}) snapCandidates(
  cv.Mat bgr, {
  double? aspectHint,
  List<Quad>? ranked,
}) {
  final s = math.min(1.0, kDetectLongEdge / math.max(bgr.rows, bgr.cols));
  final small = s < 1
      ? cv.resize(bgr, (
          (bgr.cols * s).toInt(),
          (bgr.rows * s).toInt(),
        ), interpolation: cv.INTER_AREA)
      : bgr.clone();
  final w = small.cols.toDouble();
  final h = small.rows.toDouble();
  final gray = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  final blur = cv.gaussianBlur(gray, (5, 5), 0);
  final m = medianOf(blur);
  final edges = cv.canny(
    blur,
    math.max(10.0, 0.66 * m),
    math.min(255.0, math.max(40.0, 1.33 * m)),
  );
  final minLen = 0.08 * math.min(w, h);
  final raw = cv.HoughLinesP(
    edges,
    1,
    math.pi / 180,
    40,
    minLineLength: minLen,
    maxLineGap: 10,
  );
  final segs = <(XY, XY)>[];
  if (!raw.isEmpty) {
    final data = raw.isContinuous ? raw.data : raw.clone().data;
    final ints = data.buffer.asInt32List(data.offsetInBytes, raw.rows * 4);
    for (var i = 0; i < raw.rows; i++) {
      segs.add((
        (x: ints[i * 4].toDouble(), y: ints[i * 4 + 1].toDouble()),
        (x: ints[i * 4 + 2].toDouble(), y: ints[i * 4 + 3].toDouble()),
      ));
    }
  }
  for (final x in [gray, blur, edges, raw]) {
    x.dispose();
  }

  final merged =
      mergeSegments(segs).where((l) => _len(l.$1, l.$2) >= minLen).toList()
        ..sort((a, b) => _len(b.$1, b.$2).compareTo(_len(a.$1, a.$2)));
  final lines = merged.take(40).toList();

  final corners = <XY>[];
  final near = 0.10 * math.min(w, h);
  for (var i = 0; i < lines.length; i++) {
    for (var j = i + 1; j < lines.length; j++) {
      final (a1, a2) = lines[i];
      final (b1, b2) = lines[j];
      final ang = _angleDeg(a1, a2, b1, b2);
      if (ang < 60) continue; // near-perpendicular only (60°–90°)
      final p = _intersect(a1, a2, b1, b2);
      if (p == null) continue;
      if (p.x < -0.02 * w ||
          p.y < -0.02 * h ||
          p.x > 1.02 * w ||
          p.y > 1.02 * h) {
        continue;
      }
      if (_distToSegment(p, a1, a2) > near || _distToSegment(p, b1, b2) > near) {
        continue;
      }
      corners.add(p);
    }
  }
  small.dispose();

  // Corners of the best detection candidates (already normalised).
  final known = ranked ?? detectDocument(bgr, aspectHint: aspectHint, fillsFrame: false).ranked;
  final out = <Pt>[for (final q in known) ...q.points];
  for (final c in corners) {
    final n = Pt(c.x / w, c.y / h).clamp01();
    if (out.every(
      (o) => (o.x - n.x).abs() * w > 6 || (o.y - n.y).abs() * h > 6,
    )) {
      out.add(n);
    }
  }
  return (
    lines: [
      for (final (a, b) in lines) (Pt(a.x / w, a.y / h), Pt(b.x / w, b.y / h)),
    ],
    corners: out,
    pageCorners: [for (final q in known) ...q.points],
  );
}

/// Merges segments that lie on the same line (within 3° and 6 px), keeping
/// the full extent of the group.
List<(XY, XY)> mergeSegments(List<(XY, XY)> segs) {
  final groups = <List<(XY, XY)>>[];
  final norms = <(double, double)>[]; // (theta in [0, π), rho)
  (double, double) normal((XY, XY) s) {
    final (a, b) = s;
    var theta = math.atan2(b.y - a.y, b.x - a.x) + math.pi / 2;
    theta %= math.pi;
    if (theta < 0) theta += math.pi;
    final rho = a.x * math.cos(theta) + a.y * math.sin(theta);
    return (theta, rho);
  }

  for (final seg in segs) {
    final (t, r) = normal(seg);
    var placed = false;
    for (var g = 0; g < groups.length; g++) {
      final (gt, gr) = norms[g];
      var dt = (t - gt).abs();
      var dr = (r - gr).abs();
      if (dt > math.pi / 2) {
        // Wrap-around: the same line seen with theta near 0 and near π.
        dt = math.pi - dt;
        dr = (r + gr).abs();
      }
      if (dt < 3 * math.pi / 180 && dr < 6) {
        groups[g].add(seg);
        placed = true;
        break;
      }
    }
    if (!placed) {
      groups.add([seg]);
      norms.add((t, r));
    }
  }

  return [
    for (final g in groups)
      () {
        // Direction of the longest segment; extent = all endpoints projected.
        final longest = g.reduce(
          (a, b) => _len(a.$1, a.$2) >= _len(b.$1, b.$2) ? a : b,
        );
        final (a, b) = longest;
        final len = _len(a, b);
        final dx = (b.x - a.x) / len;
        final dy = (b.y - a.y) / len;
        var tMin = double.infinity;
        var tMax = -double.infinity;
        for (final (p, q) in g) {
          for (final e in [p, q]) {
            final t = (e.x - a.x) * dx + (e.y - a.y) * dy;
            if (t < tMin) tMin = t;
            if (t > tMax) tMax = t;
          }
        }
        return (
          (x: a.x + dx * tMin, y: a.y + dy * tMin),
          (x: a.x + dx * tMax, y: a.y + dy * tMax),
        );
      }(),
  ];
}

double _len(XY a, XY b) =>
    math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

double _angleDeg(XY a1, XY a2, XY b1, XY b2) {
  final rx = a2.x - a1.x;
  final ry = a2.y - a1.y;
  final sx = b2.x - b1.x;
  final sy = b2.y - b1.y;
  final cos =
      (rx * sx + ry * sy).abs() / math.max(1e-9, _len(a1, a2) * _len(b1, b2));
  return math.acos(cos.clamp(0.0, 1.0)) * 180 / math.pi;
}

XY? _intersect(XY a1, XY a2, XY b1, XY b2) {
  final rx = a2.x - a1.x;
  final ry = a2.y - a1.y;
  final sx = b2.x - b1.x;
  final sy = b2.y - b1.y;
  final d = rx * sy - ry * sx;
  if (d.abs() < 1e-9) return null;
  final t = ((b1.x - a1.x) * sy - (b1.y - a1.y) * sx) / d;
  return (x: a1.x + rx * t, y: a1.y + ry * t);
}

double _distToSegment(XY p, XY a, XY b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  final l2 = dx * dx + dy * dy;
  if (l2 < 1e-12) return _len(p, a);
  final t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / l2).clamp(0.0, 1.0);
  return _len(p, (x: a.x + dx * t, y: a.y + dy * t));
}

// ---------------------------------------------------------------------------
// Warp / rotate
// ---------------------------------------------------------------------------

/// Round 11c, reference `PAGE_MAX`: a page is never made longer than this
/// (about 170 dpi on A4: sharp in print and for text recognition, ~40 %
/// fewer pixels than an uncapped 8 MP crop for every later step).
const pageMax = 2000;

/// Reference `_cap_page`: the size `w` × `h` scaled down to [pageMax] on
/// the long side.
(int, int) capPage(int w, int h) {
  final m = math.max(w, h);
  if (m <= pageMax) return (w, h);
  final k = pageMax / m;
  return (math.max(1, _roundHalfEven(w * k)), math.max(1, _roundHalfEven(h * k)));
}

/// Perspective-warps [src] to [quad] at the quad's own resolution (at most
/// [pageMax] long, round 11c) — port of
/// the reference `warp()`. [aspect] (ID / passport) forces the output to the
/// real card shape. Cubic sampling, replicated border.
cv.Mat warpToQuad(cv.Mat src, Quad quad, {double? aspect}) {
  final w = src.cols.toDouble();
  final h = src.rows.toDouble();
  final q = orderCorners([
    for (final p in quad.points) (x: p.x * w, y: p.y * h),
  ]);
  double d(XY a, XY b) =>
      math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
  var wt = math.max(d(q[2], q[3]), d(q[1], q[0])).toInt();
  var ht = math.max(d(q[1], q[2]), d(q[0], q[3])).toInt();
  if (aspect != null && aspect < 1) {
    // A portrait shape given as width / height (passport photo 35 × 45):
    // keep the height, set the width. Reading it as a card's long/short
    // ratio stretched it into landscape.
    wt = (ht * aspect).round();
  } else if (aspect != null) {
    // A card's long / short ratio, along whichever way the quad lies.
    if (wt >= ht) {
      ht = (wt / aspect).round();
    } else {
      wt = (ht / aspect).round();
    }
  }
  (wt, ht) = capPage(math.max(1, wt), math.max(1, ht));
  final srcPts = cv.VecPoint2f.fromList([
    for (final p in q) cv.Point2f(p.x, p.y),
  ]);
  final dstPts = cv.VecPoint2f.fromList([
    cv.Point2f(0, 0),
    cv.Point2f(wt - 1.0, 0),
    cv.Point2f(wt - 1.0, ht - 1.0),
    cv.Point2f(0, ht - 1.0),
  ]);
  final m = cv.getPerspectiveTransform2f(srcPts, dstPts);
  final out = cv.warpPerspective(
    src,
    m,
    (wt, ht),
    flags: cv.INTER_CUBIC,
    borderMode: cv.BORDER_REPLICATE,
  );
  m.dispose();
  srcPts.dispose();
  dstPts.dispose();
  return out;
}

// ---------------------------------------------------------------------------
// Bent page flattening (round 11, P0-14) — port of the reference
// `warp_curved()`. A card or receipt held in the hand bends, so its edges are
// curves. After the 4-corner crop, trace the real page edges, fit a smooth
// curve to each side and stretch them straight (Coons patch), in one remap
// straight from the photo. Document mode only; skips itself when the edges
// are straight or can't be traced reliably.
// ---------------------------------------------------------------------------

const double _curveMargin = 0.20; // search this far outside the crop
const double _curveMinDev = 0.004; // bend under 0.4 % of the page: nothing to do
const double _curveMaxDev = 0.10; // bend over 10 %: tracing unreliable, keep straight
const double _curveMaxCorner = 0.18; // a corner may move this far (clean side only)
const double _curveMinInliers = 0.7;
const double _curveMaxRms = 2.0; // small-copy pixels
const double _curveMaxInward = 0.03; // never cut a coloured edge band off
const double _curveMinValid = 0.5; // at least half of each side traced

/// Reference `_skin_mask`: skin-coloured pixels, any skin tone (YCrCb).
cv.Mat skinMask(cv.Mat bgr) {
  final ycc = cv.cvtColor(bgr, cv.COLOR_BGR2YCrCb);
  // Y > 50, Cr 135..180, Cb 77..127.
  final m = cv.inRangebyScalar(ycc, cv.Scalar(51, 135, 77), cv.Scalar(255, 180, 127));
  ycc.dispose();
  final k5 = cv.getStructuringElement(cv.MORPH_RECT, (5, 5));
  final k15 = cv.getStructuringElement(cv.MORPH_RECT, (15, 15));
  final opened = _morph(m, cv.MORPH_OPEN, k5);
  final out = _morph(opened, cv.MORPH_CLOSE, k15);
  for (final x in [m, k5, k15, opened]) {
    x.dispose();
  }
  return out;
}

/// Solves the square system [a]·x = [b] (Gaussian elimination, partial
/// pivoting); null when singular.
List<double>? _solve(List<List<double>> a, List<double> b) {
  final n = b.length;
  final m = [for (var i = 0; i < n; i++) [...a[i], b[i]]];
  for (var c = 0; c < n; c++) {
    var piv = c;
    for (var r = c + 1; r < n; r++) {
      if (m[r][c].abs() > m[piv][c].abs()) piv = r;
    }
    if (m[piv][c].abs() < 1e-12) return null;
    final t = m[c];
    m[c] = m[piv];
    m[piv] = t;
    for (var r = 0; r < n; r++) {
      if (r == c) continue;
      final f = m[r][c] / m[c][c];
      for (var k = c; k <= n; k++) {
        m[r][k] -= f * m[c][k];
      }
    }
  }
  return [for (var i = 0; i < n; i++) m[i][n] / m[i][i]];
}

/// Reference `_fit_side`: one side as e(u) = c0 + c1·u + u(1−u)(c2 + c3·u),
/// e = pixels outwards from the straight crop line. [pinned] keeps both
/// corners (c0 = c1 = 0). Least squares (normal equations), refitted twice
/// without outliers (a finger, text, background leaks).
({List<double> c, double inliers, double rms})? _fitSide(List<double> u, List<double> e, {bool pinned = false}) {
  List<double> row(double x) => pinned
      ? [x * (1 - x), x * x * (1 - x)]
      : [1, x, x * (1 - x), x * x * (1 - x)];
  final rows = [for (final x in u) row(x)];
  final k = rows.first.length;
  var keep = List<bool>.filled(u.length, true);
  List<double>? c;
  double predict(int i) {
    var v = 0.0;
    for (var j = 0; j < k; j++) {
      v += rows[i][j] * c![j];
    }
    return v;
  }

  for (var it = 0; it < 3; it++) {
    if (keep.where((x) => x).length < 8) return null;
    final ata = List.generate(k, (_) => List<double>.filled(k, 0));
    final atb = List<double>.filled(k, 0);
    for (var i = 0; i < u.length; i++) {
      if (!keep[i]) continue;
      for (var a = 0; a < k; a++) {
        atb[a] += rows[i][a] * e[i];
        for (var b = 0; b < k; b++) {
          ata[a][b] += rows[i][a] * rows[i][b];
        }
      }
    }
    c = _solve(ata, atb);
    if (c == null) return null;
    final r = [for (var i = 0; i < u.length; i++) (predict(i) - e[i]).abs()];
    final kept = [for (var i = 0; i < u.length; i++) if (keep[i]) r[i]]..sort();
    final mid = kept.length ~/ 2;
    final mad = (kept.length.isOdd ? kept[mid] : (kept[mid - 1] + kept[mid]) / 2) + 1e-6;
    final lim = math.max(1.5, 3.0 * mad);
    keep = [for (final x in r) x < lim];
  }
  final n = keep.where((x) => x).length;
  if (n < 8) return null;
  var sq = 0.0;
  for (var i = 0; i < u.length; i++) {
    if (!keep[i]) continue;
    final d = predict(i) - e[i];
    sq += d * d;
  }
  return (c: pinned ? [0.0, 0.0, ...c!] : c!, inliers: n / u.length, rms: math.sqrt(sq / n));
}

double _sideE(List<double> c, double u) => c[0] + c[1] * u + u * (1 - u) * (c[2] + c[3] * u);

double _bendOnly(List<double> c, double u) => u * (1 - u) * (c[2] + c[3] * u);

/// Reference `warp_curved` (round 11, P0-14): [warpToQuad] for Document
/// pages, with each side bent to follow the real page edge, and a detected
/// corner moved outwards onto the real corner when its side traces
/// cleanly. [cornersFixed]: the user placed the corners in Adjust edges;
/// they are kept exactly, only the sides may bend. Falls back to
/// [warpToQuad] when nothing bends (by 0.4 % or more).
cv.Mat warpCurved(cv.Mat src, Quad quad, {bool cornersFixed = false}) {
  final q = orderCorners([
    for (final p in quad.points) (x: p.x * src.cols, y: p.y * src.rows),
  ]);
  double d(XY a, XY b) => math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
  final wt = math.max(d(q[2], q[3]), d(q[1], q[0])).toInt();
  final ht = math.max(d(q[1], q[2]), d(q[0], q[3])).toInt();
  // Trace on a small copy (long side 800); the final remap is full size.
  final s = math.min(1.0, 800.0 / math.max(wt, ht));
  final w = math.max(16, (wt * s).toInt());
  final h = math.max(16, (ht * s).toInt());
  final mx = (w * _curveMargin).toInt() + 2;
  final my = (h * _curveMargin).toInt() + 2;
  final srcPts = cv.VecPoint2f.fromList([for (final p in q) cv.Point2f(p.x, p.y)]);
  final dstPts = cv.VecPoint2f.fromList([
    cv.Point2f(mx.toDouble(), my.toDouble()),
    cv.Point2f(mx + w - 1.0, my.toDouble()),
    cv.Point2f(mx + w - 1.0, my + h - 1.0),
    cv.Point2f(mx.toDouble(), my + h - 1.0),
  ]);
  final hm = cv.getPerspectiveTransform2f(srcPts, dstPts);
  srcPts.dispose();
  dstPts.dispose();
  final hmv = [for (var r = 0; r < 3; r++) for (var c = 0; c < 3; c++) hm.at<double>(r, c)];
  final sw = w + 2 * mx;
  final sh = h + 2 * my;
  final small = cv.warpPerspective(src, hm, (sw, sh), flags: cv.INTER_AREA, borderMode: cv.BORDER_CONSTANT, borderValue: cv.Scalar.all(0));
  final ones = cv.Mat.fromScalar(src.rows, src.cols, cv.MatType.CV_8UC1, cv.Scalar.all(255));
  final validM = cv.warpPerspective(ones, hm, (sw, sh), flags: cv.INTER_NEAREST);
  ones.dispose();
  hm.dispose();
  cv.Mat plain() => warpToQuad(src, quad);

  // Paper mask: close to the paper colour in the middle of the page, text
  // holes closed, then only the region holding the page centre.
  final labM = cv.cvtColor(small, cv.COLOR_BGR2Lab);
  final skinM = skinMask(small);
  small.dispose();
  final lab = Uint8List.fromList(labM.data);
  labM.dispose();
  final valid = Uint8List.fromList(validM.data);
  validM.dispose();
  final paperRef = _paperColour(lab, sw, my + h ~/ 5, my + 4 * h ~/ 5, mx + w ~/ 5, mx + 4 * w ~/ 5);
  final (lp, ap, bp) = paperRef;
  final paperM = cv.Mat.zeros(sh, sw, cv.MatType.CV_8UC1);
  final pd = paperM.data;
  for (var i = 0; i < sw * sh; i++) {
    final l = lab[i * 3].toDouble();
    final dl = (l - lp) * 0.5;
    final da = lab[i * 3 + 1] - ap;
    final db = lab[i * 3 + 2] - bp;
    if (math.sqrt(dl * dl + da * da + db * db) < 18 && l > lp - 30 && valid[i] > 0) pd[i] = 255;
  }
  final kk = math.max(3, (0.03 * math.min(w, h)).toInt() | 1);
  final ke = cv.getStructuringElement(cv.MORPH_ELLIPSE, (kk, kk));
  final closed = _morph(paperM, cv.MORPH_CLOSE, ke);
  paperM.dispose();
  ke.dispose();
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final nLbl = cv.connectedComponentsWithStats(closed, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
  closed.dispose();
  stats.dispose();
  centroids.dispose();
  final lbl = Int32List.fromList(labels.data.buffer.asInt32List(labels.data.offsetInBytes, sw * sh));
  labels.dispose();
  // Round 11b: the page is the paper region covering most of the page's
  // middle half (one centre pixel is often on text, in no region).
  final counts = Int32List(nLbl);
  var midSize = 0;
  for (var y = my + h ~/ 4; y < my + 3 * h ~/ 4; y++) {
    for (var x = mx + w ~/ 4; x < mx + 3 * w ~/ 4; x++) {
      counts[lbl[y * sw + x]]++;
      midSize++;
    }
  }
  counts[0] = 0;
  var cLbl = 0;
  for (var i = 1; i < nLbl; i++) {
    if (counts[i] > counts[cLbl]) cLbl = i;
  }
  if (counts[cLbl] < 0.3 * midSize) {
    skinM.dispose();
    return plain();
  }
  // Fingers hide the edge there.
  final k9 = cv.getStructuringElement(cv.MORPH_RECT, (9, 9));
  final skinD = _dilate(skinM, k9);
  skinM.dispose();
  k9.dispose();
  final skin = Uint8List.fromList(skinD.data);
  skinD.dispose();

  ({List<double> c, double change})? side(String name) {
    final horiz = name == 'top' || name == 'bottom';
    final length = horiz ? w : h;
    final start = horiz ? mx : my;
    final straight = switch (name) {
      'top' => my,
      'bottom' => my + h - 1,
      'left' => mx,
      _ => mx + w - 1,
    };
    final reach = (_curveMaxCorner * (horiz ? h : w)).toInt() + 3;
    final outDir = name == 'top' || name == 'left' ? -1 : 1;
    final us = <double>[];
    final es = <double>[];
    final step = math.max(1, length ~/ 120);
    for (var t = start + length ~/ 20; t < start + length - length ~/ 20; t += step) {
      int? e;
      // Walk from outside towards the page; the first paper pixel is the edge.
      for (var dd = reach; dd >= -reach; dd--) {
        final i = straight + outDir * dd;
        final (y, x) = horiz ? (i, t) : (t, i);
        if (y < 0 || y >= sh || x < 0 || x >= sw || valid[y * sw + x] == 0) continue;
        if (lbl[y * sw + x] == cLbl) {
          e = dd;
          break;
        }
      }
      if (e == null || e == reach) continue; // not seen / runs past the search
      final i = straight + outDir * e;
      final (y, x) = horiz ? (i, t) : (t, i);
      var nearSkin = false;
      for (var yy = math.max(0, y - 4); yy < math.min(sh, y + 5) && !nearSkin; yy++) {
        for (var xx = math.max(0, x - 4); xx < math.min(sw, x + 5); xx++) {
          if (skin[yy * sw + xx] != 0) {
            nearSkin = true;
            break;
          }
        }
      }
      if (nearSkin) continue;
      us.add((t - start) / (length - 1));
      es.add(e.toDouble());
    }
    if (us.length < _curveMinValid * (length * 0.9) / step) return null;
    final other = horiz ? h : w;
    var r = _fitSide(us, es, pinned: cornersFixed);
    if (r == null) return null;
    var c = r.c;
    final lo = math.min(c[0], c[0] + c[1]);
    final hi = math.max(c[0], c[0] + c[1]);
    if (hi > _curveMaxCorner * other || lo < -_curveMaxInward * other || r.inliers < _curveMinInliers || r.rms > _curveMaxRms) {
      // Not clean enough to move corners: keep the detector's.
      r = _fitSide(us, es, pinned: true);
      if (r == null || r.inliers < _curveMinInliers || r.rms > _curveMaxRms) return null;
      c = r.c;
    }
    final tt = _linspace(0, 1, 50);
    final peak = tt.map((u) => _bendOnly(c, u).abs()).reduce(math.max);
    if (peak > _curveMaxDev * other) return null; // unreliable
    if (tt.map((u) => _sideE(c, u)).reduce(math.min) < -_curveMaxInward * other) return null; // would cut in
    return (c: c, change: math.max(peak, math.max(c[0].abs(), (c[0] + c[1]).abs())));
  }

  final bends = <String, List<double>>{};
  final peaks = <double>[];
  for (final name in const ['top', 'bottom', 'left', 'right']) {
    final r = side(name);
    bends[name] = r?.c ?? const [0.0, 0.0, 0.0, 0.0];
    peaks.add(r == null ? 0.0 : r.change / (name == 'top' || name == 'bottom' ? h : w));
  }
  if (peaks.reduce(math.max) < _curveMinDev) return plain();

  // Corners (each may have moved) and the 4 curves through them.
  final x0 = mx.toDouble();
  final x1 = (mx + w - 1).toDouble();
  final y0 = my.toDouble();
  final y1 = (my + h - 1).toDouble();
  double eT(double t) => _sideE(bends['top']!, t);
  double eB(double t) => _sideE(bends['bottom']!, t);
  double eL(double t) => _sideE(bends['left']!, t);
  double eR(double t) => _sideE(bends['right']!, t);
  final tl = (x: x0 - eL(0), y: y0 - eT(0));
  final tr = (x: x1 + eR(0), y: y0 - eT(1));
  final bl = (x: x0 - eL(1), y: y1 + eB(0));
  final br = (x: x1 + eR(1), y: y1 + eB(1));

  // Output size from the curve lengths, at full resolution.
  double arc(double Function(double) fx, double Function(double) fy) {
    final t = _linspace(0, 1, 100);
    var sum = 0.0;
    for (var i = 1; i < t.length; i++) {
      final dx = fx(t[i]) - fx(t[i - 1]);
      final dy = fy(t[i]) - fy(t[i - 1]);
      sum += math.sqrt(dx * dx + dy * dy);
    }
    return sum;
  }

  final wo0 = math.max(1, _roundHalfEven(math.max(
        arc((t) => tl.x + t * (tr.x - tl.x), (t) => y0 - eT(t)),
        arc((t) => bl.x + t * (br.x - bl.x), (t) => y1 + eB(t)),
      ) / s));
  final ho0 = math.max(1, _roundHalfEven(math.max(
        arc((t) => x0 - eL(t), (t) => tl.y + t * (bl.y - tl.y)),
        arc((t) => x1 + eR(t), (t) => tr.y + t * (br.y - tr.y)),
      ) / s));
  final (wo, ho) = capPage(wo0, ho0);

  // Coons patch on a coarse grid (every 8 px of output), then resized to
  // full maps; small warped space → photo coordinates (one interpolation).
  final gw = math.max(2, wo ~/ 8);
  final gh = math.max(2, ho ~/ 8);
  final us = _linspace(0, 1, gw);
  final vs = _linspace(0, 1, gh);
  final inv = _invert3(hmv);
  final gx = cv.Mat.zeros(gh, gw, cv.MatType.CV_32FC1);
  final gy = cv.Mat.zeros(gh, gw, cv.MatType.CV_32FC1);
  final gxd = gx.data.buffer.asFloat32List(gx.data.offsetInBytes, gw * gh);
  final gyd = gy.data.buffer.asFloat32List(gy.data.offsetInBytes, gw * gh);
  for (var j = 0; j < gh; j++) {
    final v = vs[j];
    final lx = x0 - eL(v);
    final ly = tl.y + v * (bl.y - tl.y);
    final rx = x1 + eR(v);
    final ry = tr.y + v * (br.y - tr.y);
    for (var i = 0; i < gw; i++) {
      final u = us[i];
      final tx = tl.x + u * (tr.x - tl.x);
      final ty = y0 - eT(u);
      final bx = bl.x + u * (br.x - bl.x);
      final by = y1 + eB(u);
      final x = (1 - v) * tx + v * bx + (1 - u) * lx + u * rx -
          ((1 - u) * (1 - v) * tl.x + u * (1 - v) * tr.x + (1 - u) * v * bl.x + u * v * br.x);
      final y = (1 - v) * ty + v * by + (1 - u) * ly + u * ry -
          ((1 - u) * (1 - v) * tl.y + u * (1 - v) * tr.y + (1 - u) * v * bl.y + u * v * br.y);
      final pz = inv[6] * x + inv[7] * y + inv[8];
      gxd[j * gw + i] = (inv[0] * x + inv[1] * y + inv[2]) / pz;
      gyd[j * gw + i] = (inv[3] * x + inv[4] * y + inv[5]) / pz;
    }
  }
  final mapx = cv.resize(gx, (wo, ho), interpolation: cv.INTER_LINEAR);
  final mapy = cv.resize(gy, (wo, ho), interpolation: cv.INTER_LINEAR);
  gx.dispose();
  gy.dispose();
  final out = cv.remap(src, mapx, mapy, cv.INTER_CUBIC, borderMode: cv.BORDER_REPLICATE);
  mapx.dispose();
  mapy.dispose();
  return out;
}

/// The inverse of a row-major 3 × 3 matrix.
List<double> _invert3(List<double> m) {
  final [a, b, c, d, e, f, g, h, i] = m;
  final co0 = e * i - f * h;
  final co1 = -(d * i - f * g);
  final co2 = d * h - e * g;
  final det = a * co0 + b * co1 + c * co2;
  return [
    co0 / det, -(b * i - c * h) / det, (b * f - c * e) / det,
    co1 / det, (a * i - c * g) / det, -(a * f - c * d) / det,
    co2 / det, -(a * h - b * g) / det, (a * e - b * d) / det,
  ];
}

/// The paper colour as the reference measures it: in the given window of an
/// interleaved 8-bit Lab image ([stride] pixels a row), the pixels whose L
/// is at least the window's 60th percentile, per-channel median.
(double, double, double) _paperColour(Uint8List lab, int stride, int y0, int y1, int x0, int x1) {
  final lh = Int32List(256);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      lh[lab[(y * stride + x) * 3]]++;
    }
  }
  var n = 0;
  for (final c in lh) {
    n += c;
  }
  if (n == 0) return (255, 128, 128);
  // numpy percentile (linear) of whole numbers.
  int at(Int32List hst, int k) {
    var acc = 0;
    for (var v = 0; v < 256; v++) {
      acc += hst[v];
      if (acc > k) return v;
    }
    return 255;
  }

  final idx = 0.60 * (n - 1);
  final lo = at(lh, idx.floor());
  final p60 = lo + (at(lh, idx.ceil()) - lo) * (idx - idx.floor());
  final hists = List.generate(3, (_) => Int32List(256));
  var m = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final k = (y * stride + x) * 3;
      if (lab[k] < p60) continue;
      hists[0][lab[k]]++;
      hists[1][lab[k + 1]]++;
      hists[2][lab[k + 2]]++;
      m++;
    }
  }
  double median(Int32List hst) => m.isOdd ? at(hst, m ~/ 2).toDouble() : (at(hst, m ~/ 2 - 1) + at(hst, m ~/ 2)) / 2;
  return (median(hists[0]), median(hists[1]), median(hists[2]));
}

// ---------------------------------------------------------------------------
// Finger removal (round 11, P1-11) — port of the reference `find_fingers`,
// `finger_outline` and `remove_fingers`. Fingers holding the page come in
// from its edge. Found on the cropped colour page (before any filter);
// removed only when the user taps Remove, on the filtered page.
// ---------------------------------------------------------------------------

/// Reference `find_fingers`: the mask (8-bit 0/255, page size) of fingers
/// entering the page from an edge, or null. A region counts when it is
/// skin-coloured and clearly redder than the paper (Lab a*) but not deep
/// red cloth, clearly different from the paper colour, and comes in from
/// one edge like a finger (touching at most half that side, reaching 3 %+
/// in).
/// R2-10 C: the largest finger region, as a share of the page.
const double kFingerMaxArea = 0.10;

/// R2-10 C: a finger reaches at least this × its contact width into the page.
const double kFingerMinPoke = 0.3;

/// R2-16 §3: times [f] as the sub-step [name] of the worker job
/// ([PerfLog.part]; logged as `parts=` on its line).
T _part<T>(String name, T Function() f) {
  final sw = Stopwatch()..start();
  try {
    return f();
  } finally {
    PerfLog.part(name, sw.elapsedMilliseconds);
  }
}

cv.Mat? findFingers(cv.Mat page) => _part('fingers', () => _findFingers(page));

cv.Mat? _findFingers(cv.Mat page) {
  final hFull = page.rows;
  final wFull = page.cols;
  final s = math.min(1.0, 1000.0 / math.max(hFull, wFull));
  final small = s < 1 ? cv.resize(page, ((wFull * s).toInt(), (hFull * s).toInt()), interpolation: cv.INTER_AREA) : page;
  final h = small.rows;
  final w = small.cols;
  final skin = skinMask(small);
  try {
    if (cv.countNonZero(skin) > 0.25 * h * w) return null; // the paper itself is skin-coloured
    final labM = cv.cvtColor(small, cv.COLOR_BGR2Lab);
    final lab = Uint8List.fromList(labM.data);
    labM.dispose();
    final (lp, ap, bp) = _paperColour(lab, w, h ~/ 5, 4 * h ~/ 5, w ~/ 5, 4 * w ~/ 5);
    final labels = cv.Mat.empty();
    final stats = cv.Mat.empty();
    final centroids = cv.Mat.empty();
    final n = cv.connectedComponentsWithStats(skin, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
    centroids.dispose();
    final lbl = Int32List.fromList(labels.data.buffer.asInt32List(labels.data.offsetInBytes, w * h));
    labels.dispose();
    // Built in Dart, then handed to OpenCV once (never written into native
    // memory from Dart).
    final od = Uint8List(w * h);
    final st = _statsOf(stats, n);
    const m = 4;
    final short = math.min(h, w);
    var any = false;
    for (var i = 1; i < n; i++) {
      final x = st[i * 5];
      final y = st[i * 5 + 1];
      final bw = st[i * 5 + 2];
      final bh = st[i * 5 + 3];
      final a = st[i * 5 + 4];
      // R2-10 C (reference part E, `find_fingers_v2`): at most 10 % of the
      // page (was 20 %): a printed floor or band was taken for a finger.
      if (!(0.002 * h * w < a && a < kFingerMaxArea * h * w)) continue;
      // Which edge does it come in from, how wide, how deep?
      final touch = {
        'top': List<bool>.filled(w, false),
        'bottom': List<bool>.filled(w, false),
        'left': List<bool>.filled(h, false),
        'right': List<bool>.filled(h, false),
      };
      var sl = 0.0;
      var sa = 0.0;
      var sb = 0.0;
      var cnt = 0;
      for (var yy = y; yy < y + bh; yy++) {
        for (var xx = x; xx < x + bw; xx++) {
          final k = yy * w + xx;
          if (lbl[k] != i) continue;
          if (yy < m) touch['top']![xx] = true;
          if (yy >= h - m) touch['bottom']![xx] = true;
          if (xx < m) touch['left']![yy] = true;
          if (xx >= w - m) touch['right']![yy] = true;
          sl += lab[k * 3];
          sa += lab[k * 3 + 1];
          sb += lab[k * 3 + 2];
          cnt++;
        }
      }
      int sum(List<bool> v) => v.where((b) => b).length;
      // R2-10 C: touching two opposite sides, it spans the page: no finger.
      if ((sum(touch['top']!) > 0 && sum(touch['bottom']!) > 0) || (sum(touch['left']!) > 0 && sum(touch['right']!) > 0)) continue;
      var edge = 'top';
      for (final k in const ['bottom', 'left', 'right']) {
        if (sum(touch[k]!) > sum(touch[edge]!)) edge = k;
      }
      final contact = sum(touch[edge]!);
      final span = contact / touch[edge]!.length;
      if (contact < 0.02 * short) continue; // must really enter from the edge
      if (span > 0.5) continue; // a band along the whole border
      final depth = switch (edge) {
        'top' => y + bh,
        'bottom' => h - y,
        'left' => x + bw,
        _ => w - x,
      };
      // R2-10 C: it pokes in: at least 0.3 × its contact width deep. A border
      // band is long and shallow; a thumb is not.
      if (depth < 0.03 * short || depth < kFingerMinPoke * contact) continue;
      final l = sl / cnt;
      final aa = sa / cnt;
      final bb = sb / cnt;
      final dE = math.sqrt((l - lp) * (l - lp) + (aa - ap) * (aa - ap) + (bb - bp) * (bb - bp));
      // 8-bit Lab: a* is stored +128.
      if (dE < 12 || (aa - ap) < 8 || (aa - 128.0) > 35) continue;
      for (var yy = y; yy < y + bh; yy++) {
        for (var xx = x; xx < x + bw; xx++) {
          if (lbl[yy * w + xx] == i) od[yy * w + xx] = 255;
        }
      }
      any = true;
    }
    stats.dispose();
    if (!any) return null;
    final out = cv.Mat.fromList(h, w, cv.MatType.CV_8UC1, od);
    // Fill nail / shading holes, then grow over the soft edge and shadow.
    final (cnts, hier) = cv.findContours(out, cv.RETR_EXTERNAL, cv.CHAIN_APPROX_SIMPLE);
    cv.drawContours(out, cnts, -1, cv.Scalar.all(255), thickness: -1);
    cnts.dispose();
    hier.dispose();
    final k = math.max(5, (0.02 * short).toInt() | 1);
    final ke = cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k));
    final grown = _dilate(out, ke);
    out.dispose();
    ke.dispose();
    if (s >= 1) return grown;
    final full = cv.resize(grown, (wFull, hFull), interpolation: cv.INTER_LINEAR);
    grown.dispose();
    return full;
  } finally {
    skin.dispose();
    if (!identical(small, page)) small.dispose();
  }
}

/// Reference `finger_outline`: the mask's outlines, normalised to 0..1, for
/// the thin amber line on screen.
List<List<Pt>> fingerOutline(cv.Mat mask) {
  final (_, bin) = cv.threshold(mask, 127, 255, cv.THRESH_BINARY);
  final (cnts, hier) = cv.findContours(bin, cv.RETR_EXTERNAL, cv.CHAIN_APPROX_SIMPLE);
  final out = [
    for (var i = 0; i < cnts.length; i++)
      [for (final p in cnts[i]) Pt(p.x / mask.cols, p.y / mask.rows)],
  ];
  bin.dispose();
  hier.dispose();
  cnts.dispose();
  return out;
}

/// Reference `remove_fingers`: fills [mask] with the paper colour around
/// it, soft-blended. Works on any filter's output. [mask] is resized to
/// [page] when it differs. Returns a new Mat, or [page] itself when the
/// mask is empty.
cv.Mat removeFingers(cv.Mat page, cv.Mat mask) {
  final sized = mask.rows == page.rows && mask.cols == page.cols
      ? mask
      : cv.resize(mask, (page.cols, page.rows), interpolation: cv.INTER_LINEAR);
  final (_, m) = cv.threshold(sized, 127, 255, cv.THRESH_BINARY);
  if (!identical(sized, mask)) sized.dispose();
  if (cv.countNonZero(m) == 0) {
    m.dispose();
    return page;
  }
  final short = math.min(m.rows, m.cols);
  final k = math.max(9, (0.03 * short).toInt() | 1);
  final kr = cv.getStructuringElement(cv.MORPH_RECT, (k, k));
  final grown = _dilate(m, kr);
  kr.dispose();
  final ringM = cv.subtract(grown, m);
  grown.dispose();
  final gray = cv.cvtColor(page, cv.COLOR_BGR2GRAY);
  final ring = ringM.data;
  final g = gray.data;
  final px = page.data;
  final ringVals = Uint8List.fromList([for (var i = 0; i < ring.length; i++) if (ring[i] != 0) g[i]]);
  if (ringVals.isEmpty) {
    for (final x in [m, ringM, gray]) {
      x.dispose();
    }
    return page;
  }
  // Paper pixels of the ring only, not ink: at least its 40th percentile.
  // (A histogram, not a sort: round 11c.)
  final p40 = _pct8(ringVals, 40);
  final hists = List.generate(3, (_) => Int32List(256));
  var n = 0;
  for (var i = 0; i < ring.length; i++) {
    if (ring[i] == 0 || g[i] < p40) continue;
    hists[0][px[i * 3]]++;
    hists[1][px[i * 3 + 1]]++;
    hists[2][px[i * 3 + 2]]++;
    n++;
  }
  int at(Int32List hst, int k) {
    var acc = 0;
    for (var v = 0; v < 256; v++) {
      acc += hst[v];
      if (acc > k) return v;
    }
    return 255;
  }

  // numpy's median, then astype(uint8) (truncates).
  int median(Int32List hst) => n.isOdd ? at(hst, n ~/ 2) : (at(hst, n ~/ 2 - 1) + at(hst, n ~/ 2)) ~/ 2;
  final col = n == 0 ? [255, 255, 255] : [median(hists[0]), median(hists[1]), median(hists[2])];
  for (final x in [ringM, gray]) {
    x.dispose();
  }
  // a = blurred mask, fully filled inside.
  final blur = cv.gaussianBlur(m, (0, 0), math.max(2.0, 0.004 * short));
  // Round 11c: blended in OpenCV, not pixel by pixel in Dart:
  // out = px + (colour − px) · alpha, alpha 1 inside, the blur outside;
  // truncated like the reference.
  final am = cv.max(m, blur);
  final af = am.convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
  final a3 = cv.merge(cv.VecMat.fromList([af, af, af]));
  final pf = page.convertTo(cv.MatType.CV_32FC3);
  final colM = cv.Mat.fromScalar(page.rows, page.cols, cv.MatType.CV_32FC3, cv.Scalar(col[0].toDouble(), col[1].toDouble(), col[2].toDouble()));
  final diff = cv.subtract(colM, pf);
  final lift = cv.multiply(diff, a3);
  final res = cv.add(pf, lift);
  final out = res.convertTo(cv.MatType.CV_8UC3, beta: _trunc);
  for (final x in [blur, m, am, af, a3, pf, colM, diff, lift, res]) {
    x.dispose();
  }
  return out;
}

/// Returns a rotated copy, or [src] itself when there is nothing to do.
cv.Mat rotateQuarterTurns(cv.Mat src, int quarterTurns) {
  final t = ((quarterTurns % 4) + 4) % 4;
  if (t == 0) return src;
  final code = switch (t) {
    1 => cv.ROTATE_90_CLOCKWISE,
    2 => cv.ROTATE_180,
    _ => cv.ROTATE_90_COUNTERCLOCKWISE,
  };
  return cv.rotate(src, code);
}

/// Crop + rotate, with the source pre-shrunk (area averaging) when the target
/// is much smaller than the photo, so the warp never does the downsampling.
///
/// [src] belongs to the caller and is never disposed here. The result is
/// either [src] itself (nothing to do) or a new Mat the caller owns; use
/// `disposeUnless(src, result)` afterwards.
///
/// [curved] false: the plain 4-corner warp even for a Document page (round
/// 11l, P1-24: the 600 px crop-only placeholders; the bent-page warp made
/// them take 0.5–1.15 s on the test phone).
cv.Mat cropAndRotate(cv.Mat src, PageEdits edits, {int? maxLongEdge, bool curved = true}) {
  var cur = src;
  // Replaces the working image, freeing the previous one exactly once and
  // never freeing the caller's src.
  void step(cv.Mat next) {
    if (identical(next, cur)) return;
    if (!identical(cur, src)) cur.dispose();
    cur = next;
  }

  final crop = edits.crop;
  // Keep ≥2× the target in the cropped part of the source so the final
  // INTER_AREA shrink does the quality work; exports (standard/full) pass
  // through at full size. Measured on the crop itself: a passport crop is
  // a third of the photo, and shrinking the whole photo to 2× the target
  // left it smaller than the target.
  if (maxLongEdge != null && crop != null && crop.area < 0.9) {
    final b = crop.bounds();
    final cropLong = math.max((b.right - b.left) * src.cols, (b.bottom - b.top) * src.rows);
    final k = maxLongEdge * 2 / math.max(cropLong, 1);
    if (k < 1) step(fitLongEdge(cur, (math.max(src.cols, src.rows) * k).round()));
  }
  // Round 11j, P0-40: the whole image (a flat scan, a screenshot) isn't
  // warped; only a crop with an output shape is.
  if (crop != null && !(crop.isWholeImage && edits.outputAspect == null)) {
    // Round 11, P0-14: Document pages follow a bent page's real edges;
    // cards are stiff and keep the plain warp.
    step(
      // Round 11c, C2: the test switch can turn bent-page flattening off.
      curved && edits.isDocumentPage && DebugSwitches.bentPages
          ? warpCurved(cur, crop, cornersFixed: edits.cornersFixed)
          : warpToQuad(cur, crop, aspect: edits.outputAspect),
    );
  }
  if (maxLongEdge != null) step(fitLongEdge(cur, maxLongEdge));
  step(rotateQuarterTurns(cur, edits.quarterTurns));
  return cur;
}

// ---------------------------------------------------------------------------
// Filters — port of the reference filters (always applied AFTER the warp).
// Every function returns a new Mat and frees all of its intermediates.
// ---------------------------------------------------------------------------

/// numpy's `astype(np.uint8)` truncates; OpenCV's convertTo rounds. Shifting
/// by just under half a level makes OpenCV truncate too, so the Dart output
/// matches the reference instead of drifting half a level per step.
const double _trunc = -0.4999;

/// Gray-world white balance, blended at [strength]. The gains are worked
/// out in float32 like the reference's numpy code (see [_meanF32]).
cv.Mat grayWorldWb(cv.Mat bgr, double strength) {
  final means = _meanF32(bgr);
  final f = Float32List(4);
  f[3] = means[0] + means[1];
  f[3] = (f[3] + means[2]) / 3; // means.mean(), in float32
  final ch = cv.split(bgr);
  final scaled = <cv.Mat>[
    for (var i = 0; i < 3; i++)
      ch[i].convertTo(
        cv.MatType.CV_8UC1,
        alpha: () {
          f[i] = f[3] / math.max(means[i], 1.0);
          f[i] = f[i] - 1.0;
          f[i] = f[i] * strength;
          f[i] = 1.0 + f[i];
          return f[i];
        }(),
        beta: _trunc,
      ),
  ];
  final out = cv.merge(cv.VecMat.fromList(scaled));
  for (final s in scaled) {
    s.dispose();
  }
  ch.dispose();
  return out;
}

/// numpy's `img.astype(float32).reshape(-1, 3).mean(axis=0)`: a running
/// float32 sum in pixel order, then a float32 divide. On a large page that
/// drifts ~0.1 level from the exact (double) mean OpenCV gives, and after
/// truncation and CLAHE the drift showed as 4-level differences.
List<double> _meanF32(cv.Mat bgr) {
  final cont = bgr.isContinuous ? bgr : bgr.clone();
  final d = cont.data;
  final acc = Float32List(3);
  for (var i = 0; i + 2 < d.length; i += 3) {
    acc[0] += d[i];
    acc[1] += d[i + 1];
    acc[2] += d[i + 2];
  }
  if (!identical(cont, bgr)) cont.dispose();
  final n = d.length ~/ 3;
  final out = Float32List(3);
  for (var c = 0; c < 3; c++) {
    out[c] = acc[c] / n;
  }
  return out;
}

cv.Mat claheL(cv.Mat bgr, double clip) {
  final lab = cv.cvtColor(bgr, cv.COLOR_BGR2Lab);
  final ch = cv.split(lab);
  final clahe = cv.createCLAHE(clipLimit: clip, tileGridSize: (8, 8));
  final l2 = clahe.apply(ch[0]);
  final merged = cv.merge(cv.VecMat.fromList([l2, ch[1], ch[2]]));
  final out = cv.cvtColor(merged, cv.COLOR_Lab2BGR);
  for (final x in [l2, merged, lab]) {
    x.dispose();
  }
  ch.dispose();
  clahe.dispose();
  return out;
}

cv.Mat saturate(cv.Mat bgr, double factor) {
  final hsv = cv.cvtColor(bgr, cv.COLOR_BGR2HSV);
  final ch = cv.split(hsv);
  final s2 = ch[1].convertTo(cv.MatType.CV_8UC1, alpha: factor, beta: _trunc);
  final merged = cv.merge(cv.VecMat.fromList([ch[0], s2, ch[2]]));
  final out = cv.cvtColor(merged, cv.COLOR_HSV2BGR);
  for (final x in [s2, merged, hsv]) {
    x.dispose();
  }
  ch.dispose();
  return out;
}

cv.Mat unsharp(cv.Mat bgr, double amount, double sigma) {
  final blur = cv.gaussianBlur(bgr, (0, 0), sigma);
  final out = cv.addWeighted(bgr, 1 + amount, blur, -amount, 0);
  blur.dispose();
  return out;
}

/// Rough sensor-noise sigma, as the reference `estimate_noise()`: the median
/// absolute deviation of the Laplacian of the gray image / 0.6745 / 2.
/// Round 11c: the Laplacian at full detail, the medians from every 2nd row
/// and column of it.
double estimateNoise(cv.Mat bgr) {
  final gray = cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
  final g32 = gray.convertTo(cv.MatType.CV_32FC1);
  final lap = cv.laplacian(g32, cv.MatType.CV_32F);
  final values = _subF(lap, step: 2);
  for (final m in [gray, g32, lap]) {
    m.dispose();
  }
  final med = _median(values);
  for (var i = 0; i < values.length; i++) {
    values[i] = (values[i] - med).abs();
  }
  return _median(values) / 0.6745 / 2.0;
}

/// numpy's median (mean of the two middle values for an even count), by
/// quickselect: O(n), reorders [v].
double _median(Float32List v) {
  final n = v.length;
  if (n == 0) return 0;
  double select(int k) {
    var lo = 0;
    var hi = n - 1;
    while (lo < hi) {
      final pivot = v[(lo + hi) >> 1];
      var i = lo;
      var j = hi;
      while (i <= j) {
        while (v[i] < pivot) {
          i++;
        }
        while (v[j] > pivot) {
          j--;
        }
        if (i <= j) {
          final t = v[i];
          v[i] = v[j];
          v[j] = t;
          i++;
          j--;
        }
      }
      if (k <= j) {
        hi = j;
      } else if (k >= i) {
        lo = i;
      } else {
        return v[k];
      }
    }
    return v[k];
  }

  if (n.isOdd) return select(n ~/ 2);
  final upper = select(n ~/ 2);
  // After selecting n/2 everything left of it is ≤ it: the lower middle is
  // the maximum of that part.
  var lower = v[0];
  for (var i = 1; i < n ~/ 2; i++) {
    if (v[i] > lower) lower = v[i];
  }
  return (lower + upper) / 2;
}

/// Removes sensor noise before any contrast step (reference `_denoise`):
/// round 11c, a bilateral filter on brightness (Y) only (5 px, colour
/// σ = strength × 6, space σ 3), instead of non-local means: the same look
/// on documents, ~20× faster (NLM cost ~8 s per dim-light page on the
/// Tecno KC2). Colour (Cr, Cb) is blotchy and low-frequency, so a blur at
/// 1/4 size is enough. Strength follows the measured noise,
/// `clamp(σ × 0.8, minH, maxH)`, and a clean, well-lit photo (σ < 1.5) is
/// returned as is (a copy: callers dispose it).
cv.Mat denoise(cv.Mat bgr, {double minH = 3.0, double maxH = 6.0}) => _part('denoise', () => _denoise(bgr, minH: minH, maxH: maxH));

cv.Mat _denoise(cv.Mat bgr, {double minH = 3.0, double maxH = 6.0}) {
  final sigma = estimateNoise(bgr);
  if (sigma < 1.5) return bgr.clone();
  final strength = (sigma * 0.8).clamp(minH, maxH);
  final w = bgr.cols;
  final h = bgr.rows;
  final ycc = cv.cvtColor(bgr, cv.COLOR_BGR2YCrCb);
  final ch = cv.split(ycc);
  ycc.dispose();
  final y = cv.bilateralFilter(ch[0], 5, strength * 6.0, 3.0);
  final sm = (math.max(1, w ~/ 4), math.max(1, h ~/ 4));
  cv.Mat chroma(cv.Mat c) {
    final small = cv.resize(c, sm, interpolation: cv.INTER_AREA);
    final blur = cv.gaussianBlur(small, (0, 0), 1.2);
    final out = cv.resize(blur, (w, h), interpolation: cv.INTER_LINEAR);
    small.dispose();
    blur.dispose();
    return out;
  }

  final cr = chroma(ch[1]);
  final cb = chroma(ch[2]);
  ch.dispose();
  final merged = cv.merge(cv.VecMat.fromList([y, cr, cb]));
  final out = cv.cvtColor(merged, cv.COLOR_YCrCb2BGR);
  for (final m in [y, cr, cb, merged]) {
    m.dispose();
  }
  return out;
}

/// Instant, display-only clean-up for the first Enhance preview (reference
/// `denoise_preview`, ~10× cheaper than [denoise]): a bilateral filter
/// whose strength follows the measured noise. Replaced by the real result
/// once the page's cleaned base is ready. Always a new Mat.
cv.Mat denoisePreview(cv.Mat bgr) {
  final sigma = estimateNoise(bgr);
  if (sigma < 1.5) return bgr.clone();
  return cv.bilateralFilter(bgr, 5, (sigma * 6).clamp(15.0, 40.0), 3);
}

/// Parts of a page much blurrier than its sharpest part: camera shake or
/// focus fall-off (reference `blurry_regions`, round 6 P1-1). Returns the
/// (row, col) cells of a [grid] × [grid] split whose score is below
/// [ratio] × the best, or [] when the page is evenly sharp, has too little
/// detail to judge, or fewer than [minCells] cells are that soft. Run on
/// the cropped page, before filters.
///
/// Round 7, P0-4: 10–12 retake prompts for 8 pages. A warning now needs 2
/// of 9 cells under 0.4 × the sharpest (was 1 under 0.5).
///
/// Score: on each cell's strongest edges, median |Laplacian| / |gradient|,
/// about 1/σ for an edge blurred by σ whatever the ink's darkness.
List<(int, int)> blurryRegions(cv.Mat warped, {int grid = 3, double ratio = 0.4, int minCells = 2}) {
  final gray = cv.cvtColor(warped, cv.COLOR_BGR2GRAY);
  var g = gray.convertTo(cv.MatType.CV_32FC1);
  gray.dispose();
  final s = 1200.0 / math.max(g.rows, g.cols);
  if (s < 1) {
    // numpy's `None, fx, fy`: OpenCV rounds the size from the scale.
    final r = cv.resize(g, (0, 0), fx: s, fy: s, interpolation: cv.INTER_AREA);
    g.dispose();
    g = r;
  }
  final smooth = cv.gaussianBlur(g, (0, 0), 0.8);
  g.dispose();
  final gx = cv.sobel(smooth, cv.MatType.CV_32F, 1, 0);
  final gy = cv.sobel(smooth, cv.MatType.CV_32F, 0, 1);
  final grad = cv.magnitude(gx, gy);
  final lapS = cv.laplacian(smooth, cv.MatType.CV_32F, ksize: 3);
  final zero = cv.Mat.zeros(lapS.rows, lapS.cols, lapS.type);
  final lap = cv.absDiff(lapS, zero);
  zero.dispose();
  final hh = smooth.rows;
  final ww = smooth.cols;
  final gradV = _floats(grad);
  final lapV = _floats(lap);
  for (final m in [smooth, gx, gy, grad, lapS, lap]) {
    m.dispose();
  }
  final my = (hh * 0.05).toInt();
  final mx = (ww * 0.05).toInt();
  final scores = <(int, int), double>{};
  for (var r = 0; r < grid; r++) {
    for (var c = 0; c < grid; c++) {
      final y0 = math.max(my, r * hh ~/ grid);
      final y1 = math.min(hh - my, (r + 1) * hh ~/ grid);
      final x0 = math.max(mx, c * ww ~/ grid);
      final x1 = math.min(ww - mx, (c + 1) * ww ~/ grid);
      if (y1 <= y0 || x1 <= x0) continue;
      final cell = Float32List((y1 - y0) * (x1 - x0));
      var n = 0;
      for (var y = y0; y < y1; y++) {
        final row = y * ww;
        for (var x = x0; x < x1; x++) {
          cell[n++] = gradV[row + x];
        }
      }
      final cut = math.max(60.0, _exactPercentile(cell, 97));
      final ratios = <double>[];
      for (var y = y0; y < y1; y++) {
        final row = y * ww;
        for (var x = x0; x < x1; x++) {
          final gr = gradV[row + x];
          if (gr > cut) ratios.add(lapV[row + x] / gr);
        }
      }
      if (ratios.length > 150) {
        scores[(r, c)] = _median(Float32List.fromList(ratios));
      }
    }
  }
  if (scores.length < 3) return const [];
  final best = scores.values.reduce(math.max);
  final soft = [
    for (final e in scores.entries)
      if (e.value < ratio * best) e.key,
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return soft.length < minCells ? const [] : soft;
}

/// All values of a three-channel float Mat, row-major, channels interleaved.
Float32List _floats3(cv.Mat f32) {
  final cont = f32.isContinuous ? f32 : f32.clone();
  final bytes = cont.data;
  final out = Float32List.fromList(bytes.buffer.asFloat32List(bytes.offsetInBytes, cont.rows * cont.cols * 3));
  if (!identical(cont, f32)) cont.dispose();
  return out;
}

/// All values of a one-channel float Mat, row-major.
Float32List _floats(cv.Mat f32) {
  final cont = f32.isContinuous ? f32 : f32.clone();
  final bytes = cont.data;
  final out = Float32List.fromList(
    bytes.buffer.asFloat32List(bytes.offsetInBytes, cont.rows * cont.cols),
  );
  if (!identical(cont, f32)) cont.dispose();
  return out;
}

/// numpy's default (linear) percentile, exactly; reorders [v].
double _exactPercentile(Float32List v, double p) {
  if (v.isEmpty) return 0;
  v.sort();
  final pos = p / 100 * (v.length - 1);
  final lo = pos.floor();
  final hi = math.min(lo + 1, v.length - 1);
  return v[lo] + (v[hi] - v[lo]) * (pos - lo);
}

/// Paper brightness (illumination) without the text, as float32, same size.
cv.Mat background(cv.Mat ch8) {
  final h = ch8.rows;
  final w = ch8.cols;
  final s = 400.0 / math.max(h, w);
  final small = cv.resize(ch8, (
    math.max(1, (w * s).toInt()),
    math.max(1, (h * s).toInt()),
  ), interpolation: cv.INTER_AREA);
  final k = cv.getStructuringElement(cv.MORPH_RECT, (9, 9));
  final dil = _dilate(small, k);
  final med = cv.medianBlur(dil, 21);
  final f = med.convertTo(cv.MatType.CV_32FC1);
  final g = cv.gaussianBlur(f, (0, 0), 6);
  final out = cv.resize(g, (w, h), interpolation: cv.INTER_CUBIC);
  for (final x in [small, k, dil, med, f, g]) {
    x.dispose();
  }
  return out;
}

/// `f / max(bg, floor) * scale` blended with `f`, per channel, as uint8.
cv.Mat _normalizeIllumination(
  cv.Mat ch8, {
  required double scale,
  double blend = 1.0,
}) {
  final bg = background(ch8);
  final floor = cv.Mat.fromScalar(
    bg.rows,
    bg.cols,
    cv.MatType.CV_32FC1,
    cv.Scalar.all(40),
  );
  final bgc = cv.max(bg, floor);
  final f = ch8.convertTo(cv.MatType.CV_32FC1);
  final norm = cv.divide(f, bgc, scale: scale);
  final mixed = blend >= 1
      ? norm
      : cv.addWeighted(norm, blend, f, 1 - blend, 0);
  final out = mixed.convertTo(cv.MatType.CV_8UC1, beta: _trunc);
  for (final x in [bg, floor, bgc, f, norm]) {
    x.dispose();
  }
  if (!identical(mixed, norm)) mixed.dispose();
  return out;
}

/// Stretch the L channel so [loPct]..[hiPct] spans 0..[span].
cv.Mat levelsL(cv.Mat bgr, double loPct, double hiPct, {double span = 252}) {
  final lab = cv.cvtColor(bgr, cv.COLOR_BGR2Lab);
  final ch = cv.split(lab);
  final sub = _sub8(ch[0]);
  final lo = _pct8(sub, loPct);
  final hi = _pct8(sub, hiPct);
  final k = span / math.max(1.0, hi - lo);
  final l2 = ch[0].convertTo(
    cv.MatType.CV_8UC1,
    alpha: k,
    beta: -lo * k + _trunc,
  );
  final merged = cv.merge(cv.VecMat.fromList([l2, ch[1], ch[2]]));
  final out = cv.cvtColor(merged, cv.COLOR_Lab2BGR);
  for (final x in [l2, merged, lab]) {
    x.dispose();
  }
  ch.dispose();
  return out;
}

/// "Auto (colour)": clean, bright page, colours kept. For paper documents.
///
/// Round 5, P0-2 (reference `filter_auto_color`): after the denoise every step
/// works in float32 and the image is rounded to 8-bit once, at the end.
/// Rounding between steps and then stretching contrast is what drew grey
/// "marble" patches and contour lines on plain paper. [chroma] scales the
/// colour (Colour boost 1.35, Grayscale 0).
cv.Mat autoFilter(cv.Mat bgr, {double chroma = 1.10, bool protect = false}) {
  final dn = denoise(bgr);
  final out = autoFrom(dn, chroma: chroma, protect: protect);
  dn.dispose();
  return out;
}

/// Reference `flatten_page` after its denoise (round 9): gray-world white
/// balance, then shadow removal by dividing by the paper background. Text
/// pages get the full effect; photo-heavy pages keep 25 % of the original
/// light. Float32 BGR (0..255+), not rounded.
cv.Mat flattenPage(cv.Mat dn, {String? cacheKey}) => _flatten(dn, cacheKey: cacheKey).flat;

/// [flattenPage]; with [protect] (R2-10 A, Auto and Colour boost) the
/// paper under colour areas is filled in from the paper around them
/// ([paperBackgroundColour]), and the colour-area mask comes back too
/// (the reference's `_LAST_COLOUR_AREAS`, 500 px), or null.
({cv.Mat flat, cv.Mat? colourAreas}) _flatten(cv.Mat dn, {String? cacheKey, bool protect = false, cv.Mat? areas}) {
  // Round 11c: the gray-world means on every 4th row and column.
  final means = _subMeans3(dn);
  final avg = (means[0] + means[1] + means[2]) / 3;
  final ch8 = cv.split(dn);
  final fc = [
    for (var i = 0; i < 3; i++)
      // Gray-world white balance (strength 0.6), in float.
      ch8[i].convertTo(cv.MatType.CV_32FC1, alpha: 1 + 0.6 * (avg / math.max(means[i], 1.0) - 1)),
  ];
  ch8.dispose();
  final f = cv.merge(cv.VecMat.fromList(fc));
  for (final x in fc) {
    x.dispose();
  }
  cv.Mat bg;
  cv.Mat? shadowEdges;
  cv.Mat? colour;
  if (protect) {
    (bg, shadowEdges, colour) = paperBackgroundColour(f, cacheKey: cacheKey, areas: areas);
  } else {
    (bg, shadowEdges) = paperBackground(f, cacheKey: cacheKey);
  }
  final floor = cv.Mat.fromScalar(bg.rows, bg.cols, bg.type, cv.Scalar.all(30));
  final bgc = cv.max(bg, floor);
  var flat = cv.divide(f, bgc, scale: 245);
  for (final x in [bg, floor, bgc]) {
    x.dispose();
  }
  // Round 12: hard shadow edges, on text pages only.
  double? docUnchanged;
  if (shadowEdges != null) {
    final f0 = flat.convertTo(cv.MatType.CV_8UC3, beta: _trunc);
    final g0 = cv.cvtColor(f0, cv.COLOR_BGR2GRAY);
    f0.dispose();
    final doc0 = textPageStrength(g0);
    g0.dispose();
    docUnchanged = doc0;
    if (doc0 > 0.5) {
      final repaired = repairShadowEdges(f, flat, shadowEdges);
      if (!identical(repaired, flat)) {
        flat.dispose();
        flat = repaired;
        docUnchanged = null;
      }
    }
    shadowEdges.dispose();
  }
  // "Text page or photo-heavy page", decided on the shadow-free image (the
  // same image as just measured when no shadow edge was repaired).
  final double doc;
  if (docUnchanged != null) {
    doc = docUnchanged;
  } else {
    final flat8 = flat.convertTo(cv.MatType.CV_8UC3, beta: _trunc);
    final flatGray = cv.cvtColor(flat8, cv.COLOR_BGR2GRAY);
    flat8.dispose();
    doc = textPageStrength(flatGray);
    flatGray.dispose();
  }
  final blend = 0.75 + 0.25 * doc;
  final out = cv.addWeighted(flat, blend, f, 1 - blend, 0);
  flat.dispose();
  f.dispose();
  return (flat: out, colourAreas: colour);
}


/// Reference `_paper_background` (round 9, round 11 P0-9): paper brightness
/// per channel (float32, full size), following shadows closely. At 500 px a
/// small close + median removes the text. Each large dark area is then
/// judged by its outline: a shadow fades out over a soft edge (or is nearly
/// uniform inside) and is divided out; an object (a photo, a black box) has
/// a crisp outline and is protected by filling the background there from
/// the paper around it.
///
/// Round 12: also the outline bands of big, hard shadows at 500 px (the
/// reference's `_LAST_SHADOW_EDGES`), or null; the caller owns both Mats.
(cv.Mat, cv.Mat?) paperBackground(cv.Mat f, {String? cacheKey}) => _part('bg', () => _paperBackground(f, cacheKey: cacheKey));

(cv.Mat, cv.Mat?) _paperBackground(cv.Mat f, {String? cacheKey}) {
  final h = f.rows;
  final w = f.cols;
  final cached = cacheKey == null ? null : _paperBgCache.remove(cacheKey);
  if (cached != null) {
    _paperBgCache[cacheKey!] = cached; // most recent last
    return (cv.resize(cached.bg, (w, h), interpolation: cv.INTER_CUBIC), cached.edges?.clone());
  }
  final small = _paperBackgroundSmall(f);
  final out = cv.resize(small.bg, (w, h), interpolation: cv.INTER_CUBIC);
  if (cacheKey == null) {
    small.bg.dispose();
    return (out, small.edges);
  }
  _paperBgCache[cacheKey] = small;
  while (_paperBgCache.length > 6) {
    final old = _paperBgCache.remove(_paperBgCache.keys.first)!;
    old.bg.dispose();
    old.edges?.dispose();
  }
  return (out, small.edges?.clone());
}

/// Round 12: an edge rim left out when sorting dark areas, the "smooth
/// inside" shadow test, and which hard shadows get their edge repaired.
const double kRimFrac = 0.03;
const double kShadowDetailMax = 0.05;
const double kRepairMinArea = 0.02;

/// Reference `_repair_shadow_edges` (round 12): the 500 px background is
/// softer than a HARD shadow edge (phone held close under a ceiling light),
/// so a grey line was left along it after dividing. Along those edges only,
/// the paper is measured again at 1000 px from the original light (close +
/// median: removes text, keeps the shadow's step where it is) and divided by
/// that there, blended in softly. Returns [flat] itself when there is no
/// band; else a new Mat.
cv.Mat repairShadowEdges(cv.Mat f, cv.Mat flat, cv.Mat edgesSmall) {
  final h = flat.rows;
  final w = flat.cols;
  final s = 1000.0 / math.max(h, w);
  final sw = math.max(1, (w * s).toInt());
  final sh = math.max(1, (h * s).toInt());
  final bandUp = cv.resize(edgesSmall, (sw, sh), interpolation: cv.INTER_NEAREST);
  final ell = cv.getStructuringElement(cv.MORPH_ELLIPSE, (15, 15));
  final band = _dilate(bandUp, ell);
  bandUp.dispose();
  ell.dispose();
  if (cv.countNonZero(band) == 0) {
    band.dispose();
    return flat;
  }
  final f8 = f.convertTo(cv.MatType.CV_8UC3, beta: _trunc);
  final small = cv.resize(f8, (sw, sh), interpolation: cv.INTER_AREA);
  f8.dispose();
  final k7 = cv.getStructuringElement(cv.MORPH_RECT, (7, 7));
  final closed = _morph(small, cv.MORPH_CLOSE, k7);
  k7.dispose();
  small.dispose();
  final fine8 = cv.medianBlur(closed, 5);
  closed.dispose();
  final fineSmall = fine8.convertTo(cv.MatType.CV_32FC3);
  fine8.dispose();
  final fine = cv.resize(fineSmall, (w, h), interpolation: cv.INTER_LINEAR);
  fineSmall.dispose();
  final bandF = band.convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
  band.dispose();
  final wSmall = cv.gaussianBlur(bandF, (0, 0), 3);
  bandF.dispose();
  final w1 = cv.resize(wSmall, (w, h), interpolation: cv.INTER_LINEAR);
  wSmall.dispose();
  final wgt = cv.merge(cv.VecMat.fromList([w1, w1, w1]));
  w1.dispose();
  // sharp = f / max(fine, 30) * 245
  final floor = cv.Mat.fromScalar(h, w, fine.type, cv.Scalar.all(30));
  final fineC = cv.max(fine, floor);
  fine.dispose();
  floor.dispose();
  final sharp = cv.divide(f, fineC, scale: 245);
  fineC.dispose();
  // out = wgt · sharp + (1 − wgt) · flat
  final diff = cv.subtract(sharp, flat);
  sharp.dispose();
  final part = cv.multiply(wgt, diff);
  wgt.dispose();
  diff.dispose();
  final out = cv.add(flat, part);
  part.dispose();
  return out;
}

/// The paper background at 500 px of the pages Enhance and exports render
/// again and again (one per cleaned page and size): Auto, Colour boost,
/// Grayscale and B&W print all start from the same one, and its object
/// fill (inpaint) takes ~0.3 s on a packaging photo. Lives in the worker.
final Map<String, ({cv.Mat bg, cv.Mat? edges})> _paperBgCache = {};

({cv.Mat bg, cv.Mat? edges}) _paperBackgroundSmall(cv.Mat f) {
  final h = f.rows;
  final w = f.cols;
  final s = 500.0 / math.max(h, w);
  final sw = math.max(1, (w * s).toInt());
  final sh = math.max(1, (h * s).toInt());
  final f8 = f.convertTo(cv.MatType.CV_8UC3, beta: _trunc);
  final small = cv.resize(f8, (sw, sh), interpolation: cv.INTER_AREA);
  f8.dispose();
  const kk = 7;
  final k = cv.getStructuringElement(cv.MORPH_RECT, (kk, kk));
  // CLOSE, not just dilate: removes dark text but keeps a shadow's edge
  // where it is (a plain dilate left a dark streak along hard shadows).
  final closed = _morph(small, cv.MORPH_CLOSE, k);
  small.dispose();
  var bg = cv.medianBlur(closed, kk + 2);
  closed.dispose();
  final y8 = cv.cvtColor(bg, cv.COLOR_BGR2GRAY);
  final p = percentile8(y8, 90);
  final yF = y8.convertTo(cv.MatType.CV_32FC1);
  final sx = cv.sobel(yF, cv.MatType.CV_32F, 1, 0);
  final sy = cv.sobel(yF, cv.MatType.CV_32F, 0, 1);
  final gmM = cv.magnitude(sx, sy);
  final gm = _floats(gmM);
  for (final x in [yF, sx, sy, gmM]) {
    x.dispose();
  }
  final yv = Uint8List.fromList(y8.data);
  // dark = Y < 0.85 P (Y is whole numbers).
  final (_, dark) = cv.threshold(y8, (0.85 * p).ceil() - 1.0, 1, cv.THRESH_BINARY_INV);
  // Round 12: a thin rim along the page edge is left out when sorting dark
  // areas: with the crop a little outside the paper, the table / bedsheet
  // strip along the edge joined the phone's shadow into one area that looked
  // like a printed object, and the whole shadow was kept (bug 29 Nov). The
  // rim is cleaned later by cleanPageBorder.
  final rim = (kRimFrac * math.min(sh, sw)).round();
  if (rim > 0) {
    for (final r in [cv.Rect(0, 0, sw, rim), cv.Rect(0, sh - rim, sw, rim), cv.Rect(0, 0, rim, sh), cv.Rect(sw - rim, 0, rim, sh)]) {
      final roi = dark.region(r);
      roi.setTo(cv.Scalar.all(0));
      roi.dispose();
    }
  }
  // Detail inside an area with its slow light gradient taken out: a shadow
  // is smooth even when it darkens strongly towards a corner (cvar then
  // fails), a photo is not.
  final yBlur = cv.gaussianBlur(_floatOf(y8), (0, 0), 6);
  final yFull = _floatOf(y8);
  final detailM = cv.absDiff(yFull, yBlur);
  final detailV = _floats(detailM);
  for (final x in [yBlur, yFull, detailM]) {
    x.dispose();
  }
  y8.dispose();
  final shadowEdges = cv.Mat.zeros(sh, sw, cv.MatType.CV_8UC1);
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final n = cv.connectedComponentsWithStats(dark, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
  centroids.dispose();
  dark.dispose();
  final hole = cv.Mat.zeros(sh, sw, cv.MatType.CV_8UC1);
  final minArea = 0.004 * sw * sh;
  final k5 = cv.getStructuringElement(cv.MORPH_RECT, (5, 5));
  final st = _statsOf(stats, n);
  for (var i = 1; i < n; i++) {
    if (st[i * 5 + 4] < minArea) continue;
    // Work in the area's bounding box plus a margin wider than the kernels,
    // so the morphology gives the same pixels as on the whole image.
    final x0 = math.max(0, st[i * 5] - 4);
    final y0 = math.max(0, st[i * 5 + 1] - 4);
    final x1 = math.min(sw, st[i * 5] + st[i * 5 + 2] + 4);
    final y1 = math.min(sh, st[i * 5 + 1] + st[i * 5 + 3] + 4);
    final rw = x1 - x0;
    final rh = y1 - y0;
    final rect = cv.Rect(x0, y0, rw, rh);
    final roi = labels.region(rect);
    final lc = roi.clone();
    roi.dispose();
    final id = cv.Mat.fromScalar(rh, rw, cv.MatType.CV_32SC1, cv.Scalar.all(i.toDouble()));
    final m = cv.compare(lc, id, cv.CMP_EQ);
    lc.dispose();
    id.dispose();
    final inner = cv.erode(m, k, borderValue: _neutralBorder);
    final dil5 = _dilate(m, k5);
    final ero5 = cv.erode(m, k5, borderValue: _neutralBorder);
    final band = cv.subtract(dil5, ero5);
    final md = m.data;
    final innerD = inner.data;
    final bandD = band.data;
    int full(int j) => (y0 + j ~/ rw) * sw + x0 + j % rw;
    var innerCount = 0;
    for (final v in innerD) {
      if (v != 0) innerCount++;
    }
    final useInner = innerCount >= 20 ? innerD : md;
    // Spread of the brightness inside (relative to its mean).
    var sum = 0.0;
    var cnt = 0;
    for (var j = 0; j < useInner.length; j++) {
      if (useInner[j] != 0) {
        sum += yv[full(j)];
        cnt++;
      }
    }
    final mean = sum / cnt;
    var sq = 0.0;
    for (var j = 0; j < useInner.length; j++) {
      if (useInner[j] != 0) {
        final d = yv[full(j)] - mean;
        sq += d * d;
      }
    }
    final cvar = math.sqrt(sq / cnt) / math.max(1.0, mean);
    var detailSum = 0.0;
    for (var j = 0; j < useInner.length; j++) {
      if (useInner[j] != 0) detailSum += detailV[full(j)];
    }
    // How crisp its outline is, relative to its contrast to the paper.
    final inside = <int>[];
    final edge = <double>[];
    for (var j = 0; j < md.length; j++) {
      if (md[j] != 0) inside.add(yv[full(j)]);
      if (bandD[j] != 0) edge.add(gm[full(j)] / 8.0);
    }
    inside.sort();
    final mid = inside.length ~/ 2;
    final median = inside.length.isOdd ? inside[mid].toDouble() : (inside[mid - 1] + inside[mid]) / 2;
    final contrast = math.max(1.0, p - median);
    final edgeSharp = edge.isEmpty ? 0.0 : _exactPercentile(Float32List.fromList(edge), 90) / contrast;
    final detail = detailSum / cnt / contrast;
    final isShadow = cvar < 0.10 || edgeSharp < 0.20 || detail < kShadowDetailMax;
    if (!isShadow) {
      final hr = hole.region(rect);
      hr.setTo(cv.Scalar.all(255), mask: m);
      hr.dispose();
    } else if (edgeSharp >= 0.20 && st[i * 5 + 4] >= kRepairMinArea * sw * sh) {
      // Round 12: a big HARD shadow: its edge is repaired.
      final er = shadowEdges.region(rect);
      er.setTo(cv.Scalar.all(255), mask: band);
      er.dispose();
    }
    for (final x in [m, inner, dil5, ero5, band]) {
      x.dispose();
    }
  }
  for (final x in [labels, stats, k5]) {
    x.dispose();
  }
  final opened = _morph(hole, cv.MORPH_OPEN, k); // drop thin shadow-edge bands
  hole.dispose();
  final holes = _dilate(opened, k);
  opened.dispose();
  k.dispose();
  final count = cv.countNonZero(holes);
  if (count > 0 && count < 0.6 * sw * sh) {
    final filled = _part('inpaint', () => _inpaintPaper(bg, holes, count));
    bg.dispose();
    bg = filled;
  }
  // Round 12: never next to a protected object.
  shadowEdges.setTo(cv.Scalar.all(0), mask: holes);
  holes.dispose();
  final bgF = bg.convertTo(cv.MatType.CV_32FC3);
  bg.dispose();
  final blurred = cv.gaussianBlur(bgF, (0, 0), 2.5); // float + blur: no steps
  bgF.dispose();
  if (cv.countNonZero(shadowEdges) == 0) {
    shadowEdges.dispose();
    return (bg: blurred, edges: null);
  }
  return (bg: blurred, edges: shadowEdges);
}

/// The paper behind protected objects, filled in from around them (TELEA,
/// radius 15 at 500 px). v1.5 Build 2.4.18: holes over
/// [kInpaintHalfFrom] of the page (a printed box, a page of pictures) are
/// filled on a half-size copy (radius 8) and put back into the holes only:
/// TELEA's cost grows with hole area times radius², and the owner's phone
/// spent ~2 s here on a box; the fill is blurred afterwards anyway.
const double kInpaintHalfFrom = 0.05;

/// Off in the reference parity tests only, which compare with the
/// reference's full-size fill.
@visibleForTesting
bool inpaintHalfSize = true;

cv.Mat _inpaintPaper(cv.Mat bg, cv.Mat holes, int count) {
  final sw = bg.cols;
  final sh = bg.rows;
  if (!inpaintHalfSize || count < kInpaintHalfFrom * sw * sh || sw < 64 || sh < 64) {
    return cv.inpaint(bg, holes, 15, cv.INPAINT_TELEA);
  }
  final hw = sw ~/ 2;
  final hh = sh ~/ 2;
  final bgS = cv.resize(bg, (hw, hh), interpolation: cv.INTER_AREA);
  // A half-size pixel is a hole if any of its pixels is.
  final holesS0 = cv.resize(holes, (hw, hh), interpolation: cv.INTER_AREA);
  final (_, holesS) = cv.threshold(holesS0, 0, 255, cv.THRESH_BINARY);
  holesS0.dispose();
  final filledS = cv.inpaint(bgS, holesS, 8, cv.INPAINT_TELEA);
  bgS.dispose();
  holesS.dispose();
  final up = cv.resize(filledS, (sw, sh), interpolation: cv.INTER_LINEAR);
  filledS.dispose();
  final out = bg.clone();
  up.copyTo(out, mask: holes);
  up.dispose();
  return out;
}

/// [y8] as float (a new Mat).
cv.Mat _floatOf(cv.Mat y8) => y8.convertTo(cv.MatType.CV_32FC1);

/// Reference `_text_page_strength`: 1.0 for a text page (paper + dark ink,
/// few mid-tones), 0.0 for a photo-heavy page; fades between.
double textPageStrength(cv.Mat gray) {
  final g = cv.resize(gray, (math.max(1, gray.cols ~/ 4), math.max(1, gray.rows ~/ 4)), interpolation: cv.INTER_AREA);
  final p = percentile8(g, 85);
  var mid = 0;
  final d = g.data;
  for (final v in d) {
    if (v > 0.35 * p && v < 0.80 * p) mid++;
  }
  final frac = mid / d.length;
  g.dispose();
  return ((0.22 - frac) / 0.10).clamp(0.0, 1.0);
}

/// [autoFilter] after its denoise, from an already cleaned page (round 6,
/// P0-2: each page is cleaned once and every filter starts from that).
/// [cacheKey] names [dn] (a cleaned page file and size) so its paper
/// background is worked out once for every filter.
///
/// R2-10 A, [protect] (Auto and Colour boost, reference `auto_v2`): a page
/// mostly covered by colour (a cover, a poster, a photo) takes the gentle
/// colour path ([gentleColour]); any other page keeps its colour areas
/// (crayon fills, printed colour) out of the background division and the
/// paper whitening. A result much darker than the page also takes the
/// gentle path (R2-04's safety net).
///
/// [knownShare]: [colourShare] of [dn] when the caller has it already.
/// v1.5 Build 2.4.16: a dark coloured surface ([darkColouredSurface]: a
/// dark green card) takes the gentle path too: dividing by its "paper"
/// turned it into white speckle.
cv.Mat autoFrom(cv.Mat dn, {double chroma = 1.10, String? cacheKey, bool protect = false, double? knownShare}) {
  if (!protect) return _autoFrom(dn, chroma: chroma, cacheKey: cacheKey);
  final share = knownShare ?? colourShare(dn);
  if (share >= kCpGentle || darkColouredSurface(dn)) {
    PerfLog.tagged('PAGE', {'colour_areas': share.toStringAsFixed(2), 'path': 'gentle'}, isolate: 'worker');
    return gentleColour(dn);
  }
  final out = _autoFrom(dn, chroma: chroma, cacheKey: cacheKey, protect: true, lift: true);
  PerfLog.tagged('PAGE', {'colour_areas': share.toStringAsFixed(2), 'path': 'protected'}, isolate: 'worker');
  if (tooDark(out, dn)) {
    PerfLog.tagged('PAGE', {'fallback': 'too_dark', 'path': 'gentle'}, isolate: 'worker');
    out.dispose();
    return gentleColour(dn);
  }
  return out;
}

cv.Mat _autoFrom(cv.Mat dn, {double chroma = 1.10, String? cacheKey, bool protect = false, bool lift = false}) {
  final flattened = _flatten(dn, cacheKey: cacheKey, protect: protect);
  final merged = flattened.flat;
  final colourAreas = flattened.colourAreas;
  // Round 11n, P0-50: the slow half is done; an outdated job stops here.
  if (JobAbort.requested) {
    merged.dispose();
    colourAreas?.dispose();
    throw const JobAborted('filter (flatten)');
  }
  // To float Lab (L 0..100).
  final unit = merged.convertTo(cv.MatType.CV_32FC3, alpha: 1 / 255);
  merged.dispose();
  final clipped = _clip(unit, 0, 1);
  unit.dispose();
  final lab = cv.cvtColor(clipped, cv.COLOR_BGR2Lab);
  clipped.dispose();
  final labCh = cv.split(lab);
  lab.dispose();
  // Global levels on L (1 / 99.5 %).
  final lSub = _subF(labCh[0]);
  final lo = _percentileOf(lSub, 1);
  final hi = _percentileOf(lSub, 99.5);
  final k = 99.0 / math.max(1e-3, hi - lo);
  final stretched = labCh[0].convertTo(
    cv.MatType.CV_32FC1,
    alpha: k,
    beta: -lo * k,
  );
  final l = _clip(stretched, 0, 100);
  stretched.dispose();
  final w = protect ? whitenPaperColour(l, labCh[1], labCh[2], colourAreas) : whitenPaper(l, labCh[1], labCh[2]);
  if (!lift) colourAreas?.dispose();
  if (!identical(w.l, l)) l.dispose();
  // Round 11b: dim-light grain, on text pages only.
  final mag = cv.magnitude(labCh[1], labCh[2]);
  final wl = DebugSwitches.grain ? despeckleL(w.l, w.strength, mag, protect: w.protect) : w.l;
  mag.dispose();
  if (!identical(wl, w.l)) w.l.dispose();
  // Neutral paper, [chroma] × colour elsewhere.
  final cA = w.chroma == null
      ? labCh[1].convertTo(cv.MatType.CV_32FC1, alpha: chroma)
      : cv.multiply(labCh[1], w.chroma!, scale: chroma);
  final cB = w.chroma == null
      ? labCh[2].convertTo(cv.MatType.CV_32FC1, alpha: chroma)
      : cv.multiply(labCh[2], w.chroma!, scale: chroma);
  w.chroma?.dispose();
  final lab2 = cv.merge(cv.VecMat.fromList([wl, cA, cB]));
  for (final x in [wl, cA, cB]) {
    x.dispose();
  }
  labCh.dispose();
  final bgrF = cv.cvtColor(lab2, cv.COLOR_Lab2BGR);
  lab2.dispose();
  final f255 = bgrF.convertTo(cv.MatType.CV_32FC3, alpha: 255);
  bgrF.dispose();
  // Unsharp, then the only rounding.
  final blur = cv.gaussianBlur(f255, (0, 0), 1.2);
  final sharp = cv.addWeighted(f255, 1.35, blur, -0.35, 0);
  final out = sharp.convertTo(cv.MatType.CV_8UC3);
  for (final x in [f255, blur, sharp]) {
    x.dispose();
  }
  if (!lift) return out;
  // R2-04 Fix 1: blue / red / green pen stays coloured (not on colour areas).
  final lifted = inkColourLift(out, areas: colourAreas);
  out.dispose();
  colourAreas?.dispose();
  return lifted;
}

/// Reference `_despeckle_L` (round 11b): dim-light photos leave small grey
/// sensor-noise dots on the paper after whitening. On text pages
/// ([strength] > 0) and neutral grey pixels ([chroma] < 12) only:
/// 1. faint grain — light grey (L 75..100) not near ink (L < 60 within
///    0.25 % of the page) goes towards white;
/// 2. specks — tiny isolated non-white dots (≤ 0.0025 % of the page) whose
///    darkest pixel is still light (L > 40) go towards white.
/// Text, i-dots, commas and pen strokes are darker or bigger. Float L
/// (0..100) in; a new Mat out, or [l] itself when [strength] is 0.
/// R2-03: the grain rule skips letter strokes ([protect] >= 0.5, from
/// [strokeProtection]); rule 2 is unchanged.
cv.Mat despeckleL(cv.Mat l, double strength, cv.Mat chroma, {Float32List? protect}) =>
    _part('despeckle', () => _despeckleL(l, strength, chroma, protect: protect));

cv.Mat _despeckleL(cv.Mat l, double strength, cv.Mat chroma, {Float32List? protect}) {
  if (strength <= 0) return l;
  final h = l.rows;
  final w = l.cols;
  final n = h * w;
  final lv = _floats(l);
  final cr = _floats(chroma);
  // 1) Faint grain.
  final ink = _below(l, 60);
  // Round 12: 0.0025 → 0.004 of the page: faint i-dots next to the stem
  // are never lightened.
  final r = math.max(2, (0.004 * math.max(h, w)).toInt());
  final k = cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1));
  final near = _dilate(ink, k);
  ink.dispose();
  k.dispose();
  final nd = Uint8List.fromList(near.data);
  near.dispose();
  for (var i = 0; i < n; i++) {
    final v = lv[i];
    if (v > 75 && v < 100 && nd[i] == 0 && cr[i] < 12 && (protect == null || protect[i] < 0.5)) lv[i] = v + strength * (100 - v);
  }
  // 2) Darker specks.
  final l1 = _matOf(lv, h, w);
  final notWhite = _below(l1, 92);
  l1.dispose();
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final count = cv.connectedComponentsWithStats(notWhite, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
  centroids.dispose();
  if (count > 1) {
    final lab = Int32List.fromList(labels.data.buffer.asInt32List(labels.data.offsetInBytes, n));
    final amax = math.max(4, (2.5e-5 * h * w).toInt());
    final mins = Float32List(count)..fillRange(0, count, 100);
    for (var i = 0; i < n; i++) {
      final c = lab[i];
      if (lv[i] < mins[c]) mins[c] = lv[i];
    }
    final st = _statsOf(stats, count);
    final speck = List<bool>.generate(count, (c) => c > 0 && st[c * 5 + 4] <= amax && mins[c] > 40);
    if (speck.contains(true)) {
      // Round 12: a speck must also be ALONE. Faint print (dim light, a
      // hard shadow pulling the levels) made i-dots, colons, full stops and
      // thin letters light grey and small, and they were erased. Anything
      // with other marks within ~0.6 % of the page is text: kept.
      final rr = math.max(3, (kSpeckNear * math.max(h, w)).toInt());
      final kn = cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * rr + 1, 2 * rr + 1));
      final nearM = _dilate(notWhite, kn);
      kn.dispose();
      final blobLabels = cv.Mat.empty();
      final nb = cv.connectedComponents(nearM, blobLabels, 8, cv.MatType.CV_32S, -1);
      nearM.dispose();
      final blob = Int32List.fromList(blobLabels.data.buffer.asInt32List(blobLabels.data.offsetInBytes, n));
      blobLabels.dispose();
      final nw = notWhite.data;
      final blobArea = Float64List(nb);
      for (var i = 0; i < n; i++) {
        if (nw[i] != 0) blobArea[blob[i]] += 1;
      }
      // The blob each component sits in (one pixel per component).
      final compBlob = Float64List(count);
      for (var i = 0; i < n; i++) {
        if (nw[i] != 0) compBlob[lab[i]] = blobArea[blob[i]];
      }
      for (var c = 1; c < count; c++) {
        if (speck[c] && compBlob[c] > kSpeckAlone * st[c * 5 + 4]) speck[c] = false;
      }
    }
    if (speck.contains(true)) {
      for (var i = 0; i < n; i++) {
        if (speck[lab[i]] && cr[i] < 12) lv[i] = lv[i] + strength * (100 - lv[i]);
      }
    }
  }
  notWhite.dispose();
  labels.dispose();
  stats.dispose();
  return _matOf(lv, h, w);
}

/// Round 12: other marks this close (of the page size) make a speck text;
/// its neighbourhood may hold at most this many times its own area.
const double kSpeckNear = 0.006;
const double kSpeckAlone = 1.5;

/// 8-bit mask (1 where the float [m] is below [t]).
cv.Mat _below(cv.Mat m, double t) {
  // THRESH_BINARY_INV marks v <= t; just under t gives v < t.
  final (_, f) = cv.threshold(m, t - 1e-4, 1, cv.THRESH_BINARY_INV);
  final out = f.convertTo(cv.MatType.CV_8UC1);
  f.dispose();
  return out;
}

/// A float one-channel Mat holding [v].
cv.Mat _matOf(Float32List v, int h, int w) => cv.Mat.fromList(h, w, cv.MatType.CV_32FC1, v);

/// Reference `_whiten_paper` (P0-2), on float Lab channels: if the page is
/// mostly plain paper with dark text (few mid-tones), push the paper to pure
/// white with a smoothstep from 70 % of the paper level, so there's no
/// visible edge or step; text below that keeps its weight. Photos and
/// packaging have many mid-tones, and the effect fades out (never a hard
/// switch). Returns the new L, the chroma multiplier (null = unchanged) and
/// the strength (0..1, round 11b: [despeckleL] uses it).
/// Statistics come from a ≤ 1000 px sample; the curve runs at full size.
/// R2-03: letter strokes are whitened less ([strokeProtection]); their map
/// comes back as `protect` for [despeckleL].
({cv.Mat l, cv.Mat? chroma, double strength, Float32List? protect}) whitenPaper(cv.Mat l, cv.Mat a, cv.Mat b) =>
    _part('whiten', () => _whitenPaper(l, a, b));

({cv.Mat l, cv.Mat? chroma, double strength, Float32List? protect}) _whitenPaper(cv.Mat l, cv.Mat a, cv.Mat b) {
  final chroma = cv.magnitude(a, b);
  // Round 11c: statistics on every 4th row and column.
  final ls = _subF(l);
  final cs = _subF(chroma);
  final p40 = _percentileOf(Float32List.fromList(ls), 40);
  final paper = Float32List.fromList([
    for (var i = 0; i < ls.length; i++)
      if (cs[i] < 12 && ls[i] > p40) ls[i],
  ]);
  if (paper.isEmpty) {
    chroma.dispose();
    return (l: l, chroma: null, strength: 0.0, protect: null);
  }
  final pL = _percentileOf(paper, 15);
  var midCount = 0;
  for (final v in ls) {
    if (v > 0.35 * pL && v < 0.80 * pL) midCount++;
  }
  final mid = midCount / ls.length;
  final strength = ((0.10 - mid) / 0.03).clamp(0.0, 1.0);
  if (strength == 0) {
    chroma.dispose();
    return (l: l, chroma: null, strength: 0.0, protect: null);
  }
  final t0 = 0.70 * pL;
  final span = math.max(1e-3, pL - t0);
  // Round 11c: the curve as lookup tables of 1001 steps (L 0.0..100.0 in
  // 0.1 steps): x = clip((L − t0) / span, 0, 1), s = x²(3 − 2x) · strength,
  // L2 = L + s · (100 − L), k = 1 − 0.8 · s (paper tint to neutral, only
  // where chroma < 20).
  final lTab = Float32List(1001);
  final kTab = Float32List(1001);
  final sTab = Float32List(1001);
  for (var i = 0; i <= 1000; i++) {
    final g = i / 10.0;
    final x = ((g - t0) / span).clamp(0.0, 1.0);
    final st = x * x * (3 - 2 * x) * strength;
    sTab[i] = st;
    lTab[i] = g + st * (100.0 - g);
    kTab[i] = 1.0 - 0.8 * st;
  }
  final (h, w) = (l.rows, l.cols);
  final sp = strokeProtection(l);
  final lc = l.isContinuous ? l : l.clone();
  final cc = chroma.isContinuous ? chroma : chroma.clone();
  final lb = lc.data;
  final cb = cc.data;
  final lv = lb.buffer.asFloat32List(lb.offsetInBytes, h * w);
  final cvals = cb.buffer.asFloat32List(cb.offsetInBytes, h * w);
  final l2 = Float32List(h * w);
  final k = Float32List(h * w);
  for (var i = 0; i < h * w; i++) {
    final idx = (lv[i] * 10.0 + 0.5).clamp(0.0, 1000.0).toInt();
    if (sp.depth[i] > 0) {
      final s = _protectedL(lv[i], sTab[idx], sp.protect[i], sp.depth[i]);
      l2[i] = s.l;
      k[i] = cvals[i] < 20 ? 1.0 - 0.8 * s.s : 1.0;
    } else {
      l2[i] = lTab[idx];
      k[i] = cvals[i] < 20 ? kTab[idx] : 1.0;
    }
  }
  if (!identical(lc, l)) lc.dispose();
  if (!identical(cc, chroma)) cc.dispose();
  chroma.dispose();
  return (l: _matOf(l2, h, w), chroma: _matOf(k, h, w), strength: strength, protect: sp.protect);
}

// ---------------------------------------------------------------------------
// R2-03: faint text protection — flashdox_reference_r2.py part A, wired as
// in tool/reference/flashdox_reference_r2_wiring.py.
// ---------------------------------------------------------------------------

const double _ftKernel = 0.012;
const double _ftBlur = 0.7;
const double _ftDepthMin = 4.0;
const double _ftMinArea = 1.5e-5;
const double _ftMeanDepth = 5.5;
const double _ftRampLo = 3.0;
const double _ftRampHi = 8.0;
const double _ftBoost = 0.35;

/// Reference `ink_depth`: how much darker each pixel of the float L (0..100)
/// is than the paper right around it, from a closing (L units).
cv.Mat inkDepth(cv.Mat l) {
  final k = math.max(5, (_ftKernel * math.max(l.rows, l.cols)).toInt() | 1);
  final se = cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k));
  final lb = cv.gaussianBlur(l, (0, 0), _ftBlur);
  final closed = _morph(lb, cv.MORPH_CLOSE, se);
  final d = cv.subtract(closed, lb);
  for (final m in [se, lb, closed]) {
    m.dispose();
  }
  return d;
}

/// Pixels of [depth] above [t] (and not in [exclude]) as connected
/// components: the labels and, per label, the pixel count and the sum of
/// [weights] (each of [weights] per pixel).
({Int32List labels, int count, Int32List area, List<Float64List> sums}) _componentsOver(
  Float32List depth,
  int h,
  int w,
  double t,
  List<Float32List> weights, {
  Uint8List? exclude,
}) {
  final mask = Uint8List(h * w);
  for (var i = 0; i < h * w; i++) {
    if (depth[i] > t && (exclude == null || exclude[i] == 0)) mask[i] = 1;
  }
  final m = cv.Mat.fromList(h, w, cv.MatType.CV_8UC1, mask);
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final n = cv.connectedComponentsWithStats(m, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
  final lab = Int32List.fromList(labels.data.buffer.asInt32List(labels.data.offsetInBytes, h * w));
  final st = _statsOf(stats, n);
  for (final x in [m, labels, stats, centroids]) {
    x.dispose();
  }
  final area = Int32List(n);
  for (var c = 0; c < n; c++) {
    area[c] = st[c * 5 + 4];
  }
  // v1.5 Build 2.4.20: label 0 (everything under [t], most of the page)
  // is skipped; no caller reads its sums.
  final sums = [for (final _ in weights) Float64List(n)];
  for (var j = 0; j < weights.length; j++) {
    final sj = sums[j];
    final wj = weights[j];
    for (var i = 0; i < h * w; i++) {
      final c = lab[i];
      if (c != 0) sj[c] += wj[i];
    }
  }
  return (labels: lab, count: n, area: area, sums: sums);
}

/// Reference `stroke_protection` (R2-03): real letter strokes, found as
/// connected pixels more than 4 L below the paper around them, at least
/// 10 px (and 1.5e-5 of the page) with a mean depth of at least 5.5.
/// `protect` ramps 0..1 over depth 3..8 on those strokes; `depth` is their
/// depth (0 elsewhere). Grain and specks get 0, so the paper is still
/// whitened.
({Float32List protect, Float32List depth}) strokeProtection(cv.Mat l) {
  final h = l.rows;
  final w = l.cols;
  final dm = inkDepth(l);
  final d = _floats(dm);
  dm.dispose();
  final cc = _componentsOver(d, h, w, _ftDepthMin, [d]);
  final minA = math.max(10, (_ftMinArea * h * w).toInt());
  final keep = List<bool>.generate(cc.count, (c) => c > 0 && cc.area[c] >= minA && cc.sums[0][c] / math.max(cc.area[c], 1) >= _ftMeanDepth);
  final protect = Float32List(h * w);
  final depth = Float32List(h * w);
  final labels = cc.labels;
  for (var i = 0; i < h * w; i++) {
    final c = labels[i];
    if (c == 0 || !keep[c]) continue;
    var pr = (d[i] - _ftRampLo) / (_ftRampHi - _ftRampLo);
    if (pr < 0) pr = 0;
    if (pr > 1) pr = 1;
    protect[i] = pr;
    depth[i] = d[i];
  }
  return (protect: protect, depth: depth);
}

/// Reference `apply_whiten_with_protection` for one stroke pixel: the
/// whitening amount [s] × (1 − [protect]), then the faint-stroke boost
/// (darker by 0.35 × depth, depth at most 25).
({double l, double s}) _protectedL(double l, double s, double protect, double depth) {
  final sp = s * (1 - protect);
  final out = l + sp * (100.0 - l);
  return (l: math.min(out, l - _ftBoost * depth.clamp(0.0, 25.0)), s: sp);
}

// ---------------------------------------------------------------------------
// R2-04 Fix 1: ink colour lift — flashdox_reference_r2.py part B, wired as
// in tool/reference/flashdox_reference_r2_wiring.py (`ink_lift`).
// ---------------------------------------------------------------------------

const double _inkDepthMin = 12.0;
const double _inkMinChroma = 4.0;
const double _inkGain = 2.8;
const double _inkTargetMin = 28.0;
const double _inkTargetMax = 55.0;
const double _inkLiftK = 0.6;
const double _inkLiftC = 16.0;

/// Colour areas are grown by this share of the page's long side before
/// they are left out of the lift.
const double _inkAreaGrow = 0.005;

/// Reference `ink_colour_lift` (R2-04): each clear ink stroke takes its
/// colour from the whole stroke; coloured ink (mean chroma >= 4) gets its
/// chroma raised to max(2.8 × chroma, 28), at most 55, and is lightened a
/// little (navy reads as blue). Black ink and print are untouched. Pixels
/// it doesn't change keep their exact value. Returns a new Mat.
///
/// Deviation (tool/reference/flashdox_reference_r2_wiring.py): the R2-10
/// colour areas ([areas], the 500 px mask) are left out. On the owner's
/// workbook photos a black outline and the crayon touching it made one
/// stroke, and the outlines were recoloured.
cv.Mat inkColourLift(cv.Mat bgr, {cv.Mat? areas}) => _part('ink', () => _inkColourLift(bgr, areas: areas));

cv.Mat _inkColourLift(cv.Mat bgr, {cv.Mat? areas}) {
  final h = bgr.rows;
  final w = bgr.cols;
  final unit = bgr.convertTo(cv.MatType.CV_32FC3, alpha: 1 / 255);
  final lab = cv.cvtColor(unit, cv.COLOR_BGR2Lab);
  unit.dispose();
  final ch = cv.split(lab);
  lab.dispose();
  final lv = _floats(ch[0]);
  final av = _floats(ch[1]);
  final bv = _floats(ch[2]);
  final dm = inkDepth(ch[0]);
  ch.dispose();
  final d = _floats(dm);
  dm.dispose();
  final ad = Float32List(h * w);
  final bd = Float32List(h * w);
  for (var i = 0; i < h * w; i++) {
    ad[i] = av[i] * d[i];
    bd[i] = bv[i] * d[i];
  }
  Uint8List? exclude;
  if (areas != null) {
    final up = cv.resize(areas, (w, h), interpolation: cv.INTER_NEAREST);
    final r = math.max(1, (_inkAreaGrow * math.max(h, w)).toInt());
    final k = cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1));
    final grown = _dilate(up, k);
    exclude = Uint8List.fromList(grown.data);
    for (final m in [up, k, grown]) {
      m.dispose();
    }
  }
  final cc = _componentsOver(d, h, w, _inkDepthMin, [d, ad, bd], exclude: exclude);
  final n = cc.count;
  final ua = Float64List(n);
  final ub = Float64List(n);
  final tc = Float64List(n);
  final coloured = List<bool>.filled(n, false);
  for (var c = 1; c < n; c++) {
    final ws = cc.sums[0][c] + 1e-6;
    final ma = cc.sums[1][c] / ws;
    final mb = cc.sums[2][c] / ws;
    final mc = math.sqrt(ma * ma + mb * mb);
    if (mc < _inkMinChroma) continue;
    coloured[c] = true;
    ua[c] = ma / math.max(mc, 1e-6);
    ub[c] = mb / math.max(mc, 1e-6);
    tc[c] = math.max(mc * _inkGain, _inkTargetMin).clamp(0.0, _inkTargetMax);
  }
  final out = bgr.clone();
  // v1.5 Build 2.4.20: a typed list and no clamp() (num); same maths.
  final touched = Int32List(h * w);
  var nt = 0;
  final labels = cc.labels;
  for (var i = 0; i < h * w; i++) {
    final c = labels[i];
    if (c == 0 || !coloured[c]) continue;
    var wt = (d[i] - 8) / 10;
    if (wt <= 0) continue;
    if (wt > 1) wt = 1;
    final l = lv[i];
    final l2 = _inkLiftK * l + _inkLiftC;
    final lt = l > l2 ? l : l2;
    av[i] = av[i] * (1 - wt) + ua[c] * tc[c] * wt;
    bv[i] = bv[i] * (1 - wt) + ub[c] * tc[c] * wt;
    lv[i] = l * (1 - wt) + lt * wt;
    touched[nt++] = i;
  }
  if (nt == 0) return out;
  final parts = [_matOf(lv, h, w), _matOf(av, h, w), _matOf(bv, h, w)];
  final lab2 = cv.merge(cv.VecMat.fromList(parts));
  for (final m in parts) {
    m.dispose();
  }
  final back = cv.cvtColor(lab2, cv.COLOR_Lab2BGR);
  lab2.dispose();
  final f = _floats3(back);
  final o = out.data;
  for (var t = 0; t < nt; t++) {
    final i = touched[t];
    for (var c = 0; c < 3; c++) {
      o[i * 3 + c] = (f[i * 3 + c].clamp(0.0, 1.0) * 255 + 0.5).toInt();
    }
  }
  back.dispose();
  return out;
}

// ---------------------------------------------------------------------------
// R2-10 A: colour protection (reference flashdox_reference_r2_10.py, part D)
// ---------------------------------------------------------------------------

/// Colour distance from the paper's own tint (Lab a, b): below [kCpChromaLo]
/// paper or ink, above [kCpChromaHi] colour.
const double kCpChromaLo = 4.0;
const double kCpChromaHi = 9.0;

/// At 500 px: thinner marks (text, ink, outlines) are not colour areas.
const int kCpOpen = 5;

/// Of the page: smaller coloured blobs are ink, not areas.
const double kCpMinArea = 4e-4;

/// Colour areas above this share: no background fill (gentle path anyway).
const double kCpMax = 0.75;

/// Colour areas at least this share: the gentle colour path.
const double kCpGentle = 0.60;

/// An outlined region whose mean colour distance is above this is a
/// coloured-in area; regions above [kCpRegionMax] of the page are not.
const double kCpRegionDc = 5.0;
const double kCpRegionMax = 0.30;

/// Reference `paper_tint`: the median a, b of the paper (bright pixels, the
/// top 35 % of L, that are not strongly coloured), on every 2nd row and
/// column. Cream paper or warm light is "paper", not "colour".
(double, double) paperTint(Float32List l, Float32List a, Float32List b, int w, int h) {
  // v1.5 Build 2.4.20: typed arrays (were growable lists of boxed
  // doubles: ~0.5 s on the owner's phone per colour page); same values.
  final n = ((h + 1) ~/ 2) * ((w + 1) ~/ 2);
  final ls = Float32List(n);
  final as = Float32List(n);
  final bs = Float32List(n);
  var k = 0;
  for (var y = 0; y < h; y += 2) {
    for (var x = 0; x < w; x += 2) {
      final i = y * w + x;
      ls[k] = l[i];
      as[k] = a[i];
      bs[k] = b[i];
      k++;
    }
  }
  final p65 = _percentileOf(ls, 65);
  final pa = Float32List(n);
  final pb = Float32List(n);
  var m = 0;
  for (var i = 0; i < n; i++) {
    final ai = as[i];
    final bi = bs[i];
    if (ls[i] >= p65 && math.sqrt(ai * ai + bi * bi) < 15) {
      pa[m] = ai;
      pb[m] = bi;
      m++;
    }
  }
  if (m < 50) return (0.0, 0.0);
  return (_percentileOf(Float32List.sublistView(pa, 0, m), 50), _percentileOf(Float32List.sublistView(pb, 0, m), 50));
}

/// Reference `colour_areas`: 8-bit BGR, white-balanced, ~500 px in; an
/// 8-bit mask out (255 = a coloured area). Two ways in: pixels clearly
/// coloured (distance > 9 from the paper tint; a closing joins crayon
/// strokes into one fill, an opening drops thin lines and ink), and regions
/// enclosed by dark lines (a drawing's outline) whose average colour
/// distance is > 5: light crayon leaves paper between its strokes, so pixel
/// by pixel it looks like paper.
cv.Mat colourAreas(cv.Mat small) => _part('colour', () => _colourAreas(small));

cv.Mat _colourAreas(cv.Mat small) {
  final h = small.rows;
  final w = small.cols;
  final n = h * w;
  final mb = cv.medianBlur(small, 5);
  final lab = cv.cvtColor(mb, cv.COLOR_BGR2Lab);
  mb.dispose();
  final ld = lab.isContinuous ? lab.data : lab.clone().data;
  final lv = Float32List(n);
  final av = Float32List(n);
  final bv = Float32List(n);
  for (var i = 0; i < n; i++) {
    lv[i] = ld[3 * i].toDouble();
    av[i] = ld[3 * i + 1] - 128.0;
    bv[i] = ld[3 * i + 2] - 128.0;
  }
  lab.dispose();
  final (pa, pb) = paperTint(lv, av, bv, w, h);
  final c = Float32List(n);
  final m0 = Uint8List(n);
  for (var i = 0; i < n; i++) {
    final da = av[i] - pa;
    final db = bv[i] - pb;
    c[i] = math.sqrt(da * da + db * db);
    if (c[i] > kCpChromaHi) m0[i] = 255;
  }
  final k = cv.getStructuringElement(cv.MORPH_ELLIPSE, (kCpOpen, kCpOpen));
  final mM = cv.Mat.fromList(h, w, cv.MatType.CV_8UC1, m0);
  final closed = _morph(mM, cv.MORPH_CLOSE, k);
  mM.dispose();
  final clear = _morph(closed, cv.MORPH_OPEN, k);
  closed.dispose();
  // (2) Outlined regions.
  final gray = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  final k9 = cv.getStructuringElement(cv.MORPH_RECT, (9, 9));
  final gc = _morph(gray, cv.MORPH_CLOSE, k9);
  k9.dispose();
  final paperL = cv.medianBlur(gc, 9);
  gc.dispose();
  final gd = gray.data;
  final pd = paperL.data;
  final l0 = Uint8List(n);
  for (var i = 0; i < n; i++) {
    if (pd[i] - gd[i] > 35) l0[i] = 1;
  }
  gray.dispose();
  paperL.dispose();
  final l0M = cv.Mat.fromList(h, w, cv.MatType.CV_8UC1, l0);
  final k3 = cv.getStructuringElement(cv.MORPH_RECT, (3, 3));
  final linesM = _dilate(l0M, k3);
  l0M.dispose();
  k3.dispose();
  final lines = Uint8List.fromList(linesM.data);
  linesM.dispose();
  final inv = Uint8List(n);
  for (var i = 0; i < n; i++) {
    inv[i] = 1 - lines[i];
  }
  final invM = cv.Mat.fromList(h, w, cv.MatType.CV_8UC1, inv);
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final nr = cv.connectedComponentsWithStats(invM, labels, stats, centroids, 4, cv.MatType.CV_32S, -1);
  invM.dispose();
  centroids.dispose();
  final lbl = Int32List.fromList(labels.data.buffer.asInt32List(labels.data.offsetInBytes, n));
  labels.dispose();
  final st = _statsOf(stats, nr);
  stats.dispose();
  final sums = Float64List(nr);
  final cnt = Int32List(nr);
  for (var i = 0; i < n; i++) {
    sums[lbl[i]] += c[i];
    cnt[lbl[i]]++;
  }
  final ok = List<bool>.generate(nr, (r) {
    final area = st[r * 5 + 4];
    return area >= 1e-3 * n && area <= kCpRegionMax * n && sums[r] / math.max(cnt[r], 1) > kCpRegionDc;
  });
  if (nr > 0 && lines[0] != 0) ok[0] = false;
  final r0 = Uint8List(n);
  for (var i = 0; i < n; i++) {
    if (ok[lbl[i]]) r0[i] = 255;
  }
  final r0M = cv.Mat.fromList(h, w, cv.MatType.CV_8UC1, r0);
  final reg = _morph(r0M, cv.MORPH_CLOSE, k); // the outline's inner edge too
  r0M.dispose();
  final both = cv.bitwiseOR(clear, reg);
  clear.dispose();
  reg.dispose();
  // Keep blobs of at least 0.04 % of the page.
  final labels2 = cv.Mat.empty();
  final stats2 = cv.Mat.empty();
  final centroids2 = cv.Mat.empty();
  final nb = cv.connectedComponentsWithStats(both, labels2, stats2, centroids2, 8, cv.MatType.CV_32S, -1);
  both.dispose();
  centroids2.dispose();
  final lbl2 = Int32List.fromList(labels2.data.buffer.asInt32List(labels2.data.offsetInBytes, n));
  labels2.dispose();
  final st2 = _statsOf(stats2, nb);
  stats2.dispose();
  final keep = Uint8List(nb);
  for (var r = 1; r < nb; r++) {
    if (st2[r * 5 + 4] >= kCpMinArea * n) keep[r] = 255;
  }
  final o0 = Uint8List(n);
  for (var i = 0; i < n; i++) {
    o0[i] = keep[lbl2[i]];
  }
  final o0M = cv.Mat.fromList(h, w, cv.MatType.CV_8UC1, o0);
  final out = _dilate(o0M, k);
  o0M.dispose();
  k.dispose();
  return out;
}

/// Reference R2-10 `_fill_from_around`: fills the [hole] (255) of the
/// three-channel float [img] with the paper level around it: normalised blur
/// (blur(img · valid) / blur(valid)) at growing sizes, so big holes are filled
/// from further away. Smooth, like the background itself, and ~50× faster
/// than `inpaint`. Pixels with nothing valid nearby get the mean of the rest.
/// R2-16 §3: the two largest blurs at quarter size (not in the reference).
cv.Mat _fillFromAround(cv.Mat img, cv.Mat hole) => _part('fill', () => _fillFromAroundBody(img, hole));

cv.Mat _fillFromAroundBody(cv.Mat img, cv.Mat hole) {
  final h = img.rows;
  final w = img.cols;
  final n = h * w;
  final holeC = hole.isContinuous ? hole : hole.clone();
  final hl = Uint8List.fromList(holeC.data);
  if (!identical(holeC, hole)) holeC.dispose();
  final valid = Float32List(n);
  for (var i = 0; i < n; i++) {
    valid[i] = hl[i] == 0 ? 1 : 0;
  }
  final validM = cv.Mat.fromList(h, w, cv.MatType.CV_32FC1, valid);
  final valid3 = cv.merge(cv.VecMat.fromList([validM, validM, validM]));
  final masked = cv.multiply(img, valid3);
  valid3.dispose();
  final src = _floats3(img);
  final out = Float32List.fromList(src);
  final todo = Uint8List(n);
  var left = 0;
  for (var i = 0; i < n; i++) {
    if (hl[i] != 0) {
      todo[i] = 1;
      left++;
    }
  }
  // R2-16 §3: σ 50 and σ 120 (very large kernels at 500 px) run on a
  // quarter-size copy and are scaled back up; the result is smooth anyway.
  // v1.5 Build 2.4.13: σ 20 too, and σ 8 on a half-size copy (owner's
  // phone: this step took 0.4-1.1 s, 40-70x the host's 11-15 ms, where
  // every other step is ~10x).
  cv.Mat blurred(cv.Mat m, double sigma) => _part('fill_blur', () {
    final f = sigma >= 20 ? 4 : 2;
    if (w < 8 * f || h < 8 * f) return cv.gaussianBlur(m, (0, 0), sigma);
    final small = cv.resize(m, (w ~/ f, h ~/ f), interpolation: cv.INTER_AREA);
    final b = cv.gaussianBlur(small, (0, 0), sigma / f);
    small.dispose();
    final up = cv.resize(b, (w, h), interpolation: cv.INTER_LINEAR);
    b.dispose();
    return up;
  });

  for (final sigma in const [8.0, 20.0, 50.0, 120.0]) {
    if (left == 0) break;
    final numM = blurred(masked, sigma);
    final denM = blurred(validM, sigma);
    final num = _floats3(numM);
    final den = _floats(denM);
    numM.dispose();
    denM.dispose();
    for (var i = 0; i < n; i++) {
      if (todo[i] == 0 || !(den[i] > 0.05)) continue;
      final d = math.max(den[i], 1e-6);
      for (var c = 0; c < 3; c++) {
        out[i * 3 + c] = num[i * 3 + c] / d;
      }
      todo[i] = 0;
      left--;
    }
  }
  masked.dispose();
  validM.dispose();
  if (left > 0) {
    // Nothing valid nearby: the mean of the paper (of the whole map if the
    // hole is everything).
    final anyValid = left < n && valid.any((v) => v > 0);
    final sum = [0.0, 0.0, 0.0];
    var cnt = 0;
    for (var i = 0; i < n; i++) {
      if (anyValid && hl[i] != 0) continue;
      for (var c = 0; c < 3; c++) {
        sum[c] += src[i * 3 + c];
      }
      cnt++;
    }
    for (var i = 0; i < n; i++) {
      if (todo[i] == 0) continue;
      for (var c = 0; c < 3; c++) {
        out[i * 3 + c] = sum[c] / cnt;
      }
    }
  }
  return cv.Mat.fromList(h, w, cv.MatType.CV_32FC3, out);
}

/// Reference R2-10 `_paper_background`: the round 12 background
/// ([paperBackground]), then under colour areas the paper level is filled
/// in from the paper around them ([_fillFromAround] at 500 px) with a soft
/// edge. Dividing then removes the shadows but leaves
/// the colour as it is. Also returns the colour areas (500 px) when they
/// cover more than nothing and at most [kCpMax] of the page, else null.
(cv.Mat, cv.Mat?, cv.Mat?) paperBackgroundColour(cv.Mat f, {String? cacheKey, cv.Mat? areas}) {
  final h = f.rows;
  final w = f.cols;
  final s = 500.0 / math.max(h, w);
  final sw = math.max(1, (w * s).toInt());
  final sh = math.max(1, (h * s).toInt());
  final cv.Mat col;
  if (areas != null && areas.cols == sw && areas.rows == sh) {
    col = areas.clone();
  } else {
    final f8 = f.convertTo(cv.MatType.CV_8UC3, beta: _trunc);
    final small = cv.resize(f8, (sw, sh), interpolation: cv.INTER_AREA);
    f8.dispose();
    col = colourAreas(small);
    small.dispose();
  }
  final share = cv.countNonZero(col) / (sw * sh);
  final (bg, edges) = paperBackground(f, cacheKey: cacheKey);
  if (share == 0 || share > kCpMax) {
    col.dispose();
    return (bg, edges, null);
  }
  final bgs = cv.resize(bg, (sw, sh), interpolation: cv.INTER_AREA);
  // Owner's 20 Dec reference: was cv.inpaint (radius 15), ~1 s.
  final filledF = _fillFromAround(bgs, col);
  bgs.dispose();
  final filled = cv.gaussianBlur(filledF, (0, 0), 2.5);
  filledF.dispose();
  final colF = col.convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
  final wSmall = cv.gaussianBlur(colF, (0, 0), 2);
  colF.dispose();
  final w1 = cv.resize(wSmall, (w, h), interpolation: cv.INTER_LINEAR);
  wSmall.dispose();
  final up = cv.resize(filled, (w, h), interpolation: cv.INTER_CUBIC);
  filled.dispose();
  final wgt = cv.merge(cv.VecMat.fromList([w1, w1, w1]));
  w1.dispose();
  // wf · up + (1 − wf) · bg
  final diff = cv.subtract(up, bg);
  up.dispose();
  final part = cv.multiply(wgt, diff);
  wgt.dispose();
  diff.dispose();
  final out = cv.add(bg, part);
  part.dispose();
  bg.dispose();
  return (out, edges, col);
}

/// Reference R2-10 `_whiten_paper`: [whitenPaper] with two changes. The
/// text-page gate counts mid-tones on plain (non-colour) pixels only, and
/// coloured pixels keep their L and their chroma: each pixel's whitening
/// is multiplied by 1 − keep, keep a smoothstep of the colour distance
/// from the paper tint (4 → 9), and 1 inside a colour area ([areas], soft
/// edge), so the paper between crayon strokes stays as it is.
({cv.Mat l, cv.Mat? chroma, double strength, Float32List? protect}) whitenPaperColour(cv.Mat l, cv.Mat a, cv.Mat b, cv.Mat? areas) =>
    _part('whiten', () => _whitenPaperColour(l, a, b, areas));

({cv.Mat l, cv.Mat? chroma, double strength, Float32List? protect}) _whitenPaperColour(cv.Mat l, cv.Mat a, cv.Mat b, cv.Mat? areas) {
  final chroma = cv.magnitude(a, b);
  final ls = _subF(l);
  final cs = _subF(chroma);
  chroma.dispose();
  final p40 = _percentileOf(Float32List.fromList(ls), 40);
  final paper = Float32List.fromList([
    for (var i = 0; i < ls.length; i++)
      if (cs[i] < 12 && ls[i] > p40) ls[i],
  ]);
  if (paper.isEmpty) return (l: l, chroma: null, strength: 0.0, protect: null);
  final pL = _percentileOf(paper, 15);
  final (h, w) = (l.rows, l.cols);
  final lv = _floats(l);
  final av = _floats(a);
  final bv = _floats(b);
  final (pa, pb) = paperTint(lv, av, bv, w, h);
  final dc = Float32List(h * w);
  for (var i = 0; i < h * w; i++) {
    final da = av[i] - pa;
    final db = bv[i] - pb;
    dc[i] = math.sqrt(da * da + db * db);
  }
  // The gate, on plain pixels (the same every-4th grid as [ls]).
  var plain = 0;
  var mid = 0;
  var j = 0;
  for (var y = 0; y < h; y += 4) {
    for (var x = 0; x < w; x += 4) {
      if (dc[y * w + x] < kCpChromaLo) {
        plain++;
        final v = ls[j];
        if (v > 0.35 * pL && v < 0.80 * pL) mid++;
      }
      j++;
    }
  }
  if (plain < 0.2 * ls.length) return (l: l, chroma: null, strength: 0.0, protect: null);
  final strength = ((0.10 - mid / plain) / 0.03).clamp(0.0, 1.0);
  if (strength == 0) return (l: l, chroma: null, strength: 0.0, protect: null);
  final t0 = 0.70 * pL;
  final span = math.max(1e-3, pL - t0);
  final sTab = Float32List(1001);
  for (var i = 0; i <= 1000; i++) {
    final g = i / 10.0;
    final x = ((g - t0) / span).clamp(0.0, 1.0);
    sTab[i] = x * x * (3 - 2 * x) * strength;
  }
  Float32List? area;
  if (areas != null) {
    final af = areas.convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
    final up = cv.resize(af, (w, h), interpolation: cv.INTER_LINEAR);
    af.dispose();
    final blur = cv.gaussianBlur(up, (0, 0), math.max(1.0, 0.004 * math.max(h, w)));
    up.dispose();
    area = _floats(blur);
    blur.dispose();
  }
  // R2-03: letter strokes are whitened less.
  final sp = strokeProtection(l);
  final l2 = Float32List(h * w);
  final k = Float32List(h * w);
  // v1.5 Build 2.4.20: no clamp() (num) or record per pixel; same maths.
  const cSpan = kCpChromaHi - kCpChromaLo;
  final spDepth = sp.depth;
  final spProtect = sp.protect;
  for (var i = 0; i < h * w; i++) {
    final li = lv[i];
    var fi = li * 10.0 + 0.5;
    if (fi < 0) fi = 0;
    if (fi > 1000) fi = 1000;
    final idx = fi.toInt();
    var xc = (dc[i] - kCpChromaLo) / cSpan;
    if (xc < 0) xc = 0;
    if (xc > 1) xc = 1;
    var keep = xc * xc * (3 - 2 * xc);
    if (area != null && area[i] > keep) keep = area[i];
    final st = sTab[idx] * (1 - keep);
    final dep = spDepth[i];
    if (dep > 0) {
      // [_protectedL], inlined.
      final sp1 = st * (1 - spProtect[i]);
      final out = li + sp1 * (100.0 - li);
      final dc25 = dep > 25.0 ? 25.0 : dep;
      final boosted = li - _ftBoost * dc25;
      l2[i] = out < boosted ? out : boosted;
      k[i] = 1.0 - 0.8 * sp1;
    } else {
      l2[i] = li + st * (100.0 - li);
      k[i] = 1.0 - 0.8 * st;
    }
  }
  return (l: _matOf(l2, h, w), chroma: _matOf(k, h, w), strength: strength, protect: sp.protect);
}

/// Reference `colour_share`: the share of the page covered by colour areas,
/// at 500 px after a gray-world balance.
double colourShare(cv.Mat bgr) {
  final (share, col) = colourShareAreas(bgr);
  col.dispose();
  return share;
}

/// Auto and Colour boost treat a page with at least [kTextCleanMaxColour]
/// colour ([colourShare]) and a plain-paper share under
/// [kTextCleanColourPaper] as a picture, not a text page (31 Dec: a printed
/// box measured 0.34–0.61 colour on 0.64–0.76 paper; text pages with a
/// highlighter, a stamp or a book's tinted paper up to 0.53 colour on 0.90+
/// paper).
const double kTextCleanMaxColour = 0.25;
const double kTextCleanColourPaper = 0.85;

/// A dark coloured surface rather than paper (v1.5 Build 2.4.16, owner's
/// phone: a dark green card with gold print in document mode): the lightest
/// 30 % of the page (500 px, Lab) is dark (median L under
/// [kDarkSurfaceMaxL]) and coloured (median chroma over
/// [kDarkSurfaceMinChroma]). Paper in dim light is as dark but grey
/// (chroma 1–3), yellow paper as coloured but light (L 77+); the card was
/// L 50–55, chroma 8–11.
bool darkColouredSurface(cv.Mat bgr) {
  final h = bgr.rows;
  final w = bgr.cols;
  final s = 500 / math.max(h, w);
  final small = cv.resize(bgr, (math.max(1, (w * s).toInt()), math.max(1, (h * s).toInt())), interpolation: cv.INTER_AREA);
  final lab = cv.cvtColor(small, cv.COLOR_BGR2Lab);
  small.dispose();
  final d = lab.isContinuous ? lab.data : lab.clone().data;
  final n = lab.rows * lab.cols;
  lab.dispose();
  if (n == 0) return false;
  final hist = Int32List(256);
  for (var i = 0; i < n; i++) {
    hist[d[3 * i]]++;
  }
  // The lightest 30 %: L at or above the 70th percentile.
  var cut = 255;
  for (var acc = 0, v = 255; v >= 0; v--) {
    acc += hist[v];
    if (acc >= 0.3 * n) {
      cut = v;
      break;
    }
  }
  final ls = <double>[];
  final cs = <double>[];
  for (var i = 0; i < n; i++) {
    final l = d[3 * i];
    if (l < cut) continue;
    final a = d[3 * i + 1] - 128.0;
    final b = d[3 * i + 2] - 128.0;
    ls.add(l * 100 / 255);
    cs.add(math.sqrt(a * a + b * b));
  }
  if (ls.isEmpty) return false;
  ls.sort();
  cs.sort();
  final topL = ls[ls.length ~/ 2];
  final topC = cs[cs.length ~/ 2];
  return topL < kDarkSurfaceMaxL && topC > kDarkSurfaceMinChroma;
}

/// See [darkColouredSurface].
const double kDarkSurfaceMaxL = 62;
const double kDarkSurfaceMinChroma = 6;

/// [colourShare] and the colour areas it found (500 px, 255 inside; the
/// caller owns the Mat). Auto hands them on to its shadow step
/// ([shadowFreePage]) instead of finding them a second time.
(double, cv.Mat) colourShareAreas(cv.Mat bgr) {
  final h = bgr.rows;
  final w = bgr.cols;
  final s = 500 / math.max(h, w);
  final small = cv.resize(bgr, (math.max(1, (w * s).toInt()), math.max(1, (h * s).toInt())), interpolation: cv.INTER_AREA);
  final mean = cv.mean(small);
  final means = [mean.val1, mean.val2, mean.val3];
  final avg = (means[0] + means[1] + means[2]) / 3;
  final ch = cv.split(small);
  small.dispose();
  final balanced = [
    for (var i = 0; i < 3; i++) ch[i].convertTo(cv.MatType.CV_8UC1, alpha: 1 + 0.6 * (avg / math.max(means[i], 1.0) - 1), beta: _trunc),
  ];
  ch.dispose();
  final merged = cv.merge(cv.VecMat.fromList(balanced));
  for (final m in balanced) {
    m.dispose();
  }
  final col = colourAreas(merged);
  merged.dispose();
  final share = cv.countNonZero(col) / (col.rows * col.cols);
  return (share, col);
}

/// Reference `gentle_colour` (colour pages: a cover, a poster, a photo),
/// from an already cleaned page: white point from the brightest
/// near-neutral pixels, levels 0.5–99.5 % on L, colour × 1.08, a light
/// unsharp. No background division, no whitening, no despeckle.
cv.Mat gentleColour(cv.Mat dn) {
  final unit = dn.convertTo(cv.MatType.CV_32FC3, alpha: 1 / 255);
  final lab = cv.cvtColor(unit, cv.COLOR_BGR2Lab);
  unit.dispose();
  final ch = cv.split(lab);
  lab.dispose();
  final lv = _floats(ch[0]);
  final av = _floats(ch[1]);
  final bv = _floats(ch[2]);
  final (h, w) = (dn.rows, dn.cols);
  final p85 = _percentileOf(lv, 85);
  final ba = <double>[];
  final bb = <double>[];
  for (var i = 0; i < lv.length; i++) {
    if (lv[i] > p85 && math.sqrt(av[i] * av[i] + bv[i] * bv[i]) < 15) {
      ba.add(av[i]);
      bb.add(bv[i]);
    }
  }
  var shiftA = 0.0;
  var shiftB = 0.0;
  if (ba.length > 200) {
    shiftA = 0.8 * _percentileOf(Float32List.fromList(ba), 50);
    shiftB = 0.8 * _percentileOf(Float32List.fromList(bb), 50);
  }
  final lSub = _subF(ch[0]);
  final lo = _percentileOf(lSub, 0.5);
  final hi = _percentileOf(lSub, 99.5);
  ch.dispose();
  final kL = 98.0 / math.max(1e-3, hi - lo);
  final l2 = Float32List(lv.length);
  final a2 = Float32List(lv.length);
  final b2 = Float32List(lv.length);
  for (var i = 0; i < lv.length; i++) {
    l2[i] = ((lv[i] - lo) * kL + 1.0).clamp(0.0, 100.0);
    a2[i] = (av[i] - shiftA) * 1.08;
    b2[i] = (bv[i] - shiftB) * 1.08;
  }
  final lM = _matOf(l2, h, w);
  final aM = _matOf(a2, h, w);
  final bM = _matOf(b2, h, w);
  final lab2 = cv.merge(cv.VecMat.fromList([lM, aM, bM]));
  for (final m in [lM, aM, bM]) {
    m.dispose();
  }
  final bgrF = cv.cvtColor(lab2, cv.COLOR_Lab2BGR);
  lab2.dispose();
  final f255 = bgrF.convertTo(cv.MatType.CV_32FC3, alpha: 255);
  bgrF.dispose();
  final blur = cv.gaussianBlur(f255, (0, 0), 1.2);
  final sharp = cv.addWeighted(f255, 1.30, blur, -0.30, 0);
  final out = sharp.convertTo(cv.MatType.CV_8UC3);
  for (final m in [f255, blur, sharp]) {
    m.dispose();
  }
  return out;
}

/// R2-04's safety net: a result whose mean L is more than 25 below the
/// page's, or with more than 40 % of its pixels below L 20 (at 500 px).
bool tooDark(cv.Mat result, cv.Mat page) {
  ({double mean, double darkShare}) lOf(cv.Mat m) {
    final s = 500 / math.max(m.rows, m.cols);
    final small = s < 1 ? cv.resize(m, ((m.cols * s).toInt(), (m.rows * s).toInt()), interpolation: cv.INTER_AREA) : m;
    final gray = cv.cvtColor(small, cv.COLOR_BGR2Lab);
    if (!identical(small, m)) small.dispose();
    final d = gray.data;
    var sum = 0.0;
    var dark = 0;
    final n = gray.rows * gray.cols;
    for (var i = 0; i < n; i++) {
      final l = d[3 * i] * 100 / 255;
      sum += l;
      if (l < 20) dark++;
    }
    gray.dispose();
    return (mean: sum / n, darkShare: dark / n);
  }

  final r = lOf(result);
  final p = lOf(page);
  return r.mean < p.mean - 25 || r.darkShare > 0.40;
}

/// Clamps a float Mat to [lo, hi].
cv.Mat _clip(cv.Mat f, double lo, double hi) {
  final (_, top) = cv.threshold(f, hi, hi, cv.THRESH_TRUNC);
  final floor = cv.Mat.fromScalar(f.rows, f.cols, f.type, cv.Scalar.all(lo));
  final out = cv.max(top, floor);
  top.dispose();
  floor.dispose();
  return out;
}

/// Round 11c, the reference's `_pct`: statistics on every [step]-th row
/// and column (1/16 of the pixels at 4), read out once. One channel, 8-bit.
Uint8List _sub8(cv.Mat m, {int step = 4}) {
  final cont = m.isContinuous ? m : m.clone();
  final d = cont.data;
  final (h, w) = (cont.rows, cont.cols);
  final out = Uint8List(((h + step - 1) ~/ step) * ((w + step - 1) ~/ step));
  var i = 0;
  for (var y = 0; y < h; y += step) {
    final row = y * w;
    for (var x = 0; x < w; x += step) {
      out[i++] = d[row + x];
    }
  }
  if (!identical(cont, m)) cont.dispose();
  return out;
}

/// [_sub8] for one float channel.
Float32List _subF(cv.Mat m, {int step = 4}) {
  final cont = m.isContinuous ? m : m.clone();
  final bytes = cont.data;
  final d = bytes.buffer.asFloat32List(bytes.offsetInBytes, cont.rows * cont.cols);
  final out = _subList(d, cont.cols, cont.rows, step: step);
  if (!identical(cont, m)) cont.dispose();
  return out;
}

/// [_sub8] for float values already read out ([w] × [h], row by row).
Float32List _subList(Float32List d, int w, int h, {int step = 4}) {
  final out = Float32List(((h + step - 1) ~/ step) * ((w + step - 1) ~/ step));
  var i = 0;
  for (var y = 0; y < h; y += step) {
    final row = y * w;
    for (var x = 0; x < w; x += step) {
      out[i++] = d[row + x];
    }
  }
  return out;
}

/// Per-channel means of a 3-channel 8-bit image on every 4th row and
/// column (the reference's `f[::4, ::4].mean`).
List<double> _subMeans3(cv.Mat m, {int step = 4}) {
  final cont = m.isContinuous ? m : m.clone();
  final d = cont.data;
  final (h, w) = (cont.rows, cont.cols);
  final sum = [0.0, 0.0, 0.0];
  var n = 0;
  for (var y = 0; y < h; y += step) {
    final row = y * w * 3;
    for (var x = 0; x < w; x += step) {
      final k = row + x * 3;
      sum[0] += d[k];
      sum[1] += d[k + 1];
      sum[2] += d[k + 2];
      n++;
    }
  }
  if (!identical(cont, m)) cont.dispose();
  return [for (final v in sum) n == 0 ? 0.0 : v / n];
}

/// The rows of a connected-components stats Mat (left, top, width,
/// height, area per label), read once.
Int32List _statsOf(cv.Mat stats, int n) =>
    Int32List.fromList(stats.data.buffer.asInt32List(stats.data.offsetInBytes, n * 5));

/// numpy.percentile (linear) of 8-bit values, from a 256-bin histogram.
double _pct8(Uint8List v, double pct) {
  if (v.isEmpty) return 0;
  final hist = Int32List(256);
  for (final x in v) {
    hist[x]++;
  }
  final idx = pct / 100 * (v.length - 1);
  final lo = idx.floor();
  final hi = idx.ceil();
  int valueAt(int k) {
    var acc = 0;
    for (var x = 0; x < 256; x++) {
      acc += hist[x];
      if (acc > k) return x;
    }
    return 255;
  }

  final a = valueAt(lo);
  final b = valueAt(hi);
  return a + (b - a) * (idx - lo);
}

/// numpy-style percentile from a 4096-bin histogram (linear time; within
/// 1/4096 of the value range, far below one output level).
double _percentileOf(Float32List values, double p) {
  if (values.isEmpty) return 0;
  var lo = values[0];
  var hi = values[0];
  for (final v in values) {
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }
  if (hi - lo < 1e-6) return lo;
  const bins = 4096;
  final width = (hi - lo) / bins;
  int binOf(double v) => math.min(bins - 1, ((v - lo) / width).floor());
  final hist = Int32List(bins);
  for (final v in values) {
    hist[binOf(v)]++;
  }
  // Round 12 port: exact, like NumPy's percentile (linear between the two
  // neighbouring order statistics). The histogram only finds the bin that
  // holds each one; just that bin's values are sorted. Spreading a bin's
  // values evenly (as before) was off by a level of L where the 1st
  // percentile fell in a sparse dark tail.
  double kth(int k) {
    var acc = 0;
    for (var i = 0; i < bins; i++) {
      if (acc + hist[i] > k) {
        final inBin = Float32List(hist[i]);
        var j = 0;
        for (final v in values) {
          if (binOf(v) == i) inBin[j++] = v;
        }
        inBin.sort();
        return inBin[k - acc];
      }
      acc += hist[i];
    }
    return hi;
  }

  final pos = p / 100 * (values.length - 1);
  final k0 = pos.floor();
  final v0 = kth(k0);
  if (pos == k0 || k0 + 1 >= values.length) return v0;
  return v0 + (kth(k0 + 1) - v0) * (pos - k0);
}

/// "ID colour" (default in ID / passport): no background whitening — a card
/// is not white paper. Clean, sharp, true colours.
cv.Mat idColorFilter(cv.Mat bgr, {List<double>? photoBox}) {
  // Cards have fine guilloche print and small text: denoise capped low.
  final dn = denoise(bgr, minH: cardDenoiseMin, maxH: cardDenoiseMax);
  final out = idColorFrom(dn, photoBox: photoBox);
  dn.dispose();
  return out;
}

/// The ID colour denoise range (the reference's `filter_id_color`).
const double cardDenoiseMin = 2.0;
const double cardDenoiseMax = 3.0;

/// [idColorFilter] after its denoise, from an already cleaned page.
cv.Mat idColorFrom(cv.Mat dn, {List<double>? photoBox, String? cacheKey}) {
  // v1.5 (owner's phone, 30 Dec): shadows evened out first (the card's
  // photo left as it is, [photoBox]), the card's own colour kept and the
  // text a little crisper; the old ID colour with `text_clean_enabled` off.
  final v15 = DebugSwitches.textClean;
  final even = v15 ? cardEvenLight(dn, photoBox: photoBox, cacheKey: cacheKey) : dn;
  // The grey-world balance assumes the picture averages to grey: on a
  // mostly green card it took the green out ("the card's colour fades").
  // The camera has balanced the light already.
  final wb = v15 ? even : grayWorldWb(even, 0.5);
  if (!identical(even, dn) && !identical(even, wb)) even.dispose();
  final cl = claheL(wb, 1.6);
  if (!identical(wb, dn)) wb.dispose();
  final sat = saturate(cl, v15 ? 1.25 : 1.15);
  cl.dispose();
  final lv = levelsL(sat, 1, 99, span: 250);
  sat.dispose();
  final out = v15 ? unsharp(lv, 0.85, 1.1) : unsharp(lv, 0.6, 1.0);
  lv.dispose();
  return out;
}

/// The most a card is brightened to take a shadow out ([cardEvenLight])
/// when the photo on it wasn't found; with its photo found (and left
/// alone), [kCardShadowMaxGainPhotoKnown].
const double kCardShadowMaxGain = 1.6;
const double kCardShadowMaxGainPhotoKnown = 2.4;

/// v1.5 (owner's phone, 30 Dec): a card (or any ID colour page) with its
/// shadows evened out, colours kept. The brightening the page shadow step
/// ([shadowFreePage]) would apply, on brightness only (the card's green
/// stays), smoothed and capped at [kCardShadowMaxGain]: a phone's shadow on
/// a card needs ~1.5×, while the uncapped step also brightened the photo
/// on the card 3–5× (a pale sketch). Pictures under [kShadowStepMinEdge]
/// come back as a copy. A new Mat.
///
/// [photoBox] ([PageEdits.photoBox]): the face on the card. Its photo (the
/// face widened for hair, shoulders and the photo's border) keeps the
/// brightening of the card around it, so the shadows can be lifted fully
/// (up to [kCardShadowMaxGainPhotoKnown]) without fading the photo.
///
/// [cacheKey] names [dn] ([shadowFreePage]'s paper background is then
/// measured once a page for every filter; owner's phone: 0.5-1.2 s each).
cv.Mat cardEvenLight(cv.Mat dn, {List<double>? photoBox, String? cacheKey}) => _part('card_even', () {
  if (math.max(dn.cols, dn.rows) < kShadowStepMinEdge) return dn.clone();
  final flat = shadowFreePage(dn, cacheKey: cacheKey);
  cv.Mat lum(cv.Mat m) {
    final g = cv.cvtColor(m, cv.COLOR_BGR2GRAY);
    final f = g.convertTo(cv.MatType.CV_32FC1, beta: 1);
    g.dispose();
    return f;
  }

  final a = lum(dn);
  final b = lum(flat);
  flat.dispose();
  final ratio = cv.divide(b, a);
  a.dispose();
  b.dispose();
  final photo = photoBox != null && photoBox.length == 4 ? _photoArea(photoBox, dn.cols, dn.rows) : null;
  final cap = photo != null ? kCardShadowMaxGainPhotoKnown : kCardShadowMaxGain;
  final hi = cv.Mat.fromScalar(ratio.rows, ratio.cols, ratio.type, cv.Scalar.all(cap));
  final lo = cv.Mat.fromScalar(ratio.rows, ratio.cols, ratio.type, cv.Scalar.all(1));
  final capped = cv.min(ratio, hi);
  final gain = cv.max(capped, lo);
  for (final m in [ratio, hi, lo, capped]) {
    m.dispose();
  }
  if (photo != null) _holdPhotoGain(gain, photo);
  final smooth = cv.gaussianBlur(gain, (0, 0), 3);
  gain.dispose();
  final g3 = cv.merge(cv.VecMat.fromList([smooth, smooth, smooth]));
  smooth.dispose();
  final f = dn.convertTo(cv.MatType.CV_32FC3);
  final lit = cv.multiply(f, g3);
  f.dispose();
  g3.dispose();
  final out = lit.convertTo(cv.MatType.CV_8UC3);
  lit.dispose();
  return out;
});

/// "B&W print": pure black text on white, for photocopies. Round 9: the
/// finished Grayscale page thresholded (paper already white, shadow rims
/// gone): ink is clearly darker than its neighbourhood (adaptive, C = 18)
/// AND darker than 200.
cv.Mat bwPrintFilter(cv.Mat bgr) {
  final dn = denoise(bgr);
  final out = bwPrintFrom(dn);
  dn.dispose();
  return out;
}

/// [bwPrintFilter] from an already cleaned page.
cv.Mat bwPrintFrom(cv.Mat dn, {String? cacheKey}) {
  final g3 = grayscaleFrom(dn, cacheKey: cacheKey);
  final gray = cv.cvtColor(g3, cv.COLOR_BGR2GRAY);
  g3.dispose();
  final block = math.max(15, (math.min(gray.rows, gray.cols) ~/ 40) | 1);
  final loc = cv.adaptiveThreshold(gray, 255, cv.ADAPTIVE_THRESH_GAUSSIAN_C, cv.THRESH_BINARY, block, 18);
  final (_, light) = cv.threshold(gray, 199, 255, cv.THRESH_BINARY);
  final bw = cv.bitwiseOR(loc, light);
  final med = cv.medianBlur(bw, 3);
  final out = cv.cvtColor(med, cv.COLOR_GRAY2BGR);
  for (final x in [gray, loc, light, bw, med]) {
    x.dispose();
  }
  return out;
}

/// "Grayscale": Auto without colour (same white paper, no shadows).
cv.Mat grayscaleFilter(cv.Mat bgr) => autoFilter(bgr, chroma: 0).._toGray();

/// [grayscaleFilter] from an already cleaned page.
cv.Mat grayscaleFrom(cv.Mat dn, {String? cacheKey}) => autoFrom(dn, chroma: 0, cacheKey: cacheKey).._toGray();

extension on cv.Mat {
  /// In place: BGR → gray → BGR.
  void _toGray() {
    final g = cv.cvtColor(this, cv.COLOR_BGR2GRAY);
    cv.cvtColor(g, cv.COLOR_GRAY2BGR, dst: this);
    g.dispose();
  }
}

/// "Colour boost": Auto with stronger colours (stamps, highlighter).
cv.Mat colorBoostFilter(cv.Mat bgr) {
  if (!DebugSwitches.textClean) return autoFilter(bgr, chroma: 1.35, protect: true);
  final dn = denoise(bgr);
  final out = colorBoostFrom(dn);
  dn.dispose();
  return out;
}

/// [colorBoostFilter] from an already cleaned page. v1.5 Build 2.4.12: the
/// text clean, like Auto ([autoV3From]), with 1.35x the colour (was the R2
/// Auto with chroma 1.35: about 3x Auto's time, 4.5 s a page on the
/// owner's phone, and its grey specks and bold text); colour pages and
/// pictures keep their paths (gentle colour; the R2 Colour boost).
cv.Mat colorBoostFrom(cv.Mat dn, {String? cacheKey}) =>
    autoV3From(dn, cacheKey: cacheKey, look: TextCleanLook.colorBoost, oldChroma: 1.35);

// ---------------------------------------------------------------------------
// v1.4 B23-2: "FD Magic" (a separate filter; Auto stays the v1.0.3+11 Auto)
// ---------------------------------------------------------------------------

/// Reference `fd_magic_filter.py` (29 Dec 2026), line for line: 3×3
/// median, divide by the paper (max filter + blur on a 1/4 copy), white
/// point from the paper grain, black point from the ink, half the colour,
/// straight ramp, light-grey specks painted white. No sharpening.
cv.Mat fdMagicFilter(cv.Mat bgr) {
  final dn = cv.medianBlur(bgr, 3);
  final out = fdMagicFrom(dn);
  dn.dispose();
  return out;
}

/// [fdMagicFilter] without its median (a cleaned page is denoised already).
///
/// [cacheKey]: as for Auto, so the paper background is shared between
/// filters (v1.5 Build 2.4.14: FD Magic measured it again on every switch,
/// 0.5-1.2 s on the owner's phone).
cv.Mat fdMagicFrom(cv.Mat page, {String? cacheKey}) => _part('fd_magic', () {
  final sw = Stopwatch()..start();
  // v1.5 P2-8: the text-aware clean (FD Magic look); the 29 Dec reference
  // behind the `text_clean_enabled` switch.
  if (DebugSwitches.textClean) {
    final report = TextCleanReport();
    cv.Mat? out;
    if (textCleanApplies(page, report: report)) {
      final flat = shadowFreePage(page, cacheKey: cacheKey);
      out = textClean(flat, look: TextCleanLook.fdMagic, report: report);
      flat.dispose();
    }
    _logTextClean('fd_magic', report, sw.elapsedMilliseconds);
    // Not plain paper (a photo, a card on stone): the 29 Dec FD Magic.
    if (out != null) return out;
  }
  final out = _fdMagic(page);
  PerfLog.tagged('ENH', {'filter': 'fd_magic', 'ms': sw.elapsedMilliseconds}, isolate: 'worker');
  return out;
});

/// The share of ink colour FD Magic keeps.
const double kFdMagicKeepColour = 0.5;

cv.Mat _fdMagic(cv.Mat dn) {
  final h = dn.rows;
  final w = dn.cols;
  final f = dn.convertTo(cv.MatType.CV_32FC3);
  // 2) Paper background on a 1/4 copy.
  final small = cv.resize(f, ((w * 0.25).round(), (h * 0.25).round()), interpolation: cv.INTER_AREA);
  final k = math.max(3, (math.min(small.rows, small.cols) * 0.02).toInt() | 1);
  final kern = cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k));
  final dil = _dilate(small, kern);
  kern.dispose();
  small.dispose();
  final blur = cv.gaussianBlur(dil, (0, 0), k * 1.5);
  dil.dispose();
  final bg0 = cv.resize(blur, (w, h), interpolation: cv.INTER_LINEAR);
  blur.dispose();
  final ones = cv.Mat.fromScalar(h, w, cv.MatType.CV_32FC3, cv.Scalar.all(1));
  final bg = cv.max(bg0, ones);
  bg0.dispose();
  ones.dispose();
  final r = cv.divide(f, bg);
  f.dispose();
  bg.dispose();
  // g = mean of the three ratios.
  final ch = cv.split(r);
  final s01 = cv.add(ch[0], ch[1]);
  final s012 = cv.add(s01, ch[2]);
  s01.dispose();
  for (final c in ch) {
    c.dispose();
  }
  final g = s012.convertTo(cv.MatType.CV_32FC1, alpha: 1 / 3);
  s012.dispose();
  // 3) Paper grain on every 4th pixel of every 4th row.
  final gv = _floats(g);
  final hh = (h + 3) ~/ 4;
  final ww = (w + 3) ~/ 4;
  final sub = Float32List(hh * ww);
  for (var y = 0; y < hh; y++) {
    for (var x = 0; x < ww; x++) {
      sub[y * ww + x] = gv[(y * 4) * w + x * 4];
    }
  }
  final paper = <double>[for (final v in sub) if (v > 0.85) v];
  var sigma = 0.02;
  if (paper.length > 1000) {
    final med = _medianOf(paper);
    sigma = 1.4826 * _medianOf([for (final v in paper) (v - med).abs()]);
  }
  final white = (1.0 - 4.0 * sigma).clamp(0.78, 0.92);
  // Ink: the page centre only (rings and shadows at the edges aren't ink).
  final inks = <double>[];
  for (var y = (hh * 0.06).toInt(); y < (hh * 0.94).toInt(); y++) {
    for (var x = (ww * 0.06).toInt(); x < (ww * 0.94).toInt(); x++) {
      final v = sub[y * ww + x];
      if (v < white - 0.15) inks.add(v);
    }
  }
  final ink = inks.length > 300 ? _medianOf(inks) : white - 0.32;
  final black = (ink + 0.05).clamp(white - 0.32, white - 0.18);
  // 4) Half the colour, straight ramp black..white (the −0.4999 makes the
  // rounding a truncation, as numpy's astype).
  final g3 = cv.merge(cv.VecMat.fromList([g, g, g]));
  g.dispose();
  final mixed = cv.addWeighted(r, kFdMagicKeepColour, g3, 1 - kFdMagicKeepColour, 0);
  r.dispose();
  g3.dispose();
  final scale = 255.0 / (white - black);
  final out = mixed.convertTo(cv.MatType.CV_8UC3, alpha: scale, beta: -black * scale - 0.4999);
  mixed.dispose();
  // 5) Specks.
  final removed = _fdMagicSpecks(out);
  PerfLog.tagged('ENH', {'fd_magic_sigma': sigma.toStringAsFixed(4), 'white': white.toStringAsFixed(3), 'black': black.toStringAsFixed(3), 'specks_removed': removed}, isolate: 'worker');
  return out;
}

/// Reference speck step: blobs darker than 235, at most 0.0015 % of the
/// page (at least 4 px) and never darker than 150 go white, in place.
int _fdMagicSpecks(cv.Mat bgr) {
  final h = bgr.rows;
  final w = bgr.cols;
  final n = h * w;
  final gray = cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
  final mask = cv.threshold(gray, 234, 255, cv.THRESH_BINARY_INV).$2;
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final count = cv.connectedComponentsWithStats(mask, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
  centroids.dispose();
  mask.dispose();
  var removed = 0;
  if (count > 1 && bgr.isContinuous) {
    final maxArea = math.max(4, (n * 1.5e-5).toInt());
    final st = _statsOf(stats, count);
    final small = List<bool>.generate(count, (c) => c > 0 && st[c * 5 + 4] <= maxArea);
    if (small.contains(true)) {
      final gp = gray.data;
      final lab = labels.data.buffer.asInt32List(labels.data.offsetInBytes, n);
      final mins = Uint8List(count)..fillRange(0, count, 255);
      for (var i = 0; i < n; i++) {
        final c = lab[i];
        if (small[c] && gp[i] < mins[c]) mins[c] = gp[i];
      }
      final kill = List<bool>.generate(count, (c) => small[c] && mins[c] >= 150);
      for (final x in kill) {
        if (x) removed++;
      }
      if (removed > 0) {
        final px = bgr.data;
        for (var i = 0; i < n; i++) {
          if (kill[lab[i]]) {
            px[i * 3] = 255;
            px[i * 3 + 1] = 255;
            px[i * 3 + 2] = 255;
          }
        }
      }
    }
  }
  labels.dispose();
  stats.dispose();
  gray.dispose();
  return removed;
}

/// numpy's median: the middle value, or the mean of the two middle ones.
double _medianOf(List<double> v) {
  final a = Float64List.fromList(v)..sort();
  final m = a.length ~/ 2;
  return a.length.isOdd ? a[m] : (a[m - 1] + a[m]) / 2;
}

// ---------------------------------------------------------------------------
// v1.5 (owner's fix list of 30 Dec, P2-6/7): Auto on text pages = the
// text-aware clean ([textClean]); colour-covered pages keep the gentle path.
// ---------------------------------------------------------------------------

/// Auto from a cleaned page: a page mostly covered by colour (a cover, a
/// card, a photo) keeps the gentle colour path; any other page is cleaned
/// with background and text apart ([textClean]): white paper, no grey
/// specks, letters as thick as on paper. With the `text_clean_enabled`
/// switch off, the R2 Auto ([autoFrom]).
///
/// [look] and [oldChroma] (the R2 Auto's colour, for the switch-off and
/// not-paper paths): Colour boost is this with more colour
/// ([colorBoostFrom]).
cv.Mat autoV3From(cv.Mat dn, {String? cacheKey, TextCleanLook look = TextCleanLook.auto, double oldChroma = 1.10}) {
  if (!DebugSwitches.textClean) return autoFrom(dn, chroma: oldChroma, cacheKey: cacheKey, protect: true);
  final (share, areas) = colourShareAreas(dn);
  if (share >= kCpGentle || darkColouredSurface(dn)) {
    areas.dispose();
    PerfLog.tagged('PAGE', {'colour_areas': share.toStringAsFixed(2), 'path': 'gentle'}, isolate: 'worker');
    return gentleColour(dn);
  }
  final out = _part('text_clean', () {
    final sw = Stopwatch()..start();
    final report = TextCleanReport();
    // Pictures (not plain paper) are known before the shadow step. A page
    // with much colour and paper only here and there (a printed box:
    // owner's phone, 31 Dec, the same box went one way or the other on a
    // paper score of 0.70 vs 0.71, and the text clean turned its artwork
    // into a grey-blue poster) is a picture too.
    final paper = textCleanApplies(dn, report: report);
    final colourPicture = share >= kTextCleanMaxColour && report.paperShare < kTextCleanColourPaper;
    if (colourPicture) report.skipped = true;
    if (!paper || colourPicture) {
      areas.dispose();
      _logTextClean(look == TextCleanLook.colorBoost ? 'color_boost' : 'auto', report, sw.elapsedMilliseconds, colourAreas: share);
      return null;
    }
    final flat = shadowFreePage(dn, cacheKey: cacheKey, areas: areas);
    areas.dispose();
    final out = textClean(flat, look: look, report: report);
    flat.dispose();
    _logTextClean(look == TextCleanLook.colorBoost ? 'color_boost' : 'auto', report, sw.elapsedMilliseconds, colourAreas: share);
    return out;
  });
  // Not plain paper (a photo of a card on stone, a product box): the R2
  // Auto, which keeps pictures as pictures.
  return out ?? autoFrom(dn, chroma: oldChroma, cacheKey: cacheKey, protect: true, knownShare: share);
}

/// v1.5 (owner's phone, 30 Dec): the page with its shadows taken out by the
/// R2 Auto's own step ([_flatten], colour areas protected): each dark area
/// is judged by its outline (a soft-edged shadow is divided out, a crisp
/// object kept) and the bands along hard shadow edges are repaired. The
/// text clean's own background is a blurred max filter, which left an
/// olive smear along the edge of a phone's or a hand's shadow. 8-bit BGR,
/// a new Mat; [cacheKey] shares the paper background with Colour boost and
/// Grayscale.
///
/// Pictures under [kShadowStepMinEdge] (Enhance's 240 px filter thumbnails)
/// come back as a copy: the step works at 500 px, so a thumbnail cost more
/// than a page (0.5–1.7 s each on the owner's Huawei), and a shadow edge
/// hardly shows at that size.
///
/// [areas]: the page's colour areas when already found ([colourShareAreas],
/// 500 px; not taken over), so they are not looked for again (~10 % of
/// Auto's time).
cv.Mat shadowFreePage(cv.Mat dn, {String? cacheKey, cv.Mat? areas}) => _part('shadow_free', () {
  if (math.max(dn.cols, dn.rows) < kShadowStepMinEdge) return dn.clone();
  final f = _flatten(dn, cacheKey: cacheKey, protect: true, areas: areas);
  f.colourAreas?.dispose();
  final out = f.flat.convertTo(cv.MatType.CV_8UC3, beta: _trunc);
  f.flat.dispose();
  return out;
});

/// See [shadowFreePage].
const int kShadowStepMinEdge = 600;

/// The card photo around a face box ([x0, y0, x1, y1] fractions): widened
/// 0.6 face-widths each side, 0.8 face-heights up (hair) and 1.3 down
/// (shoulders), in pixels of a [w] × [h] page.
cv.Rect? _photoArea(List<double> f, int w, int h) {
  final fw = (f[2] - f[0]) * w;
  final fh = (f[3] - f[1]) * h;
  if (fw < 4 || fh < 4) return null;
  final x0 = (f[0] * w - 0.6 * fw).clamp(0, w - 1).floor();
  final x1 = (f[2] * w + 0.6 * fw).clamp(1, w).ceil();
  final y0 = (f[1] * h - 0.8 * fh).clamp(0, h - 1).floor();
  final y1 = (f[3] * h + 1.3 * fh).clamp(1, h).ceil();
  if (x1 - x0 < 4 || y1 - y0 < 4) return null;
  return cv.Rect(x0, y0, x1 - x0, y1 - y0);
}

/// [gain] (1-channel float, in place) inside [r] filled in smoothly from
/// the gain around it (inpainted on a 1/4 copy) and blended in over a soft
/// edge: the photo gets the light of the card around it, never a
/// brightening of its own dark areas, and no patch shows.
void _holdPhotoGain(cv.Mat gain, cv.Rect r) {
  final w = gain.cols;
  final h = gain.rows;
  final sw = math.max(8, (w / 4).round());
  final sh = math.max(8, (h / 4).round());
  final small = cv.resize(gain, (sw, sh), interpolation: cv.INTER_AREA);
  final g8 = small.convertTo(cv.MatType.CV_8UC1, alpha: 60);
  small.dispose();
  final mask = cv.Mat.zeros(sh, sw, cv.MatType.CV_8UC1);
  final rx = (r.x * sw / w).floor();
  final ry = (r.y * sh / h).floor();
  final rw = math.max(1, (r.width * sw / w).ceil());
  final rh = math.max(1, (r.height * sh / h).ceil());
  cv.rectangle(mask, cv.Rect(rx, ry, math.min(rw, sw - rx), math.min(rh, sh - ry)), cv.Scalar.all(255), thickness: -1);
  final filled8 = cv.inpaint(g8, mask, math.max(3, (math.min(rw, rh) * 0.25).round()).toDouble(), cv.INPAINT_TELEA);
  g8.dispose();
  final filledS = filled8.convertTo(cv.MatType.CV_32FC1, alpha: 1 / 60);
  filled8.dispose();
  final filled = cv.resize(filledS, (w, h), interpolation: cv.INTER_LINEAR);
  filledS.dispose();
  final maskF = cv.resize(mask, (w, h), interpolation: cv.INTER_LINEAR).convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
  mask.dispose();
  final soft = cv.gaussianBlur(maskF, (0, 0), math.max(2.0, math.min(r.width, r.height) * 0.08));
  maskF.dispose();
  final gv = gain.data.buffer.asFloat32List(gain.data.offsetInBytes, w * h);
  final fv = filled.data.buffer.asFloat32List(filled.data.offsetInBytes, w * h);
  final mv = soft.data.buffer.asFloat32List(soft.data.offsetInBytes, w * h);
  for (var i = 0; i < w * h; i++) {
    final m = mv[i];
    if (m > 0.002) gv[i] = m * fv[i] + (1 - m) * gv[i];
  }
  filled.dispose();
  soft.dispose();
}

void _logTextClean(String filter, TextCleanReport r, int ms, {double? colourAreas}) => PerfLog.tagged(
  'ENH',
  {
    'filter': filter,
    'engine': r.skipped ? 'old (not plain paper)' : 'text_clean',
    'paper': r.paper.toStringAsFixed(3),
    'paper_share': r.paperShare.toStringAsFixed(2),
    'gate_grain': r.gateGrain?.toStringAsFixed(4) ?? '-',
    'grain': r.sigma.toStringAsFixed(4),
    'text_blur': r.blur.toStringAsFixed(2),
    if (r.stages.isNotEmpty) 'stages': r.stages.entries.map((e) => '${e.key}:${e.value}').join(','),
    'ink': r.ink.toStringAsFixed(3),
    'strokes': r.strokes,
    if (colourAreas != null) 'colour_areas': colourAreas.toStringAsFixed(2),
    'ms': ms,
  },
  isolate: 'worker',
);

/// Filters whose Enhance result is cached between renders (the Auto look).
bool usesAutoBase(FilterType f) => f == FilterType.auto;

cv.Mat applyFilter(cv.Mat bgr, FilterType filter, {List<double>? photoBox}) => switch (filter) {
  FilterType.original => bgr.clone(),
  FilterType.auto => _autoV3Filter(bgr),
  FilterType.idColor => idColorFilter(bgr, photoBox: photoBox),
  FilterType.colorBoost => colorBoostFilter(bgr),
  FilterType.grayscale => grayscaleFilter(bgr),
  FilterType.bwPrint => bwPrintFilter(bgr),
  FilterType.fdMagic => fdMagicFilter(bgr),
};

/// [autoV3From] after the denoise.
cv.Mat _autoV3Filter(cv.Mat bgr) {
  final dn = denoise(bgr);
  final out = autoV3From(dn);
  dn.dispose();
  return out;
}

// ---------------------------------------------------------------------------
// Cleaned base (round 6, P0-2): each page is cleaned (denoised) once, at
// export size, and every filter, preview and export starts from that.
// ---------------------------------------------------------------------------

/// The page's noise removed: the document strength (3–6), or the ID colour
/// one (2–3) for cards, whose fine print strong cleaning smears. Round 11c:
/// the bilateral [denoise] is cheap, so [quick] (low-RAM phones) no longer
/// takes a different clean-up.
cv.Mat cleanPage(cv.Mat warped, {bool card = false, bool quick = false}) {
  return card
      ? denoise(warped, minH: cardDenoiseMin, maxH: cardDenoiseMax)
      : denoise(warped);
}

/// [filter] on a cleaned page: the filter's own steps without its
/// denoise. `original` isn't a cleaned look (it's the raw page): callers
/// render it from the original instead; here it is just a copy.
cv.Mat applyFilterFromClean(cv.Mat clean, FilterType filter, {String? cacheKey, List<double>? photoBox}) => switch (filter) {
  FilterType.original => clean.clone(),
  FilterType.auto => autoV3From(clean, cacheKey: cacheKey),
  FilterType.idColor => idColorFrom(clean, photoBox: photoBox, cacheKey: cacheKey),
  FilterType.colorBoost => colorBoostFrom(clean, cacheKey: cacheKey),
  FilterType.grayscale => grayscaleFrom(clean, cacheKey: cacheKey),
  FilterType.bwPrint => bwPrintFrom(clean, cacheKey: cacheKey),
  // B23-2: the cleaned page is denoised already: no median.
  FilterType.fdMagic => fdMagicFrom(clean, cacheKey: cacheKey),
};

/// Round 11l, P0-45: what [filter] roughly does to a page, for Enhance's
/// 240 px filter thumbnails: the paper evened out by a blurred copy, then
/// more colour, grey, or black and white. A few milliseconds, where the
/// real filters (made for whole pages) took seconds even at 240 px on the
/// test phone; the page itself always gets the real filter.
cv.Mat filterSketch(cv.Mat bgr, FilterType filter) {
  if (filter == FilterType.original) return bgr.clone();
  // B23-2: FD Magic is cheap at 240 px: its thumbnail is the real thing
  // (v1.5: the current FD Magic, text clean or the 29 Dec one).
  if (filter == FilterType.fdMagic) return fdMagicFrom(bgr);
  // Paper to white: divide by the page's own blurred light.
  final light = cv.gaussianBlur(bgr, (0, 0), math.max(bgr.cols, bgr.rows) / 12);
  final f = bgr.convertTo(cv.MatType.CV_32FC3);
  final l = light.convertTo(cv.MatType.CV_32FC3, beta: 1);
  final ratio = cv.divide(f, l);
  final even = ratio.convertTo(cv.MatType.CV_8UC3, alpha: 245);
  for (final m in [light, f, l, ratio]) {
    m.dispose();
  }
  switch (filter) {
    case FilterType.auto || FilterType.idColor || FilterType.fdMagic:
      return even;
    case FilterType.colorBoost:
      final hsv = cv.cvtColor(even, cv.COLOR_BGR2HSV);
      final ch = cv.split(hsv);
      final s = ch[1].convertTo(cv.MatType.CV_8UC1, alpha: 1.5);
      final merged = cv.merge(cv.VecMat.fromList([ch[0], s, ch[2]]));
      final out = cv.cvtColor(merged, cv.COLOR_HSV2BGR);
      for (final m in [even, hsv, ...ch, s, merged]) {
        m.dispose();
      }
      return out;
    case FilterType.grayscale:
      final g = cv.cvtColor(even, cv.COLOR_BGR2GRAY);
      final out = cv.cvtColor(g, cv.COLOR_GRAY2BGR);
      even.dispose();
      g.dispose();
      return out;
    case FilterType.bwPrint:
      final g = cv.cvtColor(even, cv.COLOR_BGR2GRAY);
      final (_, bw) = cv.threshold(g, 0, 255, cv.THRESH_BINARY | cv.THRESH_OTSU);
      final out = cv.cvtColor(bw, cv.COLOR_GRAY2BGR);
      for (final m in [even, g, bw]) {
        m.dispose();
      }
      return out;
    case FilterType.original:
      return even;
  }
}

/// Applies the brightness / contrast sliders as `a·x + b`, clamped to 0..255.
/// Same mapping as the live preview matrix.
cv.Mat brightnessContrast(cv.Mat bgr, PageEdits edits) {
  if (!edits.hasSliders) return bgr.clone();
  final t = edits.sliderTransform;
  return bgr.convertTo(cv.MatType.CV_8UC3, alpha: t.alpha, beta: t.beta);
}

/// Dedicated image for text recognition (never the user's filter).
cv.Mat ocrImage(cv.Mat warpedBgr) {
  final gray = cv.cvtColor(warpedBgr, cv.COLOR_BGR2GRAY);
  final smooth = cv.bilateralFilter(gray, 5, 30, 30);
  final clahe = cv.createCLAHE(clipLimit: 1.8, tileGridSize: (8, 8));
  final out = clahe.apply(smooth);
  gray.dispose();
  smooth.dispose();
  clahe.dispose();
  return out;
}

// ---------------------------------------------------------------------------
// Capture checks
// ---------------------------------------------------------------------------

/// Sharpness of a card (P0-2): warp [quad] out of [img] to the real card
/// shape, scale to 1000 px wide, Laplacian variance.
double cardSharpnessOf(cv.Mat img, Quad quad, double aspect) {
  final card = warpToQuad(img, quad, aspect: aspect);
  final landscape = card.cols >= card.rows
      ? card
      : cv.rotate(card, cv.ROTATE_90_CLOCKWISE);
  final w1000 = cv.resize(landscape, (
    1000,
    (1000 * landscape.rows / landscape.cols).round(),
  ), interpolation: cv.INTER_AREA);
  final gray = cv.cvtColor(w1000, cv.COLOR_BGR2GRAY);
  final lap = cv.laplacian(gray, cv.MatType.CV_64F);
  final (mean, std) = cv.meanStdDev(lap);
  final v = std.val1 * std.val1;
  for (final m in [w1000, gray, lap]) {
    m.dispose();
  }
  mean.dispose();
  std.dispose();
  if (!identical(landscape, card)) landscape.dispose();
  card.dispose();
  return v;
}

/// Variance of the Laplacian on a 1000 px copy (reference `sharpness()`), and
/// the mean brightness of that copy. Low sharpness = blurry; low brightness =
/// dark. Thresholds live in `CaptureChecks`.
///
/// v1.4 B11-3: a camera page's sharpness is measured on the cropped page
/// ([pageSharpness]), so a soft table around it doesn't count.
({double sharpness, double brightness}) captureStats(cv.Mat bgr) {
  final s = 1000.0 / math.max(bgr.rows, bgr.cols);
  final small = cv.resize(bgr, (
    (bgr.cols * s).toInt(),
    (bgr.rows * s).toInt(),
  ));
  final gray = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  final lap = cv.laplacian(gray, cv.MatType.CV_64F);
  final (mean, std) = cv.meanStdDev(lap);
  final variance = std.val1 * std.val1;
  final brightness = cv.mean(gray).val1;
  for (final x in [small, gray, lap]) {
    x.dispose();
  }
  mean.dispose();
  std.dispose();
  return (sharpness: variance, brightness: brightness);
}

/// v1.4 B11-3: variance of the Laplacian of the cropped [page], on a copy
/// at most 1000 px long (never enlarged: enlarging softens it).
double pageSharpness(cv.Mat page) {
  final s = math.min(1.0, 1000.0 / math.max(page.rows, page.cols));
  final small = s < 1 ? cv.resize(page, ((page.cols * s).round(), (page.rows * s).round()), interpolation: cv.INTER_AREA) : page;
  final gray = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  final lap = cv.laplacian(gray, cv.MatType.CV_64F);
  final (mean, std) = cv.meanStdDev(lap);
  final variance = std.val1 * std.val1;
  gray.dispose();
  lap.dispose();
  mean.dispose();
  std.dispose();
  if (!identical(small, page)) small.dispose();
  return variance;
}

// ---------------------------------------------------------------------------
// Full renders
// ---------------------------------------------------------------------------

/// Applies [edits] to the upright original at [path]. Crop first, then
/// filter, so the table never feeds the filter statistics. Never enlarges.
///
/// [previewDecode] (placeholders only) decodes at a reduced size when the
/// crop allows it; see [readUprightForCrop]. [timer] gets a lap per step.
cv.Mat renderEdits(String path, PageEdits edits, {int? maxLongEdge, bool previewDecode = false, StepTimer? timer}) {
  final img = previewDecode && maxLongEdge != null
      ? readUprightForCrop(path, edits.crop, maxLongEdge)
      : readUpright(path);
  timer?.lap('decode ${img.cols}×${img.rows}');
  // A passport photo never needs more than [photoFinishLongEdge]: crop
  // straight to it rather than at the camera's full resolution.
  final cap = edits.photoWidthMm == null ? maxLongEdge : math.min(maxLongEdge ?? photoFinishLongEdge, photoFinishLongEdge);
  // The crop-only placeholder (previewDecode) uses the plain warp.
  final cropped0 = cropAndRotate(img, edits, maxLongEdge: cap, curved: !previewDecode);
  disposeUnless(img, cropped0);
  timer?.lap('crop to ${cropped0.cols}×${cropped0.rows}');
  // Update 2, U2-21: never on the crop-only placeholder.
  final cropped = previewDecode ? cropped0 : penMarksPass(cropped0, edits);
  if (!identical(cropped, cropped0)) cropped0.dispose();
  final filtered = applyFilter(cropped, edits.filter, photoBox: edits.currentPhotoBox);
  cropped.dispose();
  timer?.lap('filter ${edits.filter.name}');
  return finishEdits(filtered, edits, timer: timer);
}

/// Round 12: |a − 128| + |b − 128| above this (8-bit Lab) is a coloured
/// off-page strip.
const double kBorderChroma = 24;

/// Reference `clean_page_border` (round 8, P0-7): table left in the crop of
/// a curled or wavy page prints as dark lines along its sides. Dark areas
/// (< 80 % of the paper) that touch the image edge and stay within [band]
/// of it are painted with the paper colour; dark areas reaching deeper (a
/// black header bar, a photo printed to the edge) are page content and
/// stay. Returns a new Mat.
cv.Mat cleanPageBorder(cv.Mat bgr, {double band = 0.05}) {
  final h = bgr.rows;
  final w = bgr.cols;
  final gray = cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
  try {
    final p = _pct8(_sub8(gray), 90); // paper brightness
    final b = math.max(2, _roundHalfEven(band * math.min(h, w)));
    // Round 11c: only the 4 edge strips, 2 bands wide. A dark area's depth
    // is its deepest pixel's distance from the nearest image edge, measured
    // in its strip (our change to the reference, which reads it from the
    // area's box: a thin frame of table all around the page then reads as a
    // full strip deep and stays).
    final b2 = math.min(2 * b, math.min(h ~/ 2, w ~/ 2));
    final mask = Uint8List(h * w);
    var any = false;
    // Round 12: off-page strips are not always dark (a flowered bedsheet, a
    // coloured table): strongly coloured counts too, |a − 128| + |b − 128|
    // > 24 on 8-bit Lab. The depth rule is unchanged.
    final lab8 = cv.cvtColor(bgr, cv.COLOR_BGR2Lab);
    final labCh = cv.split(lab8);
    lab8.dispose();
    final mid = cv.Mat.fromScalar(h, w, cv.MatType.CV_8UC1, cv.Scalar.all(128));
    final da = cv.absDiff(labCh[1], mid);
    final db = cv.absDiff(labCh[2], mid);
    labCh.dispose();
    mid.dispose();
    final sumAb = cv.add(da, db); // saturates at 255, far above the limit
    da.dispose();
    db.dispose();
    final (_, coloured) = cv.threshold(sumAb, kBorderChroma, 1, cv.THRESH_BINARY);
    sumAb.dispose();
    final strips = [
      cv.Rect(0, 0, w, b2),
      cv.Rect(0, h - b2, w, b2),
      cv.Rect(0, 0, b2, h),
      cv.Rect(w - b2, 0, b2, h),
    ];
    for (final r in strips) {
      if (r.width <= 0 || r.height <= 0) continue;
      final g = gray.region(r);
      final darkOnly = _below(g, 0.80 * p);
      g.dispose();
      final c = coloured.region(r);
      final dark = cv.bitwiseOR(darkOnly, c);
      c.dispose();
      darkOnly.dispose();
      final labels = cv.Mat.empty();
      final stats = cv.Mat.empty();
      final centroids = cv.Mat.empty();
      final n = cv.connectedComponentsWithStats(dark, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
      dark.dispose();
      stats.dispose();
      centroids.dispose();
      try {
        if (n <= 1) continue;
        final (sh, sw) = (r.height, r.width);
        final lab = labels.data.buffer.asInt32List(labels.data.offsetInBytes, sh * sw);
        final maxd = Int32List(n);
        final touch = List<bool>.filled(n, false);
        for (var y = 0; y < sh; y++) {
          final gy = r.y + y;
          final dy = math.min(gy, h - 1 - gy);
          final lrow = y * sw;
          for (var x = 0; x < sw; x++) {
            final l = lab[lrow + x];
            if (l == 0) continue;
            final gx = r.x + x;
            final d = math.min(math.min(gx, w - 1 - gx), dy);
            if (d > maxd[l]) maxd[l] = d;
            if (d == 0) touch[l] = true;
          }
        }
        final keep = [for (var i = 0; i < n; i++) i != 0 && touch[i] && maxd[i] < b];
        if (!keep.contains(true)) continue;
        any = true;
        for (var y = 0; y < sh; y++) {
          final row = (r.y + y) * w + r.x;
          final lrow = y * sw;
          for (var x = 0; x < sw; x++) {
            if (keep[lab[lrow + x]]) mask[row + x] = 255;
          }
        }
      } finally {
        labels.dispose();
      }
    }
    coloured.dispose();
    if (!any) return bgr.clone();
    // Include the soft rim.
    final m = cv.Mat.fromList(h, w, cv.MatType.CV_8UC1, mask);
    final k = cv.getStructuringElement(cv.MORPH_ELLIPSE, (5, 5));
    final grown = _dilate(m, k);
    m.dispose();
    k.dispose();
    // Paper colour: the per-channel median of the bright pixels, on every
    // 4th row and column.
    final hist = List.generate(3, (_) => Int32List(256));
    final src = bgr.isContinuous ? bgr : bgr.clone();
    final px = src.data;
    final gd = gray.data;
    final paperLim = 0.92 * p;
    var count = 0;
    for (var y = 0; y < h; y += 4) {
      for (var x = 0; x < w; x += 4) {
        final i = y * w + x;
        if (gd[i] >= paperLim) {
          hist[0][px[i * 3]]++;
          hist[1][px[i * 3 + 1]]++;
          hist[2][px[i * 3 + 2]]++;
          count++;
        }
      }
    }
    if (!identical(src, bgr)) src.dispose();
    int median(Int32List hst) {
      int at(int k) {
        var acc = 0;
        for (var v = 0; v < 256; v++) {
          acc += hst[v];
          if (acc > k) return v;
        }
        return 255;
      }

      // numpy's median, then astype(uint8) (truncates).
      return count.isOdd ? at(count ~/ 2) : (at(count ~/ 2 - 1) + at(count ~/ 2)) ~/ 2;
    }

    final colour = count == 0
        ? cv.Scalar.all(255)
        : cv.Scalar(median(hist[0]).toDouble(), median(hist[1]).toDouble(), median(hist[2]).toDouble());
    final out = bgr.clone();
    out.setTo(colour, mask: grown);
    grown.dispose();
    return out;
  } finally {
    gray.dispose();
  }
}

/// [cleanPageBorder] where it belongs: Document pages after a filter. Not
/// ID / passport cards, passport photos, or the raw Original. Takes
/// ownership of [filtered].
cv.Mat withCleanBorder(cv.Mat filtered, PageEdits edits) {
  if (edits.outputAspect != null || edits.photoWidthMm != null || edits.filter == FilterType.original) {
    return filtered;
  }
  final out = cleanPageBorder(filtered);
  filtered.dispose();
  return out;
}

/// What comes after the filter: the page border clean-up (round 8), the
/// sliders, a passport photo's finish and signatures. Takes ownership of
/// [filtered].
cv.Mat finishEdits(cv.Mat filtered, PageEdits edits, {StepTimer? timer}) {
  final bordered = _withoutFingers(withCleanBorder(filtered, edits), edits);
  final adjusted = brightnessContrast(bordered, edits);
  bordered.dispose();
  final backed = _withPhotoFinish(adjusted, edits);
  disposeUnless(adjusted, backed);
  final out = withOverlays(backed, edits.overlays);
  disposeUnless(backed, out);
  timer?.lap('sliders/overlays');
  return out;
}

/// Round 6, P0-2: the page cropped, turned and cleaned once at [longEdge]
/// (export size). Every filter, the Enhance preview and the export start
/// from it, so the expensive clean-up never runs twice for a page.
cv.Mat renderCleanBase(
  String originalPath,
  PageEdits edits, {
  required int longEdge,
  bool card = false,
  bool quick = false,
  StepTimer? timer,
}) {
  final sw = Stopwatch()..start();
  final img = readUprightForCrop(originalPath, edits.crop, longEdge);
  timer?.lap('decode ${img.cols}×${img.rows}');
  // Round 11n, P0-50: an outdated job stops between steps.
  if (JobAbort.requested) {
    img.dispose();
    throw const JobAborted('decode');
  }
  final decoded = '${img.cols}x${img.rows}';
  final cropped = cropAndRotate(img, edits, maxLongEdge: longEdge);
  disposeUnless(img, cropped);
  timer?.lap('crop to ${cropped.cols}×${cropped.rows}');
  if (JobAbort.requested) {
    cropped.dispose();
    throw const JobAborted('warp');
  }
  // Round 11h, P0-36: how the photo was turned (its EXIF tag, the page's
  // quarter turns) and whether the corners were placed by hand, so a page
  // warped twice, or sideways, shows why.
  PerfLog.step(
    edits.isDocumentPage && DebugSwitches.bentPages ? 'warp_curved' : 'warp',
    sw.elapsedMilliseconds,
    input: '$decoded exif=${readJpegOrientation(originalPath)} turns=${edits.normalizedTurns}${edits.cornersFixed ? ' fixed' : ''}${edits.crop == null ? ' nocrop' : ''}',
    output: '${cropped.cols}x${cropped.rows}',
    isolate: 'worker',
  );
  sw.reset();
  final clean = cleanPage(cropped, card: card, quick: quick);
  cropped.dispose();
  timer?.lap('clean');
  if (JobAbort.requested) {
    clean.dispose();
    throw const JobAborted('denoise');
  }
  PerfLog.step('denoise', sw.elapsedMilliseconds, input: '${clean.cols}x${clean.rows}', isolate: 'worker');
  return clean;
}

/// A page from its cleaned base ([renderCleanBase]'s file): the filter and
/// what follows it, at most [maxLongEdge]. Not for `original` (the raw
/// page; render that from the original).
cv.Mat renderFromClean(
  String basePath,
  PageEdits edits, {
  int? maxLongEdge,
  StepTimer? timer,
}) {
  final base = cv.imread(basePath, flags: cv.IMREAD_COLOR);
  if (base.isEmpty) {
    base.dispose();
    throw StateError('Could not read $basePath');
  }
  final sized = maxLongEdge == null ? base : fitLongEdge(base, maxLongEdge);
  disposeUnless(base, sized);
  timer?.lap('load cleaned base ${sized.cols}×${sized.rows}');
  if (JobAbort.requested) {
    sized.dispose();
    throw const JobAborted('load');
  }
  final penned = penMarksPass(sized, edits);
  final filtered = applyFilterFromClean(penned, edits.filter, cacheKey: '$basePath@${penned.cols}${edits.penMarks ? '#pen' : ''}', photoBox: edits.currentPhotoBox);
  if (!identical(penned, sized)) penned.dispose();
  sized.dispose();
  timer?.lap('filter ${edits.filter.name}');
  if (JobAbort.requested) {
    filtered.dispose();
    throw const JobAborted('filter');
  }
  return finishEdits(filtered, edits, timer: timer);
}

/// An ID card / passport side from its cleaned base, at real size for
/// [dpi] (see [renderCard]).
cv.Mat cardFromClean(
  String basePath,
  PageEdits edits, {
  required double widthMm,
  required double heightMm,
  required int dpi,
  StepTimer? timer,
}) {
  final tw = (widthMm / 25.4 * dpi).round();
  final th = (heightMm / 25.4 * dpi).round();
  final full = renderFromClean(basePath, edits, maxLongEdge: 2 * math.max(tw, th), timer: timer);
  return _toCardSize(full, tw, th, timer);
}

/// Background colours (BGR) from [PhotoBackgrounds.argb] (round 10, P1-7:
/// white, off-white, light and sky blue, and the deep studio blue).
cv.Scalar? photoBackgroundColor(PhotoBackground b) {
  final c = PhotoBackgrounds.argb(b);
  if (c == null) return null;
  return cv.Scalar((c & 0xFF).toDouble(), ((c >> 8) & 0xFF).toDouble(), ((c >> 16) & 0xFF).toDouble());
}

/// Passport photo finish (round 11f, P0-31): Natural's white balance and
/// exposure (if on), then the background colour. The person mask (for the
/// whole upright photo) is cropped like the photo. Returns [page] itself
/// when there's nothing to do.
cv.Mat _withPhotoFinish(cv.Mat page, PageEdits edits) {
  final color = photoBackgroundColor(edits.photoBackground);
  final enhance = edits.photoEnhance;
  if (color == null && enhance == PhotoEnhance.off) return page;
  cv.Mat? cropped(String? path) {
    if (path == null) return null;
    final m = cv.imread(path, flags: cv.IMREAD_GRAYSCALE);
    if (m.isEmpty) {
      m.dispose();
      return null;
    }
    // The crop is in fractions of the upright photo, so it fits these too.
    final warped = cropAndRotate(m, edits);
    if (!identical(m, warped)) m.dispose();
    return warped;
  }

  final mask = cropped(edits.backgroundMaskPath);
  // A passport photo never needs more than this (35 × 45 mm at ~900 dpi;
  // the largest pixel size offered is 1200 × 1543), and the finish holds
  // several full-size float copies: a 48 MP crop would need gigabytes.
  final long = math.max(page.cols, page.rows);
  final capped = long <= photoFinishLongEdge
      ? page
      : cv.resize(
          page,
          ((page.cols * photoFinishLongEdge / long).round(), (page.rows * photoFinishLongEdge / long).round()),
          interpolation: cv.INTER_AREA,
        );
  try {
    final out = finishPhoto(capped, mask, color: color, enhance: enhance);
    if (!identical(capped, page) && !identical(out, capped)) capped.dispose();
    return out;
  } finally {
    mask?.dispose();
  }
}

/// Round 11, P1-11: the fingers the user removed, filled with paper on the
/// filtered page. Takes ownership of [page].
cv.Mat _withoutFingers(cv.Mat page, PageEdits edits) {
  final path = edits.fingerMaskPath;
  if (!edits.fingersRemoved || path == null || !edits.isDocumentPage) return page;
  final mask = cv.imread(path, flags: cv.IMREAD_GRAYSCALE);
  if (mask.isEmpty) {
    mask.dispose();
    return page;
  }
  final out = removeFingers(page, mask);
  mask.dispose();
  disposeUnless(page, out);
  return out;
}

/// The long edge a passport photo is finished (enhanced, background
/// changed) at, at most.
const photoFinishLongEdge = 1600;

/// [naturalLook] (Natural) then [replaceBackground] on [img] with [mask]
/// (8-bit, 255 = person, any size, or null). Returns [img] itself when
/// neither applies, and
/// keeps the photo's own background when the person couldn't be told
/// from it.
///
/// Round 11f, P0-31: only Original and Natural; nothing smooths the skin,
/// sharpens the eyes or lips, or retouches the face (passport offices
/// reject that).
cv.Mat finishPhoto(
  cv.Mat img,
  cv.Mat? mask, {
  cv.Scalar? color,
  PhotoEnhance enhance = PhotoEnhance.off,
}) {
  var out = img;
  if (enhance == PhotoEnhance.natural) {
    final sized = mask == null ? null : cv.resize(mask, (img.cols, img.rows), interpolation: cv.INTER_LINEAR);
    out = naturalLook(img, sized);
    sized?.dispose();
  }
  if (color != null && mask != null) {
    final backed = replaceBackground(out, mask, color);
    if (backed != null) {
      if (!identical(out, img)) out.dispose();
      out = backed;
    }
  }
  return out;
}

/// Natural (round 11f, P0-31): the white balance from the wall (with a
/// [person] mask, 8-bit, the size of [img]) and the exposure, nothing
/// else. Both change every pixel the same way for its colour, so the
/// face's texture is exactly the photo's. Always a new BGR image.
cv.Mat naturalLook(cv.Mat img, cv.Mat? person) {
  final bgr = img.channels == 1 ? cv.cvtColor(img, cv.COLOR_GRAY2BGR) : img;
  final balanced = person == null ? bgr : _wallWhiteBalance(bgr, person);
  final out = _exposure(balanced);
  if (!identical(balanced, bgr)) balanced.dispose();
  if (!identical(bgr, img)) bgr.dispose();
  return out;
}

/// Neutralises the room light's colour cast, using the wall around the
/// [person] as a grey card. Only a light, near-neutral wall counts (a
/// painted wall says little about the light). New image.
cv.Mat _wallWhiteBalance(cv.Mat bgr, cv.Mat person) {
  final (_, wall) = cv.threshold(person, 12, 255, cv.THRESH_BINARY_INV);
  final lab = cv.cvtColor(bgr, cv.COLOR_BGR2Lab);
  try {
    if (cv.countNonZero(wall) < 500) return bgr.clone();
    final m = cv.mean(lab, mask: wall);
    final (da, db) = (m.val2 - 128, m.val3 - 128);
    if (m.val1 < 110 || math.sqrt(da * da + db * db) > 30) return bgr.clone();
    final ch = cv.split(lab);
    final a = ch[1].convertTo(cv.MatType.CV_8UC1, beta: -0.8 * da);
    final b = ch[2].convertTo(cv.MatType.CV_8UC1, beta: -0.8 * db);
    final merged = cv.merge(cv.VecMat.fromList([ch[0], a, b]));
    final out = cv.cvtColor(merged, cv.COLOR_Lab2BGR);
    for (final x in [a, b, merged]) {
      x.dispose();
    }
    ch.dispose();
    return out;
  } finally {
    wall.dispose();
    lab.dispose();
  }
}

/// Brightens an under-exposed photo like a longer exposure: one gain on
/// linear light from the whole photo's highlights (99.5th percentile:
/// wall, shirt, eyes, teeth), with a soft shoulder so nothing clips. Never
/// from the person alone: on a well-lit photo of darker skin the brightest
/// person pixels can be skin, and that would lighten it. A per-value
/// lookup table, the same for all three channels. New image.
cv.Mat _exposure(cv.Mat bgr) {
  final gray = cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
  final hi = _toLinear(_percentile(gray, null, 0.995) / 255);
  gray.dispose();
  final gain = (0.72 / math.max(hi, 1e-3)).clamp(1.0, 1.6);
  if (gain <= 1.10) return bgr.clone();
  const knee = 0.8;
  final lut = Uint8List(256);
  for (var v = 0; v < 256; v++) {
    var x = _toLinear(v / 255) * gain;
    if (x > knee) {
      final over = x - knee;
      x = knee + over / (1 + over / (1 - knee));
    }
    lut[v] = (_toSrgb(x) * 255).round().clamp(0, 255);
  }
  final table = cv.Mat.fromList(1, 256, cv.MatType.CV_8UC1, lut);
  try {
    return cv.LUT(bgr, table);
  } finally {
    table.dispose();
  }
}

double _toLinear(double x) =>
    x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();

double _toSrgb(double x) {
  final c = x.clamp(0.0, 1.0);
  return c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055;
}

/// The [q] quantile (0…1) of an 8-bit single-channel image, over the
/// pixels where [mask] (8-bit, same size) is above half, or all of them.
double _percentile(cv.Mat gray8, cv.Mat? mask, double q) {
  final gm = gray8.isContinuous ? gray8 : gray8.clone();
  final mm = mask == null || mask.isContinuous ? mask : mask.clone();
  final hist = List<int>.filled(256, 0);
  var n = 0;
  try {
    final g = gm.data;
    final m = mm?.data;
    for (var i = 0; i < g.length; i++) {
      if (m != null && m[i] < 128) continue;
      hist[g[i]]++;
      n++;
    }
  } finally {
    if (!identical(gm, gray8)) gm.dispose();
    if (mm != null && !identical(mm, mask)) mm.dispose();
  }
  if (n == 0) return 255;
  final target = q * n;
  var acc = 0;
  for (var v = 0; v < 256; v++) {
    acc += hist[v];
    if (acc >= target) return v.toDouble();
  }
  return 255;
}

/// Puts [color] behind the person. [mask] (8-bit, 255 = person, any size)
/// is the person masker's soft map (round 11f, P0-31: its soft values are
/// kept; nothing forces the edge hard, which cut fine hair away):
///  1. a grey guided filter at full size (radius 1 % of the width, eps
///     1e-3) snaps the soft band to the photo's own edges;
///  2. near the outline, where the wall and the person clearly differ in
///     colour, each pixel's share is read from its colour between the two
///     (it can only take wall away, never add person);
///  3. blur-fusion foreground estimation (Forte & Pitié 2021) takes the
///     wall's colour out of the edge pixels, so what is blended with
///     [color] is hair, not hair-plus-white-wall;
///  4. the share is feathered 2 px: no hard edge anywhere.
/// Null when the mask covers under 5 % or over 95 % of the photo (the
/// person couldn't be told from the background): the caller keeps the
/// photo's own background, never a flat silhouette.
/// The wide averages run on a ~320 px copy and are scaled back up (they
/// are smooth); only the per-pixel steps run at full size.
cv.Mat? replaceBackground(cv.Mat img, cv.Mat mask, cv.Scalar color) => _background(img, mask, color);

/// The person's share of each pixel of [img] (float 0..1, its size) after
/// steps 1–2 of [replaceBackground], or null as there.
cv.Mat? personShare(cv.Mat img, cv.Mat mask) => _background(img, mask, null);

/// [replaceBackground], or only the share when [color] is null.
cv.Mat? _background(cv.Mat img, cv.Mat mask, cv.Scalar? color) {
  final tmp = <cv.Mat>[];
  cv.Mat t(cv.Mat m) {
    tmp.add(m);
    return m;
  }

  void drop(cv.Mat m) {
    tmp.remove(m);
    m.dispose();
  }

  try {
    final bgr = img.channels == 1 ? t(cv.cvtColor(img, cv.COLOR_GRAY2BGR)) : img;
    final (w, h) = (bgr.cols, bgr.rows);
    final long = math.max(w, h);
    final scale = math.min(1.0, 320 / long);
    final (sw, sh) = (math.max(1, (w * scale).round()), math.max(1, (h * scale).round()));
    cv.Mat down(cv.Mat m, _Track s) => s(cv.resize(m, (sw, sh), interpolation: cv.INTER_AREA));
    cv.Mat up(cv.Mat m, _Track s) => s(cv.resize(m, (w, h), interpolation: cv.INTER_LINEAR));
    int px(double fullPx) => math.max(1, (fullPx * scale).round());

    // Full-size float images are big (a 2 MP photo: 24 MB each), so every
    // step below runs in a _stage that frees its working copies on return.
    // 1. Grey guided filter at full size; the soft values stay soft.
    final guided = t(
      _stage((s) {
        final gray = s(s(cv.cvtColor(bgr, cv.COLOR_BGR2GRAY)).convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255));
        final p = s(s(cv.resize(mask, (w, h), interpolation: cv.INTER_LINEAR)).convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255));
        return _clamp01(guidedFilterGray(gray, p, math.max(1, (w * 0.01).round()), 1e-3, s.call), s.call);
      }),
    );
    final cover = cv.mean(guided).val1;
    if (cover < personMinCover || cover > personMaxCover) return null;

    final image = t(bgr.convertTo(cv.MatType.CV_32FC3, alpha: 1 / 255));
    final smallImage = down(image, t);
    final smallCoarse = t(down(mask, t).convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255));

    // 2. Colour near the outline. α = α + trust · (α_c − α), never above
    // the guided α plus a little: the colour can only take wall away, not
    // add person.
    final model = _colourModel(smallImage, smallCoarse, down(guided, t), px(long / 10), px(long / 40), t);
    final alpha = t(
      _stage((s) {
        // proj = Σ (I − B̄) · d, computed in place.
        final diff = s(cv.subtract(image, up(model.bgMean, s.call)));
        cv.multiply(diff, up(model.d, s.call), dst: diff);
        final proj = s(_sum3(diff, s.call));
        s.free(diff);
        final colour = s(_clamp01(s(cv.divide(proj, s(up(model.dist2, s.call).addF32(1e-5)))), s.call));
        final mixed = s(cv.add(guided, s(cv.multiply(up(model.trust, s.call), s(cv.subtract(colour, guided))))));
        return s(cv.min(mixed, s(guided.addF32(0.05))));
      }),
    );
    drop(guided);
    if (color == null) return alpha.clone();

    // 3. Blur fusion: the wide pass's averages on the small copy, the fine
    // pass at full size.
    final (smallF, smallB) = _fusionMeans(smallImage, smallImage, smallImage, down(alpha, t), px(long / 12) | 1, t);
    final fg = t(
      _stage((s) {
        final roughB = up(smallB, s.call);
        final roughF = up(smallF, s.call);
        final rough = _fusionStep(image, roughF, roughB, alpha, s.call);
        s.free(roughF);
        final (fineF, fineB) = _fusionMeans(image, rough, roughB, alpha, math.max(3, long ~/ 170) | 1, s.call);
        s
          ..free(rough)
          ..free(roughB);
        return _fusionStep(image, fineF, fineB, alpha, s.call);
      }),
    );
    drop(image);

    // 4. out = fill + (fg · 255 − fill) · feathered α
    return _stage((s) {
      final fill = s(cv.Mat.fromScalar(h, w, cv.MatType.CV_32FC3, color));
      final out = s(fg.convertTo(cv.MatType.CV_32FC3, alpha: 255));
      cv.subtract(out, fill, dst: out);
      final feathered = s(cv.gaussianBlur(alpha, (5, 5), 0));
      cv.multiply(out, _three(feathered, s.call), dst: out);
      cv.add(fill, out, dst: out);
      return out.convertTo(cv.MatType.CV_8UC3);
    });
  } finally {
    for (final m in tmp) {
      m.dispose();
    }
  }
}

/// Registers a temporary [cv.Mat] for disposal; returns it.
typedef _Track = cv.Mat Function(cv.Mat m);

/// A stage's temporaries: `s(m)` registers one, [free] drops one as soon
/// as it's no longer needed.
class _Scope {
  final _mats = <cv.Mat>[];

  cv.Mat call(cv.Mat m) {
    _mats.add(m);
    return m;
  }

  void free(cv.Mat m) {
    if (_mats.remove(m)) m.dispose();
  }
}

/// Runs [body] with its own temporaries and frees all of them except the
/// one it returns, so a long chain of full-size steps never holds more
/// than one step's working copies.
cv.Mat _stage(cv.Mat Function(_Scope s) body) {
  final scope = _Scope();
  cv.Mat? out;
  try {
    return out = body(scope);
  } finally {
    for (final m in scope._mats) {
      if (!identical(m, out)) m.dispose();
    }
  }
}

cv.Mat _three(cv.Mat m, _Track s) => s(cv.merge(cv.VecMat.fromList([m, m, m])));

/// Grey guided filter (He et al. 2010): [p] (float 0..1) follows the edges
/// of the float grey [guide] within [r] px; [eps] in the guide's units
/// squared. Box means only, so it is cheap at full size.
cv.Mat guidedFilterGray(cv.Mat guide, cv.Mat p, int r, double eps, cv.Mat Function(cv.Mat) t) {
  final size = (2 * r + 1, 2 * r + 1);
  cv.Mat box(cv.Mat m) => t(cv.blur(m, size));
  final mI = box(guide);
  final mP = box(p);
  final varI = t(cv.subtract(box(t(cv.multiply(guide, guide))), t(cv.multiply(mI, mI))));
  final covIP = t(cv.subtract(box(t(cv.multiply(guide, p))), t(cv.multiply(mI, mP))));
  final a = t(cv.divide(covIP, t(varI.addF32(eps))));
  final b = t(cv.subtract(mP, t(cv.multiply(a, mI))));
  return t(cv.add(t(cv.multiply(box(a), guide)), box(b)));
}

/// Local wall colour, person − wall colour difference, its squared length,
/// and how far to trust a colour reading, from box means ([k] px) of the
/// confident pixels on each side. Trust needs the two colours far apart,
/// each side close to one colour (a white shirt beside a dark jacket is not
/// "the person's colour"), both seen nearby, and the pixel within [r] px of
/// the [coarse] outline (not inside the hair).
({cv.Mat bgMean, cv.Mat d, cv.Mat dist2, cv.Mat trust}) _colourModel(
  cv.Mat image,
  cv.Mat coarse,
  cv.Mat alpha,
  int k,
  int r,
  cv.Mat Function(cv.Mat) t,
) {
  final size = (k | 1, k | 1);
  cv.Mat box(cv.Mat m) => t(cv.blur(m, size));
  cv.Mat three(cv.Mat m) => t(cv.merge(cv.VecMat.fromList([m, m, m])));
  cv.Mat clamp(cv.Mat m, double a, double b) =>
      t(_clamp01(t(m.convertTo(cv.MatType.CV_32FC1, alpha: a, beta: b)), t));

  final (_, fgW) = cv.threshold(alpha, 0.97, 1, cv.THRESH_BINARY);
  final (_, bgW) = cv.threshold(alpha, 0.03, 1, cv.THRESH_BINARY_INV);
  t(fgW);
  t(bgW);
  final fgN = box(fgW);
  final bgN = box(bgW);
  final fgMean = t(
    cv.divide(
      box(t(cv.multiply(image, three(fgW)))),
      three(t(fgN.addF32(1e-5))),
    ),
  );
  final bgMean = t(
    cv.divide(
      box(t(cv.multiply(image, three(bgW)))),
      three(t(bgN.addF32(1e-5))),
    ),
  );
  final d = t(cv.subtract(fgMean, bgMean));
  final dist2 = t(_sum3(t(cv.multiply(d, d)), t));
  final dist = t(cv.sqrt(dist2));

  // Spread of each side: √(E|I|² − |E I|²) over the window.
  final sq = t(cv.multiply(image, image));
  cv.Mat spread(cv.Mat w, cv.Mat n, cv.Mat mean) {
    final e2 = t(
      cv.divide(
        t(_sum3(box(t(cv.multiply(sq, three(w)))), t)),
        t(n.addF32(1e-5)),
      ),
    );
    final v = t(cv.subtract(e2, t(_sum3(t(cv.multiply(mean, mean)), t))));
    final (_, pos) = cv.threshold(v, 0, 0, cv.THRESH_TOZERO);
    return t(cv.sqrt(t(pos)));
  }

  final ratio = t(
    cv.divide(
      t(cv.add(spread(fgW, fgN, fgMean), spread(bgW, bgN, bgMean))),
      t(dist.addF32(1e-5)),
    ),
  );
  final plain = clamp(ratio, -2.5, 1.5); // ≤ 0.2 trusted, ≥ 0.6 not
  final apart = clamp(dist, 1 / 0.15, -1); // ≥ 0.3 apart (≈ 75 / 255)
  final seen = t(cv.min(clamp(fgN, 10, 0), clamp(bgN, 10, 0)));
  final (_, inside) = cv.threshold(coarse, 0.5, 1, cv.THRESH_BINARY);
  t(inside);
  final kernel = t(
    cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1)),
  );
  final ring = t(
    cv.subtract(
      t(_morph(inside, cv.MORPH_DILATE, kernel)),
      t(_morph(inside, cv.MORPH_ERODE, kernel)),
    ),
  );
  final band = t(cv.gaussianBlur(ring, (0, 0), math.max(1, r / 2)));
  final trust = t(
    cv.multiply(t(cv.multiply(t(cv.multiply(apart, seen)), band)), plain),
  );
  return (bgMean: bgMean, d: d, dist2: dist2, trust: trust);
}

/// Blur-fusion box means ([k] px): F̄ = box(F·α) / box(α) and
/// B̄ = box(B·(1 − α)) / box(1 − α). Both registered with [t].
(cv.Mat, cv.Mat) _fusionMeans(cv.Mat image, cv.Mat fg, cv.Mat bg, cv.Mat alpha, int k, _Track t) {
  cv.Mat mean(cv.Mat x, cv.Mat weight) => t(
    _stage((s) {
      final w3 = _three(weight, s.call);
      final prod = s(cv.multiply(x, w3));
      s.free(w3);
      final sum = s(cv.blur(prod, (k, k)));
      s.free(prod);
      final norm = s(cv.blur(weight, (k, k)).addF32(1e-5));
      cv.divide(sum, _three(norm, s.call), dst: sum);
      return sum;
    }),
  );
  final inv = alpha.convertTo(cv.MatType.CV_32FC1, alpha: -1, beta: 1);
  try {
    return (mean(fg, alpha), mean(bg, inv));
  } finally {
    inv.dispose();
  }
}

/// F = F̄ + α (I − α F̄ − (1 − α) B̄), clamped to 0…1, computed in place
/// (three full-size copies at most). Registered with [t].
cv.Mat _fusionStep(cv.Mat image, cv.Mat blurF, cv.Mat blurB, cv.Mat alpha, _Track t) => t(
  _stage((s) {
    final a3 = _three(alpha, s.call);
    final r = s(cv.multiply(a3, blurF));
    cv.subtract(image, r, dst: r);
    final rest = _three(s(alpha.convertTo(cv.MatType.CV_32FC1, alpha: -1, beta: 1)), s.call);
    cv.multiply(rest, blurB, dst: rest);
    cv.subtract(r, rest, dst: r);
    s.free(rest);
    cv.multiply(a3, r, dst: r);
    s.free(a3);
    cv.add(blurF, r, dst: r);
    cv.threshold(r, 0, 0, cv.THRESH_TOZERO, dst: r);
    cv.threshold(r, 1, 1, cv.THRESH_TRUNC, dst: r);
    return r;
  }),
);

/// Sum of a 3-channel float image's channels.
cv.Mat _sum3(cv.Mat m, cv.Mat Function(cv.Mat) t) {
  final c = cv.split(m);
  final s = cv.add(t(cv.add(c[0], c[1])), c[2]);
  c.dispose();
  return s;
}

/// [m] clamped to 0…1 (float, any channels).
cv.Mat _clamp01(cv.Mat m, cv.Mat Function(cv.Mat) t) {
  final (_, low) = cv.threshold(m, 0, 0, cv.THRESH_TOZERO);
  t(low);
  final (_, out) = cv.threshold(low, 1, 1, cv.THRESH_TRUNC);
  return out;
}

/// Scales [img] to cover [width] × [height] (area averaging when shrinking)
/// and crops the centre: exactly that size, nothing stretched.
cv.Mat coverResize(cv.Mat img, int width, int height) {
  final s = math.max(width / img.cols, height / img.rows);
  final w = math.max(width, (img.cols * s).round());
  final h = math.max(height, (img.rows * s).round());
  final scaled = cv.resize(img, (
    w,
    h,
  ), interpolation: s < 1 ? cv.INTER_AREA : cv.INTER_CUBIC);
  final roi = scaled.region(
    cv.Rect((w - width) ~/ 2, (h - height) ~/ 2, width, height),
  );
  final out = roi.clone();
  roi.dispose();
  scaled.dispose();
  return out;
}

/// Pixel rectangle of [region] (fractions: left, top, right, bottom) in a
/// [w] × [h] image, at least 1 px and inside it.
cv.Rect _regionRect(FracRect region, int w, int h) {
  final x0 = (region.left * w).floor().clamp(0, w - 1);
  final y0 = (region.top * h).floor().clamp(0, h - 1);
  final x1 = (region.right * w).ceil().clamp(x0 + 1, w);
  final y1 = (region.bottom * h).ceil().clamp(y0 + 1, h);
  return cv.Rect(x0, y0, x1 - x0, y1 - y0);
}

/// The upright photo's [region] at most [longEdge] px as a JPEG at [out]:
/// the passport crop, segmented on its own for a sharper person mask.
/// Returns its size.
(int, int) writeRegion(String path, FracRect region, int longEdge, String out) {
  final img = readUpright(path);
  final roi = img.region(_regionRect(region, img.cols, img.rows));
  final fitted = fitLongEdge(roi, longEdge);
  try {
    File(out).parent.createSync(recursive: true);
    writeJpeg(fitted, out, quality: 92);
    return (fitted.cols, fitted.rows);
  } finally {
    // fitted is roi itself when the crop is already small enough.
    disposeUnless(fitted, roi);
    roi.dispose();
    img.dispose();
  }
}

/// A person mask for the whole upright photo that is sharp inside
/// [region]: the [base] whole-photo mask (or nothing) scaled up to the
/// region's resolution, with [data] ([width] × [height], covering exactly
/// [region]) pasted over it. At most 4096 px on the long edge.
void composeMask(
  String? base,
  Uint8List data,
  int width,
  int height,
  FracRect region,
  String out,
) {
  var cw = width / (region.right - region.left);
  var ch = height / (region.bottom - region.top);
  final k = math.min(1.0, 4096 / math.max(cw, ch));
  cw *= k;
  ch *= k;
  final (w, h) = (math.max(1, cw.round()), math.max(1, ch.round()));
  final part = cv.Mat.fromList(height, width, cv.MatType.CV_8UC1, data);
  final baseMat = base == null
      ? null
      : cv.imread(base, flags: cv.IMREAD_GRAYSCALE);
  final canvas = baseMat == null || baseMat.isEmpty
      ? cv.Mat.zeros(h, w, cv.MatType.CV_8UC1)
      : cv.resize(baseMat, (w, h), interpolation: cv.INTER_LINEAR);
  final rect = _regionRect(region, w, h);
  final sized = cv.resize(part, (
    rect.width,
    rect.height,
  ), interpolation: k < 1 ? cv.INTER_AREA : cv.INTER_LINEAR);
  final roi = canvas.region(rect);
  try {
    sized.copyTo(roi);
    File(out).parent.createSync(recursive: true);
    if (!cv.imwrite(out, canvas)) throw StateError('Could not write $out');
  } finally {
    for (final m in [roi, sized, canvas, part, ?baseMat]) {
      m.dispose();
    }
  }
}

/// Writes 8-bit gray [data] (row-major, [width] × [height]) as a PNG.
void writeGray(Uint8List data, int width, int height, String path) {
  final m = cv.Mat.fromList(height, width, cv.MatType.CV_8UC1, data);
  try {
    File(path).parent.createSync(recursive: true);
    if (!cv.imwrite(path, m)) throw StateError('Could not write $path');
  } finally {
    m.dispose();
  }
}

/// Ink colours (BGR): black #15171A, blue #1F3FAE.
cv.Scalar? _inkBgr(InkColor ink) => switch (ink) {
  InkColor.black => cv.Scalar(26, 23, 21),
  InkColor.blue => cv.Scalar(174, 63, 31),
  InkColor.original => null,
};

/// [rgba] (the overlay at its box size) turned by [o]'s rotation on a
/// canvas big enough for it, centred on the box's centre on a page of
/// `cols` × `rows`: the part on the page and where it goes, or null when
/// none of it is on the page.
({cv.Mat img, cv.Rect at})? _turnedOverlay(cv.Mat rgba, PageOverlay o, int cols, int rows) {
  final w = rgba.cols;
  final h = rgba.rows;
  final rad = o.rotation * math.pi / 180;
  final c = math.cos(rad).abs();
  final sn = math.sin(rad).abs();
  final nw = math.max(1, (w * c + h * sn).ceil());
  final nh = math.max(1, (w * sn + h * c).ceil());
  // OpenCV turns counter-clockwise for a positive angle; ours is clockwise.
  final m = cv.getRotationMatrix2D(cv.Point2f(w / 2, h / 2), -o.rotation, 1);
  m.set<double>(0, 2, m.at<double>(0, 2) + (nw - w) / 2);
  m.set<double>(1, 2, m.at<double>(1, 2) + (nh - h) / 2);
  final turned = cv.warpAffine(rgba, m, (nw, nh), flags: cv.INTER_LINEAR, borderMode: cv.BORDER_CONSTANT, borderValue: cv.Scalar.all(0));
  m.dispose();
  final cx = (o.left + o.width / 2) * cols;
  final cy = (o.top + o.height / 2) * rows;
  final x0 = (cx - nw / 2).round();
  final y0 = (cy - nh / 2).round();
  final sx = math.max(0, -x0);
  final sy = math.max(0, -y0);
  final ex = math.min(nw, cols - x0);
  final ey = math.min(nh, rows - y0);
  if (ex <= sx || ey <= sy) {
    turned.dispose();
    return null;
  }
  final part = turned.region(cv.Rect(sx, sy, ex - sx, ey - sy));
  final img = part.clone();
  part.dispose();
  turned.dispose();
  return (img: img, at: cv.Rect(x0 + sx, y0 + sy, ex - sx, ey - sy));
}

/// Signatures and date stamps (feature 4): each transparent PNG is fitted
/// into its rect (fractions of [page], aspect kept, centred) and alpha
/// blended (turned by their rotation, round 11d). Returns [page] itself when there's nothing to draw; a grayscale
/// page becomes colour so blue ink stays blue.
cv.Mat withOverlays(cv.Mat page, List<PageOverlay> overlays) {
  if (overlays.isEmpty) return page;
  final out = page.channels == 1
      ? cv.cvtColor(page, cv.COLOR_GRAY2BGR)
      : page.clone();
  for (final o in overlays) {
    final png = cv.imread(o.imagePath, flags: cv.IMREAD_UNCHANGED);
    if (png.isEmpty || png.channels != 4) {
      png.dispose();
      continue;
    }
    final boxW = o.width * out.cols;
    final boxH = o.height * out.rows;
    final s = math.min(boxW / png.cols, boxH / png.rows);
    var w = math.max(1, (png.cols * s).round());
    var h = math.max(1, (png.rows * s).round());
    var x = (o.left * out.cols + (boxW - w) / 2)
        .round()
        .clamp(0, math.max(0, out.cols - w))
        .toInt();
    var y = (o.top * out.rows + (boxH - h) / 2)
        .round()
        .clamp(0, math.max(0, out.rows - h))
        .toInt();
    if (w > out.cols || h > out.rows) {
      png.dispose();
      continue;
    }
    var sized = cv.resize(png, (
      w,
      h,
    ), interpolation: s < 1 ? cv.INTER_AREA : cv.INTER_LINEAR);
    // Round 11d, P1-16: a turned signature, turned around the box's centre
    // (the part off the page is cut).
    if (o.rotation % 360 != 0) {
      final placed = _turnedOverlay(sized, o, out.cols, out.rows);
      sized.dispose();
      if (placed == null) {
        png.dispose();
        continue;
      }
      sized = placed.img;
      (x, y, w, h) = (placed.at.x, placed.at.y, placed.at.width, placed.at.height);
    }
    final ch = cv.split(sized);
    final ink = _inkBgr(o.ink);
    final color = ink == null
        ? cv.merge(cv.VecMat.fromList([ch[0], ch[1], ch[2]]))
        : cv.Mat.fromScalar(h, w, cv.MatType.CV_8UC3, ink);
    final a = ch[3].convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
    final a3 = cv.merge(cv.VecMat.fromList([a, a, a]));
    final roi = out.region(cv.Rect(x, y, w, h));
    final roiF = roi.convertTo(cv.MatType.CV_32FC3);
    final colF = color.convertTo(cv.MatType.CV_32FC3);
    final diff = cv.subtract(colF, roiF);
    final scaled = cv.multiply(diff, a3);
    final blended = cv.add(roiF, scaled);
    final back = blended.convertTo(cv.MatType.CV_8UC3);
    back.copyTo(roi);
    for (final m in [
      png,
      sized,
      color,
      a,
      a3,
      roi,
      roiF,
      colF,
      diff,
      scaled,
      blended,
      back,
    ]) {
      m.dispose();
    }
    for (final c in ch) {
      c.dispose();
    }
  }
  return out;
}

/// "Scan from paper" (feature 4): a photo of a signature on white paper →
/// transparent PNG at [out]. Grey → background normalised → Otsu → specks
/// removed → lightly smoothed alpha → trimmed to the ink with a margin. The
/// colour channels keep the photo's ink (for the Original ink option).
/// Throws [StateError] when no ink is found.
void signatureFromPhoto(String src, String out, {int maxLongEdge = 1600}) {
  final img = readUprightAtMost(src, maxLongEdge);
  final bgr = fitLongEdge(img, maxLongEdge);
  disposeUnless(img, bgr);
  final gray = cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
  final norm = _normalizeIllumination(gray, scale: 255);
  final (_, ink) = cv.threshold(
    norm,
    0,
    255,
    cv.THRESH_BINARY_INV | cv.THRESH_OTSU,
  );
  final k = cv.getStructuringElement(cv.MORPH_ELLIPSE, (3, 3));
  final clean = _morph(ink, cv.MORPH_OPEN, k);
  final alpha = cv.gaussianBlur(clean, (3, 3), 0);
  try {
    // Bounding box of the ink.
    final w = clean.cols;
    final h = clean.rows;
    final data = clean.data;
    var x0 = w;
    var y0 = h;
    var x1 = -1;
    var y1 = -1;
    var count = 0;
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        if (data[row + x] != 0) {
          count++;
          if (x < x0) x0 = x;
          if (x > x1) x1 = x;
          if (y < y0) y0 = y;
          if (y > y1) y1 = y;
        }
      }
    }
    // Ink must be a small part of the photo, else it's not a signature on
    // paper (a dark table, a blank page that thresholded into noise).
    final share = count / (w * h);
    if (x1 < 0 || count < 150 || share > 0.25) {
      throw StateError('no signature found');
    }
    final margin = (math.max(x1 - x0, y1 - y0) * 0.04).round() + 2;
    final rx = math.max(0, x0 - margin);
    final ry = math.max(0, y0 - margin);
    final rect = cv.Rect(
      rx,
      ry,
      math.min(w, x1 + margin + 1) - rx,
      math.min(h, y1 + margin + 1) - ry,
    );
    final colorRoi = bgr.region(rect);
    final alphaRoi = alpha.region(rect);
    final ch = cv.split(colorRoi);
    final bgra = cv.merge(cv.VecMat.fromList([ch[0], ch[1], ch[2], alphaRoi]));
    File(out).parent.createSync(recursive: true);
    if (!cv.imwrite(out, bgra)) throw StateError('Could not write $out');
    for (final m in [colorRoi, alphaRoi, bgra, ...ch]) {
      m.dispose();
    }
  } finally {
    for (final m in [bgr, gray, norm, ink, k, clean, alpha]) {
      m.dispose();
    }
  }
}

/// One card side for print (P1-9): from the original, cropped and warped to
/// the real card shape, filtered, then shrunk with area averaging to the
/// pixel size for [dpi] at [widthMm] × [heightMm] — never above the photo's
/// own resolution. Always landscape (portrait renders are turned).
///
/// The filter runs on at most 2× the print size (it used to run on the
/// whole camera image, seconds per side on a mid-range phone).
cv.Mat renderCard(
  String originalPath,
  PageEdits edits, {
  required double widthMm,
  required double heightMm,
  required int dpi,
  StepTimer? timer,
}) {
  final tw = (widthMm / 25.4 * dpi).round();
  final th = (heightMm / 25.4 * dpi).round();
  final full = renderEdits(originalPath, edits, maxLongEdge: 2 * math.max(tw, th), timer: timer);
  return _toCardSize(full, tw, th, timer);
}

/// Landscape, then INTER_AREA down to [tw] × [th] (never enlarged). Takes
/// ownership of [full].
cv.Mat _toCardSize(cv.Mat full, int tw, int th, StepTimer? timer) {
  var card = full;
  if (card.rows > card.cols) {
    card = cv.rotate(full, cv.ROTATE_90_COUNTERCLOCKWISE);
    full.dispose();
  }
  if (card.cols <= tw) return card; // native resolution is lower: keep it
  final out = cv.resize(card, (tw, th), interpolation: cv.INTER_AREA);
  card.dispose();
  timer?.lap('resize to $tw×$th');
  return out;
}

/// A passport photo (feature 5) for print: the framed crop, filtered and
/// shrunk to [widthMm] × [heightMm] at [dpi]. Never enlarged and never
/// turned (unlike a card side).
cv.Mat renderSized(
  String originalPath,
  PageEdits edits, {
  required double widthMm,
  required double heightMm,
  required int dpi,
}) {
  final tw = (widthMm / 25.4 * dpi).round();
  final th = (heightMm / 25.4 * dpi).round();
  // Crop straight to about the print size: no full-resolution copy.
  final full = renderEdits(originalPath, edits, maxLongEdge: math.max(tw, th));
  if (full.cols <= tw) return full;
  final out = cv.resize(full, (tw, th), interpolation: cv.INTER_AREA);
  full.dispose();
  return out;
}

/// Dedicated OCR image: crop + rotate at full resolution, then the
/// reference `ocr_image()`. Never the user's chosen filter.
/// Round 11b, K1: text is read from the enhanced page (Auto), at 1600 to
/// 2400 px on the long side — never a preview or a thumbnail. Low
/// resolution made ML Kit misread words ("eoonomies").
/// v1.4 B21-1: the page as cropped and turned by [edits], gray, at most
/// [longEdge] px long (plain 4-corner warp: its text direction is all that
/// matters).
cv.Mat renderOrientProbe(String path, PageEdits edits, int longEdge) {
  final img = readUprightForCrop(path, edits.crop, longEdge);
  final cropped = cropAndRotate(img, edits, maxLongEdge: longEdge, curved: false);
  disposeUnless(img, cropped);
  final gray = cropped.channels == 1 ? cropped : cv.cvtColor(cropped, cv.COLOR_BGR2GRAY);
  disposeUnless(cropped, gray);
  return gray;
}

cv.Mat renderForOcr(String path, PageEdits edits) {
  final img = readUprightForCrop(path, edits.crop, 2400);
  final cropped = cropAndRotate(img, edits, maxLongEdge: 2400);
  disposeUnless(img, cropped);
  final long = math.max(cropped.cols, cropped.rows);
  final sized = long < 1600 ? cv.resize(cropped, (cropped.cols * 1600 ~/ long, cropped.rows * 1600 ~/ long), interpolation: cv.INTER_CUBIC) : cropped;
  disposeUnless(cropped, sized);
  final out = autoFilter(sized);
  sized.dispose();
  return out;
}

class IngestReport {
  const IngestReport({
    required this.detection,
    required this.sharpness,
    required this.brightness,
    required this.width,
    required this.height,
    required this.decodeScale,
    required this.orientation,
    this.cardSharpness,
    this.blurryCells = const [],
    this.detectLine = '',
    this.models,
  });

  final DetectionReport detection;

  /// v1.4 B2-1: the corner models' decision, when they ran.
  final ModelDecision? models;

  /// R2-08: the `[FD-DETECT]` line of this detection.
  final String detectLine;

  /// Document camera shots (round 6, P1-1): the 3 × 3 cells of the page
  /// much blurrier than its sharpest part ([blurryRegions]).
  final List<(int, int)> blurryCells;

  /// The `[orient]` line from [normalizeCapture] (P0-1).
  final String orientation;

  /// ID / passport only (P0-2): Laplacian variance of the warped card at
  /// 1000 px wide — the card itself, not the table around it.
  final double? cardSharpness;

  /// Laplacian variance on a 1000 px copy; low = blurry.
  final double sharpness;

  /// Mean gray level 0..255; low = dark.
  final double brightness;

  /// Original pixel size (upright), from the JPEG header when available.
  final int width;
  final int height;

  /// 1 = full decode, 2 / 4 / 8 = reduced decode (big photo or low memory).
  final int decodeScale;
}

/// Round 11h, P0-37: the live outline's corners ([start], normalised, in
/// the upright photo) moved onto the page's real edges in [bgr], on an
/// 800 px copy: each side looks for the strongest edge across it within
/// 3 % of the diagonal at 38 points, fits a line through what it found
/// (one pass dropping points more than 2 px off), and the corners are where
/// the lines meet. A side with too little edge keeps the live line; a
/// result that moves a corner too far or isn't convex gives null.
Quad? refineQuad(cv.Mat bgr, Quad start) {
  final small = fitLongEdge(bgr, kDetectLongEdge);
  final gray = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  if (!identical(small, bgr)) small.dispose();
  final blur = cv.gaussianBlur(gray, (5, 5), 0);
  gray.dispose();
  final f = blur.convertTo(cv.MatType.CV_32FC1);
  final w = blur.cols;
  final h = blur.rows;
  blur.dispose();
  final gxM = cv.sobel(f, cv.MatType.CV_32F, 1, 0);
  final gyM = cv.sobel(f, cv.MatType.CV_32F, 0, 1);
  f.dispose();
  final gx = _floats(gxM);
  final gy = _floats(gyM);
  gxM.dispose();
  gyM.dispose();
  final diag = math.sqrt(w * w + h * h.toDouble());
  final band = math.max(6, (0.03 * diag).round());
  final pts = [for (final p in start.points) (x: p.x * w, y: p.y * h)];
  // Each side as a point and a unit direction.
  final lines = <({double px, double py, double dx, double dy})>[];
  for (var i = 0; i < 4; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % 4];
    final len = math.max(1.0, math.sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)));
    final dx = (b.x - a.x) / len;
    final dy = (b.y - a.y) / len;
    final nx = -dy;
    final ny = dx;
    final found = <XY>[];
    for (var k = 2; k < 40; k++) {
      final t = k / 41;
      final cx = a.x + (b.x - a.x) * t;
      final cy = a.y + (b.y - a.y) * t;
      var best = 24.0;
      XY? at;
      for (var o = -band; o <= band; o++) {
        final x = (cx + nx * o).round();
        final y = (cy + ny * o).round();
        if (x < 1 || y < 1 || x >= w - 1 || y >= h - 1) continue;
        final g = (gx[y * w + x] * nx + gy[y * w + x] * ny).abs();
        if (g > best) {
          best = g;
          at = (x: x.toDouble(), y: y.toDouble());
        }
      }
      if (at != null) found.add(at);
    }
    ({double px, double py, double dx, double dy})? fit(List<XY> q) {
      if (q.length < 12) return null;
      var mx = 0.0;
      var my = 0.0;
      for (final p in q) {
        mx += p.x;
        my += p.y;
      }
      mx /= q.length;
      my /= q.length;
      var sxx = 0.0;
      var sxy = 0.0;
      var syy = 0.0;
      for (final p in q) {
        sxx += (p.x - mx) * (p.x - mx);
        sxy += (p.x - mx) * (p.y - my);
        syy += (p.y - my) * (p.y - my);
      }
      final angle = 0.5 * math.atan2(2 * sxy, sxx - syy);
      var ldx = math.cos(angle);
      var ldy = math.sin(angle);
      if (ldx * dx + ldy * dy < 0) {
        ldx = -ldx;
        ldy = -ldy;
      }
      return (px: mx, py: my, dx: ldx, dy: ldy);
    }

    var line = fit(found);
    if (line != null) {
      final l = line;
      final kept = [for (final p in found) if (((p.x - l.px) * -l.dy + (p.y - l.py) * l.dx).abs() <= 2) p];
      line = fit(kept) ?? line;
    }
    // A side bent away from the live one by more than ~6° is not it.
    if (line != null && (line.dx * dx + line.dy * dy) < 0.994) line = null;
    lines.add(line ?? (px: a.x, py: a.y, dx: dx, dy: dy));
  }
  final out = <Pt>[];
  for (var j = 0; j < 4; j++) {
    final l1 = lines[(j + 3) % 4];
    final l2 = lines[j];
    final den = l1.dx * l2.dy - l1.dy * l2.dx;
    if (den.abs() < 1e-6) return null;
    final t = ((l2.px - l1.px) * l2.dy - (l2.py - l1.py) * l2.dx) / den;
    final x = l1.px + l1.dx * t;
    final y = l1.py + l1.dy * t;
    final o = pts[j];
    if (math.sqrt((x - o.x) * (x - o.x) + (y - o.y) * (y - o.y)) > band * 2) return null;
    out.add(Pt((x / w).clamp(0.0, 1.0), (y / h).clamp(0.0, 1.0)));
  }
  final q = Quad(tl: out[0], tr: out[1], br: out[2], bl: out[3]);
  // R2-08 a: the live outline gets the same shape check as every quad.
  return q.isConvex && quadSaneOn(q, w, h) ? q : null;
}

/// R2-08 e: the photo (at most 1600 px) with the corners [crop] drawn in
/// green and [label] written on it, for the hidden "Save detection test
/// files" switch.
void drawDetectionTest(String src, Quad? crop, String label, String out) {
  final img = readUprightAtMost(src, 1600);
  final small = fitLongEdge(img, 1600);
  disposeUnless(img, small);
  try {
    final w = small.cols;
    final h = small.rows;
    final t = math.max(2, (0.004 * math.max(w, h)).round());
    if (crop != null) {
      final pts = cv.VecVecPoint.fromList([
        [for (final p in crop.points) cv.Point((p.x * w).round(), (p.y * h).round())],
      ]);
      cv.polylines(small, pts, true, cv.Scalar(0, 220, 0), thickness: t);
      pts.dispose();
      for (final p in crop.points) {
        cv.circle(small, cv.Point((p.x * w).round(), (p.y * h).round()), t * 4, cv.Scalar(0, 220, 0), thickness: t);
      }
    }
    final scale = math.max(0.5, w / 1400);
    final words = label.split(' ');
    final lines = <String>[];
    var line = '';
    for (final word in words) {
      if (line.isNotEmpty && (line.length + word.length) * 11 * scale > w - 20) {
        lines.add(line);
        line = word;
      } else {
        line = line.isEmpty ? word : '$line $word';
      }
    }
    if (line.isNotEmpty) lines.add(line);
    for (final (i, l) in lines.indexed) {
      final org = cv.Point(10, ((i + 1) * 30 * scale).round());
      cv.putText(small, l, org, cv.FONT_HERSHEY_SIMPLEX, 0.7 * scale, cv.Scalar.all(255), thickness: (4 * scale).round());
      cv.putText(small, l, org, cv.FONT_HERSHEY_SIMPLEX, 0.7 * scale, cv.Scalar(0, 0, 200), thickness: math.max(1, (1.5 * scale).round()));
    }
    File(out).parent.createSync(recursive: true);
    writeJpeg(small, out, quality: 85);
  } finally {
    small.dispose();
  }
}

/// Ingest: one decode per captured / imported photo. The original file is
/// NOT touched (no re-encode, no downscale); this writes the editor's
/// preview, detects the document on it and measures sharpness / brightness.
///
/// Decodes at 1/2 – 1/8 scale when the photo is much larger than the preview,
/// and retries at a smaller scale if decoding fails (low memory) instead of
/// failing the scan.
IngestReport ingest({
  required String src,
  required String previewOut,
  required int previewLongEdge,
  double? aspectHint,
  ({double left, double top, double right, double bottom})? searchArea,
  CaptureMeta? capture,
  Object? perfPage,
  Quad? live,
  bool v2 = false,
  EdgeModelsSpec? models,
  String? shown,
}) {
  // P0-1: make the original upright once (EXIF, sensor, how it was held),
  // and no larger than 3000 px (round 6, P0-3).
  final sw = Stopwatch()..start();
  // Round 11n, P1-29: each sub-step's time, logged as `prepare_steps`.
  final stepSw = Stopwatch()..start();
  final steps = <String>[];
  void lap(String name) {
    steps.add('$name=${stepSw.elapsedMilliseconds}');
    stepSw.reset();
  }

  // Round 11c: the tag only; the photo stays as the camera saved it.
  final orientation = tagUpright(src, capture, shown: shown);
  lap('tag');
  final header = jpegSize(src);
  // R2-16 §1.3: every page gets the reduced decode again (the full decode
  // for v2 cost 5–7 s on a camera photo).
  final (img, scale) = _decodeForPreview(src, previewLongEdge, header);
  lap('decode');
  final preview = fitLongEdge(img, previewLongEdge);
  try {
    File(previewOut).parent.createSync(recursive: true);
    writeJpeg(preview, previewOut, quality: 85);
    lap('save');
    // Round 11i, P1-21: the photo's size, and the size it was decoded at
    // (1/2, 1/4 or 1/8 straight from the JPEG, never in full).
    PerfLog.step(
      'work_copy',
      sw.elapsedMilliseconds,
      page: perfPage,
      input: '${img.cols * scale}x${img.rows * scale} decoded=${img.cols}x${img.rows}${scale > 1 ? ' reduced=$scale' : ''}',
      output: '${preview.cols}x${preview.rows}',
      isolate: 'worker',
    );
    sw.reset();
    // R2-16 §1: a Document page runs detectPage() (the old search on the
    // work copy; v2 only with the test switch, logged, on the decoded
    // photo); ID and passport the old search in the guide area.
    // R2-13, Step 4 (replaces round 11h P0-37's shortcut): a live outline
    // that was steady at the shutter (the camera checked it, Step 3) is
    // refined and kept only when it agrees with the photo's own detection
    // (IoU >= 0.85), or when that finds nothing. A badly read live frame can
    // no longer decide the crop.
    final DetectionReport detection;
    final Map<String, Object?> detectFields;
    Quad? refined;
    // v1.4 B2-1: the two corner models first (Flash Magic), on the photo at
    // full size as fd_edge2.py reads it: the 1000 px work copy moved
    // uncertain quads by up to 7 %, and a 1/2 or 1/4 decode by up to 1.4 or
    // 6.6 % (golden photos). A reduced decode is decoded again in full for
    // them (`models_decode`). The classic detection runs only when they
    // don't agree, unchanged; no mixing of the two.
    ModelDecision? decision;
    if (models != null && aspectHint == null) {
      cv.Mat? full;
      try {
        if (scale > 1) {
          full = readUpright(src);
          lap('models_decode');
        }
        decision = _runModels(full ?? img, models);
      } on Object catch (e) {
        PerfLog.tagged('DETECT', {'models_error': e.runtimeType}, isolate: 'worker');
      } finally {
        full?.dispose();
      }
      lap('models');
    }
    if (decision != null && decision.src == ModelSrc.models) {
      detection = DetectionReport(
        quad: decision.quad,
        score: 1,
        elapsed: Duration(microseconds: ((decision.a.ms + (decision.b?.ms ?? 0)) * 1000).round()),
        strategy: 'models',
        candidates: 1,
        ranked: [decision.quad!],
      );
      detectFields = {...decision.fields};
    } else if (aspectHint == null) {
      final (full, fields) = detectPage(preview, imported: capture == null, v2Input: v2 ? img : null);
      detectFields = fields;
      refined = live != null ? refineQuad(preview, live) : null;
      final iou = refined == null || full.quad == null ? null : quadIoU(refined, full.quad!);
      final useLive = refined != null && (full.quad == null || iou! >= 0.85);
      if (capture != null) {
        PerfLog.tagged('INGEST', {
          'src': useLive ? 'live' : 'full',
          'iou': iou?.toStringAsFixed(2) ?? '-',
          if (live != null && refined == null) 'live': 'refine_failed',
        }, isolate: 'worker');
      }
      detection = useLive
          ? DetectionReport(quad: refined, score: 1, elapsed: full.elapsed, strategy: 'live outline, refined', candidates: 1, ranked: [refined, ...full.ranked])
          : full;
      if (!useLive) refined = null;
    } else {
      detection = detectDocument(
        preview,
        aspectHint: aspectHint,
        searchArea: searchArea,
        imported: capture == null,
      );
      detectFields = {
        'det': 'card',
        'old': detection.score.toStringAsFixed(3),
        'chose': detection.quad == null ? 'none' : 'old',
        'ms': detection.elapsed.inMilliseconds,
      };
    }
    lap('detect');
    if (decision != null && decision.src != ModelSrc.models) {
      // The models' line first, then what the classic detection found.
      final classic = Map<String, Object?>.of(detectFields);
      detectFields
        ..clear()
        ..addAll(decision.fields)
        ..addAll({for (final e in classic.entries) e.key == 'det' ? 'fb_det' : e.key: e.value});
    }
    detectFields['branch'] = detection.strategy.replaceAll(' ', '_');
    PerfLog.tagged('DETECT', detectFields, isolate: 'worker');
    final detectLine = '[FD-DETECT] ${[for (final e in detectFields.entries) '${e.key}=${e.value}'].join(' ')}';
    PerfLog.step(
      'detect',
      sw.elapsedMilliseconds,
      page: perfPage,
      input: '${math.min(kDetectLongEdge, math.max(preview.cols, preview.rows))} px',
      // Round 11l, P1-26: the branch that won and where the time went.
      output: '${detection.quad == null ? 'none' : (refined != null ? '4pts live' : '4pts')} '
          'branch=${detection.strategy}${refined == null ? ' $detectTrace' : ''}',
      isolate: 'worker',
    );
    final stats = captureStats(preview);
    lap('stats');
    double? cardSharpness;
    if (aspectHint != null) {
      final area = searchArea;
      final quad =
          detection.quad ??
          (area == null
              ? null
              : Quad(
                  tl: Pt(area.left, area.top),
                  tr: Pt(area.right, area.top),
                  br: Pt(area.right, area.bottom),
                  bl: Pt(area.left, area.bottom),
                ));
      if (quad != null) cardSharpness = cardSharpnessOf(img, quad, aspectHint);
      lap('card');
    }
    // Round 6, P1-1: a document shot whose page is sharp on one side and
    // smeared on the other (the phone moved). Camera shots only; cards'
    // smooth photo areas would look "blurry".
    var blurryCells = const <(int, int)>[];
    var sharpness = stats.sharpness;
    final found = detection.quad;
    if (aspectHint == null && capture != null && found != null) {
      final page = warpToQuad(preview, found);
      blurryCells = blurryRegions(page);
      // v1.4 B11-3: the page's own sharpness, not the table's.
      sharpness = pageSharpness(page);
      page.dispose();
      lap('blur');
    }
    PerfLog.step('prepare_steps', steps.fold(0, (a, s) => a + int.parse(s.split('=').last)), page: perfPage, output: steps.join(' '), isolate: 'worker');
    // EXIF may swap the header's width and height; the decoded image is
    // upright, so take the orientation from it.
    final long = header == null
        ? math.max(img.cols, img.rows) * scale
        : math.max(header.width, header.height);
    final short = header == null
        ? math.min(img.cols, img.rows) * scale
        : math.min(header.width, header.height);
    final landscape = img.cols >= img.rows;
    return IngestReport(
      detection: detection,
      sharpness: sharpness,
      brightness: stats.brightness,
      width: landscape ? long : short,
      height: landscape ? short : long,
      decodeScale: scale,
      orientation: orientation,
      cardSharpness: cardSharpness,
      blurryCells: blurryCells,
      detectLine: detectLine,
      models: decision,
    );
  } finally {
    disposeUnless(preview, img);
    img.dispose();
  }
}

/// v1.4 B2-1: [EdgeModels.detect] on the decoded photo; null (the classic
/// detection, logged) when the models can't run on this phone.
ModelDecision? _runModels(cv.Mat img, EdgeModelsSpec spec) {
  try {
    EdgeModels.load(pathA: spec.pathA, pathB: spec.pathB, library: EdgeModels.libraryOverride);
    return EdgeModels.detect(img, fallback: () => null, onlyA: spec.onlyA);
  } on Object catch (e) {
    PerfLog.tagged('DETECT', {'models_error': e.runtimeType}, isolate: 'worker');
    return null;
  }
}

/// v1.4 B2-1: the photo as the corner models read it in ingest: upright,
/// at full size (the golden test feeds them the same image).
cv.Mat decodeForModels(String src) => readUpright(src);

(cv.Mat, int) _decodeForPreview(
  String src,
  int target,
  ({int width, int height})? header,
) {
  const flagsByScale = {
    1: cv.IMREAD_COLOR,
    2: cv.IMREAD_REDUCED_COLOR_2,
    4: cv.IMREAD_REDUCED_COLOR_4,
    8: cv.IMREAD_REDUCED_COLOR_8,
  };
  var scale = 1;
  if (header != null) {
    final long = math.max(header.width, header.height);
    while (scale < 8 && long / (scale * 2) >= target) {
      scale *= 2;
    }
  }
  Object? lastError;
  for (var s = scale; s <= 8; s *= 2) {
    try {
      return (readUpright(src, flags: flagsByScale[s]!), s);
    } catch (e) {
      lastError = e; // out of memory or a partial file: try smaller
    }
  }
  throw StateError('Could not decode $src: $lastError');
}

/// Enhance preview without sliders (those are applied live in the UI).
///
/// The cropped + rotated page at preview size is cached at [workPath], so
/// switching filters decodes a ~1600 px image instead of the 12 MP original.
/// The [autoFilter] result (the slow part: its denoise) is cached losslessly
/// at [autoBasePath], so Auto, Colour Boost and Grayscale share one.
cv.Mat _renderLook(
  String originalPath,
  PageEdits edits, {
  required String workPath,
  required int previewLongEdge,
  String? autoBasePath,
  StepTimer? timer,
}) {
  final work0 = _workImage(originalPath, edits, workPath, previewLongEdge, timer);
  final work = penMarksPass(work0, edits);
  if (!identical(work, work0)) work0.dispose();
  try {
    if (autoBasePath == null || !usesAutoBase(edits.filter)) {
      final out = applyFilter(work, edits.filter, photoBox: edits.currentPhotoBox);
      timer?.lap('filter ${edits.filter.name}');
      return out;
    }
    final auto = _autoBase(work, autoBasePath, timer);
    timer?.lap('filter ${edits.filter.name} from auto base');
    return auto;
  } finally {
    work.dispose();
  }
}

/// The page cropped and turned at preview size, cached at [workPath].
cv.Mat _workImage(
  String originalPath,
  PageEdits edits,
  String workPath,
  int previewLongEdge,
  StepTimer? timer,
) {
  if (File(workPath).existsSync()) {
    final work = readUpright(workPath);
    timer?.lap('load work image ${work.cols}×${work.rows} (cached)');
    return work;
  }
  final img = readUprightForCrop(originalPath, edits.crop, previewLongEdge);
  timer?.lap('decode original ${img.cols}×${img.rows}');
  final cropped = cropAndRotate(img, edits, maxLongEdge: previewLongEdge);
  final cv.Mat work;
  if (identical(cropped, img)) {
    work = img;
  } else {
    img.dispose();
    work = cropped;
  }
  timer?.lap('crop to ${work.cols}×${work.rows}');
  File(workPath).parent.createSync(recursive: true);
  writeJpeg(work, workPath, quality: 92);
  timer?.lap('save work image');
  return work;
}

/// Round 11, P1-11: [findFingers] on the page's preview-size crop (the
/// Enhance work image, before any filter). Writes the mask to [maskOut]
/// (PNG) and returns its outlines, or null when no finger was found.
List<List<Pt>>? findFingersOnPage(
  String originalPath,
  PageEdits edits, {
  required String workPath,
  required int previewLongEdge,
  required String maskOut,
  StepTimer? timer,
}) {
  if (!DebugSwitches.fingers) return null;
  final work = _workImage(originalPath, edits, workPath, previewLongEdge, timer);
  try {
    final mask = findFingers(work);
    timer?.lap('find fingers');
    if (mask == null) return null;
    try {
      File(maskOut).parent.createSync(recursive: true);
      cv.imwrite(maskOut, mask);
      return fingerOutline(mask);
    } finally {
      mask.dispose();
    }
  } finally {
    work.dispose();
  }
}

/// Round 6, P0-2: Enhance's image once the cleaned base exists, from its
/// preview-size copy ([cleanPreviewPath]). The Auto result is cached at
/// [autoPath], so Colour Boost and Grayscale only add their last step.
cv.Mat _renderLookFromClean(
  String cleanPreviewPath,
  PageEdits edits, {
  String? autoPath,
  StepTimer? timer,
}) {
  final clean = cv.imread(cleanPreviewPath, flags: cv.IMREAD_COLOR);
  if (clean.isEmpty) {
    clean.dispose();
    throw StateError('Could not read $cleanPreviewPath');
  }
  timer?.lap('load cleaned preview ${clean.cols}×${clean.rows}');
  final page = penMarksPass(clean, edits);
  final key = '$cleanPreviewPath${edits.penMarks ? '#pen' : ''}';
  try {
    if (autoPath == null || !usesAutoBase(edits.filter)) {
      final out = applyFilterFromClean(page, edits.filter, cacheKey: key, photoBox: edits.currentPhotoBox);
      timer?.lap('filter ${edits.filter.name}');
      return out;
    }
    final auto = _autoBase(page, autoPath, timer, cleaned: true, cacheKey: key);
    timer?.lap('filter ${edits.filter.name} from auto');
    return auto;
  } finally {
    if (!identical(page, clean)) page.dispose();
    clean.dispose();
  }
}

/// Enhance's images get the same border clean-up (round 8, P0-7) and
/// finger removal (round 11) as the saved page, so what you see is what
/// prints.
cv.Mat renderLook(
  String originalPath,
  PageEdits edits, {
  required String workPath,
  required int previewLongEdge,
  String? autoBasePath,
  StepTimer? timer,
}) =>
    _finishLook(
      _renderLook(originalPath, edits, workPath: workPath, previewLongEdge: previewLongEdge, autoBasePath: autoBasePath, timer: timer),
      edits,
    );

/// See [renderLook].
cv.Mat renderLookFromClean(
  String cleanPreviewPath,
  PageEdits edits, {
  String? autoPath,
  StepTimer? timer,
}) =>
    _finishLook(_renderLookFromClean(cleanPreviewPath, edits, autoPath: autoPath, timer: timer), edits);

cv.Mat _finishLook(cv.Mat look, PageEdits edits) => _withoutFingers(withCleanBorder(look, edits), edits);

/// [autoFilter] of [work] ([autoFrom] when [cleaned]), read from [path] if
/// an earlier look wrote it.
cv.Mat _autoBase(cv.Mat work, String path, StepTimer? timer, {bool cleaned = false, String? cacheKey}) {
  if (File(path).existsSync()) {
    final m = cv.imread(path, flags: cv.IMREAD_COLOR);
    if (!m.isEmpty) {
      timer?.lap('load auto base (cached)');
      return m;
    }
    m.dispose();
  }
  // v1.5: the same Auto as export (text clean on plain paper).
  final auto = cleaned ? autoV3From(work, cacheKey: cacheKey) : _autoV3Filter(work);
  timer?.lap(cleaned ? 'auto' : 'auto base (denoise)');
  // Round 11c (A4): JPEG q95, not PNG; renamed so a half-written file is
  // never read.
  final tmp = '$path.part.jpg';
  writeJpeg(auto, tmp, quality: 95);
  File(tmp).renameSync(path);
  timer?.lap('save auto base');
  return auto;
}

/// Viewer caches in one decode: the processed page at [previewLongEdge] and
/// a thumbnail derived from it.
void renderPageCaches(
  String originalPath,
  PageEdits edits, {
  required String processedOut,
  required String thumbOut,
  required int previewLongEdge,
  required int thumbLongEdge,
  int quality = 90,
  int thumbQuality = 80,
}) {
  final out = renderEdits(originalPath, edits, maxLongEdge: previewLongEdge);
  final thumb = fitLongEdge(out, thumbLongEdge);
  try {
    File(processedOut).parent.createSync(recursive: true);
    writeJpeg(out, processedOut, quality: quality);
    File(thumbOut).parent.createSync(recursive: true);
    writeJpeg(thumb, thumbOut, quality: thumbQuality);
  } finally {
    disposeUnless(thumb, out);
    out.dispose();
  }
}

/// Writes JPEG (quality) or PNG, chosen by the file extension.
void writeJpeg(cv.Mat img, String path, {int quality = 90}) {
  final isPng = path.toLowerCase().endsWith('.png');
  final params = cv.VecI32.fromList(
    isPng
        ? [cv.IMWRITE_PNG_COMPRESSION, 3]
        : [cv.IMWRITE_JPEG_QUALITY, quality],
  );
  final ok = cv.imwrite(path, img, params: params);
  params.dispose();
  if (!ok) throw StateError('Could not write $path');
}

/// Round 11d, section E (R2-02 sizes): [page] with a white strip 4.8 % of
/// its width added underneath, and the footer badge ([badge], BGRA, the
/// height of its square) in it: the square 3.1 % of the width, right-aligned 3.8 %
/// of the width from the edge, centred in the strip (the A4 sizes, scaled
/// by the width, so it looks the same on every page). Returns a new Mat.
/// [inside] (round 11d, E2: a passport photo sheet keeps its paper size):
/// no strip is added; the badge goes in the sheet's own bottom strip,
/// which the layout keeps free.
cv.Mat stampFooter(cv.Mat page, cv.Mat badge, {bool inside = false}) {
  final strip = math.max(12, (page.cols * PageFooter.stripOfWidth).round());
  final cv.Mat out;
  final int top0;
  if (inside) {
    out = page.clone();
    top0 = page.rows - strip;
  } else {
    out = cv.Mat.fromScalar(page.rows + strip, page.cols, cv.MatType.CV_8UC3, cv.Scalar.all(255));
    final top = out.region(cv.Rect(0, 0, page.cols, page.rows));
    page.copyTo(top);
    top.dispose();
    top0 = page.rows;
  }
  var k = page.cols * PageFooter.squareOfWidth / badge.rows;
  var margin = (page.cols * PageFooter.rightOfWidth).round();
  // A very narrow page: shrink the badge to fit.
  if (badge.cols * k + 2 * margin > page.cols) {
    k = (page.cols - 2 * margin) / badge.cols;
    if (k <= 0) return out;
  }
  final fw = math.max(1, (badge.cols * k).round());
  final fh = math.max(1, (badge.rows * k).round());
  margin = math.min(margin, page.cols - fw);
  final x = page.cols - margin - fw;
  final y = top0 + ((strip - fh) / 2).round();
  final art = cv.resize(badge, (fw, fh), interpolation: k < 1 ? cv.INTER_AREA : cv.INTER_LINEAR);
  final ch = cv.split(art);
  final rgb = cv.merge(cv.VecMat.fromList([ch[0], ch[1], ch[2]]));
  final alpha = ch[3].convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
  final alpha3 = cv.merge(cv.VecMat.fromList([alpha, alpha, alpha]));
  final roi = out.region(cv.Rect(x, y, fw, fh));
  final bgF = roi.convertTo(cv.MatType.CV_32FC3);
  final fgF = rgb.convertTo(cv.MatType.CV_32FC3);
  final ones = cv.Mat.fromScalar(fh, fw, cv.MatType.CV_32FC3, cv.Scalar.all(1));
  final inv = cv.subtract(ones, alpha3);
  final a = cv.multiply(fgF, alpha3);
  final b = cv.multiply(bgF, inv);
  final sum = cv.add(a, b);
  final blended = sum.convertTo(cv.MatType.CV_8UC3);
  blended.copyTo(roi);
  for (final m in [art, ...ch, rgb, alpha, alpha3, roi, bgF, fgF, ones, inv, a, b, sum, blended]) {
    m.dispose();
  }
  return out;
}

/// Round 11, section F (Reduce size): one picture made as small as
/// [maxBytes]. [boxW] × [boxH] ([exact]: cover-cropped to exactly that
/// size; else fitted inside) or [longSide] set the pixel size; then the quality goes
/// down (JPEG / WebP 92 … 40) and, when the size may change, the long edge
/// by 15 % steps down to [minEdge]. Written to [out] in its extension's
/// format, without any metadata (no location). Returns its size and whether
/// it fits; when nothing fits, [out] is the smallest version.
({int bytes, bool fits}) reduceImage(
  String src,
  String out, {
  required int maxBytes,
  int? boxW,
  int? boxH,
  bool exact = false,
  int? longSide,
  int minEdge = 800,
}) {
  // Round 11c, D: decoded once, at 1/2 or 1/4 straight from the JPEG when
  // the chosen size is that much smaller (not for an exact cover-crop).
  final target = exact ? null : (longSide ?? (boxW != null && boxH != null ? math.max(boxW, boxH) : null));
  var img = target == null ? readUpright(src) : readUprightAtMost(src, target);
  try {
    if (boxW != null && boxH != null) {
      final sized = exact ? _cover(img, boxW, boxH) : _fitInside(img, boxW, boxH);
      disposeUnless(img, sized);
      img = sized;
    } else if (longSide != null) {
      final sized = fitLongEdge(img, longSide);
      disposeUnless(img, sized);
      img = sized;
    }
    final ext = out.split('.').last.toLowerCase();
    final png = ext == 'png';
    cv.VecI32 params(int q) => cv.VecI32.fromList(switch (ext) {
      'png' => [cv.IMWRITE_PNG_COMPRESSION, q],
      'webp' => [cv.IMWRITE_WEBP_QUALITY, q],
      _ => [cv.IMWRITE_JPEG_QUALITY, q],
    });
    Uint8List encode(cv.Mat m, int q) {
      final ps = params(q);
      final (ok, bytes) = cv.imencode('.$ext', m, params: ps);
      ps.dispose();
      if (!ok) throw StateError('Could not encode .$ext');
      return bytes;
    }

    // Round 11c, D: the best quality that fits, by binary search on 30–95
    // in memory (at most 7 encodes); the smallest tried when none fits.
    ({Uint8List bytes, bool fits}) search(cv.Mat m) {
      if (png) {
        final b = encode(m, 9);
        return (bytes: b, fits: b.length <= maxBytes);
      }
      var lo = 30;
      var hi = 95;
      Uint8List? fit;
      Uint8List? smallest;
      for (var i = 0; i < 7 && lo <= hi; i++) {
        final q = (lo + hi) ~/ 2;
        final b = encode(m, q);
        if (smallest == null || b.length < smallest.length) smallest = b;
        if (b.length <= maxBytes) {
          fit = b;
          lo = q + 1;
        } else {
          hi = q - 1;
        }
      }
      return fit != null ? (bytes: fit, fits: true) : (bytes: smallest!, fits: false);
    }

    Uint8List? best;
    var edge = math.max(img.cols, img.rows);
    final floor = exact ? edge : math.min(edge, minEdge);
    var current = img;
    while (true) {
      final r = search(current);
      if (best == null || r.bytes.length < best.length) best = r.bytes;
      if (r.fits) {
        if (!identical(current, img)) current.dispose();
        File(out).writeAsBytesSync(r.bytes, flush: true);
        return (bytes: r.bytes.length, fits: true);
      }
      if (exact || edge <= floor) break;
      edge = math.max(floor, (edge * 0.85).round());
      final next = fitLongEdge(img, edge);
      if (!identical(current, img)) current.dispose();
      current = next;
    }
    if (!identical(current, img)) current.dispose();
    File(out).writeAsBytesSync(best, flush: true);
    return (bytes: best.length, fits: false);
  } finally {
    img.dispose();
  }
}

/// Exactly [w] × [h], the centre kept (scaled to cover, then cropped).
cv.Mat _cover(cv.Mat src, int w, int h) {
  final s = math.max(w / src.cols, h / src.rows);
  final sw = math.max(w, (src.cols * s).round());
  final sh = math.max(h, (src.rows * s).round());
  final scaled = cv.resize(src, (sw, sh), interpolation: s < 1 ? cv.INTER_AREA : cv.INTER_CUBIC);
  final roi = scaled.region(cv.Rect((sw - w) ~/ 2, (sh - h) ~/ 2, w, h));
  final out = roi.clone();
  roi.dispose();
  scaled.dispose();
  return out;
}

/// Inside [w] × [h], the shape kept; never enlarged. [src] itself when it
/// already fits.
cv.Mat _fitInside(cv.Mat src, int w, int h) {
  final s = math.min(w / src.cols, h / src.rows);
  if (s >= 1) return src;
  return cv.resize(src, (math.max(1, (src.cols * s).round()), math.max(1, (src.rows * s).round())), interpolation: cv.INTER_AREA);
}

/// Round 10, P1-8: a passport photo sheet as one picture (for a photo shop
/// or WhatsApp) at [dpi]: white [paperW] × [paperH] mm paper, each of
/// [items] (mm) showing `photos[photoOf[i]]`, and the same dashed cut lines
/// as the PDF along every photo edge, across the gaps.
cv.Mat photoSheetImage({
  required List<cv.Mat> photos,
  required List<int> photoOf,
  required List<({double x, double y, double w, double h})> items,
  required double paperW,
  required double paperH,
  required bool cutLines,
  int dpi = 300,
}) {
  double px(double mm) => mm / 25.4 * dpi;
  final sheet = cv.Mat.fromScalar(px(paperH).round(), px(paperW).round(), cv.MatType.CV_8UC3, cv.Scalar.all(255));
  for (final (i, it) in items.indexed) {
    final photo = photos[(i < photoOf.length ? photoOf[i] : 0).clamp(0, photos.length - 1)];
    final x = px(it.x).round();
    final y = px(it.y).round();
    final w = math.min(px(it.w).round(), sheet.cols - x);
    final h = math.min(px(it.h).round(), sheet.rows - y);
    if (w <= 0 || h <= 0) continue;
    final sized = cv.resize(photo, (w, h), interpolation: cv.INTER_AREA);
    final roi = sheet.region(cv.Rect(x, y, w, h));
    sized.copyTo(roi);
    sized.dispose();
    roi.dispose();
  }
  if (cutLines && items.isNotEmpty) {
    final xs = {for (final it in items) ...[it.x, it.x + it.w]}.toList()..sort();
    final ys = {for (final it in items) ...[it.y, it.y + it.h]}.toList()..sort();
    // 8 pt past the outer photos, 3 pt dashes, 2 pt gaps, grey 500.
    final over = px(8 * 25.4 / 72);
    final dash = px(3 * 25.4 / 72);
    final gap = px(2 * 25.4 / 72);
    final grey = cv.Scalar.all(0x9E);
    final t = math.max(1, px(0.4 * 25.4 / 72).round());
    void dashed(double x1, double y1, double x2, double y2) {
      final len = math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));
      if (len == 0) return;
      final dx = (x2 - x1) / len;
      final dy = (y2 - y1) / len;
      for (var d = 0.0; d < len; d += dash + gap) {
        final e = math.min(d + dash, len);
        cv.line(sheet, cv.Point((x1 + dx * d).round(), (y1 + dy * d).round()), cv.Point((x1 + dx * e).round(), (y1 + dy * e).round()), grey, thickness: t);
      }
    }

    for (final x in xs) {
      dashed(px(x), px(ys.first) - over, px(x), px(ys.last) + over);
    }
    for (final y in ys) {
      dashed(px(xs.first) - over, px(y), px(xs.last) + over, px(y));
    }
  }
  return sheet;
}

// ---------------------------------------------------------------------------
// Pen marks (Update 2, U2-21) — port of the owner's
// tool/reference/flashdox_penmarks.py `remove_pen_marks()`. Runs on the
// colour base, after `base` and before the filter, only when the page's
// "Remove pen marks" switch is on.
// ---------------------------------------------------------------------------

const int kPenSatMin = 70; // HSV saturation: pen ink is clearly coloured
const int kPenValMax = 235; // near-white pixels (paper tint) are ignored
const double kPenChromaMin = 18; // Lab chroma sqrt(a² + b²)
const double kPenGrowFrac = 0.0025;
const double kPenStrokeMax = 0.0045; // wider components are kept
const double kPenMinAreaFrac = 0.000004;
const int kPenBgSmall = 600;
const double kPenFeatherSigma = 0.8;
const double kPenDropLo = 0.28; // brightest channel / paper at or below: black print
const double kPenDropHi = 0.42; // at or above: paper (the ink is dropped)

/// Blue and red ink: coloured enough, not near-white, with the hue of a
/// blue or red pen. 8-bit, 255 = ink.
cv.Mat _penMask(cv.Mat bgr) {
  final hsv = cv.cvtColor(bgr, cv.COLOR_BGR2HSV);
  cv.Mat range(int h0, int h1) => cv.inRangebyScalar(
    hsv,
    cv.Scalar(h0.toDouble(), kPenSatMin.toDouble(), 0, 0),
    cv.Scalar(h1.toDouble(), 255, kPenValMax.toDouble(), 0),
  );
  final blue = range(95, 135);
  final red1 = range(0, 10);
  final red2 = range(165, 180);
  hsv.dispose();
  final red = cv.bitwiseOR(red1, red2);
  final hue = cv.bitwiseOR(blue, red);
  for (final m in [blue, red1, red2, red]) {
    m.dispose();
  }
  // Lab chroma, a and b centred on 0.
  final lab = cv.cvtColor(bgr, cv.COLOR_BGR2Lab);
  final ch = cv.split(lab);
  lab.dispose();
  final a = ch[1].convertTo(cv.MatType.CV_32FC1, beta: -128);
  final b = ch[2].convertTo(cv.MatType.CV_32FC1, beta: -128);
  ch.dispose();
  final chroma = cv.magnitude(a, b);
  a.dispose();
  b.dispose();
  final (_, colouredF) = cv.threshold(chroma, kPenChromaMin - 1e-4, 255, cv.THRESH_BINARY);
  chroma.dispose();
  final coloured = colouredF.convertTo(cv.MatType.CV_8UC1);
  colouredF.dispose();
  final out = cv.bitwiseAND(hue, coloured);
  hue.dispose();
  coloured.dispose();
  return out;
}

/// Only components that look like pen strokes: their typical width (2 ×
/// the 90th percentile of the distance to their edge) is at most
/// [kPenStrokeMax] of the long side. Wider ones (logos, photos,
/// highlighter) stay on the page.
cv.Mat _keepThinComponents(cv.Mat mask, int longSide) {
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final n = cv.connectedComponentsWithStats(mask, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
  centroids.dispose();
  if (n <= 1) {
    labels.dispose();
    stats.dispose();
    return mask.clone();
  }
  final (dist, distLabels) = cv.distanceTransform(mask, cv.DIST_L2, 3, cv.DIST_LABEL_CCOMP);
  distLabels.dispose();
  final maxW = math.max(2.0, kPenStrokeMax * longSide);
  final total = mask.rows * mask.cols;
  final minArea = math.max(4, (kPenMinAreaFrac * total).toInt());
  final st = _statsOf(stats, n);
  stats.dispose();
  final lab = Int32List.fromList(labels.data.buffer.asInt32List(labels.data.offsetInBytes, total));
  labels.dispose();
  final dv = _floats(dist);
  dist.dispose();
  // Each component's distances, grouped (a counting sort by label).
  final start = Int32List(n + 1);
  for (var i = 1; i < n; i++) {
    start[i + 1] = start[i] + st[i * 5 + 4];
  }
  final fill = Int32List.fromList(start);
  final grouped = Float32List(start[n]);
  for (var i = 0; i < total; i++) {
    final l = lab[i];
    if (l > 0) grouped[fill[l]++] = dv[i];
  }
  final keep = List<bool>.filled(n, false);
  for (var i = 1; i < n; i++) {
    if (st[i * 5 + 4] < minArea) continue;
    final d = Float32List.sublistView(grouped, start[i], start[i + 1]);
    final width = 2.0 * _exactPercentile(Float32List.fromList(d), 90);
    keep[i] = width <= maxW;
  }
  final out = Uint8List(total);
  for (var i = 0; i < total; i++) {
    if (keep[lab[i]]) out[i] = 255;
  }
  return cv.Mat.fromList(mask.rows, mask.cols, cv.MatType.CV_8UC1, out);
}

/// The paper colour under the strokes, from a 600 px copy: a close removes
/// dark text and ink, a median smooths it. Float BGR, full size.
cv.Mat _penPaper(cv.Mat bgr) {
  final h = bgr.rows;
  final w = bgr.cols;
  final sc = kPenBgSmall / math.max(h, w);
  final small = cv.resize(bgr, (math.max(1, (w * sc).toInt()), math.max(1, (h * sc).toInt())), interpolation: cv.INTER_AREA);
  final k = math.max(3, _roundHalfEven(math.max(small.rows, small.cols) * 0.012) | 1);
  final el = cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k));
  final closed = _morph(small, cv.MORPH_CLOSE, el);
  el.dispose();
  small.dispose();
  final bg = cv.medianBlur(closed, math.min(k, 255));
  closed.dispose();
  final up = cv.resize(bg, (w, h), interpolation: cv.INTER_LINEAR);
  bg.dispose();
  final f = up.convertTo(cv.MatType.CV_32FC3);
  up.dispose();
  return f;
}

/// Reference `remove_pen_marks()`: blue and red ball-pen / gel-pen strokes
/// filled with the paper colour; black print a stroke crosses survives
/// ("colour drop-out": under coloured ink the brightest channel still shows
/// the paper, black print is dark in every channel). Returns a new image of
/// the same size and the number of ink pixels removed.
/// [img] with its pen marks removed when the page asks for it ([PageEdits.
/// penMarks]); else [img] itself. Never frees [img]. Logs `pen_marks`.
cv.Mat penMarksPass(cv.Mat img, PageEdits edits) {
  if (!edits.penMarks) return img;
  final sw = Stopwatch()..start();
  final (out, px) = removePenMarks(img);
  PerfLog.step('pen_marks', sw.elapsedMilliseconds, input: '${img.cols}x${img.rows}', output: 'pen_px=$px', isolate: 'worker');
  return out;
}

(cv.Mat, int) removePenMarks(cv.Mat bgr) {
  final h = bgr.rows;
  final w = bgr.cols;
  final longSide = math.max(h, w);
  final raw = _penMask(bgr);
  final ones = cv.Mat.ones(3, 3, cv.MatType.CV_8UC1);
  final joined = _morph(raw, cv.MORPH_CLOSE, ones); // join broken strokes
  ones.dispose();
  raw.dispose();
  final thin = _keepThinComponents(joined, longSide);
  joined.dispose();
  if (cv.countNonZero(thin) == 0) {
    thin.dispose();
    return (bgr.clone(), 0);
  }
  final g = math.max(1, _roundHalfEven(kPenGrowFrac * longSide));
  final el = cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * g + 1, 2 * g + 1));
  final mask = _dilate(thin, el);
  el.dispose();
  thin.dispose();
  final penPx = cv.countNonZero(mask);

  final bg = _penPaper(bgr);
  final src = bgr.convertTo(cv.MatType.CV_32FC3);
  // ratio = clip(max channel of the page / max channel of the paper, 0, 1)
  cv.Mat maxOf3(cv.Mat m) {
    final ch = cv.split(m);
    final ab = cv.max(ch[0], ch[1]);
    final abc = cv.max(ab, ch[2]);
    ab.dispose();
    ch.dispose();
    return abc;
  }

  final vmax = maxOf3(src);
  final bgMax0 = maxOf3(bg);
  final one = cv.Mat.fromScalar(h, w, cv.MatType.CV_32FC1, cv.Scalar.all(1));
  final bgMax = cv.max(bgMax0, one);
  bgMax0.dispose();
  final ratio0 = cv.divide(vmax, bgMax);
  vmax.dispose();
  bgMax.dispose();
  // t = clip((ratio − lo) / (hi − lo), 0, 1); keep = t²(3 − 2t)
  final tRaw = ratio0.convertTo(cv.MatType.CV_32FC1, alpha: 1 / (kPenDropHi - kPenDropLo), beta: -kPenDropLo / (kPenDropHi - kPenDropLo));
  ratio0.dispose(); // ratio's own clip to 0..1 is inside t's clip
  final t = _clip(tRaw, 0, 1);
  tRaw.dispose();
  final t2 = cv.multiply(t, t);
  final three = t.convertTo(cv.MatType.CV_32FC1, alpha: -2, beta: 3);
  final keep = cv.multiply(t2, three);
  for (final m in [t, t2, three]) {
    m.dispose();
  }
  final keep3 = cv.merge(cv.VecMat.fromList([keep, keep, keep]));
  keep.dispose();
  final fill = cv.multiply(bg, keep3);
  keep3.dispose();
  bg.dispose();
  // alpha = blur(mask / 255, σ 0.8); out = src · (1 − α) + fill · α
  final m01 = mask.convertTo(cv.MatType.CV_32FC1, alpha: 1 / 255);
  mask.dispose();
  final a1 = cv.gaussianBlur(m01, (0, 0), kPenFeatherSigma);
  m01.dispose();
  final alpha = cv.merge(cv.VecMat.fromList([a1, a1, a1]));
  a1.dispose();
  final diff = cv.subtract(fill, src);
  fill.dispose();
  final part = cv.multiply(diff, alpha);
  diff.dispose();
  alpha.dispose();
  final outF = cv.add(src, part);
  src.dispose();
  part.dispose();
  one.dispose();
  // np.clip(..., 0, 255).astype(uint8): truncates.
  final out = outF.convertTo(cv.MatType.CV_8UC3, beta: _trunc);
  outF.dispose();
  return (out, penPx);
}
