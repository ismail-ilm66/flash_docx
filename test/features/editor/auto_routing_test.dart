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
}
