// Settings.swift — user-adjustable look of the bar and the desktop Trash, saved as JSON.

import AppKit

struct Settings: Codable {
    var clockStyle = "dateTime"        // old setting, only read to migrate to the options below
    var clockWeekday = "short"         // none, short, long
    var clockDate = "short"            // none, short, shortYear, numeric, numericYear
    var clockShowTime = true
    var clock24 = false
    var clockSeconds = false
    var clockAMPM = true
    var clockSize = 13.0
    var clockHidden = false
    var glassClear = false             // clearer, more see-through Liquid Glass
    var glassTint = 0.0                // 0 = none
    var glassTintR = 0.5
    var glassTintG = 0.5
    var glassTintB = 0.5
    var customColor = false
    var matchMenuBar = false           // frosted material like the menu bar
    var colorR = 0.84
    var colorG = 0.84
    var colorB = 0.84
    var transparency = 0.0             // 0 = solid
    var iconSize = 32.0
    var boxPadding = 2.0               // border around the running-app icon
    var menuTextColor = "auto"       // auto, light, dark, custom
    var menuColorR = 0.1
    var menuColorG = 0.1
    var menuColorB = 0.1
    var menuText = ""                 // optional label on the first (menu) button, up to 12 characters
    var borderColorCustom = false      // color of the box around running apps
    var borderR = 0.2
    var borderG = 0.5
    var borderB = 1.0
    var indicatorStyle = "border"      // border, dots, tabs
    var indicatorColorCustom = false
    var indicatorR = 0.2
    var indicatorG = 0.5
    var indicatorB = 1.0
    var ghostHidden = true             // fade the icon of an app whose windows are all minimized
    var trashIconSize = 64.0
    var trashTextSize = 12.0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        clockStyle = try c.decodeIfPresent(String.self, forKey: .clockStyle) ?? d.clockStyle
        borderColorCustom = try c.decodeIfPresent(Bool.self, forKey: .borderColorCustom) ?? d.borderColorCustom
        borderR = try c.decodeIfPresent(Double.self, forKey: .borderR) ?? d.borderR
        borderG = try c.decodeIfPresent(Double.self, forKey: .borderG) ?? d.borderG
        borderB = try c.decodeIfPresent(Double.self, forKey: .borderB) ?? d.borderB
        indicatorStyle = try c.decodeIfPresent(String.self, forKey: .indicatorStyle) ?? d.indicatorStyle
        if indicatorStyle != "dots" && indicatorStyle != "tabs" { indicatorStyle = "border" }
        indicatorColorCustom = try c.decodeIfPresent(Bool.self, forKey: .indicatorColorCustom) ?? d.indicatorColorCustom
        indicatorR = try c.decodeIfPresent(Double.self, forKey: .indicatorR) ?? d.indicatorR
        indicatorG = try c.decodeIfPresent(Double.self, forKey: .indicatorG) ?? d.indicatorG
        indicatorB = try c.decodeIfPresent(Double.self, forKey: .indicatorB) ?? d.indicatorB
        clockWeekday = try c.decodeIfPresent(String.self, forKey: .clockWeekday) ?? d.clockWeekday
        clockDate = try c.decodeIfPresent(String.self, forKey: .clockDate) ?? d.clockDate
        clockShowTime = try c.decodeIfPresent(Bool.self, forKey: .clockShowTime) ?? d.clockShowTime
        clock24 = try c.decodeIfPresent(Bool.self, forKey: .clock24) ?? d.clock24
        clockSeconds = try c.decodeIfPresent(Bool.self, forKey: .clockSeconds) ?? d.clockSeconds
        clockAMPM = try c.decodeIfPresent(Bool.self, forKey: .clockAMPM) ?? d.clockAMPM
        clockSize = try c.decodeIfPresent(Double.self, forKey: .clockSize) ?? d.clockSize
        clockHidden = try c.decodeIfPresent(Bool.self, forKey: .clockHidden) ?? d.clockHidden
        glassClear = try c.decodeIfPresent(Bool.self, forKey: .glassClear) ?? d.glassClear
        glassTint = try c.decodeIfPresent(Double.self, forKey: .glassTint) ?? d.glassTint
        glassTintR = try c.decodeIfPresent(Double.self, forKey: .glassTintR) ?? d.glassTintR
        glassTintG = try c.decodeIfPresent(Double.self, forKey: .glassTintG) ?? d.glassTintG
        glassTintB = try c.decodeIfPresent(Double.self, forKey: .glassTintB) ?? d.glassTintB
        if !c.contains(.clockWeekday) {
            // A settings file from before the detailed clock options: translate the old choice.
            switch clockStyle {
            case "time": clockWeekday = "none"; clockDate = "none"
            case "timeSeconds": clockWeekday = "none"; clockDate = "none"; clockSeconds = true
            case "dateTime24": clock24 = true
            case "time24": clockWeekday = "none"; clockDate = "none"; clock24 = true
            case "hidden": clockHidden = true
            default: break
            }
        }
        customColor = try c.decodeIfPresent(Bool.self, forKey: .customColor) ?? d.customColor
        matchMenuBar = try c.decodeIfPresent(Bool.self, forKey: .matchMenuBar) ?? d.matchMenuBar
        colorR = try c.decodeIfPresent(Double.self, forKey: .colorR) ?? d.colorR
        colorG = try c.decodeIfPresent(Double.self, forKey: .colorG) ?? d.colorG
        colorB = try c.decodeIfPresent(Double.self, forKey: .colorB) ?? d.colorB
        transparency = try c.decodeIfPresent(Double.self, forKey: .transparency) ?? d.transparency
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? d.iconSize
        boxPadding = try c.decodeIfPresent(Double.self, forKey: .boxPadding) ?? d.boxPadding
        ghostHidden = try c.decodeIfPresent(Bool.self, forKey: .ghostHidden) ?? d.ghostHidden
        menuText = try c.decodeIfPresent(String.self, forKey: .menuText) ?? d.menuText
        menuTextColor = try c.decodeIfPresent(String.self, forKey: .menuTextColor) ?? d.menuTextColor
        menuColorR = try c.decodeIfPresent(Double.self, forKey: .menuColorR) ?? d.menuColorR
        menuColorG = try c.decodeIfPresent(Double.self, forKey: .menuColorG) ?? d.menuColorG
        menuColorB = try c.decodeIfPresent(Double.self, forKey: .menuColorB) ?? d.menuColorB
        trashIconSize = try c.decodeIfPresent(Double.self, forKey: .trashIconSize) ?? d.trashIconSize
        trashTextSize = try c.decodeIfPresent(Double.self, forKey: .trashTextSize) ?? d.trashTextSize
    }

    /// The bar is as tall as an icon plus room for its border.
    var barHeight: CGFloat {
        return CGFloat(iconSize) + 2 * CGFloat(max(4, boxPadding + 2))
    }

    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("dockbar")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("settings.json")
    }

    static func load() -> Settings {
        if let data = try? Data(contentsOf: fileURL),
           let loaded = try? JSONDecoder().decode(Settings.self, from: data) {
            return loaded
        }
        // First run: start the Trash at the size Finder uses now. It is never re-checked after this.
        var s = Settings()
        let m = desktopIconMetrics()
        s.trashIconSize = Double(m.icon)
        s.trashTextSize = Double(m.text)
        s.save()
        return s
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: Settings.fileURL, options: .atomic)
        }
    }
}

var settings = Settings.load()

/// Background of the bar from the current settings.
func barBackgroundColor() -> NSColor {
    let alpha = CGFloat(1 - settings.transparency)
    if settings.customColor {
        return NSColor(srgbRed: CGFloat(settings.colorR), green: CGFloat(settings.colorG),
                       blue: CGFloat(settings.colorB), alpha: alpha)
    }
    return NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return dark ? NSColor(white: 0.20, alpha: alpha) : NSColor(white: 0.84, alpha: alpha)
    }
}

/// A custom color decides light or dark text; the default gray follows the system.
func barAppearance() -> NSAppearance? {
    guard settings.customColor else { return nil }
    let luminance = 0.299 * settings.colorR + 0.587 * settings.colorG + 0.114 * settings.colorB
    return NSAppearance(named: luminance < 0.5 ? .darkAqua : .aqua)
}

func applyAllSettings() {
    for bar in taskbars { bar.applySettings() }
    desktopTrash?.applySettings()
}
