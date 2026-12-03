import 'dart:io';

import 'package:flash_dox/core/constants/sizes.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flash_dox/features/editor/data/services/opencv_image_processor.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;

/// Round 11j follow-up: where an imported page's time goes, step by step,
/// next to a camera shot's. Host timings (relative, not the phone's).
/// Run with: flutter test test/bench/import_bench_test.dart --tags bench --run-skipped
void main() {
  test('import vs camera, per page', tags: ['bench'], () {
    final tmp = Directory.systemTemp.createTempSync('import_bench');
    final sample = cv.imread('store/sample_docs/lease1.jpg');
    String photo(int w, int h, String name) {
      final big = cv.resize(sample, (w, h), interpolation: cv.INTER_CUBIC);
      final out = p.join(tmp.path, name);
      pipe.writeJpeg(big, out, quality: 92);
      big.dispose();
      return out;
    }

    final g12 = photo(3000, 4000, 'gallery12.jpg');
    final g50 = photo(6120, 8160, 'gallery50.jpg');
    final cam = photo(2448, 3264, 'camera8.jpg');
    sample.dispose();

    int ms(void Function() f) {
      final sw = Stopwatch()..start();
      f();
      return sw.elapsedMilliseconds;
    }

    final rows = <String, int>{};
    for (final (name, src) in [('gallery 12 MP', g12), ('gallery 50 MP', g50)]) {
      final orig = p.join(tmp.path, '$name.orig.jpg');
      rows['$name: importOriginal'] = ms(() => pipe.importOriginal(src, orig));
      late IngestResult r;
      rows['$name: ingest (full detect)'] = ms(() => r = ingestInIsolate(IngestMsg(orig, p.join(tmp.path, '$name.work.jpg'), null, null)));
      final edits = PageEdits(crop: r.quad ?? Quad.full(), filter: FilterType.auto);
      final base = p.join(tmp.path, '$name.base.jpg');
      rows['$name: clean base 1600'] = ms(() => cleanBaseInIsolate(CleanBaseMsg(orig, edits, 1600, base, p.join(tmp.path, '$name.prev.jpg'))));
      rows['$name: finish 1600'] = ms(
        () => finishInIsolate(FinishMsg(base, edits, 1600, Limits.standardJpegQuality, p.join(tmp.path, '$name.exp.jpg'), p.join(tmp.path, '$name.th.jpg'), p.join(tmp.path, '$name.look.jpg'))),
      );
    }
    // A camera shot: no import step; ingest refines the live outline.
    late IngestResult r;
    final first = ingestInIsolate(IngestMsg(cam, p.join(tmp.path, 'c0.jpg'), null, null));
    final live = first.quad;
    rows['camera 8 MP: ingest (live outline)'] = ms(
      () => r = ingestInIsolate(
        IngestMsg(cam, p.join(tmp.path, 'c.work.jpg'), null, null, const CaptureMeta(sensorOrientation: 90, deviceTurns: 0, frontCamera: false, liveLocked: true), null, live),
      ),
    );
    rows['camera 8 MP: ingest (full detect)'] = ms(() => ingestInIsolate(IngestMsg(cam, p.join(tmp.path, 'c2.work.jpg'), null, null)));
    expect(r.quad, isNotNull);
    for (final e in rows.entries) {
      // ignore: avoid_print
      print('${e.key.padRight(40)} ${'${e.value}'.padLeft(6)} ms');
    }
    tmp.deleteSync(recursive: true);
  });
}
