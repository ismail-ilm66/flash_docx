import 'dart:convert';
import 'dart:io';

import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;

/// R2-10 A: Auto keeps colour areas (reference flashdox_reference_r2_10.py,
/// part D; outputs from `python3 tool/reference/dump_r2_10.py`). Synthetic
/// pages only: a crayon drawing (protected path) and a printed cover
/// (gentle path).
void main() {
  final refDir = Directory('test/fixtures/reference');

  ({double mean, int p99}) diff(cv.Mat a, cv.Mat b) {
    final d = cv.absDiff(a, b);
    final hist = List<int>.filled(256, 0);
    var sum = 0;
    for (final v in d.data) {
      hist[v]++;
      sum += v;
    }
    var acc = 0;
    var p99 = 0;
    for (var v = 0; v < 256; v++) {
      acc += hist[v];
      if (acc >= d.data.length * 0.99) {
        p99 = v;
        break;
      }
    }
    final n = d.data.length;
    d.dispose();
    return (mean: sum / n, p99: p99);
  }

  for (final name in ['synthetic_crayon', 'synthetic_cover']) {
    test('$name: the colour share, the path and Auto / Colour boost match the reference', () {
      final page = cv.imread(p.join(refDir.path, '${name}_page.png'));
      final meta = jsonDecode(File(p.join(refDir.path, '${name}_v2.json')).readAsStringSync()) as Map<String, dynamic>;
      final dn = pipe.denoise(page);
      expect(pipe.colourShare(dn), closeTo((meta['colour_share'] as num).toDouble(), 0.005));
      dn.dispose();
      for (final (suffix, chroma) in [('auto_v2', 1.10), ('boost_v2', 1.35)]) {
        final expected = cv.imread(p.join(refDir.path, '${name}_$suffix.png'));
        final got = pipe.autoFilter(page, chroma: chroma, protect: true);
        final d = diff(got, expected);
        // ignore: avoid_print
        print('$name $suffix: mean |Δ| ${d.mean.toStringAsFixed(2)}, p99 ${d.p99}');
        expect(d.mean, lessThan(0.3), reason: suffix);
        expect(d.p99, lessThanOrEqualTo(3), reason: suffix);
        got.dispose();
        expected.dispose();
      }
      page.dispose();
    });
  }

  test('a crayon fill keeps its colour; the paper turns white', () {
    final page = cv.imread(p.join(refDir.path, 'synthetic_crayon_page.png'));
    final before = pipe.autoFilter(page);
    final after = pipe.autoFilter(page, protect: true);
    double chromaAt(cv.Mat m, int x, int y, int r) {
      final roi = m.region(cv.Rect(x - r, y - r, 2 * r, 2 * r));
      final lab = cv.cvtColor(roi, cv.COLOR_BGR2Lab);
      final mean = cv.mean(lab);
      roi.dispose();
      lab.dispose();
      return (mean.val2 - 128).abs() + (mean.val3 - 128).abs();
    }
    // The pale peach fill (light crayon) at (520, 1180).
    expect(chromaAt(after, 520, 1180, 40), greaterThan(chromaAt(before, 520, 1180, 40) * 1.5));
    expect(after.atPixel(1350, 950)[1], greaterThan(245), reason: 'paper white');
    for (final m in [page, before, after]) {
      m.dispose();
    }
  });

  // R2-10 C (reference part E): skin-coloured print along an edge is not a
  // finger: a long, shallow band, and a floor of 16 % of the page.
  for (final name in ['synthetic_band', 'synthetic_floor']) {
    test('$name: no "Fingers found", as the reference', () {
      final page = cv.imread(p.join(refDir.path, '${name}_page.png'));
      final meta = jsonDecode(File(p.join(refDir.path, '${name}_v2.json')).readAsStringSync()) as Map<String, dynamic>;
      expect(meta['fingers'], isTrue, reason: 'round 12 took it for a finger');
      final mask = pipe.findFingers(page);
      expect(mask != null, meta['fingers_v2']);
      mask?.dispose();
      page.dispose();
    });
  }
}
