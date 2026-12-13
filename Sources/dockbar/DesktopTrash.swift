// DesktopTrash.swift — a Trash icon that lives on the desktop like any other desktop icon:
// double-click opens the Trash, drag it to place it, drop files on it to trash them,
// and it switches between the empty and full icons.

import AppKit

var desktopTrash: DesktopTrash?

// MARK: - Trash state through Finder

/// When dockbar can't read ~/.Trash itself, Finder is asked how many items it holds.
var finderTrashFull: Bool?
private var finderQueryBusy = false

func refreshFinderTrashState() {
    if finderQueryBusy { return }
    finderQueryBusy = true
    DispatchQueue.global(qos: .utility).async {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"Finder\" to count items of trash"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        var value: Bool?
        do {
            try p.run()
            p.waitUntilExit()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            value = Int(text).map { $0 > 0 }
        } catch {
            value = nil
        }
        DispatchQueue.main.async {
            finderTrashFull = value
            finderQueryBusy = false
        }
    }
}

func loadTrashIcon(full: Bool) -> NSImage {
    let name = full ? "FullTrashIcon" : "TrashIcon"
    let path = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/\(name).icns"
    if let image = NSImage(contentsOfFile: path) { return image }
    return NSImage(named: full ? NSImage.trashFullName : NSImage.trashEmptyName)
        ?? NSImage(size: NSSize(width: 64, height: 64))
}

// MARK: - Finder's desktop icon size

/// The icon size and label size Finder uses on the desktop (View > Show View Options).
func desktopIconMetrics() -> (icon: CGFloat, text: CGFloat) {
    let domain = "com.apple.finder" as CFString
    CFPreferencesAppSynchronize(domain)
    var icon: CGFloat = 64
    var text: CGFloat = 12
    if let settings = CFPreferencesCopyAppValue("DesktopViewSettings" as CFString, domain) as? [String: Any],
       let view = settings["IconViewSettings"] as? [String: Any] {
        if let n = view["iconSize"] as? NSNumber, n.doubleValue >= 16 { icon = CGFloat(n.doubleValue) }
        if let n = view["textSize"] as? NSNumber, n.doubleValue >= 8 { text = CGFloat(n.doubleValue) }
    }
    return (icon, text)
}

/// Window size that fits an icon and its label.
func desktopTrashSize(_ m: (icon: CGFloat, text: CGFloat)) -> NSSize {
    return NSSize(width: max(m.icon + 32, 64), height: m.icon + m.text + 26)
}

// MARK: - View

final class DesktopTrashView: NSView {
    var icon: NSImage { didSet { needsDisplay = true } }
    var iconSize: CGFloat = 64 { didSet { needsDisplay = true } }
    var textSize: CGFloat = 12 { didSet { needsDisplay = true } }
    var onOpen: (() -> Void)?
    var onEmpty: (() -> Void)?
    var onMoved: ((NSPoint) -> Void)?
    var onTrashed: (() -> Void)?

    private var pressed = false
    private var selected = false       // single-clicked, like a selected Finder item
    private var dropTarget = false     // files are being dragged over it
    private var clickMonitor: Any?
    private var moved = false
    private var downMouse = NSPoint.zero
    private var downOrigin = NSPoint.zero

    init(frame: NSRect, icon: NSImage) {
        self.icon = icon
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        // A click anywhere else on the screen deselects it, like Finder does.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.selected, let window = self.window else { return }
            if !window.frame.contains(NSEvent.mouseLocation) {
                self.selected = false
                self.needsDisplay = true
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func draw(_ dirtyRect: NSRect) {
        let size = iconSize
        let iconRect = NSRect(x: (bounds.width - size) / 2, y: bounds.height - size - 12, width: size, height: size)
        let highlighted = selected || dropTarget

        // Like a selected Finder item: a soft gray rounded plate behind the icon...
        if highlighted {
            let grow = min(size * 0.06, 5)
            let plate = iconRect.insetBy(dx: -grow, dy: -grow).intersection(bounds)
            let path = NSBezierPath(roundedRect: plate.insetBy(dx: 1, dy: 1), xRadius: plate.width * 0.09, yRadius: plate.width * 0.09)
            NSColor(white: 0.0, alpha: 0.35).setFill()
            path.fill()
            NSColor(white: 1.0, alpha: 0.28).setStroke()
            path.lineWidth = 2
            path.stroke()
        }
        // The Trash artwork fills its frame, so draw it a little smaller to match other icons.
        icon.draw(in: iconRect.insetBy(dx: size * 0.04, dy: size * 0.04), from: .zero, operation: .sourceOver, fraction: 1.0)

        // ...and the label on an accent-colored pill.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: textSize, weight: highlighted ? .semibold : .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph,
        ]
        if !highlighted {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.8)
            shadow.shadowBlurRadius = 3
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            attributes[.shadow] = shadow
        }
        let label = NSAttributedString(string: "Trash", attributes: attributes)
        let textSizeNeeded = label.size()
        let textOrigin = NSPoint(x: (bounds.width - textSizeNeeded.width) / 2, y: 6)
        if highlighted {
            let pill = NSRect(x: textOrigin.x - 6, y: textOrigin.y - 1,
                              width: textSizeNeeded.width + 12, height: textSizeNeeded.height + 2)
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: pill, xRadius: pill.height * 0.3, yRadius: pill.height * 0.3).fill()
        }
        label.draw(at: textOrigin)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            onOpen?()
            return
        }
        pressed = true
        selected = true
        moved = false
        downMouse = NSEvent.mouseLocation
        downOrigin = window?.frame.origin ?? .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressed, let window = window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - downMouse.x
        let dy = now.y - downMouse.y
        if !moved && hypot(dx, dy) < 3 { return }
        moved = true
        window.setFrameOrigin(NSPoint(x: downOrigin.x + dx, y: downOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        pressed = false
        needsDisplay = true
        if moved, let window = window { onMoved?(window.frame.origin) }
        moved = false
    }

    override func rightMouseDown(with event: NSEvent) {
        selected = true
        needsDisplay = true
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(makeMenuItem("Open Trash") { [weak self] in self?.onOpen?() })
        let emptyItem = makeMenuItem("Empty Trash\u{2026}") { [weak self] in self?.onEmpty?() }
        emptyItem.isEnabled = readTrashFull() ?? true
        menu.addItem(emptyItem)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    // Files dropped on the icon go to the Trash.
    private func droppedFiles(_ sender: NSDraggingInfo) -> [URL] {
        return sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                     options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if droppedFiles(sender).isEmpty { return [] }
        dropTarget = true
        needsDisplay = true
        return .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropTarget = false
        needsDisplay = true
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        dropTarget = false
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropTarget = false
        needsDisplay = true
        var any = false
        for url in droppedFiles(sender) {
            if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { any = true }
        }
        if any { onTrashed?() }
        return any
    }
}

/// Asks what Finder asks before emptying the Trash, unless Finder's own warning is switched off.
func confirmEmptyTrash() -> Bool {
    if let warn = UserDefaults(suiteName: "com.apple.finder")?.object(forKey: "WarnOnEmptyTrash") as? Bool, !warn {
        return true
    }
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "Are you sure you want to permanently erase the items in the Trash?"
    alert.informativeText = "You can\u{2019}t undo this action."
    alert.alertStyle = .warning
    alert.addButton(withTitle: "Empty Trash")
    alert.addButton(withTitle: "Cancel")
    alert.buttons[0].hasDestructiveAction = true
    return alert.runModal() == .alertFirstButtonReturn
}

// MARK: - Window

/// The Trash's icon and label size from the settings.
func trashMetrics() -> (icon: CGFloat, text: CGFloat) {
    return (CGFloat(settings.trashIconSize), CGFloat(settings.trashTextSize))
}

final class DesktopTrash {
    private let panel: NSPanel
    private let view: DesktopTrashView
    private let positionFile: URL
    private var showingFull: Bool?

    private struct SavedPosition: Codable { let x: Double; let y: Double }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("dockbar")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        positionFile = dir.appendingPathComponent("trash-position.json")

        let size = desktopTrashSize(trashMetrics())
        let initialFull = readTrashFull() ?? false
        let trashView = DesktopTrashView(frame: NSRect(origin: .zero, size: size), icon: loadTrashIcon(full: initialFull))
        trashView.iconSize = trashMetrics().icon
        trashView.textSize = trashMetrics().text
        view = trashView
        showingFull = readTrashFull()

        panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Same layer as the desktop's own icons, just above them: behind every normal window.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.contentView = view

        panel.setFrameOrigin(initialOrigin(size: size))

        view.onOpen = { openTrash() }
        view.onEmpty = { [weak self] in
            guard confirmEmptyTrash() else { return }
            launchTool("/usr/bin/osascript", ["-e", "tell application \"Finder\" to empty the trash"])
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.update() }
        }
        view.onMoved = { [weak self] origin in self?.savePosition(origin) }
        view.onTrashed = { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.update() }
        }
        if settings.showTrash { panel.orderFrontRegardless() }

        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.update() }
        update()
    }

    private func initialOrigin(size: NSSize) -> NSPoint {
        let screen = NSScreen.screens.first?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        if let data = try? Data(contentsOf: positionFile),
           let saved = try? JSONDecoder().decode(SavedPosition.self, from: data) {
            let x = min(max(CGFloat(saved.x), screen.minX), screen.maxX - size.width)
            let y = min(max(CGFloat(saved.y), screen.minY), screen.maxY - size.height)
            return NSPoint(x: x, y: y)
        }
        // First run: bottom right, just above the bar.
        return NSPoint(x: screen.maxX - size.width - 24, y: screen.minY + barHeight + 24)
    }

    private func savePosition(_ origin: NSPoint) {
        let saved = SavedPosition(x: Double(origin.x), y: Double(origin.y))
        if let data = try? JSONEncoder().encode(saved) {
            try? data.write(to: positionFile, options: .atomic)
        }
    }

    /// Refreshes the empty/full icon.
    /// Applies the Trash size from the settings window.
    func applySettings() {
        let m = trashMetrics()
        view.iconSize = m.icon
        view.textSize = m.text
        // Resize around the top-centre so the icon stays where it is.
        let old = panel.frame
        let size = desktopTrashSize(m)
        let frame = NSRect(x: old.midX - size.width / 2, y: old.maxY - size.height,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        if settings.showTrash {
            if !panel.isVisible { panel.orderFrontRegardless() }
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    func update() {
        if (try? FileManager.default.contentsOfDirectory(atPath: trashPath)) == nil {
            refreshFinderTrashState()   // no direct access: ask Finder (answer arrives next tick)
        }
        let full = readTrashFull()
        if full != showingFull {
            showingFull = full
            view.icon = loadTrashIcon(full: full ?? false)
        }
    }
}
