import 'dart:typed_data';

import 'package:flash_dox/features/photo/domain/person_masker.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:injectable/injectable.dart';

/// ML Kit selfie segmentation (Android and iOS). The model ships inside the
/// app, so it works offline and without Play services downloads. A rough,
/// soft mask made for live video; the background step refines it.
@LazySingleton(as: PersonMasker)
class MlKitPersonMasker implements PersonMasker {
  @override
  Future<PersonAlpha?> mask(String cropPath) async {
    final segmenter = SelfieSegmenter(mode: SegmenterMode.single);
    try {
      final mask = await segmenter.processImage(InputImage.fromFilePath(cropPath));
      if (mask == null) return null;
      final bytes = Uint8List(mask.width * mask.height);
      final c = mask.confidences;
      for (var i = 0; i < bytes.length && i < c.length; i++) {
        bytes[i] = (c[i] * 255).round().clamp(0, 255);
      }
      return PersonAlpha(bytes, mask.width, mask.height);
    } finally {
      await segmenter.close().catchError((_) {});
    }
  }
}
