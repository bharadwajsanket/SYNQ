package dev.synq.android

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

const val MAX_FAVOURITE_CONTACTS = 30

private fun contactNumberKey(number: String): String = number.filter(Char::isDigit)

enum class SYNQFeature(val key: String, val title: String) {
    CLIPBOARD("clipboard", "Universal Clipboard"),
    FILES("files", "File transfer"),
    NOTIFICATIONS("notifications", "Notification forwarding"),
    BATTERY("battery", "Battery status"),
    FIND_DEVICE("find_device", "Find Device"),
    PING("ping", "Ping"),
    LINKS("links", "Web links"),
    MEDIA("media", "Mac media controls"),
    CALLS("calls", "Calls from Mac"),
}

internal fun featureEnabledByLegacyPeer(feature: SYNQFeature): Boolean =
    feature !in setOf(SYNQFeature.CALLS, SYNQFeature.PING, SYNQFeature.LINKS, SYNQFeature.MEDIA)

data class ContactItem(
    val id: String = java.util.UUID.randomUUID().toString().lowercase(),
    val name: String,
    val number: String,
)

data class SYNQSettingsState(
    val deviceName: String,
    val globalFeatures: Map<SYNQFeature, Boolean>,
    val deviceFeatures: Map<String, Map<SYNQFeature, Boolean>>,
    val notificationApplications: Map<String, String>,
    val disabledNotificationPackages: Set<String>,
    val directCallsEnabled: Boolean,
    val themeMode: String = "system",
    val otpAssistanceEnabled: Boolean = false,
    val contactsSyncEnabled: Boolean = false,
    val favouriteContacts: List<ContactItem> = emptyList(),
    val lastContactsSyncAtMillis: Long? = null,
    val lastContactsSyncCount: Int? = null,
    val quietModeEnabled: Boolean = false,
    val quietModeUpdatedAt: Long = 0L,
    val fileBrowsingEnabled: Boolean = true,
    val customBrowsingPath: String? = null,
    val batteryWarningThreshold: Int = 20,
    val batteryCriticalThreshold: Int = 10,
    val clipboardTextEnabled: Boolean = true,
    val clipboardImagesEnabled: Boolean = true,
    val clipboardVideosEnabled: Boolean = true,
    val clipboardDocumentsEnabled: Boolean = true,
    val clipboardFilesEnabled: Boolean = true,
    val clipboardMacToAndroidEnabled: Boolean = true,
    val clipboardAndroidToMacEnabled: Boolean = true,
    val clipboardSensitiveProtectionEnabled: Boolean = true,
    val clipboardNotificationsEnabled: Boolean = true,
    val clipboardMaxTempStorageMB: Int = 512,
    val clipboardLargeFileThresholdMB: Int = 50,
)

internal fun effectiveFeatureEnabled(
    globalEnabled: Boolean,
    deviceEnabled: Boolean?,
): Boolean = globalEnabled && deviceEnabled != false

internal fun effectiveFeatureAvailable(localEnabled: Boolean, remoteEnabled: Boolean): Boolean =
    localEnabled && remoteEnabled

class SYNQSettings(context: Context, defaultDeviceName: String) {
    private val preferences = context.getSharedPreferences("synq.settings", Context.MODE_PRIVATE)
    private val mutableState = MutableStateFlow(load(defaultDeviceName))
    val state: StateFlow<SYNQSettingsState> = mutableState.asStateFlow()

    fun setDeviceName(value: String) {
        val name = value.trim().take(64).ifBlank { "Android device" }
        preferences.edit().putString(KEY_DEVICE_NAME, name).apply()
        mutableState.value = mutableState.value.copy(deviceName = name)
    }

    fun setGlobal(feature: SYNQFeature, enabled: Boolean) {
        preferences.edit().putBoolean("global.${feature.key}", enabled).apply()
        mutableState.value = mutableState.value.copy(
            globalFeatures = mutableState.value.globalFeatures + (feature to enabled),
        )
    }

    fun setForDevice(deviceId: String, feature: SYNQFeature, enabled: Boolean) {
        preferences.edit().putBoolean("device.$deviceId.${feature.key}", enabled).apply()
        val current = mutableState.value.deviceFeatures[deviceId].orEmpty() + (feature to enabled)
        mutableState.value = mutableState.value.copy(
            deviceFeatures = mutableState.value.deviceFeatures + (deviceId to current),
        )
    }

    fun isEnabled(feature: SYNQFeature, deviceId: String?): Boolean {
        val snapshot = mutableState.value
        return effectiveFeatureEnabled(
            globalEnabled = snapshot.globalFeatures[feature] != false,
            deviceEnabled = deviceId?.let { snapshot.deviceFeatures[it]?.get(feature) },
        )
    }

    @Synchronized
    fun observeNotificationApplication(packageName: String, applicationName: String) {
        val safePackage = packageName.take(256)
        val safeName = applicationName.take(128)
        if (safePackage.isBlank() || safeName.isBlank() || mutableState.value.notificationApplications[safePackage] == safeName) return
        preferences.edit().putString("$KEY_NOTIFICATION_APPLICATION_PREFIX$safePackage", safeName).apply()
        mutableState.value = mutableState.value.copy(
            notificationApplications = mutableState.value.notificationApplications + (safePackage to safeName),
        )
    }

    @Synchronized
    fun setNotificationApplicationEnabled(packageName: String, enabled: Boolean, applicationName: String? = null) {
        val safePackage = packageName.trim().take(256)
        if (safePackage.isBlank()) return
        if (!applicationName.isNullOrBlank()) {
            observeNotificationApplication(safePackage, applicationName)
        }
        val disabled = if (enabled) {
            mutableState.value.disabledNotificationPackages - safePackage
        } else {
            mutableState.value.disabledNotificationPackages + safePackage
        }
        preferences.edit().putStringSet(KEY_DISABLED_NOTIFICATION_PACKAGES, disabled).apply()
        mutableState.value = mutableState.value.copy(disabledNotificationPackages = disabled)
    }

    @Synchronized
    fun isNotificationApplicationEnabled(packageName: String): Boolean {
        val safePackage = packageName.trim()
        return safePackage.isNotBlank() && safePackage !in mutableState.value.disabledNotificationPackages
    }

    @Synchronized
    fun pruneRemovedPackages(installedPackages: Set<String>) {
        val removed = mutableState.value.notificationApplications.keys - installedPackages
        if (removed.isEmpty()) return
        val editor = preferences.edit()
        removed.forEach { pkg ->
            editor.remove("$KEY_NOTIFICATION_APPLICATION_PREFIX$pkg")
        }
        editor.apply()
        mutableState.value = mutableState.value.copy(
            notificationApplications = mutableState.value.notificationApplications - removed,
        )
    }

    fun setDirectCallsEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_DIRECT_CALLS_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(directCallsEnabled = enabled)
    }

    fun setThemeMode(mode: String) {
        val safeMode = if (mode in setOf("system", "light", "dark")) mode else "system"
        preferences.edit().putString(KEY_THEME_MODE, safeMode).apply()
        mutableState.value = mutableState.value.copy(themeMode = safeMode)
    }

    fun setOtpAssistanceEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_OTP_ASSISTANCE_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(otpAssistanceEnabled = enabled)
    }

    fun setFileBrowsingEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_FILE_BROWSING_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(fileBrowsingEnabled = enabled)
    }

    fun setCustomBrowsingPath(path: String?) {
        val editor = preferences.edit()
        if (path.isNullOrBlank()) {
            editor.remove(KEY_CUSTOM_BROWSING_PATH)
        } else {
            editor.putString(KEY_CUSTOM_BROWSING_PATH, path.trim())
        }
        editor.apply()
        mutableState.value = mutableState.value.copy(customBrowsingPath = path?.trim()?.ifBlank { null })
    }

    fun removeDevice(deviceId: String) {
        val editor = preferences.edit()
        SYNQFeature.entries.forEach { editor.remove("device.$deviceId.${it.key}") }
        editor.apply()
        mutableState.value = mutableState.value.copy(deviceFeatures = mutableState.value.deviceFeatures - deviceId)
    }

    fun setContactsSyncEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CONTACTS_SYNC_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(contactsSyncEnabled = enabled)
    }

    fun setQuietModeEnabled(enabled: Boolean, updatedAt: Long = System.currentTimeMillis()) {
        preferences.edit()
            .putBoolean(KEY_QUIET_MODE_ENABLED, enabled)
            .putLong(KEY_QUIET_MODE_UPDATED_AT, updatedAt)
            .apply()
        mutableState.value = mutableState.value.copy(
            quietModeEnabled = enabled,
            quietModeUpdatedAt = updatedAt,
        )
    }

    fun recordContactsSync(count: Int) {
        val timestamp = System.currentTimeMillis()
        val safeCount = count.coerceAtLeast(0)
        preferences.edit()
            .putLong(KEY_LAST_CONTACTS_SYNC_AT, timestamp)
            .putInt(KEY_LAST_CONTACTS_SYNC_COUNT, safeCount)
            .apply()
        mutableState.value = mutableState.value.copy(
            lastContactsSyncAtMillis = timestamp,
            lastContactsSyncCount = safeCount,
        )
    }

    @Synchronized
    fun addFavouriteContact(name: String, number: String): Boolean {
        val trimmedName = name.trim()
        val trimmedNumber = number.trim()
        if (trimmedName.isBlank() || trimmedNumber.isBlank()) return false
        val current = mutableState.value.favouriteContacts
        val numberKey = contactNumberKey(trimmedNumber)
        if (numberKey.isBlank()) return false
        val existingIndex = current.indexOfFirst { contactNumberKey(it.number) == numberKey }
        val updated = if (existingIndex >= 0) {
            current.toMutableList().also { it[existingIndex] = it[existingIndex].copy(name = trimmedName, number = trimmedNumber) }
        } else {
            if (current.size >= MAX_FAVOURITE_CONTACTS) return false
            current + ContactItem(name = trimmedName, number = trimmedNumber)
        }
        saveFavouriteContacts(updated)
        return true
    }

    @Synchronized
    fun setBatteryWarningThreshold(value: Int) {
        val clamped = value.coerceIn(5, 50)
        preferences.edit().putInt(KEY_BATTERY_WARNING_THRESHOLD, clamped).apply()
        mutableState.value = mutableState.value.copy(batteryWarningThreshold = clamped)
    }

    @Synchronized
    fun setBatteryCriticalThreshold(value: Int) {
        val clamped = value.coerceIn(1, 25)
        preferences.edit().putInt(KEY_BATTERY_CRITICAL_THRESHOLD, clamped).apply()
        mutableState.value = mutableState.value.copy(batteryCriticalThreshold = clamped)
    }

    fun setClipboardTextEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_TEXT_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardTextEnabled = enabled)
    }

    fun setClipboardImagesEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_IMAGES_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardImagesEnabled = enabled)
    }

    fun setClipboardVideosEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_VIDEOS_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardVideosEnabled = enabled)
    }

    fun setClipboardDocumentsEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_DOCUMENTS_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardDocumentsEnabled = enabled)
    }

    fun setClipboardFilesEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_FILES_ENABLED, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardFilesEnabled = enabled)
    }

    fun setClipboardMacToAndroidEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_MAC_TO_ANDROID, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardMacToAndroidEnabled = enabled)
    }

    fun setClipboardAndroidToMacEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_ANDROID_TO_MAC, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardAndroidToMacEnabled = enabled)
    }

    fun setClipboardSensitiveProtectionEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_SENSITIVE_PROTECTION, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardSensitiveProtectionEnabled = enabled)
    }

    fun setClipboardNotificationsEnabled(enabled: Boolean) {
        preferences.edit().putBoolean(KEY_CLIPBOARD_NOTIFICATIONS, enabled).apply()
        mutableState.value = mutableState.value.copy(clipboardNotificationsEnabled = enabled)
    }

    fun setClipboardMaxTempStorageMB(value: Int) {
        val clamped = value.coerceIn(64, 2048)
        preferences.edit().putInt(KEY_CLIPBOARD_MAX_TEMP_STORAGE_MB, clamped).apply()
        mutableState.value = mutableState.value.copy(clipboardMaxTempStorageMB = clamped)
    }

    fun setClipboardLargeFileThresholdMB(value: Int) {
        val clamped = value.coerceIn(10, 500)
        preferences.edit().putInt(KEY_CLIPBOARD_LARGE_FILE_THRESHOLD_MB, clamped).apply()
        mutableState.value = mutableState.value.copy(clipboardLargeFileThresholdMB = clamped)
    }

    @Synchronized
    fun removeFavouriteContact(id: String) {
        val updated = mutableState.value.favouriteContacts.filterNot { it.id == id }
        saveFavouriteContacts(updated)
    }

    @Synchronized
    fun setFavouriteContacts(list: List<ContactItem>) {
        saveFavouriteContacts(list)
    }

    @Synchronized
    private fun saveFavouriteContacts(list: List<ContactItem>) {
        val seenNumbers = mutableSetOf<String>()
        val safeList = list.asSequence()
            .map { it.copy(name = it.name.trim(), number = it.number.trim()) }
            .filter { it.name.isNotBlank() && it.number.isNotBlank() && contactNumberKey(it.number).isNotBlank() }
            .filter { seenNumbers.add(contactNumberKey(it.number)) }
            .take(MAX_FAVOURITE_CONTACTS)
            .toList()
        val array = org.json.JSONArray()
        safeList.forEach {
            array.put(org.json.JSONObject().put("id", it.id).put("name", it.name).put("number", it.number))
        }
        preferences.edit().putString(KEY_FAVOURITE_CONTACTS, array.toString()).apply()
        mutableState.value = mutableState.value.copy(favouriteContacts = safeList)
    }

    private fun load(defaultDeviceName: String): SYNQSettingsState {
        val globals = SYNQFeature.entries.associateWith {
            preferences.getBoolean("global.${it.key}", true)
        }
        val perDevice = mutableMapOf<String, MutableMap<SYNQFeature, Boolean>>()
        preferences.all.forEach { (key, value) ->
            if (!key.startsWith("device.") || value !is Boolean) return@forEach
            SYNQFeature.entries.firstOrNull { key.endsWith(".${it.key}") }?.let { feature ->
                val deviceId = key.removePrefix("device.").removeSuffix(".${feature.key}")
                if (deviceId.isNotBlank()) perDevice.getOrPut(deviceId, ::mutableMapOf)[feature] = value
            }
        }
        val notificationApplications = preferences.all.mapNotNull { (key, value) ->
            if (!key.startsWith(KEY_NOTIFICATION_APPLICATION_PREFIX) || value !is String) return@mapNotNull null
            val packageName = key.removePrefix(KEY_NOTIFICATION_APPLICATION_PREFIX)
            if (packageName.isBlank() || value.isBlank()) null else packageName to value
        }.toMap()

        val favouritesJson = preferences.getString(KEY_FAVOURITE_CONTACTS, null)
        val favouriteContacts = mutableListOf<ContactItem>()
        if (!favouritesJson.isNullOrBlank()) {
            runCatching {
                val array = org.json.JSONArray(favouritesJson)
                for (i in 0 until array.length()) {
                    val obj = array.getJSONObject(i)
                    favouriteContacts.add(
                        ContactItem(
                            id = obj.optString("id", java.util.UUID.randomUUID().toString()),
                            name = obj.getString("name"),
                            number = obj.getString("number"),
                        )
                    )
                }
            }
        }

        val safeFavourites = sanitizeFavouriteContacts(favouriteContacts)
        return SYNQSettingsState(
            deviceName = preferences.getString(KEY_DEVICE_NAME, null) ?: defaultDeviceName,
            globalFeatures = globals,
            deviceFeatures = perDevice,
            notificationApplications = notificationApplications,
            disabledNotificationPackages = preferences.getStringSet(KEY_DISABLED_NOTIFICATION_PACKAGES, emptySet()).orEmpty(),
            directCallsEnabled = preferences.getBoolean(KEY_DIRECT_CALLS_ENABLED, false),
            themeMode = preferences.getString(KEY_THEME_MODE, "system") ?: "system",
            otpAssistanceEnabled = preferences.getBoolean(KEY_OTP_ASSISTANCE_ENABLED, false),
            contactsSyncEnabled = preferences.getBoolean(KEY_CONTACTS_SYNC_ENABLED, false),
            favouriteContacts = safeFavourites,
            lastContactsSyncAtMillis = preferences.getLong(KEY_LAST_CONTACTS_SYNC_AT, 0L).takeIf { it > 0L },
            lastContactsSyncCount = preferences.getInt(KEY_LAST_CONTACTS_SYNC_COUNT, -1).takeIf { it >= 0 },
            quietModeEnabled = preferences.getBoolean(KEY_QUIET_MODE_ENABLED, false),
            quietModeUpdatedAt = preferences.getLong(KEY_QUIET_MODE_UPDATED_AT, 0L),
            fileBrowsingEnabled = preferences.getBoolean(KEY_FILE_BROWSING_ENABLED, true),
            customBrowsingPath = preferences.getString(KEY_CUSTOM_BROWSING_PATH, null),
            batteryWarningThreshold = preferences.getInt(KEY_BATTERY_WARNING_THRESHOLD, 20),
            batteryCriticalThreshold = preferences.getInt(KEY_BATTERY_CRITICAL_THRESHOLD, 10),
            clipboardTextEnabled = preferences.getBoolean(KEY_CLIPBOARD_TEXT_ENABLED, true),
            clipboardImagesEnabled = preferences.getBoolean(KEY_CLIPBOARD_IMAGES_ENABLED, true),
            clipboardVideosEnabled = preferences.getBoolean(KEY_CLIPBOARD_VIDEOS_ENABLED, true),
            clipboardDocumentsEnabled = preferences.getBoolean(KEY_CLIPBOARD_DOCUMENTS_ENABLED, true),
            clipboardFilesEnabled = preferences.getBoolean(KEY_CLIPBOARD_FILES_ENABLED, true),
            clipboardMacToAndroidEnabled = preferences.getBoolean(KEY_CLIPBOARD_MAC_TO_ANDROID, true),
            clipboardAndroidToMacEnabled = preferences.getBoolean(KEY_CLIPBOARD_ANDROID_TO_MAC, true),
            clipboardSensitiveProtectionEnabled = preferences.getBoolean(KEY_CLIPBOARD_SENSITIVE_PROTECTION, true),
            clipboardNotificationsEnabled = preferences.getBoolean(KEY_CLIPBOARD_NOTIFICATIONS, true),
            clipboardMaxTempStorageMB = preferences.getInt(KEY_CLIPBOARD_MAX_TEMP_STORAGE_MB, 512).coerceIn(64, 2048),
            clipboardLargeFileThresholdMB = preferences.getInt(KEY_CLIPBOARD_LARGE_FILE_THRESHOLD_MB, 50).coerceIn(10, 500),
        )
    }

    private fun sanitizeFavouriteContacts(list: List<ContactItem>): List<ContactItem> {
        val seenNumbers = mutableSetOf<String>()
        return list.asSequence()
            .map { it.copy(name = it.name.trim(), number = it.number.trim()) }
            .filter { it.name.isNotBlank() && it.number.isNotBlank() && contactNumberKey(it.number).isNotBlank() }
            .filter { seenNumbers.add(contactNumberKey(it.number)) }
            .take(MAX_FAVOURITE_CONTACTS)
            .toList()
    }

    companion object {
        private const val KEY_DEVICE_NAME = "device_name"
        private const val KEY_NOTIFICATION_APPLICATION_PREFIX = "notification.application."
        private const val KEY_DISABLED_NOTIFICATION_PACKAGES = "notification.disabled_packages"
        private const val KEY_DIRECT_CALLS_ENABLED = "calls.direct_enabled"
        private const val KEY_THEME_MODE = "theme_mode"
        private const val KEY_OTP_ASSISTANCE_ENABLED = "otp_assistance_enabled"
        private const val KEY_CONTACTS_SYNC_ENABLED = "contacts_sync_enabled"
        private const val KEY_FAVOURITE_CONTACTS = "favourite_contacts"
        private const val KEY_LAST_CONTACTS_SYNC_AT = "contacts_sync_at"
        private const val KEY_LAST_CONTACTS_SYNC_COUNT = "contacts_sync_count"
        private const val KEY_QUIET_MODE_ENABLED = "quiet_mode.enabled"
        private const val KEY_QUIET_MODE_UPDATED_AT = "quiet_mode.updated_at"
        private const val KEY_FILE_BROWSING_ENABLED = "files.browsing_enabled"
        private const val KEY_CUSTOM_BROWSING_PATH = "files.custom_browsing_path"
        private const val KEY_BATTERY_WARNING_THRESHOLD = "battery.warning_threshold"
        private const val KEY_BATTERY_CRITICAL_THRESHOLD = "battery.critical_threshold"
        private const val KEY_CLIPBOARD_TEXT_ENABLED = "clipboard.text_enabled"
        private const val KEY_CLIPBOARD_IMAGES_ENABLED = "clipboard.images_enabled"
        private const val KEY_CLIPBOARD_VIDEOS_ENABLED = "clipboard.videos_enabled"
        private const val KEY_CLIPBOARD_DOCUMENTS_ENABLED = "clipboard.documents_enabled"
        private const val KEY_CLIPBOARD_FILES_ENABLED = "clipboard.files_enabled"
        private const val KEY_CLIPBOARD_MAC_TO_ANDROID = "clipboard.mac_to_android"
        private const val KEY_CLIPBOARD_ANDROID_TO_MAC = "clipboard.android_to_mac"
        private const val KEY_CLIPBOARD_SENSITIVE_PROTECTION = "clipboard.sensitive_protection"
        private const val KEY_CLIPBOARD_NOTIFICATIONS = "clipboard.notifications"
        private const val KEY_CLIPBOARD_MAX_TEMP_STORAGE_MB = "clipboard.max_temp_storage_mb"
        private const val KEY_CLIPBOARD_LARGE_FILE_THRESHOLD_MB = "clipboard.large_file_threshold_mb"
    }
}
