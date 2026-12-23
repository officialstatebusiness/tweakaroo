import AppKit
import ServiceManagement

// Everything in this file changes ordinary per-user preferences: the same settings `defaults write`
// changes. Nothing here touches System Integrity Protection, system files or other apps' code.

// MARK: - Preference access

enum Prefs {
    static let global = "-g"

    static func read(_ domain: String, _ key: String) -> Any? {
        if domain == global {
            return CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString)
    }

    static func write(_ domain: String, _ key: String, _ value: Any?) {
        let v = value as CFPropertyList?
        if domain == global {
            CFPreferencesSetValue(key as CFString, v, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        } else {
            CFPreferencesSetAppValue(key as CFString, v, domain as CFString)
            CFPreferencesAppSynchronize(domain as CFString)
        }
    }
}

enum PrefValue: Equatable {
    case bool(Bool), int(Int), double(Double), string(String)

    init?(_ any: Any?) {
        guard let any else { return nil }
        if let s = any as? String { self = .string(s); return }
        guard let n = any as? NSNumber else { return nil }
        if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) }
        else if CFNumberIsFloatType(n) { self = .double(n.doubleValue) }
        else { self = .int(n.intValue) }
    }

    var plist: Any {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i
        case .double(let d): return d
        case .string(let s): return s
        }
    }

    var number: Double? {
        switch self {
        case .bool(let b): return b ? 1 : 0
        case .int(let i): return Double(i)
        case .double(let d): return d
        case .string(let s): return Double(s)
        }
    }

    /// Loose comparison: preferences written by hand often store 1 for true or "1" for 1.
    func matches(_ other: PrefValue) -> Bool {
        if case .string(let a) = self, case .string(let b) = other { return a == b }
        if let a = number, let b = other.number { return abs(a - b) < 0.0001 }
        return false
    }
}

// MARK: - The catalogue

/// What has to restart before a change shows.
enum Restart: String, CaseIterable {
    case none, dock, finder, systemUI, apps
    var process: String? {
        switch self {
        case .dock: return "Dock"
        case .finder: return "Finder"
        case .systemUI: return "SystemUIServer"
        case .none, .apps: return nil
        }
    }
}

struct Tweak: Identifiable {
    enum Control {
        /// `absent` is the state macOS uses when the key was never written.
        case toggle(on: PrefValue, off: PrefValue, absent: Bool)
        case slider(ClosedRange<Double>, step: Double, absent: Double, unit: String, whole: Bool)
        case choice([(label: String, value: PrefValue)], absent: Int)
    }
    let tab: Tab
    let section: String
    let title: String
    let detail: String
    let domain: String
    let key: String
    let control: Control
    let restart: Restart
    var id: String { domain + "|" + key }

    static func flag(_ tab: Tab, _ section: String, _ title: String, _ detail: String, _ domain: String, _ key: String,
                     absent: Bool = false, inverted: Bool = false, restart: Restart) -> Tweak {
        Tweak(tab: tab, section: section, title: title, detail: detail, domain: domain, key: key,
              control: .toggle(on: .bool(!inverted), off: .bool(inverted), absent: absent), restart: restart)
    }

    static func slide(_ tab: Tab, _ section: String, _ title: String, _ detail: String, _ domain: String, _ key: String,
                      _ range: ClosedRange<Double>, step: Double, absent: Double, unit: String = "", whole: Bool = false, restart: Restart) -> Tweak {
        Tweak(tab: tab, section: section, title: title, detail: detail, domain: domain, key: key,
              control: .slider(range, step: step, absent: absent, unit: unit, whole: whole), restart: restart)
    }

    static func pick(_ tab: Tab, _ section: String, _ title: String, _ detail: String, _ domain: String, _ key: String,
                     _ options: [(label: String, value: PrefValue)], absent: Int = 0, restart: Restart) -> Tweak {
        Tweak(tab: tab, section: section, title: title, detail: detail, domain: domain, key: key,
              control: .choice(options, absent: absent), restart: restart)
    }

    private static let dock = "com.apple.dock", finder = "com.apple.finder", shots = "com.apple.screencapture", g = Prefs.global

    static let all: [Tweak] = [
        // Dock: size and shape
        .slide(.dock, "Size", "Icon size", "System Settings stops at 128. This goes to 256.", dock, "tilesize", 16...256, step: 1, absent: 48, unit: "pt", restart: .dock),
        .flag(.dock, "Size", "Magnify on hover", "Icons grow as the pointer passes.", dock, "magnification", restart: .dock),
        .slide(.dock, "Size", "Magnified size", "How big icons get under the pointer. Goes past the normal limit.", dock, "largesize", 16...512, step: 1, absent: 64, unit: "pt", restart: .dock),
        .pick(.dock, "Size", "Position", "Which edge the Dock sits on.", dock, "orientation",
              [("Bottom", .string("bottom")), ("Left", .string("left")), ("Right", .string("right"))], restart: .dock),
        // Dock: animation
        .pick(.dock, "Animation", "Minimise effect", "\"Suck\" is a hidden third effect.", dock, "mineffect",
              [("Genie", .string("genie")), ("Scale", .string("scale")), ("Suck", .string("suck"))], restart: .dock),
        .flag(.dock, "Animation", "Bounce icons when opening apps", "", dock, "launchanim", absent: true, restart: .dock),
        .flag(.dock, "Animation", "Hide the Dock automatically", "", dock, "autohide", restart: .dock),
        .slide(.dock, "Animation", "Delay before the hidden Dock appears", "0 makes it instant.", dock, "autohide-delay", 0...2, step: 0.05, absent: 0.5, unit: "s", restart: .dock),
        .slide(.dock, "Animation", "Dock slide speed", "Length of the show and hide animation. 0 removes it.", dock, "autohide-time-modifier", 0...3, step: 0.05, absent: 0.5, unit: "s", restart: .dock),
        .slide(.dock, "Animation", "Mission Control speed", "Length of the zoom animation. Newer macOS versions may ignore it.", dock, "expose-animation-duration", 0.05...1.5, step: 0.05, absent: 0.5, unit: "s", restart: .dock),
        // Dock: behaviour
        .flag(.dock, "Behaviour", "Show only open apps", "Turns the Dock into a pure task switcher.", dock, "static-only", restart: .dock),
        .flag(.dock, "Behaviour", "Dim icons of hidden apps", "Apps you hid with ⌘H look see-through.", dock, "showhidden", restart: .dock),
        .flag(.dock, "Behaviour", "Show recent apps", "", dock, "show-recents", absent: true, restart: .dock),
        .flag(.dock, "Behaviour", "Minimise windows into their app icon", "", dock, "minimize-to-application", restart: .dock),
        .flag(.dock, "Behaviour", "Scroll on an icon to show its windows", "Scroll up over a Dock icon.", dock, "scroll-to-open", restart: .dock),
        .flag(.dock, "Behaviour", "Highlight items in stacks on hover", "", dock, "mouse-over-hilite-stack", restart: .dock),
        .flag(.dock, "Behaviour", "Rearrange Spaces by recent use", "Off keeps your Spaces in a fixed order.", dock, "mru-spaces", absent: true, restart: .dock),

        // Finder
        .flag(.finder, "Show more", "Show hidden files", "Files and folders whose names start with a dot.", finder, "AppleShowAllFiles", restart: .finder),
        .flag(.finder, "Show more", "Show all file extensions", "", g, "AppleShowAllExtensions", restart: .finder),
        .flag(.finder, "Show more", "Path bar", "The folder trail along the bottom of each window.", finder, "ShowPathbar", restart: .finder),
        .flag(.finder, "Show more", "Status bar", "Item count and free space.", finder, "ShowStatusBar", restart: .finder),
        .flag(.finder, "Show more", "Full path in the window title", "", finder, "_FXShowPosixPathInTitle", restart: .finder),
        .flag(.finder, "Behaviour", "Folders first when sorting by name", "", finder, "_FXSortFoldersFirst", restart: .finder),
        .flag(.finder, "Behaviour", "Warn before changing a file extension", "", finder, "FXEnableExtensionChangeWarning", absent: true, restart: .finder),
        .flag(.finder, "Behaviour", "Allow quitting Finder (⌘Q)", "Adds Quit to the Finder menu.", finder, "QuitMenuItem", restart: .finder),
        .flag(.finder, "Behaviour", "Turn off Finder animations", "Windows and Get Info panels open instantly.", finder, "DisableAllAnimations", restart: .finder),
        .flag(.finder, "Behaviour", "Show icons on the desktop", "Off gives a completely clean desktop. Your files stay in the Desktop folder.", finder, "CreateDesktop", absent: true, restart: .finder),

        // Windows and motion (apps read these when they start)
        .flag(.windows, "Animation", "Animate windows opening", "", g, "NSAutomaticWindowAnimationsEnabled", absent: true, restart: .apps),
        .slide(.windows, "Animation", "Window resize speed", "Time for animated resizes, such as zoom. Lower is faster.", g, "NSWindowResizeTime", 0.001...0.5, step: 0.001, absent: 0.2, unit: "s", restart: .apps),
        .flag(.windows, "Animation", "Smooth scrolling", "", g, "NSScrollAnimationEnabled", absent: true, restart: .apps),
        .slide(.windows, "Animation", "Quick Look open speed", "Newer macOS versions may ignore it.", g, "QLPanelAnimationDuration", 0...0.5, step: 0.01, absent: 0.2, unit: "s", restart: .apps),
        .slide(.windows, "Animation", "Title bar icon hover delay", "How long before the folder icon appears in a window title.", g, "NSToolbarTitleViewRolloverDelay", 0...1, step: 0.05, absent: 0.5, unit: "s", restart: .apps),
        .slide(.windows, "Animation", "Tooltip delay", "", g, "NSInitialToolTipDelay", 0...3000, step: 50, absent: 1000, unit: "ms", whole: true, restart: .apps),
        .pick(.windows, "Look", "Scroll bars", "", g, "AppleShowScrollBars",
              [("Automatic", .string("Automatic")), ("When scrolling", .string("WhenScrolling")), ("Always", .string("Always"))], restart: .apps),
        .pick(.windows, "Look", "Sidebar icon size", "", g, "NSTableViewDefaultSizeMode",
              [("Small", .int(1)), ("Medium", .int(2)), ("Large", .int(3))], absent: 1, restart: .apps),
        .flag(.windows, "Look", "Tint windows with the wallpaper colour", "", g, "AppleReduceDesktopTinting", absent: true, inverted: true, restart: .apps),
        .pick(.windows, "Look", "Double-click a title bar to", "", g, "AppleActionOnDoubleClick",
              [("Zoom", .string("Maximize")), ("Minimise", .string("Minimize")), ("Do nothing", .string("None"))], restart: .apps),

        // Screenshots
        .pick(.screenshots, "Screenshots", "File format", "", shots, "type",
              [("PNG", .string("png")), ("JPEG", .string("jpg")), ("HEIC", .string("heic")), ("PDF", .string("pdf")), ("TIFF", .string("tiff"))], restart: .systemUI),
        .flag(.screenshots, "Screenshots", "Shadow around window screenshots", "", shots, "disable-shadow", absent: true, inverted: true, restart: .systemUI),
        .flag(.screenshots, "Screenshots", "Floating preview after a screenshot", "", shots, "show-thumbnail", absent: true, restart: .systemUI),
        .flag(.screenshots, "Screenshots", "Date and time in the file name", "", shots, "include-date", absent: true, restart: .systemUI),
    ]
}

// MARK: - The store

final class TweakStore: ObservableObject {
    static let shared = TweakStore()
    /// Test runs: read settings, never write them.
    static var readOnly = false

    /// Bumped whenever a preference may have changed, so rows re-read their values.
    @Published var revision = 0
    @Published var pending: Set<Restart> = []
    @Published var message = ""

    private let defaults = UserDefaults.standard
    private static let originalsKey = "originals.v1", absentMark = "__tweakaroo_absent__"

    // MARK: Reading

    func value(_ t: Tweak) -> PrefValue? { PrefValue(Prefs.read(t.domain, t.key)) }

    func isOn(_ t: Tweak) -> Bool {
        guard case .toggle(let on, _, let absent) = t.control else { return false }
        return value(t).map { $0.matches(on) } ?? absent
    }

    func number(_ t: Tweak) -> Double {
        guard case .slider(let range, _, let absent, _, _) = t.control else { return 0 }
        let n = value(t)?.number ?? absent
        return min(max(n, range.lowerBound), range.upperBound)
    }

    func choice(_ t: Tweak) -> Int {
        guard case .choice(let options, let absent) = t.control else { return 0 }
        guard let v = value(t) else { return absent }
        return options.firstIndex { $0.value.matches(v) } ?? absent
    }

    var changedCount: Int { (defaults.dictionary(forKey: TweakStore.originalsKey) ?? [:]).count }

    // MARK: Writing (the first write of each key remembers what was there)

    private func remember(_ domain: String, _ key: String) {
        var originals = defaults.dictionary(forKey: TweakStore.originalsKey) ?? [:]
        let id = domain + "|" + key
        guard originals[id] == nil else { return }
        originals[id] = Prefs.read(domain, key) ?? TweakStore.absentMark
        defaults.set(originals, forKey: TweakStore.originalsKey)
    }

    private func write(_ domain: String, _ key: String, _ value: Any?, restart: Restart) {
        guard !TweakStore.readOnly else { return }
        remember(domain, key)
        Prefs.write(domain, key, value)
        if restart != .none { pending.insert(restart) }
        revision += 1
    }

    /// For the Takeover switches: remembered for "Undo everything" like every other change.
    func writeTakeover(_ domain: String, _ key: String, _ value: Any?, restart: Restart) {
        write(domain, key, value, restart: restart)
    }

    func set(_ t: Tweak, on: Bool) {
        guard case .toggle(let onValue, let offValue, _) = t.control else { return }
        write(t.domain, t.key, (on ? onValue : offValue).plist, restart: t.restart)
    }

    func set(_ t: Tweak, number: Double) {
        guard case .slider(_, _, _, _, let whole) = t.control else { return }
        write(t.domain, t.key, whole ? Int(number.rounded()) as Any : number as Any, restart: t.restart)
    }

    func set(_ t: Tweak, choice: Int) {
        guard case .choice(let options, _) = t.control, options.indices.contains(choice) else { return }
        write(t.domain, t.key, options[choice].value.plist, restart: t.restart)
    }

    // MARK: Accent colour and dark mode

    /// macOS's own accent colours: the number it stores, and the matching text-highlight colour.
    static let accents: [(name: String, id: Int?, highlight: String?, swatch: RGB)] = [
        ("Multicolour", nil, nil, RGB(0.55, 0.55, 0.6)),
        ("Blue", 4, "0.698039 0.843137 1.000000 Blue", RGB(0.0, 0.48, 1.0)),
        ("Purple", 5, "0.968627 0.831373 1.000000 Purple", RGB(0.65, 0.31, 0.65)),
        ("Pink", 6, "1.000000 0.749020 0.823529 Pink", RGB(0.97, 0.31, 0.62)),
        ("Red", 0, "1.000000 0.733333 0.721569 Red", RGB(0.88, 0.22, 0.24)),
        ("Orange", 1, "1.000000 0.874510 0.701961 Orange", RGB(0.97, 0.51, 0.11)),
        ("Yellow", 2, "1.000000 0.937255 0.690196 Yellow", RGB(1.0, 0.78, 0.15)),
        ("Green", 3, "0.752941 0.964706 0.678431 Green", RGB(0.38, 0.73, 0.27)),
        ("Graphite", -1, "0.847059 0.847059 0.862745 Graphite", RGB(0.55, 0.55, 0.55)),
    ]

    var accent: Int? { PrefValue(Prefs.read(Prefs.global, "AppleAccentColor"))?.number.map { Int($0) } }

    func setAccent(_ id: Int?) {
        guard let entry = TweakStore.accents.first(where: { $0.id == id }) else { return }
        write(Prefs.global, "AppleAccentColor", entry.id, restart: .none)
        write(Prefs.global, "AppleHighlightColor", entry.highlight, restart: .none)
        guard !TweakStore.readOnly else { return }
        // The same notices System Settings posts, so running apps pick the colour up straight away.
        let center = DistributedNotificationCenter.default()
        center.postNotificationName(.init("AppleColorPreferencesChangedNotification"), object: nil, userInfo: nil, deliverImmediately: true)
        center.postNotificationName(.init("AppleAquaColorVariantChanged"), object: nil, userInfo: nil, deliverImmediately: true)
    }

    var isDark: Bool { (Prefs.read(Prefs.global, "AppleInterfaceStyle") as? String) == "Dark" }

    /// Uses System Events, so macOS asks once for permission to control it.
    func setDark(_ dark: Bool) {
        guard !TweakStore.readOnly else { return }
        let script = "tell application \"System Events\" to tell appearance preferences to set dark mode to \(dark)"
        DispatchQueue.global().async {
            let status = TweakStore.run("/usr/bin/osascript", ["-e", script])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if status != 0 { self.message = "macOS didn't allow the switch. Allow Tweakaroo under Privacy & Security › Automation." }
                self.revision += 1
            }
        }
    }

    // MARK: Hiding the real Dock (for the taskbar looks)

    /// The Dock can't be switched off, but auto-hide with a very long delay keeps it from ever sliding out.
    var dockHidden: Bool {
        (PrefValue(Prefs.read("com.apple.dock", "autohide"))?.number ?? 0) == 1
            && (PrefValue(Prefs.read("com.apple.dock", "autohide-delay"))?.number ?? 0) >= 100
    }

    func setDockHidden(_ hide: Bool) {
        if hide {
            write("com.apple.dock", "autohide", true, restart: .dock)
            write("com.apple.dock", "autohide-delay", 1000.0, restart: .dock)
        } else {
            // Back to how the Dock was before it was put away: it may already have been set to hide
            // itself, with its own delay, and that is what comes back (not simply "always showing").
            let wasHiding = PrefValue(original("com.apple.dock", "autohide") ?? nil)?.number == 1
            var delay = original("com.apple.dock", "autohide-delay") ?? nil
            if let n = PrefValue(delay)?.number, n >= 100 { delay = nil }      // never our own long delay
            write("com.apple.dock", "autohide", wasHiding, restart: .dock)
            write("com.apple.dock", "autohide-delay", delay, restart: .dock)
        }
        message = hide ? "Reshell to put the Dock away. Switch this off and reshell to get it back." : "Reshell to bring the Dock back."
    }

    /// What a setting was before Tweakaroo first changed it: nil if it was never changed here,
    /// .some(nil) if it had no value then.
    private func original(_ domain: String, _ key: String) -> Any?? {
        guard let old = (defaults.dictionary(forKey: TweakStore.originalsKey) ?? [:])[domain + "|" + key] else { return nil }
        return .some((old as? String) == TweakStore.absentMark ? nil : old)
    }

    // MARK: Dock spacers

    private static let spacerFlag = "addedDockSpacers"

    func addDockSpacer(small: Bool) {
        guard !TweakStore.readOnly, var apps = Prefs.read("com.apple.dock", "persistent-apps") as? [Any], !apps.isEmpty else {
            message = "Couldn't read the Dock's app list, so nothing was changed."
            return
        }
        apps.append(["tile-data": [String: Any](), "tile-type": small ? "small-spacer-tile" : "spacer-tile"] as [String: Any])
        Prefs.write("com.apple.dock", "persistent-apps", apps)
        defaults.set(true, forKey: TweakStore.spacerFlag)
        pending.insert(.dock)
        message = "Spacer added to the end of the Dock. Reshell, then drag it where you want it."
    }

    func removeDockSpacers() {
        guard !TweakStore.readOnly, let apps = Prefs.read("com.apple.dock", "persistent-apps") as? [Any] else { return }
        let kept = apps.filter { (($0 as? [String: Any])?["tile-type"] as? String)?.hasSuffix("spacer-tile") != true }
        guard kept.count != apps.count, !kept.isEmpty else { return }
        Prefs.write("com.apple.dock", "persistent-apps", kept)
        defaults.set(false, forKey: TweakStore.spacerFlag)
        pending.insert(.dock)
        message = "Spacers removed. Reshell to see it."
    }

    // MARK: Wallpaper

    private static let wallpaperKey = "originalWallpapers.v1"

    /// Draws a wallpaper in the theme colours and sets it on every display.
    func makeWallpaper(_ a: RGB, _ b: RGB) {
        guard !TweakStore.readOnly else { return }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tweakaroo/Wallpapers")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var originals = defaults.dictionary(forKey: TweakStore.wallpaperKey) as? [String: String] ?? [:]
        for (i, screen) in NSScreen.screens.enumerated() {
            let px = CGSize(width: screen.frame.width * screen.backingScaleFactor, height: screen.frame.height * screen.backingScaleFactor)
            guard let image = Wallpaper.draw(a, b, size: px, seed: UInt64(Date().timeIntervalSince1970) &+ UInt64(i)) else { continue }
            let url = dir.appendingPathComponent("wallpaper-\(Int(Date().timeIntervalSince1970))-\(i).png")
            guard Wallpaper.save(image, to: url) else { continue }
            let id = String(i)
            if originals[id] == nil, let current = NSWorkspace.shared.desktopImageURL(for: screen) { originals[id] = current.path }
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
        defaults.set(originals, forKey: TweakStore.wallpaperKey)
        message = "Wallpaper set. Press it again for a different one."
    }

    var canRestoreWallpaper: Bool { !(defaults.dictionary(forKey: TweakStore.wallpaperKey) ?? [:]).isEmpty }

    func restoreWallpaper() {
        guard !TweakStore.readOnly, let originals = defaults.dictionary(forKey: TweakStore.wallpaperKey) as? [String: String] else { return }
        for (i, screen) in NSScreen.screens.enumerated() {
            guard let path = originals[String(i)], FileManager.default.fileExists(atPath: path) else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen, options: [:])
        }
        defaults.removeObject(forKey: TweakStore.wallpaperKey)
        revision += 1
    }

    // MARK: Reshell and restore

    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Restart the Dock, Finder and menu bar services so waiting changes show. macOS relaunches them itself.
    func reshell(everything: Bool = false) {
        let targets: Set<Restart> = everything ? [.dock, .finder, .systemUI] : pending.intersection([.dock, .finder, .systemUI])
        let needsApps = pending.contains(.apps)
        pending = []
        FXEngine.shared.reshell {
            guard !TweakStore.readOnly else { return }
            // Off the main thread: waiting for the three little helpers must not hitch the animation.
            let names = targets.compactMap(\.process)
            DispatchQueue.global(qos: .userInitiated).async {
                for name in names { TweakStore.run("/usr/bin/killall", [name]) }
            }
        }
        message = needsApps ? "Window and motion changes show in each app the next time you open it." : ""
    }

    /// Put back every preference Tweakaroo changed, exactly as it was before the first change.
    func restoreAll() {
        guard !TweakStore.readOnly else { return }
        let originals = defaults.dictionary(forKey: TweakStore.originalsKey) ?? [:]
        for (id, old) in originals {
            let parts = id.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            Prefs.write(parts[0], parts[1], (old as? String) == TweakStore.absentMark ? nil : old)
        }
        defaults.removeObject(forKey: TweakStore.originalsKey)
        if defaults.bool(forKey: TweakStore.spacerFlag) { removeDockSpacers() }
        restoreWallpaper()
        let center = DistributedNotificationCenter.default()
        center.postNotificationName(.init("AppleColorPreferencesChangedNotification"), object: nil, userInfo: nil, deliverImmediately: true)
        center.postNotificationName(.init("AppleAquaColorVariantChanged"), object: nil, userInfo: nil, deliverImmediately: true)
        revision += 1
        reshell(everything: true)
        message = "Everything is back to how it was before Tweakaroo."
    }

    // MARK: Start at login

    var canLoginItem: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }
    var startsAtLogin: Bool { canLoginItem && SMAppService.mainApp.status == .enabled }

    func setStartsAtLogin(_ on: Bool) {
        guard canLoginItem, !TweakStore.readOnly else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "macOS refused: \(error.localizedDescription)"
        }
        revision += 1
    }
}

// MARK: - Generated wallpapers

enum Wallpaper {
    static func draw(_ a: RGB, _ b: RGB, size: CGSize, seed: UInt64) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var state = seed | 1
        func rnd() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) % 100_000) / 100_000
        }
        let base = CGGradient(colorsSpace: space, colors: [a.mix(.black, 0.78).cg(), b.mix(.black, 0.7).cg(), RGB(0.02, 0.02, 0.05).cg()] as CFArray, locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(base, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])
        for i in 0..<9 {
            let col = i % 3 == 0 ? a : (i % 3 == 1 ? b : a.mix(b, 0.5))
            let c = CGPoint(x: size.width * rnd(), y: size.height * rnd())
            let r = size.width * (0.18 + rnd() * 0.32)
            let g = CGGradient(colorsSpace: space, colors: [col.cg(0.5), col.cg(0.14), col.cg(0)] as CFArray, locations: [0, 0.5, 1])!
            ctx.setBlendMode(.screen)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
        }
        ctx.setBlendMode(.normal)
        let shade = CGGradient(colorsSpace: space, colors: [CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0), CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45)] as CFArray, locations: [0.45, 1])!
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        ctx.drawRadialGradient(shade, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: hypot(size.width, size.height) / 2, options: [])
        return ctx.makeImage()
    }

    static func save(_ image: CGImage, to url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }
}
