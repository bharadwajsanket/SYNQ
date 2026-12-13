package dev.synq.android

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.storage.StorageManager
import android.provider.Settings
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.DisposableEffect
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import dev.synq.android.ui.theme.SYNQLiquidGlass.lightweightSurface
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Cast
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.FolderOpen
import androidx.compose.material.icons.rounded.FolderShared
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Phone
import androidx.compose.material.icons.rounded.Public
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material.icons.rounded.Storage
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.synq.core.discovery.DiscoveredPeer
import java.io.File

internal data class SettingsSearchEntry(
    val title: String,
    val subtitle: String,
    val keywords: String,
    val subpage: SettingsSubpage,
)

internal val SETTINGS_SEARCH_CATALOG = listOf(
    SettingsSearchEntry("Local Network", "Discovery, Wi-Fi connection & nearby peers", "lan wifi bonjour mdns discovery connection network", SettingsSubpage.LOCAL_NETWORK),
    SettingsSearchEntry("Universal Clipboard", "Sync text, images, videos & documents with Mac", "clipboard paste copy universal auto sync rich text images videos pdf", SettingsSubpage.UNIVERSAL_CLIPBOARD),
    SettingsSearchEntry("Remote Directory & Shared Drive", "Choose drive or folder your Mac can browse", "remote directory folder drive storage internal sd usb downloads documents browse files path", SettingsSubpage.SYNQ_LINK),
    SettingsSearchEntry("SYNQ Link", "Encrypted file transfers, web links & remote browsing", "synq link transfer file share send receive url web link handoff", SettingsSubpage.SYNQ_LINK),
    SettingsSearchEntry("SYNQ View", "Screen & audio mirroring to Mac", "synq view mirror screen cast audio streaming accessibility", SettingsSubpage.SYNQ_VIEW),
    SettingsSearchEntry("Call Settings", "Direct calls, contact sync & favourites", "call phone contacts favourites dialer", SettingsSubpage.CALL_SETTINGS),
    SettingsSearchEntry("Notifications", "Forwarding, Quiet Mode & app filters", "notifications alerts quiet mode silent dnd app filter", SettingsSubpage.NOTIFICATIONS),
    SettingsSearchEntry("Trusted Devices", "Paired Macs, Androids & unpair devices", "trusted devices pair unpair qr mac", SettingsSubpage.TRUSTED_DEVICES),
    SettingsSearchEntry("Permissions & Privacy", "Sensitive clips, OTP, remote directory & Android permissions", "permissions privacy otp password manager all files access remote browsing", SettingsSubpage.PERMISSIONS_PRIVACY),
    SettingsSearchEntry("Appearance", "Light, dark or system theme", "appearance theme dark light system color liquid glass", SettingsSubpage.APPEARANCE),
    SettingsSearchEntry("About SYNQ", "Device name, version & software updates", "about synq version update check device name diagnostics", SettingsSubpage.ABOUT),
)

internal fun fuzzyMatchScore(rawQuery: String, rawCandidate: String): Int {
    val query = rawQuery.trim().lowercase()
    if (query.isEmpty()) return 0
    val candidate = rawCandidate.lowercase()
    if (candidate == query) return 1000
    if (candidate.startsWith(query)) return 850
    val idx = candidate.indexOf(query)
    if (idx >= 0) {
        val wordBoundary = idx == 0 || !candidate[idx - 1].isLetterOrDigit()
        return (if (wordBoundary) 720 else 620) - idx.coerceAtMost(80)
    }

    // Token-based + subsequence fuzzy match
    val tokens = query.split(Regex("\\s+")).filter { it.isNotEmpty() }
    if (tokens.size > 1 && tokens.all { token -> fuzzyMatchScore(token, candidate) > 0 }) {
        return 520 + tokens.sumOf { fuzzyMatchScore(it, candidate) / 10 }
    }

    var qi = 0
    var consecutive = 0
    var score = 0
    var firstMatch = -1
    for (ci in candidate.indices) {
        if (qi < query.length && candidate[ci] == query[qi]) {
            if (firstMatch < 0) firstMatch = ci
            consecutive += 1
            val isBoundary = ci == 0 || !candidate[ci - 1].isLetterOrDigit()
            score += 18 + (consecutive * 12) + (if (isBoundary) 20 else 0)
            qi += 1
        } else {
            consecutive = 0
        }
    }
    if (qi < query.length) return 0
    val span = (candidate.length - firstMatch).coerceAtLeast(1)
    return (score - span / 4).coerceAtLeast(120)
}

internal fun searchSettingsEntries(query: String): List<SettingsSearchEntry> {
    val trimmed = query.trim()
    if (trimmed.isEmpty()) return emptyList()
    return SETTINGS_SEARCH_CATALOG
        .mapNotNull { entry ->
            val best = maxOf(
                fuzzyMatchScore(trimmed, entry.title) * 2,
                fuzzyMatchScore(trimmed, entry.subtitle),
                fuzzyMatchScore(trimmed, entry.keywords),
            )
            if (best > 0) entry to best else null
        }
        .sortedByDescending { it.second }
        .map { it.first }
}

internal enum class SettingsSubpage(val title: String) {
    LOCAL_NETWORK("Local Network"),
    UNIVERSAL_CLIPBOARD("Universal Clipboard"),
    SYNQ_LINK("SYNQ Link"),
    SYNQ_VIEW("SYNQ View"),
    CALL_SETTINGS("Call Settings"),
    NOTIFICATIONS("Notifications"),
    TRUSTED_DEVICES("Trusted Devices"),
    PERMISSIONS_PRIVACY("Permissions & Privacy"),
    APPEARANCE("Appearance"),
    ABOUT("About SYNQ"),
}

@Composable
internal fun SettingsHubScreen(
    state: SYNQSettingsState,
    pairing: PairingCoordinator,
    settings: SYNQSettings,
    peers: List<DiscoveredPeer>,
    trustedDevices: List<TrustedDevice>,
    contactsPermissionGranted: Boolean,
    remoteFeatures: Map<SYNQFeature, Boolean>,
    updateManager: SYNQUpdateManager,
    updateStatus: UpdateStatus,
    onDeviceNameChanged: (String) -> Unit,
    onGlobalFeatureChanged: (SYNQFeature, Boolean) -> Unit,
    onDirectCallsChanged: (Boolean) -> Unit,
    onContactsSyncChanged: (Boolean) -> Unit,
    onAddFavouriteContact: (String, String) -> Boolean,
    onRemoveFavouriteContact: (String) -> Unit,
    onPickContact: () -> Unit,
    onNavigateToNotificationApps: () -> Unit,
    onNavigateToDevices: () -> Unit,
    onTurnOff: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var activeSubpage by rememberSaveable { mutableStateOf<SettingsSubpage?>(null) }
    val pairingState by pairing.state.collectAsStateWithLifecycle()
    val clipboardStatus by pairing.clipboardStatus.collectAsStateWithLifecycle()
    val fileTransferStatus by pairing.fileTransferStatus.collectAsStateWithLifecycle()
    val isMirroring = ScreenMirrorService.instance != null

    BackHandler(enabled = activeSubpage != null) {
        activeSubpage = null
    }

    AnimatedContent(
        targetState = activeSubpage,
        transitionSpec = { fadeIn() togetherWith fadeOut() },
        label = "settings_navigation",
        modifier = modifier.fillMaxSize(),
    ) { subpage ->
        if (subpage == null) {
            SettingsIndexScreen(
                state = state,
                pairingState = pairingState,
                trustedDevicesCount = trustedDevices.size,
                isMirroring = isMirroring,
                onSelect = { activeSubpage = it },
            )
        } else {
            Column(modifier = Modifier.fillMaxSize()) {
                SubpageHeader(title = subpage.title, onBack = { activeSubpage = null })
                when (subpage) {
                    SettingsSubpage.LOCAL_NETWORK -> LocalNetworkSettingsPage(
                        pairingState = pairingState,
                        peers = peers,
                        onOpenDevices = onNavigateToDevices,
                    )
                    SettingsSubpage.UNIVERSAL_CLIPBOARD -> UniversalClipboardSettingsPage(
                        state = state,
                        pairing = pairing,
                        settings = settings,
                        pairingState = pairingState,
                        clipboardStatus = clipboardStatus,
                        remoteFeatures = remoteFeatures,
                        onMasterChanged = { onGlobalFeatureChanged(SYNQFeature.CLIPBOARD, it) },
                    )
                    SettingsSubpage.SYNQ_LINK -> SynqLinkSettingsPage(
                        state = state,
                        pairingState = pairingState,
                        fileTransferStatus = fileTransferStatus,
                        onFilesToggle = { onGlobalFeatureChanged(SYNQFeature.FILES, it) },
                        onLinksToggle = { onGlobalFeatureChanged(SYNQFeature.LINKS, it) },
                        onFileBrowsingToggle = settings::setFileBrowsingEnabled,
                        onCustomPathChanged = settings::setCustomBrowsingPath,
                    )
                    SettingsSubpage.SYNQ_VIEW -> SynqViewSettingsPage(
                        pairingState = pairingState,
                        isMirroring = isMirroring,
                    )
                    SettingsSubpage.CALL_SETTINGS -> CallSettingsPage(
                        state = state,
                        contactsPermissionGranted = contactsPermissionGranted,
                        onCallsFeatureChanged = { onGlobalFeatureChanged(SYNQFeature.CALLS, it) },
                        onDirectCallsChanged = onDirectCallsChanged,
                        onContactsSyncChanged = onContactsSyncChanged,
                        onAddFavourite = onAddFavouriteContact,
                        onRemoveFavourite = onRemoveFavouriteContact,
                        onPickContact = onPickContact,
                    )
                    SettingsSubpage.NOTIFICATIONS -> NotificationsSettingsPage(
                        state = state,
                        settings = settings,
                        onNotificationsToggle = { onGlobalFeatureChanged(SYNQFeature.NOTIFICATIONS, it) },
                        onQuietModeToggle = settings::setQuietModeEnabled,
                        onOpenAppFilters = onNavigateToNotificationApps,
                    )
                    SettingsSubpage.TRUSTED_DEVICES -> TrustedDevicesSettingsPage(
                        pairing = pairing,
                        pairingState = pairingState,
                        trustedDevices = trustedDevices,
                        onOpenDevices = onNavigateToDevices,
                    )
                    SettingsSubpage.PERMISSIONS_PRIVACY -> PermissionsPrivacySettingsPage(
                        state = state,
                        settings = settings,
                        contactsPermissionGranted = contactsPermissionGranted,
                    )
                    SettingsSubpage.APPEARANCE -> AppearanceSettingsPage(
                        currentMode = state.themeMode,
                        onSelectMode = settings::setThemeMode,
                    )
                    SettingsSubpage.ABOUT -> AboutSynqSettingsPage(
                        state = state,
                        pairing = pairing,
                        updateManager = updateManager,
                        updateStatus = updateStatus,
                        onDeviceNameChanged = onDeviceNameChanged,
                        onTurnOff = onTurnOff,
                    )
                }
            }
        }
    }
}

@Composable
private fun SettingsIndexScreen(
    state: SYNQSettingsState,
    pairingState: PairingState,
    trustedDevicesCount: Int,
    isMirroring: Boolean,
    onSelect: (SettingsSubpage) -> Unit,
) {
    val connectionSummary = when (pairingState) {
        is PairingState.Connected -> "Connected · ${pairingState.peerName}"
        is PairingState.Connecting -> "Connecting…"
        is PairingState.Verification -> "Confirmation required"
        is PairingState.Failed -> "Connection failed"
        PairingState.Idle -> "Not connected"
    }
    val clipboardEnabled = state.globalFeatures[SYNQFeature.CLIPBOARD] != false
    var searchQuery by rememberSaveable { mutableStateOf("") }
    val searchResults = remember(searchQuery) { searchSettingsEntries(searchQuery) }

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        item {
            OutlinedTextField(
                value = searchQuery,
                onValueChange = { searchQuery = it },
                placeholder = { Text("Search settings (e.g. drive, clipboard, theme)…", maxLines = 1, overflow = TextOverflow.Ellipsis) },
                leadingIcon = {
                    Icon(Icons.Rounded.Search, contentDescription = "Search settings")
                },
                trailingIcon = {
                    if (searchQuery.isNotEmpty()) {
                        IconButton(onClick = { searchQuery = "" }) {
                            Icon(Icons.Rounded.Close, contentDescription = "Clear search")
                        }
                    }
                },
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                modifier = Modifier.fillMaxWidth(),
            )
        }

        if (searchQuery.isNotBlank()) {
            item {
                if (searchResults.isEmpty()) {
                    SettingsSectionCard {
                        Text(
                            text = "No settings match \"$searchQuery\"",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(18.dp),
                        )
                    }
                } else {
                    SettingsGroup(title = "Search Results") {
                        searchResults.forEachIndexed { index, entry ->
                            if (index > 0) GroupDivider()
                            SettingsNavRow(
                                icon = Icons.Rounded.Search,
                                title = entry.title,
                                subtitle = entry.subtitle,
                                onClick = { onSelect(entry.subpage) },
                            )
                        }
                    }
                }
            }
            return@LazyColumn
        }
        item {
            SettingsGroup(title = "Connection") {
                SettingsNavRow(
                    icon = Icons.Rounded.Wifi,
                    title = "Local Network",
                    subtitle = connectionSummary,
                    onClick = { onSelect(SettingsSubpage.LOCAL_NETWORK) },
                )
            }
        }

        item {
            SettingsGroup(title = "Sharing") {
                SettingsNavRow(
                    icon = Icons.Rounded.ContentPaste,
                    title = "Universal Clipboard",
                    subtitle = if (clipboardEnabled) "Text, images, videos, documents" else "Off",
                    onClick = { onSelect(SettingsSubpage.UNIVERSAL_CLIPBOARD) },
                )
                GroupDivider()
                SettingsNavRow(
                    icon = Icons.Rounded.FolderShared,
                    title = "SYNQ Link",
                    subtitle = if (state.globalFeatures[SYNQFeature.FILES] != false) "Encrypted file transfer & browsing" else "Off",
                    onClick = { onSelect(SettingsSubpage.SYNQ_LINK) },
                )
                GroupDivider()
                SettingsNavRow(
                    icon = Icons.Rounded.Cast,
                    title = "SYNQ View",
                    subtitle = if (isMirroring) "Mirroring active" else "Screen & audio mirroring",
                    onClick = { onSelect(SettingsSubpage.SYNQ_VIEW) },
                )
            }
        }

        item {
            SettingsGroup(title = "Calls & Notifications") {
                SettingsNavRow(
                    icon = Icons.Rounded.Phone,
                    title = "Call Settings",
                    subtitle = if (state.directCallsEnabled) "Direct call controls enabled" else "Call notifications & favourites",
                    onClick = { onSelect(SettingsSubpage.CALL_SETTINGS) },
                )
                GroupDivider()
                SettingsNavRow(
                    icon = Icons.Rounded.Notifications,
                    title = "Notifications",
                    subtitle = if (state.quietModeEnabled) "Quiet Mode active" else "Forwarding, alerts & app filters",
                    onClick = { onSelect(SettingsSubpage.NOTIFICATIONS) },
                )
            }
        }

        item {
            SettingsGroup(title = "Privacy & Security") {
                SettingsNavRow(
                    icon = Icons.Rounded.Devices,
                    title = "Trusted Devices",
                    subtitle = if (trustedDevicesCount == 0) "No paired devices" else "$trustedDevicesCount paired",
                    onClick = { onSelect(SettingsSubpage.TRUSTED_DEVICES) },
                )
                GroupDivider()
                SettingsNavRow(
                    icon = Icons.Rounded.Security,
                    title = "Permissions & Privacy",
                    subtitle = "Access, clipboard & folder privacy",
                    onClick = { onSelect(SettingsSubpage.PERMISSIONS_PRIVACY) },
                )
            }
        }

        item {
            SettingsGroup(title = "App") {
                SettingsNavRow(
                    icon = Icons.Rounded.Palette,
                    title = "Appearance",
                    subtitle = when (state.themeMode) {
                        "light" -> "Light"
                        "dark" -> "Dark"
                        else -> "System default"
                    },
                    onClick = { onSelect(SettingsSubpage.APPEARANCE) },
                )
                GroupDivider()
                SettingsNavRow(
                    icon = Icons.Rounded.Info,
                    title = "About SYNQ",
                    subtitle = "${state.deviceName} · Diagnostics & updates",
                    onClick = { onSelect(SettingsSubpage.ABOUT) },
                )
            }
        }
    }
}

@Composable
private fun SubpageHeader(title: String, onBack: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 8.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(onClick = onBack) {
            Icon(Icons.AutoMirrored.Rounded.ArrowBack, contentDescription = "Back")
        }
        Text(
            text = title,
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.SemiBold,
        )
    }
}

private val SynqSubpagePadding = PaddingValues(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 112.dp)

@Composable
private fun SettingsSectionCard(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .lightweightSurface(shape = RoundedCornerShape(20.dp)),
        content = content,
    )
}

@Composable
private fun SettingsGroup(title: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            text = title.uppercase(),
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.primary,
            modifier = Modifier.padding(horizontal = 6.dp),
        )
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .lightweightSurface(shape = RoundedCornerShape(18.dp)),
        ) {
            content()
        }
    }
}

@Composable
private fun SettingsNavRow(
    icon: ImageVector,
    title: String,
    subtitle: String,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(22.dp),
        )
        Spacer(Modifier.width(14.dp))
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
            Text(
                subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Icon(
            imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun GroupDivider() {
    HorizontalDivider(
        modifier = Modifier.padding(horizontal = 16.dp),
        color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.45f),
    )
}

// MARK: - Subpage: Local Network

@Composable
private fun LocalNetworkSettingsPage(
    pairingState: PairingState,
    peers: List<DiscoveredPeer>,
    onOpenDevices: () -> Unit,
) {
    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item {
            SettingsSectionCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Connection Status", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    val statusText = when (pairingState) {
                        is PairingState.Connected -> "Connected to ${pairingState.peerName}"
                        is PairingState.Connecting -> "Connecting to ${pairingState.peerName}…"
                        is PairingState.Verification -> "Awaiting pairing confirmation"
                        is PairingState.Failed -> pairingState.message
                        PairingState.Idle -> "Disconnected"
                    }
                    Text(statusText, style = MaterialTheme.typography.bodyMedium)
                    Text("Nearby NSD peers discovered: ${peers.size}", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        item {
            Button(onClick = onOpenDevices, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp)) {
                Text("Open Devices & Discovery")
            }
        }
    }
}

// MARK: - Subpage: Universal Clipboard

@Composable
private fun UniversalClipboardSettingsPage(
    state: SYNQSettingsState,
    pairing: PairingCoordinator,
    settings: SYNQSettings,
    pairingState: PairingState,
    clipboardStatus: String?,
    remoteFeatures: Map<SYNQFeature, Boolean>,
    onMasterChanged: (Boolean) -> Unit,
) {
    val context = LocalContext.current
    var cacheBytes by remember { mutableStateOf(UniversalClipboardCacheManager.currentCacheSizeBytes(context)) }
    val enabled = state.globalFeatures[SYNQFeature.CLIPBOARD] != false
    val connected = pairingState is PairingState.Connected
    val remoteAvailable = remoteFeatures[SYNQFeature.CLIPBOARD] != false

    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item {
            SettingsSectionCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    val statusLine = when {
                        !enabled -> "Disabled"
                        !connected -> "Waiting for connected Mac"
                        !remoteAvailable -> "Disabled on paired Mac"
                        else -> clipboardStatus ?: "Ready · ${(pairingState as PairingState.Connected).peerName}"
                    }
                    Text("Status", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
                    Text(statusLine, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                    Button(
                        onClick = { pairing.sendUniversalClipboard(context) },
                        enabled = enabled && connected && remoteAvailable && state.clipboardAndroidToMacEnabled,
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Icon(Icons.Rounded.ContentPaste, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text("Send Current Clipboard to Mac")
                    }
                }
            }
        }

        item {
            SettingsSectionCard {
                Column {
                    SettingToggleRow(
                        title = "Enable Universal Clipboard",
                        subtitle = "Share text, images, videos, PDFs, and files",
                        checked = enabled,
                        onCheckedChange = onMasterChanged,
                    )
                    if (enabled) {
                        GroupDivider()
                        SettingToggleRow("Mac → Android (Automatic)", "Receive Mac copies onto Android clipboard", state.clipboardMacToAndroidEnabled, settings::setClipboardMacToAndroidEnabled)
                        GroupDivider()
                        SettingToggleRow("Android → Mac", "Send Android copies when triggered", state.clipboardAndroidToMacEnabled, settings::setClipboardAndroidToMacEnabled)
                    }
                }
            }
        }

        if (enabled) {
            item {
                SettingsGroup(title = "Content Types") {
                    SettingToggleRow("Text", "Plain and rich text", state.clipboardTextEnabled, settings::setClipboardTextEnabled)
                    GroupDivider()
                    SettingToggleRow("Images", "PNG, JPEG, HEIC, WebP, screenshots", state.clipboardImagesEnabled, settings::setClipboardImagesEnabled)
                    GroupDivider()
                    SettingToggleRow("Videos", "Stream original video files", state.clipboardVideosEnabled, settings::setClipboardVideosEnabled)
                    GroupDivider()
                    SettingToggleRow("Documents", "PDF, Word, spreadsheets, text files", state.clipboardDocumentsEnabled, settings::setClipboardDocumentsEnabled)
                    GroupDivider()
                    SettingToggleRow("Other supported files", "Archives and general files", state.clipboardFilesEnabled, settings::setClipboardFilesEnabled)
                }
            }

            item {
                SettingsGroup(title = "Privacy & Storage") {
                    SettingToggleRow("Sensitive-content protection", "Skip password-manager and sensitive clips", state.clipboardSensitiveProtectionEnabled, settings::setClipboardSensitiveProtectionEnabled)
                    GroupDivider()
                    SettingToggleRow("Clipboard notifications", "Show paste-ready & share fallback notification", state.clipboardNotificationsEnabled, settings::setClipboardNotificationsEnabled)
                    GroupDivider()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 18.dp, vertical = 14.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text("Temporary clipboard cache", style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                            val mb = String.format(java.util.Locale.US, "%.1f MB used (max %d MB)", cacheBytes / (1024.0 * 1024.0), state.clipboardMaxTempStorageMB)
                            Text(mb, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        TextButton(onClick = {
                            UniversalClipboardCacheManager.clearAll(context)
                            cacheBytes = UniversalClipboardCacheManager.currentCacheSizeBytes(context)
                            Toast.makeText(context, "Clipboard cache cleared", Toast.LENGTH_SHORT).show()
                        }) {
                            Text("Clear")
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Subpage: SYNQ Link

@Composable
private fun SynqLinkSettingsPage(
    state: SYNQSettingsState,
    pairingState: PairingState,
    fileTransferStatus: String?,
    onFilesToggle: (Boolean) -> Unit,
    onLinksToggle: (Boolean) -> Unit,
    onFileBrowsingToggle: (Boolean) -> Unit,
    onCustomPathChanged: (String?) -> Unit,
) {
    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item {
            SettingsSectionCard {
                Column {
                    SettingToggleRow(
                        title = "File transfer",
                        subtitle = fileTransferStatus ?: if (pairingState is PairingState.Connected) "Encrypted chunked transfer ready" else "Connect to send or receive files",
                        checked = state.globalFeatures[SYNQFeature.FILES] != false,
                        onCheckedChange = onFilesToggle,
                    )
                    GroupDivider()
                    SettingToggleRow(
                        title = "Web link handoff",
                        subtitle = "Open shared URLs across devices",
                        checked = state.globalFeatures[SYNQFeature.LINKS] != false,
                        onCheckedChange = onLinksToggle,
                    )
                    GroupDivider()
                    SettingToggleRow(
                        title = "Remote file browsing",
                        subtitle = "Allow paired Mac to browse authorized folder",
                        checked = state.fileBrowsingEnabled,
                        onCheckedChange = onFileBrowsingToggle,
                    )
                }
            }
        }

        if (state.fileBrowsingEnabled) {
            item {
                RemoteDirectorySection(
                    currentPath = state.customBrowsingPath,
                    onCustomPathChanged = onCustomPathChanged,
                )
            }
        }
    }
}

internal fun detectAvailableStorageRoots(context: android.content.Context): List<Pair<String, String>> {
    val roots = mutableListOf<Pair<String, String>>()
    val seen = mutableSetOf<String>()

    fun addRoot(label: String, file: File?) {
        val path = runCatching { file?.canonicalPath }.getOrNull() ?: return
        if (file?.exists() == true && file.isDirectory && seen.add(path)) {
            roots += label to path
        }
    }

    addRoot("Downloads (Default)", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS))
    addRoot("Internal Storage", Environment.getExternalStorageDirectory())
    addRoot("Documents", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS))
    addRoot("Pictures", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES))
    addRoot("Camera (DCIM)", Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DCIM))

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        val sm = context.getSystemService(android.content.Context.STORAGE_SERVICE) as? StorageManager
        sm?.storageVolumes?.forEach { volume ->
            if (!volume.isPrimary && volume.state == Environment.MEDIA_MOUNTED) {
                val desc = volume.getDescription(context)?.takeIf { it.isNotBlank() } ?: "External Drive"
                addRoot(desc, volume.directory)
            }
        }
    }
    File("/storage").listFiles()?.forEach { child ->
        val name = child.name
        if (name != "emulated" && name != "self" && child.isDirectory && child.canRead()) {
            addRoot("Drive ($name)", child)
        }
    }
    return roots
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RemoteDirectorySection(
    currentPath: String?,
    onCustomPathChanged: (String?) -> Unit,
) {
    val context = LocalContext.current
    val downloadsPath = remember {
        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS).canonicalPath
    }
    val effectivePath = currentPath ?: downloadsPath
    val availableRoots = remember { detectAvailableStorageRoots(context) }
    val needsAllFilesAccess = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        currentPath != null &&
        currentPath != downloadsPath &&
        !Environment.isExternalStorageManager()

    val folderPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) {
            runCatching {
                context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            resolveTreeUriToPath(uri)?.let(onCustomPathChanged)
        }
    }

    SettingsSectionCard {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    imageVector = Icons.Rounded.Storage,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(18.dp),
                )
                Text(
                    "Remote directory (shared drive or folder)",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                )
            }
            Text(
                text = effectivePath,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            if (availableRoots.isNotEmpty()) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    availableRoots.forEach { (label, path) ->
                        val selected = effectivePath == path
                        FilterChip(
                            selected = selected,
                            onClick = {
                                onCustomPathChanged(if (path == downloadsPath) null else path)
                            },
                            label = { Text(label, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        )
                    }
                }
            }

            if (needsAllFilesAccess) {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.secondaryContainer.copy(alpha = 0.65f),
                ) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            "Android requires All Files Access to browse folders outside Downloads.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSecondaryContainer,
                        )
                        OutlinedButton(
                            onClick = {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                    Uri.parse("package:${context.packageName}"),
                                )
                                runCatching { context.startActivity(intent) }
                            },
                            shape = RoundedCornerShape(10.dp),
                        ) {
                            Text("Grant All Files Access")
                        }
                    }
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = { folderPicker.launch(null) }, shape = RoundedCornerShape(12.dp)) {
                    Icon(Icons.Rounded.FolderOpen, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("Choose folder")
                }
                if (currentPath != null) {
                    OutlinedButton(onClick = { onCustomPathChanged(null) }, shape = RoundedCornerShape(12.dp)) {
                        Text("Reset")
                    }
                }
            }
        }
    }
}

// MARK: - Subpage: SYNQ View

@Composable
private fun SynqViewSettingsPage(
    pairingState: PairingState,
    isMirroring: Boolean,
) {
    val context = LocalContext.current
    val lifecycleOwner = androidx.lifecycle.compose.LocalLifecycleOwner.current
    var accessibilityEnabled by remember { mutableStateOf(isAccessibilityServiceEnabled(context)) }

    DisposableEffect(lifecycleOwner, context) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                accessibilityEnabled = isAccessibilityServiceEnabled(context)
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item {
            SettingsSectionCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Mirroring Status", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    val status = when {
                        isMirroring -> "Active mirroring session"
                        pairingState is PairingState.Connected -> "Ready (start from Mac SYNQ menu)"
                        else -> "Not connected"
                    }
                    Text(status, style = MaterialTheme.typography.bodyMedium)
                    Text(
                        "Quality, resolution, and frame rate are controlled live from the Mac SYNQ View toolbar. Android requires MediaProjection consent for each capture session.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }

        item {
            SettingsSectionCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Remote Touch & Navigation", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    Text(
                        if (accessibilityEnabled) "SYNQ Accessibility Service is enabled" else "Accessibility Service is off — remote clicks and scrolling from Mac require Accessibility permission",
                        style = MaterialTheme.typography.bodySmall,
                        color = if (accessibilityEnabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    OutlinedButton(
                        onClick = {
                            context.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        },
                        shape = RoundedCornerShape(12.dp),
                    ) {
                        Text(if (accessibilityEnabled) "Manage Accessibility" else "Enable Accessibility")
                    }
                }
            }
        }
    }
}

private fun isAccessibilityServiceEnabled(context: android.content.Context): Boolean {
    val expected = "${context.packageName}/${SYNQAccessibilityService::class.java.name}"
    val enabled = Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES).orEmpty()
    return enabled.split(':').any { it.equals(expected, ignoreCase = true) }
}

// MARK: - Subpage: Call Settings

@Composable
private fun CallSettingsPage(
    state: SYNQSettingsState,
    contactsPermissionGranted: Boolean,
    onCallsFeatureChanged: (Boolean) -> Unit,
    onDirectCallsChanged: (Boolean) -> Unit,
    onContactsSyncChanged: (Boolean) -> Unit,
    onAddFavourite: (String, String) -> Boolean,
    onRemoveFavourite: (String) -> Unit,
    onPickContact: () -> Unit,
) {
    var showAddDialog by remember { mutableStateOf(false) }
    var name by remember { mutableStateOf("") }
    var number by remember { mutableStateOf("") }

    if (showAddDialog) {
        AlertDialog(
            onDismissRequest = { showAddDialog = false },
            title = { Text("Add Favourite Contact") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("Name") }, singleLine = true)
                    OutlinedTextField(value = number, onValueChange = { number = it }, label = { Text("Phone number") }, singleLine = true)
                }
            },
            confirmButton = {
                Button(onClick = {
                    if (onAddFavourite(name, number)) {
                        showAddDialog = false
                        name = ""
                        number = ""
                    }
                }) { Text("Save") }
            },
            dismissButton = {
                TextButton(onClick = { showAddDialog = false }) { Text("Cancel") }
            },
        )
    }

    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item {
            SettingsSectionCard {
                Column {
                    SettingToggleRow("Calls from Mac", "Dial phone numbers from your Mac", state.globalFeatures[SYNQFeature.CALLS] != false, onCallsFeatureChanged)
                    GroupDivider()
                    SettingToggleRow("Direct call placement", "Place calls immediately without dialer confirmation", state.directCallsEnabled, onDirectCallsChanged)
                    GroupDivider()
                    SettingToggleRow(
                        title = "Contacts sync",
                        subtitle = if (contactsPermissionGranted) "Share contacts with paired Mac" else "Contacts permission required",
                        checked = state.contactsSyncEnabled,
                        onCheckedChange = onContactsSyncChanged,
                    )
                }
            }
        }

        item {
            SettingsSectionCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Text("Favourite Contacts (${state.favouriteContacts.size}/$MAX_FAVOURITE_CONTACTS)", fontWeight = FontWeight.SemiBold)
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            TextButton(onClick = onPickContact) { Text("Pick") }
                            TextButton(onClick = { showAddDialog = true }) { Text("Add") }
                        }
                    }
                    state.favouriteContacts.forEach { contact ->
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(contact.name, fontWeight = FontWeight.Medium)
                                Text(contact.number, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            TextButton(onClick = { onRemoveFavourite(contact.id) }) { Text("Remove") }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Subpage: Notifications

@Composable
private fun NotificationsSettingsPage(
    state: SYNQSettingsState,
    settings: SYNQSettings,
    onNotificationsToggle: (Boolean) -> Unit,
    onQuietModeToggle: (Boolean) -> Unit,
    onOpenAppFilters: () -> Unit,
) {
    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item {
            SettingsSectionCard {
                Column {
                    SettingToggleRow("Notification forwarding", "Forward Android notifications to Mac", state.globalFeatures[SYNQFeature.NOTIFICATIONS] != false, onNotificationsToggle)
                    GroupDivider()
                    SettingToggleRow("Quiet Mode", "Silence forwarded notifications without disconnecting", state.quietModeEnabled, onQuietModeToggle)
                    GroupDivider()
                    SettingToggleRow("Clipboard notifications", "Show Universal Clipboard alerts", state.clipboardNotificationsEnabled, settings::setClipboardNotificationsEnabled)
                    GroupDivider()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(onClick = onOpenAppFilters)
                            .padding(horizontal = 18.dp, vertical = 14.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text("Per-app notification filters", style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                            Text("${state.disabledNotificationPackages.size} muted apps", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, contentDescription = null)
                    }
                }
            }
        }

        item {
            SettingsSectionCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("Low battery warning", fontWeight = FontWeight.Medium)
                        Text("${state.batteryWarningThreshold}%", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                    }
                    Slider(
                        value = state.batteryWarningThreshold.toFloat(),
                        onValueChange = { settings.setBatteryWarningThreshold(it.toInt()) },
                        valueRange = 5f..50f,
                        steps = 8,
                    )
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("Critical battery alert", fontWeight = FontWeight.Medium)
                        Text("${state.batteryCriticalThreshold}%", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.error)
                    }
                    Slider(
                        value = state.batteryCriticalThreshold.toFloat(),
                        onValueChange = { settings.setBatteryCriticalThreshold(it.toInt()) },
                        valueRange = 1f..25f,
                        steps = 23,
                    )
                }
            }
        }
    }
}

// MARK: - Subpage: Trusted Devices

@Composable
private fun TrustedDevicesSettingsPage(
    pairing: PairingCoordinator,
    pairingState: PairingState,
    trustedDevices: List<TrustedDevice>,
    onOpenDevices: () -> Unit,
) {
    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (trustedDevices.isEmpty()) {
            item {
                SettingsSectionCard {
                    Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("No paired devices", fontWeight = FontWeight.SemiBold)
                        Text("Pair with your Mac from the Devices tab using QR code or local discovery.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Button(onClick = onOpenDevices, shape = RoundedCornerShape(12.dp)) { Text("Go to Devices") }
                    }
                }
            }
        } else {
            items(trustedDevices.size) { index ->
                val device = trustedDevices[index]
                val isActive = (pairingState as? PairingState.Connected)?.deviceId == device.id
                SettingsSectionCard {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(device.name, fontWeight = FontWeight.SemiBold)
                                Text(
                                    if (isActive) "Connected & trusted" else "Trusted device",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = if (isActive) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            if (isActive) {
                                OutlinedButton(onClick = { pairing.cancel() }, shape = RoundedCornerShape(12.dp)) {
                                    Text("Disconnect")
                                }
                            }
                        }
                        TextButton(onClick = { pairing.forget(device.id) }) {
                            Text("Revoke & Forget Device", color = MaterialTheme.colorScheme.error)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Subpage: Permissions & Privacy

@Composable
private fun PermissionsPrivacySettingsPage(
    state: SYNQSettingsState,
    settings: SYNQSettings,
    contactsPermissionGranted: Boolean,
) {
    val context = LocalContext.current
    val notificationsGranted = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
        context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    val phoneGranted = context.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED
    val accessibilityEnabled = isAccessibilityServiceEnabled(context)

    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item {
            SettingsGroup(title = "Privacy Controls") {
                SettingToggleRow("Sensitive clipboard protection", "Skip password-manager and OTP clips", state.clipboardSensitiveProtectionEnabled, settings::setClipboardSensitiveProtectionEnabled)
                GroupDivider()
                SettingToggleRow("OTP assistance", "Prompt verification codes from SMS", state.otpAssistanceEnabled, settings::setOtpAssistanceEnabled)
                GroupDivider()
                SettingToggleRow("Remote file browsing", "Allow paired Mac to browse authorized drive or folder", state.fileBrowsingEnabled, settings::setFileBrowsingEnabled)
            }
        }

        if (state.fileBrowsingEnabled) {
            item {
                RemoteDirectorySection(
                    currentPath = state.customBrowsingPath,
                    onCustomPathChanged = settings::setCustomBrowsingPath,
                )
            }
        }

        item {
            SettingsGroup(title = "Android Permissions") {
                PermissionStatusRow("Notifications", notificationsGranted)
                GroupDivider()
                PermissionStatusRow("Phone state", phoneGranted)
                GroupDivider()
                PermissionStatusRow("Contacts", contactsPermissionGranted)
                GroupDivider()
                PermissionStatusRow("Accessibility (SYNQ View)", accessibilityEnabled)
            }
        }
    }
}

@Composable
private fun PermissionStatusRow(label: String, granted: Boolean) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 18.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            if (granted) {
                Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
            }
            Text(
                if (granted) "Granted" else "Not granted",
                style = MaterialTheme.typography.bodySmall,
                color = if (granted) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

// MARK: - Subpage: Appearance

@Composable
private fun AppearanceSettingsPage(
    currentMode: String,
    onSelectMode: (String) -> Unit,
) {
    val options = listOf(
        "system" to "System default",
        "light" to "Light",
        "dark" to "Dark",
    )
    Column(Modifier.padding(18.dp)) {
        SettingsSectionCard {
            Column {
                options.forEachIndexed { idx, (key, label) ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onSelectMode(key) }
                            .padding(horizontal = 16.dp, vertical = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(selected = currentMode == key, onClick = { onSelectMode(key) })
                        Spacer(Modifier.width(10.dp))
                        Text(label, style = MaterialTheme.typography.bodyLarge)
                    }
                    if (idx < options.lastIndex) GroupDivider()
                }
            }
        }
    }
}

// MARK: - Subpage: About SYNQ

@Composable
private fun AboutSynqSettingsPage(
    state: SYNQSettingsState,
    pairing: PairingCoordinator,
    updateManager: SYNQUpdateManager,
    updateStatus: UpdateStatus,
    onDeviceNameChanged: (String) -> Unit,
    onTurnOff: () -> Unit,
) {
    val context = LocalContext.current
    var editedName by remember(state.deviceName) { mutableStateOf(state.deviceName) }

    LazyColumn(
        contentPadding = SynqSubpagePadding,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item {
            SettingsSectionCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Box(
                                modifier = Modifier
                                    .size(34.dp)
                                    .clip(RoundedCornerShape(10.dp)),
                                contentAlignment = Alignment.Center
                            ) {
                                Image(
                                    painter = painterResource(id = R.drawable.ic_launcher_background),
                                    contentDescription = null,
                                    modifier = Modifier.matchParentSize()
                                )
                                Image(
                                    painter = painterResource(id = R.drawable.ic_launcher_foreground),
                                    contentDescription = "SYNQ",
                                    modifier = Modifier.size(44.dp)
                                )
                            }
                            Text("SYNQ", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                        }
                        Surface(shape = RoundedCornerShape(8.dp), color = MaterialTheme.colorScheme.primaryContainer) {
                            Text(
                                "v${updateManager.currentVersionName}",
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.Bold,
                                color = MaterialTheme.colorScheme.onPrimaryContainer,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                            )
                        }
                    }
                    OutlinedTextField(
                        value = editedName,
                        onValueChange = { editedName = it.take(64) },
                        label = { Text("Phone display name") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(12.dp),
                    )
                    if (editedName.trim().isNotEmpty() && editedName.trim() != state.deviceName) {
                        Button(onClick = { onDeviceNameChanged(editedName) }, shape = RoundedCornerShape(12.dp)) {
                            Text("Save name")
                        }
                    }

                    HorizontalDivider(modifier = Modifier.padding(vertical = 4.dp))

                    Text("Software Update", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                    when (updateStatus) {
                        UpdateStatus.Idle -> {
                            OutlinedButton(
                                onClick = { updateManager.checkForUpdates() },
                                shape = RoundedCornerShape(12.dp),
                            ) {
                                Text("Check for Updates")
                            }
                        }
                        UpdateStatus.Checking -> {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                                Text("Checking for updates…", style = MaterialTheme.typography.bodySmall)
                            }
                        }
                        is UpdateStatus.UpToDate -> {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(
                                    "SYNQ ${updateStatus.version} is up to date",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.primary,
                                )
                                OutlinedButton(
                                    onClick = { updateManager.checkForUpdates() },
                                    shape = RoundedCornerShape(12.dp),
                                ) {
                                    Text("Check Again")
                                }
                            }
                        }
                        is UpdateStatus.UpdateAvailable -> {
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Text(
                                    "Update available: v${updateStatus.manifest.version}",
                                    style = MaterialTheme.typography.bodyMedium,
                                    fontWeight = FontWeight.Medium,
                                )
                                if (updateStatus.manifest.releaseNotes.isNotBlank()) {
                                    Text(
                                        updateStatus.manifest.releaseNotes,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                                Button(
                                    onClick = { updateManager.downloadUpdate(updateStatus.manifest) },
                                    shape = RoundedCornerShape(12.dp),
                                ) {
                                    Text("Download Update (v${updateStatus.manifest.version})")
                                }
                            }
                        }
                        is UpdateStatus.Downloading -> {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(
                                    "Downloading update… ${updateStatus.progressPercent}%",
                                    style = MaterialTheme.typography.bodySmall,
                                )
                                LinearProgressIndicator(
                                    progress = { (updateStatus.progressPercent / 100f).coerceIn(0f, 1f) },
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                        }
                        is UpdateStatus.ReadyToInstall -> {
                            Button(
                                onClick = { updateManager.installUpdate(updateStatus.apkFile) },
                                shape = RoundedCornerShape(12.dp),
                            ) {
                                Text("Install Update (v${updateStatus.manifest.version})")
                            }
                        }
                        is UpdateStatus.Error -> {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(
                                    updateStatus.message,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.error,
                                )
                                OutlinedButton(
                                    onClick = { updateManager.checkForUpdates() },
                                    shape = RoundedCornerShape(12.dp),
                                ) {
                                    Text("Retry Update Check")
                                }
                            }
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(
                            onClick = {
                                val report = pairing.diagnosticsReport()
                                val share = Intent(Intent.ACTION_SEND).apply {
                                    type = "text/plain"
                                    putExtra(Intent.EXTRA_TEXT, report)
                                }
                                context.startActivity(Intent.createChooser(share, "Share SYNQ Diagnostics").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            },
                            shape = RoundedCornerShape(12.dp),
                        ) {
                            Text("Diagnostics")
                        }
                        OutlinedButton(onClick = onTurnOff, shape = RoundedCornerShape(12.dp)) {
                            Text("Turn Off SYNQ", color = MaterialTheme.colorScheme.error)
                        }
                    }
                }
            }
        }
    }
}
