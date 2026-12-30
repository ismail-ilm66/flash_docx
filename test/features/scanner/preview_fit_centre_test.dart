import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:camerawesome/pigeon.dart';
import 'package:camerawesome/src/widgets/preview/awesome_preview_fit.dart';
import 'package:flash_dox/features/scanner/presentation/widgets/preview_geometry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// v1.5 P1-3/4: the cover-fitted preview shows the MIDDLE of the stream
/// (what PreviewGeometry assumes, and what the photo crop keeps). The
/// unpatched camerawesome showed its left part: a page centred on screen
/// came out left of centre in the photo, with extra room on the right.
void main() {
  /// Where a point of the stream ([at], fractions) lands in the box.
  Future<Rect> pointOfStream(WidgetTester t, Size box, Offset at) async {
    t.view.physicalSize = const Size(1200, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(
          size: box,
          child: LayoutBuilder(builder: (c, cons) {
            final size = PreviewSize(width: 1080, height: 1440);
            final calc = PreviewSizeCalculator(previewFit: CameraPreviewFit.cover, previewSize: size, constraints: cons)
              ..compute();
            return ClipRect(
              child: PreviewFitWidget(
                alignment: Alignment.center,
                constraints: cons,
                previewFit: CameraPreviewFit.cover,
                previewSize: size,
                scale: calc.zoom,
                maxSize: calc.maxSize,
                child: Stack(children: [
                  Positioned(left: at.dx * 1080 - 5, top: at.dy * 1440 - 5, width: 10, height: 10, child: SizedBox(key: key)),
                ]),
              ),
            );
          }),
        ),
      ),
    ));
    return t.getRect(find.byKey(key));
  }

  Future<Rect> centreOfStream(WidgetTester t, Size box) => pointOfStream(t, box, const Offset(0.5, 0.5));

  testWidgets('a tall box (phone camera) shows the middle of the stream', (t) async {
    const box = Size(384, 678);
    final r = await centreOfStream(t, box);
    expect(r.center.dx, closeTo(box.width / 2, 0.5));
    expect(r.center.dy, closeTo(box.height / 2, 0.5));
  });

  testWidgets('a wide box shows the middle of the stream', (t) async {
    const box = Size(600, 500);
    final r = await centreOfStream(t, box);
    expect(r.center.dx, closeTo(box.width / 2, 0.5));
    expect(r.center.dy, closeTo(box.height / 2, 0.5));
  });

  testWidgets('every point of the stream is where the app draws it (outline, focus ring)', (tester) async {
    for (final box in const [Size(384, 678), Size(411, 732), Size(600, 500)]) {
      for (final at in const [Offset(0.2, 0.15), Offset(0.85, 0.3), Offset(0.4, 0.9), Offset(0.62, 0.55)]) {
        final r = await pointOfStream(tester, box, at);
        final drawn = PreviewGeometry.photoToViewport(at, photoAspect: 0.75, viewport: box);
        // Off-screen points can't be seen; on-screen ones must match.
        if (drawn.dx < 0 || drawn.dx > 1 || drawn.dy < 0 || drawn.dy > 1) continue;
        expect(r.center.dx, closeTo(drawn.dx * box.width, 0.5), reason: '$box $at x');
        expect(r.center.dy, closeTo(drawn.dy * box.height, 0.5), reason: '$box $at y');
      }
    }
  });
}
