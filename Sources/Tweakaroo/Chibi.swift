import SwiftUI

// Chibi characters: little big-headed dancers drawn from plain shapes (circles, capsules, curves),
// posed by Tweakaroo's own dance curves. No images, models or artwork from anywhere else.
//
// How a frame is made: a dance turns the time into a Pose (how high the body bounces, how far it
// leans, where each arm and leg points, whether the eyes are happy-closed). The character's drawing
// then places its parts from that pose: legs from the hips, body, arms from the shoulders, then the big
// head with its own features (ears, hood, helmet, hat…) on top.

enum ChibiKind: String, CaseIterable, Identifiable, Codable {
    case mochi, bolt, pip, boo, nova, hop, rex, zap
    var id: String { rawValue }
    var name: String {
        switch self {
        case .mochi: return "Mochi"
        case .bolt: return "Bolt"
        case .pip: return "Pip"
        case .boo: return "Boo"
        case .nova: return "Nova"
        case .hop: return "Hop"
        case .rex: return "Rex"
        case .zap: return "Zap"
        }
    }
    var blurb: String {
        switch self {
        case .mochi: return "Cat-hood kid"
        case .bolt: return "Tiny robot"
        case .pip: return "Happy frog"
        case .boo: return "Friendly ghost"
        case .nova: return "Little astronaut"
        case .hop: return "Bunny-hood kid"
        case .rex: return "Baby dino"
        case .zap: return "Small wizard"
        }
    }
    /// Main colour, second colour, skin/face colour.
    var colors: (Color, Color, Color) {
        switch self {
        case .mochi: return (Color(red: 1, green: 0.62, blue: 0.75), Color(red: 1, green: 0.9, blue: 0.95), Color(red: 1, green: 0.88, blue: 0.8))
        case .bolt: return (Color(red: 0.55, green: 0.7, blue: 0.85), Color(red: 0.3, green: 0.95, blue: 1), Color(red: 0.75, green: 0.85, blue: 0.95))
        case .pip: return (Color(red: 0.45, green: 0.85, blue: 0.4), Color(red: 0.85, green: 1, blue: 0.6), Color(red: 0.55, green: 0.9, blue: 0.5))
        case .boo: return (Color(white: 0.97), Color(red: 0.75, green: 0.8, blue: 1), Color(white: 0.97))
        case .nova: return (Color(white: 0.95), Color(red: 1, green: 0.55, blue: 0.2), Color(red: 1, green: 0.85, blue: 0.72))
        case .hop: return (Color(red: 0.85, green: 0.75, blue: 1), Color(red: 1, green: 0.75, blue: 0.85), Color(red: 1, green: 0.88, blue: 0.8))
        case .rex: return (Color(red: 0.35, green: 0.75, blue: 0.55), Color(red: 1, green: 0.85, blue: 0.4), Color(red: 0.5, green: 0.85, blue: 0.62))
        case .zap: return (Color(red: 0.45, green: 0.35, blue: 0.95), Color(red: 1, green: 0.85, blue: 0.2), Color(red: 1, green: 0.86, blue: 0.75))
        }
    }
}

enum ChibiDance: String, CaseIterable, Identifiable, Codable {
    case mix, bop, wave, spin, shuffle, jump, robot, sway, cheer
    var id: String { rawValue }
    var name: String {
        switch self {
        case .mix: return "Party mix"
        case .bop: return "Head bop"
        case .wave: return "Wave"
        case .spin: return "Spin"
        case .shuffle: return "Side shuffle"
        case .jump: return "Jump"
        case .robot: return "Robot"
        case .sway: return "Sway"
        case .cheer: return "Cheer"
        }
    }
}

/// Where everything points at one moment. Angles are in radians (0 = straight down for limbs).
struct Pose {
    var lift: CGFloat = 0          // body height above the floor, in character heights
    var lean: CGFloat = 0          // whole-body tilt
    var headTilt: CGFloat = 0
    var armL: CGFloat = 0.25, armR: CGFloat = -0.25
    var legL: CGFloat = 0.05, legR: CGFloat = -0.05
    var squash: CGFloat = 1        // < 1 squashed, > 1 stretched
    var turn: CGFloat = 1          // horizontal scale: 1 facing you, -1 flipped (a spin passes through 0)
    var slide: CGFloat = 0         // sideways step, in character widths
    var happy = false              // eyes closed in a smile
    var mouthOpen: CGFloat = 0
}

enum Choreo {
    /// The pose for a dance at time `t` (seconds). `seed` shifts each character so a crowd isn't in sync.
    static func pose(_ dance: ChibiDance, _ t: Double, seed: Double) -> Pose {
        let bpm = 112.0
        let beat = (t + seed) * bpm / 60
        let ph = beat.truncatingRemainder(dividingBy: 1)                       // 0..<1 within a beat
        let s = CGFloat(sin(beat * .pi * 2)), c = CGFloat(cos(beat * .pi * 2))
        let bounce = CGFloat(abs(sin(beat * .pi)))
        var p = Pose()
        switch dance == .mix ? mixPick(beat) : dance {
        case .bop, .mix:
            p.lift = bounce * 0.04; p.squash = 1 - (1 - bounce) * 0.08
            p.headTilt = s * 0.18; p.armL = 0.5 + bounce * 0.3; p.armR = -0.5 - bounce * 0.3
            p.happy = ph < 0.15
        case .wave:
            p.lift = bounce * 0.02; p.lean = s * 0.05
            p.armL = 0.3; p.armR = -2.5 + s * 0.45                            // right arm up, waving
            p.headTilt = -0.1 + s * 0.05; p.mouthOpen = 0.5 + 0.5 * bounce
        case .spin:
            let turnPhase = (beat / 4).truncatingRemainder(dividingBy: 1)
            p.turn = CGFloat(cos(turnPhase * .pi * 2))
            p.lift = bounce * 0.05; p.armL = 1.3; p.armR = -1.3
            p.happy = true
        case .shuffle:
            p.slide = s * 0.18; p.lean = -c * 0.08
            p.legL = 0.05 + max(0, s) * 0.5; p.legR = -0.05 - max(0, -s) * 0.5
            p.armL = 0.4 - s * 0.6; p.armR = -0.4 - s * 0.6
            p.lift = bounce * 0.025
        case .jump:
            let j = CGFloat(max(0, sin(beat * .pi)))
            p.lift = j * 0.22
            p.squash = j < 0.15 ? 0.88 : 1 + j * 0.06
            p.armL = 0.3 + j * 2.4; p.armR = -0.3 - j * 2.4
            p.legL = 0.05 + j * 0.25; p.legR = -0.05 - j * 0.25
            p.happy = j > 0.6; p.mouthOpen = j
        case .robot:
            // Stiff and stepped: each limb snaps between a few angles on the beat.
            let step = Int(beat * 2) % 4
            let a: [CGFloat] = [0.2, 1.57, 0.2, -0.4]
            p.armL = a[step]; p.armR = -a[(step + 2) % 4]
            p.headTilt = step % 2 == 0 ? 0.12 : -0.12
            p.lift = 0.01
        case .sway:
            p.lean = s * 0.12; p.headTilt = s * 0.2
            p.armL = 2.6 + s * 0.3; p.armR = -2.6 + s * 0.3                    // both arms up, swaying
            p.lift = bounce * 0.015; p.happy = true
        case .cheer:
            let up = ph < 0.5
            p.armL = up ? 2.7 : 0.9; p.armR = up ? -2.7 : -0.9
            p.lift = up ? 0.07 : 0; p.squash = up ? 1.05 : 0.94
            p.mouthOpen = up ? 1 : 0.3; p.happy = up
        }
        return p
    }

    /// Party mix: a different move every four beats.
    private static func mixPick(_ beat: Double) -> ChibiDance {
        let moves: [ChibiDance] = [.bop, .wave, .shuffle, .jump, .spin, .robot, .sway, .cheer]
        return moves[Int(beat / 4) % moves.count]
    }
}

/// One character, drawn into whatever size it's given.
struct ChibiView: View {
    let kind: ChibiKind
    var dance: ChibiDance = .mix
    var seed: Double = 0
    var paused = false

    var body: some View {
        // 24 drawings a second is smooth for a dance and keeps a desk full of dancers light.
        let hz = Double(min(Perf.effective.fps.hz ?? 24, 24))
        TimelineView(.animation(minimumInterval: 1 / hz, paused: paused)) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSinceReferenceDate
                ChibiDraw.draw(kind, Choreo.pose(dance, t, seed: seed), blink: (t + seed * 3).truncatingRemainder(dividingBy: 3.7) < 0.12,
                               in: &ctx, size: size)
            }
        }
    }
}

enum ChibiDraw {
    static func draw(_ k: ChibiKind, _ p: Pose, blink: Bool, in ctx: inout GraphicsContext, size: CGSize) {
        let H = min(size.height, size.width * 1.15) * 0.92          // character height
        let (main, second, skin) = k.colors
        let floorY = size.height * 0.96
        let cx = size.width / 2 + p.slide * H * 0.5

        // Floor shadow, smaller when off the ground.
        let sh = (1 - p.lift * 2.5) * H * 0.42
        ctx.fill(Path(ellipseIn: CGRect(x: cx - sh / 2, y: floorY - H * 0.03, width: sh, height: H * 0.06)), with: .color(.black.opacity(0.22)))

        var c = ctx
        c.translateBy(x: cx, y: floorY - p.lift * H)
        c.rotate(by: .radians(Double(p.lean)))
        c.scaleBy(x: p.turn * (2 - p.squash), y: p.squash)

        let legLen = H * 0.16, bodyH = H * 0.26, bodyW = H * 0.3
        let hipY = -legLen, shoulderY = hipY - bodyH * 0.8
        let headR = H * 0.27, headY = hipY - bodyH - headR * 0.82
        let outline = Color.black.opacity(0.18)

        func limb(from: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat, color: Color, end: Color?) {
            let to = CGPoint(x: from.x + sin(angle) * length, y: from.y + cos(angle) * length)
            var path = Path()
            path.move(to: from); path.addLine(to: to)
            c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            if let end { c.fill(Path(ellipseIn: CGRect(x: to.x - width * 0.62, y: to.y - width * 0.62, width: width * 1.24, height: width * 1.24)), with: .color(end)) }
        }

        // Tail (behind everything) for the dino.
        if k == .rex {
            var tail = Path()
            tail.move(to: CGPoint(x: -bodyW * 0.3, y: hipY - bodyH * 0.2))
            tail.addQuadCurve(to: CGPoint(x: -bodyW * 1.1, y: hipY + legLen * 0.2), control: CGPoint(x: -bodyW * 0.9, y: hipY - bodyH * 0.5))
            c.stroke(tail, with: .color(main), style: StrokeStyle(lineWidth: H * 0.07, lineCap: .round))
        }

        // Legs (the ghost floats on a wavy hem instead).
        if k != .boo {
            let legColor = k == .nova ? main : (k == .bolt ? Color(white: 0.55) : main.opacity(0.95))
            limb(from: CGPoint(x: -bodyW * 0.22, y: hipY), angle: p.legL, length: legLen, width: H * 0.075, color: legColor, end: second.opacity(0.9))
            limb(from: CGPoint(x: bodyW * 0.22, y: hipY), angle: p.legR, length: legLen, width: H * 0.075, color: legColor, end: second.opacity(0.9))
        }

        // Body
        let bodyRect = CGRect(x: -bodyW / 2, y: hipY - bodyH, width: bodyW, height: bodyH * (k == .boo ? 1.35 : 1.05))
        switch k {
        case .bolt:
            c.fill(Path(roundedRect: bodyRect, cornerRadius: bodyW * 0.12), with: .color(main))
            c.fill(Path(roundedRect: bodyRect.insetBy(dx: bodyW * 0.25, dy: bodyH * 0.25), cornerRadius: 3), with: .color(second.opacity(0.8)))
        case .boo:
            var hem = Path(roundedRect: bodyRect, cornerRadius: bodyW * 0.45)
            hem = hem.union(Path(ellipseIn: CGRect(x: bodyRect.minX, y: bodyRect.maxY - bodyH * 0.35, width: bodyW * 0.36, height: bodyH * 0.35)))
            c.fill(hem, with: .color(main))
        case .zap:
            var robe = Path()
            robe.move(to: CGPoint(x: -bodyW * 0.35, y: bodyRect.minY))
            robe.addLine(to: CGPoint(x: bodyW * 0.35, y: bodyRect.minY))
            robe.addLine(to: CGPoint(x: bodyW * 0.62, y: bodyRect.maxY))
            robe.addLine(to: CGPoint(x: -bodyW * 0.62, y: bodyRect.maxY))
            robe.closeSubpath()
            c.fill(robe, with: .color(main))
            c.fill(Path(ellipseIn: CGRect(x: -bodyW * 0.08, y: bodyRect.midY - bodyW * 0.08, width: bodyW * 0.16, height: bodyW * 0.16)), with: .color(second))
        default:
            c.fill(Path(roundedRect: bodyRect, cornerRadius: bodyW * 0.42), with: .color(main))
            if k == .nova { c.fill(Path(roundedRect: CGRect(x: -bodyW * 0.18, y: bodyRect.minY + bodyH * 0.3, width: bodyW * 0.36, height: bodyH * 0.3), cornerRadius: 4), with: .color(second)) }
            if k == .pip || k == .rex { c.fill(Path(ellipseIn: bodyRect.insetBy(dx: bodyW * 0.22, dy: bodyH * 0.18)), with: .color(second.opacity(0.85))) }
        }

        // Arms. Lowered arms go behind the big head; raised ones (hands up, waving) are drawn in front of
        // it, swung a little outwards so they read clearly beside it.
        let armColor = k == .bolt ? Color(white: 0.55) : main
        let hand = k == .bolt ? second : (k == .nova ? Color(white: 0.85) : skin)
        func arm(_ side: CGFloat, _ angle: CGFloat) {
            let raised = abs(angle) > 1.6
            // A raised arm points up and out on its own side (about 40 degrees from straight up), so the hand
            // shows beside the big head instead of across the face; the pose's angle still nudges it.
            let a = raised ? side * (2.3 + (abs(angle) - 2.5) * 0.6) : angle
            limb(from: CGPoint(x: side * bodyW * 0.48, y: shoulderY), angle: a, length: H * (raised ? 0.2 : 0.16),
                 width: H * 0.068, color: armColor, end: hand)
        }
        if abs(p.armL) <= 1.6 { arm(-1, p.armL) }
        if abs(p.armR) <= 1.6 { arm(1, p.armR) }

        // Head
        var h = c
        h.translateBy(x: 0, y: headY)
        h.rotate(by: .radians(Double(p.headTilt)))
        head(k, &h, r: headR, main: main, second: second, skin: skin, outline: outline, pose: p, blink: blink)
        if abs(p.armL) > 1.6 { arm(-1, p.armL) }
        if abs(p.armR) > 1.6 { arm(1, p.armR) }
    }

    private static func head(_ k: ChibiKind, _ h: inout GraphicsContext, r: CGFloat, main: Color, second: Color, skin: Color, outline: Color, pose p: Pose, blink: Bool) {
        let circle = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
        func tri(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Path { var t = Path(); t.move(to: a); t.addLine(to: b); t.addLine(to: c); t.closeSubpath(); return t }

        // Behind the head: ears, hood, hat brim, antenna.
        switch k {
        case .mochi:
            for sx in [-1.0, 1.0] as [CGFloat] {
                h.fill(tri(CGPoint(x: sx * r * 0.85, y: -r * 0.35), CGPoint(x: sx * r * 0.55, y: -r * 1.25), CGPoint(x: sx * r * 0.15, y: -r * 0.8)), with: .color(main))
                h.fill(tri(CGPoint(x: sx * r * 0.7, y: -r * 0.5), CGPoint(x: sx * r * 0.55, y: -r * 1.05), CGPoint(x: sx * r * 0.3, y: -r * 0.78)), with: .color(second))
            }
        case .hop:
            for sx in [-1.0, 1.0] as [CGFloat] {
                h.fill(Path(roundedRect: CGRect(x: sx * r * 0.45 - r * 0.2, y: -r * 2.0, width: r * 0.4, height: r * 1.3), cornerRadius: r * 0.2), with: .color(main))
                h.fill(Path(roundedRect: CGRect(x: sx * r * 0.45 - r * 0.1, y: -r * 1.85, width: r * 0.2, height: r * 1.0), cornerRadius: r * 0.1), with: .color(second))
            }
        case .bolt:
            var ant = Path(); ant.move(to: CGPoint(x: 0, y: -r * 0.9)); ant.addLine(to: CGPoint(x: 0, y: -r * 1.35))
            h.stroke(ant, with: .color(Color(white: 0.5)), lineWidth: r * 0.08)
            h.fill(Path(ellipseIn: CGRect(x: -r * 0.13, y: -r * 1.5, width: r * 0.26, height: r * 0.26)), with: .color(second))
        case .rex:
            for i in 0..<3 {
                let x = -r * 0.5 + CGFloat(i) * r * 0.45
                h.fill(tri(CGPoint(x: x - r * 0.18, y: -r * 0.85), CGPoint(x: x, y: -r * 1.2), CGPoint(x: x + r * 0.18, y: -r * 0.85)), with: .color(second))
            }
        default: break
        }

        // The head itself.
        switch k {
        case .bolt:
            h.fill(Path(roundedRect: circle.insetBy(dx: r * 0.05, dy: r * 0.12), cornerRadius: r * 0.3), with: .color(main))
        case .pip:
            h.fill(Path(ellipseIn: CGRect(x: -r * 1.1, y: -r * 0.8, width: r * 2.2, height: r * 1.7)), with: .color(main))
            for sx in [-1.0, 1.0] as [CGFloat] { h.fill(Path(ellipseIn: CGRect(x: sx * r * 0.5 - r * 0.38, y: -r * 1.15, width: r * 0.76, height: r * 0.7)), with: .color(main)) }
        case .nova:
            h.fill(Path(ellipseIn: circle.insetBy(dx: -r * 0.12, dy: -r * 0.12)), with: .color(Color(white: 0.96)))
            h.fill(Path(ellipseIn: circle.insetBy(dx: r * 0.12, dy: r * 0.12)), with: .color(skin))
        case .mochi, .hop:
            h.fill(Path(ellipseIn: circle), with: .color(main))                                      // hood
            h.fill(Path(ellipseIn: circle.insetBy(dx: r * 0.2, dy: r * 0.22).offsetBy(dx: 0, dy: r * 0.08)), with: .color(skin))
        case .zap:
            h.fill(Path(ellipseIn: circle.insetBy(dx: r * 0.05, dy: r * 0.05)), with: .color(skin))
        default:
            h.fill(Path(ellipseIn: circle), with: .color(main))
        }

        // Face
        let eyeY = k == .pip ? -r * 0.78 : r * 0.05
        let eyeX = k == .pip ? r * 0.5 : r * 0.36
        let eyeW = r * 0.3, eyeH = r * 0.4
        for sx in [-1.0, 1.0] as [CGFloat] {
            let e = CGRect(x: sx * eyeX - eyeW / 2, y: eyeY - eyeH / 2, width: eyeW, height: eyeH)
            if k == .bolt {
                h.fill(Path(roundedRect: e.insetBy(dx: 0, dy: eyeH * 0.25), cornerRadius: 3), with: .color(second))
            } else if p.happy || blink {
                var arc = Path()
                arc.move(to: CGPoint(x: e.minX, y: e.midY + (p.happy ? eyeH * 0.1 : 0)))
                arc.addQuadCurve(to: CGPoint(x: e.maxX, y: e.midY + (p.happy ? eyeH * 0.1 : 0)),
                                 control: CGPoint(x: e.midX, y: e.midY - (p.happy ? eyeH * 0.5 : -eyeH * 0.05)))
                h.stroke(arc, with: .color(Color(white: 0.15)), style: StrokeStyle(lineWidth: r * 0.07, lineCap: .round))
            } else {
                h.fill(Path(ellipseIn: e), with: .color(Color(white: 0.12)))
                h.fill(Path(ellipseIn: CGRect(x: e.minX + eyeW * 0.15, y: e.minY + eyeH * 0.12, width: eyeW * 0.42, height: eyeH * 0.36)), with: .color(.white))
                h.fill(Path(ellipseIn: CGRect(x: e.midX + eyeW * 0.08, y: e.midY + eyeH * 0.12, width: eyeW * 0.2, height: eyeH * 0.16)), with: .color(.white.opacity(0.8)))
            }
        }
        // Cheeks
        if k != .bolt {
            for sx in [-1.0, 1.0] as [CGFloat] {
                h.fill(Path(ellipseIn: CGRect(x: sx * r * 0.62 - r * 0.14, y: r * 0.3, width: r * 0.28, height: r * 0.16)), with: .color(Color.pink.opacity(0.45)))
            }
        }
        // Mouth: a small smile that opens into a round "o" when the dance asks.
        let mouthY = k == .pip ? r * 0.25 : r * 0.42
        if p.mouthOpen > 0.3 {
            let mw = r * (0.16 + 0.12 * p.mouthOpen)
            h.fill(Path(ellipseIn: CGRect(x: -mw / 2, y: mouthY - mw * 0.3, width: mw, height: mw * 0.8)), with: .color(Color(red: 0.55, green: 0.15, blue: 0.2)))
        } else {
            var m = Path()
            let w = k == .pip ? r * 0.55 : r * 0.22
            m.move(to: CGPoint(x: -w / 2, y: mouthY)); m.addQuadCurve(to: CGPoint(x: w / 2, y: mouthY), control: CGPoint(x: 0, y: mouthY + r * 0.15))
            h.stroke(m, with: .color(Color(white: 0.2)), style: StrokeStyle(lineWidth: r * 0.06, lineCap: .round))
        }

        // In front of the head: helmet glare, wizard hat.
        switch k {
        case .nova:
            var glare = Path()
            glare.addArc(center: .zero, radius: r * 0.98, startAngle: .degrees(200), endAngle: .degrees(250), clockwise: false)
            h.stroke(glare, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: r * 0.08, lineCap: .round))
            h.stroke(Path(ellipseIn: circle.insetBy(dx: -r * 0.12, dy: -r * 0.12)), with: .color(second), lineWidth: r * 0.06)
        case .zap:
            h.fill(Path(ellipseIn: CGRect(x: -r * 1.2, y: -r * 0.95, width: r * 2.4, height: r * 0.4)), with: .color(main))
            h.fill(tri(CGPoint(x: -r * 0.75, y: -r * 0.8), CGPoint(x: r * 0.2, y: -r * 2.1), CGPoint(x: r * 0.75, y: -r * 0.8)), with: .color(main))
            h.fill(star(at: CGPoint(x: r * 0.05, y: -r * 1.3), r: r * 0.18), with: .color(second))
        case .boo:
            h.fill(Path(ellipseIn: CGRect(x: -r * 0.85, y: -r * 0.85, width: r * 0.5, height: r * 0.3)), with: .color(.white.opacity(0.7)))
        default: break
        }
    }

    private static func star(at c: CGPoint, r: CGFloat) -> Path {
        var p = Path()
        for i in 0..<10 {
            let rr = i % 2 == 0 ? r : r * 0.45
            let a = CGFloat(i) * .pi / 5 - .pi / 2
            let pt = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}
