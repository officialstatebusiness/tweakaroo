import AppKit
import QuartzCore
import SwiftUI

// Skins: one look shared by widgets, the taskbar, the camera frame and the chat. Every skin is
// Tweakaroo's own design, drawn in code from the theme's two colours.

enum Skin: String, Codable, Option {
    case glass = "Glass", neon = "Neon", phosphor = "Phosphor CRT", y2k = "Y2K chrome"
    case hive = "Hive", tactical = "Tactical", retro = "Retro PC", paper = "Paper", pop = "Pop"
}

/// How a skin edges its panels.
enum Edging { case glow, bracket, bevel, organic, plain, double }

struct SkinStyle {
    var fill: [Color]
    var edge: Color
    var text: Color
    var dim: Color
    var accent: Color
    var design: Font.Design
    var radius: CGFloat
    var edging: Edging
    var scanlines = false
    var upper = false
    var glow: CGFloat = 0

    func font(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: design) }
    func title(_ s: String) -> String { upper ? s.uppercased() : s }
}

extension Skin {
    func style(_ a: RGB, _ b: RGB) -> SkinStyle {
        switch self {
        case .glass:
            return SkinStyle(fill: [Color.black.opacity(0.42), Color.black.opacity(0.3)], edge: Color.white.opacity(0.22), text: .white,
                             dim: Color.white.opacity(0.6), accent: a.color, design: .rounded, radius: 22, edging: .plain)
        case .neon:
            return SkinStyle(fill: [a.mix(.black, 0.9).color.opacity(0.85), b.mix(.black, 0.88).color.opacity(0.85)], edge: a.color, text: .white,
                             dim: a.mix(.white, 0.5).color.opacity(0.7), accent: b.color, design: .rounded, radius: 16, edging: .glow, glow: 10)
        case .phosphor:
            return SkinStyle(fill: [a.mix(.black, 0.94).color.opacity(0.94), a.mix(.black, 0.97).color.opacity(0.94)], edge: a.color.opacity(0.8),
                             text: a.mix(.white, 0.15).color, dim: a.color.opacity(0.6), accent: a.color, design: .monospaced, radius: 3,
                             edging: .double, scanlines: true, upper: true, glow: 6)
        case .y2k:
            return SkinStyle(fill: [Color(white: 0.92).opacity(0.93), a.mix(.white, 0.55).color.opacity(0.93), Color(white: 0.7).opacity(0.93)],
                             edge: a.mix(.black, 0.35).color, text: Color(red: 0.05, green: 0.1, blue: 0.22), dim: Color(red: 0.2, green: 0.27, blue: 0.4),
                             accent: a.mix(.black, 0.2).color, design: .rounded, radius: 14, edging: .bevel, upper: true)
        case .hive:
            return SkinStyle(fill: [b.mix(.black, 0.75).color.opacity(0.9), a.mix(.black, 0.88).color.opacity(0.9)], edge: a.color.opacity(0.7),
                             text: a.mix(.white, 0.35).color, dim: a.color.opacity(0.55), accent: a.color, design: .rounded, radius: 28,
                             edging: .organic, glow: 8)
        case .tactical:
            return SkinStyle(fill: [Color(red: 0.07, green: 0.08, blue: 0.05).opacity(0.92), b.mix(.black, 0.8).color.opacity(0.92)], edge: a.color,
                             text: a.mix(.white, 0.2).color, dim: b.mix(.white, 0.35).color, accent: a.color, design: .monospaced, radius: 0,
                             edging: .bracket, scanlines: true, upper: true)
        case .retro:
            return SkinStyle(fill: [Color(white: 0.76)], edge: .black, text: .black, dim: Color(white: 0.3), accent: Color(red: 0, green: 0, blue: 0.55),
                             design: .default, radius: 0, edging: .bevel)
        case .pop:
            // Bright and bold: a saturated gradient, a crisp white edge, white text.
            return SkinStyle(fill: [a.color.opacity(0.92), b.color.opacity(0.92)], edge: Color.white.opacity(0.9), text: .white,
                             dim: Color.white.opacity(0.85), accent: Color.white, design: .rounded, radius: 24, edging: .glow, glow: 6)
        case .paper:
            return SkinStyle(fill: [Color(red: 0.98, green: 0.96, blue: 0.9).opacity(0.96)], edge: Color.black.opacity(0.15), text: Color(white: 0.12),
                             dim: Color(white: 0.4), accent: a.mix(.black, 0.3).color, design: .serif, radius: 10, edging: .plain)
        }
    }
}

/// Scanlines drawn once into a tiny pattern image (no per-frame cost).
private let scanPattern: NSImage = NSImage(size: NSSize(width: 2, height: 3), flipped: false) { _ in
    NSColor(white: 0, alpha: 0.28).setFill()
    NSRect(x: 0, y: 0, width: 2, height: 1).fill()
    return true
}

/// The panel behind any skinned thing.
struct SkinBackground: View {
    let s: SkinStyle
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: s.radius, style: .continuous)
        ZStack {
            if s.edging == .plain && s.radius >= 20 {
                shape.fill(.ultraThinMaterial)
            }
            shape.fill(LinearGradient(colors: s.fill, startPoint: .top, endPoint: .bottom))
            if s.scanlines {
                shape.fill(ImagePaint(image: Image(nsImage: scanPattern))).allowsHitTesting(false)
            }
            switch s.edging {
            case .glow:
                shape.stroke(s.edge, lineWidth: 2).shadow(color: s.edge, radius: s.glow)
            case .plain:
                shape.stroke(s.edge, lineWidth: 1)
            case .double:
                shape.stroke(s.edge, lineWidth: 2)
                shape.inset(by: 5).stroke(s.edge.opacity(0.45), lineWidth: 1)
            case .organic:
                shape.stroke(s.edge, lineWidth: 2).shadow(color: s.edge, radius: s.glow)
                shape.inset(by: 6).stroke(s.edge.opacity(0.25), style: StrokeStyle(lineWidth: 3, dash: [2, 9]))
            case .bevel:
                BevelEdge(radius: s.radius)
            case .bracket:
                Rectangle().stroke(s.edge.opacity(0.25), lineWidth: 1)
                BracketCorners().stroke(s.edge, lineWidth: 3)
            }
        }
    }
}

/// Raised edge: light top-left, dark bottom-right, following the corner radius.
struct BevelEdge: View {
    let radius: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.stroke(LinearGradient(colors: [.white, .white.opacity(0.6), Color(white: 0.25), Color(white: 0.1)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 3)
            shape.inset(by: 3).stroke(Color.white.opacity(0.35), lineWidth: 1)
        }
    }
}

/// Four corner brackets, like a targeting frame.
struct BracketCorners: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l = min(r.width, r.height) * 0.16
        for (c, dx, dy) in [(CGPoint(x: r.minX, y: r.minY), 1.0, 1.0), (CGPoint(x: r.maxX, y: r.minY), -1.0, 1.0),
                            (CGPoint(x: r.minX, y: r.maxY), 1.0, -1.0), (CGPoint(x: r.maxX, y: r.maxY), -1.0, -1.0)] {
            p.move(to: CGPoint(x: c.x, y: c.y + dy * l)); p.addLine(to: c); p.addLine(to: CGPoint(x: c.x + dx * l, y: c.y))
        }
        return p
    }
}

extension View {
    func skinned(_ s: SkinStyle) -> some View {
        background(SkinBackground(s: s))
            .clipShape(RoundedRectangle(cornerRadius: s.radius, style: .continuous))
    }
}

// MARK: - The taskbar in any skin

struct SkinBar: View {
    let skin: Skin
    @EnvironmentObject var model: BarModel
    @EnvironmentObject var state: AppState
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE d MMM  HH:mm"; return f }()

    var body: some View {
        let s = skin.style(state.fx.colorA, state.fx.colorB)
        HStack(spacing: 6) {
            Button { model.showMenu() } label: {
                HStack(spacing: 5) {
                    Bolt().fill(s.accent).frame(width: 10, height: 14)
                    Text(s.title(skin == .phosphor ? "> menu" : "Menu")).font(s.font(12, .bold)).foregroundStyle(s.text)
                }
                .padding(.horizontal, 10).frame(maxHeight: .infinity)
                .background(s.accent.opacity(0.18))
            }
            .buttonStyle(.plain)
            ForEach(model.apps) { item in
                let active = item.id == model.activePID
                Button { model.choose(item) } label: {
                    HStack(spacing: 5) {
                        if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: 16, height: 16).opacity(skin == .phosphor ? 0.85 : 1) }
                        Text(s.title(item.name)).font(s.font(11, active ? .bold : .regular)).lineLimit(1)
                            .foregroundStyle(active ? s.text : s.dim)
                    }
                    .padding(.horizontal, 8).frame(maxWidth: 170).frame(maxHeight: .infinity)
                    .background(active ? s.accent.opacity(0.22) : Color.clear)
                    .overlay(alignment: .bottom) { Rectangle().fill(s.accent.opacity(active ? 1 : 0)).frame(height: 2) }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 6)
            Text(s.title("cpu \(Int((model.cpu * 100).rounded()))%  mem \(Int((model.memory * 100).rounded()))%"))
                .font(s.font(11)).foregroundStyle(s.dim)
            Text(s.title(SkinBar.time.string(from: model.now))).font(s.font(11, .bold)).foregroundStyle(s.text).padding(.trailing, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SkinBackground(s: SkinStyle(fill: s.fill.map { $0.opacity(1) }, edge: s.edge, text: s.text, dim: s.dim, accent: s.accent,
                                                design: s.design, radius: 0, edging: s.edging == .bracket ? .plain : s.edging,
                                                scanlines: s.scanlines, upper: s.upper, glow: 0)))
    }
}

// MARK: - New animated desktops

enum SkinBackdrops {
    private static func gradient(_ frame: CGRect, _ colors: [CGColor], radial: Bool = false) -> CAGradientLayer {
        let g = CAGradientLayer()
        g.frame = frame
        g.colors = colors
        if radial {
            g.type = .radial
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
        } else {
            g.startPoint = CGPoint(x: 0.5, y: 1); g.endPoint = CGPoint(x: 0.5, y: 0)
        }
        return g
    }

    /// A green (or amber) CRT: lines of system text that scroll up a line at a time, a blinking cursor,
    /// a slight flicker and curved-glass shading. The text is drawn once; only its position animates.
    static func phosphor(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        let a = fx.colorA
        root.backgroundColor = a.mix(.black, 0.95).cg()

        let lineH: CGFloat = 22
        let lines = Int(size.height / lineH) + 2
        let words = ["SYS", "CORE", "LINK", "GRID", "NODE", "SCAN", "SYNC", "CELL", "PORT", "UNIT", "DECK", "RELAY", "FLUX", "ARRAY"]
        var seed: UInt64 = 0xC0FFEE
        func rnd(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        var text: [String] = []
        for i in 0..<(lines * 2) {
            switch i % 7 {
            case 0: text.append("> \(words[rnd(words.count)]).\(words[rnd(words.count)]) STATUS ........ OK")
            case 1: text.append("  0x\(String(rnd(0xFFFF), radix: 16, uppercase: true))  \(String(repeating: "#", count: 4 + rnd(24)))")
            case 2: text.append("  CHECKSUM \(rnd(9999)).\(rnd(99))   SECTOR \(rnd(512))/512")
            case 3: text.append("> MOUNT /\(words[rnd(words.count)].lowercased())/\(rnd(64))  [ READY ]")
            case 4: text.append("")
            case 5: text.append("  ENTRY \(rnd(900) + 100): \(words[rnd(words.count)]) \(words[rnd(words.count)]) \(words[rnd(words.count)])")
            default: text.append("> PING \(rnd(255)).\(rnd(255)).\(rnd(255)).\(rnd(255))  \(rnd(90) + 4)ms")
            }
        }
        let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .medium)
        let block = CGSize(width: min(size.width - 80, 900), height: CGFloat(text.count) * lineH)
        // The text is drawn once as coverage only (one byte per pixel, a quarter of a colour picture)
        // and used as the mask of a layer filled with the theme colour.
        let pw = Int(block.width * scale), ph = Int(block.height * scale)
        var maskImage: CGImage?
        if pw > 0, ph > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw,
                                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) {
            ctx.scaleBy(x: scale, y: scale)
            let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ns
            for (i, l) in text.enumerated() {
                NSAttributedString(string: l, attributes: [.font: font, .foregroundColor: NSColor.white])
                    .draw(at: CGPoint(x: 0, y: block.height - CGFloat(i + 1) * lineH))
            }
            NSGraphicsContext.restoreGraphicsState()
            maskImage = ctx.makeImage()
        }
        let column = CALayer()
        column.anchorPoint = CGPoint(x: 0, y: 1)
        column.bounds = CGRect(origin: .zero, size: block)
        column.position = CGPoint(x: 60, y: size.height + CGFloat(lines) * lineH - 40)
        column.backgroundColor = a.mix(.white, 0.1).cg(0.78)
        let textMask = CALayer()
        textMask.frame = column.bounds
        textMask.contents = maskImage
        textMask.contentsScale = scale
        column.mask = textMask
        let scroll = CAKeyframeAnimation(keyPath: "position.y")
        scroll.values = (0...lines).map { size.height + CGFloat(lines - $0) * lineH - 40 }
        scroll.calculationMode = .discrete
        scroll.duration = Double(lines) * 0.9 / max(fx.wall.speed, 0.1)
        scroll.repeatCount = .infinity
        column.addFX(scroll, forKey: nil)
        root.addSublayer(column)

        let cursor = CALayer()
        cursor.frame = CGRect(x: 60, y: 40, width: 11, height: 18)
        cursor.backgroundColor = a.cg()
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 0]; blink.calculationMode = .discrete; blink.duration = 1.0; blink.repeatCount = .infinity
        cursor.addFX(blink, forKey: nil)
        root.addSublayer(cursor)

        // Curved glass: bright centre, dark rounded corners, and a faint flicker.
        let glass = gradient(root.bounds, [a.cg(0.07), a.cg(0.03), CGColor(gray: 0, alpha: 0.0), CGColor(gray: 0, alpha: 0.7)], radial: true)
        glass.locations = [0, 0.35, 0.7, 1]
        glass.endPoint = CGPoint(x: 1.15, y: 1.15)
        root.addSublayer(glass)
        let flicker = CALayer()
        flicker.frame = root.bounds
        flicker.backgroundColor = a.cg(0.035)
        let f = CAKeyframeAnimation(keyPath: "opacity")
        f.values = [1, 0.4, 1, 0.8, 1, 0.3, 1]
        f.calculationMode = .discrete
        f.duration = 2.7
        f.repeatCount = .infinity
        flicker.addFX(f, forKey: nil)
        root.addSublayer(flicker)
        return root
    }

    /// Early-2000s game menu: a deep blue sky, a perspective floor grid sliding towards you, and two
    /// wireframe cubes turning in real 3D (Core Animation transforms; the GPU does all of it).
    static func wire3D(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        let a = fx.colorA, c = fx.colorB
        let speed = max(fx.wall.speed, 0.1)
        root.addSublayer(gradient(root.bounds, [RGB(0.02, 0.03, 0.12).cg(), a.mix(.black, 0.6).cg(), RGB(0.01, 0.01, 0.05).cg()]))

        // Floor
        let horizon = size.height * 0.38
        let floor = CALayer()
        floor.frame = CGRect(x: 0, y: 0, width: size.width, height: horizon)
        floor.masksToBounds = true
        var persp = CATransform3DIdentity
        persp.m34 = -1 / 800
        floor.sublayerTransform = persp
        let cell: CGFloat = 80, depth: CGFloat = 900
        let plane = CALayer()
        plane.bounds = CGRect(x: 0, y: 0, width: size.width * 3, height: depth)
        plane.anchorPoint = CGPoint(x: 0.5, y: 1)
        plane.position = CGPoint(x: size.width / 2, y: horizon)
        plane.transform = CATransform3DMakeRotation(-76 * .pi / 180, 1, 0, 0)
        let grid = CAShapeLayer()
        grid.contentsScale = scale
        let path = CGMutablePath()
        var x: CGFloat = 0
        while x <= plane.bounds.width { path.move(to: CGPoint(x: x, y: -cell)); path.addLine(to: CGPoint(x: x, y: depth + cell)); x += cell }
        var y: CGFloat = -cell
        while y <= depth + cell { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: plane.bounds.width, y: y)); y += cell }
        grid.path = path
        grid.strokeColor = a.cg(0.8); grid.lineWidth = 1.4; grid.fillColor = nil
        let slide = CABasicAnimation(keyPath: "position.y")
        slide.fromValue = depth / 2; slide.toValue = depth / 2 - cell; slide.byValue = nil
        slide.duration = 1.2 / speed; slide.repeatCount = .infinity
        grid.frame = plane.bounds
        grid.addFX(slide, forKey: nil)
        plane.addSublayer(grid)
        floor.addSublayer(plane)
        root.addSublayer(floor)
        root.addSublayer(gradient(CGRect(x: 0, y: horizon - 40, width: size.width, height: 60), [a.cg(0), c.cg(0.5), a.cg(0)]))

        // Cubes
        let stage = CALayer()
        stage.frame = root.bounds
        var p2 = CATransform3DIdentity
        p2.m34 = -1 / 1100
        stage.sublayerTransform = p2
        for (i, side) in [min(size.height * 0.32, 340), min(size.height * 0.16, 170)].enumerated() {
            let cube = cubeLayer(side: side, color: i == 0 ? a : c, fill: i == 0 ? 0.04 : 0.1)
            cube.position = CGPoint(x: size.width * 0.5, y: size.height * 0.62)
            let dir: CGFloat = i == 0 ? 1 : -1
            let turn = CABasicAnimation(keyPath: "transform.rotation.y")
            turn.fromValue = 0; turn.toValue = dir * 2 * .pi
            turn.duration = (i == 0 ? 18 : 9) / speed
            turn.repeatCount = .infinity
            cube.transform = CATransform3DMakeRotation(0.45 * dir, 1, 0, 0.2)
            cube.addFX(turn, forKey: nil)
            stage.addSublayer(cube)
        }
        root.addSublayer(stage)
        return root
    }

    /// A cube made of six stroked faces in a transform layer, so it turns as a real 3D object.
    static func cubeLayer(side: CGFloat, color: RGB, fill: Double) -> CATransformLayer {
        let cube = CATransformLayer()
        cube.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let h = side / 2
        let faces: [CATransform3D] = [
            CATransform3DMakeTranslation(0, 0, h),
            CATransform3DRotate(CATransform3DMakeTranslation(0, 0, -h), .pi, 0, 1, 0),
            CATransform3DRotate(CATransform3DMakeTranslation(h, 0, 0), .pi / 2, 0, 1, 0),
            CATransform3DRotate(CATransform3DMakeTranslation(-h, 0, 0), -.pi / 2, 0, 1, 0),
            CATransform3DRotate(CATransform3DMakeTranslation(0, h, 0), -.pi / 2, 1, 0, 0),
            CATransform3DRotate(CATransform3DMakeTranslation(0, -h, 0), .pi / 2, 1, 0, 0),
        ]
        for t in faces {
            let face = CALayer()
            face.bounds = cube.bounds
            face.position = CGPoint(x: h, y: h)
            face.transform = t
            face.borderColor = color.cg(0.95)
            face.borderWidth = 2
            face.backgroundColor = color.cg(fill)
            face.isDoubleSided = true
            cube.addSublayer(face)
        }
        return cube
    }

    /// Living hive: a hex-cell pattern with slow bio-glow blooms drifting under it.
    static func hexHive(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        let a = fx.colorA, c = fx.colorB
        let speed = max(fx.wall.speed, 0.1)
        root.backgroundColor = c.mix(.black, 0.88).cg()
        var seed: UInt64 = 0xBEE5
        func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((seed >> 33) % 10_000) / 10_000 }
        for i in 0..<5 {
            let d = size.width * (0.3 + rnd() * 0.3)
            let blob = gradient(CGRect(x: 0, y: 0, width: d, height: d), [(i % 2 == 0 ? a : c).cg(0.5), a.cg(0)], radial: true)
            let pts = (0..<4).map { _ in CGPoint(x: size.width * rnd(), y: size.height * rnd()) }
            blob.position = pts[0]
            let move = CAKeyframeAnimation(keyPath: "position")
            move.values = (pts + [pts[0]]).map { NSValue(point: $0) }
            move.calculationMode = .cubic
            move.duration = (30 + Double(i) * 7) / speed
            move.repeatCount = .infinity
            blob.addFX(move, forKey: nil)
            let breathe = CABasicAnimation(keyPath: "opacity")
            breathe.fromValue = 0.35; breathe.toValue = 1; breathe.autoreverses = true
            breathe.duration = 3.5 + Double(i); breathe.repeatCount = .infinity
            blob.addFX(breathe, forKey: "breathe")
            root.addSublayer(blob)
        }
        // Seamless pointy-top hex tile.
        let r: CGFloat = 26
        let w = sqrt(3) * r, h = 3 * r
        let tile = NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
            let p = NSBezierPath()
            for c in [CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w / 2, y: 1.5 * r), CGPoint(x: 0, y: h), CGPoint(x: w, y: h)] {
                for k in 0..<6 {
                    let ang = CGFloat(k) * .pi / 3 + .pi / 6
                    let q = CGPoint(x: c.x + cos(ang) * (r - 2), y: c.y + sin(ang) * (r - 2))
                    if k == 0 { p.move(to: q) } else { p.line(to: q) }
                }
                p.close()
            }
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSRect(x: 0, y: 0, width: w, height: h).fill()
            NSColor.clear.setFill()
            NSGraphicsContext.current?.compositingOperation = .clear
            p.fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            a.ns.withAlphaComponent(0.35).setStroke()
            p.lineWidth = 1.2
            p.stroke()
            return true
        }
        let cells = CALayer()
        cells.frame = root.bounds
        cells.backgroundColor = NSColor(patternImage: tile).cgColor
        root.addSublayer(cells)
        root.addSublayer(gradient(root.bounds, [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.65)], radial: true))
        return root
    }

    /// Command screen: map grid, range rings, a turning sweep and contacts that light as it passes.
    static func radar(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        let a = fx.colorA, c = fx.colorB
        let period = 6 / max(fx.wall.speed, 0.1)
        root.backgroundColor = RGB(0.035, 0.045, 0.025).cg()
        let gridTile = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { _ in
            c.ns.withAlphaComponent(0.35).setFill()
            NSRect(x: 0, y: 0, width: 64, height: 1).fill(); NSRect(x: 0, y: 0, width: 1, height: 64).fill()
            c.ns.withAlphaComponent(0.15).setFill()
            NSRect(x: 0, y: 32, width: 64, height: 1).fill(); NSRect(x: 32, y: 0, width: 1, height: 64).fill()
            return true
        }
        let grid = CALayer()
        grid.frame = root.bounds
        grid.backgroundColor = NSColor(patternImage: gridTile).cgColor
        root.addSublayer(grid)

        let radius = min(size.width, size.height) * 0.42
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let rings = CAShapeLayer()
        rings.contentsScale = scale
        let rp = CGMutablePath()
        for k in 1...4 {
            let rr = radius * CGFloat(k) / 4
            rp.addEllipse(in: CGRect(x: center.x - rr, y: center.y - rr, width: rr * 2, height: rr * 2))
        }
        rp.move(to: CGPoint(x: center.x - radius, y: center.y)); rp.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        rp.move(to: CGPoint(x: center.x, y: center.y - radius)); rp.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        rings.path = rp
        rings.strokeColor = a.cg(0.55); rings.fillColor = nil; rings.lineWidth = 1.2
        root.addSublayer(rings)

        let sweep = CAGradientLayer()
        sweep.type = .conic
        sweep.frame = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        sweep.startPoint = CGPoint(x: 0.5, y: 0.5); sweep.endPoint = CGPoint(x: 0.5, y: 0)
        sweep.colors = [a.cg(0.55), a.cg(0.0), a.cg(0), a.cg(0)]
        sweep.locations = [0, 0.18, 0.99, 1]
        let mask = CAShapeLayer()
        mask.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2), transform: nil)
        sweep.mask = mask
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0; spin.toValue = -2 * Double.pi; spin.duration = period; spin.repeatCount = .infinity
        sweep.addFX(spin, forKey: nil)
        root.addSublayer(sweep)

        var seed: UInt64 = 0xA11CE
        func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((seed >> 33) % 10_000) / 10_000 }
        for _ in 0..<9 {
            let ang = rnd() * 2 * .pi, dist = radius * (0.15 + rnd() * 0.8)
            let blip = CALayer()
            blip.bounds = CGRect(x: 0, y: 0, width: 9, height: 9)
            blip.cornerRadius = 4.5
            blip.backgroundColor = a.mix(.white, 0.4).cg()
            blip.shadowColor = a.cg(); blip.shadowRadius = 6; blip.shadowOpacity = 1; blip.shadowOffset = .zero
            blip.position = CGPoint(x: center.x + cos(ang) * dist, y: center.y + sin(ang) * dist)
            blip.opacity = 0
            // The sweep turns clockwise from 12 o'clock; light each contact as it passes.
            var phase = (CGFloat.pi / 2 - ang) / (2 * .pi)
            phase -= floor(phase)
            let glow = CAKeyframeAnimation(keyPath: "opacity")
            glow.values = [1, 0.15, 0]
            glow.keyTimes = [0, 0.6, 1]
            glow.duration = period
            glow.repeatCount = .infinity
            glow.timeOffset = period - Double(phase) * period
            blip.addFX(glow, forKey: nil)
            root.addSublayer(blip)
        }
        root.addSublayer(gradient(root.bounds, [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.55)], radial: true))
        return root
    }
}


// MARK: - Bright animated desktops

extension SkinBackdrops {
    private static func base(_ size: CGSize, _ top: CGColor, _ bottom: CGColor) -> CALayer {
        let g = CAGradientLayer()
        g.frame = CGRect(origin: .zero, size: size)
        g.colors = [bottom, top]
        g.startPoint = CGPoint(x: 0.5, y: 0); g.endPoint = CGPoint(x: 0.5, y: 1)
        return g
    }

    /// Paper squares in every colour, tumbling down. One particle emitter, drawn by the GPU.
    static func confetti(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        root.addSublayer(base(size, fx.colorA.mix(.black, 0.75).cg(), fx.colorB.mix(.black, 0.85).cg()))
        let e = CAEmitterLayer()
        e.frame = root.bounds
        e.emitterShape = .line
        e.emitterPosition = CGPoint(x: size.width / 2, y: size.height + 20)
        e.emitterSize = CGSize(width: size.width, height: 1)
        let speed = max(fx.wall.speed, 0.1)
        let hues: [RGB] = [fx.colorA, fx.colorB, .hue(0.0), .hue(0.12), .hue(0.33), .hue(0.55), .hue(0.8)]
        e.emitterCells = hues.map { c in
            let cell = CAEmitterCell()
            cell.contents = Sprite.square
            cell.birthRate = Float(4 * speed * Perf.effective.particles)
            cell.lifetime = Float(size.height / (90 * speed)) + 2
            cell.velocity = 90 * speed; cell.velocityRange = 40
            cell.emissionLongitude = -.pi / 2; cell.emissionRange = 0.3   // straight down (layers count y upwards)
            cell.yAcceleration = -14
            cell.spin = 2; cell.spinRange = 5
            cell.scale = 0.45; cell.scaleRange = 0.2
            cell.color = c.cg()
            return cell
        }
        root.addSublayer(e)
        return root
    }

    /// Soft rings rising and drifting, like bubbles in a glass.
    static func bubbles(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        root.addSublayer(base(size, fx.colorA.mix(.black, 0.55).cg(), fx.colorB.mix(.black, 0.75).cg()))
        let e = CAEmitterLayer()
        e.frame = root.bounds
        e.emitterShape = .line
        e.emitterPosition = CGPoint(x: size.width / 2, y: -30)
        e.emitterSize = CGSize(width: size.width, height: 1)
        let speed = max(fx.wall.speed, 0.1)
        e.emitterCells = [fx.colorA, fx.colorB, .white].map { c in
            let cell = CAEmitterCell()
            cell.contents = Sprite.ring
            cell.birthRate = Float(3 * speed * Perf.effective.particles)
            cell.lifetime = Float(size.height / (45 * speed)) + 3
            cell.velocity = 45 * speed; cell.velocityRange = 25
            cell.emissionLongitude = .pi / 2; cell.emissionRange = 0.25   // straight up
            cell.xAcceleration = 3
            cell.scale = 0.5; cell.scaleRange = 0.45
            cell.alphaSpeed = -0.02
            cell.color = c.cg(0.75)
            return cell
        }
        root.addSublayer(e)
        return root
    }

    /// Bands of colour rolling sideways as gentle waves.
    static func rainbowWaves(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        root.backgroundColor = fx.colorB.mix(.black, 0.85).cg()
        let speed = max(fx.wall.speed, 0.1)
        let bands = 7
        let wave = size.width / 2
        for i in 0..<bands {
            let t = Double(i) / Double(bands - 1)
            let color = fx.theme == "riot" ? RGB.hue(t * 0.85) : fx.colorA.mix(fx.colorB, t)
            let band = CAShapeLayer()
            band.contentsScale = scale
            let y0 = size.height * (0.15 + 0.11 * CGFloat(i))
            let amp = size.height * 0.05
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: -10))
            var x: CGFloat = 0
            while x <= size.width + wave * 2 {
                p.addLine(to: CGPoint(x: x, y: y0 + sin(x / wave * 2 * .pi + CGFloat(i) * 0.7) * amp))
                x += 12
            }
            p.addLine(to: CGPoint(x: size.width + wave * 2, y: -10))
            p.closeSubpath()
            band.path = p
            band.fillColor = color.cg(0.55)
            band.frame = CGRect(x: 0, y: 0, width: size.width + wave * 2, height: size.height)
            let roll = CABasicAnimation(keyPath: "position.x")
            roll.fromValue = band.position.x; roll.toValue = band.position.x - wave
            roll.duration = (6 + Double(i)) / speed
            roll.repeatCount = .infinity
            band.addFX(roll, forKey: nil)
            root.insertSublayer(band, at: 0)
        }
        root.insertSublayer(CALayer(), at: 0)
        return root
    }

    /// Rays of light turning slowly around a bright middle.
    static func starburst(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        root.backgroundColor = fx.colorB.mix(.black, 0.7).cg()
        let d = hypot(size.width, size.height) * 1.1
        let rays = CAGradientLayer()
        rays.type = .conic
        rays.frame = CGRect(x: size.width / 2 - d / 2, y: size.height / 2 - d / 2, width: d, height: d)
        rays.startPoint = CGPoint(x: 0.5, y: 0.5); rays.endPoint = CGPoint(x: 0.5, y: 0)
        var colors: [CGColor] = []
        var stops: [NSNumber] = []
        let n = 16
        for i in 0..<n {
            let c = (i % 2 == 0 ? fx.colorA : fx.colorB).cg(0.55)
            let clear = fx.colorA.cg(0)
            let at = Double(i) / Double(n)
            colors += [clear, c, clear]
            stops += [NSNumber(value: at), NSNumber(value: at + 0.5 / Double(n)), NSNumber(value: at + 1 / Double(n))]
        }
        rays.colors = colors
        rays.locations = stops
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0; spin.toValue = 2 * Double.pi
        spin.duration = 60 / max(fx.wall.speed, 0.1)
        spin.repeatCount = .infinity
        rays.addFX(spin, forKey: nil)
        root.addSublayer(rays)
        let glow = CAGradientLayer()
        glow.type = .radial
        glow.frame = root.bounds
        glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
        glow.colors = [RGB.white.cg(0.85), fx.colorA.cg(0.4), fx.colorA.cg(0)]
        glow.locations = [0, 0.15, 0.6]
        root.addSublayer(glow)
        return root
    }

    /// Big soft blobs that rise, swell and sink, like wax in a lamp.
    static func lavaLamp(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        root.addSublayer(base(size, fx.colorB.mix(.black, 0.55).cg(), fx.colorA.mix(.black, 0.7).cg()))
        let speed = max(fx.wall.speed, 0.1)
        for i in 0..<7 {
            let d = size.width * CGFloat(0.18 + Warps.noise(i, 5) * 0.2)
            let blob = CAGradientLayer()
            blob.type = .radial
            blob.bounds = CGRect(x: 0, y: 0, width: d, height: d * 1.15)
            blob.startPoint = CGPoint(x: 0.5, y: 0.5); blob.endPoint = CGPoint(x: 1, y: 1)
            let c = i % 2 == 0 ? fx.colorA : fx.colorB.mix(.white, 0.2)
            blob.colors = [c.mix(.white, 0.25).cg(0.95), c.cg(0.75), c.cg(0)]
            blob.locations = [0, 0.55, 1]
            let x = size.width * CGFloat(0.1 + Warps.noise(i, 7) * 0.8)
            blob.position = CGPoint(x: x, y: -d)
            let rise = CAKeyframeAnimation(keyPath: "position")
            rise.values = [CGPoint(x: x, y: -d), CGPoint(x: x + d * 0.3, y: size.height * 0.5), CGPoint(x: x - d * 0.2, y: size.height + d),
                           CGPoint(x: x + d * 0.1, y: size.height * 0.45), CGPoint(x: x, y: -d)].map { NSValue(point: $0) }
            rise.calculationMode = .cubic
            rise.duration = (40 + Double(i) * 6) / speed
            rise.repeatCount = .infinity
            rise.timeOffset = rise.duration * Warps.noise(i, 9)
            blob.addFX(rise, forKey: nil)
            let swell = CABasicAnimation(keyPath: "transform.scale")
            swell.fromValue = 0.85; swell.toValue = 1.2
            swell.duration = 5 + Double(i); swell.autoreverses = true; swell.repeatCount = .infinity
            blob.addFX(swell, forKey: "swell")
            root.addSublayer(blob)
        }
        return root
    }
}
