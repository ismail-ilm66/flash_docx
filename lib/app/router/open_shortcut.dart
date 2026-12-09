import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/shortcut_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/scanner/presentation/pages/camera_page.dart';
import 'package:go_router/go_router.dart';

/// Update 2, U2-20: a launcher shortcut opens the camera in its mode (or the
/// photo picker) on top of Home, so Back goes to Home, never out of the app.
void openShortcut(GoRouter router, String id) {
  router.go(Routes.home);
  switch (id) {
    case ShortcutService.scanDocument || ShortcutService.scanId:
      PerfLog.clock('camera_tap');
      PerfLog.step('camera_tap', 0, output: 'shortcut $id');
      router.push(
        Routes.camera,
        extra: CameraArgs(mode: id == ShortcutService.scanId ? ScanMode.idCard : ScanMode.document),
      );
    case ShortcutService.importPhotos:
      ShortcutService.requestImport();
  }
}
