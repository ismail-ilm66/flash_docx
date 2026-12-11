# Release checklist

Placeholders to replace before a store release.

| Item | Where |
|---|---|
| App ID | final: `com.swtnoa.flashdox` (2026-11-09) in `android/app/build.gradle.kts`, `ios/Runner.xcodeproj`, `core/constants/app_info.dart` |
| Privacy / FAQ / store URLs | privacy and FAQ done: `site/` published to GitHub Pages (`site/README.md`), `siteUrl` in `core/constants/app_info.dart`; App Store URL still a placeholder |
| Firebase and AdMob | Configure the matching Android project, app, banner unit and rewarded unit using the steps below. |
| App icon | round 11 (option C: scan corners + page with a bolt): sources in `assets/icon/`, regenerate with `dart run flutter_launcher_icons` (then put `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS` back to `YES` in `ios/Runner.xcodeproj/project.pbxproj`: the tool writes an invalid value). Splash mark `assets/splash/splash_mark_1152.png` (`dart run flutter_native_splash:create`). The owner uploads the new 512 px store icon and feature graphic when v1.1 goes live |
| Design icons | done: the canvas's stroke set is in `assets/icons/`; entries still on Material fallbacks in `shared/widgets/app_icons.dart` have no `asset:` |
| Splash | the in-app splash is drawn from `assets/images/brand_mark.svg`; `assets/splash/splash_icon.png` (native splash) is still a placeholder; replace it and rerun `dart run flutter_native_splash:create` |
| Android signing | wired: `android/key.properties` (gitignored, template in `key.properties.example`) + `android/upload-keystore.jks`; without them release falls back to the debug key with a Gradle warning |
| iOS share-in | needs a Share Extension target in Xcode; Android share-in is done natively in `MainActivity.kt` |

## Historical build notes for the earlier offline release

- **Bundle:** `flutter build appbundle --release -t lib/main_prod.dart --obfuscate --split-debug-info=build/symbols`.
  Keep `build/symbols` for every uploaded version: stack traces can't be read without it.
- **SDK levels:** `targetSdk` comes from Flutter 3.38.9's default, which is 36; `minSdk = 24`.
- **Permissions:** the merged release manifest has only `CAMERA` (plus the app's own
  `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`). `INTERNET` is removed (owner question 6).
- **Logs:** `debugPrint` is a no-op in release (`app/bootstrap.dart`); profile builds keep the
  `[perf]` / `[ingest]` / `[shrink]` / `[smart]` lines for timing runs.
- **OpenCV modules:** `imgproc`, `imgcodecs`, `photo` (`pubspec.yaml` hook config).
- **Size:** an arm64 release APK is 92.9 MB because plugin native libraries ship all ABIs
  (OpenCV 10.5 MB, ML Kit OCR 10.6 MB, Flutter 10.6 MB, app 7.8 MB per arm64 alone).
  Play's per-ABI split of the App Bundle sends a phone only its own ABI, about 45 MB
  uncompressed for arm64. Check the real download size in Play Console › App size.
- **Still the owner's:** back up the upload keystore and its password outside the repo; final
  package name, publishing `site/` to GitHub Pages, store graphics.

## Android update with Firebase and AdMob

1. Enable **Google Analytics for your Firebase project** and register Android package `com.swtnoa.flashdox`. The FlutterFire client configuration for the production project `flashdox` goes in `android/app/google-services.json` (and `ios/Runner/GoogleService-Info.plist`, `lib/firebase_options.dart`). These hold API keys, so they are gitignored: download them from Firebase console → Project settings, or run `flutterfire configure`, on each machine that builds a release. The release variant reads the Android file directly. For emulator testing, register `com.swtnoa.flashdox.dev` in a development project and use `android/app/src/debug/google-services.json`. The development config path is ignored by Git. A debug build with no configuration opens the offline scanner. For a local production-package smoke test before entering AdMob IDs, use `flutter build apk --release -t lib/main_prod.dart` on a test device.
2. The production Analytics property and Android stream are linked. The published Remote Config template (`remoteconfig.template.json`) starts with Boolean parameters `banner_ads_enabled=true`, Number `recent_ad_every=6`, `rewarded_ads_enabled=false`, `high_quality_export_rewarded=false`, `force_update_enabled=false` and Number `min_supported_android_build=0`. `banner_ads_enabled` shows the banner at the bottom of Home; the app's default is also true, so set it to false to stop banner requests. `recent_ad_every` puts a native ad in Recent after the 3rd file and then every N files (at most 3); 0 turns them off. Both rewarded flags must be true to offer video on high-quality export. Enable them first in development. Analytics and crash reports start automatically on Android. Settings → Privacy lets users turn either off. Configure regional consent messages and enable consent mode in AdMob Privacy & messaging before rollout so Google Analytics receives applicable consent choices.
3. In AdMob link the published app, create an adaptive banner unit, a native advanced unit and a rewarded ad unit, and publish the applicable UMP messages under Privacy & messaging. Save a local JSON file outside source control with keys `ADMOB_APP_ID` (the Android app ID containing a tilde) `ADMOB_BANNER_UNIT_ID`, `ADMOB_NATIVE_UNIT_ID` and `ADMOB_REWARDED_UNIT_ID` (the unit IDs containing a slash). The release bundle refuses to build without all four. Use actual IDs for a Play bundle. Debug builds use Google's test IDs.
   ```json
   {
     "ADMOB_APP_ID": "ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY",
     "ADMOB_BANNER_UNIT_ID": "ca-app-pub-XXXXXXXXXXXXXXXX/BBBBBBBBBB",
     "ADMOB_NATIVE_UNIT_ID": "ca-app-pub-XXXXXXXXXXXXXXXX/NNNNNNNNNN",
     "ADMOB_REWARDED_UNIT_ID": "ca-app-pub-XXXXXXXXXXXXXXXX/ZZZZZZZZZZ"
   }
   ```

4. Pick the next version name and an unused build code higher than previous Play uploads. Build with the existing upload key:

   ```sh
   flutter build appbundle --release -t lib/main_prod.dart \
     --dart-define-from-file=/absolute/path/to/admob.json \
     --build-name="$VERSION_NAME" --build-number="$BUILD_CODE" \
     --obfuscate --split-debug-info="build/symbols/$BUILD_CODE"
   firebase crashlytics:symbols:upload --app="$FIREBASE_ANDROID_APP_ID" "build/symbols/$BUILD_CODE"
   ```

   Use Firebase’s Android app ID from Project settings for the symbol upload. Archive the symbols alongside the matching bundle. Verify R8 mapping upload and a readable obfuscated test crash in the internal build.
5. Publish the revised site and the publisher line supplied by AdMob at the developer website host root, then verify the app in AdMob. Complete the listing, Ads, Advertising ID and Data safety changes in Play Console. The legacy build notes above describe the previous release.
6. Internal-track checks require two Play-signed builds from the same testing track. Check current-version access, qualifying update, cancel/retry, ineligible devices, remote disable, offline cold start and drafts. On a fresh test install, verify both services start without a Settings visit. Turn each off separately, relaunch and verify the saved choices. For DebugView, run `adb shell setprop debug.firebase.analytics.app com.swtnoa.flashdox`, relaunch, and complete a scan or export. Restore the debug property to `.none.` afterward. Confirm a readable test crash after relaunch and a test reward on a registered test device. Enable the force-update minimum only after the target release is fully available.

The merged development manifest also includes AdServices permissions, install referrer,
wake lock and WorkManager’s foreground-service permission. Check the final bundle in
App Bundle Explorer and address any Play Console declaration prompts for that artifact.
