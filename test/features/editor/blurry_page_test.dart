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

  /// Share of pixels darker than [level] (0..255 grey).
  double darkShare(cv.Mat bgr, int level) {
    final gray = cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
    final mask = cv.threshold(gray, level.toDouble(), 255, cv.THRESH_BINARY_INV).$2;
    final share = cv.countNonZero(mask) / (gray.rows * gray.cols);
    gray.dispose();
    mask.dispose();
    return share;
  }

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

  test('soft Auto on a smeared page: no black blobs, no extra sharpening', () {
    final normal = pipe.autoFilter(partly, protect: true);
    final soft = pipe.autoFilter(partly, protect: true, soft: true);
    final n = darkShare(normal, 40);
    final s = darkShare(soft, 40);
    printOnFailure('black share: normal=$n soft=$s');
    expect(s, lessThan(0.005), reason: 'soft leaves almost no near-black pixels');
    expect(s, lessThan(n / 20), reason: 'far softer than the normal Auto');
    // No unsharp: the soft result is no sharper than the normal one.
    expect(pipe.pageSharpness(soft), lessThan(pipe.pageSharpness(normal)));
    normal.dispose();
    soft.dispose();
  });

  test('a sharp page keeps the normal Auto (soft is opt-in)', () {
    final a = pipe.autoFilter(sharp, protect: true);
    final b = pipe.applyFilter(sharp, FilterType.auto);
    final d = cv.absDiff(a, b);
    expect(cv.minMaxLoc(d.reshape(1, d.rows)).$2, 0);
    d.dispose();
    a.dispose();
    b.dispose();
  });
}
