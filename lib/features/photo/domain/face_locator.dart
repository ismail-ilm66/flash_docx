import 'package:flash_dox/features/documents/domain/entities/entities.dart';

/// Finds the face in a passport photo (round 11b, P1-14), for Enhance's
/// face brightening.
abstract interface class FaceLocator {
  /// The largest face in the upright photo at [photoPath], as
  /// [x0, y0, x1, y1] fractions of it; null when none is found or face
  /// detection isn't available on this phone.
  Future<List<double>?> faceBox(String photoPath);

  /// R2-10 B: the share of the cropped page ([edits] on [original], at
  /// 640 px) the largest face covers; null when there is none.
  Future<double?> faceShareOnPage(String original, PageEdits edits);
}

/// R2-10 B: Document pages that open on ID colour because a face (a
/// passport, an ID card) is on them, until the user picks a filter there.
/// Enhance shows "ID colour picked – photo on page" for them.
abstract final class FacePicks {
  static final Set<String> pages = {};
}
