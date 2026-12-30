import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// v1.5 Build 2.4.12: Colour boost is Auto's text clean with 1.35x the
/// colour: blue ink more colourful than Auto's, black text and white paper
/// as Auto's.
void main() {
  late bool before;
  setUp(() => before = DebugSwitches.textClean);
  tearDown(() => DebugSwitches.setTextClean(before));

  cv.Mat page() {
    // Off-white paper with black lines of text and a blue pen stroke.
    final m = cv.Mat.fromScalar(1600, 1130, cv.MatType.CV_8UC3, cv.Scalar(214, 222, 226));
    for (var y = 120; y < 1400; y += 60) {
      for (var x = 100; x < 1000; x += 34) {
        cv.rectangle(m, cv.Rect(x, y, 20, 4), cv.Scalar(40, 40, 40), thickness: -1);
        cv.rectangle(m, cv.Rect(x + 8, y - 16, 4, 20), cv.Scalar(40, 40, 40), thickness: -1);
      }
    }
    cv.line(m, cv.Point(150, 1480), cv.Point(900, 1500), cv.Scalar(170, 70, 30), thickness: 6);
    return m;
  }

  double sat(cv.Mat bgr, cv.Rect r) {
    final roi = bgr.region(r);
    final hsv = cv.cvtColor(roi, cv.COLOR_BGR2HSV);
    final ch = cv.split(hsv);
    final mask = cv.threshold(ch[1], 40, 255, cv.THRESH_BINARY).$2;
    final s = cv.mean(ch[1], mask: mask).val1;
    for (final x in [roi, hsv, ...ch, mask]) {
      x.dispose();
    }
    return s;
  }

  test('blue ink more colourful than Auto; text and paper as Auto', () {
    DebugSwitches.setTextClean(true);
    final dn = page();
    final auto = autoV3From(dn);
    final boost = colorBoostFrom(dn);
    final pen = cv.Rect(140, 1460, 780, 60);
    expect(sat(boost, pen), greaterThan(sat(auto, pen) * 1.08), reason: 'the pen stroke is more colourful');
    // Text block and paper: the same as Auto (neutral ink is not changed by colour).
    final text = cv.Rect(90, 100, 920, 1200);
    final a = auto.region(text);
    final b = boost.region(text);
    final diff = cv.absDiff(a, b);
    expect(cv.minMaxLoc(cv.cvtColor(diff, cv.COLOR_BGR2GRAY)).$2, lessThanOrEqualTo(3));
    for (final x in [dn, auto, boost, a, b, diff]) {
      x.dispose();
    }
  });

  test('with text_clean off: the R2 Colour boost', () {
    DebugSwitches.setTextClean(false);
    final dn = page();
    final r2 = autoFrom(dn, chroma: 1.35, protect: true);
    final boost = colorBoostFrom(dn);
    final diff = cv.absDiff(r2, boost);
    expect(cv.countNonZero(cv.cvtColor(diff, cv.COLOR_BGR2GRAY)), 0);
    for (final x in [dn, r2, boost, diff]) {
      x.dispose();
    }
  });
}
