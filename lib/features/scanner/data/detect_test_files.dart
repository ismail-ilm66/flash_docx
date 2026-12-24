import 'dart:convert';
import 'dart:io';

import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/save_service.dart';
import 'package:flash_dox/core/utils/date_format.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;

/// R2-08 e: with the hidden "Save detection test files" switch on, each
/// import or scan leaves 3 files for the owner to send back: the original
/// photo and the photo with the detected corners drawn on it (both in
/// Pictures/Flash Dox/Test), and the `[FD-DETECT]` line with the corners
/// (a text file, which Android keeps out of Pictures: Download/Flash
/// Dox/Test). Off by default: these photos are often IDs.
@lazySingleton
class DetectTestFiles {
  DetectTestFiles(this._processor, this._save, this._files);

  final ImageProcessor _processor;
  final SaveService _save;
  final FileStore _files;

  Future<void> save({required String original, required Quad? crop, required String line, required bool camera}) async {
    try {
      final now = DateTime.now();
      final stamp = '${DateFmt.forFile(now)}_${now.millisecond.toString().padLeft(3, '0')}_${camera ? 'scan' : 'import'}';
      final dir = Directory(p.join(_files.captureTemp.path, 'detect_test'))..createSync(recursive: true);
      final photo = await File(original).copy(p.join(dir.path, '${stamp}_photo.jpg'));
      final drawn = p.join(dir.path, '${stamp}_corners.jpg');
      await _processor.drawDetectionTest(original, crop, line, outputPath: drawn);
      final corners = crop == null ? 'none' : [for (final pt in crop.points) '(${pt.x.toStringAsFixed(4)}, ${pt.y.toStringAsFixed(4)})'].join(' ');
      final text = File(p.join(dir.path, '${stamp}_detect.txt'))..writeAsStringSync('$line\ncorners (TL TR BR BL, 0..1): $corners\n');
      await _save.saveTestFiles([photo, File(drawn)], sub: 'Test');
      await _save.saveTestFiles([text], sub: 'Test');
      for (final f in [photo, File(drawn), text]) {
        f.deleteSync();
      }
    } on Object catch (e) {
      debugPrint('[detect-test] $e');
    }
  }

  /// v1.4 B2-1 (debug sample export, from R1): behind the hidden "Save
  /// photos for labelling" switch, at Next on Adjust edges: the photo
  /// (Pictures/Flash Dox/Labels) and its final corners as JSON
  /// (Download/Flash Dox/Labels), for labelling more photos (fd_train).
  /// The photo is the page's original; its corners are fractions of the
  /// upright photo (EXIF orientation applied, as OpenCV reads it).
  Future<void> saveLabel({required String original, required Quad crop, String? src}) async {
    try {
      final now = DateTime.now();
      final stamp = '${DateFmt.forFile(now)}_${now.millisecond.toString().padLeft(3, '0')}';
      final dir = Directory(p.join(_files.captureTemp.path, 'labels'))..createSync(recursive: true);
      final photo = await File(original).copy(p.join(dir.path, '$stamp.jpg'));
      final json = File(p.join(dir.path, '$stamp.json'))
        ..writeAsStringSync(
          jsonEncode({
            'file': '$stamp.jpg',
            'corners': [for (final pt in crop.points) [double.parse(pt.x.toStringAsFixed(5)), double.parse(pt.y.toStringAsFixed(5))]],
            'order': 'TL TR BR BL',
            'src': ?src,
          }),
        );
      await _save.saveTestFiles([photo], sub: 'Labels');
      await _save.saveTestFiles([json], sub: 'Labels');
      for (final f in [photo, json]) {
        f.deleteSync();
      }
    } on Object catch (e) {
      debugPrint('[labels] $e');
    }
  }
}
