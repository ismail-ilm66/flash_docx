package com.apparence.camerawesome.cameraX

import android.annotation.SuppressLint
import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.os.SystemClock
import android.util.Log
import androidx.camera.camera2.interop.Camera2CameraControl
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.CaptureRequestOptions
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.core.content.ContextCompat
import com.apparence.camerawesome.CamerawesomePlugin
import com.apparence.camerawesome.models.FlashMode
import com.google.common.util.concurrent.ListenableFuture
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/**
 * Flash Dox patch (v1.5, owner's fix list of 30 Dec, P1-5): a short
 * shutter for the photo.
 *
 * Indoors, auto-exposure sits at the frame-rate limit: the owner's photos
 * were all 1/33 s at ISO ~190, long enough for the tap and the hand to
 * smear the text. When AE has chosen slower than 1/50 s (flash off, and the
 * camera allows manual exposure), the shot is taken at ~1/60 s with the ISO
 * raised to keep the same brightness (at most ISO 800): exposure × ISO is
 * unchanged. The shutter waits until the preview frames show the new
 * exposure (at most 200 ms, which also lets the tap's shake die down),
 * takes the photo, then hands exposure back to AE.
 *
 * Remote Config `short_shutter_enabled` (Dart sends it with
 * `setShortShutter`) turns it off.
 */
object FlashDoxShutter {
    @Volatile var enabled: Boolean = true

    /** AE slower than this (1/50 s): the shot is shortened. */
    private const val SLOWER_THAN_NS = 20_000_000L

    /** The shot's exposure (1/60 s), if the ISO allows it. */
    private const val TARGET_NS = 16_666_667L
    private const val MAX_ISO = 800

    /** Frame duration under manual exposure: the preview keeps 30 fps. */
    private const val FRAME_NS = 33_333_333L
    private const val MAX_WAIT_MS = 200L

    /** What [before] did, for the `[FD-CAM]` shot line. */
    data class Plan(val state: String, val expNs: Long = 0, val iso: Int = 0, val waitMs: Long = 0) {
        val applied get() = state == "on"
    }

    @androidx.annotation.OptIn(ExperimentalCamera2Interop::class)
    @SuppressLint("RestrictedApi")
    suspend fun before(state: CameraXState, ctx: Context): Plan {
        if (!enabled) return Plan("off")
        if (state.flashMode != FlashMode.NONE) return Plan("flash")
        // Zero-shutter-lag takes a frame from its ring buffer, and CameraX
        // keeps only frames whose AE has CONVERGED: with AE off none would
        // qualify and the photo would be an older, slow frame. ZSL already
        // has the shortest delay; it keeps its own exposure.
        if (FlashDoxCamState.captureMode == "zsl") return Plan("zsl")
        val camera = state.previewCamera ?: return Plan("no_camera")
        val exp = FlashDoxCamState.aeExposureNs
        val iso = FlashDoxCamState.aeIso
        if (exp <= 0 || iso <= 0) return Plan("no_ae")
        if (exp <= SLOWER_THAN_NS) return Plan("fast_enough")
        var set = false
        var ctrlRef: Camera2CameraControl? = null
        return try {
            val info = Camera2CameraInfo.from(camera.cameraInfo)
            val caps = info.getCameraCharacteristic(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)
            if (caps == null || !caps.contains(CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR)) {
                return Plan("no_manual")
            }
            val isoRange = info.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)
                ?: return Plan("no_manual")
            val expRange = info.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
                ?: return Plan("no_manual")
            val light = exp.toDouble() * iso
            val newIso = ceil(light / TARGET_NS).toInt()
                .coerceIn(isoRange.lower, max(isoRange.lower, min(isoRange.upper, MAX_ISO)))
            val newExp = (light / newIso).toLong().coerceIn(expRange.lower, expRange.upper)
            // Less than 15 % shorter: not worth leaving AE for.
            if (newExp > exp * 0.85) return Plan("no_gain")
            val opts = CaptureRequestOptions.Builder()
                .setCaptureRequestOption(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_OFF)
                .setCaptureRequestOption(CaptureRequest.SENSOR_EXPOSURE_TIME, newExp)
                .setCaptureRequestOption(CaptureRequest.SENSOR_SENSITIVITY, newIso)
                .setCaptureRequestOption(CaptureRequest.SENSOR_FRAME_DURATION, max(newExp, FRAME_NS))
                .build()
            val started = SystemClock.elapsedRealtime()
            val ctrl = Camera2CameraControl.from(camera.cameraControl)
            ctrlRef = ctrl
            set = true
            awaitDone(ctrl.setCaptureRequestOptions(opts), ctx)
            // The frames show the new exposure (within 15 %), or 200 ms passed.
            withTimeoutOrNull(MAX_WAIT_MS) {
                while (kotlin.math.abs(FlashDoxCamState.exposureNs - newExp) > newExp * 0.15) delay(8)
            }
            Plan("on", newExp, newIso, SystemClock.elapsedRealtime() - started)
        } catch (e: Throwable) {
            // Never left in manual exposure: anything after the options were
            // set (a timeout, a cancelled shot) hands exposure back to AE.
            if (set) {
                try { ctrlRef?.clearCaptureRequestOptions() } catch (_: Exception) {}
            }
            if (e is kotlinx.coroutines.CancellationException) throw e
            Log.w(CamerawesomePlugin.TAG, "Flash Dox: short shutter not set", e)
            Plan("error")
        }
    }

    /** Exposure back to AE after the shot (only when [before] took it). */
    @androidx.annotation.OptIn(ExperimentalCamera2Interop::class)
    fun after(state: CameraXState, plan: Plan) {
        if (!plan.applied) return
        try {
            val camera = state.previewCamera ?: return
            Camera2CameraControl.from(camera.cameraControl).clearCaptureRequestOptions()
        } catch (e: Exception) {
            Log.w(CamerawesomePlugin.TAG, "Flash Dox: short shutter not cleared", e)
        }
    }

    private suspend fun awaitDone(f: ListenableFuture<Void>, ctx: Context) {
        withTimeoutOrNull(300) {
            suspendCancellableCoroutine { c ->
                f.addListener({ if (c.isActive) c.resume(Unit) }, ContextCompat.getMainExecutor(ctx))
            }
        }
    }
}
