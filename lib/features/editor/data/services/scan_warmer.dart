import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/services/page_finisher.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// Round 11c, B2: while the user is still taking photos, each prepared page
/// is made ready in the background, so Enhance opens on finished pages and
/// the viewer and Share find them ready. Background lane: a new photo's own
/// preparation always goes first.
///
/// Round 11h, P0-36 / P0-37: exactly what Adjust edges and Enhance use (the
/// same page, corners and orientation, so the same cleaned base), and the
/// filter runs once, at the export size ([PageFinisher]): the PDF page,
/// Enhance's image and the thumbnail all come from that run. It is redone
/// only when the user moves a corner, turns the page or picks another
/// filter (another result key).
@lazySingleton
class ScanWarmer {
  ScanWarmer(this._finisher, [DeviceProfile? device]) : _device = device;

  final PageFinisher _finisher;
  final DeviceProfile? _device;

  /// Round 11g, P0-33: free RAM below which a phone with 4 GB or less makes
  /// nothing ahead while the camera runs (Enhance makes those pages).
  static const int minFreeWithCamera = 400 * 1024 * 1024;

  /// The camera preview is running (set by the camera screen).
  static bool cameraOpen = false;

  static bool cardMode(ScanMode m) => m != ScanMode.document && m != ScanMode.photo;

  /// [ahead] (v1.4 B2-2, Flash Magic): made even when RAM is short with the
  /// camera on, because the magic screen shows finished pages ("start
  /// early"); still one page at a time, on the background lane.
  Future<void> warm(ScanPage page, ScanMode mode, {bool ahead = false}) async {
    if (!PageFinisher.covers(page.edits)) return;
    final device = _device;
    if (!ahead && cameraOpen && device != null && device.atMost4GB) {
      final free = await device.freeBytes();
      if (free != null && free < minFreeWithCamera) {
        PerfLog.page(page.id, '-', 'skipped', detail: 'free RAM ${free >> 20} MB with the camera on; made on Enhance');
        return;
      }
    }
    try {
      await _finisher.finish(page, card: cardMode(mode), priority: JobPriority.background);
    } on JobCancelled {
      // A newer look of the page (Enhance) or the page was deleted.
    } on Object catch (e) {
      // A page deleted or edited meanwhile: Enhance makes what it needs.
      debugPrint('[warm] ${page.id}: $e');
    }
    PerfLog.memory(PerfLog.pageNumber(page.id), at: 'warmed');
  }
}
