import AppKit
@preconcurrency import AVFoundation
import CoreServices
import NaturalLanguage
import SwiftUI
import Combine
import UniformTypeIdentifiers
import WebKit

// The second set of 20 widget kinds: media, words, a desk buddy, Stash (a folder that doesn't look like
// one), and small tools. Everything runs on this Mac: the dictionary and similar-words lists come from
// macOS itself, and nothing is sent anywhere except the web pages you put in a web widget.

extension WidgetKind {
    /// Kinds that need something chosen (a link, a file, a date…) before they show anything.
    var hasSettings: Bool {
        switch self {
        case .onlineVideo, .webPage, .picture, .videoLoop, .gif, .stash, .countdown, .marquee, .dictionary, .character, .chibi: return true
        default: return false
        }
    }
}

extension WidgetItem {
    var isUnset: Bool {
        switch kind {
        case .onlineVideo, .webPage, .picture, .videoLoop, .gif: return path.isEmpty
        case .stash: return path.isEmpty && text.isEmpty
        case .countdown: return date == 0
        case .marquee: return text.isEmpty
        default: return false
        }
    }
}

private func head(_ s: SkinStyle, _ t: String) -> some View {
    Text(s.title(t)).font(s.font(11, .bold)).kerning(1.2).foregroundStyle(s.dim)
}

private func hint(_ s: SkinStyle, _ t: String) -> some View {
    Text(t).font(s.font(12, .regular)).foregroundStyle(s.dim).multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
}

// MARK: - Settings popover

struct WidgetSettings: View {
    let id: UUID
    @EnvironmentObject var store: WidgetStore

    var body: some View {
        if let item = store.items.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.kind.title).font(.headline)
                fields(item)
                HStack {
                    Spacer()
                    Picker("Form", selection: Binding(get: { item.form }, set: { f in store.update(id) { $0.form = f } })) {
                        ForEach(WidgetForm.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).frame(width: 300)
                }
            }
            .padding(16)
            .frame(width: 380)
        }
    }

    private func bind(_ key: WritableKeyPath<WidgetItem, String>) -> Binding<String> {
        Binding(get: { store.items.first { $0.id == id }?[keyPath: key] ?? "" }, set: { v in store.update(id) { $0[keyPath: key] = v } })
    }

    private func choose(_ types: [UTType], folders: Bool = false) {
        let p = NSOpenPanel()
        p.canChooseDirectories = folders
        p.canChooseFiles = !folders || types.isEmpty == false
        if !types.isEmpty { p.allowedContentTypes = types }
        p.canCreateDirectories = folders
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url { store.update(id) { $0.path = u.path } }
    }

    @ViewBuilder private func fields(_ item: WidgetItem) -> some View {
        switch item.kind {
        case .onlineVideo:
            TextField("Paste a video link", text: bind(\.path)).textFieldStyle(.roundedBorder)
            Text("Paste the address of a video page. It plays right in the widget.").font(.caption).foregroundStyle(.secondary)
        case .webPage:
            TextField("Web address", text: bind(\.path)).textFieldStyle(.roundedBorder)
        case .picture:
            Button("Choose a picture…") { choose([.image]) }
            Button("Or a folder for a slideshow…") { choose([], folders: true) }
            Text(item.path.isEmpty ? "Nothing chosen" : item.path).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        case .videoLoop:
            Button("Choose a video…") { choose([.movie]) }
            Text("Plays muted, on repeat. Stops while a game is in front.").font(.caption).foregroundStyle(.secondary)
        case .gif:
            Button("Choose a GIF…") { choose([.gif]) }
        case .dictionary:
            TextField("Word to look up", text: bind(\.text)).textFieldStyle(.roundedBorder)
        case .character:
            Picker("Colour", selection: bind(\.style)) {
                Text("Theme").tag(""); Text("Mint").tag("mint"); Text("Peach").tag("peach"); Text("Grape").tag("grape"); Text("Sky").tag("sky")
            }
            TextField("Name", text: bind(\.text)).textFieldStyle(.roundedBorder)
        case .stash:
            Picker("Looks like", selection: bind(\.style)) {
                ForEach(StashLook.allCases) { Text($0.rawValue).tag($0.id) }
            }
            Button("Use a folder…") { choose([], folders: true) }
            Button("Make a new stash folder") {
                let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Tweakaroo Stashes/Stash \(Int(Date().timeIntervalSince1970) % 100000)")
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                store.update(id) { $0.path = dir.path; $0.text = "" }
            }
            TextField("Name (optional)", text: Binding(
                get: { store.items.first { $0.id == id }?.list.first ?? "" },
                set: { v in store.update(id) { $0.list = [v] } })).textFieldStyle(.roundedBorder)
            Text(item.path.isEmpty ? (item.text.isEmpty ? "No folder yet" : "Shows the Desktop's \(item.text)") : item.path)
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Text("Drop files on it to move them in. Click it to see what's inside; double-click a file to open it, or drag it out.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case .countdown:
            TextField("What are you counting down to?", text: bind(\.text)).textFieldStyle(.roundedBorder)
            DatePicker("When", selection: Binding(
                get: { item.date == 0 ? Date().addingTimeInterval(86400 * 7) : Date(timeIntervalSince1970: item.date) },
                set: { d in store.update(id) { $0.date = d.timeIntervalSince1970 } }))
        case .marquee:
            TextField("Banner text", text: bind(\.text)).textFieldStyle(.roundedBorder)
        case .chibi:
            Picker("Character", selection: bind(\.style)) { ForEach(ChibiKind.allCases) { Text("\($0.name) · \($0.blurb)").tag($0.rawValue) } }
            Picker("Dance", selection: bind(\.text)) { ForEach(ChibiDance.allCases) { Text($0.name).tag($0.rawValue) } }
            Button("Remove this character") { store.remove(id) }
        default:
            EmptyView()
        }
    }
}


// MARK: - Web: online video and web page

/// Turns a video page address into one that plays inside a widget, for the common video sites.
/// Anything else is shown as the page itself.
enum VideoLink {
    static func embed(_ raw: String) -> URL? {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if !t.contains("://") { t = "https://" + t }
        guard let u = URL(string: t), let host = u.host?.lowercased() else { return nil }
        let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems
        var id: String?
        if host.hasSuffix("youtu.be") { id = u.pathComponents.dropFirst().first }
        else if host.contains("youtube.") {
            if let v = q?.first(where: { $0.name == "v" })?.value { id = v }
            else if ["shorts", "embed", "live"].contains(u.pathComponents.dropFirst().first ?? "") { id = u.pathComponents.dropFirst(2).first }
        }
        if let id, !id.isEmpty { return URL(string: "https://www.youtube-nocookie.com/embed/\(id)?playsinline=1&rel=0") }
        if host.contains("vimeo.com"), let n = u.pathComponents.last, Int(n) != nil { return URL(string: "https://player.vimeo.com/video/\(n)") }
        return u
    }
}

struct WebView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.mediaTypesRequiringUserActionForPlayback = []
        c.websiteDataStore = .nonPersistent()
        let w = WKWebView(frame: .zero, configuration: c)
        w.setValue(false, forKey: "drawsBackground")
        w.load(URLRequest(url: url))
        return w
    }
    func updateNSView(_ w: WKWebView, context: Context) {
        if w.url?.absoluteString != url.absoluteString && !w.isLoading { w.load(URLRequest(url: url)) }
    }
}

struct WebW: View {
    let item: WidgetItem; let s: SkinStyle
    var body: some View {
        let raw = item.path.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = item.kind == .onlineVideo ? VideoLink.embed(raw)
            : (raw.isEmpty ? nil : URL(string: raw.contains("://") ? raw : "https://" + raw))
        if let url {
            WebView(url: url).clipShape(RoundedRectangle(cornerRadius: max(0, s.radius - 8))).padding(-6)
        } else {
            hint(s, item.kind == .onlineVideo ? "Right-click › Settings to paste a video link" : "Right-click › Settings to add a web address")
        }
    }
}

// MARK: - Words

enum Words {
    /// The definition from the Mac's own Dictionary (first entry, shortened).
    static func define(_ word: String) -> String? {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return nil }
        let range = CFRange(location: 0, length: (w as NSString).length)
        return DCSCopyTextDefinition(nil, w as CFString, range)?.takeRetainedValue() as String?
    }

    /// Words used in similar ways, from the Mac's built-in language model (works offline).
    static func similar(_ word: String) -> [String] {
        guard let e = NLEmbedding.wordEmbedding(for: .english) else { return [] }
        return e.neighbors(for: word.lowercased().trimmingCharacters(in: .whitespaces), maximumCount: 14).map(\.0)
    }

    private static let list: [String] = {
        guard let all = try? String(contentsOfFile: "/usr/share/dict/words", encoding: .utf8) else { return [] }
        return all.split(separator: "\n").map(String.init).filter { $0.count >= 6 && $0.count <= 11 && $0.first?.isLowercase == true }
    }()

    /// The same word all day, a new one tomorrow; only words the Dictionary can explain.
    static func ofTheDay(_ date: Date) -> (String, String)? {
        guard !list.isEmpty else { return nil }
        let day = Int(date.timeIntervalSince1970 / 86400)
        var seed = UInt64(day) &* 0x9E3779B97F4A7C15
        for _ in 0..<60 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let w = list[Int((seed >> 33) % UInt64(list.count))]
            if let d = define(w) { return (w, d) }
        }
        return nil
    }
}

struct DictionaryW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var store: WidgetStore
    @State private var word = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head(s, "Dictionary")
            TextField("Look up a word", text: $word).textFieldStyle(.plain).font(s.font(14, .bold)).foregroundStyle(s.text)
                .onSubmit { store.update(item.id) { $0.text = word } }
                .onAppear { word = item.text }
            Divider().overlay(s.edge.opacity(0.4))
            ScrollView {
                Text(Words.define(item.text) ?? (item.text.isEmpty ? "Type a word and press Return." : "No entry for \u{201C}\(item.text)\u{201D}."))
                    .font(s.font(12, .regular)).foregroundStyle(s.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
        }
    }
}

struct SimilarW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var store: WidgetStore
    @State private var word = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head(s, "Similar words")
            TextField("A word", text: $word).textFieldStyle(.plain).font(s.font(14, .bold)).foregroundStyle(s.text)
                .onSubmit { store.update(item.id) { $0.text = word } }
                .onAppear { word = item.text }
            let found = Words.similar(item.text)
            ScrollView {
                FlowWords(words: found, s: s) { w in
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(w, forType: .string)
                }
                if found.isEmpty { Text(item.text.isEmpty ? "Type a word and press Return. Click a result to copy it." : "Nothing close found.")
                    .font(s.font(12, .regular)).foregroundStyle(s.dim) }
            }
        }
    }
}

struct FlowWords: View {
    let words: [String]; let s: SkinStyle; let tap: (String) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(words, id: \.self) { w in
                Button { tap(w) } label: {
                    Text(w).font(s.font(12)).foregroundStyle(s.text).lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(s.accent.opacity(0.18)))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct WordOfDayW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        let day = Calendar.current.startOfDay(for: data.now)
        let entry = WordCache.get(day)
        VStack(alignment: .leading, spacing: 6) {
            head(s, "Word of the day")
            Text(entry?.0 ?? "…").font(s.font(item.form == .small ? 20 : 28, .heavy)).foregroundStyle(s.accent).lineLimit(1).minimumScaleFactor(0.5)
            ScrollView {
                Text(entry.map { String($0.1.prefix(600)) } ?? "").font(s.font(12, .regular)).foregroundStyle(s.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

enum WordCache {
    private static var day: Date?
    private static var value: (String, String)?
    static func get(_ d: Date) -> (String, String)? {
        if day != d { day = d; value = Words.ofTheDay(d) }
        return value
    }
}

// MARK: - Pictures, video, GIF

struct PictureW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        let files = PictureW.images(item.path)
        if files.isEmpty {
            hint(s, "Right-click › Settings to choose a picture or a folder")
        } else {
            let i = files.count == 1 ? 0 : Int(data.now.timeIntervalSince1970 / 8) % files.count
            if let img = ImageCache.image(files[i]) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: max(0, s.radius - 8))).padding(-6)
                    .animation(.easeInOut(duration: 0.6), value: i)
            }
        }
    }

    static func images(_ path: String) -> [URL] {
        guard !path.isEmpty else { return [] }
        let u = URL(fileURLWithPath: path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return [] }
        if !isDir.boolValue { return [u] }
        let all = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.contentTypeKey], options: [.skipsHiddenFiles])) ?? []
        return all.filter { (try? $0.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .image)) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// Keeps a few downsized pictures in memory instead of re-reading full-size files every tick.
enum ImageCache {
    private static var store: [URL: NSImage] = [:]
    static func image(_ u: URL) -> NSImage? {
        if let i = store[u] { return i }
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                    kCGImageSourceThumbnailMaxPixelSize: 800,
                                                                    kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        if store.count > 12 { store.removeAll() }
        store[u] = img
        return img
    }
}

final class LoopView: NSView {
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private let layerV = AVPlayerLayer()
    var path = "" { didSet { if path != oldValue { load() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerV.videoGravity = .resizeAspectFill
        layer?.addSublayer(layerV)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); layerV.frame = bounds }

    private func load() {
        player?.pause(); looper = nil; player = nil
        guard FileManager.default.fileExists(atPath: path) else { return }
        let item = AVPlayerItem(url: URL(fileURLWithPath: path))
        let p = AVQueuePlayer()
        p.isMuted = true
        looper = AVPlayerLooper(player: p, templateItem: item)
        layerV.player = p
        player = p
        p.play()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { player?.pause() } else { player?.play() }
    }
}

struct VideoLoopW: View {
    let item: WidgetItem; let s: SkinStyle
    var body: some View {
        if item.path.isEmpty { hint(s, "Right-click › Settings to choose a video") }
        else {
            Rep(path: item.path).clipShape(RoundedRectangle(cornerRadius: max(0, s.radius - 8))).padding(-6)
        }
    }
    struct Rep: NSViewRepresentable {
        let path: String
        func makeNSView(context: Context) -> LoopView { let v = LoopView(frame: .zero); v.path = path; return v }
        func updateNSView(_ v: LoopView, context: Context) { v.path = path }
    }
}

struct GifW: View {
    let item: WidgetItem; let s: SkinStyle
    var body: some View {
        if item.path.isEmpty { hint(s, "Right-click › Settings to choose a GIF") }
        else { Rep(path: item.path).padding(-6) }
    }
    struct Rep: NSViewRepresentable {
        let path: String
        func makeNSView(context: Context) -> NSImageView {
            let v = NSImageView()
            v.animates = true
            v.imageScaling = .scaleProportionallyUpOrDown
            v.image = NSImage(contentsOfFile: path)
            return v
        }
        func updateNSView(_ v: NSImageView, context: Context) {
            if v.toolTip != path { v.toolTip = path; v.image = NSImage(contentsOfFile: path) }
        }
    }
}

// MARK: - Desk buddy (an original little character)

struct BuddyW: View {
    let item: WidgetItem; let s: SkinStyle
    @State private var hop = false
    @State private var line = ""
    private static let lines = ["Hi there!", "You've got this.", "Snack break?", "Drink some water!", "Nice desktop.",
                                "Boop!", "I was napping.", "Stretch your arms!", "Looking good.", "Still here!", "Wheee!"]

    private var body0: Color {
        switch item.style {
        case "mint": return Color(red: 0.5, green: 0.95, blue: 0.75)
        case "peach": return Color(red: 1, green: 0.72, blue: 0.58)
        case "grape": return Color(red: 0.72, green: 0.55, blue: 1)
        case "sky": return Color(red: 0.5, green: 0.8, blue: 1)
        default: return s.accent
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12)) { ctx in
            GeometryReader { g in
                let size = min(g.size.width, g.size.height) * 0.72
                let t = ctx.date.timeIntervalSinceReferenceDate
                let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.14
                let breathe = 1 + 0.03 * sin(t * 2)
                // Where the pointer is, relative to this widget's middle (widget position comes from its saved place).
                let m = NSEvent.mouseLocation
                let cx = item.x + item.form.size.width / 2, cy = item.y + item.form.size.height / 2
                let dx = max(-1, min(1, (m.x - cx) / 400)), dy = max(-1, min(1, (cy - m.y) / 400))
                ZStack {
                    Ellipse().fill(Color.black.opacity(0.18)).frame(width: size * 0.8, height: size * 0.12).offset(y: size * 0.52)
                    ZStack {
                        RoundedRectangle(cornerRadius: size * 0.42).fill(LinearGradient(colors: [body0.opacity(0.95), body0.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                        Capsule().fill(body0).frame(width: size * 0.12, height: size * 0.3).offset(x: -size * 0.24, y: -size * 0.52).rotationEffect(.degrees(-12))
                        Circle().fill(body0).frame(width: size * 0.13).offset(x: -size * 0.27, y: -size * 0.68)
                        HStack(spacing: size * 0.16) {
                            eye(size, dx, dy, blink)
                            eye(size, dx, dy, blink)
                        }
                        .offset(y: -size * 0.06)
                        Capsule().fill(Color.black.opacity(0.65)).frame(width: size * 0.16, height: size * (hop ? 0.12 : 0.04)).offset(y: size * 0.2)
                        Circle().fill(Color.pink.opacity(0.35)).frame(width: size * 0.12).offset(x: -size * 0.3, y: size * 0.1)
                        Circle().fill(Color.pink.opacity(0.35)).frame(width: size * 0.12).offset(x: size * 0.3, y: size * 0.1)
                    }
                    .frame(width: size, height: size * 0.92)
                    .scaleEffect(x: 1 / breathe, y: breathe, anchor: .bottom)
                    .offset(y: hop ? -size * 0.18 : 0)
                    if !line.isEmpty {
                        Text(line).font(s.font(12, .bold)).foregroundStyle(.black)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(Color.white))
                            .offset(y: -size * 0.75)
                    }
                    if !item.text.isEmpty {
                        Text(item.text).font(s.font(11, .bold)).foregroundStyle(s.dim).offset(y: size * 0.64)
                    }
                }
                .frame(width: g.size.width, height: g.size.height)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(duration: 0.35, bounce: 0.6)) { hop = true }
                    line = BuddyW.lines.randomElement() ?? ""
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation(.spring) { hop = false } }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { line = "" }
                }
            }
        }
    }

    private func eye(_ size: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ blink: Bool) -> some View {
        ZStack {
            Ellipse().fill(Color.white).frame(width: size * 0.2, height: blink ? size * 0.02 : size * 0.24)
            if !blink {
                Circle().fill(Color.black).frame(width: size * 0.1).offset(x: dx * size * 0.04, y: dy * size * 0.05)
            }
        }
    }
}

// MARK: - Stash: a folder that doesn't look like one

enum StashLook: String, CaseIterable, Identifiable {
    case chest = "Treasure chest", jar = "Jar", vault = "Vault", crate = "Crate", portal = "Portal", orb = "Crystal orb"
    var id: String { String(describing: self) }
    static func from(_ s: String) -> StashLook { allCases.first { $0.id == s } ?? .chest }
}

/// The object a stash is drawn as, made from simple shapes in the theme colours.
struct StashArt: View {
    let look: StashLook
    let s: SkinStyle
    let full: Bool
    @State private var spin = false

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width, g.size.height)
            ZStack {
                switch look {
                case .chest:
                    RoundedRectangle(cornerRadius: w * 0.06).fill(Color(red: 0.45, green: 0.27, blue: 0.12)).frame(width: w * 0.86, height: w * 0.5).offset(y: w * 0.14)
                    RoundedRectangle(cornerRadius: w * 0.2).fill(Color(red: 0.55, green: 0.33, blue: 0.15)).frame(width: w * 0.86, height: w * 0.36).offset(y: -w * 0.2)
                    ForEach([-0.3, 0.3], id: \.self) { x in Rectangle().fill(s.accent).frame(width: w * 0.07, height: w * 0.86).offset(x: w * x, y: -w * 0.03) }
                    RoundedRectangle(cornerRadius: w * 0.03).fill(Color(red: 0.95, green: 0.8, blue: 0.3)).frame(width: w * 0.16, height: w * 0.18)
                    if full { Circle().fill(Color.yellow.opacity(0.6)).blur(radius: w * 0.08).frame(width: w * 0.5).offset(y: -w * 0.3) }
                case .jar:
                    RoundedRectangle(cornerRadius: w * 0.22).fill(s.accent.opacity(0.18)).frame(width: w * 0.7, height: w * 0.78).offset(y: w * 0.08)
                    RoundedRectangle(cornerRadius: w * 0.22).stroke(Color.white.opacity(0.7), lineWidth: w * 0.025).frame(width: w * 0.7, height: w * 0.78).offset(y: w * 0.08)
                    RoundedRectangle(cornerRadius: w * 0.04).fill(s.accent).frame(width: w * 0.56, height: w * 0.12).offset(y: -w * 0.36)
                    if full { ForEach(0..<5, id: \.self) { i in Circle().fill([Color.pink, .yellow, .mint, .orange, .purple][i]).frame(width: w * 0.14)
                        .offset(x: w * CGFloat([-0.15, 0.12, -0.05, 0.16, -0.18][i]), y: w * CGFloat([0.3, 0.28, 0.15, 0.1, 0.08][i])) } }
                case .vault:
                    Circle().fill(Color(white: 0.35)).frame(width: w * 0.88)
                    Circle().stroke(Color(white: 0.6), lineWidth: w * 0.05).frame(width: w * 0.7)
                    ForEach(0..<6, id: \.self) { i in Capsule().fill(s.accent).frame(width: w * 0.05, height: w * 0.5).rotationEffect(.degrees(Double(i) * 30)) }
                    Circle().fill(Color(white: 0.8)).frame(width: w * 0.16)
                case .crate:
                    Rectangle().fill(Color(red: 0.7, green: 0.52, blue: 0.3)).frame(width: w * 0.84, height: w * 0.74)
                    ForEach([-0.24, 0, 0.24], id: \.self) { y in Rectangle().fill(Color.black.opacity(0.18)).frame(width: w * 0.84, height: w * 0.02).offset(y: w * y) }
                    Rectangle().fill(Color(red: 0.55, green: 0.38, blue: 0.2)).frame(width: w * 0.08, height: w * 1.0).rotationEffect(.degrees(42))
                    Rectangle().stroke(Color(red: 0.45, green: 0.3, blue: 0.15), lineWidth: w * 0.05).frame(width: w * 0.84, height: w * 0.74)
                case .portal:
                    ForEach(0..<4, id: \.self) { i in
                        Circle().stroke(AngularGradient(colors: [s.accent, s.edge, s.accent.opacity(0.1), s.accent], center: .center), lineWidth: w * 0.05)
                            .frame(width: w * (0.88 - CGFloat(i) * 0.18))
                            .rotationEffect(.degrees(spin ? (i % 2 == 0 ? 360 : -360) : 0))
                    }
                    Circle().fill(RadialGradient(colors: [Color.white, s.accent.opacity(0.4), .clear], center: .center, startRadius: 0, endRadius: w * 0.2)).frame(width: w * 0.4)
                case .orb:
                    Circle().fill(RadialGradient(colors: [Color.white.opacity(0.9), s.accent.opacity(0.7), s.accent.opacity(0.2)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: w * 0.5))
                        .frame(width: w * 0.78).offset(y: -w * 0.06)
                    Capsule().fill(Color(white: 0.25)).frame(width: w * 0.6, height: w * 0.16).offset(y: w * 0.38)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .shadow(color: s.accent.opacity(s.glow > 0 ? 0.6 : 0), radius: s.glow)
            .onAppear { if look == .portal { withAnimation(.linear(duration: 12).repeatForever(autoreverses: false)) { spin = true } } }
        }
    }
}

/// What a stash holds: a real folder (drop files to move them in), or one kind of file on the Desktop
/// (made by "Tidy my desktop"; nothing is moved).
final class StashModel: ObservableObject {
    @Published var files: [URL] = []
    private var watch: FolderWatch?
    let folder: URL?
    let group: String

    init(path: String, group: String) {
        self.group = group
        if !path.isEmpty {
            folder = URL(fileURLWithPath: path)
            watch = FolderWatch(folder!)
        } else if !group.isEmpty {
            folder = nil
            watch = FolderWatch(FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0])
        } else {
            folder = nil
        }
        refresh()
        // The folder watcher says when something was added, renamed or removed: no checking by the clock.
        link = watch?.$groups.dropFirst().sink { [weak self] groups in self?.show(groups) }
    }

    private var link: AnyCancellable?

    func refresh() { show(watch?.groups ?? []) }

    private func show(_ groups: [(String, [URL])]) {
        let new = group.isEmpty ? groups.flatMap(\.1) : (groups.first { $0.0 == group }?.1 ?? [])
        if new != files { files = new }
    }

    /// Dropped files move into the stash's folder (the same as dragging them onto a folder in Finder).
    func accept(_ urls: [URL]) {
        guard let folder else { return }
        for u in urls where u.deletingLastPathComponent().standardizedFileURL != folder.standardizedFileURL {
            var dest = folder.appendingPathComponent(u.lastPathComponent)
            var n = 2
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = folder.appendingPathComponent("\(u.deletingPathExtension().lastPathComponent) \(n)").appendingPathExtension(u.pathExtension)
                n += 1
            }
            try? FileManager.default.moveItem(at: u, to: dest)
        }
        watch?.reload()
        refresh()
    }
}

struct StashW: View {
    let item: WidgetItem; let s: SkinStyle
    @StateObject private var model: StashModel
    @State private var open = false
    @State private var targeted = false

    init(item: WidgetItem, s: SkinStyle) {
        self.item = item; self.s = s
        _model = StateObject(wrappedValue: StashModel(path: item.path, group: item.text))
    }

    private var name: String {
        if let f = item.list.first, !f.isEmpty { return f }
        if !item.text.isEmpty { return item.text }
        return model.folder?.lastPathComponent ?? "Stash"
    }

    var body: some View {
        let big = item.form == .large || item.form == .giant
        VStack(spacing: 6) {
            if item.isUnset {
                hint(s, "Right-click › Settings to pick a folder or make a new stash")
            } else {
                HStack(spacing: 10) {
                    StashArt(look: StashLook.from(item.style), s: s, full: !model.files.isEmpty)
                        .frame(width: big ? 90 : nil, height: big ? 90 : nil)
                        .scaleEffect(targeted ? 1.12 : 1)
                        .animation(.spring(duration: 0.3), value: targeted)
                    if big {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title(name)).font(s.font(16, .heavy)).foregroundStyle(s.text).lineLimit(1)
                            Text("\(model.files.count) item\(model.files.count == 1 ? "" : "s")").font(s.font(11)).foregroundStyle(s.dim)
                        }
                        Spacer()
                    }
                }
                if big {
                    StashGrid(files: model.files, s: s, icon: item.form == .giant ? 46 : 36)
                } else {
                    Text(s.title(name)).font(s.font(12, .bold)).foregroundStyle(s.text).lineLimit(1)
                    Text("\(model.files.count)").font(s.font(10)).foregroundStyle(s.dim)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if !big && !item.isUnset { open = true } }
        .popover(isPresented: $open) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(name).font(.headline)
                    Spacer()
                    if let f = model.folder { Button("Show in Finder") { NSWorkspace.shared.open(f) } }
                }
                StashGrid(files: model.files, s: Skin.glass.style(AppState.shared.fx.colorA, AppState.shared.fx.colorB), icon: 44)
                    .frame(width: 420, height: 320)
            }
            .padding(14)
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            guard model.folder != nil else { return false }
            // The files arrive on background threads, several at once: they are gathered on the main one.
            var urls: [URL] = []
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { u, _ in
                    DispatchQueue.main.async { if let u { urls.append(u) }; group.leave() }
                }
            }
            group.notify(queue: .main) { model.accept(urls) }
            return true
        }
    }
}

struct StashGrid: View {
    let files: [URL]; let s: SkinStyle; let icon: CGFloat
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: icon + 34), spacing: 6)], alignment: .leading, spacing: 8) {
                ForEach(files, id: \.self) { u in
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

extension WidgetStore {
    /// Turns the Desktop into stash widgets: one per kind of file on it (pictures, documents, apps…),
    /// lined up down the right side. Nothing is moved; hide the real desktop icons in Takeover if you like.
    func tidyDesktop() {
        let looks: [String: StashLook] = ["Folders": .crate, "Documents": .vault, "Pictures": .orb, "Media": .portal,
                                          "Apps": .chest, "Archives": .jar, "Other": .jar]
        items.removeAll { $0.kind == .stash && !$0.text.isEmpty }
        let groups = FolderWatch(FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]).groups
        let f = (NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)).insetBy(dx: 20, dy: 20)
        let size = WidgetForm.small.size
        var col = 0, row = 0
        for (name, _) in groups {
            var w = WidgetItem(kind: .stash, form: .small, x: f.maxX - size.width - Double(col) * (size.width + 14),
                               y: f.maxY - size.height - Double(row) * (size.height + 14))
            w.text = name
            w.style = (looks[name] ?? .chest).id
            items.append(w)
            row += 1
            if Double(row + 1) * (size.height + 14) > f.height { row = 0; col += 1 }
        }
        showAll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.showAll = false }
    }
}

// MARK: - Small tools and fun

struct CountdownW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        if item.date == 0 { hint(s, "Right-click › Settings to set a date") }
        else {
            let left = max(0, Date(timeIntervalSince1970: item.date).timeIntervalSince(data.now))
            let d = Int(left) / 86400, h = Int(left) % 86400 / 3600, m = Int(left) % 3600 / 60, sec = Int(left) % 60
            VStack(alignment: .leading, spacing: 4) {
                head(s, item.text.isEmpty ? "Countdown" : item.text)
                Spacer(minLength: 0)
                if left == 0 {
                    Text(s.title("It's here!")).font(s.font(28, .heavy)).foregroundStyle(s.accent)
                } else {
                    Text("\(d)").font(s.font(item.form == .small ? 40 : 60, .heavy)).foregroundStyle(s.accent)
                    + Text(s.title(" days")).font(s.font(14, .bold)).foregroundStyle(s.dim)
                    Text(String(format: "%02d:%02d:%02d", h, m, sec)).font(s.font(16, .bold)).monospacedDigit().foregroundStyle(s.text)
                }
            }
        }
    }
}

struct QuoteW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    @State private var extra = 0
    static let lines = [
        "Small steps still leave footprints.", "Make it work, then make it yours.", "Today is a good day to finish something.",
        "Curiosity is a superpower with no cooldown.", "Rest is part of the plan.", "Your first draft is allowed to be messy.",
        "Be the plot twist.", "Done beats perfect. Perfect beats nothing? No: done beats nothing too.", "Drink water, then conquer.",
        "Every expert was once a beginner who kept going.", "Ship it, learn, ship again.", "The best time to start was earlier. The next best is now.",
        "Kindness is free and it always lands.", "Focus is saying no to good things.", "You can do hard things slowly.",
        "Weird ideas are where good ideas hide.", "Practice is just future you, thanking present you.", "Breathe in. Plan. Go.",
        "Leave your desk better than you found it.", "Big dreams, tiny tasks.", "Momentum is a muscle.", "Laugh at your bugs, then fix them.",
        "Clear desk, clear head.", "Start where you are. Use what you have.", "Nobody remembers the typos. They remember that you showed up.",
    ]
    var body: some View {
        let day = Int(data.now.timeIntervalSince1970 / 86400)
        let line = QuoteW.lines[(day + extra) % QuoteW.lines.count]
        VStack(alignment: .leading, spacing: 8) {
            head(s, "Daily line")
            Spacer(minLength: 0)
            Text("\u{201C}\(line)\u{201D}").font(s.font(item.form == .small ? 14 : 20, .bold)).foregroundStyle(s.text)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { extra += 1 }
    }
}

struct DiceW: View {
    let item: WidgetItem; let s: SkinStyle
    @State private var dice = [3, 5]
    @State private var coin = "Heads"
    @State private var turn = 0.0
    var body: some View {
        VStack(spacing: 10) {
            head(s, "Tap to roll")
            HStack(spacing: 12) {
                ForEach(dice.indices, id: \.self) { i in
                    Image(systemName: "die.face.\(dice[i]).fill").font(.system(size: item.form == .small ? 40 : 60))
                        .foregroundStyle(s.accent).rotationEffect(.degrees(turn * Double(i % 2 == 0 ? 1 : -1)))
                }
            }
            Text(s.title(coin)).font(s.font(14, .bold)).foregroundStyle(s.text)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(duration: 0.5)) { turn += 360 }
            dice = dice.map { _ in Int.random(in: 1...6) }
            coin = Bool.random() ? "Heads" : "Tails"
        }
    }
}

struct MoonW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        // Days since a known new moon, modulo the synodic month.
        let ref = Date(timeIntervalSince1970: 947_182_440)
        let age = (data.now.timeIntervalSince(ref) / 86400).truncatingRemainder(dividingBy: 29.530588853)
        let p = age / 29.530588853
        let names = ["New moon", "Waxing crescent", "First quarter", "Waxing gibbous", "Full moon", "Waning gibbous", "Last quarter", "Waning crescent"]
        let name = names[Int((p * 8).rounded()) % 8]
        let lit = (1 - cos(p * 2 * .pi)) / 2
        VStack(spacing: 8) {
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2 * 0.92
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(white: 0.15)))
                // Lit part: the outer edge on the sunny side, back along the terminator (an ellipse whose width follows the phase).
                let side: CGFloat = p < 0.5 ? 1 : -1
                let k = CGFloat(cos(p * 2 * .pi))
                var path = Path()
                for i in 0...48 {
                    let t = CGFloat(i) / 48 * .pi
                    let pt = CGPoint(x: c.x + side * r * sin(t), y: c.y - r * cos(t))
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                for i in (0...48).reversed() {
                    let t = CGFloat(i) / 48 * .pi
                    path.addLine(to: CGPoint(x: c.x + side * r * k * sin(t), y: c.y - r * cos(t)))
                }
                path.closeSubpath()
                ctx.fill(path, with: .color(Color(white: 0.93)))
            }
            Text(s.title(name)).font(s.font(12, .bold)).foregroundStyle(s.text)
            Text("\(Int((lit * 100).rounded()))% lit").font(s.font(10)).foregroundStyle(s.dim)
        }
    }
}

struct ClipboardW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var data: WidgetData
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            head(s, "Clipboard")
            if data.clips.isEmpty { hint(s, "Copy some text. The last 12 show here; click one to copy it again. Kept in memory only.") }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(data.clips, id: \.self) { c in
                        Button {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(c, forType: .string)
                        } label: {
                            Text(c).font(s.font(11, .regular)).foregroundStyle(s.text).lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(s.accent.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct ShotsW: View {
    let item: WidgetItem; let s: SkinStyle
    @StateObject private var watch: FolderWatch = {
        let loc = (UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")).map { ($0 as NSString).expandingTildeInPath }
        return FolderWatch(loc.map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0])
    }()
    var body: some View {
        let shots = (watch.groups.first { $0.0 == "Pictures" }?.1 ?? [])
            .sorted { ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
        VStack(alignment: .leading, spacing: 6) {
            head(s, "Latest screenshots")
            if shots.isEmpty { hint(s, "Take a screenshot (⇧⌘4) and it shows up here to drag anywhere.") }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 6)], spacing: 6) {
                    ForEach(shots.prefix(12), id: \.self) { u in
                        if let img = ImageCache.image(u) {
                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(height: 64).clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .onTapGesture(count: 2) { NSWorkspace.shared.open(u) }
                                .onDrag { NSItemProvider(contentsOf: u) ?? NSItemProvider() }
                        }
                    }
                }
            }
        }
    }
}

struct PaletteW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var state: AppState
    @EnvironmentObject var store: WidgetStore
    @State private var copied = ""
    var body: some View {
        let a = state.fx.colorA, b = state.fx.colorB
        let colors = [a, a.mix(.white, 0.4), a.mix(b, 0.5), b, b.mix(.black, 0.4), a.mix(.black, 0.6)] + item.list.compactMap(PaletteW.rgb)
        VStack(alignment: .leading, spacing: 8) {
            head(s, copied.isEmpty ? "Click to copy" : "Copied \(copied)")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 6)], spacing: 6) {
                ForEach(colors.indices, id: \.self) { i in
                    let hex = PaletteW.hex(colors[i])
                    RoundedRectangle(cornerRadius: 6).fill(colors[i].color).frame(height: 34)
                        .onTapGesture { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(hex, forType: .string); copied = hex }
                        .help(hex)
                }
                Button {
                    NSColorPanel.shared.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                    let c = NSColorPanel.shared.color
                    store.update(item.id) { $0.list.append(PaletteW.hex(RGB(c))) }
                } label: { Image(systemName: "plus").frame(maxWidth: .infinity, minHeight: 34) }
                .buttonStyle(.plain).foregroundStyle(s.dim)
                .help("Adds the colour picker's current colour")
            }
        }
    }
    /// "#RRGGBB". Channels are clamped to 0...1 and rounded, so a colour read from hex writes back the same.
    static func hex(_ c: RGB) -> String {
        func byte(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.r), byte(c.g), byte(c.b))
    }
    static func rgb(_ hex: String) -> RGB? {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        // Six hex digits exactly: Int(_:radix:) alone would also take a sign, as in "+12345".
        guard h.count == 6, h.allSatisfy(\.isHexDigit), let v = Int(h, radix: 16) else { return nil }
        return RGB(Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255)
    }
}

/// A small calculator: + − × ÷ ^ % and brackets, worked out with its own parser (no code is run).
struct CalcW: View {
    let item: WidgetItem; let s: SkinStyle
    @State private var input = ""
    @State private var result = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head(s, "Calculator")
            TextField("12 × (3 + 4)", text: $input).textFieldStyle(.plain).font(s.font(16, .bold)).foregroundStyle(s.text)
                .onChange(of: input) { _, v in result = Calc.eval(v).map(Calc.format) ?? "" }
            Spacer(minLength: 0)
            Text(result.isEmpty ? " " : "= \(result)").font(s.font(item.form == .small ? 24 : 36, .heavy)).foregroundStyle(s.accent)
                .lineLimit(1).minimumScaleFactor(0.4).textSelection(.enabled)
        }
    }
}

enum Calc {
    static func format(_ v: Double) -> String {
        if v.rounded() == v && abs(v) < 1e15 { return String(Int(v)) }
        return String(format: "%.8g", v)
    }

    static func eval(_ text: String) -> Double? {
        let t = Array(text.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: ",", with: "").filter { !$0.isWhitespace })
        var i = 0
        func peek() -> Character? { i < t.count ? t[i] : nil }
        func number() -> Double? {
            let start = i
            while let c = peek(), c.isNumber || c == "." { i += 1 }
            return i > start ? Double(String(t[start..<i])) : nil
        }
        func factor() -> Double? {
            if peek() == "-" { i += 1; return factor().map { -$0 } }
            if peek() == "+" { i += 1; return factor() }
            var v: Double?
            if peek() == "(" {
                i += 1
                v = expr()
                guard peek() == ")" else { return nil }
                i += 1
            } else { v = number() }
            guard var base = v else { return nil }
            if peek() == "%" { i += 1; base /= 100 }
            if peek() == "^" { i += 1; guard let e = factor() else { return nil }; return pow(base, e) }
            return base
        }
        func term() -> Double? {
            guard var v = factor() else { return nil }
            while let c = peek(), c == "*" || c == "/" {
                i += 1
                guard let r = factor() else { return nil }
                v = c == "*" ? v * r : v / r
            }
            return v
        }
        func expr() -> Double? {
            guard var v = term() else { return nil }
            while let c = peek(), c == "+" || c == "-" {
                i += 1
                guard let r = term() else { return nil }
                v = c == "+" ? v + r : v - r
            }
            return v
        }
        guard !t.isEmpty, let v = expr(), i == t.count, v.isFinite else { return nil }
        return v
    }
}

struct HabitsW: View {
    let item: WidgetItem; let s: SkinStyle
    @EnvironmentObject var store: WidgetStore
    @EnvironmentObject var data: WidgetData
    @State private var draft = ""
    private static let f: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()
    var body: some View {
        let days = (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: data.now) }
        VStack(alignment: .leading, spacing: 6) {
            head(s, "Habits · last 7 days")
            ForEach(item.list.indices, id: \.self) { h in
                HStack(spacing: 4) {
                    Text(item.list[h]).font(s.font(12, .bold)).foregroundStyle(s.text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(days, id: \.self) { d in
                        let key = "\(h)|\(HabitsW.f.string(from: d))"
                        let on = item.marks.contains(key)
                        Button {
                            store.update(item.id) { w in if on { w.marks.removeAll { $0 == key } } else { w.marks.append(key) } }
                        } label: {
                            RoundedRectangle(cornerRadius: 3).fill(on ? s.accent : s.dim.opacity(0.2)).frame(width: 14, height: 14)
                        }
                        .buttonStyle(.plain)
                        .help(d.formatted(date: .abbreviated, time: .omitted))
                    }
                }
            }
            TextField("Add a habit…", text: $draft).textFieldStyle(.plain).font(s.font(12, .regular)).foregroundStyle(s.text)
                .onSubmit {
                    let t = draft.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { store.update(item.id) { $0.list.append(t) } }
                    draft = ""
                }
        }
    }
}

/// Text sliding across, moved by Core Animation (the graphics chip), not redrawn every frame.
struct MarqueeW: View {
    let item: WidgetItem; let s: SkinStyle
    var body: some View {
        if item.text.isEmpty { hint(s, "Right-click › Settings to write your banner") }
        else {
            Rep(text: s.title(item.text), font: NSFont.systemFont(ofSize: item.form == .small ? 26 : 40, weight: .heavy),
                color: NSColor(s.accent))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    struct Rep: NSViewRepresentable {
        let text: String; let font: NSFont; let color: NSColor
        final class V: NSView {
            var key = ""
            func build(_ text: String, _ font: NSFont, _ color: NSColor) {
                guard let root = layer, bounds.width > 0 else { return }
                root.sublayers?.forEach { $0.removeFromSuperlayer() }
                root.masksToBounds = true
                let str = NSAttributedString(string: text + "     ", attributes: [.font: font, .foregroundColor: color])
                let w = ceil(str.size().width), h = ceil(str.size().height)
                for k in 0..<2 {
                    let t = CATextLayer()
                    t.string = str
                    t.contentsScale = window?.backingScaleFactor ?? 2
                    t.frame = CGRect(x: CGFloat(k) * w, y: (bounds.height - h) / 2, width: w, height: h)
                    let a = CABasicAnimation(keyPath: "position.x")
                    a.byValue = -max(w, bounds.width)
                    a.duration = Double(w) / 80
                    a.repeatCount = .infinity
                    t.addFX(a, forKey: nil)
                    root.addSublayer(t)
                }
            }
            override func layout() { super.layout(); key = "" }
        }
        func makeNSView(context: Context) -> V { let v = V(); v.wantsLayer = true; return v }
        func updateNSView(_ v: V, context: Context) {
            DispatchQueue.main.async {
                let k = "\(text)\(v.bounds.size)"
                if v.key != k { v.key = k; v.build(text, font, color) }
            }
        }
    }
}


// MARK: - Dancing character widget

struct ChibiW: View {
    let item: WidgetItem
    @EnvironmentObject var store: WidgetStore
    var body: some View {
        let kind = ChibiKind(rawValue: item.style) ?? .mochi
        let dance = ChibiDance(rawValue: item.text) ?? .mix
        // Each character gets its own offset from its id, so a row of them isn't moving in lockstep.
        let seed = Double(abs(item.id.hashValue % 1000)) / 250
        ChibiView(kind: kind, dance: dance, seed: seed)
            .contentShape(Rectangle())
            .help("\(kind.name) · \(dance.name). Right-click for options, or drag to move.")
            .overlay(alignment: .topTrailing) {
                if store.editing { CloseX { store.remove(item.id) }.scaleEffect(0.8) }
            }
    }
}
