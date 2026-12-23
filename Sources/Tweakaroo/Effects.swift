import AppKit
import QuartzCore

// MARK: - Particle sprites (all drawn here; white, tinted by the emitter)

enum Sprite {
    static func image(_ px: Int, _ draw: (CGContext, CGFloat) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(ctx, CGFloat(px))
        return ctx.makeImage()!
    }

    private static func white(_ a: CGFloat) -> CGColor { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }

    static let dot: CGImage = image(64) { ctx, s in
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [white(1), white(0.4), white(0)] as CFArray, locations: [0, 0.3, 1])!
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: s / 2, options: [])
    }

    static let star: CGImage = image(64) { ctx, s in
        let c = CGPoint(x: s / 2, y: s / 2)
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [white(0.6), white(0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: s * 0.3, options: [])
        let path = CGMutablePath()
        for i in 0..<8 {
            let r = i % 2 == 0 ? s * 0.5 : s * 0.07
            let a = CGFloat(i) * .pi / 4
            let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        ctx.addPath(path); ctx.setFillColor(white(1)); ctx.fillPath()
    }

    static let ring: CGImage = image(64) { ctx, s in
        ctx.setStrokeColor(white(1)); ctx.setLineWidth(s * 0.07)
        ctx.strokeEllipse(in: CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.08, dy: s * 0.08))
        ctx.setFillColor(white(0.12))
        ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.1, dy: s * 0.1))
    }

    static let square: CGImage = image(32) { ctx, s in
        ctx.setFillColor(white(1))
        ctx.fill(CGRect(x: s * 0.15, y: s * 0.3, width: s * 0.7, height: s * 0.4))
    }
}

// MARK: - The overlay layer tree for one screen

/// Everything drawn above the user's windows on one screen. Pure layers, no window, so the same
/// tree can be rendered off screen for checking.
final class FXLayers {
    let root = CALayer()
    let size: CGSize
    let menuBarHeight: CGFloat
    let scale: CGFloat
    private(set) var fx = FX()

    private let filterHost = CALayer(), menuHost = CALayer(), edgeHost = CALayer(), borderHost = CALayer()
    private let trailHost = CALayer(), clickHost = CALayer(), bannerHost = CALayer()

    private var emitter: CAEmitterLayer?
    private var ribbon: CAShapeLayer?
    private var ribbonGlow: CAShapeLayer?
    private var points: [(p: CGPoint, t: CFTimeInterval)] = []
    private var borderMask: CAShapeLayer?
    private var borderHolder: CALayer?
    private var borderSpinner: CAGradientLayer?
    private var lastBorder: CGRect?
    private var borderSize = CGSize.zero

    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    private var center: CGPoint { CGPoint(x: size.width / 2, y: size.height / 2) }

    init(size: CGSize, menuBarHeight: CGFloat, scale: CGFloat) {
        self.size = size
        self.menuBarHeight = menuBarHeight
        self.scale = scale
        root.frame = CGRect(origin: .zero, size: size)
        for host in [filterHost, menuHost, edgeHost, borderHost, trailHost, clickHost, bannerHost] {
            host.frame = root.bounds
            root.addSublayer(host)
        }
    }

    // MARK: Settings

    func update(old: FX?, new: FX) {
        fx = new
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let base = old == nil || old!.master != new.master || old!.colorA != new.colorA || old!.colorB != new.colorB
        if base || old!.filter != new.filter { buildFilter() }
        if base || old!.menuBar != new.menuBar { buildMenuBar() }
        if base || old!.edge != new.edge { buildEdge() }
        if base || old!.border != new.border { buildBorder() }
        if base || old!.trail != new.trail { buildTrail() }
    }

    // MARK: Helpers

    private func clear(_ host: CALayer) { host.sublayers?.forEach { $0.removeFromSuperlayer() } }

    private func shape() -> CAShapeLayer {
        let s = CAShapeLayer()
        s.contentsScale = scale
        return s
    }

    private func remove(_ layer: CALayer, after seconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { layer.removeFromSuperlayer() }
    }

    /// A conic gradient big enough to cover `rect` at any rotation, spinning if `period` > 0.
    private func spinner(over rect: CGRect, colors: [CGColor], locations: [NSNumber]? = nil, period: Double) -> CAGradientLayer {
        let d = hypot(rect.width, rect.height) + 8
        let g = CAGradientLayer()
        g.type = .conic
        g.frame = CGRect(x: rect.midX - d / 2, y: rect.midY - d / 2, width: d, height: d)
        g.startPoint = CGPoint(x: 0.5, y: 0.5)
        g.endPoint = CGPoint(x: 0.5, y: 0)
        g.colors = colors
        g.locations = locations
        if period > 0 {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = period
            spin.repeatCount = .infinity
            g.addFX(spin, forKey: "spin")
        }
        return g
    }

    private func text(_ string: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> CATextLayer {
        let font = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        let attr = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .kern: 1.5])
        let t = CATextLayer()
        t.string = attr
        t.contentsScale = scale
        t.alignmentMode = .center
        let s = attr.size()
        t.bounds = CGRect(x: 0, y: 0, width: ceil(s.width) + 12, height: ceil(s.height) + 2)
        return t
    }

    private func pulse(_ layer: CALayer, key: String, from: Any, to: Any, duration: Double) {
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.addFX(a, forKey: key)
    }

    // MARK: Filters

    private func buildFilter() {
        clear(filterHost)
        guard fx.master else { return }
        let f = fx.filter
        if f.tint {
            let t = CALayer()
            t.frame = bounds
            t.backgroundColor = fx.colorA.cg(f.tintStrength)
            filterHost.addSublayer(t)
        }
        if f.scanlines {
            let img = NSImage(size: NSSize(width: 4, height: 3), flipped: false) { _ in
                NSColor(white: 0, alpha: 0.22).setFill()
                NSRect(x: 0, y: 0, width: 4, height: 1).fill()
                return true
            }
            let s = CALayer()
            s.frame = bounds
            s.backgroundColor = NSColor(patternImage: img).cgColor
            filterHost.addSublayer(s)
        }
        if f.vignette {
            let v = CAGradientLayer()
            v.type = .radial
            v.frame = bounds
            v.startPoint = CGPoint(x: 0.5, y: 0.5)
            v.endPoint = CGPoint(x: 1.08, y: 1.08)
            v.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: f.vignetteStrength)]
            v.locations = [0, 0.55, 1]
            filterHost.addSublayer(v)
        }
    }

    // MARK: Menu bar tint

    private func buildMenuBar() {
        clear(menuHost)
        guard fx.master, fx.menuBar.on, menuBarHeight > 4 else { return }
        let a = fx.colorA.cg(fx.menuBar.strength), b = fx.colorB.cg(fx.menuBar.strength)
        let g = CAGradientLayer()
        g.frame = CGRect(x: 0, y: size.height - menuBarHeight, width: size.width, height: menuBarHeight)
        g.startPoint = CGPoint(x: 0, y: 0.5)
        g.endPoint = CGPoint(x: 1, y: 0.5)
        g.colors = [a, b, a]
        if fx.menuBar.animated { pulse(g, key: "colors", from: [a, b, a], to: [b, a, b], duration: 3.5) }
        let line = CAGradientLayer()
        line.frame = CGRect(x: 0, y: size.height - menuBarHeight - 1, width: size.width, height: 1.5)
        line.startPoint = g.startPoint
        line.endPoint = g.endPoint
        line.colors = [fx.colorA.cg(0.9), fx.colorB.cg(0.9), fx.colorA.cg(0.9)]
        menuHost.addSublayer(g)
        menuHost.addSublayer(line)
    }

    // MARK: Screen edge glow

    private func buildEdge() {
        clear(edgeHost)
        guard fx.master, fx.edge.style != .off else { return }
        let e = fx.edge
        let a = fx.colorA.cg(), b = fx.colorB.cg(), none = fx.colorA.cg(0)
        let speed = max(e.speed, 0.1)
        let grad: CAGradientLayer
        switch e.style {
        case .off: return
        case .theme: grad = spinner(over: bounds, colors: [a, b, a, b, a], period: 9 / speed)
        case .rainbow: grad = spinner(over: bounds, colors: (0...12).map { RGB.hue(Double($0) / 12).cg() }, period: 7 / speed)
        case .breathe: grad = spinner(over: bounds, colors: [a, b, a, b, a], period: 30 / speed)
        case .chase:
            grad = spinner(over: bounds, colors: [none, none, a, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), none, none, b, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), none],
                           locations: [0, 0.3, 0.44, 0.49, 0.5, 0.8, 0.94, 0.99, 1], period: 3.2 / speed)
        }
        if e.mirror {
            buildMirror(e, period: grad.animation(forKey: "spin")?.duration ?? 3.2, colors: grad.colors, locations: grad.locations)
            return
        }
        let holder = CALayer()
        holder.frame = bounds
        holder.addSublayer(grad)
        // The stroke straddles the screen edge, so the inner half (e.width) shows; the shadow is the soft glow.
        let mask = shape()
        mask.frame = bounds
        mask.path = CGPath(rect: bounds, transform: nil)
        mask.fillColor = nil
        mask.strokeColor = CGColor(gray: 1, alpha: 1)
        mask.lineWidth = e.width * 2
        mask.shadowColor = CGColor(gray: 1, alpha: 1)
        mask.shadowRadius = e.width * 1.6
        mask.shadowOpacity = 1
        mask.shadowOffset = .zero
        holder.mask = mask
        if e.style == .breathe { pulse(holder, key: "opacity", from: 0.2, to: 1.0, duration: 2.2 / speed) }
        edgeHost.addSublayer(holder)
    }

    /// Infinity mirror: the edge light repeated inwards, each reflection smaller, thinner and dimmer,
    /// packed edge to edge down to the centre. Rings are split into phase groups whose lights run at
    /// staggered points, so neighbouring rings never light up in the same place and the lights spiral in.
    /// Cost stays flat however many rings there are: one turning gradient per phase group, masked by
    /// a still picture of that group's rings that the GPU caches.
    private func buildMirror(_ e: FX.Edge, period: CFTimeInterval, colors: [Any]?, locations: [NSNumber]?) {
        let short = min(size.width, size.height)
        let w = CGFloat(e.width)
        let pitch = w * CGFloat(1 + e.mirrorGap)
        // Each reflection is the one outside it scaled about the centre by `k`, so on the short side
        // ring i+1 sits exactly one pitch (scaled) inside ring i.
        let k = max(0.5, 1 - 2 * pitch / short)
        var rings: [(rect: CGRect, width: CGFloat, depth: CGFloat)] = []
        var f: CGFloat = 1
        while short * f > w * 2.5 && rings.count < 600 {
            let rw = size.width * f, rh = size.height * f
            let r = CGRect(x: (size.width - rw) / 2, y: (size.height - rh) / 2, width: rw, height: rh).insetBy(dx: w * f / 2, dy: w * f / 2)
            rings.append((r, w * f, 1 - f))
            f *= k
        }
        guard !rings.isEmpty else { return }
        let groups = 12
        let bands = 10
        for g in 0..<groups {
            let spin = spinner(over: bounds, colors: [], period: 0)
            spin.colors = colors
            spin.locations = locations
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0; turn.toValue = -2 * Double.pi
            turn.duration = period
            turn.repeatCount = .infinity
            turn.timeOffset = period * e.mirrorTwist * Double(g) / Double(groups)
            spin.addFX(turn, forKey: "spin")
            let holder = CALayer()
            holder.frame = bounds
            holder.addSublayer(spin)

            // The mask: this group's rings, in depth bands that each get a little dimmer.
            let mask = CALayer()
            mask.frame = bounds
            for band in 0..<bands {
                let path = CGMutablePath()
                var widthSum: CGFloat = 0, n = 0
                for (i, ring) in rings.enumerated() where i % groups == g && min(bands - 1, Int(ring.depth * CGFloat(bands))) == band {
                    path.addRect(ring.rect)
                    widthSum += ring.width; n += 1
                }
                guard n > 0 else { continue }
                let l = shape()
                l.frame = bounds
                l.path = path
                l.fillColor = nil
                l.strokeColor = CGColor(gray: 1, alpha: 1)
                l.lineWidth = widthSum / CGFloat(n)
                l.opacity = Float(max(0.05, 1 - e.mirrorFade * (Double(band) + 0.5) / Double(bands)))
                mask.addSublayer(l)
            }
            mask.shouldRasterize = true
            mask.rasterizationScale = scale
            holder.mask = mask
            edgeHost.addSublayer(holder)
        }
    }

    // MARK: Front window border

    /// The outline around the front window. Built for following windows smoothly:
    /// - everything (the turning colours, the line, its glow) lives in one holder only as big as the
    ///   window, so following a moving window is a change of position and nothing is drawn again;
    ///   the line and glow are only re-made when the window changes size;
    /// - the glow's outline is handed to Core Animation up front (shadowPath), so it isn't re-measured
    ///   every frame;
    /// - the thin line is always drawn at the screen's full sharpness, whatever the effect resolution.
    private func buildBorder() {
        clear(borderHost)
        borderMask = nil; borderHolder = nil; borderSpinner = nil
        let keep = lastBorder
        lastBorder = nil
        borderSize = .zero
        guard fx.master, fx.border.on else { return }
        let a = fx.colorA.cg(), b = fx.colorB.cg()
        let grad = spinner(over: CGRect(x: 0, y: 0, width: 400, height: 400), colors: [a, b, a, b, a], period: fx.border.animated ? 6 : 0)
        let holder = CALayer()
        holder.addSublayer(grad)
        let sharp = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let mask = CAShapeLayer()
        mask.contentsScale = sharp
        mask.fillColor = nil
        mask.strokeColor = CGColor(gray: 1, alpha: 1)
        mask.lineWidth = fx.border.width
        mask.shadowColor = CGColor(gray: 1, alpha: 1)
        mask.shadowRadius = fx.border.width * 2
        mask.shadowOpacity = 0.9
        mask.shadowOffset = .zero
        holder.mask = mask
        holder.isHidden = true
        borderHost.addSublayer(holder)
        borderMask = mask; borderHolder = holder; borderSpinner = grad
        setBorder(keep)
    }

    var currentBorder: CGRect? { lastBorder }
    /// How many times the line and glow were made again (a change of size), for the checks.
    private(set) var borderRedraws = 0

    /// `rect` is the front window in this screen's own coordinates (bottom-left origin), or nil for none.
    func setBorder(_ rect: CGRect?) {
        guard let mask = borderMask, let holder = borderHolder, rect != lastBorder else { return }
        lastBorder = rect
        CATransaction.begin()
        CATransaction.setDisableActions(true)          // jump straight to the new place: no sliding behind
        if let rect, rect.intersects(bounds) {
            let w = fx.border.width
            // Room around the window for the line (drawn just outside its edge) and the glow.
            let pad = (w * 6).rounded(.up) + 2
            if rect.size != borderSize {
                borderSize = rect.size
                borderRedraws += 1
                let box = CGRect(x: 0, y: 0, width: rect.width + pad * 2, height: rect.height + pad * 2)
                holder.bounds = box
                mask.frame = box
                let r = CGRect(x: pad - w / 2, y: pad - w / 2, width: rect.width + w, height: rect.height + w)
                let radius = min(fx.border.radius + w / 2, min(r.width, r.height) / 2 - 1)
                let path = CGPath(roundedRect: r, cornerWidth: max(radius, 0), cornerHeight: max(radius, 0), transform: nil)
                mask.path = path
                mask.shadowPath = path.copy(strokingWithWidth: w, lineCap: .butt, lineJoin: .round, miterLimit: 4)
                if let g = borderSpinner {
                    // Just big enough to cover the window's outline at any angle while it turns.
                    let d = hypot(r.width, r.height) + w * 6
                    g.bounds = CGRect(x: 0, y: 0, width: d, height: d)
                    g.position = CGPoint(x: box.midX, y: box.midY)
                }
            }
            holder.position = CGPoint(x: rect.midX, y: rect.midY)
            holder.isHidden = false
        } else {
            holder.isHidden = true
        }
        CATransaction.commit()
    }

    // MARK: Cursor trail

    private func buildTrail() {
        clear(trailHost)
        emitter = nil; ribbon = nil; ribbonGlow = nil
        points.removeAll()
        guard fx.master, fx.trail.style != .off else { return }
        let t = fx.trail
        let s = CGFloat(t.size), life = Float(max(t.life, 0.1))

        if t.style == .comet {
            let glow = shape()
            glow.fillColor = fx.colorB.cg(0.5)
            glow.shadowColor = fx.colorB.cg()
            glow.shadowRadius = 9 * s
            glow.shadowOpacity = 1
            glow.shadowOffset = .zero
            let core = shape()
            core.fillColor = fx.colorA.cg(0.95)
            trailHost.addSublayer(glow)
            trailHost.addSublayer(core)
            ribbon = core; ribbonGlow = glow
            return
        }

        let e = CAEmitterLayer()
        e.frame = bounds
        e.emitterShape = .point
        e.emitterPosition = center
        e.birthRate = 0
        let c = CAEmitterCell()
        c.name = "p"
        c.lifetime = life
        c.emissionRange = .pi * 2
        c.alphaSpeed = -1 / life
        switch t.style {
        case .sparkle:
            c.contents = Sprite.star
            c.birthRate = Float(70 * Perf.effective.particles)
            c.velocity = 45; c.velocityRange = 45
            c.scale = 0.32 * s; c.scaleRange = 0.2 * s; c.scaleSpeed = -0.25 * s
            c.spin = 2; c.spinRange = 6
            c.color = fx.colorA.cg()
            c.redRange = 0.25; c.blueRange = 0.25; c.greenRange = 0.25
        case .rainbow:
            c.contents = Sprite.dot
            c.birthRate = Float(150 * Perf.effective.particles)
            c.velocity = 8; c.velocityRange = 14
            c.scale = 0.42 * s; c.scaleSpeed = -0.42 * s / CGFloat(life)
            c.color = RGB.hue(0).cg()
        case .ember:
            c.contents = Sprite.dot
            c.birthRate = Float(110 * Perf.effective.particles)
            c.velocity = 24; c.velocityRange = 30
            c.yAcceleration = 160
            c.scale = 0.2 * s; c.scaleRange = 0.12 * s; c.scaleSpeed = -0.12 * s
            c.color = fx.colorA.cg()
            c.greenRange = 0.3
        case .bubbles:
            c.contents = Sprite.ring
            c.birthRate = Float(28 * Perf.effective.particles)
            c.velocity = 22; c.velocityRange = 22
            c.yAcceleration = 70
            c.scale = 0.22 * s; c.scaleRange = 0.16 * s; c.scaleSpeed = 0.18 * s
            c.color = fx.colorA.mix(.white, 0.3).cg()
            c.blueRange = 0.4; c.redRange = 0.4
        case .off, .comet:
            break
        }
        e.emitterCells = [c]
        trailHost.addSublayer(e)
        emitter = e
    }

    /// Called every frame. `p` is the pointer in this screen's coordinates, or nil when it is on another screen.
    func pointer(_ p: CGPoint?, moved: Bool, now: CFTimeInterval) {
        guard emitter != nil || ribbon != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let e = emitter {
            if let p { e.emitterPosition = p }
            let rate: Float = (p != nil && moved) ? 1 : 0
            if e.birthRate != rate { e.birthRate = rate }
            if fx.trail.style == .rainbow {
                e.setValue(RGB.hue(now * 1.3).cg(), forKeyPath: "emitterCells.p.color")
            }
        }
        if let core = ribbon {
            if let p, moved { points.append((p, now)) }
            let life = fx.trail.life * 0.55
            points.removeAll { now - $0.t > life }
            let pts = points.map(\.p)
            core.path = FXLayers.ribbonPath(pts, width: 11 * fx.trail.size)
            ribbonGlow?.path = FXLayers.ribbonPath(pts, width: 20 * fx.trail.size)
        }
        CATransaction.commit()
    }

    /// A tapered ribbon through `pts`: zero width at the oldest point, full width at the newest.
    static func ribbonPath(_ pts: [CGPoint], width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let n = pts.count
        guard n >= 2 else { return path }
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0..<n {
            let a = pts[max(i - 1, 0)], b = pts[min(i + 1, n - 1)]
            var dx = b.x - a.x, dy = b.y - a.y
            let len = max(hypot(dx, dy), 0.001)
            dx /= len; dy /= len
            let w = width * 0.5 * CGFloat(i) / CGFloat(n - 1)
            left.append(CGPoint(x: pts[i].x - dy * w, y: pts[i].y + dx * w))
            right.append(CGPoint(x: pts[i].x + dy * w, y: pts[i].y - dx * w))
        }
        path.move(to: left[0])
        for p in left.dropFirst() { path.addLine(to: p) }
        for p in right.reversed() { path.addLine(to: p) }
        path.closeSubpath()
        return path
    }

    // MARK: Click effects

    func click(_ p: CGPoint) {
        guard fx.master, fx.click.style != .off else { return }
        let s = CGFloat(fx.click.size)
        switch fx.click.style {
        case .off: break
        case .ripple: ring(at: p, radius: 46 * s, color: fx.colorA, width: 3, duration: 0.55, delay: 0)
        case .shockwave:
            ring(at: p, radius: 70 * s, color: fx.colorA, width: 4, duration: 0.6, delay: 0)
            ring(at: p, radius: 70 * s, color: fx.colorB, width: 3, duration: 0.6, delay: 0.09)
            ring(at: p, radius: 70 * s, color: fx.colorA.mix(.white, 0.5), width: 2, duration: 0.6, delay: 0.18)
            let flash = CALayer()
            flash.bounds = CGRect(x: 0, y: 0, width: 60 * s, height: 60 * s)
            flash.position = p
            flash.contents = Sprite.dot
            flash.opacity = 0
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.9; fade.toValue = 0; fade.duration = 0.3
            flash.addFX(fade, forKey: nil)
            clickHost.addSublayer(flash)
            remove(flash, after: 0.4)
        case .burst:
            oneShot(at: p, additive: false, life: 1.0) { i in
                let c = CAEmitterCell()
                c.contents = i == 0 ? Sprite.dot : Sprite.star
                c.birthRate = Float(420 * Perf.effective.particles)
                c.lifetime = 0.65; c.lifetimeRange = 0.25
                c.velocity = 210 * s; c.velocityRange = 130 * s
                c.emissionRange = .pi * 2
                c.scale = 0.2 * s; c.scaleRange = 0.1 * s; c.scaleSpeed = -0.2 * s
                c.alphaSpeed = -1.5
                c.spinRange = 6
                c.color = (i == 0 ? self.fx.colorA : self.fx.colorB).cg()
                return c
            }
        case .confetti:
            let hues: [RGB] = [fx.colorA, fx.colorB, .hue(0.13), .hue(0.36), .hue(0.6), .hue(0.83)]
            oneShot(at: p, additive: false, life: 1.8, cells: hues.count) { i in
                let c = CAEmitterCell()
                c.contents = Sprite.square
                c.birthRate = Float(110 * Perf.effective.particles)
                c.lifetime = 1.5; c.lifetimeRange = 0.3
                c.velocity = 280 * s; c.velocityRange = 140 * s
                c.emissionRange = .pi * 2
                c.yAcceleration = -620
                c.scale = 0.42 * s; c.scaleRange = 0.2 * s
                c.spin = 3; c.spinRange = 10
                c.alphaSpeed = -0.6
                c.color = hues[i].cg()
                return c
            }
        }
    }

    private func ring(at p: CGPoint, radius: CGFloat, color: RGB, width: CGFloat, duration: Double, delay: Double) {
        let r = shape()
        r.position = p
        r.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2), transform: nil)
        r.fillColor = nil
        r.strokeColor = color.cg()
        r.lineWidth = width
        r.shadowColor = color.cg()
        r.shadowRadius = 6
        r.shadowOpacity = 1
        r.shadowOffset = .zero
        r.opacity = 0
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.12; grow.toValue = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0
        let thin = CABasicAnimation(keyPath: "lineWidth")
        thin.fromValue = width * 1.6; thin.toValue = 0.5
        let group = CAAnimationGroup()
        group.animations = [grow, fade, thin]
        group.duration = duration
        group.beginTime = CACurrentMediaTime() + delay
        group.fillMode = .backwards
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        r.addFX(group, forKey: nil)
        clickHost.addSublayer(r)
        // `backwards` fill would show the first frame during the delay; keep the ring hidden until then.
        if delay > 0 {
            r.isHidden = true
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { r.isHidden = false }
        }
        remove(r, after: duration + delay + 0.05)
    }

    private func oneShot(at p: CGPoint, additive: Bool, life: Double, cells: Int = 2, make: (Int) -> CAEmitterCell) {
        let e = CAEmitterLayer()
        e.frame = bounds
        e.emitterShape = .point
        e.emitterPosition = p
        e.renderMode = additive ? .additive : .unordered
        e.beginTime = CACurrentMediaTime()
        e.emitterCells = (0..<cells).map(make)
        clickHost.addSublayer(e)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { e.birthRate = 0 }
        remove(e, after: life + 0.3)
    }

    // MARK: App animations

    /// The app's icon flies in at the centre of the screen.
    func launchBanner(icon: NSImage?, style: LaunchStyle) {
        guard fx.master, style != .off else { return }
        if style == .cube || style == .flip { launch3D(icon: icon, cube: style == .cube); return }
        let holder = CALayer()
        holder.bounds = CGRect(x: 0, y: 0, width: 360, height: 360)
        holder.position = center
        let mid = CGPoint(x: 180, y: 180)

        if style == .portal {
            let ringHolder = CALayer()
            ringHolder.frame = holder.bounds
            let a = fx.colorA.cg(), b = fx.colorB.cg()
            ringHolder.addSublayer(spinner(over: holder.bounds, colors: [a, b, fx.colorA.cg(0), a, b, fx.colorA.cg(0), a], period: 0.9))
            let mask = shape()
            mask.frame = holder.bounds
            mask.path = CGPath(ellipseIn: holder.bounds.insetBy(dx: 70, dy: 70), transform: nil)
            mask.fillColor = nil
            mask.strokeColor = CGColor(gray: 1, alpha: 1)
            mask.lineWidth = 9
            mask.shadowColor = CGColor(gray: 1, alpha: 1)
            mask.shadowRadius = 12; mask.shadowOpacity = 1; mask.shadowOffset = .zero
            ringHolder.mask = mask
            ringHolder.opacity = 0
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [0.2, 1.0, 1.0, 1.5]; scale.keyTimes = [0, 0.3, 0.75, 1]
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.2, 0.75, 1]
            let g = CAAnimationGroup()
            g.animations = [scale, fade]; g.duration = 1.1
            ringHolder.addFX(g, forKey: nil)
            holder.addSublayer(ringHolder)
        } else {
            for (i, color) in [fx.colorA, fx.colorB].enumerated() {
                let r = shape()
                r.position = mid
                r.path = CGPath(ellipseIn: CGRect(x: -150, y: -150, width: 300, height: 300), transform: nil)
                r.fillColor = nil
                r.strokeColor = color.cg()
                r.lineWidth = 4
                r.opacity = 0
                let grow = CABasicAnimation(keyPath: "transform.scale")
                grow.fromValue = 0.25; grow.toValue = 1
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0.9; fade.toValue = 0
                let g = CAAnimationGroup()
                g.animations = [grow, fade]; g.duration = 0.8
                g.beginTime = CACurrentMediaTime() + Double(i) * 0.12
                g.timingFunction = CAMediaTimingFunction(name: .easeOut)
                r.addFX(g, forKey: nil)
                holder.addSublayer(r)
            }
        }

        let iconLayer = CALayer()
        iconLayer.bounds = CGRect(x: 0, y: 0, width: 128, height: 128)
        iconLayer.position = mid
        iconLayer.contents = icon
        iconLayer.contentsGravity = .resizeAspect
        iconLayer.shadowColor = fx.colorA.cg()
        iconLayer.shadowRadius = 22; iconLayer.shadowOpacity = 0.9; iconLayer.shadowOffset = .zero
        iconLayer.opacity = 0
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.25, 1.18, 1.0, 1.0, 1.35]; scale.keyTimes = [0, 0.25, 0.4, 0.78, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.2, 0.78, 1]
        let g = CAAnimationGroup()
        g.animations = [scale, fade]; g.duration = 1.1
        iconLayer.addFX(g, forKey: nil)
        holder.addSublayer(iconLayer)

        bannerHost.addSublayer(holder)
        remove(holder, after: 1.2)
    }

    /// 3D launch: the icon rides a turning cube, or flips in like a card.
    private func launch3D(icon: NSImage?, cube: Bool) {
        let stage = CALayer()
        stage.bounds = CGRect(x: 0, y: 0, width: 400, height: 400)
        stage.position = center
        var p = CATransform3DIdentity
        p.m34 = -1 / 700
        stage.sublayerTransform = p
        let side: CGFloat = 170
        let body: CALayer
        if cube {
            let c = SkinBackdrops.cubeLayer(side: side, color: fx.colorA, fill: 0.18)
            for face in c.sublayers ?? [] {
                face.contents = icon
                face.contentsGravity = .resizeAspect
                face.cornerRadius = 18
            }
            body = c
        } else {
            let card = CALayer()
            card.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            card.contents = icon
            card.contentsGravity = .resizeAspect
            card.borderColor = fx.colorA.cg(); card.borderWidth = 3; card.cornerRadius = 26
            card.backgroundColor = fx.colorB.cg(0.2)
            card.shadowColor = fx.colorA.cg(); card.shadowRadius = 20; card.shadowOpacity = 0.9; card.shadowOffset = .zero
            body = card
        }
        body.position = CGPoint(x: 200, y: 200)
        let turn = CAKeyframeAnimation(keyPath: "transform.rotation.y")
        turn.values = cube ? [-Double.pi * 1.5, -0.25, 0, Double.pi * 0.5] : [-Double.pi, 0.15, 0, Double.pi / 2]
        turn.keyTimes = [0, 0.45, 0.7, 1]
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [0.3, 1.05, 1, 0.6]
        grow.keyTimes = [0, 0.45, 0.7, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.2, 0.75, 1]
        let g = CAAnimationGroup()
        g.animations = [turn, grow, fade]; g.duration = 1.2
        g.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        body.opacity = 0
        body.addFX(g, forKey: nil)
        stage.addSublayer(body)
        bannerHost.addSublayer(stage)
        remove(stage, after: 1.25)
    }

    /// A small pill that drops from under the menu bar with the app's icon and name.
    func switchHUD(icon: NSImage?, name: String) {
        guard fx.master else { return }
        bannerHost.sublayers?.filter { $0.name == "hud" }.forEach { $0.removeFromSuperlayer() }
        let label = text(name.uppercased(), size: 13, weight: .semibold, color: .white)
        let w = label.bounds.width + 62, h: CGFloat = 40
        let pill = CALayer()
        pill.name = "hud"
        pill.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        pill.cornerRadius = h / 2
        pill.backgroundColor = CGColor(srgbRed: 0.04, green: 0.04, blue: 0.07, alpha: 0.86)
        pill.borderColor = fx.colorA.cg(0.9)
        pill.borderWidth = 1.5
        pill.shadowColor = fx.colorA.cg()
        pill.shadowRadius = 12; pill.shadowOpacity = 0.7; pill.shadowOffset = .zero
        let restY = size.height - menuBarHeight - 22 - h / 2
        pill.position = CGPoint(x: size.width / 2, y: restY)
        let iconLayer = CALayer()
        iconLayer.frame = CGRect(x: 10, y: 6, width: 28, height: 28)
        iconLayer.contents = icon
        iconLayer.contentsGravity = .resizeAspect
        pill.addSublayer(iconLayer)
        label.position = CGPoint(x: 44 + label.bounds.width / 2, y: h / 2)
        pill.addSublayer(label)
        pill.opacity = 0
        let slide = CAKeyframeAnimation(keyPath: "position.y")
        slide.values = [restY + 46, restY, restY, restY + 20]; slide.keyTimes = [0, 0.18, 0.8, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.15, 0.8, 1]
        let g = CAAnimationGroup()
        g.animations = [slide, fade]; g.duration = 1.25
        g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pill.addFX(g, forKey: nil)
        bannerHost.addSublayer(pill)
        remove(pill, after: 1.3)
    }

    /// The screen dims to black with a spinning ring while the Dock and Finder restart.
    func reshell(label: String, duration: Double) {
        let cover = CALayer()
        cover.frame = bounds
        cover.backgroundColor = CGColor(srgbRed: 0.02, green: 0.02, blue: 0.04, alpha: 1)
        let box = CGRect(x: 0, y: 0, width: 86, height: 86)
        let holder = CALayer()
        holder.bounds = box
        holder.position = CGPoint(x: center.x, y: center.y + 18)
        holder.addSublayer(spinner(over: box, colors: [fx.colorA.cg(0), fx.colorA.cg(), fx.colorB.cg()], period: 0.85))
        let mask = shape()
        mask.frame = box
        mask.path = CGPath(ellipseIn: box.insetBy(dx: 7, dy: 7), transform: nil)
        mask.fillColor = nil
        mask.strokeColor = CGColor(gray: 1, alpha: 1)
        mask.lineWidth = 6
        holder.mask = mask
        cover.addSublayer(holder)
        let t = text(label, size: 14, weight: .semibold, color: NSColor(white: 1, alpha: 0.9))
        t.position = CGPoint(x: center.x, y: center.y - 52)
        cover.addSublayer(t)
        cover.opacity = 0
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.12, 0.84, 1]
        fade.duration = duration
        cover.addFX(fade, forKey: nil)
        bannerHost.addSublayer(cover)
        remove(cover, after: duration + 0.05)
    }

    /// A full-screen startup screen in the style of an old PC or a text boot log. Returns how long it runs.
    @discardableResult
    func boot(_ style: BootStyle) -> Double {
        let grey = NSColor(white: 0.78, alpha: 1), white = NSColor.white
        let font = NSFont.monospacedSystemFont(ofSize: 14, weight: .medium)
        func plain(_ s: String, _ color: NSColor = grey) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        }
        var lines: [NSAttributedString] = []
        var step = 0.2
        switch style {
        case .logo:
            return 0
        case .bios:
            var brand = [CChar](repeating: 0, count: 128)
            var length = brand.count
            let chip = sysctlbyname("machdep.cpu.brand_string", &brand, &length, nil, 0) == 0 ? String(cString: brand) : "Unknown"
            let kb = ProcessInfo.processInfo.physicalMemory / 1024
            lines = [
                plain("TWEAKAROO SYSTEM BIOS  v1.0", white), plain(""),
                plain("Main Processor  : \(chip)"),
                plain("Memory Test     : \(kb)K OK"), plain(""),
                plain("Detecting Primary Drive    ... \(FileManager.default.displayName(atPath: "/"))"),
                plain("Detecting Keyboard         ... OK"),
                plain("Detecting Pointing Device  ... OK"), plain(""),
                plain("Starting desktop ...", white),
            ]
            step = 0.22
        case .terminal:
            let hi = NSColor(srgbRed: CGFloat(fx.colorA.r), green: CGFloat(fx.colorA.g), blue: CGFloat(fx.colorA.b), alpha: 1)
            let lo = hi.withAlphaComponent(0.7)
            let kb = ProcessInfo.processInfo.physicalMemory / 1024
            lines = [
                plain("TWEAKAROO UNIFIED CONSOLE  //  BUILD \(Calendar.current.component(.year, from: Date()))", hi), plain(""),
                plain("> INITIALISING PHOSPHOR DISPLAY ........ DONE", lo),
                plain("> MEMORY BANKS ......................... \(kb)K", lo),
                plain("> SECURITY HANDSHAKE ................... ACCEPTED", lo),
                plain("> LOADING SHELL SKIN ................... DONE", lo), plain(""),
                plain("  WELCOME, OPERATOR.", hi),
            ]
            step = 0.2
        case .mission:
            let hi = NSColor(srgbRed: CGFloat(fx.colorA.r), green: CGFloat(fx.colorA.g), blue: CGFloat(fx.colorA.b), alpha: 1)
            let f = DateFormatter(); f.dateFormat = "dd MMM yyyy  HHmm"
            lines = [
                plain("// COMMAND TERMINAL  //  CLEARANCE: OPERATOR", hi), plain(""),
                plain("DATE-TIME GROUP ......... \(f.string(from: Date()).uppercased())"),
                plain("GRID ..................... ONLINE"),
                plain("SENSOR ARRAY ............. NOMINAL"),
                plain("COMMS .................... SECURE"), plain(""),
                plain("BRIEFING COMPLETE. STAND BY.", hi),
            ]
            step = 0.2
        case .hive:
            let hi = NSColor(srgbRed: CGFloat(fx.colorA.r), green: CGFloat(fx.colorA.g), blue: CGFloat(fx.colorA.b), alpha: 1)
            lines = [
                plain("~ hive signal detected ~", hi), plain(""),
                plain("  cells waking ........ 1 / 6 / 36 / 216"),
                plain("  bio-glow ............ rising"),
                plain("  pulse ............... steady"), plain(""),
                plain("~ the hive welcomes you ~", hi),
            ]
            step = 0.24
        case .log:
            let ok = NSColor(srgbRed: 0.3, green: 0.9, blue: 0.4, alpha: 1)
            func done(_ s: String) -> NSAttributedString {
                let m = NSMutableAttributedString(attributedString: plain("[  "))
                m.append(plain("OK", ok)); m.append(plain("  ] " + s))
                return m
            }
            lines = [
                plain("tweakaroo-init 1.0 starting", white),
                done("Mounted home folder."), done("Started display service."), done("Started window compositor."),
                done("Started pointer effects."), done("Started status panel."), done("Loaded theme colours."),
                done("Started effects engine."), done("Reached target: desktop."), plain(""),
                plain("login: welcome back", white),
            ]
            step = 0.13
        }
        let total = Double(lines.count) * step + 1.3
        let cover = CALayer()
        cover.frame = bounds
        cover.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        for (i, line) in lines.enumerated() where line.length > 0 {
            let t = CATextLayer()
            t.string = line
            t.contentsScale = scale
            t.anchorPoint = CGPoint(x: 0, y: 1)
            let s = line.size()
            t.bounds = CGRect(x: 0, y: 0, width: ceil(s.width) + 4, height: ceil(s.height) + 2)
            t.position = CGPoint(x: 44, y: size.height - 64 - CGFloat(i) * 22)
            let appear = CAKeyframeAnimation(keyPath: "opacity")
            appear.values = [0, 1]
            appear.keyTimes = [0, NSNumber(value: Double(i) * step / total), 1]
            appear.calculationMode = .discrete
            appear.duration = total
            t.addFX(appear, forKey: nil)
            cover.addSublayer(t)
        }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]; fade.keyTimes = [0, 0.88, 1]
        fade.duration = total
        cover.opacity = 0
        cover.addFX(fade, forKey: nil)
        bannerHost.addSublayer(cover)
        remove(cover, after: total + 0.05)
        return total
    }

    /// A short flash of the name when Tweakaroo starts.
    func splash(_ label: String) {
        let t = text(label, size: 30, weight: .heavy, color: .white)
        t.position = center
        t.shadowColor = fx.colorA.cg()
        t.shadowRadius = 18; t.shadowOpacity = 1; t.shadowOffset = .zero
        t.opacity = 0
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.6, 1.05, 1.0, 1.25]; scale.keyTimes = [0, 0.25, 0.75, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]; fade.keyTimes = [0, 0.2, 0.75, 1]
        let g = CAAnimationGroup()
        g.animations = [scale, fade]; g.duration = 1.5
        t.addFX(g, forKey: nil)
        bannerHost.addSublayer(t)
        remove(t, after: 1.6)
        ring(at: center, radius: 260, color: fx.colorA, width: 4, duration: 0.9, delay: 0.1)
        ring(at: center, radius: 260, color: fx.colorB, width: 3, duration: 0.9, delay: 0.25)
    }
}

// MARK: - Layers that live in other windows (behind everything, or under the Dock)

enum Backdrop {
    /// The animated layer shown at desktop level, behind every window and the desktop icons.
    static func wallpaper(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        let b = root.bounds
        let speed = max(fx.wall.speed, 0.1)
        let a = fx.colorA, c = fx.colorB

        switch fx.wall.style {
        case .off:
            break

        case .aurora:
            let base = CAGradientLayer()
            base.frame = b
            base.colors = [a.mix(.black, 0.82).cg(0.9), c.mix(.black, 0.75).cg(0.9), a.mix(.black, 0.88).cg(0.9)]
            base.startPoint = CGPoint(x: 0, y: 0)
            base.endPoint = CGPoint(x: 1, y: 1)
            root.addSublayer(base)
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func rnd() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((seed >> 33) % 10_000) / 10_000
            }
            for i in 0..<6 {
                let d = b.width * (0.45 + rnd() * 0.35)
                let blob = CAGradientLayer()
                blob.type = .radial
                blob.bounds = CGRect(x: 0, y: 0, width: d, height: d * 0.8)
                let col = i % 3 == 0 ? a : (i % 3 == 1 ? c : a.mix(c, 0.5))
                blob.colors = [col.cg(0.55), col.cg(0.18), col.cg(0)]
                blob.locations = [0, 0.5, 1]
                blob.startPoint = CGPoint(x: 0.5, y: 0.5)
                blob.endPoint = CGPoint(x: 1, y: 1)
                let pts = (0..<5).map { _ in CGPoint(x: b.width * rnd(), y: b.height * rnd()) }
                blob.position = pts[0]
                let move = CAKeyframeAnimation(keyPath: "position")
                move.values = (pts + [pts[0]]).map { NSValue(point: $0) }
                move.calculationMode = .cubic
                move.duration = (26 + Double(i) * 5) / speed
                move.repeatCount = .infinity
                blob.addFX(move, forKey: nil)
                root.addSublayer(blob)
            }

        case .starfield:
            root.backgroundColor = CGColor(srgbRed: 0.01, green: 0.01, blue: 0.04, alpha: 0.82)
            let glow = CAGradientLayer()
            glow.type = .radial
            glow.frame = b
            glow.colors = [c.cg(0.28), c.cg(0)]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            root.addSublayer(glow)
            let e = CAEmitterLayer()
            e.frame = b
            e.emitterShape = .point
            e.emitterPosition = CGPoint(x: b.midX, y: b.midY)
            e.renderMode = .additive
            let reach = Double(hypot(b.width, b.height) / 2)
            e.emitterCells = (0..<2).map { i in
                let s = CAEmitterCell()
                s.contents = Sprite.dot
                s.birthRate = Float(70 * speed * Perf.effective.particles)
                s.velocity = 90 * speed * (i == 0 ? 1 : 1.9)
                s.velocityRange = 50 * speed
                s.lifetime = Float(reach / (90 * speed * (i == 0 ? 1 : 1.9))) + 1
                s.emissionRange = .pi * 2
                s.scale = 0.02
                s.scaleSpeed = 0.03 * speed * (i == 0 ? 1 : 2)
                s.color = (i == 0 ? RGB.white : a.mix(.white, 0.5)).cg(0.0)
                s.alphaSpeed = Float(0.45 * speed)
                return s
            }
            root.addSublayer(e)

        case .glyphFall:
            return GlyphFall.layer(fx, size: size, scale: scale)
        case .phosphor:
            return SkinBackdrops.phosphor(fx, size: size, scale: scale)
        case .wire3D:
            return SkinBackdrops.wire3D(fx, size: size, scale: scale)
        case .hexHive:
            return SkinBackdrops.hexHive(fx, size: size, scale: scale)
        case .radar:
            return SkinBackdrops.radar(fx, size: size, scale: scale)
        case .confetti: return SkinBackdrops.confetti(fx, size: size, scale: scale)
        case .bubbles: return SkinBackdrops.bubbles(fx, size: size, scale: scale)
        case .rainbowWaves: return SkinBackdrops.rainbowWaves(fx, size: size, scale: scale)
        case .starburst: return SkinBackdrops.starburst(fx, size: size, scale: scale)
        case .lavaLamp: return SkinBackdrops.lavaLamp(fx, size: size, scale: scale)

        case .flat:
            root.backgroundColor = a.cg()

        case .dots:
            root.backgroundColor = RGB(0.085, 0.095, 0.125).cg()
            let glow = CAGradientLayer()
            glow.type = .radial
            glow.frame = b
            glow.colors = [c.cg(0.16), c.cg(0)]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            root.addSublayer(glow)
            let dot = NSImage(size: NSSize(width: 26, height: 26), flipped: false) { _ in
                a.ns.withAlphaComponent(0.45).setFill()
                NSBezierPath(ovalIn: NSRect(x: 12, y: 12, width: 2, height: 2)).fill()
                return true
            }
            let grid = CALayer()
            grid.frame = b
            grid.backgroundColor = NSColor(patternImage: dot).cgColor
            root.addSublayer(grid)

        case .synthGrid:
            let horizon = b.height * 0.44
            let sky = CAGradientLayer()
            sky.frame = CGRect(x: 0, y: horizon, width: b.width, height: b.height - horizon)
            sky.colors = [c.mix(.black, 0.25).cg(0.95), c.mix(.black, 0.72).cg(0.95), RGB(0.03, 0.01, 0.08).cg(0.95)]
            sky.startPoint = CGPoint(x: 0.5, y: 0)
            sky.endPoint = CGPoint(x: 0.5, y: 1)
            root.addSublayer(sky)

            let r = b.height * 0.2
            let sun = CAGradientLayer()
            sun.frame = CGRect(x: b.midX - r, y: horizon - r * 0.35, width: r * 2, height: r * 2)
            sun.colors = [c.cg(), a.cg(), a.mix(.white, 0.45).cg()]
            sun.startPoint = CGPoint(x: 0.5, y: 0)
            sun.endPoint = CGPoint(x: 0.5, y: 1)
            sun.cornerRadius = r
            sun.shadowColor = a.cg()
            sun.shadowRadius = r * 0.5; sun.shadowOpacity = 0.8; sun.shadowOffset = .zero
            root.addSublayer(sun)

            // The floor is a flat grid tilted away from the viewer; its rows slide towards you.
            let floor = CALayer()
            floor.frame = CGRect(x: 0, y: 0, width: b.width, height: horizon)
            floor.masksToBounds = true
            floor.backgroundColor = RGB(0.04, 0.01, 0.09).cg(0.96)
            var perspective = CATransform3DIdentity
            perspective.m34 = -1 / 900
            floor.sublayerTransform = perspective
            let cell: CGFloat = 90
            let depth: CGFloat = 760
            let plane = CALayer()
            plane.bounds = CGRect(x: 0, y: 0, width: b.width * 3, height: depth)
            plane.anchorPoint = CGPoint(x: 0.5, y: 1)
            plane.position = CGPoint(x: b.width / 2, y: horizon)
            plane.transform = CATransform3DMakeRotation(-74 * .pi / 180, 1, 0, 0)
            plane.masksToBounds = true
            let cols = CAShapeLayer()
            cols.contentsScale = scale
            let colPath = CGMutablePath()
            var x: CGFloat = plane.bounds.midX.truncatingRemainder(dividingBy: cell)
            while x <= plane.bounds.width {
                colPath.move(to: CGPoint(x: x, y: 0)); colPath.addLine(to: CGPoint(x: x, y: depth)); x += cell
            }
            cols.path = colPath
            let rows = CAShapeLayer()
            rows.contentsScale = scale
            let rowPath = CGMutablePath()
            var y: CGFloat = 0
            while y <= depth + cell {
                rowPath.move(to: CGPoint(x: 0, y: y)); rowPath.addLine(to: CGPoint(x: plane.bounds.width, y: y)); y += cell
            }
            rows.path = rowPath
            for l in [cols, rows] {
                l.strokeColor = a.cg(0.95)
                l.lineWidth = 1.6
                l.fillColor = nil
                plane.addSublayer(l)
            }
            let slide = CABasicAnimation(keyPath: "position.y")
            slide.fromValue = 0; slide.toValue = -cell
            slide.duration = 0.9 / speed
            slide.repeatCount = .infinity
            rows.addFX(slide, forKey: nil)
            floor.addSublayer(plane)
            root.addSublayer(floor)

            let haze = CAGradientLayer()
            haze.frame = CGRect(x: 0, y: horizon - 70, width: b.width, height: 72)
            haze.colors = [c.cg(0), c.cg(0.55), a.mix(.white, 0.5).cg(0.95)]
            haze.locations = [0, 0.8, 1]
            haze.startPoint = CGPoint(x: 0.5, y: 0)
            haze.endPoint = CGPoint(x: 0.5, y: 1)
            root.addSublayer(haze)
        }
        return root
    }

    /// A coloured glow rising from the screen edge the Dock sits on.
    static func dockGlow(_ fx: FX, size: CGSize, orientation: String) -> CALayer {
        let g = CAGradientLayer()
        g.frame = CGRect(origin: .zero, size: size)
        let s = fx.dock.strength
        let a = [fx.colorA.cg(s), fx.colorA.mix(fx.colorB, 0.5).cg(s * 0.35), fx.colorA.cg(0)]
        let b = [fx.colorB.cg(s), fx.colorB.mix(fx.colorA, 0.5).cg(s * 0.35), fx.colorB.cg(0)]
        g.colors = a
        g.locations = [0, 0.45, 1]
        switch orientation {
        case "left": g.startPoint = CGPoint(x: 0, y: 0.5); g.endPoint = CGPoint(x: 1, y: 0.5)
        case "right": g.startPoint = CGPoint(x: 1, y: 0.5); g.endPoint = CGPoint(x: 0, y: 0.5)
        default: g.startPoint = CGPoint(x: 0.5, y: 0); g.endPoint = CGPoint(x: 0.5, y: 1)
        }
        let swap = CABasicAnimation(keyPath: "colors")
        swap.fromValue = a; swap.toValue = b
        swap.duration = 3
        swap.autoreverses = true
        swap.repeatCount = .infinity
        swap.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        g.addFX(swap, forKey: nil)
        return g
    }
}
