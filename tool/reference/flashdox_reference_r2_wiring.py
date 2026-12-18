"""
Flash Dox — how the app wires flashdox_reference_r2.py parts A and B into the
filters (developer, 18 Dec 2026; not an owner file). The parity tests compare
the Dart filters with outputs made through this module.

A. Faint text (R2-03), in both whitening steps (round 12 `_whiten_paper`, used
   by Grayscale, and R2-10 `_whiten_paper`, used by Auto and Colour boost):
   - the whitening amount s is multiplied by (1 - protect),
   - faint strokes get darker by 0.35 x depth (apply_whiten_with_protection),
   - the grain rule of `_despeckle_L` skips pixels with protect >= 0.5.
   Only when the page is whitened (strength > 0): a page that isn't loses
   nothing, so nothing is boosted either.
   The chroma multiplier follows the protected s (1 - 0.8 s), so a protected
   coloured stroke keeps its colour too.
B. Ink colour lift (R2-04 Fix 1), at the end of Auto and Colour boost on the
   paper path (not the gentle colour path; not Grayscale or B&W).
   CHANGED: the R2-10 colour areas (crayon fills, printed colour; grown by
   0.5 % of the page) are left out of the stroke map. On the owner's workbook
   photos the black outline and the crayon touching it made one "stroke"
   whose mean chroma passed 4, so the outlines, ladybug spots and leaf
   outlines were recoloured red / green / brown. Ink on paper is unchanged.
   Pixels the lift doesn't touch (w = 0) keep their exact value, and touched
   ones are rounded: the reference's `(... * 255).astype(uint8)` truncates the
   whole page after a Lab round trip, which made white paper 254.
"""
from __future__ import annotations
import numpy as np
import cv2 as cv

import flashdox_reference as R
import flashdox_reference_r2 as R2
import flashdox_reference_r2_10 as D

_PROTECT = None   # stroke protection of the L the last whitening got (Dart: passed on)


def _protected_l(L, s_raw, protect, depth):
    """New L for whitening amount s_raw with protection: unprotected pixels
    exactly as before; protected ones L + s(1 - protect)(100 - L); then the
    faint-stroke boost."""
    s = s_raw * (1.0 - protect)
    out = L + s * (100.0 - L)
    boosted = np.minimum(out, L - R2.FT_BOOST * np.clip(depth, 0, 25))
    return np.where(depth > 0, boosted, out).astype(np.float32), s


def whiten_r12(L, a, b):
    """flashdox_reference._whiten_paper + part A."""
    global _PROTECT
    _PROTECT = None
    chroma = np.sqrt(a * a + b * b)
    Ls, cs = L[::4, ::4], chroma[::4, ::4]
    paperish = (cs < 12) & (Ls > np.percentile(Ls, 40))
    if not paperish.any():
        return L, np.ones_like(L), 0.0
    pL = float(np.percentile(Ls[paperish], 15))
    mid = float(((Ls > 0.35 * pL) & (Ls < 0.80 * pL)).mean())
    strength = float(np.clip((0.10 - mid) / 0.03, 0.0, 1.0))
    if strength == 0.0:
        return L, np.ones_like(L), 0.0
    t0 = 0.70 * pL
    grid = np.linspace(0.0, 100.0, 1001, dtype=np.float32)
    x = np.clip((grid - t0) / max(1e-3, pL - t0), 0, 1)
    s_tab = (x * x * (3 - 2 * x)) * strength
    L_tab = grid + s_tab * (100.0 - grid)
    k_tab = 1.0 - 0.8 * s_tab
    idx = np.clip(L * 10.0 + 0.5, 0, 1000).astype(np.int16)
    protect, depth = R2.stroke_protection(L)                     # NEW (part A)
    _PROTECT = protect
    hit = (protect > 0) | (depth > 0)
    Lp, s = _protected_l(L, s_tab[idx], protect, depth)
    L2 = np.where(hit, Lp, L_tab[idx])
    k_raw = np.where(hit, 1.0 - 0.8 * s, k_tab[idx]).astype(np.float32)
    k = np.where(chroma < 20, k_raw, np.float32(1.0))
    return L2, k, strength


def whiten_r2_10(L, a, b):
    """flashdox_reference_r2_10._whiten_paper (R2-10 A) + part A."""
    global _PROTECT
    _PROTECT = None
    chroma = np.sqrt(a * a + b * b)
    Ls, cs = L[::4, ::4], chroma[::4, ::4]
    paperish = (cs < 12) & (Ls > np.percentile(Ls, 40))
    if not paperish.any():
        return L, np.ones_like(L), 0.0
    pL = float(np.percentile(Ls[paperish], 15))
    pa, pb = D.paper_tint(L, a, b)
    dc = np.sqrt((a - pa) ** 2 + (b - pb) ** 2)
    plain = dc[::4, ::4] < D.CP_CHROMA_LO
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
    xc = np.clip((dc - D.CP_CHROMA_LO) / (D.CP_CHROMA_HI - D.CP_CHROMA_LO), 0, 1)
    keep = xc * xc * (3 - 2 * xc)
    if D._LAST_COLOUR_AREAS is not None:
        h, w = L.shape
        area = cv.resize(D._LAST_COLOUR_AREAS.astype(np.float32) / 255, (w, h), interpolation=cv.INTER_LINEAR)
        area = cv.GaussianBlur(area, (0, 0), max(1.0, 0.004 * max(h, w)))
        keep = np.maximum(keep, area)
    s_raw = s_tab[idx] * (1 - keep)
    protect, depth = R2.stroke_protection(L)                     # NEW (part A)
    _PROTECT = protect
    hit = (protect > 0) | (depth > 0)
    Lp, s = _protected_l(L, s_raw, protect, depth)
    L2 = np.where(hit, Lp, L + s_raw * (100.0 - L))
    return L2, np.where(hit, 1.0 - 0.8 * s, 1.0 - 0.8 * s_raw), strength


def despeckle_protected(L, strength, chroma=None):
    """flashdox_reference._despeckle_L; the grain rule (1) skips protected
    strokes (part A). Rule 2 is unchanged."""
    if strength <= 0.0:
        return L
    h, w = L.shape
    ink = (L < 60.0).astype(np.uint8)
    r = max(2, int(0.004 * max(h, w)))
    near_ink = cv.dilate(ink, cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1))) > 0
    neutral = np.ones_like(L, bool) if chroma is None else (chroma < 12.0)
    grain = (L > 75.0) & (L < 100.0) & ~near_ink & neutral
    if _PROTECT is not None:
        grain &= _PROTECT < 0.5                                  # NEW (part A)
    L = L.copy()
    L[grain] = L[grain] + strength * (100.0 - L[grain])
    return _rule2(L, strength, chroma)


def _rule2(L, strength, chroma):
    """Rule 2 of the reference's _despeckle_L (darker isolated specks), as it is."""
    h, w = L.shape
    notwhite = (L < 92.0).astype(np.uint8)
    n, lbl, st, _ = cv.connectedComponentsWithStats(notwhite, connectivity=8)
    if n <= 1:
        return L
    amax = max(4, int(R.SPECK_MAX_AREA * h * w))
    small = st[:, cv.CC_STAT_AREA] <= amax
    small[0] = False
    mins = np.full(n, 100.0, np.float32)
    np.minimum.at(mins, lbl.ravel(), L.ravel().astype(np.float32))
    speck = small & (mins > R.SPECK_MIN_L)
    if not speck.any():
        return L
    rr = max(3, int(R.SPECK_NEAR * max(h, w)))
    near = cv.dilate(notwhite, cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * rr + 1, 2 * rr + 1)))
    nb, blbl = cv.connectedComponents(near, connectivity=8)
    blob_area = np.bincount(blbl.ravel(), weights=notwhite.ravel().astype(np.float32), minlength=nb)
    ys, xs = np.nonzero(notwhite)
    comp_blob = np.zeros(n, np.float32)
    comp_blob[lbl[ys, xs]] = blob_area[blbl[ys, xs]]
    speck &= comp_blob <= R.SPECK_ALONE * st[:, cv.CC_STAT_AREA]
    if not speck.any():
        return L
    neutral = np.ones_like(L, bool) if chroma is None else (chroma < 12.0)
    m = speck[lbl] & neutral
    L[m] = L[m] + strength * (100.0 - L[m])
    return L


_R_DESPECKLE = R._despeckle_L
_R_WHITEN = R._whiten_paper


def install_part_a():
    """Round-12 filters (filter_auto_color, Colour boost, Grayscale) with part A."""
    R._whiten_paper, R._despeckle_L = whiten_r12, despeckle_protected


def uninstall_part_a():
    R._whiten_paper, R._despeckle_L = _R_WHITEN, _R_DESPECKLE


INK_AREA_GROW = 0.005   # colour areas grown by this share of the page's long side


def ink_lift(bgr: np.ndarray, areas: np.ndarray | None = None) -> np.ndarray:
    """flashdox_reference_r2.ink_colour_lift; untouched pixels keep their value,
    touched ones are rounded, and [areas] (the R2-10 colour-area mask, any
    size) is left out (see the module notes)."""
    f = bgr.astype(np.float32) / 255.0
    lab = cv.cvtColor(f, cv.COLOR_BGR2Lab)
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    d = R2.ink_depth(L)
    stroke = (d > R2.INK_DEPTH).astype(np.uint8)
    if areas is not None:                                        # CHANGED
        h, w = L.shape
        m = cv.resize(areas, (w, h), interpolation=cv.INTER_NEAREST)
        r = max(1, int(INK_AREA_GROW * max(h, w)))
        m = cv.dilate(m, cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1)))
        stroke[m > 0] = 0
    n, lab_, st, _ = cv.connectedComponentsWithStats(stroke, connectivity=8)
    wsum = np.bincount(lab_.ravel(), weights=d.ravel(), minlength=n) + 1e-6
    ma = np.bincount(lab_.ravel(), weights=(a * d).ravel(), minlength=n) / wsum
    mb = np.bincount(lab_.ravel(), weights=(b * d).ravel(), minlength=n) / wsum
    mc = np.hypot(ma, mb)
    coloured = mc >= R2.INK_MIN_CHROMA
    coloured[0] = False
    tc = np.clip(np.maximum(mc * R2.INK_GAIN, R2.INK_TARGET_MIN), 0, R2.INK_TARGET_MAX)
    m = coloured[lab_]
    ua = np.where(m, (ma / np.maximum(mc, 1e-6))[lab_], 0)
    ub = np.where(m, (mb / np.maximum(mc, 1e-6))[lab_], 0)
    w = np.clip((d - 8) / 10, 0, 1) * m
    A = a * (1 - w) + ua * tc[lab_] * w
    B = b * (1 - w) + ub * tc[lab_] * w
    Lt = np.where(m, np.maximum(L, R2.INK_LIFT[0] * L + R2.INK_LIFT[1]), L)
    L2 = L * (1 - w) + Lt * w
    out = cv.cvtColor(np.dstack([L2, A, B]).astype(np.float32), cv.COLOR_Lab2BGR)
    out8 = (np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8)
    return np.where((w > 0)[..., None], out8, bgr)


def auto_paper(bgr: np.ndarray, chroma: float = 1.10) -> np.ndarray:
    """Auto / Colour boost on the paper (protected) path: R2-10 A + parts A and B."""
    R._paper_background, R._whiten_paper, R._despeckle_L = D._paper_background, whiten_r2_10, despeckle_protected
    try:
        out = R.filter_auto_color(bgr, chroma=chroma)
        areas = D._LAST_COLOUR_AREAS
    finally:
        R._paper_background, R._whiten_paper, R._despeckle_L = D._orig_bg, _R_WHITEN, _R_DESPECKLE
    return ink_lift(out, areas)
