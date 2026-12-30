import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Checks that run without showing anything on screen and without changing any setting:
///   --snapshot <dir>    draw every panel tab to a PNG
///   --render-fx <dir>   draw every effect off screen to a PNG
///   --selftest          run every effect in invisible windows, then quit
enum DevTools {
    private static func png(_ image: CGImage, _ dir: String, _ name: String) {
        _ = Wallpaper.save(image, to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    // MARK: Panel

    static func snapshot(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let state = AppState.shared
        state.apply(Theme.all[0])
        let frame = NSRect(x: 0, y: 0, width: 1000, height: 700)
        let host = NSHostingView(rootView: PanelView().environmentObject(state).environmentObject(TweakStore.shared))
        host.frame = frame
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: Look.scheme == .light ? .aqua : .darkAqua)
        window.contentView = host
        func shot(_ view: NSView, _ name: String) {
            view.layoutSubtreeIfNeeded()
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        // The menu-bar panel.
        let quick = NSHostingView(rootView: QuickPanelView(actions: QuickActions()).environmentObject(state))
        quick.frame = NSRect(origin: .zero, size: quick.fittingSize)
        let quickHolder = NSWindow(contentRect: quick.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        quickHolder.appearance = window.appearance
        quickHolder.backgroundColor = .clear
        quickHolder.contentView = quick
        shot(quick, "quick-panel")
        // The two taskbars, drawn with whatever apps are running right now.
        BarModel.shared.start()
        for style in [BarStyle.retro, .status] {
            if let theme = Theme.all.first(where: { $0.id == (style == .retro ? "retro" : "lab") }) { state.apply(theme) }
            let bar = NSHostingView(rootView: BarView(style: style).environmentObject(BarModel.shared).environmentObject(state))
            bar.frame = NSRect(x: 0, y: 0, width: 1200, height: BarPanel.height(style))
            let holder = NSWindow(contentRect: bar.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            holder.contentView = bar
            bar.layoutSubtreeIfNeeded()
            if let rep = bar.bitmapImageRepForCachingDisplay(in: bar.bounds) {
                bar.cacheDisplay(in: bar.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("bar-\(style == .retro ? "retro" : "lab").png"))
            }
        }
        state.apply(Theme.all[0])
        var tabs = Tab.allCases[...]
        // The panel as it sits in its real window (title-bar buttons and all), which is never shown.
        let real = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        real.titlebarAppearsTransparent = true
        real.titleVisibility = .hidden
        real.appearance = window.appearance
        real.backgroundColor = NSColor(Look.classic ? Look.bg : Look.side)
        real.contentView = NSHostingView(rootView: PanelView().environmentObject(state).environmentObject(TweakStore.shared))
        func finish() {
            // The search, as it looks with something typed.
            PanelSearch.shared.text = "dock"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                shot(host, "panel-Search")
                PanelSearch.shared.text = ""
                state.tab = .screen
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    if let whole = real.contentView?.superview { shot(whole, "window") }
                    print("snapshots written to \(dir)")
                    exit(0)
                }
            }
        }
        func next() {
            guard let tab = tabs.popFirst() else { finish(); return }
            state.tab = tab
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                host.layoutSubtreeIfNeeded()
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    let url = URL(fileURLWithPath: dir).appendingPathComponent("panel-\(tab.rawValue.replacingOccurrences(of: " ", with: "-")).png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: url)
                }
                next()
            }
        }
        next()
    }

    // MARK: Effects, off screen

    private static func render(_ root: CALayer, size: CGSize, device: MTLDevice, queue: MTLCommandQueue,
                               frames: Int, each: (Int, CFTimeInterval) -> Void) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
        renderer.layer = root
        renderer.bounds = CGRect(origin: .zero, size: size)
        for i in 0..<frames {
            let t = CACurrentMediaTime()
            each(i, t)
            CATransaction.flush()
            renderer.beginFrame(atTime: t, timeStamp: nil)
            renderer.addUpdate(renderer.bounds)
            renderer.render()
            renderer.endFrame()
            RunLoop.current.run(until: Date().addingTimeInterval(1.0 / 60))
        }
        if let buffer = queue.makeCommandBuffer() { buffer.commit(); buffer.waitUntilCompleted() }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        // The texture comes back bottom row first; turn it the right way up.
        let row = w * 4
        for y in 0..<(h / 2) {
            let top = y * row, bottom = (h - 1 - y) * row
            for x in 0..<row { bytes.swapAt(top + x, bottom + x) }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// A stand-in desktop so overlays have something to sit on: a grey backdrop and one white "window".
    private static func stage(_ size: CGSize, window: CGRect?) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.isGeometryFlipped = false
        let back = CAGradientLayer()
        back.frame = root.bounds
        back.colors = [CGColor(srgbRed: 0.22, green: 0.25, blue: 0.3, alpha: 1), CGColor(srgbRed: 0.1, green: 0.11, blue: 0.14, alpha: 1)]
        root.addSublayer(back)
        if let window {
            let w = CALayer()
            w.frame = window
            w.cornerRadius = 14
            w.backgroundColor = CGColor(srgbRed: 0.93, green: 0.93, blue: 0.95, alpha: 1)
            root.addSublayer(w)
        }
        return root
    }

    @MainActor static func renderFX(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            print("no Metal device"); exit(1)
        }
        let size = CGSize(width: 1200, height: 750)
        let win = CGRect(x: 260, y: 150, width: 680, height: 430)
        let icon = Icon.image(size: 128)
        var count = 0

        func overlay(_ name: String, frames: Int, _ configure: (inout FX) -> Void, each: ((FXLayers, Int, CFTimeInterval) -> Void)? = nil) {
            var fx = Theme.all[0].make(keeping: FX())
            fx = FX(); fx.colorA = Theme.all[0].a; fx.colorB = Theme.all[0].b
            configure(&fx)
            let layers = FXLayers(size: size, menuBarHeight: 28, scale: 1)
            layers.update(old: nil, new: fx)
            let root = stage(size, window: win)
            root.addSublayer(layers.root)
            if let image = render(root, size: size, device: device, queue: queue, frames: frames, each: { i, t in each?(layers, i, t) }) {
                png(image, dir, name); count += 1
            }
        }
        func backdrop(_ name: String, _ style: WallStyle, theme: Int) {
            var fx = FX(); fx.colorA = Theme.all[theme].a; fx.colorB = Theme.all[theme].b; fx.wall.style = style
            let root = stage(size, window: nil)
            root.addSublayer(Backdrop.wallpaper(fx, size: size, scale: 1))
            if let image = render(root, size: size, device: device, queue: queue, frames: 150, each: { _, _ in }) {
                png(image, dir, name); count += 1
            }
        }
        func sweep(_ layers: FXLayers, _ i: Int, _ t: CFTimeInterval) {
            let x = 150 + CGFloat(i) * 16
            layers.pointer(CGPoint(x: x, y: 375 + sin(CGFloat(i) * 0.14) * 190), moved: true, now: t)
        }

        for style in TrailStyle.allCases where style != .off {
            overlay("trail-\(style.rawValue)", frames: 55, { $0.trail.style = style; $0.trail.size = 1.4 }, each: sweep)
        }
        for style in ClickStyle.allCases where style != .off {
            overlay("click-\(style.rawValue)", frames: 16, { $0.click.style = style }) { layers, i, _ in
                if i == 2 { layers.click(CGPoint(x: 600, y: 375)) }
            }
        }
        for style in EdgeStyle.allCases where style != .off {
            overlay("edge-\(style.rawValue.replacingOccurrences(of: " ", with: "-"))", frames: 30, { $0.edge.style = style; $0.edge.width = 8 })
        }
        overlay("border-menubar-filters", frames: 20, {
            $0.border.on = true; $0.border.width = 4; $0.menuBar.on = true; $0.filter.vignette = true; $0.filter.scanlines = true
        }) { layers, i, _ in if i == 0 { layers.setBorder(win) } }
        overlay("launch-zoom", frames: 30, { $0.apps.launch = .zoom }) { layers, i, _ in if i == 0 { layers.launchBanner(icon: icon, style: .zoom) } }
        overlay("launch-portal", frames: 30, { $0.apps.launch = .portal }) { layers, i, _ in if i == 0 { layers.launchBanner(icon: icon, style: .portal) } }
        overlay("switch-hud", frames: 26, { $0.apps.switchHUD = true }) { layers, i, _ in if i == 0 { layers.switchHUD(icon: icon, name: "Browser") } }
        overlay("reshell", frames: 45, { _ in }) { layers, i, _ in if i == 0 { layers.reshell(label: "RESHELLING", duration: 2.4) } }
        overlay("splash", frames: 28, { _ in }) { layers, i, _ in if i == 0 { layers.splash("TWEAKAROO") } }

        backdrop("wall-aurora", .aurora, theme: 0)
        backdrop("wall-starfield", .starfield, theme: 4)
        backdrop("wall-coderain", .glyphFall, theme: 1)
        backdrop("wall-synthgrid", .synthGrid, theme: 2)
        let retro = Theme.all.firstIndex { $0.id == "retro" } ?? 0, lab = Theme.all.firstIndex { $0.id == "lab" } ?? 0
        func themeIndex(_ id: String) -> Int { Theme.all.firstIndex { $0.id == id } ?? 0 }
        backdrop("wall-flat", .flat, theme: retro)
        backdrop("wall-dots", .dots, theme: lab)
        backdrop("wall-phosphor", .phosphor, theme: themeIndex("wasteland"))
        backdrop("wall-phosphor-amber", .phosphor, theme: themeIndex("amber"))
        backdrop("wall-wire3d", .wire3D, theme: themeIndex("y2k"))
        backdrop("wall-hexhive", .hexHive, theme: themeIndex("hive"))
        backdrop("wall-radar", .radar, theme: themeIndex("tactical"))
        overlay("launch-cube", frames: 20, { $0.apps.launch = .cube }) { layers, i, _ in if i == 0 { layers.launchBanner(icon: icon, style: .cube) } }
        overlay("launch-flip", frames: 20, { $0.apps.launch = .flip }) { layers, i, _ in if i == 0 { layers.launchBanner(icon: icon, style: .flip) } }
        overlay("boot-terminal", frames: 120, { $0.colorA = Theme.all[themeIndex("wasteland")].a }) { layers, i, _ in if i == 0 { layers.boot(.terminal) } }
        overlay("boot-mission", frames: 120, { $0.colorA = Theme.all[themeIndex("tactical")].a }) { layers, i, _ in if i == 0 { layers.boot(.mission) } }
        overlay("edge-mirror-chase", frames: 30, { $0.edge.style = .chase; $0.edge.width = 5; $0.edge.mirror = true })
        overlay("edge-mirror-gap", frames: 30, { $0.edge.style = .chase; $0.edge.width = 4; $0.edge.mirror = true; $0.edge.mirrorGap = 1.5; $0.edge.mirrorFade = 0.8 })
        renderWidgets(dir)
        // Every character at four moments of different dances.
        let grid = VStack(spacing: 4) {
            ForEach(Array([(ChibiDance.bop, 0.1), (.wave, 0.3), (.jump, 0.25), (.cheer, 0.1)].enumerated()), id: \.offset) { _, d in
                HStack(spacing: 4) {
                    ForEach(ChibiKind.allCases) { k in
                        Canvas { ctx, size in ChibiDraw.draw(k, Choreo.pose(d.0, d.1, seed: 0), blink: false, in: &ctx, size: size) }
                            .frame(width: 150, height: 170)
                    }
                }
            }
        }
        .padding(10).background(Color(red: 0.2, green: 0.22, blue: 0.3))
        if let img = ImageRenderer(content: grid).cgImage { png(img, dir, "chibis") }
        for (name, style, theme) in [("wall-confetti", WallStyle.confetti, "candy"), ("wall-bubbles", .bubbles, "oceanpop"), ("wall-waves", .rainbowWaves, "riot"),
                                     ("wall-starburst", .starburst, "lemon"), ("wall-lava", .lavaLamp, "bubblegum")] {
            backdrop(name, style, theme: themeIndex(theme))
        }
        for id in ["neon", "wasteland", "tactical"] {
            AppState.shared.fx = Theme.all[themeIndex(id)].make(keeping: FX())
            let view = ZStack { SceneCard(kind: .starting, title: "", until: Date().addingTimeInterval(300)) }
                .frame(width: 1200, height: 750).background(Color.black).environmentObject(AppState.shared)
            if let img = ImageRenderer(content: view).cgImage { png(img, dir, "scene-\(id)") }
            let tag = FrameTag(settings: FrameSettings(on: true, label: "Night stream")).padding(20).background(Color(white: 0.3)).environmentObject(AppState.shared)
            if let img = ImageRenderer(content: tag).cgImage { png(img, dir, "frametag-\(id)") }
        }
        overlay("boot-bios", frames: 150, { _ in }) { layers, i, _ in if i == 0 { layers.boot(.bios) } }
        overlay("boot-log", frames: 95, { _ in }) { layers, i, _ in if i == 0 { layers.boot(.log) } }

        var fx = FX(); fx.dock.on = true
        let root = stage(size, window: nil)
        let glow = Backdrop.dockGlow(fx, size: CGSize(width: size.width, height: 150), orientation: "bottom")
        root.addSublayer(glow)
        if let image = render(root, size: size, device: device, queue: queue, frames: 10, each: { _, _ in }) { png(image, dir, "dock-glow"); count += 1 }

        if let wall = Wallpaper.draw(Theme.all[0].a, Theme.all[0].b, size: CGSize(width: 1200, height: 750), seed: 7) { png(wall, dir, "still-wallpaper"); count += 1 }
        if let app = Icon.cgImage(size: 512) { png(app, dir, "icon"); count += 1 }
        print("rendered \(count) images to \(dir)")
        exit(0)
    }

    static func day(_ offset: Int) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date())!)
    }

    /// Every skin with a sample of widget kinds, drawn off screen.
    @MainActor static func renderWidgets(_ dir: String) {
        let kinds: [(WidgetKind, WidgetForm)] = [(.digitalClock, .wide), (.cpu, .small), (.calendar, .small), (.todo, .small), (.worldClock, .tall), (.sysInfo, .small), (.desktopBundle, .large)]
        for theme in Theme.all where theme.id != "stock" {
            let fx = theme.make(keeping: FX())
            AppState.shared.fx = fx
            let s = fx.skin.style(fx.colorA, fx.colorB)
            let view = HStack(alignment: .top, spacing: 14) {
                ForEach(Array(kinds.enumerated()), id: \.offset) { _, k in
                    WidgetBody(item: WidgetItem(kind: k.0, form: k.1, x: 0, y: 0, list: ["Stream at 8", "Edit video"], done: [true, false]), s: s)
                        .padding(16).frame(width: k.1.size.width, height: k.1.size.height, alignment: .topLeading).skinned(s)
                }
            }
            .padding(20)
            .background(Color(white: 0.25))
            .environmentObject(WidgetStore.shared).environmentObject(AppState.shared).environmentObject(WidgetData.shared).environmentObject(BarModel.shared)
            let r = ImageRenderer(content: view)
            r.scale = 1
            if let img = r.cgImage { png(img, dir, "widgets-\(theme.id)") }
            if ["neon", "wasteland", "y2k", "hive", "candy", "lime"].contains(theme.id) {
                var items: [WidgetItem] = []
                func w(_ k: WidgetKind, _ f: WidgetForm, _ change: (inout WidgetItem) -> Void = { _ in }) { var i = WidgetItem(kind: k, form: f, x: 0, y: 0); change(&i); items.append(i) }
                w(.character, .small) { $0.text = "Pip" }
                w(.stash, .small) { $0.text = "Documents"; $0.style = "vault" }
                w(.stash, .small) { $0.text = "Pictures"; $0.style = "orb" }
                w(.stash, .small) { $0.text = "Folders"; $0.style = "crate" }
                w(.stash, .small) { $0.text = "Apps"; $0.style = "chest" }
                w(.stash, .small) { $0.text = "Media"; $0.style = "portal" }
                w(.wordOfDay, .wide)
                w(.thesaurus, .small) { $0.text = "happy" }
                w(.dictionary, .wide) { $0.text = "widget" }
                w(.countdown, .small) { $0.text = "Birthday"; $0.date = Date().addingTimeInterval(86400 * 12.3).timeIntervalSince1970 }
                w(.quote, .wide)
                w(.dice, .small)
                w(.moon, .small)
                w(.calculator, .small)
                w(.habits, .wide) { $0.list = ["Walk", "Read", "Water"]; $0.marks = ["0|\(Self.day(0))", "0|\(Self.day(-1))", "2|\(Self.day(0))"] }
                w(.palette, .small)
                let grid = LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], alignment: .leading, spacing: 14) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                        WidgetBody(item: it, s: s).padding(14)
                            .frame(width: it.form.size.width, height: it.form.size.height, alignment: .topLeading).skinned(s)
                    }
                }
                .frame(width: 1500).padding(20).background(Color(white: 0.25))
                .environmentObject(WidgetStore.shared).environmentObject(AppState.shared).environmentObject(WidgetData.shared).environmentObject(BarModel.shared)
                let gr = ImageRenderer(content: grid)
                gr.scale = 1
                if let img = gr.cgImage { png(img, dir, "widgets2-\(theme.id)") }
            }
            let bar = SkinBar(skin: fx.skin).frame(width: 1100, height: 30)
                .environmentObject(BarModel.shared).environmentObject(AppState.shared)
            let br = ImageRenderer(content: bar)
            if let img = br.cgImage { png(img, dir, "bar-\(theme.id)") }
        }
    }

    /// One real widget in the top-right corner for a few seconds, then reports what the window server sees.
    @MainActor static func widgetLive() {
        let store = WidgetStore.shared
        store.start()
        let f = NSScreen.screens[0].visibleFrame
        var a = WidgetItem(kind: .stash, form: .small, x: f.maxX - 200, y: f.maxY - 200); a.text = "Folders"; a.style = "crate"
        var b = WidgetItem(kind: .thesaurus, form: .small, x: f.maxX - 390, y: f.maxY - 200); b.text = "happy"
        var c = WidgetItem(kind: .calculator, form: .small, x: f.maxX - 580, y: f.maxY - 200)
        var d = WidgetItem(kind: .stash, form: .large, x: f.maxX - 390, y: f.maxY - 580); d.text = "Folders"; d.style = "chest"
        let e = WidgetItem(kind: .moon, form: .small, x: f.maxX - 580, y: f.maxY - 390)
        c.text = ""
        store.items = [a, b, c, d, e]
        store.showAll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            let mineIdx = list.firstIndex { ($0[kCGWindowOwnerPID as String] as? pid_t) == getpid() }
            print("my widget in on-screen list: \(mineIdx != nil)  (index \(mineIdx ?? -1) of \(list.count))")
            if let i = mineIdx {
                for w in list[(i + 1)...].prefix(4) { print("  below me: \(w[kCGWindowOwnerName as String] ?? "?") layer \(w[kCGWindowLayer as String] ?? "?")") }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { store.removeAll(); exit(0) }
        }
    }

    /// Puts the dance party, a transparent chat with test lines and the screen tile on screen for a few
    /// seconds (nothing is saved), then reports.
    @MainActor static func streamLive() {
        AppState.shared.fx = Theme.all.first { $0.id == "candy" }!.make(keeping: FX())
        WidgetStore.shared.start()
        WidgetStore.shared.danceParty()
        var st = StudioSettings()
        st.chatOn = true; st.layout = .floating; st.chatWidth = 380; st.chatHeight = 360; st.chatFont = 16
        Studio.shared.s = st
        for (n, t) in [("sky_runner", "that confetti is so good"), ("Mochi_fan", "the frog is my favourite"), ("pixelpal", "GG!!"),
                       ("nightowl", "how did you make the chat see-through?"), ("captain_k", "hi from Canada")] {
            ChatFeed.shared.post(n, t)
        }
        ScreenTile.shared.on = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            print("characters on screen: \(WidgetStore.shared.items.filter { $0.kind == .chibi }.count) · chat lines \(ChatFeed.shared.lines.count) · tile: \(ScreenTile.shared.status.isEmpty ? "showing" : ScreenTile.shared.status) · sources \(ScreenTile.shared.sources.count)")
            WidgetStore.shared.removeCharacters()
            exit(0)
        }
    }

    /// Connects the chat to a channel for 20 seconds and reports what arrived (nothing is shown or saved).
    static func chatTest(_ source: ChatSource, _ channel: String) {
        var st = StudioSettings()
        st.chatSource = source; st.chatChannel = channel
        ChatFeed.shared.connect(st)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
            let f = ChatFeed.shared
            print("\(source.rawValue) #\(channel): \(f.state) · connected \(f.connected) · \(f.lines.count) messages")
            for l in f.lines.prefix(3) { print("  \(l.name): \(l.text.prefix(60))  colour \(l.color != nil)") }
            exit(f.connected ? 0 : 1)
        }
    }

    /// Shows the Be right back screen, waits for a real Escape key (sent from outside), and reports.
    @MainActor static func escapeTest() {
        StreamKit.shared.sceneMinutes = 1
        StreamKit.shared.show(.brb)
        print("scene up: \(StreamKit.shared.scene != nil), escape armed: \(EscapeKey.isActive)")
        WidgetStore.shared.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            print("after escape: scene up \(StreamKit.shared.scene != nil), escape armed \(EscapeKey.isActive)")
            // Stacked: widgets in front, then a scene; two presses close them newest first.
            WidgetStore.shared.showAll = true
            StreamKit.shared.show(.starting)
            EscapeKey.pressed()
            let first = StreamKit.shared.scene == nil && WidgetStore.shared.showAll
            EscapeKey.pressed()
            print("stacked: first press closed the scene \(first), second sent widgets back \(!WidgetStore.shared.showAll), escape released \(!EscapeKey.isActive)")
            exit(0)
        }
    }

    /// Adds widgets in invisible windows and reports whether their windows really exist and where.
    @MainActor static func widgetTest() {
        let store = WidgetStore.shared
        WidgetStore.hidden = true          // made fully see-through from the start: nothing appears on screen
        store.start()
        for kind in WidgetKind.allCases { store.add(kind, .small) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            let mine = NSApp.windows.compactMap { $0 as? WidgetWindow }
            mine.forEach { $0.alphaValue = 0 }
            let shown = mine.filter { $0.isVisible }
            print("items: \(store.items.count)  widget windows: \(mine.count)  visible: \(shown.count)")
            if let w = shown.first { print("first at \(w.frame) level \(w.level.rawValue) onscreen \(w.isOnActiveSpace)") }
            store.removeAll()
            exit(mine.count == WidgetKind.allCases.count ? 0 : 1)
        }
    }

    // MARK: Memory and processor use, per theme (invisible windows)

    /// What Activity Monitor calls this app's "Memory", in MB.
    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return ok == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6 + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
    }

    /// Each step runs as its own event, the way real clicks do, so released windows really go.
    static func measure() {
        let engine = FXEngine.shared
        engine.hidden = true
        let state = AppState.shared
        engine.start(state.fx)
        var steps: [(label: String, run: () -> Void)] = [("nothing on", {})]
        for theme in Theme.all { steps.append((theme.name, { state.apply(theme) })) }
        var window: NSWindow?
        let open = {
            let host = NSHostingView(rootView: PanelView().environmentObject(state).environmentObject(TweakStore.shared))
            host.frame = NSRect(x: 0, y: 0, width: 1000, height: 700)
            let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = host
            host.layoutSubtreeIfNeeded()
            window = w
        }
        let close = { window?.contentView = nil; window?.close(); window = nil }
        steps.append(("panel open", open))
        steps.append(("panel closed", close))
        // The same again, on other pages and then on the heavy ones a second time: a number that keeps
        // climbing here would be a leak; one that settles is what stays ready after a first visit.
        for (round, tab) in [Tab.widgets, .studio, .system, .screen, .themes, .widgets, .studio, .widgets].enumerated() {
            steps.append(("open again \(round + 2)", { state.tab = tab; open() }))
            steps.append(("closed again \(round + 2)", close))
        }
        var index = 0
        func next() {
            guard index < steps.count else { exit(0) }
            let step = steps[index]
            index += 1
            step.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let before = cpuSeconds()
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    let cpu = (cpuSeconds() - before) / 3 * 100
                    print(step.label.padding(toLength: 16, withPad: " ", startingAt: 0) + String(format: "%6.1f MB  %4.1f%% cpu", footprint(), cpu))
                    next()
                }
            }
        }
        DispatchQueue.main.async { next() }
    }

    // MARK: Everything, in invisible windows

    static func selftest() {
        let engine = FXEngine.shared
        engine.hidden = true
        let state = AppState.shared
        let store = TweakStore.shared
        engine.start(state.fx)

        var unreadable = 0
        for t in Tweak.all {
            switch t.control {
            case .toggle: _ = store.isOn(t)
            case .slider: _ = store.number(t)
            case .choice: _ = store.choice(t)
            }
            if store.value(t) == nil, Prefs.read(t.domain, t.key) != nil { unreadable += 1; print("unexpected type for \(t.id)") }
        }
        print("read \(Tweak.all.count) system settings, \(unreadable) with an unexpected type; accent=\(String(describing: store.accent)) dark=\(store.isDark)")
        print("front window: \(String(describing: FXEngine.frontWindow()))")
        quietChecks()

        var steps: [() -> Void] = Theme.all.map { theme in { state.apply(theme) } }
        steps.append { engine.splash() }
        steps.append { engine.previewLaunch(.zoom); engine.previewLaunch(.portal) }
        steps.append { engine.previewHUD() }
        steps.append { store.reshell(everything: true) }       // read-only: plays the animation, restarts nothing
        steps.append { state.fx.master = false }
        steps.append { state.fx.master = true; engine.rebuild() }
        for (i, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 * Double(i + 1), execute: step)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 * Double(steps.count + 1) + 2.8) {
            if failed.isEmpty {
                print("selftest ok: \(steps.count) steps")
                exit(0)
            }
            print("selftest FAILED: " + failed.joined(separator: "; "))
            exit(1)
        }
    }

    private static var failed: [String] = []

    /// Checks that need nothing on screen: the menus, the settings search, the looks and the sums
    /// the window outline uses. Each line says what was looked at; a failure fails the self-test.
    private static func quietChecks() {
        func need(_ ok: Bool, _ what: String) { if !ok { failed.append(what); print("FAIL: " + what) } }

        // The first-run question keeps the agreed adults-only wording and is never shown in a check.
        need(AgeWords.tick == "I am 18 or older" && AgeWords.statement.contains("18 and older") && AgeWords.rule.contains("at least 18 years old"), "adults-only wording changed")

        // Chat filters: what is hidden, delayed and removed. A feed of its own; nothing connects or shows.
        do {
            let t0 = Date()
            func set(_ change: (inout StudioSettings) -> Void) -> StudioSettings { var s = StudioSettings(); change(&s); return s }
            func say(_ who: String, _ text: String, id: String = "", member: Bool? = nil) -> ChatLine {
                var l = ChatLine(name: who, text: text, hue: 0); l.messageID = id; l.login = who.lowercased(); l.userID = "u-" + who; l.member = member; return l
            }
            let f = ChatFeed()
            f.arrive(say("Ann", "hello"), now: t0)
            f.arrive(say("Ann", "again"), now: t0)
            need(f.lines.map(\.text) == ["hello", "again"] && f.hidden == 0, "chat with every filter off does not show everything")
            f.rulesChanged(set { $0.chatPeople = ["@ANN"] })
            f.arrive(say("Ann", "back"), now: t0)
            f.arrive(say("Bo", "hi"), now: t0)
            need(f.lines.map(\.text) == ["hi"] && f.hidden == 1, "hiding a person leaves \(f.lines.map(\.text))")
            f.post("ann", "typed here")
            need(f.lines.last?.text == "typed here", "your own typed line is filtered")
            need(ChatRules.has("cat", in: "My CAT!") && !ChatRules.has("cat", in: "category") && ChatRules.has("bad word", in: "a bad, word"), "hidden words are not matched as whole words")
            let g = ChatFeed()
            g.rulesChanged(set { $0.chatSlow = 5 })
            for (s, w) in [(0.0, "a"), (2, "b"), (6, "c")] { g.arrive(say("Ann", w), now: t0 + s) }
            g.arrive(say("Bo", "d"), now: t0 + 6)
            need(g.lines.map(\.text) == ["a", "c", "d"], "slow mode shows \(g.lines.map(\.text))")
            let h = ChatFeed()
            h.rulesChanged(set { $0.chatDelay = 10 })
            h.arrive(say("Ann", "one", id: "1"), now: t0); h.arrive(say("Bo", "two", id: "2"), now: t0 + 1)
            h.release(now: t0 + 5)
            need(h.lines.isEmpty && h.waiting.count == 2, "a delayed message shows early")
            h.handleIRC("@target-msg-id=2 :server CLEARMSG #room :two")
            h.release(now: t0 + 11)
            need(h.lines.map(\.text) == ["one"] && h.waiting.isEmpty, "a delayed message is lost, or a removed one still shows")
            need(h.lines.first?.time == t0 + 11, "a delayed message is timed from when it arrived, so it would fade early")
            h.disconnect()
            let k = ChatFeed()
            k.rulesChanged(set { $0.chatMembersOnly = true })
            k.arrive(say("Ann", "no", member: false)); k.arrive(say("Bo", "yes", member: true)); k.arrive(say("Cy", "unknown"))
            need(k.lines.map(\.text) == ["yes", "unknown"], "subscribers only shows \(k.lines.map(\.text))")
            let m = ChatFeed()
            m.handleIRC("@badges=;color=;display-name=Ann;id=9;mod=0;subscriber=0;user-id=7 :ann!ann@ann.server PRIVMSG #room :hello there")
            need(m.lines.first?.messageID == "9" && m.lines.first?.login == "ann" && m.lines.first?.member == false, "a chat line's sender or role is misread")
            m.handleIRC("@emote-only=0;followers-only=10;r9k=0;slow=30;subs-only=0 :server ROOMSTATE #room")
            m.handleIRC("@slow=0 :server ROOMSTATE #room")
            need(m.notice == "Followers only (10 min)", "chat rules read as '\(m.notice)'")
            m.handleIRC("@target-user-id=7 :server CLEARCHAT #room :ann")
            need(m.lines.isEmpty, "a banned person's messages stay on screen")
            m.handleVideo(["id": "v1", "snippet": ["type": "textMessageEvent", "displayMessage": "hey"], "authorDetails": ["displayName": "Di", "channelId": "c1", "isChatModerator": true]])
            need(m.lines.first?.member == true, "a moderator on the video site is misread")
            m.handleVideo(["id": "v2", "snippet": ["type": "messageDeletedEvent", "messageDeletedDetails": ["deletedMessageId": "v1"]]])
            need(m.lines.isEmpty, "a deleted message on the video site stays on screen")
            let kept = try? JSONDecoder().decode(StudioSettings.self, from: JSONEncoder().encode(set { $0.chatPeople = ["Ann"]; $0.chatSlow = 4; $0.chatFolded = true }))
            need(kept?.chatPeople == ["Ann"] && kept?.chatSlow == 4 && kept?.chatFolded == true, "chat filters are not saved")
            need((try? JSONDecoder().decode(StudioSettings.self, from: Data("{}".utf8))) == StudioSettings(), "older settings without chat filters do not load")
        }

        // Menus: everything that was in the menu bar bolt before is still there, and the keys work.
        let menus = (NSApp.delegate as? AppDelegate)?.menuInventory() ?? []
        for line in menus { print("menu: " + line) }
        for wanted in ["Menu bar bolt › Open Tweakaroo", "Menu bar bolt › Effects", "Menu bar bolt › Reshell", "Menu bar bolt › Start recording",
                       "Menu bar bolt › Arrange widgets", "Menu bar bolt › Show widgets over windows (⌃⌥⌘W)", "Menu bar bolt › Scene › Starting soon",
                       "Menu bar bolt › Scene › Be right back", "Menu bar bolt › Scene › Thanks for watching", "Menu bar bolt › Scene › Back to the stream",
                       "Menu bar bolt › Lumina video editor", "Menu bar bolt › Quit Tweakaroo",
                       "Edit › Copy [⌘C]", "Edit › Paste [⌘V]", "Edit › Cut [⌘X]", "Edit › Select All [⌘A]", "Edit › Undo [⌘Z]", "Edit › Redo [⇧⌘Z]",
                       "View › Search Settings… [⌘F]", "Window › Close [⌘W]", "Tweakaroo › Quit Tweakaroo [⌘Q]"] {
            need(menus.contains(wanted), "menu item missing: " + wanted)
        }
        for tab in Tab.allCases { need(menus.contains { $0.hasPrefix("View › " + tab.rawValue) }, "no View menu item for " + tab.rawValue) }

        // Search: every page can be found, and plain words lead to the right page.
        let cover = SettingsSearch.coverage()
        print("search: \(cover.entries) things to find on \(Tab.allCases.count) pages")
        need(cover.emptyTabs.isEmpty, "nothing to find on: " + cover.emptyTabs.map(\.rawValue).joined(separator: ", "))
        for (words, tab) in [("border", Tab.screen), ("dock", Tab.dock), ("camera", Tab.studio), ("clock", Tab.widgets), ("battery saver", Tab.graphics),
                             ("trail", Tab.cursor), ("look", Tab.system), ("shortcuts", Tab.system), ("record", Tab.studio)] {
            let hits = SettingsSearch.find(words)
            need(hits.contains { $0.tab == tab }, "searching \"\(words)\" does not find the \(tab.rawValue) page (found: \(hits.prefix(3).map { $0.tab.rawValue + " › " + $0.title }))")
        }
        need(SettingsSearch.find("zzqx").isEmpty, "a nonsense word finds something")

        // Looks: three of them, the space office first; they are told apart by their colours.
        need(AppLook.allCases.count == 3 && AppLook.allCases.first == .station, "the looks are not: space office, night shift, classic")
        need(LookStore.shared.look == (LookStore.override ?? .station), "a fresh start does not use the space office look")

        // The outline's sums: one step ahead of a steady drag, never ahead of a jump.
        let a = CGRect(x: 100, y: 100, width: 300, height: 200), b = CGRect(x: 112, y: 96, width: 300, height: 200)
        need(WindowFollower.lead(from: a, to: b) == CGRect(x: 124, y: 92, width: 300, height: 200), "the outline does not lead a steady drag by one step")
        need(WindowFollower.lead(from: a, to: b, by: 0.5) == CGRect(x: 118, y: 94, width: 300, height: 200), "the outline's half step is wrong")
        need(WindowFollower.lead(from: a, to: a.offsetBy(dx: 500, dy: 0)) == a.offsetBy(dx: 500, dy: 0), "the outline leads a jump (it must land exactly)")

        // The menu-bar panel: built and placed without being seen, then closed with Escape.
        QuickPanel.hidden = true
        QuickPanel.shared.show(under: NSView(frame: NSRect(x: 0, y: 0, width: 24, height: 22)), actions: QuickActions())
        let placed = QuickPanel.shared.frame ?? .zero
        print(String(format: "menu-bar panel: %.0f x %.0f pt", placed.width, placed.height))
        need(QuickPanel.shared.isShown && placed.width > 250 && placed.height > 250, "the menu-bar panel does not open")
        need(EscapeKey.isActive, "Escape would not close the menu-bar panel")
        EscapeKey.pressed()
        need(!QuickPanel.shared.isShown, "the menu-bar panel does not close on Escape")
        QuickPanel.hidden = false
    }
}
