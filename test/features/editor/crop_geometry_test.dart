import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/crop_geometry.dart';
import 'package:flash_dox/features/editor/domain/snap_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const square = [Offset(100, 100), Offset(300, 100), Offset(300, 300), Offset(100, 300)];
  // A trapezoid: left and right edges lean inwards towards the top.
  const trap = [Offset(140, 100), Offset(260, 100), Offset(300, 300), Offset(100, 300)];

  void expectOffset(Offset a, Offset b) {
    expect(a.dx, closeTo(b.dx, 1e-6));
    expect(a.dy, closeTo(b.dy, 1e-6));
  }

  group('mid-edge handles (P1-2)', () {
    test('top edge moves parallel; only the normal component counts', () {
      final q = CropGeometry.moveEdge(square, 0, const Offset(37, 20));
      expectOffset(q[0], const Offset(100, 120));
      expectOffset(q[1], const Offset(300, 120));
      expectOffset(q[2], square[2]);
      expectOffset(q[3], square[3]);
    });

    test('corners slide along the neighbouring edges of a trapezoid', () {
      final q = CropGeometry.moveEdge(trap, 0, const Offset(0, 100));
      // Left edge (100,300)→(140,100) at y = 200 is x = 120; right edge at 280.
      expectOffset(q[0], const Offset(120, 200));
      expectOffset(q[1], const Offset(280, 200));
      expect(CropGeometry.isConvex(q), isTrue);
    });

    test('nearly parallel neighbour: the corner is translated along the normal', () {
      // Right edge almost parallel to the top edge (degenerate quad).
      const q0 = [Offset.zero, Offset(100, 0), Offset(200, 2), Offset(0, 100)];
      final q = CropGeometry.moveEdge(q0, 0, const Offset(0, 10));
      expectOffset(q[1], const Offset(100, 10));
    });

    test('a move that crosses the opposite edge is not convex (caller rejects it)', () {
      final q = CropGeometry.moveEdge(square, 0, const Offset(0, 260));
      expect(CropGeometry.isConvex(q), isFalse);
    });
  });

  group('magnetic edges (P1-3, R2-11)', () {
    Offset toScreen(Pt p) => Offset(p.x * 400, p.y * 400);
    // A line along y = 200 (x 50..350), a page corner at (300, 100) and a
    // line crossing (text, a table) at (120, 200).
    const candidates = SnapCandidates(
      lines: [(Pt(50 / 400, 0.5), Pt(350 / 400, 0.5))],
      corners: [Pt(0.75, 0.25), Pt(0.3, 0.5)],
      pageCorners: [Pt(0.75, 0.25)],
    );

    test('R2-11: a released corner snaps only onto a page corner within 6 dp', () {
      final s = Snapper(candidates, toScreen);
      expectOffset(s.cornerOnRelease(const Offset(304, 104))!, const Offset(300, 100)); // 5.7 dp
      expect(s.cornerOnRelease(const Offset(305, 105)), isNull, reason: '7.1 dp');
      expect(s.cornerOnRelease(const Offset(120, 202)), isNull, reason: 'never onto a line or a line crossing');
    });

    test('R2-11: a side snaps onto a parallel line within 16 dp and 10°, holds until 20 dp', () {
      final s = Snapper(candidates, toScreen);
      // Bottom edge of a quad 15 dp above y = 200.
      const q = [Offset(100, 50), Offset(300, 50), Offset(300, 185), Offset(100, 185)];
      final r = s.edge(q, 2);
      expect((r.snapped, r.justSnapped), (true, true));
      expect(r.value[2].dy, closeTo(200, 1e-6));
      expect(r.value[3].dy, closeTo(200, 1e-6));
      // 19 dp away: still held, no second tick.
      const q2 = [Offset(100, 50), Offset(300, 50), Offset(300, 181), Offset(100, 181)];
      final r2 = s.edge(q2, 2);
      expect((r2.snapped, r2.justSnapped), (true, false));
      // 25 dp: broken.
      const q3 = [Offset(100, 50), Offset(300, 50), Offset(300, 175), Offset(100, 175)];
      expect(s.edge(q3, 2).snapped, isFalse);

      final s2 = Snapper(candidates, toScreen);
      // Tilted ~11°: close but not parallel.
      const tilted = [Offset(100, 50), Offset(300, 50), Offset(300, 210), Offset(100, 171)];
      expect(s2.edge(tilted, 2).snapped, isFalse);
    });

    test('R2-11: lines under 30 % of the side are ignored; the line nearest the finger wins', () {
      const two = SnapCandidates(lines: [
        (Pt(150 / 400, 190 / 400), Pt(190 / 400, 190 / 400)), // 40 dp: a word
        (Pt(50 / 400, 0.5), Pt(350 / 400, 0.5)), // y = 200
        (Pt(50 / 400, 210 / 400), Pt(350 / 400, 210 / 400)), // y = 210
      ]);
      final s = Snapper(two, toScreen);
      const q = [Offset(100, 50), Offset(300, 50), Offset(300, 198), Offset(100, 198)];
      final r = s.edge(q, 2, finger: const Offset(200, 209));
      expect(r.value[2].dy, closeTo(210, 1e-6), reason: 'nearest the finger, not the 40 dp word at 190');
    });
  });
}
