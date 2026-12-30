import AppKit
import QuartzCore
import SwiftUI

// Stream templates: one click places the camera and chat for a kind of stream, scene screens cover
// the desktop between segments, and a stream frame outlines the shot. Everything is drawn in the
// current theme and skin, and all of it is ordinary windows, so any screen capture picks it up.

struct FrameSettings: Codable, Equatable {
    var on = false
    var label = "LIVE"
    var showLive = true
    var vertical = false
    var width = 6.0
}

extension FrameSettings {
    /// Field by field, so a value that is missing or can't be read keeps its default on its own.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        on = c.value(.on, or: on); label = c.value(.label, or: label); showLive = c.value(.showLive, or: showLive)
        vertical = c.value(.vertical, or: vertical); width = c.value(.width, or: width)
    }
}

struct SavedLayout: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var studio: StudioSettings
    var cam: CGRect?
    var chat: CGRect?
    var frame: FrameSettings
    /// Where the screen tile goes (Screen + face); nil leaves it as it is.
    var tile: CGRect?
}

enum StreamTemplate: String, CaseIterable, Identifiable {
    case gameplay = "Gameplay corner", chatting = "Just chatting", side = "Side column", vertical = "Vertical 9:16"
    case screenFace = "Screen + face"
    var id: String { rawValue }

    var blurb: String {
        switch self {
        case .gameplay: return "Small round camera bottom-left, slim chat column on the right."
        case .chatting: return "Big camera in the middle, chat bubbles beside it."
        case .side: return "Wide camera on top of a full-height chat panel on the right."
        case .vertical: return "A 9:16 column for short clips: camera on top, chat below, framed."
        case .screenFace: return "Your other monitor (or any window) big on the left, your face in its corner, chat on the right."
        }
    }

    var icon: String {
        switch self {
        case .gameplay: return "gamecontroller.fill"
        case .chatting: return "person.wave.2.fill"
        case .side: return "sidebar.right"
        case .vertical: return "iphone"
        case .screenFace: return "rectangle.on.rectangle"
        }
    }

    /// The layout for the main screen.
    func layout(base: StudioSettings, frame old: FrameSettings) -> SavedLayout {
        let v = NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var s = base
        var f = old
        s.camOn = true
        s.chatOn = true
        s.zoom = max(s.zoom, 1)
        var cam = CGRect.zero, chat = CGRect.zero
        let pad: CGFloat = 28
        switch self {
        case .gameplay:
            s.shape = .circle; s.camSize = 220; s.layout = .column
            s.chatWidth = 300; s.chatHeight = Double(v.height * 0.55)
            cam = CGRect(x: v.minX + pad, y: v.minY + pad, width: 220, height: 220)
            chat = CGRect(x: v.maxX - 300 - pad, y: v.maxY - CGFloat(s.chatHeight) - pad, width: 300, height: CGFloat(s.chatHeight))
            f.on = true; f.vertical = false
        case .chatting:
            let side = min(v.height * 0.62, 560)
            s.shape = .rounded; s.camSize = Double(side); s.layout = .bubbles
            s.chatWidth = 360; s.chatHeight = Double(side)
            let total = side + 30 + 360
            cam = CGRect(x: v.midX - total / 2, y: v.midY - side / 2, width: side, height: side)
            chat = CGRect(x: cam.maxX + 30, y: cam.minY, width: 360, height: side)
            f.on = true; f.vertical = false
        case .side:
            let w: CGFloat = 380
            let h = w * 9 / 16
            s.shape = .wide; s.camSize = Double(h); s.layout = .column
            s.chatWidth = Double(w); s.chatHeight = Double(v.height - h - pad * 3)
            cam = CGRect(x: v.maxX - w - pad, y: v.maxY - h - pad, width: w, height: h)
            chat = CGRect(x: cam.minX, y: v.minY + pad, width: w, height: CGFloat(s.chatHeight))
            f.on = true; f.vertical = false
        case .vertical:
            let col = StreamKit.verticalColumn(on: NSScreen.screens.first)
            let inner = col.insetBy(dx: 24, dy: 24)
            let h = inner.width * 9 / 16
            s.shape = .wide; s.camSize = Double(h); s.layout = .bubbles
            s.chatWidth = Double(inner.width); s.chatHeight = Double(inner.height * 0.45)
            cam = CGRect(x: inner.minX, y: inner.maxY - h, width: inner.width, height: h)
            chat = CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: CGFloat(s.chatHeight))
            f.on = true; f.vertical = true
        case .screenFace:
            break                                   // placed below, once the tile's size is known
        }
        var tileRect: CGRect?
        if self == .screenFace {
            let tw = (v.width - 360 - pad * 3).rounded()
            let th = min((tw * 9 / 16).rounded(), v.height - pad * 2)
            tileRect = CGRect(x: v.minX + pad, y: v.maxY - th - pad, width: th * 16 / 9, height: th)
            s.shape = .circle; s.camSize = Double(min(260, th * 0.32)); s.layout = .column
            s.chatWidth = 340; s.chatHeight = Double(v.height - pad * 2)
            cam = CGRect(x: tileRect!.minX + 16, y: tileRect!.minY + 16, width: CGFloat(s.camSize), height: CGFloat(s.camSize))
            chat = CGRect(x: v.maxX - 340 - pad, y: v.minY + pad, width: 340, height: CGFloat(s.chatHeight))
            f.on = true; f.vertical = false
        }
        return SavedLayout(name: rawValue, studio: s, cam: cam, chat: chat, frame: f, tile: tileRect)
    }
}

enum SceneKind: String, CaseIterable, Identifiable {
    case starting = "Starting soon", brb = "Be right back", ending = "Thanks for watching"
    var id: String { rawValue }
    var icon: String {
        switch self { case .starting: return "play.circle.fill"; case .brb: return "cup.and.saucer.fill"; case .ending: return "heart.fill" }
    }
    var line: String {
        switch self {
        case .starting: return "Grab a drink, we're nearly live"
        case .brb: return "Stretching legs, back in a moment"
        case .ending: return "See you next stream"
        }
    }
}

final class StreamKit: ObservableObject {
    static let shared = StreamKit()
    private static let key = "streamkit.v1"

    @Published var frame = FrameSettings() { didSet { if frame != oldValue { save(); applyFrame() } } }
    @Published var saved: [SavedLayout] = [] { didSet { save() } }
    @Published var scene: SceneKind?
    @Published var sceneMinutes = 5.0 { didSet { if sceneMinutes != oldValue { save() } } }
    @Published var sceneTitle = "" { didSet { if sceneTitle != oldValue { save() } } }

    private var frameWindow: StreamFrameWindow?
    private var sceneWindow: SceneWindow?
    private var hiddenCamForScene = false

    /// What is saved. It reads field by field and layout by layout: a value or a layout that can't be
    /// read (from an older or newer version) costs only itself, not every saved layout and the frame.
    struct Stored: Codable {
        var frame: FrameSettings; var saved: [SavedLayout]; var minutes: Double; var title: String?

        init(frame: FrameSettings, saved: [SavedLayout], minutes: Double, title: String?) {
            self.frame = frame; self.saved = saved; self.minutes = minutes; self.title = title
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            frame = c.value(.frame, or: FrameSettings())
            saved = c.value(.saved, or: [Lossy<SavedLayout>]()).compactMap(\.value)
            minutes = c.value(.minutes, or: 5)
            title = c.value(.title, or: nil)
        }
    }

    private init() {
        if !AppState.ephemeral, let d = UserDefaults.standard.data(forKey: StreamKit.key), let v = try? JSONDecoder().decode(Stored.self, from: d) {
            frame = v.frame; saved = v.saved; sceneMinutes = v.minutes; sceneTitle = v.title ?? ""
        }
    }

    private func save() {
        guard !AppState.ephemeral, let d = try? JSONEncoder().encode(Stored(frame: frame, saved: saved, minutes: sceneMinutes, title: sceneTitle)) else { return }
        UserDefaults.standard.set(d, forKey: StreamKit.key)
    }

    func start() { applyFrame() }

    static func verticalColumn(on screen: NSScreen?) -> CGRect {
        let f = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let w = (f.height * 9 / 16).rounded()
        return CGRect(x: f.midX - w / 2, y: f.minY, width: w, height: f.height)
    }

    // MARK: Layouts

    func use(_ t: StreamTemplate) { apply(t.layout(base: Studio.shared.s, frame: frame)) }

    func apply(_ l: SavedLayout) {
        let studio = Studio.shared
        // An arrangement is where the camera and chat are and how they look. How you record (size,
        // format, sound, microphone, pointer, mirror) and your chat key are not part of it: an
        // arrangement saved a while ago must not bring back an old microphone or wipe a new key.
        var next = l.studio
        let now = studio.s
        next.recRes = now.recRes; next.recFPS = now.recFPS; next.codec = now.codec
        next.systemAudio = now.systemAudio; next.mic = now.mic; next.micID = now.micID; next.cursor = now.cursor
        next.recMirror = now.recMirror; next.recMirrorSize = now.recMirrorSize; next.recMirrorFade = now.recMirrorFade
        next.recMirrorTurn = now.recMirrorTurn; next.recMirrorFrame = now.recMirrorFrame
        if !now.chatKey.isEmpty { next.chatKey = now.chatKey }
        // Nor may it bring back someone you hid, or change how chat is filtered.
        next.chatPeople = now.chatPeople; next.chatWords = now.chatWords
        next.chatSlow = now.chatSlow; next.chatDelay = now.chatDelay; next.chatMembersOnly = now.chatMembersOnly
        next.chatNotice = now.chatNotice; next.chatViewers = now.chatViewers; next.chatFolded = now.chatFolded
        studio.s = next                           // creates or updates the camera and chat windows
        if let c = l.cam { studio.camWindow?.setFrame(c, display: true) }
        if let c = l.chat { studio.chatWindow?.setFrame(c, display: true); studio.chatWindow?.resize(studio.s) }
        if let t = l.tile { ScreenTile.shared.place(t) } else if ScreenTile.shared.on { ScreenTile.shared.on = false }
        frame = l.frame
        TweakStore.shared.message = "Layout: \(l.name). Switch on Arrange in Studio to fine-tune it."
    }

    func saveCurrent(_ name: String) {
        let studio = Studio.shared
        let n = name.trimmingCharacters(in: .whitespaces).isEmpty ? "My layout \(saved.count + 1)" : name
        saved.append(SavedLayout(name: n, studio: studio.s, cam: studio.camWindow?.frame, chat: studio.chatWindow?.frame, frame: frame,
                                 tile: ScreenTile.shared.on ? ScreenTile.shared.frame : nil))
    }

    func delete(_ id: UUID) { saved.removeAll { $0.id == id } }

    // MARK: Frame

    func themeChanged() {
        applyFrame(force: true)
        if let s = scene { show(s, keepClock: true) }      // redrawn in the new colours; the countdown carries on
    }

    private func applyFrame(force: Bool = false) {
        if frame.on {
            if force || frameWindow == nil || frameWindow?.settings != frame {
                frameWindow?.close()
                frameWindow = StreamFrameWindow(frame)
                frameWindow?.orderFrontRegardless()
            }
        } else {
            frameWindow?.close(); frameWindow = nil
        }
    }

    // MARK: Scenes

    func toggle(_ kind: SceneKind) { scene == kind ? hideScene() : show(kind) }

    /// When the countdown on the scene that is showing runs out.
    private var sceneUntil: Date?

    func show(_ kind: SceneKind, keepClock: Bool = false) {
        sceneWindow?.close()
        if !(keepClock && scene == kind) { sceneUntil = kind == .ending ? nil : Date().addingTimeInterval(sceneMinutes * 60) }
        scene = kind
        let w = SceneWindow(kind: kind, title: sceneTitle, until: sceneUntil)
        w.orderFrontRegardless()
        sceneWindow = w
        EscapeKey.push("scene") { [weak self] in self?.hideScene() }
        // You're away during a break, so the camera steps out too. On any other scene it is back.
        if kind == .brb, Studio.shared.s.camOn {
            hiddenCamForScene = true
            Studio.shared.camWindow?.orderOut(nil)
        } else if kind != .brb, hiddenCamForScene {
            hiddenCamForScene = false
            Studio.shared.camWindow?.orderFrontRegardless()
        }
    }

    func hideScene() {
        EscapeKey.pop("scene")
        sceneWindow?.close(); sceneWindow = nil
        scene = nil
        if hiddenCamForScene {
            hiddenCamForScene = false
            Studio.shared.camWindow?.orderFrontRegardless()
        }
    }
}

// MARK: - Stream frame

/// A glowing, turning border around the shot (the whole screen, or the 9:16 column), with a name tag.
final class StreamFrameWindow: NSPanel {
    let settings: FrameSettings

    init(_ f: FrameSettings) {
        settings = f
        let screen = NSScreen.screens.first ?? NSScreen.main!
        let region = f.vertical ? StreamKit.verticalColumn(on: screen) : screen.frame
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let root = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        root.wantsLayer = true
        let local = region.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        let fx = AppState.shared.fx
        let w = CGFloat(f.width)

        // Turning colours, masked to the border.
        let holder = CALayer()
        holder.frame = root.bounds
        let d = hypot(local.width, local.height) + 8
        let spin = CAGradientLayer()
        spin.type = .conic
        spin.frame = CGRect(x: local.midX - d / 2, y: local.midY - d / 2, width: d, height: d)
        spin.startPoint = CGPoint(x: 0.5, y: 0.5); spin.endPoint = CGPoint(x: 0.5, y: 0)
        spin.colors = [fx.colorA.cg(), fx.colorB.cg(), fx.colorA.cg(), fx.colorB.cg(), fx.colorA.cg()]
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0; turn.toValue = -2 * Double.pi; turn.duration = 8; turn.repeatCount = .infinity
        spin.addFX(turn, forKey: nil)
        holder.addSublayer(spin)
        let mask = CAShapeLayer()
        mask.frame = root.bounds
        let r = fx.skin.style(fx.colorA, fx.colorB).radius
        mask.path = CGPath(roundedRect: local.insetBy(dx: w / 2, dy: w / 2), cornerWidth: min(r, 30), cornerHeight: min(r, 30), transform: nil)
        mask.fillColor = nil
        mask.strokeColor = CGColor(gray: 1, alpha: 1)
        mask.lineWidth = w
        mask.shadowColor = CGColor(gray: 1, alpha: 1); mask.shadowRadius = w * 1.5; mask.shadowOpacity = 1; mask.shadowOffset = .zero
        holder.mask = mask
        root.layer?.addSublayer(holder)

        // The name tag, in the skin.
        let tag = NSHostingView(rootView: FrameTag(settings: f).environmentObject(AppState.shared))
        let size = tag.fittingSize
        tag.frame = CGRect(x: local.minX + w + 18, y: local.minY + w + 18, width: max(size.width, 10), height: max(size.height, 10))
        root.addSubview(tag)
        contentView = root
    }

    override var canBecomeKey: Bool { false }
}

struct FrameTag: View {
    let settings: FrameSettings
    @EnvironmentObject var state: AppState
    @State private var blink = false

    var body: some View {
        let s = state.fx.skin.style(state.fx.colorA, state.fx.colorB)
        HStack(spacing: 10) {
            if settings.showLive {
                HStack(spacing: 6) {
                    Circle().fill(Color.red).frame(width: 9, height: 9).opacity(blink ? 0.35 : 1)
                    Text("LIVE").font(s.font(12, .heavy)).foregroundStyle(s.text)
                }
                .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { blink = true } }
            }
            if !settings.label.isEmpty && settings.label.uppercased() != "LIVE" {
                Text(s.title(settings.label)).font(s.font(15, .bold)).foregroundStyle(s.text)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .skinned(s)
        .fixedSize()
    }
}

// MARK: - Scene screens

/// Starting soon / Be right back / Thanks for watching: the theme's animated desktop, a big title
/// and a countdown. Sits above your apps and below the camera and chat.
final class SceneWindow: NSPanel {
    init(kind: SceneKind, title: String, until: Date?) {
        let screen = NSScreen.screens.first ?? NSScreen.main!
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let root = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        root.wantsLayer = true
        var fx = AppState.shared.fx
        if fx.wall.style == .off || fx.wall.style == .flat { fx.wall.style = SceneWindow.backdrop(for: fx.skin) }
        fx.wall.opacity = 1
        let art = Backdrop.wallpaper(fx, size: screen.frame.size, scale: Perf.scale(for: screen))
        art.applyUpscale(Perf.filter)
        root.layer?.backgroundColor = CGColor(gray: 0, alpha: 1)
        root.layer?.addSublayer(art)
        let card = ClickThroughHost(rootView: SceneCard(kind: kind, title: title, until: until)
            .overlay(alignment: .topTrailing) { CloseX { StreamKit.shared.hideScene() }.padding(28) }
            .environmentObject(AppState.shared))
        card.frame = root.bounds
        card.autoresizingMask = [.width, .height]
        root.addSubview(card)
        contentView = root
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { $0.duration = 0.5; self.animator().alphaValue = 1 }
    }

    override var canBecomeKey: Bool { false }

    static func backdrop(for skin: Skin) -> WallStyle {
        switch skin {
        case .phosphor: return .phosphor
        case .y2k: return .wire3D
        case .hive: return .hexHive
        case .tactical: return .radar
        case .neon: return .synthGrid
        case .retro, .paper: return .dots
        case .glass: return .aurora
        case .pop: return .confetti
        }
    }
}

struct SceneCard: View {
    let kind: SceneKind
    let title: String
    let until: Date?
    @EnvironmentObject var state: AppState

    var body: some View {
        let s = state.fx.skin.style(state.fx.colorA, state.fx.colorB)
        VStack(spacing: 18) {
            Image(systemName: kind.icon).font(.system(size: 54)).foregroundStyle(s.accent)
                .shadow(color: s.accent, radius: s.glow > 0 ? 16 : 0)
            Text(s.title(title.isEmpty ? kind.rawValue : title)).font(s.font(64, .heavy)).foregroundStyle(s.text)
                .shadow(color: s.accent.opacity(0.7), radius: s.glow > 0 ? 18 : 0)
                .multilineTextAlignment(.center)
            Text(s.title(kind.line)).font(s.font(20, .medium)).foregroundStyle(s.dim)
            if let until {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = Int(max(0, until.timeIntervalSince(ctx.date)))
                    Text(left > 0 ? String(format: "%02d:%02d", left / 60, left % 60) : s.title("Any second now"))
                        .font(s.font(left > 0 ? 54 : 30, .heavy)).monospacedDigit().foregroundStyle(s.accent)
                }
            }
        }
        .padding(.horizontal, 60).padding(.vertical, 44)
        .skinned(s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
