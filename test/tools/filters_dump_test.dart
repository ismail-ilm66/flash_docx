@Tags(['screens'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// The app's page path on the owner's photos (test/fixtures/private/
/// filters_*, and the AI43 set cropped by the detector; git-ignored): crop at 1600 px, clean, the cleaned base as a
/// JPEG (q95, as the app keeps it), then each filter, written to
/// build/filters/. For looking at filter changes by eye:
///   flutter test test/tools/filters_dump_test.dart --tags screens --run-skipped
void main() {
  final root = Directory('test/fixtures/private');
  final cases = !root.existsSync()
      ? <String>[]
      : (root
              .listSync(recursive: true)
              .whereType<File>()
              .map((f) => f.path)
              .where((p) => p.contains('/filters_') && p.endsWith('_corners.json'))
              .toList()
            ..sort());
  // Photos without saved corners (the AI43 set): cropped where the app's
  // detector finds the page.
  final ai43 = Directory('test/fixtures/private/ai43');
  final detected = !ai43.existsSync()
      ? <String>[]
      : (ai43.listSync().whereType<File>().map((f) => f.path).where((p) => p.toLowerCase().endsWith('.jpg')).toList()..sort());
  test('dump filters', () {
    final out = Directory('build/filters')..createSync(recursive: true);
    final jobs = <(String, String, Quad?)>[
      for (final json in cases)
        () {
          final base = json.substring(0, json.length - '_corners.json'.length);
          final c = ((jsonDecode(File(json).readAsStringSync()) as Map)['corners'] as List)
              .map((p) => (p as List).cast<num>())
              .toList();
          Pt pt(int i) => Pt(c[i][0].toDouble(), c[i][1].toDouble());
          return (base.split('/').last, '${base}_scan_photo.jpg', Quad(tl: pt(0), tr: pt(1), br: pt(2), bl: pt(3)));
        }(),
      for (final photo in detected) ('ai43_${photo.split('/').last.split('.').first}', photo, null),
    ];
    for (final (name, photo, saved) in jobs) {
      var quad = saved;
      if (quad == null) {
        final full = pipe.readUprightForCrop(photo, null, 1600);
        quad = pipe.detectDocument(full).quad ?? Quad.full();
        full.dispose();
      }
      final edits = PageEdits(crop: quad);
      final img = pipe.readUprightForCrop(photo, edits.crop, 1600);
      final cropped = pipe.cropAndRotate(img, edits, maxLongEdge: 1600);
      final clean = pipe.cleanPage(cropped);
      final basePath = '${out.path}/${name}_base.jpg';
      pipe.writeJpeg(clean, basePath, quality: 95);
      final reread = cv.imread(basePath);
      // The current looks, then the old ones (text_clean_enabled off).
      for (final old in [false, true]) {
        DebugSwitches.textClean = !old;
        for (final f in [FilterType.auto, FilterType.fdMagic]) {
          final sw = Stopwatch()..start();
          final r = pipe.applyFilterFromClean(reread, f, cacheKey: '$basePath@${reread.cols}${old ? 'old' : ''}');
          // ignore: avoid_print
          print('$name ${f.name}${old ? '_old' : ''} ${r.cols}x${r.rows} ${sw.elapsedMilliseconds} ms');
          cv.imwrite('${out.path}/${name}_${f.name}${old ? '_old' : ''}.png', r);
          r.dispose();
        }
      }
      DebugSwitches.textClean = true;
      for (final m in [img, cropped, clean, reread]) {
        m.dispose();
      }
    }
  }, skip: cases.isEmpty && detected.isEmpty ? 'no photos in test/fixtures/private' : null);
}
