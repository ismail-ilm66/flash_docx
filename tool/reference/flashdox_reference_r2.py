"""
Flash Dox — reference for Update 2 · round R2 (flash_dox_v12_r2.md)

Three parts, each standalone (does NOT replace flashdox_reference.py or
flashdox_penmarks.py; add it next to them):

  A. stroke_protection()   faint small print survives whitening   (R2-03)
  B. ink_colour_lift()     blue / red / green pen stays coloured    (R2-04)
  C. detect()              page detection v2                       (R2-08)

Run on a folder of photos (desktop check):
    python flashdox_reference_r2.py detect  in_dir out_dir
    python flashdox_reference_r2.py ink     in_dir out_dir   # on Auto-filter results
"""
from __future__ import annotations
import math, sys, os, glob
import numpy as np
import cv2 as cv


# =====================================================================
# A. Faint text protection (R2-03)
# =====================================================================
# Used inside whitenPaper() and the grain rule of _despeckle_L(), on the
# L channel (0..100) after the 1 %/99.5 % levels stretch.
FT_KERNEL = 0.012      # closing kernel, share of the page's long side
FT_BLUR = 0.7          # px, before the closing
FT_DEPTH_MIN = 4.0     # L units below the local paper = a mark
FT_MIN_AREA = 1.5e-5   # stroke component >= this share of the page (and >= 10 px)
FT_MEAN_DEPTH = 5.5    # mean depth of a stroke component
FT_RAMP = (3.0, 8.0)   # depth 3..8 -> protection 0..1
FT_BOOST = 0.35        # faint strokes get darker by 0.35 x depth (max depth 25)


def ink_depth(L: np.ndarray) -> np.ndarray:
    """How much darker each pixel is than the paper right around it (L units)."""
    k = max(5, int(FT_KERNEL * max(L.shape)) | 1)
    se = cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k))
    Lb = cv.GaussianBlur(L.astype(np.float32), (0, 0), FT_BLUR)
    return cv.morphologyEx(Lb, cv.MORPH_CLOSE, se) - Lb


def stroke_protection(L: np.ndarray):
    """Returns (protect 0..1, depth) for real letter strokes only.
    Grain and specks (tiny or shallow components) get 0, so the paper is
    still whitened."""
    d = ink_depth(L)
    m = (d > FT_DEPTH_MIN).astype(np.uint8)
    n, lab, st, _ = cv.connectedComponentsWithStats(m, connectivity=8)
    min_a = max(10, int(FT_MIN_AREA * L.size))
    sums = np.bincount(lab.ravel(), weights=d.ravel(), minlength=n)
    mean_d = sums / np.maximum(st[:, cv.CC_STAT_AREA], 1)
    keep = np.zeros(n, bool)
    keep[1:] = (st[1:, cv.CC_STAT_AREA] >= min_a) & (mean_d[1:] >= FT_MEAN_DEPTH)
    strokes = keep[lab].astype(np.float32)
    lo, hi = FT_RAMP
    protect = strokes * np.clip((d - lo) / (hi - lo), 0, 1)
    return protect, d * strokes


def apply_whiten_with_protection(L, whiten_amount):
    """How whitenPaper() and the grain rule use it.
    whiten_amount = the existing s (0..1) per pixel, BEFORE this change.
      new L = L + s*(1-protect)*(100-L), then faint strokes get a small boost."""
    protect, depth = stroke_protection(L)
    s = whiten_amount * (1.0 - protect)
    out = L + s * (100.0 - L)
    boosted = np.minimum(out, L - FT_BOOST * np.clip(depth, 0, 25))
    return np.where(depth > 0, boosted, out)


# =====================================================================
# B. Ink colour lift (R2-04)
# =====================================================================
# Runs at the end of the Auto (and Color boost) filter, on the finished
# colour page. Black ink and print (component chroma < 4) are untouched.
INK_DEPTH = 12.0       # clear ink strokes only
INK_MIN_CHROMA = 4.0   # mean Lab chroma of a stroke component = coloured ink
INK_GAIN = 2.8         # target chroma = max(chroma x 2.8, 28), capped at 55
INK_TARGET_MIN, INK_TARGET_MAX = 28.0, 55.0
INK_LIFT = (0.6, 16.0) # coloured ink L -> max(L, 0.6 L + 16): navy reads as blue


def ink_colour_lift(bgr: np.ndarray) -> np.ndarray:
    f = bgr.astype(np.float32) / 255.0
    lab = cv.cvtColor(f, cv.COLOR_BGR2Lab)
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    d = ink_depth(L)
    stroke = (d > INK_DEPTH).astype(np.uint8)
    n, lab_, st, _ = cv.connectedComponentsWithStats(stroke, connectivity=8)
    wsum = np.bincount(lab_.ravel(), weights=d.ravel(), minlength=n) + 1e-6
    ma = np.bincount(lab_.ravel(), weights=(a * d).ravel(), minlength=n) / wsum
    mb = np.bincount(lab_.ravel(), weights=(b * d).ravel(), minlength=n) / wsum
    mc = np.hypot(ma, mb)
    coloured = mc >= INK_MIN_CHROMA
    coloured[0] = False
    tc = np.clip(np.maximum(mc * INK_GAIN, INK_TARGET_MIN), 0, INK_TARGET_MAX)
    m = coloured[lab_]
    ua = np.where(m, (ma / np.maximum(mc, 1e-6))[lab_], 0)
    ub = np.where(m, (mb / np.maximum(mc, 1e-6))[lab_], 0)
    w = np.clip((d - 8) / 10, 0, 1) * m          # full effect on the stroke core only
    A = a * (1 - w) + ua * tc[lab_] * w
    B = b * (1 - w) + ub * tc[lab_] * w
    Lt = np.where(m, np.maximum(L, INK_LIFT[0] * L + INK_LIFT[1]), L)
    L2 = L * (1 - w) + Lt * w
    out = cv.cvtColor(np.dstack([L2, A, B]).astype(np.float32), cv.COLOR_Lab2BGR)
    return (np.clip(out, 0, 1) * 255).astype(np.uint8)


# =====================================================================
# C. Page detection v2 (R2-08)
# =====================================================================
"""
Flash Dox — reference: page detection v2 (Update 2 · round R2)

Quad search from straight lines, built for the failures in the R2 test set:
  * page lying on a stack of other papers (weak edges, many inner lines)
  * page on a busy / coloured background (bed sheet, flowers)
  * page running off the photo edge (bottom or side cut by the frame)
and with strict shape checks, so a broken quad (a "triangle" with two
corners on one point) can never be returned.

Steps (all on a 640 px copy):
  1. edge map  = Canny on grey  OR  Canny on saturation   (colour backgrounds)
  2. lines     = HoughLinesP, merged by angle + distance, split into
                 "horizontal-ish" and "vertical-ish"; the 4 photo borders are
                 added as virtual lines (page running off the photo)
  3. quads     = every top/bottom x left/right pair of the strongest lines
  4. checks    = convex, corners inside the photo (+3 %), each side >= 18 % of
                 the photo, every corner angle 55..125 deg, area >= 15 %
  5. score     = edge support of each real side (gradient along the side,
                 pointing across it)  x  paper-step contrast (below)
                 x  paper inside (bright + not colourful)
                 x  area^1.2 (prefer the outer sheet edge over inner tables)
  contrast = a step in the PAPER (closed L, text removed) or in colour across
             the side; printed rules and text lines have none, so they lose
                 virtual (photo-border) sides only when the page really
                 touches that border, and they score a fixed 0.55
Returns corners in the input image's pixels (TL, TR, BR, BL) and a score.
"""
LONG = 640
MIN_SIDE = 0.18      # of the photo's shorter side
MIN_AREA = 0.15
ANG_LO, ANG_HI = 55.0, 125.0
TOPK = 9             # strongest lines kept per direction
OUT_MARGIN = 0.03    # corners may sit this far outside the photo (then clamped)
ACCEPT = 0.10        # below this score: "couldn't find the edges"

AREA_EXP = 1.2     # prefer the outer sheet edge over inner boxes and ruled lines


# R2-12 (developer, 18 Dec): two OpenCV steps round differently on ARM (phones,
# Apple M) and x86: BGR->HSV saturation (by up to ~4000 pixels at 640 px) and
# cv.magnitude (1-2 float ulps, which moves the Canny threshold). The Hough
# stage turns that into other lines, so detect() gave other quads on ARM on 5
# of the owner's 18 photos. _sat() is OpenCV's integer formula (what its x86
# build returns); _mag() is a correctly rounded sqrt. Same result on every CPU.
_SDIV = np.array([0] + [int(round((255 << 12) / i)) for i in range(1, 256)], np.int64)


def _sat(bgr):
    b = bgr.astype(np.int64)
    v = b.max(2)
    return ((((v - b.min(2)) * _SDIV[v]) + (1 << 11)) >> 12).astype(np.uint8)


def _mag(gx, gy):
    gx = gx.astype(np.float64); gy = gy.astype(np.float64)
    return np.sqrt(gx * gx + gy * gy).astype(np.float32)


def _edges(small):
    gray = cv.GaussianBlur(cv.cvtColor(small, cv.COLOR_BGR2GRAY), (5, 5), 0)
    sat = _sat(cv.GaussianBlur(small, (5, 5), 0))                   # R2-12: was cvtColor(HSV)[..., 1]
    h, w = gray.shape
    def canny(img):
        # thresholds from the gradient strength, not the brightness: a white
        # page on white paper has weak but real edges
        g = _mag(cv.Sobel(img, cv.CV_32F, 1, 0), cv.Sobel(img, cv.CV_32F, 0, 1))   # R2-12
        hi = float(np.clip(np.percentile(g[::2, ::2], 88), 30, 400))
        return cv.Canny(img, 0.4 * hi, hi, L2gradient=True)
    e = cv.bitwise_or(canny(gray), canny(sat))
    # drop short edge pieces (text, specks): page edges are long
    n, lab, st, _ = cv.connectedComponentsWithStats(e, connectivity=8)
    keep = np.zeros(n, np.uint8)
    span = np.maximum(st[:, 2], st[:, 3])
    keep[1:] = (span[1:] >= 0.06 * min(w, h)).astype(np.uint8) * 255
    e = keep[lab]
    return gray, sat, e


def _lines(edges, w, h):
    mn = min(w, h)
    raw = cv.HoughLinesP(edges, 1, np.pi / 180, 50, minLineLength=int(0.12 * mn), maxLineGap=int(0.03 * mn))
    hz, vt = [], []
    if raw is None:
        return hz, vt
    for x1, y1, x2, y2 in raw.reshape(-1, 4):
        ang = math.degrees(math.atan2(y2 - y1, x2 - x1)) % 180
        L = math.hypot(x2 - x1, y2 - y1)
        seg = ((float(x1), float(y1)), (float(x2), float(y2)), L, ang)
        if ang < 35 or ang > 145:
            hz.append(seg)
        elif 55 < ang < 125:
            vt.append(seg)
    return _pick(_merge(hz, True, w, h)), _pick(_merge(vt, False, w, h))


def _merge(segs, horizontal, w, h):
    """Group segments lying on one line; a group's strength = total length."""
    groups = []
    for (p, q, L, ang) in sorted(segs, key=lambda s: -s[2]):
        # line offset at the image centre line
        if horizontal:
            t = (w / 2 - p[0]) / ((q[0] - p[0]) or 1e-6); off = p[1] + t * (q[1] - p[1])
        else:
            t = (h / 2 - p[1]) / ((q[1] - p[1]) or 1e-6); off = p[0] + t * (q[0] - p[0])
        for g in groups:
            da = abs(((g['ang'] - ang) + 90) % 180 - 90)
            if da < 4 and abs(g['off'] - off) < 0.02 * max(w, h):
                g['L'] += L; g['segs'].append((p, q)); break
        else:
            groups.append({'ang': ang, 'off': off, 'L': L, 'segs': [(p, q)], 'virtual': False})
    out = []
    for g in groups:
        pts = np.array([pt for s in g['segs'] for pt in s], np.float32)
        vx, vy, x0, y0 = cv.fitLine(pts, cv.DIST_L2, 0, 0.01, 0.01).ravel()
        # strength = covered span along the line (a thick printed rule gives two
        # parallel edges; summing them would double its weight)
        t = [(px - x0) * vx + (py - y0) * vy for px, py in pts]
        span = float(max(t) - min(t))
        out.append({'p': (x0 - vx * 1000, y0 - vy * 1000), 'q': (x0 + vx * 1000, y0 + vy * 1000),
                    'L': min(span, g['L']), 'off': g['off'], 'virtual': False})
    return out


def _pick(lines):
    """The TOPK longest lines, plus the 3 outermost on each side among the
    reasonably long ones: the sheet edge is the outermost line, and a page
    full of tables or ruled lines can push it out of a plain top-K."""
    if not lines:
        return []
    longest = sorted(lines, key=lambda l: -l['L'])
    keep = longest[:TOPK]
    ok = [l for l in lines if l['L'] >= 0.25 * longest[0]['L']]
    by_off = sorted(ok, key=lambda l: l['off'])
    for l in by_off[:3] + by_off[-3:]:
        if all(l is not k for k in keep):
            keep.append(l)
    return keep


def _virtual(w, h):
    return {'top': {'p': (0, 0), 'q': (w - 1, 0), 'virtual': 'top', 'L': 0},
            'bottom': {'p': (0, h - 1), 'q': (w - 1, h - 1), 'virtual': 'bottom', 'L': 0},
            'left': {'p': (0, 0), 'q': (0, h - 1), 'virtual': 'left', 'L': 0},
            'right': {'p': (w - 1, 0), 'q': (w - 1, h - 1), 'virtual': 'right', 'L': 0}}


def _meet(a, b):
    (x1, y1), (x2, y2) = a['p'], a['q']; (x3, y3), (x4, y4) = b['p'], b['q']
    d = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
    if abs(d) < 1e-9:
        return None
    t = ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / d
    return (x1 + t * (x2 - x1), y1 + t * (y2 - y1))


def _valid(q, w, h):
    """Strict shape checks: no duplicate corners, convex, sane angles and sides."""
    mn = min(w, h)
    for i in range(4):
        a, b = q[i], q[(i + 1) % 4]
        if math.hypot(b[0] - a[0], b[1] - a[1]) < MIN_SIDE * mn:
            return False
    cross = []
    for i in range(4):
        a, b, c = q[i - 1], q[i], q[(i + 1) % 4]
        v1 = (a[0] - b[0], a[1] - b[1]); v2 = (c[0] - b[0], c[1] - b[1])
        ang = math.degrees(math.acos(max(-1, min(1, (v1[0] * v2[0] + v1[1] * v2[1]) /
                                                  (math.hypot(*v1) * math.hypot(*v2) + 1e-9)))))
        if not (ANG_LO <= ang <= ANG_HI):
            return False
        cross.append((b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0]))
    if not (all(c > 0 for c in cross) or all(c < 0 for c in cross)):
        return False
    area = abs(cv.contourArea(np.array(q, np.float32)))
    return area >= MIN_AREA * w * h


def _side_samples(a, b, n=40):
    return [(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t) for t in np.linspace(0.06, 0.94, n)]


def _support(a, b, gx, gy, mag, thr):
    dx, dy = b[0] - a[0], b[1] - a[1]; L = math.hypot(dx, dy) + 1e-9
    nx, ny = -dy / L, dx / L
    h, w = mag.shape; hits = tot = 0
    for (x, y) in _side_samples(a, b):
        tot += 1
        for o in (-2, -1, 0, 1, 2):
            xi, yi = int(round(x + nx * o)), int(round(y + ny * o))
            if 0 <= xi < w and 0 <= yi < h:
                m = mag[yi, xi]
                if m > thr and abs(gx[yi, xi] * nx + gy[yi, xi] * ny) / (m + 1e-6) > 0.7:
                    hits += 1; break
    return hits / max(1, tot)


def _contrast(a, b, centre, bgL, sat):
    """Is there a real boundary here? Compares the PAPER (text and printed
    lines removed by a closing) just inside vs just outside the side:
    a brightness step or a colour step. A printed rule or a text line has the
    same paper on both sides, so it scores ~0."""
    dx, dy = b[0] - a[0], b[1] - a[1]; L = math.hypot(dx, dy) + 1e-9
    nx, ny = -dy / L, dx / L
    mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
    if (centre[0] - mx) * nx + (centre[1] - my) * ny < 0:
        nx, ny = -nx, -ny                       # n points inside
    h, w = bgL.shape; d = max(5, int(0.025 * max(w, h)))
    steps, csteps = [], []
    for (x, y) in _side_samples(a, b, 30):
        xi, yi = int(x + nx * d), int(y + ny * d); xo, yo = int(x - nx * d), int(y - ny * d)
        if 0 <= xi < w and 0 <= yi < h and 0 <= xo < w and 0 <= yo < h:
            steps.append(float(bgL[yi, xi]) - float(bgL[yo, xo]))
            csteps.append(float(sat[yo, xo]) - float(sat[yi, xi]))
    if len(steps) < 8:
        return 0.0
    step = abs(float(np.median(steps)))
    cstep = max(0.0, float(np.median(csteps)))
    return float(max(np.clip((step - 4) / 20.0, 0, 1), np.clip((cstep - 8) / 40.0, 0, 1)))


def _touches(side, small_gray, small_sat, w, h):
    """Does bright, pale 'paper' reach this photo border (page running off the photo)?"""
    b = max(3, int(0.01 * max(w, h)))
    strip = {'top': (slice(0, b), slice(None)), 'bottom': (slice(h - b, h), slice(None)),
             'left': (slice(None), slice(0, b)), 'right': (slice(None), slice(w - b, w))}[side]
    g, s = small_gray[strip], small_sat[strip]
    paper = (g > np.percentile(small_gray, 60)) & (s < 60)
    return paper.mean()


REFINE_MAX = 0.12    # search outward up to 12 % of the photo's short side
REFINE_STEP = 6.0    # paper brightness drop (closed L, 0..255) that marks the real edge
REFINE_WEAK = 0.30   # only sides whose own contrast is below this are moved


def _line_of(a, b):
    return {'p': a, 'q': b, 'virtual': False}


def _refine_outward(q, bgL, satbg, w, h):
    """A side that sits on a printed line inside the page (a header bar, a
    footer rule) has no paper step across it. Slide such a side outward,
    keeping its angle, while the paper continues (same brightness, not
    colourful), and stop at the first clear brightness or colour step: that
    is the sheet edge. Corners are rebuilt from the neighbouring sides."""
    q = [tuple(p) for p in q]
    mn = min(w, h)
    cx = sum(p[0] for p in q) / 4; cy = sum(p[1] for p in q) / 4
    for i in range(4):
        a, b = q[i], q[(i + 1) % 4]
        if _contrast(a, b, (cx, cy), bgL, satbg) >= REFINE_WEAK:
            continue
        dx, dy = b[0] - a[0], b[1] - a[1]; L = math.hypot(dx, dy) + 1e-9
        nx, ny = -dy / L, dx / L
        mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
        if (cx - mx) * nx + (cy - my) * ny > 0:
            nx, ny = -nx, -ny                   # n points OUTSIDE
        pts = _side_samples(a, b, 25)
        def level(t):
            v, c = [], []
            for (x, y) in pts:
                xx, yy = int(round(x + nx * t)), int(round(y + ny * t))
                if 0 <= xx < w and 0 <= yy < h:
                    v.append(float(bgL[yy, xx])); c.append(float(satbg[yy, xx]))
            if len(v) < 10:
                return None
            return float(np.median(v)), float(np.median(c))
        base = level(-0.03 * mn)                # paper just inside
        if base is None:
            continue
        found = None
        for t in np.arange(2, REFINE_MAX * mn, 1.0):
            lv = level(t)
            if lv is None:
                break                           # reached the photo border: page runs off it
            if base[0] - lv[0] > REFINE_STEP or lv[1] - base[1] > 18:
                found = t - 1; break
        if found is None:
            # ran into the photo border while the paper continued
            lv = level(REFINE_MAX * mn)
            if lv is None:
                found = None                    # leave to the virtual-border logic
            continue_ok = False
            if found is None:
                continue
        if found <= 2:
            continue
        na = (a[0] + nx * found, a[1] + ny * found); nb = (b[0] + nx * found, b[1] + ny * found)
        moved = _line_of(na, nb)
        prev = _line_of(q[i - 1], q[i]); nxt = _line_of(q[(i + 1) % 4], q[(i + 2) % 4])
        p1 = _meet(prev, moved); p2 = _meet(moved, nxt)
        if p1 is None or p2 is None:
            continue
        cand = list(q)
        cand[i] = (min(max(p1[0], 0), w - 1), min(max(p1[1], 0), h - 1))
        cand[(i + 1) % 4] = (min(max(p2[0], 0), w - 1), min(max(p2[1], 0), h - 1))
        if _valid(cand, w, h):
            q = cand
    return q


def detect(bgr):
    H, W = bgr.shape[:2]
    sc = LONG / max(H, W)
    small = cv.resize(bgr, (int(W * sc), int(H * sc)), interpolation=cv.INTER_AREA)
    h, w = small.shape[:2]
    gray, sat, edges = _edges(small)
    g32 = gray.astype(np.float32)
    gx = cv.Sobel(g32, cv.CV_32F, 1, 0); gy = cv.Sobel(g32, cv.CV_32F, 0, 1); mag = _mag(gx, gy)   # R2-12
    thr = max(12.0, float(np.percentile(mag[::3, ::3], 75)))
    k = max(5, int(0.03 * max(w, h)) | 1)
    bgL = cv.GaussianBlur(cv.morphologyEx(gray, cv.MORPH_CLOSE, cv.getStructuringElement(cv.MORPH_RECT, (k, k))), (0, 0), 2)
    satbg = cv.medianBlur(sat, k if k < 255 else 255)
    hz, vt = _lines(edges, w, h)
    V = _virtual(w, h)
    touch = {k: _touches(k, gray, sat, w, h) for k in V}
    tops = hz + ([V['top']] if touch['top'] > 0.35 else [])
    bots = hz + ([V['bottom']] if touch['bottom'] > 0.35 else [])
    lefts = vt + ([V['left']] if touch['left'] > 0.35 else [])
    rights = vt + ([V['right']] if touch['right'] > 0.35 else [])
    best_pre = 0.0; ranked = []; cache = {}
    paper_mask = ((gray > np.percentile(gray, 45)) & (sat < 70)).astype(np.uint8)
    for t in tops:
        for bm in bots:
            if t is bm: continue
            for l in lefts:
                for r in rights:
                    if l is r: continue
                    pts = [_meet(t, l), _meet(t, r), _meet(bm, r), _meet(bm, l)]
                    if any(p is None for p in pts): continue
                    if any(p[0] < -OUT_MARGIN * w or p[0] > w * (1 + OUT_MARGIN) or
                           p[1] < -OUT_MARGIN * h or p[1] > h * (1 + OUT_MARGIN) for p in pts):
                        continue
                    q = [(min(max(x, 0), w - 1), min(max(y, 0), h - 1)) for x, y in pts]
                    if q[0][1] > q[3][1] or q[0][0] > q[1][0]:
                        continue                          # top below bottom / left right of right
                    if not _valid(q, w, h): continue
                    cx = sum(p[0] for p in q) / 4; cy = sum(p[1] for p in q) / 4
                    sides = [(q[0], q[1], t), (q[1], q[2], r), (q[2], q[3], bm), (q[3], q[0], l)]
                    sup, con, nvirt = [], [], 0
                    for a, b, line in sides:
                        if line['virtual']:
                            nvirt += 1; sup.append(0.55); con.append(0.55)
                        else:
                            key = (round(a[0]), round(a[1]), round(b[0]), round(b[1]))
                            if key not in cache:
                                cache[key] = (_support(a, b, gx, gy, mag, thr), _contrast(a, b, (cx, cy), bgL, satbg))
                            sp, cn = cache[key]; sup.append(sp); con.append(cn)
                    if nvirt > 2: continue
                    area = abs(cv.contourArea(np.array(q, np.float32))) / (w * h)
                    s_sup = (np.mean(sup) * 0.7 + min(sup) * 0.3)
                    s_con = (np.mean(con) * 0.7 + min(con) * 0.3)
                    pre = s_sup * (0.35 + 0.65 * s_con) * area ** AREA_EXP
                    if pre < 0.5 * best_pre:
                        continue                          # can't win: skip the costly paper check
                    best_pre = max(best_pre, pre)
                    m = np.zeros((h, w), np.uint8)
                    cv.fillConvexPoly(m, np.array(q, np.int32), 1)
                    inside = (paper_mask & m).sum() / max(1, m.sum())
                    ranked.append((pre * (0.3 + 0.7 * inside), q))
    ranked.sort(key=lambda r: -r[0])
    if not ranked or ranked[0][0] < ACCEPT:
        return None, (ranked[0][0] if ranked else 0.0), ranked[:5]
    s, q = ranked[0]
    # (outward refinement tried and dropped: it fixed one photo and broke another)
    return [(x / sc, y / sc) for x, y in q], s, ranked[:5]



def _draw(bgr, q, s, name):
    out = bgr.copy()
    if q is not None:
        cv.polylines(out, [np.array(q, np.int32)], True, (0, 200, 255), max(3, out.shape[1] // 200))
    cv.putText(out, f'{name} score={s:.2f}' + ('' if q else ' NONE'), (20, 60),
               cv.FONT_HERSHEY_SIMPLEX, 1.6, (0, 0, 255), 4)
    return out


if __name__ == '__main__':
    if len(sys.argv) != 4 or sys.argv[1] not in ('detect', 'ink'):
        print(__doc__); sys.exit(1)
    mode, src, dst = sys.argv[1:]
    os.makedirs(dst, exist_ok=True)
    for f in sorted(glob.glob(os.path.join(src, '*'))):
        img = cv.imread(f)
        if img is None:
            continue
        n = os.path.splitext(os.path.basename(f))[0]
        t = cv.getTickCount()
        if mode == 'detect':
            q, s, _ = detect(img)
            cv.imwrite(os.path.join(dst, n + '_detect.jpg'), _draw(img, q, s, n))
            info = f'score={s:.3f} {"ok" if q else "none"}'
        else:
            cv.imwrite(os.path.join(dst, n + '_ink.jpg'), ink_colour_lift(img))
            info = 'done'
        ms = (cv.getTickCount() - t) / cv.getTickFrequency() * 1000
        print(f'{n}: {info} {ms:.0f} ms')
