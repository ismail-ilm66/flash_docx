import 'dart:math' as math;

import 'package:flash_dox/features/documents/domain/entities/entities.dart';

/// R2-13, Step 3: a safety net between the live detector and
/// `LiveOutline`, so a badly read camera frame can never take a photo.
/// - A quad narrower or shorter than 30 % of the frame, or under 15 % of
///   its area, is ignored ("Point at a page").
/// - A quad is passed on only once the same one (every corner within 4 %
///   of the frame) has come 3 frames in a row: a frame-reading fault gives
///   jumping strips.
/// - When the quads look wrong (the shape check fails) for 5 s with no
///   good one in between, [off] turns on: the live outline is switched off
///   for this camera session. The shutter keeps working, and the photo's
///   own detection at capture is a separate path.
class LiveFrameGate {
  static const double minSide = 0.30;
  static const double minArea = 0.15;
  static const double sameWithin = 0.04;
  static const int runNeeded = 3;
  static const double offAfter = 5;

  /// At least this many wrong quads in the [offAfter] seconds (about 3
  /// frames a second come), so a few odd frames can't switch it off.
  static const int offMinBad = 8;

  final List<Quad> _run = [];
  double? _badSince;
  int _bad = 0;
  bool _off = false;

  /// The live outline is off for this camera session.
  bool get off => _off;

  /// Why the last quad was dropped (`narrow`, `small`, `unsteady`), for the log.
  String? lastDrop;

  /// The quad to pass on for this frame, or null. [t]: seconds.
  Quad? filter(Quad? q, double t) {
    lastDrop = null;
    if (_off) return null;
    if (q == null) {
      _run.clear();
      return null;
    }
    final shape = shapeProblem(q);
    if (shape != null) {
      lastDrop = shape;
      _run.clear();
      _badSince ??= t;
      _bad++;
      if (t - _badSince! >= offAfter && _bad >= offMinBad) _off = true;
      return null;
    }
    _badSince = null;
    _bad = 0;
    if (_run.isNotEmpty && !same(_run.last, q)) _run.clear();
    _run.add(q);
    if (_run.length > runNeeded) _run.removeAt(0);
    if (_run.length < runNeeded) {
      lastDrop = 'unsteady';
      return null;
    }
    return q;
  }

  /// `narrow` / `small` when [q] can't be a page in the frame, else null.
  static String? shapeProblem(Quad q) {
    final xs = [for (final p in q.points) p.x];
    final ys = [for (final p in q.points) p.y];
    final width = xs.reduce(math.max) - xs.reduce(math.min);
    final height = ys.reduce(math.max) - ys.reduce(math.min);
    if (width < minSide || height < minSide) return 'narrow';
    final p = q.points;
    var a = 0.0;
    for (var i = 0; i < 4; i++) {
      final n = p[(i + 1) % 4];
      a += p[i].x * n.y - n.x * p[i].y;
    }
    if (a.abs() / 2 < minArea) return 'small';
    return null;
  }

  /// Every corner of [a] and [b] within [sameWithin] of the frame.
  static bool same(Quad a, Quad b) {
    for (var i = 0; i < 4; i++) {
      final p = a.points[i];
      final o = b.points[i];
      if ((p.x - o.x).abs() > sameWithin || (p.y - o.y).abs() > sameWithin) return false;
    }
    return true;
  }
}
