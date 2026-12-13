package dev.synq.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UniversalClipboardTest {
    @Test
    fun mimeInspectorSniffsMagicBytesAccurately() {
        val png = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
        assertEquals("image/png", ClipboardMimeInspector.sniffMagicBytes(png))

        val jpeg = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xE0.toByte())
        assertEquals("image/jpeg", ClipboardMimeInspector.sniffMagicBytes(jpeg))

        val pdf = "%PDF-1.7".toByteArray(Charsets.US_ASCII)
        assertEquals("application/pdf", ClipboardMimeInspector.sniffMagicBytes(pdf))

        val heic = byteArrayOf(0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63)
        assertEquals("image/heic", ClipboardMimeInspector.sniffMagicBytes(heic))

        val mp4 = byteArrayOf(0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D)
        assertEquals("video/mp4", ClipboardMimeInspector.sniffMagicBytes(mp4))
    }

    @Test
    fun categoryMappingMatchesContentTypes() {
        assertEquals(UniversalClipboardCategory.IMAGE, ClipboardMimeInspector.category("photo.heic", "image/heic"))
        assertEquals(UniversalClipboardCategory.VIDEO, ClipboardMimeInspector.category("movie.mp4", "video/mp4"))
        assertEquals(UniversalClipboardCategory.DOCUMENT, ClipboardMimeInspector.category("slides.pdf", "application/pdf"))
        assertEquals(UniversalClipboardCategory.DOCUMENT, ClipboardMimeInspector.category("notes.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document"))
        assertEquals(UniversalClipboardCategory.OTHER, ClipboardMimeInspector.category("archive.zip", "application/zip"))
    }

    @Test
    fun syncEnginePreventsEchoLoopsAndDuplicates() {
        val engine = ClipboardSyncEngine()
        engine.recordReceived("hash_a", nowMs = 10_000L)
        assertTrue(engine.shouldSuppressOutgoing("hash_a", nowMs = 20_000L))
        assertFalse(engine.shouldSuppressOutgoing("hash_b", nowMs = 20_000L))
        assertFalse(engine.shouldSuppressOutgoing("hash_a", nowMs = 45_000L))

        engine.recordSent("hash_c", nowMs = 50_000L)
        assertTrue(engine.shouldSuppressOutgoing("hash_c", nowMs = 51_000L))
        assertFalse(engine.shouldSuppressOutgoing("hash_c", nowMs = 54_000L))

        engine.reset()
        assertFalse(engine.shouldSuppressOutgoing("hash_a", nowMs = 20_000L))
    }

    @Test
    fun categoryFilterRespectsSettingsState() {
        val state = SYNQSettingsState(
            deviceName = "Pixel",
            globalFeatures = mapOf(SYNQFeature.CLIPBOARD to true),
            deviceFeatures = emptyMap(),
            notificationApplications = emptyMap(),
            disabledNotificationPackages = emptySet(),
            directCallsEnabled = false,
            clipboardImagesEnabled = false,
            clipboardVideosEnabled = true,
            clipboardDocumentsEnabled = true,
        )
        assertFalse(AndroidClipboardExtractor.isCategoryEnabled(UniversalClipboardCategory.IMAGE, state))
        assertTrue(AndroidClipboardExtractor.isCategoryEnabled(UniversalClipboardCategory.VIDEO, state))
        assertTrue(AndroidClipboardExtractor.isCategoryEnabled(UniversalClipboardCategory.DOCUMENT, state))
    }
}
