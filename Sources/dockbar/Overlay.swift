// Overlay.swift — a full-screen, click-through window that carries a snapshot
// layer. Animations are Core Animation, so they run on the render server and keep
// going smoothly even when this process's main thread is busy (e.g. hiding an app).

import AppKit
import QuartzCore

final class OverlayWindow: NSWindow {
    // Never let AppKit nudge the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { return frameRect }
    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

struct Overlay {
    let window: NSWindow
    let root: CALayer
    let origin: NSPoint // the screen's origin in AppKit coordinates

    /// A rect in CG (top-left origin) global coordinates -> the overlay's layer coordinates.
    func local(_ cg: CGRect) -> CGRect {
        let r = appKitRect(fromCG: cg)
        return CGRect(x: r.minX - origin.x, y: r.minY - origin.y, width: r.width, height: r.height)
    }
}

func makeOverlay(near cg: CGRect) -> Overlay {
    let center = CGPoint(x: cg.midX, y: cg.midY)
    let screen = NSScreen.screens.first { cgRect(fromAppKit: $0.frame).contains(center) } ?? NSScreen.screens[0]

    let win = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    win.isOpaque = false
    win.backgroundColor = .clear
    win.hasShadow = false
    win.level = .floating
    win.ignoresMouseEvents = true
    win.isReleasedWhenClosed = false
    // macOS gives every new window a pop-in zoom (about 98% -> 100%); on a full-screen overlay
    // that made the snapshot start small and offset, then grow back. Turn it off.
    win.animationBehavior = .none
    win.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]

    let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
    view.wantsLayer = true
    win.contentView = view
    win.setFrame(screen.frame, display: false)
    return Overlay(window: win, root: view.layer!, origin: screen.frame.origin)
}

/// A layer showing the window snapshot, with a shadow standing in for the window's own.
func makeSnapshotLayer(_ image: CGImage, frame: CGRect) -> CALayer {
    let layer = CALayer()
    layer.contents = image
    layer.contentsGravity = .resize
    layer.frame = frame
    layer.masksToBounds = false
    layer.shadowColor = NSColor.black.cgColor
    layer.shadowOpacity = 0.35
    layer.shadowRadius = 22
    layer.shadowOffset = CGSize(width: 0, height: -10)
    return layer
}

/// Animates a layer's frame and opacity with explicit animations (reliable on a fresh layer).
func animateLayer(_ layer: CALayer, toFrame end: CGRect, opacity: Float, duration: TimeInterval,
                  timing: CAMediaTimingFunctionName, completion: @escaping () -> Void) {
    let fromBounds = layer.bounds
    let fromPosition = layer.position
    let fromOpacity = layer.opacity
    let toBounds = CGRect(origin: .zero, size: end.size)
    let toPosition = CGPoint(x: end.midX, y: end.midY)

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock(completion)
    layer.bounds = toBounds
    layer.position = toPosition
    layer.opacity = opacity

    func add(_ keyPath: String, _ from: Any, _ to: Any) {
        let a = CABasicAnimation(keyPath: keyPath)
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        a.timingFunction = CAMediaTimingFunction(name: timing)
        layer.add(a, forKey: keyPath)
    }
    add("bounds", NSValue(rect: fromBounds), NSValue(rect: toBounds))
    add("position", NSValue(point: fromPosition), NSValue(point: toPosition))
    add("opacity", fromOpacity, opacity)
    CATransaction.commit()
}


// MARK: - keeping the main thread quiet while an animation runs

/// While > 0, the taskbar postpones rebuilding itself (heavy work on the main thread).
var animationsRunning = 0

func beginAnimating() { animationsRunning += 1 }

func endAnimating() {
    animationsRunning = max(0, animationsRunning - 1)
    if animationsRunning == 0 {
        for bar in taskbars where bar.refreshPending { bar.refresh() }
    }
}
