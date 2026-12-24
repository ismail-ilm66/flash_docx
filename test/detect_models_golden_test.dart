import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/models/edge_models.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';

/// The macOS TFLite library that ships with tflite_flutter.
String tfliteForTests() {
  final cfg = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map<String, dynamic>;
  final pkg = (cfg['packages'] as List).cast<Map<String, dynamic>>().firstWhere((p) => p['name'] == 'tflite_flutter');
  final root = Uri.parse(pkg['rootUri'] as String);
  final dir = root.isAbsolute ? root.toFilePath() : File('.dart_tool/${root.path}').absolute.path;
  return '$dir/macos/libtensorflowlite_c-mac.dylib';
}

void loadModelsForTests() {
  EdgeModels.libraryOverride = tfliteForTests();
  EdgeModels.load(
    pathA: 'assets/models/fd_corners_a_lean224.tflite',
    pathB: 'assets/models/fd_corners_b_mnv2_256.tflite',
    library: EdgeModels.libraryOverride,
  );
}

/// v1.4 B2-1: both corner models on the 18 R2 photos, against
/// `fd_edge2.py golden` (golden_fd_edge2_18photos.json): each model's quad
/// within 0.5 % of the photo, and the same decision (`src`) on every photo.
/// The photos are in test/fixtures/private/r2_12/ (git-ignored); without
/// them the test skips.
void main() {
  final dir = Directory('test/fixtures/private/r2_12');
  final gold = jsonDecode(File('test/fixtures/detect/golden_fd_edge2_18photos.json').readAsStringSync()) as Map<String, dynamic>;
  if (!dir.existsSync() || !gold.keys.every((n) => File('${dir.path}/$n').existsSync())) {
    test('corner models golden photos', () {}, skip: 'no photos in test/fixtures/private/r2_12');
    return;
  }

  setUpAll(loadModelsForTests);

  /// Largest corner difference, as a share of the photo (0..1).
  double off(Quad q, List<dynamic> g) {
    var m = 0.0;
    for (final (i, p) in q.points.indexed) {
      final e = (g[i] as List).cast<num>();
      m = math.max(m, math.max((p.x - e[0]).abs(), (p.y - e[1]).abs()));
    }
    return m;
  }

  for (final name in gold.keys) {
    test(name, () {
      final g = gold[name] as Map<String, dynamic>;
      // The image ingest gives the models.
      final img = pipe.decodeForModels('${dir.path}/$name');
      final r = EdgeModels.detect(img, fallback: () => null);
      img.dispose();
      printOnFailure('[FD-DETECT] ${[for (final e in r.fields.entries) '${e.key}=${e.value}'].join(' ')}');
      expect(off(r.a.quad, g['quad_a'] as List), lessThanOrEqualTo(0.005), reason: 'model A');
      expect(off(r.b!.quad, g['quad_b'] as List), lessThanOrEqualTo(0.005), reason: 'model B');
      expect(r.a.score, closeTo((g['score_a'] as num).toDouble(), 0.01));
      expect(r.b!.score, closeTo((g['score_b'] as num).toDouble(), 0.01));
      expect(r.src.name, g['src']);
      if (r.src == ModelSrc.models) expect(off(r.quad!, g['quad'] as List), lessThanOrEqualTo(0.005), reason: 'mean quad');
    });
  }

  test('the decision rules (fd_edge2.py detect)', () {
    const square = Quad(tl: Pt(0.1, 0.1), tr: Pt(0.9, 0.1), br: Pt(0.9, 0.9), bl: Pt(0.1, 0.9));
    expect(EdgeModels.quadIou(square, square), 1);
    const shifted = Quad(tl: Pt(0.15, 0.1), tr: Pt(0.95, 0.1), br: Pt(0.95, 0.9), bl: Pt(0.15, 0.9));
    final iou = EdgeModels.quadIou(square, shifted);
    expect(iou, inInclusiveRange(0.85, 0.9));
  });
}
