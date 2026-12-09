package com.swtnoa.flashdox.pdf

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Update 2, U2-05 / U2-06: PDFs coming in, from the system picker
 * (ACTION_OPEN_DOCUMENT, no storage permission) or from other apps (VIEW,
 * SEND, SEND_MULTIPLE). Each is copied to cache at once, through
 * contentResolver only; the URI is never kept. Dart gets
 * `{files: [{path, name}], merge: bool}` (several shared PDFs open Merge).
 */
class PdfFiles(private val activity: Activity) {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null
    private var pickResult: MethodChannel.Result? = null

    /** An intent's PDFs being copied, or copied and not yet asked for. */
    private var pending: java.util.concurrent.Future<Map<String, Any>?>? = null

    fun attach(channel: MethodChannel) {
        this.channel = channel
        cleanOld()
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initial" -> {
                val p = pending
                pending = null
                if (p == null) {
                    result.success(null)
                } else {
                    io.execute {
                        val r = try { p.get() } catch (e: Exception) { null }
                        main.post { result.success(r) }
                    }
                }
            }
            "pick" -> {
                pickResult?.success(null)
                pickResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/pdf"
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, call.argument<Boolean>("multiple") == true)
                }
                try {
                    activity.startActivityForResult(intent, PICK_REQUEST)
                } catch (e: Exception) {
                    pickResult = null
                    result.error("noPicker", e.message, null)
                }
            }
            "leave" -> {
                // Back from a PDF another app opened: to that app. A copy of
                // the activity started inside that app's task closes; the
                // app's own task goes behind it.
                if (activity.isTaskRoot) activity.moveTaskToBack(true) else activity.finish()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    /** From onActivityResult; true when it was ours. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_REQUEST) return false
        val result = pickResult ?: return true
        pickResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null)
            return true
        }
        val uris = ArrayList<Uri>()
        data.clipData?.let { clip -> for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri) }
        if (uris.isEmpty()) data.data?.let { uris.add(it) }
        val big = uris.sumOf { sizeOf(it) } > 50L * 1024 * 1024
        if (big) channel?.invokeMethod("copying", null)
        io.execute {
            val files = uris.mapNotNull { copy(it) }
            main.post { result.success(mapOf("files" to files, "merge" to false)) }
        }
        return true
    }

    /** A PDF intent (cold start or onNewIntent): true when it was one. */
    fun takeIntent(intent: Intent?, running: Boolean): Boolean {
        if (intent == null) return false
        val uris: List<Uri> = when (intent.action) {
            Intent.ACTION_VIEW -> if (isPdf(intent.type, intent.data)) listOfNotNull(intent.data) else emptyList()
            Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri).filter { isPdf(intent.type, it) }
            Intent.ACTION_SEND_MULTIPLE ->
                (intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.filterNotNull() ?: emptyList()).filter { isPdf(intent.type, it) }
            else -> emptyList()
        }
        if (uris.isEmpty()) return false
        // Not again after a configuration change.
        intent.action = null
        val merge = uris.size > 1
        val job = io.submit<Map<String, Any>?> {
            val files = uris.mapNotNull { copy(it) }
            if (files.isEmpty()) mapOf("files" to emptyList<Any>(), "merge" to merge, "failed" to true) else mapOf("files" to files, "merge" to merge)
        }
        if (running && channel != null) {
            io.execute {
                val r = try { job.get() } catch (e: Exception) { null }
                main.post { channel?.invokeMethod("open", r) }
            }
        } else {
            pending = job
        }
        return true
    }

    private fun isPdf(type: String?, uri: Uri?): Boolean {
        if (type == "application/pdf") return true
        if (uri == null) return false
        val t = try { activity.contentResolver.getType(uri) } catch (e: Exception) { null }
        return t == "application/pdf" || (type == null || type == "*/*" || type == "application/octet-stream") && nameOf(uri).endsWith(".pdf", true)
    }

    private fun nameOf(uri: Uri): String {
        try {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val n = c.getString(0)
                    if (!n.isNullOrBlank()) return n
                }
            }
        } catch (e: Exception) {
            // Some providers don't answer: use the path.
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "document.pdf"
    }

    private fun sizeOf(uri: Uri): Long = try {
        activity.contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { c ->
            if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else 0L
        } ?: 0L
    } catch (e: Exception) {
        0L
    }

    /** [uri] into cache/pdf_in/<time>/<name>.pdf: {path, name} (the name
     *  without ".pdf"), or {error} when it can't be read. */
    private fun copy(uri: Uri): Map<String, String>? {
        val name = nameOf(uri).replace(Regex("[\\\\/:*?\"<>|\\x00-\\x1f]"), "_").ifBlank { "document.pdf" }
        val base = if (name.endsWith(".pdf", true)) name.dropLast(4) else name
        return try {
            val dir = File(activity.cacheDir, "pdf_in/${System.nanoTime()}").apply { mkdirs() }
            val out = File(dir, "$base.pdf")
            val input = activity.contentResolver.openInputStream(uri) ?: return null
            input.use { FileOutputStream(out).use { o -> it.copyTo(o, 1 shl 16) } }
            mapOf("path" to out.absolutePath, "name" to base)
        } catch (e: Exception) {
            val msg = e.message ?: ""
            mapOf("error" to if (msg.contains("ENOSPC") || msg.contains("No space left")) "noSpace" else "damaged", "name" to base)
        }
    }

    /** Copies older than a day (the viewer of a running app never needs one
     *  that old; a file just shared in is kept). */
    private fun cleanOld() {
        io.execute {
            val root = File(activity.cacheDir, "pdf_in")
            val old = System.currentTimeMillis() - 24L * 3600 * 1000
            root.listFiles()?.forEach { if (it.lastModified() < old) it.deleteRecursively() }
        }
    }

    companion object {
        const val PICK_REQUEST = 4712
    }
}
