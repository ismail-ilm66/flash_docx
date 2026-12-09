import 'package:flash_dox/app/router/open_shortcut.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/core/services/shortcut_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/scanner/presentation/pages/camera_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Update 2, U2-20: launcher shortcuts open the camera in their mode (or
/// ask Home for the photo picker), on top of Home: Back goes to Home.
void main() {
  late GoRouter router;
  CameraArgs? opened;

  setUp(() {
    opened = null;
    router = GoRouter(
      initialLocation: '/splash',
      routes: [
        GoRoute(path: '/splash', builder: (_, __) => const Text('splash')),
        GoRoute(path: Routes.home, builder: (_, __) => const Text('home')),
        GoRoute(
          path: Routes.camera,
          builder: (_, state) {
            opened = state.extra! as CameraArgs;
            return const Text('camera');
          },
        ),
      ],
    );
  });

  for (final (id, mode) in [(ShortcutService.scanDocument, ScanMode.document), (ShortcutService.scanId, ScanMode.idCard)]) {
    testWidgets('$id: the camera in ${mode.name}, Home under it', (tester) async {
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      openShortcut(router, id);
      await tester.pumpAndSettle();
      expect(find.text('camera'), findsOneWidget);
      expect(opened?.mode, mode);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget, reason: 'Back goes to Home');
    });
  }

  testWidgets('import_photos: Home, and the picker is asked for', (tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final before = ShortcutService.importRequests.value;
    openShortcut(router, ShortcutService.importPhotos);
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(ShortcutService.importPending, isTrue);
    expect(ShortcutService.importRequests.value, before + 1);
    ShortcutService.importPending = false;
  });
}
