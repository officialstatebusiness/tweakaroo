import AppKit
import QuartzCore

/// A see-through window that never takes clicks or focus.
final class OverlayWindow: NSWindow {
    let host = CALayer()

    init(frame: CGRect, level: NSWindow.Level) {
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.layer = host          // layer-hosting: we own the whole layer tree
        view.wantsLayer = true
        contentView = view
        setFrame(frame, display: false)
        // A window nobody can see (covered by other windows, or on a sleeping display) stops animating.
        occlusion = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: .main) { [weak self] _ in
            self?.updatePause()
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private var occlusion: NSObjectProtocol?
    private var paused = false
    /// Set by the engine while the display sleeps or the session is locked.
    var suspended = false { didSet { updatePause() } }

    deinit { if let occlusion { NotificationCenter.default.removeObserver(occlusion) } }

    private func updatePause() {
        let shouldPause = suspended || (isVisible && !occlusionState.contains(.visible))
        guard shouldPause != paused else { return }
        paused = shouldPause
        if shouldPause {
            let now = host.convertTime(CACurrentMediaTime(), from: nil)
            host.speed = 0
            host.timeOffset = now
        } else {
            let stopped = host.timeOffset
            host.speed = 1
            host.timeOffset = 0
            host.beginTime = 0
            host.beginTime = host.convertTime(CACurrentMediaTime(), from: nil) - stopped
        }
    }
}

/// The windows and layers for one display.
final class ScreenFX {
    let screen: NSScreen
    let layers: FXLayers
    private let top: OverlayWindow
    private var desk: OverlayWindow?
    private var dock: OverlayWindow?
    private var bar: BarPanel?
    private let hidden: Bool
    private var forcedUntil = Date.distantPast
    private var fx = FX()

    init(screen: NSScreen, hidden: Bool) {
        self.screen = screen
        self.hidden = hidden
        let f = screen.frame
        layers = FXLayers(size: f.size, menuBarHeight: max(0, f.maxY - screen.visibleFrame.maxY), scale: Perf.scale(for: screen))
        top = OverlayWindow(frame: f, level: .screenSaver)
        top.host.addSublayer(layers.root)
        layers.root.magnificationFilter = Perf.filter
        if hidden { top.alphaValue = 0 }
    }

    func update(old: FX?, new: FX) {
        fx = new
        layers.update(old: old, new: new)
        let base = old == nil || old!.master != new.master || old!.colorA != new.colorA || old!.colorB != new.colorB
        if base || old!.wall.style != new.wall.style || old!.wall.speed != new.wall.speed { buildDesk() }
        desk?.alphaValue = hidden ? 0 : new.wall.opacity
        if base || old!.dock != new.dock { buildDock() }
        if old == nil || old!.master != new.master || old!.shell.bar != new.shell.bar { buildBar() }
        refresh()
    }

    /// Keep the overlay window up for a moment even if no effect is on (reshell, splash, previews).
    func force(_ seconds: Double) {
        forcedUntil = max(forcedUntil, Date().addingTimeInterval(seconds))
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.1) { [weak self] in self?.refresh() }
    }

    /// Game guard: in Pause the top layer goes away completely (no cost while you play); in Calm it freezes.
    var guardMode = GuardMode.off { didSet { refresh(); applySuspend() } }
    private var asleep = false

    private func applySuspend() {
        let freeze = asleep || guardMode != .off
        top.suspended = freeze; desk?.suspended = freeze; dock?.suspended = freeze
    }

    private func refresh() {
        if guardMode == .pause && forcedUntil <= Date() {
            if top.isVisible { top.orderOut(nil) }
            return
        }
        if fx.usesOverlay || forcedUntil > Date() {
            if !top.isVisible { top.orderFrontRegardless() }
        } else if top.isVisible {
            top.orderOut(nil)
        }
    }

    private func buildDesk() {
        desk?.close(); desk = nil
        guard fx.master, fx.wall.style != .off else { return }
        // Just above the wallpaper, below the desktop icons.
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        let w = OverlayWindow(frame: screen.frame, level: level)
        let art = Backdrop.wallpaper(fx, size: screen.frame.size, scale: Perf.scale(for: screen))
        art.applyUpscale(Perf.filter)
        w.host.addSublayer(art)
        w.alphaValue = hidden ? 0 : fx.wall.opacity
        w.orderFrontRegardless()
        desk = w
    }

    private func buildDock() {
        dock?.close(); dock = nil
        guard fx.master, fx.dock.on else { return }
        let side = (Prefs.read("com.apple.dock", "orientation") as? String) ?? "bottom"
        let f = screen.frame
        let depth: CGFloat = 150
        var frame = CGRect(x: f.minX, y: f.minY, width: f.width, height: depth)
        if side == "left" { frame = CGRect(x: f.minX, y: f.minY, width: depth, height: f.height) }
        if side == "right" { frame = CGRect(x: f.maxX - depth, y: f.minY, width: depth, height: f.height) }
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        let w = OverlayWindow(frame: frame, level: level)
        w.host.addSublayer(Backdrop.dockGlow(fx, size: frame.size, orientation: side))
        if hidden { w.alphaValue = 0 }
        w.orderFrontRegardless()
        dock = w
    }

    /// The taskbar goes on the main display only.
    private func buildBar() {
        bar?.close(); bar = nil
        guard fx.master, fx.shell.bar != .off, screen == NSScreen.screens.first else { return }
        let panel = BarPanel(screen: screen, style: fx.shell.bar)
        if hidden { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        bar = panel
    }

    func setSuspended(_ on: Bool) {
        asleep = on
        applySuspend()
    }

    func close() {
        top.close(); desk?.close(); dock?.close(); bar?.close()
        desk = nil; dock = nil; bar = nil
    }
}

/// Owns every screen's effects, the pointer timer and the app notifications.
final class FXEngine {
    static let shared = FXEngine()
    /// Test runs: build and animate everything in fully transparent windows.
    var hidden = false

    private(set) var fx = FX()
    private var screens: [ScreenFX] = []
    private var timer: Timer?
    private var lastMouse = CGPoint.zero
    private var lastButtons = 0
    private var started = false

    func start(_ initial: FX) {
        guard !started else { return }
        started = true
        fx = initial
        Perf.current = initial.perf
        GameGuard.shared.onChange = { [weak self] _ in self?.applyGuard() }
        // Power only matters to the look when the battery saver is on: otherwise nothing is rebuilt.
        GameGuard.shared.onPower = { [weak self] in if Perf.current.batterySaver { self?.rebuild() } }
        GameGuard.shared.start()
        rebuild()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.rebuild()
        }
        let ws = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false),
                               (NSWorkspace.sessionDidResignActiveNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.setSuspended(asleep) }
        }
        ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular else { return }
            self.target()?.layers.launchBanner(icon: app.icon, style: self.fx.apps.launch)
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.followWindowsClosely() }
        }
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.followWindowsClosely()
            guard let self, self.fx.apps.switchHUD,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self.target()?.layers.switchHUD(icon: app.icon, name: app.localizedName ?? "App")
        }
    }

    func apply(_ new: FX) {
        guard started else { fx = new; return }
        let old = fx
        fx = new
        Perf.current = new.perf
        if old.perf != new.perf {
            GameGuard.shared.check()
            rebuild()
            return
        }
        screens.forEach { $0.update(old: old, new: new) }
        updateTimer()
    }

    /// True while the game guard has the effects paused or frozen.
    var guarded: Bool { GameGuard.shared.active }

    private func applyGuard() {
        let mode = GameGuard.shared.active ? Perf.current.gameGuard : .off
        screens.forEach { $0.guardMode = mode }
        updateTimer()
        WidgetStore.shared.setGuarded(GameGuard.shared.active)
    }

    func rebuild() {
        screens.forEach { $0.close() }
        screens = NSScreen.screens.map { ScreenFX(screen: $0, hidden: hidden) }
        screens.forEach { $0.update(old: nil, new: fx) }
        let mode = GameGuard.shared.active ? Perf.current.gameGuard : .off
        screens.forEach { $0.guardMode = mode }
        // The screens may have changed: the follower starts again on the new ones.
        setFollowing(false)
        updateTimer()
    }

    /// The screen the pointer is on.
    private func target() -> ScreenFX? {
        let loc = NSEvent.mouseLocation
        return screens.first { $0.screen.frame.contains(loc) } ?? screens.first
    }

    // MARK: Pointer timer

    private var rate = 0.0
    /// The pointer is sampled at the Graphics frame rate (60 at most).
    private var pointerHz: Double { Double(min(Perf.effective.fps.hz ?? 60, 60)) }
    private var lastActive = CACurrentMediaTime()
    private var suspended = false

    private func setSuspended(_ on: Bool) {
        suspended = on
        screens.forEach { $0.setSuspended(on) }
        updateTimer()
    }

    /// At the Graphics frame rate while the pointer is moving, 8 times a second while it rests, not at
    /// all when no pointer effect is on.
    private func setRate(_ hz: Double) {
        guard hz != rate else { return }
        rate = hz
        timer?.invalidate()
        timer = nil
        guard hz > 0 else { return }
        let t = Timer(timeInterval: 1 / hz, repeats: true) { [weak self] _ in self?.step() }
        t.tolerance = hz < 30 ? 0.03 : 0.002
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Starts and stops everything that runs by the clock: the pointer timer (trails and click effects)
    /// and the window follower (the outline). Both are off while the effects are off, the screen is
    /// asleep or locked, or the game guard has stepped in.
    private func updateTimer() {
        let live = !suspended && !guarded
        if fx.needsTimer && live {
            if rate == 0 {
                lastMouse = NSEvent.mouseLocation
                lastButtons = NSEvent.pressedMouseButtons
                lastActive = CACurrentMediaTime()
                setRate(pointerHz)
            }
        } else {
            setRate(0)
        }
        setFollowing(fx.master && fx.border.on && live)
    }

    private func step() {
        let loc = NSEvent.mouseLocation
        let buttons = NSEvent.pressedMouseButtons
        let moved = hypot(loc.x - lastMouse.x, loc.y - lastMouse.y) > 0.5
        let pressed = (buttons & ~lastButtons) & 0b11 != 0
        lastMouse = loc
        lastButtons = buttons
        let now = CACurrentMediaTime()
        if moved || buttons != 0 { lastActive = now }
        // After two seconds of stillness every trail has faded, so there is nothing left to draw each frame.
        let resting = now - lastActive > 2
        if resting != (rate < 20) || (!resting && rate != pointerHz) { setRate(resting ? 8 : pointerHz) }

        if !resting || pressed {
            for s in screens {
                let f = s.screen.frame
                let local = f.contains(loc) ? CGPoint(x: loc.x - f.minX, y: loc.y - f.minY) : nil
                s.layers.pointer(local, moved: moved, now: now)
                if pressed, let local { s.layers.click(local) }
            }
        }
    }

    // MARK: Front window outline

    /// Reads where the front window is and keeps the outline on it (see Follow.swift).
    let follower = WindowFollower()
    private var pressWatch: [Any] = []

    /// For the outline test: where the main screen's outline is right now (screen coordinates).
    var borderOnMainScreen: CGRect? {
        guard let s = screens.first, let r = s.layers.currentBorder else { return nil }
        return r.offsetBy(dx: s.screen.frame.minX, dy: s.screen.frame.minY)
    }
    /// For the outline test: how often the line had to be drawn again instead of just moved.
    var borderRedraws: Int { screens.first?.layers.borderRedraws ?? 0 }

    private func setFollowing(_ on: Bool) {
        guard on != follower.active else { return }
        if on {
            follower.onPlace = { [weak self] rect in
                guard let self else { return }
                for s in self.screens {
                    let f = s.screen.frame
                    s.layers.setBorder(rect?.offsetBy(dx: -f.minX, dy: -f.minY))
                }
            }
            // A press of the mouse button is the start of every drag: follow at the screen's own rate
            // from that moment. Only "a button went down" is looked at, in any app (needs no permission).
            let press: (NSEvent) -> Void = { [weak self] _ in self?.follower.track(for: 0.35, eager: true) }
            if let g = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: press) { pressWatch.append(g) }
            if let l = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { press($0); return $0 }) { pressWatch.append(l) }
        } else {
            pressWatch.forEach { NSEvent.removeMonitor($0) }
            pressWatch.removeAll()
        }
        follower.setActive(on)
    }

    /// Follow the front window closely for a moment (it may be opening, closing or moving by itself).
    func followWindowsClosely() {
        follower.track(for: 0.8, eager: true)
    }

    /// The frame of the front ordinary window, in AppKit screen coordinates. Uses only window
    /// positions, which macOS gives out without any privacy permission.
    static func frontWindow() -> CGRect? { FrontWindow.find()?.frame }

    // MARK: One-off animations

    /// Dim every screen, run `work` while it is dark, then fade back in.
    func reshell(label: String = "RESHELLING", work: (() -> Void)? = nil) {
        let duration = 2.4
        for s in screens {
            s.force(duration)
            s.layers.reshell(label: label, duration: duration)
        }
        if let work { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work) }
    }

    func splash() {
        guard fx.master, let s = target() else { return }
        if fx.shell.boot == .logo {
            s.force(1.7)
            s.layers.splash("TWEAKAROO")
        } else {
            s.force(s.layers.boot(fx.shell.boot) + 0.1)
        }
    }

    func previewLaunch(_ style: LaunchStyle) {
        guard let s = target() else { return }
        s.force(1.3)
        s.layers.launchBanner(icon: NSApp.applicationIconImage, style: style == .off ? .zoom : style)
    }

    func previewHUD() {
        guard let s = target() else { return }
        s.force(1.4)
        s.layers.switchHUD(icon: NSApp.applicationIconImage, name: "Tweakaroo")
    }
}
