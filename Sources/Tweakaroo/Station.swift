import SwiftUI

// Tweakaroo's own windows: the "space office" look.
//
// A bright office on a station above the Earth, drawn the way glossy screens were drawn around the
// turn of the century (gel buttons with a split highlight, glass panels, sky and water blues), with
// porcelain blue and white, jade, a round moon gate, cloud scrolls and window lattice. Everything is
// drawn here in code: no pictures, nothing animated while you are not touching it.
//
// This is only how Tweakaroo's own windows look. The themes and skins you put on your desktop are
// separate and unchanged. The look Tweakaroo had before is still here as "Classic dark".

/// How Tweakaroo's own windows are drawn.
enum AppLook: String, Option {
    case station = "Space office", night = "Night shift", classic = "Classic dark"

    var blurb: String {
        switch self {
        case .station: return "Bright porcelain and glass, with a window onto space."
        case .night: return "The same office with the lights down."
        case .classic: return "The dark look from before, in your theme's colours."
        }
    }
}

final class LookStore: ObservableObject {
    static let shared = LookStore()
    private static let key = "app.look"
    /// Checks: draw in this look without reading or saving the choice.
    static var override: AppLook?

    @Published var look: AppLook {
        didSet {
            guard look != oldValue, !AppState.ephemeral, LookStore.override == nil else { return }
            UserDefaults.standard.set(look.rawValue, forKey: LookStore.key)
        }
    }

    private init() {
        if let forced = LookStore.override {
            look = forced
        } else if !AppState.ephemeral, let raw = UserDefaults.standard.string(forKey: LookStore.key), let saved = AppLook(rawValue: raw) {
            look = saved
        } else {
            look = .station
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

// MARK: - Colours and fonts

/// Every colour the panel uses, for the look that is switched on.
enum Look {
    static var mode: AppLook { LookStore.shared.look }
    static var classic: Bool { mode == .classic }
    static var night: Bool { mode == .night }
    static var scheme: ColorScheme { mode == .station ? .light : .dark }

    private static func pick(_ station: Color, _ night: Color, _ classic: Color) -> Color {
        switch mode { case .station: return station; case .night: return night; case .classic: return classic }
    }

    // Named colours of the set.
    static let cobalt = Color(hex: 0x1F4E8C), porcelainBlue = Color(hex: 0x6E9BD1), porcelain = Color(hex: 0xF4F1EA)
    static let ink = Color(hex: 0x0E1420), silver = Color(hex: 0xC9CED6), jade = Color(hex: 0x5FA37E), jadeDeep = Color(hex: 0x2F6B4F)
    static let copper = Color(hex: 0xB87333), aqua = Color(hex: 0x2AA3EC), sky = Color(hex: 0xBFE6FB), tangerine = Color(hex: 0xFF9A3D)

    /// Behind everything on the right-hand side.
    static var bg: Color { pick(Color(hex: 0xE4EFF7), Color(hex: 0x081120), Color(red: 0.045, green: 0.05, blue: 0.07)) }
    /// The left-hand list (Classic only: the other looks draw a rail).
    static var side: Color { pick(Color(hex: 0x235C9E), Color(hex: 0x10274A), Color(red: 0.03, green: 0.033, blue: 0.05)) }
    /// A card.
    static var card: Color { pick(Color(hex: 0xF7FBFE), Color(hex: 0x101B2E), Color(red: 0.085, green: 0.092, blue: 0.125)) }
    /// Hairlines.
    static var line: Color { pick(Color(hex: 0xC2D5E4), Color(hex: 0x243955), Color.white.opacity(0.08)) }
    /// The edge of a card or a button.
    static var rim: Color { pick(Color(hex: 0x9FBBD2), Color(hex: 0x34527A), Color.white.opacity(0.08)) }
    /// Main text.
    static var text: Color { pick(Color(hex: 0x0E1A2C), Color(hex: 0xE8F2FB), .white) }
    /// Quieter text.
    static var dim: Color { pick(Color(hex: 0x506684), Color(hex: 0x8FA7C4), Color.white.opacity(0.55)) }
    /// Card headings.
    static var heading: Color { pick(cobalt, Color(hex: 0x9CCBFF), AppState.shared.fx.colorA.color) }
    /// The colour of switched-on things. Classic uses your theme's primary colour, as it always did.
    static var accent: Color { pick(Color(hex: 0x1F8FE0), Color(hex: 0x4DB8FF), AppState.shared.fx.colorA.color) }
    /// Text on top of the accent colour.
    static var onAccent: Color { pick(.white, Color(hex: 0x04121F), .black) }
    /// A quiet tile or an unselected chip.
    static var tile: Color { pick(Color.white.opacity(0.75), Color.white.opacity(0.05), Color.white.opacity(0.05)) }
    static var field: Color { pick(.white, Color.white.opacity(0.06), Color.white.opacity(0.06)) }
    /// Warnings.
    static var warn: Color { pick(Color(hex: 0xB4560A), Color(hex: 0xFFB05C), .orange) }
    /// A soft shadow under cards and buttons.
    static var shade: Color { pick(Color(hex: 0x1F4E8C, alpha: 0.13), Color.black.opacity(0.35), .clear) }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .monospaced) }
    /// Headings: rounded in the office looks, the plain system face in Classic.
    static func title(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: size, weight: weight, design: classic ? .default : .rounded) }

    // MARK: Gel

    enum Tone { case plain, hover, blue, jade, sun, red }

    private static func split(_ c: [UInt32]) -> LinearGradient {
        LinearGradient(stops: [.init(color: Color(hex: c[0]), location: 0), .init(color: Color(hex: c[1]), location: 0.46),
                               .init(color: Color(hex: c[2]), location: 0.54), .init(color: Color(hex: c[3]), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// The glossy fill with a split highlight: lighter above the middle, deeper just below it.
    static func gel(_ tone: Tone) -> LinearGradient {
        switch tone {
        case .plain: return split(night ? [0x36537A, 0x243C5F, 0x182C4B, 0x203758] : [0xFFFFFF, 0xF2F8FC, 0xDFECF5, 0xEAF4FA])
        case .hover: return split(night ? [0x416290, 0x2C4870, 0x1E3558, 0x284268] : [0xFFFFFF, 0xE6F4FD, 0xCFE7F7, 0xE0F1FB])
        case .blue: return split([0xA5DCFF, 0x55B1EF, 0x2190DE, 0x4AA9E8])
        case .jade: return split([0xA9ECD0, 0x58C49B, 0x2FA57B, 0x4DBB92])
        case .sun: return split([0xFFD9A8, 0xFFB05C, 0xFF9230, 0xFFA64D])
        case .red: return split([0xFFB1A1, 0xF0624C, 0xDC3D27, 0xEC5A43])
        }
    }

    static func gelRim(_ tone: Tone) -> Color {
        switch tone {
        case .plain, .hover: return rim
        case .blue: return Color(hex: 0x1873BD)
        case .jade: return Color(hex: 0x23805F)
        case .sun: return Color(hex: 0xD9761C)
        case .red: return Color(hex: 0xB32E1B)
        }
    }

    static func gelText(_ tone: Tone) -> Color {
        switch tone {
        case .plain, .hover: return night ? Color(hex: 0xE8F2FB) : cobalt
        case .blue, .jade, .red: return .white
        case .sun: return Color(hex: 0x3B1D00)
        }
    }

    /// A glass panel.
    static var glass: LinearGradient {
        night ? LinearGradient(colors: [Color(hex: 0x142238), Color(hex: 0x0E1929)], startPoint: .top, endPoint: .bottom)
              : LinearGradient(colors: [Color(hex: 0xFCFEFF), Color(hex: 0xEEF6FB)], startPoint: .top, endPoint: .bottom)
    }

    /// The cobalt glass rail down the left.
    static var rail: LinearGradient {
        night ? LinearGradient(stops: [.init(color: Color(hex: 0x16335C), location: 0), .init(color: Color(hex: 0x10274A), location: 0.55), .init(color: Color(hex: 0x0B1D3A), location: 1)], startPoint: .leading, endPoint: .trailing)
              : LinearGradient(stops: [.init(color: Color(hex: 0x2F74BD), location: 0), .init(color: Color(hex: 0x235C9E), location: 0.55), .init(color: Color(hex: 0x1B4A84), location: 1)], startPoint: .leading, endPoint: .trailing)
    }

    /// Jade to aqua to cobalt: the line under bars and banners.
    static let ribbon = LinearGradient(colors: [Color(hex: 0x5FA37E), Color(hex: 0x2AA3EC), Color(hex: 0x1F4E8C)], startPoint: .leading, endPoint: .trailing)
}

// MARK: - Shapes

/// A shape's outline as a filled band: the shape a little larger, with the shape a little smaller cut out.
struct Ring<Inside: Shape>: Shape {
    let shape: Inside
    let width: CGFloat

    func path(in rect: CGRect) -> Path {
        var band = shape.path(in: rect.insetBy(dx: -width / 2, dy: -width / 2))
        band.addPath(shape.path(in: rect.insetBy(dx: width / 2, dy: width / 2)))
        return band
    }
}

extension Shape {
    /// A hairline round the shape. It is filled, not stroked, on purpose: a stroked capsule comes out
    /// with a short straight tick at each end (seen in the renders before and after this look, and
    /// a rounded join does not cure it); a filled band cannot have one.
    func rim<S: ShapeStyle>(_ style: S, _ width: CGFloat = 1) -> some View {
        Ring(shape: self, width: width).fill(style, style: FillStyle(eoFill: true))
    }
}

/// A gel surface: a capsule, or a rounded box when `radius` is given.
struct Gel: View {
    var tone = Look.Tone.plain
    var radius: CGFloat?

    var body: some View {
        let shape = radius.map { AnyShape(RoundedRectangle(cornerRadius: $0, style: .continuous)) } ?? AnyShape(Capsule())
        shape.fill(Look.gel(tone))
            .overlay(shape.rim(LinearGradient(colors: [Color.white.opacity(Look.night ? 0.22 : 0.9), Color.white.opacity(0)], startPoint: .top, endPoint: .center)).padding(1))
            .overlay(shape.rim(Look.gelRim(tone)))
            .shadow(color: Look.shade, radius: 1.5, y: 1)
    }
}

/// A gel button that lights up under the pointer and dips when pressed.
struct GelButtonStyle: ButtonStyle {
    var tone = Look.Tone.plain
    var radius: CGFloat?
    var padH: CGFloat = 14
    var padV: CGFloat = 6

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    private struct Face: View {
        let style: GelButtonStyle
        let configuration: ButtonStyleConfiguration
        @State private var over = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Look.gelText(style.tone))
                .padding(.horizontal, style.padH).padding(.vertical, style.padV)
                .background(Gel(tone: style.tone == .plain && over ? .hover : style.tone, radius: style.radius))
                .brightness(configuration.isPressed ? -0.06 : (over && style.tone != .plain ? 0.04 : 0))
                .opacity(enabled ? 1 : 0.45)
                .contentShape(Rectangle())
                .onHover { over = $0 }
        }
    }
}

/// The on/off switch: a jade gel track with a white gel knob.
struct GelSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? AnyShapeStyle(Look.gel(.jade)) : AnyShapeStyle(Look.night ? Color(hex: 0x0B1626) : Color(hex: 0xCBD9E6)))
                    .overlay(Capsule().rim(configuration.isOn ? Look.gelRim(.jade) : Look.rim))
                Circle().fill(Look.night ? Look.gel(.hover) : Look.gel(.plain))
                    .overlay(Circle().stroke(Look.rim, lineWidth: 0.5))
                    .shadow(color: Color.black.opacity(0.22), radius: 1, y: 1)
                    .padding(2)
            }
            .frame(width: 42, height: 24)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

/// Window lattice as a rule: a stepped fret that fades out along its length.
struct LatticeRule: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let unit: CGFloat = 16, top = r.minY + 0.5, bottom = r.maxY - 0.5
        var x = r.minX
        p.move(to: CGPoint(x: x, y: bottom))
        while x + unit <= r.maxX {
            p.addLine(to: CGPoint(x: x + 4, y: bottom))
            p.addLine(to: CGPoint(x: x + 4, y: top))
            p.addLine(to: CGPoint(x: x + 12, y: top))
            p.addLine(to: CGPoint(x: x + 12, y: bottom))
            p.addLine(to: CGPoint(x: x + unit, y: bottom))
            x += unit
        }
        p.addLine(to: CGPoint(x: r.maxX, y: bottom))
        return p
    }
}

/// A window screen: upright and level bars with small square knots where they would be tied.
struct LatticeScreen: Shape {
    var cell: CGFloat = 22
    func path(in r: CGRect) -> Path {
        var p = Path()
        let cols = Int((r.width / cell).rounded(.up)), rows = Int((r.height / cell).rounded(.up))
        for c in 0...max(cols, 1) {
            let x = r.minX + CGFloat(c) * cell
            p.move(to: CGPoint(x: x, y: r.minY)); p.addLine(to: CGPoint(x: x, y: r.maxY))
        }
        for row in 0...max(rows, 1) {
            let y = r.minY + CGFloat(row) * cell
            p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y))
        }
        // Every other crossing carries a small square, the way lattice screens are pieced together.
        let k = cell * 0.28
        for c in 0...max(cols, 1) {
            for row in 0...max(rows, 1) where (c + row) % 2 == 0 {
                p.addRect(CGRect(x: r.minX + CGFloat(c) * cell - k / 2, y: r.minY + CGFloat(row) * cell - k / 2, width: k, height: k))
            }
        }
        return p
    }
}

/// A cloud scroll: a curl that winds in on itself, with a trailing tail.
struct CloudScroll: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * w, y: r.minY + y * h) }
        // The tail sweeps in from the left, rises over two humps, then winds into the curl on the right.
        p.move(to: pt(0.0, 0.86))
        p.addCurve(to: pt(0.30, 0.62), control1: pt(0.10, 0.90), control2: pt(0.22, 0.80))
        p.addCurve(to: pt(0.50, 0.34), control1: pt(0.26, 0.38), control2: pt(0.42, 0.28))
        p.addCurve(to: pt(0.84, 0.22), control1: pt(0.56, 0.08), control2: pt(0.78, 0.06))
        p.addCurve(to: pt(0.80, 0.70), control1: pt(1.02, 0.36), control2: pt(0.98, 0.66))
        p.addCurve(to: pt(0.62, 0.50), control1: pt(0.66, 0.74), control2: pt(0.58, 0.60))
        p.addCurve(to: pt(0.78, 0.44), control1: pt(0.65, 0.40), control2: pt(0.74, 0.38))
        p.addCurve(to: pt(0.74, 0.56), control1: pt(0.82, 0.50), control2: pt(0.78, 0.56))
        return p
    }
}

/// The logo: a round moon gate looking out on the Earth's edge, with the bolt in the doorway.
struct MoonGateLogo: View {
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(hex: 0x040A1A), Color(hex: 0x0F3466)], startPoint: .top, endPoint: .bottom))
                Circle().fill(RadialGradient(colors: [Color(hex: 0x2A86D6), Color(hex: 0x7FD0F7), Color(hex: 0xE4F8FF)], center: .center, startRadius: s * 0.3, endRadius: s * 0.62))
                    .frame(width: s * 1.25, height: s * 1.25)
                    .offset(y: s * 0.86)
                Bolt().fill(LinearGradient(colors: [.white, Color(hex: 0xFFD9A8), Color(hex: 0xFF9A3D)], startPoint: .top, endPoint: .bottom))
                    .frame(width: s * 0.5, height: s * 0.62)
                    .shadow(color: Color(hex: 0xFF9A3D, alpha: 0.6), radius: s * 0.06)
            }
            .frame(width: s, height: s)
            .clipShape(Circle())
            .overlay(Circle().stroke(Look.gel(.plain), lineWidth: max(s * 0.085, 1.5)))
            .overlay(Circle().stroke(Color(hex: 0x1B4A84, alpha: 0.55), lineWidth: 0.5))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// The view out of the office window: night sky, stars and the bright edge of the Earth, behind a
/// lattice screen. Drawn once for its size; nothing in it moves.
struct SpaceWindow: View {
    var lattice = true

    var body: some View {
        Canvas(opaque: true, rendersAsynchronously: false) { ctx, size in
            let all = CGRect(origin: .zero, size: size)
            ctx.fill(Path(all), with: .linearGradient(Gradient(stops: [.init(color: Color(hex: 0x040A1A), location: 0), .init(color: Color(hex: 0x081A3A), location: 0.48), .init(color: Color(hex: 0x0F3466), location: 1)]),
                                                      startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            // Stars: the same ones every time.
            var seed: UInt64 = 0x51A7E0FFCE
            func rnd() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((seed >> 33) % 10_000) / 10_000
            }
            for _ in 0..<Int(size.width / 9) {
                let p = CGPoint(x: rnd() * size.width, y: rnd() * size.height * 0.9)
                let d = 0.6 + rnd() * 1.3
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: d, height: d)), with: .color(Color.white.opacity(0.25 + Double(rnd()) * 0.6)))
            }
            // The Earth's edge, rising from the lower right.
            let radius = max(size.width * 0.62, 320)
            let centre = CGPoint(x: size.width * 0.70, y: size.height + radius * 0.80)
            for (grow, alpha) in [(26.0, 0.05), (16.0, 0.09), (8.0, 0.16), (3.0, 0.3)] {
                let g = CGFloat(grow)
                ctx.fill(Path(ellipseIn: CGRect(x: centre.x - radius - g, y: centre.y - radius - g, width: (radius + g) * 2, height: (radius + g) * 2)),
                         with: .color(Color(hex: 0x7FD0F7, alpha: alpha)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)),
                     with: .radialGradient(Gradient(stops: [.init(color: Color(hex: 0x1B62B3), location: 0), .init(color: Color(hex: 0x2A86D6), location: 0.90),
                                                            .init(color: Color(hex: 0x7FD0F7), location: 0.975), .init(color: Color(hex: 0xE4F8FF), location: 1)]),
                                           center: centre, startRadius: 0, endRadius: radius))
            // A few soft cloud bands on the planet, following its curve.
            for (inset, alpha) in [(10.0, 0.16), (22.0, 0.10), (38.0, 0.07)] {
                let rr = radius - CGFloat(inset)
                var arc = Path()
                arc.addArc(center: centre, radius: rr, startAngle: .degrees(-118), endAngle: .degrees(-62), clockwise: false)
                ctx.stroke(arc, with: .color(Color.white.opacity(alpha)), style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [46, 30, 18, 40]))
            }
            if lattice {
                // The lattice screen at the right-hand end of the window, fading towards the middle.
                let wide = min(size.width * 0.34, 300)
                let box = CGRect(x: size.width - wide, y: -4, width: wide + 4, height: size.height + 8)
                ctx.drawLayer { layer in
                    layer.clipToLayer { mask in
                        mask.fill(Path(box), with: .linearGradient(Gradient(colors: [.clear, .white]), startPoint: CGPoint(x: box.minX, y: 0), endPoint: CGPoint(x: box.maxX, y: 0)))
                    }
                    layer.stroke(LatticeScreen(cell: 24).path(in: box), with: .color(Color(hex: 0xF4F1EA, alpha: 0.34)), lineWidth: 1.5)
                }
            }
        }
    }
}

/// The cobalt rail's backdrop: glass gradient, a bright inner edge and cloud scrolls low down.
struct RailBackdrop: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(Look.rail)
            VStack(spacing: -6) {
                CloudScroll().stroke(Color.white.opacity(0.10), style: StrokeStyle(lineWidth: 2, lineCap: .round)).frame(width: 150, height: 70).offset(x: 44)
                CloudScroll().stroke(Color.white.opacity(0.07), style: StrokeStyle(lineWidth: 2, lineCap: .round)).frame(width: 190, height: 84).scaleEffect(x: -1).offset(x: -30)
            }
            .padding(.bottom, 92)
            .allowsHitTesting(false)
            HStack(spacing: 0) {
                Spacer()
                Rectangle().fill(Color.white.opacity(Look.night ? 0.08 : 0.22)).frame(width: 1)
            }
        }
    }
}
