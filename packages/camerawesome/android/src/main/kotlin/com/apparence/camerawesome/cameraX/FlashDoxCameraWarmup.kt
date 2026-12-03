package com.apparence.camerawesome.cameraX

import android.annotation.SuppressLint
import android.content.Context
import android.os.SystemClock
import android.util.Log
import androidx.camera.camera2.Camera2Config
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraXConfig
import androidx.camera.lifecycle.ProcessCameraProvider
import java.util.concurrent.Executors

/**
 * Flash Dox patch (round 11m, P0-47): CameraX's cold start (~7 s on a slow
 * phone) runs on a background thread at app start, never on Android's main
 * thread. The camera screen's set-up then finds it ready.
 */
object FlashDoxCameraWarmup {
    /** ms the warm-up took, or -1 while it runs. */
    @Volatile
    var readyMs: Long = -1
        private set

    /** Cameras CameraX set up (the limiter keeps the main back and front). */
    @Volatile
    var cameras: Int = -1
        private set

    @Volatile
    private var started = false

    /** The first back and the first front camera only. */
    @SuppressLint("UnsafeOptInUsageError")
    private val mainCameras: CameraSelector = CameraSelector.Builder()
        .addCameraFilter { infos ->
            listOfNotNull(
                infos.firstOrNull { it.lensFacing == CameraSelector.LENS_FACING_BACK },
                infos.firstOrNull { it.lensFacing == CameraSelector.LENS_FACING_FRONT },
            ).ifEmpty { infos }
        }
        .build()

    /** CameraX's config, once (later calls are ignored by CameraX). */
    @SuppressLint("UnsafeOptInUsageError")
    fun configure() {
        try {
            ProcessCameraProvider.configureInstance(
                CameraXConfig.Builder.fromConfig(Camera2Config.defaultConfig())
                    .setMinimumLoggingLevel(Log.ERROR)
                    .setAvailableCamerasLimiter(mainCameras)
                    .build()
            )
        } catch (e: IllegalStateException) {
            // Already configured.
        }
    }

    fun start(context: Context) {
        if (started) return
        started = true
        val app = context.applicationContext
        Executors.newSingleThreadExecutor().execute {
            val t0 = SystemClock.elapsedRealtime()
            try {
                configure()
                // Blocks this background thread only.
                val provider = ProcessCameraProvider.getInstance(app).get()
                cameras = provider.availableCameraInfos.size
            } catch (e: Exception) {
                Log.e("FlashDox", "CameraX warm-up failed", e)
            }
            readyMs = SystemClock.elapsedRealtime() - t0
        }
    }
}
