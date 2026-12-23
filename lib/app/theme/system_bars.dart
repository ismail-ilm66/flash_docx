import 'package:flutter/services.dart';

/// v1.4 B1-3: edge-to-edge on every Android version (Android 15+ forces it
/// with targetSdk 35). The bars are transparent from the Android theme;
/// only the icon colours are set here. No bar colours: Android 15+ ignores
/// them, and Play lists the calls as deprecated.
abstract final class SystemBars {
  /// Light icons, for dark screens.
  static const light = SystemUiOverlayStyle(
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarIconBrightness: Brightness.light,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarContrastEnforced: false,
  );

  /// Dark icons, for light screens.
  static const dark = SystemUiOverlayStyle(
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarContrastEnforced: false,
  );
}
