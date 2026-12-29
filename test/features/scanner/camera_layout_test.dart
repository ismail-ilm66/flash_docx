import 'package:flash_dox/features/scanner/presentation/widgets/preview_geometry.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// v1.4 B23-6 (like CamScanner): no status bar, the preview fills the
/// screen down to the mode strip (cover fit: a centred crop of the 4:3
/// stream), one compact block under it: the mode strip and the shutter row.
void main() {
  const photo = PreviewGeometry.defaultPhotoAspect;
  const screens = [
    (Size(360, 780), EdgeInsets.only(bottom: 48)), // nav buttons
    (Size(360, 740), EdgeInsets.only(bottom: 48)), // shorter
    (Size(390, 844), EdgeInsets.only(top: 47, bottom: 34)), // iPhone 13 (notch)
    (Size(412, 915), EdgeInsets.only(bottom: 16)), // gesture nav
    (Size(800, 1280), EdgeInsets.only(bottom: 48)), // tablet
  ];

  test('the preview fills the screen from the top to the mode strip; the bottom block is about 150 dp', () {
    for (final (screen, pad) in screens) {
      final l = CameraLayout.of(screen, pad, modes: true);
      expect(l.box.top, 0, reason: '$screen: from the top (status bar hidden)');
      expect(l.box.width, screen.width, reason: '$screen: full width');
      expect(l.controlsTop, screen.height - pad.bottom - CameraLayout.controlsHeight);
      final block = screen.height - pad.bottom - l.box.bottom;
      expect(block, inInclusiveRange(140, 160), reason: '$screen: compact block $block');
      expect(l.box.height / (screen.height - pad.bottom), greaterThan(0.75), reason: '$screen: most of the screen');
    }
  });

  test('without the mode strip the preview reaches the shutter row', () {
    final l = CameraLayout.of(const Size(412, 915), const EdgeInsets.only(bottom: 16), modes: false);
    expect(l.box.bottom, l.controlsTop);
  });

  test('cover fit: the visible preview is a centred crop of the photo, and maps back exactly', () {
    final l = CameraLayout.of(const Size(412, 915), const EdgeInsets.only(bottom: 16), modes: true);
    final v = l.box.size;
    // A tall box: the photo's full height shows, its sides are cut.
    final tl = PreviewGeometry.viewportToPhoto(Offset.zero, photoAspect: photo, viewport: v);
    final br = PreviewGeometry.viewportToPhoto(const Offset(1, 1), photoAspect: photo, viewport: v);
    expect(tl.dy, closeTo(0, 1e-9));
    expect(br.dy, closeTo(1, 1e-9));
    expect(tl.dx, greaterThan(0));
    expect(tl.dx + br.dx, closeTo(1, 1e-9), reason: 'centred');
    final shown = (v.width / v.height) / photo;
    expect(br.dx - tl.dx, closeTo(shown, 1e-9));
    // A page that fills the visible preview fills that crop of the photo,
    // and the outline painted from photo points lands where it was seen.
    for (final p in [const Offset(0.02, 0.03), const Offset(0.98, 0.97), const Offset(0.3, 0.8)]) {
      final m = PreviewGeometry.viewportToPhoto(p, photoAspect: photo, viewport: v);
      final back = PreviewGeometry.photoToViewport(m, photoAspect: photo, viewport: v);
      expect(back.dx, closeTo(p.dx, 1e-9));
      expect(back.dy, closeTo(p.dy, 1e-9));
    }
  });

  test('analysis frames: 4:3 maps 1:1; another shape is the centred part of the photo', () {
    expect(PreviewGeometry.frameToPhoto(const Offset(0.2, 0.7), frameAspect: 3 / 4, photoAspect: photo), const Offset(0.2, 0.7));
    // A 16:9 frame (portrait 9:16): the photo's full height, its middle 75 % of the width.
    final o = PreviewGeometry.frameToPhoto(const Offset(0, 0.5), frameAspect: 9 / 16, photoAspect: photo);
    expect(o.dx, closeTo(0.125, 1e-9));
    expect(o.dy, closeTo(0.5, 1e-9));
    final r = PreviewGeometry.frameToPhoto(const Offset(1, 1), frameAspect: 9 / 16, photoAspect: photo);
    expect(r.dx, closeTo(0.875, 1e-9));
  });

  test('the card frame sits under the top bar and above the hint pill, inside the visible preview', () {
    for (final (screen, pad) in screens) {
      final l = CameraLayout.of(screen, pad, modes: true);
      final r = PreviewGeometry.guideRect(1.585, viewport: l.box.size, area: l.guideArea);
      expect(r.top * l.box.height, greaterThanOrEqualTo(pad.top + CameraLayout.topBar - 1e-9), reason: '$screen');
      expect((1 - r.bottom) * l.box.height, greaterThanOrEqualTo(CameraLayout.hintChip - 1e-9), reason: '$screen');
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(1));
    }
  });
}
