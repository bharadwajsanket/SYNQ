import AppKit
import Combine
import CryptoKit
import Foundation
import Network
import Security
import Carbon
import UserNotifications
import UniformTypeIdentifiers

enum PairingState: Equatable {
    case idle
    case connecting(String)
    case verification(peerName: String, code: String)
    case connected(deviceID: String, peerName: String)
    case failed(String)

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

struct RemoteBatteryStatus: Equatable {
    let level: Int
    let isCharging: Bool
}

struct RemoteCallAction: Identifiable, Equatable {
    let id: String
    let title: String
}

struct RemoteCallStatus: Equatable {
    let notificationID: String
    let deviceID: String
    let applicationName: String
    let caller: String
    let detail: String
    let type: String
    let actions: [RemoteCallAction]
    var connectedAt: Date? = nil
}

enum TransferPhase: String, Equatable {
    case connecting
    case receiving
    case verifying
    case completed
    case failed
    case cancelled
}

struct FileTransferRow: Identifiable, Equatable {
    let id: String
    let name: String
    let status: String
    let active: Bool
    let startedAt: Date
    let retryable: Bool
    let fileSize: Int64?
    let destinationURL: URL?
    let progressPercent: Double?
    let transferredBytes: Int64?
    let transferSpeed: Double?
    let estimatedTimeRemaining: TimeInterval?
    let phase: TransferPhase

    init(
        id: String,
        name: String,
        status: String,
        active: Bool,
        startedAt: Date = Date(),
        retryable: Bool = false,
        fileSize: Int64? = nil,
        destinationURL: URL? = nil,
        progressPercent: Double? = nil,
        transferredBytes: Int64? = nil,
        transferSpeed: Double? = nil,
        estimatedTimeRemaining: TimeInterval? = nil,
        phase: TransferPhase? = nil
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.active = active
        self.startedAt = startedAt
        self.retryable = retryable
        self.fileSize = fileSize
        self.destinationURL = destinationURL
        self.progressPercent = progressPercent
        self.transferredBytes = transferredBytes
        self.transferSpeed = transferSpeed
        self.estimatedTimeRemaining = estimatedTimeRemaining
        if let phase {
            self.phase = phase
        } else if active {
            self.phase = .receiving
        } else if destinationURL != nil || status.contains("complete") || status.hasPrefix("Saved ") {
            self.phase = .completed
        } else if status.localizedCaseInsensitiveContains("cancel") {
            self.phase = .cancelled
        } else if status.localizedCaseInsensitiveContains("fail") || status.localizedCaseInsensitiveContains("error") {
            self.phase = .failed
        } else {
            self.phase = .completed
        }
    }
}

struct TrustedDeviceInfo: Identifiable, Equatable {
    let id: String
    let name: String
}

private struct BatteryPayload: Codable {
    let level: Int
    let isCharging: Bool
}

private struct RemoteNotificationPayload: Codable {
    let packageName: String
    let applicationName: String
    let notificationId: String
    let title: String
    let text: String
    let timestamp: Int64
    let actions: [RemoteNotificationActionPayload]?
    let applicationIcon: String?
    let callType: String?
}

private struct RemoteNotificationActionPayload: Codable {
    let actionToken: String
    let title: String
    let allowsReply: Bool
}

private struct NotificationReferencePayload: Codable {
    let notificationId: String
}

private struct NotificationActionCommandPayload: Codable {
    let notificationId: String
    let actionToken: String
    let replyText: String?
}

private struct FileOfferPayload: Codable {
    let transferId: String
    let name: String
    let mimeType: String
    let size: Int64
    let sha256: String
    var purpose: String? = nil
    var clipboardBatchId: String? = nil
    var clipboardIndex: Int? = nil
    var clipboardCount: Int? = nil
    var clipboardContentHash: String? = nil
    var clipboardCategory: String? = nil
    var clipboardOrigin: String? = nil
}

private struct ClipboardOfferMetadata {
    let batchId: String
    let index: Int
    let count: Int
    let contentHash: String
    let category: String
    let origin: String
    let isTemporaryStagedFile: Bool
}

private struct QueuedOutgoingItem {
    let url: URL
    let clipboard: ClipboardOfferMetadata?
}

private struct IncomingClipboardBatch {
    let batchId: String
    let expectedCount: Int
    let contentHash: String?
    var receivedItems: [(index: Int, url: URL, mimeType: String, category: UniversalClipboardCategory)] = []
}

private struct FileCompletePayload: Codable {
    let transferId: String
    let sha256: String
}

private struct FindDevicePayload: Codable {
    let alertId: String
}

private struct PingPayload: Codable {
    let version: Int
}

private struct CallRequestPayload: Codable {
    let number: String
}

private struct FeatureStatePayload: Codable {
    let version: Int
    let features: [String: Bool]
}

private struct QuietModePayload: Codable {
    let version: Int
    let enabled: Bool
    let updatedAt: Int64
}

struct SmsSendPayload: Codable {
    let sendId: String
    let recipient: String
    let body: String
}

struct SmsResultPayload: Codable {
    let sendId: String
    let status: String
    let error: String?
}

struct RemoteFsEntry: Identifiable, Codable, Equatable {
    var id: String { path }
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let lastModified: Int64
    let mimeType: String
}

struct FsListPayload: Codable {
    let path: String
}

struct FsListResponsePayload: Codable {
    let path: String
    let entries: [RemoteFsEntry]
}

struct FsPullPayload: Codable {
    let path: String
}

struct FsErrorPayload: Codable {
    let path: String
    let error: String
}

struct SmsError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

struct FsError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

private func defaultRemoteFeatureState() -> [SYNQFeature: Bool] {
    Dictionary(uniqueKeysWithValues: SYNQFeature.allCases.map { ($0, featureEnabledByLegacyPeer($0)) })
}

private final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    var onDismiss: ((String, String) -> Void)?
    var onAction: ((String, String, String, String?) -> Void)?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }
        if let revealPath = response.notification.request.content.userInfo["revealPath"] as? String {
            let url = URL(fileURLWithPath: revealPath)
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            return
        }
        if response.notification.request.content.categoryIdentifier == "synq.link.notification" {
            if let urlString = response.notification.request.content.userInfo["url"] as? String,
               let url = URL(string: urlString) {
                if response.actionIdentifier == "open" || response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                    NSWorkspace.shared.open(url)
                }
            }
            return
        }
        guard let notificationID = response.notification.request.content.userInfo["androidNotificationId"] as? String,
              let deviceID = response.notification.request.content.userInfo["androidDeviceId"] as? String else { return }
        if response.actionIdentifier == UNNotificationDismissActionIdentifier {
            onDismiss?(notificationID, deviceID)
        } else if response.actionIdentifier != UNNotificationDefaultActionIdentifier {
            let replyText = (response as? UNTextInputNotificationResponse)?.userText
            onAction?(notificationID, deviceID, response.actionIdentifier, replyText)
        }
    }
}

struct QueuedConnectionRequest {
    let connection: NWConnection
    let timestamp: Date
    var deviceID: String?
    var deviceName: String?
}

@MainActor
final class PairingCoordinator: ObservableObject {
    @Published private(set) var state: PairingState = .idle {
        didSet {
            if case .verification = state {
                // keep local confirmation status for the active session
            } else {
                isLocalConfirmed = false
            }
            switch state {
            case .idle: qrPairingManager.setIdle()
            case let .connecting(peer): qrPairingManager.setConnecting(peer: peer)
            case let .verification(peer, code): qrPairingManager.setVerifying(code: code, peer: peer)
            case let .connected(_, peer): qrPairingManager.setPaired(peer: peer)
            case let .failed(msg): qrPairingManager.setFailed(message: msg)
            }
        }
    }
    public let qrPairingManager = QRPairingManager()
    public var localDeviceID: String { deviceID }
    public var localDeviceName: String { deviceName }
    public var listeningPort: Int { Int(listener?.port?.rawValue ?? 42_458) }
    @Published private(set) var isLocalConfirmed: Bool = false
    @Published private(set) var trustedDeviceIDs: Set<String>
    @Published private(set) var clipboardStatus: String? = nil
    @Published private(set) var remoteBattery: RemoteBatteryStatus? = nil
    @Published private(set) var notificationsAuthorized = false
    @Published private(set) var notificationPermissionDetermined = false
    @Published private(set) var fileTransferStatus: String? = nil
    @Published private(set) var fileTransferActive = false
    @Published private(set) var fileTransfers: [String: FileTransferRow] = [:]
    @Published private(set) var macRinging = false
    @Published private(set) var androidRinging = false
    @Published private(set) var remoteFeatures = defaultRemoteFeatureState()
    @Published private(set) var notificationHistory: [NotificationHistoryItem] = []
    @Published private(set) var remoteCall: RemoteCallStatus?
    @Published private(set) var callConnectedAt: Date? = nil
    @Published private(set) var isScreenMirroring = false
    var mirrorViewerWindow: MirrorViewerWindowController?
    var batteryAlertCoordinator: BatteryAlertCoordinator?
    @Published private(set) var callStatus: String?
    @Published private(set) var inFlightCallActionToken: String?
    @Published private(set) var isSpeakerActive: Bool = false
    @Published private(set) var isMuteActive: Bool = false
    @Published private(set) var pingStatus: String?
    @Published private(set) var findDeviceStatus: String?
    @Published private(set) var queuedConnection: QueuedConnectionRequest? = nil
    @Published private(set) var pendingConnectionPeer: String? = nil
    private var findDeviceStatusClearWorkItem: DispatchWorkItem?
    private var findDeviceTimeoutWorkItem: DispatchWorkItem?
    @Published private(set) var remoteFileEntries: [RemoteFsEntry] = []
    @Published private(set) var remoteFilePath: String = ""
    @Published private(set) var isBrowsingFiles: Bool = false
    @Published private(set) var remoteFileBrowserError: String? = nil
    var remoteFileBrowserWindow: AnyObject?
    private var pendingSmsSends: [String: (Result<Void, SmsError>) -> Void] = [:]
    private var pendingFsListCallbacks: [String: (Result<[RemoteFsEntry], FsError>) -> Void] = [:]
    let quickActions = QuickActions()
    let mediaController = MediaController()
    let shortcuts = ShortcutSettings()
    var onSyncedContactsReceived: (([SyncedContact], [FavouriteContact]) -> Void)?
    var onDeviceFavouritesReceived: (([FavouriteContact]) -> Void)?
    var onContactsSyncError: ((String) -> Void)?
    var onConnected: (() -> Void)?

    var trustedDevices: [TrustedDeviceInfo] {
        trustRegistry.devices.map { device in
            TrustedDeviceInfo(id: device.id, name: device.name)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private let deviceID: String
    private var deviceName: String
    private let settings: SYNQSettings
    private let identity: MacIdentity
    private let trustRegistry: MacTrustRegistry
    private var listener: NWListener?
    private var session: Session?
    private var discoveryCancellable: AnyCancellable?
    private var settingsCancellable: AnyCancellable?
    private var reconnectWorkItem: DispatchWorkItem?
    private var secondaryInitiatorWorkItem: DispatchWorkItem?
    private var discoveredPeers: [DiscoveredPeer] = []
    private var automaticReconnectSuppressed = false
    private var connectionTimeoutWorkItem: DispatchWorkItem?
    private var heartbeatWorkItem: DispatchWorkItem?
    private var lastTrustedEndpoint: (host: String, port: Int, name: String)?
    private var reconnectAttempt = 0
    private var callRequestID: String?
    private var callTimeoutWorkItem: DispatchWorkItem?
    private var callStatusClearWorkItem: DispatchWorkItem?
    private var callActionTimeoutWorkItem: DispatchWorkItem?
    private var endedCallNotificationIDs: Set<String> = []
    private var pingRequestID: String?
    private var pingStatusClearWorkItem: DispatchWorkItem?
    private var pendingCallNumber: String?
    private var pendingCallExpiryWorkItem: DispatchWorkItem?
    private var remoteFeatureStateReceived = false
    private var clipboardSendID: String?
    private var clipboardTimeoutWorkItem: DispatchWorkItem?
    private var clipboardStatusClearWorkItem: DispatchWorkItem?
    private var lastSentClipboard: (text: String, time: TimeInterval)?
    private var clipboardMonitorTimer: Timer?
    private var lastObservedChangeCount = NSPasteboard.general.changeCount
    private var lastAutoSentChangeCount = -1
    private var lastReceivedChangeCount = -1
    private var clipboardAutoSyncCancellable: AnyCancellable?
    private var quietModeCancellable: AnyCancellable?
    private let notificationPresenter = NotificationPresenter()
    private var remoteNotificationCategories: [String: UNNotificationCategory] = [:]
    private var incomingFiles: [String: IncomingFileTransfer] = [:]
    private var outgoingFiles: [String: OutgoingFileTransfer] = [:]
    private var outgoingFileSources: [String: URL] = [:]
    private var fileOperationID: UUID?
    private var filePreparationCancellation: FileCancellationToken?
    private var outgoingFileQueue: [QueuedOutgoingItem] = []
    private var currentOutgoingTransferID: String?
    private let clipboardSyncEngine = ClipboardSyncEngine()
    private var incomingClipboardBatches: [String: IncomingClipboardBatch] = [:]
    private var fileTransferWindow: FileTransferWindowController?
    private var fileDropWindow: FileDropWindowController?
    private var fileShareConfirmWindow: FileShareConfirmWindowController?
    public let guestTransferManager = GuestTransferManager()
    @Published var guestTransferPanelRequested = false
    @Published var fileDropPanelRequested = false
    private var onOpenSettingsHandler: (() -> Void)?
    private lazy var callOverlayWindow = CallOverlayWindowController(pairing: self)
    private var hiddenCallOverlayIdentity: String?
    private var audibleCallIdentity: String?
    private var cancelledTransferIDs = Set<String>()
    private var findDeviceSound: NSSound?
    private var lastSentBattery: LocalBatteryStatus?
    private let diagnostics = SYNQDiagnostics()
    private let notificationHistoryStore: NotificationHistoryStore

    init(deviceID: String, deviceName: String, settings: SYNQSettings, startListenerOnLaunch: Bool = true) {
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.settings = settings
        let notificationHistoryStore = NotificationHistoryStore()
        self.notificationHistoryStore = notificationHistoryStore
        if settings.notificationHistoryEnabled {
            notificationHistory = notificationHistoryStore.load()
        }
        identity = MacIdentity()
        let trustRegistry = MacTrustRegistry()
        self.trustRegistry = trustRegistry
        trustedDeviceIDs = trustRegistry.deviceIDs
        notificationPresenter.onDismiss = { [weak self] notificationID, deviceID in
            Task { @MainActor [weak self] in
                self?.dismissAndroidNotification(notificationID, deviceID: deviceID)
            }
        }
        notificationPresenter.onAction = { [weak self] notificationID, deviceID, actionToken, replyText in
            Task { @MainActor [weak self] in
                self?.performAndroidNotificationAction(
                    notificationID,
                    deviceID: deviceID,
                    actionToken: actionToken,
                    replyText: replyText
                )
            }
        }
        let remoteNotificationCategory = UNNotificationCategory(
            identifier: "synq.android.notification",
            actions: [],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        let openLinkAction = UNNotificationAction(identifier: "open", title: "Open in Browser", options: [.foreground])
        let dismissLinkAction = UNNotificationAction(identifier: "dismiss", title: "Dismiss", options: [.destructive])
        let linkCategory = UNNotificationCategory(
            identifier: "synq.link.notification",
            actions: [openLinkAction, dismissLinkAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        remoteNotificationCategories[remoteNotificationCategory.identifier] = remoteNotificationCategory
        remoteNotificationCategories[linkCategory.identifier] = linkCategory
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().setNotificationCategories(Set(remoteNotificationCategories.values))
            UNUserNotificationCenter.current().delegate = notificationPresenter
            refreshNotificationAuthorization()
        }
        if startListenerOnLaunch {
            startListener()
        }
        quickActions.available = { [weak self] in self?.isFeatureAvailable($0) == true }
        quickActions.send = { [weak self] in self?.sendQuickPayload(kind: $0, payload: $1) == true }
        mediaController.allowed = { [weak self] in
            guard let self, case .connected = self.state else { return false }
            return self.isFeatureAvailable(.media)
        }
        mediaController.onState = { [weak self] in
            _ = self?.sendQuickPayload(kind: "media.state", payload: $0)
        }
        shortcuts.perform = { [weak self] action in
            switch action {
            case .clipboard: self?.sendClipboard()
            case .call: self?.sendCallFromClipboard()
            case .link: self?.quickActions.sendClipboardLink()
            case .ping: self?.sendPing()
            }
        }
        shortcuts.register()
        batteryAlertCoordinator = BatteryAlertCoordinator(pairing: self, settings: settings)
        mirrorViewerWindow = MirrorViewerWindowController(pairing: self)
        settingsCancellable = Publishers.CombineLatest3(
            settings.$globalFeatures,
            settings.$deviceFeatures,
            settings.$notificationHistoryEnabled
        )
            .dropFirst()
            .sink { [weak self] value in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if !self.featureEnabled(.battery) { self.remoteBattery = nil }
                    if !self.featureEnabled(.ping) { self.clearPingStatus() }
                    if !self.featureEnabled(.findDevice) { self.clearFindDeviceStatus() }
                    if !self.isFeatureAvailable(.links) { self.quickActions.reset() }
                    if !self.isFeatureAvailable(.media) {
                        self.mediaController.reset()
                        _ = self.sendQuickPayload(kind: "media.state", payload: [
                            "version": 1, "player": "Off", "title": "", "artist": "", "playing": false,
                            "position": 0, "duration": 0, "volume": 0, "detail": "Media control disabled on Mac"
                        ])
                    } else {
                        self.mediaController.refresh()
                    }
                    if !self.featureEnabled(.clipboard) {
                        self.disableUniversalClipboardAndCleanup()
                    }
                    if !self.featureEnabled(.notifications) { self.clearRemoteCall() }
                    if !self.featureEnabled(.calls) {
                        self.clearPendingCall()
                        self.clearCallStatus()
                    }
                    if value.2 {
                        self.notificationHistory = self.notificationHistoryStore.load()
                    } else {
                        self.clearNotificationHistory()
                    }
                    self.sendFeatureState()
                    self.publishLocalBattery(force: true)
                    if self.settings.clipboardAutoSync && self.isFeatureAvailable(.clipboard) && self.isConnected {
                        self.startClipboardMonitorIfNeeded()
                    } else {
                        self.stopClipboardMonitor()
                    }
                }
            }
        clipboardAutoSyncCancellable = settings.$clipboardAutoSync
            .dropFirst()
            .sink { [weak self] enabled in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if enabled && self.isFeatureAvailable(.clipboard) && self.isConnected {
                        self.startClipboardMonitorIfNeeded()
                    } else if !enabled {
                        self.stopClipboardMonitor()
                    }
                }
            }
        quietModeCancellable = settings.$quietModeEnabled
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.sendQuietModeState()
                }
            }
    }

    deinit {
        listener?.cancel()
        listener = nil
    }

    func refreshNotificationAuthorization() {
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.getNotificationSettings { [weak self] settings in
            let authorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            DispatchQueue.main.async {
                self?.notificationsAuthorized = authorized
                self?.notificationPermissionDetermined = settings.authorizationStatus != .notDetermined
            }
        }
    }

    func enableNotifications() {
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.getNotificationSettings { [weak self] settings in
            guard let self else { return }
            if settings.authorizationStatus != .notDetermined {
                DispatchQueue.main.async { self.openNotificationSettings() }
                return
            }
            Task { @MainActor in self.requestNotificationAuthorization() }
        }
    }

    private func requestNotificationAuthorization() {
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            DispatchQueue.main.async { [weak self] in
                self?.notificationsAuthorized = granted
                self?.notificationPermissionDetermined = true
            }
            if let error {
                NSLog("PLUGIN notifications authorization failed error=%@", String(describing: error))
            } else {
                NSLog("PLUGIN notifications authorization granted=%@", String(granted))
            }
        }
    }

    func openNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    func observe(_ discovery: BonjourDiscovery) {
        discoveryCancellable = discovery.$peers.sink { [weak self] peers in
            guard let self else { return }
            self.discoveredPeers = peers
            self.connectTrustedPeerIfNeeded(peers)
        }
    }

    func pair(host: String, port: Int, peerName: String, userInitiated: Bool = true) {
        if userInitiated {
            automaticReconnectSuppressed = false
            reconnectAttempt = 0
        }
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        secondaryInitiatorWorkItem?.cancel()
        secondaryInitiatorWorkItem = nil
        diagnostics.record(category: "pairing", event: "connection_started")
        guard let endpointPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            state = .failed("Invalid peer port")
            return
        }
        state = .connecting(peerName)
        lastTrustedEndpoint = (host, port, peerName)
        NSLog("PAIRING started peer=%@", peerName)
        let connection = NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: .tcp)
        let current = Session(connection: connection, peerName: peerName)
        current.initiatedLocally = true
        current.id = UUID().uuidString.lowercased()
        current.privateKey = P256.KeyAgreement.PrivateKey()
        current.localEphemeralKey = current.privateKey!.publicKey.x963Representation.base64EncodedString()
        session?.close()
        session = current
        remoteBattery = nil
        clearPingStatus()
        clearFindDeviceStatus()
        quickActions.reset()
        mediaController.reset()
        lastSentBattery = nil
        remoteFeatures = defaultRemoteFeatureState()
        remoteFeatureStateReceived = false
        clearRemoteCall()
        scheduleConnectionTimeout(for: current)
        configure(current) { [weak self, weak current] in
            guard let self, let current, current.privateKey != nil else { return }
            current.send(PairingMessage(
                kind: "pairing.offer",
                sessionId: current.id,
                deviceId: self.deviceID,
                deviceName: self.deviceName,
                publicKey: current.localEphemeralKey,
                platform: "macos"
            ))
        }
    }

    func confirm() {
        guard let current = session else { return }
        confirm(current)
    }

    private func confirm(_ current: Session) {
        current.localConfirmed = true
        isLocalConfirmed = true
        let identityKey = identity.publicKey
        current.send(PairingMessage(
            kind: "pairing.confirm",
            sessionId: current.id,
            deviceId: deviceID,
            identityKey: identityKey,
            proof: confirmationProof(
                key: current.pairingKey!,
                sessionID: current.id,
                deviceID: deviceID,
                identityKey: identityKey
            ),
            signature: identity.sign(authTranscript(current))
        ))
        completeIfConfirmed(current)
    }

    func cancel() {
        automaticReconnectSuppressed = true
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        secondaryInitiatorWorkItem?.cancel()
        secondaryInitiatorWorkItem = nil
        connectionTimeoutWorkItem?.cancel()
        heartbeatWorkItem?.cancel()
        cancelFileTransfer()
        let current = session
        session = nil
        current?.send(PairingMessage(kind: "pairing.cancel", sessionId: current?.id ?? ""))
        current?.close()
        stopMacSound()
        androidRinging = false
        clearRemoteCall()
        clearPendingCall()
        clearCallStatus()
        clearClipboardSendStatus()
        clearPingStatus()
        clearFindDeviceStatus()
        quickActions.reset()
        mediaController.reset()
        lastSentBattery = nil
        remoteFeatures = defaultRemoteFeatureState()
        remoteFeatureStateReceived = false
        state = .idle
    }

    func dismiss() {
        automaticReconnectSuppressed = true
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        connectionTimeoutWorkItem?.cancel()
        heartbeatWorkItem?.cancel()
        cancelFileTransfer()
        let current = session
        session = nil
        current?.close()
        stopMacSound()
        androidRinging = false
        remoteBattery = nil
        clearRemoteCall()
        clearPendingCall()
        clearCallStatus()
        clearClipboardSendStatus()
        clearPingStatus()
        clearFindDeviceStatus()
        quickActions.reset()
        mediaController.reset()
        lastSentBattery = nil
        remoteFeatures = defaultRemoteFeatureState()
        remoteFeatureStateReceived = false
        state = .idle
    }

    func forget(deviceID: String) {
        trustRegistry.remove(deviceID: deviceID)
        trustedDeviceIDs.remove(deviceID)
        settings.removeDevice(deviceID)
        if case let .connected(connectedID, _) = state, connectedID == deviceID { dismiss() }
        if trustedDeviceIDs.isEmpty {
            lastTrustedEndpoint = nil
            reconnectWorkItem?.cancel()
        }
        NSLog("PAIRING revoked peerId=%@", String(deviceID.prefix(8)))
    }

    func updateDeviceName(_ value: String) {
        deviceName = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
    }

    func sendCallFromClipboard() {
        guard let value = NSPasteboard.general.string(forType: .string) else {
            setTransientCallStatus("Copy a phone number first")
            return
        }
        sendCall(value)
    }

    func sendCallWhenConnected(_ value: String) {
        guard let number = normalizedPhoneNumber(value) else {
            setTransientCallStatus("Phone link does not contain a valid number")
            return
        }
        pendingCallNumber = number
        pendingCallExpiryWorkItem?.cancel()
        if flushPendingCallIfPossible() { return }
        callStatusClearWorkItem?.cancel()
        callStatusClearWorkItem = nil
        callStatus = "Waiting for Android connection…"
        let expiry = DispatchWorkItem { [weak self] in
            guard let self, self.pendingCallNumber == number else { return }
            self.pendingCallNumber = nil
            self.pendingCallExpiryWorkItem = nil
            self.setTransientCallStatus("Android did not connect in time")
        }
        pendingCallExpiryWorkItem = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: expiry)
    }

    func sendCall(_ value: String) {
        callStatusClearWorkItem?.cancel()
        callStatusClearWorkItem = nil
        guard isFeatureAvailable(.calls) else {
            setTransientCallStatus("Calls are turned off or require SYNQ on both devices")
            return
        }
        guard let number = normalizedPhoneNumber(value) else {
            setTransientCallStatus("Clipboard does not contain a valid phone number")
            return
        }
        guard let current = session, case .connected = state,
              let plaintext = try? JSONEncoder().encode(CallRequestPayload(number: number)),
              let encrypted = try? encrypt(plaintext, key: current.pairingKey!) else {
            setTransientCallStatus("Android is not connected")
            return
        }
        let messageID = UUID().uuidString.lowercased()
        callRequestID = messageID
        callStatus = "Sending call request…"
        current.send(PairingMessage(
            kind: "calls.request",
            sessionId: current.id,
            messageId: messageID,
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        callTimeoutWorkItem?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            guard self?.callRequestID == messageID else { return }
            self?.callRequestID = nil
            self?.setTransientCallStatus("Android did not confirm the call request")
        }
        callTimeoutWorkItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
    }

    private func clearCallStatus() {
        callTimeoutWorkItem?.cancel()
        callTimeoutWorkItem = nil
        callStatusClearWorkItem?.cancel()
        callStatusClearWorkItem = nil
        callRequestID = nil
        callStatus = nil
    }

    func sendSMS(recipient: String, body: String, completion: @escaping (Result<Void, SmsError>) -> Void) {
        guard case .connected = state, let current = session, let pairingKey = current.pairingKey else {
            completion(.failure(SmsError("Android is not connected")))
            return
        }
        guard isFeatureAvailable(.calls) else {
            completion(.failure(SmsError("Messaging is turned off on one of your devices")))
            return
        }
        let trimmedRecipient = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRecipient.isEmpty, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(.failure(SmsError("Recipient and message cannot be empty")))
            return
        }
        let sendID = UUID().uuidString.lowercased()
        let payload = SmsSendPayload(sendId: sendID, recipient: trimmedRecipient, body: body)
        guard let plaintext = try? JSONEncoder().encode(payload),
              let encrypted = try? encrypt(plaintext, key: pairingKey) else {
            completion(.failure(SmsError("Failed to encrypt message")))
            return
        }
        pendingSmsSends[sendID] = completion
        current.send(PairingMessage(
            kind: "sms.send",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))

        DispatchQueue.main.asyncAfter(deadline: .now() + 35) { [weak self] in
            if let pending = self?.pendingSmsSends.removeValue(forKey: sendID) {
                pending(.failure(SmsError("SMS sending timed out. Android did not confirm delivery.")))
            }
        }
    }

    func requestContactsSync() {
        guard let current = session, case .connected = state else {
            onContactsSyncError?("Android phone is not connected")
            return
        }
        guard let key = current.pairingKey else {
            onContactsSyncError?("Session encryption key unavailable")
            return
        }
        let payload = ["version": 1]
        guard let plaintext = try? JSONSerialization.data(withJSONObject: payload),
              let encrypted = try? encrypt(plaintext, key: key) else {
            onContactsSyncError?("Failed to prepare contacts request")
            return
        }
        let messageID = UUID().uuidString.lowercased()
        current.send(PairingMessage(
            kind: "contacts.request",
            sessionId: current.id,
            messageId: messageID,
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        NSLog("PLUGIN contacts.request sent")
    }

    func sendFavouritesUpdate(_ list: [FavouriteContact]) {
        guard let current = session, case .connected = state,
              let key = current.pairingKey else { return }
        let favouritesArray = list.prefix(30).map { contact -> [String: String] in
            var entry: [String: String] = ["name": contact.name, "number": contact.number]
            entry["id"] = contact.id
            return entry
        }
        let payload: [String: Any] = ["version": 1, "favourites": favouritesArray]
        guard let plaintext = try? JSONSerialization.data(withJSONObject: payload),
              let encrypted = try? encrypt(plaintext, key: key) else { return }
        current.send(PairingMessage(
            kind: "favourites.update",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        NSLog("PLUGIN favourites.update sent count=%d", list.prefix(30).count)
    }

    @discardableResult
    private func flushPendingCallIfPossible() -> Bool {
        let isConnected: Bool
        if case .connected = state { isConnected = true } else { isConnected = false }
        guard let number = pendingCallNumber,
              pendingPhoneCallCanDispatch(
                isConnected: isConnected,
                featureStateReceived: remoteFeatureStateReceived
              ) else { return false }
        pendingCallNumber = nil
        pendingCallExpiryWorkItem?.cancel()
        pendingCallExpiryWorkItem = nil
        sendCall(number)
        return true
    }

    private func clearPendingCall() {
        pendingCallNumber = nil
        pendingCallExpiryWorkItem?.cancel()
        pendingCallExpiryWorkItem = nil
    }

    private func setTransientCallStatus(_ status: String) {
        callStatusClearWorkItem?.cancel()
        callStatus = status
        let work = DispatchWorkItem { [weak self] in
            self?.callStatus = nil
            self?.callStatusClearWorkItem = nil
        }
        callStatusClearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func featureEnabled(_ feature: SYNQFeature, current: Session? = nil) -> Bool {
        let id = (current ?? session)?.remoteDeviceID
        return settings.isEnabled(feature, for: id?.isEmpty == false ? id : nil)
    }

    func isFeatureAvailable(_ feature: SYNQFeature) -> Bool {
        effectiveFeatureAvailable(
            localEnabled: featureEnabled(feature),
            remoteEnabled: remoteFeatures[feature] != false
        )
    }

    var isConnected: Bool {
        if case .connected = state { return true }
        return false
    }

    func startClipboardMonitorIfNeeded() {
        guard clipboardMonitorTimer == nil else { return }
        lastObservedChangeCount = NSPasteboard.general.changeCount
        clipboardMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.checkClipboardAutoSync()
            }
        }
    }

    func stopClipboardMonitor() {
        clipboardMonitorTimer?.invalidate()
        clipboardMonitorTimer = nil
    }

    func checkClipboardAutoSync() {
        guard let current = session, case .connected = state else { return }
        guard settings.clipboardAutoSync else { return }
        guard isFeatureAvailable(.clipboard) else { return }
        guard clipboardSendID == nil else { return }

        let pasteboard = NSPasteboard.general
        let currentChangeCount = pasteboard.changeCount
        guard currentChangeCount != lastObservedChangeCount else { return }
        lastObservedChangeCount = currentChangeCount

        guard currentChangeCount != lastReceivedChangeCount else { return }
        guard currentChangeCount != lastAutoSentChangeCount else { return }

        let extraction = MacPasteboardExtractor.extract(from: pasteboard, settings: settings)
        switch extraction {
        case .empty, .concealed:
            return
        case let .text(text, html, contentHash):
            guard !clipboardSyncEngine.shouldSuppressOutgoing(contentHash: contentHash) else { return }
            lastAutoSentChangeCount = currentChangeCount
            clipboardSyncEngine.recordSent(contentHash: contentHash)
            sendClipboardPayload(text: text, html: html, current: current, isAutoSync: true)
        case let .files(items, contentHash):
            guard !clipboardSyncEngine.shouldSuppressOutgoing(contentHash: contentHash) else { return }
            lastAutoSentChangeCount = currentChangeCount
            clipboardSyncEngine.recordSent(contentHash: contentHash)
            sendClipboardFiles(items, contentHash: contentHash, isAutoSync: true)
        }
    }

    func sendClipboard() {
        guard let current = session, case .connected = state else {
            setTransientClipboardStatus("Android is not connected")
            return
        }
        guard isFeatureAvailable(.clipboard) else {
            setTransientClipboardStatus("Universal Clipboard is turned off on one of your devices")
            return
        }
        let pasteboard = NSPasteboard.general
        let extraction = MacPasteboardExtractor.extract(from: pasteboard, settings: settings)
        switch extraction {
        case .empty:
            setTransientClipboardStatus("Clipboard has no supported content")
        case .concealed:
            setTransientClipboardStatus("Skipped sensitive clipboard content")
        case let .text(text, html, contentHash):
            guard clipboardSendID == nil else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if let last = lastSentClipboard, last.text == text, (now - last.time) < 3.0 {
                setTransientClipboardStatus("Already sent to Android")
                return
            }
            clipboardSyncEngine.recordSent(contentHash: contentHash, at: now)
            sendClipboardPayload(text: text, html: html, current: current, isAutoSync: false)
        case let .files(items, contentHash):
            clipboardSyncEngine.recordSent(contentHash: contentHash)
            sendClipboardFiles(items, contentHash: contentHash, isAutoSync: false)
        }
    }

    private func sendClipboardFiles(_ items: [UniversalClipboardStagedItem], contentHash: String, isAutoSync: Bool) {
        guard !items.isEmpty else { return }
        let batchID = UUID().uuidString.lowercased()
        let count = items.count
        let queued = items.enumerated().map { index, item in
            QueuedOutgoingItem(
                url: item.url,
                clipboard: ClipboardOfferMetadata(
                    batchId: batchID,
                    index: index,
                    count: count,
                    contentHash: contentHash,
                    category: item.category.rawValue,
                    origin: "macos",
                    isTemporaryStagedFile: item.isTemporaryStagedFile
                )
            )
        }
        // Cancel any older queued clipboard items so a newer copy supersedes cleanly
        outgoingFileQueue.removeAll(where: { $0.clipboard != nil })
        outgoingFileQueue.append(contentsOf: queued)
        clipboardStatus = count == 1
            ? (isAutoSync ? "Syncing \(items[0].category.displayLabel.lowercased()) to Android…" : "Sending to Android…")
            : "Syncing \(count) items to Android…"
        if currentOutgoingTransferID == nil && filePreparationCancellation == nil {
            processNextQueuedOutgoingFile()
        }
    }

    private func sendClipboardPayload(text: String, html: String?, current: Session, isAutoSync: Bool) {
        let richContent = RichClipboardContent(text: text, html: html)
        let plaintext = richContent.flatMap { try? JSONEncoder().encode($0) } ?? Data(text.utf8)
        guard let encrypted = try? encrypt(plaintext, key: current.pairingKey!) else {
            if !isAutoSync { setTransientClipboardStatus("Encryption failed") }
            return
        }
        let messageID = UUID().uuidString.lowercased()
        current.send(PairingMessage(
            kind: richContent == nil ? "clipboard.update" : "clipboard.rich",
            sessionId: current.id,
            messageId: messageID,
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        clipboardTimeoutWorkItem?.cancel()
        clipboardStatusClearWorkItem?.cancel()
        clipboardSendID = messageID
        let now = ProcessInfo.processInfo.systemUptime
        lastSentClipboard = (text: text, time: now)
        if isAutoSync {
            lastAutoSentChangeCount = NSPasteboard.general.changeCount
        }
        clipboardStatus = isAutoSync ? "Auto-synced to Android" : "Sending…"
        let timeout = DispatchWorkItem { [weak self, weak current] in
            guard let self, let current, self.session === current,
                  self.clipboardSendID == messageID else { return }
            self.setTransientClipboardStatus("No delivery acknowledgement")
            self.sendFeatureState()
        }
        clipboardTimeoutWorkItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: timeout)
        NSLog("PLUGIN clipboard sent (autoSync=%d)", isAutoSync ? 1 : 0)
    }

    private func setTransientClipboardStatus(_ value: String) {
        clipboardTimeoutWorkItem?.cancel()
        clipboardTimeoutWorkItem = nil
        clipboardSendID = nil
        clipboardStatusClearWorkItem?.cancel()
        clipboardStatus = value
        let work = DispatchWorkItem { [weak self] in
            self?.clipboardStatus = nil
            self?.clipboardStatusClearWorkItem = nil
        }
        clipboardStatusClearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    private func disableUniversalClipboardAndCleanup() {
        stopClipboardMonitor()
        clearClipboardSendStatus()
        outgoingFileQueue.removeAll(where: { $0.clipboard != nil })
        let activeClipboardOutgoing = outgoingFiles.filter { $0.value.isClipboardOffer }.map(\.key)
        for id in activeClipboardOutgoing {
            markTransferCancelled(id)
            session?.send(PairingMessage(kind: "files.cancel", sessionId: session?.id ?? "", transferId: id))
            if let t = outgoingFiles.removeValue(forKey: id) {
                t.cancel()
                t.cleanupTemporaryStagingIfNeeded()
            }
            if currentOutgoingTransferID == id { currentOutgoingTransferID = nil }
        }
        let activeClipboardIncoming = incomingFiles.filter { $0.value.isClipboardOffer }.map(\.key)
        for id in activeClipboardIncoming {
            markTransferCancelled(id)
            session?.send(PairingMessage(kind: "files.cancel", sessionId: session?.id ?? "", transferId: id))
            incomingFiles.removeValue(forKey: id)?.cancel()
        }
        incomingClipboardBatches.removeAll()
        clipboardSyncEngine.reset()
        UniversalClipboardCacheManager.shared.clearAll()
    }

    private func clearClipboardSendStatus() {
        clipboardTimeoutWorkItem?.cancel()
        clipboardTimeoutWorkItem = nil
        clipboardStatusClearWorkItem?.cancel()
        clipboardStatusClearWorkItem = nil
        clipboardSendID = nil
        clipboardStatus = nil
        lastSentClipboard = nil
    }

    func sendPing() {
        guard let current = session, case .connected = state else {
            setTransientPingStatus("Android is not connected")
            return
        }
        guard isFeatureAvailable(.ping) else {
            setTransientPingStatus("Ping requires SYNQ on both devices")
            return
        }
        guard let plaintext = try? JSONEncoder().encode(PingPayload(version: 1)),
              let encrypted = try? encrypt(plaintext, key: current.pairingKey!) else {
            setTransientPingStatus("Ping could not be encrypted")
            return
        }
        let messageID = UUID().uuidString.lowercased()
        pingRequestID = messageID
        pingStatusClearWorkItem?.cancel()
        pingStatus = "Pinging Android…"
        current.send(PairingMessage(
            kind: "ping.request",
            sessionId: current.id,
            messageId: messageID,
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        let timeout = DispatchWorkItem { [weak self] in
            guard self?.pingRequestID == messageID else { return }
            self?.pingRequestID = nil
            self?.setTransientPingStatus("Android did not acknowledge the ping")
        }
        pingStatusClearWorkItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: timeout)
    }

    private func receivePing(_ message: PairingMessage, in current: Session) throws {
        guard featureEnabled(.ping, current: current) else {
            sendFeatureState()
            return
        }
        guard case .connected = state,
              message.sessionId == current.id,
              let messageID = message.messageId,
              current.acceptMessageID(messageID),
              let nonce = message.nonce,
              let ciphertext = message.ciphertext,
              let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
              let payload = try? JSONDecoder().decode(PingPayload.self, from: plaintext),
              payload.version == 1 else { throw PairingError.invalidMessage }
        NSSound(named: NSSound.Name("Glass"))?.play()
        setTransientPingStatus("Ping from \(current.peerName)")
        current.send(PairingMessage(kind: "ping.ack", sessionId: current.id, messageId: messageID))
        NSLog("PLUGIN ping received")
    }

    private func setTransientPingStatus(_ value: String) {
        pingStatusClearWorkItem?.cancel()
        pingStatus = value
        let work = DispatchWorkItem { [weak self] in
            self?.pingStatus = nil
            self?.pingStatusClearWorkItem = nil
        }
        pingStatusClearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func clearPingStatus() {
        pingRequestID = nil
        pingStatusClearWorkItem?.cancel()
        pingStatusClearWorkItem = nil
        pingStatus = nil
    }

    private func sendQuickPayload(kind: String, payload: [String: Any]) -> Bool {
        guard let current = session, case .connected = state, let key = current.pairingKey,
              let data = try? JSONSerialization.data(withJSONObject: payload), data.count <= 32768,
              let encrypted = try? encrypt(data, key: key) else { return false }
        current.send(PairingMessage(kind: kind, sessionId: current.id,
            messageId: UUID().uuidString.lowercased(), nonce: encrypted.nonce, ciphertext: encrypted.ciphertext))
        return true
    }

    private func receiveQuickPayload(_ message: PairingMessage, current: Session) {
        guard session === current, case .connected = state, message.sessionId == current.id,
              let key = current.pairingKey, let id = message.messageId, current.acceptMessageID(id),
              let nonce = message.nonce, let ciphertext = message.ciphertext,
              let data = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: key), data.count <= 8192,
              let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              payload["version"] as? Int == 1 else { return }
        if message.kind == "quick.request" {
            guard let feature = payload["feature"] as? String, let sequence = payload["sequence"] as? Int,
                  current.quickSequence.accept(feature: feature, sequence: sequence) else { return }
        }
        if message.kind == "quick.request", payload["feature"] as? String == "media" {
            guard let requestID = payload["requestId"] as? String, UUID(uuidString: requestID) != nil else { return }
            let reply: (Bool) -> Void = { [weak self, weak current] accepted in
                guard let self, let current, self.session === current else { return }
                _ = self.sendQuickPayload(kind: "quick.result", payload: [
                    "version": 1, "requestId": requestID, "feature": "media", "accepted": accepted
                ])
            }
            guard isFeatureAvailable(.media), let action = payload["action"] as? String,
                  let value = payload["value"] as? String else { reply(false); return }
            mediaController.command(action: action, value: value, completion: reply)
        } else {
            quickActions.receive(message.kind, payload: payload)
        }
    }

    private func publishLocalBattery(force: Bool = false) {
        guard isFeatureAvailable(.battery),
              let current = session, case .connected = state,
              let status = currentMacBatteryStatus(),
              force || status != lastSentBattery,
              let plaintext = try? JSONEncoder().encode(BatteryPayload(
                level: status.level,
                isCharging: status.isCharging
              )),
              let encrypted = try? encrypt(plaintext, key: current.pairingKey!) else { return }
        lastSentBattery = status
        current.send(PairingMessage(
            kind: "battery.update",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        NSLog("PLUGIN battery sent level=%d charging=%@", status.level, String(status.isCharging))
    }

    func findAndroid() {
        findDeviceStatusClearWorkItem?.cancel()
        findDeviceTimeoutWorkItem?.cancel()
        guard session != nil, case .connected = state else {
            setTransientFindDeviceStatus("Android is not connected")
            return
        }
        guard isFeatureAvailable(.findDevice) else {
            setTransientFindDeviceStatus("Find Device is turned off in Settings")
            return
        }
        guard sendFindCommand(kind: "find.start") else {
            setTransientFindDeviceStatus("Could not send ring request")
            return
        }
        findDeviceStatus = "Ringing Android…"
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, !self.androidRinging else { return }
            self.setTransientFindDeviceStatus("Android did not respond to ring request")
        }
        findDeviceTimeoutWorkItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: timeout)
    }

    func stopFinding() {
        findDeviceTimeoutWorkItem?.cancel()
        stopMacSound()
        _ = sendFindCommand(kind: "find.stop")
        androidRinging = false
        setTransientFindDeviceStatus("Ringing stopped")
    }

    private func setTransientFindDeviceStatus(_ value: String) {
        findDeviceStatusClearWorkItem?.cancel()
        findDeviceStatus = value
        let work = DispatchWorkItem { [weak self] in
            self?.findDeviceStatus = nil
            self?.findDeviceStatusClearWorkItem = nil
        }
        findDeviceStatusClearWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func clearFindDeviceStatus() {
        findDeviceTimeoutWorkItem?.cancel()
        findDeviceTimeoutWorkItem = nil
        findDeviceStatusClearWorkItem?.cancel()
        findDeviceStatusClearWorkItem = nil
        findDeviceStatus = nil
    }

    private func sendFindCommand(kind: String) -> Bool {
        guard let current = session, case .connected = state,
              (kind != "find.start" || isFeatureAvailable(.findDevice)),
              let payload = try? JSONEncoder().encode(FindDevicePayload(alertId: "active")),
              let encrypted = try? encrypt(payload, key: current.pairingKey!) else { return false }
        current.send(PairingMessage(
            kind: kind,
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        return true
    }

    private func receiveFindCommand(_ message: PairingMessage, in current: Session, start: Bool) throws {
        if start && !featureEnabled(.findDevice, current: current) { return }
        guard case .connected = state,
              message.sessionId == current.id,
              let messageID = message.messageId,
              current.acceptMessageID(messageID),
              let nonce = message.nonce,
              let ciphertext = message.ciphertext,
              let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
              let payload = try? JSONDecoder().decode(FindDevicePayload.self, from: plaintext),
              payload.alertId == "active" else { throw PairingError.invalidMessage }
        if start {
            startMacSound()
            _ = sendFindCommand(kind: macRinging ? "find.started" : "find.stopped")
            setTransientFindDeviceStatus("Android is finding this Mac")
        } else {
            stopMacSound()
            androidRinging = false
            _ = sendFindCommand(kind: "find.stopped")
            setTransientFindDeviceStatus("Ringing stopped")
        }
        NSLog("PLUGIN find-device %@", start ? "started" : "stopped")
    }

    private func receiveFindAcknowledgement(
        _ message: PairingMessage,
        in current: Session,
        started: Bool
    ) throws {
        guard case .connected = state,
              message.sessionId == current.id,
              let messageID = message.messageId,
              current.acceptMessageID(messageID),
              let nonce = message.nonce,
              let ciphertext = message.ciphertext,
              let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
              let payload = try? JSONDecoder().decode(FindDevicePayload.self, from: plaintext),
              payload.alertId == "active" else { throw PairingError.invalidMessage }
        findDeviceTimeoutWorkItem?.cancel()
        androidRinging = started
        if started {
            setTransientFindDeviceStatus("Phone is ringing")
        } else {
            setTransientFindDeviceStatus("Ringing stopped")
        }
    }

    private func startMacSound() {
        guard !macRinging else { return }
        guard let sound = NSSound(contentsOfFile: "/System/Library/Sounds/Funk.aiff", byReference: true) else { return }
        sound.loops = true
        findDeviceSound = sound
        macRinging = true
        sound.play()
    }

    private func stopMacSound() {
        findDeviceSound?.stop()
        findDeviceSound = nil
        macRinging = false
    }

    func chooseAndSendFile() {
        guard session != nil, case .connected = state else {
            fileTransferStatus = "Not connected — file was not sent"
            return
        }
        guard isFeatureAvailable(.files) else {
            fileTransferStatus = "File transfer is turned off on one of your devices"
            return
        }
        // MenuBarExtra closes its transient window after invoking the action.
        // Present the picker on the next run-loop turn as an app-modal panel so
        // an LSUIElement app can reliably bring it in front of other windows.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.title = "Send Files to Android"
            panel.prompt = "Send"
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = true
            panel.level = .floating
            guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
            self.sendFiles(panel.urls)
        }
    }

    @discardableResult
    func sendDroppedFiles(_ urls: [URL]) -> Bool {
        guard session != nil, case .connected = state else {
            fileTransferStatus = "Not connected — file was not sent"
            return false
        }
        guard isFeatureAvailable(.files) else {
            fileTransferStatus = "File transfer is turned off on one of your devices"
            return false
        }
        let filtered = filterRegularFiles(urls)
        guard !filtered.valid.isEmpty else {
            if !filtered.directories.isEmpty {
                fileTransferStatus = "Drop files, not folders"
            } else {
                fileTransferStatus = "No valid files dropped"
            }
            return false
        }
        sendFiles(filtered.valid)
        return true
    }

    @discardableResult
    func sendDroppedFile(_ url: URL) -> Bool {
        sendDroppedFiles([url])
    }

    func startScreenMirror(captureAppOnly: Bool = false) {
        guard let current = session, case .connected = state, let key = current.pairingKey else { return }
        let sessionID = UUID().uuidString.lowercased()
        let quality = MirrorQuality.high1080p60
        let offer = MirrorOfferPayload(
            version: 1,
            sessionId: sessionID,
            width: quality.width,
            height: quality.height,
            fps: quality.fps,
            bitrate: quality.bitrate,
            captureAppOnly: captureAppOnly
        )
        guard let data = try? JSONEncoder().encode(offer),
              let encrypted = try? encrypt(data, key: key) else { return }
        current.send(PairingMessage(
            kind: "mirror.offer",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        mirrorViewerWindow?.show(sessionID: sessionID, deviceName: current.peerName, width: quality.width, height: quality.height)
        isScreenMirroring = true
    }

    func stopScreenMirror(sessionId: String) {
        guard let current = session, case .connected = state, let key = current.pairingKey else { return }
        let payload: [String: Any] = ["version": 1, "sessionId": sessionId]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let encrypted = try? encrypt(data, key: key) else { return }
        current.send(PairingMessage(
            kind: "mirror.stop",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        isScreenMirroring = false
        mirrorViewerWindow?.hide()
    }

    func sendMirrorInput(_ input: MirrorInputPayload) {
        guard let current = session, case .connected = state, let key = current.pairingKey else { return }
        guard let data = try? JSONEncoder().encode(input),
              let encrypted = try? encrypt(data, key: key) else { return }
        current.send(PairingMessage(
            kind: "mirror.input",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
    }

    func sendMirrorQualityChange(sessionId: String, quality: MirrorQuality) {
        guard let current = session, case .connected = state, let key = current.pairingKey else { return }
        let payload: [String: Any] = [
            "version": 1,
            "sessionId": sessionId,
            "width": quality.width,
            "height": quality.height,
            "fps": quality.fps,
            "bitrate": quality.bitrate
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let encrypted = try? encrypt(data, key: key) else { return }
        current.send(PairingMessage(
            kind: "mirror.quality",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
    }

    func sendMirrorMicAudio(sessionId: String, data: Data) {
        guard let current = session, case .connected = state, let key = current.pairingKey else { return }
        let payload: [String: Any] = [
            "version": 1,
            "sessionId": sessionId,
            "pcm": data.base64EncodedString()
        ]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload),
              let encrypted = try? encrypt(jsonData, key: key) else { return }
        current.send(PairingMessage(
            kind: "mirror.mic",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
    }

    func sendBatteryLowAlert(type: String, level: Int, isCritical: Bool) {
        guard let current = session, case .connected = state, let key = current.pairingKey else { return }
        let payload: [String: Any] = [
            "version": 1,
            "type": type,
            "level": level,
            "isCritical": isCritical
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let encrypted = try? encrypt(data, key: key) else { return }
        current.send(PairingMessage(
            kind: "battery.low_alert",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
    }

    @Published private(set) var suppressTransferWindowPresentation = false

    func sendFiles(_ urls: [URL], showTransferWindow: Bool = true) {
        suppressTransferWindowPresentation = !showTransferWindow
        guard session != nil, case .connected = state else {
            fileTransferStatus = "Not connected — file was not sent"
            return
        }
        guard isFeatureAvailable(.files) else {
            fileTransferStatus = "File transfer is turned off on one of your devices"
            return
        }
        let filtered = filterRegularFiles(urls)
        guard !filtered.valid.isEmpty else {
            if !filtered.directories.isEmpty {
                fileTransferStatus = "Folders cannot be sent directly"
            } else {
                fileTransferStatus = "No valid files selected"
            }
            return
        }
        outgoingFileQueue.append(contentsOf: filtered.valid.map { QueuedOutgoingItem(url: $0, clipboard: nil) })
        beginFileTransferUI()
        if currentOutgoingTransferID == nil && filePreparationCancellation == nil {
            processNextQueuedOutgoingFile()
        }
    }

    func confirmAndSendFiles(_ urls: [URL]) {
        if fileShareConfirmWindow == nil {
            fileShareConfirmWindow = FileShareConfirmWindowController(pairing: self, onOpenSettings: onOpenSettingsHandler)
        }
        fileShareConfirmWindow?.present(with: urls, onOpenSettings: onOpenSettingsHandler)
    }

    func configureShareConfirmation(onOpenSettings: (() -> Void)?) {
        self.onOpenSettingsHandler = onOpenSettings
    }

    func reconnectNow() {
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        secondaryInitiatorWorkItem?.cancel()
        secondaryInitiatorWorkItem = nil
        reconnectAttempt = 0
        automaticReconnectSuppressed = false
        if let endpoint = resolveConnectionEndpoint(
            discoveredPeers: discoveredPeers,
            trustedDeviceIDs: Set(trustedDeviceIDs),
            lastTrustedEndpoint: lastTrustedEndpoint
        ) {
            pair(host: endpoint.host, port: endpoint.port, peerName: endpoint.name, userInitiated: true)
        }
    }

    func networkPathChanged() {
        if listener == nil || listener?.state != .ready {
            startListener()
        }
        if !trustedDeviceIDs.isEmpty && state.isFailed {
            state = .idle
        }
        switch state {
        case .idle, .failed:
            reconnectWorkItem?.cancel()
            reconnectWorkItem = nil
            secondaryInitiatorWorkItem?.cancel()
            secondaryInitiatorWorkItem = nil
            reconnectAttempt = 0
            scheduleReconnect()
        default:
            break
        }
    }

    func exportDiagnostics() {
        let stateName: String
        switch state {
        case .idle: stateName = "idle"
        case .connecting: stateName = "connecting"
        case .verification: stateName = "verification"
        case .connected: stateName = "connected"
        case .failed: stateName = "failed"
        }
        let localFeatures = Dictionary(uniqueKeysWithValues: SYNQFeature.allCases.map {
            ($0, settings.isEnabled($0, for: nil))
        })
        guard let report = try? diagnostics.report(
            connectionState: stateName,
            transfers: Array(fileTransfers.values),
            localFeatures: localFeatures,
            remoteFeatures: remoteFeatures
        ) else { return }
        let panel = NSSavePanel()
        panel.title = "Export SYNQ Diagnostics"
        panel.nameFieldStringValue = "SYNQ-Diagnostics.json"
        panel.allowedContentTypes = [.json]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? report.write(to: url, options: .atomic)
    }

    private func processNextQueuedOutgoingFile() {
        guard !outgoingFileQueue.isEmpty else {
            currentOutgoingTransferID = nil
            fileTransferActive = fileTransfers.values.contains(where: { $0.active })
            return
        }
        guard let current = session, case .connected = state else {
            outgoingFileQueue.removeAll()
            currentOutgoingTransferID = nil
            fileTransferActive = false
            fileTransferStatus = "Not connected — queued files cancelled"
            return
        }
        guard isFeatureAvailable(.files) else {
            outgoingFileQueue.removeAll()
            currentOutgoingTransferID = nil
            fileTransferActive = fileTransfers.values.contains(where: { $0.active })
            fileTransferStatus = "File transfer is turned off on one of your devices"
            return
        }

        let queuedItem = outgoingFileQueue.removeFirst()
        let url = queuedItem.url
        let isClipboard = queuedItem.clipboard != nil
        if isClipboard && !isFeatureAvailable(.clipboard) {
            processNextQueuedOutgoingFile()
            return
        }
        if !isClipboard && !isFeatureAvailable(.files) {
            outgoingFileQueue.removeAll(where: { $0.clipboard == nil })
            currentOutgoingTransferID = nil
            fileTransferActive = fileTransfers.values.contains(where: { $0.active })
            fileTransferStatus = "File transfer is turned off on one of your devices"
            return
        }

        let expectedSessionID = current.id
        let operationID = UUID()
        let preparationCancellation = FileCancellationToken()
        fileOperationID = operationID
        filePreparationCancellation = preparationCancellation
        if !isClipboard {
            beginFileTransferUI()
        }

        let remaining = outgoingFileQueue.count
        let queueSuffix = remaining > 0 ? " (\(remaining) more queued)" : ""
        if !isClipboard {
            fileTransferStatus = "Preparing \(url.lastPathComponent)…\(queueSuffix)"
            diagnostics.record(category: "transfer", event: "send_started")
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let transfer = try OutgoingFileTransfer(
                    url: url,
                    cancellation: preparationCancellation,
                    clipboard: queuedItem.clipboard
                )
                DispatchQueue.main.async {
                    guard let self, self.fileOperationID == operationID,
                          let current = self.session, current.id == expectedSessionID,
                          case .connected = self.state else { return }
                    self.filePreparationCancellation = nil
                    self.currentOutgoingTransferID = transfer.transferID
                    do {
                        let payload = try JSONEncoder().encode(transfer.offer)
                        let encrypted = try encrypt(payload, key: current.pairingKey!)
                        self.outgoingFiles[transfer.transferID] = transfer
                        self.outgoingFileSources[transfer.transferID] = url
                        if !isClipboard {
                            self.updateFileTransfer(
                                id: transfer.transferID,
                                name: transfer.displayName,
                                status: "Waiting for Android…",
                                active: true
                            )
                        }
                        current.send(PairingMessage(
                            kind: "files.offer",
                            sessionId: current.id,
                            messageId: UUID().uuidString.lowercased(),
                            nonce: encrypted.nonce,
                            ciphertext: encrypted.ciphertext,
                            transferId: transfer.transferID
                        ))
                        if !isClipboard {
                            self.fileTransferStatus = "Waiting for Android…\(queueSuffix)"
                        }
                    } catch {
                        if !isClipboard {
                            self.fileTransferStatus = "Could not prepare \(url.lastPathComponent)"
                        }
                        self.currentOutgoingTransferID = nil
                        self.processNextQueuedOutgoingFile()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.fileOperationID == operationID else { return }
                    self.filePreparationCancellation = nil
                    self.fileTransferStatus = "Could not read \(url.lastPathComponent)"
                    self.currentOutgoingTransferID = nil
                    let failedTransferID = UUID().uuidString.lowercased()
                    self.updateFileTransfer(
                        id: failedTransferID,
                        name: url.lastPathComponent,
                        status: "Could not read file",
                        active: false
                    )
                    self.processNextQueuedOutgoingFile()
                }
            }
        }
    }

    func cancelFileTransfer() {
        outgoingFileQueue.removeAll()
        currentOutgoingTransferID = nil
        filePreparationCancellation?.cancel()
        filePreparationCancellation = nil
        let transferIDs = Set(incomingFiles.keys).union(outgoingFiles.keys)
        transferIDs.forEach { transferID in
            markTransferCancelled(transferID)
            session?.send(PairingMessage(kind: "files.cancel", sessionId: session?.id ?? "", transferId: transferID))
        }
        incomingFiles.values.forEach { $0.cancel() }
        incomingFiles.removeAll()
        outgoingFiles.values.forEach { $0.cancel() }
        outgoingFiles.removeAll()
        transferIDs.forEach { markFileTransferFinished(id: $0, status: "Transfer cancelled") }
        fileOperationID = nil
        fileTransferActive = false
        fileTransferStatus = "Transfer cancelled"
    }

    func cancelFileTransfer(id transferID: String) {
        markTransferCancelled(transferID)
        session?.send(PairingMessage(kind: "files.cancel", sessionId: session?.id ?? "", transferId: transferID))
        incomingFiles.removeValue(forKey: transferID)?.cancel()
        outgoingFiles.removeValue(forKey: transferID)?.cancel()
        markFileTransferFinished(id: transferID, status: "Transfer cancelled")
        if currentOutgoingTransferID == transferID {
            currentOutgoingTransferID = nil
            processNextQueuedOutgoingFile()
        }
        fileTransferActive = fileTransfers.values.contains(where: { $0.active })
        fileTransferStatus = "Transfer cancelled"
    }

    func retryFileTransfer(id transferID: String) {
        guard let url = outgoingFileSources[transferID] else { return }
        guard session != nil, case .connected = state else {
            markFileTransferFinished(id: transferID, status: "Reconnect before retrying")
            return
        }
        guard isFeatureAvailable(.files) else {
            markFileTransferFinished(id: transferID, status: "File transfer is turned off on one of your devices")
            return
        }
        fileTransfers.removeValue(forKey: transferID)
        outgoingFileSources.removeValue(forKey: transferID)
        diagnostics.record(category: "transfer", event: "retry_started")
        sendFiles([url])
    }

    func clearTransferHistory() {
        let inactiveIDs = fileTransfers.values.filter { !$0.active }.map(\.id)
        inactiveIDs.forEach { outgoingFileSources.removeValue(forKey: $0) }
        fileTransfers = fileTransfers.filter { $0.value.active }
        fileTransferActive = fileTransfers.values.contains(where: { $0.active })
    }

    func showFileTransferWindow(forActiveTransfer: Bool = false) {
        suppressTransferWindowPresentation = false
        if fileTransferWindow == nil {
            fileTransferWindow = FileTransferWindowController(pairing: self)
        }
        fileTransferWindow?.show(forActiveTransfer: forActiveTransfer)
    }

    func showFileDropWindow() {
        fileDropPanelRequested = true
    }

    func showGuestTransferWindow() {
        if !guestTransferManager.isSessionActive {
            guestTransferManager.startSession()
        }
        guestTransferPanelRequested = true
    }

    func browseRemoteFiles(path: String = "", completion: ((Result<[RemoteFsEntry], FsError>) -> Void)? = nil) {
        guard case .connected = state, let current = session, let pairingKey = current.pairingKey else {
            let err = "Android is not connected"
            remoteFileBrowserError = err
            completion?(.failure(FsError(err)))
            return
        }
        guard isFeatureAvailable(.files) else {
            let err = "File transfer is turned off on one of your devices"
            remoteFileBrowserError = err
            completion?(.failure(FsError(err)))
            return
        }
        isBrowsingFiles = true
        remoteFileBrowserError = nil
        let payload = FsListPayload(path: path)
        guard let plaintext = try? JSONEncoder().encode(payload),
              let encrypted = try? encrypt(plaintext, key: pairingKey) else {
            isBrowsingFiles = false
            let err = "Encryption error"
            remoteFileBrowserError = err
            completion?(.failure(FsError(err)))
            return
        }
        if let completion = completion {
            pendingFsListCallbacks[path] = completion
        }
        current.send(PairingMessage(
            kind: "fs.list",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
    }

    func pullRemoteFile(path: String) {
        guard case .connected = state, let current = session, let pairingKey = current.pairingKey else {
            fileTransferStatus = "Android is not connected"
            return
        }
        guard isFeatureAvailable(.files) else {
            fileTransferStatus = "File transfer is turned off on one of your devices"
            return
        }
        let payload = FsPullPayload(path: path)
        guard let plaintext = try? JSONEncoder().encode(payload),
              let encrypted = try? encrypt(plaintext, key: pairingKey) else { return }
        fileTransferStatus = "Requesting \(URL(fileURLWithPath: path).lastPathComponent) from Android…"
        showFileTransferWindow(forActiveTransfer: true)
        current.send(PairingMessage(
            kind: "fs.pull",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
    }

    func showRemoteFileBrowser() {
        if remoteFileBrowserWindow == nil {
            remoteFileBrowserWindow = RemoteFileBrowserWindowController(pairing: self)
        }
        (remoteFileBrowserWindow as? RemoteFileBrowserWindowController)?.show()
        browseRemoteFiles(path: remoteFilePath)
    }

    private func beginFileTransferUI() {
        fileTransferActive = true
        fileTransferWindow?.dismissManager.transferDidBegin()
        if !suppressTransferWindowPresentation {
            showFileTransferWindow(forActiveTransfer: true)
        }
    }

    private func startListener() {
        diagnostics.record(category: "transport", event: "listener_started")
        do {
            listener?.cancel()
            listener = nil
            let listener = try NWListener(using: .tcp, on: 42_458)
            listener.newConnectionHandler = { [weak self] connection in
                DispatchQueue.main.async { self?.accept(connection) }
            }
            listener.stateUpdateHandler = { [weak self] newState in
                switch newState {
                case .failed(let error):
                    NSLog("PAIRING listener failed error=%@", String(describing: error))
                    DispatchQueue.main.async {
                        self?.listener?.cancel()
                        self?.listener = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                            self?.startListener()
                        }
                    }
                case .ready:
                    NSLog("PAIRING listener ready on port 42458")
                default:
                    break
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            NSLog("PAIRING could not start listener: %@", error.localizedDescription)
            if trustedDeviceIDs.isEmpty {
                state = .failed("Could not start pairing listener")
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        secondaryInitiatorWorkItem?.cancel()
        secondaryInitiatorWorkItem = nil

        if case .connected(let activeDeviceID, _) = state, let current = session {
            handleSecondaryIncomingConnection(connection, activeSession: current, activeDeviceID: activeDeviceID)
            return
        }

        session?.close()
        state = .connecting("Android device")
        let current = Session(connection: connection, peerName: "Android device")
        current.initiatedLocally = false
        session = current
        scheduleConnectionTimeout(for: current)
        remoteBattery = nil
        clearPingStatus()
        quickActions.reset()
        mediaController.reset()
        lastSentBattery = nil
        remoteFeatures = defaultRemoteFeatureState()
        remoteFeatureStateReceived = false
        clearRemoteCall()
        configure(current, onReady: {})
    }

    private func handleSecondaryIncomingConnection(_ connection: NWConnection, activeSession: Session, activeDeviceID: String) {
        NSLog("TRANSPORT secondary incoming connection while connected to %@", activeDeviceID)
        let incomingSession = Session(connection: connection, peerName: "Incoming Device")
        incomingSession.initiatedLocally = false
        incomingSession.onMessage = { [weak self, weak incomingSession] message in
            guard let self, let incomingSession else { return }
            if message.kind == "pairing.offer" {
                let devID = message.deviceId ?? ""
                let devName = message.deviceName ?? "Device"
                if devID == activeDeviceID {
                    NSLog("TRANSPORT incoming reconnect from active device %@", devID)
                    self.session?.close()
                    self.session = incomingSession
                    self.receive(message, in: incomingSession)
                } else {
                    NSLog("TRANSPORT queueing secondary connection from %@ (%@)", devName, devID)
                    self.queuedConnection = QueuedConnectionRequest(
                        connection: connection,
                        timestamp: Date(),
                        deviceID: devID,
                        deviceName: devName
                    )
                    self.pendingConnectionPeer = devName
                }
            }
        }
        incomingSession.onFailure = { [weak self] in
            guard let self else { return }
            if self.queuedConnection?.connection === connection {
                self.queuedConnection = nil
                self.pendingConnectionPeer = nil
            }
        }
        connection.stateUpdateHandler = { [weak incomingSession] newState in
            DispatchQueue.main.async {
                guard let incomingSession else { return }
                switch newState {
                case .ready:
                    incomingSession.receive()
                case .failed, .cancelled:
                    incomingSession.onFailure?()
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)
    }

    func processQueuedConnection() {
        guard let queued = queuedConnection else { return }
        queuedConnection = nil
        pendingConnectionPeer = nil
        if Date().timeIntervalSince(queued.timestamp) < 30.0 && queued.connection.state == .ready {
            NSLog("TRANSPORT activating queued connection from %@", queued.deviceName ?? "Device")
            accept(queued.connection)
        }
    }

    func dismissQueuedConnection() {
        if let queued = queuedConnection {
            queued.connection.cancel()
            queuedConnection = nil
            pendingConnectionPeer = nil
        }
    }

    private func configure(_ current: Session, onReady: @escaping () -> Void) {
        current.onMessage = { [weak self, weak current] message in
            guard let self, let current else { return }
            self.receive(message, in: current)
        }
        current.onFailure = { [weak self, weak current] in
            guard let self, self.session === current else { return }
            self.connectionTimeoutWorkItem?.cancel()
            self.heartbeatWorkItem?.cancel()
            self.cancelIncomingFiles()
            self.clearClipboardSendStatus()
            self.clearCallStatus()
            for (_, callback) in self.pendingSmsSends {
                callback(.failure(SmsError("Android disconnected before sending completed")))
            }
            self.pendingSmsSends.removeAll()
            for (_, callback) in self.pendingFsListCallbacks {
                callback(.failure(FsError("Android disconnected")))
            }
            self.pendingFsListCallbacks.removeAll()
            self.isBrowsingFiles = false
            if !self.outgoingFiles.isEmpty {
                self.outgoingFiles.values.forEach { $0.cancel() }
                self.outgoingFiles.removeAll()
                self.fileTransferStatus = "File transfer interrupted"
            }
            self.session = nil
            self.remoteBattery = nil
            self.clearPingStatus()
            self.quickActions.reset()
            self.mediaController.reset()
            self.lastSentBattery = nil
            self.clearRemoteCall()
            self.remoteFeatures = defaultRemoteFeatureState()
            self.remoteFeatureStateReceived = false
            if let queued = self.queuedConnection, Date().timeIntervalSince(queued.timestamp) < 30.0, queued.connection.state == .ready {
                NSLog("TRANSPORT switching to queued connection from %@", queued.deviceName ?? "Device")
                self.processQueuedConnection()
                return
            }
            if !self.trustedDeviceIDs.isEmpty {
                self.state = .idle
                NSLog("TRANSPORT disconnected")
                self.diagnostics.record(category: "transport", event: "disconnected", outcome: "reconnecting")
                self.scheduleReconnect()
            } else {
                self.state = .failed("Pairing connection lost")
            }
        }
        current.connection.stateUpdateHandler = { [weak self, weak current] newState in
            DispatchQueue.main.async {
                guard let self, let current else { return }
                switch newState {
                case .ready:
                    NSLog("TRANSPORT connected")
                    current.receive()
                    onReady()
                case .failed, .cancelled:
                    current.onFailure?()
                case let .waiting(error) where localNetworkPermissionDenied(error):
                    guard self.session === current else { return }
                    self.connectionTimeoutWorkItem?.cancel()
                    self.heartbeatWorkItem?.cancel()
                    self.session = nil
                    self.clearPingStatus()
                    self.quickActions.reset()
                    if !self.isFeatureAvailable(.media) {
                        self.mediaController.reset()
                        _ = self.sendQuickPayload(kind: "media.state", payload: [
                            "version": 1, "player": "Off", "title": "", "artist": "", "playing": false,
                            "position": 0, "duration": 0, "volume": 0, "detail": "Media control disabled on Mac"
                        ])
                    } else {
                        self.mediaController.refresh()
                    }
                    self.lastSentBattery = nil
                    self.clearRemoteCall()
                    self.remoteFeatureStateReceived = false
                    current.close()
                    self.state = .failed("Local Network access is off. Enable SYNQ in System Settings → Privacy & Security → Local Network.")
                    self.diagnostics.record(category: "transport", event: "local_network_denied", outcome: "permission_required")
                default:
                    break
                }
            }
        }
        current.connection.start(queue: .main)
    }

    private func receive(_ message: PairingMessage, in current: Session) {
        do {
            switch message.kind {
            case "quick.request", "quick.result", "quick.event":
                receiveQuickPayload(message, current: current)
            case "heartbeat.ping":
                guard message.sessionId == current.id, case .connected = state else { return }
                current.heartbeatSupported = true
                current.send(PairingMessage(kind: "heartbeat.pong", sessionId: current.id, messageId: message.messageId))
            case "heartbeat.pong":
                guard message.sessionId == current.id, case .connected = state else { return }
                current.heartbeatSupported = true
            case "pairing.offer":
                guard let publicKey = message.publicKey else { throw PairingError.invalidMessage }
                current.id = message.sessionId
                current.peerName = message.deviceName ?? "Android device"
                guard let remoteDeviceID = message.deviceId else { throw PairingError.invalidMessage }
                current.remoteDeviceID = remoteDeviceID
                current.remoteEphemeralKey = publicKey
                if let qrToken = message.token {
                    if qrPairingManager.isSessionActive {
                        guard qrPairingManager.consumeTokenIfMatching(qrToken) else {
                            qrPairingManager.invalidateSession(reason: "Invalid or expired QR token")
                            throw PairingError.invalidMessage
                        }
                    }
                }
                let key = P256.KeyAgreement.PrivateKey()
                current.privateKey = key
                current.localEphemeralKey = key.publicKey.x963Representation.base64EncodedString()
                let material = try pairingMaterial(privateKey: key, remoteKey: publicKey, sessionID: current.id)
                current.code = material.code
                current.pairingKey = material.key
                current.send(PairingMessage(
                    kind: "pairing.answer",
                    sessionId: current.id,
                    deviceId: deviceID,
                    deviceName: deviceName,
                    publicKey: current.localEphemeralKey,
                    platform: "macos"
                ))
                authenticateOrPrompt(current)
            case "pairing.answer":
                guard message.sessionId == current.id,
                      let key = current.privateKey,
                      let publicKey = message.publicKey,
                      let remoteDeviceID = message.deviceId else { throw PairingError.invalidMessage }
                current.peerName = message.deviceName ?? current.peerName
                current.remoteDeviceID = remoteDeviceID
                current.remoteEphemeralKey = publicKey
                let material = try pairingMaterial(privateKey: key, remoteKey: publicKey, sessionID: current.id)
                current.code = material.code
                current.pairingKey = material.key
                authenticateOrPrompt(current)
            case "pairing.confirm":
                guard message.sessionId == current.id,
                      let remoteID = message.deviceId,
                      remoteID == current.remoteDeviceID,
                      let identityKey = message.identityKey,
                      let proof = message.proof,
                      let signature = message.signature,
                      trustedIdentityKey(remoteID).map({ $0 == identityKey }) ?? true,
                      verifyConfirmationProof(
                        proof,
                        key: current.pairingKey!,
                        sessionID: current.id,
                        deviceID: remoteID,
                        identityKey: identityKey
                      ),
                      verifySignature(signature, identityKey: identityKey, data: authTranscript(current))
                else { throw PairingError.invalidMessage }
                current.remoteIdentityKey = identityKey
                current.remoteConfirmed = true
                completeIfConfirmed(current)
            case "pairing.cancel":
                cancel()
            case "features.update":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let payload = try? JSONDecoder().decode(FeatureStatePayload.self, from: plaintext),
                      payload.version == 1,
                      SYNQFeature.allCases.filter(featureEnabledByLegacyPeer).allSatisfy({ payload.features[$0.rawValue] != nil }) else {
                    throw PairingError.invalidMessage
                }
                remoteFeatures = Dictionary(uniqueKeysWithValues: SYNQFeature.allCases.map {
                    ($0, payload.features[$0.rawValue] ?? false)
                })
                remoteFeatureStateReceived = true
                if !isFeatureAvailable(.links) { quickActions.reset() }
                mediaController.reset()
                mediaController.refresh()
                if remoteFeatures[.battery] == false { remoteBattery = nil }
                if remoteFeatures[.ping] == false { clearPingStatus() }
                if remoteFeatures[.clipboard] == false {
                    clearClipboardSendStatus()
                    stopClipboardMonitor()
                } else if settings.clipboardAutoSync && isFeatureAvailable(.clipboard) && isConnected {
                    startClipboardMonitorIfNeeded()
                }
                if remoteFeatures[.notifications] == false { clearRemoteCall() }
                if remoteFeatures[.calls] == false { clearCallStatus() }
                if remoteFeatures[.files] == false && fileTransferActive {
                    cancelFileTransfer()
                    fileTransferStatus = nil
                }
                if remoteFeatures[.findDevice] == false {
                    stopMacSound()
                    androidRinging = false
                }
                flushPendingCallIfPossible()
                publishLocalBattery(force: true)
            case "quiet_mode.update":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let payload = try? JSONDecoder().decode(QuietModePayload.self, from: plaintext),
                      payload.version == 1 else {
                    throw PairingError.invalidMessage
                }
                if payload.updatedAt > settings.quietModeUpdatedAt {
                    settings.setQuietModeEnabled(payload.enabled, updatedAt: payload.updatedAt)
                }
            case "ping.request":
                try receivePing(message, in: current)
            case "ping.ack":
                guard message.sessionId == current.id,
                      message.messageId == pingRequestID else { return }
                pingRequestID = nil
                setTransientPingStatus("Ping delivered")
            case "otp.offer":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let json = (try? JSONSerialization.jsonObject(with: plaintext)) as? [String: Any],
                      json["version"] as? Int == 1,
                      let rawCode = json["code"] as? String else { throw PairingError.invalidMessage }
                let sender = (json["sender"] as? String) ?? "Verification"
                let expiry = (json["expirySeconds"] as? Int) ?? 180
                let cleanCode = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
                guard (4...8).contains(cleanCode.count), cleanCode.allSatisfy({ $0.isLetter || $0.isNumber }) else {
                    throw PairingError.invalidMessage
                }
                current.send(PairingMessage(kind: "otp.ack", sessionId: current.id, messageId: messageID))
                Task { @MainActor in
                    OtpPromptController.shared.present(code: cleanCode, sender: sender, expirySeconds: expiry)
                }
            case "otp.ack":
                break
            case "clipboard.update", "clipboard.rich":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID) else { throw PairingError.invalidMessage }
                guard isFeatureAvailable(.clipboard),
                      settings.clipboardAndroidToMacEnabled,
                      settings.clipboardTextEnabled else {
                    current.send(PairingMessage(kind: "clipboard.rejected", sessionId: current.id, messageId: messageID))
                    return
                }
                guard let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!) else {
                    throw PairingError.invalidMessage
                }
                let text: String
                let html: String?
                if message.kind == "clipboard.rich",
                   let rich = try? JSONDecoder().decode(RichClipboardContent.self, from: plaintext) {
                    text = rich.text
                    html = rich.html
                } else if let raw = String(data: plaintext, encoding: .utf8) {
                    text = raw
                    html = nil
                } else {
                    throw PairingError.invalidMessage
                }
                guard !text.isEmpty, clipboardTextFits(text) else {
                    throw PairingError.invalidMessage
                }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
                if let html {
                    pasteboard.setString(html, forType: .html)
                }
                let receivedHash = MacPasteboardExtractor.sha256Hex(Data((text + (html ?? "")).utf8))
                self.clipboardSyncEngine.recordReceived(contentHash: receivedHash)
                self.lastReceivedChangeCount = pasteboard.changeCount
                self.lastObservedChangeCount = pasteboard.changeCount
                self.lastSentClipboard = (text: text, time: ProcessInfo.processInfo.systemUptime)
                current.send(PairingMessage(kind: "clipboard.ack", sessionId: current.id, messageId: messageID))
                self.setTransientClipboardStatus("Copied from Android")
                UniversalClipboardPasteboardWriter.postCopiedFromAndroidNotification(
                    description: "Text copied",
                    notificationsEnabled: self.settings.clipboardNotificationsEnabled
                )
                if self.isFeatureAvailable(.links), !self.settings.quietModeEnabled, let link = detectSmartLink(text) {
                    self.quickActions.handleReceivedClipboardLink(link)
                }
                NSLog("PLUGIN clipboard received from Android")
            case "clipboard.ack":
                guard message.messageId == clipboardSendID else { return }
                setTransientClipboardStatus("Clipboard synced to Android")
                NSLog("PLUGIN clipboard acknowledged")
            case "clipboard.rejected":
                guard message.messageId == clipboardSendID else { return }
                setTransientClipboardStatus("Clipboard is turned off on Android")
            case "find.start":
                try receiveFindCommand(message, in: current, start: true)
            case "find.stop":
                try receiveFindCommand(message, in: current, start: false)
            case "find.started":
                try receiveFindAcknowledgement(message, in: current, started: true)
            case "find.stopped":
                try receiveFindAcknowledgement(message, in: current, started: false)
            case "battery.update":
                guard featureEnabled(.battery, current: current) else { return }
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let payload = try? JSONDecoder().decode(BatteryPayload.self, from: plaintext),
                      (0...100).contains(payload.level) else {
                    throw PairingError.invalidMessage
                }
                remoteBattery = RemoteBatteryStatus(level: payload.level, isCharging: payload.isCharging)
                batteryAlertCoordinator?.handlePhoneBatteryUpdate(level: payload.level, isCharging: payload.isCharging)
                NSLog("PLUGIN battery received level=%d charging=%@", payload.level, String(payload.isCharging))
            case "battery.low_alert":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let json = try? JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
                      let level = json["level"] as? Int,
                      let isCritical = json["isCritical"] as? Bool else { return }
                batteryAlertCoordinator?.handlePhoneBatteryLowAlert(level: level, isCritical: isCritical, deviceName: current.peerName)
            case "call.connected_at":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let json = try? JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
                      let millis = json["connectedAtMillis"] as? NSNumber else { return }
                let date = Date(timeIntervalSince1970: millis.doubleValue / 1000.0)
                callConnectedAt = date
                if var call = remoteCall {
                    call.connectedAt = date
                    remoteCall = call
                }
            case "mirror.accepted":
                guard case .connected = state, message.sessionId == current.id else { return }
                isScreenMirroring = true
                var mirrorSessionId = UUID().uuidString.lowercased()
                if let nonce = message.nonce,
                   let ciphertext = message.ciphertext,
                   let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                   let json = try? JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
                   let sid = json["sessionId"] as? String {
                    mirrorSessionId = sid
                }
                mirrorViewerWindow?.show(sessionID: mirrorSessionId, deviceName: current.peerName)
            case "mirror.rejected", "mirror.stopped":
                isScreenMirroring = false
                mirrorViewerWindow?.hide()
            case "mirror.frame":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let json = try? JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
                      let b64Data = json["data"] as? String,
                      let frameData = Data(base64Encoded: b64Data) else { return }
                let isKeyframe = json["isKeyframe"] as? Bool ?? false
                let pts = (json["pts"] as? NSNumber)?.int64Value ?? 0
                let width = json["width"] as? Int ?? 1080
                let height = json["height"] as? Int ?? 2400
                if !(mirrorViewerWindow?.window?.isVisible ?? false) {
                    mirrorViewerWindow?.show(sessionID: message.sessionId, deviceName: current.peerName, width: width, height: height)
                }
                mirrorViewerWindow?.receiveVideoFrame(nalData: frameData, isKeyframe: isKeyframe, pts: pts, width: width, height: height)
            case "mirror.audio":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let json = try? JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
                      let b64 = json["pcm"] as? String,
                      let pcmData = Data(base64Encoded: b64) else { return }
                mirrorViewerWindow?.receiveAudioChunk(pcmData: pcmData)
            case "notifications.post":
                guard featureEnabled(.notifications, current: current) else { return }
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let payload = try? JSONDecoder().decode(RemoteNotificationPayload.self, from: plaintext),
                      !payload.packageName.isEmpty,
                      !payload.applicationName.isEmpty,
                      payload.callType == nil || normalizedRemoteCallType(payload.callType) != nil,
                      (!payload.title.isEmpty || !payload.text.isEmpty) else {
                    throw PairingError.invalidMessage
                }
                if shouldSuppressNotificationInQuietMode(quietModeEnabled: settings.quietModeEnabled, callType: payload.callType) {
                    if settings.notificationHistoryEnabled {
                        recordNotificationHistory(payload, deviceID: current.remoteDeviceID)
                    }
                    return
                }
                recordNotificationHistory(payload, deviceID: current.remoteDeviceID)
                updateRemoteCall(payload, deviceID: current.remoteDeviceID)
                if shouldUseSystemNotification(callType: payload.callType) {
                    postNotification(payload, deviceID: current.remoteDeviceID)
                }
            case "notifications.remove":
                guard featureEnabled(.notifications, current: current),
                      let reference = try receiveNotificationReference(message, in: current) else { return }
                removeRemoteNotification(reference.notificationId, deviceID: current.remoteDeviceID)
            case "notifications.action_performed":
                callActionTimeoutWorkItem?.cancel()
                callActionTimeoutWorkItem = nil
                inFlightCallActionToken = nil
            case "notifications.action_failed":
                callActionTimeoutWorkItem?.cancel()
                callActionTimeoutWorkItem = nil
                inFlightCallActionToken = nil
                setTransientCallStatus("Phone could not perform call action")
            case "calls.started", "calls.confirmation_required", "calls.rejected":
                guard message.messageId == callRequestID else { return }
                callTimeoutWorkItem?.cancel()
                callTimeoutWorkItem = nil
                callRequestID = nil
                switch message.kind {
                case "calls.started": setTransientCallStatus("Call started on Android")
                case "calls.confirmation_required": setTransientCallStatus("Confirm the call from the Android notification")
                default: setTransientCallStatus("Android rejected the call request")
                }
            case "favourites.update":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let key = current.pairingKey,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: key),
                      let json = try? JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
                      let favouritesArray = json["favourites"] as? [[String: Any]] else {
                    return
                }
                let deviceFavourites = favouritesArray.prefix(30).compactMap { item -> FavouriteContact? in
                    guard let name = item["name"] as? String,
                          let number = item["number"] as? String else { return nil }
                    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let trimmedNumber = number.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedName.isEmpty, !trimmedNumber.isEmpty else { return nil }
                    return FavouriteContact(name: trimmedName, number: trimmedNumber, id: item["id"] as? String)
                }
                DispatchQueue.main.async { [weak self] in
                    self?.onDeviceFavouritesReceived?(deviceFavourites)
                }
            case "contacts.response":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let json = try? JSONSerialization.jsonObject(with: plaintext) as? [String: Any],
                      let contactsArray = json["contacts"] as? [[String: Any]] else {
                    NSLog("PLUGIN contacts.response validation failed: sessionMatch=%d, hasNonce=%d, hasCiphertext=%d",
                          message.sessionId == current.id, message.nonce != nil, message.ciphertext != nil)
                    DispatchQueue.main.async { [weak self] in
                        self?.onContactsSyncError?("Failed to read contacts from Android")
                    }
                    return
                }
                if let messageID = message.messageId {
                    _ = current.acceptMessageID(messageID)
                }
                var map: [String: [String]] = [:]
                var order: [String] = []
                for item in contactsArray {
                    if let name = item["name"] as? String,
                       let number = item["number"] as? String {
                        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedNumber = number.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmedName.isEmpty, !trimmedNumber.isEmpty else { continue }
                        if map[trimmedName] == nil {
                            map[trimmedName] = []
                            order.append(trimmedName)
                        }
                        if !map[trimmedName]!.contains(trimmedNumber) {
                            map[trimmedName]!.append(trimmedNumber)
                        }
                    }
                }
                var result: [SyncedContact] = []
                for name in order {
                    result.append(SyncedContact(name: name, numbers: map[name] ?? []))
                }
                let deviceFavourites = (json["favourites"] as? [[String: Any]] ?? []).compactMap { item -> FavouriteContact? in
                    guard let name = item["name"] as? String,
                          let number = item["number"] as? String else { return nil }
                    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let trimmedNumber = number.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedName.isEmpty, !trimmedNumber.isEmpty else { return nil }
                    return FavouriteContact(name: trimmedName, number: trimmedNumber, id: item["id"] as? String)
                }
                NSLog("PLUGIN contacts.response accepted: %ld contacts, %ld device favourites", result.count, deviceFavourites.count)
                DispatchQueue.main.async { [weak self] in
                    self?.onSyncedContactsReceived?(result, deviceFavourites)
                }
            case "contacts.disabled":
                DispatchQueue.main.async { [weak self] in
                    self?.onContactsSyncError?("Contacts sync is turned off in SYNQ on your Android phone")
                }
            case "contacts.permission_needed":
                DispatchQueue.main.async { [weak self] in
                    self?.onContactsSyncError?("Please allow Contacts permission in SYNQ on your Android phone")
                }
            case "contacts.unavailable":
                DispatchQueue.main.async { [weak self] in
                    self?.onContactsSyncError?("Android couldn't read contacts. Check Contacts permission and try syncing again.")
                }
            case "files.offer":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let offer = try? JSONDecoder().decode(FileOfferPayload.self, from: plaintext),
                      UUID(uuidString: offer.transferId) != nil,
                      !offer.name.isEmpty,
                      offer.size >= 0,
                      offer.size <= 10 * 1024 * 1024 * 1024,
                      Data(base64Encoded: offer.sha256)?.count == 32 else {
                    throw PairingError.invalidMessage
                }
                let isClipboardOffer = (offer.purpose == "clipboard")
                if isClipboardOffer {
                    guard featureEnabled(.clipboard, current: current),
                          settings.clipboardAndroidToMacEnabled else {
                        current.send(PairingMessage(
                            kind: "files.rejected",
                            sessionId: current.id,
                            transferId: offer.transferId
                        ))
                        return
                    }
                    let cat = UniversalClipboardCategory(rawValue: offer.clipboardCategory ?? "")
                        ?? UniversalClipboardMimeDetector.category(for: URL(fileURLWithPath: offer.name), mimeType: offer.mimeType)
                    guard MacPasteboardExtractor.isCategoryEnabled(cat, settings: settings) else {
                        current.send(PairingMessage(
                            kind: "files.rejected",
                            sessionId: current.id,
                            transferId: offer.transferId
                        ))
                        return
                    }
                } else {
                    guard featureEnabled(.files, current: current) else {
                        current.send(PairingMessage(
                            kind: "files.rejected",
                            sessionId: current.id,
                            transferId: offer.transferId
                        ))
                        sendFeatureState()
                        return
                    }
                }
                guard incomingFiles[offer.transferId] == nil else { throw PairingError.invalidMessage }
                let dirAccess: ReceiveDirectoryAccess
                if isClipboardOffer {
                    let batchID = offer.clipboardBatchId ?? offer.transferId
                    let batchDir = UniversalClipboardCacheManager.shared.incomingBatchDirectory(batchID: batchID)
                    dirAccess = ReceiveDirectoryAccess(url: batchDir, scoped: false)
                } else {
                    dirAccess = settings.receiveDirectoryAccess()
                }
                let availableCapacity = (try? dirAccess.url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? Int64.max
                if availableCapacity < offer.size {
                    current.send(PairingMessage(
                        kind: "files.rejected",
                        sessionId: current.id,
                        transferId: offer.transferId
                    ))
                    if !isClipboardOffer {
                        fileTransferStatus = "Insufficient disk space on Mac"
                        updateFileTransfer(id: offer.transferId, name: offer.name, status: fileTransferStatus!, active: false)
                    }
                    return
                }
                let transfer = try IncomingFileTransfer(offer: offer, directoryAccess: dirAccess)
                incomingFiles[offer.transferId] = transfer
                if !isClipboardOffer {
                    fileOperationID = UUID()
                    beginFileTransferUI()
                    fileTransferStatus = "Receiving \(transfer.displayName): \(transfer.progressStatus(force: true)!)"
                    updateFileTransfer(
                        id: offer.transferId,
                        name: transfer.displayName,
                        status: fileTransferStatus!,
                        active: true,
                        fileSize: offer.size,
                        progressPercent: 0.0,
                        transferredBytes: 0,
                        transferSpeed: nil,
                        estimatedTimeRemaining: nil,
                        phase: .connecting
                    )
                } else {
                    clipboardStatus = "Receiving \(transfer.displayName) from Android…"
                }
                current.send(PairingMessage(
                    kind: "files.accept",
                    sessionId: current.id,
                    transferId: offer.transferId
                ))
                NSLog("PLUGIN file accepted name=%@ size=%lld clipboard=%d", transfer.displayName, offer.size, isClipboardOffer ? 1 : 0)
            case "files.chunk":
                if let transferID = message.transferId,
                   incomingFiles[transferID] == nil,
                   cancelledTransferIDs.contains(transferID) { return }
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let transferID = message.transferId,
                      let sequence = message.sequence,
                      let transfer = incomingFiles[transferID],
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let chunk = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!) else {
                    throw PairingError.invalidMessage
                }
                try transfer.append(chunk, sequence: sequence)
                if !transfer.isClipboardOffer, let progress = transfer.progressStatus() {
                    fileTransferStatus = "Receiving \(transfer.displayName): \(progress)"
                    let percent = transfer.expectedSize > 0 ? (Double(transfer.receivedSize) / Double(transfer.expectedSize)) * 100.0 : nil
                    updateFileTransfer(
                        id: transferID,
                        name: transfer.displayName,
                        status: fileTransferStatus!,
                        active: true,
                        fileSize: transfer.expectedSize,
                        progressPercent: percent,
                        transferredBytes: transfer.receivedSize,
                        transferSpeed: transfer.currentSpeedMBs,
                        estimatedTimeRemaining: transfer.currentETA,
                        phase: .receiving
                    )
                }
            case "files.complete":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let messageID = message.messageId,
                      current.acceptMessageID(messageID),
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let completion = try? JSONDecoder().decode(FileCompletePayload.self, from: plaintext) else {
                    throw PairingError.invalidMessage
                }
                guard let transfer = incomingFiles.removeValue(forKey: completion.transferId) else {
                    if cancelledTransferIDs.contains(completion.transferId) { return }
                    throw PairingError.invalidMessage
                }
                if !transfer.isClipboardOffer {
                    fileTransferStatus = "Verifying file integrity…"
                    updateFileTransfer(
                        id: completion.transferId,
                        name: transfer.displayName,
                        status: fileTransferStatus!,
                        active: true,
                        fileSize: transfer.expectedSize,
                        progressPercent: 100.0,
                        transferredBytes: transfer.receivedSize,
                        transferSpeed: nil,
                        estimatedTimeRemaining: 0,
                        phase: .verifying
                    )
                }
                do {
                    let destination = try transfer.finish(expectedHash: completion.sha256)
                    if transfer.isClipboardOffer {
                        handleCompletedIncomingClipboardFile(transfer: transfer, destination: destination)
                    } else {
                        let folder = destination.deletingLastPathComponent().path
                        fileTransferStatus = "Saved \(transfer.displayName) to \(folder)"
                        updateFileTransfer(
                            id: completion.transferId,
                            name: transfer.displayName,
                            status: fileTransferStatus!,
                            active: false,
                            fileSize: transfer.expectedSize,
                            destinationURL: destination,
                            progressPercent: 100.0,
                            transferredBytes: transfer.expectedSize,
                            transferSpeed: nil,
                            estimatedTimeRemaining: 0,
                            phase: .completed
                        )
                        fileTransferActive = fileTransfers.values.contains(where: { $0.active })
                        fileOperationID = nil
                    }
                    current.send(PairingMessage(
                        kind: "files.complete.ack",
                        sessionId: current.id,
                        transferId: completion.transferId
                    ))
                    NSLog("PLUGIN file received name=%@", transfer.displayName)
                } catch {
                    transfer.cancel()
                    if transfer.isClipboardOffer {
                        setTransientClipboardStatus("Clipboard transfer verification failed")
                    } else {
                        fileTransferStatus = "File verification failed"
                        updateFileTransfer(
                            id: completion.transferId,
                            name: transfer.displayName,
                            status: fileTransferStatus!,
                            active: false,
                            fileSize: transfer.expectedSize,
                            progressPercent: nil,
                            phase: .failed
                        )
                    }
                    throw error
                }
            case "files.accept":
                if let transferID = message.transferId,
                   outgoingFiles[transferID] == nil,
                   cancelledTransferIDs.contains(transferID) { return }
                guard case .connected = state,
                      message.sessionId == current.id,
                      let transferID = message.transferId,
                      let transfer = outgoingFiles[transferID] else { throw PairingError.invalidMessage }
                if !transfer.isClipboardOffer {
                    updateFileTransfer(id: transferID, name: transfer.displayName, status: "Sending \(transfer.displayName)…", active: true)
                }
                transfer.send(
                    through: current,
                    key: current.pairingKey!,
                    status: { [weak self] value in
                        guard let self, self.outgoingFiles[transferID] === transfer,
                              !transfer.isCancelled,
                              !self.cancelledTransferIDs.contains(transferID) else { return }
                        if transfer.isClipboardOffer {
                            self.clipboardStatus = "Syncing \(transfer.displayName)…"
                        } else {
                            self.fileTransferStatus = value
                            self.updateFileTransfer(id: transferID, name: transfer.displayName, status: value, active: true)
                        }
                    },
                    completion: { [weak self, weak current] result in
                        guard let self, let current, self.session === current else { return }
                        switch result {
                        case let .success(completion):
                            guard !transfer.isCancelled,
                                  self.outgoingFiles[transferID] === transfer,
                                  !self.cancelledTransferIDs.contains(transferID) else { return }
                            current.send(completion)
                        case .failure:
                            self.outgoingFiles.removeValue(forKey: transferID)
                            transfer.cleanupTemporaryStagingIfNeeded()
                            if self.currentOutgoingTransferID == transferID {
                                self.currentOutgoingTransferID = nil
                            }
                            if transfer.isCancelled {
                                if !transfer.isClipboardOffer {
                                    self.fileTransferStatus = "Transfer cancelled"
                                    self.markFileTransferFinished(id: transferID, status: "Transfer cancelled")
                                }
                                self.fileTransferActive = self.fileTransfers.values.contains(where: { $0.active })
                                self.fileOperationID = nil
                                self.processNextQueuedOutgoingFile()
                                return
                            } else {
                                if transfer.isClipboardOffer {
                                    self.setTransientClipboardStatus("Clipboard sync failed")
                                } else {
                                    self.fileTransferStatus = "File transfer failed"
                                }
                            }
                            self.fileTransferActive = self.fileTransfers.values.contains(where: { $0.active })
                            self.fileOperationID = nil
                            if !transfer.isClipboardOffer {
                                self.updateFileTransfer(id: transferID, name: transfer.displayName, status: self.fileTransferStatus!, active: false)
                            }
                            self.processNextQueuedOutgoingFile()
                        }
                    }
                )
            case "files.rejected":
                guard let transferID = message.transferId,
                      let transfer = outgoingFiles.removeValue(forKey: transferID) else { return }
                transfer.cancel()
                transfer.cleanupTemporaryStagingIfNeeded()
                markTransferCancelled(transferID)
                if transfer.isClipboardOffer {
                    setTransientClipboardStatus("Clipboard rejected on Android")
                    outgoingFileQueue.removeAll(where: { $0.clipboard != nil })
                } else {
                    markFileTransferFinished(id: transferID, status: "File transfer is turned off on Android")
                    outgoingFileQueue.removeAll(where: { $0.clipboard == nil })
                    fileTransferStatus = "File transfer is turned off on Android"
                }
                fileOperationID = nil
                filePreparationCancellation = nil
                if currentOutgoingTransferID == transferID {
                    currentOutgoingTransferID = nil
                }
                fileTransferActive = fileTransfers.values.contains(where: { $0.active })
            case "files.complete.ack":
                guard let transferID = message.transferId,
                      let transfer = outgoingFiles.removeValue(forKey: transferID) else { return }
                outgoingFileSources.removeValue(forKey: transferID)
                transfer.cleanupTemporaryStagingIfNeeded()
                if transfer.isClipboardOffer {
                    setTransientClipboardStatus("Synced \(transfer.displayName) to Android")
                } else {
                    fileTransferStatus = "\(transfer.displayName) saved on Android"
                    updateFileTransfer(id: transferID, name: transfer.displayName, status: fileTransferStatus!, active: false)
                }
                fileTransferActive = fileTransfers.values.contains(where: { $0.active })
                fileOperationID = nil
                filePreparationCancellation = nil
                if currentOutgoingTransferID == transferID {
                    currentOutgoingTransferID = nil
                }
                NSLog("PLUGIN file sent name=%@ clipboard=%d", transfer.displayName, transfer.isClipboardOffer ? 1 : 0)
                processNextQueuedOutgoingFile()
            case "files.cancel":
                guard let transferID = message.transferId else { return }
                markTransferCancelled(transferID)
                incomingFiles.removeValue(forKey: transferID)?.cancel()
                outgoingFiles.removeValue(forKey: transferID)?.cancel()
                markFileTransferFinished(id: transferID, status: "Transfer cancelled by Android")
                fileOperationID = nil
                fileTransferStatus = "Transfer cancelled by Android"
                if currentOutgoingTransferID == transferID {
                    currentOutgoingTransferID = nil
                    processNextQueuedOutgoingFile()
                }
                current.send(PairingMessage(kind: "files.cancel.ack", sessionId: current.id, transferId: transferID))
                NSLog("PLUGIN file cancellation received transfer=%@", String(transferID.prefix(8)))
            case "files.cancel.ack":
                if let transferID = message.transferId {
                    markFileTransferFinished(id: transferID, status: "Transfer cancelled")
                }
            case "files.chunk.ack":
                if let transferID = message.transferId, let sequence = message.sequence {
                    outgoingFiles[transferID]?.acknowledge(sequence: sequence)
                }
            case "sms.result":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let result = try? JSONDecoder().decode(SmsResultPayload.self, from: plaintext) else { return }
                if let callback = pendingSmsSends.removeValue(forKey: result.sendId) {
                    if result.status == "sent" {
                        callback(.success(()))
                    } else {
                        let errorMsg = result.error ?? (result.status == "permission_denied" ? "SMS permission denied on Android" : "SMS send failed")
                        callback(.failure(SmsError(errorMsg)))
                    }
                }
            case "fs.list.response":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let resp = try? JSONDecoder().decode(FsListResponsePayload.self, from: plaintext) else { return }
                isBrowsingFiles = false
                remoteFilePath = resp.path
                remoteFileEntries = resp.entries
                remoteFileBrowserError = nil
                if let callback = pendingFsListCallbacks.removeValue(forKey: resp.path) {
                    callback(.success(resp.entries))
                }
            case "fs.error":
                guard case .connected = state,
                      message.sessionId == current.id,
                      let nonce = message.nonce,
                      let ciphertext = message.ciphertext,
                      let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
                      let errPayload = try? JSONDecoder().decode(FsErrorPayload.self, from: plaintext) else { return }
                isBrowsingFiles = false
                remoteFileBrowserError = errPayload.error
                if let callback = pendingFsListCallbacks.removeValue(forKey: errPayload.path) {
                    callback(.failure(FsError(errPayload.error)))
                }
            default:
                break
            }
        } catch {
            current.close()
            state = .failed("Invalid pairing message")
            diagnostics.record(category: "protocol", event: "message_rejected", outcome: "session_closed")
        }
    }

    private func completeIfConfirmed(_ current: Session) {
        if current.localConfirmed && current.remoteConfirmed {
            connectionTimeoutWorkItem?.cancel()
            saveTrust(current)
            if let endpoint = current.connection.currentPath?.remoteEndpoint {
                switch endpoint {
                case .hostPort(let host, let port):
                    let hostString: String
                    switch host {
                    case .ipv4(let ip): hostString = "\(ip)"
                    case .ipv6(let ip): hostString = "\(ip)"
                    case .name(let name, _): hostString = name
                    @unknown default: hostString = ""
                    }
                    if !hostString.isEmpty {
                        lastTrustedEndpoint = (hostString, Int(port.rawValue), current.peerName)
                    }
                default:
                    break
                }
            }
            state = .connected(deviceID: current.remoteDeviceID, peerName: current.peerName)
            diagnostics.record(category: "pairing", event: "connected")
            reconnectAttempt = 0
            reconnectWorkItem?.cancel()
            reconnectWorkItem = nil
            secondaryInitiatorWorkItem?.cancel()
            secondaryInitiatorWorkItem = nil
            sendFeatureState()
            sendQuietModeState()
            publishLocalBattery(force: true)
            scheduleHeartbeat(for: current)
            requestContactsSync()
            onConnected?()
            NSLog("PAIRING verified peer=%@", current.peerName)
        }
    }

    private func sendQuietModeState() {
        guard let current = session, case .connected = state, let key = current.pairingKey else { return }
        let payload = QuietModePayload(
            version: 1,
            enabled: settings.quietModeEnabled,
            updatedAt: settings.quietModeUpdatedAt
        )
        guard let data = try? JSONEncoder().encode(payload),
              let encrypted = try? encrypt(data, key: key) else { return }
        current.send(PairingMessage(
            kind: "quiet_mode.update",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
    }

    private func sendFeatureState() {
        guard let current = session, case .connected = state, let key = current.pairingKey else { return }
        let features = Dictionary(uniqueKeysWithValues: SYNQFeature.allCases.map {
            ($0.rawValue, settings.isEnabled($0, for: current.remoteDeviceID))
        })
        guard let payload = try? JSONEncoder().encode(FeatureStatePayload(version: 1, features: features)),
              let encrypted = try? encrypt(payload, key: key) else { return }
        current.send(PairingMessage(
            kind: "features.update",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
    }

    private func cancelIncomingFiles() {
        let hadActiveTransfers = fileTransfers.values.contains(where: { $0.active })
        outgoingFileQueue.removeAll()
        currentOutgoingTransferID = nil
        incomingFiles.values.forEach { $0.cancel() }
        incomingFiles.removeAll()
        outgoingFiles.values.forEach { $0.cancel() }
        outgoingFiles.removeAll()
        fileTransfers = recoverInterruptedTransfers(fileTransfers)
        fileTransferActive = false
        fileOperationID = nil
        filePreparationCancellation = nil
        if fileTransferStatus?.hasPrefix("Receiving ") == true {
            fileTransferStatus = "File transfer interrupted"
        } else if fileTransferStatus?.hasPrefix("Sending ") == true || fileTransferStatus?.hasPrefix("Preparing ") == true {
            fileTransferStatus = "File transfer interrupted — reconnect to retry"
        }
        if hadActiveTransfers {
            diagnostics.record(category: "transfer", event: "interrupted", outcome: "retry_available")
        }
    }

    private func handleCompletedIncomingClipboardFile(transfer: IncomingFileTransfer, destination: URL) {
        let batchId = transfer.offer.clipboardBatchId ?? transfer.offer.transferId
        let expectedCount = max(1, transfer.offer.clipboardCount ?? 1)
        let index = transfer.offer.clipboardIndex ?? 0
        let mimeType = transfer.offer.mimeType
        let category = UniversalClipboardCategory(rawValue: transfer.offer.clipboardCategory ?? "")
            ?? UniversalClipboardMimeDetector.category(for: destination, mimeType: mimeType)

        var batch = incomingClipboardBatches[batchId] ?? IncomingClipboardBatch(
            batchId: batchId,
            expectedCount: expectedCount,
            contentHash: transfer.offer.clipboardContentHash
        )
        batch.receivedItems.append((index: index, url: destination, mimeType: mimeType, category: category))
        incomingClipboardBatches[batchId] = batch

        guard batch.receivedItems.count >= batch.expectedCount else {
            clipboardStatus = "Receiving \(batch.receivedItems.count) of \(batch.expectedCount)…"
            return
        }

        incomingClipboardBatches.removeValue(forKey: batchId)
        let sorted = batch.receivedItems.sorted { $0.index < $1.index }
        let pasteItems = sorted.map { (url: $0.url, mimeType: $0.mimeType, category: $0.category) }

        let newChangeCount = UniversalClipboardPasteboardWriter.writeFiles(pasteItems)
        lastReceivedChangeCount = newChangeCount
        lastObservedChangeCount = newChangeCount
        if let hash = batch.contentHash ?? transfer.offer.clipboardContentHash as String? {
            clipboardSyncEngine.recordReceived(contentHash: hash)
        } else {
            clipboardSyncEngine.recordReceived(contentHash: transfer.offer.sha256)
        }

        let desc: String
        if sorted.count == 1, let only = sorted.first {
            switch only.category {
            case .image: desc = "Image copied"
            case .video: desc = "Video copied"
            case .document:
                desc = destination.pathExtension.lowercased() == "pdf" ? "PDF copied" : "Document copied"
            case .text: desc = "Text copied"
            case .other: desc = "File copied"
            }
        } else {
            desc = "\(sorted.count) files copied"
        }

        setTransientClipboardStatus("Copied from Android")
        UniversalClipboardPasteboardWriter.postCopiedFromAndroidNotification(
            description: desc,
            revealURL: sorted.first?.url,
            notificationsEnabled: settings.clipboardNotificationsEnabled
        )

        let maxBytes = Int64(settings.clipboardMaxTempStorageMB) * 1024 * 1024
        UniversalClipboardCacheManager.shared.enforceLimit(maxBytes: maxBytes, protectedBatchIDs: [batchId])
    }

    private func markTransferCancelled(_ transferID: String) {
        cancelledTransferIDs.insert(transferID)
        if cancelledTransferIDs.count > 64, let first = cancelledTransferIDs.first {
            cancelledTransferIDs.remove(first)
        }
    }

    private func updateFileTransfer(
        id: String,
        name: String,
        status: String,
        active: Bool,
        fileSize: Int64? = nil,
        destinationURL: URL? = nil,
        progressPercent: Double? = nil,
        transferredBytes: Int64? = nil,
        transferSpeed: Double? = nil,
        estimatedTimeRemaining: TimeInterval? = nil,
        phase: TransferPhase? = nil
    ) {
        let previous = fileTransfers[id]
        fileTransfers[id] = FileTransferRow(
            id: id,
            name: name,
            status: status,
            active: active,
            startedAt: previous?.startedAt ?? Date(),
            retryable: !active && outgoingFileSources[id] != nil,
            fileSize: fileSize ?? previous?.fileSize,
            destinationURL: destinationURL ?? previous?.destinationURL,
            progressPercent: progressPercent ?? previous?.progressPercent,
            transferredBytes: transferredBytes ?? previous?.transferredBytes,
            transferSpeed: transferSpeed ?? previous?.transferSpeed,
            estimatedTimeRemaining: estimatedTimeRemaining ?? previous?.estimatedTimeRemaining,
            phase: phase ?? previous?.phase
        )
        pruneTransferHistory()
        fileTransferActive = fileTransfers.values.contains(where: { $0.active })
        fileTransferWindow?.checkAutoDismiss()
    }

    private func markFileTransferFinished(id: String, status: String, destinationURL: URL? = nil, phase: TransferPhase? = nil) {
        guard let transfer = fileTransfers[id] else { return }
        let resolvedPhase = phase ?? (destinationURL != nil || status.contains("complete") || status.hasPrefix("Saved ") ? .completed : .failed)
        fileTransfers[id] = FileTransferRow(
            id: transfer.id,
            name: transfer.name,
            status: status,
            active: false,
            startedAt: transfer.startedAt,
            retryable: outgoingFileSources[id] != nil,
            fileSize: transfer.fileSize,
            destinationURL: destinationURL ?? transfer.destinationURL,
            progressPercent: destinationURL != nil ? 100.0 : transfer.progressPercent,
            transferredBytes: destinationURL != nil ? transfer.fileSize : transfer.transferredBytes,
            transferSpeed: nil,
            estimatedTimeRemaining: 0,
            phase: resolvedPhase
        )
        pruneTransferHistory()
        fileTransferActive = fileTransfers.values.contains(where: { $0.active })
        fileTransferWindow?.checkAutoDismiss()
    }

    private func pruneTransferHistory() {
        let active = fileTransfers.values.filter { $0.active }
        let history = fileTransfers.values.filter { !$0.active }
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(maximumTransferHistory)
        fileTransfers = Dictionary(uniqueKeysWithValues: (active + Array(history)).map { ($0.id, $0) })
    }

    private func authenticateOrPrompt(_ current: Session) {
        if trustedIdentityKey(current.remoteDeviceID) != nil {
            confirm(current)
        } else {
            state = .verification(peerName: current.peerName, code: current.code!)
        }
    }

    private func authTranscript(_ current: Session) -> Data {
        let fields = current.initiatedLocally
            ? [deviceID, current.remoteDeviceID, current.localEphemeralKey, current.remoteEphemeralKey]
            : [current.remoteDeviceID, deviceID, current.remoteEphemeralKey, current.localEphemeralKey]
        return Data((["bridgey-auth-v1", current.id] + fields).joined(separator: "\0").utf8)
    }

    private func trustedIdentityKey(_ deviceID: String) -> String? {
        trustRegistry.identityKey(for: deviceID)
    }

    private func verifySignature(_ value: String, identityKey: String, data: Data) -> Bool {
        guard let publicData = Data(base64Encoded: identityKey),
              let signatureData = Data(base64Encoded: value),
              let publicKey = try? P256.Signing.PublicKey(x963Representation: publicData),
              let signature = try? P256.Signing.ECDSASignature(derRepresentation: signatureData) else { return false }
        return publicKey.isValidSignature(signature, for: data)
    }

    func connectTrustedPeerIfNeeded(_ peers: [DiscoveredPeer]) {
        guard !automaticReconnectSuppressed else { return }
        switch state {
        case .idle, .failed:
            break
        default:
            return
        }

        if let peer = peers.first(where: {
            guard let id = $0.deviceIDHint?.lowercased() else { return false }
            return trustedDeviceIDs.contains(id) && $0.host != nil && $0.port != nil
        }), let host = peer.host, let port = peer.port {
            lastTrustedEndpoint = (host, port, peer.deviceNameHint)
        }

        guard let peer = peers.first(where: {
            guard let id = $0.deviceIDHint?.lowercased() else { return false }
            return trustedDeviceIDs.contains(id)
        }), let host = peer.host, let port = peer.port else {
            secondaryInitiatorWorkItem?.cancel()
            secondaryInitiatorWorkItem = nil
            return
        }

        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil

        if shouldInitiateConnectionImmediately(localDeviceID: deviceID, remoteDeviceID: peer.deviceIDHint!) {
            secondaryInitiatorWorkItem?.cancel()
            secondaryInitiatorWorkItem = nil
            pair(host: host, port: port, peerName: peer.deviceNameHint, userInitiated: false)
        } else {
            guard secondaryInitiatorWorkItem == nil else { return }
            let peerName = peer.deviceNameHint
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.secondaryInitiatorWorkItem = nil
                guard !self.automaticReconnectSuppressed, self.state == .idle || self.state.isFailed else { return }
                NSLog("PAIRING initiating secondary fallback connection to %@", peerName)
                self.pair(host: host, port: port, peerName: peerName, userInitiated: false)
            }
            secondaryInitiatorWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + secondaryInitiatorFallbackDelay, execute: work)
        }
    }

    private func scheduleReconnect() {
        guard !automaticReconnectSuppressed,
              !trustedDeviceIDs.isEmpty,
              reconnectWorkItem == nil else { return }
        let delay = reconnectDelay(attempt: reconnectAttempt)
        reconnectAttempt += 1
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.reconnectWorkItem = nil
            guard !self.automaticReconnectSuppressed, self.state == .idle || self.state.isFailed else { return }
            self.connectTrustedPeerIfNeeded(self.discoveredPeers)
            if self.state == .idle || self.state.isFailed { self.scheduleReconnect() }
        }
        reconnectWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleConnectionTimeout(for current: Session) {
        connectionTimeoutWorkItem?.cancel()
        let timeout = DispatchWorkItem { [weak self, weak current] in
            guard let self, let current, self.session === current else { return }
            guard case .connecting = self.state else { return }
            self.session = nil
            current.close()
            self.state = .idle
            NSLog("TRANSPORT connection timed out")
            self.scheduleReconnect()
        }
        connectionTimeoutWorkItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: timeout)
    }

    private func scheduleHeartbeat(for current: Session) {
        heartbeatWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self, weak current] in
            guard let self, let current, self.session === current, case .connected = self.state else { return }
            if heartbeatExpired(supported: current.heartbeatSupported, lastReceivedAt: current.lastReceivedAt) {
                NSLog("TRANSPORT heartbeat timed out")
                current.close()
                return
            }
            current.send(PairingMessage(
                kind: "heartbeat.ping",
                sessionId: current.id,
                messageId: UUID().uuidString.lowercased()
            ))
            self.publishLocalBattery()
            self.mediaController.refresh()
            self.scheduleHeartbeat(for: current)
        }
        heartbeatWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    private func postNotification(_ payload: RemoteNotificationPayload, deviceID: String) {
        let content = UNMutableNotificationContent()
        content.title = payload.callType == nil ? payload.applicationName : remoteCallStatusTitle(payload.callType)
        content.subtitle = payload.title
        content.body = payload.callType == nil ? payload.text : remoteCallDetail(payload.text, type: payload.callType)
        content.sound = .default
        content.categoryIdentifier = notificationCategoryIdentifier(for: payload, deviceID: deviceID)
        if let attachment = notificationIconAttachment(for: payload) {
            content.attachments = [attachment]
        }
        content.userInfo = [
            "androidPackage": payload.packageName,
            "androidNotificationId": payload.notificationId,
            "androidDeviceId": deviceID,
        ]
        let request = UNNotificationRequest(
            identifier: remoteNotificationRequestIdentifier(deviceID: deviceID, notificationID: payload.notificationId),
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                NSLog("PLUGIN notification delivery failed package=%@ error=%@", payload.packageName, String(describing: error))
            } else {
                NSLog("PLUGIN notification received package=%@", payload.packageName)
            }
        }
    }

    private func recordEndedCallNotificationID(_ id: String) {
        endedCallNotificationIDs.insert(id)
        if endedCallNotificationIDs.count > 64, let first = endedCallNotificationIDs.first {
            endedCallNotificationIDs.remove(first)
        }
    }

    func performRemoteCallAction(_ action: RemoteCallAction) {
        guard let call = remoteCall else { return }
        guard inFlightCallActionToken == nil else { return }
        inFlightCallActionToken = action.id

        let isHangUpOrDecline = isCallEndingActionTitle(action.title)

        if isHangUpOrDecline {
            recordEndedCallNotificationID(call.notificationID)
            setTransientCallStatus("Ending call…")
        } else if action.title.localizedCaseInsensitiveContains("speaker") {
            isSpeakerActive.toggle()
        } else if action.title.localizedCaseInsensitiveContains("mute") {
            isMuteActive.toggle()
        }

        performAndroidNotificationAction(
            call.notificationID,
            deviceID: call.deviceID,
            actionToken: action.id,
            replyText: nil
        )

        callActionTimeoutWorkItem?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.callActionTimeoutWorkItem = nil
            if self.inFlightCallActionToken == action.id {
                self.inFlightCallActionToken = nil
                if self.remoteCall?.notificationID == call.notificationID {
                    self.setTransientCallStatus(isHangUpOrDecline ? "Call hang-up timed out" : "Call action timed out")
                }
            }
        }
        callActionTimeoutWorkItem = timeout
        let timeoutDelay = isHangUpOrDecline ? 4.0 : 0.4
        DispatchQueue.main.asyncAfter(deadline: .now() + timeoutDelay, execute: timeout)
    }

    func hideCallOverlay() {
        if let call = remoteCall {
            hiddenCallOverlayIdentity = callOverlayIdentity(call.notificationID, deviceID: call.deviceID)
        }
        callOverlayWindow.hide()
    }

    private func updateRemoteCall(_ payload: RemoteNotificationPayload, deviceID: String) {
        guard !endedCallNotificationIDs.contains(payload.notificationId) else { return }
        guard let callType = normalizedRemoteCallType(payload.callType) else { return }
        let identity = callOverlayIdentity(payload.notificationId, deviceID: deviceID)
        if let existing = remoteCall,
           existing.notificationID != payload.notificationId || existing.deviceID != deviceID {
            clearRemoteCall()
        }
        clearCallStatus()
        let actions = (payload.actions ?? []).filter { !$0.allowsReply }.prefix(4).map {
            RemoteCallAction(id: $0.actionToken, title: $0.title)
        }
        var connectedAtDate: Date? = remoteCall?.connectedAt ?? callConnectedAt
        if callType == "ongoing" && connectedAtDate == nil {
            connectedAtDate = Date()
            callConnectedAt = connectedAtDate
        } else if callType != "ongoing" {
            connectedAtDate = nil
            callConnectedAt = nil
        }
        remoteCall = RemoteCallStatus(
            notificationID: payload.notificationId,
            deviceID: deviceID,
            applicationName: payload.applicationName,
            caller: payload.title,
            detail: remoteCallDetail(payload.text, type: callType),
            type: callType,
            actions: actions,
            connectedAt: connectedAtDate
        )
        mediaController.callChanged(active: ["incoming", "ongoing"].contains(callType))
        if hiddenCallOverlayIdentity != identity {
            callOverlayWindow.show()
        }
        if callType == "incoming", audibleCallIdentity != identity {
            NSSound.beep()
            audibleCallIdentity = identity
        }
    }

    func clearNotificationHistory() {
        notificationHistoryStore.clear()
        notificationHistory = []
    }

    private func recordNotificationHistory(_ payload: RemoteNotificationPayload, deviceID: String) {
        guard settings.notificationHistoryEnabled else { return }
        let item = NotificationHistoryItem(
            id: remoteNotificationRequestIdentifier(deviceID: deviceID, notificationID: payload.notificationId),
            packageName: String(payload.packageName.prefix(256)),
            applicationName: String(payload.applicationName.prefix(128)),
            title: String(payload.title.prefix(1_024)),
            text: String(payload.text.prefix(8_192)),
            receivedAt: Date()
        )
        notificationHistory = notificationHistoryStore.record(item, in: notificationHistory)
    }

    private func notificationIconAttachment(for payload: RemoteNotificationPayload) -> UNNotificationAttachment? {
        guard let data = remoteNotificationIconData(payload.applicationIcon) else { return nil }
        let fileManager = FileManager.default
        guard let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent("SYNQ/NotificationIcons", isDirectory: true)
        let file = directory.appendingPathComponent(
            remoteNotificationIconFileName(packageName: payload.packageName, data: data)
        )
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            if !fileManager.fileExists(atPath: file.path) { try data.write(to: file, options: .atomic) }
            return try UNNotificationAttachment(
                identifier: "android-app-icon",
                url: file,
                options: [UNNotificationAttachmentOptionsTypeHintKey: UTType.png.identifier]
            )
        } catch {
            NSLog("PLUGIN notification icon attachment failed package=%@ error=%@", payload.packageName, String(describing: error))
            return nil
        }
    }

    private func notificationCategoryIdentifier(for payload: RemoteNotificationPayload, deviceID: String) -> String {
        let actions = (payload.actions ?? []).prefix(4).compactMap { action -> UNNotificationAction? in
            guard action.actionToken.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
                  !action.title.isEmpty,
                  action.title.count <= 64 else { return nil }
            if action.allowsReply {
                return UNTextInputNotificationAction(
                    identifier: action.actionToken,
                    title: action.title,
                    options: [],
                    textInputButtonTitle: "Send",
                    textInputPlaceholder: "Reply"
                )
            }
            return UNNotificationAction(identifier: action.actionToken, title: action.title, options: [])
        }
        guard !actions.isEmpty else { return "synq.android.notification" }
        let categoryID = remoteNotificationCategoryIdentifier(
            deviceID: deviceID,
            notificationID: payload.notificationId,
            actionTokens: actions.map(\.identifier)
        )
        remoteNotificationCategories[categoryID] = UNNotificationCategory(
            identifier: categoryID,
            actions: actions,
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        while remoteNotificationCategories.count > 129,
              let staleID = remoteNotificationCategories.keys.first(where: { $0 != "synq.android.notification" }) {
            remoteNotificationCategories.removeValue(forKey: staleID)
        }
        UNUserNotificationCenter.current().setNotificationCategories(Set(remoteNotificationCategories.values))
        return categoryID
    }

    private func dismissAndroidNotification(_ notificationID: String, deviceID: String) {
        guard case let .connected(connectedDeviceID, _) = state,
              connectedDeviceID == deviceID,
              let current = session,
              current.remoteDeviceID == deviceID,
              featureEnabled(.notifications, current: current),
              !notificationID.isEmpty,
              notificationID.count <= 512,
              let plaintext = try? JSONEncoder().encode(NotificationReferencePayload(notificationId: notificationID)),
              let encrypted = try? encrypt(plaintext, key: current.pairingKey!) else { return }
        current.send(PairingMessage(
            kind: "notifications.dismiss",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        diagnostics.record(category: "notification", event: "dismiss_sent")
    }

    private func performAndroidNotificationAction(
        _ notificationID: String,
        deviceID: String,
        actionToken: String,
        replyText: String?
    ) {
        guard case let .connected(connectedDeviceID, _) = state,
              connectedDeviceID == deviceID,
              let current = session,
              current.remoteDeviceID == deviceID,
              featureEnabled(.notifications, current: current),
              !notificationID.isEmpty,
              notificationID.count <= 512,
              actionToken.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              (replyText?.count ?? 0) <= 4_096,
              let plaintext = try? JSONEncoder().encode(NotificationActionCommandPayload(
                notificationId: notificationID,
                actionToken: actionToken,
                replyText: replyText
              )),
              let encrypted = try? encrypt(plaintext, key: current.pairingKey!) else { return }
        current.send(PairingMessage(
            kind: "notifications.action",
            sessionId: current.id,
            messageId: UUID().uuidString.lowercased(),
            nonce: encrypted.nonce,
            ciphertext: encrypted.ciphertext
        ))
        diagnostics.record(category: "notification", event: replyText == nil ? "action_sent" : "reply_sent")
    }

    private func receiveNotificationReference(_ message: PairingMessage, in current: Session) throws -> NotificationReferencePayload? {
        guard case .connected = state,
              message.sessionId == current.id,
              let messageID = message.messageId,
              current.acceptMessageID(messageID),
              let nonce = message.nonce,
              let ciphertext = message.ciphertext,
              let plaintext = try? decrypt(nonce: nonce, ciphertext: ciphertext, key: current.pairingKey!),
              let payload = try? JSONDecoder().decode(NotificationReferencePayload.self, from: plaintext),
              !payload.notificationId.isEmpty,
              payload.notificationId.count <= 512 else {
            throw PairingError.invalidMessage
        }
        return payload
    }

    private func removeRemoteNotification(_ notificationID: String, deviceID: String) {
        if remoteCall?.notificationID == notificationID && remoteCall?.deviceID == deviceID {
            callActionTimeoutWorkItem?.cancel()
            callActionTimeoutWorkItem = nil
            inFlightCallActionToken = nil
            isSpeakerActive = false
            isMuteActive = false
            clearCallStatus()
            mediaController.callChanged(active: false)
            remoteCall = nil
            callConnectedAt = nil
            callOverlayWindow.hide()
            hiddenCallOverlayIdentity = nil
            audibleCallIdentity = nil
        }
        let identifier = remoteNotificationRequestIdentifier(deviceID: deviceID, notificationID: notificationID)
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        diagnostics.record(category: "notification", event: "removed_remotely")
    }

    private func clearRemoteCall() {
        mediaController.callChanged(active: false)
        callActionTimeoutWorkItem?.cancel()
        callActionTimeoutWorkItem = nil
        inFlightCallActionToken = nil
        isSpeakerActive = false
        isMuteActive = false
        guard let call = remoteCall else { return }
        remoteCall = nil
        callConnectedAt = nil
        callOverlayWindow.hide()
        hiddenCallOverlayIdentity = nil
        audibleCallIdentity = nil
        let identifier = remoteNotificationRequestIdentifier(
            deviceID: call.deviceID,
            notificationID: call.notificationID
        )
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    private func callOverlayIdentity(_ notificationID: String, deviceID: String) -> String {
        "\(deviceID)\u{0}\(notificationID)"
    }

    private func saveTrust(_ current: Session) {
        guard let identityKey = current.remoteIdentityKey else { return }
        if trustRegistry.remember(
            deviceID: current.remoteDeviceID,
            name: current.peerName,
            identityKey: identityKey
        ) {
            trustedDeviceIDs.insert(current.remoteDeviceID)
        }
    }

}

private final class Session {
    let connection: NWConnection
    var remoteHostString: String? {
        if case let .hostPort(host, _) = connection.currentPath?.remoteEndpoint {
            switch host {
            case let .ipv4(addr): return "\(addr)"
            case let .ipv6(addr): return "\(addr)"
            case let .name(name, _): return name
            @unknown default: return nil
            }
        }
        return nil
    }
    var peerName: String
    var remoteDeviceID = ""
    var remoteIdentityKey: String?
    var initiatedLocally = false
    var localEphemeralKey = ""
    var remoteEphemeralKey = ""
    var id = ""
    var privateKey: P256.KeyAgreement.PrivateKey?
    var code: String?
    var pairingKey: Data?
    var localConfirmed = false
    var remoteConfirmed = false
    var lastReceivedAt = Date()
    var heartbeatSupported = false
    var onMessage: ((PairingMessage) -> Void)?
    var onFailure: (() -> Void)?
    private var buffer = Data()
    private var seenMessageIDs = Set<String>()
    var quickSequence = QuickRequestSequence()

    init(connection: NWConnection, peerName: String) {
        self.connection = connection
        self.peerName = peerName
    }

    private static let messageEncoder = JSONEncoder()
    private let transportLock = NSLock()
    private var lastTransportError: Error?
    var hasTransportError: Bool { transportLock.withLock { lastTransportError != nil } }

    @discardableResult
    func send(_ message: PairingMessage) -> Bool {
        guard let encoded = try? Self.messageEncoder.encode(message) else { return false }
        connection.send(content: encoded + Data([0x0A]), completion: .contentProcessed { [weak self] error in
            if let error {
                NSLog("TRANSPORT send failed kind=%@ error=%@", message.kind, String(describing: error))
                self?.transportLock.withLock { self?.lastTransportError = error }
            }
        })
        return true
    }

    func sendAndWait(_ message: PairingMessage) -> Bool {
        guard let encoded = try? Self.messageEncoder.encode(message) else { return false }
        let semaphore = DispatchSemaphore(value: 0)
        var succeeded = false
        connection.send(content: encoded + Data([0x0A]), completion: .contentProcessed { [weak self] error in
            succeeded = error == nil
            if let error {
                NSLog("TRANSPORT send failed kind=%@ error=%@", message.kind, String(describing: error))
                self?.transportLock.withLock { self?.lastTransportError = error }
            }
            semaphore.signal()
        })
        return semaphore.wait(timeout: .now() + 15) == .success && succeeded
    }

    func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 131_072) { [weak self] data, _, complete, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let data { self.buffer.append(data) }
                while let newline = self.buffer.firstIndex(of: 0x0A) {
                    let line = self.buffer[..<newline]
                    self.buffer.removeSubrange(...newline)
                    do {
                        let message = try decodeProtocolMessage(Data(line))
                        self.lastReceivedAt = Date()
                        self.onMessage?(message)
                    } catch {
                        NSLog("TRANSPORT invalid message error=%@", String(describing: error))
                        self.close()
                        self.onFailure?()
                        return
                    }
                }
                guard self.buffer.count <= maximumProtocolFrameBytes else {
                    NSLog("TRANSPORT protocol frame exceeded size limit")
                    self.close()
                    self.onFailure?()
                    return
                }
                if complete || error != nil { self.onFailure?() } else { self.receive() }
            }
        }
    }

    func close() { connection.cancel() }

    func acceptMessageID(_ id: String) -> Bool {
        guard seenMessageIDs.insert(id).inserted else { return false }
        if seenMessageIDs.count > 256 { seenMessageIDs.remove(seenMessageIDs.first!) }
        return true
    }
}

struct PairingMessage: Codable {
    let kind: String
    let sessionId: String
    var deviceId: String? = nil
    var deviceName: String? = nil
    var publicKey: String? = nil
    var identityKey: String? = nil
    var proof: String? = nil
    var signature: String? = nil
    var messageId: String? = nil
    var nonce: String? = nil
    var ciphertext: String? = nil
    var transferId: String? = nil
    var sequence: Int64? = nil
    var token: String? = nil
    var platform: String? = nil
}

enum PairingError: Error { case invalidMessage, cancelled }

private final class FileCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isCancelled: Bool { lock.withLock { value } }
    func cancel() { lock.withLock { value = true } }
}

private final class OutgoingFileTransfer {
    private static let chunkSize = 24 * 1024
    private static let acknowledgementWindow: Int64 = 64
    let transferID = UUID().uuidString.lowercased()
    let displayName: String
    let offer: FileOfferPayload
    let isClipboardOffer: Bool
    private let isTemporaryStagedFile: Bool
    private let url: URL
    private let lock = NSLock()
    private var cancelled = false
    private let acknowledgement = NSCondition()
    private var acknowledgedSequence: Int64 = -1
    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() {
        lock.withLock { cancelled = true }
        acknowledgement.lock()
        acknowledgement.broadcast()
        acknowledgement.unlock()
    }

    func acknowledge(sequence: Int64) {
        acknowledgement.lock()
        acknowledgedSequence = max(acknowledgedSequence, sequence)
        acknowledgement.broadcast()
        acknowledgement.unlock()
    }

    private func waitForAcknowledgement(sequence: Int64) throws {
        acknowledgement.lock()
        defer { acknowledgement.unlock() }
        let deadline = Date().addingTimeInterval(10)
        while acknowledgedSequence < sequence && !isCancelled {
            if !acknowledgement.wait(until: deadline) { throw PairingError.invalidMessage }
        }
        if isCancelled { throw PairingError.cancelled }
    }

    init(url: URL, cancellation: FileCancellationToken, clipboard: ClipboardOfferMetadata? = nil) throws {
        self.url = url
        self.isClipboardOffer = (clipboard != nil)
        self.isTemporaryStagedFile = clipboard?.isTemporaryStagedFile ?? false
        displayName = url.lastPathComponent
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        let size = Int64(values.fileSize ?? -1)
        guard size >= 0, size <= 10 * 1024 * 1024 * 1024 else { throw PairingError.invalidMessage }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        while let data = try handle.read(upToCount: 256 * 1024), !data.isEmpty {
            guard !cancellation.isCancelled else { throw PairingError.cancelled }
            digest.update(data: data)
        }
        let mimeType = values.contentType?.preferredMIMEType ?? UniversalClipboardMimeDetector.detectMimeType(for: url)
        offer = FileOfferPayload(
            transferId: transferID,
            name: displayName,
            mimeType: mimeType,
            size: size,
            sha256: Data(digest.finalize()).base64EncodedString(),
            purpose: clipboard != nil ? "clipboard" : nil,
            clipboardBatchId: clipboard?.batchId,
            clipboardIndex: clipboard?.index,
            clipboardCount: clipboard?.count,
            clipboardContentHash: clipboard?.contentHash,
            clipboardCategory: clipboard?.category,
            clipboardOrigin: clipboard?.origin
        )
    }

    func cleanupTemporaryStagingIfNeeded() {
        guard isTemporaryStagedFile else { return }
        let parent = url.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: url)
        if (try? FileManager.default.contentsOfDirectory(atPath: parent.path))?.isEmpty == true {
            try? FileManager.default.removeItem(at: parent)
        }
    }

    func send(
        through session: Session,
        key: Data,
        status: @escaping @MainActor (String) -> Void,
        completion: @escaping @MainActor (Result<PairingMessage, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let didAccess = self.url.startAccessingSecurityScopedResource()
            defer { if didAccess { self.url.stopAccessingSecurityScopedResource() } }
            do {
                let handle = try FileHandle(forReadingFrom: self.url)
                defer { try? handle.close() }
                var sent: Int64 = 0
                var sequence: Int64 = 0
                let progress = MacTransferProgress(totalBytes: self.offer.size)
                while let chunk = try handle.read(upToCount: Self.chunkSize), !chunk.isEmpty {
                    guard !self.isCancelled, !session.hasTransportError else {
                        throw self.isCancelled ? PairingError.cancelled : PairingError.invalidMessage
                    }
                    let sealed = try Self.encrypt(chunk, key: key)
                    guard session.send(PairingMessage(
                        kind: "files.chunk",
                        sessionId: session.id,
                        messageId: UUID().uuidString.lowercased(),
                        nonce: sealed.nonce,
                        ciphertext: sealed.ciphertext,
                        transferId: self.transferID,
                        sequence: sequence
                    )) else { throw PairingError.invalidMessage }
                    if sequence >= Self.acknowledgementWindow - 1 {
                        try self.waitForAcknowledgement(sequence: sequence - (Self.acknowledgementWindow - 1))
                    }
                    sequence += 1
                    sent += Int64(chunk.count)
                    if let detail = progress.status(transferred: sent) {
                        DispatchQueue.main.async { status("Sending \(self.displayName): \(detail)") }
                    }
                }
                if sequence > 0 { try self.waitForAcknowledgement(sequence: sequence - 1) }
                guard !self.isCancelled, !session.hasTransportError else {
                    throw self.isCancelled ? PairingError.cancelled : PairingError.invalidMessage
                }
                let completionData = try JSONEncoder().encode(FileCompletePayload(
                    transferId: self.transferID,
                    sha256: self.offer.sha256
                ))
                let sealed = try Self.encrypt(completionData, key: key)
                let message = PairingMessage(
                    kind: "files.complete",
                    sessionId: session.id,
                    messageId: UUID().uuidString.lowercased(),
                    nonce: sealed.nonce,
                    ciphertext: sealed.ciphertext
                )
                guard !self.isCancelled else { throw PairingError.cancelled }
                DispatchQueue.main.async { status("Verifying \(self.displayName) on Android…") }
                DispatchQueue.main.async { completion(.success(message)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    private static func encrypt(_ plaintext: Data, key: Data) throws -> (nonce: String, ciphertext: String) {
        let sealed = try AES.GCM.seal(plaintext, using: SymmetricKey(data: key))
        return (Data(sealed.nonce).base64EncodedString(), (sealed.ciphertext + sealed.tag).base64EncodedString())
    }
}

private final class MacTransferProgress {
    private let totalBytes: Int64
    private var lastAt = ProcessInfo.processInfo.systemUptime
    private var lastBytes: Int64 = 0
    private var smoothed = 0.0

    init(totalBytes: Int64) { self.totalBytes = totalBytes }

    func status(transferred: Int64, force: Bool = false) -> String? {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastAt
        if !force && elapsed < 0.25 && transferred < totalBytes { return nil }
        if elapsed > 0 {
            let sample = Double(max(0, transferred - lastBytes)) / elapsed
            smoothed = smoothed == 0 ? sample : smoothed * 0.7 + sample * 0.3
        }
        lastAt = now
        lastBytes = transferred
        let percent = totalBytes == 0 ? 100 : min(100, Int(transferred * 100 / totalBytes))
        let remaining = max(0, totalBytes - transferred)
        let eta: String
        if smoothed >= 1 && remaining > 0 {
            let seconds = Int64(Double(remaining) / smoothed)
            eta = seconds < 60 ? "\(max(1, seconds)) sec" : "\(seconds / 60) min \(seconds % 60) sec"
        } else { eta = "calculating…" }
        return "\(percent)% · \(ByteCountFormatter.string(fromByteCount: transferred, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)) · \(ByteCountFormatter.string(fromByteCount: Int64(smoothed), countStyle: .file))/s · \(eta) left"
    }
}

private final class IncomingFileTransfer {
    let offer: FileOfferPayload
    var isClipboardOffer: Bool { offer.purpose == "clipboard" }
    let displayName: String
    let expectedSize: Int64
    private let expectedHash: String
    private let partialURL: URL
    private let finalURL: URL
    private let handle: FileHandle
    private let directoryAccess: ReceiveDirectoryAccess
    private var hasher = SHA256()
    private(set) var receivedSize: Int64 = 0
    private var nextSequence: Int64 = 0
    private var lastProgressAt = ProcessInfo.processInfo.systemUptime
    private var lastProgressBytes: Int64 = 0
    private var smoothedBytesPerSecond = 0.0

    init(offer: FileOfferPayload, directoryAccess: ReceiveDirectoryAccess) throws {
        self.offer = offer
        expectedSize = offer.size
        expectedHash = offer.sha256
        self.directoryAccess = directoryAccess
        let sanitized = Self.sanitize(offer.name)
        displayName = sanitized
        let directory = directoryAccess.url
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        finalURL = Self.uniqueURL(directory.appendingPathComponent(sanitized))
        partialURL = finalURL.appendingPathExtension("bridgey-part")
        FileManager.default.createFile(atPath: partialURL.path, contents: nil)
        handle = try FileHandle(forWritingTo: partialURL)
    }

    func append(_ data: Data, sequence: Int64) throws {
        guard sequence == nextSequence,
              data.count <= 64 * 1024,
              receivedSize + Int64(data.count) <= expectedSize else { throw PairingError.invalidMessage }
        try handle.write(contentsOf: data)
        hasher.update(data: data)
        receivedSize += Int64(data.count)
        nextSequence += 1
    }

    func finish(expectedHash completionHash: String) throws -> URL {
        try handle.close()
        let actual = Data(hasher.finalize()).base64EncodedString()
        guard receivedSize == expectedSize,
              completionHash == expectedHash,
              actual == expectedHash else {
            try? FileManager.default.removeItem(at: partialURL)
            throw PairingError.invalidMessage
        }
        try FileManager.default.moveItem(at: partialURL, to: finalURL)
        return finalURL
    }

    func progressStatus(force: Bool = false) -> String? {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastProgressAt
        if !force && elapsed < 0.25 && receivedSize < expectedSize { return nil }
        if elapsed > 0 {
            let sample = Double(max(0, receivedSize - lastProgressBytes)) / elapsed
            smoothedBytesPerSecond = smoothedBytesPerSecond == 0 ? sample : smoothedBytesPerSecond * 0.7 + sample * 0.3
        }
        lastProgressAt = now
        lastProgressBytes = receivedSize
        let percent = expectedSize == 0 ? 100 : min(100, Int(receivedSize * 100 / expectedSize))
        let remaining = max(0, expectedSize - receivedSize)
        let eta = smoothedBytesPerSecond >= 1 && remaining > 0
            ? Self.formatDuration(Int64(Double(remaining) / smoothedBytesPerSecond))
            : "calculating…"
        return "\(percent)% · \(Self.formatBytes(receivedSize)) / \(Self.formatBytes(expectedSize)) · \(Self.formatBytes(Int64(smoothedBytesPerSecond)))/s · \(eta) left"
    }

    var currentSpeedMBs: Double? {
        smoothedBytesPerSecond > 0 ? smoothedBytesPerSecond / (1024.0 * 1024.0) : nil
    }

    var currentETA: TimeInterval? {
        let remaining = max(0, expectedSize - receivedSize)
        return smoothedBytesPerSecond >= 1 && remaining > 0 ? Double(remaining) / smoothedBytesPerSecond : nil
    }

    func cancel() {
        try? handle.close()
        try? FileManager.default.removeItem(at: partialURL)
    }

    private static func sanitize(_ name: String) -> String {
        let leaf = (name as NSString).lastPathComponent
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        return String(leaf.prefix(255)).isEmpty ? "file" : String(leaf.prefix(255))
    }

    private static func uniqueURL(_ requested: URL) -> URL {
        uniqueDestinationURL(requested)
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private static func formatDuration(_ seconds: Int64) -> String {
        if seconds < 1 { return "<1 sec" }
        if seconds < 60 { return "\(seconds) sec" }
        if seconds < 3_600 { return "\(seconds / 60) min \(seconds % 60) sec" }
        return "\(seconds / 3_600) h \((seconds % 3_600) / 60) min"
    }
}

private final class MacIdentity {
    private let service = "dev.synq.identity"
    private let account = "p256-signing-v1"
    private let key: P256.Signing.PrivateKey

    init() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data,
           let stored = try? P256.Signing.PrivateKey(rawRepresentation: data) {
            key = stored
        } else {
            let generated = P256.Signing.PrivateKey()
            key = generated
            let add: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrLabel as String: "SYNQ Device Identity",
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                kSecValueData as String: generated.rawRepresentation,
            ]
            SecItemDelete(query as CFDictionary)
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    var publicKey: String { key.publicKey.x963Representation.base64EncodedString() }

    func sign(_ data: Data) -> String {
        (try? key.signature(for: data).derRepresentation.base64EncodedString()) ?? ""
    }
}
