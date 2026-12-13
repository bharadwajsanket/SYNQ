import AppKit
import Foundation
import ServiceManagement

enum SYNQFeature: String, CaseIterable, Identifiable {
    case clipboard
    case files
    case notifications
    case battery
    case findDevice = "find_device"
    case ping
    case links
    case media
    case calls

    var id: String { rawValue }
    var title: String {
        switch self {
        case .clipboard: "Universal Clipboard"
        case .files: "File transfer"
        case .notifications: "Android notifications"
        case .battery: "Battery status"
        case .findDevice: "Find Device"
        case .ping: "Ping"
        case .links: "Web links"
        case .media: "Media controls"
        case .calls: "Calls from Mac"
        }
    }
}

func featureEnabledByLegacyPeer(_ feature: SYNQFeature) -> Bool {
    ![.calls, .ping, .links, .media].contains(feature)
}

func effectiveFeatureEnabled(globalEnabled: Bool, deviceEnabled: Bool?) -> Bool {
    globalEnabled && deviceEnabled != false
}

func effectiveFeatureAvailable(localEnabled: Bool, remoteEnabled: Bool) -> Bool {
    localEnabled && remoteEnabled
}

final class ReceiveDirectoryAccess {
    let url: URL
    private let scoped: Bool

    init(url: URL, scoped: Bool) {
        self.url = url
        self.scoped = scoped
    }

    deinit {
        if scoped { url.stopAccessingSecurityScopedResource() }
    }
}

@MainActor
final class SYNQSettings: ObservableObject {
    @Published private(set) var deviceName: String
    @Published private(set) var globalFeatures: [SYNQFeature: Bool]
    @Published private(set) var deviceFeatures: [String: [SYNQFeature: Bool]]
    @Published private(set) var receiveFolderPath: String
    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginItemMessage: String?
    @Published private(set) var hasCompletedOnboarding: Bool
    @Published private(set) var notificationHistoryEnabled: Bool
    @Published private(set) var clipboardAutoSync: Bool
    @Published private(set) var clipboardAndroidToMacEnabled: Bool
    @Published private(set) var clipboardTextEnabled: Bool
    @Published private(set) var clipboardImagesEnabled: Bool
    @Published private(set) var clipboardVideosEnabled: Bool
    @Published private(set) var clipboardDocumentsEnabled: Bool
    @Published private(set) var clipboardFilesEnabled: Bool
    @Published private(set) var clipboardSensitiveProtectionEnabled: Bool
    @Published private(set) var clipboardNotificationsEnabled: Bool
    @Published private(set) var clipboardMaxTempStorageMB: Int
    @Published private(set) var clipboardLargeFileThresholdMB: Int
    @Published private(set) var quietModeEnabled: Bool
    @Published private(set) var quietModeUpdatedAt: Int64
    @Published private(set) var batteryAlertWarningThreshold: Int
    @Published private(set) var batteryAlertCriticalThreshold: Int

    private let defaults = UserDefaults.standard

    init() {
        let storedDefaults = UserDefaults.standard
        let systemName = Host.current().localizedName ?? "Mac"
        deviceName = storedDefaults.string(forKey: "settings.deviceName") ?? systemName
        hasCompletedOnboarding = storedDefaults.bool(forKey: "settings.onboarding.completed")
        notificationHistoryEnabled = storedDefaults.bool(forKey: "settings.notificationHistory.enabled")
        clipboardAutoSync = storedDefaults.object(forKey: "settings.clipboard.autoSync") as? Bool ?? true
        clipboardAndroidToMacEnabled = storedDefaults.object(forKey: "settings.clipboard.androidToMac") as? Bool ?? true
        clipboardTextEnabled = storedDefaults.object(forKey: "settings.clipboard.textEnabled") as? Bool ?? true
        clipboardImagesEnabled = storedDefaults.object(forKey: "settings.clipboard.imagesEnabled") as? Bool ?? true
        clipboardVideosEnabled = storedDefaults.object(forKey: "settings.clipboard.videosEnabled") as? Bool ?? true
        clipboardDocumentsEnabled = storedDefaults.object(forKey: "settings.clipboard.documentsEnabled") as? Bool ?? true
        clipboardFilesEnabled = storedDefaults.object(forKey: "settings.clipboard.filesEnabled") as? Bool ?? true
        clipboardSensitiveProtectionEnabled = storedDefaults.object(forKey: "settings.clipboard.sensitiveProtection") as? Bool ?? true
        clipboardNotificationsEnabled = storedDefaults.object(forKey: "settings.clipboard.notifications") as? Bool ?? true
        clipboardMaxTempStorageMB = max(64, min((storedDefaults.object(forKey: "settings.clipboard.maxTempStorageMB") as? NSNumber)?.intValue ?? 512, 2048))
        clipboardLargeFileThresholdMB = max(10, min((storedDefaults.object(forKey: "settings.clipboard.largeFileThresholdMB") as? NSNumber)?.intValue ?? 50, 500))
        quietModeEnabled = storedDefaults.bool(forKey: "settings.quietMode.enabled")
        quietModeUpdatedAt = Int64(truncating: storedDefaults.object(forKey: "settings.quietMode.updatedAt") as? NSNumber ?? 0)
        batteryAlertWarningThreshold = (storedDefaults.object(forKey: "settings.batteryAlert.warningThreshold") as? NSNumber)?.intValue ?? 20
        batteryAlertCriticalThreshold = (storedDefaults.object(forKey: "settings.batteryAlert.criticalThreshold") as? NSNumber)?.intValue ?? 10
        globalFeatures = Dictionary(uniqueKeysWithValues: SYNQFeature.allCases.map {
            ($0, storedDefaults.object(forKey: "settings.global.\($0.rawValue)") as? Bool ?? true)
        })
        var perDevice: [String: [SYNQFeature: Bool]] = [:]
        for (key, value) in storedDefaults.dictionaryRepresentation() where key.hasPrefix("settings.device.") {
            guard let enabled = value as? Bool else { continue }
            for feature in SYNQFeature.allCases where key.hasSuffix(".\(feature.rawValue)") {
                let id = key
                    .replacingOccurrences(of: "settings.device.", with: "")
                    .replacingOccurrences(of: ".\(feature.rawValue)", with: "")
                if !id.isEmpty { perDevice[id, default: [:]][feature] = enabled }
            }
        }
        deviceFeatures = perDevice
        receiveFolderPath = storedDefaults.string(forKey: "settings.receiveFolderPath")
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
                .appendingPathComponent("SYNQ", isDirectory: true).path
        refreshLoginItemStatus()
    }

    func setDeviceName(_ value: String) {
        let name = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        guard !name.isEmpty else { return }
        defaults.set(name, forKey: "settings.deviceName")
        deviceName = name
    }

    func completeOnboarding() {
        defaults.set(true, forKey: "settings.onboarding.completed")
        hasCompletedOnboarding = true
    }

    func setGlobal(_ feature: SYNQFeature, enabled: Bool) {
        defaults.set(enabled, forKey: "settings.global.\(feature.rawValue)")
        globalFeatures[feature] = enabled
    }

    func setNotificationHistoryEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.notificationHistory.enabled")
        notificationHistoryEnabled = enabled
    }

    func setClipboardAutoSync(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.autoSync")
        clipboardAutoSync = enabled
    }

    func setClipboardAndroidToMacEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.androidToMac")
        clipboardAndroidToMacEnabled = enabled
    }

    func setClipboardTextEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.textEnabled")
        clipboardTextEnabled = enabled
    }

    func setClipboardImagesEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.imagesEnabled")
        clipboardImagesEnabled = enabled
    }

    func setClipboardVideosEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.videosEnabled")
        clipboardVideosEnabled = enabled
    }

    func setClipboardDocumentsEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.documentsEnabled")
        clipboardDocumentsEnabled = enabled
    }

    func setClipboardFilesEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.filesEnabled")
        clipboardFilesEnabled = enabled
    }

    func setClipboardSensitiveProtectionEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.sensitiveProtection")
        clipboardSensitiveProtectionEnabled = enabled
    }

    func setClipboardNotificationsEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: "settings.clipboard.notifications")
        clipboardNotificationsEnabled = enabled
    }

    func setClipboardMaxTempStorageMB(_ value: Int) {
        let clamped = max(64, min(value, 2048))
        defaults.set(clamped, forKey: "settings.clipboard.maxTempStorageMB")
        clipboardMaxTempStorageMB = clamped
    }

    func setClipboardLargeFileThresholdMB(_ value: Int) {
        let clamped = max(10, min(value, 500))
        defaults.set(clamped, forKey: "settings.clipboard.largeFileThresholdMB")
        clipboardLargeFileThresholdMB = clamped
    }

    func setQuietModeEnabled(_ enabled: Bool, updatedAt: Int64? = nil) {
        let timestamp = updatedAt ?? Int64(Date().timeIntervalSince1970 * 1000)
        defaults.set(enabled, forKey: "settings.quietMode.enabled")
        defaults.set(timestamp, forKey: "settings.quietMode.updatedAt")
        quietModeEnabled = enabled
        quietModeUpdatedAt = timestamp
    }

    func setBatteryAlertWarningThreshold(_ value: Int) {
        let clamped = max(5, min(value, 50))
        defaults.set(clamped, forKey: "settings.batteryAlert.warningThreshold")
        batteryAlertWarningThreshold = clamped
    }

    func setBatteryAlertCriticalThreshold(_ value: Int) {
        let clamped = max(1, min(value, 25))
        defaults.set(clamped, forKey: "settings.batteryAlert.criticalThreshold")
        batteryAlertCriticalThreshold = clamped
    }

    func setForDevice(_ deviceID: String, feature: SYNQFeature, enabled: Bool) {
        defaults.set(enabled, forKey: "settings.device.\(deviceID).\(feature.rawValue)")
        deviceFeatures[deviceID, default: [:]][feature] = enabled
    }

    func isEnabled(_ feature: SYNQFeature, for deviceID: String?) -> Bool {
        effectiveFeatureEnabled(
            globalEnabled: globalFeatures[feature] != false,
            deviceEnabled: deviceID.flatMap { deviceFeatures[$0]?[feature] }
        )
    }

    func removeDevice(_ deviceID: String) {
        for feature in SYNQFeature.allCases {
            defaults.removeObject(forKey: "settings.device.\(deviceID).\(feature.rawValue)")
        }
        deviceFeatures.removeValue(forKey: deviceID)
    }

    func chooseReceiveFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose where SYNQ saves received files"
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: receiveFolderPath, isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.path, forKey: "settings.receiveFolderPath")
        if let bookmark = try? url.bookmarkData(options: .withSecurityScope) {
            defaults.set(bookmark, forKey: "settings.receiveFolderBookmark")
        }
        receiveFolderPath = url.path
    }

    func receiveDirectoryAccess() -> ReceiveDirectoryAccess {
        if let data = defaults.data(forKey: "settings.receiveFolderBookmark") {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                let scoped = url.startAccessingSecurityScopedResource()
                if stale, let refreshed = try? url.bookmarkData(options: .withSecurityScope) {
                    defaults.set(refreshed, forKey: "settings.receiveFolderBookmark")
                }
                return ReceiveDirectoryAccess(url: url, scoped: scoped)
            }
        }
        return ReceiveDirectoryAccess(url: URL(fileURLWithPath: receiveFolderPath, isDirectory: true), scoped: false)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginItemMessage = nil
        } catch {
            loginItemMessage = error.localizedDescription
        }
        refreshLoginItemStatus()
    }

    func refreshLoginItemStatus() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
