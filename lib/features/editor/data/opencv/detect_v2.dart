part of 'pipeline.dart';

// ---------------------------------------------------------------------------
// Page detection v2 (R2-08 b) with the R2-10 D changes — port of `detect()`
// in tool/reference/flashdox_reference_r2_10.py (part F), which runs
// `flashdox_reference_r2.py` part C with the dark-inside check and a second
// pass. Keep the three in step: test/detect_golden_test.dart compares the
// stage values with the reference's golden file (R2-12).
//
// The Hough stage is chaotic (one edge pixel more moves a line), so the port
// follows the reference to the bit where it can: NumPy's float32 arithmetic
// on line ends and corners ([_f32]), stable sorts, half-to-even rounding,
// truncation where Python uses int(), and its cache keys.
// ---------------------------------------------------------------------------

/// The detection version, logged as `det=` on the `[FD-DETECT]` line (R2-12).
const String kDetectVersion = 'r2.10';

const int _v2Long = 640;
const double _v2MinSide = 0.18;
const double _v2MinArea = 0.15;
const double _v2AngLo = 55;
const double _v2AngHi = 125;
const int _v2TopK = 9;
const double _v2OutMargin = 0.03;

/// Below this score: "couldn't find the edges".
const double kV2Accept = 0.10;
const double _v2AreaExp = 1.2;
const double _v2DarkBand = 0.55;
const double _v2DarkPenalty = 0.6;
const int _v2RecheckTop = 12;

/// Pass 1 below this (or nothing): the second pass with [_touchesCentral].
const double kV2RetryBelow = 0.15;

final Float32List _f32Box = Float32List(1);

/// [v] rounded to float32, as NumPy keeps float32 scalars float32.
double _f32(double v) {
  _f32Box[0] = v;
  return _f32Box[0];
}

class _V2Line {
  _V2Line(this.px, this.py, this.qx, this.qy, {this.len = 0, this.off = 0, this.side});

  final double px;
  final double py;
  final double qx;
  final double qy;
  final double len;
  final double off;

  /// The photo border this virtual line stands for, or null for a real one.
  final String? side;

  bool get isVirtual => side != null;
}

/// One ranked quad on the 640 px copy.
class _V2Cand {
  _V2Cand(this.score, this.q, this.virtual, this.order);

  double score;
  final List<XY> q;
  final List<bool> virtual;

  /// Insertion order: Python's sort is stable.
  final int order;
  int darkSides = 0;
}

/// Result of [detectPageV2]: normalised corners TL, TR, BR, BL or null.
class DetectV2Result {
  const DetectV2Result({
    required this.quad,
    required this.score,
    required this.pass,
    required this.darkSides,
    required this.ranked,
    required this.elapsed,
    this.stages,
  });

  final Quad? quad;
  final double score;

  /// 1, or 2 when the second pass ([_touchesCentral]) won.
  final int pass;

  /// Dark-inside sides of the winner (`dark_sides=` on the log line).
  final int darkSides;

  /// Up to five best quads of the winning pass, normalised, best first.
  final List<Quad> ranked;
  final Duration elapsed;

  /// The golden file's `stages` ({'pass1': …, 'pass2': …}) when asked for.
  final Map<String, Object?>? stages;
}

/// NumPy's `percentile(…, method='linear')` over sorted values, including
/// its `_lerp` (the upper half is interpolated down from the top value).
/// [f32Diff]: the inputs are float32, so `b - a` is float32 too.
double _npLerp(double a, double b, double g, {bool f32Diff = false}) {
  final diff = f32Diff ? _f32(b - a) : b - a;
  return g >= 0.5 ? b - diff * (1 - g) : a + diff * g;
}

/// `np.percentile` of 8-bit pixels: [data] is a [w]-wide image, the
/// region [x0]..[x1) × [y0]..[y1) (all of it by default).
double _npPercentileU8(Uint8List data, int w, int h, double p, {int x0 = 0, int y0 = 0, int? x1, int? y1}) {
  final xe = x1 ?? w;
  final ye = y1 ?? h;
  final hist = Int32List(256);
  for (var y = y0; y < ye; y++) {
    final row = y * w;
    for (var x = x0; x < xe; x++) {
      hist[data[row + x]]++;
    }
  }
  final n = (xe - x0) * (ye - y0);
  if (n == 0) return 0;
  final vi = (n - 1) * (p / 100);
  int at(int k) {
    var acc = 0;
    for (var v = 0; v < 256; v++) {
      acc += hist[v];
      if (acc > k) return v;
    }
    return 255;
  }
  if (vi >= n - 1) return at(n - 1).toDouble();
  final lo = vi.floor();
  return _npLerp(at(lo).toDouble(), at(lo + 1).toDouble(), vi - lo);
}

/// `np.percentile(m[::step, ::step], p)` of a float32 [m] ([w] × [h]).
double _npPercentileF32(Float32List m, int w, int h, double p, int step) {
  final vals = Float32List(((h + step - 1) ~/ step) * ((w + step - 1) ~/ step));
  var i = 0;
  for (var y = 0; y < h; y += step) {
    for (var x = 0; x < w; x += step) {
      vals[i++] = m[y * w + x];
    }
  }
  vals.sort();
  final n = vals.length;
  final vi = (n - 1) * (p / 100);
  if (vi >= n - 1) return vals[n - 1];
  final lo = vi.floor();
  return _npLerp(vals[lo], vals[lo + 1], vi - lo, f32Diff: true);
}

/// `np.median` of doubles.
double _npMedian(List<double> v) {
  final s = [...v]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

Float32List _floatsOf(cv.Mat m) => m.data.buffer.asFloat32List(m.data.offsetInBytes, m.rows * m.cols);

/// Stable sort by [key] descending (Python `sorted(…, key=lambda r: -r[0])`).
void _stableSortDesc<T>(List<T> list, double Function(T) key, int Function(T) order) {
  list.sort((a, b) {
    final c = key(b).compareTo(key(a));
    return c != 0 ? c : order(a).compareTo(order(b));
  });
}

// R2-12: two OpenCV steps round differently on ARM (phones) and x86 (the
// owner's desktop): BGR→HSV saturation (by up to 3958 pixels at 640 px) and
// cv.magnitude (by 1–2 float ulps, which moves the Canny threshold). The Hough
// stage turns that into other lines, so the reference gave other quads on
// ARM on 5 of the owner's 18 photos. Both are computed here instead, the same
// on every CPU; tool/reference/flashdox_reference_r2.py does the same
// (`_sat`, `_mag`).

/// OpenCV's `sdiv_table` for 8-bit BGR→HSV.
final Int32List _sdivTable = Int32List.fromList([0, for (var i = 1; i < 256; i++) _roundHalfEven((255 << 12) / i)]);

/// HSV saturation of an 8-bit BGR image, by OpenCV's integer formula (what
/// its x86 build returns).
cv.Mat _saturation(cv.Mat bgr) {
  final w = bgr.cols;
  final h = bgr.rows;
  final out = cv.Mat.zeros(h, w, cv.MatType.CV_8UC1);
  final src = bgr.data;
  final dst = out.data;
  for (var i = 0, j = 0; i < w * h; i++, j += 3) {
    final b = src[j];
    final g = src[j + 1];
    final r = src[j + 2];
    final v = math.max<int>(b, math.max<int>(g, r));
    final diff = v - math.min<int>(b, math.min<int>(g, r));
    dst[i] = (diff * _sdivTable[v] + (1 << 11)) >> 12;
  }
  return out;
}

/// Gradient magnitude, correctly rounded to float32 (Dart's sqrt is exact
/// on every CPU; cv.magnitude is not).
Float32List _magnitude(Float32List gx, Float32List gy) {
  final out = Float32List(gx.length);
  for (var i = 0; i < gx.length; i++) {
    out[i] = math.sqrt(gx[i] * gx[i] + gy[i] * gy[i]);
  }
  return out;
}

/// The edge map, blurred grey and saturation (reference `_edges`).
(cv.Mat gray, cv.Mat sat, cv.Mat edges) _v2Edges(cv.Mat small) {
  final g0 = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  final gray = cv.gaussianBlur(g0, (5, 5), 0);
  g0.dispose();
  final sb = cv.gaussianBlur(small, (5, 5), 0);
  final sat = _saturation(sb);
  sb.dispose();
  final w = gray.cols;
  final h = gray.rows;
  // Thresholds from the gradient strength, not the brightness: a white page
  // on white paper has weak but real edges.
  cv.Mat canny(cv.Mat img) {
    final sx = cv.sobel(img, cv.MatType.CV_32F, 1, 0);
    final sy = cv.sobel(img, cv.MatType.CV_32F, 0, 1);
    final g = _magnitude(_floatsOf(sx), _floatsOf(sy));
    final hi = _npPercentileF32(g, w, h, 88, 2).clamp(30.0, 400.0);
    for (final m in [sx, sy]) {
      m.dispose();
    }
    return cv.canny(img, 0.4 * hi, hi, l2gradient: true);
  }

  final e1 = canny(gray);
  final e2 = canny(sat);
  final e = cv.bitwiseOR(e1, e2);
  e1.dispose();
  e2.dispose();
  // Drop short edge pieces (text, specks): page edges are long.
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final n = cv.connectedComponentsWithStats(e, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
  final st = stats.data.buffer.asInt32List(stats.data.offsetInBytes, n * 5);
  final keep = Uint8List(n);
  final minSpan = 0.06 * math.min(w, h);
  for (var i = 1; i < n; i++) {
    if (math.max(st[i * 5 + 2], st[i * 5 + 3]) >= minSpan) keep[i] = 255;
  }
  final lbl = labels.data.buffer.asInt32List(labels.data.offsetInBytes, w * h);
  final ed = e.data;
  for (var i = 0; i < w * h; i++) {
    ed[i] = keep[lbl[i]];
  }
  for (final m in [labels, stats, centroids]) {
    m.dispose();
  }
  return (gray, sat, e);
}

/// Hough lines, merged and picked, split horizontal / vertical (`_lines`).
(List<_V2Line>, List<_V2Line>) _v2Lines(cv.Mat edges, int w, int h) {
  final mn = math.min(w, h);
  final raw = cv.HoughLinesP(
    edges,
    1,
    math.pi / 180,
    50,
    minLineLength: (0.12 * mn).toInt().toDouble(),
    maxLineGap: (0.03 * mn).toInt().toDouble(),
  );
  final hz = <(double, double, double, double, double, double)>[];
  final vt = <(double, double, double, double, double, double)>[];
  try {
    if (raw.isEmpty) return (const [], const []);
    final data = raw.isContinuous ? raw.data : raw.clone().data;
    final ints = data.buffer.asInt32List(data.offsetInBytes, raw.rows * 4);
    for (var i = 0; i < raw.rows; i++) {
      final x1 = ints[i * 4].toDouble();
      final y1 = ints[i * 4 + 1].toDouble();
      final x2 = ints[i * 4 + 2].toDouble();
      final y2 = ints[i * 4 + 3].toDouble();
      final ang = (math.atan2(y2 - y1, x2 - x1) * (180 / math.pi)) % 180;
      final len = _hypot(x2 - x1, y2 - y1);
      final seg = (x1, y1, x2, y2, len, ang);
      if (ang < 35 || ang > 145) {
        hz.add(seg);
      } else if (ang > 55 && ang < 125) {
        vt.add(seg);
      }
    }
  } finally {
    raw.dispose();
  }
  return (_v2Pick(_v2Merge(hz, true, w, h)), _v2Pick(_v2Merge(vt, false, w, h)));
}

/// `math.degrees` is `x * (180 / pi)`; `math.hypot` is exact to an ulp.
double _hypot(double x, double y) => math.sqrt(x * x + y * y);

/// Groups segments lying on one line; strength = covered span (`_merge`).
List<_V2Line> _v2Merge(List<(double, double, double, double, double, double)> segs, bool horizontal, int w, int h) {
  final order = [for (var i = 0; i < segs.length; i++) i];
  _stableSortDesc<int>(order, (i) => segs[i].$5, (i) => i);
  final groups = <({double ang, double off, List<double> len, List<(double, double, double, double)> segs})>[];
  final tol = 0.02 * math.max(w, h);
  for (final i in order) {
    final (px, py, qx, qy, len, ang) = segs[i];
    final double off;
    if (horizontal) {
      final d = qx - px;
      final t = (w / 2 - px) / (d == 0 ? 1e-6 : d);
      off = py + t * (qy - py);
    } else {
      final d = qy - py;
      final t = (h / 2 - py) / (d == 0 ? 1e-6 : d);
      off = px + t * (qx - px);
    }
    var placed = false;
    for (final g in groups) {
      final da = (((g.ang - ang) + 90) % 180 - 90).abs();
      if (da < 4 && (g.off - off).abs() < tol) {
        g.len[0] += len;
        g.segs.add((px, py, qx, qy));
        placed = true;
        break;
      }
    }
    if (!placed) groups.add((ang: ang, off: off, len: [len], segs: [(px, py, qx, qy)]));
  }
  final out = <_V2Line>[];
  for (final g in groups) {
    final pts = <cv.Point2f>[
      for (final s in g.segs) ...[cv.Point2f(s.$1, s.$2), cv.Point2f(s.$3, s.$4)],
    ];
    final vec = cv.VecPoint2f.fromList(pts);
    final fit = cv.fitLine2f(vec, cv.DIST_L2, 0, 0.01, 0.01);
    final f = _floatsOf(fit);
    final vx = f[0];
    final vy = f[1];
    final x0 = f[2];
    final y0 = f[3];
    fit.dispose();
    vec.dispose();
    // Strength = covered span along the line (a thick printed rule gives two
    // parallel edges; summing them would double its weight). float32 maths,
    // as in NumPy.
    var tMin = double.infinity;
    var tMax = double.negativeInfinity;
    for (final s in g.segs) {
      for (final (x, y) in [(s.$1, s.$2), (s.$3, s.$4)]) {
        final t = _f32(_f32(_f32(x - x0) * vx) + _f32(_f32(y - y0) * vy));
        if (t < tMin) tMin = t;
        if (t > tMax) tMax = t;
      }
    }
    final span = _f32(tMax - tMin);
    out.add(
      _V2Line(
        _f32(x0 - _f32(vx * 1000)),
        _f32(y0 - _f32(vy * 1000)),
        _f32(x0 + _f32(vx * 1000)),
        _f32(y0 + _f32(vy * 1000)),
        len: math.min(span, g.len[0]),
        off: g.off,
      ),
    );
  }
  return out;
}

/// The TOPK longest lines, plus the 3 outermost on each side among the
/// reasonably long ones (`_pick`).
List<_V2Line> _v2Pick(List<_V2Line> lines) {
  if (lines.isEmpty) return const [];
  final idx = {for (var i = 0; i < lines.length; i++) lines[i]: i};
  final longest = [...lines];
  _stableSortDesc<_V2Line>(longest, (l) => l.len, (l) => idx[l]!);
  final keep = longest.take(_v2TopK).toList();
  final ok = [for (final l in lines) if (l.len >= 0.25 * longest[0].len) l];
  final byOff = [...ok];
  _stableSortDesc<_V2Line>(byOff, (l) => -l.off, (l) => idx[l]!);
  final ends = [...byOff.take(3), ...byOff.skip(math.max(0, byOff.length - 3))];
  for (final l in ends) {
    if (!keep.any((k) => identical(k, l))) keep.add(l);
  }
  return keep;
}

Map<String, _V2Line> _v2Virtual(int w, int h) => {
  'top': _V2Line(0, 0, w - 1.0, 0, side: 'top'),
  'bottom': _V2Line(0, h - 1.0, w - 1.0, h - 1.0, side: 'bottom'),
  'left': _V2Line(0, 0, 0, h - 1.0, side: 'left'),
  'right': _V2Line(w - 1.0, 0, w - 1.0, h - 1.0, side: 'right'),
};

/// Where two lines meet (`_meet`), in float32 like NumPy.
XY? _v2Meet(_V2Line a, _V2Line b) {
  final x1 = a.px;
  final y1 = a.py;
  final x2 = a.qx;
  final y2 = a.qy;
  final x3 = b.px;
  final y3 = b.py;
  final x4 = b.qx;
  final y4 = b.qy;
  final d = _f32(_f32(_f32(x1 - x2) * _f32(y3 - y4)) - _f32(_f32(y1 - y2) * _f32(x3 - x4)));
  if (d.abs() < 1e-9) return null;
  final num = _f32(_f32(_f32(x1 - x3) * _f32(y3 - y4)) - _f32(_f32(y1 - y3) * _f32(x3 - x4)));
  final t = _f32(num / d);
  return (x: _f32(x1 + _f32(t * _f32(x2 - x1))), y: _f32(y1 + _f32(t * _f32(y2 - y1))));
}

/// `cv.contourArea` (double shoelace) of float32 corners.
double _v2Area(List<XY> q) {
  var a = 0.0;
  var prev = q.last;
  for (final p in q) {
    a += prev.x * p.y - prev.y * p.x;
    prev = p;
  }
  return (a * 0.5).abs();
}

/// Strict shape checks: sides, corner angles, convex, area (`_valid`).
bool _v2Valid(List<XY> q, int w, int h) {
  final mn = math.min(w, h);
  for (var i = 0; i < 4; i++) {
    final a = q[i];
    final b = q[(i + 1) % 4];
    if (_hypot(_f32(b.x - a.x), _f32(b.y - a.y)) < _v2MinSide * mn) return false;
  }
  final cross = <double>[];
  for (var i = 0; i < 4; i++) {
    final a = q[(i + 3) % 4];
    final b = q[i];
    final c = q[(i + 1) % 4];
    final v1x = _f32(a.x - b.x);
    final v1y = _f32(a.y - b.y);
    final v2x = _f32(c.x - b.x);
    final v2y = _f32(c.y - b.y);
    final dot = _f32(_f32(v1x * v2x) + _f32(v1y * v2y));
    final cos = _f32(dot / (_hypot(v1x, v1y) * _hypot(v2x, v2y) + 1e-9));
    final ang = math.acos(math.max(-1.0, math.min(1.0, cos))) * (180 / math.pi);
    if (ang < _v2AngLo || ang > _v2AngHi) return false;
    cross.add(_f32(_f32(_f32(b.x - a.x) * _f32(c.y - b.y)) - _f32(_f32(b.y - a.y) * _f32(c.x - b.x))));
  }
  if (!(cross.every((c) => c > 0) || cross.every((c) => c < 0))) return false;
  return _v2Area(q) >= _v2MinArea * w * h;
}

/// Side sample points from 6 % to 94 % (`_side_samples`).
List<(double, double)> _v2Samples(XY a, XY b, int n) {
  final dx = _f32(b.x - a.x);
  final dy = _f32(b.y - a.y);
  return [for (final t in _linspace(0.06, 0.94, n)) (a.x + dx * t, a.y + dy * t)];
}

/// The unit normal of a→b, float32 (`nx, ny = -dy / L, dx / L`).
(double, double) _v2Normal(XY a, XY b) {
  final dx = _f32(b.x - a.x);
  final dy = _f32(b.y - a.y);
  final len = _hypot(dx, dy) + 1e-9;
  return (_f32(-dy / len), _f32(dx / len));
}

/// Inward normal: flipped when it points away from [cx], [cy].
(double, double) _v2Inward(XY a, XY b, double cx, double cy) {
  var (nx, ny) = _v2Normal(a, b);
  final mx = _f32(_f32(a.x + b.x) / 2);
  final my = _f32(_f32(a.y + b.y) / 2);
  if (_f32(_f32(_f32(cx - mx) * nx) + _f32(_f32(cy - my) * ny)) < 0) {
    nx = -nx;
    ny = -ny;
  }
  return (nx, ny);
}

class _V2Maps {
  _V2Maps(this.w, this.h);

  final int w;
  final int h;
  late Uint8List gray;
  late Uint8List sat;
  late Float32List gx;
  late Float32List gy;
  late Float32List mag;
  late double thr;
  late Uint8List bgL;
  late Uint8List satbg;
  late double refL;
  late Uint8List paper;
}

/// Edge support of a real side: gradient across it (`_support`).
double _v2Support(XY a, XY b, _V2Maps m) {
  final (nx, ny) = _v2Normal(a, b);
  var hits = 0;
  var tot = 0;
  for (final (x, y) in _v2Samples(a, b, 40)) {
    tot++;
    for (final o in const [-2, -1, 0, 1, 2]) {
      final xi = _roundHalfEven(x + _f32(nx * o));
      final yi = _roundHalfEven(y + _f32(ny * o));
      if (xi >= 0 && xi < m.w && yi >= 0 && yi < m.h) {
        final i = yi * m.w + xi;
        final mg = m.mag[i];
        if (mg > m.thr && _f32(_f32(_f32(m.gx[i] * nx) + _f32(m.gy[i] * ny)).abs() / _f32(mg + 1e-6)) > 0.7) {
          hits++;
          break;
        }
      }
    }
  }
  return hits / math.max(1, tot);
}

/// A step in the PAPER (closed L) or in colour across the side (`_contrast`).
double _v2Contrast(XY a, XY b, double cx, double cy, _V2Maps m) {
  final (nx, ny) = _v2Inward(a, b, cx, cy);
  final d = math.max(5, (0.025 * math.max(m.w, m.h)).toInt());
  final steps = <double>[];
  final csteps = <double>[];
  final ndx = _f32(nx * d);
  final ndy = _f32(ny * d);
  for (final (x, y) in _v2Samples(a, b, 30)) {
    final xi = (x + ndx).toInt();
    final yi = (y + ndy).toInt();
    final xo = (x - ndx).toInt();
    final yo = (y - ndy).toInt();
    if (xi >= 0 && xi < m.w && yi >= 0 && yi < m.h && xo >= 0 && xo < m.w && yo >= 0 && yo < m.h) {
      steps.add(m.bgL[yi * m.w + xi].toDouble() - m.bgL[yo * m.w + xo]);
      csteps.add(m.satbg[yo * m.w + xo].toDouble() - m.satbg[yi * m.w + xi]);
    }
  }
  if (steps.length < 8) return 0;
  final step = _npMedian(steps).abs();
  final cstep = math.max(0.0, _npMedian(csteps));
  return math.max(((step - 4) / 20.0).clamp(0.0, 1.0), ((cstep - 8) / 40.0).clamp(0.0, 1.0));
}

/// Bright, pale paper reaching this photo border, over the whole border
/// against the whole photo (`_touches`, pass 1).
double _touchesWhole(String side, _V2Maps m) {
  final w = m.w;
  final h = m.h;
  final b = math.max(3, (0.01 * math.max(w, h)).toInt());
  final p60 = _npPercentileU8(m.gray, w, h, 60);
  final (x0, x1, y0, y1) = switch (side) {
    'top' => (0, w, 0, b),
    'bottom' => (0, w, h - b, h),
    'left' => (0, b, 0, h),
    _ => (w - b, w, 0, h),
  };
  var n = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if (m.gray[y * w + x] > p60 && m.sat[y * w + x] < 60) n++;
    }
  }
  return n / ((x1 - x0) * (y1 - y0));
}

/// Paper reaching this border, against the page's own paper (centre of the
/// photo), on the middle 60 % of the border (`touches_central`, pass 2).
double _touchesCentral(String side, _V2Maps m) {
  final w = m.w;
  final h = m.h;
  final b = math.max(3, (0.01 * math.max(w, h)).toInt());
  final ref = _npPercentileU8(m.gray, w, h, 60, x0: (0.3 * w).toInt(), x1: (0.7 * w).toInt(), y0: (0.3 * h).toInt(), y1: (0.7 * h).toInt());
  final cy0 = (0.2 * h).toInt();
  final cy1 = (0.8 * h).toInt();
  final cx0 = (0.2 * w).toInt();
  final cx1 = (0.8 * w).toInt();
  final (x0, x1, y0, y1) = switch (side) {
    'top' => (cx0, cx1, 0, b),
    'bottom' => (cx0, cx1, h - b, h),
    'left' => (0, b, cy0, cy1),
    _ => (w - b, w, cy0, cy1),
  };
  var n = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if (m.gray[y * w + x] > 0.78 * ref && m.sat[y * w + x] < 60) n++;
    }
  }
  return n / ((x1 - x0) * (y1 - y0));
}

/// Real sides whose inner band (2 % of the photo) is much darker than the
/// page's paper: table, bedsheet or board frame taken in (`dark_inside`).
int _v2DarkInside(List<XY> q, List<bool> virtual, _V2Maps m) {
  final w = m.w;
  final h = m.h;
  final d = math.max(4, (0.02 * math.max(w, h)).toInt());
  final cx = _f32(_f32(_f32(_f32(q[0].x + q[1].x) + q[2].x) + q[3].x) / 4);
  final cy = _f32(_f32(_f32(_f32(q[0].y + q[1].y) + q[2].y) + q[3].y) / 4);
  var n = 0;
  for (var i = 0; i < 4; i++) {
    if (virtual[i]) continue;
    final a = q[i];
    final b = q[(i + 1) % 4];
    final dx = _f32(b.x - a.x);
    final dy = _f32(b.y - a.y);
    final (nx, ny) = _v2Inward(a, b, cx, cy);
    final ndx = _f32(nx * d);
    final ndy = _f32(ny * d);
    final vals = <double>[];
    for (final t in _linspace(0.1, 0.9, 20)) {
      final x = a.x + dx * t + ndx;
      final y = a.y + dy * t + ndy;
      if (x >= 0 && x < w && y >= 0 && y < h) vals.add(m.bgL[y.toInt() * w + x.toInt()].toDouble());
    }
    if (vals.isNotEmpty && _npMedian(vals) < _v2DarkBand * m.refL) n++;
  }
  return n;
}

/// One pass of the quad search (`_detect_once`) on the prepared maps.
/// Returns the ranked list after the dark-inside re-rank, best first.
List<_V2Cand> _v2Search(_V2Maps m, List<_V2Line> hz, List<_V2Line> vt, Map<String, double> touch) {
  final w = m.w;
  final h = m.h;
  final v = _v2Virtual(w, h);
  final tops = [...hz, if (touch['top']! > 0.35) v['top']!];
  final bots = [...hz, if (touch['bottom']! > 0.35) v['bottom']!];
  final lefts = [...vt, if (touch['left']! > 0.35) v['left']!];
  final rights = [...vt, if (touch['right']! > 0.35) v['right']!];
  var bestPre = 0.0;
  final ranked = <_V2Cand>[];
  final cache = <(int, int, int, int), (double, double)>{};
  final fill = cv.Mat.zeros(h, w, cv.MatType.CV_8UC1);
  final fd = fill.data;
  try {
    for (final t in tops) {
      for (final bm in bots) {
        if (identical(t, bm)) continue;
        for (final l in lefts) {
          for (final r in rights) {
            if (identical(l, r)) continue;
            final pts = [_v2Meet(t, l), _v2Meet(t, r), _v2Meet(bm, r), _v2Meet(bm, l)];
            if (pts.any((p) => p == null)) continue;
            if (pts.any((p) => p!.x < -_v2OutMargin * w || p.x > w * (1 + _v2OutMargin) || p.y < -_v2OutMargin * h || p.y > h * (1 + _v2OutMargin))) {
              continue;
            }
            final q = [for (final p in pts) (x: math.min(math.max(p!.x, 0.0), w - 1.0), y: math.min(math.max(p.y, 0.0), h - 1.0))];
            if (q[0].y > q[3].y || q[0].x > q[1].x) continue;
            if (!_v2Valid(q, w, h)) continue;
            final cx = _f32(_f32(_f32(_f32(q[0].x + q[1].x) + q[2].x) + q[3].x) / 4);
            final cy = _f32(_f32(_f32(_f32(q[0].y + q[1].y) + q[2].y) + q[3].y) / 4);
            final sides = [(q[0], q[1], t), (q[1], q[2], r), (q[2], q[3], bm), (q[3], q[0], l)];
            final sup = <double>[];
            final con = <double>[];
            var nvirt = 0;
            for (final (a, b, line) in sides) {
              if (line.isVirtual) {
                nvirt++;
                sup.add(0.55);
                con.add(0.55);
              } else {
                final key = (_roundHalfEven(a.x), _roundHalfEven(a.y), _roundHalfEven(b.x), _roundHalfEven(b.y));
                final c = cache[key] ??= (_v2Support(a, b, m), _v2Contrast(a, b, cx, cy, m));
                sup.add(c.$1);
                con.add(c.$2);
              }
            }
            if (nvirt > 2) continue;
            final area = _v2Area(q) / (w * h);
            double mean(List<double> x) => x.reduce((a, b) => a + b) / x.length;
            final sSup = mean(sup) * 0.7 + sup.reduce(math.min) * 0.3;
            final sCon = mean(con) * 0.7 + con.reduce(math.min) * 0.3;
            final pre = sSup * (0.35 + 0.65 * sCon) * math.pow(area, _v2AreaExp);
            if (pre < 0.3 * bestPre) continue; // can't win: skip the paper check
            bestPre = math.max(bestPre, pre);
            // Share of "paper" pixels inside the quad.
            final ip = [for (final p in q) cv.Point(p.x.toInt(), p.y.toInt())];
            final poly = cv.VecVecPoint.fromList([ip]);
            cv.fillPoly(fill, poly, cv.Scalar.all(1));
            poly.dispose();
            final x0 = ip.map((p) => p.x).reduce(math.min<int>);
            final x1 = ip.map((p) => p.x).reduce(math.max<int>);
            final y0 = ip.map((p) => p.y).reduce(math.min<int>);
            final y1 = ip.map((p) => p.y).reduce(math.max<int>);
            for (final p in ip) {
              p.dispose();
            }
            var inMask = 0;
            var inPaper = 0;
            for (var y = y0; y <= y1; y++) {
              final row = y * w;
              for (var x = x0; x <= x1; x++) {
                if (fd[row + x] != 0) {
                  inMask++;
                  inPaper += m.paper[row + x];
                  fd[row + x] = 0;
                }
              }
            }
            final inside = inPaper / math.max(1, inMask);
            ranked.add(_V2Cand(pre * (0.3 + 0.7 * inside), q, [for (final s in sides) s.$3.isVirtual], ranked.length));
          }
        }
      }
    }
  } finally {
    fill.dispose();
  }
  _stableSortDesc<_V2Cand>(ranked, (c) => c.score, (c) => c.order);
  // R2-10 D: a real side with table / bedsheet / frame just inside it.
  final head = ranked.take(_v2RecheckTop).toList();
  for (final c in head) {
    c.darkSides = _v2DarkInside(c.q, c.virtual, m);
    c.score *= math.pow(_v2DarkPenalty, c.darkSides);
  }
  _stableSortDesc<_V2Cand>(head, (c) => c.score, (c) => c.order);
  return [...head, ...ranked.skip(_v2RecheckTop)];
}

/// Detection v2 with the R2-10 D second pass (reference `detect()`), on an
/// upright BGR photo of any size. With [stages], the golden file's stage
/// values are filled in as well (R2-12).
DetectV2Result detectPageV2(cv.Mat bgr, {bool stages = false}) {
  final sw = Stopwatch()..start();
  final hFull = bgr.rows;
  final wFull = bgr.cols;
  final sc = _v2Long / math.max(hFull, wFull);
  final small = cv.resize(bgr, ((wFull * sc).toInt(), (hFull * sc).toInt()), interpolation: cv.INTER_AREA);
  final w = small.cols;
  final h = small.rows;
  final (gray, sat, edges) = _v2Edges(small);
  small.dispose();
  final m = _V2Maps(w, h);
  final mats = <cv.Mat>[gray, sat, edges];
  try {
    m.gray = gray.data;
    m.sat = sat.data;
    final g32 = gray.convertTo(cv.MatType.CV_32FC1);
    final gx = cv.sobel(g32, cv.MatType.CV_32F, 1, 0);
    final gy = cv.sobel(g32, cv.MatType.CV_32F, 0, 1);
    mats.addAll([g32, gx, gy]);
    m.gx = _floatsOf(gx);
    m.gy = _floatsOf(gy);
    m.mag = _magnitude(m.gx, m.gy);
    m.thr = math.max(12.0, _npPercentileF32(m.mag, w, h, 75, 3));
    final k = math.max(5, (0.03 * math.max(w, h)).toInt() | 1);
    final kernel = cv.getStructuringElement(cv.MORPH_RECT, (k, k));
    final closed = _morph(gray, cv.MORPH_CLOSE, kernel);
    final bgL = cv.gaussianBlur(closed, (0, 0), 2);
    final satbg = cv.medianBlur(sat, k < 255 ? k : 255);
    mats.addAll([kernel, closed, bgL, satbg]);
    m.bgL = bgL.data;
    m.satbg = satbg.data;
    m.refL = _npPercentileU8(m.bgL, w, h, 60, x0: (0.3 * w).toInt(), x1: (0.7 * w).toInt(), y0: (0.3 * h).toInt(), y1: (0.7 * h).toInt());
    final p45 = _npPercentileU8(m.gray, w, h, 45);
    m.paper = Uint8List(w * h);
    for (var i = 0; i < w * h; i++) {
      if (m.gray[i] > p45 && m.sat[i] < 70) m.paper[i] = 1;
    }
    final (hz, vt) = _v2Lines(edges, w, h);

    Map<String, Object?> stageOf(Map<String, double> touch, List<_V2Cand> ranked) {
      // Python's round(v, d): an exact tie goes to the even digit.
      double r(double v, int d) {
        final k = math.pow(10, d).toDouble();
        return _roundHalfEven(v * k) / k;
      }

      return {
        'size': [w, h],
        'lines_h': hz.length,
        'lines_v': vt.length,
        'line_offsets_h': [for (final l in hz) r(l.off, 1)]..sort(),
        'line_offsets_v': [for (final l in vt) r(l.off, 1)]..sort(),
        'touches': {for (final e in touch.entries) e.key: r(e.value, 3)},
        'ref_paper_L': r(m.refL, 1),
        'top5': [
          for (final c in ranked.take(5))
            {
              'score': r(c.score, 4),
              'quad': [for (final p in c.q) [r(p.x / w, 4), r(p.y / h, 4)]],
              'dark_sides': _v2DarkInside(c.q, c.virtual, m),
            },
        ],
      };
    }

    List<_V2Cand> pass(double Function(String, _V2Maps) touches, Map<String, Object?>? into, String name) {
      final touch = {for (final s in const ['top', 'bottom', 'left', 'right']) s: touches(s, m)};
      final ranked = _v2Search(m, hz, vt, touch);
      if (into != null) into[name] = stageOf(touch, ranked);
      return ranked;
    }

    final st = stages ? <String, Object?>{} : null;
    var ranked = pass(_touchesWhole, st, 'pass1');
    var score = ranked.isEmpty ? 0.0 : ranked.first.score;
    var found = ranked.isNotEmpty && score >= kV2Accept;
    var passNo = 1;
    if (!found || score < kV2RetryBelow) {
      final r2 = pass(_touchesCentral, st, 'pass2');
      final s2 = r2.isEmpty ? 0.0 : r2.first.score;
      if (r2.isNotEmpty && s2 >= kV2Accept && s2 > score) {
        ranked = r2;
        score = s2;
        found = true;
        passNo = 2;
      }
    }
    Quad norm(List<XY> q) => Quad(
      tl: Pt(_f32(q[0].x / sc) / wFull, _f32(q[0].y / sc) / hFull),
      tr: Pt(_f32(q[1].x / sc) / wFull, _f32(q[1].y / sc) / hFull),
      br: Pt(_f32(q[2].x / sc) / wFull, _f32(q[2].y / sc) / hFull),
      bl: Pt(_f32(q[3].x / sc) / wFull, _f32(q[3].y / sc) / hFull),
    );
    sw.stop();
    return DetectV2Result(
      quad: found ? norm(ranked.first.q) : null,
      score: score,
      pass: passNo,
      darkSides: ranked.isEmpty ? 0 : ranked.first.darkSides,
      ranked: [for (final c in ranked.take(5)) norm(c.q)],
      elapsed: sw.elapsed,
      stages: st,
    );
  } finally {
    for (final x in mats) {
      x.dispose();
    }
  }
}

/// The detection every Document-page path runs: after capture, on import
/// and the Auto button on Adjust edges (R2-08 b, R2-10 D, R2-12).
///
/// v2 runs on [full], the whole decoded photo, as the reference does: it
/// gives other quads on a 1/2 or 1/4 decode or on the 1000 px work copy on 6
/// to 8 of the owner's 18 photos. When v2 finds nothing, the old search runs
/// on [oldInput] (default [full]). Returns the report and the `[FD-DETECT]`
/// fields.
(DetectionReport, Map<String, Object?>) detectPage(cv.Mat full, {cv.Mat? oldInput, bool imported = false}) {
  final sw = Stopwatch()..start();
  final v2 = detectPageV2(full);
  final useV2 = v2.quad != null && quadSaneOn(v2.quad!, full.cols, full.rows);
  final old = useV2 ? null : detectDocument(oldInput ?? full, imported: imported);
  sw.stop();
  final report =
      old ??
      DetectionReport(
        quad: v2.quad,
        score: v2.score,
        elapsed: sw.elapsed,
        strategy: 'v2 pass ${v2.pass}',
        candidates: v2.ranked.length,
        ranked: [for (final q in v2.ranked) if (quadSaneOn(q, full.cols, full.rows)) q],
      );
  return (
    report,
    {
      'det': kDetectVersion,
      'v2': v2.score.toStringAsFixed(3),
      'old': old == null ? '-' : old.score.toStringAsFixed(3),
      'chose': useV2 ? 'v2' : (old!.quad == null ? 'none' : 'old'),
      'pass': v2.pass,
      'dark_sides': v2.darkSides,
      'ms': sw.elapsedMilliseconds,
      'v2_ms': v2.elapsed.inMilliseconds,
    },
  );
}

/// Intersection over union of two normalised convex quads, on a 128 × 128
/// grid (R2-13: does the live outline agree with the photo's detection?).
double quadIoU(Quad a, Quad b) {
  bool inside(List<Pt> q, double x, double y) {
    var pos = false;
    var neg = false;
    for (var i = 0; i < 4; i++) {
      final p = q[i];
      final n = q[(i + 1) % 4];
      final c = (n.x - p.x) * (y - p.y) - (n.y - p.y) * (x - p.x);
      if (c > 0) pos = true;
      if (c < 0) neg = true;
      if (pos && neg) return false;
    }
    return true;
  }

  const n = 128;
  final pa = a.points;
  final pb = b.points;
  var both = 0;
  var either = 0;
  for (var j = 0; j < n; j++) {
    final y = (j + 0.5) / n;
    for (var i = 0; i < n; i++) {
      final x = (i + 0.5) / n;
      final ia = inside(pa, x, y);
      final ib = inside(pb, x, y);
      if (ia && ib) both++;
      if (ia || ib) either++;
    }
  }
  return either == 0 ? 0 : both / either;
}
