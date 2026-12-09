package com.swtnoa.flashdox.pdf

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.multipdf.LayerUtility
import com.tom_roush.pdfbox.multipdf.PDFMergerUtility
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.encryption.AccessPermission
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.pdmodel.encryption.StandardProtectionPolicy
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.util.Matrix
import com.tom_roush.pdfbox.cos.COSDictionary
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * Update 2, U2-01: the PDF engine behind the `com.swtnoa.flashdox/pdf`
 * channel. PdfBox-Android does merge, split, page changes, page size,
 * passwords, text and signing; Android's PdfRenderer draws pages. Every job
 * runs off the main thread (one executor for file jobs, one for drawing, so
 * the viewer never waits behind a merge); big files use temp-file memory.
 * A tool never changes its input: results are written to a temp name and
 * renamed. Errors are codes Dart turns into plain messages:
 * damaged, password, notPdf, noSpace, tooLarge, notLocked, cancelled.
 */
class PdfEngine(private val context: Context) : EventChannel.StreamHandler {
    private val jobs = Executors.newSingleThreadExecutor()
    private val drawing = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val cancelled = ConcurrentHashMap.newKeySet<String>()
    private var progress: EventChannel.EventSink? = null

    @Volatile
    private var ready = false

    /** PdfBox's fonts and glyph lists, loaded once, off the main thread. */
    fun warmUp() {
        jobs.execute { ensureReady() }
    }

    private fun ensureReady() {
        if (ready) return
        PDFBoxResourceLoader.init(context.applicationContext)
        ready = true
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        progress = events
    }

    override fun onCancel(arguments: Any?) {
        progress = null
    }

    private fun report(job: String?, done: Int, total: Int) {
        if (job == null) return
        main.post { progress?.success(mapOf("job" to job, "done" to done, "total" to total)) }
    }

    private class Cancelled : Exception()

    private fun checkCancel(job: String?) {
        if (job != null && cancelled.remove(job)) throw Cancelled()
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "cancel") {
            call.argument<String>("job")?.let { cancelled.add(it) }
            result.success(true)
            return
        }
        val executor = if (call.method == "render" || call.method == "sizes" || call.method == "closeRenderer") drawing else jobs
        executor.execute {
            val out: Any? = try {
                ensureReady()
                when (call.method) {
                    "info" -> info(call)
                    "render" -> render(call)
                    "sizes" -> sizes(call.argument<String>("path")!!)
                    "merge" -> merge(call)
                    "split" -> split(call)
                    "pages" -> pages(call)
                    "pageSize" -> pageSize(call)
                    "lock" -> lock(call)
                    "unlock" -> unlock(call)
                    "decrypt" -> decrypt(call)
                    "text" -> text(call)
                    "stamp" -> stamp(call)
                    "closeRenderer" -> closeRenderer(call.argument<String>("path")!!)
                    else -> {
                        main.post { result.notImplemented() }
                        return@execute
                    }
                }
            } catch (e: Cancelled) {
                main.post { result.error("cancelled", null, null) }
                return@execute
            } catch (e: InvalidPasswordException) {
                main.post { result.error("password", e.message, null) }
                return@execute
            } catch (e: OutOfMemoryError) {
                main.post { result.error("tooLarge", null, null) }
                return@execute
            } catch (e: PdfError) {
                main.post { result.error(e.code, e.message, null) }
                return@execute
            } catch (e: IOException) {
                val code = if (e.message?.contains("ENOSPC") == true || e.message?.contains("No space left") == true) "noSpace" else "damaged"
                main.post { result.error(code, e.message, null) }
                return@execute
            } catch (e: Exception) {
                main.post { result.error("damaged", e.message, null) }
                return@execute
            }
            main.post { result.success(out) }
        }
    }

    private class PdfError(val code: String, message: String? = null) : Exception(message)

    // ---------- helpers ----------

    private fun requirePdf(path: String) {
        val head = ByteArray(1024)
        val n = File(path).inputStream().use { it.read(head) }
        if (n <= 0 || !String(head, 0, n, Charsets.ISO_8859_1).contains("%PDF")) throw PdfError("notPdf")
    }

    private fun open(path: String, password: String?): PDDocument {
        requirePdf(path)
        return PDDocument.load(File(path), password ?: "", MemoryUsageSetting.setupTempFileOnly())
    }

    /** Written under a temp name, renamed when complete (never half a file). */
    private fun save(doc: PDDocument, out: String) {
        val tmp = File("$out.part")
        tmp.parentFile?.mkdirs()
        try {
            doc.save(tmp)
            if (!tmp.renameTo(File(out))) throw IOException("rename failed")
        } finally {
            tmp.delete()
        }
    }

    /** [original] (of another document) as a new page of [dest], with the
     *  attributes it inherits from its page tree (resources, boxes, turn)
     *  set on the page itself, or they'd be lost. Also used for a page
     *  added twice (a copy of its dictionary, same contents). */
    private fun importFull(dest: PDDocument, original: PDPage, extraTurns: Int = 0): PDPage {
        val copy = PDPage(COSDictionary(original.cosObject))
        copy.resources = original.resources
        copy.mediaBox = original.mediaBox
        copy.cropBox = original.cropBox
        copy.rotation = ((original.rotation + 90 * extraTurns) % 360 + 360) % 360
        return dest.importPage(copy)
    }

    private fun <T> withCleanup(out: String, block: () -> T): T = try {
        block()
    } catch (e: Throwable) {
        File(out).delete()
        File("$out.part").delete()
        throw e
    }

    // ---------- jobs ----------

    /** Pages and whether it needs a password ("locked"), or only has owner
     *  restrictions ("restricted"). */
    private fun info(call: MethodCall): Map<String, Any> {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")
        requirePdf(path)
        return try {
            open(path, password).use { doc ->
                mapOf(
                    "pages" to doc.numberOfPages,
                    "locked" to (password != null && doc.isEncrypted),
                    "restricted" to (password == null && doc.isEncrypted),
                    "size" to File(path).length(),
                )
            }
        } catch (e: InvalidPasswordException) {
            if (password != null) throw e
            mapOf("pages" to 0, "locked" to true, "restricted" to false, "size" to File(path).length())
        }
    }

    private val renderers = HashMap<String, Pair<ParcelFileDescriptor, PdfRenderer>>()

    /** Page [index] [width] px wide as a JPEG (q85) at [out]; white paper. */
    private fun render(call: MethodCall): Map<String, Int> {
        val path = call.argument<String>("path")!!
        val index = call.argument<Int>("page")!!
        val width = call.argument<Int>("width")!!
        val out = call.argument<String>("out")!!
        val quality = call.argument<Int>("quality") ?: 85
        val renderer = rendererFor(path)
        renderer.openPage(index).use { page ->
            val height = Math.max(1, Math.round(width.toFloat() * page.height / page.width))
            val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            bmp.eraseColor(Color.WHITE)
            page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val tmp = File("$out.part")
            tmp.parentFile?.mkdirs()
            FileOutputStream(tmp).use { bmp.compress(Bitmap.CompressFormat.JPEG, quality, it) }
            bmp.recycle()
            tmp.renameTo(File(out))
            return mapOf("width" to width, "height" to height, "pages" to renderer.pageCount)
        }
    }

    private fun rendererFor(path: String): PdfRenderer = renderers.getOrPut(path) {
        val fd = ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY)
        fd to PdfRenderer(fd)
    }.second

    /** Each page's width and height in points, as shown (the viewer lays
     *  every page out before drawing any). */
    private fun sizes(path: String): List<List<Int>> {
        val r = rendererFor(path)
        return (0 until r.pageCount).map { i -> r.openPage(i).use { listOf(it.width, it.height) } }
    }

    private fun closeRenderer(path: String): Boolean {
        renderers.remove(path)?.let { (fd, r) ->
            r.close()
            fd.close()
        }
        return true
    }

    /** Inputs in order (each with its password, if locked); the output has
     *  no password. */
    private fun merge(call: MethodCall): Int {
        val inputs = call.argument<List<Map<String, Any?>>>("inputs")!!
        val out = call.argument<String>("out")!!
        val job = call.argument<String>("job")
        return withCleanup(out) {
            PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { dest ->
                val opened = ArrayList<PDDocument>()
                val merger = PDFMergerUtility()
                try {
                    // Pages when Dart knows them ("page 14 of 37"), else files.
                    val pageTotal = inputs.sumOf { (it["pages"] as Number?)?.toInt() ?: 0 }
                    var pagesDone = 0
                    for ((i, input) in inputs.withIndex()) {
                        checkCancel(job)
                        // Opened here (with its password) so a locked input
                        // merges; its security is not carried over.
                        val src = open(input["path"] as String, input["password"] as String?)
                        src.isAllSecurityToBeRemoved = true
                        opened.add(src)
                        merger.appendDocument(dest, src)
                        pagesDone += src.numberOfPages
                        if (pageTotal > 0) report(job, Math.min(pagesDone, pageTotal), pageTotal) else report(job, i + 1, inputs.size)
                    }
                    checkCancel(job)
                    save(dest, out)
                } finally {
                    opened.forEach { it.close() }
                }
                dest.numberOfPages
            }
        }
    }

    /** One output per group of 0-based page numbers. */
    private fun split(call: MethodCall): Int {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")
        val groups = call.argument<List<List<Int>>>("groups")!!
        val outs = call.argument<List<String>>("outs")!!
        val job = call.argument<String>("job")
        open(path, password).use { src ->
            src.isAllSecurityToBeRemoved = true
            val total = groups.sumOf { it.size }
            var done = 0
            for ((g, pages) in groups.withIndex()) {
                withCleanup(outs[g]) {
                    PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { dest ->
                        for (i in pages) {
                            checkCancel(job)
                            importFull(dest, src.getPage(i))
                            report(job, ++done, total)
                        }
                        save(dest, outs[g])
                    }
                }
            }
            return groups.size
        }
    }

    /** The page manager: a new file with these pages, in this order (a page
     *  may come twice), each turned clockwise by its extra quarter turns
     *  (lossless, on /Rotate). */
    private fun pages(call: MethodCall): Int {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")
        val ops = call.argument<List<Map<String, Int>>>("ops")!!
        val out = call.argument<String>("out")!!
        val job = call.argument<String>("job")
        return withCleanup(out) {
            open(path, password).use { src ->
                src.isAllSecurityToBeRemoved = true
                PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { dest ->
                    for ((n, op) in ops.withIndex()) {
                        checkCancel(job)
                        importFull(dest, src.getPage(op["page"]!!), op["turns"] ?: 0)
                        report(job, n + 1, ops.size)
                    }
                    save(dest, out)
                    dest.numberOfPages
                }
            }
        }
    }

    /** Every page onto A4 / Letter / Legal (fitted with 18 pt margins,
     *  centred, landscape pages on landscape paper; text stays text), or
     *  "fit": each page's size kept, only its odd crop boxes removed. */
    private fun pageSize(call: MethodCall): Int {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")
        val size = call.argument<String>("size")!!
        val out = call.argument<String>("out")!!
        val job = call.argument<String>("job")
        return withCleanup(out) {
            open(path, password).use { src ->
                src.isAllSecurityToBeRemoved = true
                if (size == "fit") {
                    for ((n, page) in src.pages.withIndex()) {
                        checkCancel(job)
                        val box = page.cropBox
                        page.mediaBox = box
                        page.cropBox = box
                        page.trimBox = null
                        page.bleedBox = null
                        page.artBox = null
                        report(job, n + 1, src.numberOfPages)
                    }
                    save(src, out)
                    return@withCleanup src.numberOfPages
                }
                val target = when (size) {
                    "letter" -> PDRectangle.LETTER
                    "legal" -> PDRectangle.LEGAL
                    else -> PDRectangle.A4
                }
                val margin = 18f
                PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { dest ->
                    val layers = LayerUtility(dest)
                    for (i in 0 until src.numberOfPages) {
                        checkCancel(job)
                        val srcPage = src.getPage(i)
                        val form = layers.importPageAsForm(src, i)
                        val bbox = form.bBox
                        val turned = srcPage.rotation % 180 != 0
                        val fw = if (turned) bbox.height else bbox.width
                        val fh = if (turned) bbox.width else bbox.height
                        val landscape = fw > fh
                        val pw = if (landscape) target.height else target.width
                        val ph = if (landscape) target.width else target.height
                        val page = PDPage(PDRectangle(pw, ph))
                        dest.addPage(page)
                        val scale = Math.min((pw - 2 * margin) / fw, (ph - 2 * margin) / fh)
                        val tx = (pw - fw * scale) / 2
                        val ty = (ph - fh * scale) / 2
                        PDPageContentStream(dest, page).use { cs ->
                            cs.saveGraphicsState()
                            cs.transform(Matrix(scale, 0f, 0f, scale, tx, ty))
                            if (turned) {
                                // importPageAsForm keeps the page unturned:
                                // turn the form as the viewer would.
                                val m = when (srcPage.rotation % 360) {
                                    90 -> Matrix(0f, -1f, 1f, 0f, 0f, bbox.width)
                                    else -> Matrix(0f, 1f, -1f, 0f, bbox.height, 0f)
                                }
                                cs.transform(m)
                            } else if (srcPage.rotation % 360 == 180) {
                                cs.transform(Matrix(-1f, 0f, 0f, -1f, bbox.width, bbox.height))
                            }
                            cs.transform(Matrix(1f, 0f, 0f, 1f, -bbox.lowerLeftX, -bbox.lowerLeftY))
                            cs.drawForm(form)
                            cs.restoreGraphicsState()
                        }
                        report(job, i + 1, src.numberOfPages)
                    }
                    save(dest, out)
                    dest.numberOfPages
                }
            }
        }
    }

    /** AES-256, the owner password the same as the user password. */
    private fun lock(call: MethodCall): Boolean {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")
        val newPassword = call.argument<String>("newPassword")!!
        val out = call.argument<String>("out")!!
        return withCleanup(out) {
            open(path, password).use { doc ->
                doc.isAllSecurityToBeRemoved = true
                val policy = StandardProtectionPolicy(newPassword, newPassword, AccessPermission())
                policy.encryptionKeyLength = 256
                doc.protect(policy)
                save(doc, out)
            }
            true
        }
    }

    /** An unlocked copy; needs the password. A file that opens without
     *  one but has owner restrictions is "notLocked" (never stripped). */
    private fun unlock(call: MethodCall): Boolean {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")!!
        val out = call.argument<String>("out")!!
        requirePdf(path)
        try {
            PDDocument.load(File(path), "", MemoryUsageSetting.setupTempFileOnly()).close()
            throw PdfError("notLocked")
        } catch (e: InvalidPasswordException) {
            // Locked: go on with the password.
        }
        return withCleanup(out) {
            open(path, password).use { doc ->
                doc.isAllSecurityToBeRemoved = true
                save(doc, out)
            }
            true
        }
    }

    /** A locked file, unlocked into cache for PdfRenderer (deleted when
     *  the viewer closes). */
    private fun decrypt(call: MethodCall): Boolean {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")!!
        val out = call.argument<String>("out")!!
        return withCleanup(out) {
            open(path, password).use { doc ->
                doc.isAllSecurityToBeRemoved = true
                save(doc, out)
            }
            true
        }
    }

    /** Each page's text (PdfBox's text stripper). */
    private fun text(call: MethodCall): List<String> {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")
        val job = call.argument<String>("job")
        open(path, password).use { doc ->
            val stripper = PDFTextStripper()
            val pages = ArrayList<String>()
            for (i in 1..doc.numberOfPages) {
                checkCancel(job)
                // A turned page (/Rotate) makes the stripper read its
                // upright text as vertical, letter by letter. This copy is
                // only read, never saved.
                doc.getPage(i - 1).rotation = 0
                stripper.startPage = i
                stripper.endPage = i
                pages.add(stripper.getText(doc))
                report(job, i, doc.numberOfPages)
            }
            return pages
        }
    }

    /** Signatures and date stamps as transparent PNGs, appended to their
     *  pages (the original text stays text). Each stamp: page (0-based),
     *  png, left / top / width / height as fractions of the page as shown,
     *  rotation in degrees (clockwise, around the stamp's centre). */
    private fun stamp(call: MethodCall): Int {
        val path = call.argument<String>("path")!!
        val password = call.argument<String>("password")
        val stamps = call.argument<List<Map<String, Any>>>("stamps")!!
        val out = call.argument<String>("out")!!
        val job = call.argument<String>("job")
        return withCleanup(out) {
            open(path, password).use { doc ->
                doc.isAllSecurityToBeRemoved = true
                for ((n, s) in stamps.withIndex()) {
                    checkCancel(job)
                    val page = doc.getPage((s["page"] as Number).toInt())
                    val image = PDImageXObject.createFromFile(s["png"] as String, doc)
                    val box = page.cropBox
                    val rot = ((page.rotation % 360) + 360) % 360
                    // The page as shown (after /Rotate).
                    val shownW = if (rot % 180 == 0) box.width else box.height
                    val shownH = if (rot % 180 == 0) box.height else box.width
                    val w = (s["width"] as Number).toFloat() * shownW
                    val h = (s["height"] as Number).toFloat() * shownH
                    val cx = ((s["left"] as Number).toFloat() + (s["width"] as Number).toFloat() / 2) * shownW
                    val cyTop = ((s["top"] as Number).toFloat() + (s["height"] as Number).toFloat() / 2) * shownH
                    val deg = (s["rotation"] as Number).toFloat()
                    PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                        cs.saveGraphicsState()
                        // Shown space (origin bottom-left, y up) → the page's
                        // own space, for its /Rotate.
                        val toPage = when (rot) {
                            90 -> Matrix(0f, 1f, -1f, 0f, box.width, 0f)
                            180 -> Matrix(-1f, 0f, 0f, -1f, box.width, box.height)
                            270 -> Matrix(0f, -1f, 1f, 0f, 0f, box.height)
                            else -> Matrix()
                        }
                        cs.transform(Matrix(1f, 0f, 0f, 1f, box.lowerLeftX, box.lowerLeftY))
                        cs.transform(toPage)
                        // Centre of the stamp, turned clockwise as on screen.
                        cs.transform(Matrix.getTranslateInstance(cx, shownH - cyTop))
                        cs.transform(Matrix.getRotateInstance(Math.toRadians(-deg.toDouble()), 0f, 0f))
                        cs.drawImage(image, -w / 2, -h / 2, w, h)
                        cs.restoreGraphicsState()
                    }
                    report(job, n + 1, stamps.size)
                }
                save(doc, out)
                doc.numberOfPages
            }
        }
    }
}
