@preconcurrency import AVFoundation
import CoreImage
import AppKit

// Rendering: Lumina's own compositor draws every frame. For each picture lane, bottom to top, it finds
// the strip under the current frame, takes that strip's source picture, stands it upright, fits it to
// the frame, applies the strip's look (distortions, zoom, position, opacity) and lays it over what's
// below. Looks are read live from Knobs on every frame, so moving a slider changes the picture without
// rebuilding anything.

// MARK: - Distortions

enum WarpKind: String, Codable, CaseIterable, Identifiable {
    case twirl, bulge, pinch, liquid, kaleido, glitch, pixel, mirror, vhs, heat, zoomPulse, outline, stretch, shake
    var id: String { rawValue }
    var label: String {
        switch self {
        case .twirl: return "Twirl"
        case .bulge: return "Bulge"
        case .pinch: return "Pinch"
        case .liquid: return "Liquid melt"
        case .kaleido: return "Kaleidoscope"
        case .glitch: return "Glitch"
        case .pixel: return "Pixel blocks"
        case .mirror: return "Mirror"
        case .vhs: return "Worn tape"
        case .heat: return "Heat vision"
        case .zoomPulse: return "Zoom pulse"
        case .outline: return "Neon outline"
        case .stretch: return "Stretch"
        case .shake: return "Camera shake"
        }
    }
}

enum Warps {
    /// A cheap, repeatable "random" number in 0..<1 from a frame number and a salt.
    static func noise(_ frame: Int, _ salt: Int) -> Double {
        var x = UInt64(bitPattern: Int64(frame &* 73856093 ^ salt &* 19349663))
        x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }

    private static func f(_ name: String, _ img: CIImage, _ p: [String: Any]) -> CIImage {
        img.applyingFilter(name, parameters: p)
    }

    /// One distortion at strength `a` (0...1) on a frame-sized picture. `t` is the frame number.
    static func apply(_ kind: WarpKind, _ a: Double, to img: CIImage, frame t: Int, canvas: CGRect) -> CIImage {
        guard a > 0.001 else { return img }
        let c = CIVector(x: canvas.midX, y: canvas.midY)
        let r = min(canvas.width, canvas.height)
        let edge = img.clampedToExtent()
        var out: CIImage
        switch kind {
        case .twirl:
            out = f("CITwirlDistortion", edge, [kCIInputCenterKey: c, kCIInputRadiusKey: r * 0.6, kCIInputAngleKey: a * 3 * .pi])
        case .bulge:
            out = f("CIBumpDistortion", edge, [kCIInputCenterKey: c, kCIInputRadiusKey: r * 0.55, kCIInputScaleKey: a])
        case .pinch:
            out = f("CIBumpDistortion", edge, [kCIInputCenterKey: c, kCIInputRadiusKey: r * 0.6, kCIInputScaleKey: -a * 0.9])
        case .liquid:
            // A soft noise field that drifts a little every frame pushes the pixels around.
            let field = CIImage(cgImage: Warps.noiseTile).clampedToExtent()
                .transformed(by: CGAffineTransform(scaleX: 6, y: 6).translatedBy(x: Double(t) * 0.6, y: Double(t) * 0.35))
                .applyingGaussianBlur(sigma: 6)
            out = f("CIDisplacementDistortion", edge, ["inputDisplacementImage": field, kCIInputScaleKey: a * 140])
        case .kaleido:
            out = f("CIKaleidoscope", edge, ["inputCount": 6, kCIInputCenterKey: c, kCIInputAngleKey: Double(t) * 0.01 * a])
        case .glitch:
            out = glitch(img, a, t, canvas)
        case .pixel:
            out = f("CIPixellate", img, [kCIInputCenterKey: c, kCIInputScaleKey: max(1, a * 70)])
        case .mirror:
            let half = CGRect(x: canvas.minX, y: canvas.minY, width: canvas.width / 2, height: canvas.height)
            let left = img.cropped(to: half)
            let flipped = left.transformed(by: CGAffineTransform(translationX: canvas.minX * 2 + canvas.width, y: 0).scaledBy(x: -1, y: 1))
            out = a > 0.5 ? flipped.composited(over: left) : flipped.composited(over: img)
        case .vhs:
            out = vhs(img, a, t, canvas)
        case .heat:
            let hot = img.applyingFilter("CIThermal")
            out = fade(hot, a).composited(over: img)
        case .zoomPulse:
            let beat = 0.5 + 0.5 * sin(Double(t) * 0.4)
            out = f("CIZoomBlur", edge, [kCIInputCenterKey: c, kCIInputAmountKey: a * 40 * beat])
        case .outline:
            let lines = img.applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: a * 12])
            out = lines.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: img.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -a * 2])])
        case .stretch:
            let s = 1 + a * 0.8
            out = edge.transformed(by: CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: s, y: 1 / (1 + a * 0.2)).translatedBy(x: -c.x, y: -c.y))
        case .shake:
            let dx = (noise(t, 1) - 0.5) * a * 60, dy = (noise(t, 2) - 0.5) * a * 60, rot = (noise(t, 3) - 0.5) * a * 0.08
            let tr = CGAffineTransform(translationX: c.x + dx, y: c.y + dy).rotated(by: rot).scaledBy(x: 1 + a * 0.08, y: 1 + a * 0.08).translatedBy(x: -c.x, y: -c.y)
            out = edge.transformed(by: tr)
        }
        return out.cropped(to: canvas)
    }

    static func fade(_ img: CIImage, _ a: Double) -> CIImage {
        img.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(a))])
    }

    private static func channel(_ img: CIImage, r: CGFloat, g: CGFloat, b: CGFloat) -> CIImage {
        img.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
    }

    /// Glitch: the colour channels pull apart, and a few horizontal bands jump sideways, re-chosen every
    /// few frames so it stutters rather than flickers.
    private static func glitch(_ img: CIImage, _ a: Double, _ t: Int, _ canvas: CGRect) -> CIImage {
        let pull = a * 26 * (0.4 + 0.6 * noise(t / 2, 9))
        let red = channel(img, r: 1, g: 0, b: 0).transformed(by: CGAffineTransform(translationX: pull, y: 0))
        let green = channel(img, r: 0, g: 1, b: 0)
        let blue = channel(img, r: 0, g: 0, b: 1).transformed(by: CGAffineTransform(translationX: -pull, y: 0))
        var out = red.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: green])
            .applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: blue])
            .cropped(to: canvas)
        let beat = t / 3
        for band in 0..<Int(2 + a * 5) {
            let h = canvas.height * (0.02 + 0.08 * noise(beat, band * 7 + 1))
            let y = canvas.minY + canvas.height * noise(beat, band * 7 + 2)
            let shift = (noise(beat, band * 7 + 3) - 0.5) * a * canvas.width * 0.15
            let strip = out.cropped(to: CGRect(x: canvas.minX, y: y, width: canvas.width, height: h))
                .transformed(by: CGAffineTransform(translationX: shift, y: 0))
            out = strip.composited(over: out)
        }
        return out
    }

    /// Worn tape: soft colour bleed, a wobble that rolls down the picture, scan lines and grain.
    private static func vhs(_ img: CIImage, _ a: Double, _ t: Int, _ canvas: CGRect) -> CIImage {
        let bleed = channel(img, r: 1, g: 0, b: 0).transformed(by: CGAffineTransform(translationX: a * 6, y: 0))
            .applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: channel(img, r: 0, g: 1, b: 1)])
        let soft = bleed.applyingGaussianBlur(sigma: a * 1.5).cropped(to: canvas)
        let roll = canvas.minY + canvas.height * (1 - Double(t % 90) / 90)
        let wobble = soft.cropped(to: CGRect(x: canvas.minX, y: roll, width: canvas.width, height: canvas.height * 0.06))
            .transformed(by: CGAffineTransform(translationX: a * 14, y: 0))
        let lines = CIImage(cgImage: Warps.lineTile).clampedToExtent().cropped(to: canvas)
        let grain = CIImage(cgImage: Warps.noiseTile).clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: Double(t % 7) * 13, y: Double(t % 5) * 17)).cropped(to: canvas)
        return fade(grain, a * 0.18).composited(over: fade(lines, a * 0.5).composited(over: wobble.composited(over: soft)))
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 - a * 0.3, kCIInputContrastKey: 1 + a * 0.1])
    }

    /// Grey noise, made once.
    static let noiseTile: CGImage = {
        let n = 128
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) {
            let v = UInt8(noise(i, 77) * 255)
            bytes[i * 4] = v; bytes[i * 4 + 1] = v; bytes[i * 4 + 2] = v; bytes[i * 4 + 3] = 255
        }
        let ctx = CGContext(data: &bytes, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }()

    /// Dark horizontal lines every third row, made once.
    static let lineTile: CGImage = {
        let ctx = CGContext(data: nil, width: 4, height: 3, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.9))
        ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 1))
        return ctx.makeImage()!
    }()
}

// MARK: - Live looks

/// The looks the compositor reads on every frame. The editor writes here as you drag a slider; the
/// compositor's own thread reads it. A lock keeps the two from tearing.
final class Knobs: @unchecked Sendable {
    private let lock = NSLock()
    private var looks: [UUID: StripLook] = [:]

    func set(_ all: [UUID: StripLook]) { lock.lock(); looks = all; lock.unlock() }
    func look(_ id: UUID) -> StripLook? { lock.lock(); defer { lock.unlock() }; return looks[id] }
}

// MARK: - What the compositor needs to know

struct PlanStrip {
    let id: UUID
    let at: Int
    let end: Int
    let still: URL?
    let upright: CGImagePropertyOrientation
}

struct PlanLayer {
    let trackID: CMPersistentTrackID
    let strips: [PlanStrip]
}

final class Plan: @unchecked Sendable {
    let rate: Int
    /// The size of the frames handed to the compositor (smaller than the project for previews).
    let size: CGSize
    /// The project's size: looks' positions are measured against it, so a preview matches the export.
    let projectSize: CGSize
    let layers: [PlanLayer]
    let knobs: Knobs

    init(rate: Int, size: CGSize, projectSize: CGSize, layers: [PlanLayer], knobs: Knobs) {
        self.rate = rate; self.size = size; self.projectSize = projectSize; self.layers = layers; self.knobs = knobs
    }

    /// Which frame a composition time is: the frame whose start is at or before it.
    func frame(_ t: CMTime) -> Int {
        Int((Double(t.value) * Double(rate) / Double(t.timescale) + 1e-6).rounded(.down))
    }
}

final class LuminaInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let plan: Plan

    init(range: CMTimeRange, plan: Plan) {
        timeRange = range
        self.plan = plan
        let ids = plan.layers.map(\.trackID).filter { $0 != kCMPersistentTrackID_Invalid }
        requiredSourceTrackIDs = ids.isEmpty ? nil : ids.map { NSNumber(value: $0) }
    }
}

// MARK: - The compositor

final class LuminaCompositor: NSObject, AVVideoCompositing {
    private static let pixels: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
    let sourcePixelBufferAttributes: [String: Any]? = LuminaCompositor.pixels
    let requiredPixelBufferAttributesForRenderContext: [String: Any] = LuminaCompositor.pixels
    private let ci = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
    private let queue = DispatchQueue(label: "lumina.compositor", qos: .userInteractive)

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    func cancelAllPendingVideoCompositionRequests() {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async { [ci] in
            guard let ins = request.videoCompositionInstruction as? LuminaInstruction,
                  let out = request.renderContext.newPixelBuffer() else {
                request.finish(with: NSError(domain: "Lumina", code: 1)); return
            }
            let image = LuminaCompositor.frame(ins.plan, at: ins.plan.frame(request.compositionTime)) { request.sourceFrame(byTrackID: $0) }
            ci.render(image, to: out, bounds: CGRect(origin: .zero, size: ins.plan.size), colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            request.finish(withComposedVideoFrame: out)
        }
    }

    /// One finished frame. `source` hands over the decoded picture of a lane's track at this time.
    static func frame(_ plan: Plan, at f: Int, source: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let canvas = CGRect(origin: .zero, size: plan.size)
        let unit = plan.size.width / max(plan.projectSize.width, 1)     // preview pixels per project pixel
        var picture = CIImage(color: .black).cropped(to: canvas)
        for layer in plan.layers {
            guard let s = layer.strips.first(where: { f >= $0.at && f < $0.end }) else { continue }
            var img: CIImage
            if let still = s.still { guard let i = Stills.image(still) else { continue }; img = i }
            else {
                guard layer.trackID != kCMPersistentTrackID_Invalid, let buf = source(layer.trackID) else { continue }
                img = CIImage(cvPixelBuffer: buf)
            }
            img = img.oriented(s.upright)
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
            let look = plan.knobs.look(s.id) ?? StripLook()
            // Fit inside the frame, then the look's zoom and position (measured in project pixels).
            let fit = min(canvas.width / img.extent.width, canvas.height / img.extent.height) * look.zoom
            let w = img.extent.width * fit, h = img.extent.height * fit
            img = img.transformed(by: CGAffineTransform(scaleX: fit, y: fit))
            img = img.transformed(by: CGAffineTransform(translationX: (canvas.width - w) / 2 + look.shiftX * unit,
                                                        y: (canvas.height - h) / 2 - look.shiftY * unit))
            // Sit the layer on a transparent full-frame sheet first, so distortions that reach past its
            // edges pull in transparency rather than smearing its border pixels across the frame.
            // Each distortion centres on the layer's own box (a small picture-in-picture twirls around its
            // own middle and stays in its corner), and is kept inside that box.
            let box = img.extent.intersection(canvas)
            if !look.warps.isEmpty, !box.isEmpty {
                img = img.cropped(to: box).composited(over: CIImage(color: .clear).cropped(to: box))
                let progress = Double(f - s.at) / Double(max(1, s.end - s.at - 1))
                for warp in look.warps {
                    img = Warps.apply(warp.kind, warp.amount(atProgress: progress), to: img, frame: f, canvas: box)
                }
            }
            if look.opacity < 0.999 { img = Warps.fade(img, look.opacity) }
            picture = img.cropped(to: canvas).composited(over: picture)
        }
        return picture
    }
}

/// Still pictures, decoded once and kept while they're in use.
enum Stills {
    private static let lock = NSLock()
    private static var cache: [URL: CIImage] = [:]
    static func image(_ url: URL) -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        if let i = cache[url] { return i }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                    kCGImageSourceThumbnailMaxPixelSize: 2560,
                                                                    kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        let i = CIImage(cgImage: cg)
        if cache.count > 8 { cache.removeAll() }
        cache[url] = i
        return i
    }
}

// MARK: - Turning a cut into something AVFoundation can play or export

struct Built {
    let asset: AVMutableComposition
    let video: AVMutableVideoComposition
    let audio: AVMutableAudioMix
    let plan: Plan
}

enum Assembler {
    static func upright(_ t: CGAffineTransform) -> CGImagePropertyOrientation {
        let deg = Int((atan2(t.b, t.a) * 180 / .pi).rounded())
        switch deg {
        case 90: return .right
        case -90, 270: return .left
        case 180, -180: return .down
        default: return .up
        }
    }

    /// Builds playback (with proxies where `proxies` has them) or export (originals, `proxies` empty).
    static func build(_ cut: Cut, proxies: [UUID: String], renderSize: CGSize, knobs: Knobs) async -> Built? {
        let length = cut.length
        guard length > 0 else { return nil }
        let rate = Int32(cut.rate)
        func time(_ f: Int) -> CMTime { CMTime(value: CMTimeValue(f), timescale: rate) }
        let comp = AVMutableComposition()
        var layers: [PlanLayer] = []
        var mixes: [AVMutableAudioMixInputParameters] = []

        // A track that is empty for the whole length makes the composition last as long as the cut,
        // even when the last thing on it is a still picture.
        if let spine = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            spine.insertEmptyTimeRange(CMTimeRange(start: .zero, duration: time(length)))
        }

        for lane in cut.lanes.reversed() {                       // bottom lane first
            let video = lane.sound ? nil : comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            let sound = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            var planStrips: [PlanStrip] = []
            var anyMoving = false
            for s in lane.strips {
                guard let reel = cut.reel(s.reel) else { continue }
                if reel.sort == .still {
                    if !lane.hidden { planStrips.append(PlanStrip(id: s.id, at: s.at, end: s.end, still: reel.url, upright: .up)) }
                    continue
                }
                let url = proxies[reel.id].map { URL(fileURLWithPath: $0) } ?? reel.url
                guard let opened = await AssetShelf.shared.open(url) else { continue }
                // Clamp to what the file really holds: a proxy can be a frame shorter than its original.
                let srcStart = time(s.from)
                let avail = CMTimeSubtract(opened.duration, srcStart)
                guard avail > .zero else { continue }
                let range = CMTimeRange(start: srcStart, duration: CMTimeMinimum(time(s.span), avail))
                if let video, let vt = opened.video {
                    try? video.insertTimeRange(range, of: vt, at: time(s.at))
                    anyMoving = true
                    if !lane.hidden { planStrips.append(PlanStrip(id: s.id, at: s.at, end: s.end, still: nil, upright: upright(opened.transform))) }
                }
                if let sound, let at = opened.audio { try? sound.insertTimeRange(range, of: at, at: time(s.at)) }
            }
            if let sound {
                let p = AVMutableAudioMixInputParameters(track: sound)
                p.setVolume(lane.muted ? 0 : 1, at: .zero)
                mixes.append(p)
            }
            if !lane.sound {
                layers.append(PlanLayer(trackID: anyMoving ? (video?.trackID ?? kCMPersistentTrackID_Invalid) : kCMPersistentTrackID_Invalid, strips: planStrips))
            }
        }

        // Tracks that ended up with nothing on them (a lane of stills, a silent lane) are dropped: the
        // exporter refuses compositions with empty sound tracks.
        for t in comp.tracks where t.mediaType == .audio && t.segments.allSatisfy({ $0.isEmpty }) { comp.removeTrack(t) }

        let plan = Plan(rate: cut.rate, size: renderSize, projectSize: CGSize(width: cut.width, height: cut.height), layers: layers, knobs: knobs)
        let vc = AVMutableVideoComposition()
        vc.customVideoCompositorClass = LuminaCompositor.self
        vc.frameDuration = CMTime(value: 1, timescale: rate)
        vc.renderSize = renderSize
        vc.instructions = [LuminaInstruction(range: CMTimeRange(start: .zero, duration: time(length)), plan: plan)]
        let mix = AVMutableAudioMix()
        mix.inputParameters = mixes
        return Built(asset: comp, video: vc, audio: mix, plan: plan)
    }
}

// MARK: - Export

enum ExportKind: String, CaseIterable, Identifiable {
    case hevc4K = "4K HEVC", h264_4K = "4K H.264", hevc1080 = "1080p HEVC", h264_1080 = "1080p H.264", h264_720 = "720p H.264"
    var id: String { rawValue }
    var preset: String {
        switch self {
        case .hevc4K: return AVAssetExportPresetHEVC3840x2160
        case .h264_4K: return AVAssetExportPreset3840x2160
        case .hevc1080: return AVAssetExportPresetHEVC1920x1080
        case .h264_1080: return AVAssetExportPreset1920x1080
        case .h264_720: return AVAssetExportPreset1280x720
        }
    }
    var lines: CGFloat {
        switch self { case .hevc4K, .h264_4K: return 2160; case .hevc1080, .h264_1080: return 1080; case .h264_720: return 720 }
    }
}

enum Exporter {
    /// Exports from the original files (never the proxies), drawn by the same compositor as the
    /// preview. The system exporter encodes on the Mac's hardware video encoder.
    static func run(_ cut: Cut, kind: ExportKind, to url: URL, knobs: Knobs, progress: @escaping @Sendable (Double) -> Void) async -> String? {
        let h = min(kind.lines, CGFloat(cut.height))
        let size = CGSize(width: (CGFloat(cut.width) * h / CGFloat(cut.height) / 2).rounded() * 2, height: h)
        guard let built = await Assembler.build(cut, proxies: [:], renderSize: size, knobs: knobs) else { return "There's nothing on the timeline to export." }
        guard let session = AVAssetExportSession(asset: built.asset, presetName: kind.preset) else { return "This Mac can't export \(kind.rawValue)." }
        try? FileManager.default.removeItem(at: url)
        session.outputURL = url
        session.outputFileType = .mov
        session.videoComposition = built.video
        session.audioMix = built.audio
        let watcher = Task {
            while !Task.isCancelled { progress(Double(session.progress)); try? await Task.sleep(nanoseconds: 300_000_000) }
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in session.exportAsynchronously { c.resume() } }
        watcher.cancel()
        progress(1)
        if session.status != .completed, let e = session.error as NSError? {
            let under = (e.userInfo[NSUnderlyingErrorKey] as? NSError).map { " (\($0.domain) \($0.code))" } ?? ""
            return e.localizedDescription + under
        }
        return session.status == .completed ? nil : "Export didn't finish."
    }
}
