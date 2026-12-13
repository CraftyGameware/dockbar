// Windows.swift — keeps a list of every real window (per app), refreshed once a second on a
// background queue, so the taskbar can show one button per window.

import AppKit
import ApplicationServices

struct TrackedWindow {
    let key: String          // "w<windowID>" or "m<pid>.<index>" for minimized windows
    let pid: pid_t
    let wid: CGWindowID?     // nil for minimized windows (the window server does not list them)
    let title: String
    let frame: CGRect
    let parked: Bool
    let minimized: Bool
    let element: AXUIElement
}

/// Finds the window-server id of the on-screen window of `pid` whose bounds best match `frame`.
func matchWindowID(in list: [[String: Any]], pid: pid_t, frame: CGRect,
                   excluding used: Set<CGWindowID>) -> CGWindowID? {
    var best: (id: CGWindowID, score: CGFloat)?
    for info in list {
        guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
              let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              !used.contains(number) else { continue }
        let score = abs(bounds.minX - frame.minX) + abs(bounds.minY - frame.minY)
                  + abs(bounds.width - frame.width) + abs(bounds.height - frame.height)
        if best == nil || score < best!.score { best = (number, score) }
    }
    if let b = best, b.score < 16 { return b.id }
    return nil
}

final class WindowTracker {
    private let queue = DispatchQueue(label: "dockbar.windows", qos: .utility)
    private var timer: Timer?
    private var busy = false
    private var signature = ""

    private(set) var byPID: [pid_t: [TrackedWindow]] = [:]
    private(set) var focusedWID: CGWindowID?
    var onChange: (() -> Void)?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    /// Reads all windows on a background queue; the result is applied on the main queue.
    func poll() {
        guard !busy, AXIsProcessTrusted() else { return }
        busy = true
        let parked = Set(parkStore.records.keys)
        let me = getpid()
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let pids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isHidden && !$0.isTerminated }
            .map { $0.processIdentifier }

        queue.async { [weak self] in
            let cg = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                kCGNullWindowID) as? [[String: Any]] ?? []
            var used = Set<CGWindowID>()
            var result: [pid_t: [TrackedWindow]] = [:]
            var focused: CGWindowID?

            for pid in pids {
                let ax = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(ax, 0.1)
                guard let windows = axAttr(ax, kAXWindowsAttribute) as? [AXUIElement] else { continue }

                var focusedElement: AXUIElement?
                if pid == frontPID, let ref = axAttr(ax, kAXFocusedWindowAttribute),
                   CFGetTypeID(ref) == AXUIElementGetTypeID() {
                    focusedElement = (ref as! AXUIElement)
                }

                var list: [TrackedWindow] = []
                for (index, window) in windows.enumerated() {
                    guard axString(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
                          let frame = axFrame(window) else { continue }
                    let title = axString(window, kAXTitleAttribute) ?? ""
                    let minimized = (axAttr(window, kAXMinimizedAttribute) as? Bool) ?? false
                    if minimized {
                        list.append(TrackedWindow(key: "m\(pid).\(index)", pid: pid, wid: nil, title: title,
                                                  frame: frame, parked: false, minimized: true, element: window))
                        continue
                    }
                    guard let wid = matchWindowID(in: cg, pid: pid, frame: frame, excluding: used) else { continue }
                    used.insert(wid)
                    if let fe = focusedElement, CFEqual(fe, window) { focused = wid }
                    list.append(TrackedWindow(key: "w\(wid)", pid: pid, wid: wid, title: title, frame: frame,
                                              parked: parked.contains(wid), minimized: false, element: window))
                }
                list.sort { ($0.wid ?? 0) < ($1.wid ?? 0) }
                if !list.isEmpty { result[pid] = list }
            }

            DispatchQueue.main.async { self?.apply(result, focused: focused) }
        }
    }

    private func apply(_ result: [pid_t: [TrackedWindow]], focused: CGWindowID?) {
        busy = false
        var sig = ""
        for pid in result.keys.sorted() {
            sig += "\(pid):"
            for w in result[pid] ?? [] { sig += "\(w.key)|\(w.title)|\(w.parked);" }
        }
        sig += "#\(focused ?? 0)"
        byPID = result
        focusedWID = focused
        if sig != signature {
            signature = sig
            onChange?()
        }
    }
}

let windowTracker = WindowTracker()
