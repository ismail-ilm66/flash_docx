package com.swtnoa.flashdox

import android.app.Application
import com.apparence.camerawesome.cameraX.FlashDoxCameraWarmup

/// Round 11n, P1-30: CameraX's cold start begins with the app process, on a
/// background thread, so it is mostly done before Home's first frame.
class FlashDoxApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        FlashDoxCameraWarmup.start(this)
    }
}
