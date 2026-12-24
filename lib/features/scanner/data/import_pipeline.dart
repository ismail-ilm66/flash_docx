import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/services/scan_warmer.dart';
import 'package:flash_dox/features/scanner/domain/usecases/prepare_pages.dart';
import 'package:injectable/injectable.dart';

/// Round 11j, P0-40: every imported picture (Photos, Files, share-in, the
/// camera's gallery button) takes the camera's page pipeline: prepared one
/// by one (Adjust edges shows each as it's ready), then finished in the
/// background like a camera shot, so Enhance opens on finished pages.
@lazySingleton
class ImportPipeline {
  ImportPipeline(this._prepare, this._warmer);

  final PreparePages _prepare;
  final ScanWarmer _warmer;

  /// One future per picture (null: it couldn't be read). [firstOrder]: the
  /// first picture's place in the scan.
  List<Future<ScanPage?>> start(List<String> paths, {required ScanMode mode, bool copySource = true, int firstOrder = 0, bool magic = false}) {
    // Test build: the import is timed like a scan (from here to the PDF),
    // unless it joins a scan already being timed.
    if (!PerfLog.runActive) PerfLog.runStart('import of ${paths.length} picture${paths.length == 1 ? '' : 's'}');
    final jobs = _prepare.oneByOne(paths, mode: mode, copySource: copySource, firstOrder: firstOrder, magic: magic);
    for (final (j, job) in jobs.indexed) {
      job.then((page) {
        if (page == null) return;
        PerfLog.notePage(page.id, firstOrder + j + 1, source: 'import');
        PerfLog.page(page.id, '-', 'prepared');
        _warmer.warm(page, mode, ahead: magic).ignore();
      }).ignore();
    }
    return jobs;
  }
}
