import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/features/documents/domain/entities/enums.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flash_dox/features/scanner/domain/entities/capture_checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// v1.4 B11-3: a motion-blurred camera page is flagged, and Auto stays
/// gentle on it: smeared text turns grey, never into black blobs.
void main() {
  late cv.Mat sharp;
  late cv.Mat blurred;
  late cv.Mat partly;

  setUpAll(() {
    final photo = cv.imread('test/fixtures/edges/letter_page.jpg');
    // The page at the size ingest measures it (from a 1000 px work copy).
    sharp = pipe.fitLongEdge(photo, 900);
    photo.dispose();
    // Out of focus: what the brief's "deliberately blurred photo" is.
    blurred = cv.gaussianBlur(sharp, (0, 0), 2);
    // The right half smeared by a shaking hand (the user's "blurry
    // parts"): a diagonal 9 px streak.
    final smear = cv.Mat.zeros(9, 9, cv.MatType.CV_32FC1);
    for (var i = 0; i < 9; i++) {
      smear.set<double>(i, i, 1 / 9);
    }
    final half = sharp.cols ~/ 2;
    final right = sharp.region(cv.Rect(half, 0, sharp.cols - half, sharp.rows));
    final smeared = cv.filter2D(right, -1, smear);
    partly = sharp.clone();
    final dst = partly.region(cv.Rect(half, 0, sharp.cols - half, sharp.rows));
    smeared.copyTo(dst);
    for (final m in [smear, right, smeared, dst]) {
      m.dispose();
    }
  });

  tearDownAll(() {
    sharp.dispose();
    blurred.dispose();
    partly.dispose();
  });

  test('page sharpness: the sharp page passes, the out-of-focus one is blurry', () {
    final s = pipe.pageSharpness(sharp);
    final b = pipe.pageSharpness(blurred);
    printOnFailure('sharp=$s blurred=$b threshold=${CaptureChecks.blurThreshold}');
    expect(CaptureChecks.isBlurry(s), isFalse, reason: 'sharp=$s');
    expect(CaptureChecks.isBlurry(b), isTrue, reason: 'blurred=$b');
  });

  test('a page smeared on one side is caught by the region check', () {
    expect(pipe.blurryRegions(sharp), isEmpty);
    expect(pipe.blurryRegions(partly), isNotEmpty);
  });

  test('page sharpness never enlarges a small page', () {
    final small = pipe.fitLongEdge(sharp, 400);
    expect(pipe.pageSharpness(small), greaterThan(CaptureChecks.blurThreshold));
    small.dispose();
  });

  test('v1.4 B23-1: Auto is the same for every page (no soft path)', () {
    // v1.5: Auto is the text-aware clean after the denoise.
    final dn = pipe.denoise(sharp);
    final a = pipe.autoV3From(dn);
    final b = pipe.applyFilter(sharp, FilterType.auto);
    final d = cv.absDiff(a, b);
    expect(cv.minMaxLoc(d.reshape(1, d.rows)).$2, 0);
    for (final m in [dn, d, a, b]) {
      m.dispose();
    }
  });

  test('v1.5: text_clean_enabled off brings back the R2 Auto', () {
    DebugSwitches.textClean = false;
    addTearDown(() => DebugSwitches.textClean = true);
    final a = pipe.autoFilter(sharp, protect: true);
    final b = pipe.applyFilter(sharp, FilterType.auto);
    final d = cv.absDiff(a, b);
    expect(cv.minMaxLoc(d.reshape(1, d.rows)).$2, 0);
    for (final m in [d, a, b]) {
      m.dispose();
    }
  });
}
