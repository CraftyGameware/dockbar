// Reserve.swift — macOS only reserves screen space for its own Dock, so this
// keeps windows from running underneath the taskbars by trimming the height of
// any standard window whose bottom edge dips into a bar.

import AppKit
import ApplicationServices

var reserver: SpaceReserver?

final class SpaceReserver {
    private let queue = DispatchQueue(label: "dockbar.reserve", qos: .utility)
    private var timer: Timer?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.enforce()
        }
    }

    /// Call after a mouse release: windows may still be animating (zoom, tiling).
    func enforceSoon() {
        for delay in [0.15, 0.5, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.enforce() }
        }
    }

    func enforce() {
        guard AXIsProcessTrusted(), NSEvent.pressedMouseButtons == 0 else { return }
        let screens = NSScreen.screens.map { cgRect(fromAppKit: $0.frame) }
        let height = barHeight
        let me = getpid()

        queue.async {
            let apps = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isHidden && !$0.isTerminated
            }
            for app in apps {
                let ax = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(ax, 0.1)
                guard let windows = axAttr(ax, kAXWindowsAttribute) as? [AXUIElement] else { continue }
                for window in windows {
                    SpaceReserver.clamp(window, screens: screens, barHeight: height)
                }
            }
        }
    }

    private static func clamp(_ window: AXUIElement, screens: [CGRect], barHeight: CGFloat) {
        guard axString(window, kAXSubroleAttribute) == kAXStandardWindowSubrole else { return }
        if let fullScreen = axAttr(window, "AXFullScreen") as? Bool, fullScreen { return }
        if let minimized = axAttr(window, kAXMinimizedAttribute) as? Bool, minimized { return }
        guard let frame = axFrame(window) else { return }

        // Only windows whose top is clear of the bar but whose bottom dips into it (every display has a bar).
        guard let screen = screens.first(where: { $0.contains(CGPoint(x: frame.midX, y: frame.minY + 1)) }) else { return }
        let barTop = screen.maxY - barHeight
        guard frame.maxY > barTop + 1, frame.minY < barTop - 120 else { return }

        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &settable) == .success,
              settable.boolValue else { return }

        var newSize = CGSize(width: frame.width, height: barTop - frame.minY)
        if let value = AXValueCreate(.cgSize, &newSize) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
    }
}
