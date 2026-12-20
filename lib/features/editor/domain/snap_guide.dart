import 'dart:ui' show Offset, Rect;

import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/crop_geometry.dart';
import 'package:flash_dox/features/editor/domain/quad_shape.dart';

/// Lines and corners found in the photo, in normalised coordinates
/// (round 3, P1-3). Computed once when Adjust edges opens.
class SnapCandidates {
  const SnapCandidates({this.lines = const [], this.corners = const [], this.pageCorners = const []});

  final List<(Pt, Pt)> lines;
  final List<Pt> corners;

  /// R2-11: the corners of the detected page candidates only (no line
  /// crossings from text or tables): what a corner snaps to on release.
  final List<Pt> pageCorners;

  bool get isEmpty => lines.isEmpty && corners.isEmpty && pageCorners.isEmpty;
}

/// Result of feeding a drag position through the [Snapper].
class SnapResult<T> {
  const SnapResult(this.value, {required this.snapped, required this.justSnapped});

  final T value;

  /// Currently held by a snap target.
  final bool snapped;

  /// A new snap target was acquired on this move: click + pulse.
  final bool justSnapped;
}

/// Magnetic edges and corners, in screen pixels (dp). R2-11, as in
/// CamScanner: strong for a side, weak for a corner.
///
/// * A side (its middle handle) snaps while dragging onto a candidate line
///   within 16 dp and 10°, at least 30 % of the side's length (text lines
///   don't count); the line nearest the finger wins. Moving more than
///   20 dp away breaks the snap.
/// * A corner follows the finger exactly. Only on release does it snap,
///   and only onto a detected page corner within 6 dp, never onto a line:
///   a corner has many lines near it (text, tables, shadows).
class Snapper {
  Snapper(SnapCandidates c, Offset Function(Pt) toScreen)
      : _lines = [for (final (a, b) in c.lines) (toScreen(a), toScreen(b))],
        _pageCorners = [for (final p in c.pageCorners) toScreen(p)],
        _photo = Rect.fromPoints(toScreen(const Pt(0, 0)), toScreen(const Pt(1, 1)));

  static const double edgeToLine = 16;
  static const double edgeMaxAngle = 10;
  static const double edgeBreakAway = 20;

  /// A candidate line shorter than this share of the dragged side is
  /// ignored.
  static const double edgeMinLineShare = 0.3;
  static const double cornerToCorner = 6;

  final List<(Offset, Offset)> _lines;
  final List<Offset> _pageCorners;

  /// The photo on screen, for the shape check.
  final Rect _photo;

  /// R2-16 §4: a snap may only give a crop that passes the shape check
  /// ([cropSaneOn]: the R2-08 a rules, every corner inside the photo ±3 %).
  /// Otherwise there's no snap and the side follows the finger.
  bool _sane(List<Offset> q) {
    final w = _photo.width;
    final h = _photo.height;
    if (w <= 0 || h <= 0) return true;
    final n = [for (final o in q) Pt((o.dx - _photo.left) / w, (o.dy - _photo.top) / h)];
    return cropSaneOn(Quad(tl: n[0], tr: n[1], br: n[2], bl: n[3]), w, h);
  }

  // The line the dragged side holds on to.
  (Offset, Offset)? _heldLine;

  void reset() => _heldLine = null;

  /// A released corner at [p]: the detected page corner within 6 dp, else
  /// null (the corner stays where the finger left it). With [quad] (the
  /// crop on screen) and [corner] its index, only when the snapped crop
  /// passes the shape check (R2-16 §4).
  Offset? cornerOnRelease(Offset p, {List<Offset>? quad, int? corner}) {
    Offset? best;
    var bestD = cornerToCorner;
    for (final c in _pageCorners) {
      final d = (c - p).distance;
      if (d <= bestD) {
        bestD = d;
        best = c;
      }
    }
    if (best != null && quad != null && corner != null && !_sane([...quad]..[corner] = best)) return null;
    return best;
  }

  /// Snaps a dragged side. [quad] already has the side moved to the
  /// finger at [finger]; returns the quad with the side replaced by a
  /// candidate line (its corners slide along their neighbouring sides) if
  /// one is close, parallel and long enough.
  SnapResult<List<Offset>> edge(List<Offset> quad, int edge, {Offset? finger}) {
    final a = quad[edge];
    final b = quad[(edge + 1) % 4];
    final mid = (a + b) / 2;
    final hl = _heldLine;
    if (hl != null) {
      if (CropGeometry.distanceToLine(mid, hl.$1, hl.$2) <= edgeBreakAway) {
        final held = CropGeometry.replaceEdge(quad, edge, hl.$1, hl.$2);
        if (_sane(held)) return SnapResult(held, snapped: true, justSnapped: false);
      }
      _heldLine = null;
    }
    final side = (b - a).distance;
    final at = finger ?? mid;
    (Offset, Offset)? best;
    var bestD = double.infinity;
    for (final l in _lines) {
      if ((l.$2 - l.$1).distance < edgeMinLineShare * side) continue;
      if (CropGeometry.angleBetween(a, b, l.$1, l.$2) > edgeMaxAngle) continue;
      if (CropGeometry.distanceToLine(mid, l.$1, l.$2) > edgeToLine) continue;
      final d = CropGeometry.distanceToLine(at, l.$1, l.$2);
      if (d < bestD) {
        bestD = d;
        best = l;
      }
    }
    if (best == null) return SnapResult(quad, snapped: false, justSnapped: false);
    final snapped = CropGeometry.replaceEdge(quad, edge, best.$1, best.$2);
    if (!_sane(snapped)) return SnapResult(quad, snapped: false, justSnapped: false);
    _heldLine = best;
    return SnapResult(snapped, snapped: true, justSnapped: true);
  }
}
