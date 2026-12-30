import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// v1.5 Build 2.4.16 (owner's phone, 31 Dec): a dark coloured card is not
/// paper (gentle colour, no speckle), and a colourful printed box is a
/// picture (not the text clean).
void main() {
  late bool before;
  setUp(() => before = DebugSwitches.textClean);
  tearDown(() => DebugSwitches.setTextClean(before));

  cv.Mat card(cv.Scalar surface) {
    final m = cv.Mat.fromScalar(1000, 1500, cv.MatType.CV_8UC3, surface);
    // Gold print here and there.
    for (var i = 0; i < 12; i++) {
      cv.line(m, cv.Point(100 + i * 100, 120), cv.Point(160 + i * 100, 300), cv.Scalar(70, 160, 200), thickness: 4);
    }
    return m;
  }

  test('a dark green card is a dark coloured surface; dim grey paper and yellow paper are not', () {
    final green = card(cv.Scalar(60, 85, 35));
    final dimGrey = card(cv.Scalar(112, 115, 118));
    final yellow = card(cv.Scalar(150, 225, 235));
    expect(darkColouredSurface(green), isTrue);
    expect(darkColouredSurface(dimGrey), isFalse);
    expect(darkColouredSurface(yellow), isFalse);
    for (final m in [green, dimGrey, yellow]) {
      m.dispose();
    }
  });

  test('Auto keeps a dark green card dark green (gentle colour), not brightened into speckle', () {
    DebugSwitches.setTextClean(true);
    final green = card(cv.Scalar(60, 85, 35));
    final out = autoV3From(green);
    final m = cv.mean(out);
    // Still a dark green surface: mean well under paper white, green above blue and red.
    expect((m.val1 + m.val2 + m.val3) / 3, lessThan(140));
    expect(m.val2, greaterThan(m.val1));
    expect(m.val2, greaterThan(m.val3));
    green.dispose();
    out.dispose();
  });

  test('Build 2.4.18: the half-size paper fill behind pictures stays within a brightness level of the full-size fill', () {
    DebugSwitches.setTextClean(true);
    for (final name in ['box_colors_photo', 'box_headphones_photo']) {
      final img = cv.imread('test/fixtures/reference/${name}_warp.png');
      if (img.isEmpty) continue;
      final fast = autoFrom(img, protect: true);
      inpaintHalfSize = false;
      final exact = autoFrom(img, protect: true);
      inpaintHalfSize = true;
      final d = cv.absDiff(fast, exact);
      final gray = cv.cvtColor(d, cv.COLOR_BGR2GRAY);
      final m = cv.mean(d);
      expect((m.val1 + m.val2 + m.val3) / 3, lessThan(1.5), reason: name);
      // Nearly every pixel within 20 levels.
      final (_, far) = cv.threshold(gray, 20, 1, cv.THRESH_BINARY);
      expect(cv.countNonZero(far) / (img.rows * img.cols), lessThan(0.01), reason: name);
      for (final x in [img, fast, exact, d, gray, far]) {
        x.dispose();
      }
    }
  });
}
