import 'dart:math' as math;

import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// Round 11h, P0-37: a steady live outline is refined onto the page's real
/// edges instead of running the full detector.
void main() {
  // A white page on a dark table, slightly turned (1000 × 750 photo).
  const truth = Quad(tl: Pt(0.22, 0.12), tr: Pt(0.80, 0.15), br: Pt(0.78, 0.90), bl: Pt(0.20, 0.87));

  cv.Mat photo() {
    final img = cv.Mat.zeros(750, 1000, cv.MatType.CV_8UC3)..setTo(cv.Scalar(60, 55, 50));
    final pts = cv.VecVecPoint.fromList([
      [for (final p in truth.points) cv.Point((p.x * 1000).round(), (p.y * 750).round())],
    ]);
    cv.fillPoly(img, pts, cv.Scalar.all(235));
    pts.dispose();
    return img;
  }

  double worst(Quad a, Quad b) {
    var d = 0.0;
    for (var i = 0; i < 4; i++) {
      final dx = (a.points[i].x - b.points[i].x) * 1000;
      final dy = (a.points[i].y - b.points[i].y) * 750;
      d = math.max(d, math.sqrt(dx * dx + dy * dy));
    }
    return d;
  }

  test('live corners 2 % off land on the real corners', () {
    final img = photo();
    addTearDown(img.dispose);
    final live = Quad(
      tl: Pt(truth.tl.x - 0.015, truth.tl.y + 0.02),
      tr: Pt(truth.tr.x + 0.02, truth.tr.y - 0.01),
      br: Pt(truth.br.x - 0.01, truth.br.y + 0.015),
      bl: Pt(truth.bl.x + 0.015, truth.bl.y - 0.02),
    );
    final r = pipe.refineQuad(img, live);
    expect(r, isNotNull);
    expect(worst(live, truth), greaterThan(15));
    expect(worst(r!, truth), lessThan(6), reason: 'within a few pixels of the page corners');
  });

  test('no page edge near the outline: the live corners are kept', () {
    final img = cv.Mat.zeros(750, 1000, cv.MatType.CV_8UC3)..setTo(cv.Scalar.all(120));
    addTearDown(img.dispose);
    final r = pipe.refineQuad(img, truth);
    expect(r == null || worst(r, truth) < 2, isTrue);
  });

}
