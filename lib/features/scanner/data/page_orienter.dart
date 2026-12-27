import 'dart:io';

import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/ocr/domain/text_recognizer.dart';
import 'package:flash_dox/features/scanner/data/device_orientation_tracker.dart';
import 'package:injectable/injectable.dart';

/// v1.4 B21-1, layer 2: the page's text decides which way up it is. A
/// photo taken with the phone flat over a table gets its orientation from
/// the last pose the phone was tilted in ([DeviceOrientationTracker]);
/// here, after the crop, ML Kit reads a ≤ 1000 px gray copy of the page and
/// the median direction of its lines turns the page upright. Pages with
/// fewer than 3 lines of text (photos, blank pages) are left as they are.
@lazySingleton
class PageOrienter {
  PageOrienter(this._processor, this._text, this._files, this._prefs, this._device);

  final ImageProcessor _processor;
  final TextRecognizer _text;
  final FileStore _files;
  final PrefsService _prefs;
  final DeviceProfile _device;

  /// Low-RAM phones read the text after every page is cropped (B21-1
  /// budget), not between shots.
  bool get deferWhileCamera => _device.isLowRam;

  /// [page] turned upright by its text, or [page] itself (setting off, no
  /// text, unsure, or an error). [exif]: the turn the photo got from the
  /// camera, for the log.
  Future<ScanPage> apply(ScanPage page, {Object? perfPage, int? exif, JobPriority priority = JobPriority.interactive}) async {
    if (!_prefs.autoRotatePages) return page;
    final sw = Stopwatch()..start();
    final base = _files.newCapturePath('orient_${page.id}_${DateTime.now().microsecondsSinceEpoch}');
    final upright = '$base.jpg';
    final flipped = '${base}_180.jpg';
    var lines = 0;
    double? angle;
    double? conf;
    var turns = 0;
    var flippedRead = false;
    try {
      await _processor.renderOrientProbe(page.originalPath, page.edits, outputPath: upright, turnedPath: flipped, priority: priority);
      final read = textLines(await _text.lines(upright));
      lines = read.length;
      if (lines >= minLines) {
        angle = medianAngle(read);
        conf = meanConfidence(read);
        turns = turnsForAngle(angle) ?? 0;
        if (turns == 0 && mayBeUpsideDown(read)) {
          flippedRead = true;
          if (upsideDown(read, textLines(await _text.lines(flipped)))) turns = 2;
        }
      }
    } on Object catch (e) {
      PerfLog.tagged('ORIENT', {'page': perfPage ?? '-', 'error': e.runtimeType});
      return page;
    } finally {
      File(upright).delete().ignore();
      File(flipped).delete().ignore();
    }
    PerfLog.tagged('ORIENT', {
      'page': perfPage ?? '-',
      'exif': exif ?? '-',
      'text_lines': lines,
      'angle': angle?.round() ?? '-',
      if (conf != null) 'conf': conf.toStringAsFixed(2),
      'turned': const [0, 90, 180, -90][turns],
      if (flippedRead) 'flip_read': 1,
      'ms': sw.elapsedMilliseconds,
    });
    if (turns == 0) return page;
    return page.copyWith(edits: page.edits.copyWith(quarterTurns: (page.edits.quarterTurns + turns) % 4));
  }

  /// "Only when the page has text": at least this many lines of ≥ 3
  /// characters.
  static const minLines = 3;

  static List<TextLineInfo> textLines(List<TextLineInfo> all) =>
      [for (final l in all) if (l.text.replaceAll(RegExp(r'\s'), '').length >= 3) l];

  /// The median line direction in degrees (-180..180]; lines without an
  /// angle count as level.
  static double medianAngle(List<TextLineInfo> lines) {
    final a = [for (final l in lines) _norm(l.angle ?? 0)]..sort();
    // Around ±180 the plain median splits the two sides: measured relative
    // to the middle line's direction instead.
    final ref = a[a.length ~/ 2];
    final rel = [for (final x in a) _norm(x - ref)]..sort();
    final m = rel.length.isOdd ? rel[rel.length ~/ 2] : (rel[rel.length ~/ 2 - 1] + rel[rel.length ~/ 2]) / 2;
    return _norm(ref + m);
  }

  /// Clockwise quarter turns that make text at [angle] (ML Kit: clockwise
  /// degrees) level: near 90° the page turns −90°, near −90° (270°) +90°,
  /// near 180° it turns over. Null between the bands (unsure: kept).
  static int? turnsForAngle(double angle) {
    final a = _norm(angle);
    if (a.abs() <= 30) return 0;
    if (a >= 60 && a <= 120) return 3;
    if (a <= -60 && a >= -120) return 1;
    if (a.abs() >= 150) return 2;
    return null;
  }

  /// Level text that ML Kit read without much confidence may be upside
  /// down: worth reading the page turned 180° too. ML Kit itself reports
  /// upside-down lines at ~180° (emulator, 27 Dec), so this is a second
  /// chance for poor reads only.
  static bool mayBeUpsideDown(List<TextLineInfo> lines) {
    final mean = meanConfidence(lines);
    return mean == null || mean < flipCheckBelow;
  }

  /// Mean ML Kit line confidence; null when the platform gives none.
  static double? meanConfidence(List<TextLineInfo> lines) {
    final c = [for (final l in lines) l.confidence];
    if (c.isEmpty || c.any((x) => x == null)) return null;
    return c.fold<double>(0, (s, x) => s + x!) / c.length;
  }

  /// Mean line confidence under which the 180° reading is tried.
  static const flipCheckBelow = 0.6;

  /// The page turned 180° reads clearly better: more confident words.
  static bool upsideDown(List<TextLineInfo> upright, List<TextLineInfo> flipped) =>
      flipped.length >= minLines && score(flipped) >= score(upright) * 1.3 + 1;

  /// Recognised words, weighted by their line's confidence.
  static double score(List<TextLineInfo> lines) => lines.fold<double>(
        0,
        (s, l) => s + (l.confidence ?? 0.6) * l.text.trim().split(RegExp(r'\s+')).where((w) => w.length >= 2).length,
      );

  static double _norm(double a) {
    var x = a % 360;
    if (x > 180) x -= 360;
    if (x <= -180) x += 360;
    return x;
  }

  /// The camera's turn in degrees from an `[orient]` line (`final=90°`).
  static int? exifFrom(String? orientLine) {
    final m = RegExp(r'final=(\d+)°').firstMatch(orientLine ?? '');
    return m == null ? null : int.parse(m.group(1)!);
  }
}
