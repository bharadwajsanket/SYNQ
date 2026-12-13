import AppKit
import SwiftUI

func makeSynqDeviceIcon(size: CGFloat, insetFraction: CGFloat = 0.0) -> NSImage {
    let imgSize = NSSize(width: size, height: size)
    return NSImage(size: imgSize, flipped: false) { rect in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)

        let inset = size * insetFraction
        let tileRect = rect.insetBy(dx: inset, dy: inset)
        let tileSize = tileRect.width
        let corner = tileSize * 0.223
        let tilePath = CGPath(roundedRect: tileRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

        context.saveGState()
        context.addPath(tilePath)
        context.clip()

        let colorSpace = CGColorSpaceCreateDeviceRGB()

        // 1. Deep Midnight Navy Base Gradient
        let bgColors = [
            NSColor(calibratedRed: 14/255, green: 37/255, blue: 71/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 8/255, green: 18/255, blue: 36/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 5/255, green: 11/255, blue: 22/255, alpha: 1.0).cgColor
        ] as CFArray
        if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.45, 1.0]) {
            context.drawLinearGradient(
                bgGrad,
                start: CGPoint(x: tileRect.minX + tileSize * 0.12, y: tileRect.maxY - tileSize * 0.08),
                end: CGPoint(x: tileRect.maxX - tileSize * 0.12, y: tileRect.minY + tileSize * 0.08),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // 2. Top-left Cyan & Bottom-right Electric Blue Radial Blooms
        let tlColors = [
            NSColor(calibratedRed: 56/255, green: 189/255, blue: 248/255, alpha: 0.42).cgColor,
            NSColor(calibratedRed: 2/255, green: 132/255, blue: 199/255, alpha: 0.12).cgColor,
            NSColor.clear.cgColor
        ] as CFArray
        if let tlGrad = CGGradient(colorsSpace: colorSpace, colors: tlColors, locations: [0.0, 0.45, 1.0]) {
            let center = CGPoint(x: tileRect.minX + tileSize * 0.18, y: tileRect.maxY - tileSize * 0.16)
            context.drawRadialGradient(tlGrad, startCenter: center, startRadius: 0, endCenter: center, endRadius: tileSize * 0.56, options: [])
        }

        let brColors = [
            NSColor(calibratedRed: 0/255, green: 210/255, blue: 255/255, alpha: 0.44).cgColor,
            NSColor(calibratedRed: 37/255, green: 99/255, blue: 235/255, alpha: 0.14).cgColor,
            NSColor.clear.cgColor
        ] as CFArray
        if let brGrad = CGGradient(colorsSpace: colorSpace, colors: brColors, locations: [0.0, 0.45, 1.0]) {
            let center = CGPoint(x: tileRect.maxX - tileSize * 0.16, y: tileRect.minY + tileSize * 0.16)
            context.drawRadialGradient(brGrad, startCenter: center, startRadius: 0, endCenter: center, endRadius: tileSize * 0.54, options: [])
        }

        // Helper coordinate transform from 100x100 SVG-like space (top-down) to AppKit bottom-up
        let s = tileSize / 100.0
        func pt(_ x: CGFloat, _ yTop: CGFloat) -> CGPoint {
            CGPoint(x: tileRect.minX + (x + 2.0) * s, y: tileRect.maxY - (yTop + 0.4) * s)
        }
        func rectFromTop(_ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: tileRect.minX + (x + 2.0) * s, y: tileRect.maxY - (yTop + 0.4 + h) * s, width: w * s, height: h * s)
        }

        // 3. MacBook Lid (left-center)
        let macRect = rectFromTop(22.0, 28.0, 45.5, 33.0)
        let macPath = CGPath(roundedRect: macRect, cornerWidth: 5.2 * s, cornerHeight: 5.2 * s, transform: nil)
        context.addPath(macPath)
        context.setFillColor(NSColor(calibratedRed: 9/255, green: 21/255, blue: 43/255, alpha: 0.72).cgColor)
        context.fillPath()

        context.saveGState()
        context.addPath(macPath)
        context.setLineWidth(3.2 * s)
        context.replacePathWithStrokedPath()
        context.clip()
        let macStrokeColors = [
            NSColor.white.cgColor,
            NSColor(calibratedRed: 203/255, green: 213/255, blue: 225/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 96/255, green: 165/255, blue: 250/255, alpha: 0.65).cgColor,
            NSColor(calibratedRed: 30/255, green: 58/255, blue: 138/255, alpha: 0.35).cgColor
        ] as CFArray
        if let macGrad = CGGradient(colorsSpace: colorSpace, colors: macStrokeColors, locations: [0.0, 0.3, 0.7, 1.0]) {
            context.drawLinearGradient(macGrad, start: CGPoint(x: macRect.minX, y: macRect.maxY), end: CGPoint(x: macRect.maxX, y: macRect.minY), options: [])
        }
        context.restoreGState()

        // 4. MacBook Base Bar (rounded bottom-left, fading behind phone)
        let basePath = CGMutablePath()
        basePath.move(to: pt(16.0, 61.0))
        basePath.addLine(to: pt(61.5, 61.0))
        basePath.addLine(to: pt(61.5, 65.5))
        basePath.addLine(to: pt(21.0, 65.5))
        basePath.addQuadCurve(to: pt(16.0, 61.0), control: pt(16.0, 65.5))
        basePath.closeSubpath()

        context.saveGState()
        context.addPath(basePath)
        context.clip()
        let baseColors = [
            NSColor(calibratedRed: 248/255, green: 250/255, blue: 252/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 147/255, green: 197/255, blue: 253/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 37/255, green: 99/255, blue: 235/255, alpha: 0.55).cgColor,
            NSColor(calibratedRed: 15/255, green: 23/255, blue: 42/255, alpha: 0.0).cgColor
        ] as CFArray
        if let baseGrad = CGGradient(colorsSpace: colorSpace, colors: baseColors, locations: [0.0, 0.4, 0.82, 1.0]) {
            context.drawLinearGradient(baseGrad, start: pt(16.0, 63.0), end: pt(61.5, 63.0), options: [])
        }
        context.restoreGState()

        // 5. Upright Phone (right-foreground) with separation shadow
        let phoneRect = rectFromTop(59.0, 38.2, 21.0, 33.0)
        let phonePath = CGPath(roundedRect: phoneRect, cornerWidth: 4.8 * s, cornerHeight: 4.8 * s, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: -2.0 * s, height: -2.0 * s), blur: 6.0 * s, color: NSColor(calibratedRed: 3/255, green: 8/255, blue: 18/255, alpha: 0.82).cgColor)
        context.addPath(phonePath)
        context.setFillColor(NSColor(calibratedRed: 7/255, green: 18/255, blue: 38/255, alpha: 0.94).cgColor)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(phonePath)
        context.setLineWidth(2.8 * s)
        context.replacePathWithStrokedPath()
        context.clip()
        let phoneStrokeColors = [
            NSColor.white.cgColor,
            NSColor(calibratedRed: 186/255, green: 230/255, blue: 253/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 56/255, green: 189/255, blue: 248/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 96/255, green: 165/255, blue: 250/255, alpha: 1.0).cgColor
        ] as CFArray
        if let phoneGrad = CGGradient(colorsSpace: colorSpace, colors: phoneStrokeColors, locations: [0.0, 0.4, 0.78, 1.0]) {
            context.drawLinearGradient(phoneGrad, start: CGPoint(x: phoneRect.minX, y: phoneRect.maxY), end: CGPoint(x: phoneRect.maxX, y: phoneRect.minY), options: [])
        }
        context.restoreGState()

        // Phone Speaker Pill
        let speakerRect = rectFromTop(67.0, 41.6, 5.0, 1.3)
        let speakerPath = CGPath(roundedRect: speakerRect, cornerWidth: 0.65 * s, cornerHeight: 0.65 * s, transform: nil)
        context.addPath(speakerPath)
        context.setFillColor(NSColor(calibratedRed: 147/255, green: 197/255, blue: 253/255, alpha: 0.8).cgColor)
        context.fillPath()

        // 6. Continuous S-Shaped Connecting Ribbon
        let ribbonPath = CGMutablePath()
        ribbonPath.move(to: pt(34.8, 54.8))
        ribbonPath.addCurve(to: pt(54.6, 52.0), control1: pt(40.5, 45.4), control2: pt(47.8, 46.2))
        ribbonPath.addCurve(to: pt(73.4, 55.4), control1: pt(60.8, 57.0), control2: pt(67.2, 59.0))
        ribbonPath.addCurve(to: pt(53.2, 55.4), control1: pt(67.8, 62.6), control2: pt(59.8, 60.8))
        ribbonPath.addCurve(to: pt(34.8, 54.8), control1: pt(46.8, 49.8), control2: pt(41.2, 49.2))
        ribbonPath.closeSubpath()

        context.saveGState()
        context.setShadow(offset: .zero, blur: 4.5 * s, color: NSColor(calibratedRed: 0/255, green: 240/255, blue: 255/255, alpha: 0.65).cgColor)
        context.addPath(ribbonPath)
        context.clip()
        let ribbonColors = [
            NSColor(calibratedRed: 2/255, green: 132/255, blue: 199/255, alpha: 0.0).cgColor,
            NSColor(calibratedRed: 34/255, green: 211/255, blue: 238/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 0/255, green: 240/255, blue: 255/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 2/255, green: 132/255, blue: 199/255, alpha: 1.0).cgColor,
            NSColor(calibratedRed: 30/255, green: 58/255, blue: 138/255, alpha: 0.0).cgColor
        ] as CFArray
        if let ribbonGrad = CGGradient(colorsSpace: colorSpace, colors: ribbonColors, locations: [0.0, 0.22, 0.52, 0.82, 1.0]) {
            context.drawLinearGradient(ribbonGrad, start: pt(34.8, 53.0), end: pt(73.4, 56.0), options: [])
        }
        context.restoreGState()

        context.restoreGState()

        // 7. Outer Specular Tile Rim
        context.saveGState()
        context.setLineWidth(max(1.0, 0.6 * s))
        context.setStrokeColor(NSColor(calibratedRed: 186/255, green: 230/255, blue: 253/255, alpha: 0.45).cgColor)
        context.addPath(tilePath)
        context.strokePath()
        context.restoreGState()

        return true
    }
}

@main
struct SYNQApp: App {
    @NSApplicationDelegateAdaptor(PhoneURLHandler.self) private var phoneURLHandler
    @StateObject private var discovery: BonjourDiscovery
    @StateObject private var pairing: PairingCoordinator
    @StateObject private var settings: SYNQSettings
    @StateObject private var favourites: FavouriteContactsStore
    private let settingsWindow: SettingsWindowController
    private let onboardingWindow: OnboardingWindowController
    private let servicesProvider: AppServicesProvider

    init() {
        LegacyPreferences.migrateIfNeeded()
        let settings = SYNQSettings()
        _settings = StateObject(wrappedValue: settings)
        let discovery = BonjourDiscovery(deviceName: settings.deviceName)
        _discovery = StateObject(wrappedValue: discovery)
        let pairing = PairingCoordinator(deviceID: discovery.localDeviceID, deviceName: discovery.localDeviceName, settings: settings)
        pairing.observe(discovery)
        discovery.onNetworkPathChanged = { [weak pairing] in
            pairing?.networkPathChanged()
        }
        _pairing = StateObject(wrappedValue: pairing)
        let favourites = FavouriteContactsStore()
        _favourites = StateObject(wrappedValue: favourites)
        let servicesProvider = AppServicesProvider(
            onCall: { [weak pairing] number in pairing?.sendCallWhenConnected(number) },
            onShareFiles: { [weak pairing] urls in pairing?.confirmAndSendFiles(urls) }
        )
        self.servicesProvider = servicesProvider
        NSApplication.shared.servicesProvider = servicesProvider
        NSRegisterServicesProvider(servicesProvider, "SYNQ")
        NSUpdateDynamicServices()
        TwoFingerSwipeMonitor.shared.start()
        let settingsWindow = SettingsWindowController(discovery: discovery, pairing: pairing, settings: settings)
        self.settingsWindow = settingsWindow
        let onboardingWindow = OnboardingWindowController(discovery: discovery, pairing: pairing, settings: settings)
        self.onboardingWindow = onboardingWindow
        if !settings.hasCompletedOnboarding {
            DispatchQueue.main.async {
                onboardingWindow.showIfNeeded()
            }
        }
        pairing.configureShareConfirmation(onOpenSettings: { settingsWindow.show() })
        phoneURLHandler.configure { [weak pairing] number in pairing?.sendCallWhenConnected(number) }
        phoneURLHandler.configureFiles { [weak pairing] urls in pairing?.confirmAndSendFiles(urls) }
        pairing.onSyncedContactsReceived = { [weak favourites] contacts, deviceFavourites in
            NSLog("APP onSyncedContactsReceived count=%ld deviceFavs=%ld", contacts.count, deviceFavourites.count)
            favourites?.setSyncedContacts(contacts)
            favourites?.setDeviceFavourites(deviceFavourites, isInitialSync: true)
        }
        pairing.onDeviceFavouritesReceived = { [weak favourites] deviceFavourites in
            NSLog("APP onDeviceFavouritesReceived count=%ld", deviceFavourites.count)
            favourites?.setDeviceFavourites(deviceFavourites, isInitialSync: false)
        }
        pairing.onContactsSyncError = { [weak favourites] message in
            NSLog("APP onContactsSyncError: %@", message)
            favourites?.setSyncError(message)
        }
        pairing.onConnected = { [weak pairing, weak favourites] in
            if let favs = favourites?.contacts, !favs.isEmpty {
                pairing?.sendFavouritesUpdate(favs)
            }
            pairing?.requestContactsSync()
        }
        favourites.onFavouritesChanged = { [weak pairing] updatedContacts in
            pairing?.sendFavouritesUpdate(updatedContacts)
        }
        NSApplication.shared.applicationIconImage = makeSynqDeviceIcon(size: 512)
    }

    @State private var connectingPulse = false
    @State private var pulseTimer: Timer?

    var body: some Scene {
        MenuBarExtra {
            SYNQPanel(
                discovery: discovery,
                pairing: pairing,
                settings: settings,
                favourites: favourites,
                onOpenSettings: { settingsWindow.show() }
            )
        } label: {
            Image(nsImage: menuBarIcon)
        }
        .menuBarExtraStyle(.window)
        .onChange(of: pairing.state) { newState in
            updatePulseTimer(for: newState)
        }
    }

    private var menuBarIcon: NSImage {
        let connectionState: MenuBarConnectionState
        switch pairing.state {
        case .connected:
            connectionState = .connected
        case .connecting, .verification:
            connectionState = .connecting(pulse: connectingPulse)
        case .idle:
            connectionState = .disconnected
        case .failed:
            connectionState = .error
        }
        return makeMenuBarIcon(state: connectionState)
    }

    private func updatePulseTimer(for state: PairingState) {
        switch state {
        case .connecting, .verification:
            if pulseTimer == nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                pulseTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { _ in
                    connectingPulse.toggle()
                }
            }
        default:
            pulseTimer?.invalidate()
            pulseTimer = nil
            connectingPulse = false
        }
    }
}

private struct SYNQPanel: View {
    private enum Screen {
        case home
        case call
        case guest
        case fileDrop
        case qrPairing
    }

    @ObservedObject var discovery: BonjourDiscovery
    @ObservedObject var pairing: PairingCoordinator
    @ObservedObject var settings: SYNQSettings
    @ObservedObject var favourites: FavouriteContactsStore
    let onOpenSettings: () -> Void
    @State private var screen: Screen = .home


    var body: some View {
        MenuBarPanelSurface(height: panelHeight) {
            Group {
                switch screen {
                case .call:
                    CallContactPickerView(
                        favourites: favourites,
                        onDial: { pairing.sendCall($0) },
                        onManualDial: { pairing.sendCallFromClipboard() },
                        onSyncContacts: { pairing.requestContactsSync() },
                        onSendSMS: { recipient, body, completion in
                            pairing.sendSMS(recipient: recipient, body: body, completion: completion)
                        },
                        onClose: { withAnimation(.easeInOut(duration: 0.18)) { screen = .home } }
                    )
                    .transition(.opacity)
                case .guest:
                    GuestTransferPopoverView(
                        manager: pairing.guestTransferManager,
                        onBack: { withAnimation(.easeInOut(duration: 0.18)) {
                            screen = .home
                            pairing.guestTransferPanelRequested = false
                        } }
                    )
                    .transition(.opacity)
                case .fileDrop:
                    FileDropPopoverView(
                        pairing: pairing,
                        onBack: { withAnimation(.easeInOut(duration: 0.18)) {
                            screen = .home
                            pairing.fileDropPanelRequested = false
                        } }
                    )
                    .transition(.opacity)
                case .qrPairing:
                    QRPairingPopoverView(
                        manager: pairing.qrPairingManager,
                        onConfirm: { pairing.confirm() },
                        onBack: { withAnimation(.easeInOut(duration: 0.18)) {
                            pairing.qrPairingManager.cancelSession()
                            screen = .home
                        } }
                    )
                    .transition(.opacity)
                case .home:
                    panelContent
                        .transition(.opacity)
                }
            }
            .frame(height: panelHeight, alignment: .top)
            .animation(.easeInOut(duration: 0.18), value: screen)
            .animation(.easeInOut(duration: 0.18), value: panelHeight)
        }
        .onAppear {
            pairing.refreshNotificationAuthorization()
        }
        .onAppear {
            if pairing.guestTransferPanelRequested { screen = .guest }
            if pairing.fileDropPanelRequested { screen = .fileDrop }
        }
        .onChange(of: pairing.guestTransferPanelRequested) { requested in
            if requested { withAnimation(.easeInOut(duration: 0.18)) { screen = .guest } }
        }
        .onChange(of: pairing.fileDropPanelRequested) { requested in
            if requested { withAnimation(.easeInOut(duration: 0.18)) { screen = .fileDrop } }
        }
        .onChange(of: pairing.state) { _ in
            withAnimation(.easeInOut(duration: 0.18)) {}
        }
        .onReceive(NotificationCenter.default.publisher(for: .synqSwipeBack)) { _ in
            navigateBackIfPossible()
        }
        .onSwipeBack {
            navigateBackIfPossible()
        }
    }

    private func navigateBackIfPossible() {
        switch screen {
        case .guest:
            withAnimation(.easeInOut(duration: 0.18)) {
                screen = .home
                pairing.guestTransferPanelRequested = false
            }
        case .fileDrop:
            withAnimation(.easeInOut(duration: 0.18)) {
                screen = .home
                pairing.fileDropPanelRequested = false
            }
        case .qrPairing:
            withAnimation(.easeInOut(duration: 0.18)) {
                pairing.qrPairingManager.cancelSession()
                screen = .home
            }
        case .call, .home:
            break
        }
    }

    private var panelHeight: CGFloat {
        470
    }

    private var panelContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A. Compact Header
            HStack(spacing: 10) {
                Image(nsImage: makeSynqDeviceIcon(size: 28))
                    .frame(width: 28, height: 28)
                HStack(spacing: 6) {
                    Text("SYNQ")
                        .font(.system(size: 14, weight: .semibold))
                    connectionRouteBadge
                }
                if !isConnected {
                    Text("· Local Wi-Fi")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if settings.quietModeEnabled {
                    HStack(spacing: 3) {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 9, weight: .semibold))
                        Text("Quiet")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.14), in: Capsule())
                    .foregroundStyle(.secondary)
                    .help("Quiet Mode is active")
                }
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .modifier(NativeLiquidGlassCircleButtonModifier())
                .help("SYNQ Settings")
            }
            .padding(.bottom, 12)

            Group {
                if case .idle = pairing.state {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 10) {
                            nearbyDevices
                            if !pairing.fileTransfers.isEmpty {
                                FileTransfersSummaryButton(count: pairing.fileTransfers.count) {
                                    pairing.showFileTransferWindow()
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        panelMainContent
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }

            HStack(spacing: 8) {
                if !isConnected {
                    footerButton("Guest Share", icon: "qrcode") {
                        if !pairing.guestTransferManager.isSessionActive {
                            pairing.guestTransferManager.startSession()
                        }
                        pairing.guestTransferPanelRequested = true
                        withAnimation(.easeInOut(duration: 0.16)) { screen = .guest }
                    }
                    .help("Receive files from nearby guests via QR code")
                } else if !pairing.fileTransfers.isEmpty {
                    footerButton("Transfers", icon: "arrow.up.arrow.down.circle") {
                        pairing.showFileTransferWindow()
                    }
                    .help("View file transfers")
                }
                Spacer(minLength: 0)
                footerButton("Quit", icon: "power", isDestructive: true) {
                    NSApplication.shared.terminate(nil)
                }
                .help("Quit SYNQ")
                if isConnected && pairing.fileTransfers.isEmpty {
                    Spacer(minLength: 0)
                }
            }
            .font(.caption)
            .padding(.top, 14)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var connectionRouteBadge: some View {
        let (label, color): (String, Color) = {
            switch pairing.state {
            case .connected:
                return ("Local", .green)
            case .connecting, .verification:
                return ("Connecting", .orange)
            case .failed:
                return ("Error", .red)
            case .idle:
                return ("Offline", .secondary)
            }
        }()
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isConnected ? color : .secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.12), in: Capsule())
    }

    @ViewBuilder
    private var panelMainContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch pairing.state {
            case let .connected(_, name): connectedCard(name: name)
            case let .connecting(name): statusCard(title: "Connecting to \(name)", detail: "Establishing a secure session…", progress: true)
            case let .verification(name, code): verificationCard(name: name, code: code)
            case let .failed(message): failureCard(message)
            case .idle: nearbyDevices
            }

            if !pairing.fileTransfers.isEmpty {
                Divider()
                FileTransfersSummaryButton(count: pairing.fileTransfers.count) {
                    pairing.showFileTransferWindow()
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var isConnected: Bool {
        if case .connected = pairing.state { return true }
        return false
    }

    private var headerSubtitle: String {
        if case let .connected(_, name) = pairing.state {
            return "\(name) · Local Wi-Fi"
        }
        return "Ready on your local network"
    }

    @ViewBuilder
    private func connectedCard(name: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.accentColor)
                        Image(systemName: "iphone.gen3")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                        if pairing.isFeatureAvailable(.battery) {
                            if let battery = pairing.remoteBattery {
                                Label(
                                    "\(battery.level)%\(battery.isCharging ? " · Charging" : "")",
                                    systemImage: battery.isCharging ? "battery.100percent.bolt" : batterySymbol(battery.level)
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            } else {
                                Text("Waiting for battery status…").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer()
                    Button { pairing.dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(.quaternary))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .disabled(pairing.fileTransferActive)
                    .help("Disconnect")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .modifier(NativeCardMaterialFallbackModifier(cornerRadius: 24))

                if let call = pairing.remoteCall {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: call.type == "incoming" ? "phone.down.left.fill" : "phone.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text(remoteCallStatusTitle(call.type))
                                .font(.caption)
                                .fontWeight(.semibold)
                            if call.type == "ongoing", let connectedAt = call.connectedAt {
                                Text("·")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                CallDurationView(connectedAt: connectedAt)
                            }
                        }
                        .foregroundStyle(call.type == "incoming" ? Color.green : Color.accentColor)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(call.caller.isEmpty ? call.applicationName : call.caller)
                                .font(.title3).fontWeight(.semibold).lineLimit(1)
                            if !call.detail.isEmpty && call.detail != call.caller {
                                Text(call.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }

                        if !resolvedAppleCallActions(for: call).isEmpty {
                            AppleCallControlsView(call: call, pairing: pairing)
                        } else {
                            Text("Use the phone to control this call.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.2), lineWidth: 1)
                    )
                }

                // Primary 3-up Action Strip: Send Files · Clipboard · SYNQ View
                HStack(spacing: 8) {
                    if pairing.isFeatureAvailable(.files) {
                        primaryActionTile("Send Files", icon: "paperplane.fill") {
                            pairing.showFileDropWindow()
                        }
                    }
                    if pairing.isFeatureAvailable(.clipboard) {
                        primaryActionTile("Clipboard", icon: "doc.on.clipboard.fill") {
                            pairing.sendClipboard()
                        }
                    }
                    primaryActionTile("SYNQ View", icon: "iphone.and.arrow.forward") {
                        pairing.startScreenMirror()
                    }
                }

                LazyVGrid(columns: quickActionColumns, spacing: 8) {
                    if pairing.isFeatureAvailable(.files) {
                        actionButton("Browse", icon: "folder") { pairing.showRemoteFileBrowser() }
                    }
                    if pairing.macRinging || pairing.androidRinging {
                        actionButton("Stop Ring", icon: "stop.circle.fill") {
                            pairing.stopFinding()
                        }
                    } else if pairing.isFeatureAvailable(.findDevice) {
                        actionButton("Find", icon: "bell") {
                            pairing.findAndroid()
                        }
                        .contextMenu {
                            Button {
                                pairing.findAndroid()
                            } label: {
                                Label("Ring Phone (Continuous Alarm)", systemImage: "bell.fill")
                            }
                            if pairing.isFeatureAvailable(.ping) {
                                Button {
                                    pairing.sendPing()
                                } label: {
                                    Label("Ping Phone (Quick Alert)", systemImage: "wave.3.right")
                                }
                            }
                        }
                        .help(pairing.isFeatureAvailable(.ping) ? "Ring phone (right-click to Ping)" : "Ring phone to locate it")
                    } else if pairing.isFeatureAvailable(.ping) {
                        actionButton("Ping", icon: "wave.3.right") {
                            pairing.sendPing()
                        }
                        .help("Play a short alert on Android")
                    }
                    if pairing.isFeatureAvailable(.calls) {
                        actionButton("Call", icon: "phone.arrow.up.right") {
                            favourites.startSync()
                            pairing.requestContactsSync()
                            withAnimation(.easeInOut(duration: 0.18)) { screen = .call }
                        }
                        .help("Open Call from Mac in this panel")
                    }
                    actionButton("Guest Share", icon: "person.crop.circle.badge.plus") {
                        if !pairing.guestTransferManager.isSessionActive {
                            pairing.guestTransferManager.startSession()
                        }
                        pairing.guestTransferPanelRequested = true
                        withAnimation(.easeInOut(duration: 0.18)) { screen = .guest }
                    }
                    .help("Receive files from nearby guests via QR code")
                }
                QuickActionsPanel(actions: pairing.quickActions)
                if !pairing.isFeatureAvailable(.clipboard) &&
                    !pairing.isFeatureAvailable(.files) &&
                    !pairing.isFeatureAvailable(.findDevice) &&
                    !pairing.isFeatureAvailable(.ping) &&
                    !pairing.isFeatureAvailable(.links) &&
                    !pairing.isFeatureAvailable(.calls) {
                    Text("Quick actions are turned off in Settings on one of your devices.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                let activeStatusMessage: (text: String, icon: String, isError: Bool)? = {
                    if let status = pairing.findDeviceStatus {
                        let isErr = status.contains("not") || status.contains("off") || status.contains("did not")
                        let icon = (status.contains("ringing") || status.contains("Ringing")) ? "bell.fill" : (isErr ? "exclamationmark.circle" : "checkmark.circle.fill")
                        return (status, icon, isErr)
                    }
                    if let status = pairing.clipboardStatus {
                        return (status, status == "Delivered" ? "checkmark.circle.fill" : "clock", false)
                    }
                    if let status = pairing.callStatus {
                        return (status, status == "Call started on Android" ? "phone.fill" : "phone.badge.clock", false)
                    }
                    if let status = pairing.pingStatus {
                        return (status, status == "Ping delivered" ? "checkmark.circle.fill" : "wave.3.right", false)
                    }
                    return nil
                }()
                if let statusInfo = activeStatusMessage {
                    Label(statusInfo.text, systemImage: statusInfo.icon)
                        .font(.caption)
                        .foregroundStyle(statusInfo.isError ? Color.red : Color.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .modifier(NativeCardMaterialFallbackModifier(cornerRadius: 10))
                }
                if pairing.isFeatureAvailable(.notifications) && !pairing.notificationsAuthorized {
                    Button { pairing.enableNotifications() } label: {
                        Label(
                            pairing.notificationPermissionDetermined ? "Open notification settings" : "Enable Mac notifications",
                            systemImage: "bell.badge"
                        )
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                }
            }
        }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.18))
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
                .frame(width: 28, height: 28)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .contentShape(Capsule())
        }
        .modifier(NativeLiquidGlassButtonModifier(isCapsule: true))
        .accessibilityLabel(title)
        .accessibilityHint("Runs the \(title.lowercased()) action for the connected device")
    }

    private func footerButton(_ title: String, icon: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .foregroundStyle(isDestructive ? Color.red : Color.primary)
        }
        .modifier(NativeLiquidGlassButtonModifier(isCapsule: true))
    }

    private var sortedNearbyPeers: [DiscoveredPeer] {
        discovery.peers.sorted { a, b in
            let isPairedA = a.deviceIDHint.map(pairing.trustedDeviceIDs.contains) == true
            let isPairedB = b.deviceIDHint.map(pairing.trustedDeviceIDs.contains) == true
            if isPairedA != isPairedB {
                return isPairedA && !isPairedB
            }
            return a.deviceNameHint.localizedCaseInsensitiveCompare(b.deviceNameHint) == .orderedAscending
        }
    }

    @ViewBuilder
    private var nearbyDevices: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Nearby devices").font(.subheadline.weight(.semibold))
                Spacer()
                Label("Same Wi‑Fi", systemImage: "wifi")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            if sortedNearbyPeers.isEmpty {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Looking for Android devices")
                            .font(.subheadline.weight(.medium))
                        Text("Keep both devices on the same Wi‑Fi network.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 8)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 8) {
                        ForEach(sortedNearbyPeers) { peer in
                            let isPaired = peer.deviceIDHint.map(pairing.trustedDeviceIDs.contains) == true
                            Button {
                                if let host = peer.host, let port = peer.port {
                                    pairing.pair(host: host, port: port, peerName: peer.deviceNameHint)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.accentColor.opacity(0.12))
                                            .frame(width: 32, height: 32)
                                        Image(systemName: "smartphone")
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundStyle(Color.accentColor)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(peer.deviceNameHint)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        HStack(spacing: 5) {
                                            if isPaired {
                                                Circle()
                                                    .fill(Color.green)
                                                    .frame(width: 6, height: 6)
                                                Text("Paired · click to reconnect")
                                                    .font(.caption).foregroundStyle(.secondary)
                                            } else {
                                                Text("Click to pair")
                                                    .font(.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                    }

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 52)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: CGFloat(min(sortedNearbyPeers.count, 3)) * 52 + CGFloat(max(0, min(sortedNearbyPeers.count, 3) - 1)) * 8)
                .scrollIndicators(.automatic)
            }

            Button {
                pairing.qrPairingManager.startSession(
                    deviceID: pairing.localDeviceID,
                    deviceName: pairing.localDeviceName,
                    port: pairing.listeningPort
                )
                withAnimation(.easeInOut(duration: 0.18)) {
                    screen = .qrPairing
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.12))
                            .frame(width: 32, height: 32)
                        Image(systemName: "qrcode")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pair with QR Code")
                            .font(.subheadline.weight(.medium))
                        Text("Scan code with your phone camera")
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .frame(height: 52)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: sortedNearbyPeers.isEmpty ? "dot.radiowaves.left.and.right" : "lock.shield")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(sortedNearbyPeers.isEmpty ? "Searching your local network" : "Your connection stays private")
                        .font(.caption.weight(.medium))
                    Text(sortedNearbyPeers.isEmpty
                         ? "Wake your phone and keep it on the same Wi‑Fi to connect."
                         : "Paired devices reconnect securely when they’re available.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func statusCard(title: String, detail: String, progress: Bool) -> some View {
        HStack(spacing: 12) {
            if progress { ProgressView().controlSize(.small) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .modifier(NativeCardMaterialFallbackModifier(cornerRadius: 12))
    }

    private func verificationCard(name: String, code: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Verify \(name)").font(.headline)
            Text(code).font(.system(size: 32, weight: .semibold, design: .monospaced))
            Text("Confirm only if the same code appears on both devices.").font(.caption).foregroundStyle(.secondary)
            HStack {
                if pairing.isLocalConfirmed {
                    ProgressView()
                        .controlSize(.small)
                    Text("Confirmed. Waiting for \(name)…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Button("Codes Match") { pairing.confirm() }.buttonStyle(.borderedProminent)
                }
                Button("Cancel") { pairing.cancel() }
            }
        }
        .padding(14)
        .modifier(NativeCardMaterialFallbackModifier(cornerRadius: 12))
    }

    private func failureCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Couldn’t connect", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            Text(message).font(.caption).foregroundStyle(.secondary)
            HStack {
                if message.contains("Local Network") {
                    Button("Open Local Network Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
                    }
                }
                Button("Dismiss") { pairing.cancel() }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .modifier(NativeCardMaterialFallbackModifier(cornerRadius: 12))
    }

    private func batterySymbol(_ level: Int) -> String {
        switch level {
        case 76...100: "battery.100percent"
        case 51...75: "battery.75percent"
        case 26...50: "battery.50percent"
        case 1...25: "battery.25percent"
        default: "battery.0percent"
        }
    }

    private var quickActionColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 8), GridItem(.flexible())]
    }

    private func primaryActionTile(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Button(action: action) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 46, height: 46)
            }
            .modifier(NativeLiquidGlassCircleButtonModifier())
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(title)
    }
}

enum SettingsCategory: String, CaseIterable, Identifiable {
    case general = "General"
    case appearance = "Appearance"
    case devices = "Devices"
    case clipboard = "Clipboard"
    case media = "Media & Shortcuts"
    case notifications = "Notifications"
    case transfers = "Transfers & Privacy"
    case privacy = "Privacy"
    case updates = "Updates & About"
    case about = "About"

    static let sidebarCategories: [SettingsCategory] = [
        .general, .devices, .clipboard, .media, .notifications, .transfers, .updates
    ]

    var id: String { rawValue }
    var title: String { rawValue }

    var searchKeywords: String {
        switch self {
        case .general, .appearance:
            return "device name startup launch at login appearance theme liquid glass"
        case .devices:
            return "devices paired local network wifi usb discovery connect"
        case .clipboard:
            return "universal clipboard pasteboard images videos documents files cache"
        case .media:
            return "media player spotify music keyboard shortcuts calls"
        case .notifications:
            return "notifications alerts quiet mode banners"
        case .transfers, .privacy:
            return "transfers received folder drive guest share privacy encryption phone links permissions"
        case .updates, .about:
            return "updates check version about diagnostics"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .devices: return "laptopcomputer.and.iphone"
        case .clipboard: return "doc.on.clipboard"
        case .media: return "play.circle"
        case .notifications: return "bell.badge"
        case .transfers: return "arrow.up.arrow.down.circle"
        case .privacy: return "hand.raised"
        case .updates: return "arrow.down.circle"
        case .about: return "info.circle"
        }
    }
}

@MainActor
private final class SettingsWindowController: ObservableObject {
    private let discovery: BonjourDiscovery
    private let pairing: PairingCoordinator
    private let settings: SYNQSettings
    private var window: NSWindow?
    @Published var requestedCategory: SettingsCategory = .general

    init(discovery: BonjourDiscovery, pairing: PairingCoordinator, settings: SYNQSettings) {
        self.discovery = discovery
        self.pairing = pairing
        self.settings = settings
    }

    func show(selecting category: SettingsCategory? = nil) {
        if let category {
            requestedCategory = category
        }
        if window == nil {
            let content = SettingsView(
                discovery: discovery,
                pairing: pairing,
                settings: settings,
                windowController: self
            )
            let created = NSWindow(contentViewController: NSHostingController(rootView: content))
            created.title = "SYNQ Settings"
            created.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            created.titlebarAppearsTransparent = true
            created.isOpaque = false
            created.backgroundColor = .clear
            created.setContentSize(NSSize(width: 740, height: 530))
            created.minSize = NSSize(width: 660, height: 460)
            created.isReleasedWhenClosed = false
            created.setFrameAutosaveName("SYNQSettingsWindow")
            created.center()
            window = created
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct SettingsView: View {
    @ObservedObject var discovery: BonjourDiscovery
    @ObservedObject var pairing: PairingCoordinator
    @ObservedObject var settings: SYNQSettings
    @ObservedObject var windowController: SettingsWindowController
    @ObservedObject private var updateManager = SYNQUpdateManager.shared
    @State private var selectedCategory: SettingsCategory? = .general
    @State private var editedName = ""
    @State private var phoneLinkStatus: String?
    @State private var searchText = ""
    @AppStorage("settings.appearance") private var appearancePreference: String = "system"

    private var filteredCategories: [SettingsCategory] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return SettingsCategory.sidebarCategories }
        return SettingsCategory.sidebarCategories.filter { category in
            let haystack = "\(category.title) \(category.searchKeywords)".lowercased()
            if haystack.contains(query) { return true }
            var qi = query.startIndex
            for ch in haystack where qi < query.endIndex {
                if ch == query[qi] { qi = query.index(after: qi) }
            }
            return qi == query.endIndex
        }
    }

    var body: some View {
        NavigationSplitView {
            List(filteredCategories, selection: $selectedCategory) { category in
                NavigationLink(value: category) {
                    Label(category.title, systemImage: category.icon)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .searchable(text: $searchText, placement: .sidebar, prompt: "Search settings")
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 240)
        } detail: {
            detailContent(for: selectedCategory ?? .general)
                .frame(minWidth: 460, minHeight: 460)
        }
        .background(LiquidGlassWindowBackdrop())
        .onAppear {
            editedName = settings.deviceName
            selectedCategory = windowController.requestedCategory
            pairing.refreshNotificationAuthorization()
            settings.refreshLoginItemStatus()
        }
        .onChange(of: windowController.requestedCategory) { newCategory in
            selectedCategory = newCategory
        }
    }

    @ViewBuilder
    private func detailContent(for category: SettingsCategory) -> some View {
        Form {
            switch category {
            case .general:
                generalSection
                appearanceSection
            case .appearance:
                generalSection
                appearanceSection
            case .devices:
                devicesSection
            case .clipboard:
                clipboardSection
            case .media:
                mediaAndShortcutsSection
            case .notifications:
                notificationsSection
            case .transfers:
                transfersSection
                privacySection
            case .privacy:
                transfersSection
                privacySection
            case .updates, .about:
                updatesSection
                aboutSection
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Sections

    @ViewBuilder
    private var generalSection: some View {
        Section("Device Name") {
            HStack {
                TextField("Device name", text: $editedName)
                Button("Save") {
                    settings.setDeviceName(editedName)
                    pairing.updateDeviceName(settings.deviceName)
                    discovery.updateDeviceName(settings.deviceName)
                }
                .disabled(editedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || editedName == settings.deviceName)
            }
            Text("This name is visible to nearby devices during discovery and pairing.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section("Startup") {
            Toggle("Launch at login", isOn: Binding(
                get: { settings.launchAtLogin },
                set: { settings.setLaunchAtLogin($0) }
            ))
            if let message = settings.loginItemMessage {
                Text(message).font(.caption).foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var mediaAndShortcutsSection: some View {
        MediaSettingsView(media: pairing.mediaController, settings: settings)
        ShortcutSettingsView(shortcuts: pairing.shortcuts)
    }

    @ViewBuilder
    private var appearanceSection: some View {
        Section("Theme") {
            Picker("Theme mode", selection: $appearancePreference) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.radioGroup)
            .onChange(of: appearancePreference) { newTheme in
                applyAppearance(newTheme)
            }

            Text("Choose whether SYNQ follows macOS system appearance or stays in light or dark mode.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func applyAppearance(_ theme: String) {
        switch theme {
        case "dark":
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light":
            NSApp.appearance = NSAppearance(named: .aqua)
        default:
            NSApp.appearance = nil
        }
    }

    @ViewBuilder
    private var devicesSection: some View {
        Section("Paired Devices") {
            if pairing.trustedDevices.isEmpty {
                Text("No paired devices").foregroundStyle(.secondary)
            }
            ForEach(pairing.trustedDevices) { device in
                DisclosureGroup(device.name) {
                    Text("Choose what this Mac may use with this device.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(SYNQFeature.allCases) { feature in
                        Toggle(isOn: Binding(
                            get: {
                                settings.globalFeatures[feature] != false &&
                                    settings.deviceFeatures[device.id]?[feature] != false
                            },
                            set: {
                                settings.setForDevice(device.id, feature: feature, enabled: $0)
                                if feature == .findDevice && !$0,
                                   case let .connected(connectedID, _) = pairing.state,
                                   connectedID == device.id { pairing.stopFinding() }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(feature.title)
                                if connectedDeviceID == device.id && pairing.remoteFeatures[feature] == false {
                                    Text("Off on \(device.name)").font(.caption2).foregroundStyle(.orange)
                                }
                            }
                        }
                        .disabled(settings.globalFeatures[feature] == false)
                    }
                    Button("Forget device", role: .destructive) { pairing.forget(deviceID: device.id) }
                }
            }
        }

        Section("Current Connection") {
            if case let .connected(_, name) = pairing.state {
                Label("Connected to \(name)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Label("Not currently connected. Keep both devices on the same Wi-Fi network.", systemImage: "network.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @State private var clipboardTypesExpanded = false

    @ViewBuilder
    private var clipboardSection: some View {
        Section("Universal Clipboard") {
            Toggle("Enable Universal Clipboard", isOn: Binding(
                get: { settings.globalFeatures[.clipboard] != false },
                set: { settings.setGlobal(.clipboard, enabled: $0) }
            ))
            if settings.globalFeatures[.clipboard] != false {
                Toggle("Mac → Android (Automatic)", isOn: Binding(
                    get: { settings.clipboardAutoSync },
                    set: { settings.setClipboardAutoSync($0) }
                ))
                Toggle("Android → Mac (Explicit capture)", isOn: Binding(
                    get: { settings.clipboardAndroidToMacEnabled },
                    set: { settings.setClipboardAndroidToMacEnabled($0) }
                ))
            }
        }

        if settings.globalFeatures[.clipboard] != false {
            Section("Content Types") {
                DisclosureGroup("Supported content types", isExpanded: $clipboardTypesExpanded) {
                    Toggle("Text & rich text", isOn: Binding(
                        get: { settings.clipboardTextEnabled },
                        set: { settings.setClipboardTextEnabled($0) }
                    ))
                    Toggle("Images (PNG, JPEG, HEIC)", isOn: Binding(
                        get: { settings.clipboardImagesEnabled },
                        set: { settings.setClipboardImagesEnabled($0) }
                    ))
                    Toggle("Videos (streamed)", isOn: Binding(
                        get: { settings.clipboardVideosEnabled },
                        set: { settings.setClipboardVideosEnabled($0) }
                    ))
                    Toggle("Documents (PDF, Office)", isOn: Binding(
                        get: { settings.clipboardDocumentsEnabled },
                        set: { settings.setClipboardDocumentsEnabled($0) }
                    ))
                    Toggle("Other supported files", isOn: Binding(
                        get: { settings.clipboardFilesEnabled },
                        set: { settings.setClipboardFilesEnabled($0) }
                    ))
                }
            }

            Section("Privacy & Storage") {
                Toggle("Protect password-manager & sensitive items", isOn: Binding(
                    get: { settings.clipboardSensitiveProtectionEnabled },
                    set: { settings.setClipboardSensitiveProtectionEnabled($0) }
                ))
                Toggle("Show \"Copied from Android\" notification", isOn: Binding(
                    get: { settings.clipboardNotificationsEnabled },
                    set: { settings.setClipboardNotificationsEnabled($0) }
                ))
                Picker("Temporary cache limit", selection: Binding(
                    get: { settings.clipboardMaxTempStorageMB },
                    set: { settings.setClipboardMaxTempStorageMB($0) }
                )) {
                    Text("128 MB").tag(128)
                    Text("256 MB").tag(256)
                    Text("512 MB").tag(512)
                    Text("1 GB").tag(1024)
                }
                HStack {
                    let bytes = UniversalClipboardCacheManager.shared.currentCacheSizeBytes()
                    let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                    Text("Cached items: \(formatted)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Cache") {
                        UniversalClipboardCacheManager.shared.clearAll()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private var notificationsSection: some View {
        Section("Notification Sync") {
            Toggle("Sync Android notifications", isOn: Binding(
                get: { settings.globalFeatures[.notifications] != false },
                set: { settings.setGlobal(.notifications, enabled: $0) }
            ))
            if settings.globalFeatures[.notifications] != false && !pairing.notificationsAuthorized {
                Button(pairing.notificationPermissionDetermined ? "Open notification settings" : "Enable Mac notifications") {
                    pairing.enableNotifications()
                }
            }
        }

        Section("Quiet Mode") {
            Toggle("Quiet Mode", isOn: Binding(
                get: { settings.quietModeEnabled },
                set: { settings.setQuietModeEnabled($0) }
            ))
            Text("When Quiet Mode is active, incoming notification mirroring is silenced on this Mac without disconnecting. Incoming phone calls still alert normally.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section("Notification History") {
            Toggle("Keep a private local history", isOn: Binding(
                get: { settings.notificationHistoryEnabled },
                set: { settings.setNotificationHistoryEnabled($0) }
            ))
            Text("Off by default. When enabled, SYNQ keeps at most 200 notifications for 7 days on this Mac. Turning it off deletes the history.")
                .font(.caption).foregroundStyle(.secondary)

            if settings.notificationHistoryEnabled {
                if pairing.notificationHistory.isEmpty {
                    Text("No forwarded notifications yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(pairing.notificationHistory.prefix(20))) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(item.applicationName).font(.headline)
                                Spacer()
                                Text(item.receivedAt, format: .dateTime.day().month().hour().minute())
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            if !item.title.isEmpty { Text(item.title).fontWeight(.medium) }
                            if !item.text.isEmpty {
                                Text(item.text).lineLimit(3).foregroundStyle(.secondary)
                            }
                        }
                        .textSelection(.enabled)
                    }
                    Button("Clear history", role: .destructive) { pairing.clearNotificationHistory() }
                }
            }
        }
    }

    @ViewBuilder
    private var transfersSection: some View {
        Section("File Transfers") {
            Toggle("Enable file transfers", isOn: Binding(
                get: { settings.globalFeatures[.files] != false },
                set: { settings.setGlobal(.files, enabled: $0) }
            ))
            HStack {
                LabeledContent("Received files folder", value: settings.receiveFolderPath)
                Button("Choose…") { settings.chooseReceiveFolder() }
            }
        }

        Section("Guest Transfers") {
            Text("Allow someone without SYNQ installed to send files to your Mac over local Wi-Fi using a temporary QR code or direct link.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Start Guest Transfer Session…") {
                pairing.showGuestTransferWindow()
            }
        }
    }

    @ViewBuilder
    private var privacySection: some View {
        Section("Local Network & Encryption") {
            Text("SYNQ communicates directly over your local network using authenticated AES-GCM encryption. No accounts, cloud servers, or third-party telemetry are involved.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section("Phone Links") {
            Text("Make SYNQ handle tel: links from browsers and other Mac applications. The browser still asks before opening SYNQ.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Use SYNQ for phone links") { makeDefaultPhoneLinkHandler() }
            if let phoneLinkStatus {
                Text(phoneLinkStatus)
                    .font(.caption)
                    .foregroundStyle(phoneLinkStatus.hasPrefix("Could not") ? .red : .secondary)
            }
        }

        Section("Feature Permissions") {
            Text("Control individual permissions for local peer capabilities:")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(SYNQFeature.allCases) { feature in
                Toggle(feature.title, isOn: Binding(
                    get: { settings.globalFeatures[feature] != false },
                    set: {
                        settings.setGlobal(feature, enabled: $0)
                        if feature == .findDevice && !$0 { pairing.stopFinding() }
                    }
                ))
            }
        }
    }

    @ViewBuilder
    private var updatesSection: some View {
        Section("Software Updates") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    Image(nsImage: makeSynqDeviceIcon(size: 40))
                        .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text("SYNQ for macOS")
                                .font(.headline)
                            updateStatusBadge
                        }
                        Text("Version \(updateManager.currentVersion) (Build \(updateManager.currentBuild))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if case .idle = updateManager.status {
                        Button(action: { updateManager.checkOnly() }) {
                            Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderedProminent)
                    } else if case .upToDate = updateManager.status {
                        Button(action: { updateManager.checkOnly() }) {
                            Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderedProminent)
                    } else if case .error = updateManager.status {
                        Button(action: { updateManager.checkOnly() }) {
                            Label("Retry", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                if let message = updateManager.lastCheckMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let date = updateManager.lastCheckDate {
                    Text("Last checked: \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 2)

            switch updateManager.status {
            case .idle, .upToDate:
                EmptyView()

            case let .error(msg):
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)

            case .checking:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Checking for updates…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

            case let .updateAvailable(manifest):
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SYNQ \(manifest.version) Available")
                                .font(.headline)
                            if !manifest.releaseDate.isEmpty {
                                Text("Released \(manifest.releaseDate)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if manifest.size > 0 {
                            Text(String(format: "%.1f MB", Double(manifest.size) / (1024.0 * 1024.0)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }
                    }

                    if !manifest.releaseNotes.isEmpty {
                        GroupBox("Release Notes") {
                            ScrollView {
                                Text(manifest.releaseNotes)
                                    .font(.caption)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(maxHeight: 100)
                        }
                    }

                    HStack(spacing: 10) {
                        Button(action: { updateManager.downloadAndInstall(manifest: manifest) }) {
                            Label("Download & Install", systemImage: "arrow.down.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)

                        Button(action: { updateManager.downloadOnly(manifest: manifest) }) {
                            Label("Only Download", systemImage: "arrow.down.to.line")
                        }
                        .buttonStyle(.bordered)
                    }
                }

            case let .downloading(progress, bytes, total, target):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(
                        value: total > 0 ? Double(bytes) : 0,
                        total: total > 0 ? Double(total) : 1
                    ) {
                        HStack {
                            Text(target == .install ? "Downloading update installer…" : "Downloading update disk image…")
                                .font(.subheadline)
                            Spacer()
                            if total > 0 {
                                Text("\(Int(progress * 100))%")
                                    .font(.caption.monospacedDigit())
                            }
                        }
                    }
                    HStack {
                        if total > 0 {
                            Text(String(format: "%.1f MB of %.1f MB", Double(bytes) / (1024.0 * 1024.0), Double(total) / (1024.0 * 1024.0)))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Cancel", role: .cancel) {
                            updateManager.cancelDownload()
                        }
                        .controlSize(.small)
                    }
                }

            case .verifying:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Verifying cryptographic SHA-256 signature…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

            case let .readyToInstall(dmgURL, version):
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text("SYNQ \(version) ready to install").font(.headline)
                    }
                    HStack(spacing: 10) {
                        Button("Open Installer Volume") {
                            updateManager.installUpdate(dmgURL: dmgURL)
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Show in Finder") {
                            updateManager.revealDownloadedFile(dmgURL: dmgURL)
                        }
                        .buttonStyle(.bordered)
                    }
                }

            case let .downloaded(dmgURL, version):
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text("SYNQ \(version) downloaded").font(.headline)
                    }
                    HStack(spacing: 10) {
                        Button("Reveal in Finder") {
                            updateManager.revealDownloadedFile(dmgURL: dmgURL)
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Mount & Install") {
                            updateManager.installUpdate(dmgURL: dmgURL)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            Picker("Update behavior", selection: $updateManager.preference) {
                ForEach(UpdatePreference.allCases) { pref in
                    Text(pref.title).tag(pref)
                }
            }
            .pickerStyle(.menu)

            Text(updateManager.preference.description)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var updateStatusBadge: some View {
        switch updateManager.status {
        case .idle:
            Text("Ready")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.12), in: Capsule())
        case .checking:
            Text("Checking…")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.blue)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.blue.opacity(0.12), in: Capsule())
        case .updateAvailable:
            Text("Update Available")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.15), in: Capsule())
        case .downloading:
            Text("Downloading")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.blue)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.blue.opacity(0.12), in: Capsule())
        case .verifying:
            Text("Verifying SHA-256")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.purple)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.purple.opacity(0.12), in: Capsule())
        case .readyToInstall, .downloaded:
            Text("Ready")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.15), in: Capsule())
        case .upToDate:
            Text("Up to Date")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.15), in: Capsule())
        case .error:
            Text("Offline / Notice")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.12), in: Capsule())
        }
    }

    @ViewBuilder
    private var aboutSection: some View {
        Section("About SYNQ") {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sync Your Nodes, Unified")
                    .font(.subheadline.weight(.medium))
                Text("A private, local-first bridge connecting your Mac and Android phone seamlessly over encrypted Wi-Fi. No cloud, no accounts, zero telemetry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
    }

    private var connectedDeviceID: String? {
        if case let .connected(deviceID, _) = pairing.state { return deviceID }
        return nil
    }

    private func makeDefaultPhoneLinkHandler() {
        let applicationURL = Bundle.main.bundleURL
        guard applicationURL.pathExtension == "app" else {
            phoneLinkStatus = "Could not register: run the installed SYNQ.app bundle."
            return
        }
        NSWorkspace.shared.setDefaultApplication(
            at: applicationURL,
            toOpenURLsWithScheme: "tel"
        ) { error in
            DispatchQueue.main.async {
                phoneLinkStatus = error.map { "Could not register SYNQ: \($0.localizedDescription)" }
                    ?? "SYNQ will now open phone links."
            }
        }
    }
}
