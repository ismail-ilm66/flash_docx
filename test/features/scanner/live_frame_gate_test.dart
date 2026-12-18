import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/scanner/domain/live_frame_gate.dart';
import 'package:flutter_test/flutter_test.dart';

/// R2-13, Step 3: a badly read camera frame can never take a photo.
void main() {
  const page = Quad(tl: Pt(0.2, 0.15), tr: Pt(0.8, 0.15), br: Pt(0.8, 0.85), bl: Pt(0.2, 0.85));
  // The Redmi 10C's outline: a narrow, slanted strip at the right edge.
  const strip = Quad(tl: Pt(0.86, 0.05), tr: Pt(0.99, 0.02), br: Pt(0.97, 0.95), bl: Pt(0.84, 0.97));
  Quad shifted(Quad q, double d) => Quad(
    tl: Pt(q.tl.x + d, q.tl.y),
    tr: Pt(q.tr.x + d, q.tr.y),
    br: Pt(q.br.x + d, q.br.y),
    bl: Pt(q.bl.x + d, q.bl.y),
  );

  test('a page passes from the third steady frame on', () {
    final g = LiveFrameGate();
    expect(g.filter(page, 0), isNull);
    expect(g.filter(shifted(page, 0.01), 0.33), isNull);
    expect(g.filter(shifted(page, 0.02), 0.66), isNotNull);
    expect(g.filter(shifted(page, 0.02), 1.0), isNotNull);
  });

  test('a narrow strip or a small quad is never passed on', () {
    expect(LiveFrameGate.shapeProblem(strip), 'narrow');
    const small = Quad(tl: Pt(0.3, 0.3), tr: Pt(0.62, 0.3), br: Pt(0.62, 0.62), bl: Pt(0.3, 0.62));
    expect(LiveFrameGate.shapeProblem(small), 'small');
    expect(LiveFrameGate.shapeProblem(page), isNull);
    final g = LiveFrameGate();
    for (var i = 0; i < 6; i++) {
      expect(g.filter(strip, i / 3), isNull);
    }
  });

  test('a page that jumps between frames is not "found"', () {
    final g = LiveFrameGate();
    for (var i = 0; i < 9; i++) {
      expect(g.filter(shifted(page, i.isEven ? 0 : 0.08), i / 3), isNull);
    }
  });

  test('5 s of strips switch the live outline off for the session', () {
    final g = LiveFrameGate();
    var t = 0.0;
    while (t < 4.9) {
      g.filter(strip, t);
      t += 1 / 3;
    }
    expect(g.off, isFalse);
    g
      ..filter(strip, 5.0)
      ..filter(strip, 5.2);
    expect(g.off, isTrue);
    for (var i = 0; i < 4; i++) {
      expect(g.filter(page, 6 + i / 3), isNull, reason: 'off for the rest of the session');
    }
  });

  test('a real page in between resets the 5 s', () {
    final g = LiveFrameGate();
    for (var i = 0; i < 12; i++) {
      g.filter(strip, i / 3);
    }
    g.filter(page, 4.1);
    for (var i = 0; i < 6; i++) {
      g.filter(strip, 4.4 + i / 3);
    }
    expect(g.off, isFalse);
  });
}
