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
    private let showDesktopCheck = NSButton(checkboxWithTitle: "Show a Show Desktop button next to the clock", target: nil, action: nil)
    private let greenFillsCheck = NSButton(checkboxWithTitle: "Green button fills the screen (Option-click for full screen)", target: nil, action: nil)
    private let doubleClickCheck = NSButton(checkboxWithTitle: "Double-click a title bar for full screen", target: nil, action: nil)
    private let clockActionPopup = NSPopUpButton()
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
    private let logoWell = NSImageView()
    private let logoSizeSlider = NSSlider()
    private let logoSizeLabel = NSTextField(labelWithString: "")
    private let logoCoverCheck = NSButton(checkboxWithTitle: "Hide the original logo behind it", target: nil, action: nil)
    private var quickEditor: PathListEditor?
    private var favoritesEditor: PathListEditor?
    private let replaceAppleCheck = NSButton(checkboxWithTitle: "Replace the Apple menu: clicking the Apple logo opens this menu (Option-click for the real one)", target: nil, action: nil)
    private let positionPopup = NSPopUpButton()
    private let showTrashCheck = NSButton(checkboxWithTitle: "Show on desktop", target: nil, action: nil)
    private let trashMenuCheck = NSButton(checkboxWithTitle: "Add to Apple menu", target: nil, action: nil)
    private let menuLeftCheck = NSButton(checkboxWithTitle: "Keep menu button at the left", target: nil, action: nil)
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
        for popup in [weekdayPopup, datePopup, hourPopup, clockActionPopup] {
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
        positionPopup.addItems(withTitles: ["Left", "Centered"])
        doubleClickCheck.target = self
        doubleClickCheck.action = #selector(changed(_:))
        greenFillsCheck.target = self
        greenFillsCheck.action = #selector(changed(_:))
        showDesktopCheck.target = self
        showDesktopCheck.action = #selector(changed(_:))
        positionPopup.target = self
        positionPopup.action = #selector(changed(_:))
        menuLeftCheck.target = self
        menuLeftCheck.action = #selector(changed(_:))
        replaceAppleCheck.target = self
        replaceAppleCheck.action = #selector(changed(_:))
        showTrashCheck.target = self
        showTrashCheck.action = #selector(changed(_:))
        trashMenuCheck.target = self
        trashMenuCheck.action = #selector(changed(_:))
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

        // Apple Menu: the lists behind dockbar's Apple-style menu.
        let quick = PathListEditor(store: quickAccessStore, rowType: "dev.dockbar.quickrow", appsOnly: false,
                                   window: { [weak self] in self?.window })
        let favorites = PathListEditor(store: favoriteAppsStore, rowType: "dev.dockbar.favrow", appsOnly: true,
                                       window: { [weak self] in self?.window })
        quickEditor = quick
        favoritesEditor = favorites
        func column(_ title: String, _ editor: PathListEditor) -> NSView {
            let heading = NSTextField(labelWithString: title)
            heading.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            let stack = NSStackView(views: [heading, editor.scroll, editor.buttons])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 6
            return stack
        }
        let columns = NSStackView(views: [column("Folders and files (top of the menu)", quick),
                                          column("Favorite apps (below the divider)", favorites)])
        columns.orientation = .horizontal
        columns.alignment = .top
        columns.spacing = 20
        let appleHint = NSTextField(labelWithString: "Drag folders, files or apps in from Finder, or use +. Drag rows to reorder.")
        appleHint.textColor = .secondaryLabelColor

        // Custom Apple logo: drop a PNG on the box.
        logoWell.isEditable = true
        logoWell.imageScaling = .scaleProportionallyUpOrDown
        logoWell.imageFrameStyle = .grayBezel
        logoWell.target = self
        logoWell.action = #selector(logoDropped(_:))
        logoWell.translatesAutoresizingMaskIntoConstraints = false
        logoWell.widthAnchor.constraint(equalToConstant: 64).isActive = true
        logoWell.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let chooseLogoButton = NSButton(title: "Choose\u{2026}", target: self, action: #selector(chooseLogo(_:)))
        let removeLogoButton = NSButton(title: "Remove", target: self, action: #selector(removeLogo(_:)))
        let logoButtons = NSStackView(views: [chooseLogoButton, removeLogoButton])
        logoButtons.orientation = .vertical
        logoButtons.alignment = .leading
        logoButtons.spacing = 6
        let logoHint = NSTextField(labelWithString: "Drag a PNG into the box to replace the Apple logo.")
        logoHint.textColor = .secondaryLabelColor
        configure(logoSizeSlider, min: 10, max: 28)
        logoCoverCheck.target = self
        logoCoverCheck.action = #selector(changed(_:))

        let tabs = NSTabView()
        tabs.addTabViewItem(tab("Clock", [
            row("Weekday", [weekdayPopup]),
            row("Date", [datePopup]),
            row("Time", [timeCheck, hourPopup, secondsCheck, ampmCheck]),
            row("Clock size", [clockSizeSlider, valueLabel(clockSizeLabel)]),
            row("Click on the clock", [clockActionPopup]),
            row("Show Desktop", [showDesktopCheck]),
            row("", [hideClockCheck]),
        ]))
        tabs.addTabViewItem(tab("Appearance", [
            colorRow,
            row("Glass (Match menu bar)", [glassClearCheck, glassTintWell, glassTintSlider, valueLabel(glassTintLabel)]),
            row("Transparency", [transparencySlider, valueLabel(transparencyLabel)]),
        ]))
        tabs.addTabViewItem(tab("Icons", [
            row("Icon size", [iconSlider, valueLabel(iconLabel)]),
            row("Icon position", [positionPopup, menuLeftCheck]),
            row("Menu button text (max 12)", [menuTextField]),
            row("Menu button text color", [menuColorPopup, menuColorWell]),
            row("Desktop Trash", [showTrashCheck, trashMenuCheck]),
            row("Desktop Trash icon size", [trashSlider, valueLabel(trashLabel), matchButton]),
        ]))
        tabs.addTabViewItem(tab("Running Apps", [
            row("Active icon border size", [borderSlider, valueLabel(borderLabel)]),
            row("Active icon border color", [borderColorPopup, borderColorWell]),
            row("Running app indicator", [indicatorPopup]),
            row("Indicator color", [indicatorColorPopup, indicatorColorWell]),
            row("Minimized apps", [ghostCheckbox]),
            row("Green button", [greenFillsCheck]),
            row("Title bar", [doubleClickCheck]),
        ]))
        tabs.addTabViewItem(tab("Apple Menu", [replaceAppleCheck, columns, appleHint,
                                               row("Custom Apple logo", [logoWell, logoButtons, logoHint]),
                                               row("Logo size", [logoSizeSlider, valueLabel(logoSizeLabel), logoCoverCheck])]))
        tabs.translatesAutoresizingMaskIntoConstraints = false
        tabs.widthAnchor.constraint(equalToConstant: 720).isActive = true
        tabs.heightAnchor.constraint(equalToConstant: 350).isActive = true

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
        // Explicit width so the right-hand padding matches the left (the tab view is 720 pt wide).
        let fit = outer.fittingSize
        w.setContentSize(NSSize(width: max(fit.width, 720 + 32), height: fit.height))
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
        quickEditor?.reload()
        favoritesEditor?.reload()
        replaceAppleCheck.state = s.replaceAppleMenu ? .on : .off
        showDesktopCheck.state = s.showDesktopButton ? .on : .off
        greenFillsCheck.state = s.greenFills ? .on : .off
        doubleClickCheck.state = s.doubleClickFull ? .on : .off
        logoSizeSlider.doubleValue = s.appleLogoSize
        logoCoverCheck.state = s.appleLogoCover ? .on : .off
        logoWell.image = FileManager.default.fileExists(atPath: appleLogoFile.path) ? NSImage(contentsOf: appleLogoFile) : nil
        weekdayPopup.selectItem(at: SettingsController.weekdayModes.firstIndex(of: s.clockWeekday) ?? 1)
        datePopup.selectItem(at: SettingsController.dateModes.firstIndex(of: s.clockDate) ?? 1)
        timeCheck.state = s.clockShowTime ? .on : .off
        hourPopup.selectItem(at: s.clock24 ? 1 : 0)
        fillClockActions(selected: s.clockAction)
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
        positionPopup.selectItem(at: s.centerIcons ? 1 : 0)
        menuLeftCheck.state = s.menuStaysLeft ? .on : .off
        showTrashCheck.state = s.showTrash ? .on : .off
        trashMenuCheck.state = s.trashInMenu ? .on : .off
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
        menuLeftCheck.isEnabled = s.centerIcons
        trashSlider.isEnabled = s.showTrash
    }

    /// Lists the system's keyboard shortcuts (read-only) so one can be chosen for a click on the clock.
    private func fillClockActions(selected: String) {
        clockActionPopup.removeAllItems()
        func add(_ title: String, _ id: String) {
            clockActionPopup.addItem(withTitle: title)
            clockActionPopup.lastItem?.representedObject = id
        }
        add("Do nothing", "none")
        let shortcuts = loadSystemShortcuts()
        for shortcut in shortcuts { add("\(shortcut.name)    \(shortcut.text)", String(shortcut.id)) }
        if selected != "none", !shortcuts.contains(where: { String($0.id) == selected }) {
            add("Unavailable shortcut (#\(selected))", selected)
        }
        if let index = (0..<clockActionPopup.numberOfItems).first(where: {
            (clockActionPopup.item(at: $0)?.representedObject as? String) == selected
        }) {
            clockActionPopup.selectItem(at: index)
        }
    }

    private func updateLabels() {
        transparencyLabel.stringValue = "\(Int(transparencySlider.doubleValue.rounded()))%"
        iconLabel.stringValue = "\(Int(iconSlider.doubleValue.rounded())) pt"
        borderLabel.stringValue = "\(Int(borderSlider.doubleValue.rounded())) pt"
        trashLabel.stringValue = "\(Int(trashSlider.doubleValue.rounded())) pt"
        logoSizeLabel.stringValue = "\(Int(logoSizeSlider.doubleValue.rounded())) pt"
        clockSizeLabel.stringValue = "\(Int(clockSizeSlider.doubleValue.rounded())) pt"
        glassTintLabel.stringValue = "\(Int(glassTintSlider.doubleValue.rounded()))%"
    }

    @objc private func changed(_ sender: Any?) {
        var s = settings
        s.clockWeekday = SettingsController.weekdayModes[max(0, weekdayPopup.indexOfSelectedItem)]
        s.clockDate = SettingsController.dateModes[max(0, datePopup.indexOfSelectedItem)]
        s.clockShowTime = timeCheck.state == .on
        s.clock24 = hourPopup.indexOfSelectedItem == 1
        s.clockAction = (clockActionPopup.selectedItem?.representedObject as? String) ?? s.clockAction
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
        s.centerIcons = positionPopup.indexOfSelectedItem == 1
        s.menuStaysLeft = menuLeftCheck.state == .on
        s.showTrash = showTrashCheck.state == .on
        s.replaceAppleMenu = replaceAppleCheck.state == .on
        s.showDesktopButton = showDesktopCheck.state == .on
        s.greenFills = greenFillsCheck.state == .on
        s.doubleClickFull = doubleClickCheck.state == .on
        s.appleLogoSize = logoSizeSlider.doubleValue.rounded()
        s.appleLogoCover = logoCoverCheck.state == .on
        s.trashInMenu = trashMenuCheck.state == .on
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

    @objc private func logoDropped(_ sender: NSImageView) {
        saveAppleLogo(sender.image)
    }

    @objc private func chooseLogo(_ sender: Any?) {
        guard let w = window else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedFileTypes = ["png"]
        panel.prompt = "Use"
        panel.beginSheetModal(for: w) { [weak self] response in
            guard response == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return }
            self?.logoWell.image = image
            saveAppleLogo(image)
        }
    }

    @objc private func removeLogo(_ sender: Any?) {
        logoWell.image = nil
        saveAppleLogo(nil)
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


/// An editable list of paths: a table with + and -, drag-in from Finder and drag-to-reorder.
final class PathListEditor: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    let buttons = NSStackView()
    private let table = NSTableView()
    private let store: QuickAccessStore
    private let rowType: NSPasteboard.PasteboardType
    private let appsOnly: Bool
    private let windowProvider: () -> NSWindow?

    init(store: QuickAccessStore, rowType: String, appsOnly: Bool, window: @escaping () -> NSWindow?) {
        self.store = store
        self.rowType = NSPasteboard.PasteboardType(rowType)
        self.appsOnly = appsOnly
        self.windowProvider = window
        super.init()

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        column.width = 320
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 26
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([.fileURL, self.rowType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)

        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 330).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 100).isActive = true

        let add = NSButton(title: "+", target: self, action: #selector(addRows(_:)))
        let remove = NSButton(title: "\u{2212}", target: self, action: #selector(removeRows(_:)))
        buttons.setViews([add, remove], in: .leading)
        buttons.orientation = .horizontal
        buttons.spacing = 8
    }

    func reload() { table.reloadData() }

    private func accepts(_ path: String) -> Bool {
        return !appsOnly || (path as NSString).pathExtension == "app"
    }

    @objc private func addRows(_ sender: Any?) {
        guard let w = windowProvider() else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = !appsOnly
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        if appsOnly {
            panel.allowedFileTypes = ["app"]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        }
        panel.beginSheetModal(for: w) { [weak self] response in
            guard response == .OK, let self = self else { return }
            self.store.insert(panel.urls.map { $0.path }.filter { self.accepts($0) }, at: Int.max)
            self.table.reloadData()
        }
    }

    @objc private func removeRows(_ sender: Any?) {
        let rows = Array(table.selectedRowIndexes)
        guard !rows.isEmpty else { return }
        store.remove(rows: rows)
        table.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        return store.paths.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < store.paths.count else { return nil }
        let path = store.paths[row]
        let image = NSImageView(image: NSWorkspace.shared.icon(forFile: path))
        image.imageScaling = .scaleProportionallyUpOrDown
        image.widthAnchor.constraint(equalToConstant: 18).isActive = true
        image.heightAnchor.constraint(equalToConstant: 18).isActive = true
        let name = NSTextField(labelWithString: FileManager.default.displayName(atPath: path))
        name.lineBreakMode = .byTruncatingTail
        let detail = NSTextField(labelWithString: (path as NSString).abbreviatingWithTildeInPath)
        detail.textColor = .secondaryLabelColor
        detail.font = NSFont.systemFont(ofSize: 11)
        detail.lineBreakMode = .byTruncatingMiddle
        let stack = NSStackView(views: [image, name, detail])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        let item = NSPasteboardItem()
        item.setString(String(row), forType: rowType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo,
                   proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        tableView.setDropRow(row, dropOperation: .above)
        if info.draggingPasteboard.types?.contains(rowType) == true { return .move }
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.contains(where: { accepts($0.path) }) ? .copy : []
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
                   row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let pasteboard = info.draggingPasteboard
        if pasteboard.types?.contains(rowType) == true {
            let rows = (pasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: rowType) }.compactMap { Int($0) }
            store.move(rows: rows, to: row)
        } else {
            let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                              options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            store.insert(urls.map { $0.path }.filter { accepts($0) }, at: row)
        }
        tableView.reloadData()
        return true
    }
}
