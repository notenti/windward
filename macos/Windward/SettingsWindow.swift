// The Settings window (the set-once options, kept out of the menu bar menu) and the first-launch welcome.

import Cocoa

@MainActor
final class SettingsWindowController: NSWindowController {
    private let changed: () -> Void
    private let pixels = NSPopUpButton()
    private let smoothness = NSPopUpButton()
    private let battery = NSPopUpButton()
    private let login = NSButton(checkboxWithTitle: "Open Windward at login", target: nil, action: nil)

    /// `changed` is called after a setting that the wallpaper needs to hear about changes.
    init(changed: @escaping () -> Void) {
        self.changed = changed
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 200),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Windward Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)

        pixels.addItems(withTitles: PIXEL_SIZES.map(\.name))
        smoothness.addItems(withTitles: FRAME_RATES.map { "\($0.name) (\($0.fps) frames a second)" })
        battery.addItems(withTitles: BATTERY_MODES.map { $0.id == "slow" ? "\($0.name) (4 frames a second)" : $0.name })
        for (control, action) in [(pixels, #selector(pickPixels)), (smoothness, #selector(pickSmoothness)), (battery, #selector(pickBattery))] {
            control.target = self; control.action = action
        }
        login.target = self; login.action = #selector(toggleLogin)

        let note = NSTextField(wrappingLabelWithString: "Windward also slows down by itself in Low Power Mode and when your Mac is hot, and pauses when nobody can see the desktop.")
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 280

        func right(_ s: String) -> NSTextField { let l = NSTextField(labelWithString: s); l.alignment = .right; return l }
        let grid = NSGridView(views: [
            [right("Pixel size:"), pixels],
            [right("Smoothness:"), smoothness],
            [right("On battery:"), battery],
            [NSGridCell.emptyContentView, note],
            [NSGridCell.emptyContentView, login],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.row(at: 4).topPadding = 6
        grid.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
        ])
        window.contentView = content
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func showWindow(_ sender: Any?) {
        // read the settings fresh each time: Open at Login can also change in System Settings
        pixels.selectItem(at: PIXEL_SIZES.firstIndex { $0.scale == Settings.scale } ?? 1)
        smoothness.selectItem(at: FRAME_RATES.firstIndex { $0.fps == Settings.fps } ?? 2)
        battery.selectItem(at: BATTERY_MODES.firstIndex { $0.id == Settings.battery } ?? 0)
        login.state = LoginItem.isOn ? .on : .off
        super.showWindow(sender)
    }

    @objc private func pickPixels() { Settings.scale = PIXEL_SIZES[pixels.indexOfSelectedItem].scale; changed() }
    @objc private func pickSmoothness() { Settings.fps = FRAME_RATES[smoothness.indexOfSelectedItem].fps; changed() }
    @objc private func pickBattery() { Settings.battery = BATTERY_MODES[battery.indexOfSelectedItem].id; changed() }
    @objc private func toggleLogin() {
        LoginItem.set(login.state == .on)
        login.state = LoginItem.isOn ? .on : .off
    }
}

/// The welcome's window: a small card under the menu bar icon.
///
/// A panel that doesn't activate the app, so it appears and takes clicks while you're in another app: macOS
/// won't let a menu bar app bring itself forward, and a popover from an app in the background is never drawn.
/// It's a real window, so VoiceOver can reach it, and it announces itself when it appears. It doesn't take the
/// keyboard from the app you're in until you click it. Got It, Escape or a click anywhere else closes it.
@MainActor
final class WelcomePanel: NSPanel {
    /// Called once, however it closes.
    var onClose: (() -> Void)?
    private let controller: NSViewController
    private var clicksElsewhere: Any?

    init(content: NSViewController, below button: NSStatusBarButton, title: String = "Welcome to Windward") {
        controller = content
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        self.title = title // not drawn; it's what VoiceOver calls the window

        // the popover look: the system's popover material, rounded
        let card = NSVisualEffectView()
        card.material = .popover
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 12
        card.layer?.masksToBounds = true
        let view = content.view
        view.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: card.topAnchor),
            view.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
        contentView = card
        card.layoutSubtreeIfNeeded()
        let size = card.fittingSize
        setContentSize(size)

        // just under the icon, centred on it but kept on the screen
        if let w = button.window {
            let icon = w.convertToScreen(button.convert(button.bounds, to: nil))
            let visible = (w.screen ?? NSScreen.main)?.visibleFrame ?? icon
            let x = min(max(icon.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
            setFrameOrigin(NSPoint(x: x.rounded(), y: (icon.minY - size.height - 6).rounded()))
        }
    }

    // takes the keyboard once clicked (so Return presses Got It), without bringing the app forward
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }

    /// `announce`: what VoiceOver says as it opens, if anything.
    func present(announce: String? = "Windward: your shore is on the desktop. Windward lives in the menu bar.") {
        orderFrontRegardless()
        clicksElsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        guard let announce else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: announce,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    override func close() {
        if let m = clicksElsewhere { NSEvent.removeMonitor(m); clicksElsewhere = nil }
        super.close()
        let done = onClose
        onClose = nil
        done?()
    }
}

/// What the welcome says, shown once the first shore is on the desktop, until it has been seen.
@MainActor
final class WelcomeViewController: NSViewController {
    private let place: String?
    private let close: () -> Void
    private let login = NSSwitch()

    /// `place` is what's on the desktop now, "Waimea Bay · North Shore · Oʻahu".
    init(place: String?, close: @escaping () -> Void) {
        self.place = place
        self.close = close
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let width: CGFloat = 280
        let title = NSTextField(labelWithString: "Your beach is on the desktop")
        title.font = .systemFont(ofSize: NSFont.systemFontSize + 2, weight: .semibold)
        var views: [NSView] = [title]
        let today = place.map { NSTextField(labelWithString: "Today: " + $0) }
        if let today {
            today.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            today.textColor = .secondaryLabelColor
            today.lineBreakMode = .byTruncatingTail
            views.append(today)
        }
        let body = NSTextField(wrappingLabelWithString: "Windward lives here in the menu bar. Click the waves to pick a beach, change the weather or play a whole day in a few minutes. Unless you pick one, a new beach arrives every morning.")
        body.preferredMaxLayoutWidth = width
        views.append(body)

        // Open at Login, off until you turn it on
        login.state = LoginItem.isOn ? .on : .off
        login.target = self; login.action = #selector(toggleLogin)
        login.controlSize = .small
        let loginLabel = NSTextField(labelWithString: "Open Windward at login")
        // the switch says what it's for itself, or VoiceOver reads it as just "switch, off"
        login.setAccessibilityLabel("Open Windward at login")
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let loginRow = NSStackView(views: [loginLabel, spacer, login])
        loginRow.alignment = .centerY
        views.append(loginRow)

        let done = NSButton(title: "Got It", target: self, action: #selector(gotIt))
        done.keyEquivalent = "\r"
        done.bezelColor = .controlAccentColor
        views.append(done)

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        if let today {
            stack.setCustomSpacing(10, after: today)
            today.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        }
        stack.setCustomSpacing(14, after: body)
        stack.setCustomSpacing(16, after: loginRow)
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        // the popover takes its size from this view, so say how wide it is; every row spans it
        stack.widthAnchor.constraint(equalToConstant: width + 32).isActive = true
        for row in [body, loginRow, done] {
            row.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 16).isActive = true
            row.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -16).isActive = true
        }
        view = stack
    }

    @objc private func toggleLogin() {
        LoginItem.set(login.state == .on)
        login.state = LoginItem.isOn ? .on : .off
    }
    @objc private func gotIt() { close() }
}
