import 'package:flash_dox/features/scanner/data/live_page_detector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// Round 11b, P0-15: `detect_live` on a small BGR camera frame.
void main() {
  /// A sensor frame (landscape, as the back camera delivers it) with a
  /// bright page on a dark table; the page is at x 0.2–0.8, y 0.15–0.85 of
  /// the upright (portrait) picture.
  (Uint8List, int, int) frame() {
    const w = 320;
    const h = 180;
    final px = Uint8List(w * h * 3)..fillRange(0, w * h * 3, 40);
    // Upright (portrait) frame is h x w after a 90° clockwise turn: the
    // sensor's column x is the upright row, its row y the upright column
    // (from the right).
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final uprightX = (h - 1 - y) / h;
        final uprightY = x / w;
        if (uprightX > 0.2 && uprightX < 0.8 && uprightY > 0.15 && uprightY < 0.85) px.fillRange((y * w + x) * 3, (y * w + x) * 3 + 3, 225);
      }
    }
    return (px, w, h);
  }

  test('a page in a sensor frame is found, upright', () {
    final (px, w, h) = frame();
    final q = detectFrame(px, w, h, 90);
    expect(q, isNotNull);
    // TL, TR, BR, BL of the upright page.
    final expected = [0.2, 0.15, 0.8, 0.15, 0.8, 0.85, 0.2, 0.85];
    for (var i = 0; i < 8; i++) {
      expect(q![i], closeTo(expected[i], 0.03), reason: 'value $i');
    }
  });

  test('round 11c, B1: the same page in an NV21 analysis frame (padded rows)', () {
    final (px, w, h) = frame();
    final bgr = cv.Mat.fromList(h, w, cv.MatType.CV_8UC3, px);
    final i420 = cv.cvtColor(bgr, cv.COLOR_BGR2YUV_I420);
    final d = i420.data;
    // I420 (Y, U, V planes) → NV21 (Y, then V U interleaved), each row
    // padded to a stride of 336 bytes as some phones deliver it.
    const stride = 336;
    final nv21 = Uint8List(stride * (h + h ~/ 2));
    for (var y = 0; y < h; y++) {
      nv21.setRange(y * stride, y * stride + w, d, y * w);
    }
    final uOff = w * h;
    final vOff = uOff + w * h ~/ 4;
    for (var y = 0; y < h ~/ 2; y++) {
      for (var x = 0; x < w ~/ 2; x++) {
        final o = (h + y) * stride + x * 2;
        nv21[o] = d[vOff + y * (w ~/ 2) + x];
        nv21[o + 1] = d[uOff + y * (w ~/ 2) + x];
      }
    }
    bgr.dispose();
    i420.dispose();
    final q = detectRaw(nv21, w, h, stride, nv21: true, rotation: 90);
    expect(q, isNotNull);
    final expected = [0.2, 0.15, 0.8, 0.15, 0.8, 0.85, 0.2, 0.85];
    for (var i = 0; i < 8; i++) {
      expect(q![i], closeTo(expected[i], 0.03), reason: 'value $i');
    }
  });

  /// NV21 (Y rows, then V U interleaved rows) of [px] (BGR, [w] × [h]),
  /// each row [stride] bytes, plus [tail] spare bytes at the end.
  Uint8List nv21Of(Uint8List px, int w, int h, {int? stride, int tail = 0}) {
    final st = stride ?? w;
    final bgr = cv.Mat.fromList(h, w, cv.MatType.CV_8UC3, px);
    final i420 = cv.cvtColor(bgr, cv.COLOR_BGR2YUV_I420);
    final d = i420.data;
    final out = Uint8List(st * (h + h ~/ 2) + tail);
    for (var y = 0; y < h; y++) {
      out.setRange(y * st, y * st + w, d, y * w);
    }
    final uOff = w * h;
    final vOff = uOff + w * h ~/ 4;
    for (var y = 0; y < h ~/ 2; y++) {
      for (var x = 0; x < w ~/ 2; x++) {
        final o = (h + y) * st + x * 2;
        out[o] = d[vOff + y * (w ~/ 2) + x];
        out[o + 1] = d[uOff + y * (w ~/ 2) + x];
      }
    }
    bgr.dispose();
    i420.dispose();
    return out;
  }

  const expectedPage = [0.2, 0.15, 0.8, 0.15, 0.8, 0.85, 0.2, 0.85];
  void expectPage(List<double>? q) {
    expect(q, isNotNull);
    for (var i = 0; i < 8; i++) {
      expect(q![i], closeTo(expectedPage[i], 0.03), reason: 'value $i');
    }
  }

  // R2-13: CameraX's yuv_420_888toNv21 packs the rows but sizes the array
  // from the camera's padded luma plane (Redmi 10C): spare bytes at the end.
  // Read with stride = width, the frame is the same as a clean one.
  test('R2-13: a packed NV21 frame with spare bytes at the end (CameraX, padded luma)', () {
    final (px, w, h) = frame();
    final clean = detectRaw(nv21Of(px, w, h), w, h, w, nv21: true, rotation: 90);
    expectPage(clean);
    final camerax = nv21Of(px, w, h, tail: 64 * (h - 1));
    final q = detectRaw(camerax, w, h, w, nv21: true, rotation: 90);
    expect(q, clean);
  });

  test('R2-13: an NV21 frame with every row padded (stride = w + 64)', () {
    final (px, w, h) = frame();
    final clean = detectRaw(nv21Of(px, w, h), w, h, w, nv21: true, rotation: 90);
    final padded = detectRaw(nv21Of(px, w, h, stride: w + 64), w, h, w + 64, nv21: true, rotation: 90);
    expect(padded, clean);
  });

  test('R2-13: a landscape frame turned 90° gives the same page as a portrait frame', () {
    final (px, w, h) = frame();
    final landscape = detectRaw(nv21Of(px, w, h), w, h, w, nv21: true, rotation: 90);
    // The same picture already upright: h × w.
    final m = cv.Mat.fromList(h, w, cv.MatType.CV_8UC3, px);
    final up = cv.rotate(m, cv.ROTATE_90_CLOCKWISE);
    final upright = Uint8List.fromList(up.data);
    m.dispose();
    up.dispose();
    final portrait = detectRaw(nv21Of(upright, h, w), h, w, h, nv21: true, rotation: 0);
    expectPage(portrait);
    for (var i = 0; i < 8; i++) {
      expect(landscape![i], closeTo(portrait![i], 0.01), reason: 'value $i');
    }
  });

  test('R2-13: a buffer too short for its size is a bad frame, not a guess', () {
    final (px, w, h) = frame();
    final short = nv21Of(px, w, h).sublist(0, w * h);
    expect(() => detectRaw(short, w, h, w, nv21: true, rotation: 90), throwsA(isA<BadFrame>()));
    expect(() => detectRaw(nv21Of(px, w, h), w, h, w - 2, nv21: true, rotation: 90), throwsA(isA<BadFrame>()));
  });

  test('a frame with only table (dark, coloured) has no page', () {
    final px = Uint8List(320 * 180 * 3);
    for (var i = 0; i < px.length; i += 3) {
      px
        ..[i] = 30
        ..[i + 1] = 60
        ..[i + 2] = 120;
    }
    expect(detectFrame(px, 320, 180, 90), isNull);
  });
}
