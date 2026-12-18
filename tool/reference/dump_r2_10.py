"""Dumps the R2-10 reference (flashdox_reference_r2_10.py, part D: Auto with
colour protection) for the Dart parity tests.

For each reference/<name>_warp.png (the shared inputs of dump_reference.py)
and two synthetic pages (a crayon drawing and a printed cover, no private
photos; their input is reference/<name>_page.png):
  * reference/<name>_auto_v2.png    auto_v2(warp)
  * reference/<name>_boost_v2.png   auto_v2(warp, chroma=1.35)
  * reference/<name>_v2.json        colour share and path (protected / gentle),
                                    find_fingers_v2 (part E) found anything
  * reference/synthetic_thumb_mask_v2.png   find_fingers_v2 on the synthetic thumb
  * reference/synthetic_band_page.png, synthetic_floor_page.png  skin-coloured
                                    print along an edge (no finger), with
                                    find_fingers / _v2 results in _v2.json

The app decides the path on its cleaned (denoised) page, so here the colour
share is measured on R._denoise(warp) too; everything else is the reference.
Since 18 Dec the paper path also has R2-03 / R2-04 (faint text, ink colour),
wired as the app does in flashdox_reference_r2_wiring.py, with two more
synthetic pages: synthetic_faint (grey 8 pt labels) and synthetic_ink (blue
ballpoint).
Part F (detection) imports flashdox_reference_r2.py; when it is missing, a
stub stands in so parts D and E still run.
Run: python3 tool/reference/dump_r2_10.py
"""
import glob, json, os, sys, types
import cv2 as cv
import numpy as np

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
if 'flashdox_reference_r2' not in sys.modules:
    try:
        import flashdox_reference_r2  # noqa: F401
    except ImportError:
        stub = types.ModuleType('flashdox_reference_r2')
        stub._touches = lambda *a, **k: 0.0
        sys.modules['flashdox_reference_r2'] = stub
import flashdox_reference as R  # noqa: E402
import flashdox_reference_r2_10 as D  # noqa: E402
import flashdox_reference_r2_wiring as W  # noqa: E402  (R2-03 / R2-04 parts A, B)

out = os.path.join(here, '..', '..', 'test', 'fixtures', 'reference')


def synthetic_crayon():
    """A workbook page: cream paper, black outlines, crayon fills (strokes
    with paper between them), a light one too, and a line of text."""
    rng = np.random.default_rng(7)
    h, w = 1400, 1000
    img = np.full((h, w, 3), (222, 236, 243), np.uint8)   # cream (BGR)
    shades = [((150, 120, 235), (500, 420), 170),         # pink apple
              ((60, 200, 240), (300, 900), 150),          # yellow
              ((80, 170, 90), (720, 950), 140),           # green leaf
              ((175, 200, 245), (520, 1180), 120)]        # pale peach (light crayon)
    for colour, (cx, cy), r in shades:
        mask = np.zeros((h, w), np.uint8)
        cv.circle(mask, (cx, cy), r, 255, -1)
        strokes = np.zeros((h, w), np.uint8)
        for _ in range(260):
            x0, y0 = rng.integers(cx - r, cx + r), rng.integers(cy - r, cy + r)
            ang = rng.uniform(-0.5, 0.5) + 0.8
            L = rng.integers(20, 80)
            cv.line(strokes, (int(x0), int(y0)), (int(x0 + L * np.cos(ang)), int(y0 + L * np.sin(ang))), 255, int(rng.integers(3, 7)))
        fill = (strokes > 0) & (mask > 0)
        img[fill] = colour
        cv.circle(img, (cx, cy), r, (25, 25, 25), 5)
    for i, word in enumerate(['Colour the apple red', 'and the leaf green.']):
        cv.putText(img, word, (90, 120 + 60 * i), cv.FONT_HERSHEY_SIMPLEX, 1.4, (30, 30, 30), 3, cv.LINE_AA)
    # A soft shadow from the top left.
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    light = 0.78 + 0.22 * np.clip((xx + yy) / (w + h) * 1.6, 0, 1)
    return np.clip(img * light[..., None], 0, 255).astype(np.uint8)


def synthetic_cover():
    """A printed cover: colour nearly everywhere, a title."""
    h, w = 1400, 1000
    img = np.zeros((h, w, 3), np.uint8)
    img[:] = (190, 120, 40)                                  # blue sky
    img[700:] = (60, 150, 70)                                # green field
    cv.rectangle(img, (0, 1150), (w, h), (60, 110, 170), -1) # brown floor
    cv.circle(img, (760, 260), 120, (60, 210, 250), -1)      # sun
    cv.rectangle(img, (80, 60), (920, 200), (245, 245, 245), -1)
    cv.putText(img, 'MY WORKBOOK', (120, 160), cv.FONT_HERSHEY_SIMPLEX, 2.6, (40, 40, 200), 7, cv.LINE_AA)
    # Black print: outlines and a line of text, as on a real cover.
    cv.circle(img, (760, 260), 120, (20, 20, 20), 6)
    cv.rectangle(img, (300, 820), (700, 1100), (20, 20, 20), 8)
    cv.putText(img, 'Class 2 - Book 1', (300, 1280), cv.FONT_HERSHEY_SIMPLEX, 1.8, (15, 15, 15), 5, cv.LINE_AA)
    return img


def synthetic_faint():
    """A photocopied form (R2-03): grey 8 pt labels, dark entries, grain."""
    rng = np.random.default_rng(3)
    h, w = 1400, 1000
    img = np.full((h, w, 3), 232, np.uint8)
    for i in range(16):
        y = 120 + 75 * i
        cv.putText(img, 'Name of applicant / Father name', (70, y), cv.FONT_HERSHEY_SIMPLEX, 0.55, (178, 178, 178), 1, cv.LINE_AA)
        cv.putText(img, 'Muhammad Ali 4512', (560, y), cv.FONT_HERSHEY_SIMPLEX, 0.9, (45, 45, 45), 2, cv.LINE_AA)
        cv.line(img, (60, y + 14), (940, y + 14), (200, 200, 200), 1)
    img = np.clip(img.astype(np.float32) + rng.normal(0, 5, (h, w, 1)), 0, 255)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    light = 0.84 + 0.16 * np.clip((xx + yy) / (w + h) * 1.4, 0, 1)
    return np.clip(img * light[..., None], 0, 255).astype(np.uint8)


def synthetic_ink():
    """Blue ballpoint handwriting on lined paper (R2-04), a red tick, black print."""
    rng = np.random.default_rng(5)
    h, w = 1400, 1000
    img = np.full((h, w, 3), (228, 234, 238), np.uint8)
    for i in range(18):
        cv.line(img, (40, 140 + 66 * i), (960, 140 + 66 * i), (215, 205, 190), 1)
    cv.putText(img, 'Homework - Unit 4', (70, 95), cv.FONT_HERSHEY_SIMPLEX, 1.3, (30, 30, 30), 3, cv.LINE_AA)
    for i in range(14):
        y, x = 195 + 66 * i, 80
        while x < 880:
            n = int(rng.integers(3, 8))
            pts = np.array([[x + 9 * k, y - int(rng.integers(5, 26))] if k % 2 else [x + 9 * k, y] for k in range(n)], np.int32)
            cv.polylines(img, [pts], False, (120, 55, 40), 2, cv.LINE_AA)
            x += 9 * n + int(rng.integers(14, 30))
    cv.line(img, (850, 1250), (880, 1290), (40, 40, 200), 4, cv.LINE_AA)
    cv.line(img, (880, 1290), (940, 1200), (40, 40, 200), 4, cv.LINE_AA)
    img = cv.GaussianBlur(img, (0, 0), 0.8)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    light = 0.8 + 0.2 * np.clip((xx + yy) / (w + h) * 1.5, 0, 1)
    return np.clip(img * light[..., None], 0, 255).astype(np.uint8)


inputs = {os.path.basename(p)[:-len('_warp.png')]: cv.imread(p) for p in sorted(glob.glob(os.path.join(out, '*_warp.png')))}
inputs['synthetic_crayon'] = synthetic_crayon()
inputs['synthetic_cover'] = synthetic_cover()
inputs['synthetic_faint'] = synthetic_faint()
inputs['synthetic_ink'] = synthetic_ink()
for name, img in inputs.items():
    if name.startswith('synthetic_'):
        cv.imwrite(os.path.join(out, f'{name}_page.png'), img)  # not *_warp: no round-12 outputs
    share = D.colour_share(R._denoise(img))
    path = 'gentle' if share >= D.CP_GENTLE else 'protected'

    def v2(chroma):
        if path == 'gentle':
            return D.gentle_colour(img)
        return W.auto_paper(img, chroma)

    cv.imwrite(os.path.join(out, f'{name}_auto_v2.png'), v2(1.10))
    cv.imwrite(os.path.join(out, f'{name}_boost_v2.png'), v2(1.35))
    json.dump({'colour_share': round(share, 4), 'path': path, 'fingers_v2': D.find_fingers_v2(img) is not None},
              open(os.path.join(out, f'{name}_v2.json'), 'w'), indent=1)
    print(f'{name}: colour areas {share:.1%} -> {path}')

# Part E: the synthetic thumb is still found; skin-coloured print is not.
thumb = cv.imread(os.path.join(out, 'synthetic_thumb.png'))
mask = D.find_fingers_v2(thumb)
assert mask is not None, 'find_fingers_v2 misses the synthetic thumb'
cv.imwrite(os.path.join(out, 'synthetic_thumb_mask_v2.png'), mask)
H, W = 1400, 1000
letter = np.full((H, W, 3), (236, 241, 244), np.uint8)   # clean paper with text lines
for i in range(14):
    cv.putText(letter, 'The quick brown fox jumps over', (80, 260 + 70 * i), cv.FONT_HERSHEY_SIMPLEX, 1.2, (40, 40, 40), 2, cv.LINE_AA)
band = letter.copy()
cv.rectangle(band, (int(W * 0.3), 0), (int(W * 0.75), int(H * 0.05)), (150, 165, 230), -1)  # a pink band: long, shallow
floor = letter.copy()
cv.rectangle(floor, (0, int(H * 0.65)), (int(W * 0.45), H), (95, 130, 185), -1)             # a brown floor: 16 % of the page
for name, img in [('synthetic_band', band), ('synthetic_floor', floor)]:
    img = cv.GaussianBlur(img, (0, 0), 1.0)
    cv.imwrite(os.path.join(out, f'{name}_page.png'), img)
    res = {'fingers': R.find_fingers(img) is not None, 'fingers_v2': D.find_fingers_v2(img) is not None}
    json.dump(res, open(os.path.join(out, f'{name}_v2.json'), 'w'), indent=1)
    print(name, res)
