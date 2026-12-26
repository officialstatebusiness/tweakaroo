import AppKit
import SwiftUI

// MARK: - Colour

struct RGB: Codable, Equatable {
    var r: Double
    var g: Double
    var b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    init(_ c: NSColor) {
        let s = c.usingColorSpace(.sRGB) ?? NSColor.white
        self.init(Double(s.redComponent), Double(s.greenComponent), Double(s.blueComponent))
    }

    static func hue(_ h: Double, s: Double = 1, v: Double = 1) -> RGB {
        RGB(NSColor(colorSpace: .sRGB, hue: CGFloat(h - floor(h)), saturation: CGFloat(s), brightness: CGFloat(v), alpha: 1))
    }

    static let black = RGB(0, 0, 0)
    static let white = RGB(1, 1, 1)

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    var ns: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    func cg(_ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t) }
}

// MARK: - Option enums (the raw value is also the label shown in the panel)

protocol Option: CaseIterable, Identifiable, Hashable, RawRepresentable where RawValue == String, AllCases: RandomAccessCollection {
    var label: String { get }
}
extension Option {
    var id: String { rawValue }
    var label: String { rawValue }
}

enum TrailStyle: String, Codable, Option { case off = "Off", comet = "Comet", sparkle = "Sparkle", rainbow = "Rainbow", ember = "Ember", bubbles = "Bubbles" }
enum ClickStyle: String, Codable, Option { case off = "Off", ripple = "Ripple", shockwave = "Shockwave", burst = "Burst", confetti = "Confetti" }
enum EdgeStyle: String, Codable, Option { case off = "Off", theme = "Theme spin", rainbow = "Rainbow", breathe = "Breathe", chase = "Chase" }
enum WallStyle: String, Codable, Option {
    case off = "Off", aurora = "Aurora", starfield = "Warp stars", glyphFall = "Glyph fall", synthGrid = "Synth grid"
    case flat = "Flat colour", dots = "Dot grid"
    case phosphor = "Phosphor terminal", wire3D = "3D wireframe", hexHive = "Hex hive", radar = "Tactical radar"
    case confetti = "Confetti rain", bubbles = "Bubble float", rainbowWaves = "Rainbow waves", starburst = "Starburst", lavaLamp = "Lava lamp"
}
enum LaunchStyle: String, Codable, Option { case off = "Off", zoom = "Zoom", portal = "Portal", cube = "3D cube", flip = "3D flip" }
enum BarStyle: String, Codable, Option {
    case off = "Off", retro = "Retro PC bar", status = "Status panel"
    case terminal = "Terminal strip", y2k = "Y2K HUD", hive = "Hive console", tactical = "Tactical bar"
}
enum BootStyle: String, Codable, Option {
    case logo = "Logo flash", bios = "PC self-test", log = "Boot log"
    case terminal = "Terminal link-up", mission = "Mission briefing", hive = "Hive signal"
}

// MARK: - Effect settings

struct FX: Codable, Equatable {
    struct Trail: Codable, Equatable { var style = TrailStyle.off; var size = 1.0; var life = 0.6 }
    struct Click: Codable, Equatable { var style = ClickStyle.off; var size = 1.0 }
    struct Edge: Codable, Equatable {
        var style = EdgeStyle.off; var width = 5.0; var speed = 1.0
        /// Secret: the edge light repeated inwards as reflections, like an infinity mirror.
        var mirror = false
        /// Space between reflections, in ring widths (0 = touching).
        var mirrorGap = 0.0
        /// How much dimmer each reflection gets towards the centre (0 = none).
        var mirrorFade = 0.6
        /// How far each ring's lights are shifted from the ring outside it (1 = an even spiral).
        var mirrorTwist = 0.45

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            style = c.value(.style, or: style); width = c.value(.width, or: width); speed = c.value(.speed, or: speed)
            mirror = c.value(.mirror, or: mirror); mirrorGap = c.value(.mirrorGap, or: mirrorGap)
            mirrorFade = c.value(.mirrorFade, or: mirrorFade); mirrorTwist = c.value(.mirrorTwist, or: mirrorTwist)
        }
    }
    struct Border: Codable, Equatable { var on = false; var width = 3.0; var radius = 14.0; var animated = true }
    struct Wall: Codable, Equatable { var style = WallStyle.off; var opacity = 0.85; var speed = 1.0 }
    struct Filter: Codable, Equatable {
        var tint = false; var tintStrength = 0.12
        var scanlines = false
        var vignette = false; var vignetteStrength = 0.45
    }
    struct MenuBar: Codable, Equatable { var on = false; var strength = 0.35; var animated = true }
    struct DockGlow: Codable, Equatable { var on = false; var strength = 0.5 }
    struct Apps: Codable, Equatable { var launch = LaunchStyle.off; var switchHUD = false; var bootSplash = true }
    struct Shell: Codable, Equatable { var bar = BarStyle.off; var boot = BootStyle.logo }

    var master = true
    var theme = "stock"
    var colorA = RGB(0.0, 0.9, 1.0)
    var colorB = RGB(1.0, 0.2, 0.8)
    var trail = Trail()
    var click = Click()
    var edge = Edge()
    var border = Border()
    var wall = Wall()
    var filter = Filter()
    var menuBar = MenuBar()
    var dock = DockGlow()
    var apps = Apps()
    var shell = Shell()
    /// How widgets, bars, camera frames and chat are drawn.
    var skin = Skin.glass
    var perf = Perf()

    /// True when anything draws in the full-screen overlay window.
    var usesOverlay: Bool {
        master && (trail.style != .off || click.style != .off || edge.style != .off || border.on
            || filter.tint || filter.scanlines || filter.vignette || menuBar.on
            || apps.launch != .off || apps.switchHUD)
    }
    /// True when the pointer timer has work to do (trails and click effects). The outline around the
    /// front window has its own follower (Follow.swift).
    var needsTimer: Bool { master && (trail.style != .off || click.style != .off) }
}

extension FX {
    /// Settings saved by an older version lack the newer sections. Anything missing or unreadable
    /// falls back to its default instead of throwing the whole saved look away.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        master = c.value(.master, or: master); theme = c.value(.theme, or: theme)
        colorA = c.value(.colorA, or: colorA); colorB = c.value(.colorB, or: colorB)
        trail = c.value(.trail, or: trail); click = c.value(.click, or: click); edge = c.value(.edge, or: edge)
        border = c.value(.border, or: border); wall = c.value(.wall, or: wall); filter = c.value(.filter, or: filter)
        menuBar = c.value(.menuBar, or: menuBar); dock = c.value(.dock, or: dock)
        apps = c.value(.apps, or: apps); shell = c.value(.shell, or: shell)
        skin = c.value(.skin, or: skin); perf = c.value(.perf, or: perf)
    }
}

// MARK: - Reading each settings section field by field

// A section saved by another version can lack a field (added later) or hold a value this version can't
// read (written by a newer one). Each field then keeps its default; the rest of the section survives.
// Without these, one such field would silently reset the whole section.

extension KeyedDecodingContainer {
    /// The saved value for `key`, or `fallback` when it is missing or unreadable.
    func value<T: Decodable>(_ key: Key, or fallback: T) -> T { (try? decode(T.self, forKey: key)) ?? fallback }
}

/// One element of a saved list, or nil when it can't be read. Decoding `[Lossy<T>]` and keeping the
/// non-nil values means one bad element costs only itself, not the whole list.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension FX.Trail {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        style = c.value(.style, or: style); size = c.value(.size, or: size); life = c.value(.life, or: life)
    }
}

extension FX.Click {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        style = c.value(.style, or: style); size = c.value(.size, or: size)
    }
}

extension FX.Border {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        on = c.value(.on, or: on); width = c.value(.width, or: width)
        radius = c.value(.radius, or: radius); animated = c.value(.animated, or: animated)
    }
}

extension FX.Wall {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        style = c.value(.style, or: style); opacity = c.value(.opacity, or: opacity); speed = c.value(.speed, or: speed)
    }
}

extension FX.Filter {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        tint = c.value(.tint, or: tint); tintStrength = c.value(.tintStrength, or: tintStrength)
        scanlines = c.value(.scanlines, or: scanlines)
        vignette = c.value(.vignette, or: vignette); vignetteStrength = c.value(.vignetteStrength, or: vignetteStrength)
    }
}

extension FX.MenuBar {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        on = c.value(.on, or: on); strength = c.value(.strength, or: strength); animated = c.value(.animated, or: animated)
    }
}

extension FX.DockGlow {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        on = c.value(.on, or: on); strength = c.value(.strength, or: strength)
    }
}

extension FX.Apps {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        launch = c.value(.launch, or: launch); switchHUD = c.value(.switchHUD, or: switchHUD); bootSplash = c.value(.bootSplash, or: bootSplash)
    }
}

extension FX.Shell {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        bar = c.value(.bar, or: bar); boot = c.value(.boot, or: boot)
    }
}

// MARK: - Themes (one click sets a whole look)

struct Theme: Identifiable {
    let id: String
    let name: String
    let blurb: String
    let a: RGB
    let b: RGB
    /// Matching macOS accent colour (see TweakStore.accents), if any.
    let accent: Int?
    let build: (inout FX) -> Void

    func make(keeping old: FX) -> FX {
        var f = FX()
        f.colorA = a; f.colorB = b; f.theme = id
        f.apps.bootSplash = old.apps.bootSplash
        f.perf = old.perf
        // The infinity mirror is your own setting, not part of a theme: it stays on (with your gap, fade
        // and spiral) when you switch themes. If the new theme has no edge light, Chase carries it.
        f.edge.mirror = old.edge.mirror
        f.edge.mirrorGap = old.edge.mirrorGap; f.edge.mirrorFade = old.edge.mirrorFade; f.edge.mirrorTwist = old.edge.mirrorTwist
        if f.edge.mirror && f.edge.style == .off { f.edge.style = .chase }
        build(&f)
        return f
    }

    static let all: [Theme] = [
        Theme(id: "neon", name: "Neon", blurb: "Cyan and magenta glow on everything", a: RGB(0.0, 0.9, 1.0), b: RGB(1.0, 0.2, 0.8), accent: 4) { f in
            f.skin = .neon
            f.trail.style = .comet; f.click.style = .ripple; f.edge.style = .theme
            f.border.on = true; f.menuBar.on = true; f.dock.on = true
            f.wall.style = .aurora; f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "terminal", name: "Glyph Fall", blurb: "Falling runes in ice blue, scanlines, chase light", a: RGB(0.35, 0.85, 1.0), b: RGB(0.1, 0.3, 0.75), accent: 4) { f in
            f.skin = .phosphor
            f.trail.style = .sparkle; f.click.style = .burst; f.edge.style = .chase; f.edge.width = 4
            f.border.on = true; f.border.radius = 10
            f.wall.style = .glyphFall; f.filter.scanlines = true; f.apps.launch = .zoom; f.apps.switchHUD = true
        },
        Theme(id: "sunset", name: "Sunset Drive", blurb: "Retro grid horizon, pink and orange", a: RGB(1.0, 0.45, 0.2), b: RGB(0.95, 0.2, 0.75), accent: 6) { f in
            f.trail.style = .rainbow; f.click.style = .shockwave; f.edge.style = .breathe
            f.menuBar.on = true; f.dock.on = true
            f.wall.style = .synthGrid; f.apps.launch = .zoom
        },
        Theme(id: "inferno", name: "Inferno", blurb: "Embers from the pointer, hot edges", a: RGB(1.0, 0.55, 0.1), b: RGB(1.0, 0.15, 0.1), accent: 1) { f in
            f.trail.style = .ember; f.click.style = .burst; f.edge.style = .theme; f.edge.width = 7
            f.border.on = true; f.dock.on = true; f.dock.strength = 0.7
            f.filter.vignette = true; f.apps.launch = .portal
        },
        Theme(id: "space", name: "Deep Space", blurb: "Warp stars behind your windows", a: RGB(0.45, 0.6, 1.0), b: RGB(0.65, 0.3, 1.0), accent: 5) { f in
            f.trail.style = .sparkle; f.click.style = .ripple
            f.border.on = true; f.border.width = 2
            f.wall.style = .starfield; f.filter.vignette = true; f.apps.launch = .zoom; f.apps.switchHUD = true
        },
        Theme(id: "party", name: "Party", blurb: "Rainbow edges, confetti clicks, bubbles", a: RGB(1.0, 0.85, 0.1), b: RGB(0.2, 0.8, 1.0), accent: 2) { f in
            f.trail.style = .bubbles; f.click.style = .confetti; f.edge.style = .rainbow; f.edge.width = 6
            f.menuBar.on = true; f.dock.on = true; f.apps.launch = .portal
        },
        Theme(id: "retro", name: "Retro PC", blurb: "Grey taskbar, teal desktop, self-test on startup", a: RGB(0.0, 0.62, 0.62), b: RGB(0.1, 0.2, 0.75), accent: 4) { f in
            f.skin = .retro
            f.shell.bar = .retro; f.shell.boot = .bios
            f.wall.style = .flat; f.wall.opacity = 1
            f.border.on = true; f.border.width = 3; f.border.radius = 8; f.border.animated = false
            f.filter.scanlines = true; f.click.style = .ripple; f.click.size = 0.6
        },
        Theme(id: "lab", name: "Mono Lab", blurb: "Status panel, dot-grid desktop, boot log", a: RGB(0.53, 0.82, 0.76), b: RGB(0.72, 0.58, 0.95), accent: 5) { f in
            f.shell.bar = .status; f.shell.boot = .log
            f.wall.style = .dots; f.wall.opacity = 1
            f.border.on = true; f.border.width = 2; f.border.radius = 11; f.border.animated = false
            f.apps.switchHUD = true
        },
        Theme(id: "stealth", name: "Stealth", blurb: "Quiet: thin border and a soft vignette", a: RGB(0.85, 0.87, 0.92), b: RGB(0.4, 0.43, 0.5), accent: -1) { f in
            f.click.style = .ripple; f.click.size = 0.7
            f.border.on = true; f.border.width = 2; f.border.animated = false
            f.filter.vignette = true; f.filter.vignetteStrength = 0.3
        },
        Theme(id: "wasteland", name: "Wasteland Terminal", blurb: "Green phosphor CRT, flicker, scanlines, link-up boot", a: RGB(0.25, 1.0, 0.45), b: RGB(0.05, 0.45, 0.15), accent: 3) { f in
            f.skin = .phosphor; f.shell.bar = .terminal; f.shell.boot = .terminal
            f.wall.style = .phosphor; f.wall.opacity = 1
            f.filter.scanlines = true; f.filter.vignette = true; f.filter.vignetteStrength = 0.55; f.filter.tint = true; f.filter.tintStrength = 0.06
            f.border.on = true; f.border.width = 2; f.border.radius = 4; f.border.animated = false
            f.click.style = .ripple; f.click.size = 0.7; f.apps.launch = .flip
        },
        Theme(id: "amber", name: "Amber Terminal", blurb: "The same CRT in warm amber phosphor", a: RGB(1.0, 0.7, 0.15), b: RGB(0.55, 0.3, 0.02), accent: 2) { f in
            f.skin = .phosphor; f.shell.bar = .terminal; f.shell.boot = .terminal
            f.wall.style = .phosphor; f.wall.opacity = 1
            f.filter.scanlines = true; f.filter.vignette = true; f.filter.vignetteStrength = 0.55
            f.border.on = true; f.border.width = 2; f.border.radius = 4; f.border.animated = false
            f.click.style = .ripple; f.click.size = 0.7; f.apps.launch = .flip
        },
        Theme(id: "y2k", name: "Y2K Game", blurb: "Shiny metal HUD, spinning 3D wireframe, early-2000s game menus", a: RGB(0.35, 0.75, 1.0), b: RGB(0.85, 0.9, 1.0), accent: 4) { f in
            f.skin = .y2k; f.shell.bar = .y2k; f.shell.boot = .logo
            f.wall.style = .wire3D; f.wall.opacity = 1
            f.border.on = true; f.border.width = 3; f.border.radius = 12
            f.trail.style = .sparkle; f.click.style = .shockwave; f.apps.launch = .cube; f.apps.switchHUD = true
            f.edge.style = .theme; f.edge.width = 3
        },
        Theme(id: "hive", name: "Hive", blurb: "Living hive: hex grid, bio-glow, organic pulses", a: RGB(0.55, 1.0, 0.75), b: RGB(0.1, 0.35, 0.4), accent: 3) { f in
            f.skin = .hive; f.shell.bar = .hive; f.shell.boot = .hive
            f.wall.style = .hexHive; f.wall.opacity = 1
            f.filter.vignette = true; f.filter.vignetteStrength = 0.6
            f.border.on = true; f.border.width = 2; f.border.radius = 18
            f.trail.style = .bubbles; f.click.style = .ripple; f.apps.launch = .portal; f.edge.style = .breathe; f.edge.width = 4
        },
        Theme(id: "tactical", name: "Tactical", blurb: "Military command screen: radar, grid, stencil bar", a: RGB(0.95, 0.75, 0.25), b: RGB(0.35, 0.42, 0.22), accent: 2) { f in
            f.skin = .tactical; f.shell.bar = .tactical; f.shell.boot = .mission
            f.wall.style = .radar; f.wall.opacity = 1
            f.filter.scanlines = true; f.filter.vignette = true; f.filter.vignetteStrength = 0.4
            f.border.on = true; f.border.width = 2; f.border.radius = 0; f.border.animated = false
            f.click.style = .shockwave; f.click.size = 0.6; f.apps.launch = .flip
        },
        Theme(id: "candy", name: "Candy Pop", blurb: "Hot pink and sky blue, confetti everywhere", a: RGB(1.0, 0.3, 0.7), b: RGB(0.3, 0.75, 1.0), accent: 6) { f in
            f.skin = .pop; f.wall.style = .confetti; f.wall.opacity = 1
            f.click.style = .confetti; f.trail.style = .sparkle; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "citrus", name: "Citrus Splash", blurb: "Orange and lime, bubbles rising", a: RGB(1.0, 0.6, 0.1), b: RGB(0.6, 1.0, 0.2), accent: 2) { f in
            f.skin = .pop; f.wall.style = .bubbles; f.wall.opacity = 1
            f.click.style = .burst; f.trail.style = .bubbles; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "bubblegum", name: "Bubblegum", blurb: "Soft pink and lilac lava lamp", a: RGB(1.0, 0.5, 0.8), b: RGB(0.75, 0.55, 1.0), accent: 6) { f in
            f.skin = .pop; f.wall.style = .lavaLamp; f.wall.opacity = 1
            f.click.style = .ripple; f.trail.style = .bubbles; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "lime", name: "Lime Rush", blurb: "Electric lime and teal waves", a: RGB(0.65, 1.0, 0.15), b: RGB(0.1, 0.85, 0.75), accent: 3) { f in
            f.skin = .pop; f.wall.style = .rainbowWaves; f.wall.opacity = 1
            f.click.style = .shockwave; f.trail.style = .comet; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .cube; f.apps.switchHUD = true
        },
        Theme(id: "ultraviolet", name: "Ultraviolet", blurb: "Deep violet and magenta starburst", a: RGB(0.6, 0.3, 1.0), b: RGB(1.0, 0.2, 0.85), accent: 5) { f in
            f.skin = .pop; f.wall.style = .starburst; f.wall.opacity = 1
            f.click.style = .shockwave; f.trail.style = .comet; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "oceanpop", name: "Ocean Pop", blurb: "Aqua and cobalt, bubbles", a: RGB(0.1, 0.85, 1.0), b: RGB(0.2, 0.35, 1.0), accent: 4) { f in
            f.skin = .pop; f.wall.style = .bubbles; f.wall.opacity = 1
            f.click.style = .ripple; f.trail.style = .bubbles; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "sherbet", name: "Sherbet", blurb: "Peach, mango and raspberry lava lamp", a: RGB(1.0, 0.55, 0.45), b: RGB(1.0, 0.8, 0.3), accent: 1) { f in
            f.skin = .pop; f.wall.style = .lavaLamp; f.wall.opacity = 1
            f.click.style = .confetti; f.trail.style = .sparkle; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "lemon", name: "Electric Lemon", blurb: "Bright yellow and cyan starburst", a: RGB(1.0, 0.9, 0.1), b: RGB(0.2, 0.9, 1.0), accent: 2) { f in
            f.skin = .pop; f.wall.style = .starburst; f.wall.opacity = 1
            f.click.style = .burst; f.trail.style = .sparkle; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .cube; f.apps.switchHUD = true
        },
        Theme(id: "coral", name: "Coral Reef", blurb: "Coral and turquoise waves", a: RGB(1.0, 0.45, 0.4), b: RGB(0.2, 0.85, 0.8), accent: 1) { f in
            f.skin = .pop; f.wall.style = .rainbowWaves; f.wall.opacity = 1
            f.click.style = .ripple; f.trail.style = .bubbles; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "cottoncandy", name: "Cotton Candy", blurb: "Pastel pink and baby blue confetti", a: RGB(1.0, 0.65, 0.85), b: RGB(0.6, 0.85, 1.0), accent: 6) { f in
            f.skin = .pop; f.wall.style = .confetti; f.wall.opacity = 1
            f.click.style = .confetti; f.trail.style = .sparkle; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        Theme(id: "arcade", name: "Arcade Glow", blurb: "Neon green and hot pink on black", a: RGB(0.2, 1.0, 0.5), b: RGB(1.0, 0.15, 0.6), accent: 3) { f in
            f.skin = .pop; f.wall.style = .starburst; f.wall.opacity = 1
            f.click.style = .burst; f.trail.style = .rainbow; f.edge.style = .theme; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .cube; f.apps.switchHUD = true
        },
        Theme(id: "riot", name: "Rainbow Riot", blurb: "Every colour, all at once", a: RGB(1.0, 0.2, 0.3), b: RGB(0.2, 0.6, 1.0), accent: -1) { f in
            f.skin = .pop; f.wall.style = .rainbowWaves; f.wall.opacity = 1
            f.click.style = .confetti; f.trail.style = .rainbow; f.edge.style = .rainbow; f.edge.width = 4
            f.border.on = true; f.border.width = 3; f.border.radius = 16; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .portal; f.apps.switchHUD = true
        },
        // Goes with Tweakaroo's own space-office look: porcelain blue and jade, stars behind the windows.
        Theme(id: "station", name: "Orbit Office", blurb: "Porcelain blue and jade, glass widgets, stars behind your windows", a: RGB(0.165, 0.639, 0.925), b: RGB(0.373, 0.639, 0.494), accent: 4) { f in
            f.skin = .glass; f.wall.style = .starfield; f.wall.opacity = 0.9
            f.trail.style = .sparkle; f.click.style = .ripple; f.edge.style = .theme; f.edge.width = 3
            f.border.on = true; f.border.width = 2; f.border.radius = 14; f.menuBar.on = true; f.dock.on = true
            f.apps.launch = .zoom; f.apps.switchHUD = true
        },
        Theme(id: "stock", name: "Stock", blurb: "Every effect off. Plain system look.", a: RGB(0.0, 0.9, 1.0), b: RGB(1.0, 0.2, 0.8), accent: nil) { _ in },
    ]
}

// MARK: - App state

enum Tab: String, CaseIterable, Identifiable {
    case themes = "Themes", cursor = "Cursor", screen = "Screen FX", desktop = "Desktop", apps = "App animations"
    case widgets = "Widgets", takeover = "Takeover", studio = "Studio", kristal = "Kristal", editor = "Editor", graphics = "Graphics"
    case dock = "Dock", finder = "Finder", windows = "Windows & motion", screenshots = "Screenshots", system = "System"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .themes: return "paintpalette.fill"
        case .cursor: return "cursorarrow.rays"
        case .screen: return "sparkles.rectangle.stack.fill"
        case .desktop: return "photo.fill"
        case .apps: return "square.stack.3d.up.fill"
        case .widgets: return "square.grid.3x3.square"
        case .takeover: return "rectangle.inset.filled.and.person.filled"
        case .studio: return "video.fill"
        case .editor: return "film.stack"
        case .kristal: return "chart.line.uptrend.xyaxis"
        case .graphics: return "speedometer"
        case .dock: return "dock.rectangle"
        case .finder: return "folder.fill"
        case .windows: return "macwindow.on.rectangle"
        case .screenshots: return "camera.viewfinder"
        case .system: return "gearshape.2.fill"
        }
    }
    var blurb: String {
        switch self {
        case .themes: return "One click sets a whole look. Fine-tune it in the other tabs."
        case .cursor: return "Trails that follow the pointer and effects on every click."
        case .screen: return "Glowing edges, a border on the front window, tints and filters."
        case .desktop: return "Animated layers behind your windows, and generated wallpapers."
        case .apps: return "Animations when apps open and when you switch between them."
        case .widgets: return "Desktop widgets in 40 kinds and 5 forms, drawn in the current theme's style."
        case .takeover: return "Put the stock Dock, menu bar and desktop icons away so Tweakaroo's versions take their place."
        case .studio: return "Camera, chat, frames and screen recording for streaming."
        case .editor: return "Lumina: a timeline video editor with live distortions."
        case .kristal: return "Kristal Command: your social accounts, stats, planner and inbox in one window."
        case .graphics: return "Frame rate, render resolution and the game guard. Lower settings use less of your Mac."
        case .dock: return "Hidden Dock settings, including sizes System Settings won't let you pick."
        case .finder: return "Hidden Finder settings."
        case .windows: return "Animation speeds and behaviour for windows across macOS."
        case .screenshots: return "How screenshots are taken and saved."
        case .system: return "Reshell, restore everything, start at login."
        }
    }
}

final class AppState: ObservableObject {
    /// Set before first use of `shared` to keep test runs from reading or writing saved settings.
    static var ephemeral = false
    static let shared = AppState()
    private static let key = "fx.v1"

    @Published var fx: FX {
        didSet {
            guard fx != oldValue else { return }
            save()
            FXEngine.shared.apply(fx)
            if fx.colorA != oldValue.colorA || fx.colorB != oldValue.colorB || fx.skin != oldValue.skin { Studio.shared.themeChanged(); StreamKit.shared.themeChanged() }
        }
    }
    @Published var tab: Tab = .themes
    /// Set by the search: the card of the current tab to scroll to.
    @Published var jump: String?

    private init() {
        if !AppState.ephemeral, let data = UserDefaults.standard.data(forKey: AppState.key),
           let saved = try? JSONDecoder().decode(FX.self, from: data) {
            fx = saved
        } else {
            fx = FX()
        }
    }

    private func save() {
        guard !AppState.ephemeral, let data = try? JSONEncoder().encode(fx) else { return }
        UserDefaults.standard.set(data, forKey: AppState.key)
    }

    func apply(_ theme: Theme) { fx = theme.make(keeping: fx) }
}
