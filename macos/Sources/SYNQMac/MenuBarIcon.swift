import AppKit

public enum MenuBarConnectionState: Equatable {
    case connected
    case connecting(pulse: Bool)
    case disconnected
    case error
}

public func makeMenuBarIcon(state: MenuBarConnectionState = .connected) -> NSImage {
    let size = NSSize(width: 22, height: 18)
    let image = NSImage(size: size, flipped: false) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }

        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // 1. MacBook Lid (left-center, behind phone) — full menu bar visual height
        let macRect = CGRect(x: 2.6, y: 5.8, width: 11.4, height: 9.0)
        let macPath = CGPath(roundedRect: macRect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
        context.addPath(macPath)
        context.setLineWidth(1.4)
        context.setStrokeColor(NSColor.black.cgColor)
        context.strokePath()

        // 2. MacBook Base Bar (keyboard lip, rounded bottom-left, tapering behind phone)
        let basePath = CGMutablePath()
        basePath.move(to: CGPoint(x: 1.2, y: 5.0))
        basePath.addLine(to: CGPoint(x: 11.4, y: 5.0))
        basePath.addLine(to: CGPoint(x: 11.4, y: 3.7))
        basePath.addLine(to: CGPoint(x: 2.5, y: 3.7))
        basePath.addQuadCurve(to: CGPoint(x: 1.2, y: 5.0), control: CGPoint(x: 1.2, y: 3.7))
        basePath.closeSubpath()
        context.addPath(basePath)
        context.setFillColor(NSColor.black.cgColor)
        context.fillPath()

        // 3. Knockout behind Phone for clean foreground separation
        let phoneCutout = CGPath(roundedRect: CGRect(x: 11.8, y: 1.4, width: 8.8, height: 13.0), cornerWidth: 2.4, cornerHeight: 2.4, transform: nil)
        context.saveGState()
        context.setBlendMode(.clear)
        context.addPath(phoneCutout)
        context.fillPath()
        context.restoreGState()

        // 4. Upright Phone Frame (right-foreground)
        let phoneRect = CGRect(x: 12.8, y: 2.2, width: 6.8, height: 11.2)
        let phonePath = CGPath(roundedRect: phoneRect, cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
        context.addPath(phonePath)
        context.setLineWidth(1.4)
        context.setStrokeColor(NSColor.black.cgColor)
        context.strokePath()

        // Phone top speaker pill
        let speakerPath = CGPath(roundedRect: CGRect(x: 15.1, y: 11.3, width: 2.2, height: 0.75), cornerWidth: 0.375, cornerHeight: 0.375, transform: nil)
        context.addPath(speakerPath)
        context.setFillColor(NSColor.black.cgColor)
        context.fillPath()

        // 5. Continuous S-Shaped Connecting Ribbon between MacBook and Phone
        let ribbonPath = CGMutablePath()
        ribbonPath.move(to: CGPoint(x: 5.4, y: 9.6))
        ribbonPath.addCurve(
            to: CGPoint(x: 12.4, y: 10.0),
            control1: CGPoint(x: 7.6, y: 12.6),
            control2: CGPoint(x: 10.4, y: 11.8)
        )
        ribbonPath.addCurve(
            to: CGPoint(x: 17.6, y: 9.2),
            control1: CGPoint(x: 14.3, y: 8.4),
            control2: CGPoint(x: 16.0, y: 8.1)
        )

        switch state {
        case .connected:
            context.addPath(ribbonPath)
            context.setLineWidth(1.65)
            context.setStrokeColor(NSColor.black.cgColor)
            context.strokePath()

        case let .connecting(pulse):
            let dashes: [CGFloat] = [2.4, 1.6]
            context.saveGState()
            context.setLineDash(phase: 0, lengths: dashes)
            context.addPath(ribbonPath)
            context.setLineWidth(1.5)
            let alpha: CGFloat = pulse ? 0.92 : 0.25
            context.setStrokeColor(NSColor.black.withAlphaComponent(alpha).cgColor)
            context.strokePath()
            context.restoreGState()

        case .disconnected:
            // Device outlines remain clean; connecting ribbon hidden
            break

        case .error:
            // Restrained error indicator at top-right of icon
            context.addArc(center: CGPoint(x: 19.2, y: 15.2), radius: 1.6, startAngle: 0, endAngle: .pi * 2, clockwise: true)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
        }
        return true
    }
    image.isTemplate = true
    return image
}

public func makeMenuBarIcon(connected: Bool) -> NSImage {
    makeMenuBarIcon(state: connected ? .connected : .disconnected)
}

