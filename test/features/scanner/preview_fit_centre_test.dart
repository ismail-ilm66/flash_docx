import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:camerawesome/pigeon.dart';
import 'package:camerawesome/src/widgets/preview/awesome_preview_fit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// v1.5 P1-3/4: the cover-fitted preview shows the MIDDLE of the stream
/// (what PreviewGeometry assumes, and what the photo crop keeps). The
/// unpatched camerawesome showed its left part: a page centred on screen
/// came out left of centre in the photo, with extra room on the right.
void main() {
  Future<Rect> centreOfStream(WidgetTester t, Size box) async {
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
                  Positioned(left: 535, top: 715, width: 10, height: 10, child: SizedBox(key: key)),
                ]),
              ),
            );
          }),
        ),
      ),
    ));
    return t.getRect(find.byKey(key));
  }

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
}
