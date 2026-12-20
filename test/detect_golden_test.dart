import 'dart:convert';
import 'dart:io';

import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;

/// R2-12: the app's page detection (v2 + R2-10 D) on the owner's 18 test
/// photos against the reference's golden file. Pass: every corner within 2 %
/// of the photo's width / height.
///
/// Two golden files, both from `flashdox_reference_r2_10.py golden`:
/// - `r2_12_golden_detect_r2_12.json`: our tool/reference copy, which
///   computes saturation and gradient magnitude itself (R2-12, `_sat`,
///   `_mag`), so it gives the same file on ARM and x86. Asserted.
/// - `r2_12_golden_detect.json`: the owner's run of the unchanged reference
///   on x86. OpenCV's own HSV and magnitude round differently on ARM (phones),
///   so the unchanged reference gives other quads there on 5 photos. Compared
///   and printed, not asserted.
///
/// The photos are private (passports, a form), so they live in
/// test/fixtures/private/r2_12/ (git-ignored); without them the test skips.
/// The stage values of this run are written to build/detect_golden_dart.json.
/// R2-16: v2 no longer decides any crop (test switch only); this keeps it
/// in step with the reference for that log.
void main() {
  final dir = Directory('test/fixtures/private/r2_12');
  final photos = dir.existsSync()
      ? (dir.listSync().whereType<File>().where((f) => f.path.endsWith('.jpeg')).toList()..sort((a, b) => a.path.compareTo(b.path)))
      : <File>[];
  if (photos.isEmpty) {
    test('detection golden photos', () {}, skip: 'no photos in test/fixtures/private/r2_12');
    return;
  }
  Map<String, dynamic> load(String name) => jsonDecode(File('test/fixtures/detect/$name').readAsStringSync()) as Map<String, dynamic>;
  final app = load('r2_12_golden_detect_r2_12.json');
  final owner = load('r2_12_golden_detect.json');
  final out = <String, Object?>{};
  const kDet = pipe.kDetectVersion;

  /// Largest corner difference (share of the photo), or null if one is none.
  double? maxDiff(List<List<double>>? a, Object? b) {
    if (a == null || b == null) return a == null && b == null ? 0 : null;
    var d = 0.0;
    for (final (i, c) in (b as List).indexed) {
      for (var k = 0; k < 2; k++) {
        final v = ((c as List)[k] as num).toDouble();
        if ((a[i][k] - v).abs() > d) d = (a[i][k] - v).abs();
      }
    }
    return d;
  }

  /// The first stage that differs (the golden file's order), for the report.
  String firstDiff(Map<String, Object?> mine, Map<String, dynamic> want) {
    for (final pass in ['pass1', 'pass2']) {
      final a = mine[pass] as Map<String, Object?>?;
      final b = want[pass] as Map<String, dynamic>?;
      if (a == null || b == null) {
        if ((a == null) != (b == null)) return '$pass ran in only one';
        continue;
      }
      for (final k in ['size', 'lines_h', 'lines_v', 'line_offsets_h', 'line_offsets_v', 'touches', 'ref_paper_L', 'top5']) {
        if (jsonEncode(a[k]) != jsonEncode(b[k])) {
          return '$pass.$k\n      app:  ${jsonEncode(a[k])}\n      want: ${jsonEncode(b[k])}';
        }
      }
    }
    return 'none';
  }

  final results = <String, (double?, double?)>{};
  for (final photo in photos) {
    final name = p.basename(photo.path);
    test(name, () {
      final img = cv.imread(photo.path);
      final r = pipe.detectPageV2(img, stages: true);
      img.dispose();
      final quad = r.quad == null ? null : [for (final pt in r.quad!.points) [pt.x, pt.y]];
      out[name] = {'quad': quad, 'score': r.score, 'pass': r.pass, 'ms': r.elapsed.inMilliseconds, 'stages': r.stages};
      final wantApp = app[name] as Map<String, dynamic>;
      final wantOwner = owner[name] as Map<String, dynamic>;
      final dApp = maxDiff(quad, wantApp['quad']);
      final dOwner = maxDiff(quad, wantOwner['quad']);
      results[name] = (dApp, dOwner);
      String f(double? d) => d == null ? 'none' : '${(d * 100).toStringAsFixed(1)} %';
      // ignore: avoid_print
      print(
        '$name: score ${r.score.toStringAsFixed(4)} (ref ${wantApp['score']}) pass ${r.pass} '
        '${r.elapsed.inMilliseconds} ms · vs ref ${f(dApp)} · vs owner ${f(dOwner)}',
      );
      if (dApp == null || dApp > 0.02) {
        // ignore: avoid_print
        print('   first stage that differs: ${firstDiff(r.stages!, wantApp['stages'] as Map<String, dynamic>)}');
      }
      expect(dApp, isNotNull, reason: 'found / not found differs from the reference');
      expect(dApp, lessThanOrEqualTo(0.02), reason: 'a corner is more than 2 % off the reference');
    });

    // R2-16 §1: the import decides with the old detection on the work copy;
    // v2 runs only with the test switch, and is logged, never used.
    test('$name: import path', () {
      final tmp = Directory.systemTemp.createTempSync('fd_golden');
      try {
        final src = photo.copySync(p.join(tmp.path, 'photo.jpg'));
        final r = pipe.ingest(src: src.path, previewOut: p.join(tmp.path, 'work.jpg'), previewLongEdge: 1000);
        // ignore: avoid_print
        print('$name import: ${r.detectLine}');
        expect(r.detectLine, contains('det=old'));
        expect(r.detectLine, isNot(contains('v2=')));
        final withV2 = pipe.ingest(src: src.path, previewOut: p.join(tmp.path, 'work2.jpg'), previewLongEdge: 1000, v2: true);
        expect(withV2.detectLine, contains('v2_quad='));
        expect(withV2.detectLine, contains('v2_ver=$kDet'));
        expect(withV2.detection.quad, r.detection.quad, reason: 'v2 must not change the crop');
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });
  }

  tearDownAll(() {
    Directory('build').createSync(recursive: true);
    File('build/detect_golden_dart.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(out));
    bool ok(double? d) => d != null && d <= 0.02;
    final appOk = results.values.where((r) => ok(r.$1)).length;
    final ownerOk = results.values.where((r) => ok(r.$2)).length;
    // ignore: avoid_print
    print('R2-12 golden: $appOk/${results.length} within 2 % of the reference (R2-12 copy); '
        "$ownerOk/${results.length} within 2 % of the owner's file");
  });
}
