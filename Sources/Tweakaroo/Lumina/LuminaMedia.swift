@preconcurrency import AVFoundation
import AppKit
import UniformTypeIdentifiers

// Bringing media in, and the proxies that keep playback light.
//
// Import reads each file's facts (length, size, rate, sound) without decoding any pictures. Big videos
// then get a small proxy copy made in the background, one at a time so the Mac stays responsive.
// Playback uses a proxy as soon as it's ready; export always goes back to the original file.

enum Intake {
    /// Reads a file's facts and turns it into a reel. Nil when it isn't a picture, video or sound.
    static func reel(for url: URL) async -> Reel? {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: url.pathExtension)
        let name = url.deletingPathExtension().lastPathComponent
        if type?.conforms(to: .image) == true {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
            let w = (p[kCGImagePropertyPixelWidth] as? Double) ?? 1920, h = (p[kCGImagePropertyPixelHeight] as? Double) ?? 1080
            return Reel(path: url.path, name: name, sort: .still, seconds: 0, width: w, height: h, nativeRate: 0, hasSound: false)
        }
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 0 else { return nil }
        let video = try? await asset.loadTracks(withMediaType: .video).first
        let sound = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
        if let v = video {
            let size = (try? await v.load(.naturalSize)) ?? CGSize(width: 1920, height: 1080)
            let t = (try? await v.load(.preferredTransform)) ?? .identity
            let upright = size.applying(t)
            let rate = Double((try? await v.load(.nominalFrameRate)) ?? 30)
            return Reel(path: url.path, name: name, sort: .moving, seconds: duration.seconds,
                        width: abs(upright.width), height: abs(upright.height), nativeRate: rate, hasSound: sound)
        }
        guard sound else { return nil }
        return Reel(path: url.path, name: name, sort: .sound, seconds: duration.seconds, width: 0, height: 0, nativeRate: 0, hasSound: true)
    }
}

/// Opened assets and their tracks, so building playback never opens the same file twice.
actor AssetShelf {
    static let shared = AssetShelf()
    struct Opened {
        let asset: AVURLAsset
        let video: AVAssetTrack?
        let audio: AVAssetTrack?
        let duration: CMTime
        let transform: CGAffineTransform
    }
    private var opened: [URL: Opened] = [:]

    func open(_ url: URL) async -> Opened? {
        if let o = opened[url] { return o }
        let a = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let d = try? await a.load(.duration) else { return nil }
        let v = try? await a.loadTracks(withMediaType: .video).first
        let s = try? await a.loadTracks(withMediaType: .audio).first
        let t = (try? await v?.load(.preferredTransform)) ?? .identity
        let o = Opened(asset: a, video: v, audio: s, duration: d, transform: t ?? .identity)
        opened[url] = o
        return o
    }
}

/// Makes proxies one after another in the background and reports progress per reel.
@MainActor
final class ProxyMill: ObservableObject {
    enum State: Equatable { case waiting, making(Double), ready(String), skipped, failed }
    @Published private(set) var states: [UUID: State] = [:]
    var onReady: ((UUID) -> Void)?

    private var queue: [Reel] = []
    private var running = false

    static var folder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Tweakaroo/Lumina Proxies")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Where a reel's proxy lives, named from the original's path and modification date so an edited
    /// original gets a fresh proxy.
    static func proxyURL(for reel: Reel) -> URL {
        let mod = (try? reel.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        var h: UInt64 = 1469598103934665603
        for b in (reel.path + "|\(mod)").utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return folder.appendingPathComponent(String(h, radix: 36) + ".mov")
    }

    func state(_ id: UUID) -> State { states[id] ?? .skipped }

    /// Small videos play fine as they are; only big ones get a proxy.
    func enqueue(_ reel: Reel) {
        guard reel.sort == .moving else { states[reel.id] = .skipped; return }
        let dest = ProxyMill.proxyURL(for: reel)
        if FileManager.default.fileExists(atPath: dest.path) { states[reel.id] = .ready(dest.path); onReady?(reel.id); return }
        guard reel.height > 1100 || reel.width > 2000 else { states[reel.id] = .skipped; return }
        states[reel.id] = .waiting
        queue.append(reel)
        pump()
    }

    private func pump() {
        guard !running, !queue.isEmpty else { return }
        running = true
        let reel = queue.removeFirst()
        let dest = ProxyMill.proxyURL(for: reel)
        Task.detached(priority: .utility) { [weak self] in
            let ok = await ProxyMill.make(reel.url, to: dest) { p in
                Task { @MainActor in self?.states[reel.id] = .making(p) }
            }
            await MainActor.run {
                guard let self else { return }
                self.states[reel.id] = ok ? .ready(dest.path) : .failed
                if ok { self.onReady?(reel.id) }
                self.running = false
                self.pump()
            }
        }
    }

    /// A 960x540 copy. The system's exporter uses the hardware video encoder, so this runs quickly
    /// and mostly off the processor.
    nonisolated static func make(_ src: URL, to dest: URL, progress: @escaping @Sendable (Double) -> Void) async -> Bool {
        // The system exporter now and then refuses the first try ("Cannot Save") while the source file
        // is still being finished; one calm retry is enough.
        if await attempt(src, to: dest, progress: progress) { return true }
        try? await Task.sleep(nanoseconds: 700_000_000)
        return await attempt(src, to: dest, progress: progress)
    }

    nonisolated private static func attempt(_ src: URL, to dest: URL, progress: @escaping @Sendable (Double) -> Void) async -> Bool {
        let tmp = dest.deletingPathExtension().appendingPathExtension("part.mov")
        try? FileManager.default.removeItem(at: tmp)
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: src), presetName: AVAssetExportPreset960x540) else { return false }
        session.outputURL = tmp
        session.outputFileType = .mov
        let watcher = Task {
            while !Task.isCancelled {
                progress(Double(session.progress))
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in session.exportAsynchronously { c.resume() } }
        watcher.cancel()
        guard session.status == .completed else {
            if let e = session.error { NSLog("Lumina proxy failed: %@", e.localizedDescription) }
            try? FileManager.default.removeItem(at: tmp); return false
        }
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.moveItem(at: tmp, to: dest) } catch { return false }
        return true
    }
}

/// Small pictures of each reel for the bin and the strips.
@MainActor
enum ReelPosters {
    private static var made: [UUID: NSImage] = [:]
    private static var pending: Set<UUID> = []

    static func poster(_ reel: Reel, ready: @escaping () -> Void) -> NSImage? {
        if let p = made[reel.id] { return p }
        guard !pending.contains(reel.id) else { return nil }
        pending.insert(reel.id)
        Task {
            var image: NSImage?
            switch reel.sort {
            case .still:
                if let src = CGImageSourceCreateWithURL(reel.url as CFURL, nil),
                   let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 320,
                                                                         kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) {
                    image = NSImage(cgImage: cg, size: .zero)
                }
            case .moving:
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: reel.url))
                g.appliesPreferredTrackTransform = true
                g.maximumSize = CGSize(width: 320, height: 320)
                if let cg = try? await g.image(at: CMTime(seconds: min(1, reel.seconds / 3), preferredTimescale: 600)).image {
                    image = NSImage(cgImage: cg, size: .zero)
                }
            case .sound:
                image = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
            }
            made[reel.id] = image
            pending.remove(reel.id)
            ready()
        }
        return nil
    }
}
