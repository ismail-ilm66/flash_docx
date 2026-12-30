import 'dart:io';

import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flash_dox/features/editor/data/opencv/text_clean.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// v1.5 P2-6/7/8: Auto and FD Magic (the text-aware clean) against the
/// reference `tool/reference/text_clean_v3.py` on cleaned bases of the
/// owner's 30 Dec pages, a blurred certificate and two AI43 forms: mean
/// |Δ| ≤ 0.5 per channel. In test/fixtures/private/text_clean_30dec/
/// (git-ignored): `<name>_base.jpg` and the Python results.
void main() {
  final dir = Directory('test/fixtures/private/text_clean_30dec');
  final bases = dir.existsSync()
      ? (dir.listSync().whereType<File>().map((f) => f.path).where((p) => p.endsWith('_base.jpg')).toList()..sort())
      : <String>[];
  if (bases.isEmpty) {
    test('text clean golden pages', () {}, skip: 'no pages in test/fixtures/private/text_clean_30dec');
    return;
  }
  double mad(cv.Mat a, cv.Mat b) {
    final d = cv.absDiff(a, b);
    final m = cv.mean(d);
    d.dispose();
    return (m.val1 + m.val2 + m.val3) / 3;
  }

  for (final path in bases) {
    final base = path.substring(0, path.length - '_base.jpg'.length);
    final name = base.split('/').last;
    for (final (look, file) in [(TextCleanLook.auto, 'auto'), (TextCleanLook.fdMagic, 'fd_magic')]) {
      test('${look.name} matches the reference on $name', () {
        final img = cv.imread(path);
        final out = textClean(img, look: look);
        final expected = cv.imread('${base}_expected_$file.png');
        final d = mad(out, expected);
        // ignore: avoid_print
        print('[text_clean golden] $name ${look.name} mean|Δ|=${d.toStringAsFixed(3)}');
        expect(d, lessThanOrEqualTo(0.5));
        for (final m in [img, out, expected]) {
          m.dispose();
        }
      });
    }
  }

  test('Auto on a text page goes through the text clean', () {
    final img = cv.imread(bases.first);
    final viaApp = pipe.applyFilterFromClean(img, FilterType.auto);
    // v1.5: shadows out first (the R2 Auto's step), then the text clean.
    final flat = pipe.shadowFreePage(img);
    final direct = textClean(flat);
    expect(mad(viaApp, direct), lessThan(0.01));
    for (final m in [img, viaApp, flat, direct]) {
      m.dispose();
    }
  });

  // Re-verification of 30 Dec: a photo of a card on stone and a product box
  // aren't plain paper; the ink tone turned faces and hands into blobs.
  final notPaper = (dir.listSync().whereType<File>().map((f) => f.path).where((p) => p.endsWith('_notpaper.jpg')).toList()..sort());
  for (final path in notPaper) {
    test('not plain paper keeps the old filters: ${path.split('/').last}', () {
      final img = cv.imread(path);
      final report = TextCleanReport();
      expect(textCleanIfPaper(img, report: report), isNull);
      expect(report.skipped, isTrue);
      final auto = pipe.applyFilterFromClean(img, FilterType.auto);
      final old = pipe.autoFrom(img, protect: true);
      expect(mad(auto, old), 0);
      for (final m in [img, auto, old]) {
        m.dispose();
      }
    });
  }

  test('Enhance shows the same Auto as export (auto base path)', () {
    final tmp = Directory.systemTemp.createTempSync('look');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final img = cv.imread(bases.first);
    final clean = '${tmp.path}/clean.jpg';
    cv.imwrite(clean, img);
    final reread = cv.imread(clean);
    const edits = PageEdits();
    final look = pipe.renderLookFromClean(clean, edits, autoPath: '${tmp.path}/auto.jpg');
    final export = pipe.applyFilterFromClean(reread, FilterType.auto);
    // withCleanBorder takes ownership of the export image.
    final finished = pipe.withCleanBorder(export, edits);
    expect(mad(look, finished), lessThan(0.01));
    for (final m in [img, reread, look, finished]) {
      m.dispose();
    }
  });
}
