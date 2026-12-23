import AppKit
@preconcurrency import ScreenCaptureKit
import SwiftUI

// Screen tile: a live picture of another monitor (or one window) in a movable, resizable frame, so a
// stream from one screen can show your second monitor and your face together. Frames arrive as
// IOSurfaces from the system and go straight onto a layer: no copying, no redrawing by Tweakaroo.

struct TileSource: Identifiable, Hashable {
    let id: String          // "display:<id>" or "window:<id>"
    let name: String
}

final class ScreenTile: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let shared = ScreenTile()
    @Published var on = false { didSet { on ? open() : shut() } }
    @Published var sourceID = UserDefaults.standard.string(forKey: "tile.source") ?? "" {
        didSet { if !AppState.ephemeral { UserDefaults.standard.set(sourceID, forKey: "tile.source") }; if on { restart() } }
    }
    @Published var sources: [TileSource] = []
    @Published var status = ""

    private var window: TileWindow?
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "tweakaroo.tile")
    private var aspect: CGFloat = 16 / 9

    /// Lists the displays and the ordinary app windows that can be shown.
    @MainActor func refreshSources() async {
        do {
            let c = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            var out: [TileSource] = []
            for (i, d) in c.displays.enumerated() {
                let main = d.displayID == CGMainDisplayID()
                out.append(TileSource(id: "display:\(d.displayID)", name: "Monitor \(i + 1)\(main ? " (main)" : "") · \(d.width)×\(d.height)"))
            }
            for w in c.windows where w.isOnScreen && w.windowLayer == 0 && w.frame.width > 200 && w.frame.height > 150 {
                guard let app = w.owningApplication, app.processID != getpid() else { continue }
                let title = (w.title ?? "").isEmpty ? app.applicationName : "\(app.applicationName) — \(w.title ?? "")"
                out.append(TileSource(id: "window:\(w.windowID)", name: String(title.prefix(60))))
            }
            sources = out
            if sourceID.isEmpty || !out.contains(where: { $0.id == sourceID }) {
                // Default: a monitor other than the main one, if there is one.
                sourceID = out.first(where: { $0.id.hasPrefix("display:") && !$0.name.contains("(main)") })?.id ?? out.first?.id ?? ""
            }
            status = ""
        } catch {
            status = "Allow screen recording for Tweakaroo in System Settings › Privacy & Security, then try again."
        }
    }

    private func open() {
        DispatchQueue.main.async {
            if self.window == nil {
                self.window = TileWindow()
                self.window?.orderFrontRegardless()
            }
            if let rect = self.waitingPlace {
                self.waitingPlace = nil
                self.window?.setFrame(rect, display: true)
            }
            self.restart()
        }
    }

    private func shut() {
        stopStream()
        DispatchQueue.main.async { self.window?.close(); self.window = nil }
    }

    /// Counts starts and stops, so a picture that was still starting when you switched the tile off
    /// (or picked another source) is recognised as stale and shut down instead of running unseen.
    private var run = 0
    private var waitingPlace: CGRect?

    private func stopStream() {
        run += 1
        if let s = stream { Task { try? await s.stopCapture() } }
        stream = nil
    }

    /// Starts (or restarts) the live picture for the chosen source.
    func restart() {
        stopStream()
        let ticket = run
        Task { @MainActor in
            if sources.isEmpty { await refreshSources() }
            guard on, ticket == run, let win = window else { return }
            do {
                let c = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                // Tweakaroo's own windows stay out of the picture (no tile inside the tile).
                let mine = c.windows.filter { $0.owningApplication?.processID == getpid() }
                let filter: SCContentFilter
                var native = CGSize(width: 1920, height: 1080)
                if sourceID.hasPrefix("window:"), let id = UInt32(sourceID.dropFirst(7)), let w = c.windows.first(where: { $0.windowID == id }) {
                    filter = SCContentFilter(desktopIndependentWindow: w)
                    native = w.frame.size
                } else {
                    let id = UInt32(sourceID.dropFirst(8))
                    guard let d = c.displays.first(where: { $0.displayID == id }) ?? c.displays.first else { return }
                    filter = SCContentFilter(display: d, excludingWindows: mine)
                    native = CGSize(width: d.width, height: d.height)
                }
                aspect = max(0.3, native.width / max(native.height, 1))
                win.setAspect(aspect)
                let cfg = SCStreamConfiguration()
                // Drawn at the tile's size (up to 1920 wide), not the source's: far less to capture and move.
                let scale = NSScreen.main?.backingScaleFactor ?? 2
                let w = min(1920, max(320, win.frame.width * scale))
                cfg.width = Int(w); cfg.height = Int(w / aspect)
                let hz = Double(min(Perf.effective.fps.hz ?? 30, 30))
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(hz))
                cfg.showsCursor = true
                cfg.queueDepth = 4
                cfg.pixelFormat = kCVPixelFormatType_32BGRA
                let s = SCStream(filter: filter, configuration: cfg, delegate: self)
                try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await s.startCapture()
                guard ticket == run, on else {
                    try? await s.stopCapture()       // no longer wanted: it was switched off or restarted meanwhile
                    return
                }
                stream = s
                status = ""
            } catch {
                if ticket == run { status = "Couldn't show that screen. Allow screen recording for Tweakaroo in System Settings › Privacy & Security." }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let buf = CMSampleBufferGetImageBuffer(sample),
              let surface = CVPixelBufferGetIOSurface(buf)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async { self.window?.show(surface) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.status = "The screen picture stopped: \(error.localizedDescription)" }
    }

    /// Places the tile (used by the Screen + face template), in screen coordinates.
    func place(_ rect: CGRect) {
        DispatchQueue.main.async {
            if self.window == nil {
                self.waitingPlace = rect             // the window is made a moment after switching on
                self.on = true
            } else {
                self.window?.setFrame(rect, display: true)
            }
        }
    }

    var frame: CGRect? { window?.frame }
}

final class TileWindow: NSPanel {
    private let picture = CALayer()
    private let border = CALayer()
    private var aspect: CGFloat = 16 / 9

    init() {
        let v = NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let w: CGFloat = 640
        super.init(contentRect: CGRect(x: v.minX + 40, y: v.maxY - 400, width: w, height: w * 9 / 16),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let root = NSView(frame: CGRect(origin: .zero, size: frame.size))
        root.wantsLayer = true
        root.layer?.cornerRadius = 12
        root.layer?.masksToBounds = true
        root.layer?.backgroundColor = CGColor(gray: 0.05, alpha: 1)
        picture.contentsGravity = .resizeAspect
        picture.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        picture.frame = root.bounds
        root.layer?.addSublayer(picture)
        border.frame = root.bounds
        border.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        border.cornerRadius = 12
        restyle()
        root.layer?.addSublayer(border)
        contentView = root
        setFrameAutosaveName("TweakarooScreenTile")
        let grip = ResizeGrip.attach(to: self)
        grip.constrain = { [weak self] p in
            let a = self?.aspect ?? 16 / 9
            let w = max(240, min(2400, max(p.width, p.height * a)))
            return CGSize(width: w.rounded(), height: (w / a).rounded())
        }
        grip.finished = { _ in ScreenTile.shared.restart() }   // re-capture at the new size
    }

    override var canBecomeKey: Bool { false }

    /// The border takes the theme's colour.
    func restyle() {
        border.borderColor = AppState.shared.fx.colorA.cg(0.9)
        border.borderWidth = 3
    }

    func setAspect(_ a: CGFloat) {
        aspect = a
        let f = frame
        let h = (f.width / a).rounded()
        if abs(h - f.height) > 1 { setFrame(CGRect(x: f.minX, y: f.maxY - h, width: f.width, height: h), display: true) }
    }

    func show(_ surface: IOSurfaceRef) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        picture.contents = surface
        CATransaction.commit()
    }
}
