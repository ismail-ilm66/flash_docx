import 'dart:io';
import 'dart:math' as math;

import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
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

  // R2-13, Step 4: a live outline from a badly read frame (the Redmi 10C's
  // strip) must not become the photo's crop.
  test('R2-13: ingest keeps a live outline only when the photo agrees', () {
    final dir = Directory.systemTemp.createTempSync('fd_live');
    addTearDown(() => dir.deleteSync(recursive: true));
    final img = photo();
    final src = '${dir.path}/photo.jpg';
    cv.imwrite(src, img);
    img.dispose();
    // Sensor 0: the landscape test photo is kept as it is.
    const meta = CaptureMeta(sensorOrientation: 0, deviceTurns: 0, liveLocked: true);
    final good = pipe.ingest(src: src, previewOut: '${dir.path}/a.jpg', previewLongEdge: 1000, capture: meta, live: truth);
    expect(good.detection.strategy, 'live outline, refined');
    const strip = Quad(tl: Pt(0.86, 0.05), tr: Pt(0.99, 0.02), br: Pt(0.97, 0.95), bl: Pt(0.84, 0.97));
    final bad = pipe.ingest(src: src, previewOut: '${dir.path}/b.jpg', previewLongEdge: 1000, capture: meta, live: strip);
    expect(bad.detection.strategy, isNot('live outline, refined'));
    expect(worst(bad.detection.quad!, truth), lessThan(12), reason: "the photo's own detection");
  });

  test('R2-13: quadIoU', () {
    expect(pipe.quadIoU(truth, truth), closeTo(1, 1e-9));
    const left = Quad(tl: Pt(0, 0), tr: Pt(0.5, 0), br: Pt(0.5, 1), bl: Pt(0, 1));
    const half = Quad(tl: Pt(0.25, 0), tr: Pt(0.75, 0), br: Pt(0.75, 1), bl: Pt(0.25, 1));
    expect(pipe.quadIoU(left, half), closeTo(1 / 3, 0.02));
  });
}
