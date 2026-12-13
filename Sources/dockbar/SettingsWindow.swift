// SettingsWindow.swift — the "Dockbar Settings" window.

import AppKit

let settingsController = SettingsController()
let dockbarAppIcon = makeDockbarIcon()

final class SettingsController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    static let weekdayModes = ["none", "short", "long"]
    static let dateModes = ["none", "short", "shortYear", "numeric", "numericYear"]

    private var window: NSWindow?
    private let weekdayPopup = NSPopUpButton()
    private let datePopup = NSPopUpButton()
    private let timeCheck = NSButton(checkboxWithTitle: "Show time", target: nil, action: nil)
    private let hourPopup = NSPopUpButton()
    private let secondsCheck = NSButton(checkboxWithTitle: "Seconds", target: nil, action: nil)
    private let ampmCheck = NSButton(checkboxWithTitle: "AM/PM", target: nil, action: nil)
    private let hideClockCheck = NSButton(checkboxWithTitle: "Hide clock", target: nil, action: nil)
    private let clockSizeSlider = NSSlider()
    private let clockSizeLabel = NSTextField(labelWithString: "")
    private let glassClearCheck = NSButton(checkboxWithTitle: "Clear glass", target: nil, action: nil)
    private let glassTintWell = NSColorWell()
    private let glassTintSlider = NSSlider()
    private let glassTintLabel = NSTextField(labelWithString: "")
    private let colorModePopup = NSPopUpButton()
    private let colorWell = NSColorWell()
    private let ghostCheckbox = NSButton(checkboxWithTitle: "Ghost icons whose windows are minimized", target: nil, action: nil)
    private let menuTextField = NSTextField(string: "")
    private let menuColorPopup = NSPopUpButton()
    private let menuColorWell = NSColorWell()
    private let transparencySlider = NSSlider()
    private let iconSlider = NSSlider()
    private let borderSlider = NSSlider()
    private let trashSlider = NSSlider()
    private let borderColorPopup = NSPopUpButton()
    private let borderColorWell = NSColorWell()
    private let indicatorPopup = NSPopUpButton()
    private let indicatorColorPopup = NSPopUpButton()
    private let indicatorColorWell = NSColorWell()
    private let transparencyLabel = NSTextField(labelWithString: "")
    private let iconLabel = NSTextField(labelWithString: "")
    private let borderLabel = NSTextField(labelWithString: "")
    private let trashLabel = NSTextField(labelWithString: "")

    func show() {
        if window == nil {
            NSApp.applicationIconImage = makeDockbarIcon()
            build()
        }
        syncControls()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        refreshAllBars()
    }

    var isOpen: Bool { return window?.isVisible ?? false }
    var isKey: Bool { return window?.isKeyWindow ?? false }

    func close() { window?.close() }

    func windowDidBecomeKey(_ notification: Notification) { refreshAllBars() }
    func windowDidResignKey(_ notification: Notification) { refreshAllBars() }

    // MARK: building

    private func configure(_ slider: NSSlider, min: Double, max: Double) {
        slider.minValue = min
        slider.maxValue = max
        slider.target = self
        slider.action = #selector(changed(_:))
        slider.isContinuous = true
        slider.widthAnchor.constraint(equalToConstant: 200).isActive = true
    }

    private func row(_ title: String, _ views: [NSView]) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let stack = NSStackView(views: [label] + views)
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.alignment = .centerY
        return stack
    }

    private func valueLabel(_ label: NSTextField) -> NSTextField {
        label.widthAnchor.constraint(equalToConstant: 56).isActive = true
        return label
    }

    private func build() {
        weekdayPopup.addItems(withTitles: ["None", "Short (Sat)", "Long (Saturday)"])
        datePopup.addItems(withTitles: ["None", "Dec 12", "Dec 12, 2026", "12/12", "12/12/2026"])
        hourPopup.addItems(withTitles: ["12-hour", "24-hour"])
        for popup in [weekdayPopup, datePopup, hourPopup] {
            popup.target = self
            popup.action = #selector(changed(_:))
        }
        for check in [timeCheck, secondsCheck, ampmCheck, hideClockCheck, glassClearCheck] {
            check.target = self
            check.action = #selector(changed(_:))
        }
        configure(clockSizeSlider, min: 10, max: 26)
        glassTintWell.target = self
        glassTintWell.action = #selector(changed(_:))
        glassTintWell.widthAnchor.constraint(equalToConstant: 44).isActive = true
        glassTintWell.heightAnchor.constraint(equalToConstant: 24).isActive = true
        configure(glassTintSlider, min: 0, max: 100)
        glassTintSlider.widthAnchor.constraint(equalToConstant: 120).isActive = true

        colorModePopup.addItems(withTitles: ["Automatic gray (follows light/dark mode)", "Match menu bar (Liquid Glass)", "Custom color"])
        colorModePopup.target = self
        colorModePopup.action = #selector(changed(_:))

        colorWell.target = self
        colorWell.action = #selector(changed(_:))
        colorWell.widthAnchor.constraint(equalToConstant: 44).isActive = true
        colorWell.heightAnchor.constraint(equalToConstant: 24).isActive = true

        menuColorPopup.addItems(withTitles: ["Automatic", "Light", "Dark", "Custom color"])
        menuColorPopup.target = self
        menuColorPopup.action = #selector(changed(_:))
        menuColorWell.target = self
        menuColorWell.action = #selector(changed(_:))
        menuColorWell.widthAnchor.constraint(equalToConstant: 44).isActive = true
        menuColorWell.heightAnchor.constraint(equalToConstant: 24).isActive = true
        menuTextField.placeholderString = "none"
        menuTextField.delegate = self
        menuTextField.widthAnchor.constraint(equalToConstant: 140).isActive = true
        ghostCheckbox.target = self
        ghostCheckbox.action = #selector(changed(_:))
        borderColorPopup.addItems(withTitles: ["Automatic", "Custom color"])
        indicatorPopup.addItems(withTitles: ["Border", "Dots", "Tabs"])
        indicatorColorPopup.addItems(withTitles: ["Automatic", "Custom color"])
        for popup in [borderColorPopup, indicatorPopup, indicatorColorPopup] {
            popup.target = self
            popup.action = #selector(changed(_:))
        }
        for well in [borderColorWell, indicatorColorWell] {
            well.target = self
            well.action = #selector(changed(_:))
            well.widthAnchor.constraint(equalToConstant: 44).isActive = true
            well.heightAnchor.constraint(equalToConstant: 24).isActive = true
        }
        configure(transparencySlider, min: 0, max: 90)
        configure(iconSlider, min: 16, max: 64)
        configure(borderSlider, min: 0, max: 10)
        configure(trashSlider, min: 32, max: 160)

        let matchButton = NSButton(title: "Match System Settings", target: self, action: #selector(matchSystem(_:)))
        let resetButton = NSButton(title: "Reset All to Defaults", target: self, action: #selector(resetAll(_:)))

        let colorRow = row("Dockbar color", [colorModePopup, colorWell])

        func tab(_ title: String, _ rows: [NSView]) -> NSTabViewItem {
            let stack = NSStackView(views: rows)
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 14
            stack.translatesAutoresizingMaskIntoConstraints = false
            let container = NSView()
            container.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
                stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            ])
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = container
            return item
        }

        let tabs = NSTabView()
        tabs.addTabViewItem(tab("Clock", [
            row("Weekday", [weekdayPopup]),
            row("Date", [datePopup]),
            row("Time", [timeCheck, hourPopup, secondsCheck, ampmCheck]),
            row("Clock size", [clockSizeSlider, valueLabel(clockSizeLabel)]),
            row("", [hideClockCheck]),
        ]))
        tabs.addTabViewItem(tab("Appearance", [
            colorRow,
            row("Glass (Match menu bar)", [glassClearCheck, glassTintWell, glassTintSlider, valueLabel(glassTintLabel)]),
            row("Transparency", [transparencySlider, valueLabel(transparencyLabel)]),
        ]))
        tabs.addTabViewItem(tab("Icons", [
            row("Icon size", [iconSlider, valueLabel(iconLabel)]),
            row("Menu button text (max 12)", [menuTextField]),
            row("Menu button text color", [menuColorPopup, menuColorWell]),
            row("Desktop Trash icon size", [trashSlider, valueLabel(trashLabel), matchButton]),
        ]))
        tabs.addTabViewItem(tab("Running Apps", [
            row("Active icon border size", [borderSlider, valueLabel(borderLabel)]),
            row("Active icon border color", [borderColorPopup, borderColorWell]),
            row("Running app indicator", [indicatorPopup]),
            row("Indicator color", [indicatorColorPopup, indicatorColorWell]),
            row("Minimized apps", [ghostCheckbox]),
        ]))
        tabs.translatesAutoresizingMaskIntoConstraints = false
        tabs.widthAnchor.constraint(equalToConstant: 720).isActive = true
        tabs.heightAnchor.constraint(equalToConstant: 270).isActive = true

        let iconView = NSImageView(image: makeDockbarIcon())
        iconView.widthAnchor.constraint(equalToConstant: 48).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let titleLabel = NSTextField(labelWithString: "Dockbar")
        titleLabel.font = NSFont.systemFont(ofSize: 20, weight: .semibold)
        let subtitleLabel = NSTextField(labelWithString: "A Windows-style taskbar for macOS")
        subtitleLabel.textColor = .secondaryLabelColor
        let titles = NSStackView(views: [titleLabel, subtitleLabel])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 2
        let header = NSStackView(views: [iconView, titles])
        header.orientation = .horizontal
        header.spacing = 12
        header.alignment = .centerY

        let buttons = NSStackView(views: [resetButton])
        buttons.orientation = .horizontal
        let outer = NSStackView(views: [header, tabs, buttons])
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 14
        outer.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 18, right: 16)

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 400),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Dockbar Settings"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = outer
        w.setContentSize(outer.fittingSize)
        w.center()
        window = w
    }

    func controlTextDidChange(_ obj: Notification) {
        changed(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSColorPanel.shared.close()
        DispatchQueue.main.async { refreshAllBars() }
    }

    // MARK: values

    private func syncControls() {
        let s = settings
        weekdayPopup.selectItem(at: SettingsController.weekdayModes.firstIndex(of: s.clockWeekday) ?? 1)
        datePopup.selectItem(at: SettingsController.dateModes.firstIndex(of: s.clockDate) ?? 1)
        timeCheck.state = s.clockShowTime ? .on : .off
        hourPopup.selectItem(at: s.clock24 ? 1 : 0)
        secondsCheck.state = s.clockSeconds ? .on : .off
        ampmCheck.state = s.clockAMPM ? .on : .off
        hideClockCheck.state = s.clockHidden ? .on : .off
        clockSizeSlider.doubleValue = s.clockSize
        glassClearCheck.state = s.glassClear ? .on : .off
        glassTintWell.color = NSColor(srgbRed: CGFloat(s.glassTintR), green: CGFloat(s.glassTintG),
                                      blue: CGFloat(s.glassTintB), alpha: 1)
        glassTintSlider.doubleValue = s.glassTint * 100
        colorModePopup.selectItem(at: s.matchMenuBar ? 1 : (s.customColor ? 2 : 0))
        colorWell.color = NSColor(srgbRed: CGFloat(s.colorR), green: CGFloat(s.colorG),
                                  blue: CGFloat(s.colorB), alpha: 1)
        colorWell.isEnabled = s.customColor
        transparencySlider.doubleValue = s.transparency * 100
        iconSlider.doubleValue = s.iconSize
        borderSlider.doubleValue = s.boxPadding
        ghostCheckbox.state = s.ghostHidden ? .on : .off
        menuTextField.stringValue = s.menuText
        borderColorPopup.selectItem(at: s.borderColorCustom ? 1 : 0)
        borderColorWell.color = NSColor(srgbRed: CGFloat(s.borderR), green: CGFloat(s.borderG),
                                        blue: CGFloat(s.borderB), alpha: 1)
        indicatorPopup.selectItem(at: ["border", "dots", "tabs"].firstIndex(of: s.indicatorStyle) ?? 0)
        indicatorColorPopup.selectItem(at: s.indicatorColorCustom ? 1 : 0)
        indicatorColorWell.color = NSColor(srgbRed: CGFloat(s.indicatorR), green: CGFloat(s.indicatorG),
                                           blue: CGFloat(s.indicatorB), alpha: 1)
        updateEnabled(s)
        let colorModes = ["auto", "light", "dark", "custom"]
        menuColorPopup.selectItem(at: colorModes.firstIndex(of: s.menuTextColor) ?? 0)
        menuColorWell.color = NSColor(srgbRed: CGFloat(s.menuColorR), green: CGFloat(s.menuColorG),
                                      blue: CGFloat(s.menuColorB), alpha: 1)
        menuColorWell.isEnabled = s.menuTextColor == "custom"
        trashSlider.doubleValue = s.trashIconSize
        updateLabels()
    }

    /// The border options only apply to the border style; the indicator color only to dots and tabs.
    private func updateEnabled(_ s: Settings) {
        let border = s.indicatorStyle == "border"
        borderSlider.isEnabled = border
        borderColorPopup.isEnabled = border
        borderColorWell.isEnabled = border && s.borderColorCustom
        indicatorColorPopup.isEnabled = !border
        indicatorColorWell.isEnabled = !border && s.indicatorColorCustom
    }

    private func updateLabels() {
        transparencyLabel.stringValue = "\(Int(transparencySlider.doubleValue.rounded()))%"
        iconLabel.stringValue = "\(Int(iconSlider.doubleValue.rounded())) pt"
        borderLabel.stringValue = "\(Int(borderSlider.doubleValue.rounded())) pt"
        trashLabel.stringValue = "\(Int(trashSlider.doubleValue.rounded())) pt"
        clockSizeLabel.stringValue = "\(Int(clockSizeSlider.doubleValue.rounded())) pt"
        glassTintLabel.stringValue = "\(Int(glassTintSlider.doubleValue.rounded()))%"
    }

    @objc private func changed(_ sender: Any?) {
        var s = settings
        s.clockWeekday = SettingsController.weekdayModes[max(0, weekdayPopup.indexOfSelectedItem)]
        s.clockDate = SettingsController.dateModes[max(0, datePopup.indexOfSelectedItem)]
        s.clockShowTime = timeCheck.state == .on
        s.clock24 = hourPopup.indexOfSelectedItem == 1
        s.clockSeconds = secondsCheck.state == .on
        s.clockAMPM = ampmCheck.state == .on
        s.clockHidden = hideClockCheck.state == .on
        s.clockSize = clockSizeSlider.doubleValue.rounded()
        s.glassClear = glassClearCheck.state == .on
        s.glassTint = (glassTintSlider.doubleValue).rounded() / 100
        if let c = glassTintWell.color.usingColorSpace(.sRGB) {
            s.glassTintR = Double(c.redComponent)
            s.glassTintG = Double(c.greenComponent)
            s.glassTintB = Double(c.blueComponent)
        }
        s.matchMenuBar = colorModePopup.indexOfSelectedItem == 1
        s.customColor = colorModePopup.indexOfSelectedItem == 2
        if let c = colorWell.color.usingColorSpace(.sRGB) {
            s.colorR = Double(c.redComponent)
            s.colorG = Double(c.greenComponent)
            s.colorB = Double(c.blueComponent)
        }
        s.transparency = (transparencySlider.doubleValue / 100 * 100).rounded() / 100
        s.iconSize = iconSlider.doubleValue.rounded()
        s.boxPadding = borderSlider.doubleValue.rounded()
        s.ghostHidden = ghostCheckbox.state == .on
        if menuTextField.stringValue.count > 12 {
            menuTextField.stringValue = String(menuTextField.stringValue.prefix(12))
        }
        s.menuText = menuTextField.stringValue
        let colorModes = ["auto", "light", "dark", "custom"]
        s.menuTextColor = colorModes[max(0, menuColorPopup.indexOfSelectedItem)]
        if let c = menuColorWell.color.usingColorSpace(.sRGB) {
            s.menuColorR = Double(c.redComponent)
            s.menuColorG = Double(c.greenComponent)
            s.menuColorB = Double(c.blueComponent)
        }
        menuColorWell.isEnabled = s.menuTextColor == "custom"
        s.borderColorCustom = borderColorPopup.indexOfSelectedItem == 1
        if let c = borderColorWell.color.usingColorSpace(.sRGB) {
            s.borderR = Double(c.redComponent)
            s.borderG = Double(c.greenComponent)
            s.borderB = Double(c.blueComponent)
        }
        s.indicatorStyle = ["border", "dots", "tabs"][max(0, indicatorPopup.indexOfSelectedItem)]
        s.indicatorColorCustom = indicatorColorPopup.indexOfSelectedItem == 1
        if let c = indicatorColorWell.color.usingColorSpace(.sRGB) {
            s.indicatorR = Double(c.redComponent)
            s.indicatorG = Double(c.greenComponent)
            s.indicatorB = Double(c.blueComponent)
        }
        updateEnabled(s)
        s.trashIconSize = trashSlider.doubleValue.rounded()
        settings = s
        settings.save()
        colorWell.isEnabled = s.customColor
        updateLabels()
        applyAllSettings()
    }

    /// Reads Finder's current desktop icon size once and uses it for the Trash.
    @objc private func matchSystem(_ sender: Any?) {
        let m = desktopIconMetrics()
        settings.trashIconSize = Double(m.icon)
        settings.trashTextSize = Double(m.text)
        settings.save()
        syncControls()
        applyAllSettings()
    }

    @objc private func resetAll(_ sender: Any?) {
        var s = Settings()
        let m = desktopIconMetrics()
        s.trashIconSize = Double(m.icon)
        s.trashTextSize = Double(m.text)
        settings = s
        settings.save()
        syncControls()
        applyAllSettings()
    }
}

/// A small app icon for the settings window: a gray tile with a taskbar along the bottom.
func makeDockbarIcon() -> NSImage {
    return NSImage(size: NSSize(width: 128, height: 128), flipped: false) { _ in
        let tile = NSRect(x: 12.5, y: 12.5, width: 103, height: 103)
        let shape = NSBezierPath(roundedRect: tile, xRadius: 23, yRadius: 23)
        NSGradient(colors: [NSColor(srgbRed: 0.42, green: 0.46, blue: 0.56, alpha: 1),
                            NSColor(srgbRed: 0.16, green: 0.17, blue: 0.22, alpha: 1)])?.draw(in: shape, angle: -90)
        let bar = NSRect(x: 26, y: 26, width: 76, height: 24)
        NSColor.white.withAlphaComponent(0.88).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 8, yRadius: 8).fill()
        for i in 0..<4 {
            let r = NSRect(x: 32 + CGFloat(i) * 17, y: 31, width: 14, height: 14)
            (i == 1 ? NSColor(srgbRed: 0.2, green: 0.5, blue: 1.0, alpha: 1)
                    : NSColor.black.withAlphaComponent(0.35)).setFill()
            NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
        }
        NSColor.white.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: NSRect(x: 30, y: 66, width: 68, height: 34), xRadius: 6, yRadius: 6).fill()
        return true
    }
}
