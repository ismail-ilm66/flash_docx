import 'package:flash_dox/core/error/failures.dart';
import 'package:fpdart/fpdart.dart';

/// One recognised line (v1.4 B21-1): its text, its rotation in degrees
/// (clockwise, -180..180; ML Kit v2) and ML Kit's confidence (0..1), when
/// the platform gives them.
typedef TextLineInfo = ({String text, double? angle, double? confidence});

abstract interface class TextRecognizer {
  /// Reads Latin-script text from an image on the device.
  Future<Either<Failure, String>> read(String imagePath);

  /// v1.4 B21-1: the recognised lines of an image, for page orientation.
  Future<List<TextLineInfo>> lines(String imagePath);
  Future<void> dispose();
}
