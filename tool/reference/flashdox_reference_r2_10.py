"""
Flash Dox — reference for Update 2 · round R2, item R2-10 (flash_dox_v12_r2.md)
Colour pages, passports in Document mode, false "Fingers found", weak auto-crop.

Put this file next to flashdox_reference.py and flashdox_reference_r2.py
(tool/reference/). It does not replace them: it changes four functions of
flashdox_reference.py while it runs, and wraps detect() of flashdox_reference_r2.py.

  D. auto_v2()            Auto with colour protection + colour-page path   (R2-10 A)
  E. find_fingers_v2()    three shape rules against false fingers          (R2-10 C)
  F. detect()             page edge vs bedsheet / frame + second pass      (R2-10 D)

Run on a folder of photos (desktop check):
    python flashdox_reference_r2_10.py auto    in_dir out_dir   # cropped pages in
    python flashdox_reference_r2_10.py detect  in_dir out_dir   # photos in
    python flashdox_reference_r2_10.py golden  in_dir out.json  # expected quads + stage values (R2-12)
"""
from __future__ import annotations
import os, sys, glob, math
import numpy as np
import cv2 as cv

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import flashdox_reference as R          # round 12 reference (Auto, fingers, warp)
import flashdox_reference_r2 as R2      # R2 reference (detection v2)


# =====================================================================
# D. Auto: colour protection (R2-10 A)
# =====================================================================
# Why colour was lost (measured on the owner's workbook pages, 16 Dec):
#  1. _paper_background(): a crayon fill or a printed colour area is wide and
#     plain, so close+median takes it for "paper". Dividing by it turns it white
#     (pink apples, peach mango, red ladybirds came out white).
#  2. _whiten_paper(): light colours (yellow, pink, light green: L above
#     0.7 x paper) were pushed to white and their colour cut by up to 80 %.
#  3. the text-page gate counted colour fills as mid-tones.
# Colour kept on 5 workbook pages: 29..57 % today, 118..146 % with this (Auto adds 10 %).

CP_CHROMA_LO, CP_CHROMA_HI = 4.0, 9.0   # colour distance from the PAPER's own tint (Lab a,b):
                                        # below LO = paper / ink, above HI = colour
CP_OPEN = 5         # px at 500 px: thinner marks (text, ink, outlines) are not colour AREAS
CP_MIN_AREA = 4e-4  # of the page: smaller coloured blobs are ink, not areas
CP_MAX = 0.75       # colour areas above this share: no background fill (gentle path anyway)
CP_GENTLE = 0.60    # colour areas >= 60 % of the page -> gentle colour path (cover, photo, poster)


CP_REGION_DC = 5.0      # an outlined region (inside dark lines) whose MEAN colour distance
CP_REGION_MAX = 0.30    # is above this is a coloured-in area (light crayon fills, too)


def colour_areas(small_u8: np.ndarray) -> np.ndarray:
    """8-bit BGR, white-balanced, ~500 px -> uint8 mask, 255 = coloured AREA.
    Two ways in: (1) pixels clearly coloured (distance > 9 from the paper tint),
    (2) regions enclosed by dark lines (a drawing's outline) whose AVERAGE colour
    distance is > 5: light crayon (peach mango, pale red ladybird) leaves paper
    between its strokes, so pixel by pixel it looks like paper."""
    lab = cv.cvtColor(cv.medianBlur(small_u8, 5), cv.COLOR_BGR2LAB).astype(np.float32)
    a, b = lab[..., 1] - 128, lab[..., 2] - 128
    pa, pb = paper_tint(lab[..., 0], a, b)
    c = np.hypot(a - pa, b - pb)                  # colour distance from the paper
    m = (c > CP_CHROMA_HI).astype(np.uint8) * 255
    k = cv.getStructuringElement(cv.MORPH_ELLIPSE, (CP_OPEN, CP_OPEN))
    m = cv.morphologyEx(m, cv.MORPH_CLOSE, k)     # crayon strokes -> one fill
    m = cv.morphologyEx(m, cv.MORPH_OPEN, k)      # drop thin lines and coloured ink
    # (2) outlined regions
    gray = cv.cvtColor(small_u8, cv.COLOR_BGR2GRAY)
    paper_l = cv.medianBlur(cv.morphologyEx(gray, cv.MORPH_CLOSE, np.ones((9, 9), np.uint8)), 9)
    lines = ((paper_l.astype(np.int16) - gray) > 35).astype(np.uint8)
    lines = cv.dilate(lines, np.ones((3, 3), np.uint8))
    n, lab_r, st, _ = cv.connectedComponentsWithStats(1 - lines, connectivity=4)
    size = m.size
    sums = np.bincount(lab_r.ravel(), weights=c.ravel(), minlength=n)
    cnt = np.maximum(np.bincount(lab_r.ravel(), minlength=n), 1)
    meanc = sums / cnt
    ok = (st[:, cv.CC_STAT_AREA] >= 1e-3 * size) & (st[:, cv.CC_STAT_AREA] <= CP_REGION_MAX * size) & (meanc > CP_REGION_DC)
    ok[0] = ok[0] and False if lines[0, 0] else ok[0]
    reg = (ok[lab_r] * 255).astype(np.uint8)
    reg = cv.morphologyEx(reg, cv.MORPH_CLOSE, k)   # include the outline's inner edge
    m = cv.bitwise_or(m, reg)
    n, lab_, st, _ = cv.connectedComponentsWithStats(m, connectivity=8)
    keep = np.zeros(n, np.uint8)
    keep[1:] = (st[1:, cv.CC_STAT_AREA] >= CP_MIN_AREA * m.size).astype(np.uint8) * 255
    return cv.dilate(keep[lab_], k)


def paper_tint(L, a, b):
    """Median a, b of the paper: bright pixels (top 35 % of L) that are not
    strongly coloured. Cream paper or warm light is 'paper', not 'colour'."""
    Ls, as_, bs = L[::2, ::2], a[::2, ::2], b[::2, ::2]
    p = (Ls >= np.percentile(Ls, 65)) & (np.hypot(as_, bs) < 15)
    if p.sum() < 50:
        return 0.0, 0.0
    return float(np.median(as_[p])), float(np.median(bs[p]))


_orig_bg = R._paper_background
_orig_whiten = R._whiten_paper
_LAST_COLOUR_AREAS = None   # Dart: return it from paperBackground() as a third value


def _fill_from_around(img: np.ndarray, hole: np.ndarray) -> np.ndarray:
    """Fills the hole (255) with the paper level around it: normalised blur
    (blur(img x valid) / blur(valid)) at growing sizes, so big holes are filled
    from further away. Smooth, like the background itself; ~50x faster than
    cv.inpaint on a 500 px map."""
    valid = (hole == 0).astype(np.float32)
    out = img.astype(np.float32).copy()
    todo = hole > 0
    for sigma in (8, 20, 50, 120):
        num = cv.GaussianBlur(img * valid[..., None], (0, 0), sigma)
        den = cv.GaussianBlur(valid, (0, 0), sigma)[..., None]
        ok = (den[..., 0] > 0.05) & todo
        out[ok] = (num / np.maximum(den, 1e-6))[ok]
        todo &= ~ok
        if not todo.any():
            break
    if todo.any():                                   # nothing valid nearby: page mean
        out[todo] = img[~(hole > 0)].mean(axis=0) if (hole == 0).any() else img.mean(axis=(0, 1))
    return out


def _paper_background(f: np.ndarray) -> np.ndarray:
    """Round-12 background, then under colour areas the paper level is filled in
    from the paper around them (cv.inpaint at 500 px, like protected photos).
    Dividing then fixes the light but leaves the colour as it is."""
    h, w = f.shape[:2]
    s = R.BG_SIZE / max(h, w)
    sw, sh = max(1, int(w * s)), max(1, int(h * s))
    small = cv.resize(np.clip(f, 0, 255).astype(np.uint8), (sw, sh), interpolation=cv.INTER_AREA)
    col = colour_areas(small)
    share = col.mean() / 255
    global _LAST_COLOUR_AREAS
    _LAST_COLOUR_AREAS = col if 0 < share <= CP_MAX else None
    bg = _orig_bg(f)
    if share == 0 or share > CP_MAX:
        return bg
    bgs = cv.resize(bg, (sw, sh), interpolation=cv.INTER_AREA)
    filled = _fill_from_around(bgs, col)            # was cv.inpaint (radius 15): ~1 s, now ~15 ms
    filled = cv.GaussianBlur(filled, (0, 0), R.BG_SIGMA)
    wgt = cv.GaussianBlur(col.astype(np.float32) / 255, (0, 0), 2)
    wf = cv.resize(wgt, (w, h), interpolation=cv.INTER_LINEAR)[..., None]
    up = cv.resize(filled, (w, h), interpolation=cv.INTER_CUBIC)
    return wf * up + (1 - wf) * bg


def _whiten_paper(L, a, b):
    """Round-12 _whiten_paper with two changes:
    (1) the text-page gate counts mid-tones on NON-colour pixels only, and
    (2) coloured pixels keep their L and their chroma (smooth ramp: colour
        distance from the paper tint 4..9), and so does everything inside a
        colour AREA (the paper showing between crayon strokes)."""
    chroma = np.sqrt(a * a + b * b)
    Ls, cs = L[::4, ::4], chroma[::4, ::4]
    paperish = (cs < 12) & (Ls > np.percentile(Ls, 40))
    if not paperish.any():
        return L, np.ones_like(L), 0.0
    pL = float(np.percentile(Ls[paperish], 15))
    pa, pb = paper_tint(L, a, b)
    dc = np.sqrt((a - pa) ** 2 + (b - pb) ** 2)            # NEW: colour distance from the paper
    plain = dc[::4, ::4] < CP_CHROMA_LO                    # CHANGED: gate on plain pixels
    if plain.mean() < 0.2:
        return L, np.ones_like(L), 0.0
    mid = float(((Ls > 0.35 * pL) & (Ls < 0.80 * pL) & plain).sum() / plain.sum())
    strength = float(np.clip((0.10 - mid) / 0.03, 0.0, 1.0))
    if strength == 0.0:
        return L, np.ones_like(L), 0.0
    t0 = 0.70 * pL
    grid = np.linspace(0.0, 100.0, 1001, dtype=np.float32)
    x = np.clip((grid - t0) / max(1e-3, pL - t0), 0, 1)
    s_tab = (x * x * (3 - 2 * x)) * strength
    idx = np.clip(L * 10.0 + 0.5, 0, 1000).astype(np.int16)
    xc = np.clip((dc - CP_CHROMA_LO) / (CP_CHROMA_HI - CP_CHROMA_LO), 0, 1)
    keep = xc * xc * (3 - 2 * xc)                           # NEW: 0 = paper / ink, 1 = colour
    if _LAST_COLOUR_AREAS is not None:                     # NEW: inside a crayon / colour AREA the
        h, w = L.shape                                     # paper showing between strokes is kept too
        area = cv.resize(_LAST_COLOUR_AREAS.astype(np.float32) / 255, (w, h), interpolation=cv.INTER_LINEAR)
        area = cv.GaussianBlur(area, (0, 0), max(1.0, 0.004 * max(h, w)))
        keep = np.maximum(keep, area)
    s = s_tab[idx] * (1 - keep)
    return L + s * (100.0 - L), 1.0 - 0.8 * s, strength


def colour_share(bgr: np.ndarray) -> float:
    """Share of the page covered by colour areas (after a gray-world balance)."""
    h, w = bgr.shape[:2]
    s = 500 / max(h, w)
    small = cv.resize(bgr, (max(1, int(w * s)), max(1, int(h * s))), interpolation=cv.INTER_AREA)
    f = small.astype(np.float32)
    mean = f.reshape(-1, 3).mean(0)
    f *= 1.0 + 0.6 * (mean.mean() / np.maximum(mean, 1.0) - 1.0)
    return float(colour_areas(np.clip(f, 0, 255).astype(np.uint8)).mean() / 255)


def gentle_colour(bgr: np.ndarray) -> np.ndarray:
    """Colour pages (R2-04 Fix 2): white point from the brightest near-neutral
    pixels, mild levels, +8 % colour, light unsharp. No background division,
    no whitening, no despeckle."""
    img = R._denoise(bgr).astype(np.float32)
    lab = cv.cvtColor(np.clip(img / 255, 0, 1), cv.COLOR_BGR2LAB)
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    bright = (L > np.percentile(L, 85)) & (np.hypot(a, b) < 15)
    if bright.sum() > 200:
        a -= 0.8 * float(np.median(a[bright]))
        b -= 0.8 * float(np.median(b[bright]))
    lo, hi = R._pct(L, (0.5, 99.5))
    lab[..., 0] = np.clip((L - lo) / max(1e-3, hi - lo) * 98.0 + 1.0, 0, 100)
    lab[..., 1] = a * 1.08
    lab[..., 2] = b * 1.08
    out = cv.cvtColor(lab, cv.COLOR_LAB2BGR) * 255.0
    out = np.clip(out + 0.30 * (out - cv.GaussianBlur(out, (0, 0), 1.2)), 0, 255)
    return (out + 0.5).astype(np.uint8)


def auto_v2(bgr: np.ndarray, chroma: float = 1.10) -> np.ndarray:
    """Auto (and Color boost with chroma=1.35): gentle path for colour pages,
    colour protection otherwise. Grayscale / B&W keep using the old base."""
    if colour_share(bgr) >= CP_GENTLE:
        return gentle_colour(bgr)
    R._paper_background, R._whiten_paper = _paper_background, _whiten_paper
    try:
        return R.filter_auto_color(bgr, chroma=chroma)
    finally:
        R._paper_background, R._whiten_paper = _orig_bg, _orig_whiten


# =====================================================================
# E. Fingers: fewer false alarms (R2-10 C)
# =====================================================================
FINGER_MAX_AREA2 = 0.10   # was 0.20: a printed floor / band was taken for a finger
FINGER_MIN_POKE = 0.3     # depth into the page >= 0.3 x contact width on the edge


def find_fingers_v2(page_bgr: np.ndarray):
    """flashdox_reference.find_fingers + 3 rules (marked NEW)."""
    H, W = page_bgr.shape[:2]
    s = min(1.0, 1000.0 / max(H, W))
    small = cv.resize(page_bgr, (int(W * s), int(H * s)), interpolation=cv.INTER_AREA) if s < 1 else page_bgr
    h, w = small.shape[:2]
    skin = R._skin_mask(small)
    if cv.countNonZero(skin) > R.FINGER_MAX_SKIN * h * w:
        return None
    lab = cv.cvtColor(small, cv.COLOR_BGR2LAB).astype(np.float32)
    centre = lab[h // 5:4 * h // 5, w // 5:4 * w // 5].reshape(-1, 3)
    centre = centre[centre[:, 0] >= np.percentile(centre[:, 0], 60)]
    Lp, ap, bp = np.median(centre, axis=0)
    n, lbl, st, _ = cv.connectedComponentsWithStats(skin)
    out = np.zeros((h, w), np.uint8)
    m, short = 4, min(h, w)
    for i in range(1, n):
        x, y, bw, bh, a = st[i]
        if not (R.FINGER_MIN_AREA * h * w < a < FINGER_MAX_AREA2 * h * w):   # NEW max 0.10
            continue
        comp = lbl == i
        touch = {"top": comp[:m, :].any(0), "bottom": comp[-m:, :].any(0),
                 "left": comp[:, :m].any(1), "right": comp[:, -m:].any(1)}
        if (touch["top"].any() and touch["bottom"].any()) or (touch["left"].any() and touch["right"].any()):
            continue                                                         # NEW: spans the page
        edge = max(touch, key=lambda k: touch[k].sum())
        contact = int(touch[edge].sum())
        if contact < 0.02 * short or contact / float(len(touch[edge])) > R.FINGER_MAX_SPAN:
            continue
        depth = {"top": y + bh, "bottom": h - y, "left": x + bw, "right": w - x}[edge]
        if depth < R.FINGER_MIN_DEPTH * short or depth < FINGER_MIN_POKE * contact:  # NEW: pokes in
            continue
        L_, a_, b_ = lab[comp].mean(axis=0)
        dE = float(np.sqrt((L_ - Lp) ** 2 + (a_ - ap) ** 2 + (b_ - bp) ** 2))
        if dE < R.FINGER_MIN_DE or (a_ - ap) < R.FINGER_MIN_RED or (a_ - 128.0) > R.FINGER_MAX_RED:
            continue
        out[comp] = 255
    if not out.any():
        return None
    cnts, _ = cv.findContours(out, cv.RETR_EXTERNAL, cv.CHAIN_APPROX_SIMPLE)
    cv.drawContours(out, cnts, -1, 255, -1)
    k = max(5, int(0.02 * short) | 1)
    out = cv.dilate(out, cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k)))
    return cv.resize(out, (W, H), interpolation=cv.INTER_LINEAR) if s < 1 else out


# =====================================================================
# F. Detection: page edge vs bedsheet / board frame, second pass (R2-10 D)
# =====================================================================
# Owner's feedback (16 Dec, evening): v2 put the BOTTOM edge of book pages on the
# line between the bedsheet and the rug, below the page; on the whiteboard it took
# the frame in. Cause: score x area^1.2 prefers the bigger quad, and the
# bedsheet/rug line is a stronger edge than the soft page edge.
# Fix: a side whose paper just INSIDE it (closed L, text removed) is much darker
# than the page's own paper has taken in table / bedsheet / frame: score x 0.6.
DARK_BAND = 0.55     # inner band darker than 0.55 x the page's paper -> not page
DARK_PENALTY = 0.6   # per such side
RECHECK_TOP = 12     # the check runs on the 12 best quads, then they are re-ranked
RETRY_BELOW = 0.15
_touches_v2 = R2._touches


def touches_central(side, gray, sat, w, h):
    """Paper reaching this photo border, judged against the page's own paper
    (centre of the photo) and on the middle 60 % of the border only (hands and
    corners left out)."""
    b = max(3, int(0.01 * max(w, h)))
    ref = float(np.percentile(gray[int(.3 * h):int(.7 * h), int(.3 * w):int(.7 * w)], 60))
    y0, y1, x0, x1 = int(.2 * h), int(.8 * h), int(.2 * w), int(.8 * w)
    strip = {'top': (slice(0, b), slice(x0, x1)), 'bottom': (slice(h - b, h), slice(x0, x1)),
             'left': (slice(y0, y1), slice(0, b)), 'right': (slice(y0, y1), slice(w - b, w))}[side]
    return float(((gray[strip] > 0.78 * ref) & (sat[strip] < 60)).mean())


def dark_inside(q, virtual, bgL, refL):
    """How many REAL sides have a band just inside them (2 % of the photo) that is
    much darker than the page's paper (median closed L < 0.55 x page)."""
    h, w = bgL.shape
    d = max(4, int(0.02 * max(w, h)))
    cx = sum(p[0] for p in q) / 4; cy = sum(p[1] for p in q) / 4
    n = 0
    for i in range(4):
        if virtual[i]:
            continue
        a, b = q[i], q[(i + 1) % 4]
        dx, dy = b[0] - a[0], b[1] - a[1]
        L = math.hypot(dx, dy) + 1e-9
        nx, ny = -dy / L, dx / L
        mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
        if (cx - mx) * nx + (cy - my) * ny < 0:
            nx, ny = -nx, -ny                        # n points inside
        vals = [float(bgL[int(y), int(x)]) for t in np.linspace(0.1, 0.9, 20)
                for x, y in [(a[0] + dx * t + nx * d, a[1] + dy * t + ny * d)]
                if 0 <= x < w and 0 <= y < h]
        if vals and np.median(vals) < DARK_BAND * refL:
            n += 1
    return n


def _detect_once(bgr, debug=None):
    """flashdox_reference_r2.detect() with the dark-inside check (marked NEW)."""
    H, W = bgr.shape[:2]
    sc = R2.LONG / max(H, W)
    small = cv.resize(bgr, (int(W * sc), int(H * sc)), interpolation=cv.INTER_AREA)
    h, w = small.shape[:2]
    gray, sat, edges = R2._edges(small)
    g32 = gray.astype(np.float32)
    gx = cv.Sobel(g32, cv.CV_32F, 1, 0); gy = cv.Sobel(g32, cv.CV_32F, 0, 1); mag = R2._mag(gx, gy)   # R2-12
    thr = max(12.0, float(np.percentile(mag[::3, ::3], 75)))
    k = max(5, int(0.03 * max(w, h)) | 1)
    bgL = cv.GaussianBlur(cv.morphologyEx(gray, cv.MORPH_CLOSE, cv.getStructuringElement(cv.MORPH_RECT, (k, k))), (0, 0), 2)
    satbg = cv.medianBlur(sat, k if k < 255 else 255)
    refL = float(np.percentile(bgL[int(.3 * h):int(.7 * h), int(.3 * w):int(.7 * w)], 60))   # NEW
    hz, vt = R2._lines(edges, w, h)
    V = R2._virtual(w, h)
    touch = {kk: R2._touches(kk, gray, sat, w, h) for kk in V}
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
                    pts = [R2._meet(t, l), R2._meet(t, r), R2._meet(bm, r), R2._meet(bm, l)]
                    if any(p is None for p in pts): continue
                    if any(p[0] < -R2.OUT_MARGIN * w or p[0] > w * (1 + R2.OUT_MARGIN) or
                           p[1] < -R2.OUT_MARGIN * h or p[1] > h * (1 + R2.OUT_MARGIN) for p in pts):
                        continue
                    q = [(min(max(x, 0), w - 1), min(max(y, 0), h - 1)) for x, y in pts]
                    if q[0][1] > q[3][1] or q[0][0] > q[1][0]: continue
                    if not R2._valid(q, w, h): continue
                    cx = sum(p[0] for p in q) / 4; cy = sum(p[1] for p in q) / 4
                    sides = [(q[0], q[1], t), (q[1], q[2], r), (q[2], q[3], bm), (q[3], q[0], l)]
                    sup, con, nvirt = [], [], 0
                    for a, b, line in sides:
                        if line['virtual']:
                            nvirt += 1; sup.append(0.55); con.append(0.55)
                        else:
                            key = (round(a[0]), round(a[1]), round(b[0]), round(b[1]))
                            if key not in cache:
                                cache[key] = (R2._support(a, b, gx, gy, mag, thr), R2._contrast(a, b, (cx, cy), bgL, satbg))
                            sp, cn = cache[key]; sup.append(sp); con.append(cn)
                    if nvirt > 2: continue
                    area = abs(cv.contourArea(np.array(q, np.float32))) / (w * h)
                    s_sup = (np.mean(sup) * 0.7 + min(sup) * 0.3)
                    s_con = (np.mean(con) * 0.7 + min(con) * 0.3)
                    pre = s_sup * (0.35 + 0.65 * s_con) * area ** R2.AREA_EXP
                    if pre < 0.3 * best_pre:          # CHANGED 0.5 -> 0.3: the check below can reorder
                        continue
                    best_pre = max(best_pre, pre)
                    m = np.zeros((h, w), np.uint8)
                    cv.fillConvexPoly(m, np.array(q, np.int32), 1)
                    inside = (paper_mask & m).sum() / max(1, m.sum())
                    ranked.append([pre * (0.3 + 0.7 * inside), q, [bool(s[2]['virtual']) for s in sides]])
    ranked.sort(key=lambda r: -r[0])
    for r in ranked[:RECHECK_TOP]:                                                 # NEW
        r[0] *= DARK_PENALTY ** dark_inside(r[1], r[2], bgL, refL)
    ranked = sorted(ranked[:RECHECK_TOP], key=lambda r: -r[0]) + ranked[RECHECK_TOP:]
    if debug is not None:   # stage values to compare with the Dart port (golden file, R2-12)
        debug.update(size=[w, h], lines_h=len(hz), lines_v=len(vt),
                     line_offsets_h=sorted(round(float(l['off']), 1) for l in hz),
                     line_offsets_v=sorted(round(float(l['off']), 1) for l in vt),
                     touches={kk: round(float(v), 3) for kk, v in touch.items()}, ref_paper_L=round(float(refL), 1),
                     top5=[{'score': round(float(r[0]), 4), 'quad': [[round(float(x) / w, 4), round(float(y) / h, 4)] for x, y in r[1]],
                            'dark_sides': dark_inside(r[1], r[2], bgL, refL)} for r in ranked[:5]])
    if not ranked or ranked[0][0] < R2.ACCEPT:
        return None, (ranked[0][0] if ranked else 0.0)
    return [(x / sc, y / sc) for x, y in ranked[0][1]], ranked[0][0]


def detect(bgr, debug=None):
    """Pass 1: _detect_once(). If it finds nothing or scores < 0.15, pass 2 with
    touches_central() and keep the better. Returns (quad | None, score, pass).
    debug: a dict, filled with the stage values of pass 1 (and pass 2)."""
    d1 = {} if debug is not None else None
    q, s = _detect_once(bgr, d1)
    if debug is not None:
        debug['pass1'] = d1
    if q is not None and s >= RETRY_BELOW:
        return q, s, 1
    R2._touches = touches_central
    try:
        d2 = {} if debug is not None else None
        q2, s2 = _detect_once(bgr, d2)
        if debug is not None:
            debug['pass2'] = d2
    finally:
        R2._touches = _touches_v2
    if q2 is not None and s2 > s:
        return q2, s2, 2
    return q, s, 1


if __name__ == '__main__':
    if len(sys.argv) == 4 and sys.argv[1] == 'golden':
        import json
        src, out = sys.argv[2:]
        res = {}
        for f in sorted(glob.glob(os.path.join(src, '*'))):
            img = cv.imread(f)
            if img is None:
                continue
            dbg = {}
            q, s, p = detect(img, dbg)
            H, W = img.shape[:2]
            res[os.path.basename(f)] = {'quad': None if q is None else [[round(float(x) / W, 4), round(float(y) / H, 4)] for x, y in q],
                                        'score': round(float(s), 4), 'pass': p, 'stages': dbg}
        json.dump(res, open(out, 'w'), indent=1, default=float)
        print('wrote', out, len(res))
        sys.exit(0)
    if len(sys.argv) != 4 or sys.argv[1] not in ('auto', 'detect'):
        print(__doc__); sys.exit(1)
    mode, src, dst = sys.argv[1:]
    os.makedirs(dst, exist_ok=True)
    for f in sorted(glob.glob(os.path.join(src, '*'))):
        img = cv.imread(f)
        if img is None:
            continue
        n = os.path.splitext(os.path.basename(f))[0]
        if mode == 'auto':
            sh = colour_share(img)
            cv.imwrite(os.path.join(dst, n + '_auto_v2.jpg'), auto_v2(img))
            fing = find_fingers_v2(img)
            print(f'{n}: colour areas {sh:.0%} -> {"gentle" if sh >= CP_GENTLE else "protected"}'
                  f', fingers {"yes" if fing is not None else "no"}')
        else:
            q, s, p = detect(img)
            cv.imwrite(os.path.join(dst, n + '_detect.jpg'), R2._draw(img, q, s, n))
            print(f'{n}: score={s:.3f} pass={p} {"ok" if q else "none"}')
