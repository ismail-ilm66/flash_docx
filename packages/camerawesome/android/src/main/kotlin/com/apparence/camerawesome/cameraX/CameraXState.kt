package com.apparence.camerawesome.cameraX

import android.annotation.SuppressLint
import android.app.Activity
import android.hardware.camera2.CameraCharacteristics
import android.util.Log
import android.util.Rational
import android.util.Size
import android.view.Surface
import androidx.camera.camera2.internal.compat.CameraCharacteristicsCompat
import androidx.camera.camera2.internal.compat.quirk.CamcorderProfileResolutionQuirk
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.*
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.video.*
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.apparence.camerawesome.CamerawesomePlugin
import com.apparence.camerawesome.models.FlashMode
import com.apparence.camerawesome.sensors.SensorOrientation
import com.apparence.camerawesome.utils.isMultiCamSupported
import io.flutter.plugin.common.EventChannel
import io.flutter.view.TextureRegistry
import java.util.concurrent.Executor

/// Hold the settings of the camera and use cases in this class and
/// call updateLifecycle() to refresh the state
data class CameraXState(
    private var cameraProvider: ProcessCameraProvider,
    val textureEntries: Map<String, TextureRegistry.SurfaceTextureEntry>,
//    var cameraSelector: CameraSelector,
    var sensors: List<PigeonSensor>,
    var imageCaptures: MutableList<ImageCapture> = mutableListOf(),
    var videoCaptures: MutableMap<PigeonSensor, VideoCapture<Recorder>> = mutableMapOf(),
    var previews: MutableList<Preview>? = null,
    var concurrentCamera: ConcurrentCamera? = null,
    var previewCamera: Camera? = null,
    private var currentCaptureMode: CaptureModes,
    var enableAudioRecording: Boolean = true,
    var recordings: MutableList<Recording>? = null,
    var enableImageStream: Boolean = false,
    var photoSize: Size? = null,
    var previewSize: Size? = null,
    var aspectRatio: Int? = null,
    // Rational is used only in ratio 1:1
    var rational: Rational = Rational(3, 4),
    var flashMode: FlashMode = FlashMode.NONE,
    val onStreamReady: (state: CameraXState) -> Unit,
    var mirrorFrontCamera: Boolean = false,
    val videoRecordingQuality: VideoRecordingQuality?,
    val videoOptions: AndroidVideoOptions?,
) : EventChannel.StreamHandler, SensorOrientation {

    var imageAnalysisBuilder: ImageAnalysisBuilder? = null
    private var imageAnalysis: ImageAnalysis? = null

    private val mainCameraInfos: CameraInfo
        @SuppressLint("RestrictedApi") get() {
            if (previewCamera == null && concurrentCamera == null) {
                throw Exception("Trying to access main camera infos before setting the preview")
            }
            return previewCamera?.cameraInfo ?: concurrentCamera?.cameras?.first()?.cameraInfo!!
        }

    private val mainCameraControl: CameraControl
        @SuppressLint("RestrictedApi") get() {
            if (previewCamera == null && concurrentCamera == null) {
                throw Exception("Trying to access main camera control before setting the preview")
            }
            return previewCamera?.cameraControl
                ?: concurrentCamera?.cameras?.first()?.cameraControl!!
        }

    val maxZoomRatio: Double
        @SuppressLint("RestrictedApi") get() = mainCameraInfos.zoomState.value!!.maxZoomRatio.toDouble()


    val minZoomRatio: Double
        get() = mainCameraInfos.zoomState.value!!.minZoomRatio.toDouble()


    val portrait: Boolean
        get() = mainCameraInfos.sensorRotationDegrees % 180 == 0

    fun executor(activity: Activity): Executor {
        return ContextCompat.getMainExecutor(activity)
    }

    /** Flash Dox patch (round 11i, P1-22): what the session was last bound
     *  with. Opening the camera asked for a rebind ~6 times (capture mode,
     *  analysis set-up, analysis start, stream listen…), ~1–2 s each on a
     *  3 GB phone; a request for exactly the bound session is skipped. */
    private var boundWith: List<Any?>? = null

    /** Flash Dox patch: how many times the session was really (re)bound. */
    var bindCount = 0
        private set

    private fun sessionKey(): List<Any?> = listOf(
        sensors.map { listOf(it.position, it.type, it.deviceId) },
        currentCaptureMode,
        // The analysis stream only counts when it is on.
        if (enableImageStream && imageAnalysisBuilder != null) System.identityHashCode(imageAnalysisBuilder) else null,
        photoSize,
        previewSize,
        aspectRatio,
        rational,
        flashMode,
        mirrorFrontCamera,
        videoRecordingQuality,
        enableAudioRecording,
    )

    /** Flash Dox patch (v1.4 B23-5): 4:3, 1440×1080 or the closest above,
     *  then below. */
    private fun flashDoxPreviewSelector(): ResolutionSelector = ResolutionSelector.Builder()
        .setAspectRatioStrategy(
            if (aspectRatio == AspectRatio.RATIO_16_9) AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY
            else AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
        )
        .setResolutionStrategy(
            ResolutionStrategy(Size(1440, 1080), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)
        )
        .build()

    /** Flash Dox patch (v1.4 B23-3/4/7): AF / AE state and preview frames. */
    @androidx.annotation.OptIn(ExperimentalCamera2Interop::class)
    private fun flashDoxWatch(builder: Preview.Builder) {
        try {
            Camera2Interop.Extender(builder).setSessionCaptureCallback(FlashDoxCamState.callback)
        } catch (e: Exception) {
            Log.w(CamerawesomePlugin.TAG, "Flash Dox: no capture callback", e)
        }
    }

    /**
     * Flash Dox patch (v1.5 P1-5): the auto-exposure frame-rate range with
     * the highest floor the camera offers (e.g. 30–30 on the owner's
     * Huawei STK-L21, which otherwise ran at 20 fps and exposed 40–50 ms
     * per photo). The floor caps each exposure (1/30 s at 30 fps); AE raises
     * the ISO instead. Works without manual exposure (MANUAL_SENSOR), which
     * that phone doesn't have. Null when no range has a floor of 24+ or the
     * short shutter is off (Remote Config `short_shutter_enabled`).
     */
    @androidx.annotation.OptIn(ExperimentalCamera2Interop::class)
    @SuppressLint("RestrictedApi")
    private fun flashDoxFpsFloor(selector: CameraSelector): android.util.Range<Int>? {
        if (!FlashDoxShutter.enabled) {
            FlashDoxCamState.fps = "off"
            return null
        }
        return try {
            val info = Camera2CameraInfo.from(cameraProvider.getCameraInfo(selector))
            val ranges = info.getCameraCharacteristic(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            val best = ranges?.filter { it.upper <= 30 }?.maxWithOrNull(compareBy<android.util.Range<Int>>({ it.lower }, { it.upper }))
            if (best == null || best.lower < 24) {
                FlashDoxCamState.fps = "default"
                null
            } else {
                FlashDoxCamState.fps = "${best.lower}-${best.upper}"
                best
            }
        } catch (e: Exception) {
            FlashDoxCamState.fps = "error"
            null
        }
    }

    @androidx.annotation.OptIn(ExperimentalCamera2Interop::class)
    private fun <T> flashDoxApplyFps(builder: androidx.camera.core.ExtendableBuilder<T>, range: android.util.Range<Int>?) {
        if (range == null) return
        try {
            Camera2Interop.Extender(builder).setCaptureRequestOption(android.hardware.camera2.CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, range)
        } catch (e: Exception) {
            Log.w(CamerawesomePlugin.TAG, "Flash Dox: fps range not set", e)
        }
    }

    /** Flash Dox patch (v1.4 B23-5): what each stream actually got. */
    @androidx.annotation.OptIn(ExperimentalCamera2Interop::class)
    @SuppressLint("RestrictedApi")
    private fun flashDoxNoteSizes() {
        fun name(s: Size?) = if (s == null) "?" else "${s.width}x${s.height}"
        try {
            FlashDoxCamState.preview = name(previews?.firstOrNull()?.resolutionInfo?.resolution)
            FlashDoxCamState.capture = name(imageCaptures.firstOrNull()?.resolutionInfo?.resolution)
            FlashDoxCamState.analysis = name(imageAnalysis?.resolutionInfo?.resolution)
            val info = previewCamera?.cameraInfo
            if (info != null) {
                FlashDoxCamState.hwLevel = FlashDoxCamState.hwName(
                    Camera2CameraInfo.from(info).getCameraCharacteristic(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)
                )
            }
        } catch (e: Exception) {
            Log.w(CamerawesomePlugin.TAG, "Flash Dox: sizes", e)
        }
    }

    /// Flash Dox patch (v1.4 B22-3): CAPTURE_MODE_ZERO_SHUTTER_LAG where the
    /// camera supports it and the flash is off (CameraX also falls back by
    /// itself when the flash fires), else CAPTURE_MODE_MINIMIZE_LATENCY.
    /// Replaces B11-3's CAPTURE_MODE_MAXIMIZE_QUALITY (the slowest mode).
    @SuppressLint("UnsafeOptInUsageError", "RestrictedApi")
    private fun flashDoxCaptureMode(selector: CameraSelector): Int {
        return try {
            val info = cameraProvider.getCameraInfo(selector)
            if (info.isZslSupported && flashMode == FlashMode.NONE) {
                FlashDoxCamState.captureMode = "zsl"
                ImageCapture.CAPTURE_MODE_ZERO_SHUTTER_LAG
            } else {
                FlashDoxCamState.captureMode = "min_latency"
                ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY
            }
        } catch (e: Exception) {
            FlashDoxCamState.captureMode = "min_latency"
            ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY
        }
    }

    @SuppressLint("RestrictedApi", "UnsafeOptInUsageError")
    fun updateLifecycle(activity: Activity) {
        val key = sessionKey()
        if (key == boundWith && (previewCamera != null || concurrentCamera != null)) {
            Log.d(CamerawesomePlugin.TAG, "Flash Dox: session unchanged, not rebound")
            return
        }
        bindCount++
        Log.d(CamerawesomePlugin.TAG, "Flash Dox: camera session bound ($bindCount)")
        // Only a session that really bound counts as bound (a failed bind is
        // tried again next time).
        boundWith = null
        bindSession(activity)
        boundWith = key
    }

    @SuppressLint("RestrictedApi", "UnsafeOptInUsageError")
    private fun bindSession(activity: Activity) {
        previews = mutableListOf()
        imageCaptures.clear()
        videoCaptures.clear()
        val resolutionSelector = getResolutionSelector(aspectRatio ?: AspectRatio.RATIO_4_3)
        if (cameraProvider.isMultiCamSupported() && sensors.size > 1) {
            val singleCameraConfigs = mutableListOf<ConcurrentCamera.SingleCameraConfig>()
            var isFirst = true
            for ((index, sensor) in sensors.withIndex()) {
                val useCaseGroupBuilder = UseCaseGroup.Builder()

                val cameraSelector =
                    if (isFirst) CameraSelector.DEFAULT_BACK_CAMERA else CameraSelector.DEFAULT_FRONT_CAMERA
                // TODO Find cameraSelectors based on the sensor and the cameraProvider.availableConcurrentCameraInfos
//                val cameraSelector = CameraSelector.Builder()
//                    .requireLensFacing(if (sensor.position == PigeonSensorPosition.FRONT) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK)
//                    .addCameraFilter(CameraFilter { cameraInfos ->
//                        val list = mutableListOf<CameraInfo>()
//                        cameraInfos.forEach { cameraInfo ->
//                            Camera2CameraInfo.from(cameraInfo).let {
//                                if (it.getPigeonPosition() == sensor.position && (it.getSensorType() == sensor.type || it.getSensorType() == PigeonSensorType.UNKNOWN)) {
//                                    list.add(cameraInfo)
//                                }
//                            }
//                        }
//                        if (list.isEmpty()) {
//                            // If no camera found, only filter based on the sensor position and ignore sensor type
//                            cameraInfos.forEach { cameraInfo ->
//                                Camera2CameraInfo.from(cameraInfo).let {
//                                    if (it.getPigeonPosition() == sensor.position) {
//                                        list.add(cameraInfo)
//                                    }
//                                }
//                            }
//                        }
//                        return@CameraFilter list
//                    })
//                    .build()


                val preview = if (aspectRatio != null) {
                    Preview.Builder().setTargetAspectRatio(aspectRatio!!)
                        .build()
                } else {
                    Preview.Builder().build()
                }

                useCaseGroupBuilder.addUseCase(preview)
                previews!!.add(preview)

                if (currentCaptureMode == CaptureModes.PHOTO) {
                    val imageCapture = ImageCapture.Builder()
//                .setJpegQuality(100)
                        // Flash Dox v1.4 B22-3: the fastest capture (zero
                        // shutter lag where the camera has it, flash off).
                        .setCaptureMode(flashDoxCaptureMode(cameraSelector))
                        .apply {
                            // Flash Dox patch: the photo size set from Dart.
                            val photoSelector = photoResolutionSelector()
                            if (photoSelector != null) {
                                setResolutionSelector(photoSelector)
                            } else if (rational.denominator != rational.numerator) {
                                setResolutionSelector(resolutionSelector)
                            }

                            setFlashMode(
                                if (isFirst) when (flashMode) {
                                    FlashMode.ALWAYS, FlashMode.ON -> ImageCapture.FLASH_MODE_ON
                                    FlashMode.AUTO -> ImageCapture.FLASH_MODE_AUTO
                                    else -> ImageCapture.FLASH_MODE_OFF
                                }
                                else ImageCapture.FLASH_MODE_OFF
                            )
                        }.build()
                    useCaseGroupBuilder.addUseCase(imageCapture)
                    imageCaptures.add(imageCapture)
                } else {
                    val videoCapture = buildVideoCapture(videoOptions)
                    useCaseGroupBuilder.addUseCase(videoCapture)
                    videoCaptures[sensor] = videoCapture
                }
                if (isFirst && enableImageStream && imageAnalysisBuilder != null) {
                    imageAnalysis = imageAnalysisBuilder!!.build()
                    useCaseGroupBuilder.addUseCase(imageAnalysis!!)
                } else {
                    imageAnalysis = null
                }

                isFirst = false
                useCaseGroupBuilder.setViewPort(
                    ViewPort.Builder(rational, Surface.ROTATION_0).build()
                )
                singleCameraConfigs.add(
                    ConcurrentCamera.SingleCameraConfig(
                        cameraSelector,
                        useCaseGroupBuilder.build(), activity as LifecycleOwner,
                    )
                )
            }

            cameraProvider.unbindAll()
            previewCamera = null
            concurrentCamera = cameraProvider.bindToLifecycle(
                singleCameraConfigs
            )
            // Only set flash to the main camera (the first one)
            concurrentCamera!!.cameras.first().cameraControl.enableTorch(flashMode == FlashMode.ALWAYS)
        } else {
            val useCaseGroupBuilder = UseCaseGroup.Builder()
            // Handle single camera
            val cameraSelector =
                if (sensors.first().position == PigeonSensorPosition.FRONT) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
            val fpsFloor = flashDoxFpsFloor(cameraSelector)
            // Preview
            if (currentCaptureMode != CaptureModes.ANALYSIS_ONLY) {
                // Flash Dox patch (v1.4 B23-5): a 4:3 preview of 1440×1080 or
                // more (closest higher, then lower), and (B23-3/4/7) the
                // preview's capture results read by FlashDoxCamState.
                val previewBuilder = Preview.Builder()
                    .setResolutionSelector(flashDoxPreviewSelector())
                flashDoxWatch(previewBuilder)
                flashDoxApplyFps(previewBuilder, fpsFloor)
                previews!!.add(previewBuilder.build())

                previews!!.first().setSurfaceProvider(
                    surfaceProvider(executor(activity), sensors.first().deviceId ?: "0")
                )
                useCaseGroupBuilder.addUseCase(previews!!.first())
            }

            if (currentCaptureMode == CaptureModes.PHOTO) {
                val imageCapture = ImageCapture.Builder()
//                .setJpegQuality(100)
                        // Flash Dox v1.4 B22-3: the fastest capture (zero
                        // shutter lag where the camera has it, flash off).
                        .setCaptureMode(flashDoxCaptureMode(cameraSelector))
                    .apply {
                        // Flash Dox patch: the photo size set from Dart (it was
                        // commented out, so photos were always the largest).
                        val photoSelector = photoResolutionSelector()
                        if (photoSelector != null) {
                            setResolutionSelector(photoSelector)
                        } else if (rational.denominator != rational.numerator) {
                            setResolutionSelector(resolutionSelector)
                        }
                        setFlashMode(
                            when (flashMode) {
                                FlashMode.ALWAYS, FlashMode.ON -> ImageCapture.FLASH_MODE_ON
                                FlashMode.AUTO -> ImageCapture.FLASH_MODE_AUTO
                                else -> ImageCapture.FLASH_MODE_OFF
                            }
                        )
                        flashDoxApplyFps(this, fpsFloor)
                    }.build()
                useCaseGroupBuilder.addUseCase(imageCapture)
                imageCaptures.add(imageCapture)
            } else if (currentCaptureMode == CaptureModes.VIDEO) {
                val videoCapture = buildVideoCapture(videoOptions)
                useCaseGroupBuilder.addUseCase(videoCapture)
                videoCaptures[sensors.first()] = videoCapture
            }


            val addAnalysisUseCase = enableImageStream && imageAnalysisBuilder != null
            val cameraLevel = CameraCapabilities.getCameraLevel(
                cameraSelector, cameraProvider
            )
            cameraProvider.unbindAll()
            if (addAnalysisUseCase) {
                if (currentCaptureMode == CaptureModes.VIDEO && cameraLevel < CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_3) {
                    Log.w(
                        CamerawesomePlugin.TAG,
                        "Trying to bind too many use cases for this device (level $cameraLevel), ignoring image analysis"
                    )
                } else {
                    imageAnalysis = imageAnalysisBuilder!!.build()
                    useCaseGroupBuilder.addUseCase(imageAnalysis!!)

                }
            } else {
                imageAnalysis = null
            }
            // TODO Orientation might be wrong, to be verified
            useCaseGroupBuilder.setViewPort(ViewPort.Builder(rational, Surface.ROTATION_0).build())
                .build()

            concurrentCamera = null
            FlashDoxCamState.reset()
            previewCamera = cameraProvider.bindToLifecycle(
                activity as LifecycleOwner,
                cameraSelector,
                useCaseGroupBuilder.build(),
            )
            previewCamera!!.cameraControl.enableTorch(flashMode == FlashMode.ALWAYS)
            flashDoxNoteSizes()
        }
    }

    /** Flash Dox patch: [photoSize] as the photo's target (the closest
     *  size at or below it, else above), in the current aspect ratio. */
    private fun photoResolutionSelector(): ResolutionSelector? {
        // Round 11i, P1-22: until Dart sets one (HD), about 8.5 MP from the
        // first bind, so the session isn't bound again to change it.
        val size = photoSize ?: Size(3366, 2525)
        val bound = Size(maxOf(size.width, size.height), minOf(size.width, size.height))
        return ResolutionSelector.Builder()
            .setAspectRatioStrategy(
                if (aspectRatio == AspectRatio.RATIO_16_9) AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY
                else AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
            )
            .setResolutionStrategy(
                ResolutionStrategy(bound, ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER)
            )
            .build()
    }

    private fun getResolutionSelector(aspectRatio: Int): ResolutionSelector {
        val resolutionStrategy = when (aspectRatio) {
            AspectRatio.RATIO_16_9 -> ResolutionStrategy.HIGHEST_AVAILABLE_STRATEGY
            AspectRatio.RATIO_4_3 -> ResolutionStrategy.HIGHEST_AVAILABLE_STRATEGY
            else -> ResolutionStrategy.HIGHEST_AVAILABLE_STRATEGY
        }

        return ResolutionSelector.Builder()
            .setAspectRatioStrategy(
                when (aspectRatio) {
                    AspectRatio.RATIO_16_9 -> AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY
                    AspectRatio.RATIO_4_3 -> AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
                    else -> AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
                }
            )
            .setResolutionStrategy(resolutionStrategy)
            .build()
    }

    private fun buildVideoCapture(videoOptions: AndroidVideoOptions?): VideoCapture<Recorder> {
        val recorderBuilder = Recorder.Builder()
        // Aspect ratio is handled by the setViewPort on the UseCaseGroup
        if (videoRecordingQuality != null) {
            val quality = when (videoRecordingQuality) {
                VideoRecordingQuality.LOWEST -> Quality.LOWEST
                VideoRecordingQuality.SD -> Quality.SD
                VideoRecordingQuality.HD -> Quality.HD
                VideoRecordingQuality.FHD -> Quality.FHD
                VideoRecordingQuality.UHD -> Quality.UHD
                else -> Quality.HIGHEST
            }
            recorderBuilder.setQualitySelector(
                QualitySelector.from(
                    quality,
                    if (videoOptions?.fallbackStrategy == QualityFallbackStrategy.LOWER) FallbackStrategy.lowerQualityOrHigherThan(
                        quality
                    )
                    else FallbackStrategy.higherQualityOrLowerThan(quality)
                )
            )
        }
        if (videoOptions?.bitrate != null) {
            recorderBuilder.setTargetVideoEncodingBitRate(videoOptions.bitrate.toInt())
        }
        val recorder = recorderBuilder.build()
        return VideoCapture.Builder<Recorder>(recorder)
            .setMirrorMode(if (mirrorFrontCamera) MirrorMode.MIRROR_MODE_ON_FRONT_ONLY else MirrorMode.MIRROR_MODE_OFF)
            .build()
    }

    @SuppressLint("RestrictedApi")
    private fun surfaceProvider(executor: Executor, cameraId: String): Preview.SurfaceProvider {
//        Log.d("SurfaceProviderCamX", "Creating surface provider for $cameraId")
        return Preview.SurfaceProvider { request: SurfaceRequest ->
            val resolution = request.resolution
            //Log.d("CameraX", "surfaceProvider -> Preview size: width=${resolution.width}, height=${resolution.height}")
            val texture = textureEntries[cameraId]!!.surfaceTexture()
            texture.setDefaultBufferSize(resolution.width, resolution.height)
            val surface = Surface(texture)
            request.provideSurface(surface, executor) {
//                Log.d("CameraX", "Surface request result: ${it.resultCode}")
                surface.release()
            }
        }
    }

    fun setLinearZoom(zoom: Float) {
        mainCameraControl.setLinearZoom(zoom)
    }

    fun startFocusAndMetering(autoFocusAction: FocusMeteringAction) {
        mainCameraControl.startFocusAndMetering(autoFocusAction)
    }

    fun setCaptureMode(captureMode: CaptureModes) {
        currentCaptureMode = captureMode
        when (currentCaptureMode) {
            CaptureModes.PHOTO -> {
                // Release video related stuff
                videoCaptures.clear()
                recordings?.forEach { it.close() }
                recordings = null

            }

            CaptureModes.VIDEO -> {
                // Release photo related stuff
                imageCaptures.clear()
            }

            else -> {
                // Preview and analysis only modes

                // Release video related stuff
                videoCaptures.clear()
                recordings?.forEach { it.close() }
                recordings = null

                // Release photo related stuff
                imageCaptures.clear()
            }
        }
    }

    @SuppressLint("RestrictedApi", "UnsafeOptInUsageError")
    fun previewSizes(): List<Size> {
        val characteristics = CameraCharacteristicsCompat.toCameraCharacteristicsCompat(
            Camera2CameraInfo.extractCameraCharacteristics(mainCameraInfos),
            Camera2CameraInfo.from(mainCameraInfos).cameraId
        )
        return CamcorderProfileResolutionQuirk(characteristics).supportedResolutions
    }

    fun qualityAvailableSizes(): List<String> {
        val supportedQualities = QualitySelector.getSupportedQualities(mainCameraInfos)
        return supportedQualities.map {
            when (it) {
                Quality.UHD -> {
                    "UHD"
                }

                Quality.HIGHEST -> {
                    "HIGHEST"
                }

                Quality.FHD -> {
                    "FHD"
                }

                Quality.HD -> {
                    "HD"
                }

                Quality.LOWEST -> {
                    "LOWEST"
                }

                Quality.SD -> {
                    "SD"
                }

                else -> {
                    "unknown"
                }
            }
        }
    }

    fun stop() {
        boundWith = null
        cameraProvider.unbindAll()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        val previous = imageAnalysisBuilder?.previewStreamSink
        imageAnalysisBuilder?.previewStreamSink = events
        if (previous == null && events != null) {
            onStreamReady(this)
        }
    }

    override fun onCancel(arguments: Any?) {
        this.imageAnalysisBuilder?.previewStreamSink?.endOfStream()
        this.imageAnalysisBuilder?.previewStreamSink = null
    }

    override fun onOrientationChanged(orientation: Int) {
        // Flash Dox patch (round 11d): analysis frames stay portrait too, so
        // the live outline is always in the screen's frame.
        imageAnalysis?.targetRotation = Surface.ROTATION_0
    }


    fun updateAspectRatio(newAspectRatio: String) {
        // In CameraX, aspect ratio is an Int. RATIO_4_3 = 0 (default), RATIO_16_9 = 1
        aspectRatio = if (newAspectRatio == "RATIO_16_9") 1 else 0
        rational = when (newAspectRatio) {
            "RATIO_16_9" -> Rational(9, 16)
            "RATIO_1_1" -> Rational(1, 1)
            else -> Rational(3, 4)
        }
    }
}