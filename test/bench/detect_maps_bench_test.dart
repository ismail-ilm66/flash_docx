import 'dart:io';

import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// Round 11l, P1-28: where detection's time goes on the edge fixtures.
/// Run with: flutter test test/bench/detect_maps_bench_test.dart --tags bench --run-skipped
void main() {
  test('detect trace on the edge fixtures', tags: ['bench'], () {
    final files = Directory('test/fixtures/edges').listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList()..sort((a, b) => a.path.compareTo(b.path));
    var maps = 0;
    for (final f in files) {
      final img = cv.imread(f.path);
      pipe.detectDocument(img, fillsFrame: false);
      pipe.detectDocument(img, fillsFrame: false); // warm
      final m = RegExp(r'maps=(\d+)ms').firstMatch(pipe.detectTrace);
      maps += int.parse(m?.group(1) ?? '0');
      img.dispose();
    }
    // ignore: avoid_print
    print('maps total ${files.length} photos: $maps ms');
  });
}
