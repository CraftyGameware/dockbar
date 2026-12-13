// Park.swift — "hides" ONE window by moving it to the bottom-right corner of the main display
// (1 pt stays on screen, behind the bar) and remembers where it came from. The record
// is also written to disk so a crash can never strand a window: it is restored at the next start.

import AppKit
import ApplicationServices

struct ParkedRecord: Codable {
    let wid: UInt32
    let pid: Int32
    let title: String
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    var frame: CGRect { return CGRect(x: x, y: y, width: w, height: h) }
}

/// Where parked windows go: the main display's bottom-right corner.
func parkOrigin() -> CGPoint {
    let f = NSScreen.screens.first?.frame ?? .zero
    return CGPoint(x: f.width - 1, y: f.height - barHeight)
}

final class ParkStore {
    private(set) var records: [CGWindowID: ParkedRecord] = [:]
    private var elements: [CGWindowID: AXUIElement] = [:]
    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("dockbar")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("parked.json")
    }

    func element(for wid: CGWindowID) -> AXUIElement? { return elements[wid] }

    func add(_ record: ParkedRecord, element: AXUIElement) {
        records[CGWindowID(record.wid)] = record
        elements[CGWindowID(record.wid)] = element
        save()
    }

    func remove(_ wid: CGWindowID) {
        records[wid] = nil
        elements[wid] = nil
        save()
    }

    func save() {
        if let data = try? JSONEncoder().encode(Array(records.values)) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    /// Records left behind by an earlier run (a crash, or a kill -9).
    func loadFromDisk() -> [ParkedRecord] {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([ParkedRecord].self, from: data) else { return [] }
        return list
    }
}

let parkStore = ParkStore()

// MARK: - Accessibility setters

func axSetPosition(_ el: AXUIElement, _ p: CGPoint) -> AXError {
    var pt = p
    guard let v = AXValueCreate(.cgPoint, &pt) else { return .failure }
    return AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, v)
}

func axSetSize(_ el: AXUIElement, _ s: CGSize) -> AXError {
    var sz = s
    guard let v = AXValueCreate(.cgSize, &sz) else { return .failure }
    return AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, v)
}

func raiseElement(_ window: AXUIElement) {
    AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
}

func raiseWindow(pid: pid_t, near frame: CGRect) {
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(ax, 0.2)
    guard let windows = axAttr(ax, kAXWindowsAttribute) as? [AXUIElement] else { return }
    var best: (element: AXUIElement, score: CGFloat)?
    for w in windows {
        guard let f = axFrame(w) else { continue }
        let score = abs(f.minX - frame.minX) + abs(f.minY - frame.minY)
                  + abs(f.width - frame.width) + abs(f.height - frame.height)
        if best == nil || score < best!.score { best = (w, score) }
    }
    if let b = best, b.score < 16 { raiseElement(b.element) }
}

/// Brings an app to the front (un-hiding it if needed).
func bringForward(_ app: NSRunningApplication) {
    _ = app.unhide()
    if let url = app.bundleURL {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
    } else {
        _ = app.activate()
    }
}

// MARK: - Park / unpark

func parkWindowElement(_ window: AXUIElement, pid: pid_t, wid: CGWindowID, title: String, frame: CGRect) -> Bool {
    let record = ParkedRecord(wid: wid, pid: pid, title: title,
                              x: Double(frame.minX), y: Double(frame.minY),
                              w: Double(frame.width), h: Double(frame.height))
    parkStore.add(record, element: window)
    let err = axSetPosition(window, parkOrigin())
    if err != .success {
        log("could not park window '\(title)' (accessibility error \(err.rawValue))")
        parkStore.remove(wid)
        return false
    }
    return true
}

/// Finds a parked window's accessibility element again (after a restart, say).
func findParkedElement(for record: ParkedRecord) -> AXUIElement? {
    let ax = AXUIElementCreateApplication(record.pid)
    AXUIElementSetMessagingTimeout(ax, 0.3)
    guard let windows = axAttr(ax, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
    let corner = parkOrigin()
    var fallback: AXUIElement?
    for w in windows {
        guard let f = axFrame(w), f.minX >= corner.x - 3,
              abs(f.width - CGFloat(record.w)) < 3, abs(f.height - CGFloat(record.h)) < 3 else { continue }
        if axString(w, kAXTitleAttribute) == record.title { return w }
        if fallback == nil { fallback = w }
    }
    return fallback
}

/// Puts a parked window back where it was. Returns its element so the caller can raise it.
@discardableResult
func unparkWindow(wid: CGWindowID) -> AXUIElement? {
    guard let record = parkStore.records[wid] else { return nil }
    let window = parkStore.element(for: wid) ?? findParkedElement(for: record)
    if let w = window {
        _ = axSetPosition(w, record.frame.origin)
        _ = axSetSize(w, record.frame.size)
    } else {
        log("could not find parked window '\(record.title)' to restore it")
    }
    parkStore.remove(wid)
    return window
}

func restoreAllParked() {
    for wid in Array(parkStore.records.keys) { unparkWindow(wid: wid) }
}

/// After a crash: windows recorded on disk are still sitting in the corner.
func restoreStrayParkedWindows() {
    let stray = parkStore.loadFromDisk()
    for record in stray {
        if let w = findParkedElement(for: record) {
            _ = axSetPosition(w, record.frame.origin)
            _ = axSetSize(w, record.frame.size)
            log("restored a window left parked by an earlier run: '\(record.title)'")
        }
    }
    parkStore.save()
}

// MARK: - Focus handoff

/// After a window is parked, give focus to the next window down so typing never goes to an invisible one.
func focusNextWindow(excluding wid: CGWindowID) {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                          kCGNullWindowID) as? [[String: Any]] ?? []
    let me = getpid()
    let parkedIDs = Set(parkStore.records.keys)
    let screenWidth = NSScreen.screens.first?.frame.width ?? 0
    for info in list {
        guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != me,
              (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              id != wid, !parkedIDs.contains(id),
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
              bounds.width >= 120, bounds.height >= 80, bounds.minX < screenWidth - 10,
              let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy == .regular else { continue }
        raiseWindow(pid: pid, near: bounds)
        bringForward(app)
        return
    }
    if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
        _ = finder.activate()
    }
}

// MARK: - Quit handling

private var terminationSources: [DispatchSourceSignal] = []

/// On SIGTERM/SIGINT (uninstall, pkill, launchctl bootout) put every parked window back before exiting.
func installTerminationHandlers() {
    for sig in [SIGTERM, SIGINT] {
        signal(sig, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        source.setEventHandler {
            log("received signal \(sig): restoring parked windows and exiting")
            restoreAllParked()
            exit(0)
        }
        source.resume()
        terminationSources.append(source)
    }
}
