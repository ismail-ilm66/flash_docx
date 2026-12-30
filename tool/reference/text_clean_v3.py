"""Prototype: text-aware page clean (paper -> white, ink toned per stroke, no thickening)."""
import cv2, numpy as np, sys, glob, os

def background(f):
    h, w = f.shape[:2]
    small = cv2.resize(f, (round(w*0.25), round(h*0.25)), interpolation=cv2.INTER_AREA)
    k = max(3, int(min(small.shape[:2])*0.02) | 1)
    kern = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k))
    dil = cv2.dilate(small, kern)
    blur = cv2.GaussianBlur(dil, (0, 0), k*1.5)
    return np.maximum(cv2.resize(blur, (w, h), interpolation=cv2.INTER_LINEAR), 1)

P = dict(curve=2.4, sharpen=0.7, sharp_sigma=1.0, full_dark=0.26, min_dark=0.72, colour=1.0, flat_colour=1.0, chroma_t=14, deconv=8, mid_shift=0.20, luma=True, weak_floor=0.06, strong_gap=0.04, amin=5e-6, ink_colour='ratio', keep_light=0.5)
MAGIC = dict(curve=3.0, sharpen=0.9, full_dark=0.22, min_dark=0.80, colour=0.5, flat_colour=0.6, keep_light=0.4)

MAX_GRAIN = 0.040   # measured at <= 1000 px: paper pages <= 0.038; card on granite / product box >= 0.042
GATE_EDGE = 1000
GATE_MIN_EDGE = 900  # smaller (thumbnails): grain can't tell paper from photos; paper share only
MIN_PAPER = 0.70

def is_plain_paper(bgr):
    """The app cleans only pages that look like paper; others keep the old filter."""
    long = max(bgr.shape[:2])
    s = GATE_EDGE / long if long > GATE_EDGE else 1.0
    small = cv2.resize(bgr, (round(bgr.shape[1]*s), round(bgr.shape[0]*s)), interpolation=cv2.INTER_AREA) if s < 1 else bgr
    f = small.astype(np.float32)
    g = (f / background(f)).mean(axis=2)
    sub = g[::4, ::4]
    paper = sub[sub > 0.85]
    share = paper.size / sub.size
    if share < MIN_PAPER:
        return False
    if max(small.shape[:2]) < GATE_MIN_EDGE or paper.size <= 1000:
        return True
    med = np.median(paper)
    return 1.4826*np.median(np.abs(paper-med)) <= MAX_GRAIN

def clean(bgr, debug=None, **kw):
    p = {**P, **kw}
    f = bgr.astype(np.float32)
    h, w = f.shape[:2]
    r = f / background(f)                       # paper ~1
    g = (0.114*r[..., 0] + 0.587*r[..., 1] + 0.299*r[..., 2]) if p['luma'] else r.mean(axis=2)
    sub = g[::4, ::4]
    paper = sub[sub > 0.85]
    med = float(np.median(paper)) if paper.size > 1000 else 1.0
    sigma = float(1.4826*np.median(np.abs(paper-med))) if paper.size > 1000 else 0.02
    # 1) ink mask by hysteresis: weak pixels count only when joined to a strong one
    weak_t = med - max(p['weak_floor'], 4.5*sigma)
    inner = sub[int(sub.shape[0]*.06):int(sub.shape[0]*.94), int(sub.shape[1]*.06):int(sub.shape[1]*.94)]
    inks = inner[inner < weak_t]
    ink = float(np.median(inks)) if inks.size > 300 else med-0.35
    strong_t = min(weak_t - p['strong_gap'], (ink + med)/2)
    weak = (g < weak_t).astype(np.uint8)
    n, lab, st, _ = cv2.connectedComponentsWithStats(weak, connectivity=8)
    has = np.zeros(n, bool); has[np.unique(lab[g < strong_t])] = True; has[0] = False
    amin = max(3, int(h*w*p.get('amin', 2.5e-6)))
    keep = has & (st[:, 4] >= amin)
    inkm = keep[lab].astype(np.uint8)
    # 2) colour areas (highlighter, stamps, coloured print) not already ink
    lab_r = cv2.cvtColor(np.clip(r/med, 0, 1).astype(np.float32), cv2.COLOR_BGR2Lab)
    chroma = np.hypot(lab_r[..., 1], lab_r[..., 2])
    colm = cv2.morphologyEx((chroma > p['chroma_t']).astype(np.uint8), cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    # 3) each stroke's own core darkness (min filter near it), so faint print
    #    gets dark too and its half-way edge stays where it is (no thickening)
    k = max(7, int(round(w/110)) | 1)
    gi = np.where(cv2.dilate(inkm, np.ones((3, 3), np.uint8)) > 0, g, med)
    lc = cv2.erode(gi, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k)))
    lc = cv2.blur(lc, (k, k))
    lc = np.minimum(lc, med - 0.10)
    # Edge blur of the text (far / soft photos): the steepest edges' slope
    # over their stroke's contrast is 1/(sigma*sqrt(2*pi)) for a blurred step.
    gx = cv2.Sobel(g, cv2.CV_32F, 1, 0, ksize=3) / 8
    gy = cv2.Sobel(g, cv2.CV_32F, 0, 1, ksize=3) / 8
    grad = np.hypot(gx, gy)
    rim = cv2.dilate(inkm, np.ones((3, 3), np.uint8)) > 0
    contrast = np.maximum(med - lc, 1e-3)
    sel = rim & (contrast > 0.15)
    blur = 1.0
    if sel.sum() > 500:
        slope = np.percentile(grad[sel] / contrast[sel], 95)
        blur = float(np.clip(1 / (np.sqrt(2 * np.pi) * max(slope, 1e-3)), 0.6, 5.0))
    if p.get('adaptive', True):
        extra = max(0.0, blur - 1.2)
        sharp_sigma = max(p['sharp_sigma'], blur) if blur > 1.2 else p['sharp_sigma']
        sharpen = min(2.0, p['sharpen'] + 0.6 * extra)
        c_adapt = min(8.0, p['curve'] * max(1.0, blur / 1.2) ** p.get('curve_pow', 1.0))
    else:
        sharp_sigma, sharpen, c_adapt = p['sharp_sigma'], p['sharpen'], p['curve']
    if p.get('deconv', 0) and blur > 1.3:
        # Richardson-Lucy with a Gaussian of the measured blur (ink as the
        # signal: 1 - g), a few rounds; then a light unsharp.
        sig = 1.0 - np.clip(g / med, 0, 1) + 1e-3
        u = sig.copy()
        for _ in range(p['deconv']):
            est = cv2.GaussianBlur(u, (0, 0), blur * 0.9) + 1e-4
            u = u * cv2.GaussianBlur(sig / est, (0, 0), blur * 0.9)
            u = np.clip(u, 0, 1.5)
        g_d = med * (1.0 - np.clip(u, 0, 1))
        gb = cv2.GaussianBlur(g_d, (0, 0), 1.0)
        gs = g_d + p['sharpen'] * (g_d - gb)
    else:
        gb = cv2.GaussianBlur(g, (0, 0), sharp_sigma)
        gs = g + sharpen*(g - gb)               # unsharp, used inside ink only
    t = np.clip((gs - lc)/(med - lc), 0, 1)
    c = c_adapt
    mid = 0.5 - p.get('mid_shift', 0.0) * max(0.0, blur - 1.2)
    mid = max(0.3, mid)
    t = 0.5 + 0.5*np.tanh(c*(t-mid))/np.tanh(c*0.5)   # symmetric: the 50 % edge does not move
    d = 1 - lc/med                               # stroke contrast on the page
    dark = np.clip(d/p['full_dark'], p['min_dark'], 1.0)
    y_ink = 1 - dark*(1 - t)                     # 0..1 output brightness of ink
    if p['ink_colour'] == 'ratio':
        # coloured ink keeps its colour: the channels are scaled together
        # (no channel pushed to 0 or 1) and much of its own lightness stays
        rn = np.clip(r/med, 0, 1)
        yin = np.clip(g/med, 0.02, 1)
        sat = rn.max(axis=2) - rn.min(axis=2)
        keep = np.clip((sat - 0.08)/0.15, 0, 1) * p['keep_light']
        y_t = y_ink + keep*np.maximum(yin - y_ink, 0)
        col = np.clip(rn*(y_t/yin)[..., None], 0, 1)
        grey = y_t[..., None]
        ink_rgb = grey + p['colour']*(col - grey)
    else:
        # hue kept: each channel darkened in proportion to its own darkness
        dn = np.clip(1 - r/med, 0, 1)
        dg = np.maximum(1 - g/med, 0.05)[..., None]
        ink_rgb = 1 - (1 - y_ink)[..., None]*np.clip(dn/dg, 0, 3)
        grey = y_ink[..., None]
        ink_rgb = grey + p['colour']*(ink_rgb - grey)
    flat = np.clip(r/med, 0, 1)                  # colour areas: just flattened
    fg = flat.mean(axis=2, keepdims=True)
    flat = fg + p['flat_colour']*(flat - fg)
    m_ink = cv2.GaussianBlur(cv2.dilate(inkm, np.ones((3, 3), np.uint8)).astype(np.float32), (0, 0), 0.8)[..., None]
    m_col = cv2.GaussianBlur((colm & (1-inkm)).astype(np.float32), (0, 0), 1.0)[..., None]
    out = m_ink*ink_rgb + (1-m_ink)*(m_col*flat + (1-m_col)*1.0)
    if debug is not None:
        debug.update(dict(blur=round(blur, 2), curve=round(c_adapt, 2), sharpen=round(sharpen, 2), sigma=round(sigma, 4), med=round(med, 3), ink=round(ink, 3), comps=int(keep.sum())))
    return np.clip(out*255 + 0.5, 0, 255).astype(np.uint8)

if __name__ == '__main__':
    src, out = sys.argv[1], sys.argv[2]
    for f in sorted(glob.glob(src+'/*_base.jpg')):
        im = cv2.imread(f); d = {}
        cv2.imwrite(f'{out}/{os.path.basename(f)[:-9]}_v3.png', clean(im, debug=d))
        cv2.imwrite(f'{out}/{os.path.basename(f)[:-9]}_v3m.png', clean(im, **MAGIC))
