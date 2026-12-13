package dev.synq.android

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Computer
import androidx.compose.material.icons.rounded.PhoneAndroid
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.synq.android.ui.theme.SYNQLiquidGlass.lightweightSurface
import dev.synq.android.ui.theme.SYNQLiquidGlass.liquidGlassPress
import dev.synq.core.discovery.DiscoveredPeer

private sealed interface ShareDestination {
    val id: String
    val name: String
    val deviceTypeLabel: String
    val isMac: Boolean

    data class MacConnected(
        override val id: String,
        override val name: String,
    ) : ShareDestination {
        override val deviceTypeLabel = "Mac · Connected"
        override val isMac = true
    }

    data class MacTrustedPeer(
        val peer: DiscoveredPeer,
    ) : ShareDestination {
        override val id = peer.deviceIdHint ?: peer.serviceName
        override val name = peer.deviceNameHint
        override val deviceTypeLabel = "Mac · Trusted"
        override val isMac = true
    }

    data class AndroidPeer(
        val peer: DiscoveredPeer,
    ) : ShareDestination {
        override val id = peer.deviceIdHint ?: peer.serviceName
        override val name = peer.deviceNameHint
        override val deviceTypeLabel = "Android · Nearby"
        override val isMac = false
    }
}

class ShareTargetActivity : ComponentActivity() {
    private var sharedPayload by mutableStateOf<SharedContent?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val app = application as SYNQApplication
        if (!app.isPrimaryUser) {
            finish()
            return
        }

        val payload = intent.toSharedContent()
        if (payload == null) {
            Toast.makeText(this, "Nothing supported to share", Toast.LENGTH_SHORT).show()
            finish()
            return
        }
        sharedPayload = payload

        // Retain URI read permission where the provider supports persistable grants
        payload.files.forEach { uri ->
            runCatching {
                contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }

        // Start local discovery if SYNQ is enabled so nearby trusted devices are fresh
        if (app.isSYNQEnabled) {
            app.refreshDiscovery()
        }

        // Fast path: if exactly 1 destination is immediately available, send & close with zero UI!
        val initialDestinations = resolveDestinations(
            pairingState = app.pairing.state.value,
            peers = app.discovery.peers.value,
            trustedIds = app.pairing.trustedDeviceIds.value,
            hasTextOnly = payload.files.isEmpty() && payload.text != null,
        )
        if (initialDestinations.size == 1) {
            dispatchAndFinish(app, initialDestinations.first(), payload)
            return
        }

        setContent {
            val settingsState by app.settings.state.collectAsStateWithLifecycle()
            val darkTheme = when (settingsState.themeMode) {
                "light" -> false
                "dark" -> true
                else -> isSystemInDarkTheme()
            }
            val colorScheme = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (darkTheme) dynamicDarkColorScheme(this) else dynamicLightColorScheme(this)
            } else {
                if (darkTheme) darkColorScheme() else lightColorScheme()
            }

            MaterialTheme(colorScheme = colorScheme) {
                CompositionLocalProvider(LocalContentColor provides colorScheme.onSurface) {
                    val pairingState by app.pairing.state.collectAsStateWithLifecycle()
                val peers by app.discovery.peers.collectAsStateWithLifecycle()
                val trustedIds by app.pairing.trustedDeviceIds.collectAsStateWithLifecycle()
                val currentPayload = sharedPayload ?: return@CompositionLocalProvider

                val destinations = remember(pairingState, peers, trustedIds, currentPayload) {
                    resolveDestinations(
                        pairingState = pairingState,
                        peers = peers,
                        trustedIds = trustedIds,
                        hasTextOnly = currentPayload.files.isEmpty() && currentPayload.text != null,
                    )
                }

                // If a single destination resolves while discovering, auto-dispatch if none were present initially
                var dispatched by remember { mutableStateOf(false) }
                LaunchedEffect(destinations) {
                    if (!dispatched && destinations.size == 1 && initialDestinations.isEmpty()) {
                        dispatched = true
                        dispatchAndFinish(app, destinations.first(), currentPayload)
                    }
                }

                ShareTargetSheet(
                    payload = currentPayload,
                    destinations = destinations,
                    onSelectDestination = { dest ->
                        if (!dispatched) {
                            dispatched = true
                            dispatchAndFinish(app, dest, currentPayload)
                        }
                    },
                    onOpenSynq = {
                        startActivity(
                            Intent(this, MainActivity::class.java)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                        )
                        finish()
                    },
                    onDismiss = { finish() },
                )
                }
            }
        }
    }

    private fun resolveDestinations(
        pairingState: PairingState,
        peers: List<DiscoveredPeer>,
        trustedIds: Set<String>,
        hasTextOnly: Boolean,
    ): List<ShareDestination> {
        val result = mutableListOf<ShareDestination>()
        if (pairingState is PairingState.Connected) {
            result += ShareDestination.MacConnected(pairingState.deviceId, pairingState.peerName)
        } else {
            peers.filter { it.deviceIdHint != null && it.deviceIdHint in trustedIds && !it.platformHint.equals("android", ignoreCase = true) }
                .forEach { result += ShareDestination.MacTrustedPeer(it) }
        }
        if (!hasTextOnly) {
            peers.filter { it.platformHint.equals("android", ignoreCase = true) && it.host != null && it.port != null }
                .forEach { result += ShareDestination.AndroidPeer(it) }
        }
        return result
    }

    private fun dispatchAndFinish(
        app: SYNQApplication,
        destination: ShareDestination,
        payload: SharedContent,
    ) {
        if (!app.isSYNQEnabled) {
            app.enableSYNQ()
        }
        when (destination) {
            is ShareDestination.MacConnected -> {
                if (payload.files.isNotEmpty()) {
                    payload.files.forEach { app.pairing.sendFile(it) }
                } else if (payload.text != null) {
                    app.pairing.sendSharedText(payload.text)
                }
            }
            is ShareDestination.MacTrustedPeer -> {
                val host = destination.peer.host
                val port = destination.peer.port
                if (host != null && port != null) {
                    if (payload.files.isNotEmpty()) {
                        payload.files.forEach { app.pairing.sendFile(it) }
                    } else if (payload.text != null) {
                        app.pairing.sendSharedText(payload.text)
                    }
                    app.pairing.pair(host, port, destination.peer.deviceNameHint, userInitiated = false)
                }
            }
            is ShareDestination.AndroidPeer -> {
                if (payload.files.isNotEmpty()) {
                    app.shareManager.sendFiles(destination.peer, payload.files, contentResolver)
                }
            }
        }
        val summary = when {
            payload.files.size > 1 -> "Sending ${payload.files.size} files to ${destination.name}…"
            payload.files.size == 1 -> "Sending file to ${destination.name}…"
            else -> "Sending text to ${destination.name}…"
        }
        Toast.makeText(this, summary, Toast.LENGTH_SHORT).show()
        finish()
    }

    private fun Intent.toSharedContent(): SharedContent? {
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return null
        val streams = when (action) {
            Intent.ACTION_SEND_MULTIPLE -> streamUris()
            else -> listOfNotNull(streamUri())
        }.distinct()
        val sharedText = getCharSequenceExtra(Intent.EXTRA_TEXT)
            ?.toString()
            ?.takeIf { it.isNotBlank() && streams.isEmpty() }
        return SharedContent(text = sharedText, files = streams)
            .takeIf { it.text != null || it.files.isNotEmpty() }
    }

    @Suppress("DEPRECATION")
    private fun Intent.streamUri(): Uri? =
        if (Build.VERSION.SDK_INT >= 33) getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else getParcelableExtra(Intent.EXTRA_STREAM)

    @Suppress("DEPRECATION")
    private fun Intent.streamUris(): List<Uri> =
        if (Build.VERSION.SDK_INT >= 33) {
            getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
        } else {
            getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
        }
}

@Composable
private fun ShareTargetSheet(
    payload: SharedContent,
    destinations: List<ShareDestination>,
    onSelectDestination: (ShareDestination) -> Unit,
    onOpenSynq: () -> Unit,
    onDismiss: () -> Unit,
) {
    val itemSummary = when {
        payload.files.size > 1 -> "${payload.files.size} items selected"
        payload.files.size == 1 -> "1 file selected"
        else -> "Shared text"
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.56f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            )
            .navigationBarsPadding()
            .padding(horizontal = 16.dp, vertical = 20.dp),
        contentAlignment = Alignment.BottomCenter,
    ) {
        Surface(
            modifier = Modifier
                .widthIn(max = 420.dp)
                .fillMaxWidth()
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
            shape = RoundedCornerShape(28.dp),
            color = MaterialTheme.colorScheme.surfaceContainerHigh,
            contentColor = MaterialTheme.colorScheme.onSurface,
            tonalElevation = 8.dp,
            shadowElevation = 16.dp,
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .lightweightSurface(shape = RoundedCornerShape(28.dp))
                    .padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column {
                    Text(
                        text = "Send with SYNQ",
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                    Text(
                        text = itemSummary,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                IconButton(onClick = onDismiss, modifier = Modifier.size(32.dp)) {
                    Icon(
                        Icons.Rounded.Close,
                        contentDescription = "Close",
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            if (destinations.isEmpty()) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.2.dp)
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = "No trusted destination is currently available",
                            style = MaterialTheme.typography.bodyMedium,
                            fontWeight = FontWeight.Medium,
                        )
                        Text(
                            text = "Make sure your Mac or nearby Android device is on the same Wi-Fi network.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TextButton(onClick = onDismiss) { Text("Cancel") }
                    Spacer(Modifier.size(8.dp))
                    Button(onClick = onOpenSynq, shape = RoundedCornerShape(14.dp)) {
                        Text("Pair Device")
                    }
                }
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    destinations.forEach { dest ->
                        val interaction = remember { MutableInteractionSource() }
                        Surface(
                            modifier = Modifier
                                .fillMaxWidth()
                                .liquidGlassPress(interaction)
                                .clip(RoundedCornerShape(18.dp))
                                .clickable(
                                    interactionSource = interaction,
                                    indication = null,
                                    onClick = { onSelectDestination(dest) },
                                ),
                            shape = RoundedCornerShape(18.dp),
                            color = MaterialTheme.colorScheme.surfaceContainerHighest.copy(alpha = 0.72f),
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(38.dp)
                                        .clip(CircleShape)
                                        .background(MaterialTheme.colorScheme.primaryContainer),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(
                                        imageVector = if (dest.isMac) Icons.Rounded.Computer else Icons.Rounded.PhoneAndroid,
                                        contentDescription = dest.deviceTypeLabel,
                                        tint = MaterialTheme.colorScheme.onPrimaryContainer,
                                        modifier = Modifier.size(20.dp),
                                    )
                                }
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = dest.name,
                                        style = MaterialTheme.typography.bodyLarge,
                                        fontWeight = FontWeight.Medium,
                                        color = MaterialTheme.colorScheme.onSurface,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        text = dest.deviceTypeLabel,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        }
    }
}
