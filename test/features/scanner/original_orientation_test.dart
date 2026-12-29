import 'dart:io';

import 'package:flash_dox/core/utils/exif_orientation.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// v1.4 B23-8: "Save original photos" copies carry the tag that shows them
/// upright (the same turn ingest makes), so a gallery shows them the right
/// way up. The owner's copies had no tag and looked sideways.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('orig_tag'));
  tearDown(() => dir.deleteSync(recursive: true));

  String jpeg(int w, int h, {int? tag}) {
    final m = cv.Mat.zeros(h, w, cv.MatType.CV_8UC3);
    final (_, bytes) = cv.imencode('.jpg', m);
    m.dispose();
    final f = File('${dir.path}/${w}x${h}_${tag ?? 0}.jpg')..writeAsBytesSync(bytes);
    if (tag != null) writeJpegOrientation(f.path, tag);
    return f.path;
  }

  const upright = CaptureMeta(sensorOrientation: 90, deviceTurns: 0);

  test('untagged landscape sensor frame, phone upright: tag 6 (turn right)', () {
    expect(originalOrientationTag(jpeg(40, 30), upright), 6);
  });

  test("the camera's own tag is kept when it already says how to turn", () {
    expect(originalOrientationTag(jpeg(40, 30, tag: 6), upright), 6);
  });

  test('untagged, phone held on its side: the device turn is added', () {
    expect(originalOrientationTag(jpeg(40, 30), const CaptureMeta(sensorOrientation: 90, deviceTurns: 1)), 3);
  });

  test('a phone that already saved portrait pixels: tag 1', () {
    expect(originalOrientationTag(jpeg(30, 40), upright), 1);
  });

  test('not a JPEG: no tag', () {
    final f = File('${dir.path}/x.jpg')..writeAsStringSync('nope');
    expect(originalOrientationTag(f.path, upright), isNull);
  });

  test('orientationForTurns / exifTurns round trip', () {
    for (var t = 0; t < 4; t++) {
      expect(exifTurns(orientationForTurns(t)), t);
    }
    expect(orientationForTurns(-1), 8);
    expect(orientationForTurns(5), 6);
  });
}
