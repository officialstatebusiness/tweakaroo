import AppKit
import Carbon.HIToolbox
import SwiftUI
import Combine

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        func value(after flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), args.count > i + 1 else { return nil }
            return args[i + 1]
        }
        if let path = value(after: "--icon") {
            Icon.write(to: path, size: 1024)
            return
        }
        // Checks can ask for one of the looks: --look station | night | classic
        if let name = value(after: "--look") {
            LookStore.override = ["station": AppLook.station, "night": .night, "classic": .classic][name]
        }
        let delegate = AppDelegate()
        if let dir = value(after: "--snapshot") { delegate.mode = .snapshot(dir) }
        if let dir = value(after: "--render-fx") { delegate.mode = .render(dir) }
        if args.contains("--selftest") { delegate.mode = .selftest }
        if args.contains("--measure") { delegate.mode = .measure }
        if args.contains("--widget-test") { delegate.mode = .widgetTest }
        if args.contains("--widget-live") { delegate.mode = .widgetLive }
        if let dir = value(after: "--lumina-test") { delegate.mode = .luminaTest(dir) }
        if let dir = value(after: "--lumina-show") { delegate.mode = .luminaShow(dir) }
        if args.contains("--escape-test") { delegate.mode = .escapeTest }
        if args.contains("--kristal-test") { delegate.mode = .kristalTest }
        if let dir = value(after: "--kristal-show") { delegate.mode = .kristalShow(dir) }
        if args.contains("--stream-live") { delegate.mode = .streamLive }
        if args.contains("--border-test") { delegate.mode = .borderTest }
        if let secs = value(after: "--soak") { delegate.mode = .soak(Double(secs) ?? 60) }
        if let ch = value(after: "--chat-test") { delegate.mode = .chatTest(value(after: "--source") ?? "Live-stream site", ch) }
        if delegate.mode != .normal {
            // Checking modes never read or write saved settings and never change macOS preferences.
            AppState.ephemeral = true
            // Kristal Command also works on a throwaway folder in these modes.
            KristalHub.override = FileManager.default.temporaryDirectory.appendingPathComponent("kristal-check-\(UUID().uuidString)")
            TweakStore.readOnly = true
        }
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(delegate.mode == .normal ? .regular : .accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, NSMenuItemValidation {
    enum Mode: Equatable { case normal, snapshot(String), render(String), selftest, measure, widgetTest, widgetLive, luminaTest(String), luminaShow(String), escapeTest, chatTest(String, String), streamLive, kristalTest, kristalShow(String), borderTest, soak(Double) }
    var mode = Mode.normal

    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var lookWatch: AnyCancellable?
    private let effectsItem = NSMenuItem(title: "Effects", action: #selector(toggleEffects), keyEquivalent: "")
    private let recordItem = NSMenuItem(title: "Start recording", action: #selector(toggleRecording), keyEquivalent: "")

    func applicationDidFinishLaunching(_ note: Notification) {
        switch mode {
        case .snapshot(let dir): DevTools.snapshot(to: dir)
        case .render(let dir): DevTools.renderFX(to: dir)
        case .selftest: DevTools.selftest()
        case .measure: DevTools.measure()
        case .widgetTest: DevTools.widgetTest()
        case .escapeTest: DevTools.escapeTest()
        case .kristalTest: Task { @MainActor in await KristalTest.run() }
        case .kristalShow(let dir): NSApp.setActivationPolicy(.regular); Task { @MainActor in await KristalShow.run(dir) }
        case .streamLive: DevTools.streamLive()
        case .borderTest: BorderProbe.run()
        case .soak(let seconds): Soak.run(seconds: seconds)
        case .chatTest(let src, let ch): DevTools.chatTest(ChatSource(rawValue: src) ?? .liveStream, ch)
        case .widgetLive: DevTools.widgetLive()
        case .luminaTest(let dir): Task { @MainActor in await LuminaTest.run(dir) }
        case .luminaShow(let dir): NSApp.setActivationPolicy(.regular); Task { @MainActor in await LuminaTest.show(dir) }
        case .normal: start()
        }
    }

    private func start() {
        // One copy at a time: a second launch just brings the first one forward.
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        NSApp.applicationIconImage = Icon.image(size: 256)
        // Adults only: nothing starts until the 18-or-older box has been ticked once on this Mac.
        if AgeGate.confirmed { startConfirmed() }
        else { MainActor.assumeIsolated { AgeGate.shared.ask { [weak self] in self?.startConfirmed() } } }
    }

    private var started = false

    private func startConfirmed() {
        started = true
        buildMenus()
        FXEngine.shared.start(AppState.shared.fx)
        WidgetStore.shared.start()
        Studio.shared.start()
        StreamKit.shared.start()
        Hotkey.register(key: UInt32(kVK_ANSI_0), id: 1) { AppState.shared.fx.master.toggle() }
        Hotkey.register(key: UInt32(kVK_ANSI_R), id: 2) { ScreenRecorder.shared.toggle() }
        Hotkey.register(key: UInt32(kVK_ANSI_B), id: 3) { StreamKit.shared.toggle(.brb) }
        Hotkey.register(key: UInt32(kVK_ANSI_W), id: 4) { WidgetStore.shared.showAll.toggle() }
        showPanel()
        if AppState.shared.fx.apps.bootSplash {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { FXEngine.shared.splash() }
        }
    }

    /// Saves where the widgets are before quitting.
    func applicationWillTerminate(_ note: Notification) {
        if mode == .normal && started {
            WidgetStore.shared.flush()
        }
    }

    // Closing the window leaves the effects running; the menu bar bolt brings the panel back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel()
        return true
    }

    @objc func showPanel() {
        if mode == .normal && !started { MainActor.assumeIsolated { AgeGate.shared.front() }; return }
        if window == nil {
            let w = PanelWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Tweakaroo"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: PanelView().environmentObject(AppState.shared).environmentObject(TweakStore.shared))
            w.center()
            w.setFrameAutosaveName("TweakarooPanel")
            w.delegate = self
            window = w
            dressWindow()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The window's own frame (title bar buttons, background) in the current look.
    private func dressWindow() {
        guard let w = window else { return }
        w.appearance = NSAppearance(named: Look.scheme == .light ? .aqua : .darkAqua)
        w.backgroundColor = NSColor(Look.classic ? Look.bg : Look.side)
    }

    /// The panel is only needed while you are looking at it; closing it gives its memory back.
    func windowWillClose(_ note: Notification) {
        guard let closing = note.object as? NSWindow, closing === window else { return }
        DispatchQueue.main.async { [weak self] in
            closing.contentView = nil
            if self?.window === closing { self?.window = nil }
            PanelSearch.shared.text = ""        // the next time it opens, it opens on a page, not on an old search
        }
    }

    @objc private func toggleEffects() { AppState.shared.fx.master.toggle() }
    @objc private func reshell() { TweakStore.shared.reshell(everything: true) }

    @objc private func toggleRecording() { ScreenRecorder.shared.toggle() }
    @objc private func showScene(_ sender: NSMenuItem) { StreamKit.shared.show(SceneKind.allCases[sender.tag]) }
    @objc private func hideScene() { StreamKit.shared.hideScene() }
    @objc private func showWidgets() { WidgetStore.shared.showAll.toggle() }
    @objc private func toggleWidgets() { WidgetStore.shared.editing.toggle() }
    @objc private func openLumina() { MainActor.assumeIsolated { LuminaWindow.shared.show() } }

    // View menu
    @objc private func findSetting() {
        showPanel()
        PanelSearch.shared.focus()
    }
    @objc private func showTab(_ sender: NSMenuItem) {
        guard Tab.allCases.indices.contains(sender.tag) else { return }
        showPanel()
        AppState.shared.tab = Tab.allCases[sender.tag]
    }
    @objc private func stepTab(_ sender: NSMenuItem) {
        let all = Tab.allCases
        guard let i = all.firstIndex(of: AppState.shared.tab) else { return }
        showPanel()
        AppState.shared.tab = all[(i + sender.tag + all.count) % all.count]
    }
    @objc private func pickLook(_ sender: NSMenuItem) {
        guard AppLook.allCases.indices.contains(sender.tag) else { return }
        LookStore.shared.look = AppLook.allCases[sender.tag]
    }

    // Edit menu: Undo and Redo go to the video editor when its window is in front (it keeps its own
    // history), and to the text field you are typing in everywhere else.
    @objc private func editUndo(_ sender: Any?) { undoOrRedo(false, sender) }
    @objc private func editRedo(_ sender: Any?) { undoOrRedo(true, sender) }
    private func undoOrRedo(_ redo: Bool, _ sender: Any?) {
        if NSApp.keyWindow?.title == "Lumina", !(NSApp.keyWindow?.firstResponder is NSText) {
            MainActor.assumeIsolated { redo ? LuminaWindow.shared.desk.redo() : LuminaWindow.shared.desk.undo() }
        } else {
            NSApp.sendAction(Selector((redo ? "redo:" : "undo:")), to: nil, from: sender)
        }
    }

    // The menu-bar bolt: the panel on a click, the plain menu on a right-click (or always, in Classic dark).
    private var quickActions: QuickActions {
        QuickActions(open: { [weak self] in self?.showPanel() },
                     reshell: { TweakStore.shared.reshell(everything: true) },
                     record: { ScreenRecorder.shared.toggle() },
                     arrange: { WidgetStore.shared.editing.toggle() },
                     widgetsFront: { WidgetStore.shared.showAll.toggle() },
                     scene: { StreamKit.shared.show($0) },
                     hideScene: { StreamKit.shared.hideScene() },
                     lumina: { MainActor.assumeIsolated { LuminaWindow.shared.show() } },
                     quit: { NSApp.terminate(nil) })
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let plain = Look.classic || event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
            || event?.modifierFlags.contains(.option) == true
        if plain {
            QuickPanel.shared.close()
            guard let item = statusItem, let menu = statusMenu else { return }
            item.menu = menu
            sender.performClick(nil)       // opens the menu; control comes back when it closes
            item.menu = nil
        } else {
            QuickPanel.shared.toggle(under: sender, actions: quickActions)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(pickLook(_:)) { item.state = AppLook.allCases.indices.contains(item.tag) && AppLook.allCases[item.tag] == Look.mode ? .on : .off }
        if item.action == #selector(showTab(_:)) { item.state = Tab.allCases.indices.contains(item.tag) && Tab.allCases[item.tag] == AppState.shared.tab ? .on : .off }
        return true
    }

    func menuWillOpen(_ menu: NSMenu) {
        effectsItem.state = AppState.shared.fx.master ? .on : .off
        recordItem.title = ScreenRecorder.shared.recording ? "Stop recording" : "Start recording"
    }

    private func buildMenus() {
        NSApp.mainMenu = makeMainMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let glyph = Icon.bolt(size: 18)
        glyph.isTemplate = true
        item.button?.image = glyph
        item.button?.toolTip = "Tweakaroo"
        // A click opens the panel; a right-click (or any click in Classic dark) opens this menu.
        statusMenu = makeStatusMenu()
        item.button?.target = self
        item.button?.action = #selector(statusClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.setAccessibilityLabel("Tweakaroo")
        statusItem = item
        lookWatch = LookStore.shared.$look.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            QuickPanel.shared.close()
            self?.dressWindow()
        }
    }

    /// For the self-test: every menu item there is, as "Menu › Item [shortcut]", without putting anything on screen.
    func menuInventory() -> [String] {
        func walk(_ menu: NSMenu, _ path: String) -> [String] {
            menu.items.flatMap { item -> [String] in
                guard !item.isSeparatorItem else { return [] }
                let here = path.isEmpty ? item.title : path + " › " + item.title
                if let sub = item.submenu { return walk(sub, sub.title.isEmpty ? here : (path.isEmpty ? sub.title : here)) }
                var keys = ""
                if !item.keyEquivalent.isEmpty {
                    let m = item.keyEquivalentModifierMask
                    keys = " [" + (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "") + (m.contains(.shift) ? "⇧" : "")
                        + (m.contains(.command) ? "⌘" : "") + item.keyEquivalent.uppercased() + "]"
                }
                return [here + keys]
            }
        }
        return walk(makeMainMenu(), "") + walk(makeStatusMenu(), "Menu bar bolt")
    }

    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ build: (NSMenu) -> Void) -> NSMenu {
            let item = NSMenuItem()
            let menu = NSMenu(title: title)
            build(menu)
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        func mine(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "", tag: Int = 0, mask: NSEvent.ModifierFlags = .command) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self; item.tag = tag; item.keyEquivalentModifierMask = mask
            menu.addItem(item)
        }
        _ = add("Tweakaroo") { m in
            m.addItem(withTitle: "About Tweakaroo", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
            m.addItem(.separator())
            m.addItem(withTitle: "Hide Tweakaroo", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            let others = m.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            others.keyEquivalentModifierMask = [.command, .option]
            m.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
            m.addItem(.separator())
            m.addItem(withTitle: "Quit Tweakaroo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        }
        // Without an Edit menu, ⌘C, ⌘V, ⌘X, ⌘A and ⌘Z do nothing in text fields.
        _ = add("Edit") { m in
            mine(m, "Undo", #selector(editUndo(_:)), "z")
            mine(m, "Redo", #selector(editRedo(_:)), "z", mask: [.command, .shift])
            m.addItem(.separator())
            m.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
            m.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            m.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
            m.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
            m.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        }
        _ = add("View") { m in
            mine(m, "Search Settings…", #selector(findSetting), "f")
            m.addItem(.separator())
            for (i, tab) in Tab.allCases.enumerated() { mine(m, tab.rawValue, #selector(showTab(_:)), i < 9 ? String(i + 1) : "", tag: i) }
            m.addItem(.separator())
            mine(m, "Previous Page", #selector(stepTab(_:)), "[", tag: -1)
            mine(m, "Next Page", #selector(stepTab(_:)), "]", tag: 1)
            m.addItem(.separator())
            let look = NSMenuItem(title: "Tweakaroo's Look", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (i, l) in AppLook.allCases.enumerated() { mine(sub, l.rawValue, #selector(pickLook(_:)), tag: i) }
            look.submenu = sub
            m.addItem(look)
        }
        let windows = add("Window") { m in
            m.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
            m.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
            m.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        }
        if mode == .normal { NSApp.windowsMenu = windows }
        return main
    }

    private func makeStatusMenu() -> NSMenu {
        // These two items are kept (their title and tick change); an item can only sit in one menu.
        effectsItem.menu?.removeItem(effectsItem)
        recordItem.menu?.removeItem(recordItem)
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Open Tweakaroo", action: #selector(showPanel), keyEquivalent: "").target = self
        effectsItem.target = self
        menu.addItem(effectsItem)
        menu.addItem(withTitle: "Reshell", action: #selector(reshell), keyEquivalent: "").target = self
        menu.addItem(.separator())
        recordItem.target = self
        menu.addItem(recordItem)
        menu.addItem(withTitle: "Arrange widgets", action: #selector(toggleWidgets), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Show widgets over windows (⌃⌥⌘W)", action: #selector(showWidgets), keyEquivalent: "").target = self
        let scenes = NSMenuItem(title: "Scene", action: nil, keyEquivalent: "")
        let sceneMenu = NSMenu()
        for (i, kind) in SceneKind.allCases.enumerated() {
            let item = NSMenuItem(title: kind.rawValue, action: #selector(showScene(_:)), keyEquivalent: "")
            item.target = self; item.tag = i
            sceneMenu.addItem(item)
        }
        let off = NSMenuItem(title: "Back to the stream", action: #selector(hideScene), keyEquivalent: "")
        off.target = self
        sceneMenu.addItem(.separator()); sceneMenu.addItem(off)
        scenes.submenu = sceneMenu
        menu.addItem(scenes)
        menu.addItem(withTitle: "Lumina video editor", action: #selector(openLumina), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Tweakaroo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return menu
    }
}

// MARK: - Panic switch (⌃⌥⌘0)

/// A system-wide shortcut registered with macOS itself, so it needs no Accessibility permission.
enum Hotkey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var refs: [EventHotKeyRef] = []
    private static var installed = false

    static func setAction(_ id: UInt32, _ handler: @escaping () -> Void) { actions[id] = handler }

    /// One handler for every Tweakaroo shortcut; each shortcut is told apart by its id.
    static func ensureHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { Hotkey.actions[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// ⌃⌥⌘ + key, anywhere.
    static func register(key: UInt32, id: UInt32, _ handler: @escaping () -> Void) {
        actions[id] = handler
        ensureHandler()
        var ref: EventHotKeyRef?
        let hid = EventHotKeyID(signature: OSType(0x54574B52), id: id)   // 'TWKR'
        RegisterEventHotKey(key, UInt32(controlKey | optionKey | cmdKey), hid, GetApplicationEventTarget(), 0, &ref)
        if let ref { refs.append(ref) }
    }
}

/// The settings window: Escape closes it (unless a text field is using Escape itself).
final class PanelWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

// MARK: - Icon (drawn in code)

enum Icon {
    private static func boltPath(in r: CGRect) -> CGPath {
        let p = CGMutablePath()
        for (i, pt) in Bolt.points.enumerated() {
            // Bolt.points are top-down; Core Graphics is bottom-up.
            let q = CGPoint(x: r.minX + pt.x * r.width, y: r.minY + (1 - pt.y) * r.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }

    static func cgImage(size px: Int) -> CGImage? {
        let s = CGFloat(px)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let a = RGB(0.0, 0.9, 1.0), b = RGB(1.0, 0.2, 0.8)
        let tile = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.1, dy: s * 0.1)
        let shapePath = CGPath(roundedRect: tile, cornerWidth: s * 0.185, cornerHeight: s * 0.185, transform: nil)
        ctx.saveGState()
        ctx.addPath(shapePath); ctx.clip()
        let back = CGGradient(colorsSpace: space, colors: [RGB(0.09, 0.1, 0.15).cg(), RGB(0.02, 0.02, 0.05).cg()] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(back, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
        let glow = CGGradient(colorsSpace: space, colors: [b.cg(0.45), b.cg(0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: s * 0.7, y: s * 0.25), startRadius: 0, endCenter: CGPoint(x: s * 0.7, y: s * 0.25), endRadius: s * 0.5, options: [])
        let glow2 = CGGradient(colorsSpace: space, colors: [a.cg(0.4), a.cg(0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(glow2, startCenter: CGPoint(x: s * 0.3, y: s * 0.78), startRadius: 0, endCenter: CGPoint(x: s * 0.3, y: s * 0.78), endRadius: s * 0.5, options: [])
        ctx.restoreGState()

        let bolt = boltPath(in: tile.insetBy(dx: s * 0.15, dy: s * 0.13))
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: s * 0.06, color: a.cg(0.9))
        ctx.addPath(bolt); ctx.setFillColor(a.cg()); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(bolt); ctx.clip()
        let fill = CGGradient(colorsSpace: space, colors: [RGB.white.cg(), a.cg(), b.cg()] as CFArray, locations: [0, 0.45, 1])!
        ctx.drawLinearGradient(fill, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
        ctx.restoreGState()

        ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: s * 0.008, dy: s * 0.008), cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil))
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
        ctx.setLineWidth(s * 0.012)
        ctx.strokePath()
        return ctx.makeImage()
    }

    static func image(size: Int) -> NSImage {
        guard let cg = cgImage(size: size * 2) else { return NSImage() }
        return NSImage(cgImage: cg, size: NSSize(width: size, height: size))
    }

    /// The plain bolt for the menu bar.
    static func bolt(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.addPath(boltPath(in: rect.insetBy(dx: 1, dy: 1)))
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fillPath()
            return true
        }
    }

    static func write(to path: String, size: Int) {
        guard let cg = cgImage(size: size) else { return }
        _ = Wallpaper.save(cg, to: URL(fileURLWithPath: path))
    }
}

