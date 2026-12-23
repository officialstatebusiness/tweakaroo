import AppKit
import SwiftUI
import Charts

// MARK: - Audience

struct KAudienceView: View {
    @EnvironmentObject var hub: KristalHub
    @State private var blocks: [KAudienceBlock] = []
    static let titles = ["age_gender": "Age × gender", "age": "Age", "gender": "Gender", "country": "Countries", "city": "Cities", "hour": "Active hours", "weekday": "Active days"]
    static func region(_ c: String) -> String { c.count == 2 ? (Locale.current.localizedString(forRegionCode: c) ?? c) : c }

    var body: some View {
        ScrollView {
            if blocks.isEmpty {
                KEmpty(title: "No audience data yet", text: "The video site supplies age, gender and country once a channel has enough views; photo app for accounts with 100+ followers. For other platforms, import the demographics file from their analytics export.")
            }
            VStack(spacing: 14) {
                ForEach(Array(Dictionary(grouping: blocks, by: \.accountId).sorted { $0.key < $1.key }), id: \.key) { acc, bs in
                    let hasAG = bs.contains { $0.dimension == "age_gender" }
                    KCard(title: bs[0].handle, aside: { KTag(p: bs[0].platform) }) {
                        KTrendsRow(account: acc)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
                            ForEach(bs.filter { !(hasAG && $0.dimension == "age") }) { b in KAudienceCard(b: b) }
                        }
                    }
                }
            }.padding(20)
        }
        .task(id: hub.revision) { blocks = KViews.audience(hub.store.db) }
    }
}

struct KAudienceCard: View {
    let b: KAudienceBlock
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(KAudienceView.titles[b.dimension] ?? b.dimension).font(.system(size: 13, weight: .semibold)); Spacer(); KSourceBadge(source: b.source, at: b.observedAt) }
            Text((b.windowStart == b.windowEnd ? "as exported \(b.windowEnd)" : "\(b.windowStart) → \(b.windowEnd)") + (b.dimension == "country" && b.source == "api" ? " · share of all views" : ""))
                .font(.system(size: 11)).foregroundStyle(KLook.dim)
            if b.dimension == "age_gender" { KMirror(slices: b.slices) }
            else if b.dimension == "hour" { KHourRing(slices: b.slices).frame(height: 200) }
            else {
                let mx = max(0.0001, b.slices.prefix(12).map(\.1).max() ?? 0)
                ForEach(Array(b.slices.prefix(12)), id: \.0) { s in
                    HStack(spacing: 8) {
                        Text(b.dimension == "country" ? KAudienceView.region(s.0) : s.0).font(.system(size: 11.5)).foregroundStyle(KLook.dim).lineLimit(1).frame(width: 110, alignment: .leading)
                        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Color.black.opacity(0.4)); Capsule().fill(LinearGradient(colors: [Color(red: 0.18, green: 0.56, blue: 0.69), KLook.ice], startPoint: .leading, endPoint: .trailing)).frame(width: g.size.width * s.1 / mx) } }.frame(height: 8)
                        Text(String(format: "%.1f%%", s.1 * 100)).font(.system(size: 11.5).monospacedDigit()).frame(width: 46, alignment: .trailing)
                    }
                }
            }
        }.padding(12).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset)).overlay(RoundedRectangle(cornerRadius: 8).stroke(KLook.edge))
    }
}

// Age × gender as mirrored bars around a centre spine.
struct KMirror: View {
    let slices: [(String, Double)]
    var body: some View {
        let ages = Array(Set(slices.map { String($0.0.split(separator: "|").first ?? "") })).sorted()
        let get = { (a: String, g: String) in slices.first { $0.0 == "\(a)|\(g)" }?.1 ?? 0 }
        let mx = max(0.0001, slices.map(\.1).max() ?? 0)
        VStack(spacing: 3) {
            HStack { Text("FEMALE").frame(maxWidth: .infinity, alignment: .trailing); Text("").frame(width: 56); Text("MALE").frame(maxWidth: .infinity, alignment: .leading) }.font(.system(size: 9.5)).foregroundStyle(KLook.faint)
            ForEach(ages, id: \.self) { a in
                HStack(spacing: 6) {
                    GeometryReader { g in HStack(spacing: 4) { Spacer(); Text(String(format: "%.1f", get(a, "female") * 100)).font(.system(size: 9.5)).foregroundStyle(KLook.faint).fixedSize()
                        RoundedRectangle(cornerRadius: 2).fill(KLook.hue(.photoApp)).frame(width: max(1, (g.size.width - 36) * get(a, "female") / mx)) } }.frame(height: 10)
                    Text(a).font(.system(size: 11)).foregroundStyle(KLook.dim).frame(width: 56)
                    GeometryReader { g in HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(KLook.ice).frame(width: max(1, (g.size.width - 36) * get(a, "male") / mx))
                        Text(String(format: "%.1f", get(a, "male") * 100)).font(.system(size: 9.5)).foregroundStyle(KLook.faint).fixedSize(); Spacer() } }.frame(height: 10)
                }
            }
        }
    }
}

struct KHourRing: View {
    let slices: [(String, Double)]
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), R = min(size.width, size.height) * 0.36
            let mx = max(0.0001, slices.map(\.1).max() ?? 0)
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R * 0.45, y: c.y - R * 0.45, width: R * 0.9, height: R * 0.9)), with: .color(KLook.edge))
            for h in 0..<24 {
                let s = slices.first { Int($0.0) == h }?.1 ?? 0
                let a0 = (Double(h) - 6) / 24 * 2 * .pi, a1 = (Double(h + 1) - 6) / 24 * 2 * .pi - 0.02
                let r0 = R * 0.5, r1 = r0 + s / mx * R * 0.7
                var p = Path()
                p.addArc(center: c, radius: r1, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                p.addArc(center: c, radius: r0, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
                p.closeSubpath()
                ctx.fill(p, with: .color(KLook.ice.opacity(0.35 + s / mx * 0.65)))
            }
            for h in [0, 6, 12, 18] {
                let a = (Double(h) - 6) / 24 * 2 * .pi
                ctx.draw(Text(String(format: "%02d", h)).font(.system(size: 10)).foregroundStyle(KLook.faint), at: CGPoint(x: c.x + R * 1.32 * cos(a), y: c.y + R * 1.32 * sin(a)))
            }
        }
    }
}

// Follower history and how each audience group's share moved, drawn as
// change in points since the first window around a zero line: a plain 0–100 %
// scale flattens one- or two-point shifts into straight lines.
struct KTrendsRow: View {
    let account: String
    @EnvironmentObject var hub: KristalHub
    @State private var t: KTrend?
    static let hues: [Color] = [KLook.ice, Color(red: 0.78, green: 0.61, blue: 1), KLook.warm, KLook.good, KLook.bad, Color(red: 0.79, green: 0.83, blue: 0.89)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
            if let t {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text("Followers").font(.system(size: 13, weight: .semibold)); Spacer(); if let l = t.followers.last { KSourceBadge(source: l.2, at: KT.iso(l.0)) } }
                    if t.followers.count < 2 { Text("Follower history appears after a second day of readings.").font(.system(size: 11.5)).foregroundStyle(KLook.dim) }
                    else {
                        let d = t.followers.last!.1 - t.followers.first!.1
                        HStack { Text(kCompact(t.followers.last!.1)).fontWeight(.semibold); Text("\(d >= 0 ? "+" : "")\(kCompact(d)) since \(t.followers.first!.0.formatted(.dateTime.month(.abbreviated).day()))").font(.system(size: 11.5)).foregroundStyle(d >= 0 ? KLook.good : KLook.bad) }
                        let lo = Double(t.followers.map(\.1).min()!), hi = Double(t.followers.map(\.1).max()!)
                        Chart(t.followers, id: \.0) { p in
                            AreaMark(x: .value("t", p.0), yStart: .value("lo", lo), yEnd: .value("v", Double(p.1))).foregroundStyle(KLook.ice.opacity(0.12))
                            LineMark(x: .value("t", p.0), y: .value("v", Double(p.1))).foregroundStyle(KLook.ice)
                        }
                        .chartYScale(domain: lo...max(hi, lo + 1))
                        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { v in AxisValueLabel { Text((v.as(Double.self) ?? 0) >= 1000 ? String(format: "%.1fK", (v.as(Double.self) ?? 0) / 1000) : kCompact(v.as(Double.self))).font(.system(size: 9.5)).foregroundStyle(KLook.faint) } } }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(KLook.faint) } }
                        .frame(height: 120)
                    }
                }.padding(12).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset))
                ForEach(t.dims.filter { $0.windows.count >= 2 }, id: \.dimension) { dim in
                    KTrendCard(dimension: dim.dimension, windows: dim.windows, series: dim.series)
                }
            }
        }
        .task(id: "\(account)-\(hub.revision)") { t = KViews.trend(hub.store.db, account: account) }
    }
}

struct KTrendPt: Identifiable {
    let group: String
    let index: Int
    let change: Double
    let hue: Int
    var id: String { "\(group)-\(index)" }
}

struct KTrendCard: View {
    let dimension: String
    let windows: [String]
    let series: [(bucket: String, shares: [Double?])]

    var points: [KTrendPt] {
        var out: [KTrendPt] = []
        for (k, s) in series.enumerated() {
            let first: Double = s.shares.compactMap { $0 }.first ?? 0
            for (i, v) in s.shares.enumerated() { if let v { out.append(KTrendPt(group: s.bucket, index: i, change: (v - first) * 100, hue: k % 6)) } }
        }
        return out
    }

    var legend: [(Color, String, String, Double)] {
        series.enumerated().map { k, s in
            let vals = s.shares.compactMap { $0 }
            let pp: Double = vals.count > 1 ? (vals.last! - vals.first!) * 100 : 0
            let name = dimension == "country" ? KAudienceView.region(s.bucket) : s.bucket
            return (KTrendsRow.hues[k % 6], "\(name) \(String(format: "%.1f%%", (vals.last ?? 0) * 100))", abs(pp) >= 0.5 ? String(format: " %+.1f pt", pp) : "", pp)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(KAudienceView.titles[dimension] ?? dimension) over time").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(windows.count) windows").font(.system(size: 11)).foregroundStyle(KLook.dim)
            }
            Chart(points) { (p: KTrendPt) in
                LineMark(x: .value("window", p.index), y: .value("change", p.change), series: .value("group", p.group))
                    .foregroundStyle(KTrendsRow.hues[p.hue])
                    .interpolationMethod(.catmullRom)
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { (v: AxisValue) in
                    AxisGridLine().foregroundStyle(KLook.edge)
                    AxisValueLabel { Text(String(format: "%+.1f pt", v.as(Double.self) ?? 0)).font(.system(size: 9.5)).foregroundStyle(KLook.faint) }
                }
            }
            .frame(height: 110)
            HStack(spacing: 4) {
                Text(windows.first ?? "").font(.system(size: 10)).foregroundStyle(KLook.faint)
                Spacer()
                Text(windows.last ?? "").font(.system(size: 10)).foregroundStyle(KLook.faint)
            }
            FlowText(items: legend)
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset))
    }
}

struct FlowText: View {
    let items: [(Color, String, String, Double)]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 3) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(it.0).frame(width: 8, height: 8); Text(it.1).foregroundStyle(KLook.dim); Text(it.2).foregroundStyle(it.3 > 0 ? KLook.good : KLook.bad) }.font(.system(size: 11))
            }
        }
    }
}

// MARK: - Accounts

struct KAccountsView: View {
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var accounts: [KAccount] = []
    @State private var busy = false
    @State private var videoClientId = ""
    @State private var videoClientSecret = ""
    @State private var videoTesting = true
    @State private var clipKey = ""
    @State private var clipSecret = ""
    @State private var photoToken = ""
    @State private var manualPlatform = KPlatform.shortVideo
    @State private var manualHandle = ""

    func act(_ ok: String, _ work: @escaping () async throws -> Void) {
        busy = true
        Task { do { try await work(); nav.say(ok) } catch { nav.say(String(describing: error)) }; busy = false; hub.changed(); accounts = hub.store.accounts() }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                KCard(title: "Connected accounts") {
                    if accounts.isEmpty { Text("None yet.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                    ForEach(accounts) { a in
                        HStack {
                            KHealthDot(health: a.health)
                            VStack(alignment: .leading, spacing: 2) { KTag(p: a.platform, handle: a.handle); Text(a.displayName).font(.system(size: 11)).foregroundStyle(KLook.dim) }
                            Spacer()
                            Text(a.linkKind == "oauth" ? "live sync" : a.linkKind == "import" ? "file import" : "sample").foregroundStyle(KLook.dim).font(.system(size: 12)).frame(width: 80)
                            Text(a.healthNote ?? a.health).foregroundStyle(KLook.dim).font(.system(size: 11.5)).frame(width: 260, alignment: .leading).lineLimit(2)
                            KButton(title: "Remove", danger: true, small: true) {
                                let al = NSAlert(); al.messageText = "Remove \(a.handle) and all of its stored data from this Mac?"; al.informativeText = "This can't be undone."; al.addButton(withTitle: "Remove"); al.addButton(withTitle: "Cancel")
                                if al.runModal() == .alertFirstButtonReturn { if let r = a.vaultRef { hub.vault.remove(r) }; hub.store.removeAccount(a.id); hub.changed(); accounts = hub.store.accounts() }
                            }
                        }
                        Divider().overlay(KLook.edge)
                    }
                    HStack {
                        if accounts.contains(where: { $0.linkKind == "sample" }) { KButton(title: "Clear sample workspace") { KSample.clear(hub.store); hub.changed(); accounts = hub.store.accounts() } }
                        else { KButton(title: "Load sample workspace") { KSample.load(hub.store); hub.changed(); accounts = hub.store.accounts(); nav.say("Sample workspace loaded (labelled “sample data” everywhere)") } }
                    }
                }
                HStack(alignment: .top, spacing: 14) {
                    KCard(title: "Video site · live sync") {
                        let configured = hub.vault.has(KVideoSite.clientEntry)
                        if !configured {
                            steps(["In your cloud console create a project and enable the video site's data and analytics APIs.",
                                   "Configure the OAuth consent screen (External, add yourself as a test user).",
                                   "Create credentials → OAuth client ID → Desktop app, and paste the ID and secret below."])
                        } else {
                            Text("OAuth client saved in the vault.\(hub.vault.get(KVideoSite.clientEntry, as: KVideoSiteClient.self)?.testingMode == true ? " Testing mode: the provider ends sign-ins after 7 days; you'll be reminded to reconnect." : "")").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                            KButton(title: busy ? "Waiting for browser sign-in…" : "Connect a video site channel", primary: true) {
                                act("Video site channel connected; first sync started") { let a = try await KVideoSite.connect(store: hub.store, vault: hub.vault, open: hub.openURL); await hub.connected(a) }
                            }.disabled(busy)
                        }
                        DisclosureGroup(configured ? "Replace OAuth client" : "OAuth client") {
                            TextField("Client ID", text: $videoClientId).textFieldStyle(.roundedBorder)
                            SecureField("Client secret", text: $videoClientSecret).textFieldStyle(.roundedBorder)
                            Toggle("Consent screen is in “Testing” status", isOn: $videoTesting).toggleStyle(.checkbox)
                            KButton(title: "Save to vault") {
                                guard videoClientId.trimmingCharacters(in: .whitespaces).hasSuffix(".apps.googleusercontent.com") else { nav.say("That doesn't look like a cloud OAuth client ID"); return }
                                try? hub.vault.put(KVideoSite.clientEntry, KVideoSiteClient(clientId: videoClientId.trimmingCharacters(in: .whitespaces), clientSecret: videoClientSecret.trimmingCharacters(in: .whitespaces), testingMode: videoTesting))
                                videoClientSecret = ""; hub.changed(); nav.say("OAuth client saved in the vault")
                            }.disabled(videoClientId.isEmpty || videoClientSecret.isEmpty)
                        }.font(.system(size: 12))
                    }
                    KCard(title: "Short-video app · live sync") {
                        let configured = hub.vault.has(KShortVideo.clientEntry)
                        if !configured {
                            steps(["On the short-video app's developer site create an app with its desktop login product and its display API.",
                                   "Request user.info.basic, user.info.profile, user.info.stats and video.list; add your short-video app account as a sandbox target user.",
                                   "Add the redirect URI http://127.0.0.1:*/callback, then paste the client key and secret here."])
                        } else {
                            Text("Client saved in the vault. Comments, saves and audience aren't offered by the short-video app's API; import them from the short-video app's own studio.").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                            KButton(title: busy ? "Waiting for browser sign-in…" : "Connect a short-video app account", primary: true) {
                                act("Short-video app account connected; first sync started") { let a = try await KShortVideo.connect(store: hub.store, vault: hub.vault, open: hub.openURL); await hub.connected(a) }
                            }.disabled(busy)
                        }
                        DisclosureGroup(configured ? "Replace client" : "Client key and secret") {
                            TextField("Client key", text: $clipKey).textFieldStyle(.roundedBorder)
                            SecureField("Client secret", text: $clipSecret).textFieldStyle(.roundedBorder)
                            KButton(title: "Save to vault") { try? hub.vault.put(KShortVideo.clientEntry, KShortVideoClient(clientKey: clipKey.trimmingCharacters(in: .whitespaces), clientSecret: clipSecret.trimmingCharacters(in: .whitespaces))); clipSecret = ""; hub.changed(); nav.say("Short-video app client saved in the vault") }
                                .disabled(clipKey.isEmpty || clipSecret.isEmpty)
                        }.font(.system(size: 12))
                    }
                }
                HStack(alignment: .top, spacing: 14) {
                    KCard(title: "Photo app · live sync") {
                        steps(["Switch the photo app account to Professional (Business or Creator).",
                               "On the photo app's developer site create an app with its photo product → API setup with business login, and add your account as a tester.",
                               "Under Generate access tokens, generate a token for your account (with insights and comments permissions) and paste it here. It's checked, kept only in the vault, and renewed automatically."])
                        SecureField("Photo app access token", text: $photoToken).textFieldStyle(.roundedBorder)
                        KButton(title: busy ? "Checking…" : "Connect photo app", primary: true) {
                            let tok = photoToken
                            act("Photo app account connected; first sync started") { let a = try await KPhotoApp.connect(store: hub.store, vault: hub.vault, token: tok); photoToken = ""; await hub.connected(a) }
                        }.disabled(busy || photoToken.count < 20)
                    }
                    KCard(title: "Import-based account") {
                        Text("Create an account to receive file imports (X, personal accounts, anything else), then import its exports in Sync & import.").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                        HStack {
                            Picker("", selection: $manualPlatform) { ForEach(KPlatform.allCases) { Text($0.label).tag($0) } }.frame(width: 130)
                            TextField("@handle", text: $manualHandle).textFieldStyle(.roundedBorder)
                            KButton(title: "Add") {
                                let h = manualHandle.trimmingCharacters(in: .whitespaces); guard !h.isEmpty else { return }
                                let a = hub.store.upsertAccount(platform: manualPlatform, externalId: "manual:\(h.lowercased())", handle: h, displayName: h, linkKind: "import")
                                hub.store.setHealth(a.id, "manual", "Updated by file import"); manualHandle = ""; hub.changed(); accounts = hub.store.accounts(); nav.say("\(h) added")
                            }
                        }
                    }
                }
                KCard(title: "How each platform's data gets in") {
                    ForEach([(KPlatform.videoSite, "live API", "Your own cloud OAuth client (Data API v3 + Analytics). Sync only reads; one extra permission lets you post comment replies from the Inbox, always after you confirm."),
                             (.shortVideo, "live API", "Your own developer app on the short-video app (sandbox is enough): profile, videos and view/like/comment/share counts. Comments, saves and audience come from the short-video app's own studio exports; DMs from Download your data."),
                             (.photoApp, "live API", "Business/Creator accounts: posts, clips, stories, views/likes/saves/shares, comments and follower demographics (100+ followers). Personal accounts use Download your information (JSON, includes DMs)."),
                             (.microblog, "file import", "The microblog app's analytics export or the account archive (posts and DMs). API read access is a paid tier, so import keeps this free."),
                             (.other, "file import", "Any CSV or JSON with dates plus metrics, demographics, follower lists or messages. Columns are matched automatically and shown before anything is saved.")], id: \.0) { p, how, text in
                        HStack(alignment: .top) {
                            KTag(p: p).frame(width: 100, alignment: .leading)
                            KPillTag(text: how, tint: how == "live API" ? KLook.good : KLook.warm, fill: (how == "live API" ? KLook.good : KLook.warm).opacity(0.14)).frame(width: 80, alignment: .leading)
                            Text(text).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                        }
                        Divider().overlay(KLook.edge)
                    }
                }
            }.padding(20)
        }
        .task(id: hub.revision) { accounts = hub.store.accounts() }
    }

    func steps(_ s: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) { ForEach(Array(s.enumerated()), id: \.offset) { i, t in Text("\(i + 1). \(t)").font(.system(size: 11.5)).foregroundStyle(KLook.dim).fixedSize(horizontal: false, vertical: true) } }
    }
}

// MARK: - Sync & import

struct KSyncView: View {
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var preview: KImport.Preview?
    @State private var extra: [URL] = []
    @State private var target = ""
    @State private var lanes: [KLane] = []
    @State private var runs: [KRow] = []
    @State private var imports: [KRow] = []
    @State private var log: [String] = []
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    KCard(title: "Import an export file", aside: { Text("CSV · TSV · JSON · JS").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                        if let p = preview {
                            HStack { Text(p.fileName).fontWeight(.semibold); if !extra.isEmpty { Text("+ \(extra.count) more file(s)").foregroundStyle(KLook.dim) }; Text("· \(p.rowCount) \(p.shape == "messages" ? "messages" : "rows") · detected"); KPillTag(text: p.shape) }.font(.system(size: 12.5))
                            Text("Readings will be dated \(p.observedAt.formatted(date: .abbreviated, time: .shortened)) (the file's modified time).").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                            ForEach(p.columns.sorted { $0.key.rawValue < $1.key.rawValue }, id: \.key) { f, col in HStack { Text(f.rawValue).foregroundStyle(KLook.dim).frame(width: 110, alignment: .leading); Text("← “\(col)”") }.font(.system(size: 11.5)) }
                            if !p.unmatched.isEmpty { Text("Ignored columns: " + p.unmatched.prefix(12).joined(separator: ", ")).font(.system(size: 11.5)).foregroundStyle(KLook.dim) }
                            if p.shape == "messages" { Text("Direct messages show up in the Inbox. Your own messages are recognised by the account's handle or name.").font(.system(size: 11.5)).foregroundStyle(KLook.dim) }
                            if p.shape == "unknown" { Text("No post, audience, follower or message data was recognised in this file.").foregroundStyle(KLook.bad).font(.system(size: 12)) }
                            else {
                                HStack {
                                    Picker("", selection: $target) { Text("Import into account…").tag(""); ForEach(hub.store.accounts().filter { $0.linkKind != "sample" }) { Text("\($0.platform.label) · \($0.handle)").tag($0.id) } }.frame(width: 260)
                                    KButton(title: "Import", primary: true) {
                                        var applied = 0, dup = 0, notes: [String] = []
                                        for u in [p.path] + extra {
                                            do { let r = try KImport.commit(hub.store, u, accountId: target); applied += r.applied; if r.status == "duplicate" { dup += 1 } else if r.note != "All rows applied" && r.note != "All messages applied" { notes.append(r.note) } }
                                            catch { notes.append("\(u.lastPathComponent): \(error)") }
                                        }
                                        nav.say("\(applied) rows applied.\(dup > 0 ? " \(dup) file(s) were already imported." : "") \(Set(notes).joined(separator: " "))")
                                        preview = nil; extra = []; hub.changed(); reload()
                                    }.disabled(target.isEmpty)
                                }
                            }
                            Button("Cancel") { preview = nil; extra = [] }.buttonStyle(.plain).foregroundStyle(KLook.ice).font(.system(size: 12))
                        } else {
                            Text("Pick one or more files exported from any platform (message exports come as one file per conversation). Nothing is saved until you confirm the preview, and importing the same file twice does nothing.").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                            KButton(title: "Choose files…", primary: true) {
                                let pnl = NSOpenPanel(); pnl.allowsMultipleSelection = true; pnl.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .json, .javaScript, .plainText]
                                if pnl.runModal() == .OK, let first = pnl.urls.first {
                                    do { preview = try KImport.read(first); extra = Array(pnl.urls.dropFirst()) } catch { nav.say("Couldn't read \(first.lastPathComponent): \(error)") }
                                }
                            }
                        }
                    }
                    KCard(title: "Live sync") {
                        let live = hub.store.accounts().filter { $0.linkKind == "oauth" }
                        if live.isEmpty { Text("No live-sync accounts. Connect a video site, a short-video app or a photo app in Accounts.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                        ForEach(live) { a in
                            HStack { KTag(p: a.platform, handle: a.handle); Spacer()
                                KButton(title: busy ? "Syncing…" : "Sync now", small: true) { busy = true; Task { let r = await hub.engine.runNow(a.id); nav.say(r.joined(separator: " · ")); busy = false; hub.changed(); reload() } }.disabled(busy) }
                        }
                        ForEach([KPlatform.videoSite, .photoApp].filter { p in live.contains { $0.platform == p } }, id: \.self) { p in
                            if let q = KQuota(store: hub.store).status(p) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(p.label) API budget \(q.period)\(p == .videoSite ? " (Pacific)" : " (hour, UTC)"): \(q.spent) / \(q.budget)").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                                    GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Color.black.opacity(0.4)); Capsule().fill(KLook.ice).frame(width: g.size.width * min(1, Double(q.spent) / Double(q.budget))) } }.frame(height: 6)
                                }
                            }
                        }
                    }
                }
                if !lanes.isEmpty {
                    KCard(title: "Sync lanes", aside: { Text("each stream schedules itself").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                        ForEach(lanes, id: \.self.accountId.description) { _ in EmptyView() }
                        ForEach(Array(lanes.enumerated()), id: \.offset) { _, l in
                            let a = hub.store.account(l.accountId)
                            HStack {
                                if let a { KTag(p: a.platform, handle: a.handle).frame(width: 220, alignment: .leading) }
                                Text(l.stream.rawValue).frame(width: 80, alignment: .leading)
                                Text("ok " + kAgo(l.lastOkAt)).foregroundStyle(KLook.dim).frame(width: 110, alignment: .leading)
                                Text("next " + kAgo(l.nextDueAt)).foregroundStyle(KLook.dim).frame(width: 110, alignment: .leading)
                                if l.cursor != nil { KPillTag(text: "resuming") }
                                Text(l.lastError.map { "\(l.failures)× \($0)" } ?? (l.lastOkAt == nil ? "pending" : "ok")).foregroundStyle(l.lastError == nil ? KLook.dim : KLook.warm).lineLimit(1)
                                Spacer()
                            }.font(.system(size: 12))
                        }
                    }
                }
                HStack(alignment: .top, spacing: 14) {
                    KCard(title: "Recent imports") {
                        if imports.isEmpty { Text("No imports yet.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                        ForEach(imports, id: \.self.description) { i in
                            HStack { Text(i.s("file_name")).lineLimit(1); Text("\(i.s("platform")) · \(i.s("handle"))").foregroundStyle(KLook.dim); Spacer(); Text(i.s("shape")); Text("\(i.i("rows_applied"))/\(i.i("rows_total"))").monospacedDigit(); Text(kAgo(i.s("imported_at"))).foregroundStyle(KLook.dim) }.font(.system(size: 11.5))
                        }
                    }
                    KCard(title: "Sync log") {
                        if runs.isEmpty { Text("No runs yet.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                        ForEach(runs, id: \.self.description) { r in
                            HStack { Text(kAgo(r.s("started_at"))).foregroundStyle(KLook.dim).frame(width: 80, alignment: .leading); Text(r.s("handle")); Text(r.s("stream")); Text(r.os("outcome") ?? "running").foregroundStyle(r.os("outcome") == "ok" ? .white : KLook.warm); Text("\(r.i("changed"))").monospacedDigit(); Text(r.s("note")).foregroundStyle(KLook.dim).lineLimit(1); Spacer() }.font(.system(size: 11.5))
                        }
                    }
                }
            }.padding(20)
        }
        .task(id: hub.revision) { reload() }
    }

    func reload() {
        lanes = hub.store.lanes()
        runs = hub.store.db.rows("SELECT r.*, a.handle, a.platform FROM sync_run r LEFT JOIN account a ON a.id=r.account_id ORDER BY r.id DESC LIMIT 40")
        imports = hub.store.db.rows("SELECT b.*, a.handle, a.platform FROM import_batch b JOIN account a ON a.id=b.account_id ORDER BY b.id DESC LIMIT 50")
    }
}

// MARK: - Tweakaroo panel tab

struct KristalTab: View {
    @ObservedObject private var hub = KristalHub.shared
    var body: some View {
        let accounts = hub.store.accounts()
        let due = KPlan.queue(hub.store.db).filter { $0.state == "due" }.count
        Card(title: "Kristal Command") {
            Row(title: "Your social accounts in one place", detail: "Live sync for a video site, a short-video app and a photo app, imports for everything else (including DMs), traction scores and signals measured against your own history, a posting planner with reminders, and one inbox for comments and messages. Everything stays on this Mac; sign-ins are sealed in the Keychain.") {
                Pill(title: "Open Kristal Command", filled: true) { KristalWindow.shared.show() }
            }
            Row(title: "Accounts", detail: accounts.isEmpty ? "None yet. Connect one, import an export, or load the sample workspace." : accounts.map { "\($0.platform.label) \($0.handle)" }.joined(separator: " · ")) {
                Pill(title: "Manage") { KristalWindow.shared.show(.accounts) }
            }
            Row(title: "Planner", detail: due > 0 ? "\(due) post\(due == 1 ? " is" : "s are") due now." : "Nothing due right now.") {
                Pill(title: "Open planner") { KristalWindow.shared.show(.planner) }
            }
        }
    }
}
