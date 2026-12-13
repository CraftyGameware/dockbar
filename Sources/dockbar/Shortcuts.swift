// Shortcuts.swift — the system's own keyboard shortcuts (System Settings > Keyboard > Keyboard Shortcuts),
// read-only, so a click on the bar's clock can press one of them.

import AppKit

struct SystemShortcut {
    let id: Int
    let name: String
    let key: CGKeyCode
    let flags: CGEventFlags
    let text: String            // e.g. "⇧⌘3"
}

/// The built-in shortcuts dockbar knows by name. Others in the system list are left out rather than mislabelled.
private let shortcutNames: [Int: String] = [
    7: "Move focus to the menu bar",
    8: "Move focus to the Dock",
    9: "Move focus to the active or next window",
    10: "Move focus to the window toolbar",
    27: "Move focus to the next window in the app",
    28: "Save picture of screen as a file",
    29: "Copy picture of screen to the clipboard",
    30: "Save picture of selected area as a file",
    31: "Copy picture of selected area to the clipboard",
    32: "Mission Control",
    36: "Show Desktop",
    52: "Turn Dock hiding on or off",
    60: "Select the previous input source",
    61: "Select the next input source",
    64: "Show Spotlight search",
    65: "Show Finder search window",
    79: "Move left a space",
    81: "Move right a space",
    98: "Show Help menu",
    160: "Show Launchpad",
    163: "Show Notification Center",
    175: "Turn Do Not Disturb on or off",
    184: "Screenshot and recording options",
    190: "Quick Note",
]

private let keyNames: [Int: String] = [
    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
    101: "F9", 109: "F10", 103: "F11", 111: "F12",
    123: "\u{2190}", 124: "\u{2192}", 125: "\u{2193}", 126: "\u{2191}",
    49: "Space", 36: "Return", 48: "Tab", 53: "Esc", 51: "Delete",
]

private func shortcutText(ascii: Int, keyCode: Int, modifiers: UInt64) -> String {
    var text = ""
    if modifiers & 0x800000 != 0 { text += "fn " }
    if modifiers & 0x40000 != 0 { text += "\u{2303}" }      // control
    if modifiers & 0x80000 != 0 { text += "\u{2325}" }      // option
    if modifiers & 0x20000 != 0 { text += "\u{21E7}" }      // shift
    if modifiers & 0x100000 != 0 { text += "\u{2318}" }     // command
    if let name = keyNames[keyCode] {
        text += name
    } else if ascii >= 33 && ascii <= 126, let scalar = UnicodeScalar(ascii) {
        text += String(Character(scalar)).uppercased()
    } else {
        text += "key \(keyCode)"
    }
    return text
}

/// The enabled system shortcuts that have a name here, sorted by name. Show Notification Center is always
/// listed: with no shortcut set for it, fn-N (the built-in default) stands in.
func loadSystemShortcuts() -> [SystemShortcut] {
    var result: [SystemShortcut] = []
    if let all = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString,
                                           "com.apple.symbolichotkeys" as CFString) as? [String: Any] {
        for (idText, raw) in all {
            guard let id = Int(idText), let name = shortcutNames[id],
                  let entry = raw as? [String: Any],
                  (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let value = entry["value"] as? [String: Any],
                  let parameters = value["parameters"] as? [Any], parameters.count >= 3,
                  let ascii = (parameters[0] as? NSNumber)?.intValue,
                  let code = (parameters[1] as? NSNumber)?.intValue, code >= 0, code < 65535,
                  let modifiers = (parameters[2] as? NSNumber)?.uint64Value else { continue }
            result.append(SystemShortcut(id: id, name: name, key: CGKeyCode(code),
                                         flags: CGEventFlags(rawValue: modifiers),
                                         text: shortcutText(ascii: ascii, keyCode: code, modifiers: modifiers)))
        }
    }
    if !result.contains(where: { $0.id == 163 }) {
        result.append(SystemShortcut(id: 163, name: "Show Notification Center", key: 45,
                                     flags: .maskSecondaryFn, text: "fn N"))
    }
    return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

/// Show Desktop, the same action as the trackpad's spread gesture: presses the system's Show Desktop
/// shortcut (F11 by default).
func performShowDesktop() {
    if let shortcut = loadSystemShortcuts().first(where: { $0.id == 36 }) {
        sendKeyChord(key: shortcut.key, flags: shortcut.flags)
    } else {
        sendKeyChord(key: 103, flags: .maskSecondaryFn)     // fn-F11, the built-in default
    }
}

/// What a click on the bar's clock does: presses the chosen system shortcut ("none" does nothing).
func performClockAction() {
    guard let id = Int(settings.clockAction),
          let shortcut = loadSystemShortcuts().first(where: { $0.id == id }) else { return }
    log("clock click: pressing \(shortcut.name) (\(shortcut.text))")
    sendKeyChord(key: shortcut.key, flags: shortcut.flags)
}
