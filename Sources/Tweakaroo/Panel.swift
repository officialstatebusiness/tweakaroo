import SwiftUI

// The colours, gel shapes and the look switch are in Station.swift.

/// The lightning bolt used in the logo and the app icon (drawn here, not a system symbol).
struct Bolt: Shape {
    static let points: [CGPoint] = [
        CGPoint(x: 0.60, y: 0.04), CGPoint(x: 0.20, y: 0.56), CGPoint(x: 0.45, y: 0.56),
        CGPoint(x: 0.37, y: 0.96), CGPoint(x: 0.80, y: 0.41), CGPoint(x: 0.54, y: 0.41),
    ]
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (i, pt) in Bolt.points.enumerated() {
            let q = CGPoint(x: r.minX + pt.x * r.width, y: r.minY + pt.y * r.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - Building blocks
//
// Every tab is made of these six pieces, so the whole window keeps one spacing and one size of
// control: Card (a titled group), Row (a label, an explanation and one control), Switch, Chips (pick
// one of several), Dial (a slider with its value) and Pill (a button).

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @EnvironmentObject var state: AppState

    var body: some View {
        Group {
            if Look.classic {
                VStack(alignment: .leading, spacing: 12) {
                    Text(title.uppercased())
                        .font(Look.mono(11, .bold))
                        .kerning(1.4)
                        .foregroundStyle(state.fx.colorA.color)
                    content
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Look.card))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Look.line, lineWidth: 1))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Circle().fill(Look.gel(.jade)).overlay(Circle().stroke(Look.gelRim(.jade), lineWidth: 0.5)).frame(width: 10, height: 10)
                        Text(title).font(Look.title(14)).foregroundStyle(Look.heading)
                        LatticeRule().stroke(Look.rim, lineWidth: 1).frame(height: 6)
                            .mask(LinearGradient(colors: [.black.opacity(0.9), .clear], startPoint: .leading, endPoint: .trailing))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    content
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Look.glass).shadow(color: Look.shade, radius: 5, y: 2))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Look.rim.opacity(0.85), lineWidth: 1))
            }
        }
        .id(Card.anchor(title))
    }

    /// Where the search jumps to.
    static func anchor(_ title: String) -> String { "card:" + title }
}

struct Row<Control: View>: View {
    let title: String
    var detail: String = ""
    var badge: String = ""
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Look.text)
                    if !badge.isEmpty {
                        Text(badge).font(Look.mono(9, .bold)).foregroundStyle(Look.dim)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .overlay(Capsule().rim(Look.classic ? Look.line : Look.rim))
                            .help(badge == "RESHELL" ? "Shows after the next Reshell (the button at the bottom left)." : "Shows the next time the app is opened.")
                    }
                }
                if !detail.isEmpty {
                    Text(detail).font(.system(size: 11)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
    }
}

/// A line of quiet explanation under the controls of a card.
struct Note: View {
    let text: String
    var size: CGFloat = 11
    init(_ text: String, size: CGFloat = 11) { self.text = text; self.size = size }
    var body: some View {
        Text(text).font(.system(size: size)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
    }
}

struct Switch: View {
    @Binding var isOn: Bool
    @EnvironmentObject var state: AppState
    var body: some View {
        if Look.classic {
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).tint(state.fx.colorA.color)
        } else {
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(GelSwitchStyle())
        }
    }
}

struct Chips<T: Option>: View {
    @Binding var selection: T
    @EnvironmentObject var state: AppState

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(Array(T.allCases)) { option in
                let on = option == selection
                if Look.classic {
                    Button { selection = option } label: {
                        Text(option.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(on ? Color.black : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(on ? state.fx.colorA.color : Color.white.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? Color.clear : Look.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                } else {
                    Button { selection = option } label: {
                        Text(option.label).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GelButtonStyle(tone: on ? .blue : .plain, padH: 8, padV: 7))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

struct Dial: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0
    var unit: String = ""
    var percent = false
    var labelWidth: CGFloat = 150
    @EnvironmentObject var state: AppState

    private var shown: String {
        if percent { return "\(Int((value * 100).rounded()))%" }
        let text = step >= 1 ? String(Int(value.rounded())) : String(format: step > 0 && step < 0.01 ? "%.3f" : "%.2f", value)
        return unit.isEmpty ? text : text + " " + unit
    }

    /// Snaps to `step` here instead of in the slider, which would draw a tick mark for every step.
    private var snapped: Binding<Double> {
        Binding(get: { value }, set: { new in
            let v = step > 0 ? (new / step).rounded() * step : new
            value = min(max(v, range.lowerBound), range.upperBound)
        })
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Look.text)
                .frame(width: labelWidth, alignment: .leading)
            Slider(value: snapped, in: range).tint(Look.accent)
                .accessibilityLabel(title).accessibilityValue(shown)
            Text(shown).font(Look.mono(11)).foregroundStyle(Look.dim).frame(width: 64, alignment: .trailing)
        }
    }
}

struct Pill: View {
    let title: String
    var filled = false
    /// The one thing a card is for (Record, Take over): the tangerine button in the office looks.
    var main = false
    let action: () -> Void
    @EnvironmentObject var state: AppState
    var body: some View {
        if Look.classic {
            Button(action: action) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(filled || main ? Color.black : .white)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(filled || main ? state.fx.colorA.color : Color.white.opacity(0.08)))
                    .overlay(Capsule().rim(filled || main ? Color.clear : Look.line))
            }
            .buttonStyle(.plain)
        } else {
            Button(title, action: action).buttonStyle(GelButtonStyle(tone: main ? .sun : (filled ? .blue : .plain)))
        }
    }
}

/// A tile you click to add or pick something (widget kinds, templates, characters).
struct TileBack: ViewModifier {
    func body(content: Content) -> some View {
        if Look.classic {
            content
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Look.line, lineWidth: 1))
        } else {
            content.background(Gel(tone: .plain, radius: 10))
        }
    }
}

// MARK: - One system tweak

struct TweakRow: View {
    let tweak: Tweak
    @EnvironmentObject var store: TweakStore
    @EnvironmentObject var state: AppState

    private var badge: String {
        switch tweak.restart {
        case .none: return ""
        case .apps: return "NEXT OPEN"
        default: return "RESHELL"
        }
    }

    var body: some View {
        switch tweak.control {
        case .toggle:
            Row(title: tweak.title, detail: tweak.detail, badge: badge) {
                Switch(isOn: Binding(get: { store.isOn(tweak) }, set: { store.set(tweak, on: $0) }))
            }
        case .slider(let range, let step, _, let unit, _):
            VStack(alignment: .leading, spacing: 4) {
                Dial(title: tweak.title, value: Binding(get: { store.number(tweak) }, set: { store.set(tweak, number: $0) }),
                     range: range, step: step, unit: unit, labelWidth: 250)
                if !tweak.detail.isEmpty {
                    Text(tweak.detail).font(.system(size: 11)).foregroundStyle(Look.dim)
                }
            }
        case .choice(let options, _):
            Row(title: tweak.title, detail: tweak.detail, badge: badge) {
                Picker("", selection: Binding(get: { store.choice(tweak) }, set: { store.set(tweak, choice: $0) })) {
                    ForEach(options.indices, id: \.self) { Text(options[$0].label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }
}

struct TweakList: View {
    let tab: Tab
    @EnvironmentObject var store: TweakStore

    private var sections: [String] {
        var seen: [String] = []
        for t in Tweak.all where t.tab == tab && !seen.contains(t.section) { seen.append(t.section) }
        return seen
    }

    var body: some View {
        // Reading `revision` makes the rows re-read their values after every change.
        let _ = store.revision
        ForEach(sections, id: \.self) { section in
            Card(title: section) {
                ForEach(Tweak.all.filter { $0.tab == tab && $0.section == section }) { TweakRow(tweak: $0) }
            }
        }
    }
}

// MARK: - Tabs

struct ThemesTab: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var store: TweakStore

    private func binding(_ path: WritableKeyPath<FX, RGB>) -> Binding<Color> {
        Binding(get: { state.fx[keyPath: path].color }, set: { state.fx[keyPath: path] = RGB(NSColor($0)) })
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
            ForEach(Theme.all) { theme in
                let active = state.fx.theme == theme.id
                Button { state.apply(theme) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(LinearGradient(colors: theme.id == "stock" ? [Color.gray.opacity(0.5), Color.gray.opacity(0.2)] : [theme.a.color, theme.b.color],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(height: 54)
                            .overlay(alignment: .bottomTrailing) {
                                if active {
                                    Text("ACTIVE").font(Look.mono(9, .heavy)).foregroundStyle(.black)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Capsule().fill(.white)).padding(6)
                                }
                            }
                        Text(theme.name).font(.system(size: 14, weight: .bold)).foregroundStyle(Look.text)
                        Text(theme.blurb).font(.system(size: 11)).foregroundStyle(Look.dim)
                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .topLeading)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Look.card))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? theme.a.color : Look.line, lineWidth: active ? 2 : 1))
                }
                .buttonStyle(.plain)
            }
        }
        Card(title: "Theme colours") {
            Row(title: "Primary", detail: "Trails, borders, glows and this panel.") { ColorPicker("", selection: binding(\.colorA), supportsOpacity: false).labelsHidden() }
            Row(title: "Secondary", detail: "The colour everything blends towards.") { ColorPicker("", selection: binding(\.colorB), supportsOpacity: false).labelsHidden() }
            Row(title: "Skin", detail: "How widgets, the taskbar, camera frames and chat are drawn.") { EmptyView() }
            Chips(selection: $state.fx.skin)
        }
        Card(title: "Carry it into macOS") {
            let _ = store.revision
            Row(title: "Accent colour", detail: "Buttons, selections and highlights across macOS.") {
                HStack(spacing: 6) {
                    ForEach(TweakStore.accents, id: \.name) { entry in
                        Button { store.setAccent(entry.id) } label: {
                            Circle().fill(entry.swatch.color).frame(width: 18, height: 18)
                                .overlay(Circle().stroke(Look.text, lineWidth: store.accent == entry.id ? 2 : 0))
                        }
                        .buttonStyle(.plain)
                        .help(entry.name)
                    }
                }
            }
            Row(title: "Dark mode", detail: "macOS asks once to let Tweakaroo flip this switch.") {
                Switch(isOn: Binding(get: { store.isDark }, set: { store.setDark($0) }))
            }
            Row(title: "Wallpaper in the theme colours", detail: "Draws a new picture each time and sets it as your desktop.") {
                HStack(spacing: 8) {
                    if store.canRestoreWallpaper { Pill(title: "Put mine back") { store.restoreWallpaper() } }
                    Pill(title: "Generate", filled: true) { store.makeWallpaper(state.fx.colorA, state.fx.colorB) }
                }
            }
        }
    }
}

struct CursorTab: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        Card(title: "Pointer trail") {
            Chips(selection: $state.fx.trail.style)
            Dial(title: "Size", value: $state.fx.trail.size, range: 0.4...2.5, percent: true)
            Dial(title: "Length", value: $state.fx.trail.life, range: 0.2...1.6, unit: "s")
        }
        Card(title: "Click effect") {
            Chips(selection: $state.fx.click.style)
            Dial(title: "Size", value: $state.fx.click.size, range: 0.4...2.5, percent: true)
            Note("Click anywhere to try it. Clicks still go to whatever is underneath.")
        }
    }
}

/// Hidden features. Tap the logo 5 times within 2 seconds to show or hide them.
final class Secret: ObservableObject {
    static let shared = Secret()
    @Published var unlocked = UserDefaults.standard.bool(forKey: "secret.unlocked") {
        didSet { UserDefaults.standard.set(unlocked, forKey: "secret.unlocked") }
    }
    private var taps: [Date] = []

    static func tap() {
        let now = Date()
        shared.taps = shared.taps.filter { now.timeIntervalSince($0) < 2 } + [now]
        guard shared.taps.count >= 5 else { return }
        shared.taps = []
        shared.unlocked.toggle()
        if shared.unlocked { AppState.shared.tab = .screen }
        TweakStore.shared.message = shared.unlocked ? "Secret unlocked." : "Secret hidden."
        NSSound(named: shared.unlocked ? "Glass" : "Pop")?.play()
    }
}

struct ScreenTab: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var secret = Secret.shared
    var body: some View {
        Card(title: "Screen edge glow") {
            Chips(selection: $state.fx.edge.style)
            Dial(title: "Thickness", value: $state.fx.edge.width, range: 2...16, step: 1, unit: "pt")
            Dial(title: "Speed", value: $state.fx.edge.speed, range: 0.25...4, percent: true)
        }
        Card(title: "Infinity mirror") {
            Row(title: "Repeat the edge light inwards", detail: "Rings of the edge light packed down to the centre of the screen, each a smaller, dimmer reflection, with their lights staggered so they spiral in, like an infinity mirror. Stays on when you change themes.") {
                Switch(isOn: Binding(get: { state.fx.edge.mirror }, set: { on in
                    state.fx.edge.mirror = on
                    if on && state.fx.edge.style == .off { state.fx.edge.style = .chase }   // the mirror needs an edge light to repeat
                }))
            }
            Dial(title: "Gap between rings", value: $state.fx.edge.mirrorGap, range: 0...3, step: 0.1)
            Dial(title: "Fade into the distance", value: $state.fx.edge.mirrorFade, range: 0...0.95, percent: true)
            Dial(title: "Spiral", value: $state.fx.edge.mirrorTwist, range: 0...3, percent: true)
            Note("Works with every edge style; Chase looks the most like a mirror tunnel. For recordings there's also an infinity mirror in Studio › Record.")
        }
        Card(title: "Front window border") {
            Row(title: "Glowing border on the active window", detail: "Follows whichever window is in front.") { Switch(isOn: $state.fx.border.on) }
            Row(title: "Colours travel around the border") { Switch(isOn: $state.fx.border.animated) }
            Dial(title: "Thickness", value: $state.fx.border.width, range: 1...10, step: 1, unit: "pt")
            Dial(title: "Corner roundness", value: $state.fx.border.radius, range: 0...30, step: 1, unit: "pt")
        }
        Card(title: "Menu bar and Dock") {
            Row(title: "Tint the menu bar", detail: "A colour wash with a bright line under it.") { Switch(isOn: $state.fx.menuBar.on) }
            Row(title: "Menu bar colours drift") { Switch(isOn: $state.fx.menuBar.animated) }
            Dial(title: "Menu bar strength", value: $state.fx.menuBar.strength, range: 0.1...0.8, percent: true)
            Row(title: "Dock underglow", detail: "Light rising from the edge the Dock sits on.") { Switch(isOn: $state.fx.dock.on) }
            Dial(title: "Underglow strength", value: $state.fx.dock.strength, range: 0.15...1, percent: true)
        }
        Card(title: "Whole-screen filters") {
            Row(title: "Colour wash", detail: "Tints everything with the primary colour.") { Switch(isOn: $state.fx.filter.tint) }
            Dial(title: "Wash strength", value: $state.fx.filter.tintStrength, range: 0.03...0.4, percent: true)
            Row(title: "Scanlines", detail: "Old CRT monitor lines.") { Switch(isOn: $state.fx.filter.scanlines) }
            Row(title: "Vignette", detail: "Darkens the corners.") { Switch(isOn: $state.fx.filter.vignette) }
            Dial(title: "Vignette strength", value: $state.fx.filter.vignetteStrength, range: 0.1...0.9, percent: true)
        }
    }
}

struct DesktopTab: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var store: TweakStore
    var body: some View {
        Card(title: "Live desktop") {
            Chips(selection: $state.fx.wall.style)
            Dial(title: "Strength", value: $state.fx.wall.opacity, range: 0.2...1, percent: true)
            Dial(title: "Speed", value: $state.fx.wall.speed, range: 0.25...3, percent: true)
            Note("Plays behind your windows and desktop icons, on top of your wallpaper. Lower the strength to let the wallpaper show through.")
        }
        Card(title: "Taskbar") {
            let _ = store.revision
            Chips(selection: $state.fx.shell.bar)
            Row(title: "Put the real Dock away", detail: "Keeps the Dock from sliding out, so the taskbar replaces it.", badge: "RESHELL") {
                Switch(isOn: Binding(get: { store.dockHidden }, set: { store.setDockHidden($0) }))
            }
            Note("A working bar on the bottom edge of your main display: click an app to switch to it, click it again to hide it, and use the first button to open any app. Full-height windows will sit behind it.")
        }
        Card(title: "Still wallpaper") {
            let _ = store.revision
            Row(title: "Wallpaper in the theme colours", detail: "Draws a new picture each time and sets it as your desktop.") {
                HStack(spacing: 8) {
                    if store.canRestoreWallpaper { Pill(title: "Put mine back") { store.restoreWallpaper() } }
                    Pill(title: "Generate", filled: true) { store.makeWallpaper(state.fx.colorA, state.fx.colorB) }
                }
            }
        }
    }
}

struct AppsTab: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        Card(title: "When an app opens") {
            Chips(selection: $state.fx.apps.launch)
            Row(title: "See it now") { Pill(title: "Preview") { FXEngine.shared.previewLaunch(state.fx.apps.launch) } }
        }
        Card(title: "When you switch apps") {
            Row(title: "Name tag under the menu bar", detail: "Shows the app you just switched to.") { Switch(isOn: $state.fx.apps.switchHUD) }
            Row(title: "See it now") { Pill(title: "Preview") { FXEngine.shared.previewHUD() } }
        }
        Card(title: "When Tweakaroo starts") {
            Row(title: "Startup screen", detail: "Plays once each time Tweakaroo opens.") { Switch(isOn: $state.fx.apps.bootSplash) }
            Chips(selection: $state.fx.shell.boot)
            Row(title: "See it now") { Pill(title: "Preview") { FXEngine.shared.splash() } }
        }
    }
}

struct DockTab: View {
    @EnvironmentObject var store: TweakStore
    var body: some View {
        TweakList(tab: .dock)
        Card(title: "Spacers") {
            Row(title: "Add a gap between Dock icons", detail: "An invisible tile you can drag around to group your apps.") {
                HStack(spacing: 8) {
                    Pill(title: "Remove all") { store.removeDockSpacers() }
                    Pill(title: "Small") { store.addDockSpacer(small: true) }
                    Pill(title: "Large", filled: true) { store.addDockSpacer(small: false) }
                }
            }
        }
    }
}

struct SystemTab: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var store: TweakStore
    @ObservedObject var looks = LookStore.shared
    @State private var confirmRestore = false

    private static let shortcuts: [(String, String)] = [
        ("⌃⌥⌘0", "Every effect off, or back on (the panic switch). Works anywhere."),
        ("⌃⌥⌘W", "Widgets in front of your windows, and back. Works anywhere."),
        ("⌃⌥⌘R", "Start or stop recording the screen. Works anywhere."),
        ("⌃⌥⌘B", "Be right back scene on or off. Works anywhere."),
        ("esc", "Closes whatever Tweakaroo has put over the screen: a scene, Arrange, widgets in front."),
        ("⌘F", "Search every setting."),
        ("⌘1 – ⌘9", "Jump to one of the first nine pages. ⌘[ and ⌘] step through all of them."),
    ]

    var body: some View {
        let _ = store.revision
        Card(title: "Tweakaroo's look") {
            Row(title: "How Tweakaroo's own windows are drawn", detail: looks.look.blurb + " This is only Tweakaroo's panel and menu: your desktop themes and skins stay as they are.") { EmptyView() }
            Chips(selection: $looks.look)
        }
        Card(title: "Reshell") {
            Row(title: "Restart the Dock, Finder and menu bar", detail: "Makes waiting changes show. Takes about two seconds; your apps and documents stay open.") {
                Pill(title: "Reshell now", main: true) { store.reshell(everything: true) }
            }
        }
        Card(title: "Safety") {
            Row(title: "Undo everything", detail: "Puts back every macOS setting Tweakaroo changed (\(store.changedCount) so far), removes spacers and restores your wallpaper.") {
                Pill(title: "Restore my Mac") { confirmRestore = true }
            }
            Row(title: "Panic switch", detail: "Press ⌃⌥⌘0 anywhere to turn every effect off or back on.") {
                Text("⌃⌥⌘0").font(Look.mono(13, .bold)).foregroundStyle(Look.accent)
            }
        }
        Card(title: "Keyboard shortcuts") {
            ForEach(SystemTab.shortcuts, id: \.0) { keys, what in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(keys).font(Look.mono(12, .bold)).foregroundStyle(Look.accent).frame(width: 84, alignment: .leading)
                    Text(what).font(.system(size: 12)).foregroundStyle(Look.text).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
        Card(title: "Tweakaroo's own footprint") {
            Row(title: "Memory Tweakaroo is using right now", detail: "Counts this panel too, which is freed when you close its window. The \"mem\" figure in the Status panel taskbar is your whole Mac, not Tweakaroo.") {
                Text(String(format: "%.0f MB", DevTools.footprint())).font(Look.mono(13, .bold)).foregroundStyle(Look.accent)
            }
        }
        Card(title: "Startup") {
            Row(title: "Open Tweakaroo when you log in", detail: store.canLoginItem ? "Effects only run while Tweakaroo is open. Dock and Finder settings stay either way." : "Available when you run the built Tweakaroo app.") {
                Switch(isOn: Binding(get: { store.startsAtLogin }, set: { store.setStartsAtLogin($0) })).disabled(!store.canLoginItem)
            }
        }
        Card(title: "What this is") {
            Note("Tweakaroo changes your own user settings and draws its effects in see-through windows on top of macOS. It doesn't turn off System Integrity Protection, patch system files or inject code into other apps, so macOS updates, FileVault and Apple Pay keep working as normal. Undo everything above puts your settings back.", size: 12)
        }
        .alert("Restore every setting?", isPresented: $confirmRestore) {
            Button("Restore", role: .destructive) { store.restoreAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("macOS settings go back to how they were before Tweakaroo. Your effects and themes here are kept.")
        }
    }
}

// MARK: - The window

/// The tabs of the left-hand list, in their three groups.
enum TabGroup: String, CaseIterable, Identifiable {
    case look = "Look", tools = "Tools", mac = "Mac settings"
    var id: String { rawValue }
    var tabs: [Tab] {
        switch self {
        case .look: return [.themes, .cursor, .screen, .desktop, .apps]
        case .tools: return [.widgets, .takeover, .studio, .kristal, .editor, .graphics]
        case .mac: return [.dock, .finder, .windows, .screenshots, .system]
        }
    }
}

/// What is typed in the panel's search field. It lives outside the view so the View menu (⌘F) and the
/// checks can reach it; nothing here is saved.
final class PanelSearch: ObservableObject {
    static let shared = PanelSearch()
    @Published var text = ""
    /// Set when something asks for the cursor in the search field; the panel takes it and clears it.
    @Published var wantsFocus = false
    func focus() { wantsFocus = true }
}

struct PanelView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var store: TweakStore
    @ObservedObject var looks = LookStore.shared
    @ObservedObject private var search = PanelSearch.shared
    @FocusState private var searching: Bool

    private var query: String {
        get { search.text }
        nonmutating set { search.text = newValue }
    }

    private var hits: [SearchHit] { SettingsSearch.find(query) }
    private var finding: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            if Look.classic { Rectangle().fill(Look.line).frame(width: 1) }
            VStack(alignment: .leading, spacing: 0) {
                header
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if finding { results } else { content }
                        }
                        .padding(.horizontal, 24).padding(.bottom, 24).padding(.top, Look.classic ? 0 : 16)
                        .id("top")
                    }
                    .onChange(of: state.tab) { proxy.scrollTo("top", anchor: .top) }
                    .onChange(of: state.jump) {
                        guard let card = state.jump else { return }
                        state.jump = nil
                        // The tab's cards exist one turn after the tab is switched.
                        DispatchQueue.main.async { proxy.scrollTo(Card<EmptyView>.anchor(card), anchor: .top) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Look.bg)
        }
        .frame(minWidth: 900, minHeight: 680)
        // The office looks run right up under the window's buttons; Classic keeps its clear strip there.
        .ignoresSafeArea(.container, edges: Look.classic ? [] : .top)
        .preferredColorScheme(Look.scheme)
        .onChange(of: search.wantsFocus) { takeFocus() }
        .onAppear { takeFocus() }       // ⌘F can arrive before the panel has ever been opened
        .id(looks.look)          // a change of look redraws the whole panel once
    }

    private func takeFocus() {
        guard search.wantsFocus else { return }
        // One turn later: the field has to be in the window before it can take the cursor.
        DispatchQueue.main.async { search.wantsFocus = false; searching = true }
    }

    // MARK: Left-hand list

    private var sidebar: some View {
        Group { if Look.classic { classicSidebar } else { rail } }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold))
            TextField("", text: $search.text, prompt: Text("Search settings").foregroundStyle(Look.classic ? Look.dim : Color.white.opacity(0.62)))
                .textFieldStyle(.plain).font(.system(size: 12))
                .focused($searching)
                .onExitCommand { if query.isEmpty { searching = false } else { query = "" } }
                .onSubmit { if let first = hits.first { open(first) } }
                .accessibilityLabel("Search settings")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)) }
                    .buttonStyle(.plain).help("Clear the search").accessibilityLabel("Clear the search")
            }
        }
        .foregroundStyle(Look.classic ? Look.dim : Color.white.opacity(0.9))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(Look.classic ? Color.white.opacity(0.06) : Color.black.opacity(0.22)))
        .overlay(Capsule().rim(searching ? Look.aqua : (Look.classic ? Look.line : Color.white.opacity(0.3)), searching ? 2 : 1))
        .help("Search every setting (⌘F)")
    }

    private func tabButton(_ tab: Tab) -> some View {
        let on = state.tab == tab && !finding
        return Button { query = ""; state.tab = tab } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.icon).font(.system(size: 12.5)).frame(width: 20)
                Text(tab.rawValue).font(.system(size: 13, weight: on ? .semibold : .regular))
                Spacer()
            }
            .foregroundStyle(Look.classic ? (on ? Color.white : Look.dim) : (on ? Look.cobalt : Color.white.opacity(0.92)))
            .padding(.horizontal, 10).padding(.vertical, Look.classic ? 5 : 3.5)
            .background {
                if Look.classic {
                    RoundedRectangle(cornerRadius: 8).fill(on ? Color.white.opacity(0.08) : Color.clear)
                } else if on {
                    Capsule().fill(LinearGradient(stops: [.init(color: .white, location: 0), .init(color: Color(hex: 0xF2F8FC), location: 0.46),
                                                          .init(color: Color(hex: 0xDFECF5), location: 0.54), .init(color: Color(hex: 0xEAF4FA), location: 1)],
                                                  startPoint: .top, endPoint: .bottom))
                        .overlay(alignment: .trailing) { Circle().fill(Look.gel(.sun)).frame(width: 7, height: 7).padding(.trailing, 9) }
                        .shadow(color: Color.black.opacity(0.25), radius: 2, y: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The cobalt rail of the office looks: logo, search, the tabs in three named groups, then the two
    /// things you reach for most (the master switch and Reshell).
    private var rail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                MoonGateLogo().frame(width: 30, height: 30)
                Text("Tweakaroo").font(Look.title(18, .heavy)).foregroundStyle(.white)
                    .shadow(color: Color.black.opacity(0.25), radius: 1, y: 1)
                Spacer(minLength: 0)
            }
            .padding(.top, 30).padding(.bottom, 8).padding(.horizontal, 6)
            .contentShape(Rectangle())
            .onTapGesture { Secret.tap() }

            searchField.padding(.bottom, 6)

            // Every page fits at the window's smallest size; if the window is ever shorter than that
            // (a small display), the list scrolls and keeps the open page in view.
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(TabGroup.allCases) { group in
                            Text(group.rawValue.uppercased()).font(Look.title(10, .bold)).kerning(1.2)
                                .foregroundStyle(Look.sky.opacity(0.75))
                                .padding(.horizontal, 10).padding(.top, group == .look ? 2 : 8).padding(.bottom, 2)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(group.tabs) { tabButton($0).id($0) }
                        }
                    }
                }
                .onChange(of: state.tab) { proxy.scrollTo(state.tab) }
                .onAppear { proxy.scrollTo(state.tab) }
            }

            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Effects").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    Text(state.fx.master ? "On  ·  ⌃⌥⌘0" : "Off  ·  ⌃⌥⌘0").font(.system(size: 10)).foregroundStyle(Look.sky.opacity(0.8))
                }
                Spacer()
                Switch(isOn: $state.fx.master).help("Every effect on or off (⌃⌥⌘0 from anywhere)")
            }
            .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 8)
            Button { store.reshell() } label: {
                HStack(spacing: 6) {
                    Text("Reshell").font(Look.title(13, .bold))
                    if !store.pending.isEmpty {
                        Text("\(store.pending.count)").font(Look.mono(10, .heavy))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color.black.opacity(0.22)))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(GelButtonStyle(tone: store.pending.isEmpty ? .plain : .sun, padV: 8))
            .help(store.pending.isEmpty ? "Restart the Dock and Finder. Nothing is waiting right now." : "Restart the Dock and Finder so \(store.pending.count) waiting change\(store.pending.count == 1 ? "" : "s") show")
        }
        .padding(12)
        .frame(width: 222)
        .frame(maxHeight: .infinity)
        .background(RailBackdrop())
    }

    /// The left-hand list as it was before the office looks.
    private var classicSidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Bolt().fill(LinearGradient(colors: [state.fx.colorA.color, state.fx.colorB.color], startPoint: .top, endPoint: .bottom))
                    .frame(width: 22, height: 26)
                Text("TWEAKAROO").font(Look.mono(15, .heavy)).kerning(1.5).foregroundStyle(.white)
            }
            .padding(.top, 38).padding(.bottom, 10).padding(.horizontal, 6)
            .contentShape(Rectangle())
            .onTapGesture { Secret.tap() }

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Tab.allCases) { tab in
                        tabButton(tab)
                        if tab == .apps || tab == .graphics { Rectangle().fill(Look.line).frame(height: 1).padding(.vertical, 6) }
                    }
                }
            }
            HStack {
                Text("EFFECTS").font(Look.mono(11, .bold)).foregroundStyle(Look.dim)
                Spacer()
                Switch(isOn: $state.fx.master)
            }
            .padding(.horizontal, 8).padding(.vertical, 8)
            Button { store.reshell() } label: {
                HStack {
                    Text("RESHELL").font(Look.mono(12, .heavy)).kerning(1.2)
                    if !store.pending.isEmpty {
                        Text("\(store.pending.count)").font(Look.mono(10, .heavy))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(Color.black.opacity(0.3)))
                    }
                }
                .foregroundStyle(store.pending.isEmpty ? Color.white : .black)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(store.pending.isEmpty ? Color.white.opacity(0.08) : state.fx.colorA.color))
            }
            .buttonStyle(.plain)
            .help("Restart the Dock and Finder so waiting changes show")
        }
        .padding(12)
        .frame(width: 216)
        .frame(maxHeight: .infinity)
        .background(Look.side)
    }

    // MARK: Top of the page

    private var heading: String { finding ? "Search" : state.tab.rawValue }
    private var blurb: String {
        guard finding else { return state.tab.blurb }
        return hits.isEmpty ? "Nothing matches “\(query)”." : "\(hits.count) place\(hits.count == 1 ? "" : "s") for “\(query)”. Press Return to open the first."
    }

    @ViewBuilder private var header: some View {
        if Look.classic {
            // Classic keeps its list exactly as it was, so the search sits up here on the right.
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(heading).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                    Text(blurb).font(.system(size: 12)).foregroundStyle(Look.dim)
                    if !store.message.isEmpty {
                        Text(store.message).font(.system(size: 12, weight: .medium)).foregroundStyle(state.fx.colorA.color)
                            .padding(.top, 4)
                    }
                }
                Spacer(minLength: 0)
                searchField.frame(width: 220)
            }
            .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 16)
        } else {
            // The office window: the page's name over the view outside.
            ZStack(alignment: .bottomLeading) {
                SpaceWindow()
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(heading).font(Look.title(25, .heavy)).foregroundStyle(.white)
                        Text(blurb).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.94))
                    }
                    .shadow(color: Color(hex: 0x040A1A, alpha: 0.9), radius: 3)
                    .shadow(color: Color(hex: 0x040A1A, alpha: 0.5), radius: 1, y: 1)
                    Spacer(minLength: 8)
                    if !store.message.isEmpty {
                        Text(store.message).font(.system(size: 12, weight: .semibold)).foregroundStyle(Look.gelText(.sun))
                            .lineLimit(2).multilineTextAlignment(.trailing)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Gel(tone: .sun, radius: 12))
                            .frame(maxWidth: 380, alignment: .trailing)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 13)
            }
            .frame(height: 104)
            .overlay(alignment: .bottom) { Rectangle().fill(Look.ribbon).frame(height: 3) }
            .clipped()
        }
    }

    // MARK: Search results

    private func open(_ hit: SearchHit) {
        query = ""
        searching = false
        state.tab = hit.tab
        if !hit.card.isEmpty { state.jump = hit.card }
    }

    @ViewBuilder private var results: some View {
        if hits.isEmpty {
            Card(title: "Nothing found") {
                Note("No setting has “\(query)” in its name. Try one shorter word, like “dock”, “border”, “camera” or “record”.", size: 12)
                Pill(title: "Clear the search") { query = "" }
            }
        } else {
            Card(title: "Found") {
                ForEach(hits) { hit in
                    Button { open(hit) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: hit.tab.icon).font(.system(size: 13)).frame(width: 22).foregroundStyle(Look.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(hit.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Look.text)
                                Text(hit.path).font(.system(size: 11)).foregroundStyle(Look.dim)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Look.dim)
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch state.tab {
        case .themes: ThemesTab()
        case .cursor: CursorTab()
        case .screen: ScreenTab()
        case .desktop: DesktopTab()
        case .apps: AppsTab()
        case .dock: DockTab()
        case .finder: TweakList(tab: .finder)
        case .windows: TweakList(tab: .windows)
        case .screenshots: TweakList(tab: .screenshots)
        case .system: SystemTab()
        case .widgets: WidgetsTab()
        case .takeover: TakeoverTab()
        case .studio: StudioTab()
        case .kristal: KristalTab()
        case .editor: EditorTab()
        case .graphics: GraphicsTab()
        }
    }
}

// MARK: - New tabs

struct WidgetsTab: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var widgets = WidgetStore.shared
    @State private var form = WidgetForm.small
    /// The six characters on this page dance only while this window is the one in front. Behind another
    /// window they hold still (measured: they took 15 to 20% of a processor core for as long as the page was open).
    @Environment(\.controlActiveState) private var windowState

    var body: some View {
        let s = state.fx.skin.style(state.fx.colorA, state.fx.colorB)
        Card(title: "Your widgets") {
            Row(title: widgets.items.isEmpty ? "No widgets on the desktop yet" : "\(widgets.items.count) on the desktop", detail: (widgets.items.isEmpty ? "Pick one under Add a widget below, or press Starter set for a clock, calendar, meters and your Desktop files. " : "") + "40 kinds in 5 forms each. They follow the theme's skin and live on the desktop, behind your windows. Press ⌃⌥⌘W anywhere to bring them all in front, and again to send them back. Right-click a widget for its settings.") {
                HStack(spacing: 8) {
                    if !widgets.items.isEmpty { Pill(title: "Remove all") { widgets.removeAll() } }
                    Pill(title: "Starter set") { widgets.addStarterSet() }
                }
            }
            Row(title: "Show widgets over windows", detail: "Same as ⌃⌥⌘W.") { Switch(isOn: $widgets.showAll) }
            Row(title: "Arrange", detail: "Switch this on to drag widgets by their background. It also adds buttons to change their form, settings or remove them. Esc switches it off.") { Switch(isOn: $widgets.editing) }
            Row(title: "Keep widgets above windows", detail: "Off keeps them on the desktop, behind your apps.") { Switch(isOn: $widgets.floating) }
            Row(title: "Widget skin", detail: "Each theme picks one; you can change it here.") { EmptyView() }
            Chips(selection: $state.fx.skin)
        }
        Card(title: "Dancing characters") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                ForEach(ChibiKind.allCases) { k in
                    Button { widgets.addCharacter(k) } label: {
                        VStack(spacing: 2) {
                            ChibiView(kind: k, dance: .bop, seed: Double(k.rawValue.count), paused: windowState != .key)
                                .frame(width: 84, height: 96)
                            Text(k.name).font(.system(size: 12, weight: .bold)).foregroundStyle(Look.text)
                            Text(k.blurb).font(.system(size: 10)).foregroundStyle(Look.dim)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .modifier(TileBack())
                    }
                    .buttonStyle(.plain)
                    .help("Add \(k.name) to the desktop")
                }
            }
            Row(title: "Click one to put it on your desktop", detail: "Eight dances, or Party mix. Right-click a character to change its dance or remove it; in Arrange mode each one has an ✕.") {
                HStack(spacing: 8) {
                    if widgets.items.contains(where: { $0.kind == .chibi }) { Pill(title: "Remove all characters") { widgets.removeCharacters() } }
                    Pill(title: "Dance party", filled: true) { widgets.danceParty() }
                }
            }
        }
        Card(title: "Tidy my desktop") {
            Row(title: "Turn the desktop into stash widgets", detail: "One stash per kind of file on your Desktop: folders in a crate, documents in a vault, pictures in a crystal orb, and so on, lined up on the right. Nothing is moved. Click a stash to see its files; drop files on a stash with its own folder to move them in.") {
                Pill(title: "Tidy now", filled: true) { widgets.tidyDesktop() }
            }
            Row(title: "Hide the real desktop icons", detail: "So only the stashes show. Your files stay in the Desktop folder.", badge: "RESHELL") {
                Switch(isOn: Binding(get: { TweakStore.shared.desktopIconsHidden }, set: { TweakStore.shared.setDesktopIconsHidden($0); TweakStore.shared.reshell() }))
            }
        }
        Card(title: "Add a widget") {
            Row(title: "Form") {
                Picker("", selection: $form) { ForEach(WidgetForm.allCases) { Text($0.rawValue).tag($0) } }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(WidgetKind.addable) { kind in
                    Button { widgets.add(kind, form) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: kind.icon).font(.system(size: 15)).frame(width: 22).foregroundStyle(s.accent)
                            Text(kind.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Look.text)
                            Spacer(minLength: 0)
                            Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Look.dim)
                        }
                        .padding(10)
                        .modifier(TileBack())
                    }
                    .buttonStyle(.plain)
                }
            }
            Note("Desktop bundle and Downloads bundle gather a folder's files into one big widget, grouped by kind. Double-click a file to open it, or drag it out.")
        }
    }
}

struct TakeoverTab: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var store: TweakStore

    var body: some View {
        let _ = store.revision
        Card(title: "Takeover") {
            Row(title: "Replace the stock desktop", detail: "Puts the Dock and desktop icons away, auto-hides the menu bar, turns on the skinned taskbar and adds a Desktop bundle widget.", badge: "RESHELL") {
                HStack(spacing: 8) {
                    Pill(title: "Give it back") { store.takeOver(false) }
                    Pill(title: "Take over", main: true) { store.takeOver(true) }
                }
            }
        }
        Card(title: "One piece at a time") {
            Row(title: "Taskbar", detail: "Tweakaroo's working taskbar in the current skin.") { EmptyView() }
            Chips(selection: $state.fx.shell.bar)
            Row(title: "Put the Dock away", badge: "RESHELL") { Switch(isOn: Binding(get: { store.dockHidden }, set: { store.setDockHidden($0) })) }
            Row(title: "Auto-hide the menu bar", detail: "It slides down when you move the pointer to the top, so every app menu still works.", badge: "RESHELL") {
                Switch(isOn: Binding(get: { store.menuBarHidden }, set: { store.setMenuBarHidden($0) }))
            }
            Row(title: "Hide desktop icons", detail: "Your files stay in the Desktop folder; a Desktop bundle widget shows them instead.", badge: "RESHELL") {
                Switch(isOn: Binding(get: { store.desktopIconsHidden }, set: { store.setDesktopIconsHidden($0) }))
            }
        }
        Card(title: "How far this goes") {
            Note("Takeover swaps the Dock, desktop and menu bar for Tweakaroo's own versions using only your user settings, so nothing breaks and Undo everything puts it all back. Redrawing the inside of other apps' windows, or Apple's own Dock and menu bar, would mean switching off System Integrity Protection and injecting code into system processes. That is legal on your own Mac, but it leaves the Mac open to malware and breaks with every macOS update, so Tweakaroo doesn't do it.", size: 12)
        }
    }
}

struct StudioTab: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var kit = StreamKit.shared
    @ObservedObject var tile = ScreenTile.shared
    @State private var layoutName = ""
    @ObservedObject var studio = Studio.shared
    @ObservedObject var feed = ChatFeed.shared
    @ObservedObject var rec = ScreenRecorder.shared
    @State private var line = ""

    var body: some View {
        if !studio.status.isEmpty {
            Text(studio.status).font(.system(size: 12, weight: .medium)).foregroundStyle(Look.accent)
        }
        Card(title: "Templates") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                ForEach(StreamTemplate.allCases) { t in
                    Button { kit.use(t) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: t.icon).foregroundStyle(Look.accent)
                                Text(t.rawValue).font(.system(size: 13, weight: .bold)).foregroundStyle(Look.text)
                            }
                            // Room for three lines, so every tile in the grid is the same height.
                            Text(t.blurb).font(.system(size: 11)).foregroundStyle(Look.dim)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                        }
                        .padding(12)
                        .modifier(TileBack())
                    }
                    .buttonStyle(.plain)
                }
            }
            Note("Each template turns on the camera, chat and stream frame and places them. Everything takes the current theme's look.")
            Row(title: "Save this arrangement", detail: "Keeps where the camera and chat are, their settings, and the frame.") {
                HStack {
                    TextField("Name (optional)", text: $layoutName).textFieldStyle(.roundedBorder).frame(width: 160)
                    Pill(title: "Save", filled: true) { kit.saveCurrent(layoutName); layoutName = "" }
                        .help("Saves under this name, or as “My layout” with a number if you leave it empty")
                }
            }
            if kit.saved.isEmpty { Note("No saved arrangements yet. Place the camera and chat how you like them and press Save.") }
            ForEach(kit.saved) { l in
                Row(title: l.name) {
                    HStack(spacing: 8) {
                        Pill(title: "Delete") { kit.delete(l.id) }
                        Pill(title: "Use", filled: true) { kit.apply(l) }
                    }
                }
            }
        }
        Card(title: "Screen tile") {
            Row(title: "Show another screen", detail: "A live picture of your other monitor, or of one window, that you can move and resize. Pair it with the camera for a screen + face stream. Tweakaroo's own windows stay out of it.") {
                Switch(isOn: $tile.on)
            }
            if tile.on || !tile.sources.isEmpty {
                Row(title: "Show") {
                    HStack {
                        Picker("", selection: $tile.sourceID) { ForEach(tile.sources) { Text($0.name).tag($0.id) } }
                            .labelsHidden().frame(width: 300)
                        Button { Task { await tile.refreshSources() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain)
                    }
                }
            }
            if !tile.status.isEmpty { Text(tile.status).font(.system(size: 11)).foregroundStyle(Look.warn) }
            Note("Drag a corner grip to resize the camera, chat or screen tile (the camera also resizes with a trackpad pinch). The grips hide while recording.")
        }
        .task { if tile.sources.isEmpty, !AppState.ephemeral { await tile.refreshSources() } }
        Card(title: "Scenes") {
            HStack(spacing: 8) {
                ForEach(SceneKind.allCases) { k in
                    Pill(title: kit.scene == k ? "Hide \(k.rawValue)" : k.rawValue, filled: kit.scene == k) { kit.toggle(k) }
                }
            }
            Note("Covers the desktop with the theme's animated background, a title and a countdown. The camera and chat stay on top; on Be right back the camera steps out too. ⌃⌥⌘B switches Be right back on and off from anywhere.")
            Dial(title: "Countdown", value: $kit.sceneMinutes, range: 1...30, step: 1, unit: "min")
            Row(title: "Title", detail: "Leave empty to use the scene's own name.") {
                TextField("Starting soon", text: $kit.sceneTitle).textFieldStyle(.roundedBorder).frame(width: 240)
            }
        }
        Card(title: "Stream frame") {
            Row(title: "Frame around the shot", detail: "A turning border in the theme colours, with a name tag in the skin.") { Switch(isOn: $kit.frame.on) }
            Row(title: "Name tag") { TextField("Your name", text: $kit.frame.label).textFieldStyle(.roundedBorder).frame(width: 240) }
            Row(title: "Blinking LIVE light") { Switch(isOn: $kit.frame.showLive) }
            Row(title: "Frame a 9:16 column", detail: "For vertical clips. Off frames the whole screen.") { Switch(isOn: $kit.frame.vertical) }
            Dial(title: "Thickness", value: $kit.frame.width, range: 2...16, step: 1, unit: "pt")
        }
        Card(title: "Record") {
            Row(title: rec.recording ? "Recording…" : "Record the screen", detail: "Everything on screen, including the camera, chat and effects, but not this window. Press ⌃⌥⌘R anywhere to start or stop. Saved to Movies › Tweakaroo Recordings.") {
                HStack(spacing: 8) {
                    if let started = rec.started {
                        TimelineView(.periodic(from: started, by: 1)) { ctx in
                            let t = Int(ctx.date.timeIntervalSince(started))
                            Text(String(format: "%02d:%02d", t / 60, t % 60)).font(Look.mono(13, .bold)).foregroundStyle(.red)
                        }
                    }
                    Pill(title: rec.recording ? "Stop" : "Record", main: true) { rec.toggle() }
                }
            }
            if !rec.error.isEmpty { Text(rec.error).font(.system(size: 11)).foregroundStyle(Look.warn) }
            Row(title: "Resolution") { Picker("", selection: $studio.s.recRes) { ForEach(RecRes.allCases) { Text($0.label).tag($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize() }
            Row(title: "Frame rate") { Picker("", selection: $studio.s.recFPS) { ForEach(RecFPS.allCases) { Text($0.label).tag($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize() }
            Row(title: "Format", detail: "HEVC files are about half the size; H.264 opens everywhere.") {
                Picker("", selection: $studio.s.codec) { ForEach(RecCodec.allCases) { Text($0.label).tag($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Row(title: "Computer sound") { Switch(isOn: $studio.s.systemAudio) }
            Row(title: "Microphone") {
                HStack {
                    Picker("", selection: $studio.s.micID) {
                        Text("Default").tag("")
                        ForEach(ScreenRecorder.microphones(), id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                    }
                    .labelsHidden().frame(width: 200)
                    Switch(isOn: $studio.s.mic)
                }
            }
            Row(title: "Show the pointer") { Switch(isOn: $studio.s.cursor) }
        }
        Card(title: "Infinity mirror recording") {
            Row(title: "Record as an infinity mirror", detail: "Each frame holds the one before it, smaller, in its centre, so the screen repeats inward forever. Moving things leave echoes down the tunnel. Only the recording changes, not your screen.") {
                Switch(isOn: $studio.s.recMirror)
            }
            Dial(title: "Reflection size", value: $studio.s.recMirrorSize, range: 0.5...0.95, percent: true)
            Dial(title: "Brightness per reflection", value: $studio.s.recMirrorFade, range: 0.6...1, percent: true)
            Dial(title: "Twist per reflection", value: $studio.s.recMirrorTurn, range: -12...12, step: 0.5, unit: "°")
            Row(title: "Theme-coloured edge on each reflection") { Switch(isOn: $studio.s.recMirrorFrame) }
            Note("Takes effect from the next recording you start.")
        }
        Card(title: "Camera") {
            Row(title: "Camera on screen", detail: "Drag it anywhere. Its frame follows the theme's skin.") { Switch(isOn: $studio.s.camOn) }
            Chips(selection: $studio.s.shape)
            Dial(title: "Size", value: $studio.s.camSize, range: 120...640, step: 10, unit: "pt")
            Dial(title: "Zoom (crop)", value: $studio.s.zoom, range: 1...3, percent: true)
            Dial(title: "Move left / right", value: $studio.s.offsetX, range: -1...1)
            Dial(title: "Move up / down", value: $studio.s.offsetY, range: -1...1)
            Row(title: "Mirror") { Switch(isOn: $studio.s.mirror) }
            Row(title: "Themed frame") { Switch(isOn: $studio.s.frame) }
            Row(title: "Live distortion", detail: "Twirl, glitch, melt, kaleidoscope and more on your camera as you stream.") {
                Picker("", selection: $studio.s.camWarp) {
                    Text("None").tag("")
                    ForEach(WarpKind.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .labelsHidden().frame(width: 180)
            }
            if !studio.s.camWarp.isEmpty { Dial(title: "Distortion amount", value: $studio.s.camWarpAmount, range: 0...1, percent: true) }
            Row(title: "Background", detail: "Anything but As is finds you in the picture on this Mac and swaps what's behind you. It uses more power than the plain camera.") { EmptyView() }
            Chips(selection: $studio.s.background)
        }
        Card(title: "Chat") {
            Row(title: "Chat on screen", detail: "Clicks pass through it. Switch on Arrange to move it.") { Switch(isOn: $studio.s.chatOn) }
            Row(title: "Arrange camera and chat") { Switch(isOn: $studio.editing) }
            Chips(selection: $studio.s.layout)
            Row(title: "Chat from", detail: "Read-only: Tweakaroo never posts or signs in as you.") {
                Picker("", selection: $studio.s.chatSource) { ForEach(ChatSource.allCases) { Text($0.label).tag($0) } }
                    .labelsHidden().frame(width: 200)
            }
            switch studio.s.chatSource {
            case .liveStream:
                Row(title: "Channel", detail: "The channel name, or its link. No login needed.") {
                    TextField("channel name", text: $studio.s.chatChannel).textFieldStyle(.roundedBorder).frame(width: 260)
                }
            case .liveVideo:
                Row(title: "Live stream link", detail: "The link to the live video (yours or anyone's).") {
                    TextField("link to the live stream…", text: $studio.s.chatChannel).textFieldStyle(.roundedBorder).frame(width: 260)
                }
                Row(title: "API key", detail: "The video site only shares live chat through its official API: make a free key in your cloud console (enable the video site's data API) and paste it here. It stays on this Mac.") {
                    SecureField("API key", text: $studio.s.chatKey).textFieldStyle(.roundedBorder).frame(width: 260)
                }
            case .custom:
                Row(title: "Server", detail: "The wss:// address of an IRC-style chat.") {
                    TextField("wss://", text: $studio.s.chatServer).textFieldStyle(.roundedBorder).frame(width: 260)
                }
                Row(title: "Channel") { TextField("channel", text: $studio.s.chatChannel).textFieldStyle(.roundedBorder).frame(width: 260) }
            case .none:
                EmptyView()
            }
            HStack(spacing: 6) {
                Circle().fill(feed.connected ? Color.green : Color.orange).frame(width: 8, height: 8)
                Text(feed.state).font(.system(size: 11)).foregroundStyle(Look.dim)
                Spacer()
                if studio.s.chatOn && studio.s.chatSource != .none { Pill(title: "Reconnect") { feed.connect(studio.s) } }
            }
            Row(title: "Post a line yourself", detail: "Shows in the overlay only. Handy for testing a layout.") {
                TextField("Say something", text: $line).textFieldStyle(.roundedBorder).frame(width: 260)
                    .onSubmit { if !line.isEmpty { feed.post("you", line); line = "" } }
            }
            Dial(title: "Width", value: $studio.s.chatWidth, range: 200...700, step: 10, unit: "pt")
            Dial(title: "Height", value: $studio.s.chatHeight, range: 160...1000, step: 10, unit: "pt")
            Dial(title: "Text size", value: $studio.s.chatFont, range: 10...24, step: 1, unit: "pt")
            Row(title: "Fold chat", detail: "Shrinks chat to a small bar that counts new messages.") { Switch(isOn: $studio.s.chatFolded) }
        }
        ChatFilterCard()
        ChatStatusCard()
        Card(title: "Going live") {
            Note("Tweakaroo builds the scene on your screen: camera, chat, frames, backgrounds and effects. To send it to a streaming site, add a screen-capture source in your streaming app; it picks up all of it. Tweakaroo doesn't send video to streaming sites itself yet.", size: 12)
        }
    }
}

/// Studio: what you choose not to see in the chat. Only this screen; the stream's own chat is untouched.
struct ChatFilterCard: View {
    @ObservedObject var studio = Studio.shared
    @ObservedObject var feed = ChatFeed.shared
    @State private var person = ""
    @State private var word = ""

    var body: some View {
        Card(title: "Chat filters") {
            Note("These only change your screen. Nobody is banned or told.")
            Row(title: "Hide a person", detail: "Their messages disappear from your chat.") {
                TextField("name", text: $person).textFieldStyle(.roundedBorder).frame(width: 200)
                    .onSubmit { hide(person); person = "" }
            }
            ForEach(studio.s.chatPeople, id: \.self) { p in
                Row(title: p) { Pill(title: "Bring back") { studio.s.chatPeople.removeAll { $0 == p } } }
            }
            Row(title: "Hide words", detail: "Messages with this word or phrase don't show. Whole words only.") {
                TextField("word or phrase", text: $word).textFieldStyle(.roundedBorder).frame(width: 200)
                    .onSubmit {
                        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !w.isEmpty, !studio.s.chatWords.contains(where: { $0.lowercased() == w.lowercased() }) { studio.s.chatWords.append(w) }
                        word = ""
                    }
            }
            ForEach(studio.s.chatWords, id: \.self) { w in
                Row(title: w) { Pill(title: "Remove") { studio.s.chatWords.removeAll { $0 == w } } }
            }
            Dial(title: "Slow mode", value: $studio.s.chatSlow, range: 0...60, step: 1, unit: "s")
            Note("Each person shows at most once in this many seconds; their other messages in between are skipped. 0 is off.")
            Dial(title: "Chat delay", value: $studio.s.chatDelay, range: 0...30, step: 1, unit: "s")
            Note("Messages wait this long before they show, so you can hide one first. 0 is off.")
            Row(title: "Subscribers and moderators only", detail: "Works where the site says who they are. If it doesn't say, everyone shows.") { Switch(isOn: $studio.s.chatMembersOnly) }
            Row(title: "Show the stream's chat rules", detail: "A small line such as Slow mode or Followers only, when the stream has it on.") { Switch(isOn: $studio.s.chatNotice) }
        }
    }

    private func hide(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ChatRules.key(n).isEmpty, !studio.s.chatPeople.contains(where: { ChatRules.key($0) == ChatRules.key(n) }) { studio.s.chatPeople.append(n) }
    }
}

/// Studio: is chat working, what came in, and the newest messages with buttons to take them off the screen.
struct ChatStatusCard: View {
    @ObservedObject var studio = Studio.shared
    @ObservedObject var feed = ChatFeed.shared

    var body: some View {
        Card(title: "Live status") {
            Row(title: feed.connected ? "Chat is connected" : "Chat is not connected", detail: feed.state) {
                Circle().fill(feed.connected ? Color.green : Color.orange).frame(width: 8, height: 8)
            }
            Row(title: "Messages", detail: "Since the last connect.") {
                Text("\(feed.received) in · \(feed.hidden) hidden · \(feed.waiting.count) waiting").font(.system(size: 11)).foregroundStyle(Look.dim)
            }
            if !feed.notice.isEmpty { Row(title: "The stream's chat rules", detail: feed.notice) { EmptyView() } }
            if studio.s.chatSource == .liveVideo {
                Row(title: "Viewer count", detail: "Checked once a minute with your key, which uses a little of its daily allowance.") {
                    HStack(spacing: 8) {
                        if studio.s.chatViewers { Text(feed.viewers.map { "\($0) watching" } ?? "Not known").font(.system(size: 11)).foregroundStyle(Look.dim) }
                        Switch(isOn: $studio.s.chatViewers)
                    }
                }
            }
            let shown = feed.waiting.suffix(8) + feed.lines.suffix(8).filter { !$0.own }
            ForEach(shown.sorted { $0.time > $1.time }.prefix(8)) { l in
                Row(title: l.name, detail: l.text, badge: feed.waiting.contains { $0.id == l.id } ? "waiting" : "") {
                    HStack(spacing: 6) {
                        Pill(title: "Hide message") { feed.remove(l.id) }
                        Pill(title: "Hide person") {
                            if !studio.s.chatPeople.contains(where: { ChatRules.key($0) == ChatRules.key(l.name) }) { studio.s.chatPeople.append(l.name) }
                        }
                    }
                }
            }
        }
    }
}

struct GraphicsTab: View {
    @EnvironmentObject var state: AppState
    @State private var extra = GameGuard.extraNames.joined(separator: ", ")

    private var custom: Binding<Perf> {
        Binding(get: { state.fx.perf }, set: { var p = $0; p.quality = .custom; state.fx.perf = p })
    }

    var body: some View {
        Card(title: "Preset") {
            Row(title: "Quality", detail: "Low: 24 fps at 720p. Medium: 30 fps at 1080p (good for a 2019 laptop next to a game). High: 60 fps at 1440p. Ultra: your display's own rate and resolution.") { EmptyView() }
            Picker("", selection: Binding(get: { state.fx.perf.quality }, set: { q in
                guard q != .custom else { return }
                var p = Perf.preset(q); p.gameGuard = state.fx.perf.gameGuard; p.batterySaver = state.fx.perf.batterySaver; p.upscale = state.fx.perf.upscale
                state.fx.perf = p
            })) { ForEach(Quality.allCases) { Text($0.label).tag($0) } }
                .labelsHidden().pickerStyle(.segmented)
        }
        Card(title: "Video") {
            Row(title: "Frame rate cap", detail: "Every animation runs at this rate at most.") {
                Picker("", selection: custom.fps) { ForEach(FrameCap.allCases) { Text($0.label).tag($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Row(title: "Effect resolution", detail: "Effects are drawn at this many lines, then stretched to fit the screen by the graphics chip.") {
                Picker("", selection: custom.res) { ForEach(RenderRes.allCases) { Text($0.label).tag($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Row(title: "Upscaling", detail: "How lower-resolution effects are stretched. Free: the compositor does it.") {
                Picker("", selection: custom.upscale) { ForEach(Upscale.allCases) { Text($0.label).tag($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Dial(title: "Particle density", value: custom.particles, range: 0.2...1.5, percent: true)
        }
        Card(title: "Game guard") {
            Row(title: "While a game or full-screen app is in front", detail: "Pause removes the overlay completely, so it costs nothing while you play. Calm freezes the effects in place. Games are found by the game category in their own app info, or by covering the whole screen.") {
                Picker("", selection: $state.fx.perf.gameGuard) { ForEach(GuardMode.allCases) { Text($0.label).tag($0) } }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Row(title: "Also treat these apps as games", detail: "Names separated by commas, as they appear in the menu bar. A game that runs in a window needs to be listed here.") {
                TextField("app names", text: $extra).textFieldStyle(.roundedBorder).frame(width: 240)
                    .onSubmit {
                        GameGuard.extraNames = extra.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
                        UserDefaults.standard.set(GameGuard.extraNames, forKey: "guard.extra")
                        GameGuard.shared.check()
                    }
            }
            Row(title: "Battery saver", detail: "On battery, drop to the Low preset.") { Switch(isOn: $state.fx.perf.batterySaver) }
        }
        Card(title: "Why there's no AI upscaling") {
            Note("Tweakaroo's effects are drawn shapes and gradients, so they're redrawn sharp at any size and there's nothing for AI upscaling to recover. Running an upscaling model every frame would use more graphics power than drawing the effects at full resolution.", size: 12)
        }
    }
}


struct EditorTab: View {
    var body: some View {
        Card(title: "Lumina video editor") {
            Row(title: "Edit video on a multi-lane timeline", detail: "Import videos, pictures and sound, then split, trim, slip, move, ripple delete and stack lanes. Fourteen distortions (twirl, glitch, liquid melt, kaleidoscope, worn tape, heat vision and more) update live as you drag, and can ramp over a clip. Big videos get light proxies made in the background; exports use the originals and the Mac's hardware encoder, up to 4K.") {
                Pill(title: "Open Lumina", filled: true) { LuminaWindow.shared.show() }
            }
        }
        Card(title: "Keys") {
            Note("Space play/pause · ← → one frame (⇧ one second) · S split · ⌫ ripple delete · ⌥⌫ delete and leave the gap · ⌘Z undo · ⇧⌘Z redo · + − zoom · ⌘S save · ⌘I import.\nOn the timeline: drag a strip to move it, ⌥-drag to slip the source under it, drag its edges to trim. Projects save on their own to Movies › Lumina Projects.", size: 12)
        }
    }
}
