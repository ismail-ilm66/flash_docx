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

- v1.4 B23-3 / B23-4 (continuous focus, nothing locked; replaces B21-4 /
  B22-1's held focus): `focusOnPoint` always sets an auto-cancel time
  (3 s when the app passes 0 or less), so after a tap CameraX goes back to
  continuous autofocus (CONTROL_AF_MODE_CONTINUOUS_PICTURE) and its own
  metering. `disableAutoCancel()` is gone: it held the AF and the AE / AWB
  metering spot forever. There is no AE or AWB lock anywhere. iOS
  (`SingleCameraPreview.m`): `AVCaptureFocusModeContinuousAutoFocus` and
  `AVCaptureExposureModeContinuousAutoExposure` at the tapped point, back
  to the centre after 3 s.

- v1.4 B23-3 / B23-4 / B23-5 / B23-7 (`FlashDoxCamState.kt`, read only): a
  session capture callback on the preview (`Camera2Interop.Extender`)
  keeps the last CONTROL_AF_STATE / CONTROL_AE_STATE and counts preview
  frames since the last bind; after the bind it notes the hardware level
  and the preview / capture / analysis sizes, and `flashDoxCaptureMode()`
  notes `zsl` or `min_latency`. Dart reads them on the method channel
  `com.swtnoa.flashdox/camstate` (`state`), registered in
  `CameraAwesomeX.onAttachedToEngine`.

- v1.4 B23-4 / B23-7 (one bind per open): `setupImageAnalysisStream` binds
  the analysis use case at once (whatever `autoStart` says);
  `startAnalysis` returns when it is already bound and `stopAnalysis`
  leaves it bound (Dart just stops listening). Both used to call
  `updateLifecycle`, so every camera open bound the session three times
  (camera, analysis setup, analysis start), each a preview restart and an
  exposure reset. With the stream kept bound, `ImageAnalysisBuilder`
  closes a frame that arrives while Dart isn't listening (it used to return
  without closing it, which stalls CameraX's analyzer), and start / stop
  release a frame still waiting for Dart's "done".

- v1.4 B23-5 (preview size): the single-camera preview asks for 4:3,
  1440×1080 or more (`ResolutionStrategy(1440×1080,
  FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)`, `flashDoxPreviewSelector()`).

- v1.4 B22-3 (instant shutter): both `ImageCapture.Builder()` places in
  `CameraXState.kt` use `flashDoxCaptureMode()`:
  `CAPTURE_MODE_ZERO_SHUTTER_LAG` where `isZslSupported` and the flash is
  off, else `CAPTURE_MODE_MINIMIZE_LATENCY` (B11-3 had
  `CAPTURE_MODE_MAXIMIZE_QUALITY`).

To update: copy the new version the same way and re-apply the change (search
for "Flash Dox patch").
