import 'dart:async';
import 'dart:isolate';

import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter/foundation.dart';
import 'package:opencv_dart/opencv.dart' as cv;

/// Round 11b, P0-15: the page outline while aiming. Each camera frame is
/// turned into a small colour picture (long side [liveSize]) while it is
/// read from YUV — the full frame is never converted or scaled — and sent
/// to one long-lived isolate running the reference `detect_live()`. Only
/// one frame is in flight; frames that arrive meanwhile are dropped.
class LivePageDetector {
  /// The reference `LIVE_SIZE`.
  static const int liveSize = 320;

  /// Round 11k, P0-42: one detector for the app's life, started once after
  /// Home is shown (the isolate and OpenCV in it), never per camera open.
  static final LivePageDetector shared = LivePageDetector();

  /// The isolate is up and OpenCV is loaded in it.
  bool get ready => _send != null;

  Future<void>? _starting;

  final _quads = StreamController<Quad?>.broadcast();
  Isolate? _isolate;
  SendPort? _send;
  ReceivePort? _recv;
  bool _busy = false;
  bool _closed = false;

  /// R2-13: a frame whose buffer doesn't fit its size (dropped, with why).
  void Function(String why)? onBadFrame;

  /// R2-13: a frame saved by the "Save live frame" switch (a PNG path).
  void Function(String path)? onFrameSaved;

  /// The page found in each frame looked at (normalised to the upright
  /// frame), or null when there is none.
  Stream<Quad?> get quads => _quads.stream;

  /// Upright size of the last frame sent (width, height).
  (int, int) frameSize = (180, 320);

  /// Starts the isolate (once; later calls join it).
  Future<void> start() => _starting ??= _start();

  /// A camera stopped using it: a frame still in flight no longer counts.
  void release() => _busy = false;

  Future<void> _start() async {
    if (_isolate != null || _closed) return;
    final recv = _recv = ReceivePort();
    final ready = Completer<SendPort>();
    recv.listen((msg) {
      if (msg is SendPort) {
        ready.complete(msg);
        return;
      }
      _busy = false;
      final m = msg as Map;
      final bad = m['bad'] as String?;
      final saved = m['saved'] as String?;
      if (bad != null) onBadFrame?.call(bad);
      if (saved != null) onFrameSaved?.call(saved);
      final q = m['q'] as List?;
      if (!_quads.isClosed) _quads.add(q == null ? null : _quadOf(q.cast<double>()));
    });
    _isolate = await Isolate.spawn(_main, recv.sendPort, debugName: 'live-outline');
    _send = await ready.future;
  }

  /// Offers a camera analysis frame (round 11c, B1: camerawesome's small
  /// stream, ~320 px): NV21 on Android ([nv21]), else BGRA. Dropped while
  /// the last one is still being looked at. [stride]: bytes per row of THIS
  /// buffer (R2-13: camerawesome's NV21 is packed, so its width, whatever
  /// the camera's own planes say). [rotation]: the clockwise turn to the
  /// portrait screen. [savePng]: also save the frame, converted and turned
  /// upright, there ("Save live frame").
  void offerFrame(
    Uint8List bytes, {
    required int w,
    required int h,
    required int stride,
    required bool nv21,
    required int rotation,
    String? savePng,
  }) {
    final send = _send;
    if (send == null || _busy || _closed || w < 16 || h < 16) return;
    _busy = true;
    sentAt.reset();
    sentAt.start();
    final turned = rotation % 180 == 90;
    frameSize = turned ? (h, w) : (w, h);
    send.send((TransferableTypedData.fromList([bytes]), w, h, stride, nv21, rotation, savePng));
  }

  /// Time since the frame in flight was sent (the `live_detect` step).
  final Stopwatch sentAt = Stopwatch();

  /// Stops for good: the isolate is killed (Done, ✕, background).
  Future<void> dispose() async {
    _closed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _send = null;
    _recv?.close();
    await _quads.close();
  }

  static Quad _quadOf(List<double> v) => Quad(tl: Pt(v[0], v[1]), tr: Pt(v[2], v[3]), br: Pt(v[4], v[5]), bl: Pt(v[6], v[7]));

}

void _main(SendPort reply) {
  // Round 11k: OpenCV is loaded here, before the first frame comes.
  cv.Mat.zeros(1, 1, cv.MatType.CV_8UC1).dispose();
  final port = ReceivePort();
  reply.send(port.sendPort);
  port.listen((msg) {
    final (data, w, h, stride, nv21, rotation, savePng) = msg as (TransferableTypedData, int, int, int, bool, int, String?);
    try {
      final q = detectRaw(data.materialize().asUint8List(), w, h, stride, nv21: nv21, rotation: rotation, savePng: savePng);
      reply.send({'q': q, 'saved': savePng});
    } on BadFrame catch (e) {
      reply.send({'bad': e.why});
    } catch (e) {
      reply.send(<String, Object?>{});
    }
  });
}

/// R2-13: a frame whose buffer can't hold the size it claims.
class BadFrame implements Exception {
  const BadFrame(this.why);
  final String why;

  @override
  String toString() => 'BadFrame($why)';
}

/// [detectFrame] on a raw analysis frame: NV21 (Y rows then interleaved
/// V/U rows, [stride] bytes each) or BGRA, converted by OpenCV.
///
/// R2-13: [stride] is taken as given, never guessed from the buffer's
/// length. camerawesome's NV21 comes from CameraX's `yuv_420_888toNv21`,
/// which packs the rows (stride = width) but sizes the array from the
/// camera's padded luma plane, so on a phone with padded rows (Redmi 10C)
/// the array is longer than 1.5 × w × h. The old guess (length ÷ rows)
/// then read every row a few bytes off: a sheared frame, and a slanted
/// strip for an outline. A buffer too short for [w], [h] and [stride]
/// throws [BadFrame].
@visibleForTesting
List<double>? detectRaw(Uint8List bytes, int w, int h, int stride, {required bool nv21, required int rotation, String? savePng}) {
  final cv.Mat bgr;
  if (nv21) {
    final rows = h + h ~/ 2;
    if (w.isOdd || h.isOdd) throw BadFrame('odd size ${w}x$h');
    if (stride < w) throw BadFrame('stride $stride < width $w');
    if (bytes.length < (rows - 1) * stride + w) throw BadFrame('bytes ${bytes.length} < ${(rows - 1) * stride + w} for ${w}x$h stride $stride');
    final all = cv.Mat.fromList(rows, stride, cv.MatType.CV_8UC1, _rows(bytes, rows, stride));
    final yuv = stride == w ? all : all.region(cv.Rect(0, 0, w, rows));
    bgr = cv.cvtColor(yuv, cv.COLOR_YUV2BGR_NV21);
    if (!identical(yuv, all)) yuv.dispose();
    all.dispose();
  } else {
    if (stride < w * 4) throw BadFrame('stride $stride < 4 × width $w');
    if (bytes.length < (h - 1) * stride + w * 4) throw BadFrame('bytes ${bytes.length} < ${(h - 1) * stride + w * 4} for ${w}x$h stride $stride');
    final all = cv.Mat.fromList(h, stride ~/ 4, cv.MatType.CV_8UC4, _rows(bytes, h, stride));
    final px = stride == w * 4 ? all : all.region(cv.Rect(0, 0, w, h));
    bgr = cv.cvtColor(px, cv.COLOR_BGRA2BGR);
    if (!identical(px, all)) px.dispose();
    all.dispose();
  }
  try {
    return _detectBgrMat(bgr, rotation, savePng: savePng);
  } finally {
    bgr.dispose();
  }
}

/// [rows] × [stride] bytes of [bytes]; the last row may end early (a
/// plane's last row has no padding), so it is filled up with zeros.
Uint8List _rows(Uint8List bytes, int rows, int stride) {
  final n = rows * stride;
  if (bytes.length >= n) return bytes.sublist(0, n);
  return Uint8List(n)..setRange(0, bytes.length, bytes);
}

/// The page in one small BGR frame turned upright by [rotation]: its
/// corners (TL, TR, BR, BL as normalised x / y pairs), or null.
@visibleForTesting
List<double>? detectFrame(Uint8List bgr, int w, int h, int rotation) {
  final m = cv.Mat.fromList(h, w, cv.MatType.CV_8UC3, bgr);
  try {
    return _detectBgrMat(m, rotation);
  } finally {
    m.dispose();
  }
}

List<double>? _detectBgrMat(cv.Mat m, int rotation, {String? savePng}) {
  final turned = switch (rotation % 360) {
    90 => cv.rotate(m, cv.ROTATE_90_CLOCKWISE),
    180 => cv.rotate(m, cv.ROTATE_180),
    270 => cv.rotate(m, cv.ROTATE_90_COUNTERCLOCKWISE),
    _ => m,
  };
  try {
    if (savePng != null) cv.imwrite(savePng, turned);
    final q = pipe.detectLive(turned);
    if (q == null) return null;
    return [for (final p in q.points) ...[p.x, p.y]];
  } finally {
    if (!identical(turned, m)) turned.dispose();
  }
}
