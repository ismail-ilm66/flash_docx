import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// Round 11f (reference "Round 12"): marks next to text are kept, lone
/// specks still go; coloured strips at the page edge are cleaned.
void main() {
  test('P0-30: a faint dot next to a letter stays, a lone one goes', () {
    const n = 1000;
    final l = cv.Mat.fromScalar(n, n, cv.MatType.CV_32FC1, cv.Scalar.all(100));
    // A letter stem, and a faint "i-dot" 5 px above it (within 0.6 % of the page).
    cv.rectangle(l, cv.Rect(500, 300, 4, 40), cv.Scalar.all(20), thickness: -1);
    cv.rectangle(l, cv.Rect(500, 290, 3, 3), cv.Scalar.all(70), thickness: -1);
    // A lone grey speck far from anything.
    cv.rectangle(l, cv.Rect(100, 800, 3, 3), cv.Scalar.all(70), thickness: -1);
    final chroma = cv.Mat.zeros(n, n, cv.MatType.CV_32FC1);
    final out = pipe.despeckleL(l, 1, chroma);
    expect(out.at<double>(291, 501), lessThan(80), reason: 'the i-dot is kept');
    expect(out.at<double>(801, 101), greaterThan(99), reason: 'the lone speck is gone');
    for (final m in [l, chroma, out]) {
      m.dispose();
    }
  });

  test('P1-19: a pale coloured strip along the edge is cleaned like a dark one', () {
    final page = cv.Mat.fromScalar(800, 600, cv.MatType.CV_8UC3, cv.Scalar(235, 240, 242));
    // A light pink bedsheet strip, 12 px wide, down the left edge: not dark.
    cv.rectangle(page, cv.Rect(0, 0, 12, 800), cv.Scalar(190, 150, 235), thickness: -1);
    // Text in the middle stays.
    cv.rectangle(page, cv.Rect(200, 300, 200, 6), cv.Scalar.all(30), thickness: -1);
    final out = pipe.cleanPageBorder(page);
    final strip = out.atPixel(400, 5);
    expect(strip[1], greaterThan(225), reason: 'strip painted with the paper colour');
    expect(out.atPixel(303, 300)[0], lessThan(60), reason: 'text kept');
    page.dispose();
    out.dispose();
  });
}
