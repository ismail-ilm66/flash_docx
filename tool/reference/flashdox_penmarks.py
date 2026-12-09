"""
Flash Dox — reference: Remove pen marks (Update 2 · v1.2 + v1.3, round R1)

Standalone module. It does NOT replace flashdox_reference.py; add it next to it.

Where it runs in the page chain:
    ... warp -> fingers -> denoise -> base  ->  [remove_pen_marks]  ->  filter_full
    * only when the page's "Remove pen marks" switch is ON (default OFF)
    * the switch is part of the page result key
    * input = the colour "base" image (BGR, uint8), already flat and white-balanced

What it removes:  blue and red ball-pen / gel-pen strokes.
What it keeps:    black/grey printed text, pencil, thick coloured areas
                  (photos, logos, colour blocks, highlighter), because they are
                  too wide to be pen strokes.
Known limit:      thin blue/red PRINTED text and blue stamps look like pen and
                  will also be removed. That is why the switch is opt-in and the
                  user checks with "Hold to compare".

Usage (desktop check):
    python flashdox_penmarks.py in_dir out_dir
"""
from __future__ import annotations
import sys, os, glob
import numpy as np
import cv2 as cv

# ---- tuning (fractions are of the page's long side unless noted) ----
SAT_MIN        = 70      # HSV saturation (0-255): pen ink is clearly coloured
VAL_MAX        = 235     # ignore near-white pixels (paper tint)
CHROMA_MIN     = 18      # Lab chroma sqrt(a^2+b^2) (a,b centred on 0)
BLUE_H         = (95, 135)          # OpenCV hue 0-180
RED_H          = ((0, 10), (165, 180))
GROW_FRAC      = 0.0025  # grow mask over the soft ink edges; safe because black print survives the drop-out
STROKE_MAX     = 0.0045  # max pen stroke width; wider components are kept
MIN_AREA_FRAC  = 0.000004  # drop specks smaller than this (fraction of page area)
BG_SMALL       = 600     # long side used to estimate the paper background
FEATHER_SIGMA  = 0.8     # px, soft edge of the fill
DROP_LO        = 0.28    # brightest-channel / paper ratio at or below = black print
DROP_HI        = 0.42    # at or above = paper (the ink is dropped)


def _pen_mask(bgr: np.ndarray) -> np.ndarray:
    hsv = cv.cvtColor(bgr, cv.COLOR_BGR2HSV)
    h, s, v = cv.split(hsv)
    lab = cv.cvtColor(bgr, cv.COLOR_BGR2LAB).astype(np.int16)
    a = lab[..., 1] - 128
    b = lab[..., 2] - 128
    chroma = np.sqrt(a.astype(np.float32) ** 2 + b.astype(np.float32) ** 2)

    coloured = (s >= SAT_MIN) & (v <= VAL_MAX) & (chroma >= CHROMA_MIN)
    blue = (h >= BLUE_H[0]) & (h <= BLUE_H[1])
    red = ((h >= RED_H[0][0]) & (h <= RED_H[0][1])) | ((h >= RED_H[1][0]) & (h <= RED_H[1][1]))
    return ((coloured & (blue | red)).astype(np.uint8)) * 255


def _keep_thin_components(mask: np.ndarray, long_side: int) -> np.ndarray:
    """Keep only components that look like pen strokes (thin). Wide ones stay on the page."""
    n, lab, stats, _ = cv.connectedComponentsWithStats(mask, connectivity=8)
    if n <= 1:
        return mask
    dist = cv.distanceTransform(mask, cv.DIST_L2, 3)
    max_w = max(2.0, STROKE_MAX * long_side)
    min_area = max(4, int(MIN_AREA_FRAC * mask.size))
    out = np.zeros_like(mask)
    for i in range(1, n):
        area = stats[i, cv.CC_STAT_AREA]
        if area < min_area:
            continue
        x, y, w, h = stats[i, :4]
        comp = lab[y:y + h, x:x + w] == i
        d = dist[y:y + h, x:x + w][comp]
        # typical stroke width = 2 * 90th percentile of distance-to-edge
        width = 2.0 * float(np.percentile(d, 90))
        if width <= max_w:
            out[y:y + h, x:x + w][comp] = 255
    return out


def _paper_background(bgr: np.ndarray, mask: np.ndarray) -> np.ndarray:
    """Paper colour under the strokes, estimated on a small copy (fast)."""
    H, W = bgr.shape[:2]
    sc = BG_SMALL / max(H, W)
    small = cv.resize(bgr, (max(1, int(W * sc)), max(1, int(H * sc))), interpolation=cv.INTER_AREA)
    k = max(3, int(round(max(small.shape[:2]) * 0.012)) | 1)
    # closing removes dark text and ink, median smooths it
    closed = cv.morphologyEx(small, cv.MORPH_CLOSE, cv.getStructuringElement(cv.MORPH_ELLIPSE, (k, k)))
    bg = cv.medianBlur(closed, k if k <= 255 else 255)
    return cv.resize(bg, (W, H), interpolation=cv.INTER_LINEAR)


def remove_pen_marks(bgr: np.ndarray, debug: bool = False):
    """Returns the cleaned BGR page (same size). With debug=True also returns the mask."""
    H, W = bgr.shape[:2]
    long_side = max(H, W)

    mask = _pen_mask(bgr)
    mask = cv.morphologyEx(mask, cv.MORPH_CLOSE, np.ones((3, 3), np.uint8))  # join broken strokes
    mask = _keep_thin_components(mask, long_side)
    if not mask.any():
        return (bgr.copy(), mask) if debug else bgr.copy()

    g = max(1, int(round(GROW_FRAC * long_side)))
    mask = cv.dilate(mask, cv.getStructuringElement(cv.MORPH_ELLIPSE, (2 * g + 1, 2 * g + 1)))

    bg = _paper_background(bgr, mask).astype(np.float32)
    src = bgr.astype(np.float32)

    # "Colour drop-out": under coloured ink the brightest channel still shows the
    # paper (blue ink is bright in B, red ink is bright in R), while black print
    # is dark in every channel. So black text crossed by a pen line survives.
    vmax = src.max(axis=2)
    bgmax = np.maximum(bg.max(axis=2), 1.0)
    ratio = np.clip(vmax / bgmax, 0.0, 1.0)
    t = np.clip((ratio - DROP_LO) / (DROP_HI - DROP_LO), 0.0, 1.0)
    keep = t * t * (3 - 2 * t)                       # smoothstep: 0 = black print, 1 = paper
    fill = bg * keep[..., None]

    alpha = cv.GaussianBlur(mask.astype(np.float32) / 255.0, (0, 0), FEATHER_SIGMA)[..., None]
    out = src * (1 - alpha) + fill * alpha
    out = np.clip(out, 0, 255).astype(np.uint8)
    return (out, mask) if debug else out


def _side_by_side(a, b):
    h = 900
    fa = cv.resize(a, (int(a.shape[1] * h / a.shape[0]), h))
    fb = cv.resize(b, (int(b.shape[1] * h / b.shape[0]), h))
    return np.hstack([fa, np.full((h, 12, 3), 60, np.uint8), fb])


def run(in_dir: str, out_dir: str):
    os.makedirs(out_dir, exist_ok=True)
    for p in sorted(glob.glob(os.path.join(in_dir, "*"))):
        img = cv.imread(p)
        if img is None:
            continue
        t = cv.getTickCount()
        out, mask = remove_pen_marks(img, debug=True)
        ms = (cv.getTickCount() - t) / cv.getTickFrequency() * 1000
        name = os.path.splitext(os.path.basename(p))[0]
        cv.imwrite(os.path.join(out_dir, f"{name}_clean.jpg"), out, [cv.IMWRITE_JPEG_QUALITY, 92])
        cv.imwrite(os.path.join(out_dir, f"{name}_compare.jpg"), _side_by_side(img, out))
        cv.imwrite(os.path.join(out_dir, f"{name}_mask.png"), mask)
        print(f"{name}: {img.shape[1]}x{img.shape[0]}  pen_px={int((mask > 0).sum())}  {ms:.0f} ms")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)
    run(sys.argv[1], sys.argv[2])
