import 'package:flash_dox/features/scanner/presentation/widgets/preview_geometry.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Round 11e, P0-28: what you see is exactly what you get. The preview is
/// the whole 4:3 photo (3:4 portrait, never cut), the controls under it.
void main() {
  const photo = PreviewGeometry.defaultPhotoAspect;
  const screens = [
    (Size(360, 780), EdgeInsets.only(top: 24, bottom: 48)), // nav buttons
    (Size(360, 740), EdgeInsets.only(top: 24, bottom: 48)), // shorter
    (Size(390, 844), EdgeInsets.only(top: 47, bottom: 34)), // iPhone 13
    (Size(412, 915), EdgeInsets.only(top: 24, bottom: 16)), // gesture nav
    (Size(800, 1280), EdgeInsets.only(top: 24, bottom: 48)), // tablet
  ];

  test('the preview is 3:4, full width, right under the status bar; the shutter row below it', () {
    for (final (screen, pad) in screens) {
      final l = CameraLayout.of(screen, pad, modes: true);
      expect(l.box.width / l.box.height, closeTo(photo, 1e-9), reason: '$screen');
      expect(l.box.top, pad.top);
      expect(l.box.width, screen.width, reason: '$screen: full width');
      expect(l.controlsTop, greaterThanOrEqualTo(l.box.bottom - 1e-9), reason: '$screen: the shutter row is on black');
      expect(l.controlsTop, screen.height - pad.bottom - CameraLayout.controlsHeight);
    }
  });

  test('chip and mode strip under the preview when they fit, else on its bottom', () {
    for (final (screen, pad) in screens) {
      final l = CameraLayout.of(screen, pad, modes: true);
      final room = l.controlsTop - l.box.bottom;
      expect(l.controlsOnPreview, room < CameraLayout.bottomOverlay(modes: true) + CameraLayout.chipGap, reason: '$screen');
    }
    expect(CameraLayout.of(const Size(412, 915), const EdgeInsets.only(top: 24, bottom: 16), modes: true).controlsOnPreview, isFalse);
  });

  test('a point in the preview is the same point in the photo (nothing cut)', () {
    final l = CameraLayout.of(const Size(360, 780), const EdgeInsets.only(top: 24, bottom: 48), modes: true);
    for (final p in [Offset.zero, const Offset(1, 1), const Offset(0.3, 0.8)]) {
      final m = PreviewGeometry.viewportToPhoto(p, photoAspect: photo, viewport: l.box.size);
      expect(m.dx, closeTo(p.dx, 1e-9));
      expect(m.dy, closeTo(p.dy, 1e-9));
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

  test('the card frame sits between the top bar and the controls, inside the preview', () {
    for (final (screen, pad) in screens) {
      final l = CameraLayout.of(screen, pad, modes: true);
      final r = PreviewGeometry.guideRect(1.585, viewport: l.box.size, area: l.guideArea);
      expect(r.top * l.box.height, greaterThanOrEqualTo(CameraLayout.topBar - 1e-9), reason: '$screen');
      expect(r.bottom, lessThanOrEqualTo(1 + 1e-9), reason: '$screen');
      if (l.controlsOnPreview) {
        expect((1 - r.bottom) * l.box.height, greaterThanOrEqualTo(CameraLayout.bottomOverlay(modes: true) - 1e-9), reason: '$screen');
      }
    }
  });
}
