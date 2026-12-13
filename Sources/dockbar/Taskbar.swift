// Taskbar.swift — a full-width bar along the bottom of every display: a menu button, the Finder
// folder, your kept apps, then anything else running, plus a clock and a light/dark switch.

import AppKit
import ApplicationServices
import UniformTypeIdentifiers

var barHeight: CGFloat { return settings.barHeight }

// The menu button's optional label scales with the icon size.
func menuLabelText() -> String {
    return String(settings.menuText.trimmingCharacters(in: .whitespaces).prefix(12))
}

func menuLabelFont() -> NSFont {
    return NSFont.systemFont(ofSize: max(11, CGFloat(settings.iconSize) * 0.52), weight: .semibold)
}

func menuLabelColor() -> NSColor {
    switch settings.menuTextColor {
    case "light": return NSColor.white
    case "dark": return NSColor(white: 0.1, alpha: 1)
    case "custom":
        return NSColor(srgbRed: CGFloat(settings.menuColorR), green: CGFloat(settings.menuColorG),
                       blue: CGFloat(settings.menuColorB), alpha: 1)
    default: return NSColor.labelColor
    }
}

/// Geometry of the menu button when it has a label: tight on the left, roomier on the right.
func menuLayout() -> (iconX: CGFloat, textX: CGFloat, boxMaxX: CGFloat, width: CGFloat) {
    let pad = CGFloat(settings.boxPadding)
    let iconX = 2 + max(pad - 1, 1)
    let textX = iconX + CGFloat(settings.iconSize) + 7
    let boxMaxX = textX + menuLabelWidth() + pad + 9
    return (iconX, textX, boxMaxX, boxMaxX + 2)
}

func menuLabelWidth() -> CGFloat {
    let text = menuLabelText()
    if text.isEmpty { return 0 }
    return ceil((text as NSString).size(withAttributes: [.font: menuLabelFont()]).width)
}
var buttonWidth: CGFloat { return CGFloat(settings.iconSize) + 10 }
let buttonSpacing: CGFloat = 0

/// One bar per display; `taskbar` is the one on the main display.
var taskbar: Taskbar?
var taskbars: [Taskbar] = []
var sharedSnapshots: [CGWindowID: (image: CGImage, frame: CGRect)] = [:]
let pinnedChangedNotification = Notification.Name("dockbar.pinnedChanged")

extension NSScreen {
    var displayID: CGDirectDisplayID {
        return (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

func refreshAllBars() {
    for bar in taskbars { bar.refresh() }
}

/// The bar on the display that contains this point (CG coordinates), else the main display's bar.
func bar(containing point: CGPoint) -> Taskbar? {
    for bar in taskbars {
        if let screen = NSScreen.screens.first(where: { $0.displayID == bar.screenID }),
           cgRect(fromAppKit: screen.frame).contains(point) { return bar }
    }
    return taskbar
}

/// Makes sure every connected display has exactly one bar.
func syncBars() {
    let screens = NSScreen.screens
    taskbars.removeAll { bar in
        if screens.contains(where: { $0.displayID == bar.screenID }) { return false }
        bar.close()
        return true
    }
    for screen in screens where !taskbars.contains(where: { $0.screenID == screen.displayID }) {
        taskbars.append(Taskbar(screen: screen))
    }
    let mainID = screens.first?.displayID
    taskbars.sort { a, b in a.screenID == mainID && b.screenID != mainID }
    taskbar = taskbars.first
    for bar in taskbars { bar.reposition() }
}

// MARK: - Items

struct BarItem {
    let key: String
    let name: String
    let url: URL?
    let icon: NSImage
    let app: NSRunningApplication?
    let windows: [TrackedWindow]  // every standard window of the app, including parked ones
    let pinned: Bool
    let active: Bool
    let dimmed: Bool              // hidden, or every window is parked/minimized
    var isSettings = false        // Dockbar's own settings window, shown while it is open
    var isMenu = false            // the first button: shows the system menu instead of acting as an app
    var lit = false               // draws the box (running app; for Finder: has any window)
    var right = false             // kept in the right-hand group, next to the clock
    var isDrawer = false          // the button that folds the right-hand group away
    var launching = false         // still starting up: the icon bounces
}

/// Pinned apps, read once from the real Dock's preferences.
func loadPinnedAppURLs() -> [URL] {
    let r = runTool("/usr/bin/defaults", ["export", "com.apple.dock", "-"])
    guard r.status == 0,
          let raw = r.output.data(using: .utf8),
          let plist = try? PropertyListSerialization.propertyList(from: raw, options: [], format: nil) as? [String: Any],
          let tiles = plist["persistent-apps"] as? [[String: Any]] else { return [] }
    var urls: [URL] = []
    for tile in tiles {
        guard let tileData = tile["tile-data"] as? [String: Any],
              let fileData = tileData["file-data"] as? [String: Any],
              let s = fileData["_CFURLString"] as? String,
              let url = URL(string: s) else { continue }
        urls.append(url)
    }
    return urls
}

/// Folds the right-hand group into the drawer button, or opens it again, with a short animation.
func foldDrawer(_ collapsed: Bool) {
    guard collapsed != settings.rightCollapsed else { return }
    if collapsed {
        for bar in taskbars { bar.animateDrawerFold() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            settings.rightCollapsed = true
            settings.save()
            for bar in taskbars { bar.finishDrawerFold() }
        }
    } else {
        settings.rightCollapsed = false
        settings.save()
        for bar in taskbars { bar.expandPending = true }
        refreshAllBars()
    }
}

/// The soft rounded highlight drawn behind the Apple logo while the shortcut menu is open.
final class ApplePillView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        (dark ? NSColor.white.withAlphaComponent(0.22) : NSColor.black.withAlphaComponent(0.14)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
}

extension TaskButton {
    /// A scale about the button's centre, whatever anchor point AppKit gave its layer.
    private func centeredScale(_ factor: CGFloat) -> CATransform3D {
        guard let layer = layer else { return CATransform3DIdentity }
        let dx = bounds.width * (0.5 - layer.anchorPoint.x)
        let dy = bounds.height * (0.5 - layer.anchorPoint.y)
        var t = CATransform3DMakeTranslation(dx, dy, 0)
        t = CATransform3DScale(t, factor, factor, 1)
        return CATransform3DTranslate(t, -dx, -dy, 0)
    }

    /// Grows from a speck to full size while fading in.
    func popIn(duration: CFTimeInterval) {
        wantsLayer = true
        guard let layer = layer else { return }
        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = NSValue(caTransform3D: centeredScale(0.05))
        grow.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        grow.duration = duration
        grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(grow, forKey: "pop-in")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = duration
        layer.add(fade, forKey: "pop-in-fade")
    }

    /// Shrinks to a speck while fading out, and stays that way (the button is about to be removed).
    func shrinkAway(duration: CFTimeInterval) {
        wantsLayer = true
        guard let layer = layer else { return }
        let target = centeredScale(0.05)
        let shrink = CABasicAnimation(keyPath: "transform")
        shrink.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
        shrink.toValue = NSValue(caTransform3D: target)
        shrink.duration = duration
        shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
        shrink.fillMode = .forwards
        shrink.isRemovedOnCompletion = false
        layer.add(shrink, forKey: "shrink")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.0
        fade.duration = duration
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "shrink-fade")
    }

    /// Hops up and down, forever, like an app icon in the Dock while it launches.
    /// `phase` is how far into the cycle to start, so a rebuilt button carries on where the old one was.
    func startBounce(phase: CFTimeInterval) {
        wantsLayer = true
        guard let layer = layer else { return }
        let sign: CGFloat = (superview?.isFlipped ?? false) ? -1 : 1
        let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
        hop.values = [0, 6, 0, 3, 0, 0].map { NSNumber(value: Double($0) * Double(sign)) }
        hop.keyTimes = [0, 0.14, 0.28, 0.38, 0.48, 1].map { NSNumber(value: $0) }
        hop.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn),
            CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn),
            CAMediaTimingFunction(name: .linear),
        ]
        hop.duration = 1.2
        hop.repeatCount = .infinity
        hop.timeOffset = phase
        layer.add(hop, forKey: "launch-bounce")
    }
}

// MARK: - Drawer icon

/// The drawer button: a double chevron while the right-hand group is open, a tray while it is folded away.
func drawerIcon(collapsed: Bool) -> NSImage {
    let side = CGFloat(settings.iconSize)
    let name = collapsed ? "tray.full" : "chevron.right.2"
    let scale: CGFloat = collapsed ? 0.55 : 0.4
    return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil),
              let symbol = base.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: side * scale, weight: .semibold))
        else { return true }
        let color = menuLabelColor()
        let tinted = NSImage(size: symbol.size, flipped: false) { r in
            symbol.draw(in: r)
            color.set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: NSRect(x: rect.midX - symbol.size.width / 2, y: rect.midY - symbol.size.height / 2,
                               width: symbol.size.width, height: symbol.size.height))
        return true
    }
}

// MARK: - Pinned apps

func normalizedPath(_ url: URL) -> String {
    var p = url.path
    while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
    return p
}

/// The bar's own list of kept apps. Finder is always first and is not stored in the list.
final class PinnedStore {
    static let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

    private(set) var urls: [URL] = []   // everything except Finder, in order
    private let fileURL: URL
    private let includesFinder: Bool

    /// The main list starts from the real Dock's apps and always shows Finder first;
    /// the right-hand list starts empty and has no Finder.
    init(fileName: String = "pinned.json", seedFromDock: Bool = true, includesFinder: Bool = true) {
        self.includesFinder = includesFinder
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("dockbar")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent(fileName)

        if let data = try? Data(contentsOf: fileURL),
           let paths = try? JSONDecoder().decode([String].self, from: data) {
            urls = paths.map { URL(fileURLWithPath: $0) }
        } else if seedFromDock {
            // First run: start from the apps kept in the real Dock.
            urls = loadPinnedAppURLs().map { URL(fileURLWithPath: normalizedPath($0)) }
            save()
        }
        urls.removeAll { PinnedStore.isFinder($0) }
    }

    static func isFinder(_ url: URL) -> Bool {
        return normalizedPath(url) == normalizedPath(finderURL)
    }

    var all: [URL] { return includesFinder ? [PinnedStore.finderURL] + urls : urls }

    func contains(_ url: URL) -> Bool {
        let p = normalizedPath(url)
        return urls.contains { normalizedPath($0) == p }
    }

    func isPinned(_ url: URL) -> Bool {
        let p = normalizedPath(url)
        return all.contains { normalizedPath($0) == p }
    }

    /// Adds `url` at `index` (in the list without Finder), or moves it there if already kept.
    func place(_ url: URL, at index: Int) {
        guard !PinnedStore.isFinder(url) else { return }
        let target = URL(fileURLWithPath: normalizedPath(url))
        var idx = index
        if let existing = urls.firstIndex(where: { normalizedPath($0) == normalizedPath(target) }) {
            urls.remove(at: existing)
            if existing < idx { idx -= 1 }
        }
        urls.insert(target, at: max(0, min(idx, urls.count)))
        save()
    }

    func remove(_ url: URL) {
        guard contains(url) else { return }
        let p = normalizedPath(url)
        urls.removeAll { normalizedPath($0) == p }
        save()
    }

    func save() {
        defer { NotificationCenter.default.post(name: pinnedChangedNotification, object: nil) }
        if let data = try? JSONEncoder().encode(urls.map { normalizedPath($0) }) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

// MARK: - Folder tile

/// The Finder-windows button: the folder icon on a white rounded tile, shaped and inset like a
/// system app icon so it sits well next to the others. Drawn at whatever size it is shown.
let folderTileIcon: NSImage = {
    let folder = NSWorkspace.shared.icon(for: .folder)
    return NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
        // System app icons leave about 10% empty margin on every side.
        let tile = rect.insetBy(dx: rect.width * 0.098, dy: rect.height * 0.098)
        let radius = tile.width * 0.2237
        let path = NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = rect.width * 0.025
        shadow.shadowOffset = NSSize(width: 0, height: -rect.height * 0.012)
        shadow.set()
        NSColor.white.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGradient(starting: NSColor.white, ending: NSColor(white: 0.90, alpha: 1))?.draw(in: path, angle: -90)
        NSColor.black.withAlphaComponent(0.08).setStroke()
        path.lineWidth = 1
        path.stroke()

        let inner = tile.insetBy(dx: tile.width * 0.15, dy: tile.height * 0.15)
        folder.draw(in: inner, from: .zero, operation: .sourceOver, fraction: 1.0)
        return true
    }
}()

// MARK: - Trash

let trashPath = NSHomeDirectory() + "/.Trash"

/// nil when the Trash can't be read (no permission), so the icon falls back to the system's own.
func readTrashFull() -> Bool? {
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: trashPath) else { return finderTrashFull }
    return names.contains { $0 != ".DS_Store" }
}

func openTrash() {
    NSWorkspace.shared.open(URL(fileURLWithPath: trashPath))
}

// MARK: - System actions

func launchTool(_ path: String, _ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    try? p.run()
}

/// Types a keyboard shortcut system-wide (needs the Accessibility permission dockbar already has).
func sendKeyChord(key: CGKeyCode, flags: CGEventFlags) {
    for down in [true, false] {
        if let e = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down) {
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Applications menu

/// Builders must stay alive while their menus are open (NSMenu.delegate is weak).
var appsMenuDelegates: [AppsMenuBuilder] = []

func smallIcon(forFile path: String) -> NSImage {
    let source = NSWorkspace.shared.icon(forFile: path)
    // Drawn fresh at menu size, so the menu item always has real pixels to show.
    return NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
        source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        return true
    }
}

/// A title with the icon inline in front of the text. NSMenuItem.image is not shown on every macOS,
/// but an icon inside the title always is.
func iconTitle(_ title: String, path: String) -> NSAttributedString {
    let attachment = NSTextAttachment()
    attachment.image = smallIcon(forFile: path)
    attachment.bounds = CGRect(x: 0, y: -4, width: 18, height: 18)
    let result = NSMutableAttributedString(attachment: attachment)
    result.append(NSAttributedString(string: "  " + title))
    return result
}

/// Fills an "Applications" menu when it opens: apps launch, folders become submenus.
final class AppsMenuBuilder: NSObject, NSMenuDelegate {
    let dirs: [URL]
    let depth: Int

    init(dirs: [URL], depth: Int) {
        self.dirs = dirs
        self.depth = depth
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.numberOfItems == 0 else { return }
        var apps: [String: URL] = [:]
        var folders: [String: [URL]] = [:]
        for dir in dirs {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: [.skipsHiddenFiles])) ?? []
            for url in entries {
                if url.pathExtension.lowercased() == "app" {
                    let name = url.deletingPathExtension().lastPathComponent
                    if apps[name] == nil { apps[name] = url }
                } else {
                    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                    if values?.isDirectory == true && values?.isPackage != true && depth < 2 {
                        folders[url.lastPathComponent, default: []].append(url)
                    }
                }
            }
        }
        let names = (Array(apps.keys) + Array(folders.keys).filter { apps[$0] == nil })
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        for name in names {
            if let url = apps[name] {
                let item = makeMenuItem(name) {
                    let cfg = NSWorkspace.OpenConfiguration()
                    cfg.activates = true
                    NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
                }
                item.attributedTitle = iconTitle(name, path: url.path)
                menu.addItem(item)
            } else if let urls = folders[name] {
                let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                let sub = NSMenu(title: name)
                let builder = AppsMenuBuilder(dirs: urls, depth: depth + 1)
                sub.delegate = builder
                appsMenuDelegates.append(builder)
                item.submenu = sub
                item.attributedTitle = iconTitle(name, path: urls[0].path)
                menu.addItem(item)
            }
        }
    }
}

final class PassthroughEffectView: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { return nil }
}

@available(macOS 26.0, *)
final class PassthroughGlassView: NSGlassEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { return nil }
}

final class ClockLabel: NSTextField {
    var onClick: (() -> Void)?

    // A left click is handled here (it presses the shortcut chosen in settings); every other mouse event passes
    // through to the bar, so right-clicking the clock still opens the bar's menu.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard NSApp.currentEvent?.type == .leftMouseDown else { return nil }
        return super.hitTest(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func mouseDown(with event: NSEvent) { onClick?() }
}

/// Show Desktop button beside the clock: pushes every window aside, like the trackpad's spread gesture.
final class ShowDesktopButton: NSView {
    private var hovering = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        toolTip = "Show Desktop"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func mouseDown(with event: NSEvent) { performShowDesktop() }

    override func draw(_ dirtyRect: NSRect) {
        if hovering {
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        let config = NSImage.SymbolConfiguration(pointSize: bounds.height * 0.55, weight: .semibold)
        guard let symbol = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let color = menuLabelColor()
        let tinted = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let s = tinted.size
        tinted.draw(in: NSRect(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2,
                               width: s.width, height: s.height))
    }
}

/// Light/dark mode switch at the right end of the bar: a sun in light mode, a crescent moon in dark mode.
final class ThemeToggle: NSView {
    private var hovering = false

    static var isDark: Bool {
        return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        toolTip = "Switch between light and dark mode"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        launchTool("/usr/bin/osascript", ["-e",
            "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovering {
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        let name = ThemeToggle.isDark ? "moon.fill" : "sun.max.fill"
        let config = NSImage.SymbolConfiguration(pointSize: bounds.height * 0.55, weight: .semibold)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let color = menuLabelColor()
        let tinted = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let s = tinted.size
        tinted.draw(in: NSRect(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2,
                               width: s.width, height: s.height))
    }
}

// MARK: - Menu helper

/// Keeps a closure alive as the target of a menu item.
final class MenuAction: NSObject {
    let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    @objc func fire() { handler() }
}

func makeMenuItem(_ title: String, _ handler: @escaping () -> Void) -> NSMenuItem {
    let action = MenuAction(handler)
    let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: "")
    item.target = action
    item.representedObject = action   // the item keeps the action alive
    return item
}

// MARK: - Button

final class TaskButton: NSView {
    let item: BarItem
    var onClick: ((TaskButton) -> Void)?
    var onRightClick: ((TaskButton, NSEvent) -> Void)?
    var onPressBegan: (() -> Void)?
    var onPressEnded: (() -> Void)?
    private var holding = false
    var onDragBegan: ((TaskButton, NSPoint) -> Void)?
    var onDragMoved: ((TaskButton, NSPoint) -> Void)?
    var onDragDropped: ((TaskButton, NSPoint) -> Void)?
    private var hovering = false
    private var mouseDownPoint: NSPoint?
    private var dragging = false

    init(item: BarItem, frame: NSRect) {
        self.item = item
        super.init(frame: frame)
        toolTip = item.name
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    private func releaseHold() {
        if holding { holding = false; onPressEnded?() }
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        dragging = false
        // Freeze the bar's buttons for the whole press so this view is not rebuilt under the mouse.
        if !holding { holding = true; onPressBegan?() }
        if canDrag { startPolling() }
    }

    /// Finder and the menu button stay in place; every other icon can be dragged.
    private var canDrag: Bool {
        guard !item.isMenu, let url = item.url else { return false }
        return !PinnedStore.isFinder(url)
    }

    // Dragging is tracked by polling the real mouse position instead of waiting for drag events,
    // because drag events can be swallowed by other tools (like the window-drag fix).
    private var pollTimer: Timer?
    private var downScreen = NSPoint.zero

    private func startPolling() {
        stopPolling()
        downScreen = NSEvent.mouseLocation
        tapDragLocation = nil
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Where the mouse is now. The event tap reports every drag movement, so it wins once it has reported;
    /// until then the other sources are compared and the one that moved furthest from the press is used.
    private func mouseNow() -> NSPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        if let t = tapDragLocation { return NSPoint(x: t.x, y: primaryHeight - t.y) }
        func distance(_ p: NSPoint) -> CGFloat { return hypot(p.x - downScreen.x, p.y - downScreen.y) }
        var best = NSEvent.mouseLocation
        if let e = CGEvent(source: nil) {
            let p = NSPoint(x: e.location.x, y: primaryHeight - e.location.y)
            if distance(p) > distance(best) { best = p }
        }
        return best
    }

    private func poll() {
        let location = mouseNow()
        let down = NSEvent.pressedMouseButtons & 1 != 0
        if !dragging {
            if !down { stopPolling(); return }       // a plain click: mouseUp deals with it
            guard hypot(location.x - downScreen.x, location.y - downScreen.y) >= 6 else { return }
            dragging = true
            onDragBegan?(self, location)
            tapDragHook = { [weak self] point in
                guard let self = self else { return }
                self.onDragMoved?(self, point)
            }
        }
        onDragMoved?(self, location)
        if !down {
            tapDragHook = nil
            stopPolling()
            dragging = false
            mouseDownPoint = nil
            onDragDropped?(self, location)
            releaseHold()
        }
    }

    override func mouseUp(with event: NSEvent) {
        stopPolling()
        defer { mouseDownPoint = nil; dragging = false; releaseHold() }
        if dragging {
            tapDragHook = nil
            onDragDropped?(self, mouseNow())
            return
        }
        guard let start = mouseDownPoint else { return }   // a drag already finished this press
        let p = event.locationInWindow
        if hypot(p.x - start.x, p.y - start.y) >= 6 { return }   // a drag that did not start is not a click
        onClick?(self)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(self, event)
    }

    /// The icon's rectangle in this view's coordinates.
    var iconRect: NSRect {
        let size = CGFloat(settings.iconSize)
        // With a label, the icon stays at the left and the text follows it.
        let x = (item.isMenu && menuLabelWidth() > 0) ? menuLayout().iconX : (bounds.width - size) / 2
        return NSRect(x: x, y: (bounds.height - size) / 2, width: size, height: size)
    }

    override func draw(_ dirtyRect: NSRect) {
        let running = item.app != nil
        let hidden = item.dimmed
        let active = item.active

        // A box around every running app: brighter for the focused one, dimmer otherwise.
        var boxAlpha: CGFloat = 0
        let customBorder = settings.borderColorCustom
        if item.lit && (settings.indicatorStyle == "border" || item.isMenu) {
            if customBorder { boxAlpha = (active || item.isMenu) ? 0.40 : 0.16 }
            else { boxAlpha = (active || item.isMenu) ? 0.18 : 0.07 }
        }
        if hovering { boxAlpha += 0.06 }
        if boxAlpha > 0 {
            let boxColor = customBorder
                ? NSColor(srgbRed: CGFloat(settings.borderR), green: CGFloat(settings.borderG),
                          blue: CGFloat(settings.borderB), alpha: 1)
                : NSColor.labelColor
            boxColor.withAlphaComponent(boxAlpha).setFill()
            let pad = CGFloat(settings.boxPadding)
            var box = iconRect.insetBy(dx: -(pad + 1), dy: -pad)
            if item.isMenu && menuLabelWidth() > 0 {
                box = NSRect(x: 2, y: iconRect.minY - pad, width: menuLayout().boxMaxX - 2, height: iconRect.height + 2 * pad)
            }
            box = box.intersection(bounds)
            NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8).fill()
        }

        let fraction: CGFloat = (item.isMenu || item.isDrawer) ? 1.0 : (!running ? 0.75 : (hidden && settings.ghostHidden ? 0.45 : 1.0))
        item.icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: fraction)

        if running && item.lit && !item.isMenu && (settings.indicatorStyle == "dots" || settings.indicatorStyle == "tabs") {
            let color = settings.indicatorColorCustom
                ? NSColor(srgbRed: CGFloat(settings.indicatorR), green: CGFloat(settings.indicatorG),
                          blue: CGFloat(settings.indicatorB), alpha: 1)
                : NSColor.labelColor
            color.withAlphaComponent(active ? 1.0 : 0.65).setFill()
            if settings.indicatorStyle == "dots" {
                NSBezierPath(ovalIn: NSRect(x: bounds.midX - 2, y: 1.5, width: 4, height: 4)).fill()
            } else {
                let w = max(10, iconRect.width * 0.45)
                NSBezierPath(roundedRect: NSRect(x: bounds.midX - w / 2, y: 0.5, width: w, height: 3),
                             xRadius: 1.5, yRadius: 1.5).fill()
            }
        }

        if item.isMenu {
            let text = menuLabelText()
            if !text.isEmpty {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: menuLabelFont(),
                    .foregroundColor: menuLabelColor(),
                ]
                let size = (text as NSString).size(withAttributes: attributes)
                (text as NSString).draw(at: NSPoint(x: menuLayout().textX, y: (bounds.height - size.height) / 2),
                                        withAttributes: attributes)
            }
        }
    }
}

// MARK: - Drop target

/// The bar's content view: accepts apps dragged in from Finder.
final class BarContentView: NSView {
    weak var taskbar: Taskbar?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(makeMenuItem("Dockbar Settings\u{2026}") { settingsController.show() })
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    private func operation(for sender: NSDraggingInfo) -> NSDragOperation {
        return (taskbar?.droppableApps(in: sender.draggingPasteboard).isEmpty ?? true) ? [] : .copy
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { return hover(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { return hover(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { taskbar?.externalDragEnded() }

    /// Reports an app being dragged in, so the icons slide aside to make room.
    private func hover(_ sender: NSDraggingInfo) -> NSDragOperation {
        let op = operation(for: sender)
        if op.isEmpty {
            taskbar?.externalDragEnded()
        } else {
            taskbar?.externalDragMoved(atX: convert(sender.draggingLocation, from: nil).x)
        }
        return op
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let point = convert(sender.draggingLocation, from: nil)
        return taskbar?.handleDrop(sender, atX: point.x) ?? false
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) { taskbar?.externalDragEnded() }
}

// MARK: - Locked panel

/// A panel that refuses to be moved or resized by anyone (the user, other apps
/// through Accessibility, or tools like the drag fix).
final class LockedPanel: NSPanel {
    var lockedFrame: NSRect = .zero

    override var isMovable: Bool {
        get { return false }
        set { }
    }
    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }

    private func pinned(_ requested: NSRect) -> NSRect {
        return lockedFrame == .zero ? requested : lockedFrame
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(pinned(frameRect), display: flag)
    }

    override func setFrame(_ frameRect: NSRect, display displayFlag: Bool, animate animateFlag: Bool) {
        super.setFrame(pinned(frameRect), display: displayFlag, animate: false)
    }

    override func setFrameOrigin(_ point: NSPoint) {
        super.setFrameOrigin(lockedFrame == .zero ? point : lockedFrame.origin)
    }

    override func setFrameTopLeftPoint(_ point: NSPoint) {
        super.setFrameOrigin(lockedFrame == .zero ? point : lockedFrame.origin)
    }
}

// MARK: - Bar

let sharedPinnedStore = PinnedStore()
let sharedRightStore = PinnedStore(fileName: "pinned-right.json", seedFromDock: false, includesFinder: false)

/// The two places a kept app can sit: the main group, or the group next to the clock.
enum BarSide { case left, right }

final class Taskbar {
    let screenID: CGDirectDisplayID
    let panel: LockedPanel
    let pinnedStore = sharedPinnedStore
    let rightStore = sharedRightStore
    var items: [BarItem] = []
    var buttons: [TaskButton] = []
    var lastSnapshots: [CGWindowID: (image: CGImage, frame: CGRect)] {
        get { return sharedSnapshots }
        set { sharedSnapshots = newValue }
    }
    var refreshPending = false
    var expandPending = false          // animate the drawer opening at the next rebuild
    private var folding = false
    private var launchRequests: [String: Date] = [:]   // launched from the bar; the process may not exist yet
    private var launchSeen: [String: Date] = [:]       // first time a running app was seen still launching
    private var lastLaunchSignature = Set<String>()
    private var skipLeaveAnimation = false
    private var slideFrom: [String: NSRect]?
    private var launchTimer: Timer?
    private var clockTimer: Timer?

    /// While > 0 (a menu is open or an icon is being dragged) the buttons must not be rebuilt.
    private var deferRefresh = 0
    private let clockLabel = ClockLabel(labelWithString: "")
    private let themeToggle = ThemeToggle(frame: .zero)
    private let desktopButton = ShowDesktopButton(frame: .zero)
    private let effectView = PassthroughEffectView()
    private var glassView: NSView?   // Liquid Glass backdrop (macOS 26 and later)
    private var clockFormatter = DateFormatter()

    init(screen: NSScreen) {
        screenID = screen.displayID
        let screenFrame = screen.frame
        let frame = NSRect(x: screenFrame.minX, y: screenFrame.minY, width: screenFrame.width, height: barHeight)
        panel = LockedPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.lockedFrame = frame
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        let content = BarContentView(frame: NSRect(origin: .zero, size: frame.size))
        content.taskbar = self
        panel.contentView = content
        effectView.material = .menu
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.frame = content.bounds
        effectView.autoresizingMask = [.width, .height]
        content.addSubview(effectView, positioned: .below, relativeTo: nil)
        if #available(macOS 26.0, *) {
            let glass = PassthroughGlassView()
            glass.frame = content.bounds
            glass.autoresizingMask = [.width, .height]
            glass.cornerRadius = 0
            content.addSubview(glass, positioned: .below, relativeTo: effectView)
            glassView = glass
        }
        applyBackground()
        clockLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        clockLabel.textColor = .labelColor
        clockLabel.alignment = .right
        clockLabel.onClick = { performClockAction() }
        content.addSubview(clockLabel)
        content.addSubview(themeToggle)
        content.addSubview(desktopButton)
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self?.themeToggle.needsDisplay = true
                self?.applySettings()
            }
        }
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.updateClock() }
        launchTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.checkLaunching() }
        configureClock()
        panel.orderFrontRegardless()

        let ws = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
        ]
        for name in names {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
                windowTracker.poll()
            }
        }
        // Belt and braces: if anything still manages to move the panel, snap it back.
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification,
                                               object: panel, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            if self.panel.frame != self.panel.lockedFrame {
                self.panel.setFrame(self.panel.lockedFrame, display: true)
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.reposition() }
        NotificationCenter.default.addObserver(forName: pinnedChangedNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        refresh()
    }

    /// Takes the bar off its display (the display was unplugged).
    func close() {
        clockTimer?.invalidate()
        launchTimer?.invalidate()
        panel.orderOut(nil)
    }

    private func currentScreenFrame() -> NSRect {
        return NSScreen.screens.first(where: { $0.displayID == screenID })?.frame
            ?? NSScreen.screens.first?.frame ?? panel.frame
    }

    private func configureClock() {
        let f = DateFormatter()
        f.locale = Locale.current
        do {
            var dateParts: [String] = []
            switch settings.clockWeekday {
            case "long": dateParts.append("EEEE")
            case "short": dateParts.append("EEE")
            default: break
            }
            switch settings.clockDate {
            case "short": dateParts.append("MMM d")
            case "shortYear": dateParts.append("MMM d, y")
            case "numeric": dateParts.append("M/d")
            case "numericYear": dateParts.append("M/d/y")
            default: break
            }
            var timePart = ""
            if settings.clockShowTime {
                timePart = settings.clock24 ? "HH:mm" : "h:mm"
                if settings.clockSeconds { timePart += ":ss" }
                if !settings.clock24 && settings.clockAMPM { timePart += " a" }
            }
            var pieces: [String] = []
            if !dateParts.isEmpty { pieces.append(dateParts.joined(separator: " ")) }
            if !timePart.isEmpty { pieces.append(timePart) }
            if pieces.isEmpty { pieces = ["h:mm a"] }
            f.dateFormat = pieces.joined(separator: "  ")
        }
        clockFormatter = f
        clockLabel.font = NSFont.systemFont(ofSize: CGFloat(settings.clockSize), weight: .medium)
        clockLabel.textColor = menuLabelColor()      // the clock shares the menu button's text color
        clockLabel.isHidden = settings.clockHidden
        clockLabel.stringValue = ""
        updateClock()
    }

    /// Style and tint go through key-value coding so the code still builds if the SDK names differ.
    private func configureGlass(_ glass: NSView) {
        if glass.responds(to: NSSelectorFromString("setStyle:")) {
            glass.setValue(settings.glassClear ? 1 : 0, forKey: "style")
        }
        if glass.responds(to: NSSelectorFromString("setTintColor:")) {
            if settings.glassTint > 0 {
                let tint = NSColor(srgbRed: CGFloat(settings.glassTintR), green: CGFloat(settings.glassTintG),
                                   blue: CGFloat(settings.glassTintB), alpha: CGFloat(settings.glassTint))
                glass.setValue(tint, forKey: "tintColor")
            } else {
                glass.setValue(nil, forKey: "tintColor")
            }
        }
    }

    private func applyBackground() {
        if settings.matchMenuBar {
            panel.backgroundColor = .clear
            panel.appearance = nil
            let alpha = CGFloat(1 - settings.transparency)
            if let glass = glassView {
                configureGlass(glass)
                glass.isHidden = false
                glass.alphaValue = alpha
                effectView.isHidden = true
            } else {
                effectView.isHidden = false      // older macOS: plain frosted material
                effectView.alphaValue = alpha
            }
        } else {
            effectView.isHidden = true
            glassView?.isHidden = true
            panel.backgroundColor = barBackgroundColor()
            panel.appearance = barAppearance()
        }
    }

    /// Re-applies background, clock and size settings after a change in the settings window.
    func applySettings() {
        applyBackground()
        configureClock()
        reposition()
    }

    private func updateClock() {
        let text = clockFormatter.string(from: Date())
        if clockLabel.stringValue != text {
            clockLabel.stringValue = text
            layoutClock()
        }
    }

    private func layoutClock() {
        // The theme switch is smaller than the buttons but scales with them.
        let side = max(20, (CGFloat(settings.iconSize) * 0.62).rounded())
        let toggleFrame = NSRect(x: panel.frame.width - side - 10, y: (barHeight - side) / 2, width: side, height: side)
        themeToggle.frame = toggleFrame
        themeToggle.needsDisplay = true
        clockLabel.sizeToFit()
        let w = clockLabel.frame.width
        let h = clockLabel.frame.height
        clockLabel.frame = NSRect(x: toggleFrame.minX - w - 8, y: (barHeight - h) / 2, width: w, height: h)
        desktopButton.isHidden = !settings.showDesktopButton
        let clockEdge = clockLabel.isHidden ? toggleFrame.minX : clockLabel.frame.minX
        desktopButton.frame = NSRect(x: clockEdge - side - 6, y: (barHeight - side) / 2, width: side, height: side)
        desktopButton.needsDisplay = true
        // The clock's width changes the room for the right-hand icons (and for centering).
        if !buttons.isEmpty && dragButton == nil && !externalHover && deferRefresh == 0 { applyLayout() }
    }

    func reposition() {
        let screenFrame = currentScreenFrame()
        let newFrame = NSRect(x: screenFrame.minX, y: screenFrame.minY,
                              width: screenFrame.width, height: barHeight)
        panel.lockedFrame = newFrame
        panel.setFrame(newFrame, display: true)
        layoutClock()
        refresh()
    }

    // MARK: items

    private var iconCache: [String: NSImage] = [:]
    private func cachedIcon(for url: URL) -> NSImage {
        let key = normalizedPath(url)
        if let i = iconCache[key] { return i }
        let i = NSWorkspace.shared.icon(forFile: key)
        iconCache[key] = i
        return i
    }

    func currentItems() -> [BarItem] {
        let me = getpid()
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated }
            .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        var used = Set<pid_t>()
        var result: [BarItem] = []

        func add(app: NSRunningApplication?, key: String, name: String, url: URL?, icon: NSImage, pinned: Bool) {
            guard let app = app else {
                var idle = BarItem(key: key, name: name, url: url, icon: icon, app: nil,
                                   windows: [], pinned: pinned, active: false, dimmed: false)
                idle.launching = isLaunching(key: key, app: nil)
                result.append(idle)
                return
            }
            let isFinder = url.map { PinnedStore.isFinder($0) } ?? false
            let windows = app.isHidden ? [] : (windowTracker.byPID[app.processIdentifier] ?? [])
            let allAway = !windows.isEmpty && windows.allSatisfy { $0.parked || $0.minimized }
            let dimmed = app.isHidden || allAway
            var item = BarItem(key: key, name: name, url: url, icon: icon, app: app,
                               windows: windows, pinned: pinned, active: app.isActive && !dimmed, dimmed: dimmed)
            // Finder is always running; only its open windows (even minimized ones) light it up.
            item.lit = isFinder ? !windows.isEmpty : true
            item.launching = isLaunching(key: key, app: app)
            result.append(item)
        }

        var menuItem = BarItem(key: "dockbar-menu", name: "Menu", url: nil,
                               icon: cachedIcon(for: PinnedStore.finderURL), app: nil,
                               windows: [], pinned: false, active: false, dimmed: false)
        menuItem.isMenu = true
        menuItem.lit = true
        result.append(menuItem)

        for url in pinnedStore.all {
            let bundleID = Bundle(url: url)?.bundleIdentifier
            let match = running.first { $0.bundleIdentifier == bundleID && !used.contains($0.processIdentifier) }
            if let m = match { used.insert(m.processIdentifier) }
            let name = FileManager.default.displayName(atPath: normalizedPath(url))
            let isFinder = PinnedStore.isFinder(url)
            add(app: match, key: bundleID ?? normalizedPath(url), name: isFinder ? "Finder" : name, url: url,
                icon: isFinder ? folderTileIcon : cachedIcon(for: url), pinned: true)
        }
        for url in rightStore.urls {
            let bundleID = Bundle(url: url)?.bundleIdentifier
            let match = running.first { $0.bundleIdentifier == bundleID && !used.contains($0.processIdentifier) }
            // Folded drawer: a running app is also shown in the main icon set (added further down as
            // an ordinary running app) so it can be hidden and restored; the drawer menu still lists it.
            if let m = match, !settings.rightCollapsed { used.insert(m.processIdentifier) }
            add(app: match, key: "right-" + (bundleID ?? normalizedPath(url)),
                name: FileManager.default.displayName(atPath: normalizedPath(url)), url: url,
                icon: cachedIcon(for: url), pinned: true)
            result[result.count - 1].right = true
        }
        if !rightStore.urls.isEmpty {
            let collapsed = settings.rightCollapsed
            var drawerItem = BarItem(key: "dockbar-drawer",
                                     name: collapsed ? "Show drawer apps" : "Collapse drawer",
                                     url: nil, icon: drawerIcon(collapsed: collapsed), app: nil,
                                     windows: [], pinned: false, active: false, dimmed: false)
            drawerItem.isDrawer = true
            result.append(drawerItem)
        }
        for app in running where !used.contains(app.processIdentifier) {
            add(app: app, key: app.bundleIdentifier ?? "pid\(app.processIdentifier)",
                name: app.localizedName ?? "App", url: app.bundleURL,
                icon: app.icon ?? NSImage(size: NSSize(width: 32, height: 32)), pinned: false)
        }
        if settingsController.isOpen {
            // Dockbar itself, while its settings window is open. It cannot be kept in the bar.
            var settingsItem = BarItem(key: "dockbar-settings", name: "Dockbar Settings", url: nil,
                                       icon: dockbarAppIcon, app: NSRunningApplication.current,
                                       windows: [], pinned: false, active: settingsController.isKey, dimmed: false)
            settingsItem.isSettings = true
            settingsItem.lit = true
            result.append(settingsItem)
        }
        return result
    }

    func refresh() {
        if animationsRunning > 0 || deferRefresh > 0 { refreshPending = true; return }
        refreshPending = false
        let fresh = currentItems()
        if skipLeaveAnimation {
            skipLeaveAnimation = false
        } else if animateLeaving(fresh: fresh) {
            return                          // quitting apps shrink away first; the bar is rebuilt after
        }
        items = fresh
        let oldKeys = Set(buttons.map { $0.item.key })
        let hadButtons = !buttons.isEmpty
        for b in buttons { b.removeFromSuperview() }
        buttons = []
        for item in items {
            if item.right && settings.rightCollapsed { continue }      // folded into the drawer
            let width = (item.isMenu && menuLabelWidth() > 0) ? menuLayout().width : buttonWidth
            let button = TaskButton(item: item, frame: NSRect(x: 0, y: 0, width: width, height: barHeight))
            button.onClick = { [weak self] b in self?.click(b) }
            button.onRightClick = { [weak self] b, event in self?.showContextMenu(for: b, event: event) }
            button.onPressBegan = { [weak self] in self?.deferRefresh += 1 }
            button.onPressEnded = { [weak self] in self?.endDefer() }
            button.onDragBegan = { [weak self] b, point in self?.beginDrag(b, at: point) }
            button.onDragMoved = { [weak self] _, point in self?.updateDrag(at: point) }
            button.onDragDropped = { [weak self] _, point in self?.endDrag(at: point) }
            panel.contentView?.addSubview(button)
            buttons.append(button)
        }
        applyLayout()
        if let from = slideFrom {
            // Icons to the right of a vanished one slide over instead of jumping.
            slideFrom = nil
            var moves: [(TaskButton, NSRect)] = []
            for b in buttons {
                if let old = from[b.item.key], abs(old.minX - b.frame.minX) > 1, old.size == b.frame.size {
                    moves.append((b, b.frame))
                    b.frame = old
                }
            }
            if !moves.isEmpty {
                deferRefresh += 1
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    for (b, f) in moves { b.animator().frame = f }
                }, completionHandler: { [weak self] in self?.endDefer() })
            }
        }
        if hadButtons {
            for b in buttons where !oldKeys.contains(b.item.key) && !b.item.pinned
                && !b.item.isMenu && !b.item.isSettings && !b.item.isDrawer {
                b.popIn(duration: 0.22)     // a newly launched app grows into place
            }
        }
        for b in buttons where b.item.launching {
            let since = launchRequests[b.item.key] ?? launchSeen[b.item.key] ?? Date()
            b.startBounce(phase: Date().timeIntervalSince(since).truncatingRemainder(dividingBy: 1.2))
        }
        if expandPending {
            expandPending = false
            animateDrawerExpand()
        }
    }

    /// Whether an app is still starting: launched from the bar, or running but not finished launching.
    private func isLaunching(key: String, app: NSRunningApplication?) -> Bool {
        let now = Date()
        if let app = app {
            if app.isFinishedLaunching {
                launchRequests[key] = nil
                launchSeen[key] = nil
                return false
            }
            let since = launchSeen[key] ?? launchRequests[key] ?? now
            launchSeen[key] = since
            return now.timeIntervalSince(since) < 60
        }
        if let asked = launchRequests[key] {
            if now.timeIntervalSince(asked) < 20 { return true }
            launchRequests[key] = nil
        }
        return false
    }

    private func launchSignature() -> Set<String> {
        var set = Set<String>()
        let me = getpid()
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != me && !app.isTerminated && !app.isFinishedLaunching {
            set.insert("pid\(app.processIdentifier)")
        }
        let now = Date()
        for (key, asked) in launchRequests where now.timeIntervalSince(asked) < 20 { set.insert("req-" + key) }
        return set
    }

    /// Rebuilds the bar when an app starts or finishes launching, so its icon starts or stops bouncing.
    private func checkLaunching() {
        let signature = launchSignature()
        guard signature != lastLaunchSignature else { return }
        lastLaunchSignature = signature
        refresh()
    }

    /// Icons of apps that just quit (and are not kept in the bar) shrink away; returns true if any did,
    /// in which case the bar is rebuilt once the animation is over.
    private func animateLeaving(fresh: [BarItem]) -> Bool {
        guard !buttons.isEmpty else { return false }
        let newKeys = Set(fresh.map { $0.key })
        let leaving = buttons.filter { b in
            let i = b.item
            return !i.pinned && !i.isMenu && !i.isSettings && !i.isDrawer && !i.right && !newKeys.contains(i.key)
        }
        guard !leaving.isEmpty else { return false }
        deferRefresh += 1
        for b in leaving { b.shrinkAway(duration: 0.18) }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self = self else { return }
            var frames: [String: NSRect] = [:]
            for b in self.buttons where frames[b.item.key] == nil { frames[b.item.key] = b.frame }
            self.slideFrom = frames
            self.skipLeaveAnimation = true
            self.endDefer()
        }
        return true
    }

    /// Right-hand icons slide out of the drawer button and fade in.
    private func animateDrawerExpand() {
        let rights = buttons.filter { $0.item.right }
        guard !rights.isEmpty, let drawer = buttons.first(where: { $0.item.isDrawer }) else { return }
        let drawerFinal = drawer.frame
        let finals = rights.map { $0.frame }
        let startX = rightEdgeX() - drawer.frame.width + buttonSpacing
        drawer.frame.origin.x = startX
        for b in rights {
            b.alphaValue = 0
            b.frame.origin.x = startX
        }
        deferRefresh += 1
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            drawer.animator().frame = drawerFinal
            for (i, b) in rights.enumerated() {
                b.animator().alphaValue = 1
                b.animator().frame = finals[i]
            }
        }, completionHandler: { [weak self] in self?.endDefer() })
    }

    /// Right-hand icons slide into the drawer button and fade out; the bar is rebuilt once folded.
    func animateDrawerFold() {
        let rights = buttons.filter { $0.item.right }
        guard !folding, !rights.isEmpty, let drawer = buttons.first(where: { $0.item.isDrawer }) else { return }
        folding = true
        deferRefresh += 1
        let foldedX = rightEdgeX() - drawer.frame.width + buttonSpacing
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            drawer.animator().frame = NSRect(x: foldedX, y: 0, width: drawer.frame.width, height: barHeight)
            for b in rights {
                b.animator().alphaValue = 0
                b.animator().frame = NSRect(x: foldedX, y: 0, width: b.frame.width, height: barHeight)
            }
        }, completionHandler: nil)
    }

    func finishDrawerFold() {
        refreshPending = true
        if folding {
            folding = false
            endDefer()                       // releases the hold taken when the fold began
        } else if deferRefresh == 0 {
            refresh()
        }
    }

    private func endDefer() {
        deferRefresh = max(0, deferRefresh - 1)
        if deferRefresh == 0 && animationsRunning == 0 && refreshPending {
            refresh()
        }
    }

    /// Icon rectangle of a button in CG (top-left origin) coordinates.
    private func screenIconRect(for button: TaskButton) -> CGRect {
        let inWindow = button.convert(button.iconRect, to: nil)
        let onScreen = panel.convertToScreen(inWindow)
        return cgRect(fromAppKit: onScreen)
    }

    /// The app's button.
    func iconRectCG(for app: NSRunningApplication) -> CGRect? {
        if let button = buttons.first(where: { $0.item.app?.processIdentifier == app.processIdentifier }) {
            return screenIconRect(for: button)
        }
        // An app folded into the drawer animates to the drawer button.
        if items.contains(where: { $0.right && $0.app?.processIdentifier == app.processIdentifier }),
           let drawer = buttons.first(where: { $0.item.isDrawer }) { return screenIconRect(for: drawer) }
        return nil
    }

    /// The button of the app that owns this window.
    func iconRectCG(forWindowID wid: CGWindowID) -> CGRect? {
        if let button = buttons.first(where: { b in b.item.windows.contains { $0.wid == wid } }) {
            return screenIconRect(for: button)
        }
        if items.contains(where: { $0.right && $0.windows.contains { $0.wid == wid } }),
           let drawer = buttons.first(where: { $0.item.isDrawer }) { return screenIconRect(for: drawer) }
        return nil
    }

    // MARK: clicks

    func click(_ button: TaskButton) {
        let item = button.item
        if item.isMenu { showSystemMenu(for: button); return }
        if item.isSettings { settingsController.show(); return }
        if item.isDrawer {
            if settings.rightCollapsed { showDrawerMenu(for: button) } else { setDrawerCollapsed(true) }
            return
        }
        guard let app = item.app else {
            if let url = item.url {
                launchRequests[item.key] = Date()
                refresh()                       // starts the bounce right away
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
            }
            return
        }
        if app.isHidden {
            reveal(app)
            return
        }
        if item.windows.count > 1 {
            showWindowMenu(for: button)
            return
        }
        guard let w = item.windows.first else {
            if item.url.map({ PinnedStore.isFinder($0) }) ?? false {
                NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()))   // no windows: open one
            } else if !app.isActive {
                reveal(app)
            }
            return
        }
        activate(window: w, of: app, toggle: true)
    }

    /// Restores, raises or (when `toggle` and it is already in front) parks one window.
    func activate(window w: TrackedWindow, of app: NSRunningApplication, toggle: Bool) {
        if w.parked, let wid = w.wid {
            restoreParked(wid: wid, app: app)
        } else if w.minimized {
            AXUIElementSetAttributeValue(w.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            reveal(app)
        } else if toggle, app.isActive, let wid = w.wid, wid == windowTracker.focusedWID {
            hideApp(PendingPress(pid: app.processIdentifier, window: w.element))
        } else {
            raiseElement(w.element)
            bringForward(app)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { windowTracker.poll() }
    }

    func reveal(_ app: NSRunningApplication) {
        bringForward(app)
    }

    /// Brings a parked window back, flying it out of its taskbar button when a snapshot exists.
    func restoreParked(wid: CGWindowID, app: NSRunningApplication) {
        guard let record = parkStore.records[wid] else { return }
        let finish = {
            if let element = unparkWindow(wid: wid) { raiseElement(element) }
            bringForward(app)
            windowTracker.poll()
        }
        guard options.animate,
              let snap = lastSnapshots[wid],
              let icon = iconRectCG(forWindowID: wid) else {
            finish()
            return
        }
        lastSnapshots[wid] = nil
        playShowAnimation(image: snap.image, from: icon, to: record.frame, pid: app.processIdentifier,
                          duration: options.duration, atEnd: finish)
    }

    // MARK: menus

    private func popUp(_ menu: NSMenu, from button: TaskButton) {
        deferRefresh += 1
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 2), in: button)
        endDefer()
    }

    /// Left click on an app with several windows: pick the one to bring back.
    func showWindowMenu(for button: TaskButton) {
        guard let app = button.item.app else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for w in button.item.windows {
            var title = w.title.isEmpty ? "Untitled" : w.title
            if w.parked || w.minimized { title += "  \u{2014}  hidden" }
            let mi = makeMenuItem(title) { [weak self] in self?.activate(window: w, of: app, toggle: false) }
            if app.isActive, let wid = w.wid, wid == windowTracker.focusedWID { mi.state = .on }
            menu.addItem(mi)
        }
        popUp(menu, from: button)
    }

    // MARK: drawer

    func setDrawerCollapsed(_ collapsed: Bool) {
        foldDrawer(collapsed)
    }

    /// Folded drawer: a menu of everything kept in it, with a way to open it again.
    func showDrawerMenu(for button: TaskButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(makeMenuItem("Expand Drawer") { [weak self] in self?.setDrawerCollapsed(false) })
        menu.addItem(NSMenuItem.separator())
        for item in items where item.right {
            menu.addItem(drawerMenuItem(for: item))
        }
        popUp(menu, from: button)
    }

    private func drawerMenuItem(for item: BarItem) -> NSMenuItem {
        let mi: NSMenuItem
        if let app = item.app, !app.isHidden, item.windows.count > 1 {
            mi = NSMenuItem(title: item.name, action: nil, keyEquivalent: "")
            let sub = NSMenu()
            sub.autoenablesItems = false
            for w in item.windows {
                var title = w.title.isEmpty ? "Untitled" : w.title
                if w.parked || w.minimized { title += "  \u{2014}  hidden" }
                sub.addItem(makeMenuItem(title) { [weak self] in self?.activate(window: w, of: app, toggle: false) })
            }
            mi.submenu = sub
        } else {
            mi = makeMenuItem(item.name) { [weak self] in self?.openFromDrawer(item) }
        }
        if let url = item.url { mi.attributedTitle = iconTitle(item.name, path: normalizedPath(url)) }
        if item.app != nil { mi.state = .on }      // running
        return mi
    }

    private func openFromDrawer(_ item: BarItem) {
        guard let app = item.app else {
            if let url = item.url {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
            }
            return
        }
        if app.isHidden { reveal(app); return }
        if let w = item.windows.first {
            activate(window: w, of: app, toggle: false)
        } else {
            reveal(app)
        }
    }

    /// First button: an Apple-menu style list of system actions.
    func showSystemMenu(for button: TaskButton) {
        popUp(systemMenu(), from: button)
    }

    /// Opens the shortcut menu under the Apple logo, with a highlight pill behind the logo while it is open.
    /// `pill` is the logo's highlight rectangle in AppKit screen coordinates.
    func popUpAppleMenu(pill: NSRect) {
        let panel = NSPanel(contentRect: pill, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = ApplePillView(frame: NSRect(origin: .zero, size: pill.size))
        panel.orderFrontRegardless()
        deferRefresh += 1
        appleMenu().popUp(positioning: nil, at: NSPoint(x: pill.minX - 1, y: pill.minY - 8), in: nil)
        endDefer()
        panel.orderOut(nil)
    }

    /// The shortcut menu: quick-access folders and files, a divider, then favorite apps.
    func appleMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func openApp(_ path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }

        var anyQuick = false
        for path in quickAccessStore.paths where FileManager.default.fileExists(atPath: path) {
            let name = FileManager.default.displayName(atPath: path)
            let mi = makeMenuItem(name) { openApp(path) }
            mi.attributedTitle = iconTitle(name, path: path)
            menu.addItem(mi)
            anyQuick = true
        }
        if settings.trashInMenu {
            let mi = makeMenuItem("Trash") { openTrash() }
            mi.attributedTitle = iconTitle("Trash", path: trashPath)
            menu.addItem(mi)
            anyQuick = true
        }
        let favorites = favoriteAppsStore.paths.filter { FileManager.default.fileExists(atPath: $0) }
        if anyQuick && !favorites.isEmpty { menu.addItem(NSMenuItem.separator()) }
        for path in favorites {
            let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
            let mi = makeMenuItem(name) { openApp(path) }
            mi.attributedTitle = iconTitle(name, path: path)
            menu.addItem(mi)
        }
        if !anyQuick && favorites.isEmpty {
            let empty = NSMenuItem(title: "Add items in Dockbar Settings > Apple Menu", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        return menu
    }

    /// The system menu behind the Menu button: About This Mac, Settings, Applications, Force Quit, power items.
    func systemMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func openApp(_ path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }

        menu.addItem(makeMenuItem("About This Mac") {
            if let u = URL(string: "x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension") {
                NSWorkspace.shared.open(u)
            }
        })
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeMenuItem("System Settings\u{2026}") { openApp("/System/Applications/System Settings.app") })
        let appsItem = NSMenuItem(title: "Applications", action: nil, keyEquivalent: "")
        let appsMenu = NSMenu(title: "Applications")
        let builder = AppsMenuBuilder(dirs: [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications"),
            URL(fileURLWithPath: NSHomeDirectory() + "/Applications"),
        ], depth: 0)
        appsMenuDelegates.removeAll()
        appsMenuDelegates.append(builder)
        appsMenu.delegate = builder
        appsItem.submenu = appsMenu
        menu.addItem(appsItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeMenuItem("Force Quit\u{2026}") { sendKeyChord(key: 53, flags: [.maskCommand, .maskAlternate]) })
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeMenuItem("Sleep") { launchTool("/usr/bin/pmset", ["sleepnow"]) })
        menu.addItem(makeMenuItem("Restart\u{2026}") { launchTool("/usr/bin/osascript", ["-e", "tell application \"loginwindow\" to \u{00AB}event aevtrrst\u{00BB}"]) })
        menu.addItem(makeMenuItem("Shut Down\u{2026}") { launchTool("/usr/bin/osascript", ["-e", "tell application \"loginwindow\" to \u{00AB}event aevtrsdn\u{00BB}"]) })
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeMenuItem("Lock Screen") { sendKeyChord(key: 12, flags: [.maskCommand, .maskControl]) })
        menu.addItem(makeMenuItem("Log Out\u{2026}") { launchTool("/usr/bin/osascript", ["-e", "tell application \"loginwindow\" to \u{00AB}event aevtlogo\u{00BB}"]) })
        return menu
    }

    /// Right click: Quit, and keep/remove from the bar.
    func showContextMenu(for button: TaskButton, event: NSEvent) {
        let item = button.item
        if item.isMenu { return }
        if item.isSettings {
            let settingsMenu = NSMenu()
            settingsMenu.autoenablesItems = false
            settingsMenu.addItem(makeMenuItem("Close Settings") { settingsController.close() })
            deferRefresh += 1
            NSMenu.popUpContextMenu(settingsMenu, with: event, for: button)
            endDefer()
            return
        }
        if item.isDrawer {
            let drawerMenu = NSMenu()
            drawerMenu.autoenablesItems = false
            let collapsed = settings.rightCollapsed
            drawerMenu.addItem(makeMenuItem(collapsed ? "Expand Drawer" : "Collapse Drawer") { [weak self] in
                self?.setDrawerCollapsed(!collapsed)
            })
            deferRefresh += 1
            NSMenu.popUpContextMenu(drawerMenu, with: event, for: button)
            endDefer()
            return
        }
        let menu = NSMenu()
        menu.autoenablesItems = false

        let header = NSMenuItem(title: item.name, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(NSMenuItem.separator())

        if item.url.map({ PinnedStore.isFinder($0) }) ?? false {
            menu.addItem(makeMenuItem("New Finder Window") {
                NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()))
            })
        }
        if let app = item.app, !(item.url.map { PinnedStore.isFinder($0) } ?? false) {
            if event.modifierFlags.contains(.option) {
                menu.addItem(makeMenuItem("Force Quit \(item.name)") { _ = app.forceTerminate() })
            } else {
                menu.addItem(makeMenuItem("Quit \(item.name)") { _ = app.terminate() })
            }
        }
        if let url = item.url, !PinnedStore.isFinder(url) {
            if item.pinned {
                let toRight = !item.right
                menu.addItem(makeMenuItem(toRight ? "Move to Right Side" : "Move to Left Side") { [weak self] in
                    self?.keep(url, side: toRight ? .right : .left, at: Int.max, itemExcluded: false)
                    self?.refresh()
                })
                menu.addItem(makeMenuItem("Remove from Dockbar") { [weak self] in
                    self?.unkeep(url)
                    self?.refresh()
                })
            } else {
                menu.addItem(makeMenuItem("Keep in Dockbar") { [weak self] in
                    self?.keep(url, side: .left, at: Int.max, itemExcluded: false)
                    self?.refresh()
                })
            }
        }
        deferRefresh += 1
        NSMenu.popUpContextMenu(menu, with: event, for: button)
        endDefer()
    }

    // MARK: layout

    private struct BarLayout {
        var frames: [(TaskButton, NSRect)] = []
        var gapX: CGFloat?          // where the open slot starts, if a gap was asked for
        var leftMaxX: CGFloat = 0   // right end of the left (or centered) icons
        var rightMinX: CGFloat = 0  // left end of the right-hand group
    }

    private struct GapSpec: Equatable {
        var side: BarSide
        var index: Int              // position among the kept apps of that side
    }

    private func isFinderButton(_ b: TaskButton) -> Bool {
        return b.item.url.map { PinnedStore.isFinder($0) } ?? false
    }

    /// Where the right-hand icons end: just left of the clock (or the light/dark switch if the clock is hidden).
    private func rightEdgeX() -> CGFloat {
        var limit = clockLabel.isHidden ? themeToggle.frame.minX : clockLabel.frame.minX
        if !desktopButton.isHidden { limit = desktopButton.frame.minX }
        return limit - 10
    }

    /// Where every button goes. `gap` leaves an empty slot for an icon that is being dragged in or moved;
    /// `skipped` is left out (the icon being dragged).
    private func layoutTargets(gap: GapSpec?, skipping skipped: TaskButton? = nil) -> BarLayout {
        let list = buttons.filter { $0 !== skipped }
        let menu = list.filter { $0.item.isMenu }
        let finder = list.filter { isFinderButton($0) }
        let keptLeft = list.filter { $0.item.pinned && !$0.item.right && !$0.item.isMenu && !isFinderButton($0) }
        let keptRight = list.filter { $0.item.right }
        let others = list.filter { !$0.item.pinned && !$0.item.isMenu && !$0.item.isDrawer }
        let drawer = list.filter { $0.item.isDrawer }
        let folded = settings.rightCollapsed

        func slots(_ group: [TaskButton], _ side: BarSide) -> [TaskButton?] {
            var result: [TaskButton?] = group
            if let g = gap, g.side == side { result.insert(nil, at: max(0, min(g.index, result.count))) }
            return result
        }
        func width(_ b: TaskButton?) -> CGFloat { return (b?.frame.width ?? buttonWidth) + buttonSpacing }

        var layout = BarLayout()
        func place(_ seq: [TaskButton?], from start: CGFloat) -> CGFloat {
            var x = start
            for slot in seq {
                if let b = slot {
                    layout.frames.append((b, NSRect(x: x, y: 0, width: b.frame.width, height: barHeight)))
                } else {
                    layout.gapX = x
                }
                x += width(slot)
            }
            return x
        }

        // Right-hand group, ending at the clock.
        var rightSeq: [TaskButton?] = drawer
        if folded { for b in keptRight { rightSeq.append(b) } } else { rightSeq += slots(keptRight, .right) }
        let rightEdge = rightEdgeX()
        let rightTotal = rightSeq.reduce(CGFloat(0)) { $0 + width($1) }
        let rightStart = rightEdge - rightTotal + buttonSpacing
        _ = place(rightSeq, from: rightStart)
        layout.rightMinX = rightSeq.isEmpty ? rightEdge : rightStart
        if folded, let g = gap, g.side == .right { layout.gapX = layout.frames.first(where: { $0.0.item.isDrawer })?.1.minX }

        // Main group: Finder, kept apps, then whatever else is running.
        var leftSeq: [TaskButton?] = []
        for b in finder { leftSeq.append(b) }
        leftSeq += slots(keptLeft, .left)
        for b in others { leftSeq.append(b) }
        let menuSeq: [TaskButton?] = menu

        if settings.centerIcons {
            var seq = leftSeq
            var leftBound: CGFloat = 8
            if settings.menuStaysLeft {
                let menuWidth = menu.first.map { $0.frame.width + buttonSpacing } ?? 0
                _ = place(menuSeq, from: 8)
                leftBound = 8 + menuWidth
            } else {
                seq = menuSeq + leftSeq
            }
            let total = seq.reduce(CGFloat(0)) { $0 + width($1) } - buttonSpacing
            let rightBound = rightSeq.isEmpty ? rightEdge : layout.rightMinX - 12
            var start = (panel.frame.width - total) / 2
            start = min(start, rightBound - total)
            start = max(start, leftBound)
            let end = place(seq, from: start)
            layout.leftMaxX = end
        } else {
            let end = place(menuSeq + leftSeq, from: 8)
            layout.leftMaxX = end
        }
        return layout
    }

    private func applyLayout() {
        for (b, f) in layoutTargets(gap: nil).frames { b.frame = f }
    }

    /// Which side and which slot among the kept apps a cursor at `x` (bar coordinates) points at.
    private func gapTarget(forX x: CGFloat, skipping skipped: TaskButton?) -> GapSpec {
        let base = layoutTargets(gap: nil, skipping: skipped)
        let rightCount = buttons.filter { $0 !== skipped && $0.item.right }.count
        let zoneX = rightCount == 0 ? base.rightMinX - buttonWidth * 2 : base.rightMinX - buttonWidth / 2
        if x > max(zoneX, base.leftMaxX) {
            let index = base.frames.filter { $0.0.item.right && $0.1.midX < x }.count
            return GapSpec(side: .right, index: settings.rightCollapsed ? Int.max : index)
        }
        let index = base.frames.filter { pair in
            let item = pair.0.item
            return item.pinned && !item.right && !item.isMenu && !isFinderButton(pair.0) && pair.1.midX < x
        }.count
        return GapSpec(side: .left, index: index)
    }

    /// Keeps `url` on one side of the bar at `index`. `itemExcluded` says the index was worked out
    /// without the app's own icon (true while dragging one of the bar's own icons).
    func keep(_ url: URL, side: BarSide, at index: Int, itemExcluded: Bool) {
        let target = side == .left ? pinnedStore : rightStore
        let other = side == .left ? rightStore : pinnedStore
        other.remove(url)
        if itemExcluded { target.remove(url) }
        target.place(url, at: index)
    }

    func unkeep(_ url: URL) {
        pinnedStore.remove(url)
        rightStore.remove(url)
    }

    // MARK: drag and drop

    func droppableApps(in pasteboard: NSPasteboard) -> [URL] {
        let objects = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return objects.filter { $0.pathExtension.lowercased() == "app" }
    }

    /// Where a drop at `x` lands in the main group, if no gap was worked out during the hover.
    private func insertionIndex(forX x: CGFloat) -> Int {
        return buttons.filter { b in
            b.item.pinned && !b.item.right && !(b.item.url.map { PinnedStore.isFinder($0) } ?? true) && b.frame.midX < x
        }.count
    }

    private var externalHover = false

    /// An app from outside is hovering at `x`: open a gap for it.
    func externalDragMoved(atX x: CGFloat) {
        if !externalHover {
            externalHover = true
            deferRefresh += 1
            dragLaidOut = false
        }
        let spec = gapTarget(forX: x, skipping: nil)
        if !dragLaidOut || spec != dragTarget {
            dragLaidOut = true
            dragTarget = spec
            layoutForDrag(spec)
        }
    }

    /// The hover ended (left the bar, dropped, or cancelled): close the gap and let the bar rebuild.
    func externalDragEnded() {
        guard externalHover else { return }
        externalHover = false
        dragLaidOut = false
        dragTarget = nil
        dragGapX = nil
        refreshPending = true
        endDefer()
    }

    func handleDrop(_ info: NSDraggingInfo, atX x: CGFloat) -> Bool {
        let spec = dragTarget ?? GapSpec(side: .left, index: insertionIndex(forX: x))
        var index = spec.index
        var changed = false
        for url in droppableApps(in: info.draggingPasteboard) {
            keep(url, side: spec.side, at: index, itemExcluded: false)
            index += 1
            changed = true
        }
        return changed
    }

    // MARK: live icon dragging

    private var dragButton: TaskButton?
    private var dragOverlay: NSPanel?
    private var dragOffset = NSPoint.zero          // cursor minus the icon's center, at pickup
    private var dragTarget: GapSpec?               // where the gap is open (nil = no gap)
    private var dragLaidOut = false                // false until the first layout of this drag
    private var dragGapX: CGFloat?
    private let dragRemoveDistance: CGFloat = 24   // how far above the bar counts as "off the bar"

    /// Slides every other icon into place, leaving a gap at `gap` (nil = no gap).
    private func layoutForDrag(_ gap: GapSpec?) {
        let layout = layoutTargets(gap: gap, skipping: dragButton)
        dragGapX = layout.gapX
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for (b, f) in layout.frames { b.animator().frame = f }
        }, completionHandler: nil)
    }

    private enum DragZone { case bar, remove, elsewhere }

    /// On this bar's display: over the bar (reorder) or well above it (remove). On another display: leave alone.
    private func dragZone(for cursor: NSPoint) -> DragZone {
        guard currentScreenFrame().contains(cursor) else { return .elsewhere }
        return cursor.y > panel.frame.maxY + dragRemoveDistance ? .remove : .bar
    }

    func beginDrag(_ button: TaskButton, at cursor: NSPoint) {
        dragButton = button
        let iconOnScreen = panel.convertToScreen(button.convert(button.iconRect, to: nil))
        dragOffset = NSPoint(x: cursor.x - iconOnScreen.midX, y: cursor.y - iconOnScreen.midY)
        let big = CGFloat(settings.iconSize) * 1.1
        let overlay = NSPanel(contentRect: NSRect(x: iconOnScreen.midX - big / 2, y: iconOnScreen.midY - big / 2,
                                                  width: big, height: big),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.ignoresMouseEvents = true
        overlay.level = .statusBar
        overlay.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        overlay.isReleasedWhenClosed = false
        let imageView = NSImageView(frame: NSRect(x: 0, y: 0, width: big, height: big))
        imageView.image = button.item.icon
        imageView.imageScaling = .scaleProportionallyUpOrDown
        overlay.contentView = imageView
        overlay.orderFrontRegardless()
        dragOverlay = overlay
        dragTarget = nil
        dragLaidOut = false
        button.alphaValue = 0          // its slot stays; the overlay is the icon you are holding
        updateDrag(at: cursor)
    }

    func updateDrag(at cursor: NSPoint) {
        guard let overlay = dragOverlay else { return }
        let big = overlay.frame.width
        overlay.setFrameOrigin(NSPoint(x: cursor.x - dragOffset.x - big / 2, y: cursor.y - dragOffset.y - big / 2))
        let zone = dragZone(for: cursor)
        overlay.alphaValue = zone == .bar ? 1.0 : 0.6
        let spec: GapSpec? = zone == .bar ? gapTarget(forX: overlay.frame.midX - panel.frame.minX, skipping: dragButton) : nil
        if !dragLaidOut || spec != dragTarget {
            dragLaidOut = true
            dragTarget = spec
            layoutForDrag(spec)
        }
    }

    func endDrag(at cursor: NSPoint) {
        guard let button = dragButton, let overlay = dragOverlay else { return }
        deferRefresh += 1      // the bar is rebuilt once the icon has landed
        let finish: () -> Void = { [weak self] in
            overlay.orderOut(nil)
            button.alphaValue = 1
            guard let self = self else { return }
            self.dragOverlay = nil
            self.dragButton = nil
            self.dragTarget = nil
            self.dragLaidOut = false
            self.dragGapX = nil
            self.refreshPending = true
            self.endDefer()
        }
        let zone = dragZone(for: cursor)
        if zone != .bar {
            if zone == .remove, button.item.pinned, let url = button.item.url, !PinnedStore.isFinder(url) {
                unkeep(url)
                // The icon swells and fades away.
                let grown = overlay.frame.insetBy(dx: -overlay.frame.width * 0.15, dy: -overlay.frame.height * 0.15)
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.18
                    overlay.animator().alphaValue = 0
                    overlay.animator().setFrame(grown, display: true)
                }, completionHandler: finish)
            } else {
                finish()
            }
            return
        }
        guard let url = button.item.url, !PinnedStore.isFinder(url) else { finish(); return }
        let spec = dragTarget ?? gapTarget(forX: overlay.frame.midX - panel.frame.minX, skipping: button)
        keep(url, side: spec.side, at: spec.index, itemExcluded: true)
        // Settle into the gap, then rebuild the bar.
        let size = CGFloat(settings.iconSize)
        let slotX = (dragGapX ?? button.frame.minX) + (buttonWidth - size) / 2
        let target = NSRect(x: panel.frame.minX + slotX, y: panel.frame.minY + (barHeight - size) / 2,
                            width: size, height: size)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            overlay.animator().setFrame(target, display: true)
        }, completionHandler: finish)
    }
}

// MARK: - Restore animation

/// Polls until the app's window is back on screen near `frame` (or the timeout passes).
func waitForWindow(pid: pid_t, near frame: CGRect, timeout: TimeInterval, then done: @escaping () -> Void) {
    let deadline = Date().addingTimeInterval(timeout)
    func poll() {
        if windowID(pid: pid, near: frame) != nil || Date() > deadline {
            // One more beat so the real window has painted before the overlay leaves.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: done)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { poll() }
        }
    }
    poll()
}

func playShowAnimation(image: CGImage, from start: CGRect, to end: CGRect, pid: pid_t,
                       duration: TimeInterval, atEnd: @escaping () -> Void) {
    beginAnimating()
    let overlay = makeOverlay(near: end)
    let layer = makeSnapshotLayer(image, frame: overlay.local(start))
    layer.opacity = 0
    overlay.root.addSublayer(layer)
    overlay.window.orderFrontRegardless()

    animateLayer(layer, toFrame: overlay.local(end), opacity: 1, duration: duration, timing: .easeOut) {
        atEnd()
        // Keep the overlay up until the real window is actually on screen, then fade it out.
        waitForWindow(pid: pid, near: end, timeout: 0.6) {
            animateLayer(layer, toFrame: overlay.local(end), opacity: 0, duration: 0.1, timing: .linear) {
                overlay.window.orderOut(nil)
                endAnimating()
            }
        }
    }
}
