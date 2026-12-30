package com.apparence.camerawesome.cameraX

import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Flash Dox patch (v1.4 B23-3 / B23-4 / B23-5 / B23-7): what the camera is
 * doing, read from the preview's capture results, for Dart on
 * `com.swtnoa.flashdox/camstate` (method `state`). Read only: nothing here
 * sets focus, exposure or white balance.
 *
 * - `af` / `ae`: the last CONTROL_AF_STATE / CONTROL_AE_STATE (B23-3: the
 *   shutter waits up to 300 ms while the lens is in PASSIVE_SCAN; B23-4: the
 *   preview fades in once AE has CONVERGED).
 * - `frames` / `first_frame_ms`: preview frames since the last bind and how
 *   long the first took (B23-7: "the camera is live" is a preview frame,
 *   not an analysis frame).
 * - `hw`, `preview`, `capture`, `analysis`, `capture_mode`: B23-5's log.
 *
 * AF / AE changes (and the first preview frame) are also pushed on the
 * event channel `com.swtnoa.flashdox/camstate/events`, so the shutter never
 * waits for a round trip to read them.
 */
object FlashDoxCamState {
    @Volatile var afState: Int = -1
    @Volatile var aeState: Int = -1
    @Volatile var frames: Long = 0
    @Volatile private var boundAt: Long = SystemClock.elapsedRealtime()
    @Volatile var firstFrameMs: Long = -1
    @Volatile var hwLevel: String = "?"
    @Volatile var preview: String = "?"
    @Volatile var capture: String = "?"
    @Volatile var analysis: String = "?"
    @Volatile var captureMode: String = "?"

    /** v1.5 P1-5: the AE frame-rate floor set at bind (`30-30`, `default`, `off`). */
    @Volatile var fps: String = "?"

    /** v1.5 P1-5: the preview's SENSOR_EXPOSURE_TIME / SENSOR_SENSITIVITY. */
    @Volatile var exposureNs: Long = -1
    @Volatile var iso: Int = -1

    /**
     * The last exposure / ISO chosen by auto-exposure (frames with AE on):
     * a shot queued right after a short-shutter shot plans from these, not
     * from the manual frames still coming out.
     */
    @Volatile var aeExposureNs: Long = -1
    @Volatile var aeIso: Int = -1

    /**
     * v1.5 P1-5, the last photo: native takePhoto() call → exposure start
     * (CameraX onCaptureStarted) and → file saved, the short-shutter plan,
     * and the exposure / ISO the frames had at exposure start.
     */
    @Volatile var shotStartMs: Long = -1
    @Volatile var shotSavedMs: Long = -1
    @Volatile var shotShort: String = "-"
    @Volatile var shotExpUs: Long = -1
    @Volatile var shotIso: Int = -1
    @Volatile var shotWaitMs: Long = 0

    /** A new session is about to be bound: its frames count from now. */
    fun reset() {
        afState = -1
        aeState = -1
        frames = 0
        firstFrameMs = -1
        boundAt = SystemClock.elapsedRealtime()
    }

    private val main = Handler(Looper.getMainLooper())
    @Volatile private var sink: EventChannel.EventSink? = null

    private fun push() {
        val m = toMap()
        main.post { sink?.success(m) }
    }

    val callback = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(
            session: CameraCaptureSession,
            request: CaptureRequest,
            result: TotalCaptureResult,
        ) {
            var changed = false
            result.get(CaptureResult.CONTROL_AF_STATE)?.let { if (it != afState) { afState = it; changed = true } }
            result.get(CaptureResult.CONTROL_AE_STATE)?.let { if (it != aeState) { aeState = it; changed = true } }
            result.get(CaptureResult.SENSOR_EXPOSURE_TIME)?.let { exposureNs = it }
            result.get(CaptureResult.SENSOR_SENSITIVITY)?.let { iso = it }
            if (result.get(CaptureResult.CONTROL_AE_MODE) != CaptureResult.CONTROL_AE_MODE_OFF) {
                aeExposureNs = exposureNs
                aeIso = iso
            }
            if (frames == 0L) {
                firstFrameMs = SystemClock.elapsedRealtime() - boundAt
                changed = true
            }
            frames++
            if (changed && sink != null) push()
        }
    }

    fun hwName(level: Int?): String = when (level) {
        CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY -> "LEGACY"
        CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED -> "LIMITED"
        CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_FULL -> "FULL"
        CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> "LEVEL_3"
        CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_EXTERNAL -> "EXTERNAL"
        else -> "?"
    }

    private fun afName(s: Int): String = when (s) {
        CameraMetadata.CONTROL_AF_STATE_INACTIVE -> "inactive"
        CameraMetadata.CONTROL_AF_STATE_PASSIVE_SCAN -> "passive_scan"
        CameraMetadata.CONTROL_AF_STATE_PASSIVE_FOCUSED -> "passive_focused"
        CameraMetadata.CONTROL_AF_STATE_PASSIVE_UNFOCUSED -> "passive_unfocused"
        CameraMetadata.CONTROL_AF_STATE_ACTIVE_SCAN -> "active_scan"
        CameraMetadata.CONTROL_AF_STATE_FOCUSED_LOCKED -> "focused_locked"
        CameraMetadata.CONTROL_AF_STATE_NOT_FOCUSED_LOCKED -> "not_focused_locked"
        else -> "none"
    }

    private fun aeName(s: Int): String = when (s) {
        CameraMetadata.CONTROL_AE_STATE_INACTIVE -> "inactive"
        CameraMetadata.CONTROL_AE_STATE_SEARCHING -> "searching"
        CameraMetadata.CONTROL_AE_STATE_CONVERGED -> "converged"
        CameraMetadata.CONTROL_AE_STATE_LOCKED -> "locked"
        CameraMetadata.CONTROL_AE_STATE_FLASH_REQUIRED -> "flash_required"
        CameraMetadata.CONTROL_AE_STATE_PRECAPTURE -> "precapture"
        else -> "none"
    }

    fun toMap(): Map<String, Any> = mapOf(
        "af" to afName(afState),
        "ae" to aeName(aeState),
        "frames" to frames,
        "first_frame_ms" to firstFrameMs,
        "hw" to hwLevel,
        "preview" to preview,
        "capture" to capture,
        "analysis" to analysis,
        "capture_mode" to captureMode,
        "fps" to fps,
        "exp_us" to if (exposureNs > 0) exposureNs / 1000 else -1L,
        "iso" to iso,
        "shot_start_ms" to shotStartMs,
        "shot_saved_ms" to shotSavedMs,
        "shot_short" to shotShort,
        "shot_exp_us" to shotExpUs,
        "shot_iso" to shotIso,
        "shot_wait_ms" to shotWaitMs,
        "short_shutter" to FlashDoxShutter.enabled,
    )

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.swtnoa.flashdox/camstate").setMethodCallHandler { call, result ->
            when (call.method) {
                "state" -> result.success(toMap())
                // v1.5 P1-5: Remote Config `short_shutter_enabled`.
                "setShortShutter" -> {
                    FlashDoxShutter.enabled = call.arguments as? Boolean ?: true
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "com.swtnoa.flashdox/camstate/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
                push()
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
    }
}
