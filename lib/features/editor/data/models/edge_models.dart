import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/quad_shape.dart';
import 'package:opencv_dart/opencv.dart' as cv;
// The package's generated C bindings: its own `Interpreter` opens the
// library from a fixed path (inside the Flutter SDK on macOS), so the
// golden test couldn't run the app's code. These take the library we open.
// ignore: implementation_imports
import 'package:tflite_flutter/src/bindings/tensorflow_lite_bindings_generated.dart';

/// v1.4 B2-1 (V14-D2): page corners from two small models, port of
/// `detect()` in `fd_edge2.py`. Used by Flash Magic only (and by normal
/// scanning when Remote Config `edge_model_normal_flow` is on). Runs in the
/// heavy worker isolate; the models are loaded there once, on first use.
abstract final class EdgeModels {
  /// sigmoid(score_logit) of each model.
  static const double scoreMin = 0.5;

  /// IoU of the two quads on a 128 × 128 grid (0.96 after the owner's
  /// 22 Dec test of 43 photos).
  static const double agreeIou = 0.96;

  static const int sizeA = 224;
  static const int sizeB = 256;

  static TensorFlowLiteBindings? _lib;
  static CornerModel? _a;
  static CornerModel? _b;

  /// Loads the runtime and the models (once per isolate). [library] is the
  /// TFLite C library: Android's `libtensorflowlite_jni.so` by default;
  /// tests pass the macOS one.
  static void load({required String pathA, required String pathB, String? library}) {
    final lib = _lib ??= TensorFlowLiteBindings(ffi.DynamicLibrary.open(library ?? 'libtensorflowlite_jni.so'));
    _a ??= CornerModel(lib, pathA, sizeA);
    _b ??= CornerModel(lib, pathB, sizeB);
  }

  static bool get loaded => _a != null && _b != null;

  /// Tests: the TFLite C library to open instead of Android's.
  static String? libraryOverride;

  /// The decision for one page (`detect()` in fd_edge2.py). [bgr] is the
  /// upright photo at full size, as the reference reads it; [fallback] is
  /// the classic detection, run only when the models don't agree. [onlyA]:
  /// a phone too slow for both (B2-1 time limit: "model A + classic") takes
  /// A's quad when its score passes and the shape is sane, else the
  /// classic detection.
  static ModelDecision detect(cv.Mat bgr, {required Quad? Function() fallback, bool onlyA = false}) {
    final a = _a!.run(bgr);
    final b = onlyA ? null : _b!.run(bgr);
    final w = bgr.cols.toDouble();
    final h = bgr.rows.toDouble();
    if (b == null) {
      final ok = a.score >= scoreMin && quadSaneOn(a.quad, w, h);
      return ok
          ? ModelDecision(src: ModelSrc.models, quad: a.quad, a: a, b: null, iou: 0)
          : ModelDecision(src: ModelSrc.fallback, quad: fallback(), a: a, b: null, iou: 0);
    }
    final iou = quadIou(a.quad, b.quad);
    final mean = Quad(
      tl: _mid(a.quad.tl, b.quad.tl),
      tr: _mid(a.quad.tr, b.quad.tr),
      br: _mid(a.quad.br, b.quad.br),
      bl: _mid(a.quad.bl, b.quad.bl),
    );
    final agree = a.score >= scoreMin && b.score >= scoreMin && iou >= agreeIou && quadSaneOn(mean, w, h);
    return agree
        ? ModelDecision(src: ModelSrc.models, quad: mean, a: a, b: b, iou: iou)
        : ModelDecision(src: ModelSrc.fallback, quad: fallback(), a: a, b: b, iou: iou);
  }

  static Pt _mid(Pt p, Pt q) => Pt((p.x + q.x) / 2, (p.y + q.y) / 2);

  /// IoU of two quads (fractions), filled on an [n] × [n] grid as the
  /// reference does (corners clipped to 0..1, × (n − 1), rounded half to
  /// even like numpy).
  static double quadIou(Quad a, Quad b, {int n = 128}) {
    cv.Mat mask(Quad q) {
      final m = cv.Mat.zeros(n, n, cv.MatType.CV_8UC1);
      final pts = cv.VecVecPoint.fromList([
        [for (final p in q.points) cv.Point(_roundEven(p.x.clamp(0.0, 1.0) * (n - 1)), _roundEven(p.y.clamp(0.0, 1.0) * (n - 1)))],
      ]);
      cv.fillPoly(m, pts, cv.Scalar.all(1));
      pts.dispose();
      return m;
    }

    final m1 = mask(a);
    final m2 = mask(b);
    final and = cv.bitwiseAND(m1, m2);
    final or = cv.bitwiseOR(m1, m2);
    final u = cv.countNonZero(or);
    final i = cv.countNonZero(and);
    for (final m in [m1, m2, and, or]) {
      m.dispose();
    }
    return u == 0 ? 0 : i / u;
  }

  static int _roundEven(double v) {
    final f = v.floorToDouble();
    final d = v - f;
    if (d > 0.5) return f.toInt() + 1;
    if (d < 0.5) return f.toInt();
    return f.toInt().isEven ? f.toInt() : f.toInt() + 1;
  }
}

enum ModelSrc { models, fallback }

/// One model's answer: corners (fractions of the photo, TL TR BR BL), its
/// score (0..1) and the time of the model run alone.
typedef ModelRun = ({Quad quad, double score, double ms});

class ModelDecision {
  const ModelDecision({required this.src, required this.quad, required this.a, required this.b, required this.iou});

  final ModelSrc src;

  /// The mean of the two quads ([ModelSrc.models]) or the classic one.
  final Quad? quad;
  final ModelRun a;
  final ModelRun? b;
  final double iou;

  /// The `[FD-DETECT]` fields (B2-1 log).
  Map<String, Object?> get fields => {
        'det': 'v14r2',
        'src': src.name,
        'sa': a.score.toStringAsFixed(2),
        'sb': b?.score.toStringAsFixed(2) ?? '-',
        'iou': iou.toStringAsFixed(2),
        'ms_a': a.ms.round(),
        'ms_b': b?.ms.round() ?? '-',
        'ms': (a.ms + (b?.ms ?? 0)).round(),
        if (b == null) 'only_a': 1,
      };
}

/// One `.tflite` corner model: input `[1, s, s, 3]` float32 RGB, x / 255
/// then ImageNet mean / std; outputs `coords` [1, 8] and `score_logit`
/// [1, 1], told apart by size. 2 threads, XNNPACK, no GPU.
class CornerModel {
  CornerModel(this._lib, String path, this.size, {int threads = 2}) {
    if (!File(path).existsSync()) throw StateError('No model at $path');
    final cpath = path.toNativeUtf8().cast<ffi.Char>();
    _model = _lib.TfLiteModelCreateFromFile(cpath);
    calloc.free(cpath);
    if (_model == ffi.nullptr) throw StateError('Could not read the model at $path');
    _options = _lib.TfLiteInterpreterOptionsCreate();
    _lib.TfLiteInterpreterOptionsSetNumThreads(_options, threads);
    // XNNPACK on, no GPU (B2-1). Android: LiteRT 1.4 applies its own
    // default XNNPACK delegate to float models, with these threads. It is
    // not created here: tflite_flutter's generated
    // TfLiteXNNPackDelegateOptions is smaller than LiteRT 1.4's, and the
    // delegate read past it (the second model's interpreter crashed). The
    // tests' older macOS library has the binding's layout and needs the
    // delegate (its plain Mul kernel aborts on these models).
    if (!Platform.isAndroid) {
      _xnnOptions = calloc<TfLiteXNNPackDelegateOptions>();
      _xnnOptions.ref
        ..num_threads = threads
        ..flags = 0;
      _xnn = _lib.TfLiteXNNPackDelegateCreate(_xnnOptions);
      if (_xnn != ffi.nullptr) _lib.TfLiteInterpreterOptionsAddDelegate(_options, _xnn);
    }
    _interp = _lib.TfLiteInterpreterCreate(_model, _options);
    if (_interp == ffi.nullptr || _lib.TfLiteInterpreterAllocateTensors(_interp) != 0) {
      throw StateError('Could not start the model at $path');
    }
    _input = calloc<ffi.Float>(size * size * 3);
    for (var i = 0; i < _lib.TfLiteInterpreterGetOutputTensorCount(_interp); i++) {
      final t = _lib.TfLiteInterpreterGetOutputTensor(_interp, i);
      final n = _lib.TfLiteTensorByteSize(t) ~/ 4;
      if (n == 8) _coords = i;
      if (n == 1) _score = i;
    }
    if (_coords < 0 || _score < 0) throw StateError('Unexpected outputs in $path');
  }

  final TensorFlowLiteBindings _lib;
  final int size;
  late final ffi.Pointer<TfLiteModel> _model;
  late final ffi.Pointer<TfLiteInterpreterOptions> _options;
  late final ffi.Pointer<TfLiteInterpreter> _interp;
  late final ffi.Pointer<ffi.Float> _input;
  ffi.Pointer<TfLiteXNNPackDelegateOptions> _xnnOptions = ffi.nullptr;
  ffi.Pointer<TfLiteDelegate> _xnn = ffi.nullptr;
  int _coords = -1;
  int _score = -1;

  static const _mean = [0.485, 0.456, 0.406];
  static const _std = [0.229, 0.224, 0.225];

  ModelRun run(cv.Mat bgr) {
    final rgb = cv.cvtColor(bgr, cv.COLOR_BGR2RGB);
    final small = cv.resize(rgb, (size, size), interpolation: cv.INTER_AREA);
    rgb.dispose();
    final px = small.data;
    final input = _input.asTypedList(size * size * 3);
    for (var i = 0; i < input.length; i++) {
      final c = i % 3;
      input[i] = (px[i] / 255.0 - _mean[c]) / _std[c];
    }
    small.dispose();
    final inTensor = _lib.TfLiteInterpreterGetInputTensor(_interp, 0);
    _lib.TfLiteTensorCopyFromBuffer(inTensor, _input.cast(), input.length * 4);
    final sw = Stopwatch()..start();
    if (_lib.TfLiteInterpreterInvoke(_interp) != 0) throw StateError('Model run failed');
    final ms = sw.elapsedMicroseconds / 1000;
    final out = calloc<ffi.Float>(8);
    try {
      _lib.TfLiteTensorCopyToBuffer(_lib.TfLiteInterpreterGetOutputTensor(_interp, _coords), out.cast(), 32);
      final c = Float32List.fromList(out.asTypedList(8));
      _lib.TfLiteTensorCopyToBuffer(_lib.TfLiteInterpreterGetOutputTensor(_interp, _score), out.cast(), 4);
      final logit = out[0].clamp(-60.0, 60.0);
      return (
        quad: Quad(tl: Pt(c[0], c[1]), tr: Pt(c[2], c[3]), br: Pt(c[4], c[5]), bl: Pt(c[6], c[7])),
        score: 1 / (1 + math.exp(-logit)),
        ms: ms,
      );
    } finally {
      calloc.free(out);
    }
  }

  void close() {
    _lib
      ..TfLiteInterpreterDelete(_interp)
      ..TfLiteInterpreterOptionsDelete(_options);
    if (_xnn != ffi.nullptr) _lib.TfLiteXNNPackDelegateDelete(_xnn);
    _lib.TfLiteModelDelete(_model);
    if (_xnnOptions != ffi.nullptr) calloc.free(_xnnOptions);
    calloc.free(_input);
  }
}
