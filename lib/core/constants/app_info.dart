abstract final class AppInfo {
  static const String name = 'Flash Dox';

  /// Publisher wordmark shown on the splash and in Settings.
  static const String publisher = 'SWTNOA';

  /// v1.4 B23-8: which internal build this is, shown in Settings › About
  /// ("1.0.4 (20 · b2.3)") so the owner knows what he's testing. Empty for
  /// a store release.
  static const String buildLabel = 'b2.4.20';
  static const String androidPackage = 'com.swtnoa.flashdox';
  static const String iosBundleId = 'com.swtnoa.flashdox';

  /// GitHub Pages, from `site/` in this repo (see site/README.md).
  static const String siteUrl = 'https://flashdox.web.app';
  static const String privacyPolicyUrl = '$siteUrl/privacy.html';
  static const String faqUrl = '$siteUrl/faq.html';
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=$androidPackage';
  static const String appStoreUrl = 'https://apps.apple.com/app/id0000000000';

  /// v1.4 R3, V14-I: the support address on the Play listing (Store
  /// settings › Contact details). Remote Config `support_email` replaces it.
  static const String supportEmail = 'ilm68265@gmail.com';
}
