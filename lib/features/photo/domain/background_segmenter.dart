/// What [BackgroundSegmenter.maskFor] found.
enum MaskOutcome {
  /// A usable person mask.
  ready,

  /// No segmentation on this phone: the background options are hidden.
  unavailable,

  /// Round 11f, P0-31: the person couldn't be told from the background
  /// (the mask is empty, or covers under 5 % or over 95 % of the crop):
  /// the photo keeps its own background and the user is told why.
  notSeparated,
}

/// Finds the person in a passport photo (round 5 follow-up), so the
/// background can be changed and Natural can white-balance from the wall.
abstract interface class BackgroundSegmenter {
  /// An 8-bit person mask (255 = person, soft values kept) for the whole
  /// upright photo at [photoPath], as a PNG (`path` only when `outcome` is
  /// ready).
  ///
  /// Round 11f, P0-31: with a [face] box (`x0, y0, x1, y1` fractions of
  /// the photo) the head and shoulders (the box grown 1.6× wide and 2.2×
  /// tall, kept inside the photo) are segmented on their own, so the model
  /// sees the hair at several times the resolution, and pasted into the
  /// whole-photo mask.
  Future<({String? path, MaskOutcome outcome})> maskFor(String photoPath, {List<double>? face});
}
