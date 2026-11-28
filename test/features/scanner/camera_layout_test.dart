import 'package:flash_dox/features/scanner/presentation/widgets/preview_geometry.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Round 11d, P0-25: the preview fills the screen (cover); the controls sit
/// on it, and the frames still line up with the photo.
void main() {
  const photo = PreviewGeometry.defaultPhotoAspect;
  const screens = [
    (Size(360, 780), EdgeInsets.only(top: 24, bottom: 48)), // nav buttons
    (Size(390, 844), EdgeInsets.only(top: 47, bottom: 34)), // iPhone 13
    (Size(412, 915), EdgeInsets.only(top: 24, bottom: 16)), // gesture nav
    (Size(800, 1280), EdgeInsets.only(top: 24, bottom: 48)), // tablet
  ];

  test('the box is the whole screen; the shutter row is at the bottom', () {
    for (final (screen, pad) in screens) {
      final l = CameraLayout.of(screen, pad, modes: true);
      expect(l.box, Offset.zero & screen);
      expect(l.controlsTop, screen.height - pad.bottom - CameraLayout.controlsHeight);
    }
  });

  test('cover: screen points map into the photo and back (the extra width is cut)', () {
    final l = CameraLayout.of(const Size(360, 780), const EdgeInsets.only(top: 24, bottom: 48), modes: true);
    for (final p in [const Offset(0.5, 0.5), const Offset(0.1, 0.9), const Offset(0.9, 0.2)]) {
      final m = PreviewGeometry.viewportToPhoto(p, photoAspect: photo, viewport: l.box.size);
      final back = PreviewGeometry.photoToViewport(m, photoAspect: photo, viewport: l.box.size);
      expect(back.dx, closeTo(p.dx, 1e-9));
      expect(back.dy, closeTo(p.dy, 1e-9));
    }
    // A tall screen shows the photo's full height and its middle width.
    final top = PreviewGeometry.viewportToPhoto(Offset.zero, photoAspect: photo, viewport: l.box.size);
    expect(top.dy, closeTo(0, 1e-9));
    expect(top.dx, greaterThan(0));
  });

  test('the card frame sits between the top bar and the mode strip', () {
    for (final (screen, pad) in screens) {
      final l = CameraLayout.of(screen, pad, modes: true);
      final r = PreviewGeometry.guideRect(1.585, viewport: l.box.size, area: l.guideArea);
      expect(r.top * l.box.height, greaterThanOrEqualTo(pad.top + CameraLayout.topBar - 1e-9), reason: '$screen');
      expect(r.bottom * l.box.height, lessThanOrEqualTo(l.controlsTop - CameraLayout.bottomOverlay(modes: true) + 1e-9), reason: '$screen');
    }
  });
}
