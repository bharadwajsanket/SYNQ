package dev.synq.android

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Test

class ManifestPermissionsTest {
    @Test
    fun manifestDeclaresOnlyRequiredPermissions() {
        val manifest = File("src/main/AndroidManifest.xml").readText()
        val declared = Regex("""<uses-permission android:name="([^"]+)"""")
            .findAll(manifest)
            .map { it.groupValues[1] }
            .toSet()

        assertEquals(
            setOf(
                "android.permission.INTERNET",
                "android.permission.CHANGE_WIFI_MULTICAST_STATE",
                "android.permission.POST_NOTIFICATIONS",
                "android.permission.FOREGROUND_SERVICE",
                "android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE",
                "android.permission.CALL_PHONE",
                "android.permission.READ_PHONE_STATE",
                "android.permission.ANSWER_PHONE_CALLS",
                "android.permission.READ_CONTACTS",
                "android.permission.SEND_SMS",
                "android.permission.CAMERA",
                "android.permission.REQUEST_INSTALL_PACKAGES",
                "android.permission.MODIFY_AUDIO_SETTINGS",
                "android.permission.MANAGE_ONGOING_CALLS",
                "android.permission.RECORD_AUDIO",
                "android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION",
                "android.permission.WAKE_LOCK",
                "android.permission.MANAGE_EXTERNAL_STORAGE",
            ),
            declared,
        )
    }
}
