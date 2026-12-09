import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Update 2, U2-20: the launcher shortcuts (long-press the app icon): Scan
/// document, Scan ID card, Import photos.
abstract final class ShortcutService {
  static const _channel = MethodChannel('com.swtnoa.flashdox/shortcuts');

  static const scanDocument = 'scan_document';
  static const scanId = 'scan_id';
  static const importPhotos = 'import_photos';

  /// Home starts the photo picker when this goes up (it may not be built yet:
  /// it checks [importPending] when it starts).
  static final importRequests = ValueNotifier<int>(0);
  static bool importPending = false;

  /// The shortcut the app was started with (asked once), or null.
  static Future<String?> initial() async {
    try {
      return await _channel.invokeMethod<String>('initial');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// [onOpen] for a shortcut tapped while the app is running.
  static void listen(void Function(String id) onOpen) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open' && call.arguments is String) onOpen(call.arguments as String);
    });
  }

  static void requestImport() {
    importPending = true;
    importRequests.value++;
  }
}
