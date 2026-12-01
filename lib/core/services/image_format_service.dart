import 'dart:io';

import 'package:flutter/services.dart';
import 'package:injectable/injectable.dart';

/// Round 11j, P0-40: pictures OpenCV can't read (HEIC / HEIF from newer
/// phones) turned into a JPEG on the platform side before import.
@lazySingleton
class ImageFormatService {
  static const _channel = MethodChannel('com.swtnoa.flashdox/image');

  /// HEIC / HEIF (and AVIF), from the file's first bytes.
  static bool isHeic(String path) {
    try {
      final f = File(path).openSync();
      try {
        final head = String.fromCharCodes(f.readSync(12));
        return head.length == 12 &&
            head.substring(4, 8) == 'ftyp' &&
            const {'heic', 'heix', 'hevc', 'hevx', 'heim', 'heis', 'mif1', 'msf1', 'avif'}.contains(head.substring(8, 12));
      } finally {
        f.closeSync();
      }
    } on FileSystemException {
      return false;
    }
  }

  /// [src] as an upright JPEG at [out]; null where the platform can't
  /// (Android 8 and below, iOS, tests).
  Future<String?> toJpeg(String src, String out) async {
    try {
      return await _channel.invokeMethod<String>('toJpeg', {'src': src, 'out': out});
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
