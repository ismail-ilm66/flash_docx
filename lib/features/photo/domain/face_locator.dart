/// Finds the face in a passport photo (round 11b, P1-14), for Enhance's
/// face brightening.
abstract interface class FaceLocator {
  /// The largest face in the upright photo at [photoPath], as
  /// [x0, y0, x1, y1] fractions of it; null when none is found or face
  /// detection isn't available on this phone.
  Future<List<double>?> faceBox(String photoPath);

  /// R2-10 B: the share of the page image at [imagePath] (its existing
  /// 600 px crop; R2-16 §2a: no render of its own) the largest face covers;
  /// null when there is none.
  Future<double?> faceShareOnImage(String imagePath);

  /// v1.5: the largest face on the page image at [imagePath] (its existing
  /// crop, as [faceShareOnImage]), as [x0, y0, x1, y1] fractions of it;
  /// null when there is none.
  Future<List<double>?> faceBoxOnImage(String imagePath);
}

/// R2-10 B: Document pages that open on ID colour because a face (a
/// passport, an ID card) is on them, until the user picks a filter there.
/// Enhance shows "Card filter picked – photo on page" for them.
/// v1.5 Build 2.4.19: [cardShape], those picked for a card's shape instead
/// ("Card filter picked – card shape").
abstract final class FacePicks {
  static final Set<String> pages = {};
  static final Set<String> cardShape = {};
}
