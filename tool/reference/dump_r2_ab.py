"""Rewrites the parity outputs that go through the whitening, after R2-03
part A (faint text protection) was wired in (18 Dec 2026), from the existing
inputs, so nothing else in test/fixtures/reference changes:
  * <name>_auto, _boost, _gray, _bw, _border, _noisy_auto  (round-12 filters
    + part A; B&W print thresholds the Grayscale page)
  * synthetic_thumb_removed
Auto / Colour boost v2 (R2-10 A + parts A, B): run dump_r2_10.py.
Run: python3 tool/reference/dump_r2_ab.py
"""
import glob, os, sys
import cv2 as cv

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import flashdox_reference as ref  # noqa: E402
import flashdox_reference_r2_wiring as wiring  # noqa: E402

wiring.install_part_a()
out = os.path.join(here, '..', '..', 'test', 'fixtures', 'reference')
for p in sorted(glob.glob(os.path.join(out, '*_warp.png'))):
    name = os.path.basename(p)[:-len('_warp.png')]
    warped = cv.imread(p)
    cv.imwrite(os.path.join(out, f'{name}_auto.png'), ref.filter_auto_color(warped))
    cv.imwrite(os.path.join(out, f'{name}_boost.png'), ref.filter_color_boost(warped))
    cv.imwrite(os.path.join(out, f'{name}_gray.png'), ref.filter_grayscale(warped))
    cv.imwrite(os.path.join(out, f'{name}_bw.png'), ref.filter_bw_print(warped))
    cv.imwrite(os.path.join(out, f'{name}_border.png'), ref.clean_page_border(ref.filter_auto_color(warped)))
    noisy = cv.imread(os.path.join(out, f'{name}_noisy.png'))
    if noisy is not None:
        cv.imwrite(os.path.join(out, f'{name}_noisy_auto.png'), ref.filter_auto_color(noisy))
    print(name)
thumb = cv.imread(os.path.join(out, 'synthetic_thumb.png'))
mask = cv.imread(os.path.join(out, 'synthetic_thumb_mask.png'), cv.IMREAD_GRAYSCALE)
cv.imwrite(os.path.join(out, 'synthetic_thumb_removed.png'), ref.remove_fingers(ref.filter_auto_color(thumb), mask))
print('synthetic_thumb_removed')
