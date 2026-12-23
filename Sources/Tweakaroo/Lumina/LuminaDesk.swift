@preconcurrency import AVFoundation
import AppKit
import SwiftUI

// The desk: Lumina's live state and the only place that changes the cut.
//
// Every change goes through `perform`, which keeps the cut before and after as one undo step. After a
// change the desk compares skeletons (the cut minus looks): if only looks changed, it pushes them to
// Knobs and redraws the paused frame; if timing or media changed, it rebuilds playback.

enum PreviewQuality: String, CaseIterable, Identifiable {
    case full = "Full", half = "Half", quarter = "Quarter"
    var id: String { rawValue }
    var divisor: CGFloat { self == .full ? 1 : (self == .half ? 2 : 4) }
}

@MainActor
final class Desk: ObservableObject {
    @Published private(set) var cut = Cut()
    @Published var playhead = 0
    @Published var selection: Set<UUID> = []
    @Published var rippleEveryLane = false
    @Published var snapping = true
    @Published var useProxies = true { didSet { scheduleRebuild() } }
    @Published var quality = PreviewQuality.full { didSet { scheduleRebuild() } }
    @Published var zoom: CGFloat = 4          // timeline pixels per frame
    @Published var message = ""
    @Published var exporting: Double?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    let mill = ProxyMill()
    let knobs = Knobs()
    let deck: Deck
    private var past: [Step] = []
    private var future: [Step] = []
    private var rebuildTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private(set) var fileURL: URL?

    static var projectsFolder: URL {
        let dir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("Lumina Projects")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    init() {
        deck = Deck()
        deck.desk = self
        mill.onReady = { [weak self] _ in if self?.useProxies == true { self?.scheduleRebuild() } }
        if !Desk.noSave, let last = UserDefaults.standard.string(forKey: "lumina.last"), FileManager.default.fileExists(atPath: last) {
            open(URL(fileURLWithPath: last))
        }
    }

    var previewSize: CGSize {
        let lines = min(CGFloat(cut.height), 1080) / quality.divisor
        let w = (CGFloat(cut.width) * lines / CGFloat(cut.height) / 2).rounded() * 2
        return CGSize(width: max(2, w), height: (lines / 2).rounded() * 2)
    }

    var proxies: [UUID: String] {
        guard useProxies else { return [:] }
        var out: [UUID: String] = [:]
        for r in cut.reels { if case .ready(let p) = mill.state(r.id) { out[r.id] = p } }
        return out
    }

    // MARK: Changing the cut

    /// The one way to change the cut. `key` folds quick repeats (a slider drag) into one undo step.
    func perform(_ label: String, key: String? = nil, _ change: (inout Cut) -> Void) {
        var next = cut
        change(&next)
        guard next != cut else { return }
        let before = cut
        if let key, let last = past.last, last.key == key, Date().timeIntervalSince(last.when) < 0.8 {
            past[past.count - 1] = Step(label: label, before: last.before, after: next, when: Date(), key: key)
        } else {
            past.append(Step(label: label, before: before, after: next, when: Date(), key: key))
            if past.count > 300 { past.removeFirst() }
        }
        future.removeAll()
        apply(next, from: before)
    }

    func undo() {
        guard let s = past.popLast() else { return }
        future.append(s)
        apply(s.before, from: cut)
        message = "Undid \(s.label)"
    }

    func redo() {
        guard let s = future.popLast() else { return }
        past.append(s)
        apply(s.after, from: cut)
        message = "Redid \(s.label)"
    }

    private func apply(_ next: Cut, from before: Cut) {
        cut = next
        canUndo = !past.isEmpty; canRedo = !future.isEmpty
        pushLooks()
        selection = selection.filter { cut.strip($0) != nil }
        if next.skeleton != before.skeleton { scheduleRebuild() } else { deck.redraw() }
        scheduleSave()
    }

    private func pushLooks() {
        var all: [UUID: StripLook] = [:]
        for lane in cut.lanes { for s in lane.strips { all[s.id] = s.look } }
        knobs.set(all)
    }

    func scheduleRebuild() {
        rebuildTask?.cancel()
        rebuildTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard let self, !Task.isCancelled else { return }
            await self.deck.load(self.cut, proxies: self.proxies, size: self.previewSize, knobs: self.knobs)
        }
    }

    // MARK: Editing commands

    func splitAtPlayhead() {
        perform("Split") { $0.split(at: playhead, only: selection) }
    }

    func rippleDeleteSelection() {
        guard !selection.isEmpty else { return }
        let ids = selection
        perform("Ripple delete") { $0.rippleDelete(ids, everyLane: rippleEveryLane) }
        selection = []
    }

    func liftSelection() {
        guard !selection.isEmpty else { return }
        let ids = selection
        perform("Delete") { $0.lift(ids) }
        selection = []
    }

    func addLane(sound: Bool) {
        perform("Add lane") { c in
            let n = c.lanes.filter { $0.sound == sound }.count + 1
            let lane = Lane(name: sound ? "Sound \(n)" : "Picture \(n)", sound: sound)
            if sound { c.lanes.append(lane) } else { c.lanes.insert(lane, at: 0) }
        }
    }

    func step(_ frames: Int) { seek(playhead + frames) }

    func seek(_ frame: Int) {
        playhead = min(max(0, frame), max(0, cut.length))
        deck.show(playhead)
    }

    /// The nearest edge (or the playhead) within 8 screen points, for snapping while dragging.
    func snap(_ frame: Int, except: UUID?) -> Int {
        guard snapping else { return frame }
        let reach = Int((8 / zoom).rounded(.up))
        let candidates = cut.edges(except: except) + [playhead]
        let best = candidates.min { abs($0 - frame) < abs($1 - frame) }
        if let b = best, abs(b - frame) <= reach { return b }
        return frame
    }

    // MARK: Media

    func importFiles(_ urls: [URL], toLane: Int? = nil, at: Int? = nil) {
        Task {
            var added: [Reel] = []
            for u in urls { if let r = await Intake.reel(for: u) { added.append(r) } }
            guard !added.isEmpty else { message = "Lumina couldn't read \(urls.count == 1 ? "that file" : "those files")."; return }
            perform("Import") { c in
                c.reels += added
                if let l = toLane {
                    var spot = at
                    for r in added {
                        let picture = c.lanes.firstIndex { !$0.sound } ?? 0
                        let sound = c.lanes.firstIndex { $0.sound } ?? 0
                        let lane = r.sort == .sound ? (c.lanes[l].sound ? l : sound) : (c.lanes[l].sound ? picture : l)
                        if let id = c.place(r, lane: lane, at: spot), let s = c.strip(id) { spot = s.end }
                    }
                }
            }
            for r in added { mill.enqueue(r) }
            message = "Imported \(added.count) item\(added.count == 1 ? "" : "s")."
        }
    }

    func importPanel() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.allowedContentTypes = [.movie, .image, .audio]
        if p.runModal() == .OK { importFiles(p.urls) }
    }

    func place(_ reelID: UUID, lane: Int, at: Int) {
        guard let r = cut.reel(reelID) else { return }
        perform("Place") { c in
            var l = lane
            if (r.sort == .sound) != c.lanes[l].sound { l = c.lanes.firstIndex { $0.sound == (r.sort == .sound) } ?? l }
            c.place(r, lane: l, at: at)
        }
    }

    // MARK: Projects

    func newProject(rate: Int, width: Int, height: Int) {
        past = []; future = []
        fileURL = nil
        var c = Cut()
        c.rate = rate; c.width = width; c.height = height
        cut = Cut()
        apply(c, from: Cut(name: "", rate: 0))
        playhead = 0
        canUndo = false; canRedo = false
    }

    func open(_ url: URL) {
        guard let data = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(Cut.self, from: data) else {
            message = "That project couldn't be opened."; return
        }
        past = []; future = []
        fileURL = url
        apply(c, from: Cut(name: "", rate: 0))
        canUndo = false; canRedo = false
        for r in c.reels { mill.enqueue(r) }
        UserDefaults.standard.set(url.path, forKey: "lumina.last")
    }

    func openPanel() {
        let p = NSOpenPanel()
        p.directoryURL = Desk.projectsFolder
        p.allowedContentTypes = [.json, .data]
        if p.runModal() == .OK, let u = p.url { open(u) }
    }

    func rename(_ name: String) {
        perform("Rename", key: "rename") { $0.name = name }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard let self, !Task.isCancelled else { return }
            self.save()
        }
    }

    /// Test runs never write projects.
    static var noSave = false

    func save() {
        guard !Desk.noSave else { return }
        let url = fileURL ?? Desk.projectsFolder.appendingPathComponent("\(cut.name) \(Int(Date().timeIntervalSince1970) % 100000).lumina")
        guard let data = try? JSONEncoder().encode(cut) else { return }
        try? data.write(to: url)
        fileURL = url
        UserDefaults.standard.set(url.path, forKey: "lumina.last")
    }

    // MARK: Export

    func export(_ kind: ExportKind) {
        let p = NSSavePanel()
        p.nameFieldStringValue = cut.name + ".mov"
        p.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        guard p.runModal() == .OK, let url = p.url else { return }
        deck.pause()
        exporting = 0
        let snapshot = cut
        Task {
            let err = await Exporter.run(snapshot, kind: kind, to: url, knobs: knobs) { v in Task { @MainActor in self.exporting = v } }
            exporting = nil
            if let err { message = "Export failed: \(err)" }
            else { message = "Exported \(url.lastPathComponent)."; NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }
}

// MARK: - Frame cache and scrubbing

/// Lumina's frame cache. Paused and scrubbing frames are drawn by the same compositor as playback (via
/// an image generator) and kept here. While you scrub, the nearest frame already in the cache shows at
/// once, and the exact one replaces it when it's ready. Only the newest request is ever worked on, so
/// a fast scrub never builds a backlog; when there's nothing new to do, it fills in frames ahead of
/// the direction you were moving.
@MainActor
final class Vault: ObservableObject {
    @Published private(set) var still: CGImage?
    @Published private(set) var showing = -1
    @Published private(set) var exact = true

    private var frames: [Int: CGImage] = [:]
    private var order: [Int] = []
    /// The cache holds at most this many bytes of frames (about 120 frames at 960x540), whatever the
    /// project size, so a 4K project can't fill the Mac's memory while you scrub.
    private let budget = 256 * 1_048_576
    private var capacity = 120
    private var generator: AVAssetImageGenerator?
    private var built: Built?
    private var rate: Int32 = 30
    private var length = 0
    private var wanted: Int?
    private var working = false
    private var lastAsked = 0
    private var heading = 1
    private var generation = 0

    func reset(_ built: Built?, rate: Int, length: Int, keep: Int) {
        generation += 1
        frames = [:]; order = []
        self.rate = Int32(rate)
        self.length = length
        self.built = built
        guard let built else { generator = nil; still = nil; return }
        makeGenerator(built)
        want(keep)
    }

    /// A fresh generator: they keep their own copies of recently drawn frames, which would hide a look change.
    private func makeGenerator(_ built: Built) {
        let g = AVAssetImageGenerator(asset: built.asset)
        g.videoComposition = built.video
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        // Paused frames are shown in a preview panel, never full screen: 960 points wide is plenty.
        let r = built.video.renderSize
        let fit = min(1, 960 / max(r.width, 1))
        g.maximumSize = CGSize(width: (r.width * fit).rounded(), height: (r.height * fit).rounded())
        capacity = max(24, budget / max(1, Int(g.maximumSize.width * g.maximumSize.height) * 4))
        generator = g
    }

    /// Forget drawn frames but keep the same media (a look changed).
    func refresh(_ frame: Int) {
        generation += 1
        frames = [:]; order = []
        if let built { makeGenerator(built) }
        want(frame)
    }

    func want(_ frame: Int) {
        let f = min(max(0, frame), max(0, length - 1))
        heading = f >= lastAsked ? 1 : -1
        lastAsked = f
        if let img = frames[f] { show(img, f, exact: true); return }
        // Something now, the right thing shortly: the closest cached frame within half a second.
        let reach = Int(rate) / 2
        if let near = order.min(by: { abs($0 - f) < abs($1 - f) }), abs(near - f) <= reach, let img = frames[near] {
            show(img, f, exact: false)
        }
        wanted = f
        pump()
    }

    private func show(_ img: CGImage, _ f: Int, exact: Bool) {
        still = img; showing = f; self.exact = exact
    }

    private func keep(_ img: CGImage, _ f: Int) {
        if frames[f] == nil { order.append(f) }
        frames[f] = img
        while order.count > capacity {
            // Evict whichever cached frame is furthest from where you are now.
            if let far = order.enumerated().max(by: { abs($0.element - lastAsked) < abs($1.element - lastAsked) }) {
                frames[far.element] = nil
                order.remove(at: far.offset)
            }
        }
    }

    private func pump() {
        guard !working, let g = generator else { return }
        working = true
        Task {
            defer { working = false }
            while true {
                let gen = generation
                var target: Int
                var isPrefetch = false
                if let w = wanted { target = w; wanted = nil }
                else {
                    // Idle: fill the next few frames in the direction of travel.
                    guard let next = (1...12).map({ lastAsked + $0 * heading }).first(where: { $0 >= 0 && $0 < length && frames[$0] == nil }) else { break }
                    target = next; isPrefetch = true
                }
                if frames[target] != nil { if !isPrefetch { show(frames[target]!, target, exact: true) }; continue }
                let t = CMTime(value: CMTimeValue(target), timescale: rate)
                guard let img = try? await g.image(at: t).image else { if isPrefetch { break } else { continue } }
                guard gen == generation else { continue }
                keep(img, target)
                if target == lastAsked { show(img, target, exact: true) }
            }
        }
    }
}

// MARK: - Playback

@MainActor
final class Deck: ObservableObject {
    @Published private(set) var playing = false
    let player = AVPlayer()
    let vault = Vault()
    weak var desk: Desk?
    private var built: Built?
    private var observer: Any?

    init() {
        player.actionAtItemEnd = .pause
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.pause() }
        }
    }

    func load(_ cut: Cut, proxies: [UUID: String], size: CGSize, knobs: Knobs) async {
        let wasPlaying = playing
        if playing { pause() }
        let b = await Assembler.build(cut, proxies: proxies, renderSize: size, knobs: knobs)
        built = b
        let frame = desk?.playhead ?? 0
        vault.reset(b, rate: cut.rate, length: cut.length, keep: frame)
        guard let b else { player.replaceCurrentItem(with: nil); return }
        let item = AVPlayerItem(asset: b.asset)
        item.videoComposition = b.video
        item.audioMix = b.audio
        player.replaceCurrentItem(with: item)
        if let observer { player.removeTimeObserver(observer) }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: CMTimeScale(cut.rate)), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self, self.playing, let desk = self.desk else { return }
                desk.playhead = b.plan.frame(t)
            }
        }
        await player.seek(to: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(cut.rate)), toleranceBefore: .zero, toleranceAfter: .zero)
        if wasPlaying { play() }
    }

    func toggle() { playing ? pause() : play() }

    func play() {
        guard let desk, built != nil else { return }
        if desk.playhead >= desk.cut.length - 1 { desk.playhead = 0 }
        player.seek(to: CMTime(value: CMTimeValue(desk.playhead), timescale: CMTimeScale(desk.cut.rate)), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.player.play() }
        }
        playing = true
    }

    func pause() {
        player.pause()
        playing = false
        if let desk { vault.want(desk.playhead) }
    }

    func show(_ frame: Int) {
        if playing, let desk {
            player.seek(to: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(desk.cut.rate)), toleranceBefore: .zero, toleranceAfter: .zero)
        } else {
            vault.want(frame)
        }
    }

    /// A look changed: draw the current frame again.
    func redraw() {
        guard let desk else { return }
        if !playing { vault.refresh(desk.playhead) }
    }
}
