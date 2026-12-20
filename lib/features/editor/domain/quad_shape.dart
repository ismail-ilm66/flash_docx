import 'dart:math' as math;

import 'package:flash_dox/features/documents/domain/entities/entities.dart';

/// R2-08 a: the one shape check for every quad (TL, TR, BR, BL, in pixels
/// of a [w] × [h] photo) from every strategy, before it is scored and
/// again before it is returned: 4 different points, convex, every side at
/// least 18 % of the photo's short side, every corner between 55° and
/// 125°, and at least 15 % of the photo. R2-16 §4: also used by the magnet
/// and by Next on Adjust edges (plain Dart, so the UI can call it).
bool quadSane(List<({double x, double y})> q, double w, double h) {
  if (q.length != 4) return false;
  final minSide = 0.18 * math.min(w, h);
  for (var i = 0; i < 4; i++) {
    final a = q[i];
    final b = q[(i + 1) % 4];
    if (math.sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)) < minSide) return false;
  }
  if (!_isConvex(q)) return false;
  for (var i = 0; i < 4; i++) {
    final a = q[(i + 3) % 4];
    final b = q[i];
    final c = q[(i + 1) % 4];
    final v1x = a.x - b.x;
    final v1y = a.y - b.y;
    final v2x = c.x - b.x;
    final v2y = c.y - b.y;
    final cos = (v1x * v2x + v1y * v2y) / (math.sqrt(v1x * v1x + v1y * v1y) * math.sqrt(v2x * v2x + v2y * v2y));
    final deg = math.acos(cos.clamp(-1.0, 1.0)) * 180 / math.pi;
    if (deg < 55 || deg > 125) return false;
  }
  return _polyArea(q) >= 0.15 * w * h;
}

/// [quadSane] for a normalised quad on a [w] × [h] photo.
bool quadSaneOn(Quad q, num w, num h) =>
    quadSane([for (final p in q.points) (x: p.x * w, y: p.y * h)], w.toDouble(), h.toDouble());

/// R2-16 §4: [quadSaneOn], with every corner inside the photo ± [margin].
bool cropSaneOn(Quad q, num w, num h, {double margin = 0.03}) =>
    q.points.every((p) => p.x >= -margin && p.x <= 1 + margin && p.y >= -margin && p.y <= 1 + margin) && quadSaneOn(q, w, h);

/// OpenCV's `isContourConvex` on float points: every turn the same way
/// (a straight or reversed turn is not convex).
bool _isConvex(List<({double x, double y})> p) {
  final n = p.length;
  var prev = p[(n - 2 + n) % n];
  var cur = p[n - 1];
  var dx0 = cur.x - prev.x;
  var dy0 = cur.y - prev.y;
  var orientation = 0;
  for (var i = 0; i < n; i++) {
    prev = cur;
    cur = p[i];
    final dx = cur.x - prev.x;
    final dy = cur.y - prev.y;
    final dxdy0 = dx * dy0;
    final dydx0 = dy * dx0;
    orientation |= dydx0 > dxdy0 ? 1 : (dydx0 < dxdy0 ? 2 : 3);
    if (orientation == 3) return false;
    dx0 = dx;
    dy0 = dy;
  }
  return true;
}

double _polyArea(List<({double x, double y})> q) {
  var s = 0.0;
  for (var i = 0; i < q.length; i++) {
    final a = q[i];
    final b = q[(i + 1) % q.length];
    s += a.x * b.y - b.x * a.y;
  }
  return s.abs() / 2;
}
