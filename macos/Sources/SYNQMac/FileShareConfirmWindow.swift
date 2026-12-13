import AppKit
import SwiftUI
import QuickLookThumbnailing
import PDFKit

// MARK: - File Types & Shared Item Inspection

enum FileTypeCategory: String {
    case image
    case video
    case pdf
    case audio
    case apk
    case archive
    case document
    case other
}

func categoryForURL(_ url: URL) -> FileTypeCategory {
    switch url.pathExtension.lowercased() {
    case "jpg", "jpeg", "png", "webp", "gif", "heic", "heif", "tiff", "bmp", "svg":
        return .image
    case "mp4", "mov", "m4v", "mkv", "webm", "avi":
        return .video
    case "pdf":
        return .pdf
    case "mp3", "m4a", "aac", "wav", "flac", "ogg":
        return .audio
    case "apk":
        return .apk
    case "zip", "tar", "gz", "tgz", "bz2", "7z", "rar":
        return .archive
    case "txt", "md", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "rtf", "csv", "json":
        return .document
    default:
        return .other
    }
}

struct SharedFileItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64
    let formattedSize: String
    let icon: NSImage
    let category: FileTypeCategory

    static func == (lhs: SharedFileItem, rhs: SharedFileItem) -> Bool {
        lhs.id == rhs.id
    }

    var categoryLabel: String {
        switch category {
        case .image: return "Image"
        case .video: return "Video"
        case .pdf: return "PDF"
        case .audio: return "Audio"
        case .apk: return "Android App"
        case .archive: return "Archive"
        case .document: return "Document"
        case .other: return isDirectory ? "Folder" : "File"
        }
    }

    var categoryColor: Color {
        switch category {
        case .image: return .teal
        case .video: return .indigo
        case .pdf: return .red
        case .audio: return .purple
        case .apk: return .green
        case .archive: return .orange
        case .document: return .blue
        case .other: return .secondary
        }
    }
}

func generateThumbnail(for url: URL, category: FileTypeCategory, size: CGSize = CGSize(width: 48, height: 48), completion: @escaping (NSImage?) -> Void) {
    if category == .pdf {
        DispatchQueue.global(qos: .userInitiated).async {
            if let doc = PDFDocument(url: url), let page = doc.page(at: 0) {
                let img = page.thumbnail(of: size, for: .mediaBox)
                DispatchQueue.main.async { completion(img) }
                return
            }
            DispatchQueue.main.async { completion(nil) }
        }
        return
    }

    let scale = NSScreen.main?.backingScaleFactor ?? 2.0
    let request = QLThumbnailGenerator.Request(
        fileAt: url,
        size: size,
        scale: scale,
        representationTypes: .thumbnail
    )
    QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { thumbnail, error in
        DispatchQueue.main.async {
            if let nsImage = thumbnail?.nsImage {
                completion(nsImage)
            } else {
                completion(nil)
            }
        }
    }
}

func inspectSharedFiles(_ urls: [URL]) -> [SharedFileItem] {
    urls.map { url in
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        let isDirectory = exists && isDir.boolValue
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 28, height: 28)
        let formattedSize = isDirectory
            ? "Folder — skipped"
            : ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        let category = isDirectory ? .other : categoryForURL(url)

        return SharedFileItem(
            url: url,
            name: name,
            isDirectory: isDirectory,
            size: size,
            formattedSize: formattedSize,
            icon: icon,
            category: category
        )
    }
}

// MARK: - Native Borderless Floating Popover Panel

final class OutgoingSharePopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        // Handle ESC key at window level
        if let controller = windowController as? FileShareConfirmWindowController {
            controller.handleEscapeKey()
        } else {
            orderOut(nil)
        }
    }
}

// MARK: - Outgoing Popover Window Controller

@MainActor
final class FileShareConfirmWindowController: NSWindowController {
    private weak var pairing: PairingCoordinator?
    private var onOpenSettings: (() -> Void)?
    private var viewModel: OutgoingPopoverViewModel?

    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?

    init(pairing: PairingCoordinator, onOpenSettings: (() -> Void)? = nil) {
        self.pairing = pairing
        self.onOpenSettings = onOpenSettings

        let panel = OutgoingSharePopoverPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 260),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false

        super.init(window: panel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let local = localEventMonitor { NSEvent.removeMonitor(local) }
        if let global = globalEventMonitor { NSEvent.removeMonitor(global) }
    }

    func present(with urls: [URL], onOpenSettings: (() -> Void)? = nil) {
        guard let pairing else { return }
        if let onOpenSettings {
            self.onOpenSettings = onOpenSettings
        }

        let items = inspectSharedFiles(urls)
        let vm = OutgoingPopoverViewModel(
            items: items,
            pairing: pairing,
            onDismiss: { [weak self] in
                self?.dismissPopover()
            },
            onResizeWindow: { [weak self] targetHeight in
                self?.adjustWindowHeight(targetHeight)
            }
        )
        self.viewModel = vm

        let rootView = FileSharePopoverRootView(viewModel: vm)
        let hosting = NSHostingController(rootView: rootView)
        window?.contentViewController = hosting

        positionPopoverNearMouse(itemCount: items.count)
        installEventMonitors()

        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func handleEscapeKey() {
        guard let vm = viewModel else {
            dismissPopover()
            return
        }
        switch vm.phase {
        case .confirming:
            // Dismisses without initiating any transfer
            dismissPopover()
        case .transferring:
            // Dismisses popover window only; transfer continues safely in background
            dismissPopoverWindowOnly()
        case .completed, .failed:
            dismissPopover()
        }
    }

    func handleOutsideClick() {
        guard let vm = viewModel else {
            dismissPopover()
            return
        }
        switch vm.phase {
        case .confirming:
            // Cancel share intent without sending
            dismissPopover()
        case .transferring:
            // Dismisses the popover window only; transfer continues safely in background
            dismissPopoverWindowOnly()
        case .completed, .failed:
            dismissPopover()
        }
    }

    private func dismissPopoverWindowOnly() {
        removeEventMonitors()
        window?.orderOut(nil)
    }

    private func dismissPopover() {
        removeEventMonitors()
        viewModel?.cancelAutoDismiss()
        window?.orderOut(nil)
        viewModel = nil
    }

    private func installEventMonitors() {
        removeEventMonitors()

        // Local monitor handles Esc key and local clicks
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let window = self.window, window.isVisible else { return event }

            if event.type == .keyDown && event.keyCode == 53 { // ESC
                self.handleEscapeKey()
                return nil
            }

            if (event.type == .leftMouseDown || event.type == .rightMouseDown),
               let eventWindow = event.window, eventWindow != window {
                let screenLocation = NSEvent.mouseLocation
                if !window.frame.contains(screenLocation) {
                    self.handleOutsideClick()
                }
            }
            return event
        }

        // Global monitor handles clicks in other apps
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, let window = self.window, window.isVisible else { return }
            let screenLocation = NSEvent.mouseLocation
            if !window.frame.contains(screenLocation) {
                self.handleOutsideClick()
            }
        }
    }

    private func removeEventMonitors() {
        if let local = localEventMonitor {
            NSEvent.removeMonitor(local)
            localEventMonitor = nil
        }
        if let global = globalEventMonitor {
            NSEvent.removeMonitor(global)
            globalEventMonitor = nil
        }
    }

    private func positionPopoverNearMouse(itemCount: Int) {
        guard let window else { return }

        let width: CGFloat = 320
        let initialHeight: CGFloat = calculateIdealHeight(itemCount: itemCount, phase: .confirming)

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame

        var originX = mouseLoc.x - (width / 2.0)
        var originY = mouseLoc.y - initialHeight - 14.0

        // If mouse is near bottom, position above mouse
        if originY < visible.minY + 20 {
            originY = mouseLoc.y + 16.0
        }

        // Clamp safely within visible bounds so it never clips near edges
        originX = max(visible.minX + 16.0, min(originX, visible.maxX - width - 16.0))
        originY = max(visible.minY + 16.0, min(originY, visible.maxY - initialHeight - 16.0))

        window.setFrame(NSRect(x: originX, y: originY, width: width, height: initialHeight), display: true)
    }

    private func adjustWindowHeight(_ targetHeight: CGFloat) {
        guard let window else { return }
        let currentFrame = window.frame
        let heightDiff = targetHeight - currentFrame.height
        let newOriginY = currentFrame.origin.y - heightDiff

        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let clampedY = max(visible.minY + 16.0, min(newOriginY, visible.maxY - targetHeight - 16.0))

        let newFrame = NSRect(x: currentFrame.origin.x, y: clampedY, width: currentFrame.width, height: targetHeight)
        window.setFrame(newFrame, display: true, animate: true)
    }

    private func calculateIdealHeight(itemCount: Int, phase: OutgoingSharePhase) -> CGFloat {
        switch phase {
        case .confirming:
            if itemCount <= 1 {
                return 235
            } else if itemCount == 2 {
                return 280
            } else if itemCount == 3 {
                return 320
            } else {
                return 345
            }
        case .transferring:
            return 260
        case .completed:
            return 220
        case .failed:
            return 230
        }
    }
}

// MARK: - Popover View Model & State

enum OutgoingSharePhase: Equatable {
    case confirming
    case transferring
    case completed
    case failed(String)
}

@MainActor
final class OutgoingPopoverViewModel: ObservableObject {
    @Published var phase: OutgoingSharePhase = .confirming
    @Published var items: [SharedFileItem]
    @Published var selectedDeviceID: String? = nil
    @Published var activeTransfer: FileTransferRow? = nil
    @Published var isSubmitting: Bool = false
    @Published var autoDismissSeconds: Int? = nil

    private weak var pairing: PairingCoordinator?
    private let onDismiss: () -> Void
    private let onResizeWindow: (CGFloat) -> Void

    private var pollTimer: Timer?
    private var autoDismissTask: Task<Void, Never>?
    private var transferStartTime: Date?
    private var observedTransferIDs: Set<String> = []

    init(
        items: [SharedFileItem],
        pairing: PairingCoordinator,
        onDismiss: @escaping () -> Void,
        onResizeWindow: @escaping (CGFloat) -> Void
    ) {
        self.items = items
        self.pairing = pairing
        self.onDismiss = onDismiss
        self.onResizeWindow = onResizeWindow

        // Pre-select current connected device
        if case let .connected(id, _) = pairing.state {
            self.selectedDeviceID = id
        } else if let firstTrusted = pairing.trustedDevices.first {
            self.selectedDeviceID = firstTrusted.id
        }
    }

    deinit {
        pollTimer?.invalidate()
        autoDismissTask?.cancel()
    }

    var validItems: [SharedFileItem] {
        items.filter { !$0.isDirectory }
    }

    var validURLs: [URL] {
        validItems.map(\.url)
    }

    var totalBytes: Int64 {
        validItems.reduce(0) { $0 + $1.size }
    }

    var totalFormattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    var connectedDevice: (id: String, name: String)? {
        guard let pairing else { return nil }
        if case let .connected(id, name) = pairing.state {
            return (id: id, name: name)
        }
        return nil
    }

    var isConnected: Bool {
        connectedDevice != nil
    }

    var targetDeviceName: String {
        if let selected = selectedDeviceID,
           let trusted = pairing?.trustedDevices.first(where: { $0.id == selected }) {
            return trusted.name
        }
        return connectedDevice?.name ?? "Android"
    }

    var canSend: Bool {
        guard let pairing else { return false }
        guard !validURLs.isEmpty, !isSubmitting else { return false }
        guard let connected = connectedDevice else { return false }
        if let selected = selectedDeviceID {
            return selected == connected.id && pairing.isFeatureAvailable(.files)
        }
        return pairing.isFeatureAvailable(.files)
    }

    func removeItem(_ item: SharedFileItem) {
        items.removeAll(where: { $0.id == item.id })
        if items.isEmpty || validItems.isEmpty {
            onDismiss()
        }
    }

    func selectDevice(id: String) {
        self.selectedDeviceID = id
    }

    func reconnect() {
        pairing?.reconnectNow()
    }

    func startTransfer() {
        guard canSend, let pairing else { return }
        isSubmitting = true
        transferStartTime = Date()

        // Transition in-place
        phase = .transferring
        onResizeWindow(260)

        // Send via PairingCoordinator with suppressed window popup so popover owns UI
        pairing.sendFiles(validURLs, showTransferWindow: false)

        startProgressPolling()
    }

    func cancelActiveTransfer() {
        pollTimer?.invalidate()
        pollTimer = nil

        if let active = activeTransfer {
            pairing?.cancelFileTransfer(id: active.id)
        } else {
            pairing?.cancelFileTransfer()
        }
        phase = .failed("Transfer cancelled")
        onResizeWindow(230)
    }

    func retryActiveTransfer() {
        guard let active = activeTransfer else {
            // Re-attempt initial send
            isSubmitting = false
            startTransfer()
            return
        }
        isSubmitting = true
        phase = .transferring
        onResizeWindow(260)
        pairing?.retryFileTransfer(id: active.id)
        startProgressPolling()
    }

    func dismiss() {
        cancelAutoDismiss()
        onDismiss()
    }

    func cancelAutoDismiss() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        autoDismissSeconds = nil
    }

    private func startProgressPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollTransferState()
            }
        }
    }

    private func pollTransferState() {
        guard let pairing, phase == .transferring else { return }

        let transfers = pairing.fileTransfers.values.sorted { $0.startedAt > $1.startedAt }

        // Find the active outgoing transfer matching our session
        if let matching = transfers.first(where: { $0.active }) {
            self.activeTransfer = matching
            observedTransferIDs.insert(matching.id)
            return
        }

        // If no active transfer, check the latest completed/failed transfer
        if let latestID = observedTransferIDs.first, let finished = pairing.fileTransfers[latestID] {
            pollTimer?.invalidate()
            pollTimer = nil

            if isSuccessStatus(finished.status) {
                phase = .completed
                onResizeWindow(220)
                startAutoDismissCountdown()
            } else {
                phase = .failed(finished.status.isEmpty ? "Transfer could not be completed" : finished.status)
                onResizeWindow(230)
            }
            return
        }

        // Fallback: Check pairing.fileTransferStatus
        if let status = pairing.fileTransferStatus {
            if isSuccessStatus(status) {
                pollTimer?.invalidate()
                pollTimer = nil
                phase = .completed
                onResizeWindow(220)
                startAutoDismissCountdown()
            } else if status.localizedCaseInsensitiveContains("fail") ||
                      status.localizedCaseInsensitiveContains("cancel") ||
                      status.localizedCaseInsensitiveContains("could not") {
                pollTimer?.invalidate()
                pollTimer = nil
                phase = .failed(status)
                onResizeWindow(230)
            }
        }
    }

    private func isSuccessStatus(_ status: String) -> Bool {
        !status.localizedCaseInsensitiveContains("fail") &&
        !status.localizedCaseInsensitiveContains("cancel") &&
        !status.localizedCaseInsensitiveContains("error") &&
        (status.hasPrefix("Saved ") || status.contains("saved on Android") || status.localizedCaseInsensitiveContains("complete"))
    }

    private func startAutoDismissCountdown() {
        cancelAutoDismiss()
        autoDismissSeconds = 2

        autoDismissTask = Task { [weak self] in
            guard let self else { return }
            var remaining = 2
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
                self.autoDismissSeconds = remaining
            }
            guard !Task.isCancelled else { return }
            self.onDismiss()
        }
    }
}

// MARK: - Root Popover View & Visual Styling

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = .hudWindow
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct FileSharePopoverRootView: View {
    @ObservedObject var viewModel: OutgoingPopoverViewModel

    var body: some View {
        ZStack {
            VisualEffectBackground()
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(spacing: 0) {
                switch viewModel.phase {
                case .confirming:
                    confirmingContent
                case .transferring:
                    transferringContent
                case .completed:
                    completedContent
                case .failed(let reason):
                    failedContent(reason: reason)
                }
            }
            .padding(14)
        }
        .frame(width: 320)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.28), radius: 12, x: 0, y: 5)
    }

    // MARK: - Confirming View

    private var confirmingContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text("Send to Android")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                Button {
                    viewModel.dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary.opacity(0.75))
                }
                .buttonStyle(.plain)
                .help("Cancel (Esc)")
            }

            // File Preview Section
            if viewModel.validItems.count == 1, let item = viewModel.validItems.first {
                singleFileRow(item: item)
            } else {
                multiFileList
            }

            // Destination Device Area
            destinationDeviceRow

            // Primary Send Action Button
            Button {
                viewModel.startTransfer()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Send to \(viewModel.targetDeviceName)")
                        .font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 32)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .disabled(!viewModel.canSend)
            .keyboardShortcut(.defaultAction)
        }
    }

    private func singleFileRow(item: SharedFileItem) -> some View {
        HStack(spacing: 10) {
            ThumbnailView(item: item, size: CGSize(width: 44, height: 44))
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.name)

                HStack(spacing: 6) {
                    Text(item.categoryLabel)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(item.categoryColor)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(item.categoryColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                    Text(item.formattedSize)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                viewModel.removeItem(item)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary.opacity(0.8))
                    .padding(5)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Remove file")
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private var multiFileList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(viewModel.validItems.count) files")
                    .font(.system(size: 11, weight: .medium))
                Spacer()
                Text(viewModel.totalFormattedSize)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)

            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(viewModel.validItems) { item in
                        HStack(spacing: 8) {
                            ThumbnailView(item: item, size: CGSize(width: 26, height: 26))
                                .frame(width: 26, height: 26)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                            Text(item.name)
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(item.name)

                            Spacer()

                            Text(item.formattedSize)
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.secondary)

                            Button {
                                viewModel.removeItem(item)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.secondary)
                                    .padding(3.5)
                                    .background(Color.primary.opacity(0.06), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Remove")
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
                .padding(2)
            }
            .frame(maxHeight: 140)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private var destinationDeviceRow: some View {
        HStack(spacing: 9) {
            // Pulsing/steady connection dot
            ZStack {
                Circle()
                    .fill(viewModel.isConnected ? Color.green : Color.secondary.opacity(0.5))
                    .frame(width: 8, height: 8)
                if viewModel.isConnected {
                    Circle()
                        .stroke(Color.green.opacity(0.4), lineWidth: 2)
                        .frame(width: 12, height: 12)
                }
            }
            .frame(width: 14, height: 14)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(viewModel.targetDeviceName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)

                Text(viewModel.isConnected ? "Connected (Local Wi-Fi)" : "Not Connected")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if viewModel.isConnected {
                // If connected and eligible to send, show subtle active badge
                if viewModel.canSend {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.green)
                }
            } else {
                Button("Reconnect") {
                    viewModel.reconnect()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color.accentColor.opacity(0.12), in: Capsule())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    // MARK: - Transferring View

    private var transferringContent: some View {
        let active = viewModel.activeTransfer
        let percent = active?.progressPercent ?? 0.0
        let hasPercent = active?.progressPercent != nil

        return VStack(spacing: 12) {
            // Header bar
            HStack {
                Text("Sending to \(viewModel.targetDeviceName)…")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    viewModel.cancelActiveTransfer()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            // Hero preview card
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
                    .frame(width: 130, height: 96)

                VStack(spacing: 5) {
                    if let first = viewModel.validItems.first {
                        ThumbnailView(item: first, size: CGSize(width: 42, height: 42))
                            .frame(width: 42, height: 42)
                    } else {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(Color.accentColor)
                    }

                    Text(active?.name ?? (viewModel.validItems.first?.name ?? "File"))
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 6)
                }
                .frame(width: 130, height: 96)

                // Overlapping circular badge
                ZStack {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 28, height: 28)
                        .shadow(color: .black.opacity(0.25), radius: 2, x: 0, y: 1)
                    if hasPercent {
                        Text("\(Int(percent))%")
                            .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                    } else {
                        ProgressView()
                            .controlSize(.mini)
                            .colorInvert()
                    }
                }
                .offset(y: 13)
            }
            .frame(height: 104)

            // Progress bar
            VStack(spacing: 4) {
                if hasPercent {
                    ProgressView(value: percent, total: 100)
                        .progressViewStyle(.linear)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }

                HStack {
                    Text(active?.status ?? "Sending…")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if let speed = active?.transferSpeed, speed > 0 {
                        Text(String(format: "%.1f MB/s", speed))
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.top, 4)

            Text("Click outside to dismiss. Transfer continues in background.")
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary.opacity(0.75))
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Completed View

    private var completedContent: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 4)

            ZStack {
                Circle()
                    .fill(Color(nsColor: .systemGreen))
                    .frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(0.2), radius: 4, x: 0, y: 2)
                Image(systemName: "checkmark")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 3) {
                Text("Sent to \(viewModel.targetDeviceName)")
                    .font(.system(size: 13, weight: .semibold))

                let count = viewModel.validItems.count
                Text(count == 1
                     ? (viewModel.validItems.first?.name ?? "File sent")
                     : "\(count) files transferred successfully")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 4)

            HStack {
                if let sec = viewModel.autoDismissSeconds, sec > 0 {
                    Text("Closing in \(sec)s")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") {
                    viewModel.dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: - Failed View

    private func failedContent(reason: String) -> some View {
        VStack(spacing: 12) {
            Spacer(minLength: 4)

            ZStack {
                Circle()
                    .fill(Color(nsColor: .systemRed))
                    .frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(0.2), radius: 4, x: 0, y: 2)
                Image(systemName: "exclamationmark")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 3) {
                Text("Transfer Failed")
                    .font(.system(size: 13, weight: .semibold))

                Text(reason)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                Button("Cancel") {
                    viewModel.dismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

                Spacer()

                Button("Retry") {
                    viewModel.retryActiveTransfer()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }
}

// MARK: - Thumbnail Helper View

private struct ThumbnailView: View {
    let item: SharedFileItem
    let size: CGSize
    @State private var thumbnail: NSImage?

    var body: some View {
        ZStack {
            if let thumb = thumbnail {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                fallbackIcon
            }
        }
        .onAppear {
            if item.category == .image || item.category == .video || item.category == .pdf {
                generateThumbnail(for: item.url, category: item.category, size: size) { img in
                    self.thumbnail = img
                }
            }
        }
    }

    @ViewBuilder
    private var fallbackIcon: some View {
        switch item.category {
        case .image:
            Image(systemName: "photo")
                .font(.system(size: size.width * 0.45))
                .foregroundStyle(Color.teal)
        case .video:
            Image(systemName: "film")
                .font(.system(size: size.width * 0.45))
                .foregroundStyle(Color.indigo)
        case .pdf:
            Image(systemName: "doc.richtext")
                .font(.system(size: size.width * 0.45))
                .foregroundStyle(Color.red)
        case .audio:
            Image(systemName: "music.note")
                .font(.system(size: size.width * 0.45))
                .foregroundStyle(Color.purple)
        case .apk:
            Image(systemName: "shippingbox.fill")
                .font(.system(size: size.width * 0.45))
                .foregroundStyle(Color.green)
        case .archive:
            Image(systemName: "doc.zipper")
                .font(.system(size: size.width * 0.45))
                .foregroundStyle(Color.orange)
        case .document:
            Image(systemName: "doc.text.fill")
                .font(.system(size: size.width * 0.45))
                .foregroundStyle(Color.blue)
        case .other:
            Image(nsImage: item.icon)
                .resizable()
                .frame(width: size.width * 0.65, height: size.height * 0.65)
        }
    }
}
