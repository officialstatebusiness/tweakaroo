import Foundation
import AppKit
import Security

// `Tweakaroo --kristal-test` runs Kristal Command's checks against a
// throwaway folder and a fake platform, prints each result, and exits with
// the number of failures. It never touches real data or the network.
@MainActor
enum KristalTest {
    private static var failures = 0
    private static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print(ok ? "  ✓ \(name)" : "  ✗ \(name) \(detail())")
        if !ok { failures += 1 }
    }

    static func run() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kristal-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func fresh() -> KStore { try! KStore(path: dir.appendingPathComponent("\(UUID().uuidString).db").path) }
        let now = Date(timeIntervalSince1970: 1_795_262_400) // 2026-11-21 12:00 UTC

        print("Kristal Command checks")
        // Store
        do {
            let s = fresh()
            let a = s.upsertAccount(platform: .videoSite, externalId: "UC1", handle: "@me", displayName: "Me", linkKind: "oauth")
            let p = KPostDraft(externalId: "v1", kind: .video, title: "Post", caption: "", permalink: nil, thumbnailUrl: nil, publishedAt: "2026-10-30T00:00:00.000Z", durationS: 30)
            check("posts upsert idempotently", s.applyPosts(a.id, [p], source: .api, now: now).fresh == 1 && s.applyPosts(a.id, [p], source: .api, now: now).fresh == 0)
            var q = p; q.title = "Renamed"
            check("real edits are detected", s.applyPosts(a.id, [q], source: .api, now: now).changed == 1)
            let t = KT.secs("2026-10-30T06:00:00.000Z")
            s.applyMetrics(a.id, [("v1", KMetrics(views: 100, likes: 5, comments: nil, shares: nil, saves: nil, watchSeconds: nil))], source: .api, observedAt: Date(timeIntervalSince1970: t))
            s.applyMetrics(a.id, [("v1", KMetrics(views: 100, likes: 5, comments: nil, shares: nil, saves: nil, watchSeconds: nil))], source: .api, observedAt: Date(timeIntervalSince1970: t + 3600))
            s.applyMetrics(a.id, [("v1", KMetrics(views: 150, likes: nil, comments: nil, shares: nil, saves: nil, watchSeconds: nil))], source: .api, observedAt: Date(timeIntervalSince1970: t + 7200))
            let rows = s.db.rows("SELECT views, likes FROM metric_reading ORDER BY observed_at").map { "\($0.i("views"))/\($0.i("likes"))" }
            check("readings only when numbers move; nil never erases", rows == ["100/5", "150/5"], "\(rows)")
        }
        // Gain baseline rule
        do {
            let s = fresh()
            let a = s.upsertAccount(platform: .videoSite, externalId: "UC1", handle: "@me", displayName: "Me", linkKind: "oauth")
            func post(_ id: String, _ pub: String) -> KPostDraft { KPostDraft(externalId: id, kind: .video, title: id, caption: "", permalink: nil, thumbnailUrl: nil, publishedAt: pub, durationS: 30) }
            let n = Date(timeIntervalSince1970: KT.secs("2026-11-20T12:00:00.000Z"))
            s.applyPosts(a.id, [post("old", "2025-01-01T00:00:00.000Z"), post("new", "2026-11-19T00:00:00.000Z")], source: .api, now: n)
            func m(_ v: Int) -> KMetrics { KMetrics(views: v, likes: nil, comments: nil, shares: nil, saves: nil, watchSeconds: nil) }
            s.applyMetrics(a.id, [("old", m(1_000_000)), ("new", m(500))], source: .api, observedAt: n.addingTimeInterval(-36000))
            s.applyMetrics(a.id, [("old", m(1_000_200)), ("new", m(900))], source: .api, observedAt: n.addingTimeInterval(-3600))
            let o = KViews.overview(s.db, days: 7, now: n)
            check("first readings count as gain only for fresh posts", o.totals.views == 1100, "\(o.totals.views)")
            check("decaying refresh cadence", s.duePosts(a.id, now: n, limit: 50) == ["new"], "\(s.duePosts(a.id, now: n, limit: 50))")
        }
        // Vault
        do {
            let v = KVault(path: dir.appendingPathComponent("vault.json"), service: "local.tweakaroo.kristal.test")
            try? v.put("oauth:a1", ["refreshToken": "super-secret-token-value"])
            let raw = (try? String(contentsOf: dir.appendingPathComponent("vault.json"), encoding: .utf8)) ?? ""
            check("vault round-trips and keeps secrets off disk", v.get("oauth:a1", as: [String: String].self)?["refreshToken"] == "super-secret-token-value" && !raw.contains("super-secret"))
            try? v.put("b", ["x": "2"])
            var file = (try? JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("vault.json")))) as? [String: Any] ?? [:]
            var entries = file["entries"] as? [String: String] ?? [:]
            entries["b"] = entries["oauth:a1"]; file["entries"] = entries
            try? JSONSerialization.data(withJSONObject: file).write(to: dir.appendingPathComponent("vault.json"))
            let w = KVault(path: dir.appendingPathComponent("vault.json"), service: "local.tweakaroo.kristal.test")
            check("an entry moved into another slot refuses to open", w.get("b", as: [String: String].self) == nil && w.get("oauth:a1", as: [String: String].self) != nil)
        }
        // Import
        do {
            check("CSV with quotes and newlines", KTabular.csv("\u{FEFF}Title,Views\r\n\"Hello, \"\"world\"\"\nline two\",1.2K\r\nPlain,\"3,400\"\r\n").map { $0["Title"]! } == ["Hello, \"world\"\nline two", "Plain"])
            check("human counts", KTabular.count("1.2K") == 1200 && KTabular.count("3,400") == 3400 && KTabular.count("2.5M") == 2_500_000 && KTabular.count("—") == nil)
            check("US dates and epochs", KTabular.date("11/03/2026 9:05 PM") == "2026-11-03T21:05:00.000Z" && KTabular.date("1700000000") == "2023-11-14T22:13:20.000Z")
            let s = fresh()
            let a = s.upsertAccount(platform: .shortVideo, externalId: "manual:@me", handle: "@me", displayName: "@me", linkKind: "import")
            let f = dir.appendingPathComponent("clips.csv")
            try? "Video link,Post time,Video views,Likes,Comments,Shares\nhttps://www.shortvideo.test/@me/video/111,2026-11-01 10:00,12.5K,900,40,12\nhttps://www.shortvideo.test/@me/video/222,2026-11-05 18:30,3400,210,9,2\n".write(to: f, atomically: true, encoding: .utf8)
            let r1 = try? KImport.commit(s, f, accountId: a.id)
            let views = s.db.rows("SELECT p.external_id, m.views FROM post p JOIN metric_reading m ON m.post_id=p.id ORDER BY p.external_id").map { "\($0.s("external_id"))=\($0.i("views"))" }
            check("post export imports once", r1?.applied == 2 && views == ["111=12500", "222=3400"], "\(views)")
            check("same file twice is a duplicate", (try? KImport.commit(s, f, accountId: a.id))?.status == "duplicate")
            let garbled = String(decoding: Array("café 😍".utf8).map { UInt8($0) }, as: UTF8.self)
            let latin = String(String("café 😍".utf8.map { Character(Unicode.Scalar($0)) }))
            check("double-encoded text is repaired", KMessages.repair(latin) == "café 😍" && KMessages.repair(garbled) == garbled)
            let pa = Data(#"{"participants":[{"name":"alex"},{"name":"Me Myself"}],"title":"alex","thread_path":"inbox/alex","messages":[{"sender_name":"alex","timestamp_ms":1795258800000,"content":"Can we collab?"}]}"#.utf8)
            let th = KMessages.parse(pa)
            check("DM thread files and owner detection", th.first?.messages.first?.body == "Can we collab?" && KMessages.owner(th, handle: "@x", name: "Me Myself") == ["Me Myself"])
            let script = Data(("window.YTD.direct_messages.part0 = " + #"[{"dmConversation":{"conversationId":"1-2","messages":[{"messageCreate":{"senderId":"2","recipientId":"1","text":"yo","createdAt":"2026-11-01T10:00:00.000Z"}}]}}]"#).utf8)
            check("DM archive scripts", KMessages.parse(script).first?.messages.first?.body == "yo")
        }
        // Echoes
        do {
            let vs = KEcho.key("Quick pasta with roasted garlic and lemon", "Full recipe below. #cooking", 31)
            let sv = KEcho.key("", "quick pasta with roasted garlic and lemon ✨ #fyp @friend https://x.test", 30)
            check("echo matches reposts with platform captions", KEcho.affinity(vs, sv) >= 0.6)
            check("echo rejects very different lengths", KEcho.affinity(KEcho.key("Quick pasta with roasted garlic and lemon", "", 30), KEcho.key("Quick pasta with roasted garlic and lemon", "", 600)) == 0)
        }
        // Intelligence on the sample
        do {
            let s = fresh()
            KSample.load(s, now: now)
            let snap = KSnapshot(s.db, now: now)
            let kinds = Set(KAnomalies.detect(s.db, snap).map(\.kind))
            check("finds planted anomalies", kinds.isSuperset(of: ["like_spike", "follower_jump", "tone_shift"]), "\(kinds)")
            let time = KFacets.map(snap).first { $0.facet == "time" }!
            check("finds the evening advantage", time.buckets.max { $0.lift < $1.lift }?.bucket == "Evening 18–22", "\(time.buckets.map { "\($0.bucket) \($0.lift)" })")
            check("makes timing suggestions", KSuggest.make(s.db, snap).contains { $0.kind == "timing" })
            let echoes = s.db.rows("SELECT COUNT(*) n FROM post WHERE root_id IS NOT NULL").first!.i("n")
            check("links echoes across sample accounts", echoes > 20, "\(echoes)")
            let q = KAsk.parse("show clips from last 30 days with >5% engagement from 18-24", now: now)
            check("Ask parses the brief's example", q.kinds == ["clip"] && q.conditions.count == 1 && q.conditions[0].metric == "engagement" && abs(q.conditions[0].value - 0.05) < 1e-9 && q.audience.first?.bucket == "18–24" && q.leftover.isEmpty,
                  "\(q.understood) leftover \(q.leftover)")
            let res = KAsk.run(s.db, snap, q)
            check("Ask answers it on the sample", !res.ids.isEmpty && res.ids.allSatisfy { snap.signals[$0]?.kind == "clip" })
            let q2 = KAsk.parse("top 5 short-video app shorts over 10k views this month", now: now)
            check("Ask reads rankings and shorthand", q2.platforms == [.shortVideo] && q2.limit == 5 && q2.conditions.first?.value == 10_000)
            let items = KInbox.items(s.db, snap, KInboxFilter(questions: true), now: now)
            check("inbox finds questions incl. DMs", !items.isEmpty && items.contains { $0.kind == "dm" } && items.allSatisfy(\.question))
            let pa = s.accounts().first { $0.platform == .photoApp }!
            let sug = KPlan.suggestTime(s.db, snap, account: pa.id, now: now)
            check("suggests a future posting slot", sug.0.map { $0 > now } ?? false, sug.1)
            let tr = KViews.trend(s.db, account: s.accounts().first { $0.platform == .shortVideo }!.id)
            check("audience trend history", tr.dims.first { $0.dimension == "age" }?.windows.count == 6 && tr.followers.count > 30)
            check("caption check flags problems", KCaption.check("\(String(repeating: "a", count: 290)) teh the the #a #a", .microblog, nil).filter { $0.level == "fix" }.count >= 4)
            check("tone scoring", KTone.score("This is amazing, thank you!") > 0.4 && KTone.score("total clickbait, waste of time") < -0.4 && KTone.score("not good") < 0)
        }
        // Planner
        do {
            let s = fresh()
            let a = s.upsertAccount(platform: .shortVideo, externalId: "me", handle: "@me", displayName: "me", linkKind: "import")
            let d = KPlan.create(s.db, title: "Strawberries", now: now)
            KPlan.update(s.db, d, caption: "Window box strawberries grown in seven days on a tiny balcony", hashtags: "garden")
            let v = KPlan.setVariant(s.db, draft: d, platform: .shortVideo, KPlan.Patch(accountId: .some(a.id), scheduledAt: .some(KT.iso(now.addingTimeInterval(-300)))))
            check("reminds exactly once", KPlan.takeDue(s.db, now: now).map(\.id) == [v] && KPlan.takeDue(s.db, now: now).isEmpty)
            s.applyPosts(a.id, [KPostDraft(externalId: "1", kind: .short, title: "", caption: "window box strawberries grown in seven days on a tiny balcony ✨ #fyp", permalink: nil, thumbnailUrl: nil, publishedAt: KT.iso(now.addingTimeInterval(3600)), durationS: 30)], source: .import, now: now)
            check("matches the real post and marks it posted", KPlan.linkPosted(s.db) == 1 && KPlan.drafts(s.db).first?.variants.first?.state == "posted")
            check("caption assembly", KPlan.finalCaption(base: "Base", baseTags: "a, #b b", caption: nil, hashtags: nil) == "Base\n\n#a #b")
        }
        // Connectors against a fake platform
        do {
            let s = fresh()
            let v = KVault(path: dir.appendingPathComponent("v2.json"), service: "local.tweakaroo.kristal.test")
            let a = s.upsertAccount(platform: .videoSite, externalId: "UCme", handle: "@me", displayName: "Me", linkKind: "oauth")
            try? v.put(KVideoSite.clientEntry, KVideoSiteClient(clientId: "x.apps.googleusercontent.com", clientSecret: "s", testingMode: false))
            try? v.put("oauth:\(a.id)", KVideoSiteTokens(accessToken: "tok", refreshToken: "r", expiresAt: Date().timeIntervalSince1970 + 3600, scope: KVideoSite.scopes.joined(separator: " "), grantedAt: Date().timeIntervalSince1970))
            let vids = (0..<120).map { String(format: "vid%03d", $0) }
            var calls: [String] = [], failPage2 = true
            let saved = KHTTP.transport
            KHTTP.transport = { req in
                let u = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)!
                let q = Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
                calls.append(String(u.path.split(separator: "/").last ?? ""))
                func ok(_ o: Any) -> (Data, URLResponse) { (try! JSONSerialization.data(withJSONObject: o), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!) }
                if u.path.hasSuffix("/channels") { return ok(["items": [["id": "UCme", "snippet": ["title": "Me", "customUrl": "@me"], "statistics": ["subscriberCount": "1000"], "contentDetails": ["relatedPlaylists": ["uploads": "UUme"]]]]]) }
                if u.path.hasSuffix("/playlistItems") {
                    let page = Int(q["pageToken"] ?? "0")!
                    if page == 2 && failPage2 { failPage2 = false; throw URLError(.notConnectedToInternet) }
                    var o: [String: Any] = ["items": vids[(page * 50)..<min(120, page * 50 + 50)].map { ["contentDetails": ["videoId": $0]] }]
                    if page < 2 { o["nextPageToken"] = String(page + 1) }
                    return ok(o)
                }
                if u.path.hasSuffix("/videos") {
                    return ok(["items": (q["id"] ?? "").split(separator: ",").enumerated().map { i, id in ["id": String(id), "snippet": ["title": "Video \(id)", "publishedAt": KT.iso(1_790_000_000 + Double(i) * 3600)], "contentDetails": ["duration": "PT3M"], "statistics": ["viewCount": "100", "likeCount": "7"]] }])
                }
                if u.path.hasSuffix("/comments") { return ok(["id": "reply1", "snippet": ["publishedAt": "2026-11-21T12:00:00Z", "authorDisplayName": "Me"]]) }
                return (Data(), HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            }
            let vs = KVideoSite(vault: v, quota: KQuota(store: s))
            let engine = KSyncEngine(store: s, connectors: [vs])
            let first = await engine.runNow(a.id, stream: .posts)
            check("interrupted backfill is offline, keeps its cursor", first.first?.hasPrefix("offline") == true && s.lane(a.id, .posts)?.cursor == "2", "\(first)")
            _ = await engine.runNow(a.id, stream: .posts)
            check("resumes and finishes the backfill", (s.db.one("SELECT COUNT(*) n FROM post")?.i("n") ?? 0) == 120 && s.lane(a.id, .posts)?.cursor == nil)
            calls = []
            _ = await engine.runNow(a.id, stream: .posts)
            check("routine run stops after one call", calls == ["playlistItems"], "\(calls)")
            let r = try? await vs.reply(s.account(a.id)!, parent: "p1", text: "Thanks!")
            check("Video site reply posts and charges 50 units", r?.id == "reply1" && (KQuota(store: s).status(.videoSite)?.spent ?? 0) >= 50)
            KHTTP.transport = saved
        }
        try? FileManager.default.removeItem(at: dir)
        // Leave no test key behind in the login Keychain.
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.tweakaroo.kristal.test"] as CFDictionary)
        print(failures == 0 ? "All Kristal checks passed" : "\(failures) Kristal check(s) failed")
        exit(Int32(failures))
    }
}
