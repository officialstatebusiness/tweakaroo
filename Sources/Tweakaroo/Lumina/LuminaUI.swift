@preconcurrency import AVFoundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Lumina's window: media bin on the left, the picture in the middle, the selected strip's look on the
// right, and the timeline across the bottom.

@MainActor
final class LuminaWindow: NSObject, NSWindowDelegate {
    static let shared = LuminaWindow()
    private var window: NSWindow?
    private(set) lazy var desk = Desk()

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Lumina"
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: LuminaView().environmentObject(desk).environmentObject(desk.deck)
                .environmentObject(desk.deck.vault).environmentObject(desk.mill))
            w.setFrameAutosaveName("LuminaWindow")
            w.center()
            w.delegate = self
            window = w
            desk.scheduleRebuild()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        desk.deck.pause()
        desk.save()
    }
}

private enum L {
    static let bg = Color(red: 0.07, green: 0.075, blue: 0.09)
    static let panel = Color(red: 0.1, green: 0.105, blue: 0.125)
    static let line = Color.white.opacity(0.08)
    static let dim = Color.white.opacity(0.55)
    static let accent = Color(red: 0.98, green: 0.62, blue: 0.2)
    static let picture = Color(red: 0.26, green: 0.45, blue: 0.85)
    static let still = Color(red: 0.45, green: 0.33, blue: 0.8)
    static let sound = Color(red: 0.22, green: 0.62, blue: 0.45)
}

struct LuminaView: View {
    @EnvironmentObject var desk: Desk
    @EnvironmentObject var deck: Deck

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BinView().frame(width: 260)
                Divider().overlay(L.line)
                VStack(spacing: 0) {
                    PreviewView()
                    TransportBar()
                }
                Divider().overlay(L.line)
                InspectorView().frame(width: 300)
            }
            .frame(minHeight: 380)
            Divider().overlay(L.line)
            TimelineToolbar()
            TimelineView2()
                .frame(minHeight: 230)
        }
        .background(L.bg)
        .preferredColorScheme(.dark)
        .frame(minWidth: 1180, minHeight: 760)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(phases: .down) { press in key(press) }
    }

    private func key(_ press: KeyPress) -> KeyPress.Result {
        let cmd = press.modifiers.contains(.command), shift = press.modifiers.contains(.shift), opt = press.modifiers.contains(.option)
        switch press.key {
        case .space: deck.toggle(); return .handled
        case .escape:
            // Escape: stop playback, then clear the selection.
            if deck.playing { deck.pause() } else { desk.selection = [] }
            return .handled
        case .leftArrow: desk.step(shift ? -desk.cut.rate : -1); return .handled
        case .rightArrow: desk.step(shift ? desk.cut.rate : 1); return .handled
        case .home: desk.seek(0); return .handled
        case .end: desk.seek(desk.cut.length); return .handled
        case .delete, .deleteForward: opt ? desk.liftSelection() : desk.rippleDeleteSelection(); return .handled
        default: break
        }
        switch press.characters.lowercased() {
        case "z" where cmd: shift ? desk.redo() : desk.undo(); return .handled
        case "s" where !cmd: desk.splitAtPlayhead(); return .handled
        case "s" where cmd: desk.save(); desk.message = "Saved."; return .handled
        case "i" where cmd: desk.importPanel(); return .handled
        case "=", "+": desk.zoom = min(40, desk.zoom * 1.4); return .handled
        case "-": desk.zoom = max(0.2, desk.zoom / 1.4); return .handled
        default: return .ignored
        }
    }
}

// MARK: - Bin

struct BinView: View {
    @EnvironmentObject var desk: Desk
    @EnvironmentObject var mill: ProxyMill
    @State private var redraw = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("MEDIA").font(.system(size: 11, weight: .heavy)).kerning(1.2).foregroundStyle(L.dim)
                Spacer()
                Button { desk.importPanel() } label: { Label("Import", systemImage: "plus") }.controlSize(.small)
            }
            .padding(.top, 30)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if desk.cut.reels.isEmpty {
                        Text("Drop videos, pictures or sounds here, or press Import.").font(.system(size: 12)).foregroundStyle(L.dim).padding(.top, 20)
                    }
                    ForEach(desk.cut.reels) { reel in
                        HStack(spacing: 8) {
                            let _ = redraw
                            ZStack {
                                RoundedRectangle(cornerRadius: 5).fill(Color.black)
                                if let img = ReelPosters.poster(reel, ready: { redraw += 1 }) {
                                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                                }
                            }
                            .frame(width: 64, height: 38).clipShape(RoundedRectangle(cornerRadius: 5))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(reel.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Text(detail(reel)).font(.system(size: 10)).foregroundStyle(L.dim).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(L.panel))
                        .draggable(reel.id.uuidString)
                        .help("Drag onto the timeline")
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity, alignment: .top)
        .dropDestination(for: URL.self) { urls, _ in desk.importFiles(urls); return true }
    }

    private func detail(_ r: Reel) -> String {
        var parts: [String] = []
        switch r.sort {
        case .moving: parts.append("\(Int(r.width))×\(Int(r.height)) · \(Timecode.text(Int(r.seconds * Double(desk.cut.rate)), rate: desk.cut.rate))")
        case .still: parts.append("Picture \(Int(r.width))×\(Int(r.height))")
        case .sound: parts.append("Sound · \(Timecode.text(Int(r.seconds * Double(desk.cut.rate)), rate: desk.cut.rate))")
        }
        switch mill.state(r.id) {
        case .waiting: parts.append("proxy queued")
        case .making(let p): parts.append("proxy \(Int(p * 100))%")
        case .ready: parts.append("proxy ready")
        case .failed: parts.append("proxy failed")
        case .skipped: break
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Preview

struct PlayerSurface: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        let l = AVPlayerLayer(player: player)
        l.videoGravity = .resizeAspect
        l.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        v.layer?.addSublayer(l)
        return v
    }
    func updateNSView(_ v: NSView, context: Context) { v.layer?.sublayers?.first?.frame = v.bounds }
}

struct PreviewView: View {
    @EnvironmentObject var desk: Desk
    @EnvironmentObject var deck: Deck
    @EnvironmentObject var vault: Vault

    var body: some View {
        ZStack {
            Color.black
            PlayerSurface(player: deck.player).opacity(deck.playing ? 1 : 0)
            if !deck.playing, let still = vault.still {
                Image(decorative: still, scale: 1).resizable().aspectRatio(contentMode: .fit)
            }
            if desk.cut.length == 0 {
                VStack(spacing: 8) {
                    Image(systemName: "film.stack").font(.system(size: 44)).foregroundStyle(L.dim)
                    Text("Import media, then drag it onto the timeline").foregroundStyle(L.dim)
                }
            }
        }
        .aspectRatio(CGFloat(desk.cut.width) / CGFloat(desk.cut.height), contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 28)
        .overlay(alignment: .topTrailing) {
            if !vault.exact && !deck.playing {
                Text("NEAREST").font(.system(size: 9, weight: .heavy)).padding(4).background(Color.black.opacity(0.6)).padding(36)
            }
        }
    }
}

struct TransportBar: View {
    @EnvironmentObject var desk: Desk
    @EnvironmentObject var deck: Deck

    var body: some View {
        HStack(spacing: 14) {
            Text(Timecode.text(desk.playhead, rate: desk.cut.rate)).font(.system(size: 15, weight: .bold, design: .monospaced))
            Spacer()
            Button { desk.seek(0) } label: { Image(systemName: "backward.end.fill") }
            Button { desk.step(-1) } label: { Image(systemName: "backward.frame.fill") }
            Button { deck.toggle() } label: { Image(systemName: deck.playing ? "pause.fill" : "play.fill").font(.system(size: 20)) }
                .keyboardShortcut(.space, modifiers: [])
            Button { desk.step(1) } label: { Image(systemName: "forward.frame.fill") }
            Button { desk.seek(desk.cut.length) } label: { Image(systemName: "forward.end.fill") }
            Spacer()
            Text(Timecode.text(desk.cut.length, rate: desk.cut.rate)).font(.system(size: 12, design: .monospaced)).foregroundStyle(L.dim)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}

// MARK: - Inspector

struct InspectorView: View {
    @EnvironmentObject var desk: Desk
    @State private var exportKind = ExportKind.hevc1080

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                project
                Divider().overlay(L.line)
                if let id = desk.selection.first, desk.selection.count == 1, let strip = desk.cut.strip(id) {
                    StripInspector(strip: strip)
                } else {
                    Text(desk.selection.isEmpty ? "Click a strip on the timeline to change its look and add distortions."
                         : "\(desk.selection.count) strips selected.")
                        .font(.system(size: 12)).foregroundStyle(L.dim)
                }
                Divider().overlay(L.line)
                VStack(alignment: .leading, spacing: 8) {
                    Text("EXPORT").font(.system(size: 11, weight: .heavy)).kerning(1.2).foregroundStyle(L.dim)
                    Picker("", selection: $exportKind) { ForEach(ExportKind.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden()
                    if let p = desk.exporting {
                        ProgressView(value: p) { Text("Exporting… \(Int(p * 100))%").font(.system(size: 11)) }
                    } else {
                        Button("Export movie…") { desk.export(exportKind) }.buttonStyle(.borderedProminent).tint(L.accent)
                    }
                    Text("Exports from the original files with the Mac's hardware encoder.").font(.system(size: 10)).foregroundStyle(L.dim)
                }
            }
            .padding(14)
            .padding(.top, 20)
        }
    }

    private var project: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PROJECT").font(.system(size: 11, weight: .heavy)).kerning(1.2).foregroundStyle(L.dim)
            TextField("Name", text: Binding(get: { desk.cut.name }, set: { desk.rename($0) })).textFieldStyle(.roundedBorder)
            Text("\(desk.cut.width)×\(desk.cut.height) · \(desk.cut.rate) fps").font(.system(size: 11)).foregroundStyle(L.dim)
            HStack {
                Menu("New") {
                    Button("1080p · 30 fps") { desk.newProject(rate: 30, width: 1920, height: 1080) }
                    Button("1080p · 60 fps") { desk.newProject(rate: 60, width: 1920, height: 1080) }
                    Button("4K · 30 fps") { desk.newProject(rate: 30, width: 3840, height: 2160) }
                    Button("4K · 24 fps") { desk.newProject(rate: 24, width: 3840, height: 2160) }
                    Button("Vertical 1080×1920 · 30 fps") { desk.newProject(rate: 30, width: 1080, height: 1920) }
                }
                .fixedSize()
                Button("Open…") { desk.openPanel() }
                Button("Save") { desk.save(); desk.message = "Saved." }
            }
            .controlSize(.small)
            Picker("Preview", selection: $desk.quality) { ForEach(PreviewQuality.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
            Toggle("Play from proxies", isOn: $desk.useProxies).font(.system(size: 12))
        }
    }
}

struct StripInspector: View {
    let strip: Strip
    @EnvironmentObject var desk: Desk

    private func setLook(_ label: String, _ change: @escaping (inout StripLook) -> Void) {
        let id = strip.id
        desk.perform(label, key: "look-\(id)-\(label)") { c in
            guard let (l, i) = c.locate(id) else { return }
            change(&c.lanes[l].strips[i].look)
        }
    }

    private func slider(_ title: String, _ v: Double, _ range: ClosedRange<Double>, _ set: @escaping (inout StripLook, Double) -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 11)).frame(width: 70, alignment: .leading)
            Slider(value: Binding(get: { v }, set: { n in setLook(title) { set(&$0, n) } }), in: range)
            Text(String(format: "%.2f", v)).font(.system(size: 10, design: .monospaced)).foregroundStyle(L.dim).frame(width: 38)
        }
    }

    var body: some View {
        let reel = desk.cut.reel(strip.reel)
        VStack(alignment: .leading, spacing: 10) {
            Text(reel?.name ?? "Strip").font(.system(size: 14, weight: .bold))
            Text("\(Timecode.text(strip.at, rate: desk.cut.rate)) → \(Timecode.text(strip.end, rate: desk.cut.rate)) · source from \(Timecode.text(strip.from, rate: desk.cut.rate))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(L.dim)
            Text("LOOK").font(.system(size: 11, weight: .heavy)).kerning(1.2).foregroundStyle(L.dim)
            slider("Opacity", strip.look.opacity, 0...1) { $0.opacity = $1 }
            slider("Zoom", strip.look.zoom, 0.1...4) { $0.zoom = $1 }
            slider("Left/right", strip.look.shiftX, -Double(desk.cut.width)...Double(desk.cut.width)) { $0.shiftX = $1 }
            slider("Up/down", strip.look.shiftY, -Double(desk.cut.height)...Double(desk.cut.height)) { $0.shiftY = $1 }
            HStack {
                Text("DISTORTIONS").font(.system(size: 11, weight: .heavy)).kerning(1.2).foregroundStyle(L.dim)
                Spacer()
                Menu {
                    ForEach(WarpKind.allCases) { k in Button(k.label) { setLook("Add distortion") { $0.warps.append(Warp(kind: k)) } } }
                } label: { Label("Add", systemImage: "plus") }
                .fixedSize()
            }
            if strip.look.warps.isEmpty {
                Text("Add a distortion. They stack in order, top first, and update live as you drag.").font(.system(size: 11)).foregroundStyle(L.dim)
            }
            ForEach(Array(strip.look.warps.enumerated()), id: \.element.id) { index, w in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(w.kind.label).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Button { setLook("Remove distortion") { $0.warps.remove(at: index) } } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(L.dim)
                    }
                    slider("Amount", w.amount, 0...1) { $0.warps[index].amount = $1 }
                    Toggle("Ramp over the strip", isOn: Binding(get: { w.rampTo != nil },
                                                                set: { on in setLook("Ramp") { $0.warps[index].rampTo = on ? 0 : nil } }))
                        .font(.system(size: 11))
                    if let end = w.rampTo { slider("Ends at", end, 0...1) { $0.warps[index].rampTo = $1 } }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 7).fill(L.panel))
            }
        }
    }
}

// MARK: - Timeline

struct TimelineToolbar: View {
    @EnvironmentObject var desk: Desk
    var body: some View {
        HStack(spacing: 10) {
            Button { desk.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!desk.canUndo).help("Undo (⌘Z)")
            Button { desk.redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!desk.canRedo).help("Redo (⇧⌘Z)")
            Divider().frame(height: 16)
            Button { desk.splitAtPlayhead() } label: { Label("Split", systemImage: "scissors") }.help("Split at the playhead (S)")
            Button { desk.rippleDeleteSelection() } label: { Label("Ripple delete", systemImage: "delete.left") }.help("Delete and close the gap (⌫)")
            Button { desk.liftSelection() } label: { Label("Lift", systemImage: "rectangle.dashed") }.help("Delete and leave the gap (⌥⌫)")
            Toggle("Ripple every lane", isOn: $desk.rippleEveryLane).toggleStyle(.checkbox)
            Toggle("Snap", isOn: $desk.snapping).toggleStyle(.checkbox)
            Divider().frame(height: 16)
            Button { desk.addLane(sound: false) } label: { Label("Picture lane", systemImage: "plus.rectangle") }
            Button { desk.addLane(sound: true) } label: { Label("Sound lane", systemImage: "plus.bubble") }
            Spacer()
            Text(desk.message).font(.system(size: 11)).foregroundStyle(L.accent).lineLimit(1)
            Image(systemName: "minus.magnifyingglass").foregroundStyle(L.dim)
            Slider(value: $desk.zoom, in: 0.2...40).frame(width: 140)
            Image(systemName: "plus.magnifyingglass").foregroundStyle(L.dim)
        }
        .controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(L.panel)
    }
}

private let headerWidth: CGFloat = 120
private func laneHeight(_ lane: Lane) -> CGFloat { lane.sound ? 44 : 62 }

struct TimelineView2: View {
    @EnvironmentObject var desk: Desk

    var body: some View {
        let width = max(CGFloat(desk.cut.length + desk.cut.rate * 30) * desk.zoom, 1200)
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                Color.clear.frame(height: 26)
                ForEach(desk.cut.lanes.indices, id: \.self) { l in LaneHeader(index: l).frame(height: laneHeight(desk.cut.lanes[l])) }
                Spacer(minLength: 0)
            }
            .frame(width: headerWidth)
            .background(L.panel)
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        Ruler(width: width)
                        ForEach(desk.cut.lanes.indices, id: \.self) { l in LaneRow(index: l, width: width) }
                    }
                    Rectangle().fill(Color.red).frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                        .offset(x: CGFloat(desk.playhead) * desk.zoom)
                        .allowsHitTesting(false)
                }
                .frame(width: width, alignment: .topLeading)
            }
        }
    }
}

struct LaneHeader: View {
    let index: Int
    @EnvironmentObject var desk: Desk
    var body: some View {
        let lane = desk.cut.lanes[index]
        HStack(spacing: 6) {
            Text(lane.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Spacer()
            Button { desk.perform(lane.hidden ? "Show lane" : "Hide lane") { $0.lanes[index].hidden.toggle() } } label: {
                Image(systemName: lane.hidden ? "eye.slash" : "eye")
            }.opacity(lane.sound ? 0 : 1).disabled(lane.sound)
            Button { desk.perform(lane.muted ? "Unmute lane" : "Mute lane") { $0.lanes[index].muted.toggle() } } label: {
                Image(systemName: lane.muted ? "speaker.slash" : "speaker.wave.2")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11))
        .foregroundStyle(lane.hidden || lane.muted ? L.dim : .white)
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottom) { Rectangle().fill(L.line).frame(height: 1) }
    }
}

struct Ruler: View {
    let width: CGFloat
    @EnvironmentObject var desk: Desk
    var body: some View {
        Canvas { ctx, size in
            let rate = desk.cut.rate
            let pxPerSec = CGFloat(rate) * desk.zoom
            // A labelled tick at a step that keeps labels roughly 90 points apart.
            let steps: [Double] = [1.0 / Double(rate), 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
            let step = steps.first { CGFloat($0) * pxPerSec >= 90 } ?? 600
            var t = 0.0
            while CGFloat(t) * pxPerSec < size.width {
                let x = CGFloat(t) * pxPerSec
                ctx.fill(Path(CGRect(x: x, y: 14, width: 1, height: 12)), with: .color(L.dim))
                ctx.draw(Text(Timecode.text(Int(t * Double(rate)), rate: rate)).font(.system(size: 9, design: .monospaced)).foregroundColor(L.dim),
                         at: CGPoint(x: x + 3, y: 7), anchor: .leading)
                t += step
            }
        }
        .frame(width: width, height: 26)
        .background(L.panel)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in desk.seek(Int(g.location.x / desk.zoom)) })
    }
}

struct LaneRow: View {
    let index: Int
    let width: CGFloat
    @EnvironmentObject var desk: Desk

    var body: some View {
        let lane = desk.cut.lanes[index]
        ZStack(alignment: .topLeading) {
            Rectangle().fill(index % 2 == 0 ? Color.white.opacity(0.02) : Color.clear)
                .contentShape(Rectangle())
                .onTapGesture { location in desk.selection = []; desk.seek(Int(location.x / desk.zoom)) }
            ForEach(lane.strips) { s in StripView(strip: s, laneIndex: index, sound: lane.sound) }
        }
        .frame(width: width, height: laneHeight(lane), alignment: .topLeading)
        .overlay(alignment: .bottom) { Rectangle().fill(L.line).frame(height: 1) }
        .opacity(lane.hidden ? 0.45 : 1)
        .dropDestination(for: String.self) { ids, loc in
            for raw in ids { if let id = UUID(uuidString: raw) { desk.place(id, lane: index, at: desk.snap(Int(loc.x / desk.zoom), except: nil)) } }
            return true
        }
    }
}

/// One strip. Drag its middle to move it (up or down to change lane), hold ⌥ while dragging to slip
/// the source under it, or drag either edge to trim.
struct StripView: View {
    let strip: Strip
    let laneIndex: Int
    let sound: Bool
    @EnvironmentObject var desk: Desk
    @State private var drag: CGSize = .zero
    @State private var mode: Mode?
    @State private var poster = 0

    enum Mode { case move, slip, head, tail }

    private var color: Color {
        switch desk.cut.reel(strip.reel)?.sort {
        case .still: return L.still
        case .sound: return L.sound
        default: return sound ? L.sound : L.picture
        }
    }

    var body: some View {
        let z = desk.zoom
        let selected = desk.selection.contains(strip.id)
        let h = sound ? 40.0 : 58.0
        // Live drag preview, before the change is committed.
        var x = CGFloat(strip.at) * z, w = CGFloat(strip.span) * z
        switch mode {
        case .move: x += drag.width
        case .head: x += drag.width; w -= drag.width
        case .tail: w += drag.width
        default: break
        }
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 5).fill(color.opacity(selected ? 0.95 : 0.7))
            HStack(spacing: 6) {
                if let reel = desk.cut.reel(strip.reel), reel.sort != .sound, w > 70 {
                    let _ = poster
                    if let img = ReelPosters.poster(reel, ready: { poster += 1 }) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: 52, height: h - 10).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(desk.cut.reel(strip.reel)?.name ?? "").font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    if !strip.look.warps.isEmpty {
                        Text(strip.look.warps.map(\.kind.label).joined(separator: " · ")).font(.system(size: 9)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 6)
            RoundedRectangle(cornerRadius: 5).stroke(selected ? Color.white : Color.black.opacity(0.4), lineWidth: selected ? 2 : 1)
            HStack {
                edge(.head)
                Spacer(minLength: 0)
                edge(.tail)
            }
        }
        .frame(width: max(4, w), height: h)
        .offset(x: x, y: 2 + (mode == .move ? drag.height : 0))
        .zIndex(mode == nil ? 0 : 10)
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { g in
                    if mode == nil { mode = NSEvent.modifierFlags.contains(.option) ? .slip : .move; select() }
                    drag = g.translation
                }
                .onEnded { g in commit(g.translation) }
        )
        .simultaneousGesture(TapGesture().onEnded { select() })
        .help("Drag to move · ⌥-drag to slip · drag an edge to trim")
    }

    private func edge(_ m: Mode) -> some View {
        Rectangle().fill(Color.white.opacity(mode == m ? 0.5 : 0.001)).frame(width: 7)
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { g in mode = m; drag = g.translation; select() }
                    .onEnded { g in commit(g.translation) }
            )
    }

    private func select() {
        if NSEvent.modifierFlags.contains(.shift) { desk.selection.insert(strip.id) }
        else if !desk.selection.contains(strip.id) { desk.selection = [strip.id] }
    }

    private func commit(_ t: CGSize) {
        let frames = Int((t.width / desk.zoom).rounded())
        let id = strip.id
        switch mode {
        case .move:
            // Vertical drag picks the lane under the pointer, among lanes of the same kind.
            var target = laneIndex
            var y = t.height
            var l = laneIndex
            while y > 31 && l + 1 < desk.cut.lanes.count { y -= laneHeight(desk.cut.lanes[l]); l += 1 }
            while y < -31 && l > 0 { l -= 1; y += laneHeight(desk.cut.lanes[l]) }
            if desk.cut.lanes[l].sound == sound { target = l }
            var at = desk.snap(strip.at + frames, except: id)
            let endSnap = desk.snap(strip.at + frames + strip.span, except: id)
            if at == strip.at + frames && endSnap != strip.at + frames + strip.span { at = endSnap - strip.span }
            desk.perform("Move") { $0.move(id, toLane: target, at: at) }
        case .slip:
            desk.perform("Slip") { $0.slip(id, from: strip.from - frames) }
        case .head:
            let to = desk.snap(strip.at + frames, except: id)
            desk.perform("Trim") { $0.trimHead(id, to: to) }
        case .tail:
            let to = desk.snap(strip.end + frames, except: id)
            desk.perform("Trim") { $0.trimTail(id, to: to) }
        case nil: break
        }
        mode = nil
        drag = .zero
    }
}
