import 'package:flutter/widgets.dart';

/// v1.4 B2-2: the perspective transform taking the four points [from] to
/// [to] (TL, TR, BR, BL), as a [Matrix4] for `Transform`: the magic screen
/// straightens the photo on the GPU, from its quad to the page rectangle.
/// Null when the points are degenerate (three in a line).
Matrix4? homography(List<Offset> from, List<Offset> to) {
  assert(from.length == 4 && to.length == 4, 'four corners each');
  // h · (x, y, 1) ~ (u, v, 1), with h22 = 1: eight equations.
  final a = List.generate(8, (_) => List<double>.filled(9, 0));
  for (var i = 0; i < 4; i++) {
    final (x, y) = (from[i].dx, from[i].dy);
    final (u, v) = (to[i].dx, to[i].dy);
    a[2 * i]
      ..setAll(0, [x, y, 1, 0, 0, 0, -u * x, -u * y])
      ..[8] = u;
    a[2 * i + 1]
      ..setAll(0, [0, 0, 0, x, y, 1, -v * x, -v * y])
      ..[8] = v;
  }
  // Gaussian elimination with partial pivoting.
  for (var c = 0; c < 8; c++) {
    var p = c;
    for (var r = c + 1; r < 8; r++) {
      if (a[r][c].abs() > a[p][c].abs()) p = r;
    }
    if (a[p][c].abs() < 1e-9) return null;
    final t = a[c];
    a[c] = a[p];
    a[p] = t;
    for (var r = 0; r < 8; r++) {
      if (r == c) continue;
      final f = a[r][c] / a[c][c];
      if (f == 0) continue;
      for (var k = c; k < 9; k++) {
        a[r][k] -= f * a[c][k];
      }
    }
  }
  final h = [for (var i = 0; i < 8; i++) a[i][8] / a[i][i], 1.0];
  // Column-major: (x, y, 0, 1) → (h0 x + h1 y + h2, h3 x + h4 y + h5, 0,
  // h6 x + h7 y + 1).
  return Matrix4(
    h[0], h[3], 0, h[6], //
    h[1], h[4], 0, h[7], //
    0, 0, 1, 0, //
    h[2], h[5], 0, h[8],
  );
}

/// Where [m] takes [p] (with the perspective divide).
Offset project(Matrix4 m, Offset p) {
  final s = m.storage;
  final w = s[3] * p.dx + s[7] * p.dy + s[15];
  return Offset((s[0] * p.dx + s[4] * p.dy + s[12]) / w, (s[1] * p.dx + s[5] * p.dy + s[13]) / w);
}
