import 'package:flash_dox/core/perf/perf_log.dart';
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
  ScanWarmer(this._finisher);

  final PageFinisher _finisher;

  static bool cardMode(ScanMode m) => m != ScanMode.document && m != ScanMode.photo;

  Future<void> warm(ScanPage page, ScanMode mode) async {
    if (!PageFinisher.covers(page.edits)) return;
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
