// dockbar — a Windows-style taskbar for macOS. The yellow traffic-light button hides a window
// with a scale-and-fade animation toward its icon in the bar (Option-click keeps the normal
// minimize). Commands: `dockbar run`, `dockbar install [--hide-dock]`, `dockbar uninstall`;
// see the usage text below.

import AppKit
import ApplicationServices
import ScreenCaptureKit

// MARK: - Options

struct Options {
    var duration: Double = 0.22
    var animate = true
    var hideDock = false
    var showBar = true
    var reserveSpace = true
}

var options = Options()
let agentLabel = "dev.dockbar.agent"
let version = "0.1.0"

// MARK: - Small helpers

@discardableResult
func runTool(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return (-1, "\(error)") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let text = String(data: data, encoding: .utf8) ?? ""
    return (p.terminationStatus, text.trimmingCharacters(in: .whitespacesAndNewlines))
}

func log(_ message: String) {
    print("dockbar: \(message)")
}

// MARK: - Accessibility helpers

func axAttr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &ref) == .success else { return nil }
    return ref
}

func axString(_ el: AXUIElement, _ name: String) -> String? {
    return axAttr(el, name) as? String
}

func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    return (axAttr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

/// Frame in global "CG" coordinates (origin top-left of the primary display).
func axFrame(_ el: AXUIElement) -> CGRect? {
    guard let posRef = axAttr(el, kAXPositionAttribute),
          let sizeRef = axAttr(el, kAXSizeAttribute),
          CFGetTypeID(posRef) == AXValueGetTypeID(),
          CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }
    var p = CGPoint.zero
    var s = CGSize.zero
    guard AXValueGetValue(posRef as! AXValue, .cgPoint, &p),
          AXValueGetValue(sizeRef as! AXValue, .cgSize, &s) else { return nil }
    return CGRect(origin: p, size: s)
}

// MARK: - Screen geometry

func primaryHeight() -> CGFloat {
    return NSScreen.screens.first?.frame.height ?? 0
}

/// AppKit (bottom-left origin) rect -> CG (top-left origin) rect.
func cgRect(fromAppKit r: NSRect) -> CGRect {
    return CGRect(x: r.minX, y: primaryHeight() - r.maxY, width: r.width, height: r.height)
}

/// CG rect -> AppKit rect.
func appKitRect(fromCG r: CGRect) -> NSRect {
    return NSRect(x: r.minX, y: primaryHeight() - r.maxY, width: r.width, height: r.height)
}

func screenFrameCG(containing point: CGPoint) -> CGRect {
    for screen in NSScreen.screens {
        let f = cgRect(fromAppKit: screen.frame)
        if f.contains(point) { return f }
    }
    return cgRect(fromAppKit: NSScreen.screens.first?.frame ?? .zero)
}

// MARK: - Window lookup and capture

/// Finds the CGWindowID of the on-screen window for `pid` whose bounds best match `frame`.
func windowID(pid: pid_t, near frame: CGRect) -> CGWindowID? {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                kCGNullWindowID) as? [[String: Any]] else { return nil }
    var best: (id: CGWindowID, score: CGFloat)?
    for info in list {
        guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
              let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { continue }
        let score = abs(bounds.minX - frame.minX) + abs(bounds.minY - frame.minY)
                  + abs(bounds.width - frame.width) + abs(bounds.height - frame.height)
        if best == nil || score < best!.score { best = (number, score) }
    }
    if let b = best, b.score < 16 { return b.id }
    return nil
}

func captureWindow(id: CGWindowID, size: CGSize, completion: @escaping (CGImage?) -> Void) {
    Task {
        var result: CGImage?
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            if let w = content.windows.first(where: { $0.windowID == id }) {
                let filter = SCContentFilter(desktopIndependentWindow: w)
                let config = SCStreamConfiguration()
                let scale = NSScreen.main?.backingScaleFactor ?? 2
                config.width = max(1, Int(w.frame.width * scale))
                config.height = max(1, Int(w.frame.height * scale))
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                result = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            }
        } catch {
            log("capture error: \(error)")
            result = nil
        }
        let final = result
        await MainActor.run { completion(final) }
    }
}

// MARK: - Where the window should fly to

/// The app's icon rect in the real Dock (CG coordinates), if the Dock exposes it.
func dockIconRect(for app: NSRunningApplication) -> CGRect? {
    guard let name = app.localizedName,
          let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
    else { return nil }
    let root = AXUIElementCreateApplication(dock.processIdentifier)
    for list in axChildren(root) where axString(list, kAXRoleAttribute) == kAXListRole {
        for item in axChildren(list) where axString(item, kAXTitleAttribute) == name {
            return axFrame(item)
        }
    }
    return nil
}

/// Where a window's animation lands (CG coordinates): its app's icon in the bar on that window's display.
func animationTarget(for app: NSRunningApplication, windowFrame: CGRect) -> CGRect {
    let screen = screenFrameCG(containing: CGPoint(x: windowFrame.midX, y: windowFrame.midY))
    var center = CGPoint(x: screen.midX, y: screen.maxY - 24)
    if let barIcon = bar(containing: CGPoint(x: windowFrame.midX, y: windowFrame.midY))?.iconRectCG(for: app) {
        center = CGPoint(x: barIcon.midX, y: barIcon.midY)
    } else if let icon = dockIconRect(for: app), screen.contains(CGPoint(x: icon.midX, y: icon.midY)) {
        center = CGPoint(x: icon.midX, y: icon.midY)
    }
    center.x = min(max(center.x, screen.minX + 24), screen.maxX - 24)
    center.y = min(max(center.y, screen.minY + 24), screen.maxY - 24)
    return CGRect(x: center.x - 24, y: center.y - 24, width: 48, height: 48)
}

// MARK: - Animation

/// Calls `then` once the window server lists `win` as on screen (plus a tiny paint margin).
func waitUntilOnScreen(_ win: NSWindow, timeout: TimeInterval = 0.3, then: @escaping () -> Void) {
    let id = CGWindowID(win.windowNumber)
    let deadline = Date().addingTimeInterval(timeout)
    func poll() {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let visible = list.contains { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }
        if visible || Date() > deadline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: then)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { poll() }
        }
    }
    poll()
}

func playHideAnimation(image: CGImage, from start: CGRect, to end: CGRect,
                       duration: TimeInterval, hideReal: @escaping (@escaping () -> Void) -> Void) {
    beginAnimating()
    let overlay = makeOverlay(near: start)
    let layer = makeSnapshotLayer(image, frame: overlay.local(start))
    overlay.root.addSublayer(layer)
    overlay.window.orderFrontRegardless()

    // 1. overlay is on screen, exactly covering the real window.
    waitUntilOnScreen(overlay.window) {
        // 2. hide the real app while the snapshot sits still; 3. only then shrink the snapshot.
        hideReal {
            animateLayer(layer, toFrame: overlay.local(end), opacity: 0, duration: duration, timing: .easeIn) {
                overlay.window.orderOut(nil)
                endAnimating()
            }
        }
    }
}

func sendCommandH(to pid: pid_t) {
    guard let source = CGEventSource(stateID: .hidSystemState) else { return }
    for keyDown in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: 4, keyDown: keyDown)
        event?.flags = .maskCommand
        event?.postToPid(pid)
    }
}

/// Hides an app. NSRunningApplication.hide() is ignored by some apps (Safari, System Settings
/// have done it), so if the app is still visible shortly after, post Cmd+H straight to it.
func hideRobustly(_ app: NSRunningApplication, completion: (() -> Void)? = nil) {
    let name = app.localizedName ?? "pid \(app.processIdentifier)"
    DispatchQueue.global(qos: .userInteractive).async {
        _ = app.hide()
        Thread.sleep(forTimeInterval: 0.04)
        if !app.isHidden {
            log("hide() on \(name) did not take; sending Cmd+H")
            sendCommandH(to: app.processIdentifier)
            let deadline = Date().addingTimeInterval(0.5)
            while !app.isHidden && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        }
        // let the window server actually drop the windows before the snapshot starts moving
        Thread.sleep(forTimeInterval: 0.03)
        if let completion = completion { DispatchQueue.main.async(execute: completion) }
    }
}

/// A yellow-button press that was swallowed on mouse-down and is acted on at mouse-up.
struct PendingPress {
    let pid: pid_t
    let window: AXUIElement?
}

/// Animation target for one window: its own taskbar button, else the app's first button.
func windowTarget(for app: NSRunningApplication, wid: CGWindowID, windowFrame: CGRect) -> CGRect {
    if let r = bar(containing: CGPoint(x: windowFrame.midX, y: windowFrame.midY))?.iconRectCG(forWindowID: wid) {
        let screen = screenFrameCG(containing: CGPoint(x: windowFrame.midX, y: windowFrame.midY))
        var c = CGPoint(x: r.midX, y: r.midY)
        c.x = min(max(c.x, screen.minX + 24), screen.maxX - 24)
        c.y = min(max(c.y, screen.minY + 24), screen.maxY - 24)
        return CGRect(x: c.x - 24, y: c.y - 24, width: 48, height: 48)
    }
    return animationTarget(for: app, windowFrame: windowFrame)
}

/// Yellow button (or a click on the front window's taskbar button): parks ONLY that window.
func hideApp(_ press: PendingPress) {
    guard let app = NSRunningApplication(processIdentifier: press.pid) else { return }
    let name = app.localizedName ?? "pid \(press.pid)"

    guard let window = press.window, let frame = axFrame(window) else {
        log("no window to park for \(name); hiding the whole app instead")
        hideRobustly(app)
        return
    }
    guard let wid = windowID(pid: press.pid, near: frame) else {
        log("no matching on-screen window id for \(name) frame \(frame); hiding the whole app instead")
        hideRobustly(app)
        return
    }
    let title = axString(window, kAXTitleAttribute) ?? ""

    // Moves the window to the corner, hands focus to the next window, then calls `done`.
    let parkNow: (@escaping () -> Void) -> Void = { done in
        _ = parkWindowElement(window, pid: press.pid, wid: wid, title: title, frame: frame)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            focusNextWindow(excluding: wid)
            windowTracker.poll()
            done()
        }
    }

    guard options.animate, CGPreflightScreenCaptureAccess() else {
        log("parking \(name) window without animation (Screen Recording not granted or animation off)")
        parkNow {}
        return
    }
    captureWindow(id: wid, size: frame.size) { image in
        guard let image = image else {
            log("ScreenCaptureKit returned no image for window \(wid); parking without animation")
            parkNow {}
            return
        }
        let target = windowTarget(for: app, wid: wid, windowFrame: frame)
        taskbar?.lastSnapshots[wid] = (image: image, frame: frame)
        playHideAnimation(image: image, from: frame, to: target, duration: options.duration, hideReal: parkNow)
    }
}

// MARK: - Event tap

let systemWide = AXUIElementCreateSystemWide()
var eventTap: CFMachPort?
var pendingPress: PendingPress?

func minimizeButtonPress(at point: CGPoint) -> PendingPress? {
    var found: AXUIElement?
    guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &found) == .success,
          let button = found else { return nil }
    guard axString(button, kAXSubroleAttribute) == kAXMinimizeButtonSubrole else { return nil }
    if let enabled = axAttr(button, kAXEnabledAttribute) as? Bool, !enabled { return nil }

    var pid: pid_t = 0
    AXUIElementGetPid(button, &pid)
    if pid == getpid() { return nil }

    var window: AXUIElement?
    if let ref = axAttr(button, kAXWindowAttribute), CFGetTypeID(ref) == AXUIElementGetTypeID() {
        window = (ref as! AXUIElement)
    }
    return PendingPress(pid: pid, window: window)
}

/// Where the mouse is while the button is held, as the event tap sees it (CG coordinates, top-left origin).
/// Icon dragging reads this because the normal drag events and mouse position can go stale.
var tapDragLocation: CGPoint?
/// While an icon is being dragged, called for every mouse movement (AppKit coordinates) so it follows smoothly.
var tapDragHook: ((NSPoint) -> Void)?

let tapCallback: CGEventTapCallBack = { _, type, event, _ in
    // Safety: never touch events if the permission is gone; the watchdog removes the tap.
    guard AXIsProcessTrusted() else { return Unmanaged.passUnretained(event) }

    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)

    case .leftMouseDragged:
        tapDragLocation = event.location
        if let hook = tapDragHook {
            let height = NSScreen.screens.first?.frame.height ?? 0
            hook(NSPoint(x: event.location.x, y: height - event.location.y))
        }
        return Unmanaged.passUnretained(event)

    case .leftMouseDown:
        // Option-click keeps the normal minimize behavior.
        if event.flags.contains(.maskAlternate) { return Unmanaged.passUnretained(event) }
        if let press = minimizeButtonPress(at: event.location) {
            pendingPress = press
            return nil // swallow the press; the action happens on release
        }
        return Unmanaged.passUnretained(event)

    case .leftMouseUp:
        if reserver != nil { DispatchQueue.main.async { reserver?.enforceSoon() } }
        if let press = pendingPress {
            pendingPress = nil
            DispatchQueue.main.async { hideApp(press) }
            return nil
        }
        return Unmanaged.passUnretained(event)

    default:
        return Unmanaged.passUnretained(event)
    }
}

func removeTap() {
    if let tap = eventTap {
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
    }
    eventTap = nil
    pendingPress = nil
}

func installTap() -> Bool {
    let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
        | (1 << CGEventType.leftMouseDragged.rawValue)
    guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                      place: .headInsertEventTap,
                                      options: .defaultTap,
                                      eventsOfInterest: CGEventMask(mask),
                                      callback: tapCallback,
                                      userInfo: nil) else { return false }
    eventTap = tap
    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
}

// MARK: - run

func runAgent() {
    setvbuf(stdout, nil, _IOLBF, 0)
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    AXUIElementSetMessagingTimeout(systemWide, 0.15)
    if options.showBar {
        syncBars()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { _ in syncBars() }
        desktopTrash = DesktopTrash()
        if options.reserveSpace {
            reserver = SpaceReserver()
            reserver?.start()
        }
    }

    installTerminationHandlers()
    windowTracker.onChange = { refreshAllBars() }
    windowTracker.start()
    let prompt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(prompt)
    if options.animate && !CGPreflightScreenCaptureAccess() {
        _ = CGRequestScreenCaptureAccess()
        log("Screen Recording not granted yet; hiding will work without the animation until it is.")
    }

    // Watchdog: installs the tap once permission exists, and removes it the moment
    // permission disappears so mouse clicks can never get stuck behind a dead tap.
    var warned = false
    var strayChecked = false
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
        let trusted = AXIsProcessTrusted()
        if trusted && !strayChecked {
            strayChecked = true
            restoreStrayParkedWindows()
        }
        if eventTap == nil {
            if trusted, installTap() {
                warned = false
                log("active — yellow button hides apps (Option-click to minimize). duration=\(options.duration) animate=\(options.animate)")
            } else if !warned {
                warned = true
                log("waiting for Accessibility permission for this binary (System Settings > Privacy & Security > Device Control and Data Access).")
            }
        } else if !trusted {
            removeTap()
            warned = true
            log("Accessibility permission lost: event tap removed, clicks pass through normally until it is granted again.")
        }
    }
    app.run()
}

// MARK: - Dock settings (install --hide-dock)

let stateDir = NSHomeDirectory() + "/Library/Application Support/dockbar"
let backupFile = stateDir + "/dock-original.json"
let dockKeys = ["autohide", "autohide-delay"]

func applyDockHiding() {
    try? FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
    if !FileManager.default.fileExists(atPath: backupFile) {
        var saved: [String: String] = [:]
        for key in dockKeys {
            let r = runTool("/usr/bin/defaults", ["read", "com.apple.dock", key])
            if r.status == 0 { saved[key] = r.output }
        }
        runTool("/usr/bin/defaults", ["export", "com.apple.dock", stateDir + "/dock-full-backup.plist"])
        if let data = try? JSONSerialization.data(withJSONObject: saved, options: [.prettyPrinted]) {
            FileManager.default.createFile(atPath: backupFile, contents: data)
        }
    }
    runTool("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", "true"])
    runTool("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
    runTool("/usr/bin/killall", ["Dock"])
    log("Dock set to auto-hide with a 1000 s reveal delay. Cmd+Option+D still toggles it.")
}

func restoreDock() {
    guard let data = FileManager.default.contents(atPath: backupFile),
          let saved = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return }
    for key in dockKeys {
        if let value = saved[key] {
            if key == "autohide" {
                runTool("/usr/bin/defaults", ["write", "com.apple.dock", key, "-bool", value == "1" ? "true" : "false"])
            } else {
                runTool("/usr/bin/defaults", ["write", "com.apple.dock", key, "-float", value])
            }
        } else {
            runTool("/usr/bin/defaults", ["delete", "com.apple.dock", key])
        }
    }
    runTool("/usr/bin/killall", ["Dock"])
    try? FileManager.default.removeItem(atPath: backupFile)
    log("Dock settings restored.")
}

// MARK: - install / uninstall

func installAgent() {
    guard let exe = Bundle.main.executablePath else {
        log("could not work out where this binary lives"); exit(1)
    }
    let agentsDir = NSHomeDirectory() + "/Library/LaunchAgents"
    let plistPath = agentsDir + "/\(agentLabel).plist"
    try? FileManager.default.createDirectory(atPath: agentsDir, withIntermediateDirectories: true)

    var programArguments = [exe, "run", "--duration", String(options.duration)]
    if !options.animate { programArguments.append("--no-animation") }
    if !options.showBar { programArguments.append("--no-taskbar") }
    if !options.reserveSpace { programArguments.append("--no-reserve") }
    let plist: [String: Any] = [
        "Label": agentLabel,
        "ProgramArguments": programArguments,
        "RunAtLoad": true,
        "KeepAlive": true,
        "StandardOutPath": "/tmp/dockbar.log",
        "StandardErrorPath": "/tmp/dockbar.log",
    ]
    do {
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: plistPath))
    } catch {
        log("could not write \(plistPath): \(error)"); exit(1)
    }

    if options.hideDock { applyDockHiding() }

    let domain = "gui/\(getuid())"
    runTool("/bin/launchctl", ["bootout", "\(domain)/\(agentLabel)"])
    let r = runTool("/bin/launchctl", ["bootstrap", domain, plistPath])
    if r.status == 0 {
        log("installed and started. Log: /tmp/dockbar.log")
        log("If the log says it is waiting for Accessibility, add \(exe) in System Settings > Privacy & Security > Device Control and Data Access (and Screen & System Audio Recording for the animation).")
    } else {
        log("launchctl bootstrap failed: \(r.output)")
    }
}

func uninstallAgent() {
    let domain = "gui/\(getuid())"
    runTool("/bin/launchctl", ["bootout", "\(domain)/\(agentLabel)"])
    let plistPath = NSHomeDirectory() + "/Library/LaunchAgents/\(agentLabel).plist"
    try? FileManager.default.removeItem(atPath: plistPath)
    restoreDock()
    log("uninstalled.")
}

// MARK: - Command line

func printHelp() {
    print("""
    dockbar \(version)

      dockbar run        [--duration 0.22] [--no-animation] [--no-taskbar] [--no-reserve]
      dockbar install    [--hide-dock] [--duration 0.22] [--no-animation] [--no-taskbar] [--no-reserve]
      dockbar uninstall

    Yellow traffic-light button hides the app with a scale-and-fade animation.
    Option-click the yellow button for the normal minimize.
    """)
}

var argv = Array(CommandLine.arguments.dropFirst())
let command = argv.isEmpty ? "help" : argv.removeFirst()

var i = 0
while i < argv.count {
    switch argv[i] {
    case "--duration":
        if i + 1 < argv.count, let d = Double(argv[i + 1]) { options.duration = d; i += 1 }
    case "--no-animation":
        options.animate = false
    case "--hide-dock":
        options.hideDock = true
    case "--no-taskbar":
        options.showBar = false
    case "--no-reserve":
        options.reserveSpace = false
    case "--opacity":
        i += 1      // accepted and ignored: older LaunchAgent files still pass it
    default:
        break
    }
    i += 1
}

switch command {
case "run":
    runAgent()
case "install":
    installAgent()
case "uninstall":
    uninstallAgent()
case "--version", "version":
    print(version)
default:
    printHelp()
}
