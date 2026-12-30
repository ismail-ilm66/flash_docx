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

/// The plain-paper check of [textCleanIfPaper] alone, on [judge] (the page
/// as photographed): true when the text clean applies. v1.5 Build 2.4.15:
/// asked before the shadow step, which a picture never needs (owner's
/// phone: up to 4 s thrown away on a page that then took the R2 path).
bool textCleanApplies(cv.Mat judge, {TextCleanReport? report}) {
  final (grain, share) = _paperCheck(judge);
  report
    ?..gateGrain = grain
    ..paperShare = share;
  final ok = !((grain != null && grain > kTextCleanMaxGrain) || share < kTextCleanMinPaper);
  if (!ok) report?.skipped = true;
  return ok;
}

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
  final small0 = s < 1 ? cv.resize(bgr, ((bgr.cols * s).round(), (bgr.rows * s).round()), interpolation: cv.INTER_AREA) : bgr;
  final small = small0.isContinuous ? small0 : small0.clone();
  final f = small.convertTo(cv.MatType.CV_32FC3);
  final up = _paperBackgroundUp(f);
  f.dispose();
  final h = small.rows;
  final w = small.cols;
  // Only every 4th pixel of every 4th row is used: the page over its paper
  // there, as float32 (f / max(bg, 1), exactly as a full divide gives it).
  final px = small.data;
  final ud = up.data;
  final bgv = ud.buffer.asFloat32List(ud.offsetInBytes, h * w * 3);
  final q = Float32List(3);
  final paper = <double>[];
  var samples = 0;
  for (var y = 0; y < h; y += 4) {
    for (var x = 0; x < w; x += 4) {
      final j = (y * w + x) * 3;
      for (var c = 0; c < 3; c++) {
        final b = bgv[j + c];
        q[c] = px[j + c] / (b < 1 ? 1 : b);
      }
      final v = (q[0] + q[1] + q[2]) / 3;
      samples++;
      if (v > 0.85) paper.add(v);
    }
  }
  up.dispose();
  if (!identical(small, small0)) small.dispose();
  if (!identical(small0, bgr)) small0.dispose();
  final share = samples == 0 ? 0.0 : paper.length / samples;
  if (math.max(w, h) < kTextCleanGateMinEdge || paper.length <= 1000) return (null, share);
  final med = _median(paper);
  return (1.4826 * _median([for (final v in paper) (v - med).abs()]), share);
}

cv.Mat? _textClean(cv.Mat bgr, {required TextCleanLook look, required bool paperOnly, TextCleanReport? report, cv.Mat? judge}) {
  final sw = Stopwatch()..start();
  void lap(String name) {
    report?.stages[name] = sw.elapsedMilliseconds;
    sw.reset();
  }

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
  // g: the perceived brightness (luma) of the page over its paper. Stress
  // test of 30 Dec: with the plain mean of B, G and R a yellow highlighter
  // (mean ~0.85) counted as ink and FD Magic turned it olive; its luma is
  // ~0.95, paper-like, while blue and red ink stay dark.
  final g = Float32List(n);
  for (var i = 0, j = 0; i < n; i++, j += 3) {
    g[i] = 0.114 * rv[j] + 0.587 * rv[j + 1] + 0.299 * rv[j + 2];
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
  // Faint print (stress test: faint handwriting broke up): ink from 6 % under
  // the paper on a clean photo (grain raises it on a noisy one); 5 % also
  // caught JPEG specks.
  final weakT = med - math.max(0.06, 4.5 * sigma);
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
  lap('paper');
  final (inkm, strokes) = _inkByHysteresis(g, h, w, weakT, strongT);
  lap('ink');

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
  final grown = Uint8List.fromList(inkGrown.data);
  lap('colour');
  final lc = _strokeCores(g, grown, h, w, med);
  lap('cores');
  final lcMax = med - 0.10;

  // 5) Far or soft photos (owner, 30 Dec: a page shot from far away came
  // out bold and blurry): how blurred the text edges are, from their
  // steepest slope against their stroke's contrast. A blurred thin stroke
  // looks wider and paler, so it is deblurred first (Richardson-Lucy with
  // that blur) and its edge drawn a little towards its core, with a
  // steeper curve. A sharp page (blur <= 1.2 px) is cleaned as before.
  final blur = _edgeBlur(g, grown, lc, lcMax, med, h, w);
  final extra = math.max(0.0, blur - 1.2);
  final Float32List gs;
  if (blur > 1.3) {
    final gd = _deconvolve(g, h, w, med, blur, 8);
    gs = _unsharp(gd, h, w, look.sharpSigma, look.sharpen);
  } else {
    gs = _unsharp(g, h, w, blur > 1.2 ? math.max(look.sharpSigma, blur) : look.sharpSigma, math.min(2.0, look.sharpen + 0.6 * extra));
  }
  report?.blur = blur;
  lap(blur > 1.3 ? 'deblur' : 'sharpen');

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
  // edge stays where it was; on a blurred page steeper, and centred a
  // little towards the core (a blurred thin stroke's true edge is there).
  const steps = 4096;
  final curve = Float32List(steps + 1);
  final c = math.min(8.0, look.curve * math.max(1.0, blur / 1.2));
  final mid = math.max(0.3, 0.5 - 0.20 * extra);
  final norm = _tanh(c * 0.5);
  for (var s = 0; s <= steps; s++) {
    curve[s] = 0.5 + 0.5 * _tanh(c * (s / steps - mid)) / norm;
  }

  lap('masks');
  final out = Uint8List(n * 3);
  final colour = look.colour;
  final flatColour = look.flatColour;
  final keepLight = look.keepLight;
  final fullDark = look.fullDark;
  final minDark = look.minDark;
  for (var i = 0, j = 0; i < n; i++, j += 3) {
    final mi = mInk[i];
    final mc = mCol[i];
    // Plain paper (most of a page: no ink or colour area near it) is white
    // whatever its tone; the full sum below gives exactly 255 there too.
    if (mi == 0 && mc == 0) {
      out[j] = 255;
      out[j + 1] = 255;
      out[j + 2] = 255;
      continue;
    }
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
      var t = (gs[i] - core) / (med - core);
      t = t < 0 ? 0 : (t > 1 ? 1 : t);
      t = curve[(t * steps).round()];
      final d = 1 - core / med;
      var dark = d / fullDark;
      if (dark < minDark) dark = minDark;
      if (dark > 1) dark = 1;
      final y = 1 - dark * (1 - t);
      // Coloured ink keeps its colour (stress test: a blue stamp came out
      // pure blue): its channels are scaled together, never pushed apart,
      // and much of its own lightness stays.
      // (Inlined: a closure per pixel cost ~40 ms a page.)
      final rb = _unit(rv[j] * inv);
      final rg = _unit(rv[j + 1] * inv);
      final rr = _unit(rv[j + 2] * inv);
      var yin = _unit(gv * inv);
      if (yin < 0.02) yin = 0.02;
      final hi = rb > rg ? (rb > rr ? rb : rr) : (rg > rr ? rg : rr);
      final lo = rb < rg ? (rb < rr ? rb : rr) : (rg < rr ? rg : rr);
      var keep = (hi - lo - 0.08) / 0.15;
      keep = keep < 0 ? 0 : (keep > 1 ? 1 : keep);
      keep *= keepLight;
      final yt = yin > y ? y + keep * (yin - y) : y;
      final k = yt / yin;
      final ib = yt + colour * (_unit(rb * k) - yt);
      final ig = yt + colour * (_unit(rg * k) - yt);
      final ir = yt + colour * (_unit(rr * k) - yt);
      ob = mi * ib + (1 - mi) * ob;
      og = mi * ig + (1 - mi) * og;
      or = mi * ir + (1 - mi) * or;
    }
    out[j] = _byte(ob);
    out[j + 1] = _byte(og);
    out[j + 2] = _byte(or);
  }
  lap('tone');
  report
    ?..ink = ink
    ..strokes = strokes;
  return _mat(h, w, cv.MatType.CV_8UC3, out);
}

/// The two looks built on [textClean].
enum TextCleanLook {
  /// Auto: colour kept as it is.
  auto(curve: 2.4, sharpen: 0.7, fullDark: 0.26, minDark: 0.72, colour: 1.0, flatColour: 1.0, keepLight: 0.5),

  /// FD Magic: half the colour, a little darker and crisper.
  fdMagic(curve: 3.0, sharpen: 0.9, fullDark: 0.22, minDark: 0.80, colour: 0.5, flatColour: 0.6, keepLight: 0.4),

  /// Colour boost (v1.5 Build 2.4.12): Auto with coloured ink and colour
  /// areas 1.35x as colourful (the R2 Colour boost's chroma); black ink
  /// and white paper as Auto.
  colorBoost(curve: 2.4, sharpen: 0.7, fullDark: 0.26, minDark: 0.72, colour: 1.35, flatColour: 1.35, keepLight: 0.5);

  const TextCleanLook({
    required this.curve,
    required this.sharpen,
    required this.fullDark,
    required this.minDark,
    required this.colour,
    required this.flatColour,
    required this.keepLight,
  });

  /// How much of a coloured stroke's own lightness stays (0: toned like
  /// black ink, 1: as light as it was).
  final double keepLight;

  /// Steepness of the edge curve (0 = straight ramp).
  final double curve;

  /// Unsharp amount inside the ink (σ [sharpSigma]).
  final double sharpen;
  double get sharpSigma => 1.0;

  /// A stroke this much darker than the paper (share of it) goes fully
  /// black; fainter ones keep at least [minDark] of black.
  final double fullDark;
  final double minDark;

  /// Share of the ink's colour kept, and of colour areas' (above 1: more
  /// colourful than the photo).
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

  /// The text edges' blur (px, Gaussian σ): ~1 on a sharp photo, 2+ on a
  /// page shot from far away.
  double blur = 0;

  /// Milliseconds per step (paper, ink, colour, cores, sharpen or deblur,
  /// masks, tone), for the `[FD-ENH]` line.
  final Map<String, int> stages = {};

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
  // Marks under ~5 px (at 1.8 MP) are specks, not print.
  final amin = math.max(3, (n * 5e-6).toInt());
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

/// The blur (Gaussian σ, px) of the text's edges: for a blurred step the
/// steepest slope is contrast / (σ·√(2π)); the 95th percentile of slope
/// over contrast on the ink rim, where strokes stand out (contrast > 0.15).
/// 1.0 when there is too little text to tell; 0.6–5.
double _edgeBlur(Float32List g, Uint8List rim, Float32List lc, double lcMax, double med, int h, int w) {
  final gMat = _mat(h, w, cv.MatType.CV_32FC1, g);
  final gx = cv.sobel(gMat, cv.MatType.CV_32F, 1, 0, ksize: 3);
  final gy = cv.sobel(gMat, cv.MatType.CV_32F, 0, 1, ksize: 3);
  gMat.dispose();
  final xv = _floats(gx, 1);
  final yv = _floats(gy, 1);
  gx.dispose();
  gy.dispose();
  final ratios = <double>[];
  for (var i = 0; i < h * w; i++) {
    if (rim[i] == 0) continue;
    final core = lc[i] > lcMax ? lcMax : lc[i];
    final contrast = math.max(med - core, 1e-3);
    if (contrast <= 0.15) continue;
    final grad = math.sqrt(xv[i] * xv[i] + yv[i] * yv[i]) / 8;
    ratios.add(grad / contrast);
  }
  if (ratios.length <= 500) return 1.0;
  final slope = _percentile(Float64List.fromList(ratios), 0.95);
  return (1 / (math.sqrt(2 * math.pi) * math.max(slope, 1e-3))).clamp(0.6, 5.0);
}

/// Richardson-Lucy deblur of the ink (1 − page/paper) with a Gaussian of
/// [blur]·0.9, [rounds] times; back as a page (paper [med]).
Float32List _deconvolve(Float32List g, int h, int w, double med, double blur, int rounds) {
  final n = h * w;
  final sigV = Float32List(n);
  for (var i = 0; i < n; i++) {
    sigV[i] = 1 - _unit(g[i] / med) + 1e-3;
  }
  final sig = _mat(h, w, cv.MatType.CV_32FC1, sigV);
  final u = sig.clone();
  final s = blur * 0.9;
  final cap = cv.Mat.fromScalar(h, w, cv.MatType.CV_32FC1, cv.Scalar.all(1.5));
  // The same buffers every round (was six new full-size Mats a round: on
  // the owner's phone fresh memory costs as much as the arithmetic).
  final est = cv.Mat.empty();
  final ratio = cv.Mat.empty();
  final corr = cv.Mat.empty();
  for (var r = 0; r < rounds; r++) {
    cv.gaussianBlur(u, (0, 0), s, dst: est);
    est.convertTo(cv.MatType.CV_32FC1, inplace: true, beta: 1e-4);
    cv.divide(sig, est, dst: ratio);
    cv.gaussianBlur(ratio, (0, 0), s, dst: corr);
    cv.multiply(u, corr, dst: u);
    cv.min(u, cap, dst: u);
  }
  for (final m in [est, ratio, corr, cap, sig]) {
    m.dispose();
  }
  final uv = _floats(u, 1);
  u.dispose();
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = med * (1 - _unit(uv[i]));
  }
  return out;
}

/// [v] + [amount]·([v] − blur([v], [sigma])).
Float32List _unsharp(Float32List v, int h, int w, double sigma, double amount) {
  final m = _mat(h, w, cv.MatType.CV_32FC1, v);
  final b = cv.gaussianBlur(m, (0, 0), sigma);
  final s = cv.addWeighted(m, 1 + amount, b, -amount, 0);
  final out = _floats(s, 1);
  for (final x in [m, b, s]) {
    x.dispose();
  }
  return out;
}

/// OpenCV's default morphology border (dartcv4 passes 0 instead).
final cv.Scalar _neutralBorder = cv.Scalar.all(double.maxFinite);

/// The paper on a 1/4 copy: max filter (2 % of the short side), blur, back
/// to full size; at least 1.
cv.Mat _paperBackground(cv.Mat f) {
  final up = _paperBackgroundUp(f);
  final ones = cv.Mat.fromScalar(f.rows, f.cols, cv.MatType.CV_32FC3, cv.Scalar.all(1));
  final out = cv.max(up, ones);
  up.dispose();
  ones.dispose();
  return out;
}

/// [_paperBackground] before its floor of 1.
cv.Mat _paperBackgroundUp(cv.Mat f) {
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
  return up;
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

/// numpy's median (the middle value, or the mean of the two middle ones),
/// exactly, without sorting: selection in linear time.
double _median(List<double> v) {
  final a = Float64List.fromList(v);
  final n = a.length;
  if (n == 0) return 0;
  final m = n ~/ 2;
  if (n.isOdd) return _select(a, m);
  final lo = _select(a, m - 1);
  return (lo + _minFrom(a, m)) / 2;
}

/// numpy's linear percentile [q] (0..1) of [a] (reordered), exactly.
double _percentile(Float64List a, double q) {
  final pos = q * (a.length - 1);
  final lo = pos.floor();
  final x = _select(a, lo);
  if (lo + 1 >= a.length) return x;
  return x + (_minFrom(a, lo + 1) - x) * (pos - lo);
}

/// Reorders [a] so that a[k] is its k-th smallest value (everything left
/// of it no larger, right no smaller) and returns it (Hoare selection).
double _select(Float64List a, int k) {
  var l = 0;
  var r = a.length - 1;
  while (r > l) {
    final pivot = a[(l + r) >> 1];
    var i = l;
    var j = r;
    while (i <= j) {
      while (a[i] < pivot) {
        i++;
      }
      while (a[j] > pivot) {
        j--;
      }
      if (i <= j) {
        final t = a[i];
        a[i] = a[j];
        a[j] = t;
        i++;
        j--;
      }
    }
    if (k <= j) {
      r = j;
    } else if (k >= i) {
      l = i;
    } else {
      break;
    }
  }
  return a[k];
}

double _minFrom(Float64List a, int from) {
  var m = a[from];
  for (var i = from + 1; i < a.length; i++) {
    if (a[i] < m) m = a[i];
  }
  return m;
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
