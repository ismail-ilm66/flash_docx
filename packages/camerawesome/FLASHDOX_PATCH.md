# camerawesome 2.5.0, patched for Flash Dox (round 11c)

Copied from pub.dev `camerawesome` 2.5.0 (MIT, see LICENSE) without its docs,
example and tests. One change, Android only:

- `CameraXState.kt`: `ImageCapture` uses the size set with
  `CamerawesomePlugin.setPhotoSize` (`photoResolutionSelector()`: the closest
  size at or below it, else above, in the current aspect ratio). In 2.5.0 that
  line was commented out, so photos were always the sensor's largest size.
  Flash Dox takes ~8 MP photos and the full sensor only in HD.

- Round 11d: `CameraAwesomeX.takePhotoWith` and
  `CameraXState.onOrientationChanged` keep the photo and the analysis frames
  at `Surface.ROTATION_0` (portrait). Android's orientation listener is
  unreliable with the phone held flat over a page and turned photos upside
  down; Flash Dox adds how the phone was held from its own tracker.

- Round 11e: `ImageAnalysisBuilder.build` asks for a 4:3 analysis frame
  with a `ResolutionSelector` (sensor frame) instead of
  `setTargetResolution`, which reads its size after the target rotation and
  could give a 16:9 frame next to the 4:3 photo.

- Round 11i, P1-22 (camera black for seconds on opening):
  - `CameraXState.updateLifecycle` skips a rebind when the session would be
    bound exactly as it is (capture mode, analysis on/off, sizes, flash…);
    opening the camera bound it ~6 times, now twice (set-up, analysis on).
    `bindCount` counts real binds.
  - `photoResolutionSelector()` defaults to about 8.5 MP (3366 × 2525
    bound) when Dart sets no photo size, so the app no longer sets it
    (and rebinds) right after the preview starts.
  - `PreparingCameraState._startPhotoMode` has no fixed 500 ms delay.

- Round 11l, P0-44 (6 s freeze on the first camera open after app start):
  - `onAttachedToEngine` starts CameraX when the app starts. Round 11m,
    P0-47: in `FlashDoxCameraWarmup` (new file), on a background thread
    (`getInstance(...).get()` blocks only that thread); it records
    `readyMs` and `cameras`, which the app logs as `camerax_ready`.
  - `setupCamera` waits for the provider with a listener instead of a
    blocking `get()` on the main thread.
  - `FlashDoxCameraWarmup.configure` (called by `configureCameraXLogs`)
    limits CameraX to the first back and front camera
    (`setAvailableCamerasLimiter`); the front one stays for selfies.

- v1.4 B21-4 / B22-1 (focus held like CamScanner): `focusOnPoint` with
  `autoCancelDurationInMillis <= 0` (the app always passes 0) keeps the
  focus where it was set; exposure and white balance are metered at the
  point but stay continuous. B21-4 also locked auto-exposure
  (`CONTROL_AE_LOCK`, `flashDoxAeLock`); B22-1 removed that (later pages
  came out dark and yellow in a dim room). There is no AWB lock.
  iOS (`SingleCameraPreview.m`): `AVCaptureFocusModeAutoFocus` (one scan,
  then held) and `AVCaptureExposureModeContinuousAutoExposure` at the point.

- v1.4 B22-3 (instant shutter): both `ImageCapture.Builder()` places in
  `CameraXState.kt` use `flashDoxCaptureMode()`:
  `CAPTURE_MODE_ZERO_SHUTTER_LAG` where `isZslSupported` and the flash is
  off, else `CAPTURE_MODE_MINIMIZE_LATENCY` (B11-3 had
  `CAPTURE_MODE_MAXIMIZE_QUALITY`).

To update: copy the new version the same way and re-apply the change (search
for "Flash Dox patch").
