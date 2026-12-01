import 'dart:io';
import 'dart:math' as math;

import 'package:flash_dox/core/utils/exif_orientation.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;

/// Round 11j, P0-40: an imported picture becomes an upright JPEG original
/// of at most 3264 px, like a camera photo.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('import_original'));
  tearDown(() => tmp.deleteSync(recursive: true));

  String write(cv.Mat m, String name) {
    final path = p.join(tmp.path, name);
    cv.imwrite(path, m);
    m.dispose();
    return path;
  }

  test('a large JPEG is decoded reduced and shrunk to 3264 px', () {
    final src = write(cv.Mat.fromScalar(6000, 8000, cv.MatType.CV_8UC3, cv.Scalar.all(200)), 'big.jpg');
    final out = p.join(tmp.path, 'out.jpg');
    final r = pipe.importOriginal(src, out);
    expect((r.format, r.reduced, r.copied), ('jpeg', 2, false));
    final m = cv.imread(out);
    expect(math.max(m.cols, m.rows), 3264);
    m.dispose();
  });

  test('a small upright JPEG is kept byte for byte', () {
    final src = write(cv.Mat.fromScalar(1200, 1600, cv.MatType.CV_8UC3, cv.Scalar.all(90)), 'small.jpg');
    final out = p.join(tmp.path, 'out.jpg');
    expect(pipe.importOriginal(src, out).copied, isTrue);
    expect(File(out).readAsBytesSync(), File(src).readAsBytesSync());
  });

  test('a sideways JPEG comes out upright (the EXIF turn is in the pixels)', () {
    final src = write(cv.Mat.fromScalar(300, 400, cv.MatType.CV_8UC3, cv.Scalar.all(120)), 'side.jpg');
    writeJpegOrientation(src, 6);
    final out = p.join(tmp.path, 'out.jpg');
    final r = pipe.importOriginal(src, out);
    expect((r.exif, r.copied), (6, false));
    final m = cv.imread(out, flags: cv.IMREAD_IGNORE_ORIENTATION);
    expect((m.cols, m.rows), (300, 400));
    m.dispose();
    expect(readJpegOrientation(out), 1);
  });

  test('a transparent PNG screenshot is flattened onto white', () {
    final src = write(cv.Mat.fromScalar(100, 80, cv.MatType.CV_8UC4, cv.Scalar(0, 0, 0, 0)), 'shot.png');
    expect(pipe.imageFormat(src), 'png');
    final out = p.join(tmp.path, 'out.jpg');
    expect(pipe.importOriginal(src, out).format, 'png');
    final m = cv.imread(out);
    expect(m.atPixel(50, 40), everyElement(greaterThan(250)));
    m.dispose();
  });

  test('HEIC is recognised by its first bytes', () {
    final path = p.join(tmp.path, 'x.heic');
    File(path).writeAsBytesSync([0, 0, 0, 24, ...'ftypheic'.codeUnits, 0, 0, 0, 0]);
    expect(pipe.imageFormat(path), 'heic');
  });
}
