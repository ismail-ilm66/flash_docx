import 'dart:io';
import 'dart:ui';

import 'package:flash_dox/core/utils/exif_orientation.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flash_dox/features/scanner/presentation/widgets/preview_geometry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;

/// v1.5 P1-3/4: the photo keeps exactly what the preview showed: its
/// middle, of the preview box's shape, in the camera's portrait view.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('shown'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// A portrait 300 × 400 picture: red bands on the left and right 15 %,
  /// a black square in the middle, white elsewhere.
  cv.Mat portrait() {
    final m = cv.Mat.fromScalar(400, 300, cv.MatType.CV_8UC3, cv.Scalar(255, 255, 255));
    cv.rectangle(m, cv.Rect(0, 0, 45, 400), cv.Scalar(0, 0, 255), thickness: -1);
    cv.rectangle(m, cv.Rect(255, 0, 45, 400), cv.Scalar(0, 0, 255), thickness: -1);
    cv.rectangle(m, cv.Rect(140, 190, 20, 20), cv.Scalar(0, 0, 0), thickness: -1);
    return m;
  }

  void expectShown(String path) {
    final out = cv.imread(path, flags: cv.IMREAD_COLOR | cv.IMREAD_IGNORE_ORIENTATION);
    // Box 0.5 wide per 1 tall: 200 × 400 of the 300 × 400 view, centred.
    expect((out.cols, out.rows), (200, 400));
    expect(readJpegOrientation(path), lessThanOrEqualTo(1));
    // The red bands (outside what was shown) are gone; the square is centred.
    final left = out.atPixel(200, 10); // (row, col)
    final right = out.atPixel(200, 189);
    expect(left[2] - left[1], lessThan(40), reason: 'no red band on the left');
    expect(right[2] - right[1], lessThan(40), reason: 'no red band on the right');
    final mid = out.atPixel(200, 100);
    expect(mid[0] + mid[1] + mid[2], lessThan(120), reason: 'the middle square stays in the middle');
    out.dispose();
  }

  const meta = CaptureMeta(sensorOrientation: 90, deviceTurns: 0, shownAspect: 0.5);

  test('a portrait photo is cut to the shown middle', () {
    final path = p.join(tmp.path, 'a.jpg');
    final m = portrait();
    cv.imwrite(path, m);
    m.dispose();
    expect(pipe.cropToShown(path, meta), '300x400>200x400');
    expectShown(path);
  });

  test('a landscape file tagged 6 (CameraX) is cut in its portrait view', () {
    final path = p.join(tmp.path, 'b.jpg');
    final m = portrait();
    // Stored as the sensor sees it: turned 90° counter-clockwise, tag 6.
    final stored = cv.rotate(m, cv.ROTATE_90_COUNTERCLOCKWISE);
    cv.imwrite(path, stored);
    writeJpegOrientation(path, 6);
    m.dispose();
    stored.dispose();
    expect(pipe.cropToShown(path, meta), '300x400>200x400');
    expectShown(path);
  });

  test('no aspect, or the same shape: the photo is not touched', () {
    final path = p.join(tmp.path, 'c.jpg');
    final m = portrait();
    cv.imwrite(path, m);
    m.dispose();
    final before = File(path).readAsBytesSync();
    expect(pipe.cropToShown(path, const CaptureMeta(sensorOrientation: 90, deviceTurns: 0)), isNull);
    expect(pipe.cropToShown(path, const CaptureMeta(sensorOrientation: 90, deviceTurns: 0, shownAspect: 0.75)), isNull);
    expect(File(path).readAsBytesSync(), before);
  });

  test('the live outline and guide go into the shown part', () {
    // A phone box 384 × 678 over a 3:4 photo: the middle 75.5 % of its width.
    final part = PreviewGeometry.shownPart(photoAspect: 0.75, viewport: const Size(384, 678));
    expect(part.top, 0);
    expect(part.height, 1);
    expect(part.left, closeTo(0.1224, 1e-3));
    expect(part.width, closeTo(0.7552, 1e-3));
    // A page centred on screen is centred in the cut photo.
    const q = Quad(tl: Pt(0.3, 0.2), tr: Pt(0.7, 0.2), br: Pt(0.7, 0.8), bl: Pt(0.3, 0.8));
    final m = PreviewGeometry.intoPart(q, part);
    expect((m.tl.x + m.tr.x) / 2, closeTo(0.5, 1e-9));
    expect(PreviewGeometry.insidePart(q, part), isTrue);
    const off = Quad(tl: Pt(0.02, 0.2), tr: Pt(0.7, 0.2), br: Pt(0.7, 0.8), bl: Pt(0.02, 0.8));
    expect(PreviewGeometry.insidePart(off, part), isFalse);
  });
}
