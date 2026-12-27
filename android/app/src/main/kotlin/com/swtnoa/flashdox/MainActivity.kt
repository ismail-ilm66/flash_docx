package com.swtnoa.flashdox

import android.Manifest
import android.app.ActivityManager
import android.app.UiModeManager
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.StatFs
import android.provider.MediaStore
import android.util.Log
import com.swtnoa.flashdox.pdf.PdfEngine
import com.swtnoa.flashdox.pdf.PdfFiles
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/// Receives images shared *into* Flash Dox from other apps (ACTION_SEND /
/// ACTION_SEND_MULTIPLE with image/*), copies them into the cache dir and hands
/// the file paths to Dart over a MethodChannel (initial intent) and an
/// EventChannel (intents that arrive while the app is already running).
class MainActivity : FlutterActivity() {
    private val methodChannelName = "com.swtnoa.flashdox/share_in"
    private val eventChannelName = "com.swtnoa.flashdox/share_in/events"

    private var pendingPaths: List<String>? = null

    /// Update 2, U2-20: a launcher shortcut the app was opened with.
    private var pendingShortcut: String? = null
    private var shortcutChannel: MethodChannel? = null
    private var eventSink: EventChannel.EventSink? = null

    /// Update 2, U2-01 / U2-05 / U2-06: the PDF engine, and PDFs coming in
    /// (the picker, "Open with", Share).
    private var pdfEngine: PdfEngine? = null
    private val pdfFiles by lazy { PdfFiles(this) }

    /// A save waiting for the storage permission (Android 9 and below).
    private var pendingSave: Pair<MethodChannel.Result, () -> Unit>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val engine = PdfEngine(applicationContext).also { pdfEngine = it }
        engine.warmUp()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/pdf")
            .setMethodCallHandler { call, result -> engine.handle(call, result) }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/pdf_progress")
            .setStreamHandler(engine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/pdf_files").also {
            it.setMethodCallHandler { call, result -> pdfFiles.handle(call, result) }
            pdfFiles.attach(it)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialShare" -> {
                        result.success(pendingPaths ?: emptyList<String>())
                        pendingPaths = null
                    }
                    else -> result.notImplemented()
                }
            }
        // Free storage for the camera's low-space warning (round 3, P0-C).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "freeBytes" -> try {
                        result.success(StatFs(filesDir.path).availableBytes)
                    } catch (e: Exception) {
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Update 2, U2-20: launcher shortcuts. Cold start: Dart asks for
        // the one the app was opened with; later ones are sent to Dart.
        shortcutChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/shortcuts").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "initial" -> {
                        result.success(pendingShortcut)
                        pendingShortcut = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
        // Update 2, U2-19: files straight into WhatsApp's chat picker.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/apps")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "whatsapp" -> result.success(whatsAppPackage())
                    "sendTo" -> try {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        val pkg = call.argument<String>("package")
                        val mime = call.argument<String>("mime") ?: "application/pdf"
                        val uris = ArrayList(paths.map {
                            androidx.core.content.FileProvider.getUriForFile(this, "$packageName.fileprovider", File(it))
                        })
                        val intent = if (uris.size == 1) {
                            Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
                        } else {
                            Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                        }
                        intent.type = mime
                        if (pkg != null) intent.setPackage(pkg)
                        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("send_failed", e.message, null)
                    }
                    // v1.4 R3, V14-G / V14-I: is there an email app; files
                    // (or none) into one; the phone, for feedback.
                    "emailApp" -> result.success(emailApps().isNotEmpty())
                    "emailApps" -> result.success(emailApps())
                    "email" -> result.success(sendEmail(
                        paths = call.argument<List<String>>("paths") ?: emptyList(),
                        mime = call.argument<String>("mime") ?: "application/pdf",
                        to = call.argument<List<String>>("to") ?: emptyList(),
                        subject = call.argument<String>("subject"),
                        body = call.argument<String>("body"),
                    ))
                    "phone" -> result.success(mapOf(
                        "maker" to Build.MANUFACTURER,
                        "model" to Build.MODEL,
                        "release" to Build.VERSION.RELEASE,
                        "sdk" to Build.VERSION.SDK_INT,
                    ))
                    else -> result.notImplemented()
                }
            }
        // Round 11j, P0-40: a HEIC/HEIF picture (OpenCV can't read it) as a
        // JPEG, upright, decoded at most ~6528 px long. Android 9+.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/image")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "toJpeg" -> {
                        val src = call.argument<String>("src")
                        val out = call.argument<String>("out")
                        if (src == null || out == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
                            result.success(null)
                        } else {
                            Thread {
                                val ok = toJpeg(File(src), File(out))
                                runOnUiThread { result.success(if (ok) out else null) }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        // Total RAM and the low-RAM flag, for the image pipeline's low-RAM
        // mode (round 6, P0-4).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // v1.4 B11-1: "openwith" when this copy runs in another
                    // app's task (a PDF opened from WhatsApp or Files).
                    "engine" -> result.success(if (isTaskRoot) "main" else "openwith")
                    "memory" -> try {
                        val am = getSystemService(ActivityManager::class.java)
                        val info = ActivityManager.MemoryInfo()
                        am.getMemoryInfo(info)
                        result.success(mapOf("totalBytes" to info.totalMem, "lowRam" to am.isLowRamDevice, "availBytes" to info.availMem))
                    } catch (e: Exception) {
                        result.success(null)
                    }
                    // Test build: the phone's log for this app (all its runs
                    // still in the log buffer, crashes included) and the last
                    // Java crash, for a phone that can't be connected to adb.
                    // Round 11n, P1-30: whether asking for the camera will
                    // show the system dialog (for the log).
                    // v1.4 B21-7: the shutter click only with the ringer on
                    // (not on silent or vibrate).
                    "ringerNormal" -> try {
                        val audio = getSystemService(android.media.AudioManager::class.java)
                        result.success(audio.ringerMode == android.media.AudioManager.RINGER_MODE_NORMAL)
                    } catch (e: Exception) {
                        result.success(null)
                    }
                    "cameraGranted" -> result.success(
                        checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
                    )
                    // Round 11m, P0-47: the CameraX warm-up (camerawesome patch).
                    "cameraWarmup" -> result.success(
                        mapOf(
                            "readyMs" to com.apparence.camerawesome.cameraX.FlashDoxCameraWarmup.readyMs,
                            "cameras" to com.apparence.camerawesome.cameraX.FlashDoxCameraWarmup.cameras,
                        )
                    )
                    // R2-13: the phone and its back camera, for the
                    // [FD-FRAME] log of the live outline's frames.
                    "cameraInfo" -> try {
                        val cm = getSystemService(android.hardware.camera2.CameraManager::class.java)
                        val chars = android.hardware.camera2.CameraCharacteristics.LENS_FACING
                        val back = cm.cameraIdList.firstOrNull {
                            cm.getCameraCharacteristics(it).get(chars) == android.hardware.camera2.CameraCharacteristics.LENS_FACING_BACK
                        }
                        val sensor = back?.let {
                            cm.getCameraCharacteristics(it).get(android.hardware.camera2.CameraCharacteristics.SENSOR_ORIENTATION)
                        }
                        result.success(mapOf("model" to Build.MODEL, "maker" to Build.MANUFACTURER, "sdk" to Build.VERSION.SDK_INT, "sensor" to sensor))
                    } catch (e: Exception) {
                        result.success(mapOf("model" to Build.MODEL, "maker" to Build.MANUFACTURER, "sdk" to Build.VERSION.SDK_INT))
                    }
                    "crashLog" -> Thread {
                        val text = crashLog()
                        runOnUiThread { result.success(text) }
                    }.start()
                    else -> result.notImplemented()
                }
            }
        // Round 11b, I3: "Save to phone" without a permission. Android 10+
        // writes through MediaStore into Pictures/Flash Dox (images) or
        // Download/Flash Dox (PDFs); Android 9 and below asks for the storage
        // permission first and writes into the same public folders.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/save")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "needsPermission" -> result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED,
                    )
                    "save" -> {
                        val path = call.argument<String>("path")!!
                        val name = call.argument<String>("name")!!
                        val mime = call.argument<String>("mime")!!
                        val image = call.argument<Boolean>("image") ?: true
                        val sub = call.argument<String>("sub")
                        val run = {
                            try {
                                result.success(saveFile(path, name, mime, image, sub))
                            } catch (e: Exception) {
                                result.error("save", e.message, null)
                            }
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ||
                            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
                        ) {
                            run()
                        } else {
                            pendingSave = result to run
                            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), SAVE_REQUEST)
                        }
                    }
                    "open" -> try {
                        val uri = Uri.parse(call.argument<String>("uri")!!)
                        val view = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, call.argument<String>("mime"))
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(Intent.createChooser(view, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                    else -> result.notImplemented()
                }
            }
        // The Android 12+ system splash is drawn before Flutter starts, so it
        // can only match the in-app theme if Android already knows it. The
        // app night mode is persisted by the OS and used for the next launch.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.swtnoa.flashdox/theme")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setNightMode" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val mode = when (call.arguments as? String) {
                                "light" -> UiModeManager.MODE_NIGHT_NO
                                "dark" -> UiModeManager.MODE_NIGHT_YES
                                else -> UiModeManager.MODE_NIGHT_AUTO
                            }
                            getSystemService(UiModeManager::class.java)?.setApplicationNightMode(mode)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
    }

    /// Writes [path] into Pictures/Flash Dox or Download/Flash Dox (R2-08 e:
    /// or a [sub] folder of it); returns the content uri and the folder
    /// shown to the user.
    private fun saveFile(path: String, name: String, mime: String, image: Boolean, sub: String? = null): Map<String, String> {
        val root = if (image) "${Environment.DIRECTORY_PICTURES}/Flash Dox" else "${Environment.DIRECTORY_DOWNLOADS}/Flash Dox"
        val folder = if (sub.isNullOrEmpty()) root else "$root/$sub"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val collection = if (image) {
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            }
            val uri = contentResolver.insert(collection, values) ?: throw IllegalStateException("insert failed")
            contentResolver.openOutputStream(uri)!!.use { out -> File(path).inputStream().use { it.copyTo(out) } }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            return mapOf("uri" to uri.toString(), "folder" to folder)
        }
        @Suppress("DEPRECATION")
        val base = Environment.getExternalStoragePublicDirectory(if (image) Environment.DIRECTORY_PICTURES else Environment.DIRECTORY_DOWNLOADS)
        val dir = File(base, if (sub.isNullOrEmpty()) "Flash Dox" else "Flash Dox/$sub").apply { mkdirs() }
        var out = File(dir, name)
        var n = 2
        while (out.exists()) {
            out = File(dir, "${name.substringBeforeLast('.')} ($n).${name.substringAfterLast('.')}")
            n++
        }
        File(path).copyTo(out)
        var scanned: Uri? = null
        val lock = Object()
        MediaScannerConnection.scanFile(this, arrayOf(out.absolutePath), arrayOf(mime)) { _, uri ->
            synchronized(lock) {
                scanned = uri
                lock.notifyAll()
            }
        }
        synchronized(lock) { if (scanned == null) lock.wait(2000) }
        return mapOf("uri" to (scanned?.toString() ?: ""), "folder" to folder)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != SAVE_REQUEST) return
        val (result, run) = pendingSave ?: return
        pendingSave = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) run() else result.error("permission", "denied", null)
    }

    companion object {
        private const val SAVE_REQUEST = 4711
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        keepCrashes()
        if (!pdfFiles.takeIntent(intent, running = false)) pendingPaths = extractImages(intent)
        pendingShortcut = intent?.getStringExtra("shortcut")
    }

    @Deprecated("Activity result for the PDF picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!pdfFiles.onActivityResult(requestCode, resultCode, data)) super.onActivityResult(requestCode, resultCode, data)
    }

    /// Writes an uncaught Java/Kotlin crash to `last_crash.txt` before the
    /// app closes (the system's handler still runs after it).
    private fun keepCrashes() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        if (previous is CrashKeeper) return
        Thread.setDefaultUncaughtExceptionHandler(CrashKeeper(File(filesDir, "last_crash.txt"), previous))
    }

    private class CrashKeeper(
        private val file: File,
        private val previous: Thread.UncaughtExceptionHandler?,
    ) : Thread.UncaughtExceptionHandler {
        override fun uncaughtException(t: Thread, e: Throwable) {
            try {
                file.writeText("${java.util.Date()} thread ${t.name}\n${android.util.Log.getStackTraceString(e)}")
            } catch (_: Exception) {
            }
            previous?.uncaughtException(t, e)
        }
    }

    /// The packages that answer SENDTO mailto: (the email apps).
    private fun emailApps(): List<String> =
        packageManager.queryIntentActivities(Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:")), 0)
            .map { it.activityInfo.packageName }.distinct()

    /// v1.4 R3, V14-G: [paths] attached in an email app only. No files: a
    /// plain new email (feedback). Nothing is added to the body unless
    /// [body] is given.
    ///
    /// v1.4 B1-2: some phones refuse an ACTION_SEND with a mailto: selector,
    /// so the email app is picked here (one opens directly, more get a
    /// chooser of email apps only). The result says which step failed and
    /// the real exception: `ok`, `step` (apps / uris / start), `files`,
    /// `bytes`, `err`.
    private fun sendEmail(paths: List<String>, mime: String, to: List<String>, subject: String?, body: String?): Map<String, Any?> {
        val bytes = paths.sumOf { File(it).length() }
        fun failed(step: String, err: String): Map<String, Any?> {
            Log.w("FD-EMAIL", "step=$step files=${paths.size} bytes=$bytes err=$err")
            return mapOf("ok" to false, "step" to step, "files" to paths.size, "bytes" to bytes, "err" to err)
        }
        fun Exception.text() = "${javaClass.simpleName}: $message"
        fun Intent.fill(): Intent {
            if (to.isNotEmpty()) putExtra(Intent.EXTRA_EMAIL, to.toTypedArray())
            if (subject != null) putExtra(Intent.EXTRA_SUBJECT, subject)
            if (body != null) putExtra(Intent.EXTRA_TEXT, body)
            return this
        }
        if (paths.isEmpty()) {
            return try {
                startActivity(Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:")).fill())
                mapOf("ok" to true)
            } catch (e: Exception) {
                failed("start", e.text())
            }
        }
        val mailApps = emailApps()
        if (mailApps.isEmpty()) return failed("apps", "no email app")
        val send = try {
            val uris = ArrayList(paths.map {
                androidx.core.content.FileProvider.getUriForFile(this, "$packageName.fileprovider", File(it))
            })
            val send = if (uris.size == 1) {
                Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
            } else {
                Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
            send.type = mime
            // The clip carries the read grant to the app.
            val clip = android.content.ClipData.newRawUri(null, uris[0])
            for (u in uris.drop(1)) clip.addItem(android.content.ClipData.Item(u))
            send.clipData = clip
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            send.fill()
        } catch (e: Exception) {
            return failed("uris", e.text())
        }
        fun forApp(pkg: String) = Intent(send).apply {
            selector = null
            setPackage(pkg)
        }
        return try {
            if (mailApps.size == 1) {
                startActivity(forApp(mailApps[0]))
            } else {
                startActivity(Intent.createChooser(forApp(mailApps[0]), null).apply {
                    putExtra(Intent.EXTRA_INITIAL_INTENTS, mailApps.drop(1).map { forApp(it) }.toTypedArray())
                })
            }
            mapOf("ok" to true)
        } catch (e: Exception) {
            failed("start", e.text())
        }
    }

    /// WhatsApp, else WhatsApp Business, else null (neither installed).
    private fun whatsAppPackage(): String? = listOf("com.whatsapp", "com.whatsapp.w4b").firstOrNull {
        try {
            packageManager.getPackageInfo(it, 0)
            true
        } catch (e: PackageManager.NameNotFoundException) {
            false
        }
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.P)
    private fun toJpeg(src: File, out: File): Boolean = try {
        val decoded = android.graphics.ImageDecoder.decodeBitmap(
            android.graphics.ImageDecoder.createSource(src)
        ) { decoder, info, _ ->
            decoder.allocator = android.graphics.ImageDecoder.ALLOCATOR_SOFTWARE
            val long = maxOf(info.size.width, info.size.height)
            var sample = 1
            while (long / (sample * 2) >= 3264) sample *= 2
            if (sample > 1) decoder.setTargetSampleSize(sample)
        }
        out.parentFile?.mkdirs()
        FileOutputStream(out).use { decoded.compress(android.graphics.Bitmap.CompressFormat.JPEG, 95, it) }
        decoded.recycle()
        true
    } catch (e: Exception) {
        false
    }

    private fun crashLog(): String {
        val out = StringBuilder()
        out.append("Phone: ${Build.MANUFACTURER} ${Build.MODEL} (${Build.DEVICE}), Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT}), ")
        out.append("ABIs ${Build.SUPPORTED_ABIS.joinToString()}, build ${Build.DISPLAY}\n")
        try {
            val am = getSystemService(ActivityManager::class.java)
            val info = ActivityManager.MemoryInfo()
            am.getMemoryInfo(info)
            out.append("RAM ${info.totalMem / (1 shl 20)} MB, free ${info.availMem / (1 shl 20)} MB, lowRam ${am.isLowRamDevice}\n")
        } catch (_: Exception) {
        }
        val crash = File(filesDir, "last_crash.txt")
        out.append("\n==== last Java crash\n")
        out.append(if (crash.exists()) crash.readText() else "(none)\n")
        for (buffer in listOf("crash", "main,system")) {
            out.append("\n==== logcat -b $buffer\n")
            try {
                val p = ProcessBuilder("logcat", "-d", "-v", "threadtime", "-b", buffer, "-t", "6000")
                    .redirectErrorStream(true)
                    .start()
                out.append(p.inputStream.bufferedReader().readText())
                p.waitFor()
            } catch (e: Exception) {
                out.append("(logcat failed: $e)\n")
            }
        }
        return out.toString()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra("shortcut")?.let {
            shortcutChannel?.invokeMethod("open", it)
            return
        }
        if (pdfFiles.takeIntent(intent, running = true)) return
        val paths = extractImages(intent) ?: return
        val sink = eventSink
        if (sink != null) sink.success(paths) else pendingPaths = paths
    }

    private fun extractImages(intent: Intent?): List<String>? {
        if (intent == null) return null
        val type = intent.type ?: return null
        if (!type.startsWith("image/")) return null
        val uris: List<Uri> = when (intent.action) {
            Intent.ACTION_SEND ->
                listOfNotNull(intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)
            Intent.ACTION_SEND_MULTIPLE ->
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.filterNotNull() ?: emptyList()
            else -> emptyList()
        }
        if (uris.isEmpty()) return null
        // Clear the action so a configuration change doesn't re-import.
        intent.action = null
        return uris.mapNotNull { copyToCache(it) }
    }

    private fun copyToCache(uri: Uri): String? {
        return try {
            val dir = File(cacheDir, "share_in").apply { mkdirs() }
            val ext = contentResolver.getType(uri)?.substringAfter('/')?.let {
                if (it == "jpeg") "jpg" else it
            } ?: "jpg"
            val out = File(dir, "${System.currentTimeMillis()}_${uri.hashCode()}.$ext")
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { FileOutputStream(out).use { o -> it.copyTo(o) } }
            out.absolutePath
        } catch (_: Exception) {
            null
        }
    }
}
