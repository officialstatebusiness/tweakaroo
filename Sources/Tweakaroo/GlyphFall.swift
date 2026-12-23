import AppKit
import QuartzCore

/// Glyph Fall: columns of Tweakaroo's own runes with light running down them. The runes are made up
/// here from straight strokes on a small grid (no font, typeface, footage or artwork from anywhere else).
///
/// How it works: every column is a strip of runes that never moves. Behind the strips, bright blocks
/// (a near-white tip with a fading tail) drop one cell at a time, and the strips act as a stencil, so
/// only the runes under a block light up. A few runes in each strip change now and then.
enum GlyphFall {
    /// The strokes a rune can use, on a 2 x 3 grid of points (x 0...2, y 0...3).
    private static let strokes: [(CGPoint, CGPoint)] = [
        (CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 3)), (CGPoint(x: 2, y: 0), CGPoint(x: 2, y: 3)), (CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 3)),
        (CGPoint(x: 0, y: 3), CGPoint(x: 2, y: 3)), (CGPoint(x: 0, y: 1.5), CGPoint(x: 2, y: 1.5)), (CGPoint(x: 0, y: 0), CGPoint(x: 2, y: 0)),
        (CGPoint(x: 0, y: 3), CGPoint(x: 2, y: 1.5)), (CGPoint(x: 0, y: 1.5), CGPoint(x: 2, y: 0)), (CGPoint(x: 2, y: 3), CGPoint(x: 0, y: 1.5)),
        (CGPoint(x: 1, y: 3), CGPoint(x: 2, y: 2)), (CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0)), (CGPoint(x: 0.6, y: 2.2), CGPoint(x: 1.4, y: 2.2)),
    ]

    /// 48 runes, each 2 to 4 strokes, the same on every run.
    static let glyphs: [[Int]] = {
        var seed: UInt64 = 0x7EA4A800
        func next(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        var out: [[Int]] = []
        var seen = Set<[Int]>()
        while out.count < 48 {
            let count = 2 + next(3)
            let rune = Set((0..<count).map { _ in next(strokes.count) }).sorted()
            if rune.count >= 2, seen.insert(rune).inserted { out.append(rune) }
        }
        return out
    }()

    /// One column's glyphs as a white-on-clear image, top row first.
    private static func strip(_ cells: [(glyph: Int, alpha: Double)], cell: CGSize, scale: CGFloat) -> CGImage? {
        let w = Int(cell.width * scale), h = Int(cell.height * CGFloat(cells.count) * scale)
        guard w > 0, h > 0 else { return nil }
        // The strip is only a stencil, so one byte per pixel (coverage only) is enough: a quarter of the
        // memory of a full-colour image. Falls back to full colour if this Mac refuses that format.
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
            ?? CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let ctx else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        let top = cell.height * CGFloat(cells.count)
        ctx.setLineCap(.square)
        ctx.setLineWidth(1.7)
        let unit = CGSize(width: cell.width * 0.26, height: cell.height * 0.2)
        for (row, c) in cells.enumerated() {
            let origin = CGPoint(x: cell.width / 2 - unit.width, y: top - (CGFloat(row) + 0.5) * cell.height - unit.height * 1.5)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: c.alpha))
            for i in glyphs[c.glyph] {
                let (p, q) = strokes[i]
                ctx.move(to: CGPoint(x: origin.x + p.x * unit.width, y: origin.y + p.y * unit.height))
                ctx.addLine(to: CGPoint(x: origin.x + q.x * unit.width, y: origin.y + q.y * unit.height))
            }
            ctx.strokePath()
        }
        return ctx.makeImage()
    }

    static func layer(_ fx: FX, size: CGSize, scale: CGFloat) -> CALayer {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.masksToBounds = true
        root.backgroundColor = fx.colorA.mix(.black, 0.97).cg(0.94)

        let speed = max(fx.wall.speed, 0.1)
        let cell = CGSize(width: 17, height: 19)
        let cols = Int(ceil(size.width / cell.width))
        let rows = Int(ceil(size.height / cell.height)) + 1
        let stripHeight = CGFloat(rows) * cell.height
        let top = size.height                              // strips hang from the top edge

        // A small pool of strips, each in a few versions that differ by a handful of glyphs.
        var pool: [[CGImage]] = []
        for _ in 0..<10 {
            var cells = (0..<rows).map { _ in (glyph: Int.random(in: 0..<glyphs.count), alpha: Double.random(in: 0.5...1)) }
            var versions: [CGImage] = []
            for _ in 0..<3 {
                if let image = strip(cells, cell: cell, scale: scale) { versions.append(image) }
                for _ in 0..<max(2, rows / 8) {
                    cells[Int.random(in: 0..<rows)] = (Int.random(in: 0..<glyphs.count), Double.random(in: 0.5...1))
                }
            }
            if !versions.isEmpty { pool.append(versions) }
        }
        guard !pool.isEmpty else { return root }

        let lights = CALayer()                             // the falling blocks of light
        lights.frame = root.bounds
        let stencil = CALayer()                            // every column's glyphs
        stencil.frame = root.bounds

        let tip = fx.colorA.mix(.white, 0.82).cg()
        let body = [fx.colorA.mix(.white, 0.25).cg(1), fx.colorA.cg(0.8), fx.colorA.mix(.black, 0.25).cg(0.45), fx.colorA.cg(0)]

        for c in 0..<cols {
            let x = CGFloat(c) * cell.width
            let versions = pool[Int.random(in: 0..<pool.count)]
            let glyphLayer = CALayer()
            glyphLayer.frame = CGRect(x: x, y: top - stripHeight, width: cell.width, height: stripHeight)
            glyphLayer.contents = versions[0]
            glyphLayer.contentsScale = scale
            if versions.count > 1 {
                let change = CAKeyframeAnimation(keyPath: "contents")
                change.values = versions
                change.calculationMode = .discrete
                change.duration = Double(versions.count) * Double.random(in: 0.2...0.6)
                change.repeatCount = .infinity
                change.timeOffset = Double.random(in: 0..<change.duration)
                glyphLayer.addFX(change, forKey: "change")
            }
            stencil.addSublayer(glyphLayer)

            let stepTime = Double.random(in: 0.045...0.115) / speed
            for _ in 0..<Int.random(in: 1...2) {
                let trail = Int.random(in: 7...30)
                let height = CGFloat(trail) * cell.height
                let drop = CALayer()
                drop.anchorPoint = .zero                   // position = bottom-left corner = the leading glyph
                drop.bounds = CGRect(x: 0, y: 0, width: cell.width, height: height)
                drop.position = CGPoint(x: x, y: top)      // resting place: just above the screen
                let tail = CAGradientLayer()
                tail.frame = CGRect(x: 0, y: cell.height, width: cell.width, height: height - cell.height)
                tail.colors = body
                tail.locations = [0, 0.12, 0.6, 1]
                tail.startPoint = CGPoint(x: 0.5, y: 0)
                tail.endPoint = CGPoint(x: 0.5, y: 1)
                let lead = CALayer()
                lead.frame = CGRect(x: 0, y: 0, width: cell.width, height: cell.height)
                lead.backgroundColor = tip
                drop.addSublayer(tail)
                drop.addSublayer(lead)

                let steps = rows + trail
                let fall = CAKeyframeAnimation(keyPath: "position.y")
                fall.values = (0...steps).map { top - CGFloat($0) * cell.height }
                fall.calculationMode = .discrete           // one whole cell per step, never in between
                fall.duration = Double(steps + 1) * stepTime
                let cycle = CAAnimationGroup()
                cycle.animations = [fall]
                cycle.duration = fall.duration + Double.random(in: 0.2...4) / speed
                cycle.repeatCount = .infinity
                cycle.timeOffset = Double.random(in: 0..<cycle.duration)
                drop.addFX(cycle, forKey: "fall")
                lights.addSublayer(drop)
            }
        }
        lights.mask = stencil
        root.addSublayer(lights)
        return root
    }
}
