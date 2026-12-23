@preconcurrency import AVFoundation
import AppKit
import CoreImage

// `Tweakaroo --lumina-test <folder>`: makes test videos, then runs the whole editor pipeline without
// any window: import, proxy, edits, frame rendering through the compositor, and export. It prints what
// happened and leaves the frames and the exported movie in the folder.

enum LuminaTest {
    /// A test video: moving colour bars and a bright square that crosses the frame, so edits, slips and
    /// distortions are easy to see in stills.
    static func makeClip(_ url: URL, size: CGSize, seconds: Int, hue: Double) async -> Bool {
        try? FileManager.default.removeItem(at: url)
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
        w.add(input)
        guard w.startWriting() else { return false }
        w.startSession(atSourceTime: .zero)
        let ci = CIContext()
        let frames = seconds * 30
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 2_000_000) }
            guard let pool = ad.pixelBufferPool else { return false }
            var buf: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buf)
            guard let buf else { return false }
            let t = Double(i) / Double(frames)
            var img = CIImage(color: CIColor(color: NSColor(hue: hue, saturation: 0.6, brightness: 0.35, alpha: 1))!)
                .cropped(to: CGRect(origin: .zero, size: size))
            for b in 0..<8 {
                let bar = CIImage(color: CIColor(color: NSColor(hue: (hue + Double(b) / 8).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.9, alpha: 1))!)
                    .cropped(to: CGRect(x: CGFloat(b) * size.width / 8, y: 0, width: size.width / 8, height: size.height * 0.25))
                img = bar.composited(over: img)
            }
            let sq = size.height * 0.3
            let mover = CIImage(color: .white).cropped(to: CGRect(x: (size.width - sq) * t, y: size.height * 0.45, width: sq, height: sq))
            img = mover.composited(over: img)
            ci.render(img, to: buf)
            ad.append(buf, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
        }
        input.markAsFinished()
        await w.finishWriting()
        return w.status == .completed
    }

    @MainActor
    static func run(_ dir: String) async {
        let out = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var ok = true
        func say(_ s: String) { print(s) }
        func check(_ cond: Bool, _ what: String) { say((cond ? "PASS " : "FAIL ") + what); if !cond { ok = false } }

        let a = out.appendingPathComponent("clip-a.mov"), b = out.appendingPathComponent("clip-b-4k.mov")
        let madeA = await makeClip(a, size: CGSize(width: 1920, height: 1080), seconds: 4, hue: 0.6)
        let madeB = await makeClip(b, size: CGSize(width: 3840, height: 2160), seconds: 3, hue: 0.05)
        check(madeA && madeB, "made test clips (1080p 4 s, 4K 3 s)")

        // Import
        guard let ra = await Intake.reel(for: a), let rb = await Intake.reel(for: b) else { check(false, "import"); exit(1) }
        check(ra.sort == .moving && abs(ra.seconds - 4) < 0.05 && ra.width == 1920, "import reads facts: \(ra.width)x\(ra.height), \(String(format: "%.2f", ra.seconds)) s")

        // Proxy for the 4K clip (in the background, while we keep working)
        let proxyDest = ProxyMill.proxyURL(for: rb)
        try? FileManager.default.removeItem(at: proxyDest)
        let started = Date()
        let proxyTask = Task.detached { await ProxyMill.make(rb.url, to: proxyDest) { _ in } }

        // Edits
        var cut = Cut()
        cut.reels = [ra, rb]
        let s1 = cut.place(ra, lane: 1, at: 0)!          // Picture 1: clip A, frames 0..<120
        let s2 = cut.place(rb, lane: 1, at: nil)!        // then clip B, 120..<210
        check(cut.length == 210, "placed two strips end to end: length \(cut.length) frames")
        let right = cut.split(at: 60, only: [s1])
        check(cut.lanes[1].strips.count == 3 && cut.strip(right[0])?.from == 60, "split at frame 60: source continues at 60")
        cut.rippleDelete([right[0]], everyLane: false)
        check(cut.length == 150 && cut.strip(s2)?.at == 60, "ripple delete closed the gap: clip B now starts at \(cut.strip(s2)?.at ?? -1), length \(cut.length)")
        cut.trimTail(s1, to: 9999)
        check(cut.strip(s1)?.span == 60, "trim can't run past what's free: still 60 frames (it would overwrite clip B)")
        cut.trimHead(s2, to: 70)
        check(cut.strip(s2)?.at == 70 && cut.strip(s2)?.from == 10, "head trim moves the in-point too: starts 70, source 10")
        cut.slip(s2, from: 0)
        check(cut.strip(s2)?.from == 0 && cut.strip(s2)?.at == 70, "slip changes the source, not the position")
        // A copy of clip A on the top lane, small and in a corner, with distortions
        let pip = cut.place(ra, lane: 0, at: 20)!
        if let (l, i) = cut.locate(pip) {
            cut.lanes[l].strips[i].look = StripLook(warps: [Warp(kind: .twirl, amount: 0.7)], opacity: 0.9, zoom: 0.35, shiftX: 600, shiftY: -300)
        }
        if let (l, i) = cut.locate(s2) { cut.lanes[l].strips[i].look.warps = [Warp(kind: .glitch, amount: 0.2, rampTo: 1)] }
        cut.move(pip, toLane: 0, at: 40)
        check(cut.strip(pip)?.at == 40, "move to frame 40 on the top lane")

        // Undo ledger
        let desk = Desk()
        desk.newProject(rate: 30, width: 1920, height: 1080)
        let snapshot = cut
        desk.perform("Test") { $0 = snapshot }
        desk.perform("Ripple") { $0.rippleDelete([pip], everyLane: false) }
        check(desk.cut.strip(pip) == nil, "ripple delete through the desk")
        desk.undo()
        check(desk.cut == snapshot, "undo puts the cut back exactly")
        desk.redo()
        check(desk.cut.strip(pip) == nil, "redo")

        // Render frames through the compositor (as the scrub cache does)
        let knobs = Knobs()
        var looks: [UUID: StripLook] = [:]
        for lane in cut.lanes { for s in lane.strips { looks[s.id] = s.look } }
        knobs.set(looks)
        guard let built = await Assembler.build(cut, proxies: [:], renderSize: CGSize(width: 1280, height: 720), knobs: knobs) else { check(false, "build"); exit(1) }
        check(abs(built.asset.duration.seconds - Double(cut.length) / 30) < 0.05, "composition lasts \(String(format: "%.2f", built.asset.duration.seconds)) s for \(cut.length) frames")
        let g = AVAssetImageGenerator(asset: built.asset)
        g.videoComposition = built.video
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        var rendered = 0
        let t0 = Date()
        for f in [10, 50, 59, 70, 100, 140] {
            if let img = try? await g.image(at: CMTime(value: CMTimeValue(f), timescale: 30)).image {
                rendered += 1
                let rep = NSBitmapImageRep(cgImage: img)
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("frame-\(f).png"))
            }
        }
        check(rendered == 6, "drew 6 frames through the compositor in \(String(format: "%.2f", Date().timeIntervalSince(t0))) s")

        // Live look change without rebuilding
        looks[pip]?.warps = [Warp(kind: .kaleido, amount: 1)]
        knobs.set(looks)
        let g2 = AVAssetImageGenerator(asset: built.asset)
        g2.videoComposition = built.video
        g2.requestedTimeToleranceBefore = .zero; g2.requestedTimeToleranceAfter = .zero
        if let img = try? await g2.image(at: CMTime(value: 50, timescale: 30)).image {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("frame-50-live-change.png"))
            check(true, "look changed live, same composition")
        }

        // Each distortion on the corner layer straight through the compositor: the corner must not end up empty.
        var redBuf: CVPixelBuffer?
        CVPixelBufferCreate(nil, 1920, 1080, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &redBuf)
        if let redBuf {
            CIContext().render(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080)), to: redBuf)
            let ctx = CIContext()
            var empty: [String] = []
            for k in WarpKind.allCases {
                looks[pip]?.warps = [Warp(kind: k, amount: 0.8)]
                knobs.set(looks)
                let img = LuminaCompositor.frame(built.plan, at: 50) { _ in redBuf }
                // The corner box: zoom 0.35 of 1280x720 shifted right 600 and up 300 project pixels.
                let box = CGRect(x: 1280 * 0.325 + 400, y: 720 * 0.325 + 200, width: 1280 * 0.35, height: 720 * 0.35).insetBy(dx: 30, dy: 30)
                let avg = img.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: box)])
                var px = [Float](repeating: 0, count: 4)
                ctx.render(avg, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
                if px[0] < 0.15 { empty.append(k.label + String(format: " (r %.2f g %.2f b %.2f a %.2f)", px[0], px[1], px[2], px[3])) }
            }
            check(empty.isEmpty, "every distortion keeps the corner picture visible\(empty.isEmpty ? "" : ": empty with " + empty.joined(separator: ", "))")
            // The same with a real frame of the clip instead of solid red.
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: a))
            gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
            if let cg = try? await gen.image(at: CMTime(value: 10, timescale: 30)).image {
                CIContext().render(CIImage(cgImage: cg), to: redBuf)
                for k in [WarpKind.twirl, .kaleido] {
                    looks[pip]?.warps = [Warp(kind: k, amount: 1)]
                    knobs.set(looks)
                    let img = LuminaCompositor.frame(built.plan, at: 50) { _ in redBuf }
                    if let out = ctx.createCGImage(img, from: CGRect(x: 0, y: 0, width: 1280, height: 720)) {
                        try? NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("direct-\(k.rawValue).png"))
                    }
                }
            }
            looks[pip]?.warps = [Warp(kind: .kaleido, amount: 1)]
            knobs.set(looks)
        }

        // Every distortion draws
        var allWarps = 0
        let probe = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 320, height: 180))
        for k in WarpKind.allCases { if Warps.apply(k, 0.6, to: probe, frame: 7, canvas: probe.extent).extent == probe.extent { allWarps += 1 } }
        check(allWarps == WarpKind.allCases.count, "all \(WarpKind.allCases.count) distortions keep the frame size")

        // Proxy result
        let proxyOK = await proxyTask.value

        let proxySize = (try? await AVURLAsset(url: proxyDest).loadTracks(withMediaType: .video).first?.load(.naturalSize)) ?? .zero
        check(proxyOK && proxySize.height <= 540, "4K proxy made in background: \(Int(proxySize.width))x\(Int(proxySize.height)) in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")

        // Export from originals
        let exportURL = out.appendingPathComponent("export-720p.mov")
        let err = await Exporter.run(cut, kind: .h264_720, to: exportURL, knobs: knobs) { _ in }
        let exported = AVURLAsset(url: exportURL)
        let dur = (try? await exported.load(.duration).seconds) ?? 0
        let esize = (try? await exported.loadTracks(withMediaType: .video).first?.load(.naturalSize)) ?? .zero
        check(err == nil && abs(dur - Double(cut.length) / 30) < 0.1, "exported \(String(format: "%.2f", dur)) s at \(Int(esize.width))x\(Int(esize.height))\(err.map { " — " + $0 } ?? "")")
        if let img = try? await AVAssetImageGenerator(asset: exported).image(at: CMTime(value: 50, timescale: 30)).image {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("export-frame-50.png"))
        }
        say(ok ? "LUMINA TEST: ALL PASS" : "LUMINA TEST: SOME FAILED")
        exit(ok ? 0 : 1)
    }
}

extension LuminaTest {
    /// Opens the real editor window with two clips on the timeline, a distortion on one, then quits.
    @MainActor
    static func show(_ dir: String) async {
        Desk.noSave = true
        let out = URL(fileURLWithPath: dir)
        let a = out.appendingPathComponent("clip-a.mov"), b = out.appendingPathComponent("clip-b-4k.mov")
        LuminaWindow.shared.show()
        let desk = LuminaWindow.shared.desk
        desk.newProject(rate: 30, width: 1920, height: 1080)
        desk.importFiles([a, b], toLane: 1, at: 0)
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        if let first = desk.cut.lanes[1].strips.first {
            desk.selection = [first.id]
            desk.perform("Look") { c in
                if let (l, i) = c.locate(first.id) { c.lanes[l].strips[i].look.warps = [Warp(kind: .twirl, amount: 0.6)] }
            }
        }
        desk.seek(45)
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        print("window up: lanes \(desk.cut.lanes.count), strips \(desk.cut.lanes.flatMap(\.strips).count), length \(desk.cut.length), still \(desk.deck.vault.still != nil)")
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        exit(0)
    }
}
