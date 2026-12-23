import AppKit
import IOKit.ps

/// Width of the black area on each side of the notch.
let wingWidth: CGFloat = 56
/// Opacity of the whole strip, text included (0 to 1).
let stripOpacity: CGFloat = 0.65

func batteryText() -> String {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
    for source in sources {
        guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let current = d[kIOPSCurrentCapacityKey] as? Int,
              let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
        return "\(Int((Double(current) / Double(max) * 100).rounded()))%"
    }
    return "--%"
}

final class NotchView: NSView {
    var time = "" { didSet { needsDisplay = true } }
    var battery = "" { didSet { needsDisplay = true } }

    var onHover: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover?() }

    override func draw(_ dirtyRect: NSRect) {
        // Square on top, rounded at the bottom, to match the notch.
        let radius: CGFloat = 10
        let shape = bounds.insetBy(dx: 0, dy: -radius).offsetBy(dx: 0, dy: radius)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()

        drawCentered(time, inWingAt: 0)
        drawCentered(battery, inWingAt: bounds.width - wingWidth)
    }

    private func drawCentered(_ text: String, inWingAt x: CGFloat) {
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        let size = string.size()
        string.draw(at: NSPoint(x: x + (wingWidth - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

final class NotchPanel: NSPanel {
    // Let the panel sit over the menu bar instead of being pushed below it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let view = NotchView()
    private let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
    private var timer: Timer?
    private var hoverTimer: Timer?
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Notch Clock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        view.menu = menu // shown on right-click (hold Option to stop the strip hiding)
        view.onHover = { [weak self] in self?.hideWhileHovered() }

        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.alphaValue = stripOpacity
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(positionPanel),
                           name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(restartClock), name: .NSSystemClockDidChange, object: nil)
        center.addObserver(self, selector: #selector(restartClock), name: .NSSystemTimeZoneDidChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(restartClock), name: NSWorkspace.didWakeNotification, object: nil)

        // macOS calls this whenever the battery state changes.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            Unmanaged<AppDelegate>.fromOpaque(context!).takeUnretainedValue().updateBattery()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }

        updateBattery()
        restartClock()
        positionPanel()
    }

    /// Hides and lets clicks through until the pointer leaves. Holding Option keeps the strip visible.
    private func hideWhileHovered() {
        guard hoverTimer == nil, !NSEvent.modifierFlags.contains(.option) else { return }
        panel.ignoresMouseEvents = true
        fade(to: 0)
        // A click-through window gets no mouse events, so check the pointer until it leaves.
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, !self.panel.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) else { return }
            self.hoverTimer?.invalidate()
            self.hoverTimer = nil
            self.panel.ignoresMouseEvents = false
            self.view.updateTrackingAreas()
            self.fade(to: stripOpacity)
        }
        RunLoop.main.add(t, forMode: .common)
        hoverTimer = t
    }

    private func fade(to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = alpha
        }
    }

    private func updateBattery() { view.battery = batteryText() }

    /// Updates now, then exactly on each minute boundary.
    @objc private func restartClock() {
        NSTimeZone.resetSystemTimeZone()
        view.time = formatter.string(from: Date())
        updateBattery()
        timer?.invalidate()
        let nextMinute = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 60).rounded(.down) * 60 + 60)
        let t = Timer(fire: nextMinute, interval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.view.time = self.formatter.string(from: Date())
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Wraps the notch; hides when no notched screen is active (e.g. lid closed).
    @objc private func positionPanel() {
        for screen in NSScreen.screens {
            guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { continue }
            panel.setFrame(NSRect(x: left.maxX - wingWidth, y: left.minY,
                                  width: right.minX - left.maxX + wingWidth * 2, height: left.height), display: true)
            panel.orderFrontRegardless()
            return
        }
        panel.orderOut(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // no Dock icon
app.run()
