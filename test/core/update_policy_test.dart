import 'package:flash_dox/core/services/deferred_open.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an incoming file and shortcut survive the Play restart until consumed', () async {
    SharedPreferences.setMockInitialValues({});
    await DeferredOpen.storeShortcut('scan_id');
    await DeferredOpen.storeImages(['a']);
    await DeferredOpen.storeImages(['b']);
    await DeferredOpen.storePdf((merge: false, files: [(name: 'Example', path: '/cache/example', error: null)]));
    expect(await DeferredOpen.takeImages(), ['a', 'b']);
    expect(await DeferredOpen.takeImages(), isEmpty);
    expect((await DeferredOpen.takePdf())?.files.single.path, '/cache/example');
    expect(await DeferredOpen.takePdf(), isNull);
    expect(await DeferredOpen.takeShortcut(), 'scan_id');
    expect(await DeferredOpen.takeShortcut(), isNull);
  });

  test('only enforce a minimum Play can deliver to an older installation', () {
    expect(
      requiresPlayUpdate(installed: 9, minimum: 10, available: 11),
      isTrue,
    );
    for (final input in [
      (9, 10, 9),
      (10, 10, 11),
      (11, 10, 12),
      (0, 10, 11),
      (9, 0, 11),
    ]) {
      expect(
        requiresPlayUpdate(
          installed: input.$1,
          minimum: input.$2,
          available: input.$3,
        ),
        isFalse,
      );
    }
  });
}
