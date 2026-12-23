import AppKit
import IOKit.ps
import QuartzCore

// Graphics settings. Everything Tweakaroo draws is Core Animation layers composited by the GPU, so the
// cost is mostly how many pixels are redrawn how often. These settings cap both.

enum Quality: String, Codable, Option { case low = "Low", medium = "Medium", high = "High", ultra = "Ultra", custom = "Custom" }
enum FrameCap: String, Codable, Option {
    case f24 = "24 fps", f30 = "30 fps", f60 = "60 fps", display = "Display rate"
    var hz: Float? {
        switch self { case .f24: return 24; case .f30: return 30; case .f60: return 60; case .display: return nil }
    }
}
enum RenderRes: String, Codable, Option {
    case r720 = "720p", r1080 = "1080p", r1440 = "1440p", native = "Native"
    var lines: CGFloat? {
        switch self { case .r720: return 720; case .r1080: return 1080; case .r1440: return 1440; case .native: return nil }
    }
}
/// How lower-resolution effects are stretched to the screen. Done by the GPU compositor, so it costs nothing.
enum Upscale: String, Codable, Option { case smooth = "Smooth", crisp = "Crisp", pixel = "Pixel art" }
enum GuardMode: String, Codable, Option { case off = "Off", calm = "Calm", pause = "Pause" }

struct Perf: Codable, Equatable {
    var quality = Quality.medium
    var fps = FrameCap.f30
    var res = RenderRes.r1080
    var upscale = Upscale.smooth
    /// Multiplies how many particles trails, clicks and star fields make.
    var particles = 0.8
    /// What happens while a full-screen app or a known game is in front.
    var gameGuard = GuardMode.pause
    /// On battery, drop to the Low preset.
    var batterySaver = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decode(T.self, forKey: key)) ?? fallback }
        quality = get(.quality, quality); fps = get(.fps, fps); res = get(.res, res); upscale = get(.upscale, upscale)
        particles = get(.particles, particles); gameGuard = get(.gameGuard, gameGuard); batterySaver = get(.batterySaver, batterySaver)
    }

    static func preset(_ q: Quality) -> Perf {
        var p = Perf()
        p.quality = q
        switch q {
        case .low: p.fps = .f24; p.res = .r720; p.particles = 0.45
        case .medium, .custom: p.fps = .f30; p.res = .r1080; p.particles = 0.8
        case .high: p.fps = .f60; p.res = .r1440; p.particles = 1
        case .ultra: p.fps = .display; p.res = .native; p.particles = 1.2
        }
        return p
    }

    /// The settings in force right now (battery saver can lower them).
    static var current = Perf()
    static var onBattery = false

    static var effective: Perf {
        guard current.batterySaver, onBattery, current.quality != .low else { return current }
        var p = preset(.low)
        p.gameGuard = current.gameGuard; p.upscale = current.upscale
        return p
    }

    /// The layer scale for one screen: the screen's own scale, lowered so the effects are drawn at no
    /// more than the chosen number of lines. A 2019 laptop's panel is 1800 lines at 2x; at 1080p
    /// the effects are drawn with about a third of the pixels and stretched by the compositor.
    static func scale(for screen: NSScreen) -> CGFloat {
        let native = screen.backingScaleFactor
        guard let lines = effective.res.lines else { return native }
        return max(0.5, min(native, lines / max(screen.frame.height, 1)))
    }

    static var filter: CALayerContentsFilter {
        switch effective.upscale {
        case .smooth: return .linear
        case .crisp: return .trilinear
        case .pixel: return .nearest
        }
    }

    static func refreshPower() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { onBattery = false; return }
        onBattery = type == kIOPSBatteryPowerValue
    }
}

extension CALayer {
    /// Adds an animation capped to the frame rate chosen in Graphics.
    func addFX(_ animation: CAAnimation, forKey key: String?) {
        if let hz = Perf.effective.fps.hz {
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: min(15, hz), maximum: hz, preferred: hz)
        }
        add(animation, forKey: key)
    }

    /// Applies the Graphics upscale filter to this layer and everything under it.
    func applyUpscale(_ filter: CALayerContentsFilter) {
        magnificationFilter = filter
        sublayers?.forEach { $0.applyUpscale(filter) }
    }
}

// MARK: - Game guard

/// Watches for a full-screen app or a known game in front, and for the power source changing.
/// One cheap window-list read every three seconds; nothing at all when the guard is off.
final class GameGuard {
    static let shared = GameGuard()
    /// Extra app names the user marked as games in Graphics (lower case). Empty by default.
    static var extraNames: [String] = UserDefaults.standard.stringArray(forKey: "guard.extra") ?? []
    private static var categoryCache: [String: Bool] = [:]

    /// True when the app's own Info.plist files it under one of macOS's game categories.
    static func isGameApp(_ app: NSRunningApplication) -> Bool {
        guard let url = app.bundleURL else { return false }
        if let known = categoryCache[url.path] { return known }
        let category = (Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String) ?? ""
        let game = category.hasSuffix("-games") || category == "public.app-category.games"
        categoryCache[url.path] = game
        return game
    }

    private(set) var active = false
    var onChange: ((Bool) -> Void)?
    var onPower: (() -> Void)?
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    private var spaceObserver: NSObjectProtocol?
    private var power: CFRunLoopSource?

    func start() {
        guard observer == nil else { return }
        Perf.refreshPower()
        let ws = NSWorkspace.shared.notificationCenter
        observer = ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.check()
        }
        // An app going into (or out of) full screen changes the Space.
        spaceObserver = ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.check()
        }
        // Plugging in or unplugging is told to us by macOS as it happens (no checking by the clock).
        let me = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<GameGuard>.fromOpaque(context).takeUnretainedValue().check()
        }, me)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            power = src
        }
        check()
    }

    /// A borderless game can fill the screen without any app switch or Space change, which nothing
    /// announces: that is looked for every three seconds, but only while the guard is switched on.
    private func retime() {
        let wanted = Perf.current.gameGuard != .off
        if wanted, timer == nil {
            let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.check() }
            t.tolerance = 1
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !wanted, let t = timer {
            t.invalidate()
            timer = nil
        }
    }

    func check() {
        retime()
        let wasBattery = Perf.onBattery
        Perf.refreshPower()
        if wasBattery != Perf.onBattery { onPower?() }
        let now = Perf.current.gameGuard != .off && GameGuard.gameInFront()
        if now != active {
            active = now
            onChange?(now)
        }
    }

    static func gameInFront() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return false }
        let name = (app.localizedName ?? "").lowercased()
        let id = (app.bundleIdentifier ?? "").lowercased()
        if isGameApp(app) || extraNames.contains(where: { !$0.isEmpty && (name.contains($0) || id.contains($0)) }) { return true }
        // Any window of the front app that covers a whole screen (full screen or a borderless game).
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let screens = NSScreen.screens.map { $0.frame.size }
        for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier && (w[kCGWindowLayer as String] as? Int) == 0 {
            guard let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: dict as CFDictionary) else { continue }
            if screens.contains(where: { abs($0.width - r.width) < 2 && abs($0.height - r.height) < 2 }) { return true }
        }
        return false
    }
}
