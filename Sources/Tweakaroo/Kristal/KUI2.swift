import AppKit
import SwiftUI
import QuickLookThumbnailing

// MARK: - Insights

struct KInsightsView: View {
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var alerts: [KAlert] = []
    @State private var tips: [KSuggestion] = []
    @State private var replies: [KInboxItem] = []
    @State private var map: [KFacet] = []
    @State private var scope = ""
    @State private var caption = ""
    @State private var capPlatform = KPlatform.photoApp
    @State private var notes: [KNote] = []

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    KCard(title: "Signals", aside: { Text("last 14 days, against each post's own history").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                        if alerts.isEmpty { Text("Nothing unusual.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                        ForEach(alerts) { a in
                            Button { if let p = a.postId { nav.post(p) } } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        KPillTag(text: ["", "NOTE", "WATCH", "ACT"][a.severity], tint: a.severity == 3 ? KLook.bad : a.severity == 2 ? KLook.warm : KLook.dim,
                                                 fill: (a.severity == 3 ? KLook.bad : a.severity == 2 ? KLook.warm : Color.white).opacity(0.14))
                                        Text(a.title).fontWeight(.semibold).lineLimit(1); Spacer(); Text(kAgo(a.at)).font(.system(size: 11)).foregroundStyle(KLook.dim)
                                    }
                                    Text(a.detail).font(.system(size: 11.5)).foregroundStyle(KLook.dim).fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset))
                                .overlay(alignment: .leading) { Rectangle().fill(a.severity == 3 ? KLook.bad : a.severity == 2 ? KLook.warm : KLook.edge).frame(width: 3) }
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    KCard(title: "Suggested actions", aside: { Text("from your own history only").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                        if tips.isEmpty { Text("Not enough history yet. Suggestions need at least 8 scored posts per account.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                        ForEach(tips) { t in
                            Button { if let p = t.postId { nav.post(p) } } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack { KPillTag(text: t.kind); Text(t.title).fontWeight(.semibold).lineLimit(1) }
                                    Text(t.detail).font(.system(size: 11.5)).foregroundStyle(KLook.dim).fixedSize(horizontal: false, vertical: true)
                                }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset)).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
                KCard(title: "Reply queue", aside: { Text("unanswered comments, most worth answering first").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                    if replies.isEmpty { Text("No unanswered comments from the last 14 days.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                    ForEach(replies.prefix(12)) { r in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack { Text(r.author).fontWeight(.semibold); Text("on “\(r.postTitle ?? "post")” · \(kAgo(r.at))").font(.system(size: 11)).foregroundStyle(KLook.dim).lineLimit(1) }
                                Text(r.body).font(.system(size: 12.5))
                                HStack(spacing: 5) { KTag(p: r.platform, handle: r.handle); ForEach(r.reasons, id: \.self) { KPillTag(text: $0, tint: $0 == "unhappy" ? KLook.bad : KLook.dim) } }
                            }
                            Spacer()
                            KButton(title: "Answer in Inbox", small: true) { nav.section = .inbox }
                            KButton(title: "Handled", small: true) { KInbox.setTriage(hub.store.db, [r.key], "done"); hub.changed() }
                        }
                        Divider().overlay(KLook.edge)
                    }
                }
                KCard(title: "Performance map", aside: {
                    Picker("", selection: $scope) { Text("All accounts").tag(""); ForEach(hub.store.accounts()) { Text("\($0.platform.label) · \($0.handle)").tag($0.id) } }.frame(width: 240)
                }) {
                    Text("Each bar compares a group's posts with what that account usually gets at the same age (×1.00 = typical). Small groups are pulled toward ×1.00 so a lucky post or two can't dominate.")
                        .font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 12)], spacing: 12) {
                        ForEach(map) { f in KFacetCard(f: f) }
                    }
                }
                KCard(title: "Caption check", aside: { Text("checked on this Mac; nothing is sent anywhere").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Picker("", selection: $capPlatform) { ForEach([KPlatform.photoApp, .shortVideo, .videoSite, .microblog]) { Text($0.label).tag($0) } }.frame(width: 180)
                            TextEditor(text: $caption).font(.system(size: 12.5)).frame(height: 130).scrollContentBackground(.hidden).padding(6)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.35))).overlay(RoundedRectangle(cornerRadius: 7).stroke(KLook.edge))
                            Text("\(caption.count) characters · \(KFacets.tags(caption)) hashtags").font(.system(size: 11)).foregroundStyle(KLook.dim)
                        }
                        KNotes(notes: notes)
                    }
                }
            }.padding(20)
        }
        .task(id: "\(hub.revision)-\(scope)") {
            let s = hub.snapshot
            alerts = KAnomalies.detect(hub.store.db, s)
            tips = KSuggest.make(hub.store.db, s)
            replies = KInbox.items(hub.store.db, s, KInboxFilter(kinds: ["comment"], unanswered: true, days: 14))
            map = KFacets.map(s, account: scope.isEmpty ? nil : scope)
        }
        .onChange(of: caption) { _, _ in notes = KCaption.check(caption, capPlatform, hub.snapshot) }
        .onChange(of: capPlatform) { _, _ in notes = KCaption.check(caption, capPlatform, hub.snapshot) }
        .onAppear { notes = KCaption.check(caption, capPlatform, hub.snapshot) }
    }
}

struct KNotes: View {
    let notes: [KNote]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(notes) { n in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    KPillTag(text: n.level == "fix" ? "FIX" : n.level == "consider" ? "CONSIDER" : "NOTE", tint: n.level == "fix" ? KLook.bad : n.level == "consider" ? KLook.warm : KLook.dim,
                             fill: (n.level == "fix" ? KLook.bad : n.level == "consider" ? KLook.warm : Color.white).opacity(0.14))
                    Text(n.text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// Diverging bars on a log scale around ×1.00, so ×2 and ×0.5 are equally long.
struct KFacetCard: View {
    let f: KFacet
    var body: some View {
        let span = max(1, f.buckets.map { abs(log2($0.lift)) }.max() ?? 1)
        VStack(alignment: .leading, spacing: 5) {
            Text(f.label).font(.system(size: 12.5, weight: .semibold)).padding(.bottom, 2)
            ForEach(f.buckets) { b in
                let l = log2(b.lift)
                HStack(spacing: 8) {
                    Text(b.bucket).font(.system(size: 11.5)).foregroundStyle(KLook.dim).lineLimit(1).frame(width: 112, alignment: .leading)
                    GeometryReader { g in
                        let half = g.size.width / 2, w = half * abs(l) / span
                        ZStack(alignment: .leading) {
                            Rectangle().fill(KLook.edge).frame(width: 1).offset(x: half)
                            RoundedRectangle(cornerRadius: 2).fill(l >= 0 ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.18, green: 0.56, blue: 0.69), KLook.ice], startPoint: .leading, endPoint: .trailing))
                                                                     : AnyShapeStyle(LinearGradient(colors: [Color(red: 0.69, green: 0.42, blue: 0.48), Color(red: 0.42, green: 0.29, blue: 0.35)], startPoint: .leading, endPoint: .trailing)))
                                .frame(width: max(1, w), height: 8).offset(x: l >= 0 ? half : half - w)
                        }
                    }.frame(height: 10)
                    Text(String(format: "×%.2f", b.lift)).font(.system(size: 11.5).monospacedDigit()).frame(width: 48, alignment: .trailing)
                    Text("\(b.n)").font(.system(size: 10.5)).foregroundStyle(KLook.faint).frame(width: 24, alignment: .trailing)
                }.help(b.examples.isEmpty ? "" : "e.g. " + b.examples.joined(separator: " · "))
            }
        }.padding(10).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset)).overlay(RoundedRectangle(cornerRadius: 8).stroke(KLook.edge))
    }
}

// MARK: - Planner

struct KPlannerView: View {
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var week = Calendar.current.dateInterval(of: .weekOfYear, for: Date())!.start
    @State private var items: [KVariant] = []
    @State private var queue: [KVariant] = []
    @State private var drafts: [KDraft] = []

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ScrollView {
                VStack(spacing: 14) {
                    KCard(title: "Week", aside: {
                        HStack {
                            KButton(title: "‹", small: true) { week = week.addingTimeInterval(-7 * KT.day) }
                            KButton(title: "This week", small: true) { week = Calendar.current.dateInterval(of: .weekOfYear, for: Date())!.start }
                            KButton(title: "›", small: true) { week = week.addingTimeInterval(7 * KT.day) }
                        }
                    }) {
                        HStack(alignment: .top, spacing: 6) {
                            ForEach(0..<7, id: \.self) { i in
                                let day = Calendar.current.date(byAdding: .day, value: i, to: week)!
                                let mine = items.filter { Calendar.current.isDate(KT.parse($0.scheduledAt) ?? .distantPast, inSameDayAs: day) }
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 4) { Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased()).foregroundStyle(KLook.dim); Text(day.formatted(.dateTime.day())).fontWeight(.bold) }.font(.system(size: 11))
                                    ForEach(mine) { v in
                                        Button { nav.openDraft = v.draftId } label: {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(KT.parse(v.scheduledAt)?.formatted(date: .omitted, time: .shortened) ?? "").font(.system(size: 10.5)).foregroundStyle(KLook.dim)
                                                Text(v.draftTitle).font(.system(size: 11.5)).lineLimit(1)
                                                Text(v.platform.label + (v.state != "scheduled" ? " · \(v.state == "due" ? "due now" : v.state)" : "")).font(.system(size: 10)).foregroundStyle(KLook.faint)
                                            }
                                            .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(v.state == "due" ? KLook.warm.opacity(0.16) : Color(red: 0.12, green: 0.16, blue: 0.24).opacity(0.7)))
                                            .overlay(alignment: .leading) { Rectangle().fill(KLook.hue(v.platform)).frame(width: 3) }
                                            .opacity(v.state == "posted" ? 0.6 : v.state == "skipped" ? 0.4 : 1)
                                        }.buttonStyle(.plain)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(6).frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Calendar.current.isDateInToday(day) ? KLook.ice.opacity(0.5) : KLook.edge))
                            }
                        }
                    }
                    HStack(alignment: .top, spacing: 14) {
                        KCard(title: "Queue", aside: { Text("due and upcoming").font(.system(size: 11)).foregroundStyle(KLook.dim) }) {
                            if queue.isEmpty { Text("Nothing scheduled. Give a draft's platform version a time and it shows up here.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                            ForEach(queue) { v in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack { Text(v.draftTitle).fontWeight(.semibold).lineLimit(1).onTapGesture { nav.openDraft = v.draftId }; Spacer()
                                        KPillTag(text: v.state == "due" ? "due now" : KT.parse(v.scheduledAt)?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()) ?? "",
                                                 tint: v.state == "due" ? KLook.warm : KLook.dim, fill: v.state == "due" ? KLook.warm.opacity(0.16) : Color.white.opacity(0.07)) }
                                    KTag(p: v.platform, handle: v.handle)
                                    if v.state == "due" { KPublishBar(v: v) }
                                }.padding(9).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset)).overlay(RoundedRectangle(cornerRadius: 8).stroke(v.state == "due" ? KLook.warm.opacity(0.5) : KLook.edge))
                            }
                        }
                        KCard(title: "Drafts", aside: { KButton(title: "New draft", primary: true, small: true) { nav.openDraft = KPlan.create(hub.store.db, title: ""); hub.changed() } }) {
                            if drafts.isEmpty { Text("No drafts yet. Start one per idea and add a version for every platform it should go to.").foregroundStyle(KLook.dim).font(.system(size: 12)) }
                            ForEach(drafts) { d in
                                Button { nav.openDraft = d.id } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(d.title.isEmpty ? "(untitled draft)" : d.title).lineLimit(1)
                                            HStack(spacing: 4) {
                                                ForEach(d.variants) { v in Rectangle().fill(KLook.hue(v.platform)).frame(width: 7, height: 7).rotationEffect(.degrees(45)).opacity(v.state == "planned" ? 0.4 : 1) }
                                                if !d.media.isEmpty { Text("· \(d.media.count) file\(d.media.count > 1 ? "s" : "")").font(.system(size: 11)).foregroundStyle(KLook.dim) }
                                            }
                                        }
                                        Spacer()
                                        KPillTag(text: d.status, tint: d.status == "ready" ? KLook.ice : KLook.dim)
                                    }.padding(.vertical, 4).contentShape(Rectangle())
                                    .background(nav.openDraft == d.id ? KLook.ice.opacity(0.08) : .clear)
                                }.buttonStyle(.plain)
                                Divider().overlay(KLook.edge)
                            }
                        }
                    }
                    Text("Kristal never posts for you. At the scheduled time it reminds you, copies the caption, shows the media file and opens the platform's upload page. Once the post appears through sync or import it's matched and marked posted automatically.")
                        .font(.system(size: 11.5)).foregroundStyle(KLook.dim).frame(maxWidth: .infinity, alignment: .leading)
                }.padding(20)
            }
            if let id = nav.openDraft, let d = drafts.first(where: { $0.id == id }) {
                KDraftEditor(d: d).id(d.id).frame(width: 470).padding(.vertical, 20).padding(.trailing, 20)
            }
        }
        .task(id: "\(hub.revision)-\(week.timeIntervalSince1970)") {
            items = KPlan.calendar(hub.store.db, from: week, to: week.addingTimeInterval(7 * KT.day))
            queue = KPlan.queue(hub.store.db)
            drafts = KPlan.drafts(hub.store.db)
        }
    }
}

struct KPublishBar: View {
    let v: KVariant
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    var body: some View {
        HStack(spacing: 6) {
            KButton(title: "Copy caption + show media", primary: true, small: true) {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(v.finalCaption, forType: .string)
                let media = KPlan.drafts(hub.store.db, archived: true).first { $0.id == v.draftId }?.media.first { !$0.missing }
                if let m = media { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: m.path)]) }
                nav.say(media != nil ? "Caption copied and media shown in Finder." : "Caption copied. No media file is attached.")
            }
            if let u = KPlan.uploadPages[v.platform].flatMap(URL.init(string:)) { KButton(title: "Open \(v.platform.label) upload", small: true) { NSWorkspace.shared.open(u) } }
            KButton(title: "Mark posted", small: true) { KPlan.setState(hub.store.db, v.id, "posted"); hub.changed() }
            KButton(title: "Skip", small: true) { KPlan.setState(hub.store.db, v.id, "skipped"); hub.changed() }
        }
    }
}

struct KThumb: View {
    let m: KMedia
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            Color.black
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { Text(m.missing ? "file moved or deleted" : m.kind).font(.system(size: 10.5)).foregroundStyle(KLook.faint) }
            if m.kind == "video" && image != nil { Image(systemName: "play.circle.fill").font(.system(size: 22)).foregroundStyle(.white.opacity(0.85)) }
        }
        .frame(height: 86).clipped()
        .task(id: m.path) {
            guard !m.missing else { return }
            let req = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: m.path), size: CGSize(width: 240, height: 172), scale: 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { image = rep.nsImage }
        }
    }
}

struct KDraftEditor: View {
    let d: KDraft
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var title = ""
    @State private var notes = ""
    @State private var caption = ""
    @State private var hashtags = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Picker("", selection: Binding(get: { d.status }, set: { KPlan.update(hub.store.db, d.id, status: $0); hub.changed() })) { ForEach(["idea", "draft", "ready", "archived"], id: \.self) { Text($0).tag($0) } }.frame(width: 120)
                    Spacer()
                    KButton(title: "Delete", danger: true, small: true) {
                        let a = NSAlert(); a.messageText = "Delete this draft and its schedule?"; a.informativeText = "Attached files are not touched."; a.addButton(withTitle: "Delete"); a.addButton(withTitle: "Cancel")
                        if a.runModal() == .alertFirstButtonReturn { KPlan.delete(hub.store.db, d.id); nav.openDraft = nil; hub.changed() }
                    }
                    Button { nav.openDraft = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(KLook.dim)
                }
                TextField("Working title", text: $title, onCommit: save).textFieldStyle(.plain).font(.system(size: 16, weight: .semibold)).padding(8)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.35)))
                box($notes, "Notes: hook, shot list, references…", 44)
                Text("MEDIA").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(KLook.dim)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 6)], spacing: 6) {
                    ForEach(d.media) { m in
                        VStack(spacing: 0) {
                            KThumb(m: m)
                            HStack { Text(m.name).lineLimit(1).font(.system(size: 10.5)).foregroundStyle(KLook.dim); Spacer()
                                Button { KPlan.removeMedia(hub.store.db, m.id); hub.changed() } label: { Image(systemName: "xmark").font(.system(size: 9)) }.buttonStyle(.plain).foregroundStyle(KLook.dim) }.padding(5)
                        }.background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset)).clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(m.missing ? KLook.bad.opacity(0.5) : KLook.edge))
                    }
                    Button {
                        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.allowedContentTypes = [.movie, .image, .audio]
                        if p.runModal() == .OK { KPlan.addMedia(hub.store.db, d.id, p.urls); hub.changed() }
                    } label: { Text("+ Attach files").foregroundStyle(KLook.dim).frame(maxWidth: .infinity, minHeight: 110)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(KLook.edge, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
                Text("CAPTION — shared by every platform unless a version overrides it").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(KLook.dim)
                box($caption, "Caption", 96)
                TextField("Hashtags, e.g. garden diy balcony", text: $hashtags, onCommit: save).textFieldStyle(.roundedBorder)
                Text("PLATFORMS").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(KLook.dim)
                HStack {
                    ForEach([KPlatform.videoSite, .shortVideo, .photoApp, .microblog]) { p in
                        let v = d.variants.first { $0.platform == p }
                        Button {
                            if let v {
                                if v.state != "planned" {
                                    let a = NSAlert(); a.messageText = "Remove the \(p.label) version and its schedule?"; a.addButton(withTitle: "Remove"); a.addButton(withTitle: "Cancel")
                                    guard a.runModal() == .alertFirstButtonReturn else { return }
                                }
                                KPlan.removeVariant(hub.store.db, v.id)
                            } else {
                                KPlan.setVariant(hub.store.db, draft: d.id, platform: p, KPlan.Patch(accountId: .some(hub.store.accounts().first { $0.platform == p }?.id)))
                            }
                            hub.changed()
                        } label: {
                            Text((v != nil ? "✓ " : "+ ") + p.label).font(.system(size: 12)).padding(.horizontal, 11).padding(.vertical, 4)
                                .background(Capsule().fill(v != nil ? KLook.ice.opacity(0.14) : Color.white.opacity(0.06))).overlay(Capsule().stroke(v != nil ? KLook.hue(p) : KLook.edge))
                        }.buttonStyle(.plain)
                    }
                }
                ForEach(d.variants) { v in KVariantCard(d: d, v: v).id(v.id) }
            }.padding(14)
        }
        .background(RoundedRectangle(cornerRadius: 11).fill(KLook.panel)).overlay(RoundedRectangle(cornerRadius: 11).stroke(KLook.edge))
        .onAppear { title = d.title; notes = d.notes; caption = d.caption; hashtags = d.hashtags }
        .onDisappear(perform: save)
        .onChange(of: caption) { _, _ in debounce() }
        .onChange(of: notes) { _, _ in debounce() }
    }

    @State private var pending: DispatchWorkItem?
    func debounce() { pending?.cancel(); let w = DispatchWorkItem { save() }; pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w) }
    func save() {
        guard title != d.title || notes != d.notes || caption != d.caption || hashtags != d.hashtags else { return }
        KPlan.update(hub.store.db, d.id, title: title, notes: notes, caption: caption, hashtags: hashtags)
        hub.changed()
    }
    func box(_ text: Binding<String>, _ placeholder: String, _ height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if text.wrappedValue.isEmpty { Text(placeholder).foregroundStyle(KLook.faint).padding(.horizontal, 10).padding(.vertical, 8) }
            TextEditor(text: text).scrollContentBackground(.hidden).padding(4)
        }.font(.system(size: 12.5)).frame(height: height).background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.35))).overlay(RoundedRectangle(cornerRadius: 7).stroke(KLook.edge))
    }
}

struct KVariantCard: View {
    let d: KDraft
    let v: KVariant
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var title = ""
    @State private var custom = ""
    @State private var why: String?

    func set(_ p: KPlan.Patch) { KPlan.setVariant(hub.store.db, draft: d.id, platform: v.platform, p); hub.changed() }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                KTag(p: v.platform)
                Picker("", selection: Binding(get: { v.accountId ?? "" }, set: { set(KPlan.Patch(accountId: .some($0.isEmpty ? nil : $0))) })) {
                    Text("No account yet").tag("")
                    ForEach(hub.store.accounts().filter { $0.platform == v.platform }) { Text($0.handle).tag($0.id) }
                }.frame(width: 180)
                Spacer()
                KPillTag(text: ["planned": "not scheduled", "due": "due now"][v.state] ?? v.state, tint: v.state == "due" ? KLook.warm : v.state == "posted" ? KLook.good : v.state == "scheduled" ? KLook.ice : KLook.dim)
            }
            if v.platform == .videoSite { TextField("Video title (max 100)", text: $title, onCommit: { set(KPlan.Patch(title: .some(title.isEmpty ? nil : title))) }).textFieldStyle(.roundedBorder) }
            Toggle("Custom caption for \(v.platform.label)", isOn: Binding(get: { v.caption != nil }, set: { set(KPlan.Patch(caption: .some($0 ? d.caption : nil))) })).toggleStyle(.checkbox).font(.system(size: 12))
            if v.caption != nil {
                TextEditor(text: $custom).font(.system(size: 12.5)).frame(height: 64).scrollContentBackground(.hidden).padding(4)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.35))).onChange(of: custom) { _, n in if n != v.caption { set(KPlan.Patch(caption: .some(n))) } }
            }
            HStack {
                if v.state != "posted" {
                    DatePicker("", selection: Binding(get: { KT.parse(v.scheduledAt) ?? Date().addingTimeInterval(KT.hour) }, set: { set(KPlan.Patch(scheduledAt: .some(KT.iso($0)))) }))
                        .labelsHidden().opacity(v.scheduledAt == nil ? 0.55 : 1)
                    KButton(title: "Suggest time", small: true) {
                        let s = KPlan.suggestTime(hub.store.db, hub.snapshot, account: v.accountId)
                        why = s.1
                        if let at = s.0 { set(KPlan.Patch(scheduledAt: .some(KT.iso(at)))) }
                    }
                    if v.scheduledAt != nil { Button("Clear") { set(KPlan.Patch(scheduledAt: .some(nil))) }.buttonStyle(.plain).foregroundStyle(KLook.ice).font(.system(size: 12)) }
                }
            }
            if let why { Text(why).font(.system(size: 11)).foregroundStyle(KLook.dim) }
            if v.state == "due" || v.state == "scheduled" { KPublishBar(v: v) }
            if v.state == "posted" {
                HStack { Text("Posted\(v.postedAt.flatMap { KT.parse($0)?.formatted(date: .abbreviated, time: .shortened) }.map { " " + $0 } ?? "").").font(.system(size: 12))
                    if let p = v.postedPostId { Button("Open post") { nav.post(p) }.buttonStyle(.plain).foregroundStyle(KLook.ice).font(.system(size: 12)) } }
            }
            let notes = KCaption.check(v.platform == .videoSite && !(v.title ?? "").isEmpty ? "\(v.title!)\n\(v.finalCaption)" : v.finalCaption, v.platform, nil).filter { $0.text != "No problems found." }
            if !notes.isEmpty { KNotes(notes: notes) }
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(KLook.inset))
        .overlay(alignment: .leading) { Rectangle().fill(KLook.hue(v.platform)).frame(width: 3) }
        .onAppear { title = v.title ?? ""; custom = v.caption ?? "" }
    }
}

// MARK: - Inbox

struct KInboxView: View {
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var f = KInboxFilter()
    @State private var items: [KInboxItem] = []
    @State private var picked = Set<String>()
    @State private var open: String?
    @State private var saved: [(id: String, name: String, spec: KInboxFilter)] = []

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Picker("", selection: Binding(get: { f.kinds.first ?? "all" }, set: { f.kinds = $0 == "all" ? [] : [$0] })) { Text("All").tag("all"); Text("Comments").tag("comment"); Text("Messages").tag("dm") }.pickerStyle(.segmented).frame(width: 240)
                    Picker("", selection: $f.triage) { Text("Open").tag("new"); Text("Handled").tag("done"); Text("Everything").tag("all") }.pickerStyle(.segmented).frame(width: 240)
                    Picker("", selection: Binding(get: { f.platforms.first ?? "" }, set: { f.platforms = $0.isEmpty ? [] : [$0] })) { Text("All platforms").tag(""); ForEach(KPlatform.allCases) { Text($0.label).tag($0.rawValue) } }.frame(width: 140)
                    Picker("", selection: $f.sort) { Text("Most worth answering").tag("priority"); Text("Newest").tag("newest"); Text("Oldest").tag("oldest"); Text("Most liked").tag("likes") }.frame(width: 190)
                    TextField("Search people and text", text: $f.text).textFieldStyle(.roundedBorder)
                }
                HStack(spacing: 8) {
                    Toggle("Unanswered", isOn: $f.unanswered).toggleStyle(.button)
                    Toggle("Questions · \(items.filter(\.question).count)", isOn: $f.questions).toggleStyle(.button)
                    Toggle("Unhappy · \(items.filter { $0.mood < -0.3 }.count)", isOn: $f.unhappy).toggleStyle(.button)
                    Divider().frame(height: 18)
                    Menu("Saved filters\(saved.isEmpty ? "" : " (\(saved.count))")") {
                        ForEach(saved, id: \.id) { s in Button(s.name) { f = s.spec } }
                        if !saved.isEmpty { Divider(); Menu("Delete") { ForEach(saved, id: \.id) { s in Button(s.name) { KInbox.deleteFilter(hub.store.db, s.id); saved = KInbox.savedFilters(hub.store.db) } } } }
                    }.frame(width: 150)
                    KButton(title: "Save filter", small: true) {
                        let a = NSAlert(); a.messageText = "Name this filter"; let t = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); a.accessoryView = t; a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel")
                        if a.runModal() == .alertFirstButtonReturn, !t.stringValue.trimmingCharacters(in: .whitespaces).isEmpty {
                            KInbox.saveFilter(hub.store.db, name: t.stringValue.trimmingCharacters(in: .whitespaces), f); saved = KInbox.savedFilters(hub.store.db); nav.say("Saved “\(t.stringValue)”")
                        }
                    }
                    Spacer()
                    Text("\(items.count) items").font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                }
                if !picked.isEmpty {
                    HStack {
                        Text("\(picked.count) selected").fontWeight(.semibold)
                        KButton(title: "Mark handled", primary: true, small: true) { let n = KInbox.setTriage(hub.store.db, Array(picked), "done"); picked = []; nav.say("\(n) marked handled"); hub.changed() }
                        KButton(title: "Mark open", small: true) { KInbox.setTriage(hub.store.db, Array(picked), "new"); picked = []; hub.changed() }
                        Button("Clear") { picked = [] }.buttonStyle(.plain).foregroundStyle(KLook.ice)
                    }.padding(8).background(RoundedRectangle(cornerRadius: 8).fill(KLook.ice.opacity(0.1))).overlay(RoundedRectangle(cornerRadius: 8).stroke(KLook.ice.opacity(0.3)))
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if items.isEmpty { KEmpty(title: "Nothing here", text: "Comments arrive with sync and imports; messages come from your platforms' data exports (Sync & import).") }
                        ForEach(items) { i in
                            HStack(alignment: .top, spacing: 10) {
                                Toggle("", isOn: Binding(get: { picked.contains(i.key) }, set: { if $0 { picked.insert(i.key) } else { picked.remove(i.key) } })).toggleStyle(.checkbox).labelsHidden()
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Image(systemName: i.kind == "dm" ? "envelope" : "quote.opening").foregroundStyle(KLook.ice).font(.system(size: 11))
                                        Text(i.author).fontWeight(.semibold)
                                        Text(i.postTitle.map { "on “\($0)”" } ?? (i.kind == "dm" ? "direct message" : "")).font(.system(size: 11)).foregroundStyle(KLook.dim).lineLimit(1)
                                    }
                                    Text(i.body).lineLimit(2).font(.system(size: 12.5))
                                    HStack(spacing: 5) { KTag(p: i.platform, handle: i.handle); ForEach(i.reasons, id: \.self) { KPillTag(text: $0, tint: $0 == "unhappy" ? KLook.bad : KLook.dim) }; if i.answered { KPillTag(text: "answered") } }
                                }
                                Spacer()
                                if let l = i.likes, l > 0 { Text(kLikes(l)).font(.system(size: 11)).foregroundStyle(KLook.dim) }
                                Text(kAgo(i.at)).font(.system(size: 11)).foregroundStyle(KLook.dim).frame(width: 70, alignment: .trailing)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8).opacity(i.triage == "done" ? 0.55 : 1)
                            .background(open == i.key ? KLook.ice.opacity(0.10) : .clear).contentShape(Rectangle()).onTapGesture { open = i.key }
                            Divider().overlay(KLook.edge)
                        }
                    }
                }.background(RoundedRectangle(cornerRadius: 10).fill(KLook.panel)).clipShape(RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(KLook.edge))
            }
            if let o = open, let i = items.first(where: { $0.key == o }) { KInboxDetail(i: i, close: { open = nil }).id(i.key).frame(width: 400) }
        }
        .padding(20)
        .task(id: "\(hub.revision)-\(String(describing: f))") { items = KInbox.items(hub.store.db, hub.snapshot, f); saved = KInbox.savedFilters(hub.store.db) }
    }
}

struct KInboxDetail: View {
    let i: KInboxItem
    let close: () -> Void
    @EnvironmentObject var hub: KristalHub
    @EnvironmentObject var nav: KNav
    @State private var text = ""
    @State private var busy = false
    @State private var err: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                HStack { KTag(p: i.platform, handle: i.handle); Spacer(); Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(KLook.dim) }
                Text(i.author).font(.system(size: 15, weight: .semibold))
                Text("\(i.kind == "dm" ? "Direct message" : "Comment") · \(KT.parse(i.at)?.formatted(date: .abbreviated, time: .shortened) ?? "")\(i.likes.map { $0 > 0 ? " · \(kLikes($0))" : "" } ?? "")").font(.system(size: 11)).foregroundStyle(KLook.dim)
                if let p = i.postId { Button("On “\(i.postTitle ?? "post")” →") { nav.post(p) }.buttonStyle(.plain).foregroundStyle(KLook.ice).font(.system(size: 12)).multilineTextAlignment(.leading) }
                if i.kind == "comment" { Text(i.body).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 10).fill(KLook.inset)).textSelection(.enabled) }
                else {
                    ForEach(Array(KInbox.thread(hub.store.db, account: i.accountId, thread: i.threadId ?? "").suffix(40).enumerated()), id: \.offset) { _, m in
                        let mine = m.i("from_owner") == 1
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.s("body")).font(.system(size: 12.5))
                            Text("\(mine ? "You" : m.s("sender")) · \(KT.parse(m.s("sent_at"))?.formatted(.dateTime.month(.abbreviated).day().hour().minute()) ?? "")").font(.system(size: 10)).foregroundStyle(KLook.faint)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10).fill(mine ? Color(red: 0.18, green: 0.56, blue: 0.69).opacity(0.35) : Color(red: 0.12, green: 0.16, blue: 0.24).opacity(0.75)))
                        .frame(maxWidth: 300, alignment: .leading).frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                    }
                }
                Text("REPLY").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(KLook.dim)
                TextEditor(text: $text).font(.system(size: 12.5)).frame(height: 84).scrollContentBackground(.hidden).padding(4)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.35))).overlay(RoundedRectangle(cornerRadius: 7).stroke(KLook.edge))
                if let err { Text(err).font(.system(size: 12)).foregroundStyle(KLook.bad) }
                HStack {
                    KButton(title: i.canReply ? (busy ? "Posting…" : "Post reply on \(i.platform.label)") : "Copy & open \(i.platform.label)", primary: true, small: true, action: send)
                        .disabled(busy || text.trimmingCharacters(in: .whitespaces).isEmpty)
                    KButton(title: i.triage == "done" ? "Reopen" : "Mark handled", small: true) { KInbox.setTriage(hub.store.db, [i.key], i.triage == "done" ? "new" : "done"); hub.changed() }
                }
                if !i.canReply {
                    Text(i.kind == "dm" ? "Messages come from data exports; no platform lets a personal tool send DMs." : "\(i.platform.label) doesn't offer personal reply access, so the reply is copied for you to paste.")
                        .font(.system(size: 11.5)).foregroundStyle(KLook.dim)
                }
            }.padding(14)
        }
        .background(RoundedRectangle(cornerRadius: 11).fill(KLook.panel)).overlay(RoundedRectangle(cornerRadius: 11).stroke(KLook.edge))
    }

    func send() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        if !i.canReply {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(body, forType: .string)
            if let u = (i.permalink ?? KPlan.uploadPages[i.platform]).flatMap(URL.init(string:)) { NSWorkspace.shared.open(u) }
            nav.say("Reply copied. \(i.platform.label) is opening so you can paste it.")
            return
        }
        // A real public reply: show exactly what will be posted first.
        let a = NSAlert(); a.messageText = "Post this reply publicly on \(i.platform.label) as \(i.handle)?"; a.informativeText = "“\(body)”"
        a.addButton(withTitle: "Post reply"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn, let account = hub.store.account(i.accountId) else { return }
        busy = true; err = nil
        Task {
            do {
                let owner = account.platform == .videoSite ? account.externalId : account.handle.replacingOccurrences(of: "@", with: "")
                let parent = hub.store.db.one("SELECT external_id, post_external_id FROM comment WHERE id=?", i.rowId)
                let sentId: String, at: String, author: String
                if account.platform == .videoSite { let r = try await hub.videoSite.reply(account, parent: i.externalId, text: body); (sentId, at, author) = (r.id, r.at, r.author) }
                else { sentId = try await hub.photoApp.reply(account, comment: i.externalId, text: body); at = KT.iso(Date()); author = owner }
                hub.store.applyComments(account.id, [KCommentDraft(externalId: sentId, postExternalId: parent?.os("post_external_id"), parentExternalId: i.externalId, authorName: author,
                                                                   authorExternalId: owner, body: body, likeCount: 0, replyCount: nil, publishedAt: at, editedAt: nil)], owner: owner, now: Date())
                KInbox.setTriage(hub.store.db, [i.key], "done")
                text = ""; nav.say("Reply posted on \(account.platform.label)"); hub.changed()
            } catch { err = String(describing: error) }
            busy = false
        }
    }
}
