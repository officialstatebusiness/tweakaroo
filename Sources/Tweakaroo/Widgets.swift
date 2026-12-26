import AppKit
import Darwin
import IOKit.ps
import QuartzCore
import SwiftUI

// Desktop widgets: 20 kinds x 5 forms = 100 widget forms, every one drawn in the current skin.
// Widgets sit just above the desktop icons and below your windows. Live data updates at most once a
// second (clocks) or every two seconds (system stats), and stops completely while the game guard is on.

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case digitalClock, analogClock, date, calendar, worldClock
    case stopwatch, focusTimer, cpu, memory, disk
    case battery, network, uptime, sysInfo, notes
    case todo, launcher, desktopBundle, downloadsBundle, radar
    case onlineVideo, webPage, dictionary, thesaurus, wordOfDay
    case picture, videoLoop, gif, character, stash
    case countdown, quote, dice, moon, clipboard
    case screenshots, palette, calculator, habits, marquee
    case chibi
    var id: String { rawValue }

    var title: String {
        switch self {
        case .digitalClock: return "Digital clock"
        case .analogClock: return "Dial clock"
        case .date: return "Date"
        case .calendar: return "Month"
        case .worldClock: return "World clock"
        case .stopwatch: return "Stopwatch"
        case .focusTimer: return "Focus timer"
        case .cpu: return "Processor"
        case .memory: return "Memory"
        case .disk: return "Disk space"
        case .battery: return "Power"
        case .network: return "Network"
        case .uptime: return "Uptime"
        case .sysInfo: return "This Mac"
        case .notes: return "Notes"
        case .todo: return "To-do"
        case .launcher: return "App launcher"
        case .desktopBundle: return "Desktop bundle"
        case .downloadsBundle: return "Downloads bundle"
        case .radar: return "Radar"
        case .onlineVideo: return "Online video"
        case .webPage: return "Web page"
        case .dictionary: return "Dictionary"
        case .thesaurus: return "Similar words"
        case .wordOfDay: return "Word of the day"
        case .picture: return "Picture frame"
        case .videoLoop: return "Video loop"
        case .gif: return "GIF"
        case .character: return "Desk buddy"
        case .stash: return "Stash (acts as a folder)"
        case .countdown: return "Countdown"
        case .quote: return "Daily line"
        case .dice: return "Dice & coin"
        case .moon: return "Moon phase"
        case .clipboard: return "Clipboard history"
        case .screenshots: return "Screenshot shelf"
        case .palette: return "Colour palette"
        case .calculator: return "Calculator"
        case .habits: return "Habit tracker"
        case .marquee: return "Scrolling banner"
        case .chibi: return "Dancing character"
        }
    }

    var icon: String {
        switch self {
        case .digitalClock: return "clock.fill"
        case .analogClock: return "clock"
        case .date: return "calendar.day.timeline.left"
        case .calendar: return "calendar"
        case .worldClock: return "globe"
        case .stopwatch: return "stopwatch"
        case .focusTimer: return "timer"
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .disk: return "internaldrive"
        case .battery: return "battery.75percent"
        case .network: return "network"
        case .uptime: return "hourglass"
        case .sysInfo: return "desktopcomputer"
        case .notes: return "note.text"
        case .todo: return "checklist"
        case .launcher: return "square.grid.2x2"
        case .desktopBundle: return "menubar.dock.rectangle"
        case .downloadsBundle: return "arrow.down.circle"
        case .radar: return "dot.radiowaves.left.and.right"
        case .onlineVideo: return "play.rectangle.fill"
        case .webPage: return "safari"
        case .dictionary: return "character.book.closed.fill"
        case .thesaurus: return "text.word.spacing"
        case .wordOfDay: return "textformat.abc"
        case .picture: return "photo.on.rectangle.angled"
        case .videoLoop: return "film"
        case .gif: return "sparkles.tv"
        case .character: return "face.smiling.inverse"
        case .stash: return "shippingbox.fill"
        case .countdown: return "flag.checkered"
        case .quote: return "quote.bubble.fill"
        case .dice: return "die.face.5.fill"
        case .moon: return "moon.stars.fill"
        case .clipboard: return "doc.on.clipboard"
        case .screenshots: return "camera.viewfinder"
        case .palette: return "paintpalette"
        case .calculator: return "plus.forwardslash.minus"
        case .habits: return "checkmark.seal.fill"
        case .marquee: return "text.line.first.and.arrowtriangle.forward"
        case .chibi: return "figure.dance"
        }
    }
}

enum WidgetForm: String, Codable, CaseIterable, Identifiable {
    case small = "Small", wide = "Wide", tall = "Tall", large = "Large", giant = "Giant"
    var id: String { rawValue }
    var size: CGSize {
        switch self {
        case .small: return CGSize(width: 170, height: 170)
        case .wide: return CGSize(width: 360, height: 170)
        case .tall: return CGSize(width: 170, height: 360)
        case .large: return CGSize(width: 360, height: 360)
        case .giant: return CGSize(width: 560, height: 480)
        }
    }
}

struct WidgetItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: WidgetKind
    var form: WidgetForm
    var x: Double
    var y: Double
    var text = ""
    var list: [String] = []
    var done: [Bool] = []
    /// A file or folder (picture, video, GIF, stash folder) or a web address.
    var path = ""
    /// Look choice (stash object, buddy colour).
    var style = ""
    /// A date (countdown), as seconds since 1970.
    var date = 0.0
    /// Ticked days for the habit tracker: "habit index|yyyy-MM-dd".
    var marks: [String] = []

    init(kind: WidgetKind, form: WidgetForm, x: Double, y: Double, text: String = "", list: [String] = [], done: [Bool] = []) {
        self.kind = kind; self.form = form; self.x = x; self.y = y; self.text = text; self.list = list; self.done = done
    }

    /// Widgets saved by an older version lack the newer fields; they get defaults instead of being lost.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ f: T) -> T { (try? c.decode(T.self, forKey: k)) ?? f }
        id = get(.id, UUID()); kind = try c.decode(WidgetKind.self, forKey: .kind); form = get(.form, .small)
        x = get(.x, 100); y = get(.y, 100); text = get(.text, ""); list = get(.list, []); done = get(.done, [])
        path = get(.path, ""); style = get(.style, ""); date = get(.date, 0); marks = get(.marks, [])
    }
}

extension WidgetItem {
    /// Reads a saved widget list one widget at a time. A widget this version can't read (say, a kind
    /// added by a newer version) is skipped, instead of failing the whole list: that used to leave the
    /// desktop empty, and the next save then overwrote the user's layout. Nil only when `data` isn't a list.
    static func decodeList(_ data: Data) -> [WidgetItem]? {
        struct Slot: Decodable {
            let item: WidgetItem?
            init(from decoder: Decoder) throws { item = try? WidgetItem(from: decoder) }
        }
        return (try? JSONDecoder().decode([Slot].self, from: data))?.compactMap(\.item)
    }
}

// MARK: - Shared live data (one timer for every widget)

final class WidgetData: ObservableObject {
    static let shared = WidgetData()
    @Published var now = Date()
    @Published var disk = 0.0
    @Published var diskFree = ""
    @Published var battery: Double?
    @Published var charging = false
    @Published var netIn = 0.0
    @Published var netOut = 0.0

    private var timer: Timer?
    private var tick = 0
    private var lastBytes: (i: UInt64, o: UInt64, t: Date)?

    func run(_ on: Bool) {
        if on, timer == nil {
            BarModel.shared.start()
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.step() }
            t.tolerance = 0.2
            RunLoop.main.add(t, forMode: .common)
            timer = t
            step()
        } else if !on, let t = timer {
            t.invalidate()
            timer = nil
            BarModel.shared.stop()
        }
    }

    var watchClipboard = false
    @Published var clips: [String] = []
    private var pasteCount = NSPasteboard.general.changeCount

    private func step() {
        now = Date()
        tick += 1
        if watchClipboard, NSPasteboard.general.changeCount != pasteCount {
            pasteCount = NSPasteboard.general.changeCount
            if let t = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, t.count < 2000 {
                clips.removeAll { $0 == t }
                clips.insert(t, at: 0)
                if clips.count > 12 { clips.removeLast() }
            }
        }
        guard tick % 2 == 1 else { return }
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
           let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage, total > 0 {
            disk = 1 - Double(free) / Double(total)
            diskFree = ByteCountFormatter.string(fromByteCount: free, countStyle: .file) + " free"
        }
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
           let first = list.first,
           let d = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any],
           let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 {
            battery = Double(cur) / Double(max)
            charging = (d[kIOPSIsChargingKey] as? Bool) ?? false
        } else {
            battery = nil
        }
        let (i, o) = WidgetData.bytes()
        let t = Date()
        if let last = lastBytes {
            let dt = max(t.timeIntervalSince(last.t), 0.5)
            netIn = Double(i &- last.i) / dt
            netOut = Double(o &- last.o) / dt
        }
        lastBytes = (i, o, t)
    }

    /// Bytes in and out across every network interface except loopback.
    static func bytes() -> (UInt64, UInt64) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return (0, 0) }
        defer { freeifaddrs(head) }
        var i: UInt64 = 0, o: UInt64 = 0
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let a = cur.pointee
            if let addr = a.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = a.ifa_data,
               String(cString: a.ifa_name) != "lo0" {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                i += UInt64(d.ifi_ibytes); o += UInt64(d.ifi_obytes)
            }
            p = a.ifa_next
        }
        return (i, o)
    }
}

// MARK: - The store and the windows

final class WidgetStore: ObservableObject {
    static let shared = WidgetStore()
    private static let key = "widgets.v1"

    @Published var items: [WidgetItem] = [] { didSet { scheduleSave(); sync() } }
    @Published var editing = false {
        didSet {
            windows.values.forEach { $0.setEditing(editing) }
            if editing { EscapeKey.push("widgets-arrange") { [weak self] in self?.editing = false } } else { EscapeKey.pop("widgets-arrange") }
        }
    }
    @Published var floating = false {
        didSet {
            if !AppState.ephemeral { UserDefaults.standard.set(floating, forKey: "widgets.floating") }
            windows.values.forEach { $0.setFloating(floating) }
        }
    }

    private var windows: [UUID: WidgetWindow] = [:]
    private var started = false

    private init() {
        if !AppState.ephemeral, let data = UserDefaults.standard.data(forKey: WidgetStore.key),
           let saved = WidgetItem.decodeList(data) {
            items = saved
        }
        floating = UserDefaults.standard.bool(forKey: "widgets.floating")
    }

    func start() {
        started = true
        sync()
    }

    private func save() {
        saveWork = nil
        guard !AppState.ephemeral, let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: WidgetStore.key)
    }

    /// Typing in a note or dragging a widget changes `items` many times a second; the list is written
    /// out once things have been quiet for a moment, not on every keystroke.
    private var saveWork: DispatchWorkItem?
    private func scheduleSave() {
        guard !AppState.ephemeral else { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Writes anything still waiting (called as the app quits).
    func flush() {
        guard let work = saveWork else { return }
        work.cancel()
        save()
    }

    private func sync() {
        guard started else { return }
        let ids = Set(items.map(\.id))
        for (id, w) in windows where !ids.contains(id) { w.close(); windows[id] = nil }
        for item in items {
            if let w = windows[item.id] {
                if w.form != item.form { w.close(); windows[item.id] = nil } else { continue }
            }
            let w = WidgetWindow(item: item)
            w.setEditing(editing)
            w.setFloating(floating)
            if WidgetStore.hidden { w.alphaValue = 0 }
            if !steppedAway { w.orderFrontRegardless() }
            windows[item.id] = w
        }
        WidgetData.shared.run(!items.isEmpty && !guardedNow)
        WidgetData.shared.watchClipboard = items.contains { $0.kind == .clipboard }
    }

    private var guardedNow = false
    /// True while the widget windows are put away for a game.
    private var steppedAway = false
    /// Checks: widget windows are made fully see-through.
    static var hidden = false
    /// While a game is in front (game guard on Pause) the widgets step away completely: no windows,
    /// no timers, no video or web pages playing. They always come back when the guard lets go, also
    /// when the guard was switched from Pause to Calm or Off while they were away.
    func setGuarded(_ on: Bool) {
        guardedNow = on
        WidgetData.shared.run(!items.isEmpty && !on)
        let away = on && Perf.current.gameGuard == .pause
        guard away != steppedAway else { return }
        steppedAway = away
        for w in windows.values { if away { w.orderOut(nil) } else { w.orderFrontRegardless() } }
    }

    /// The first free spot on the main screen, scanning from the top-left in a grid, so new widgets
    /// never land on top of each other.
    func freeSpot(_ size: CGSize) -> CGPoint {
        let f = (NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)).insetBy(dx: 20, dy: 20)
        let taken = items.map { CGRect(x: $0.x, y: $0.y, width: $0.form.size.width, height: $0.form.size.height).insetBy(dx: -8, dy: -8) }
        var y = f.maxY - size.height
        while y >= f.minY {
            var x = f.minX
            while x + size.width <= f.maxX {
                let r = CGRect(x: x, y: y, width: size.width, height: size.height)
                if !taken.contains(where: { $0.intersects(r) }) { return r.origin }
                x += 20
            }
            y -= 20
        }
        return CGPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2)
    }

    /// Adds a widget in a free spot and brings it in front of your windows for a few seconds so you see it land.
    func add(_ kind: WidgetKind, _ form: WidgetForm) {
        let s = form.size
        let p = freeSpot(s)
        items.append(WidgetItem(kind: kind, form: form, x: p.x, y: p.y))
        if let id = items.last?.id { spotlight(id) }
        if kind == .launcher {
            let apps = ["/System/Applications/System Settings.app", "/System/Library/CoreServices/Finder.app",
                        "/Applications/Safari.app", "/System/Applications/Utilities/Terminal.app"]
            items[items.count - 1].list = apps.filter { FileManager.default.fileExists(atPath: $0) }
        }
    }

    func update(_ id: UUID, _ change: (inout WidgetItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var copy = items[i]
        change(&copy)
        if copy != items[i] { items[i] = copy }
    }

    func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    /// Lifts one widget above every window for a moment, with a pulse, then puts it back on the desktop.
    func spotlight(_ id: UUID) {
        DispatchQueue.main.async {
            guard let w = self.windows[id] else { return }
            w.level = .floating
            w.orderFrontRegardless()
            w.pulse()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { if !self.showAll { w.setFloating(self.floating) } }
        }
    }

    /// ⌃⌥⌘W: every widget comes in front of your windows (press again to send them back).
    @Published var showAll = false {
        didSet {
            if showAll { EscapeKey.push("widgets-front") { [weak self] in self?.showAll = false } } else { EscapeKey.pop("widgets-front") }
            for w in windows.values {
                if showAll { w.level = .floating; w.orderFrontRegardless() } else { w.setFloating(floating) }
            }
        }
    }
    func removeAll() { items = [] }
    func removeCharacters() { items.removeAll { $0.kind == .chibi } }

    /// Adds a dancing character in a free spot (tall form: they're taller than wide).
    func addCharacter(_ kind: ChibiKind, dance: ChibiDance = .mix) {
        let size = WidgetForm.tall.size
        let p = freeSpot(size)
        var w = WidgetItem(kind: .chibi, form: .tall, x: p.x, y: p.y)
        w.style = kind.rawValue
        w.text = dance.rawValue
        items.append(w)
        spotlight(w.id)
    }

    /// All eight characters in a row along the bottom of the main screen, each on a different dance.
    func danceParty() {
        removeCharacters()
        let f = (NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)).insetBy(dx: 20, dy: 10)
        let all = ChibiKind.allCases
        let w = min(WidgetForm.small.size.width, f.width / CGFloat(all.count))
        let dances = ChibiDance.allCases.filter { $0 != .mix }
        for (i, k) in all.enumerated() {
            var item = WidgetItem(kind: .chibi, form: .small, x: f.minX + CGFloat(i) * w, y: f.minY)
            item.style = k.rawValue
            item.text = dances[i % dances.count].rawValue
            items.append(item)
        }
        showAll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.showAll = false }
    }

    /// Ready-made sets that fill the desktop in one click.
    func addStarterSet() {
        let f = NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let pad = 24.0
        var list: [WidgetItem] = []
        list.append(WidgetItem(kind: .digitalClock, form: .wide, x: f.minX + pad, y: f.maxY - 170 - pad))
        list.append(WidgetItem(kind: .calendar, form: .small, x: f.minX + pad + 384, y: f.maxY - 170 - pad))
        list.append(WidgetItem(kind: .cpu, form: .small, x: f.minX + pad, y: f.maxY - 364 - pad))
        list.append(WidgetItem(kind: .memory, form: .small, x: f.minX + pad + 194, y: f.maxY - 364 - pad))
        list.append(WidgetItem(kind: .desktopBundle, form: .giant, x: f.maxX - 560 - pad, y: f.maxY - 480 - pad))
        items += list
    }
}

/// A borderless panel above the desktop icons. In edit mode you drag it anywhere.
final class WidgetWindow: NSPanel, NSWindowDelegate {
    let id: UUID
    let form: WidgetForm

    private final class Host<V: View>: NSHostingView<V> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    init(item: WidgetItem) {
        id = item.id
        form = item.form
        let s = item.form.size
        super.init(contentRect: CGRect(x: item.x, y: item.y, width: s.width, height: s.height),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isMovableByWindowBackground = true
        if item.kind == .chibi { hasShadow = false }   // characters stand on the desktop with no box around them
        contentView = Host(rootView: WidgetView(id: item.id)
            .environmentObject(WidgetStore.shared).environmentObject(AppState.shared)
            .environmentObject(WidgetData.shared).environmentObject(BarModel.shared))
        delegate = self
    }

    override var canBecomeKey: Bool { true }      // notes and to-do take typing
    override var canBecomeMain: Bool { false }

    func setEditing(_ on: Bool) { isMovableByWindowBackground = on }

    /// A quick grow-and-settle so you can see where a new widget landed.
    func pulse() {
        guard let layer = contentView?.layer else { return }
        let a = CAKeyframeAnimation(keyPath: "transform.scale")
        a.values = [0.6, 1.08, 0.97, 1]
        a.keyTimes = [0, 0.5, 0.8, 1]
        a.duration = 0.55
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: frame.width / 2, y: frame.height / 2)
        layer.add(a, forKey: "pulse")
    }

    func setFloating(_ on: Bool) {
        level = on ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    /// A drag reports a move for every step of the mouse. The new place is noted once the widget has
    /// rested for a moment, so a drag does not redraw and re-save every widget sixty times a second.
    private var moveNote: DispatchWorkItem?
    func windowDidMove(_ notification: Notification) {
        moveNote?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.notePlace() }
        moveNote = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func notePlace() {
        moveNote = nil
        let o = frame.origin
        WidgetStore.shared.update(id) { $0.x = o.x; $0.y = o.y }
    }

    override func close() {
        moveNote?.cancel()
        moveNote = nil
        super.close()
    }
}

// MARK: - The widget views

struct WidgetView: View {
    let id: UUID
    @State private var settings = false
    @EnvironmentObject var store: WidgetStore
    @EnvironmentObject var state: AppState

    var body: some View {
        if let item = store.items.first(where: { $0.id == id }) {
            let s = state.fx.skin.style(state.fx.colorA, state.fx.colorB)
            WidgetBody(item: item, s: s)
                .padding(item.kind == .chibi ? 0 : (item.form == .small ? 14 : 18))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background { if item.kind != .chibi { SkinBackground(s: s) } }
                .clipShape(RoundedRectangle(cornerRadius: item.kind == .chibi ? 0 : s.radius, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if store.editing {
                        HStack(spacing: 4) {
                            Menu {
                                ForEach(WidgetForm.allCases) { f in Button(f.rawValue) { store.update(id) { $0.form = f } } }
                            } label: { Image(systemName: "aspectratio") }
                            .menuStyle(.borderlessButton).fixedSize()
                            if item.kind.hasSettings {
                                Button { settings = true } label: { Image(systemName: "gearshape.fill") }.buttonStyle(.plain)
                            }
                            Button { store.remove(id) } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                        }
                        .font(.system(size: 14)).foregroundStyle(.white)
                        .padding(6).background(Capsule().fill(Color.black.opacity(0.6))).padding(8)
                    }
                }
                .overlay {
                    if store.editing {
                        RoundedRectangle(cornerRadius: s.radius).stroke(s.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    }
                }
                .contextMenu {
                    if item.kind.hasSettings { Button("Settings…") { settings = true } }
                    Menu("Form") { ForEach(WidgetForm.allCases) { f in Button(f.rawValue) { store.update(id) { $0.form = f } } } }
                    Button(store.editing ? "Done arranging" : "Arrange widgets") { store.editing.toggle() }
                    Divider()
                    Button("Remove") { store.remove(id) }
                }
                .popover(isPresented: $settings) { WidgetSettings(id: id).environmentObject(store) }
                .onAppear { if item.kind.hasSettings && item.isUnset { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { settings = true } } }
        }
    }
}

/// Picks the content for a widget's kind.
struct WidgetBody: View {
    let item: WidgetItem
    let s: SkinStyle

    var body: some View {
        switch item.kind {
        case .digitalClock: DigitalClockW(item: item, s: s)
        case .analogClock: AnalogClockW(item: item, s: s)
        case .date: DateW(item: item, s: s)
        case .calendar: CalendarW(item: item, s: s)
        case .worldClock: WorldClockW(item: item, s: s)
        case .stopwatch: StopwatchW(item: item, s: s)
        case .focusTimer: FocusW(item: item, s: s)
        case .cpu, .memory, .disk, .battery: MeterW(item: item, s: s)
        case .network: NetworkW(item: item, s: s)
        case .uptime: UptimeW(item: item, s: s)
        case .sysInfo: SysInfoW(item: item, s: s)
        case .notes: NotesW(item: item, s: s)
        case .todo: TodoW(item: item, s: s)
        case .launcher: LauncherW(item: item, s: s)
        case .desktopBundle, .downloadsBundle: BundleW(item: item, s: s)
        case .radar: RadarW(item: item, s: s)
        case .onlineVideo, .webPage: WebW(item: item, s: s)
        case .dictionary: DictionaryW(item: item, s: s)
        case .thesaurus: SimilarW(item: item, s: s)
        case .wordOfDay: WordOfDayW(item: item, s: s)
        case .picture: PictureW(item: item, s: s)
        case .videoLoop: VideoLoopW(item: item, s: s)
        case .gif: GifW(item: item, s: s)
        case .character: BuddyW(item: item, s: s)
        case .stash: StashW(item: item, s: s)
        case .countdown: CountdownW(item: item, s: s)
        case .quote: QuoteW(item: item, s: s)
        case .dice: DiceW(item: item, s: s)
        case .moon: MoonW(item: item, s: s)
        case .clipboard: ClipboardW(item: item, s: s)
        case .screenshots: ShotsW(item: item, s: s)
        case .palette: PaletteW(item: item, s: s)
        case .calculator: CalcW(item: item, s: s)
        case .habits: HabitsW(item: item, s: s)
        case .marquee: MarqueeW(item: item, s: s)
        case .chibi: ChibiW(item: item)
        }
    }
}

private func header(_ s: SkinStyle, _ text: String) -> some View {
    Text(s.title(text)).font(s.font(11, .bold)).kerning(1.2).foregroundStyle(s.dim)
}

private func big(_ form: WidgetForm) -> CGFloat {
    switch form { case .small: return 34; case .tall: return 30; case .wide: return 54; case .large: return 64; case .giant: return 96 }
}

struct DigitalClockW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    private static let hm: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    private static let sec: DateFormatter = { let f = DateFormatter(); f.dateFormat = "ss"; return f }()
    private static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEEE d MMMM"; return f }()
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header(s, "Time")
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Self.hm.string(from: data.now)).font(s.font(big(item.form), .heavy)).monospacedDigit()
                    .foregroundStyle(s.text).shadow(color: s.accent.opacity(s.glow > 0 ? 0.8 : 0), radius: s.glow)
                if item.form != .small && item.form != .tall {
                    Text(Self.sec.string(from: data.now)).font(s.font(big(item.form) * 0.4, .bold)).monospacedDigit().foregroundStyle(s.accent)
                }
            }
            Text(s.title(Self.day.string(from: data.now))).font(s.font(12)).foregroundStyle(s.dim)
        }
    }
}

struct AnalogClockW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: data.now)
        let sec = Double(c.second ?? 0), min = Double(c.minute ?? 0) + sec / 60, hr = Double((c.hour ?? 0) % 12) + min / 60
        GeometryReader { g in
            let r = Swift.min(g.size.width, g.size.height) / 2
            ZStack {
                Circle().stroke(s.edge.opacity(0.6), lineWidth: 2)
                ForEach(0..<12) { i in
                    Rectangle().fill(s.dim).frame(width: i % 3 == 0 ? 3 : 1.5, height: i % 3 == 0 ? r * 0.14 : r * 0.08)
                        .offset(y: -r * 0.86).rotationEffect(.degrees(Double(i) * 30))
                }
                hand(r * 0.5, 4, s.text).rotationEffect(.degrees(hr * 30))
                hand(r * 0.75, 3, s.text).rotationEffect(.degrees(min * 6))
                hand(r * 0.85, 1.5, s.accent).rotationEffect(.degrees(sec * 6))
                Circle().fill(s.accent).frame(width: 8, height: 8)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
    private func hand(_ len: CGFloat, _ w: CGFloat, _ c: Color) -> some View {
        Capsule().fill(c).frame(width: w, height: len).offset(y: -len / 2)
    }
}

struct DateW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        let c = Calendar.current
        VStack(alignment: .leading, spacing: 2) {
            header(s, data.now.formatted(.dateTime.weekday(.wide)))
            Spacer(minLength: 0)
            Text("\(c.component(.day, from: data.now))").font(s.font(big(item.form) * 1.4, .heavy)).foregroundStyle(s.accent)
            Text(s.title(data.now.formatted(.dateTime.month(.wide).year()))).font(s.font(14, .bold)).foregroundStyle(s.text)
            if item.form != .small {
                let doy = c.ordinality(of: .day, in: .year, for: data.now) ?? 0
                Text(s.title("Day \(doy) · week \(c.component(.weekOfYear, from: data.now))")).font(s.font(11)).foregroundStyle(s.dim)
            }
        }
    }
}

struct CalendarW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: data.now)) ?? data.now
        let days = cal.range(of: .day, in: .month, for: start)?.count ?? 30
        let lead = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7
        let today = cal.component(.day, from: data.now)
        let size: CGFloat = item.form == .small ? 9 : (item.form == .giant ? 18 : 12)
        VStack(alignment: .leading, spacing: 6) {
            header(s, data.now.formatted(.dateTime.month(.wide)))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: item.form == .small ? 2 : 6) {
                ForEach(0..<7, id: \.self) { i in
                    Text(String(cal.veryShortWeekdaySymbols[(i + cal.firstWeekday - 1) % 7])).font(s.font(size, .bold)).foregroundStyle(s.dim)
                }
                ForEach(7..<(7 + lead + days), id: \.self) { n in
                    let d = n - 7 - lead + 1
                    Text(d > 0 ? "\(d)" : "").font(s.font(size, d == today ? .heavy : .regular))
                        .foregroundStyle(d == today ? Color.black : s.text)
                        .frame(maxWidth: .infinity)
                        .background(Circle().fill(d == today ? s.accent : .clear).frame(width: size * 2, height: size * 2))
                }
            }
        }
    }
}

struct WorldClockW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    private let zones = [("Here", TimeZone.current), ("UTC", TimeZone(identifier: "UTC")!), ("London", TimeZone(identifier: "Europe/London")!),
                         ("New York", TimeZone(identifier: "America/New_York")!), ("Tokyo", TimeZone(identifier: "Asia/Tokyo")!),
                         ("Sydney", TimeZone(identifier: "Australia/Sydney")!)]
    var body: some View {
        let count = item.form == .small ? 3 : (item.form == .wide ? 3 : 6)
        VStack(alignment: .leading, spacing: 6) {
            header(s, "World")
            ForEach(Array(zones.prefix(count).enumerated()), id: \.offset) { _, z in
                HStack {
                    Text(s.title(z.0)).font(s.font(12)).foregroundStyle(s.dim)
                    Spacer()
                    Text(time(z.1)).font(s.font(item.form == .small ? 15 : 20, .bold)).monospacedDigit().foregroundStyle(s.text)
                }
            }
        }
    }
    private func time(_ tz: TimeZone) -> String {
        let f = DateFormatter(); f.timeZone = tz; f.dateFormat = "HH:mm"
        return f.string(from: data.now)
    }
}

struct StopwatchW: View {
    let item: WidgetItem; let s: SkinStyle
    @State private var started: Date?
    @State private var banked: TimeInterval = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header(s, "Stopwatch")
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: started == nil ? 3600 : 0.1)) { ctx in
                let t = banked + (started.map { ctx.date.timeIntervalSince($0) } ?? 0)
                Text(String(format: "%02d:%02d.%d", Int(t) / 60, Int(t) % 60, Int(t * 10) % 10))
                    .font(s.font(big(item.form), .heavy)).monospacedDigit().foregroundStyle(s.text)
            }
            HStack {
                SkinButton(s: s, title: started == nil ? "Start" : "Stop") {
                    if let st = started { banked += Date().timeIntervalSince(st); started = nil } else { started = Date() }
                }
                SkinButton(s: s, title: "Reset") { banked = 0; started = nil }
            }
        }
    }
}

struct FocusW: View {
    let item: WidgetItem; let s: SkinStyle
    @State private var ends: Date?
    @State private var minutes = 25
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header(s, "Focus")
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: ends == nil ? 3600 : 1)) { ctx in
                let left = max(0, ends.map { $0.timeIntervalSince(ctx.date) } ?? Double(minutes * 60))
                Text(String(format: "%02d:%02d", Int(left) / 60, Int(left) % 60))
                    .font(s.font(big(item.form), .heavy)).monospacedDigit().foregroundStyle(left == 0 && ends != nil ? s.accent : s.text)
            }
            HStack {
                SkinButton(s: s, title: ends == nil ? "Go" : "Stop") { ends = ends == nil ? Date().addingTimeInterval(Double(minutes * 60)) : nil }
                if ends == nil {
                    SkinButton(s: s, title: "\(minutes)m") { minutes = minutes >= 60 ? 5 : minutes + 5 }
                }
            }
        }
    }
}

struct MeterW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    @EnvironmentObject var bar: BarModel
    var body: some View {
        let (label, value, detail): (String, Double, String) = {
            switch item.kind {
            case .cpu: return ("Processor", bar.cpu, "\(ProcessInfo.processInfo.activeProcessorCount) cores")
            case .memory: return ("Memory", bar.memory, ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
            case .disk: return ("Disk", data.disk, data.diskFree)
            default: return ("Power", data.battery ?? 1, data.battery == nil ? "Mains power" : (data.charging ? "Charging" : "On battery"))
            }
        }()
        VStack(alignment: .leading, spacing: 6) {
            header(s, label)
            Spacer(minLength: 0)
            if item.form == .small || item.form == .large || item.form == .giant {
                ZStack {
                    Circle().stroke(s.dim.opacity(0.25), lineWidth: 10)
                    Circle().trim(from: 0, to: value).stroke(s.accent, style: StrokeStyle(lineWidth: 10, lineCap: s.radius > 0 ? .round : .butt))
                        .rotationEffect(.degrees(-90)).shadow(color: s.accent.opacity(s.glow > 0 ? 0.8 : 0), radius: s.glow)
                    Text("\(Int((value * 100).rounded()))%").font(s.font(big(item.form) * 0.6, .heavy)).foregroundStyle(s.text)
                }
                .frame(maxWidth: .infinity)
                .animation(.easeOut(duration: 0.4), value: value)
            } else {
                Text("\(Int((value * 100).rounded()))%").font(s.font(big(item.form) * 0.8, .heavy)).foregroundStyle(s.text)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(s.dim.opacity(0.2))
                        Rectangle().fill(s.accent).frame(width: g.size.width * value)
                    }
                }
                .frame(height: 10)
                .clipShape(RoundedRectangle(cornerRadius: s.radius > 0 ? 5 : 0))
            }
            Text(s.title(detail)).font(s.font(11)).foregroundStyle(s.dim)
        }
    }
}

struct NetworkW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header(s, "Network")
            Spacer(minLength: 0)
            row("arrow.down", data.netIn)
            row("arrow.up", data.netOut)
        }
    }
    private func row(_ icon: String, _ v: Double) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(s.accent)
            Text(ByteCountFormatter.string(fromByteCount: Int64(v), countStyle: .binary) + "/s")
                .font(s.font(item.form == .small ? 16 : 24, .bold)).monospacedDigit().foregroundStyle(s.text)
        }
    }
}

struct UptimeW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        let t = Int(ProcessInfo.processInfo.systemUptime) + Int(data.now.timeIntervalSince1970) * 0
        VStack(alignment: .leading, spacing: 4) {
            header(s, "Uptime")
            Spacer(minLength: 0)
            Text("\(t / 86400)d \(t % 86400 / 3600)h \(t % 3600 / 60)m").font(s.font(big(item.form) * 0.7, .heavy)).foregroundStyle(s.text)
            Text(s.title("since last restart")).font(s.font(11)).foregroundStyle(s.dim)
        }
    }
}

struct SysInfoW: View {
    let item: WidgetItem; let s: SkinStyle
    private static let chip: String = {
        var b = [CChar](repeating: 0, count: 128); var n = b.count
        return sysctlbyname("machdep.cpu.brand_string", &b, &n, nil, 0) == 0 ? String(cString: b) : "Unknown chip"
    }()
    var body: some View {
        let p = ProcessInfo.processInfo
        VStack(alignment: .leading, spacing: 6) {
            header(s, "This Mac")
            Text(Host.current().localizedName ?? "Mac").font(s.font(18, .heavy)).foregroundStyle(s.text).lineLimit(1)
            line("Chip", Self.chip)
            line("Memory", ByteCountFormatter.string(fromByteCount: Int64(p.physicalMemory), countStyle: .memory))
            line("System", p.operatingSystemVersionString)
            line("Cores", "\(p.processorCount)")
        }
    }
    private func line(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(s.title(k)).font(s.font(11)).foregroundStyle(s.dim).frame(width: 58, alignment: .leading)
            Text(v).font(s.font(11, .bold)).foregroundStyle(s.text).lineLimit(2)
        }
    }
}

struct NotesW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var store: WidgetStore
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header(s, "Notes")
            TextEditor(text: Binding(get: { item.text }, set: { v in store.update(item.id) { $0.text = v } }))
                .font(s.font(13, .regular)).foregroundStyle(s.text)
                .scrollContentBackground(.hidden).background(Color.clear)
        }
    }
}

struct TodoW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var store: WidgetStore
    @State private var draft = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header(s, "To-do")
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(item.list.indices, id: \.self) { i in
                        let done = i < item.done.count && item.done[i]
                        HStack {
                            Button {
                                store.update(item.id) { w in
                                    while w.done.count < w.list.count { w.done.append(false) }
                                    w.done[i].toggle()
                                }
                            } label: { Image(systemName: done ? "checkmark.square.fill" : "square").foregroundStyle(s.accent) }
                            .buttonStyle(.plain)
                            Text(item.list[i]).font(s.font(13, .regular)).strikethrough(done).foregroundStyle(done ? s.dim : s.text)
                            Spacer()
                            if store.editing {
                                Button { store.update(item.id) { w in w.list.remove(at: i); if i < w.done.count { w.done.remove(at: i) } } } label: {
                                    Image(systemName: "minus.circle").foregroundStyle(s.dim)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            TextField("Add…", text: $draft)
                .textFieldStyle(.plain).font(s.font(12, .regular)).foregroundStyle(s.text)
                .onSubmit {
                    let t = draft.trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty else { return }
                    store.update(item.id) { $0.list.append(t); $0.done.append(false) }
                    draft = ""
                }
        }
    }
}

struct LauncherW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var store: WidgetStore
    var body: some View {
        let size: CGFloat = item.form == .giant ? 72 : (item.form == .small ? 40 : 52)
        VStack(alignment: .leading, spacing: 8) {
            header(s, "Apps")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size + 12), spacing: 8)], spacing: 10) {
                ForEach(item.list, id: \.self) { path in
                    Button { NSWorkspace.shared.open(URL(fileURLWithPath: path)) } label: {
                        VStack(spacing: 3) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: size, height: size)
                            if item.form != .small {
                                Text(s.title(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent))
                                    .font(s.font(10)).foregroundStyle(s.text).lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Remove") { store.update(item.id) { $0.list.removeAll { $0 == path } } } }
                }
                Button {
                    let panel = NSOpenPanel()
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    panel.allowedContentTypes = [.application]
                    panel.allowsMultipleSelection = true
                    NSApp.activate(ignoringOtherApps: true)
                    if panel.runModal() == .OK {
                        let paths = panel.urls.map(\.path)
                        store.update(item.id) { w in w.list += paths.filter { !w.list.contains($0) } }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(s.accent)
                        .frame(width: size, height: size)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(s.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Bundles a folder (the Desktop or Downloads) into groups: folders, pictures, documents, apps, other.
/// Double-click opens; drag a file out to use it anywhere. Re-reads the folder only when it changes.
final class FolderWatch: ObservableObject {
    @Published var groups: [(String, [URL])] = []
    let url: URL
    private var source: DispatchSourceFileSystemObject?

    init(_ url: URL) {
        self.url = url
        reload()
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in self?.reload() }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    deinit { source?.cancel() }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .contentTypeKey],
                                                                 options: [.skipsHiddenFiles])) ?? []
        var buckets: [String: [URL]] = [:]
        for u in urls {
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey])
            let t = v?.contentType
            let group: String
            if t?.conforms(to: .application) == true { group = "Apps" }
            else if v?.isDirectory == true { group = "Folders" }
            else if t?.conforms(to: .image) == true { group = "Pictures" }
            else if t?.conforms(to: .movie) == true || t?.conforms(to: .audio) == true { group = "Media" }
            else if t?.conforms(to: .pdf) == true || t?.conforms(to: .text) == true || t?.conforms(to: .presentation) == true
                        || t?.conforms(to: .spreadsheet) == true || u.pathExtension.lowercased() == "docx" { group = "Documents" }
            else if t?.conforms(to: .archive) == true || t?.conforms(to: .diskImage) == true { group = "Archives" }
            else { group = "Other" }
            buckets[group, default: []].append(u)
        }
        let order = ["Folders", "Documents", "Pictures", "Media", "Apps", "Archives", "Other"]
        groups = order.compactMap { g in buckets[g].map { (g, $0.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) } }
    }
}

struct BundleW: View {
    let item: WidgetItem; let s: SkinStyle
    @StateObject private var watch: FolderWatch

    init(item: WidgetItem, s: SkinStyle) {
        self.item = item; self.s = s
        let fm = FileManager.default
        let dir = item.kind == .desktopBundle ? fm.urls(for: .desktopDirectory, in: .userDomainMask)[0] : fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        _watch = StateObject(wrappedValue: FolderWatch(dir))
    }

    var body: some View {
        let icon: CGFloat = item.form == .giant ? 48 : 34
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                header(s, item.kind == .desktopBundle ? "Desktop" : "Downloads")
                Spacer()
                Button { NSWorkspace.shared.open(watch.url) } label: { Image(systemName: "arrow.up.forward.square").foregroundStyle(s.dim) }
                    .buttonStyle(.plain)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if watch.groups.isEmpty {
                        Text(s.title("Nothing here")).font(s.font(12)).foregroundStyle(s.dim)
                    }
                    ForEach(watch.groups, id: \.0) { group in
                        Text(s.title("\(group.0) · \(group.1.count)")).font(s.font(11, .bold)).foregroundStyle(s.accent)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: icon + 34), spacing: 6)], alignment: .leading, spacing: 8) {
                            ForEach(group.1, id: \.self) { u in
                                VStack(spacing: 2) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: icon, height: icon)
                                    Text(u.deletingPathExtension().lastPathComponent).font(s.font(9, .regular)).foregroundStyle(s.text)
                                        .lineLimit(2).multilineTextAlignment(.center)
                                }
                                .frame(width: icon + 30)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { NSWorkspace.shared.open(u) }
                                .onDrag { NSItemProvider(contentsOf: u) ?? NSItemProvider() }
                                .help(u.lastPathComponent)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A turning sweep drawn by Core Animation (the GPU), not redrawn by SwiftUI each frame.
struct RadarW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var state: AppState
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header(s, "Scan")
            SweepView(color: NSColor(s.accent), key: "\(state.fx.colorA.r)\(state.fx.skin.rawValue)")
        }
    }
}

struct SweepView: NSViewRepresentable {
    let color: NSColor
    let key: String

    final class V: NSView {
        var key = ""
        override func layout() { super.layout(); build() }
        var color: NSColor = .green
        func build() {
            guard let root = layer else { return }
            root.sublayers?.forEach { $0.removeFromSuperlayer() }
            let side = min(bounds.width, bounds.height)
            guard side > 10 else { return }
            let frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
            let rings = CAShapeLayer()
            let p = CGMutablePath()
            for k in 1...3 { let r = side / 2 * CGFloat(k) / 3; p.addEllipse(in: CGRect(x: frame.midX - r, y: frame.midY - r, width: r * 2, height: r * 2)) }
            rings.path = p
            rings.strokeColor = color.withAlphaComponent(0.5).cgColor
            rings.fillColor = nil
            root.addSublayer(rings)
            let sweep = CAGradientLayer()
            sweep.type = .conic
            sweep.frame = frame
            sweep.startPoint = CGPoint(x: 0.5, y: 0.5); sweep.endPoint = CGPoint(x: 0.5, y: 0)
            sweep.colors = [color.withAlphaComponent(0.7).cgColor, color.withAlphaComponent(0).cgColor, NSColor.clear.cgColor]
            sweep.locations = [0, 0.2, 1]
            let m = CAShapeLayer(); m.path = CGPath(ellipseIn: CGRect(origin: .zero, size: frame.size), transform: nil)
            sweep.mask = m
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0; spin.toValue = -2 * Double.pi; spin.duration = 4; spin.repeatCount = .infinity
            sweep.addFX(spin, forKey: nil)
            root.addSublayer(sweep)
        }
    }

    func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; v.color = color; return v }
    func updateNSView(_ v: V, context: Context) {
        guard v.key != key else { return }
        v.key = key; v.color = color; v.build()
    }
}

struct SkinButton: View {
    let s: SkinStyle
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(s.title(title)).font(s.font(12, .bold)).foregroundStyle(s.edging == .bevel ? s.text : Color.black)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: min(s.radius, 8)).fill(s.edging == .bevel ? Color.white.opacity(0.6) : s.accent))
        }
        .buttonStyle(.plain)
    }
}
