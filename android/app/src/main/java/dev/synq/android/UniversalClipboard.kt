package dev.synq.android

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.UUID

enum class UniversalClipboardCategory(val wireValue: String, val displayLabel: String) {
    TEXT("text", "Text"),
    IMAGE("image", "Image"),
    VIDEO("video", "Video"),
    DOCUMENT("document", "Document"),
    OTHER("other", "File");

    companion object {
        fun fromWire(value: String?): UniversalClipboardCategory? =
            entries.firstOrNull { it.wireValue.equals(value, ignoreCase = true) }
    }
}

data class StagedAndroidClipboardItem(
    val file: File,
    val filename: String,
    val mimeType: String,
    val category: UniversalClipboardCategory,
    val size: Long,
    val sha256Base64: String,
    val isTemporaryStagedFile: Boolean,
)

sealed interface AndroidClipboardExtraction {
    data object Empty : AndroidClipboardExtraction
    data object SensitiveSkipped : AndroidClipboardExtraction
    data class Text(val text: String, val html: String?, val contentHash: String) : AndroidClipboardExtraction
    data class Files(val items: List<StagedAndroidClipboardItem>, val contentHash: String) : AndroidClipboardExtraction
}

object ClipboardMimeInspector {
    fun detectMimeType(context: Context, uri: Uri, filename: String): String {
        val resolverType = runCatching { context.contentResolver.getType(uri) }.getOrNull()
        if (!resolverType.isNullOrBlank() && resolverType != "application/octet-stream") {
            return resolverType
        }
        val ext = filename.substringAfterLast('.', "").lowercase()
        if (ext.isNotEmpty()) {
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)?.let { return it }
            when (ext) {
                "heic" -> return "image/heic"
                "heif" -> return "image/heif"
                "webp" -> return "image/webp"
                "mkv" -> return "video/x-matroska"
                "md" -> return "text/markdown"
                "apk" -> return "application/vnd.android.package-archive"
            }
        }
        return runCatching {
            context.contentResolver.openInputStream(uri)?.use { stream ->
                val header = ByteArray(16)
                val read = stream.read(header)
                if (read >= 4) sniffMagicBytes(header, read) else null
            }
        }.getOrNull() ?: "application/octet-stream"
    }

    fun detectMimeType(file: File, fallbackMime: String? = null): String {
        if (!fallbackMime.isNullOrBlank() && fallbackMime != "application/octet-stream") {
            return fallbackMime
        }
        val ext = file.extension.lowercase()
        if (ext.isNotEmpty()) {
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)?.let { return it }
            when (ext) {
                "heic" -> return "image/heic"
                "heif" -> return "image/heif"
                "webp" -> return "image/webp"
                "mkv" -> return "video/x-matroska"
                "md" -> return "text/markdown"
            }
        }
        return runCatching {
            FileInputStream(file).use { stream ->
                val header = ByteArray(16)
                val read = stream.read(header)
                if (read >= 4) sniffMagicBytes(header, read) else null
            }
        }.getOrNull() ?: "application/octet-stream"
    }

    fun category(filename: String, mimeType: String): UniversalClipboardCategory {
        val lowerMime = mimeType.lowercase()
        val ext = filename.substringAfterLast('.', "").lowercase()
        if (lowerMime.startsWith("image/") || ext in setOf("png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "bmp", "svg")) {
            return UniversalClipboardCategory.IMAGE
        }
        if (lowerMime.startsWith("video/") || ext in setOf("mp4", "mov", "m4v", "mkv", "webm", "avi")) {
            return UniversalClipboardCategory.VIDEO
        }
        if (lowerMime == "application/pdf" ||
            lowerMime.startsWith("application/vnd.openxmlformats-officedocument") ||
            lowerMime == "application/msword" ||
            lowerMime == "application/rtf" ||
            lowerMime.startsWith("text/") ||
            ext in setOf("pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "rtf", "txt", "md", "csv")
        ) {
            return UniversalClipboardCategory.DOCUMENT
        }
        return UniversalClipboardCategory.OTHER
    }

    fun sniffMagicBytes(bytes: ByteArray, length: Int = bytes.size): String? {
        if (length < 4) return null
        val b0 = bytes[0].toInt() and 0xFF
        val b1 = bytes[1].toInt() and 0xFF
        val b2 = bytes[2].toInt() and 0xFF
        val b3 = bytes[3].toInt() and 0xFF

        if (b0 == 0x89 && b1 == 0x50 && b2 == 0x4E && b3 == 0x47) return "image/png"
        if (b0 == 0xFF && b1 == 0xD8 && b2 == 0xFF) return "image/jpeg"
        if (b0 == 0x47 && b1 == 0x49 && b2 == 0x46 && b3 == 0x38) return "image/gif"
        if (b0 == 0x25 && b1 == 0x50 && b2 == 0x44 && b3 == 0x46) return "application/pdf"
        if (b0 == 0x50 && b1 == 0x4B && b2 == 0x03 && b3 == 0x04) return "application/zip"
        if (length >= 12 &&
            b0 == 0x52 && b1 == 0x49 && b2 == 0x46 && b3 == 0x46 &&
            bytes[8].toInt() == 0x57 && bytes[9].toInt() == 0x45 && bytes[10].toInt() == 0x42 && bytes[11].toInt() == 0x50
        ) {
            return "image/webp"
        }
        if (length >= 12 &&
            bytes[4].toInt() == 0x66 && bytes[5].toInt() == 0x74 && bytes[6].toInt() == 0x79 && bytes[7].toInt() == 0x70
        ) {
            val brand = String(bytes, 8, 4, Charsets.US_ASCII)
            if (brand in setOf("heic", "heix", "mif1", "msf1")) return "image/heic"
            return "video/mp4"
        }
        return null
    }
}

object UniversalClipboardCacheManager {
    private const val ROOT_DIR = "synq_clipboard"
    private const val INCOMING_DIR = "incoming"
    private const val OUTGOING_DIR = "outgoing"

    private fun rootDir(context: Context): File =
        File(context.cacheDir, ROOT_DIR).apply { mkdirs() }

    fun incomingBatchDir(context: Context, batchId: String): File {
        val safe = batchId.replace(Regex("[^a-zA-Z0-9_-]"), "_").take(64).ifBlank { "batch" }
        return File(File(rootDir(context), INCOMING_DIR), safe).apply { mkdirs() }
    }

    fun outgoingBatchDir(context: Context, batchId: String): File {
        val safe = batchId.replace(Regex("[^a-zA-Z0-9_-]"), "_").take(64).ifBlank { "batch" }
        return File(File(rootDir(context), OUTGOING_DIR), safe).apply { mkdirs() }
    }

    fun createContentUri(context: Context, file: File): Uri =
        FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)

    fun currentCacheSizeBytes(context: Context): Long = directorySize(rootDir(context))

    fun clearAll(context: Context) {
        rootDir(context).listFiles()?.forEach { child ->
            child.deleteRecursively()
        }
    }

    fun cleanupOrphanedCaches(context: Context, maxIncomingAgeMs: Long = 24L * 60 * 60 * 1000L) {
        // Outgoing staged files are transient and safe to clear on app launch
        File(rootDir(context), OUTGOING_DIR).listFiles()?.forEach { it.deleteRecursively() }
        val cutoff = System.currentTimeMillis() - maxIncomingAgeMs
        File(rootDir(context), INCOMING_DIR).listFiles()?.forEach { dir ->
            if (!dir.isDirectory || dir.listFiles().isNullOrEmpty() || dir.lastModified() < cutoff) {
                dir.deleteRecursively()
            }
        }
    }

    fun enforceLimit(context: Context, maxBytes: Long, protectedBatchIds: Set<String> = emptySet()) {
        var total = currentCacheSizeBytes(context)
        if (total <= maxBytes) return
        val dirs = mutableListOf<File>()
        listOf(INCOMING_DIR, OUTGOING_DIR).forEach { sub ->
            File(rootDir(context), sub).listFiles()?.forEach { dir ->
                if (dir.isDirectory && dir.name !in protectedBatchIds) {
                    dirs.add(dir)
                }
            }
        }
        dirs.sortBy { it.lastModified() }
        for (dir in dirs) {
            if (total <= maxBytes) break
            val dirSize = directorySize(dir)
            if (dir.deleteRecursively()) {
                total -= dirSize
            }
        }
    }

    private fun directorySize(file: File): Long {
        if (!file.exists()) return 0L
        if (file.isFile) return file.length()
        return file.listFiles()?.sumOf { directorySize(it) } ?: 0L
    }
}

class ClipboardSyncEngine {
    @Volatile var lastReceivedContentHash: String? = null
        private set
    @Volatile var lastReceivedAtMs: Long = 0L
        private set
    @Volatile var lastSentContentHash: String? = null
        private set
    @Volatile var lastSentAtMs: Long = 0L
        private set

    fun recordReceived(contentHash: String, nowMs: Long = SystemClock.elapsedRealtime()) {
        lastReceivedContentHash = contentHash
        lastReceivedAtMs = nowMs
    }

    fun recordSent(contentHash: String, nowMs: Long = SystemClock.elapsedRealtime()) {
        lastSentContentHash = contentHash
        lastSentAtMs = nowMs
    }

    fun shouldSuppressOutgoing(contentHash: String, nowMs: Long = SystemClock.elapsedRealtime()): Boolean {
        val rec = lastReceivedContentHash
        if (rec != null && rec == contentHash && (nowMs - lastReceivedAtMs) < 30_000L) return true
        val sent = lastSentContentHash
        if (sent != null && sent == contentHash && (nowMs - lastSentAtMs) < 3_000L) return true
        return false
    }

    fun reset() {
        lastReceivedContentHash = null
        lastReceivedAtMs = 0L
        lastSentContentHash = null
        lastSentAtMs = 0L
    }
}

object AndroidClipboardExtractor {
    fun isSensitiveClip(description: ClipDescription?): Boolean {
        if (description == null) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val sensitive = description.extras?.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE, false) == true
            if (sensitive) return true
        }
        return false
    }

    fun isCategoryEnabled(category: UniversalClipboardCategory, settings: SYNQSettingsState): Boolean = when (category) {
        UniversalClipboardCategory.TEXT -> settings.clipboardTextEnabled
        UniversalClipboardCategory.IMAGE -> settings.clipboardImagesEnabled
        UniversalClipboardCategory.VIDEO -> settings.clipboardVideosEnabled
        UniversalClipboardCategory.DOCUMENT -> settings.clipboardDocumentsEnabled
        UniversalClipboardCategory.OTHER -> settings.clipboardFilesEnabled
    }

    fun extract(context: Context, settings: SYNQSettingsState): AndroidClipboardExtraction {
        val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return AndroidClipboardExtraction.Empty
        val clip = clipboard.primaryClip ?: return AndroidClipboardExtraction.Empty
        if (clip.itemCount == 0) return AndroidClipboardExtraction.Empty

        if (settings.clipboardSensitiveProtectionEnabled && isSensitiveClip(clip.description)) {
            return AndroidClipboardExtraction.SensitiveSkipped
        }

        val batchId = UUID.randomUUID().toString().lowercase()
        val stagingDir = UniversalClipboardCacheManager.outgoingBatchDir(context, batchId)
        val stagedFiles = mutableListOf<StagedAndroidClipboardItem>()
        val combinedDigest = MessageDigest.getInstance("SHA-256")

        for (i in 0 until clip.itemCount) {
            val item = clip.getItemAt(i)
            val uri = item.uri
            if (uri != null) {
                val staged = stageUri(context, uri, stagingDir, i, settings)
                if (staged != null) {
                    stagedFiles.add(staged)
                    combinedDigest.update("${staged.filename}|${staged.size}|${staged.sha256Base64}\n".toByteArray())
                }
            }
        }

        if (stagedFiles.isNotEmpty()) {
            val hash = sha256Hex(combinedDigest.digest())
            return AndroidClipboardExtraction.Files(stagedFiles, hash)
        } else {
            stagingDir.deleteRecursively()
        }

        // Fall back to text / rich HTML from first item
        if (!settings.clipboardTextEnabled) return AndroidClipboardExtraction.Empty
        val first = clip.getItemAt(0)
        val text = first.coerceToText(context)?.toString().orEmpty()
        if (text.isEmpty()) return AndroidClipboardExtraction.Empty
        val html = first.htmlText
        val hash = sha256Hex((text + (html ?: "")).toByteArray(Charsets.UTF_8))

        if (clipboardTextFits(text)) {
            return AndroidClipboardExtraction.Text(text, html, hash)
        }

        // Large text > 32 KiB: stream as .txt file
        val textDir = UniversalClipboardCacheManager.outgoingBatchDir(context, batchId)
        val textFile = File(textDir, "Clipboard Text.txt")
        val bytes = text.toByteArray(Charsets.UTF_8)
        textFile.writeBytes(bytes)
        val shaBase64 = android.util.Base64.encodeToString(
            MessageDigest.getInstance("SHA-256").digest(bytes),
            android.util.Base64.NO_WRAP,
        )
        return AndroidClipboardExtraction.Files(
            items = listOf(
                StagedAndroidClipboardItem(
                    file = textFile,
                    filename = "Clipboard Text.txt",
                    mimeType = "text/plain",
                    category = UniversalClipboardCategory.DOCUMENT,
                    size = bytes.size.toLong(),
                    sha256Base64 = shaBase64,
                    isTemporaryStagedFile = true,
                ),
            ),
            contentHash = hash,
        )
    }

    private fun stageUri(
        context: Context,
        uri: Uri,
        stagingDir: File,
        index: Int,
        settings: SYNQSettingsState,
    ): StagedAndroidClipboardItem? {
        val rawName = resolveDisplayName(context.contentResolver, uri) ?: "clipboard_item_${index + 1}"
        val mimeType = ClipboardMimeInspector.detectMimeType(context, uri, rawName)
        val safeName = sanitizeFilename(rawName, mimeType)
        val category = ClipboardMimeInspector.category(safeName, mimeType)
        if (!isCategoryEnabled(category, settings)) return null

        val destFile = uniqueFile(stagingDir, safeName)
        val digest = MessageDigest.getInstance("SHA-256")
        var totalBytes = 0L
        val buffer = ByteArray(256 * 1024)

        val copied = runCatching {
            context.contentResolver.openInputStream(uri)?.use { input ->
                BufferedOutputStream(FileOutputStream(destFile), 256 * 1024).use { output ->
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                        digest.update(buffer, 0, read)
                        totalBytes += read
                    }
                    output.flush()
                }
            } ?: return null
            true
        }.getOrDefault(false)

        if (!copied) {
            destFile.delete()
            return null
        }

        val shaBase64 = android.util.Base64.encodeToString(digest.digest(), android.util.Base64.NO_WRAP)
        return StagedAndroidClipboardItem(
            file = destFile,
            filename = destFile.name,
            mimeType = mimeType,
            category = category,
            size = totalBytes,
            sha256Base64 = shaBase64,
            isTemporaryStagedFile = true,
        )
    }

    private fun resolveDisplayName(resolver: ContentResolver, uri: Uri): String? {
        if (uri.scheme == ContentResolver.SCHEME_FILE) {
            return uri.lastPathSegment
        }
        return runCatching {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) cursor.getString(idx) else null
                } else null
            }
        }.getOrNull() ?: uri.lastPathSegment
    }

    private fun sanitizeFilename(name: String, mimeType: String): String {
        val base = name.substringAfterLast('/').substringAfterLast('\\')
            .replace(Regex("[\\u0000-\\u001f:]"), "_")
            .take(180)
            .ifBlank { "clipboard_item" }
        if ('.' in base) return base
        val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)
        return if (!ext.isNullOrBlank()) "$base.$ext" else base
    }

    private fun uniqueFile(dir: File, name: String): File {
        var candidate = File(dir, name)
        if (!candidate.exists()) return candidate
        val stem = name.substringBeforeLast('.', name)
        val ext = name.substringAfterLast('.', "")
        var i = 1
        while (candidate.exists()) {
            val next = if (ext.isNotEmpty()) "$stem ($i).$ext" else "$stem ($i)"
            candidate = File(dir, next)
            i++
        }
        return candidate
    }

    fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
}

object AndroidClipboardWriter {
    private const val CHANNEL_ID = "synq_universal_clipboard_v1"

    data class ReceivedClipboardItem(
        val index: Int,
        val file: File,
        val mimeType: String,
        val category: UniversalClipboardCategory,
    )

    fun writeFilesToClipboard(
        context: Context,
        items: List<ReceivedClipboardItem>,
        notificationsEnabled: Boolean,
    ): Boolean {
        if (items.isEmpty()) return false
        val sorted = items.sortedBy { it.index }
        val urisAndMimes = sorted.map { item ->
            UniversalClipboardCacheManager.createContentUri(context, item.file) to item.mimeType
        }
        val mimeTypes = urisAndMimes.map { it.second }.distinct().toTypedArray()
        val description = ClipDescription("SYNQ Universal Clipboard", mimeTypes)
        val clip = ClipData(description, ClipData.Item(urisAndMimes.first().first))
        for (idx in 1 until urisAndMimes.size) {
            clip.addItem(ClipData.Item(urisAndMimes[idx].first))
        }

        val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return false
        clipboard.setPrimaryClip(clip)

        if (notificationsEnabled) {
            showClipboardReadyNotification(context, sorted, urisAndMimes.first().first)
        }
        return true
    }

    private fun showClipboardReadyNotification(
        context: Context,
        items: List<ReceivedClipboardItem>,
        primaryUri: Uri,
    ) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Universal Clipboard", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Copied items synced from Mac"
            },
        )
        val label = if (items.size == 1) {
            when (items.first().category) {
                UniversalClipboardCategory.IMAGE -> "Image copied from Mac — ready to paste"
                UniversalClipboardCategory.VIDEO -> "Video copied from Mac — ready to paste"
                UniversalClipboardCategory.DOCUMENT ->
                    if (items.first().file.extension.equals("pdf", ignoreCase = true)) {
                        "PDF copied from Mac — ready to paste or share"
                    } else {
                        "Document copied from Mac — ready to paste or share"
                    }
                else -> "File copied from Mac — ready to paste or share"
            }
        } else {
            "${items.size} items copied from Mac"
        }

        val shareIntent = Intent(context, OpenClipboardFallbackActivity::class.java).apply {
            data = primaryUri
            putExtra(OpenClipboardFallbackActivity.EXTRA_MIME_TYPE, items.first().mimeType)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            primaryUri.toString().hashCode(),
            shareIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        manager.notify(
            8820,
            Notification.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_synq_notification)
                .setContentTitle("Universal Clipboard")
                .setContentText(label)
                .setContentIntent(pendingIntent)
                .setAutoCancel(true)
                .build(),
        )
    }
}

class OpenClipboardFallbackActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uri = intent?.data
        val mimeType = intent?.getStringExtra(EXTRA_MIME_TYPE) ?: "application/octet-stream"
        if (uri != null) {
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(shareIntent, "Share or open copied item").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            runCatching { startActivity(chooser) }
        }
        finish()
    }

    companion object {
        const val EXTRA_MIME_TYPE = "dev.synq.android.extra.CLIPBOARD_MIME_TYPE"
    }
}
