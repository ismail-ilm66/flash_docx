import 'dart:math' as math;

import 'package:freezed_annotation/freezed_annotation.dart';

part 'quad.freezed.dart';
part 'quad.g.dart';

/// A point in normalised image coordinates (0..1 on both axes).
@freezed
abstract class Pt with _$Pt {
  const factory Pt(double x, double y) = _Pt;
  const Pt._();

  factory Pt.fromJson(Map<String, dynamic> json) => _$PtFromJson(json);

  Pt operator +(Pt o) => Pt(x + o.x, y + o.y);
  Pt operator -(Pt o) => Pt(x - o.x, y - o.y);
  Pt operator *(double k) => Pt(x * k, y * k);

  double distanceTo(Pt o) => math.sqrt((x - o.x) * (x - o.x) + (y - o.y) * (y - o.y));

  Pt clamp01() => Pt(x.clamp(0, 1), y.clamp(0, 1));
}

/// A rectangle in fractions of an image (0…1 on each axis).
typedef FracRect = ({double left, double top, double right, double bottom});

/// Document corners in normalised coordinates, ordered TL, TR, BR, BL.
@freezed
abstract class Quad with _$Quad {
  const factory Quad({
    required Pt tl,
    required Pt tr,
    required Pt br,
    required Pt bl,
  }) = _Quad;
  const Quad._();

  factory Quad.fromJson(Map<String, dynamic> json) => _$QuadFromJson(json);

  /// The whole image, optionally inset by [inset] (fraction of each edge).
  factory Quad.full({double inset = 0}) => Quad(
        tl: Pt(inset, inset),
        tr: Pt(1 - inset, inset),
        br: Pt(1 - inset, 1 - inset),
        bl: Pt(inset, 1 - inset),
      );

  /// Builds a quad from four points in any order by sorting them into
  /// TL, TR, BR, BL using the sum / difference trick.
  factory Quad.fromUnordered(List<Pt> pts) {
    assert(pts.length == 4, 'need 4 points');
    final bySum = [...pts]..sort((a, b) => (a.x + a.y).compareTo(b.x + b.y));
    final tl = bySum.first;
    final br = bySum.last;
    final rest = pts.where((p) => p != tl && p != br).toList()
      ..sort((a, b) => (a.y - a.x).compareTo(b.y - b.x));
    // smaller (y - x) means further top-right.
    return Quad(tl: tl, tr: rest.first, br: br, bl: rest.last);
  }

  List<Pt> get points => [tl, tr, br, bl];

  /// The axis-aligned box around the quad, grown by [margin] (fraction of
  /// its width / height) on each side and kept inside the image.
  FracRect bounds({double margin = 0}) {
    final xs = points.map((p) => p.x);
    final ys = points.map((p) => p.y);
    final (l, r) = (xs.reduce(math.min), xs.reduce(math.max));
    final (t, b) = (ys.reduce(math.min), ys.reduce(math.max));
    final (mx, my) = ((r - l) * margin, (b - t) * margin);
    return (
      left: (l - mx).clamp(0.0, 1.0),
      top: (t - my).clamp(0.0, 1.0),
      right: (r + mx).clamp(0.0, 1.0),
      bottom: (b + my).clamp(0.0, 1.0),
    );
  }

  Quad withPoint(int index, Pt p) => switch (index) {
        0 => copyWith(tl: p),
        1 => copyWith(tr: p),
        2 => copyWith(br: p),
        _ => copyWith(bl: p),
      };

  /// Approximate width / height of the warped output in normalised units
  /// (average of opposite edges).
  double get avgWidth => (tl.distanceTo(tr) + bl.distanceTo(br)) / 2;
  double get avgHeight => (tl.distanceTo(bl) + tr.distanceTo(br)) / 2;

  /// Shoelace area in normalised units.
  double get area {
    final p = points;
    var s = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = p[i];
      final b = p[(i + 1) % 4];
      s += a.x * b.y - b.x * a.y;
    }
    return s.abs() / 2;
  }

  /// True when the polygon is strictly convex and in TL, TR, BR, BL order
  /// (clockwise on screen, y down). Rejects bent, crossed and mirrored crops.
  /// Round 11j, P0-40: the whole image (a flat scan or a screenshot):
  /// nothing to warp.
  bool get isWholeImage => [tl, tr, br, bl].indexed.every((e) {
    final (i, p) = e;
    final want = [const Pt(0, 0), const Pt(1, 0), const Pt(1, 1), const Pt(0, 1)][i];
    return p.distanceTo(want) < 1e-3;
  });

  bool get isConvex {
    final p = points;
    for (var i = 0; i < 4; i++) {
      final a = p[i];
      final b = p[(i + 1) % 4];
      final c = p[(i + 2) % 4];
      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross <= 1e-12) return false;
    }
    return true;
  }

  /// The same quad after the image is turned [turns] quarter turns
  /// clockwise (normalised coordinates: (x, y) → (1 − y, x) per turn).
  Quad rotatedQuarterTurns(int turns) {
    final t = ((turns % 4) + 4) % 4;
    if (t == 0) return this;
    Pt turn(Pt p) {
      var q = p;
      for (var i = 0; i < t; i++) {
        q = Pt(1 - q.y, q.x);
      }
      return q;
    }

    return Quad.fromUnordered(points.map(turn).toList());
  }

  Quad clamp01() => Quad(
        tl: tl.clamp01(),
        tr: tr.clamp01(),
        br: br.clamp01(),
        bl: bl.clamp01(),
      );
}
