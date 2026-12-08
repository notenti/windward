// Windward — a live pixel-art wallpaper for macOS.
//
// macOS has no public API for third-party live wallpapers, so like every live-wallpaper app this
// places a borderless, click-through window at desktop level (behind the desktop icons) on every
// display and every Space. The scene engine (Engine.swift, Engine/) builds and animates the place on a
// background queue, and a Metal kernel draws each frame into a layer the window server scales up crisply.
// A menu bar item holds the settings. Build with macos/build.sh.

import Cocoa
import QuartzCore
import ServiceManagement
import IOKit.ps
import Sparkle

// MARK: - Settings

// real Hawaiian beaches, drawn from OpenStreetMap layouts (Data/sites.json)
let COASTS: [(id: String, name: String, place: String)] = [
    ("waikiki", "Waikīkī Beach", "Honolulu · Oʻahu"),
    ("hanauma", "Hanauma Bay", "Southeast Oʻahu"),
    ("lanikai", "Lanikai Beach", "Windward Oʻahu"),
    ("kailua", "Kailua Beach", "Windward Oʻahu"),
    ("makapuu", "Makapuʻu Beach", "East Oʻahu"),
    ("waimea", "Waimea Bay", "North Shore · Oʻahu"),
    ("pipeline", "ʻEhukai · Pipeline", "North Shore · Oʻahu"),
    ("laniakea", "Laniākea", "North Shore · Oʻahu"),
    ("mokuleia", "Mokulēʻia", "North Shore · Oʻahu"),
    ("kaanapali", "Kāʻanapali Beach", "West Maui"),
    ("napili", "Nāpili Bay", "West Maui"),
    ("makena", "Mākena · Big Beach", "South Maui"),
    ("hookipa", "Hoʻokipa", "North Shore · Maui"),
    ("waianapanapa", "Waiʻānapanapa", "Hāna Coast · Maui"),
]
let WEATHERS: [(id: String, name: String)] = [
    ("auto", "Suits the beach"), ("clear", "Clear"), ("clouds", "Afternoon clouds"), ("marine", "Morning fog"),
    ("overcast", "Overcast"), ("showers", "Passing showers"), ("storm", "Afternoon storm"),
]
/// Screen pixels to one art pixel, across and down.
let PIXEL_SCALE = 4
let FRAME_RATES: [(fps: Int, name: String)] = [(4, "Low"), (6, "Medium"), (10, "Standard"), (15, "High")]
let BATTERY_MODES: [(id: String, name: String)] = [
    ("full", "Keep running"), ("slow", "Slow down"), ("pause", "Pause"),
]

struct Settings {
    private static let d = UserDefaults.standard
    static var coast: String { get { d.string(forKey: "coast") ?? "auto" } set { d.set(newValue, forKey: "coast") } }
    static var weather: String { get { d.string(forKey: "weather") ?? "auto" } set { d.set(newValue, forKey: "weather") } }
    static var fps: Int { get { d.object(forKey: "fps") as? Int ?? 10 } set { d.set(newValue, forKey: "fps") } }
    /// what to do on battery power: "slow", "pause" or "full"
    static var battery: String { get { d.string(forKey: "battery") ?? "full" } set { d.set(newValue, forKey: "battery") } }
    static var hud: Bool { get { d.bool(forKey: "hud") } set { d.set(newValue, forKey: "hud") } }
    /// whether the first-launch welcome has been shown
    static var welcomed: Bool { get { d.bool(forKey: "welcomed") } set { d.set(newValue, forKey: "welcomed") } }
    /// Older versions saved the previews as settings, so they came back after a restart, and could hold a
    /// beach's contents fixed or shuffled, or a pixel size. Every beach now takes the day's seed at one size, so those keys go.
    static func forgetOldSettings() {
        for k in ["fastForward", "reel", "seed", "previousCoast", "previousSeed", "scale"] { d.removeObject(forKey: k) }
    }
    /// hidden, for looking at one time of day: `defaults write app.windward.wallpaper hour -float 17.2` holds
    /// the light at that hour (relaunch to apply); `defaults delete app.windward.wallpaper hour` goes back to the clock
    static var hour: Double? { (d.object(forKey: "hour") as? NSNumber)?.doubleValue }

    /// What the engine needs to know (see Engine.set). The size comes from each display.
    static func engineSettings() -> [String: Any] {
        // every beach is laid out afresh each day, the same all day whichever beach you visit
        ["coast": coast, "seed": "daily", "weather": weather,
         "hour": hour.map { NSNumber(value: $0) } ?? NSNull()]
    }
}

// MARK: - Wallpaper window

/// One display's engine and what it shows. Everything but `deliver` is only touched on Engine.queue.
final class Display: @unchecked Sendable {
    var engine: Engine? {
        didSet {
            // the Metal layer the GPU engine draws into, set up on this queue in a transaction of its own
            guard engine != nil, let device = Shader.current?.device else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            metal.device = device
            CATransaction.commit()
        }
    }
    var paused = true
    var wantHud = false
    /// For the timing log: the size of the last drawable drawn into.
    static var lastDrawable = ""
    let metal: CAMetalLayer
    let deliver: @Sendable (Engine.Frame) -> Void

    init(metal: CAMetalLayer, deliver: @escaping @Sendable (Engine.Frame) -> Void) {
        self.metal = metal
        self.deliver = deliver
    }

    /// What the window last heard about, so it hears only about changes: the text in the corner changes
    /// once a minute, and nothing else the window shows changes between places.
    private var told: (w: Int, h: Int, hud: Engine.Hud?, place: String, conditions: String)?

    func draw(nowMs: Double) {
        guard let e = engine else { return }
        let f = e.frame(nowMs: nowMs, wantHud: wantHud, into: { [metal] w, h in
                // one drawable pixel per art pixel; the window server scales it up
                let size = CGSize(width: w, height: h)
                if metal.drawableSize != size {
                    CATransaction.begin(); CATransaction.setDisableActions(true)
                    metal.drawableSize = size
                    CATransaction.commit()
                }
                guard let d = metal.nextDrawable() else { return nil }
                Display.lastDrawable = "\(d.texture.width)x\(d.texture.height)"
                return (d.texture, d)
            })
        guard let f else { return }
        if let t = told, t.w == f.width, t.h == f.height, t.hud == f.hud, t.place == f.place, t.conditions == f.conditions { return }
        told = (f.width, f.height, f.hud, f.place, f.conditions)
        deliver(f)
    }
    /// Tell the window again on the next frame (its size or screen may have changed under the same frame).
    func retell() { told = nil }
}

/// One timer for every display, so a frame is one wakeup however many displays there are. It stops
/// altogether while nothing is visible. Scene building runs in slices on the same queue between frames.
final class Renderer: @unchecked Sendable {
    static let shared = Renderer()
    private var displays: [Display] = []
    private var timer: DispatchSourceTimer?
    private var fps = 0
    private var working = false

    private static var nowMs: Double { CACurrentMediaTime() * 1000 }

    /// Call on Engine.queue.
    func update(displays: [Display], fps: Int) {
        dispatchPrecondition(condition: .onQueue(Engine.queue))
        self.displays = displays
        let running = fps > 0 && displays.contains { !$0.paused && $0.engine != nil }
        if !running { timer?.cancel(); timer = nil; self.fps = 0; return }
        if timer != nil && fps == self.fps { return }
        timer?.cancel()
        self.fps = fps
        let interval = 1.0 / Double(fps)
        let t = DispatchSource.makeTimerSource(queue: Engine.queue)
        // a little slack lets macOS line this wakeup up with others
        t.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(max(2, Int(interval * 1000 * 0.05))))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    // `defaults write app.windward.wallpaper debugTiming -bool true` logs frame rate and cost every 10 s
    private let debugTiming = UserDefaults.standard.bool(forKey: "debugTiming")
    private var statFrames = 0, statMs = 0.0, statStart = 0.0

    private func tick() {
        let now = Renderer.nowMs
        for d in displays where !d.paused { autoreleasepool { d.draw(nowMs: now) } }
        if debugTiming {
            statFrames += 1; statMs += Renderer.nowMs - now
            if statStart == 0 { statStart = now }
            if now - statStart > 10_000 {
                let gpuMB = Double(Shader.current?.device.currentAllocatedSize ?? 0) / 1_048_576
                let gpuMs = displays.first?.engine?.lastGPUMs ?? 0
                let line = String(format: "%.1f frames/s, %.2f ms per frame (GPU %.2f ms), Metal allocated %.0f MB, drawable %@", Double(statFrames) * 1000 / (now - statStart), statMs / Double(statFrames), gpuMs, gpuMB, Display.lastDrawable)
                UserDefaults.standard.set(line, forKey: "debugTimingLast") // the system log hides NSLog text
                statFrames = 0; statMs = 0; statStart = now
            }
        }
        startWork()
    }

    /// Build new scenes and the next time of day in 12 ms slices, letting frames run in between.
    func startWork() {
        dispatchPrecondition(condition: .onQueue(Engine.queue))
        guard !working, displays.contains(where: { !$0.paused && ($0.engine?.busy ?? false) }) else { return }
        working = true
        Engine.queue.async { self.workSlice() }
    }

    private func workSlice() {
        var more = false
        for d in displays where !d.paused {
            guard let e = d.engine else { continue }
            autoreleasepool {
                switch e.work(budgetMs: 12) {
                case 1: more = true
                case 2: d.draw(nowMs: Renderer.nowMs) // the new scene replaces the old one with its first frame
                default: break
                }
            }
        }
        // a new place builds on its own queue; look again shortly rather than spin while it does
        if more { Engine.queue.asyncAfter(deadline: .now() + 0.05) { self.workSlice() } } else { working = false }
    }
}

@MainActor
final class WallpaperWindow: NSWindow {
    let screenID: CGDirectDisplayID
    private(set) var display: Display!
    /// What shows the scene: a Metal layer the GPU draws into, one drawable pixel per art pixel.
    private let metal = CAMetalLayer()
    private let hudView = HudView()
    /// What this display shows, from its latest frame, for the menu. Empty until the first frame.
    private(set) var place = "", conditions = ""
    /// Called once, when the shore first covers this display.
    var onFirstFrame: (() -> Void)?

    init(screen: NSScreen) {
        screenID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        // just above the system wallpaper, below the desktop icons
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        // see-through until the first frame, so the desktop keeps its own wallpaper while the shore is
        // built rather than going dark (see show)
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        animationBehavior = .none

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.autoresizingMask = [.width, .height]
        // one art pixel becomes a crisp block of screen pixels
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB) // the window server matches it to the display
        metal.framebufferOnly = false // the compute kernel writes the drawable directly
        metal.isOpaque = true
        metal.magnificationFilter = .nearest
        metal.minificationFilter = .nearest
        metal.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
        metal.isHidden = true
        view.layer?.addSublayer(metal)
        hudView.isHidden = true
        view.addSubview(hudView)
        contentView = view

        display = Display(metal: metal, deliver: { [weak self] frame in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(frame) } }
        })
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The art grid for this display.
    private var artSize: (w: Int, h: Int) {
        let px = convertToBacking(NSRect(origin: .zero, size: frame.size)).size, k = Double(PIXEL_SCALE)
        return (Int((Double(Int(px.width.rounded())) / k).rounded(.up)), Int((Double(Int(px.height.rounded())) / k).rounded(.up)))
    }

    /// Send the settings to this display's engine, creating it the first time. A new place, weather or size
    /// is built in the background while the old scene keeps animating.
    func configure(hud: Bool) {
        var s = Settings.engineSettings()
        let (w, h) = artSize
        s["W"] = w; s["H"] = h
        let d = display!
        Engine.queue.async {
            if d.engine == nil {
                guard let dir = Bundle.main.resourceURL else { return }
                d.engine = Engine(resources: dir)
            }
            d.wantHud = hud
            d.retell() // the display may have moved, or the Dock with it
            d.engine?.set(s)
        }
    }

    /// Follow a display that moved or changed resolution without starting over.
    func fit(to screen: NSScreen, hud: Bool) {
        if frame != screen.frame { setFrame(screen.frame, display: true) }
        configure(hud: hud)
    }

    /// Only called when something here changes (see Display.draw): the picture itself reaches the screen
    /// through the Metal layer without the main thread.
    private func show(_ f: Engine.Frame) {
        guard let view = contentView else { return }
        let bounds = view.bounds, dpr = backingScaleFactor
        let px = convertToBacking(NSRect(origin: .zero, size: frame.size)).size
        // whole-number scale, centred; any overflow is cropped by the window edge
        let k = max(1, (px.width / CGFloat(f.width)).rounded())
        let size = CGSize(width: CGFloat(f.width) * k / dpr, height: CGFloat(f.height) * k / dpr)
        let rect = CGRect(x: ((bounds.width - size.width) / 2).rounded(.down), y: ((bounds.height - size.height) / 2).rounded(.down),
                          width: size.width, height: size.height)
        if metal.frame != rect || metal.isHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            metal.frame = rect
            metal.isHidden = false
            CATransaction.commit()
        }
        place = f.place; conditions = f.conditions
        if !isOpaque {
            // the first frame: from now on the shore covers the screen, any cropped edge in the night colour
            isOpaque = true
            backgroundColor = NSColor(srgbRed: 0x0b / 255.0, green: 0x12 / 255.0, blue: 0x14 / 255.0, alpha: 1)
            onFirstFrame?() // after `place`, which the welcome and the menu show
        }
        if let hud = f.hud {
            hudView.show(hud)
            // keep clear of the Dock and the menu bar: the corner of the screen's visible area, not of the screen.
            // Set the frame only when it moves: any change to it lays out and redraws the card.
            let visible = screen?.visibleFrame ?? frame
            let fit = hudView.fittingSize
            let want = NSRect(x: visible.minX - frame.minX + 16, y: visible.minY - frame.minY + 16,
                              width: ceil(fit.width), height: ceil(fit.height))
            if hudView.frame != want { hudView.frame = want }
            if hudView.isHidden { hudView.isHidden = false }
        } else if !hudView.isHidden {
            hudView.isHidden = true
        }
    }
}

// MARK: - Conditions card

/// The card in the corner of the desktop: the beach in medium type, its area below in a softer white, then
/// a row of chips, each a few words, most with an SF Symbol (see Engine.Hud).
@MainActor
final class HudView: NSView {
    private static let ink = NSColor(srgbRed: 0.93, green: 0.95, blue: 0.95, alpha: 1)
    private let stack = NSStackView()
    private var shown: Engine.Hud?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.04, green: 0.07, blue: 0.08, alpha: 0.66).cgColor
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor(white: 1, alpha: 0.14).cgColor
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        // the padding as constraints: a stack's own edge insets don't count towards its fitting width
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
                                     stack.topAnchor.constraint(equalTo: topAnchor, constant: 11), stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Rebuilds the card only when what it says has changed.
    func show(_ hud: Engine.Hud) {
        guard hud != shown else { return }
        shown = hud
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let title = label(hud.title, size: 15, weight: .medium, alpha: 1)
        let subtitle = label(hud.subtitle, size: 12, weight: .regular, alpha: 0.66)
        let chips = NSStackView(views: hud.chips.map(chip))
        chips.orientation = .horizontal
        chips.spacing = 6
        for v in [title, subtitle, chips] { stack.addArrangedSubview(v) }
        stack.setCustomSpacing(10, after: subtitle)
        layoutSubtreeIfNeeded()
    }

    private func label(_ s: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = HudView.ink.withAlphaComponent(alpha)
        return l
    }

    private func chip(_ c: Engine.Hud.Chip) -> NSView {
        var views: [NSView] = []
        if let symbol = c.symbol {
            let icon = NSImageView()
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
            icon.contentTintColor = HudView.ink
            views.append(icon)
        }
        views.append(label(c.text, size: 12, weight: .regular, alpha: 1))
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = 4
        row.edgeInsets = NSEdgeInsets(top: 3, left: c.symbol == nil ? 8 : 7, bottom: 3, right: 8)
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor(white: 1, alpha: 0.10).cgColor
        row.layer?.cornerRadius = 6
        row.layer?.cornerCurve = .continuous
        return row
    }
}

// MARK: - Power source

/// Whether the Mac runs on its battery, and a notification when that changes (plugged in or out).
enum PowerSource {
    static let changed = Notification.Name("WindwardPowerSourceChanged")

    static func onBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == kIOPMBatteryPowerKey
    }

    static func startWatching() {
        guard let src = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: PowerSource.changed, object: nil)
        }, nil)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
    }
}

// MARK: - Lock screen

/// Whether the lock screen is up, and the notifications when it or the screen saver comes and goes.
enum ScreenLock {
    static let locked = Notification.Name("com.apple.screenIsLocked")
    static let unlocked = Notification.Name("com.apple.screenIsUnlocked")
    static let saverStarted = Notification.Name("com.apple.screensaver.didstart")
    static let saverStopped = Notification.Name("com.apple.screensaver.didstop")

    /// For launching while locked (Open at Login with a slow login, say), before any notification arrives.
    static func isLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var windows: [WallpaperWindow] = []
    private var statusItem: NSStatusItem!
    private var userPaused = false
    private var screensAsleep = false
    /// The lock screen covers the desktop, but the displays stay awake behind it until they time out.
    private var screenLocked = ScreenLock.isLocked()
    /// Likewise a screen saver, which may run before the lock screen or without one.
    private var screenSaverRunning = false
    private var hidden: Bool { screensAsleep || screenLocked || screenSaverRunning }
    private var pendingScreenCheck: DispatchWorkItem?
    private var onBattery = PowerSource.onBattery()
    private lazy var settingsWindow = SettingsWindowController(changed: { [weak self] in self?.applySettings() })
    /// Sparkle, which checks the appcast every release publishes, once a day and from "Check for Updates…". It only
    /// starts in a build that has the key updates are signed with (build.sh adds it), so a local or fork build never
    /// tries to update itself. Started in applicationDidFinishLaunching.
    private lazy var updates = SPUStandardUpdaterController(
        startingUpdater: Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil,
        updaterDelegate: nil, userDriverDelegate: self)
    /// A new version found by a scheduled check that Sparkle couldn't install by itself and didn't show, because it
    /// would have opened behind whatever you were doing: the menu offers it until you look at it (see Updates below).
    private var waitingUpdate: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.forgetOldSettings()
        _ = updates
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        rebuildWindows()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        nc.addObserver(self, selector: #selector(powerChanged), name: .NSProcessInfoPowerStateDidChange, object: nil)
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(displaysSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(displaysWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(displaysSlept), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(displaysWoke), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(powerChanged), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        // the lock screen and the screen saver have no NSWorkspace notifications; the system posts these
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(screenDidLock), name: ScreenLock.locked, object: nil)
        dnc.addObserver(self, selector: #selector(screenDidUnlock), name: ScreenLock.unlocked, object: nil)
        dnc.addObserver(self, selector: #selector(screenSaverStarted), name: ScreenLock.saverStarted, object: nil)
        dnc.addObserver(self, selector: #selector(screenSaverStopped), name: ScreenLock.saverStopped, object: nil)
        nc.addObserver(self, selector: #selector(powerChanged), name: PowerSource.changed, object: nil)
        PowerSource.startWatching()

        // the welcome waits for the shore to be on the desktop (see rebuildWindows)
    }

    // MARK: power policy

    /// How fast the wallpaper runs right now (nil: paused), and why, when that isn't what the user chose.
    /// Every limit only ever lowers the rate.
    private func runState() -> (fps: Int?, note: String?) {
        if userPaused { return (nil, "Paused") }
        // nobody can see the desktop: stop, but not as "Paused", since the user didn't ask for it
        if hidden { return (nil, nil) }
        var fps = Settings.fps
        var why: [String] = []
        if onBattery {
            switch Settings.battery {
            case "pause": return (nil, "Paused while on battery")
            case "slow" where fps > 4: fps = 4; why.append("on battery")
            default: break
            }
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled && fps > 6 { fps = 6; why.append("Low Power Mode") }
        switch ProcessInfo.processInfo.thermalState {
        case .critical: return (nil, "Paused while your Mac cools down")
        case .serious where fps > 2: fps = 2; why.append("your Mac is hot")
        default: break
        }
        return (fps, why.isEmpty ? nil : "Running slower: " + why.joined(separator: ", "))
    }

    private func rebuildWindows() {
        for w in windows {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: w)
            w.orderOut(nil)
            w.close()
        }
        windows = NSScreen.screens.map { screen in
            let w = WallpaperWindow(screen: screen)
            NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: w)
            w.onFirstFrame = { [weak self] in self?.firstFrameShown() }
            w.configure(hud: Settings.hud)
            w.orderBack(nil)
            return w
        }
        updatePause()
    }

    /// Send the settings to every display's engine. It applies them in place and keeps showing the old
    /// picture while a new scene is built, so the desktop never goes blank.
    private func applySettings() {
        for w in windows { w.configure(hud: Settings.hud) }
        updatePause()
    }

    /// Tell the renderer which displays to draw and how often. A display that is fully covered (a
    /// fullscreen app on top, another Space) is skipped; when none is visible the timer stops.
    private func updatePause() {
        let state = runState(), fps = state.fps
        updateIcon(paused: fps == nil && !hidden)
        let states = windows.map { ($0.display!, fps == nil || !$0.occlusionState.contains(.visible)) }
        Engine.queue.async {
            for (d, paused) in states {
                if d.paused && !paused { d.engine?.resume() }
                d.paused = paused
            }
            Renderer.shared.update(displays: states.map(\.0), fps: fps ?? 0)
            Renderer.shared.startWork()
        }
    }

    /// Waves while it runs, crossed-out waves while it's paused, so a still desktop never looks like a crash.
    private func updateIcon(paused: Bool) {
        guard let button = statusItem?.button else { return }
        let name = paused ? "water.waves.slash" : "water.waves"
        if let img = NSImage(systemSymbolName: name, accessibilityDescription: paused ? "Windward (paused)" : "Windward")
            ?? NSImage(systemSymbolName: "water.waves", accessibilityDescription: "Windward") {
            img.isTemplate = true
            button.image = img
            button.title = ""
        } else {
            button.image = nil
            button.title = "≋"
        }
        button.appearsDisabled = paused
    }

    private static func displayID(_ screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// AppKit posts didChangeScreenParameters for much more than a display being added or removed:
    /// HDR headroom changes on XDR displays (brightness, ambient light, waking up), Dock changes and so on,
    /// often dozens of times in a row. Rebuilding on each one replaced every scene and left the desktop
    /// black while the scene was built again, so wait for them to settle and only rebuild when the set of
    /// displays changed. A display that only moved or changed resolution keeps its scene.
    @objc private func screensChanged() {
        pendingScreenCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.applyScreenChange() }
        pendingScreenCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    private func applyScreenChange() {
        let screens = NSScreen.screens
        let ids = screens.map(Self.displayID)
        guard ids == windows.map(\.screenID) else {
            NSLog("Windward: displays changed, rebuilding %d wallpaper window(s)", screens.count)
            rebuildWindows()
            return
        }
        NSLog("Windward: screen parameters changed, same displays, keeping the scenes")
        for (w, screen) in zip(windows, screens) { w.fit(to: screen, hud: Settings.hud) }
    }
    @objc private func powerChanged() {
        DispatchQueue.main.async { self.onBattery = PowerSource.onBattery(); self.updatePause() }
    }
    @objc private func displaysSlept() { screensAsleep = true; updatePause() }
    // Unlocking or waking also ends any screen saver: if its "stopped" notice never came (it was quit, say),
    // the wallpaper mustn't stay paused for good. A screen saver that's still running says so again.
    @objc private func displaysWoke() { screensAsleep = false; screenSaverRunning = false; updatePause() }
    @objc private func screenDidLock() { screenLocked = true; updatePause() }
    @objc private func screenDidUnlock() { screenLocked = false; screenSaverRunning = false; updatePause() }
    @objc private func screenSaverStarted() { screenSaverRunning = true; updatePause() }
    @objc private func screenSaverStopped() { screenSaverRunning = false; updatePause() }
    @objc private func spaceChanged() { updatePause() }
    @objc private func occlusionChanged(_ n: Notification) { updatePause() }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        // items say for themselves whether they're enabled
        menu.autoenablesItems = false

        // what's on the desktop now, and anything that stops it running as chosen
        let showing = windows.first { !$0.place.isEmpty }
        menu.addItem(label(showing?.place ?? "Building your beach…", bold: true))
        if let showing { menu.addItem(label(showing.conditions)) }
        if let note = runState().note { menu.addItem(label(note)) }
        if let waitingUpdate { menu.addItem(updateItem("Update to Windward \(waitingUpdate)…", symbol: "arrow.down.circle.fill")) }
        menu.addItem(.separator())

        // the beach: one row, today's beach, which opens a pixel map of the islands to pick
        // another, along with "a new beach every day" and shuffle. The map is a panel of its own: a menu keeps
        // trackpad gestures to itself, so the map couldn't be pinched there.
        menu.addItem(header("Beach"))
        let todayID = EngineData.resolve(Settings.coast, Daylight.dayKey(Date()))
        let today = COASTS.first { $0.id == todayID }
        let beach = coastItem(today?.name ?? "Pick a beach",
                              Settings.coast == "auto" ? "A new beach every day · change…" : "\(today?.place ?? "") · change…",
                              id: todayID)
        beach.action = #selector(showMap(_:))
        beach.state = .off
        beach.toolTip = "Pick another beach on a map of the islands"
        menu.addItem(beach)

        let weather = NSMenu()
        for w in WEATHERS { weather.addItem(item(w.name, #selector(pickWeather(_:)), w.id, Settings.weather == w.id)) }
        let weatherTop = submenu("Weather", weather)
        weatherTop.image = NSImage(systemSymbolName: "cloud.sun", accessibilityDescription: nil)
        menu.addItem(weatherTop)

        menu.addItem(.separator())
        menu.addItem(header("Watch"))
        let hud = item("Show conditions on the desktop", #selector(toggleHUD(_:)), nil, Settings.hud)
        hud.image = NSImage(systemSymbolName: "text.below.photo", accessibilityDescription: nil)
        hud.toolTip = "The beach, the light and weather, the crowd and the tide, in the corner of the desktop"
        menu.addItem(hud)
        let pause = item(userPaused ? "Resume" : "Pause", #selector(togglePause(_:)), nil, false)
        pause.image = NSImage(systemSymbolName: userPaused ? "play.circle" : "pause.circle", accessibilityDescription: nil)
        menu.addItem(pause)
        menu.addItem(.separator())
        let settings = item("Settings…", #selector(showSettings(_:)), nil, false)
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        settings.keyEquivalent = ","
        menu.addItem(settings)
        let about = item("About Windward", #selector(showAbout(_:)), nil, false)
        about.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        menu.addItem(about)
        if waitingUpdate == nil { menu.addItem(updateItem("Check for Updates…", symbol: "arrow.down.circle")) }
        let quit = NSMenuItem(title: "Quit Windward", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.image = NSImage(systemSymbolName: "xmark.square", accessibilityDescription: nil)
        menu.addItem(quit)
    }

    /// "Check for Updates…", or the update waiting for you: either way Sparkle's check, which shows what it finds.
    private func updateItem(_ title: String, symbol: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        i.target = updates
        i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        i.isEnabled = updates.updater.canCheckForUpdates
        if !i.isEnabled, Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") == nil {
            i.toolTip = "This copy of Windward was built without the key updates are signed with, so it doesn't update itself"
        }
        return i
    }

    /// A line of information at the top of the menu: not clickable, and in full-strength text. A disabled
    /// menu item is always drawn greyed out, so the text sits in a view of its own.
    private func label(_ text: String, bold: Bool = false) -> NSMenuItem {
        let i = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        i.isEnabled = false
        let field = NSTextField(labelWithString: text)
        field.font = bold ? NSFont.menuFont(ofSize: 0).withWeight(.semibold) : NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = bold ? .labelColor : .secondaryLabelColor
        field.sizeToFit()
        // line up with the titles of the items below, which sit after the checkmark column
        let inset: CGFloat = 21
        let view = NSView(frame: NSRect(x: 0, y: 0, width: field.frame.width + inset * 2, height: field.frame.height + (bold ? 6 : 4)))
        field.setFrameOrigin(NSPoint(x: inset, y: 2))
        view.addSubview(field)
        i.view = view
        return i
    }

    private func item(_ title: String, _ action: Selector, _ value: Any?, _ on: Bool) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        i.representedObject = value
        i.state = on ? .on : .off
        return i
    }
    /// A small heading over a group of items.
    private func header(_ title: String) -> NSMenuItem {
        if #available(macOS 14, *) { return .sectionHeader(title: title) }
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }
    /// A coast with its picture, its name and, underneath, where it is.
    private func coastItem(_ name: String, _ place: String, symbol: String? = nil, id: String) -> NSMenuItem {
        let i = item(name, #selector(pickCoast(_:)), id, Settings.coast == id)
        let title = NSMutableAttributedString(string: name, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        title.append(NSAttributedString(string: "\n" + place, attributes: [
            .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor]))
        i.attributedTitle = title
        i.image = symbol.map(Previews.symbol) ?? Previews.coast(id)
        i.toolTip = "\(name) · \(place)"
        return i
    }
    private func submenu(_ title: String, _ sub: NSMenu) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.submenu = sub
        return i
    }

    private func moveTo(coast: String) {
        guard coast != Settings.coast else { return }
        Settings.coast = coast
        applySettings()
    }

    @objc private func pickCoast(_ s: NSMenuItem) { moveTo(coast: s.representedObject as? String ?? "auto") }

    private var mapPanel: WelcomePanel?

    /// The map of the islands, just under the menu bar icon. Picking a beach (or clicking elsewhere) closes it.
    @objc private func showMap(_ s: NSMenuItem?) {
        mapPanel?.close()
        guard let button = statusItem.button, button.window != nil else { return }
        let controller = NSViewController()
        controller.view = MapPickerView(chosen: Settings.coast, today: EngineData.resolve(Settings.coast, Daylight.dayKey(Date())),
                                        pick: { [weak self] id in
                                            self?.mapPanel?.close()
                                            self?.moveTo(coast: id)
                                        },
                                        everyDay: { [weak self] on in
                                            self?.mapPanel?.close()
                                            // off: keep today's beach, from now on every day
                                            self?.moveTo(coast: on ? "auto" : EngineData.resolve("auto", Daylight.dayKey(Date())))
                                        },
                                        shuffle: { [weak self] in
                                            self?.mapPanel?.close()
                                            self?.shuffle()
                                        })
        let panel = WelcomePanel(content: controller, below: button, title: "Pick a beach")
        panel.onClose = { [weak self] in self?.mapPanel = nil }
        mapPanel = panel
        // Windward comes forward with the map: macOS sends trackpad pinches only to the app in front, so the
        // map couldn't be pinched from the background (scrolling goes to whatever is under the pointer, so it could)
        NSApp.activate(ignoringOtherApps: true)
        panel.present(announce: nil)
        panel.makeKeyAndOrderFront(nil) // the keyboard too, so Escape closes it
    }
    /// Another of the coasts, never the one showing (today's pick, when the coast is "Any beach").
    /// It stays until you pick again; "Any beach" goes back to a different one each day.
    private func shuffle() {
        let showing = EngineData.resolve(Settings.coast, Daylight.dayKey(Date()))
        guard let next = COASTS.map(\.id).filter({ $0 != showing }).randomElement() else { return }
        moveTo(coast: next)
    }
    @objc private func pickWeather(_ s: NSMenuItem) { Settings.weather = s.representedObject as? String ?? "auto"; applySettings() }
    @objc private func toggleHUD(_ s: NSMenuItem) { Settings.hud.toggle(); applySettings() }
    @objc private func togglePause(_ s: NSMenuItem) { userPaused.toggle(); updatePause() }

    // MARK: windows of its own

    @objc private func showSettings(_ s: NSMenuItem?) {
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow.showWindow(nil)
        settingsWindow.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout(_ s: NSMenuItem) {
        // a menu bar app isn't active, so bring it forward or the panel opens behind other windows
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "Procedurally generated beaches for your desktop.\nwindward.day"),
        ])
    }

    // MARK: welcome

    private var welcome: WelcomePanel?

    /// The first time a shore is on the desktop, until the welcome has been seen.
    private func firstFrameShown() {
        renderForDebugIfAsked()
        guard !Settings.welcomed, welcome == nil else { return }
        // a moment to take in the desktop before pointing at the menu bar
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showWelcome() }
    }

    /// `defaults write app.windward.wallpaper debugRender /some/folder` draws the menu, the Coast menu, the
    /// beach map and the welcome into PNGs there, light and dark, once the shore is up, without opening anything on screen
    /// (see DebugRender). The key is removed once done.
    private func renderForDebugIfAsked() {
        guard let dir = UserDefaults.standard.string(forKey: "debugRender") else { return }
        UserDefaults.standard.removeObject(forKey: "debugRender")
        let menu = NSMenu()
        menuNeedsUpdate(menu)
        let place = windows.first { !$0.place.isEmpty }?.place
        let today = EngineData.resolve(Settings.coast, Daylight.dayKey(Date()))
        DebugRender.all(menu: menu, coast: nil,
                        welcome: { WelcomeViewController(place: place, close: {}).view },
                        map: { MapPickerView(chosen: Settings.coast, today: today, pick: { _ in }, everyDay: { _ in }, shuffle: {}) },
                        into: dir)
    }

    /// Point at the menu bar icon, since a menu bar app otherwise gives no sign of where it lives.
    /// It's a panel rather than a popover: macOS won't let a menu bar app bring itself forward while you're
    /// in another app, and a popover from an app in the background is never drawn (see WelcomePanel).
    private func showWelcome() {
        guard welcome == nil, let button = statusItem.button, button.window != nil else { return }
        let place = windows.first { !$0.place.isEmpty }?.place
        let panel = WelcomePanel(content: WelcomeViewController(place: place, close: { [weak self] in
            Settings.welcomed = true
            self?.welcome?.close()
        }), below: button)
        // clicked away: it counts as seen if it was up long enough to read; otherwise it comes back next launch
        let shownAt = Date()
        panel.onClose = { [weak self] in
            if Date().timeIntervalSince(shownAt) > 4 { Settings.welcomed = true }
            self?.welcome = nil
        }
        welcome = panel
        panel.present()
    }
}

/// The pictures beside the coasts in the menu: each coast at noon (Resources/Previews, from tools/previews.sh),
/// and plain tiles with a symbol, the same size, for the rows that aren't one coast.
@MainActor
enum Previews {
    static let size = NSSize(width: 66, height: 43)
    private static var cache: [String: NSImage] = [:]

    static func coast(_ id: String) -> NSImage? {
        if let i = cache[id] { return i }
        guard let url = Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "Previews"),
              let art = NSImage(contentsOf: url) else { return nil }
        let i = tile { rect in
            NSGraphicsContext.current?.imageInterpolation = .high
            art.draw(in: rect)
        }
        cache[id] = i
        return i
    }

    static func symbol(_ name: String) -> NSImage? {
        let key = "symbol:" + name
        if let i = cache[key] { return i }
        guard let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular)) else { return nil }
        let i = tile { rect in
            NSColor.quaternaryLabelColor.setFill()
            rect.fill()
            let s = sym.size
            let r = NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2, width: s.width, height: s.height)
            // tint the template symbol with the menu's text colour
            NSColor.secondaryLabelColor.set()
            sym.draw(in: r)
            r.fill(using: .sourceAtop)
        }
        cache[key] = i
        return i
    }

    /// Drawn on demand, so the colours follow light and dark menus.
    private static func tile(_ draw: @escaping (NSRect) -> Void) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).addClip()
            draw(rect)
            NSColor.separatorColor.setStroke()
            let edge = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 5, yRadius: 5)
            edge.lineWidth = 0.5
            edge.stroke()
            return true
        }
    }
}

/// Open at Login, shared by the Settings window and the welcome.
@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login setting"
            alert.informativeText = "\(error.localizedDescription)\n\nYou can add Windward in System Settings › General › Login Items."
            alert.runModal()
        }
    }
}

// MARK: - Updates

/// Gentle reminders (https://sparkle-project.org/documentation/gentle-reminders). Most updates install themselves when
/// Windward quits, but some need you (one that asks for an administrator's password, say). For those, Sparkle shows its
/// alert at once only when it would be in front of you, just after launch or when the Mac has been idle, and then
/// Windward comes forward with it. Otherwise the update waits at the top of the menu instead of opening behind your work.
extension AppDelegate: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        let version = update.displayVersionString
        MainActor.assumeIsolated {
            if handleShowingUpdate {
                // a menu bar app isn't active, so bring it forward or the alert opens behind other windows
                NSApp.activate(ignoringOtherApps: true)
            } else {
                waitingUpdate = version
            }
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { waitingUpdate = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { waitingUpdate = nil }
    }
}

extension NSFont {
    func withWeight(_ weight: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: pointSize, weight: weight)
    }
}

@main
struct WindwardApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
