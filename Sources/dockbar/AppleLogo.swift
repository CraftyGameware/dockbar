// AppleLogo.swift — an optional custom image drawn over the Apple logo in the menu bar.
// The window is click-through, so clicks still reach the real logo (and dockbar's own click handling).

import AppKit

/// Where the custom logo is stored (a PNG copy, so it survives the original file moving).
let appleLogoFile: URL = {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let dir = base.appendingPathComponent("dockbar")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("apple-logo.png")
}()

var appleLogoOverlay: AppleLogoOverlay?

/// Saves an image as the custom logo, or removes the custom logo when `image` is nil.
func saveAppleLogo(_ image: NSImage?) {
    if let image = image,
       let tiff = image.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: appleLogoFile, options: .atomic)
    } else {
        try? FileManager.default.removeItem(at: appleLogoFile)
    }
    appleLogoOverlay?.reload()
}

/// The image view and the optional blurred patch that hides the original logo underneath.
final class AppleLogoView: NSView {
    init(frame: NSRect, image: NSImage, imageRect: NSRect, cover: Bool) {
        super.init(frame: frame)
        wantsLayer = true
        if cover {
            let blur = NSVisualEffectView(frame: bounds)
            blur.material = .menu
            blur.blendingMode = .behindWindow
            blur.state = .active
            // The same capsule shape as the highlight behind the Apple logo when its menu is open.
            blur.maskImage = NSImage(size: bounds.size, flipped: false) { rect in
                NSColor.black.setFill()
                NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
                return true
            }
            blur.autoresizingMask = [.width, .height]
            addSubview(blur)
        }
        let picture = NSImageView(frame: imageRect)
        picture.image = image
        picture.imageScaling = .scaleProportionallyUpOrDown
        addSubview(picture)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

final class AppleLogoOverlay {
    private var panels: [NSPanel] = []
    private var shown: [String] = []     // what each panel currently shows, so it is only rebuilt on a change
    private var image: NSImage?
    private var timer: Timer?

    init() {
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.update() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.update() }
    }

    func reload() {
        image = FileManager.default.fileExists(atPath: appleLogoFile.path) ? NSImage(contentsOf: appleLogoFile) : nil
        shown = Array(repeating: "", count: panels.count)   // forces every panel to be rebuilt
        update()
    }

    private func panel(at index: Int) -> NSPanel {
        while panels.count <= index {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.isReleasedWhenClosed = false
            // Above the menu bar, and above the highlight pill that opens with dockbar's menu.
            p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            panels.append(p)
            shown.append("")
        }
        return panels[index]
    }

    func update() {
        guard let image = image, image.size.height > 0 else {
            for p in panels { p.orderOut(nil) }
            return
        }
        let height = CGFloat(settings.appleLogoSize)
        let width = height * image.size.width / image.size.height
        let cover = settings.appleLogoCover
        var index = 0
        for screen in NSScreen.screens {
            let f = screen.frame
            let barHeight = f.maxY - screen.visibleFrame.maxY      // 0 while the menu bar is hidden
            guard barHeight > 4 else { continue }
            let center = NSPoint(x: f.minX + 27, y: f.maxY - barHeight / 2)
            let lift: CGFloat = 2                                   // the real logo sits a little above centre
            let imageRect = NSRect(x: center.x - width / 2, y: center.y - height / 2 + lift, width: width, height: height)
            var frame = imageRect
            if cover {
                // Same size and place as the menu's highlight pill, so it reads as part of the bar.
                let pill = NSRect(x: f.minX + 6, y: f.maxY - barHeight + 3, width: 42, height: barHeight - 6)
                frame = pill.union(imageRect)
            }
            let p = panel(at: index)
            let signature = "\(frame)|\(imageRect)|\(cover)"
            if shown[index] != signature {
                shown[index] = signature
                p.setFrame(frame, display: false)
                let local = NSRect(x: imageRect.minX - frame.minX, y: imageRect.minY - frame.minY,
                                   width: imageRect.width, height: imageRect.height)
                p.contentView = AppleLogoView(frame: NSRect(origin: .zero, size: frame.size),
                                              image: image, imageRect: local, cover: cover)
            }
            p.orderFrontRegardless()
            index += 1
        }
        for p in panels.dropFirst(index) { p.orderOut(nil) }
    }
}
