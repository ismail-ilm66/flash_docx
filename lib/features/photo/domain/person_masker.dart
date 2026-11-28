import 'dart:typed_data';

/// Round 11f, P0-31: a person mask must cover at least / at most this
/// share of the crop, else the person couldn't be told from the
/// background.
const personMinCover = 0.05;
const personMaxCover = 0.95;

/// The person's share of each pixel of an image: 0..255, row-major,
/// [width] × [height] (the masker's own size; scaled up with bilinear).
class PersonAlpha {
  const PersonAlpha(this.data, this.width, this.height);

  final Uint8List data;
  final int width;
  final int height;

  /// The share of pixels that are mostly person (α ≥ 0.5).
  double get cover {
    if (data.isEmpty) return 0;
    var n = 0;
    for (final v in data) {
      if (v >= 128) n++;
    }
    return n / data.length;
  }
}

/// Round 11f, P0-31: finds the person in a photo as a soft alpha. The one
/// place the model lives: v1.2 swaps ML Kit's selfie mask for portrait
/// matting (MODNet) here; the guided filter, blur-fusion, brush and safety
/// rules around it stay.
abstract interface class PersonMasker {
  /// The person in the image at [cropPath] (a head-and-shoulders crop, or
  /// the whole photo). Null when it failed; throws
  /// `MissingPluginException` when there's no masker on this phone.
  Future<PersonAlpha?> mask(String cropPath);
}
