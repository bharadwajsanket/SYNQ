import SwiftUI
import AppKit

/// Keep the MenuBarExtra's own window as the only glass surface. Wrapping the
/// content in a second NSGlassEffectView draws a second rim and clips the
/// system popover's naturally rounded silhouette.
struct MenuBarPanelSurface<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let content: Content
    private let targetHeight: CGFloat?

    init(height: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.targetHeight = height
    }

    var body: some View {
        let panelShape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let isDark = colorScheme == .dark
        Group {
            if let targetHeight, targetHeight > 0 {
                content
                    .frame(width: 340, height: targetHeight, alignment: .topLeading)
            } else {
                content
                    .frame(width: 340, alignment: .topLeading)
            }
        }
        .background {
            if #available(macOS 26.0, *) {
                Color.clear
                    .glassEffect(.regular, in: panelShape)
                    .overlay(
                        panelShape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isDark ? 0.28 : 0.72),
                                    Color.white.opacity(isDark ? 0.06 : 0.16),
                                    Color.black.opacity(isDark ? 0.16 : 0.05),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.75
                        )
                    )
            } else if reduceTransparency {
                panelShape
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay(
                        panelShape.strokeBorder(
                            Color.primary.opacity(isDark ? 0.16 : 0.12),
                            lineWidth: 0.75
                        )
                    )
            } else {
                ZStack {
                    LiquidGlassBackdropView(
                        material: .hudWindow,
                        cornerRadius: 28
                    )
                    // Soft optical surface tint
                    panelShape.fill(
                        isDark
                            ? Color(white: 0.10, opacity: 0.24)
                            : Color(white: 0.98, opacity: 0.36)
                    )
                    // Subtle inner depth & top-down reflection
                    panelShape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.08 : 0.24),
                                Color.clear,
                                Color.black.opacity(isDark ? 0.12 : 0.03),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    // Directional 45-degree specular rim highlight
                    panelShape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.34 : 0.80),
                                Color.white.opacity(isDark ? 0.10 : 0.22),
                                Color.black.opacity(isDark ? 0.20 : 0.08),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                }
                .clipShape(panelShape)
                .shadow(
                    color: Color.black.opacity(isDark ? 0.42 : 0.18),
                    radius: 18,
                    x: 0,
                    y: 8
                )
            }
        }
        .background(MenuBarWindowAccessorRepresentable(targetHeight: targetHeight ?? 0))
    }
}

private struct LiquidGlassBackdropView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.layer?.cornerRadius = cornerRadius
    }
}

private struct MenuBarWindowAccessorRepresentable: NSViewRepresentable {
    let targetHeight: CGFloat

    func makeNSView(context: Context) -> MenuBarWindowAccessorView {
        let view = MenuBarWindowAccessorView()
        // This representable exists only to configure the hosting popover.
        // Keep its own backing layer transparent; otherwise its rectangular
        // view can show through the curved corners when the home screen is
        // restored after disconnecting.
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }

    func updateNSView(_ nsView: MenuBarWindowAccessorView, context: Context) {
        nsView.configureWindowIfNeeded(targetHeight: targetHeight > 0 ? targetHeight : nil)
    }
}

final class MenuBarWindowAccessorView: NSView {
    private var lastTargetHeight: CGFloat?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configureWindowIfNeeded(targetHeight: lastTargetHeight)
    }

    func configureWindowIfNeeded(targetHeight: CGFloat? = nil) {
        if let targetHeight { lastTargetHeight = targetHeight }
        guard let window = self.window else { return }
        if #available(macOS 26.0, *) {
            // The SwiftUI glass shape draws the panel. Let its rounded corners
            // reveal the desktop instead of the rectangular popover backing.
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            if let contentView = window.contentView {
                contentView.wantsLayer = true
                contentView.layer?.isOpaque = false
                contentView.layer?.backgroundColor = NSColor.clear.cgColor
                contentView.layer?.cornerRadius = 28
                contentView.layer?.cornerCurve = .continuous
                contentView.layer?.masksToBounds = true
                if let frameView = contentView.superview {
                    frameView.wantsLayer = true
                    frameView.layer?.isOpaque = false
                    frameView.layer?.backgroundColor = NSColor.clear.cgColor
                    frameView.layer?.sublayers?.forEach { sublayer in
                        if sublayer !== contentView.layer {
                            sublayer.backgroundColor = NSColor.clear.cgColor
                            sublayer.opacity = 0
                        }
                    }
                    for sibling in frameView.subviews where sibling !== contentView {
                        sibling.isHidden = true
                    }
                }
            }
        }
        MenuBarWindowPinner.shared.pinWindowTop(window)
        if let effectiveHeight = targetHeight ?? lastTargetHeight, effectiveHeight > 50 {
            MenuBarWindowPinner.shared.resizeWindow(window, toHeight: effectiveHeight)
        } else {
            MenuBarWindowPinner.shared.fitWindowToContent(window)
        }
    }
}

final class MenuBarWindowPinner: NSObject {
    static let shared = MenuBarWindowPinner()
    private var lastTopYByWindow: [ObjectIdentifier: CGFloat] = [:]
    private var fitWorkItems: [ObjectIdentifier: DispatchWorkItem] = [:]

    func pinWindowTop(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        if lastTopYByWindow[id] == nil {
            if window.isVisible && window.frame.height > 50 {
                lastTopYByWindow[id] = window.frame.maxY
            }
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowDidResize(_:)),
                name: NSWindow.didResizeNotification,
                object: window
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowWillClose(_:)),
                name: NSWindow.willCloseNotification,
                object: window
            )
        }
    }

    func resizeWindow(_ window: NSWindow, toHeight newHeight: CGFloat) {
        let id = ObjectIdentifier(window)
        if lastTopYByWindow[id] == nil && window.isVisible && window.frame.height > 50 {
            lastTopYByWindow[id] = window.frame.maxY
        }
        guard let top = lastTopYByWindow[id] ?? (window.isVisible ? window.frame.maxY : nil) else {
            return
        }
        lastTopYByWindow[id] = top
        var frame = window.frame
        if abs(frame.height - newHeight) > 1 {
            frame.origin.y = top - newHeight
            frame.size.height = newHeight
            window.setFrame(frame, display: true, animate: false)
        }
    }

    func fitWindowToContent(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        fitWorkItems[id]?.cancel()
        let work = DispatchWorkItem { [weak self, weak window] in
            guard let self, let window,
                  window.contentView != nil else { return }
            self.fitWindowToContentNow(window)
        }
        fitWorkItems[id] = work
        DispatchQueue.main.async(execute: work)
    }

    func fitWindowToContentNow(_ window: NSWindow) {
        guard let contentView = window.contentView else { return }
        contentView.layoutSubtreeIfNeeded()
        let fittedHeight = (window.contentViewController?.view.fittingSize ?? contentView.fittingSize).height
        guard fittedHeight.isFinite, fittedHeight > 50,
              abs(window.frame.height - fittedHeight) > 1 else { return }

        let id = ObjectIdentifier(window)
        let top = lastTopYByWindow[id] ?? window.frame.maxY
        lastTopYByWindow[id] = top
        var frame = window.frame
        frame.origin.y = top - fittedHeight
        frame.size.height = fittedHeight
        window.setFrame(frame, display: true, animate: false)
    }

    @objc private func windowDidResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let id = ObjectIdentifier(window)
        guard let targetTop = lastTopYByWindow[id] else {
            if window.isVisible && window.frame.height > 50 {
                lastTopYByWindow[id] = window.frame.maxY
            }
            return
        }
        if window.isVisible && window.frame.height > 50 && abs(window.frame.maxY - targetTop) >= 0.5 {
            let newY = targetTop - window.frame.height
            window.setFrameOrigin(NSPoint(x: window.frame.origin.x, y: newY))
        }
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let id = ObjectIdentifier(window)
        lastTopYByWindow.removeValue(forKey: id)
        fitWorkItems.removeValue(forKey: id)?.cancel()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResizeNotification, object: window)
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
    }
}

/// Content cards use native `.glassEffect(.regular)` on macOS 26+, and a
/// restrained optical Liquid Glass card surface on earlier macOS versions.
struct NativeCardMaterialFallbackModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark
        if #available(macOS 26.0, *) {
            content
                .background {
                    Color.clear
                        .glassEffect(.regular, in: shape)
                }
        } else if reduceTransparency {
            content
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.thinMaterial)
                        shape.fill(
                            isDark
                                ? Color.white.opacity(0.05)
                                : Color.white.opacity(0.42)
                        )
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.22 : 0.68),
                                Color.primary.opacity(isDark ? 0.06 : 0.08),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.6
                    )
                )
        }
    }
}

/// Use Apple's own glass button style on macOS 26+, with rounded-rectangle
/// Liquid Glass geometry matching SYNQ's 14pt tile radius.
struct NativeLiquidGlassButtonModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var isCapsule: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if isCapsule {
                content
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
            } else {
                content
                    .buttonStyle(.glass)
                    .buttonBorderShape(.roundedRectangle(radius: cornerRadius))
            }
        } else if #available(macOS 14.0, *) {
            if isCapsule {
                content
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            } else {
                content
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: cornerRadius))
            }
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

struct NativeLiquidGlassCircleButtonModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
        } else {
            content
                .buttonStyle(.plain)
        }
    }
}

/// Translucent Liquid Glass window backdrop for SYNQ Settings and auxiliary windows.
struct LiquidGlassWindowBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let isDark = colorScheme == .dark
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        } else {
            ZStack {
                LiquidGlassBackdropView(material: .hudWindow, cornerRadius: 0)
                (isDark ? Color(white: 0.08, opacity: 0.22) : Color(white: 0.98, opacity: 0.30))
                    .ignoresSafeArea()
            }
            .ignoresSafeArea()
        }
    }
}

struct FileTransfersSummaryButton: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .foregroundStyle(Color.accentColor)
                Text("File transfers")
                    .fontWeight(.medium)
                Spacer()
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .modifier(NativeLiquidGlassButtonModifier())
    }
}
