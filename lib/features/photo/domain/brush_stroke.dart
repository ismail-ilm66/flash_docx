/// Round 11f, P0-31: one stroke of the passport photo's refine brush, in
/// fractions of the whole upright photo (so it fits the person mask at any
/// size). Plain data: it goes to the worker isolate as is.
class BrushStroke {
  const BrushStroke({required this.keep, required this.radius, required this.points});

  /// Keep (paint the person back) or Remove (paint the background).
  final bool keep;

  /// The brush's radius as a fraction of the photo's width.
  final double radius;

  /// x0, y0, x1, y1, … as fractions of the photo's width and height.
  final List<double> points;
}
