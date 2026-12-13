package dev.synq.android

import android.app.Application
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.UserManager
import android.provider.Settings
import dev.synq.core.discovery.LocalDiscoveryIdentity
import dev.synq.core.discovery.NsdDiscoveryService
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch

class SYNQApplication : Application() {
    var isPrimaryUser: Boolean = true
        private set
    lateinit var pairing: PairingCoordinator
        private set
    lateinit var shareManager: AndroidShareManager
        private set
    lateinit var updateManager: SYNQUpdateManager
        private set
    lateinit var mediaManager: AndroidMediaManager
        private set
    lateinit var remoteMedia: RemoteMediaSessionManager
        private set
    lateinit var discovery: NsdDiscoveryService
        private set
    lateinit var settings: SYNQSettings
        private set
    lateinit var batteryAlertManager: BatteryAlertManager
        private set
    var isSYNQEnabled: Boolean = false
        private set
    var isAppInForeground: Boolean = false
        private set
    private var startedActivities = 0
    private val applicationScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var lastBatteryIntent: Intent? = null
    private var batteryReceiverRegistered = false
    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            intent ?: return
            lastBatteryIntent = intent
            publishBattery(intent)
        }
    }

    override fun onCreate() {
        super.onCreate()
        isPrimaryUser = getSystemService(UserManager::class.java).isSystemUser
        if (!isPrimaryUser) return
        val preferences = getSharedPreferences("bridgey", MODE_PRIVATE)
        val deviceId = preferences.getString("device_id", null) ?: UUID.randomUUID().toString().also {
            preferences.edit().putString("device_id", it).apply()
        }
        val systemDeviceName = Settings.Global.getString(contentResolver, "device_name") ?: "Android device"
        settings = SYNQSettings(this, systemDeviceName)
        val deviceName = settings.state.value.deviceName
        pairing = PairingCoordinator(this, deviceId, deviceName, settings = settings)
        shareManager = AndroidShareManager(this, deviceId, deviceName)
        mediaManager = AndroidMediaManager(this)
        remoteMedia = RemoteMediaSessionManager(this) { action, value ->
            pairing.quickActions.request(SYNQFeature.MEDIA, action, value)
        }
        updateManager = SYNQUpdateManager(this)
        batteryAlertManager = BatteryAlertManager(this, settings) { type, level, isCritical ->
            pairing.sendBatteryLowAlert(type, level, isCritical)
        }
        pairing.batteryAlertManager = batteryAlertManager
        pairing.androidShareManager = shareManager
        discovery = NsdDiscoveryService(this, LocalDiscoveryIdentity(deviceId, deviceName))
        applicationScope.launch(Dispatchers.IO) {
            runCatching { UniversalClipboardCacheManager.cleanupOrphanedCaches(this@SYNQApplication) }
        }

        registerActivityLifecycleCallbacks(object : ActivityLifecycleCallbacks {
            override fun onActivityStarted(activity: android.app.Activity) {
                startedActivities++
                isAppInForeground = startedActivities > 0
            }
            override fun onActivityStopped(activity: android.app.Activity) {
                startedActivities--
                isAppInForeground = startedActivities > 0
            }
            override fun onActivityCreated(activity: android.app.Activity, savedInstanceState: android.os.Bundle?) {}
            override fun onActivityResumed(activity: android.app.Activity) {}
            override fun onActivityPaused(activity: android.app.Activity) {}
            override fun onActivitySaveInstanceState(activity: android.app.Activity, outState: android.os.Bundle) {}
            override fun onActivityDestroyed(activity: android.app.Activity) {}
        })
        var fallbackJob: kotlinx.coroutines.Job? = null
        applicationScope.launch {
            combine(discovery.peers, pairing.trustedDeviceIds, pairing.state) { peers, trustedIds, state ->
                Triple(peers, trustedIds, state)
            }.collect { (peers, trustedIds, state) ->
                if (isSYNQEnabled && (state is PairingState.Idle || state is PairingState.Failed) && !pairing.automaticReconnectSuppressed) {
                    val trustedPeer = peers.firstOrNull {
                        val peerId = it.deviceIdHint
                        peerId != null && peerId in trustedIds
                    }
                    if (trustedPeer != null) {
                        val peerId = trustedPeer.deviceIdHint!!
                        val host = trustedPeer.host
                        val port = trustedPeer.port ?: 42_458
                        if (host != null) {
                            if (shouldInitiateConnectionImmediately(deviceId, peerId)) {
                                fallbackJob?.cancel()
                                fallbackJob = null
                                pairing.pair(host, port, trustedPeer.deviceNameHint, userInitiated = false)
                            } else {
                                if (fallbackJob == null || fallbackJob?.isActive == false) {
                                    fallbackJob = applicationScope.launch {
                                        kotlinx.coroutines.delay(SECONDARY_INITIATOR_FALLBACK_DELAY_MILLIS)
                                        if (isSYNQEnabled && (pairing.state.value is PairingState.Idle || pairing.state.value is PairingState.Failed) && !pairing.automaticReconnectSuppressed) {
                                            android.util.Log.i("SYNQ", "PAIRING initiating secondary fallback connection to ${trustedPeer.deviceNameHint}")
                                            pairing.pair(host, port, trustedPeer.deviceNameHint, userInitiated = false)
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        fallbackJob?.cancel()
                        fallbackJob = null
                    }
                } else {
                    fallbackJob?.cancel()
                    fallbackJob = null
                    if (state is PairingState.Connected) {
                        lastBatteryIntent?.let(::publishBattery)
                    }
                }
            }
        }
        applicationScope.launch {
            settings.state.collect { lastBatteryIntent?.let(::publishBattery) }
        }
        applicationScope.launch {
            pairing.remoteFeatures.collect { features ->
                if (features[SYNQFeature.BATTERY] != false) lastBatteryIntent?.let(::publishBattery)
            }
        }
        // Mirror Mac media state to Android lock screen / notification shade
        applicationScope.launch {
            combine(pairing.state, pairing.quickActions.media) { pairingState, macMedia ->
                Pair(pairingState, macMedia)
            }.collect { (pairingState, macMedia) ->
                val connectedPeerName = (pairingState as? PairingState.Connected)?.peerName ?: ""
                if (pairingState is PairingState.Connected) {
                    remoteMedia.updateFromMac(macMedia, connectedPeerName.ifEmpty { "Mac" })
                } else {
                    remoteMedia.clear()
                }
            }
        }
        if (preferences.getBoolean(PREFERENCE_ENABLED, true)) enableSYNQ()
    }

    fun enableSYNQ() {
        if (!isPrimaryUser) return
        getSharedPreferences("bridgey", MODE_PRIVATE).edit().putBoolean(PREFERENCE_ENABLED, true).apply()
        if (isSYNQEnabled) return
        isSYNQEnabled = true
        pairing.start()
        discovery.start()
        if (!batteryReceiverRegistered) {
            lastBatteryIntent = registerReceiver(batteryReceiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            batteryReceiverRegistered = true
        }
        lastBatteryIntent?.let(::publishBattery)
    }

    fun disableSYNQ() {
        if (!isPrimaryUser) return
        getSharedPreferences("bridgey", MODE_PRIVATE).edit().putBoolean(PREFERENCE_ENABLED, false).commit()
        if (!isSYNQEnabled) return
        isSYNQEnabled = false
        if (batteryReceiverRegistered) {
            runCatching { unregisterReceiver(batteryReceiver) }
            batteryReceiverRegistered = false
        }
        discovery.stop()
        pairing.pause()
    }

    fun updateDeviceName(value: String) {
        settings.setDeviceName(value)
        val name = settings.state.value.deviceName
        pairing.updateDeviceName(name)
        shareManager.updateDeviceName(name)
        discovery.updateDeviceName(name)
    }

    fun refreshDiscovery() {
        if (isSYNQEnabled) {
            discovery.scheduleRefresh(0L)
        }
    }

    private fun publishBattery(intent: Intent) {
        val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        if (level < 0 || scale <= 0) return
        val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, BatteryManager.BATTERY_STATUS_UNKNOWN)
        val percent = (level * 100 / scale).coerceIn(0, 100)
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL
        pairing.sendBattery(percent, charging)
        batteryAlertManager.handleLocalBatteryUpdate(percent, charging)
    }

    companion object {
        private const val PREFERENCE_ENABLED = "bridgey_enabled"
    }
}
