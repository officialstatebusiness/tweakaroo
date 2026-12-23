import AppKit
import SwiftUI

// A working taskbar along the bottom of the screen, in two looks: an old-PC bevelled bar and a flat
// flat status panel. Both are Tweakaroo's own drawing; no other system's artwork is used.

// MARK: - What the bar shows

final class BarModel: NSObject, ObservableObject {
    static let shared = BarModel()

    struct Item: Identifiable {
        let id: pid_t
        let name: String
        let icon: NSImage?
        let app: NSRunningApplication
    }

    @Published var apps: [Item] = []
    @Published var activePID: pid_t = 0
    @Published var now = Date()
    @Published var cpu = 0.0
    @Published var memory = 0.0

    private var users = 0
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var lastTicks: (busy: Double, total: Double)?

    /// Bars call this when they appear and `stop` when they go, so nothing runs with no bar on screen.
    func start() {
        users += 1
        guard users == 1 else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshApps() })
        }
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refreshStats() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refreshApps()
        refreshStats()
    }

    func stop() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        timer?.invalidate()
        timer = nil
    }

    private func refreshApps() {
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        apps = running.map { Item(id: $0.processIdentifier, name: $0.localizedName ?? "App", icon: $0.icon, app: $0) }
        activePID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    }

    private func refreshStats() {
        now = Date()
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        if ok == KERN_SUCCESS {
            let t = load.cpu_ticks          // user, system, idle, nice
            let busy = Double(t.0) + Double(t.1) + Double(t.3), total = busy + Double(t.2)
            if let last = lastTicks, total > last.total { cpu = (busy - last.busy) / (total - last.total) }
            lastTicks = (busy, total)
        }
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let vmOK = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount) }
        }
        if vmOK == KERN_SUCCESS {
            // Same sum as Activity Monitor's "Memory Used": app memory + wired + compressed. Files macOS is
            // merely keeping cached are not counted; they are handed back the moment anything needs the room.
            let pages = Double(vm.internal_page_count) - Double(vm.purgeable_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
            memory = min(1, pages * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory))
        }
    }

    // MARK: Actions

    /// Click an app's button: bring it forward, or hide it if it is already in front.
    func choose(_ item: Item) {
        if item.id == activePID {
            item.app.hide()
        } else if let url = item.app.bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        } else {
            item.app.activate()
        }
    }

    /// The menu behind the bar's first button: every app, a few folders, Tweakaroo itself.
    func showMenu() {
        let menu = NSMenu()
        let programs = NSMenuItem(title: "Programs", action: nil, keyEquivalent: "")
        let list = NSMenu()
        var urls: [URL] = []
        for folder in ["/Applications", "/System/Applications", "/System/Applications/Utilities"] {
            let found = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []
            urls += found.filter { $0.pathExtension == "app" }
        }
        urls.sort { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
        for url in urls {
            let item = NSMenuItem(title: url.deletingPathExtension().lastPathComponent, action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            list.addItem(item)
        }
        programs.submenu = list
        menu.addItem(programs)
        let home = FileManager.default.homeDirectoryForCurrentUser
        for (title, url) in [("Documents", home.appendingPathComponent("Documents")), ("Downloads", home.appendingPathComponent("Downloads")),
                             ("Settings", URL(fileURLWithPath: "/System/Applications/System Settings.app"))] {
            let item = NSMenuItem(title: title, action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let panel = NSMenuItem(title: "Tweakaroo…", action: #selector(AppDelegate.showPanel), keyEquivalent: "")
        panel.target = NSApp.delegate
        menu.addItem(panel)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func open(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }
}

// MARK: - The window

/// Takes clicks without pulling focus away from the app you are working in.
final class BarPanel: NSPanel {
    static func height(_ style: BarStyle) -> CGFloat {
        switch style {
        case .retro: return 34
        case .status: return 26
        default: return 30
        }
    }

    private final class Host<V: View>: NSHostingView<V> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    init(screen: NSScreen, style: BarStyle) {
        // Sits on the bottom edge, or on top of the real Dock while that is still showing there.
        let f = screen.frame, v = screen.visibleFrame
        let frame = CGRect(x: f.minX, y: max(f.minY, v.minY), width: f.width, height: BarPanel.height(style))
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        contentView = Host(rootView: BarView(style: style).environmentObject(BarModel.shared).environmentObject(AppState.shared))
        setFrame(frame, display: false)
        BarModel.shared.start()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func close() {
        BarModel.shared.stop()
        super.close()
    }
}

// MARK: - The two looks

struct BarView: View {
    let style: BarStyle
    var body: some View {
        switch style {
        case .retro: RetroBar()
        case .status: StatusStrip()
        case .terminal: SkinBar(skin: .phosphor)
        case .y2k: SkinBar(skin: .y2k)
        case .hive: SkinBar(skin: .hive)
        case .tactical: SkinBar(skin: .tactical)
        case .off: EmptyView()
        }
    }
}

/// The raised or pressed-in edge every old-PC control had: light on two sides, shadow on the other two.
private struct Bevel: ViewModifier {
    var sunken = false
    func body(content: Content) -> some View {
        let light = Color.white, dark = Color(white: 0.4), darkest = Color(white: 0.1)
        content
            .overlay(alignment: .top) { Rectangle().fill(sunken ? darkest : light).frame(height: 1) }
            .overlay(alignment: .leading) { Rectangle().fill(sunken ? darkest : light).frame(width: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(sunken ? light : darkest).frame(height: 1) }
            .overlay(alignment: .trailing) { Rectangle().fill(sunken ? light : darkest).frame(width: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(sunken ? Color.clear : dark).frame(height: 1).padding(.bottom, 1).padding(.horizontal, 1) }
            .overlay(alignment: .trailing) { Rectangle().fill(sunken ? Color.clear : dark).frame(width: 1).padding(.trailing, 1).padding(.vertical, 1) }
    }
}

struct RetroBar: View {
    @EnvironmentObject var model: BarModel
    static let face = Color(white: 0.76)

    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "h:mm a"; return f }()
    private var clock: String { RetroBar.time.string(from: model.now) }

    var body: some View {
        HStack(spacing: 4) {
            Button { model.showMenu() } label: {
                HStack(spacing: 5) {
                    Bolt().fill(Color(red: 0, green: 0, blue: 0.55)).frame(width: 11, height: 15)
                    Text("Menu").font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(RetroBar.face)
                .modifier(Bevel())
            }
            .buttonStyle(.plain)

            Rectangle().fill(Color(white: 0.4)).frame(width: 1, height: 22)
            Rectangle().fill(Color.white).frame(width: 1, height: 22).padding(.leading, -4)

            ForEach(model.apps) { item in
                let active = item.id == model.activePID
                Button { model.choose(item) } label: {
                    HStack(spacing: 5) {
                        if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
                        Text(item.name).font(.system(size: 11, weight: active ? .bold : .regular)).foregroundStyle(.black).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 6)
                    .frame(minWidth: 36, maxWidth: 160)
                    .frame(height: 26)
                    .background(active ? Color(white: 0.88) : RetroBar.face)
                    .modifier(Bevel(sunken: active))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 4)
            Text(clock).font(.system(size: 11)).foregroundStyle(.black)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RetroBar.face)
                .modifier(Bevel(sunken: true))
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RetroBar.face)
        .overlay(alignment: .top) { Rectangle().fill(Color.white).frame(height: 1).padding(.top, 1) }
    }
}

struct StatusStrip: View {
    @EnvironmentObject var model: BarModel
    @EnvironmentObject var state: AppState

    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE d MMM  HH:mm"; return f }()
    private var clock: String { StatusStrip.time.string(from: model.now) }

    private func stat(_ label: String, _ value: Double) -> some View {
        HStack(spacing: 5) {
            Text(label).foregroundStyle(state.fx.colorA.color)
            Text("\(Int((value * 100).rounded()))%").foregroundStyle(Color(white: 0.85))
        }
        .padding(.horizontal, 9)
    }

    var body: some View {
        let accent = state.fx.colorA.color
        HStack(spacing: 0) {
            Button { model.showMenu() } label: {
                Text("apps").foregroundStyle(Color.black)
                    .padding(.horizontal, 10).frame(maxHeight: .infinity)
                    .background(state.fx.colorB.color)
            }
            .buttonStyle(.plain)
            ForEach(Array(model.apps.enumerated()), id: \.element.id) { index, item in
                let active = item.id == model.activePID
                Button { model.choose(item) } label: {
                    Text("\(index + 1):\(item.name.lowercased())")
                        .lineLimit(1)
                        .foregroundStyle(active ? Color.black : Color(white: 0.72))
                        .padding(.horizontal, 9).frame(maxHeight: .infinity)
                        .background(active ? accent : Color.clear)
                        .overlay(alignment: .bottom) { Rectangle().fill(accent.opacity(active ? 0 : 0.5)).frame(height: 2) }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 6)
            stat("cpu", model.cpu)
            Text("|").foregroundStyle(Color(white: 0.3))
            stat("mem", model.memory)
            Text("|").foregroundStyle(Color(white: 0.3))
            Text(clock).foregroundStyle(Color(white: 0.9)).padding(.horizontal, 10)
        }
        .font(.system(size: 11, weight: .semibold, design: .monospaced))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.09, green: 0.1, blue: 0.13))
        .overlay(alignment: .top) { Rectangle().fill(accent.opacity(0.6)).frame(height: 1) }
    }
}
