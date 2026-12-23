import AppKit
import SwiftUI
import Charts
import UserNotifications
import QuickLookThumbnailing

// Kristal Command's window. The desktop shows through a system vibrancy
// backdrop drawn by the window server, so it costs nothing while the
// dashboard scrolls or refreshes. Chrome (sidebar, header) is the most
// see-through; reading surfaces stay mostly solid so numbers keep contrast.

enum KSection: String, CaseIterable, Identifiable {
    case overview = "Overview", content = "Content", insights = "Insights", planner = "Planner", inbox = "Inbox", audience = "Audience", accounts = "Accounts", sync = "Sync & import"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "chart.bar.xaxis"
        case .content: return "square.stack.3d.up"
        case .insights: return "sparkles"
        case .planner: return "calendar"
        case .inbox: return "tray.full"
        case .audience: return "person.3"
        case .accounts: return "person.crop.circle.badge.checkmark"
        case .sync: return "arrow.triangle.2.circlepath"
        }
    }
}

@MainActor
final class KNav: ObservableObject {
    @Published var section: KSection = .overview
    @Published var days = 30
    @Published var openPost: String?
    @Published var openDraft: String?
    @Published var toast: String?
    func post(_ id: String) { openPost = id; section = .content }
    func say(_ s: String) { toast = s; DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if self.toast == s { self.toast = nil } } }
}

@MainActor
final class KristalWindow: NSObject, NSWindowDelegate, UNUserNotificationCenterDelegate {
    static let shared = KristalWindow()
    private(set) var window: NSWindow?
    let nav = KNav()

    func show(_ section: KSection? = nil) {
        KristalHub.shared.start()
        if let section { nav.section = section }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Kristal Command"
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 1100, height: 700)
            let fx = NSVisualEffectView()
            fx.material = .underWindowBackground
            fx.blendingMode = .behindWindow
            fx.state = .followsWindowActiveState
            let host = NSHostingView(rootView: KRoot().environmentObject(KristalHub.shared).environmentObject(nav))
            host.translatesAutoresizingMaskIntoConstraints = false
            fx.addSubview(host)
            NSLayoutConstraint.activate([host.leadingAnchor.constraint(equalTo: fx.leadingAnchor), host.trailingAnchor.constraint(equalTo: fx.trailingAnchor),
                                         host.topAnchor.constraint(equalTo: fx.topAnchor), host.bottomAnchor.constraint(equalTo: fx.bottomAnchor)])
            w.contentView = fx
            w.setFrameAutosaveName("KristalWindow")
            w.center()
            w.delegate = self
            window = w
            if KristalHub.canNotify { UNUserNotificationCenter.current().delegate = self }
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // Clicking a reminder opens the draft that is due.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let draft = response.notification.request.content.userInfo["draft"] as? String
        Task { @MainActor in
            self.show(.planner)
            self.nav.openDraft = draft
            done()
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }
}

// MARK: - Palette and shared pieces

enum KLook {
    static let ice = Color(red: 0.50, green: 0.85, blue: 0.95)
    static let warm = Color(red: 0.95, green: 0.71, blue: 0.42)
    static let good = Color(red: 0.44, green: 0.86, blue: 0.63)
    static let bad = Color(red: 1.0, green: 0.54, blue: 0.54)
    static let panel = Color(red: 0.07, green: 0.09, blue: 0.14).opacity(0.80)
    static let inset = Color.black.opacity(0.32)
    static let edge = Color(red: 0.75, green: 0.88, blue: 1).opacity(0.09)
    static let dim = Color.white.opacity(0.58)
    static let faint = Color.white.opacity(0.38)
    static func hue(_ p: KPlatform) -> Color {
        switch p {
        case .videoSite: return Color(red: 1.0, green: 0.48, blue: 0.42)
        case .shortVideo: return Color(red: 0.42, green: 0.88, blue: 0.85)
        case .photoApp: return Color(red: 0.78, green: 0.61, blue: 1.0)
        case .microblog: return Color(red: 0.79, green: 0.83, blue: 0.89)
        case .other: return Color(red: 0.95, green: 0.79, blue: 0.42)
        }
    }
}

struct KCard<Content: View, Aside: View>: View {
    let title: String
    @ViewBuilder var aside: Aside
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title.uppercased()).font(.system(size: 11, weight: .semibold)).kerning(1).foregroundStyle(KLook.dim)
                Spacer()
                aside
            }
            content
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 11).fill(KLook.panel))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(KLook.edge))
        .overlay(alignment: .topLeading) {
            LinearGradient(colors: [KLook.ice.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 160, height: 1).padding(.leading, 14)
        }
    }
}
extension KCard where Aside == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) { self.title = title; self.aside = EmptyView(); self.content = content() }
}

struct KTag: View {
    let p: KPlatform; var handle: String? = nil
    var body: some View {
        HStack(spacing: 5) {
            Rectangle().fill(KLook.hue(p)).frame(width: 7, height: 7).rotationEffect(.degrees(45))
            Text(p.label).foregroundStyle(KLook.dim)
            if let handle { Text(handle).foregroundStyle(.white) }
        }.font(.system(size: 11.5))
    }
}

struct KSourceBadge: View {
    let source: String; var at: String? = nil
    var body: some View {
        let label = ["api": "live API", "import": "file import", "sample": "sample data"][source] ?? source
        let tint = source == "api" ? KLook.good : source == "import" ? KLook.warm : KLook.dim
        Text(at.map { "\(label) · \(kAgo($0))" } ?? label).font(.system(size: 10.5)).foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(tint.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: source == "sample" ? [3, 2] : [])))
    }
}

struct KPillTag: View {
    let text: String; var tint: Color = .white.opacity(0.6); var fill: Color = .white.opacity(0.07)
    var body: some View { Text(text).font(.system(size: 10.5)).foregroundStyle(tint).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(fill)).lineLimit(1).fixedSize() }
}

struct KButton: View {
    let title: String; var primary = false; var danger = false; var small = false; let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: small ? 11.5 : 12.5, weight: primary ? .semibold : .regular)).lineLimit(1).fixedSize()
                .foregroundStyle(primary ? Color(red: 0.02, green: 0.13, blue: 0.17) : danger ? KLook.bad : .white)
                .padding(.horizontal, small ? 9 : 12).padding(.vertical, small ? 3.5 : 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(primary ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.56, green: 0.88, blue: 0.96), Color(red: 0.31, green: 0.70, blue: 0.83)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color(red: 0.12, green: 0.16, blue: 0.24).opacity(0.75))))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(primary ? Color.clear : KLook.edge))
        }.buttonStyle(.plain)
    }
}

struct KTraction: View {
    let v: Int?
    var body: some View {
        if let v {
            Text("\(v)").font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(v >= 70 ? KLook.good : v <= 30 ? KLook.bad : .white)
                .frame(minWidth: 30).padding(.vertical, 1.5)
                .background(RoundedRectangle(cornerRadius: 5).fill(v >= 70 ? KLook.good.opacity(0.16) : v <= 30 ? KLook.bad.opacity(0.13) : Color.white.opacity(0.08)))
                .help("0–100, 50 = typical for this account")
        } else { Text("—").foregroundStyle(KLook.faint) }
    }
}

struct KHealthDot: View {
    let health: String
    var body: some View {
        Circle().fill(health == "ok" ? KLook.good : health == "expiring" ? KLook.warm : (health == "expired" || health == "error") ? KLook.bad : health == "manual" ? Color(red: 0.18, green: 0.56, blue: 0.69) : KLook.faint)
            .frame(width: 8, height: 8).shadow(color: health == "ok" ? KLook.good : .clear, radius: 3)
    }
}

struct KEmpty: View {
    let title: String; let text: String
    var body: some View {
        VStack(spacing: 8) { Text(title).font(.system(size: 15, weight: .semibold)); Text(text).foregroundStyle(KLook.dim).multilineTextAlignment(.center) }
            .frame(maxWidth: .infinity).padding(40)
    }
}

/// A gem drawn from two facets, the feature's mark inside Tweakaroo.
struct KGem: View {
    var size: CGFloat = 24
    var body: some View {
        ZStack {
            Path { p in p.move(to: CGPoint(x: 0.5, y: 0)); p.addLine(to: CGPoint(x: 1, y: 0.38)); p.addLine(to: CGPoint(x: 0.5, y: 1)); p.addLine(to: CGPoint(x: 0, y: 0.38)); p.closeSubpath() }
                .applying(CGAffineTransform(scaleX: size, y: size))
                .fill(LinearGradient(colors: [Color(red: 0.91, green: 0.98, blue: 1), KLook.ice, Color(red: 0.18, green: 0.56, blue: 0.69)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Path { p in p.move(to: CGPoint(x: 0.5, y: 0)); p.addLine(to: CGPoint(x: 1, y: 0.38)); p.addLine(to: CGPoint(x: 0.5, y: 0.38)); p.closeSubpath() }
                .applying(CGAffineTransform(scaleX: size, y: size)).fill(Color.white.opacity(0.45))
        }.frame(width: size, height: size).shadow(color: KLook.ice.opacity(0.45), radius: 5)
    }
}

// MARK: - Root

struct KRoot: View {
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    KGem()
                    Text("KRISTAL\nCOMMAND").font(.system(size: 11.5, weight: .bold)).kerning(0.8).lineSpacing(0)
                }.padding(.horizontal, 8).padding(.top, 34).padding(.bottom, 18)
                ForEach(KSection.allCases) { s in
                    Button { nav.section = s } label: {
                        HStack(spacing: 10) { Image(systemName: s.icon).frame(width: 16).foregroundStyle(KLook.ice.opacity(0.9)); Text(s.rawValue); Spacer() }
                            .font(.system(size: 13)).foregroundStyle(nav.section == s ? .white : KLook.dim)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(nav.section == s ? AnyShapeStyle(LinearGradient(colors: [KLook.ice.opacity(0.20), KLook.ice.opacity(0.03)], startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(Color.clear)))
                            .overlay(alignment: .leading) { if nav.section == s { Rectangle().fill(KLook.ice).frame(width: 2) } }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Button {
                    let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true; panel.prompt = "Export here"
                    if panel.runModal() == .OK, let u = panel.url, let out = try? KViews.export(hub.store.db, to: u) { nav.say("Exported to \(out.path)"); NSWorkspace.shared.activateFileViewerSelecting([out]) }
                } label: { Label("Export all", systemImage: "square.and.arrow.down").font(.system(size: 12.5)).foregroundStyle(KLook.dim) }.buttonStyle(.plain).padding(10)
            }
            .frame(width: 196).padding(.horizontal, 8)
            .background(Color(red: 0.05, green: 0.07, blue: 0.11).opacity(0.20))
            .overlay(alignment: .trailing) { Rectangle().fill(KLook.edge).frame(width: 1) }

            VStack(spacing: 0) {
                HStack {
                    Text(nav.section.rawValue).font(.system(size: 18, weight: .semibold))
                    Spacer()
                    if nav.section == .overview || nav.section == .content {
                        Picker("", selection: $nav.days) { Text("7 d").tag(7); Text("30 d").tag(30); Text("90 d").tag(90) }.pickerStyle(.segmented).frame(width: 170)
                    }
                }
                .padding(.horizontal, 22).padding(.top, 34).padding(.bottom, 12)
                .background(Color(red: 0.04, green: 0.06, blue: 0.09).opacity(0.12))
                .overlay(alignment: .bottom) { Rectangle().fill(KLook.edge).frame(height: 1) }
                if let t = nav.toast {
                    Text(t).font(.system(size: 12)).padding(.horizontal, 12).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(KLook.ice.opacity(0.10))).overlay(RoundedRectangle(cornerRadius: 8).stroke(KLook.ice.opacity(0.3)))
                        .padding(.horizontal, 22).padding(.top, 10).onTapGesture { nav.toast = nil }
                }
                Group {
                    switch nav.section {
                    case .overview: KOverviewView()
                    case .content: KContentView()
                    case .insights: KInsightsView()
                    case .planner: KPlannerView()
                    case .inbox: KInboxView()
                    case .audience: KAudienceView()
                    case .accounts: KAccountsView()
                    case .sync: KSyncView()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(red: 0.04, green: 0.06, blue: 0.09).opacity(0.14))
        }
        .foregroundStyle(.white)
        .ignoresSafeArea()
    }
}

// MARK: - Overview

struct KOverviewView: View {
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var o: KOverview?

    var body: some View {
        ScrollView {
            if let o {
                if o.fresh.isEmpty {
                    VStack(spacing: 12) {
                        KEmpty(title: "No accounts yet", text: "Connect a video site, a short-video app or a photo app, import an export from any platform, or load the sample workspace to look around.")
                        HStack { KButton(title: "Add an account", primary: true) { nav.section = .accounts }; KButton(title: "Load sample workspace") { KSample.load(hub.store); hub.changed() } }
                    }
                } else { content(o) }
            }
        }
        .task(id: "\(hub.revision)-\(nav.days)") { o = KViews.overview(hub.store.db, days: nav.days) }
    }

    func kpi(_ label: String, _ value: String, _ now: Double?, _ before: Double?, _ help: String = "") -> some View {
        var delta: (String, Color)?
        if let now, let before {
            if before == 0 { delta = now == 0 ? ("±0", KLook.faint) : ("new", KLook.good) }
            else { let d = (now - before) / abs(before); delta = abs(d) < 0.005 ? ("±0%", KLook.faint) : (String(format: "%@%.\(abs(d) < 0.1 ? 1 : 0)f%% vs previous", d > 0 ? "+" : "", d * 100), d > 0 ? KLook.good : KLook.bad) }
        }
        return VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(.system(size: 10.5, weight: .medium)).kerning(0.6).foregroundStyle(KLook.dim)
            Text(value).font(.system(size: 22, weight: .semibold).monospacedDigit())
            if let delta { Text(delta.0).font(.system(size: 11)).foregroundStyle(delta.1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(KLook.panel)).overlay(RoundedRectangle(cornerRadius: 10).stroke(KLook.edge))
        .overlay(alignment: .top) { LinearGradient(colors: [.clear, KLook.ice.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 2) }
        .help(help)
    }

    func present(_ o: KOverview) -> [KPlatform] { KPlatform.allCases.filter { p in o.pulse.contains { ($0.byPlatform[p] ?? 0) > 0 } } }

    @ViewBuilder func content(_ o: KOverview) -> some View {
        let t = o.totals, p = o.previous
        VStack(spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                kpi("Views gained", kCompact(t.views), Double(t.views), Double(p.views), "Growth measured between readings, not lifetime totals")
                kpi("Interactions", kCompact(t.interactions), Double(t.interactions), Double(p.interactions), "Likes + comments + shares + saves")
                kpi("Interaction ratio", kPct(t.ratio, 2), t.ratio, p.ratio, "Interactions gained ÷ views gained")
                kpi("Follower change", t.followerDelta.map { ($0 >= 0 ? "+" : "") + kCompact($0) } ?? "—", t.followerDelta.map(Double.init), p.followerDelta.map(Double.init))
                kpi("Posts published", "\(t.posts)", Double(t.posts), Double(p.posts))
                kpi("Comments received", kCompact(t.comments), Double(t.comments), Double(p.comments))
            }
            KCard(title: "Daily pulse · last \(nav.days) days", aside: { Text("views gained per day, by platform").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                Chart {
                    ForEach(o.pulse) { d in
                        ForEach(KPlatform.allCases.filter { (d.byPlatform[$0] ?? 0) > 0 }) { pl in
                            BarMark(x: .value("Day", KT.parse(d.day + "T12:00:00.000Z") ?? Date(), unit: .day), y: .value("Views", max(0, d.byPlatform[pl] ?? 0)))
                                .foregroundStyle(by: .value("Platform", pl.label))
                        }
                    }
                }
                .chartForegroundStyleScale(domain: present(o).map(\.label), range: present(o).map(KLook.hue))
                .chartYAxis { AxisMarks { v in AxisGridLine().foregroundStyle(KLook.edge); AxisValueLabel { Text(kCompact(v.as(Double.self))).font(.system(size: 10)).foregroundStyle(KLook.faint) } } }
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: max(1, nav.days / 8))) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(KLook.faint) } }
                .chartLegend(position: .bottom, alignment: .leading)
                .frame(height: 220)
            }
            HStack(alignment: .top, spacing: 14) {
                KCard(title: "Moving now", aside: { Text("most views gained in 48 h").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                    if o.movers.isEmpty { Text("Nothing has moved in the last 48 hours.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                    ForEach(o.movers) { m in
                        Button { nav.post(m.id) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.title).lineLimit(1).font(.system(size: 13))
                                    HStack(spacing: 4) { KTag(p: m.platform, handle: m.handle); Text("· \(m.kind) · \(KT.parse(m.publishedAt)?.formatted(.dateTime.month(.abbreviated).day()) ?? "")").font(.system(size: 11)).foregroundStyle(KLook.dim) }
                                }
                                Spacer()
                                Text("+" + kCompact(m.gained)).foregroundStyle(KLook.good).monospacedDigit()
                                Text(kCompact(m.views)).foregroundStyle(KLook.dim).monospacedDigit().frame(width: 52, alignment: .trailing)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider().overlay(KLook.edge)
                    }
                }
                KCard(title: "Data freshness", aside: { Button("Sync center →") { nav.section = .sync }.buttonStyle(.plain).foregroundStyle(KLook.ice).font(.system(size: 12)) }) {
                    ForEach(o.fresh) { f in
                        HStack {
                            KHealthDot(health: f.health)
                            VStack(alignment: .leading, spacing: 2) { KTag(p: f.platform, handle: f.handle); if let n = f.note { Text(n).font(.system(size: 11)).foregroundStyle(KLook.dim) } }
                            Spacer()
                            ForEach(f.sources, id: \.self) { KSourceBadge(source: $0) }
                            Text(kAgo(f.lastData)).foregroundStyle(KLook.dim).font(.system(size: 12)).frame(width: 70, alignment: .trailing)
                        }
                        Divider().overlay(KLook.edge)
                    }
                }
            }
        }.padding(20)
    }
}

// MARK: - Content

struct KContentView: View {
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var rows: [KPostRow] = []
    @State private var text = ""
    @State private var platform = ""
    @State private var kind = ""
    @State private var allTime = false
    @State private var ask = ""
    @State private var asked: (understood: [String], leftover: [String], notes: [String])?
    @State private var sort = "published"
    @State private var desc = true

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(KLook.ice)
                    TextField("", text: $ask, prompt: Text("Ask your data, e.g. “clips from the last 30 days with over 5% engagement from 18-24”").foregroundStyle(KLook.dim)).textFieldStyle(.plain).onSubmit(runAsk)
                    if asked != nil { KButton(title: "Clear", small: true) { asked = nil; ask = ""; reload() } }
                    KButton(title: "Ask", primary: true, small: true, action: runAsk)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [KLook.ice.opacity(0.12), KLook.panel], startPoint: .leading, endPoint: .trailing)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(KLook.ice.opacity(0.3)))
                if let a = asked {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("Understood:").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                            ForEach(a.understood, id: \.self) { KPillTag(text: $0, tint: KLook.ice, fill: KLook.ice.opacity(0.12)) }
                            if !a.leftover.isEmpty { Text("Not understood: " + a.leftover.joined(separator: " ")).font(.system(size: 11.5)).foregroundStyle(KLook.warm) }
                        }
                        ForEach(a.notes, id: \.self) { Text($0).font(.system(size: 11.5)).foregroundStyle(KLook.dim) }
                    }
                } else {
                    HStack(spacing: 8) {
                        TextField("Search titles and captions", text: $text).textFieldStyle(.roundedBorder).frame(width: 260).onChange(of: text) { _, _ in reload() }
                        Picker("", selection: $platform) { Text("All platforms").tag(""); ForEach(KPlatform.allCases) { Text($0.label).tag($0.rawValue) } }.frame(width: 150).onChange(of: platform) { _, _ in reload() }
                        Picker("", selection: $kind) { Text("All formats").tag(""); ForEach(KPostKind.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) } }.frame(width: 140).onChange(of: kind) { _, _ in reload() }
                        Toggle("All time", isOn: $allTime).toggleStyle(.checkbox).onChange(of: allTime) { _, _ in reload() }
                        Spacer()
                        Text("\(rows.count) posts · \(kCompact(rows.reduce(0) { $0 + ($1.views ?? 0) })) views").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                    }
                }
                table
            }
            if let id = nav.openPost { KPostDetail(id: id).frame(width: 420) }
        }
        .padding(20)
        .task(id: "\(hub.revision)-\(nav.days)") { if asked == nil { reload() } }
    }

    func reload() {
        rows = KViews.posts(hub.store.db, platform: KPlatform(rawValue: platform), kind: kind, text: text, days: allTime ? nil : nav.days)
    }

    func runAsk() {
        guard !ask.trimmingCharacters(in: .whitespaces).isEmpty else { asked = nil; reload(); return }
        let q = KAsk.parse(ask)
        let r = KAsk.run(hub.store.db, hub.snapshot, q)
        let all = Dictionary(KViews.posts(hub.store.db).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        rows = r.ids.compactMap { all[$0] }
        asked = (q.understood, q.leftover, r.notes)
        sort = "none"
    }

    func key(_ r: KPostRow) -> Double {
        let s = hub.snapshot.signals[r.id]
        switch sort {
        case "views": return Double(r.views ?? -1)
        case "likes": return Double(r.likes ?? -1)
        case "comments": return Double(r.comments ?? -1)
        case "ratio": return r.ratio ?? -1
        case "gain": return Double(r.gain48 ?? -1)
        case "traction": return Double(s?.traction ?? -1)
        case "velocity": return s?.velocity ?? -1
        default: return KT.secs(r.publishedAt)
        }
    }

    var sorted: [KPostRow] { sort == "none" ? rows : rows.sorted { desc ? key($0) > key($1) : key($0) < key($1) } }

    func header(_ title: String, _ k: String, width: CGFloat? = nil, trailing: Bool = true) -> some View {
        Button { if sort == k { desc.toggle() } else { sort = k; desc = true } } label: {
            Text(title.uppercased() + (sort == k ? (desc ? " ▾" : " ▴") : "")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(KLook.dim)
                .frame(width: width, alignment: trailing ? .trailing : .leading)
        }.buttonStyle(.plain)
    }

    var table: some View {
        let compact = nav.openPost != nil
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("POST").font(.system(size: 10.5, weight: .medium)).foregroundStyle(KLook.dim).frame(maxWidth: .infinity, alignment: .leading)
                header("Published", "published", width: 80, trailing: false)
                header("Traction", "traction", width: 62)
                header("Views", "views", width: 56)
                header("Likes", "likes", width: 52)
                if !compact { header("Comments", "comments", width: 70) }
                header("Ratio", "ratio", width: 52)
                if !compact { header("48 h", "gain", width: 56); header("Views/h", "velocity", width: 62) }
            }.padding(.horizontal, 12).padding(.vertical, 8).background(Color.black.opacity(0.25))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(sorted) { r in
                        let s = hub.snapshot.signals[r.id]
                        Button { nav.openPost = r.id } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title).lineLimit(1).font(.system(size: 13))
                                    HStack(spacing: 4) {
                                        KTag(p: r.platform, handle: r.handle)
                                        Text("· \(r.kind)\(r.durationS.map { " · " + Self.dur($0) } ?? "")").foregroundStyle(KLook.dim)
                                        if r.echoCount > 0 { Text("◇ \(r.echoCount + 1) places").foregroundStyle(KLook.ice).help("Same content found on other accounts") }
                                    }.font(.system(size: 11))
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                Text(KT.parse(r.publishedAt)?.formatted(.dateTime.month(.abbreviated).day()) ?? "").foregroundStyle(KLook.dim).frame(width: 80, alignment: .leading)
                                KTraction(v: s?.traction).frame(width: 62, alignment: .trailing)
                                Text(kCompact(r.views)).frame(width: 56, alignment: .trailing)
                                Text(kCompact(r.likes)).frame(width: 52, alignment: .trailing)
                                if !compact { Text(kCompact(r.comments)).frame(width: 70, alignment: .trailing) }
                                Text(kPct(r.ratio)).frame(width: 52, alignment: .trailing)
                                if !compact {
                                    Text(r.gain48.map { $0 > 0 ? "+" + kCompact($0) : "—" } ?? "—").foregroundStyle((r.gain48 ?? 0) > 0 ? KLook.good : KLook.faint).frame(width: 56, alignment: .trailing)
                                    Text(s?.velocity.map { kCompact(max(0, $0)) } ?? "—").frame(width: 62, alignment: .trailing)
                                }
                            }
                            .font(.system(size: 12.5).monospacedDigit())
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(nav.openPost == r.id ? KLook.ice.opacity(0.10) : Color.clear)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider().overlay(KLook.edge)
                    }
                    if rows.isEmpty { KEmpty(title: "No posts match", text: "Change the filters, or connect or import an account.") }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(KLook.panel)).clipShape(RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(KLook.edge))
    }

    static func dur(_ s: Double) -> String { let m = Int(s) / 60, r = Int(s) % 60; return m >= 60 ? String(format: "%d:%02d:%02d", m / 60, m % 60, r) : String(format: "%d:%02d", m, r) }
}

struct KPostDetail: View {
    let id: String
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var row: KPostRow?
    @State private var readings: [KReading] = []
    @State private var echoes: [KPostRow] = []
    @State private var comments: [KRow] = []

    var body: some View {
        ScrollView {
            if let r = row {
                let s = hub.snapshot.signals[r.id]
                VStack(alignment: .leading, spacing: 10) {
                    HStack { KTag(p: r.platform, handle: r.handle); Spacer(); Button { nav.openPost = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(KLook.dim) }
                    if let t = r.thumbnail, let u = URL(string: t) { AsyncImage(url: u) { $0.resizable().aspectRatio(contentMode: .fit) } placeholder: { Color.clear }.clipShape(RoundedRectangle(cornerRadius: 8)) }
                    Text(r.title).font(.system(size: 15, weight: .semibold))
                    Text("\(r.kind) · \(KT.parse(r.publishedAt)?.formatted(date: .abbreviated, time: .shortened) ?? "")\(r.durationS.map { " · " + KContentView.dur($0) } ?? "")").font(.system(size: 11)).foregroundStyle(KLook.dim)
                    HStack { KSourceBadge(source: r.source, at: r.checkedAt); if let p = r.permalink, let u = URL(string: p) { Button("Open on \(r.platform.label)") { NSWorkspace.shared.open(u) }.buttonStyle(.plain).foregroundStyle(KLook.ice).font(.system(size: 12)) } }
                    HStack(spacing: 6) {
                        ForEach([("views", kCompact(r.views)), ("likes", kCompact(r.likes)), ("comments", kCompact(r.comments)), ("inter. ratio", kPct(r.ratio))], id: \.0) { l, v in
                            VStack(alignment: .leading, spacing: 1) { Text(v).font(.system(size: 15, weight: .semibold)); Text(l).font(.system(size: 10.5)).foregroundStyle(KLook.dim) }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(8).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset))
                        }
                    }
                    if let s, let tr = s.traction {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { KTraction(v: tr); Text("traction").fontWeight(.semibold); Text("50 = typical for this account").font(.system(size: 11)).foregroundStyle(KLook.dim) }
                            Text([s.lift.map { String(format: "Views ×%.2f your usual at this age.", $0) }, s.depthLift.map { String(format: "Interaction depth ×%.2f your usual.", $0) },
                                  s.velocity.map { "\(kCompact(max(0, $0))) views/h lately" + (s.accel.map { String(format: ", %@ (×%.2f).", $0 >= 1 ? "speeding up" : "slowing", $0) } ?? ".") }]
                                .compactMap { $0 }.joined(separator: " ")).font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                        }.padding(10).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset))
                    }
                    Text("GROWTH — views solid, interactions dashed").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(KLook.dim).padding(.top, 4)
                    if readings.filter({ $0.views != nil }).count < 2 { Text("Not enough readings yet to draw growth.").font(.system(size: 11.5)).foregroundStyle(KLook.dim) }
                    else {
                        let maxV = Double(readings.compactMap(\.views).max() ?? 1), maxI = Double(max(1, readings.map(\.interactions).max() ?? 1))
                        Chart {
                            ForEach(readings.filter { $0.views != nil }) { p in
                                LineMark(x: .value("t", p.at), y: .value("v", Double(p.views!)), series: .value("s", "views")).foregroundStyle(KLook.ice).lineStyle(StrokeStyle(lineWidth: 2))
                                LineMark(x: .value("t", p.at), y: .value("v", Double(p.interactions) / maxI * maxV), series: .value("s", "inter")).foregroundStyle(KLook.warm).lineStyle(StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                            }
                        }
                        .chartYAxis { AxisMarks { v in AxisValueLabel { Text(kCompact(v.as(Double.self))).font(.system(size: 9.5)).foregroundStyle(KLook.faint) } } }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(KLook.faint) } }
                        .frame(height: 150)
                        Text("\(readings.count) readings stored").font(.system(size: 11)).foregroundStyle(KLook.dim)
                    }
                    if !echoes.isEmpty {
                        Text("ECHOES ON OTHER ACCOUNTS").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(KLook.dim).padding(.top, 4)
                        ForEach(echoes) { e in
                            Button { nav.openPost = e.id } label: { HStack { KTag(p: e.platform, handle: e.handle); Spacer(); Text(kCompact(e.views)); Text(kPct(e.ratio)).foregroundStyle(KLook.dim) }.contentShape(Rectangle()) }.buttonStyle(.plain)
                        }
                        Button("Not the same content? Unlink this post") { KEcho.unlink(hub.store.db, r.id); hub.changed() }.buttonStyle(.plain).foregroundStyle(KLook.ice).font(.system(size: 11.5))
                    }
                    if !r.caption.isEmpty {
                        Text("CAPTION").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(KLook.dim).padding(.top, 4)
                        Text(r.caption).font(.system(size: 12)).foregroundStyle(KLook.dim).textSelection(.enabled)
                    }
                    if !comments.isEmpty {
                        Text("LATEST COMMENTS").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(KLook.dim).padding(.top, 4)
                        ForEach(comments, id: \.self.description) { c in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack { Text(c.s("author_name")).fontWeight(.semibold); Text(kAgo(c.s("published_at")) + (c.i("like_count") > 0 ? " · \(kLikes(c.i("like_count")))" : "")).foregroundStyle(KLook.dim).font(.system(size: 11)) }
                                Text(c.s("body"))
                            }.font(.system(size: 12)).padding(.leading, 8).overlay(alignment: .leading) { Rectangle().fill(c.i("by_owner") == 1 ? KLook.ice : KLook.edge).frame(width: 2) }
                        }
                    }
                }.padding(14)
            }
        }
        .background(RoundedRectangle(cornerRadius: 11).fill(KLook.panel)).overlay(RoundedRectangle(cornerRadius: 11).stroke(KLook.edge))
        .task(id: "\(id)-\(hub.revision)") {
            row = KViews.post(hub.store.db, id)
            readings = KViews.readings(hub.store.db, id)
            echoes = row.map { KViews.echoes(hub.store.db, $0) } ?? []
            comments = KViews.comments(hub.store.db, post: id)
        }
    }
}
