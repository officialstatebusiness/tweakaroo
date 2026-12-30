import AppKit
@preconcurrency import AVFoundation
import CoreImage
import ScreenCaptureKit
import SwiftUI
import Vision

// Studio: the pieces of a streaming setup, drawn as windows on your screen so any recorder or
// streaming app that captures the screen picks them up exactly as you see them.
//   • Camera: cropped, zoomed, shaped and framed in the current skin; optional background blur or swap.
//   • Chat: a column or pop-up bubbles fed by a chat server you name, or typed in here.
//   • Recorder: the whole screen (with the camera and chat on it) to a movie, with system sound and mic.

enum CamShape: String, Codable, Option { case circle = "Circle", rounded = "Rounded", square = "Square", hex = "Hexagon", wide = "Wide 16:9" }
enum CamBackground: String, Codable, Option { case none = "As is", blur = "Blur", theme = "Theme colours", dark = "Dark" }
enum ChatLayout: String, Codable, Option { case column = "Column", bubbles = "Bubbles", floating = "Just text (no box)" }
enum RecRes: String, Codable, Option { case r720 = "720p", r1080 = "1080p", r1440 = "1440p", native = "Native" }
enum RecFPS: String, Codable, Option { case f30 = "30 fps", f60 = "60 fps" }
enum RecCodec: String, Codable, Option { case h264 = "H.264", hevc = "HEVC" }

struct StudioSettings: Codable, Equatable {
    var camOn = false
    var shape = CamShape.circle
    var camSize = 260.0
    var zoom = 1.0
    var offsetX = 0.0
    var offsetY = 0.0
    var mirror = true
    var frame = true
    var background = CamBackground.none
    /// Live distortion on the camera (the same set as the Lumina editor). Empty = none.
    var camWarp = ""
    var camWarpAmount = 0.5
    var chatOn = false
    var layout = ChatLayout.column
    var chatServer = ""
    var chatChannel = ""
    var chatSource = ChatSource.none
    var chatKey = ""
    var chatWidth = 320.0
    var chatHeight = 420.0
    var chatFont = 13.0
    /// What you choose not to see in the chat (on this screen only; nobody is banned or told).
    var chatPeople: [String] = []
    var chatWords: [String] = []
    /// Seconds between two messages from the same person (0 = off).
    var chatSlow = 0.0
    /// Seconds a message waits before it shows (0 = off).
    var chatDelay = 0.0
    var chatMembersOnly = false
    var chatNotice = false
    var chatViewers = false
    var chatFolded = false
    var recRes = RecRes.r1080
    var recFPS = RecFPS.f30
    var codec = RecCodec.h264
    var systemAudio = true
    var mic = true
    var micID = ""
    var cursor = true
    /// Infinity mirror in recordings: each frame holds the last one, smaller, in its centre.
    var recMirror = false
    var recMirrorSize = 0.82
    var recMirrorFade = 0.92
    var recMirrorTurn = 0.0
    var recMirrorFrame = true

    init() {}
    init(from decoder: Decoder) throws {
        let d = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        camOn = d.value(.camOn, or: camOn); shape = d.value(.shape, or: shape); camSize = d.value(.camSize, or: camSize); zoom = d.value(.zoom, or: zoom)
        offsetX = d.value(.offsetX, or: offsetX); offsetY = d.value(.offsetY, or: offsetY); mirror = d.value(.mirror, or: mirror); frame = d.value(.frame, or: frame)
        camWarp = d.value(.camWarp, or: camWarp); camWarpAmount = d.value(.camWarpAmount, or: camWarpAmount)
        background = d.value(.background, or: background); chatOn = d.value(.chatOn, or: chatOn); layout = d.value(.layout, or: layout)
        chatServer = d.value(.chatServer, or: chatServer); chatChannel = d.value(.chatChannel, or: chatChannel)
        chatSource = d.value(.chatSource, or: chatServer.isEmpty ? .none : .custom); chatKey = d.value(.chatKey, or: chatKey)
        chatWidth = d.value(.chatWidth, or: chatWidth); chatHeight = d.value(.chatHeight, or: chatHeight); chatFont = d.value(.chatFont, or: chatFont)
        chatPeople = d.value(.chatPeople, or: chatPeople); chatWords = d.value(.chatWords, or: chatWords)
        chatSlow = d.value(.chatSlow, or: chatSlow); chatDelay = d.value(.chatDelay, or: chatDelay); chatMembersOnly = d.value(.chatMembersOnly, or: chatMembersOnly)
        chatNotice = d.value(.chatNotice, or: chatNotice); chatViewers = d.value(.chatViewers, or: chatViewers); chatFolded = d.value(.chatFolded, or: chatFolded)
        recRes = d.value(.recRes, or: recRes); recFPS = d.value(.recFPS, or: recFPS); codec = d.value(.codec, or: codec)
        systemAudio = d.value(.systemAudio, or: systemAudio); mic = d.value(.mic, or: mic); micID = d.value(.micID, or: micID); cursor = d.value(.cursor, or: cursor)
        recMirror = d.value(.recMirror, or: recMirror); recMirrorSize = d.value(.recMirrorSize, or: recMirrorSize); recMirrorFade = d.value(.recMirrorFade, or: recMirrorFade)
        recMirrorTurn = d.value(.recMirrorTurn, or: recMirrorTurn); recMirrorFrame = d.value(.recMirrorFrame, or: recMirrorFrame)
    }
}

final class Studio: ObservableObject {
    static let shared = Studio()
    private static let key = "studio.v1"

    @Published var s: StudioSettings { didSet { if s != oldValue { save(); apply(old: oldValue) } } }
    @Published var editing = false {
        didSet {
            chatWindow?.setEditing(editing); camWindow?.isMovableByWindowBackground = true
            camWindow?.setArranging(editing)
            if editing { EscapeKey.push("studio-arrange") { [weak self] in self?.editing = false } } else { EscapeKey.pop("studio-arrange") }
        }
    }
    @Published var status = ""

    var camWindow: CameraWindow?
    var chatWindow: ChatWindow?

    private init() {
        if !AppState.ephemeral, let d = UserDefaults.standard.data(forKey: Studio.key), let v = try? JSONDecoder().decode(StudioSettings.self, from: d) {
            s = v
        } else {
            s = StudioSettings()
        }
    }

    private func save() {
        guard !AppState.ephemeral, let d = try? JSONEncoder().encode(s) else { return }
        UserDefaults.standard.set(d, forKey: Studio.key)
    }

    func start() { apply(old: nil) }

    /// Re-draw frames after the theme changes.
    func themeChanged() { camWindow?.restyle(s); chatWindow?.restyle() }

    private func apply(old: StudioSettings?) {
        if s.camOn {
            if camWindow == nil {
                camWindow = CameraWindow(s)
                camWindow?.setArranging(editing)
                camWindow?.orderFrontRegardless()
            } else {
                camWindow?.restyle(s)
            }
        } else if camWindow != nil {
            camWindow?.shutdown(); camWindow = nil
        }
        if s.chatOn {
            if chatWindow == nil {
                chatWindow = ChatWindow(s)
                chatWindow?.setEditing(editing)
                chatWindow?.orderFrontRegardless()
            } else if old.map({ $0.chatWidth != s.chatWidth || $0.chatHeight != s.chatHeight || $0.chatFolded != s.chatFolded }) ?? false {
                chatWindow?.resize(s)
            }
            if let old, old.chatFolded != s.chatFolded { ChatFeed.shared.sinceFold = 0 }
            if let old, ChatRules(old) != ChatRules(s) { ChatFeed.shared.rulesChanged(s) }
            if old == nil || !old!.chatOn || old!.chatSource != s.chatSource {
                chatTyping?.cancel(); chatTyping = nil
                ChatFeed.shared.connect(s)
            } else if old!.chatServer != s.chatServer || old!.chatChannel != s.chatChannel || old!.chatKey != s.chatKey {
                // A name, an address or a key is being typed: connect once the typing has stopped,
                // not once for every letter.
                chatTyping?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.s.chatOn else { return }
                    self.chatTyping = nil
                    ChatFeed.shared.connect(self.s)
                }
                chatTyping = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
            }
            if let old, old.layout != s.layout { ChatFeed.shared.layoutChanged() }
        } else if chatWindow != nil {
            chatTyping?.cancel(); chatTyping = nil
            chatWindow?.close(); chatWindow = nil
            ChatFeed.shared.disconnect()
        }
    }

    private var chatTyping: DispatchWorkItem?
}

// MARK: - Camera

final class CameraWindow: NSPanel {
    private let view: CameraView

    init(_ s: StudioSettings) {
        let size = CameraWindow.size(s)
        let screen = NSScreen.screens.first?.visibleFrame ?? .zero
        view = CameraView(frame: CGRect(origin: .zero, size: size))
        super.init(contentRect: CGRect(x: screen.maxX - size.width - 40, y: screen.minY + 40, width: size.width, height: size.height),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = view
        setFrameAutosaveName("TweakarooCamera")
        view.configure(s)
        // Drag the corner grip (or pinch on a trackpad) to resize; the camera keeps its shape.
        let grip = ResizeGrip.attach(to: self)
        grip.constrain = { p in
            let wide = Studio.shared.s.shape == .wide
            let h = max(90, min(1400, wide ? max(p.height, p.width * 9 / 16) : max(p.width, p.height)))
            return wide ? CGSize(width: (h * 16 / 9).rounded(), height: h.rounded()) : CGSize(width: h.rounded(), height: h.rounded())
        }
        grip.finished = { size in Studio.shared.s.camSize = Double(size.height) }
    }

    static func size(_ s: StudioSettings) -> CGSize {
        s.shape == .wide ? CGSize(width: s.camSize * 16 / 9, height: s.camSize) : CGSize(width: s.camSize, height: s.camSize)
    }

    func restyle(_ s: StudioSettings) {
        let size = CameraWindow.size(s)
        if frame.size != size {
            // Grow or shrink from the top-left corner, like the grip does.
            let f = frame
            setFrame(CGRect(x: f.minX, y: f.maxY - size.height, width: size.width, height: size.height), display: true)
        }
        view.configure(s)
    }

    func shutdown() { view.stop(); badge?.removeFromSuperview(); close() }

    private var badge: NSView?

    /// While arranging: a ✕ in the corner that switches the camera off (hidden while recording).
    func setArranging(_ on: Bool) {
        badge?.removeFromSuperview(); badge = nil
        guard on, let content = contentView else { return }
        let x = ClickThroughHost(rootView: CloseX { Studio.shared.s.camOn = false })
        x.frame = CGRect(x: content.bounds.width - 92, y: content.bounds.height - 44, width: 88, height: 40)
        x.autoresizingMask = [.minXMargin, .minYMargin]
        content.addSubview(x)
        badge = x
    }
}

final class CameraView: NSView, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "tweakaroo.camera")
    private var preview: AVCaptureVideoPreviewLayer?
    private let processed = CALayer()
    private let content = CALayer()
    private let frameLayer = CALayer()
    private let shapeMask = CAShapeLayer()
    private var output: AVCaptureVideoDataOutput?
    private var settings = StudioSettings()
    /// What the camera thread needs each frame, copied under a lock whenever the settings change
    /// (the settings themselves are only touched on the main thread).
    private struct FrameLook { var background = CamBackground.none; var warp = ""; var amount = 0.0; var a = RGB(0, 0.9, 1), b = RGB(1, 0.2, 0.8) }
    private let lookLock = NSLock()
    private var lookForFrames = FrameLook()
    private func frameLook() -> FrameLook { lookLock.lock(); defer { lookLock.unlock() }; return lookForFrames }
    private let notice = CATextLayer()
    private var busy = false
    private var lastFrame = CFAbsoluteTimeGetCurrent()
    private lazy var ci = CIContext(options: [.cacheIntermediates: false])
    private let request: VNGeneratePersonSegmentationRequest = {
        let r = VNGeneratePersonSegmentationRequest()
        r.qualityLevel = .balanced
        r.outputPixelFormat = kCVPixelFormatType_OneComponent8
        return r
    }()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.addSublayer(content)
        layer?.addSublayer(frameLayer)
        content.mask = shapeMask
        content.masksToBounds = true
        content.backgroundColor = CGColor(gray: 0.05, alpha: 1)
        processed.contentsGravity = .resizeAspectFill
        startSession()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func startSession() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] ok in
            guard ok, let self else {
                DispatchQueue.main.async {
                    Studio.shared.status = "Camera access is off. Turn it on in System Settings › Privacy & Security › Camera."
                    self?.say("Camera access is off.\nSystem Settings › Privacy & Security › Camera")
                }
                return
            }
            self.queue.async {
                self.session.beginConfiguration()
                self.session.sessionPreset = .hd1280x720
                if let dev = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: dev), self.session.canAddInput(input) {
                    self.session.addInput(input)
                } else {
                    DispatchQueue.main.async { self.say("No camera found.\nPlug one in, then switch the camera off and on.") }
                }
                self.session.commitConfiguration()
                self.session.startRunning()
                DispatchQueue.main.async { self.configure(self.settings) }
            }
        }
    }

    func stop() {
        queue.async { self.session.stopRunning() }
    }

    /// Writes on the camera bubble itself why it is dark.
    private func say(_ text: String) {
        notice.string = text
        notice.fontSize = 12
        notice.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        notice.alignmentMode = .center
        notice.isWrapped = true
        notice.foregroundColor = CGColor(gray: 1, alpha: 0.85)
        notice.contentsScale = window?.backingScaleFactor ?? 2
        if notice.superlayer == nil { layer?.addSublayer(notice) }
        needsLayout = true
    }

    /// Pinch on a trackpad to make the camera bigger or smaller.
    override func magnify(with event: NSEvent) {
        let s = Studio.shared.s.camSize * (1 + Double(event.magnification))
        Studio.shared.s.camSize = min(1400, max(90, s))
    }

    override func layout() {
        super.layout()
        configure(settings)
    }

    func configure(_ s: StudioSettings) {
        let shapeChanged = (s.background != .none || !s.camWarp.isEmpty) != (settings.background != .none || !settings.camWarp.isEmpty) || preview == nil && processed.superlayer == nil
        settings = s
        let fx = AppState.shared.fx
        lookLock.lock()
        lookForFrames = FrameLook(background: s.background, warp: s.camWarp, amount: s.camWarpAmount, a: fx.colorA, b: fx.colorB)
        lookLock.unlock()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let b = bounds
        notice.frame = CGRect(x: 12, y: b.midY - 26, width: max(b.width - 24, 10), height: 52)
        let inset: CGFloat = s.frame ? 6 : 0
        let r = b.insetBy(dx: inset, dy: inset)
        content.frame = b
        shapeMask.frame = b
        shapeMask.path = CameraView.path(s.shape, r)

        // Plain preview is drawn by the system with no processing; effects use a frame-by-frame path.
        let wantsEffect = s.background != .none || !s.camWarp.isEmpty
        if shapeChanged {
            if wantsEffect {
                preview?.removeFromSuperlayer(); preview = nil
                if processed.superlayer == nil { content.addSublayer(processed) }
                attachOutput(true)
            } else {
                processed.removeFromSuperlayer()
                attachOutput(false)
                let p = AVCaptureVideoPreviewLayer(session: session)
                p.videoGravity = .resizeAspectFill
                content.addSublayer(p)
                preview = p
            }
        }
        let shown: CALayer = preview ?? processed
        shown.frame = b
        var t = CATransform3DMakeScale(CGFloat(s.zoom) * (s.mirror ? -1 : 1), CGFloat(s.zoom), 1)
        t = CATransform3DTranslate(t, CGFloat(s.offsetX) * b.width * 0.5 * (s.mirror ? -1 : 1), CGFloat(s.offsetY) * b.height * 0.5, 0)
        shown.transform = t

        frameLayer.frame = b
        frameLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        if s.frame { CameraView.drawFrame(into: frameLayer, shape: s.shape, rect: r, fx: AppState.shared.fx) }
    }

    private func attachOutput(_ on: Bool) {
        queue.async {
            self.session.beginConfiguration()
            if on, self.output == nil {
                let o = AVCaptureVideoDataOutput()
                o.alwaysDiscardsLateVideoFrames = true
                o.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                o.setSampleBufferDelegate(self, queue: self.queue)
                if self.session.canAddOutput(o) { self.session.addOutput(o); self.output = o }
            } else if !on, let o = self.output {
                self.session.removeOutput(o); self.output = nil
            }
            self.session.commitConfiguration()
        }
    }

    /// Background effects: find the person, then blend them over a blurred or themed background.
    /// Runs at the Graphics frame rate at most, and skips frames instead of queueing them.
    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CFAbsoluteTimeGetCurrent()
        let hz = Double(min(Perf.effective.fps.hz ?? 30, 30))
        guard !busy, now - lastFrame >= 1 / hz, let pixels = CMSampleBufferGetImageBuffer(sample) else { return }
        busy = true
        lastFrame = now
        defer { busy = false }
        frameCount += 1
        let look = frameLook()
        let input = CIImage(cvPixelBuffer: pixels)
        let ext = input.extent
        guard look.background != .none else {
            show(warp(input, ext, look), ext)
            return
        }
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, options: [:])
        guard (try? handler.perform([request])) != nil, let maskBuf = request.results?.first?.pixelBuffer else { return }
        var mask = CIImage(cvPixelBuffer: maskBuf)
        mask = mask.transformed(by: CGAffineTransform(scaleX: ext.width / mask.extent.width, y: ext.height / mask.extent.height))
        let back: CIImage
        switch look.background {
        case .blur: back = input.clampedToExtent().applyingGaussianBlur(sigma: 22).cropped(to: ext)
        case .theme:
            back = CIFilter(name: "CILinearGradient", parameters: [
                "inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: ext.width, y: ext.height),
                "inputColor0": CIColor(red: look.b.r * 0.5, green: look.b.g * 0.5, blue: look.b.b * 0.5),
                "inputColor1": CIColor(red: look.a.r * 0.7, green: look.a.g * 0.7, blue: look.a.b * 0.7),
            ])?.outputImage?.cropped(to: ext) ?? input
        default: back = CIImage(color: CIColor(red: 0.03, green: 0.03, blue: 0.04)).cropped(to: ext)
        }
        let out = input.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: back, kCIInputMaskImageKey: mask])
        show(warp(out, ext, look), ext)
    }

    private var frameCount = 0

    /// The live distortion, if one is chosen.
    private func warp(_ img: CIImage, _ ext: CGRect, _ look: FrameLook) -> CIImage {
        guard let kind = WarpKind(rawValue: look.warp) else { return img }
        return Warps.apply(kind, look.amount, to: img, frame: frameCount, canvas: ext)
    }

    private func show(_ out: CIImage, _ ext: CGRect) {
        guard let cg = ci.createCGImage(out, from: ext) else { return }
        DispatchQueue.main.async {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            self.processed.contents = cg
            CATransaction.commit()
        }
    }

    static func path(_ shape: CamShape, _ r: CGRect) -> CGPath {
        switch shape {
        case .circle: return CGPath(ellipseIn: r, transform: nil)
        case .rounded, .wide: return CGPath(roundedRect: r, cornerWidth: r.height * 0.16, cornerHeight: r.height * 0.16, transform: nil)
        case .square: return CGPath(rect: r, transform: nil)
        case .hex:
            let p = CGMutablePath()
            let c = CGPoint(x: r.midX, y: r.midY), rad = min(r.width, r.height) / 2
            for k in 0..<6 {
                let a = CGFloat(k) * .pi / 3
                let q = CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
                if k == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
            return p
        }
    }

    /// The frame around the camera, in the current skin.
    static func drawFrame(into host: CALayer, shape: CamShape, rect r: CGRect, fx: FX) {
        let path = CameraView.path(shape, r)
        func stroke(_ color: CGColor, _ width: CGFloat, glow: CGFloat = 0, dash: [NSNumber]? = nil, path p: CGPath? = nil) {
            let l = CAShapeLayer()
            l.path = p ?? path
            l.fillColor = nil
            l.strokeColor = color
            l.lineWidth = width
            l.lineDashPattern = dash
            if glow > 0 { l.shadowColor = color; l.shadowRadius = glow; l.shadowOpacity = 1; l.shadowOffset = .zero }
            host.addSublayer(l)
        }
        let a = fx.colorA, b = fx.colorB
        switch fx.skin {
        case .glass: stroke(CGColor(gray: 1, alpha: 0.6), 3)
        case .neon:
            stroke(a.cg(), 4, glow: 12)
            let spin = CAGradientLayer()
            spin.type = .conic
            let d = hypot(r.width, r.height)
            spin.frame = CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
            spin.startPoint = CGPoint(x: 0.5, y: 0.5); spin.endPoint = CGPoint(x: 0.5, y: 0)
            spin.colors = [a.cg(), b.cg(), a.cg(0), a.cg()]
            let anim = CABasicAnimation(keyPath: "transform.rotation.z")
            anim.fromValue = 0; anim.toValue = 2 * Double.pi; anim.duration = 4; anim.repeatCount = .infinity
            spin.addFX(anim, forKey: nil)
            let holder = CALayer(); holder.frame = host.bounds
            holder.addSublayer(spin)
            let m = CAShapeLayer(); m.path = path; m.fillColor = nil; m.strokeColor = CGColor(gray: 1, alpha: 1); m.lineWidth = 4
            holder.mask = m
            host.addSublayer(holder)
        case .phosphor:
            stroke(a.cg(), 2, glow: 6)
            let inner = CameraView.path(shape, r.insetBy(dx: 5, dy: 5))
            stroke(a.cg(0.5), 1, path: inner)
        case .y2k:
            stroke(CGColor(gray: 1, alpha: 1), 5)
            stroke(a.mix(.black, 0.4).cg(), 2)
        case .hive:
            stroke(a.cg(), 3, glow: 10)
            stroke(a.cg(0.4), 3, dash: [2, 10], path: CameraView.path(shape, r.insetBy(dx: 7, dy: 7)))
        case .tactical:
            stroke(a.cg(0.35), 1)
            let p = CGMutablePath()
            let l = min(r.width, r.height) * 0.18
            for (c, dx, dy) in [(CGPoint(x: r.minX, y: r.minY), 1.0, 1.0), (CGPoint(x: r.maxX, y: r.minY), -1.0, 1.0),
                                (CGPoint(x: r.minX, y: r.maxY), 1.0, -1.0), (CGPoint(x: r.maxX, y: r.maxY), -1.0, -1.0)] {
                p.move(to: CGPoint(x: c.x, y: c.y + dy * l)); p.addLine(to: c); p.addLine(to: CGPoint(x: c.x + dx * l, y: c.y))
            }
            stroke(a.cg(), 3, path: p)
            let rec = CATextLayer()
            rec.string = "● LIVE"
            rec.fontSize = 12
            rec.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
            rec.foregroundColor = a.cg()
            rec.contentsScale = 2
            rec.frame = CGRect(x: r.minX + 10, y: r.maxY - 24, width: 80, height: 16)
            host.addSublayer(rec)
        case .retro:
            stroke(CGColor(gray: 0.76, alpha: 1), 6)
            stroke(CGColor(gray: 1, alpha: 1), 1, path: CameraView.path(shape, r.insetBy(dx: -2, dy: -2)))
        case .paper:
            stroke(CGColor(gray: 0.98, alpha: 1), 8)
        case .pop:
            stroke(CGColor(gray: 1, alpha: 1), 6, glow: 8)
            stroke(a.cg(), 3, path: CameraView.path(shape, r.insetBy(dx: 5, dy: 5)))
        }
    }
}

// MARK: - Chat

struct ChatLine: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let text: String
    let hue: Double
    /// The colour the sender picked on their platform, when it says.
    var color: RGB? = nil
    /// The site's own ids, so a message its moderators remove can be found again.
    var messageID = ""
    var userID = ""
    var login = ""
    /// Subscriber, moderator or the channel's owner. Nil when the site doesn't say.
    var member: Bool? = nil
    /// Typed in Studio by you: never filtered, delayed or removed.
    var own = false
    /// When it arrived; for a delayed message, when it was shown.
    var time = Date()

    var nameColor: Color { color?.color ?? Color(hue: hue, saturation: 0.6, brightness: 1) }
}

/// Where the chat comes from. Every source is read-only: Tweakaroo never posts or signs in as you.
enum ChatSource: String, Codable, Option {
    case liveStream = "Live-stream site", liveVideo = "Live video site", custom = "Custom server", none = "Typed here only"
    // The saved values above are internal ids; people only see these labels.
    var label: String { switch self { case .liveStream: return "Live-stream site"; case .liveVideo: return "Live video site"; case .custom: return "Custom server"; case .none: return "Typed here only" } }
}

/// What you chose not to see. Only decides; the feed does the hiding.
struct ChatRules: Equatable {
    var people: Set<String> = []
    var words: [String] = []
    var slow = 0.0
    var delay = 0.0
    var membersOnly = false

    init(_ s: StudioSettings) {
        people = Set(s.chatPeople.map(ChatRules.key).filter { !$0.isEmpty })
        words = s.chatWords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        slow = max(0, s.chatSlow)
        delay = max(0, s.chatDelay)
        membersOnly = s.chatMembersOnly
    }

    /// The same person whether typed as "Name", "name" or "@name".
    static func key(_ name: String) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return n.hasPrefix("@") ? String(n.dropFirst()) : n
    }

    /// Lower case, no accents, and only letters and digits with single spaces round each word.
    static func plain(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return " " + folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") + " "
    }

    /// Whole words only, so hiding "cat" leaves "category" alone. Symbols, and scripts written
    /// without spaces, are looked for anywhere in the message.
    static func has(_ word: String, in text: String) -> Bool {
        let w = plain(word)
        if w.allSatisfy({ $0 == " " }) || word.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) {
            return text.range(of: word, options: .caseInsensitive) != nil
        }
        return plain(text).contains(w)
    }

    func hides(_ l: ChatLine) -> Bool {
        if l.own { return false }
        if !people.isEmpty, people.contains(ChatRules.key(l.name)) || people.contains(ChatRules.key(l.login)) { return true }
        if membersOnly, l.member == false { return true }
        return words.contains { ChatRules.has($0, in: l.text) }
    }
}

/// Reads live chat. Each platform's messages are turned into the same simple lines for the overlay.
final class ChatFeed: ObservableObject {
    static let shared = ChatFeed()
    @Published var lines: [ChatLine] = []
    @Published var state = "Not connected"
    @Published var connected = false
    /// Messages held back by the chat delay, oldest first.
    @Published private(set) var waiting: [ChatLine] = []
    /// Since the last connect: messages that came in, and how many your filters hid.
    @Published private(set) var received = 0
    @Published private(set) var hidden = 0
    /// The rules the stream's own chat has on, as the site sends them.
    @Published private(set) var room: [String: String] = [:]
    @Published private(set) var viewers: Int?
    /// New lines since the chat was folded.
    @Published var sinceFold = 0

    private var rules = ChatRules(StudioSettings())
    private var lastSeen: [String: Date] = [:]
    private var waker: Timer?
    private var task: URLSessionWebSocketTask?
    private var pruner: Timer?
    private var poller: Task<Void, Never>?
    private var source = ChatSource.none
    private var generation = 0
    /// How many times in a row the connection has dropped (it tries again by itself, waiting longer each time).
    private var drops = 0

    /// Connects afresh (settings changed, chat switched on, or Reconnect pressed).
    func connect(_ s: StudioSettings) {
        drops = 0
        clearWaiting()
        received = 0; hidden = 0
        rules = ChatRules(s)
        open(s)
    }

    private func open(_ s: StudioSettings) {
        hangUp()
        generation += 1
        source = s.chatSource
        let chan = s.chatChannel.trimmingCharacters(in: .whitespacesAndNewlines)
        switch s.chatSource {
        case .none:
            state = "Lines you type in Studio show in the overlay."
        case .liveStream:
            guard !chan.isEmpty else { state = "Type the channel name (or paste its link)."; return }
            let name = chan.lowercased().replacingOccurrences(of: "https://www.twitch.tv/", with: "").replacingOccurrences(of: "twitch.tv/", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "#/ "))
            // Anonymous read-only login: the platform accepts any "justinfan" name without a password.
            openSocket("wss://irc-ws.chat.twitch.tv:443", hello: ["CAP REQ :twitch.tv/tags twitch.tv/commands", "PASS SCHMOOPIIE", "NICK justinfan\(Int.random(in: 10000...99999))", "JOIN #\(name)"])
            state = "Connecting to \(name)…"
        case .custom:
            let addr = s.chatServer.trimmingCharacters(in: .whitespaces)
            guard !addr.isEmpty else { state = "Type the server's wss:// address."; return }
            let room = chan.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            openSocket(addr, hello: ["NICK viewer\(Int.random(in: 10000...99999))"] + (room.isEmpty ? [] : ["JOIN #\(room)"]))
            state = "Connecting…"
        case .liveVideo:
            guard !s.chatKey.isEmpty else { state = "Paste your API key (free from your cloud console, the video site's data API)."; return }
            guard let video = ChatFeed.videoID(chan) else { state = "Paste the live stream's link."; return }
            startLiveVideo(video: video, key: s.chatKey.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func disconnect() {
        hangUp()
        clearWaiting()
    }

    /// Ends the connection. Messages still waiting out the delay are kept: a dropped connection that
    /// is being tried again must not lose them.
    private func hangUp() {
        generation += 1                 // anything still on its way from the old connection is ignored
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        poller?.cancel()
        poller = nil
        connected = false
        room = [:]
        viewers = nil
        state = "Not connected"
    }

    /// A dropped connection is tried again after 5, 10, 20, 40, then every 60 seconds, for as long as
    /// the chat is switched on.
    private func lost(_ gen: Int, _ why: String) {
        guard gen == generation else { return }
        connected = false
        drops += 1
        let wait = min(60, 5 * (1 << min(drops - 1, 4)))
        state = "The chat connection dropped (\(why)). Trying again in \(wait) seconds."
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(wait)) { [weak self] in
            guard let self, gen == self.generation, Studio.shared.s.chatOn else { return }
            self.open(Studio.shared.s)
        }
    }

    // MARK: Web sockets (live-stream site, custom)

    private func openSocket(_ address: String, hello: [String]) {
        guard let url = URL(string: address), url.scheme == "wss" || url.scheme == "ws" else { state = "The address must start with wss://"; return }
        let t = URLSession.shared.webSocketTask(with: url)
        task = t
        t.resume()
        for line in hello { t.send(.string(line)) { _ in } }
        receive(generation)
    }

    private func receive(_ gen: Int) {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let e):
                DispatchQueue.main.async { self.lost(gen, e.localizedDescription) }
            case .success(let msg):
                // Back on the main thread: everything the feed keeps is only touched there.
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    if case .string(let text) = msg {
                        for raw in text.split(separator: "\r\n") { self.handleIRC(String(raw)) }
                    }
                    self.receive(gen)
                }
            }
        }
    }

    /// IRC lines, with optional "@key=value;…" tags in front (display names and colours).
    func handleIRC(_ raw: String) {
        var line = raw
        var tags: [String: String] = [:]
        if line.hasPrefix("@"), let sp = line.firstIndex(of: " ") {
            for pair in line[line.index(after: line.startIndex)..<sp].split(separator: ";") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2 { tags[String(kv[0])] = String(kv[1]) }
            }
            line = String(line[line.index(after: sp)...])
        }
        if line.hasPrefix("PING") {
            task?.send(.string("PONG" + line.dropFirst(4))) { _ in }
            return
        }
        let parts = line.split(separator: " ", maxSplits: 3)
        if parts.count >= 2, parts[1] == "ROOMSTATE" {
            // The first one lists every rule; later ones only what changed.
            for k in ["slow", "followers-only", "subs-only", "emote-only", "r9k"] { if let v = tags[k] { room[k] = v } }
        }
        // Removed by the stream's moderators: off this screen too.
        if parts.count >= 2, parts[1] == "CLEARMSG", let id = tags["target-msg-id"] {
            takeOut { $0.messageID == id }
            return
        }
        if parts.count >= 2, parts[1] == "CLEARCHAT" {
            if parts.count == 4 {
                let who = parts[3].hasPrefix(":") ? String(parts[3].dropFirst()) : String(parts[3])
                let id = tags["target-user-id"] ?? ""
                takeOut { ChatRules.key($0.login) == ChatRules.key(who) || (!id.isEmpty && $0.userID == id) }
            } else {
                takeOut { _ in true }
            }
            return
        }
        if parts.count >= 2, parts[1] == "366" || parts[1] == "JOIN" || (parts[1] == "ROOMSTATE" && !connected) {
            let room = parts.count > 3 ? String(parts[3].split(separator: " ").first ?? "") : ""
            connected = true; drops = 0; state = "Connected\(room.isEmpty ? "" : " to " + room)"
        }
        if parts.count >= 2, parts[1] == "NOTICE", line.lowercased().contains("login") {
            DispatchQueue.main.async { self.state = "The server refused the login." }
        }
        guard parts.count == 4, parts[1] == "PRIVMSG" else { return }
        let login = parts[0].dropFirst().split(separator: "!").first.map(String.init) ?? ""
        let nick = tags["display-name"].flatMap { $0.isEmpty ? nil : $0 } ?? (login.isEmpty ? "someone" : login)
        var body = String(parts[3])
        if body.hasPrefix(":") { body.removeFirst() }
        let color = tags["color"].flatMap(PaletteW.rgb)
        var l = ChatFeed.line(nick, body, color: color)
        l.messageID = tags["id"] ?? ""
        l.userID = tags["user-id"] ?? ""
        l.login = login
        if tags["mod"] != nil || tags["subscriber"] != nil || tags["badges"] != nil {
            let badges = tags["badges"] ?? ""
            l.member = tags["mod"] == "1" || tags["subscriber"] == "1" || ["broadcaster", "moderator", "subscriber", "founder"].contains { badges.contains($0) }
        }
        arrive(l)
    }

    // MARK: Live video site (official API, your key)

    static func videoID(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count == 11, !t.contains("/") { return t }
        guard let u = URL(string: t.contains("://") ? t : "https://" + t) else { return nil }
        if let v = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value { return v }
        let parts = u.pathComponents.filter { $0 != "/" }
        if let i = parts.firstIndex(where: { ["live", "embed", "shorts"].contains($0) }), i + 1 < parts.count { return parts[i + 1] }
        if u.host?.contains("youtu.be") == true { return parts.first }
        return nil
    }

    private func startLiveVideo(video: String, key: String) {
        state = "Finding the live chat…"
        let gen = generation
        poller = Task { [weak self] in
            func get(_ s: String) async -> [String: Any]? {
                guard let url = URL(string: s), let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
                return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            }
            let base = "https://www.googleapis.com/youtube/v3/"
            let info = await get(base + "videos?part=liveStreamingDetails&id=\(video)&key=\(key)")
            if let err = (info?["error"] as? [String: Any])?["message"] as? String {
                await MainActor.run { if gen == self?.generation { self?.state = "The video site said: \(err)" } }
                return
            }
            guard let items = info?["items"] as? [[String: Any]], let details = items.first?["liveStreamingDetails"] as? [String: Any],
                  let chatID = details["activeLiveChatId"] as? String else {
                await MainActor.run { if gen == self?.generation { self?.state = "That video has no live chat right now (is the stream live?)." } }
                return
            }
            await MainActor.run { if gen == self?.generation { self?.connected = true; self?.state = "Connected to the live chat"; self?.viewers = ChatFeed.viewerCount(info) } }
            var counted = Date()
            var page = ""
            var first = true
            while !Task.isCancelled {
                let r = await get(base + "liveChat/messages?liveChatId=\(chatID)&part=id,snippet,authorDetails&maxResults=200&key=\(key)" + (page.isEmpty ? "" : "&pageToken=\(page)"))
                if let err = (r?["error"] as? [String: Any])?["message"] as? String {
                    await MainActor.run { if gen == self?.generation { self?.connected = false; self?.state = "The video site said: \(err)" } }
                    return
                }
                page = r?["nextPageToken"] as? String ?? page
                let msgs = (r?["items"] as? [[String: Any]]) ?? []
                // On the first read, show only the last few messages instead of the whole history.
                for m in (first ? Array(msgs.suffix(8)) : msgs) {
                    await MainActor.run { if gen == self?.generation { self?.handleVideo(m) } }
                }
                first = false
                // The viewer count, once a minute and only when asked for: each look uses a little of the key's daily allowance.
                let count = await MainActor.run { gen == self?.generation && Studio.shared.s.chatViewers }
                if count, Date().timeIntervalSince(counted) >= 60 {
                    counted = Date()
                    if let v = await get(base + "videos?part=liveStreamingDetails&id=\(video)&key=\(key)"), v["error"] == nil {
                        await MainActor.run { if gen == self?.generation { self?.viewers = ChatFeed.viewerCount(v) } }
                    }
                }
                let wait = max(2000, (r?["pollingIntervalMillis"] as? Int) ?? 5000)
                try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000)
            }
        }
    }

    static func viewerCount(_ info: [String: Any]?) -> Int? {
        let d = (info?["items"] as? [[String: Any]])?.first?["liveStreamingDetails"] as? [String: Any]
        return (d?["concurrentViewers"] as? String).flatMap(Int.init) ?? d?["concurrentViewers"] as? Int
    }

    /// One item from the video site: a message, or news that one was removed.
    func handleVideo(_ m: [String: Any]) {
        let snippet = m["snippet"] as? [String: Any] ?? [:]
        let id = m["id"] as? String ?? ""
        switch snippet["type"] as? String {
        case "messageDeletedEvent":
            if let gone = (snippet["messageDeletedDetails"] as? [String: Any])?["deletedMessageId"] as? String { takeOut { $0.messageID == gone } }
            return
        case "tombstone":
            if !id.isEmpty { takeOut { $0.messageID == id } }
            return
        case "userBannedEvent":
            let who = (snippet["userBannedDetails"] as? [String: Any])?["bannedUserDetails"] as? [String: Any]
            if let channel = who?["channelId"] as? String { takeOut { $0.userID == channel } }
            return
        case "sponsorOnlyModeStartedEvent": room["subs-only"] = "1"
        case "sponsorOnlyModeEndedEvent": room["subs-only"] = "0"
        default: break
        }
        guard let text = snippet["displayMessage"] as? String, !text.isEmpty else { return }
        let author = m["authorDetails"] as? [String: Any] ?? [:]
        var l = ChatFeed.line(author["displayName"] as? String ?? "someone", text)
        l.messageID = id
        l.userID = author["channelId"] as? String ?? ""
        let roles = ["isChatOwner", "isChatModerator", "isChatSponsor"].compactMap { author[$0] as? Bool }
        if !roles.isEmpty { l.member = roles.contains(true) }
        arrive(l)
    }

    // MARK: Lines

    /// The stream's own chat rules in a few words, or nothing.
    var notice: String {
        var out: [String] = []
        if let n = room["slow"].flatMap(Int.init), n > 0 { out.append("Slow mode (\(n)s)") }
        if let n = room["followers-only"].flatMap(Int.init), n >= 0 { out.append(n > 0 ? "Followers only (\(n) min)" : "Followers only") }
        if room["subs-only"] == "1" { out.append("Subscribers only") }
        if room["emote-only"] == "1" { out.append("Emotes only") }
        if room["r9k"] == "1" { out.append("No repeated messages") }
        return out.joined(separator: " · ")
    }

    /// A stable colour per name, unless the sender picked one.
    private static func line(_ name: String, _ text: String, color: RGB? = nil) -> ChatLine {
        var h: UInt64 = 1469598103934665603
        for b in name.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return ChatLine(name: name, text: text, hue: Double(h % 360) / 360, color: color)
    }

    /// A line typed on this Mac: shown at once, whatever the filters say.
    func post(_ name: String, _ text: String, color: RGB? = nil) {
        var l = ChatFeed.line(name, text, color: color)
        l.own = true
        show([l])
    }

    /// A message from the stream: filtered, then shown now or after the delay.
    func arrive(_ message: ChatLine, now: Date = Date()) {
        var l = message
        l.time = now
        received += 1
        if rules.hides(l) { hidden += 1; return }
        if rules.slow > 0 {
            let who = l.userID.isEmpty ? ChatRules.key(l.name) : l.userID
            if let last = lastSeen[who], (0..<rules.slow).contains(now.timeIntervalSince(last)) { hidden += 1; return }
            lastSeen[who] = now
            if lastSeen.count > 500 { lastSeen = lastSeen.filter { (0..<rules.slow).contains(now.timeIntervalSince($0.value)) } }
        }
        guard rules.delay > 0 else { show([l]); return }
        waiting.append(l)
        if waiting.count > 600 { waiting.removeFirst(waiting.count - 600) }
        if waker == nil { release(now: now) }
    }

    /// Shows the messages whose wait is over, and sleeps until the next one is due.
    func release(now: Date = Date()) {
        waker?.invalidate(); waker = nil
        let due = waiting.prefix { !(0..<rules.delay).contains(now.timeIntervalSince($0.time)) }.map { l in var l = l; l.time = now; return l }
        if !due.isEmpty { waiting.removeFirst(due.count); show(due) }
        guard let next = waiting.first else { return }
        let t = Timer(timeInterval: max(0.05, rules.delay - now.timeIntervalSince(next.time)), repeats: false) { [weak self] _ in
            self?.waker = nil
            self?.release()
        }
        RunLoop.main.add(t, forMode: .common)
        waker = t
    }

    private func clearWaiting() {
        waker?.invalidate(); waker = nil
        if !waiting.isEmpty { waiting = [] }
        lastSeen = [:]
    }

    private func show(_ new: [ChatLine]) {
        lines += new
        if lines.count > 60 { lines.removeFirst(lines.count - 60) }
        if Studio.shared.s.chatFolded { sinceFold += new.count }
        startPruner()
    }

    /// Takes messages off the screen and out of the wait. Your own typed lines stay.
    private func takeOut(_ gone: (ChatLine) -> Bool) {
        if lines.contains(where: { !$0.own && gone($0) }) { lines.removeAll { !$0.own && gone($0) } }
        if waiting.contains(where: gone) { waiting.removeAll(where: gone) }
    }

    /// Removes one message from this screen.
    func remove(_ id: UUID) { takeOut { $0.id == id } }

    /// The filters were changed: they count for what is already showing too.
    func rulesChanged(_ s: StudioSettings) {
        rules = ChatRules(s)
        takeOut(rules.hides)
        release()
    }

    /// How long a line stays: bubbles 12 seconds, floating text 20; the column keeps its last 60 lines.
    private var lineLife: Double? { Studio.shared.s.layout == .bubbles ? 12 : (Studio.shared.s.layout == .floating ? 20 : nil) }

    /// The once-a-second sweep that fades old lines. It only runs while there is a line that will
    /// fade: never in the column layout, and it stops when the last line has gone.
    private func startPruner() {
        guard pruner == nil, lineLife != nil, !lines.isEmpty else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let life = self.lineLife {
                let cutoff = Date().addingTimeInterval(-life)
                if self.lines.contains(where: { $0.time < cutoff }) { self.lines.removeAll { $0.time < cutoff } }
            }
            if self.lines.isEmpty || self.lineLife == nil { self.pruner?.invalidate(); self.pruner = nil }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        pruner = t
    }

    /// The chat layout was changed: lines may now need fading (or no longer).
    func layoutChanged() { startPruner() }
}

final class ChatWindow: NSPanel {
    init(_ s: StudioSettings) {
        let screen = NSScreen.screens.first?.visibleFrame ?? .zero
        super.init(contentRect: CGRect(x: screen.maxX - s.chatWidth - 40, y: screen.maxY - s.chatHeight - 40, width: s.chatWidth, height: s.chatHeight),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = ClickThroughHost(rootView: ChatOverlay().environmentObject(ChatFeed.shared).environmentObject(Studio.shared).environmentObject(AppState.shared))
        setFrameAutosaveName("TweakarooChat")
        resize(s)       // the remembered place may be from when the chat was folded (or not)
        // The chat lets clicks through except while arranging, so the grip works in Arrange mode.
        let grip = ResizeGrip.attach(to: self)
        grip.constrain = { Studio.shared.s.chatFolded ? ChatWindow.size(Studio.shared.s) : CGSize(width: max(160, min(1600, $0.width)).rounded(), height: max(120, min(1600, $0.height)).rounded()) }
        grip.finished = { size in
            guard !Studio.shared.s.chatFolded else { return }     // the bar's size is not the chat's
            Studio.shared.s.chatWidth = Double(size.width)
            Studio.shared.s.chatHeight = Double(size.height)
        }
    }

    override var canBecomeKey: Bool { false }

    /// Clicks go through the chat to whatever is underneath, except while you arrange it.
    func setEditing(_ on: Bool) {
        ignoresMouseEvents = !on
        isMovableByWindowBackground = on
    }

    static let barHeight = 40.0
    static func size(_ s: StudioSettings) -> CGSize { CGSize(width: s.chatWidth, height: s.chatFolded ? barHeight : s.chatHeight) }

    /// The top edge stays where it is.
    func resize(_ s: StudioSettings) {
        var f = frame
        let size = ChatWindow.size(s)
        guard abs(f.width - size.width) > 0.5 || abs(f.height - size.height) > 0.5 else { return }
        f.origin.y += f.height - size.height
        f.size = size
        setFrame(f, display: true)
    }

    func restyle() { contentView?.needsDisplay = true }
}

struct ChatOverlay: View {
    @EnvironmentObject var feed: ChatFeed
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var state: AppState

    var body: some View {
        let s = state.fx.skin.style(state.fx.colorA, state.fx.colorB)
        let size = studio.s.chatFont
        let notice = studio.s.chatNotice ? feed.notice : ""
        Group {
            if studio.s.chatFolded {
                HStack(spacing: 8) {
                    Text(s.title("Chat")).font(s.font(11, .bold)).kerning(1.2).foregroundStyle(s.dim)
                    if feed.sinceFold > 0 { Text("\(feed.sinceFold) new").font(s.font(11, .bold)).foregroundStyle(s.accent) }
                    Spacer(minLength: 0)
                    if !notice.isEmpty { Text(notice).font(s.font(10, .regular)).foregroundStyle(s.dim) }
                }
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .skinned(s)
            } else if studio.s.layout == .column {
                VStack(alignment: .leading, spacing: 0) {
                    Text(s.title("Chat")).font(s.font(11, .bold)).kerning(1.2).foregroundStyle(s.dim).padding(.bottom, 6)
                    if !notice.isEmpty { Text(notice).font(s.font(size * 0.85, .regular)).foregroundStyle(s.dim).padding(.bottom, 6) }
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(feed.lines) { line in
                                    (Text(line.name + "  ").font(s.font(size, .bold)).foregroundColor(line.nameColor)
                                     + Text(line.text).font(s.font(size, .regular)).foregroundColor(s.text))
                                        .id(line.id)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .onChange(of: feed.lines.count) { _, _ in if let last = feed.lines.last { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .skinned(s)
            } else if studio.s.layout == .floating {
                // No box at all: just the lines, with a soft shadow so they read over anything, rising
                // from the bottom and fading out towards the top.
                VStack(alignment: .leading, spacing: 6) {
                    Spacer(minLength: 0)
                    ForEach(feed.lines.suffix(14)) { line in
                        (Text(line.name + "  ").font(s.font(size, .heavy)).foregroundColor(line.nameColor)
                         + Text(line.text).font(s.font(size, .semibold)).foregroundColor(.white))
                            .shadow(color: .black.opacity(0.9), radius: 2, x: 0, y: 1)
                            .shadow(color: .black.opacity(0.6), radius: 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if !notice.isEmpty { Text(notice).font(s.font(size * 0.85, .semibold)).foregroundColor(.white.opacity(0.8)).shadow(color: .black.opacity(0.9), radius: 2, x: 0, y: 1) }
                }
                .animation(.easeOut(duration: 0.4), value: feed.lines.count)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3), .init(color: .black, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .clipped()
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Spacer(minLength: 0)
                    ForEach(feed.lines.suffix(6)) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.name).font(s.font(size * 0.85, .bold)).foregroundColor(line.nameColor)
                            Text(line.text).font(s.font(size, .regular)).foregroundColor(s.text)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .skinned(s)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if !notice.isEmpty { Text(notice).font(s.font(size * 0.85, .regular)).foregroundStyle(s.dim).padding(.horizontal, 12).padding(.vertical, 5).skinned(s) }
                }
                .animation(.spring(duration: 0.35), value: feed.lines.count)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .overlay {
            if studio.editing {
                RoundedRectangle(cornerRadius: 8).stroke(s.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
        }
        .overlay(alignment: .topTrailing) {
            if studio.editing { CloseX { studio.s.chatOn = false }.padding(6) }
        }
    }
}

// MARK: - Screen recorder

final class ScreenRecorder: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let shared = ScreenRecorder()
    @Published var recording = false
    @Published var started: Date?
    @Published var lastFile: URL?
    @Published var error = ""

    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput?
    private var appAudio: AVAssetWriterInput?
    private var micAudio: AVAssetWriterInput?
    private var sessionOpen = false
    private let queue = DispatchQueue(label: "tweakaroo.recorder")
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var previous: CVPixelBuffer?
    private var mirror: StudioSettings?
    private lazy var ci = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])

    static var folder: URL {
        let dir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("Tweakaroo Recordings")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func microphones() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
    }

    func toggle() { recording ? stop() : start() }

    func start() {
        guard !recording else { return }
        error = ""
        let s = Studio.shared.s
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let mouse = NSEvent.mouseLocation
                let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens[0]
                let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                guard let display = content.displays.first(where: { $0.displayID == num }) ?? content.displays.first else { throw RecError.noDisplay }
                // Leave out Tweakaroo's own settings window; keep the camera, chat and effects.
                let mine = content.windows.filter { $0.owningApplication?.processID == getpid() && $0.title == "Tweakaroo" }
                let filter = SCContentFilter(display: display, excludingWindows: mine)

                let native = CGSize(width: CGFloat(display.width) * screen.backingScaleFactor, height: CGFloat(display.height) * screen.backingScaleFactor)
                let lines: CGFloat? = { switch s.recRes { case .r720: return 720; case .r1080: return 1080; case .r1440: return 1440; case .native: return nil } }()
                let h = min(native.height, lines ?? native.height)
                var size = CGSize(width: (native.width * h / native.height).rounded(), height: h.rounded())
                size.width -= size.width.truncatingRemainder(dividingBy: 2); size.height -= size.height.truncatingRemainder(dividingBy: 2)
                let fps = s.recFPS == .f60 ? 60 : 30

                let cfg = SCStreamConfiguration()
                cfg.width = Int(size.width); cfg.height = Int(size.height)
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
                cfg.showsCursor = s.cursor
                cfg.queueDepth = 6
                cfg.pixelFormat = kCVPixelFormatType_32BGRA
                cfg.capturesAudio = s.systemAudio
                cfg.excludesCurrentProcessAudio = true
                cfg.sampleRate = 48000
                cfg.channelCount = 2
                var wantsMic = false
                if #available(macOS 15.0, *), s.mic {
                    cfg.captureMicrophone = true
                    if !s.micID.isEmpty { cfg.microphoneCaptureDeviceID = s.micID }
                    wantsMic = true
                }

                let url = ScreenRecorder.folder.appendingPathComponent("Tweakaroo \(ScreenRecorder.stamp()).mov")
                let w = try AVAssetWriter(outputURL: url, fileType: .mov)
                let bits = Int(size.width * size.height) * fps / 8 * (s.codec == .hevc ? 1 : 2)
                let v = AVAssetWriterInput(mediaType: .video, outputSettings: [
                    AVVideoCodecKey: s.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
                    AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
                    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bits, AVVideoExpectedSourceFrameRateKey: fps,
                                                      AVVideoMaxKeyFrameIntervalKey: fps * 2],
                ])
                v.expectsMediaDataInRealTime = true
                w.add(v)
                let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
                    kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                ])
                let audioSettings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000]
                var app: AVAssetWriterInput?
                if s.systemAudio {
                    let a = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                    a.expectsMediaDataInRealTime = true
                    w.add(a); app = a
                }
                var micIn: AVAssetWriterInput?
                if wantsMic {
                    let m = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
                                                                                    AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000])
                    m.expectsMediaDataInRealTime = true
                    w.add(m); micIn = m
                }
                guard w.startWriting() else { throw w.error ?? RecError.writer }

                let st = SCStream(filter: filter, configuration: cfg, delegate: self)
                try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                if s.systemAudio { try st.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
                if #available(macOS 15.0, *), wantsMic { try st.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue) }
                queue.sync {
                    self.writer = w; self.video = v; self.appAudio = app; self.micAudio = micIn; self.sessionOpen = false
                    self.adaptor = ad; self.previous = nil; self.mirror = s.recMirror ? s : nil
                }
                try await st.startCapture()
                stream = st
                lastFile = url
                recording = true
                started = Date()
            } catch {
                self.error = (error as? RecError)?.text ?? "Couldn't start recording: \(error.localizedDescription). Screen recording permission is in System Settings › Privacy & Security."
                queue.sync { self.writer?.cancelWriting(); self.writer = nil }
            }
        }
    }

    func stop() {
        guard recording, let st = stream else { return }
        recording = false
        started = nil
        stream = nil
        Task {
            try? await st.stopCapture()
            let w: AVAssetWriter? = queue.sync {
                video?.markAsFinished(); appAudio?.markAsFinished(); micAudio?.markAsFinished()
                let w = writer
                writer = nil; video = nil; appAudio = nil; micAudio = nil; adaptor = nil; previous = nil; mirror = nil
                return w
            }
            await w?.finishWriting()
            await MainActor.run {
                if let url = self.lastFile { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let w = writer, w.status == .writing, sample.isValid else { return }
        switch type {
        case .screen:
            guard let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
                  let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
            if !sessionOpen {
                w.startSession(atSourceTime: sample.presentationTimeStamp)
                sessionOpen = true
            }
            guard video?.isReadyForMoreMediaData == true else { return }
            if let m = mirror, let frame = CMSampleBufferGetImageBuffer(sample), let out = reflect(frame, m) {
                adaptor?.append(out, withPresentationTime: sample.presentationTimeStamp)
            } else {
                video?.append(sample)
            }
        case .audio:
            if sessionOpen, appAudio?.isReadyForMoreMediaData == true { appAudio?.append(sample) }
        default:
            if sessionOpen, micAudio?.isReadyForMoreMediaData == true { micAudio?.append(sample) }
        }
    }

    /// One infinity-mirror step: the last finished frame, shrunk (and optionally turned and framed),
    /// is laid over the centre of the new one. Repeated every frame, the copies nest forever.
    private func reflect(_ frame: CVPixelBuffer, _ m: StudioSettings) -> CVPixelBuffer? {
        guard let pool = adaptor?.pixelBufferPool else { return nil }
        var outBuf: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outBuf) == kCVReturnSuccess, let out = outBuf else { return nil }
        let base = CIImage(cvPixelBuffer: frame)
        let ext = base.extent
        let k = CGFloat(m.recMirrorSize)
        let fade = CGFloat(m.recMirrorFade)
        var inner = CIImage(cvPixelBuffer: previous ?? frame)
        inner = inner.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: fade, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: fade, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: fade, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
        let c = CGPoint(x: ext.midX, y: ext.midY)
        let turn = CGFloat(m.recMirrorTurn) * .pi / 180
        let t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: turn).scaledBy(x: k, y: k).translatedBy(x: -c.x, y: -c.y)
        var layered = inner.transformed(by: t)
        if m.recMirrorFrame {
            let a = AppState.shared.fx.colorA
            let edge = max(2, ext.height * 0.004) / k
            let rim = CIImage(color: CIColor(red: a.r, green: a.g, blue: a.b)).cropped(to: ext.insetBy(dx: -edge, dy: -edge)).transformed(by: t)
            layered = layered.composited(over: rim)
        }
        let result = layered.composited(over: base).cropped(to: ext)
        ci.render(result, to: out, bounds: ext, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        previous = out
        return out
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            self.error = "Recording stopped: \(error.localizedDescription)"
            self.stop()
        }
    }

    static func stamp() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return f.string(from: Date())
    }

    enum RecError: Error {
        case noDisplay, writer
        var text: String { self == .noDisplay ? "No display to record." : "Couldn't create the movie file." }
    }
}
