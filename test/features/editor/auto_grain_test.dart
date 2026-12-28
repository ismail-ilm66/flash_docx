import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// v1.4 B22-4 (reference `fd_auto_v3.py`): Auto measures the paper grain
/// and takes the soft path on grainy photos; tiny light-grey specks go
/// white, ink stays.
void main() {
  cv.Mat paper(double sigma, {int h = 400, int w = 300}) {
    final rnd = math.Random(7);
    double gauss() => math.sqrt(-2 * math.log(1 - rnd.nextDouble())) * math.cos(2 * math.pi * rnd.nextDouble());
    final f = Float32List(h * w * 3);
    for (var i = 0; i < h * w; i++) {
      final v = 255 * (1 + sigma * gauss());
      f[i * 3] = v;
      f[i * 3 + 1] = v;
      f[i * 3 + 2] = v;
    }
    return cv.Mat.fromList(h, w, cv.MatType.CV_32FC3, f);
  }

  test('paper grain: a clean page is under the soft line, a dim-room one over it', () {
    final clean = paper(0.004);
    final grainy = paper(0.04);
    final a = pipe.paperGrain(clean);
    final b = pipe.paperGrain(grainy);
    expect(a, lessThan(pipe.kGrainSoft));
    expect(b, greaterThan(pipe.kGrainSoft));
    expect(b, closeTo(0.04, 0.01), reason: 'MAD × 1.4826 is σ for Gaussian grain');
    clean.dispose();
    grainy.dispose();
  });

  test('specks: tiny light grey goes white; dark dots and bigger marks stay', () {
    final img = cv.Mat.zeros(400, 300, cv.MatType.CV_8UC3)..setTo(cv.Scalar.all(255));
    void box(int x, int y, int s, int v) => img.region(cv.Rect(x, y, s, s)).setTo(cv.Scalar.all(v.toDouble()));
    box(20, 20, 1, 200); // grain speck
    box(60, 20, 1, 170); // grain speck
    box(100, 20, 1, 60); // a full stop (dark): kept
    box(140, 20, 8, 200); // light but big (a faint mark): kept
    final n = pipe.removeLightSpecks(img);
    expect(n, 2);
    int at(int x, int y) => img.atPixel(y, x)[0].toInt();
    expect(at(20, 20), 255);
    expect(at(60, 20), 255);
    expect(at(100, 20), 60);
    expect(at(143, 23), 200);
    img.dispose();
  });
}
