import 'dart:convert';
import 'dart:io';

import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// v1.4 B23-2: "FD Magic" against the reference `fd_magic_filter.py` on the
/// owner's 3 photos of 29 Dec: each photo (upright by its EXIF) warped to
/// 1700 × 2400 (INTER_CUBIC) at its corners, filtered, and compared with
/// the Python result: mean absolute difference ≤ 3. The photos are in
/// test/fixtures/private/fd_magic_29dec/ (git-ignored).
///
/// v1.5: FD Magic is the text-aware clean now (text_clean_golden_test); this
/// checks the 29 Dec filter that `text_clean_enabled` = false brings back.
void main() {
  setUp(() => DebugSwitches.textClean = false);
  tearDown(() => DebugSwitches.textClean = true);
  final dir = Directory('test/fixtures/private/fd_magic_29dec');
  final cases = dir.existsSync()
      ? (dir.listSync().whereType<File>().map((f) => f.path).where((p) => p.endsWith('_corners.json')).toList()..sort())
      : <String>[];
  if (cases.isEmpty) {
    test('FD Magic golden photos', () {}, skip: 'no photos in test/fixtures/private/fd_magic_29dec');
    return;
  }
  for (final json in cases) {
    final base = json.substring(0, json.length - '_corners.json'.length);
    final name = base.split('/').last;
    test('FD Magic matches the reference on $name (mean |Δ| ≤ 3)', () {
      final corners = ((jsonDecode(File(json).readAsStringSync()) as Map)['corners'] as List)
          .map((p) => (p as List).cast<num>())
          .toList();
      final img = cv.imread('${base}_scan_photo.jpg');
      final src = cv.VecPoint2f.fromList([for (final p in corners) cv.Point2f(p[0].toDouble() * img.cols, p[1].toDouble() * img.rows)]);
      final dst = cv.VecPoint2f.fromList([cv.Point2f(0, 0), cv.Point2f(1700, 0), cv.Point2f(1700, 2400), cv.Point2f(0, 2400)]);
      final m = cv.getPerspectiveTransform2f(src, dst);
      final warped = cv.warpPerspective(img, m, (1700, 2400), flags: cv.INTER_CUBIC);
      final sw = Stopwatch()..start();
      final out = pipe.applyFilter(warped, FilterType.fdMagic);
      final ms = sw.elapsedMilliseconds;
      final expected = cv.imread('${base}_expected_fd_magic.png');
      final diff = cv.absDiff(out, expected);
      final mean = cv.mean(diff);
      final mad = (mean.val1 + mean.val2 + mean.val3) / 3;
      // ignore: avoid_print
      print('[fd_magic golden] $name mean|Δ|=${mad.toStringAsFixed(3)} ms=$ms');
      expect(mad, lessThanOrEqualTo(3));
      for (final x in [img, m, warped, out, expected, diff]) {
        x.dispose();
      }
      src.dispose();
      dst.dispose();
    });
  }
}
