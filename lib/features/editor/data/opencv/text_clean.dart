import 'dart:math' as math;
import 'dart:typed_data';

import 'package:opencv_dart/opencv.dart' as cv;

/// v1.5 (owner's fix list of 30 Dec 2026, P2-6/7/8): the page cleaned with
/// background and text handled apart, so the paper goes white without the
/// letters getting bolder, and the letters get darker without the paper
/// grain coming up with them. Port of the reference prototype
/// `clean_v3.py`.
///
/// 1. Paper: the page divided by its own background (max filter + blur on
///    a 1/4 copy), so paper is ~1 everywhere, shadows included.
/// 2. Ink: pixels a little darker than paper count only when they join a
///    clearly dark pixel (hysteresis). Paper grain, stains and specks join
///    none, so they go white; marks smaller than ~3 px go too.
/// 3. Colour areas (highlighter, stamps, coloured print) that aren't ink:
///    flattened, never whitened.
/// 4. Each stroke is toned against its own darkest part (a min filter
///    nearby), with a curve that keeps the half-way point of its edge where
///    it was: faint print gets dark, no stroke gets wider. A light unsharp
///    is applied inside the ink only.
///
/// [look] picks Auto (colour kept) or FD Magic (half colour, a little
/// darker and crisper). A new 8-bit BGR Mat.
///
/// The page must look like paper first: paper grain at
/// most [kTextCleanMaxGrain] and at least [kTextCleanMinPaper] of the page
/// paper-like. A photo of a card on stone, a product box or a page mostly
/// covered by pictures returns null (callers keep their old filter): the
/// ink tone would turn faces and hands into blobs (re-verification of
/// 30 Dec).
///
/// [judge] is the page the check looks at when [bgr] was already changed
/// (shadows taken out evens out stone and card textures too): the page as
/// it was photographed.
cv.Mat? textCleanIfPaper(cv.Mat bgr, {TextCleanLook look = TextCleanLook.auto, TextCleanReport? report, cv.Mat? judge}) =>
    _textClean(bgr, look: look, report: report, paperOnly: true, judge: judge);

/// [textCleanIfPaper] without the paper check.
cv.Mat textClean(cv.Mat bgr, {TextCleanLook look = TextCleanLook.auto, TextCleanReport? report}) =>
    _textClean(bgr, look: look, report: report, paperOnly: false)!;

/// Paper grain (robust σ of the paper's brightness, paper = 1), measured on
/// a copy at most [kTextCleanGateEdge] long, above which a page isn't plain
/// paper. At 1000 px the 36 paper test pages measure ≤ 0.038, a card on
/// granite and a product box ≥ 0.042. The grain of a page depends on its
/// size, so one size decides for the 1200 px Enhance preview and the
/// 1600–2000 px export alike.
const double kTextCleanMaxGrain = 0.040;
const int kTextCleanGateEdge = 1000;

/// Under this long edge (Enhance's 240 px filter thumbnails) the grain
/// can't tell paper from a photo (they overlap): only the paper share is
/// checked.
const int kTextCleanGateMinEdge = 900;

/// Share of the page (every 4th pixel) at least 85 % as bright as paper.
const double kTextCleanMinPaper = 0.70;

/// The paper check of [textCleanIfPaper], on [bgr] at most
/// [kTextCleanGateEdge] long: (grain, paper share), grain null when the
/// picture is too small to judge it.
(double?, double) _paperCheck(cv.Mat bgr) {
  final long = math.max(bgr.cols, bgr.rows);
  final s = long > kTextCleanGateEdge ? kTextCleanGateEdge / long : 1.0;
  final small = s < 1 ? cv.resize(bgr, ((bgr.cols * s).round(), (bgr.rows * s).round()), interpolation: cv.INTER_AREA) : bgr;
  final f = small.convertTo(cv.MatType.CV_32FC3);
  final bg = _paperBackground(f);
  final r = cv.divide(f, bg);
  final h = r.rows;
  final w = r.cols;
  final rv = _floats(r, 3);
  for (final m in [f, bg, r]) {
    m.dispose();
  }
  if (!identical(small, bgr)) small.dispose();
  final paper = <double>[];
  var samples = 0;
  for (var y = 0; y < h; y += 4) {
    for (var x = 0; x < w; x += 4) {
      final j = (y * w + x) * 3;
      final v = (rv[j] + rv[j + 1] + rv[j + 2]) / 3;
      samples++;
      if (v > 0.85) paper.add(v);
    }
  }
  final share = samples == 0 ? 0.0 : paper.length / samples;
  if (math.max(w, h) < kTextCleanGateMinEdge || paper.length <= 1000) return (null, share);
  final med = _median(paper);
  return (1.4826 * _median([for (final v in paper) (v - med).abs()]), share);
}

cv.Mat? _textClean(cv.Mat bgr, {required TextCleanLook look, required bool paperOnly, TextCleanReport? report, cv.Mat? judge}) {
  final h = bgr.rows;
  final w = bgr.cols;
  final n = h * w;
  // Too small to say anything about (a sliver of a page).
  if (h < 8 || w < 8) return paperOnly ? null : bgr.clone();
  final f = bgr.convertTo(cv.MatType.CV_32FC3);
  final bg = _paperBackground(f);
  final r = cv.divide(f, bg);
  f.dispose();
  bg.dispose();
  final rv = _floats(r, 3);
  // g: the mean of the three ratios.
  final g = Float32List(n);
  for (var i = 0, j = 0; i < n; i++, j += 3) {
    g[i] = (rv[j] + rv[j + 1] + rv[j + 2]) / 3;
  }
  // Paper level and grain on every 4th pixel of every 4th row.
  final hh = (h + 3) ~/ 4;
  final ww = (w + 3) ~/ 4;
  final sub = Float32List(hh * ww);
  for (var y = 0; y < hh; y++) {
    for (var x = 0; x < ww; x++) {
      sub[y * ww + x] = g[(y * 4) * w + x * 4];
    }
  }
  final paper = <double>[for (final v in sub) if (v > 0.85) v];
  var med = 1.0;
  var sigma = 0.02;
  if (paper.length > 1000) {
    med = _median(paper);
    sigma = 1.4826 * _median([for (final v in paper) (v - med).abs()]);
  }
  report
    ?..paper = med
    ..sigma = sigma;
  if (paperOnly) {
    final (grain, share) = _paperCheck(judge ?? bgr);
    report
      ?..gateGrain = grain
      ..paperShare = share;
    if ((grain != null && grain > kTextCleanMaxGrain) || share < kTextCleanMinPaper) {
      r.dispose();
      report?.skipped = true;
      return null;
    }
  }
  final weakT = med - math.max(0.07, 4.5 * sigma);
  final inks = <double>[];
  for (var y = (hh * 0.06).toInt(); y < (hh * 0.94).toInt(); y++) {
    for (var x = (ww * 0.06).toInt(); x < (ww * 0.94).toInt(); x++) {
      final v = sub[y * ww + x];
      if (v < weakT) inks.add(v);
    }
  }
  final ink = inks.length > 300 ? _median(inks) : med - 0.35;
  final strongT = math.min(weakT - 0.04, (ink + med) / 2);

  // 2) Ink by hysteresis (a helper: its label planes are freed on return).
  final (inkm, strokes) = _inkByHysteresis(g, h, w, weakT, strongT);

  // 3) Colour areas: chroma of the flattened page, worked out natively
  // (no per-pixel Lab planes in Dart).
  final inv = 1 / med;
  final chromaMat = _chromaAbove(r, inv, look.chromaThreshold);
  r.dispose();
  final k3 = cv.Mat.ones(3, 3, cv.MatType.CV_8UC1);
  final colOpen = cv.morphologyEx(chromaMat, cv.MORPH_OPEN, k3, borderValue: _neutralBorder);
  chromaMat.dispose();
  final colm = Uint8List.fromList(colOpen.data);
  colOpen.dispose();

  // 4) Each stroke's own core: min filter over the ink and its rim.
  final inkMat = _mat(h, w, cv.MatType.CV_8UC1, inkm);
  final inkGrown = cv.dilate(inkMat, k3, borderValue: _neutralBorder);
  inkMat.dispose();
  final lc = _strokeCores(g, Uint8List.fromList(inkGrown.data), h, w, med);
  final gMat = _mat(h, w, cv.MatType.CV_32FC1, g);
  final gbMat = cv.gaussianBlur(gMat, (0, 0), look.sharpSigma);
  gMat.dispose();
  final gb = _floats(gbMat, 1);
  gbMat.dispose();

  // Soft masks for the blend.
  final grownF = inkGrown.convertTo(cv.MatType.CV_32FC1);
  inkGrown.dispose();
  final mInkMat = cv.gaussianBlur(grownF, (0, 0), 0.8);
  grownF.dispose();
  final mInk = _floats(mInkMat, 1);
  mInkMat.dispose();
  final colOnly = Float32List(n);
  for (var i = 0; i < n; i++) {
    if (colm[i] > 0 && inkm[i] == 0) colOnly[i] = 1;
  }
  final colMat = _mat(h, w, cv.MatType.CV_32FC1, colOnly);
  final mColMat = cv.gaussianBlur(colMat, (0, 0), 1.0);
  colMat.dispose();
  final mCol = _floats(mColMat, 1);
  mColMat.dispose();
  k3.dispose();

  // The edge curve as a table: symmetric about 0.5, so a stroke's half-way
  // edge stays where it was.
  const steps = 4096;
  final curve = Float32List(steps + 1);
  final c = look.curve;
  final norm = _tanh(c * 0.5);
  for (var s = 0; s <= steps; s++) {
    curve[s] = 0.5 + 0.5 * _tanh(c * (s / steps - 0.5)) / norm;
  }

  final out = Uint8List(n * 3);
  final sharpen = look.sharpen;
  final colour = look.colour;
  final flatColour = look.flatColour;
  final lcMax = med - 0.10;
  for (var i = 0, j = 0; i < n; i++, j += 3) {
    final mi = mInk[i];
    final mc = mCol[i];
    // Colour areas, flattened (FD Magic keeps part of the colour).
    final fb = _unit(rv[j] * inv);
    final fgc = _unit(rv[j + 1] * inv);
    final fr = _unit(rv[j + 2] * inv);
    final fm = (fb + fgc + fr) / 3;
    var ob = 1.0 - mc + mc * (fm + flatColour * (fb - fm));
    var og = 1.0 - mc + mc * (fm + flatColour * (fgc - fm));
    var or = 1.0 - mc + mc * (fm + flatColour * (fr - fm));
    if (mi > 0) {
      final gv = g[i];
      var core = lc[i];
      if (core > lcMax) core = lcMax;
      final gs = gv + sharpen * (gv - gb[i]);
      var t = (gs - core) / (med - core);
      t = t < 0 ? 0 : (t > 1 ? 1 : t);
      t = curve[(t * steps).round()];
      final d = 1 - core / med;
      var dark = d / look.fullDark;
      if (dark < look.minDark) dark = look.minDark;
      if (dark > 1) dark = 1;
      final y = 1 - dark * (1 - t);
      // Hue kept: each channel darkened in proportion to its own darkness.
      var dg = 1 - gv * inv;
      if (dg < 0.05) dg = 0.05;
      double ch(double rc) {
        var dn = 1 - rc * inv;
        dn = dn < 0 ? 0 : (dn > 1 ? 1 : dn);
        var q = dn / dg;
        if (q > 3) q = 3;
        final v = 1 - (1 - y) * q;
        return y + colour * (v - y);
      }

      final ib = ch(rv[j]);
      final ig = ch(rv[j + 1]);
      final ir = ch(rv[j + 2]);
      ob = mi * ib + (1 - mi) * ob;
      og = mi * ig + (1 - mi) * og;
      or = mi * ir + (1 - mi) * or;
    }
    out[j] = _byte(ob);
    out[j + 1] = _byte(og);
    out[j + 2] = _byte(or);
  }
  report
    ?..ink = ink
    ..strokes = strokes;
  return _mat(h, w, cv.MatType.CV_8UC3, out);
}

/// The two looks built on [textClean].
enum TextCleanLook {
  /// Auto: colour kept as it is.
  auto(curve: 2.4, sharpen: 0.7, fullDark: 0.30, minDark: 0.60, colour: 1.0, flatColour: 1.0),

  /// FD Magic: half the colour, a little darker and crisper.
  fdMagic(curve: 3.0, sharpen: 0.9, fullDark: 0.25, minDark: 0.70, colour: 0.5, flatColour: 0.6);

  const TextCleanLook({
    required this.curve,
    required this.sharpen,
    required this.fullDark,
    required this.minDark,
    required this.colour,
    required this.flatColour,
  });

  /// Steepness of the edge curve (0 = straight ramp).
  final double curve;

  /// Unsharp amount inside the ink (σ [sharpSigma]).
  final double sharpen;
  double get sharpSigma => 1.0;

  /// A stroke this much darker than the paper (share of it) goes fully
  /// black; fainter ones keep at least [minDark] of black.
  final double fullDark;
  final double minDark;

  /// Share of the ink's colour kept, and of colour areas'.
  final double colour;
  final double flatColour;

  /// Lab chroma above which a pixel belongs to a colour area.
  double get chromaThreshold => 14;
}

/// What [textClean] measured, for the `[FD-ENH]` line.
class TextCleanReport {
  double paper = 0;
  double sigma = 0;
  double ink = 0;
  int strokes = 0;
  double paperShare = 0;

  /// The paper grain the check measured (at most 1000 px; null: too small).
  double? gateGrain;

  /// The page wasn't plain paper ([textCleanIfPaper]): not cleaned.
  bool skipped = false;
}

/// Ink by hysteresis: pixels under [weakT] that join one under [strongT],
/// in marks of at least ~3 px. The mask (0/1) and how many marks.
(Uint8List, int) _inkByHysteresis(Float32List g, int h, int w, double weakT, double strongT) {
  final n = h * w;
  final weak = Uint8List(n);
  for (var i = 0; i < n; i++) {
    if (g[i] < weakT) weak[i] = 1;
  }
  final weakMat = _mat(h, w, cv.MatType.CV_8UC1, weak);
  final labels = cv.Mat.empty();
  final stats = cv.Mat.empty();
  final centroids = cv.Mat.empty();
  final count = cv.connectedComponentsWithStats(weakMat, labels, stats, centroids, 8, cv.MatType.CV_32S, -1);
  weakMat.dispose();
  centroids.dispose();
  final lab = labels.data.buffer.asInt32List(labels.data.offsetInBytes, n);
  final st = Int32List.fromList(stats.data.buffer.asInt32List(stats.data.offsetInBytes, count * 5));
  stats.dispose();
  final has = Uint8List(count);
  for (var i = 0; i < n; i++) {
    if (g[i] < strongT) has[lab[i]] = 1;
  }
  has[0] = 0;
  final amin = math.max(3, (n * 2.5e-6).toInt());
  var strokes = 0;
  for (var c = 1; c < count; c++) {
    if (has[c] == 1 && st[c * 5 + 4] < amin) has[c] = 0;
    if (has[c] == 1) strokes++;
  }
  // `weak` is reused for the mask (one plane less).
  for (var i = 0; i < n; i++) {
    weak[i] = has[lab[i]];
  }
  labels.dispose();
  return (weak, strokes);
}

/// Pixels of [r] (page / paper, paper ~[1 / inv]) whose flattened colour
/// has a Lab chroma above [threshold]: an 8-bit 0/1 Mat.
cv.Mat _chromaAbove(cv.Mat r, double inv, double threshold) {
  final scaled = r.convertTo(cv.MatType.CV_32FC3, alpha: inv);
  final (_, top) = cv.threshold(scaled, 1, 1, cv.THRESH_TRUNC);
  scaled.dispose();
  final (_, flat) = cv.threshold(top, 0, 0, cv.THRESH_TOZERO);
  top.dispose();
  final lab = cv.cvtColor(flat, cv.COLOR_BGR2Lab);
  flat.dispose();
  final ch = cv.split(lab);
  lab.dispose();
  final mag = cv.magnitude(ch[1], ch[2]);
  ch.dispose();
  final (_, hi) = cv.threshold(mag, threshold, 1, cv.THRESH_BINARY);
  mag.dispose();
  final out = hi.convertTo(cv.MatType.CV_8UC1);
  hi.dispose();
  return out;
}

/// Each stroke's own core: the page ([g]) over the ink and its rim
/// ([grown]), paper ([med]) elsewhere, min-filtered and smoothed.
Float32List _strokeCores(Float32List g, Uint8List grown, int h, int w, double med) {
  final n = h * w;
  final gi = Float32List(n);
  for (var i = 0; i < n; i++) {
    gi[i] = grown[i] > 0 ? g[i] : med;
  }
  final k = math.max(7, (w / 110).round() | 1);
  final giMat = _mat(h, w, cv.MatType.CV_32FC1, gi);
  final ell = cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k));
  final ero = cv.erode(giMat, ell, borderValue: _neutralBorder);
  giMat.dispose();
  ell.dispose();
  final lcMat = cv.blur(ero, (k, k));
  ero.dispose();
  final lc = _floats(lcMat, 1);
  lcMat.dispose();
  return lc;
}

double _unit(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

/// OpenCV's default morphology border (dartcv4 passes 0 instead).
final cv.Scalar _neutralBorder = cv.Scalar.all(double.maxFinite);

/// The paper on a 1/4 copy: max filter (2 % of the short side), blur, back
/// to full size; at least 1.
cv.Mat _paperBackground(cv.Mat f) {
  final h = f.rows;
  final w = f.cols;
  final small = cv.resize(f, ((w * 0.25).round(), (h * 0.25).round()), interpolation: cv.INTER_AREA);
  final k = math.max(3, (math.min(small.rows, small.cols) * 0.02).toInt() | 1);
  final kern = cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k));
  final dil = cv.dilate(small, kern, borderValue: _neutralBorder);
  kern.dispose();
  small.dispose();
  final blur = cv.gaussianBlur(dil, (0, 0), k * 1.5);
  dil.dispose();
  final up = cv.resize(blur, (w, h), interpolation: cv.INTER_LINEAR);
  blur.dispose();
  final ones = cv.Mat.fromScalar(h, w, cv.MatType.CV_32FC3, cv.Scalar.all(1));
  final out = cv.max(up, ones);
  up.dispose();
  ones.dispose();
  return out;
}

/// A new Mat holding a copy of [data] (bytes copied at once; dartcv4's
/// `Mat.fromList` copies element by element).
cv.Mat _mat(int h, int w, cv.MatType type, TypedData data) {
  final m = cv.Mat.zeros(h, w, type);
  m.data.setAll(0, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  return m;
}

Float32List _floats(cv.Mat m, int channels) {
  final cont = m.isContinuous ? m : m.clone();
  final d = cont.data;
  final out = Float32List.fromList(d.buffer.asFloat32List(d.offsetInBytes, cont.rows * cont.cols * channels));
  if (!identical(cont, m)) cont.dispose();
  return out;
}

double _median(List<double> v) {
  final a = Float64List.fromList(v)..sort();
  final m = a.length ~/ 2;
  return a.length.isOdd ? a[m] : (a[m - 1] + a[m]) / 2;
}

double _tanh(double x) {
  if (x > 20) return 1;
  if (x < -20) return -1;
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

int _byte(double v) {
  final x = (v * 255 + 0.5).floor();
  return x < 0 ? 0 : (x > 255 ? 255 : x);
}
