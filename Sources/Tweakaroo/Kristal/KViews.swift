import Foundation

// Read models behind the dashboard.
//
// "Gain" is growth between readings, not a lifetime total. A post's first
// reading only counts as gain when taken within two days of publishing;
// otherwise it is a baseline, so connecting an old channel doesn't paint its
// whole history onto today. Downward revisions stay negative, so totals stay honest.

struct KTotals { var views = 0, interactions = 0, posts = 0, comments = 0; var followerDelta: Int?; var ratio: Double? { views > 0 ? Double(interactions) / Double(views) : nil } }
struct KPulseDay: Identifiable { var day: String; var byPlatform: [KPlatform: Int]; var interactions: Int; var id: String { day } }
struct KMover: Identifiable { var id: String; var title: String; var platform: KPlatform; var handle: String; var kind: String; var gained: Int; var views: Int?; var publishedAt: String }
struct KFresh: Identifiable { var id: String; var platform: KPlatform; var handle: String; var linkKind: String; var health: String; var note: String?; var lastData: String?; var sources: [String] }
struct KOverview { var totals: KTotals; var previous: KTotals; var pulse: [KPulseDay]; var movers: [KMover]; var fresh: [KFresh] }

struct KPostRow: Identifiable, Hashable {
    var id: String, accountId: String, platform: KPlatform, handle: String, kind: String, title: String, caption: String
    var permalink: String?, thumbnail: String?, publishedAt: String, durationS: Double?
    var views: Int?, likes: Int?, comments: Int?, shares: Int?, saves: Int?, gain48: Int?
    var rootId: String?, echoCount: Int, source: String, checkedAt: String?
    var ratio: Double? { guard let v = views, v > 0 else { return nil }; return Double((likes ?? 0) + (comments ?? 0) + (shares ?? 0) + (saves ?? 0)) / Double(v) }
}

struct KReading: Identifiable { var at: Date; var views: Int?; var interactions: Int; var id: Date { at } }
struct KAudienceBlock: Identifiable { var accountId: String, platform: KPlatform, handle: String, dimension: String, windowStart: String, windowEnd: String, observedAt: String, source: String, slices: [(String, Double)]; var id: String { accountId + dimension } }
struct KTrend { var followers: [(Date, Int, String)]; var dims: [(dimension: String, windows: [String], series: [(bucket: String, shares: [Double?])])] }

enum KViews {
    private struct Step { let post: String; let at: Double; let views: Int; let inter: Int }

    private static func steps(_ db: KDB) -> ([Step], [String: KRow]) {
        var meta: [String: KRow] = [:]
        for m in db.rows("SELECT p.id, p.account_id, a.platform, a.handle, p.title, p.caption, p.kind, p.published_at FROM post p JOIN account a ON a.id=p.account_id") { meta[m.s("id")] = m }
        var out: [Step] = []
        var prev: KRow?
        func inter(_ r: KRow) -> Int { r.i("likes") + r.i("comments") + r.i("shares") + r.i("saves") }
        for r in db.rows("SELECT post_id, observed_at, views, likes, comments, shares, saves FROM metric_reading ORDER BY post_id, observed_at") {
            guard let m = meta[r.s("post_id")] else { continue }
            let at = KT.secs(r.s("observed_at"))
            if prev == nil || prev!.s("post_id") != r.s("post_id") {
                let pub = KT.secs(m.s("published_at"))
                if at - pub <= 2 * KT.day { out.append(Step(post: r.s("post_id"), at: pub, views: r.i("views"), inter: inter(r))) }
            } else {
                out.append(Step(post: r.s("post_id"), at: at, views: (r.oi("views") ?? prev!.i("views")) - prev!.i("views"), inter: inter(r) - inter(prev!)))
            }
            prev = r
        }
        return (out, meta)
    }

    private static func totals(_ db: KDB, _ steps: [Step], _ meta: [String: KRow], _ from: Double, _ to: Double) -> KTotals {
        var t = KTotals()
        for s in steps where s.at >= from && s.at < to { t.views += s.views; t.interactions += s.inter }
        t.posts = meta.values.filter { let p = KT.secs($0.s("published_at")); return p >= from && p < to }.count
        for a in Set(meta.values.map { $0.s("account_id") }) {
            let start = db.one("SELECT followers FROM profile_reading WHERE account_id=? AND observed_at <= ? AND followers IS NOT NULL ORDER BY observed_at DESC LIMIT 1", a, KT.iso(from))
                ?? db.one("SELECT followers FROM profile_reading WHERE account_id=? AND observed_at >= ? AND followers IS NOT NULL ORDER BY observed_at ASC LIMIT 1", a, KT.iso(from))
            let end = db.one("SELECT followers FROM profile_reading WHERE account_id=? AND observed_at <= ? AND followers IS NOT NULL ORDER BY observed_at DESC LIMIT 1", a, KT.iso(to))
            if let start, let end { t.followerDelta = (t.followerDelta ?? 0) + end.i("followers") - start.i("followers") }
        }
        t.comments = db.one("SELECT COUNT(*) n FROM engagement_event WHERE kind IN ('comment','reply') AND occurred_at >= ? AND occurred_at < ?", KT.iso(from), KT.iso(to))?.i("n") ?? 0
        return t
    }

    static func overview(_ db: KDB, days: Int, now: Date = Date()) -> KOverview {
        let (st, meta) = steps(db)
        let to = now.timeIntervalSince1970, from = to - Double(days) * KT.day
        var pulse: [String: KPulseDay] = [:]
        var t = from
        while t <= to { let k = String(KT.iso(t).prefix(10)); pulse[k] = KPulseDay(day: k, byPlatform: [:], interactions: 0); t += KT.day }
        for s in st where s.at >= from && s.at < to {
            let k = String(KT.iso(s.at).prefix(10))
            guard var d = pulse[k], let m = meta[s.post], let p = KPlatform(rawValue: m.s("platform")) else { continue }
            d.byPlatform[p, default: 0] += s.views; d.interactions += s.inter; pulse[k] = d
        }
        var gained: [String: Int] = [:]
        for s in st where s.at >= to - 2 * KT.day && s.at < to { gained[s.post, default: 0] += s.views }
        let movers = gained.filter { $0.value > 0 }.sorted { $0.value > $1.value }.prefix(8).compactMap { id, g -> KMover? in
            guard let m = meta[id] else { return nil }
            let title = m.s("title").isEmpty ? String(m.s("caption").split(separator: "\n").first?.prefix(120) ?? "(untitled)") : m.s("title")
            return KMover(id: id, title: title, platform: KPlatform(rawValue: m.s("platform")) ?? .other, handle: m.s("handle"), kind: m.s("kind"), gained: g,
                          views: db.one("SELECT views FROM metric_reading WHERE post_id=? ORDER BY observed_at DESC LIMIT 1", id)?.oi("views"), publishedAt: m.s("published_at"))
        }
        return KOverview(totals: totals(db, st, meta, from, to), previous: totals(db, st, meta, from - Double(days) * KT.day, from),
                         pulse: pulse.values.sorted { $0.day < $1.day }, movers: Array(movers), fresh: freshness(db))
    }

    static func freshness(_ db: KDB) -> [KFresh] {
        db.rows("SELECT * FROM account ORDER BY platform, handle").map { a in
            let id = a.s("id")
            let last = db.one("""
                SELECT MAX(t) t FROM (SELECT MAX(m.observed_at) t FROM metric_reading m JOIN post p ON p.id=m.post_id WHERE p.account_id=?1
                UNION ALL SELECT MAX(observed_at) FROM profile_reading WHERE account_id=?1 UNION ALL SELECT MAX(metrics_checked_at) FROM post WHERE account_id=?1)
                """, id)?.os("t")
            return KFresh(id: id, platform: KPlatform(rawValue: a.s("platform")) ?? .other, handle: a.s("handle"), linkKind: a.s("link_kind"), health: a.s("health"),
                          note: a.os("health_note"), lastData: last, sources: db.rows("SELECT DISTINCT source FROM post WHERE account_id=?", id).map { $0.s("source") })
        }
    }

    static let postSelect = """
        SELECT p.id, p.account_id, a.platform, a.handle, p.kind, p.title, p.caption, p.permalink, p.thumbnail_url, p.published_at, p.duration_s, p.root_id,
          p.source, p.metrics_checked_at, m.views, m.likes, m.comments, m.shares, m.saves,
          (SELECT COUNT(*) FROM post e WHERE e.root_id = p.root_id AND e.id <> p.id) AS echo_count,
          (SELECT o.views FROM metric_reading o WHERE o.post_id = p.id AND o.observed_at <= ?1 ORDER BY o.observed_at DESC LIMIT 1) AS views48
        FROM post p JOIN account a ON a.id = p.account_id
        LEFT JOIN metric_reading m ON m.post_id = p.id AND m.observed_at = (SELECT MAX(observed_at) FROM metric_reading x WHERE x.post_id = p.id)
        """

    static func toRow(_ r: KRow, now: Double) -> KPostRow {
        var gain: Int?
        if let v = r.oi("views") {
            if let v48 = r.oi("views48") { gain = v - v48 } else if now - KT.secs(r.s("published_at")) <= 2 * KT.day { gain = v }
        }
        let title = r.s("title").isEmpty ? (r.s("caption").split(separator: "\n").first.map { String($0.prefix(120)) } ?? "(untitled)") : r.s("title")
        return KPostRow(id: r.s("id"), accountId: r.s("account_id"), platform: KPlatform(rawValue: r.s("platform")) ?? .other, handle: r.s("handle"), kind: r.s("kind"),
                        title: title, caption: r.s("caption"), permalink: r.os("permalink"), thumbnail: r.os("thumbnail_url"), publishedAt: r.s("published_at"),
                        durationS: r.od("duration_s"), views: r.oi("views"), likes: r.oi("likes"), comments: r.oi("comments"), shares: r.oi("shares"), saves: r.oi("saves"),
                        gain48: gain, rootId: r.os("root_id"), echoCount: r.os("root_id") == nil ? 0 : r.i("echo_count"), source: r.s("source"), checkedAt: r.os("metrics_checked_at"))
    }

    static func posts(_ db: KDB, platform: KPlatform? = nil, kind: String? = nil, text: String = "", days: Int? = nil, now: Date = Date()) -> [KPostRow] {
        var wh: [String] = [], args: [Any?] = [KT.iso(now.timeIntervalSince1970 - 2 * KT.day)]
        if let platform { wh.append("a.platform = ?\(args.count + 1)"); args.append(platform.rawValue) }
        if let kind, !kind.isEmpty { wh.append("p.kind = ?\(args.count + 1)"); args.append(kind) }
        let q = text.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { wh.append("(p.title LIKE ?\(args.count + 1) OR p.caption LIKE ?\(args.count + 1))"); args.append("%\(q)%") }
        if let days { wh.append("p.published_at >= ?\(args.count + 1)"); args.append(KT.iso(now.timeIntervalSince1970 - Double(days) * KT.day)) }
        let sql = postSelect + (wh.isEmpty ? "" : " WHERE " + wh.joined(separator: " AND ")) + " ORDER BY p.published_at DESC LIMIT 2000"
        return db.rowsA(sql, args).map { toRow($0, now: now.timeIntervalSince1970) }
    }

    static func post(_ db: KDB, _ id: String, now: Date = Date()) -> KPostRow? {
        db.rowsA(postSelect + " WHERE p.id = ?2", [KT.iso(now.timeIntervalSince1970 - 2 * KT.day), id]).first.map { toRow($0, now: now.timeIntervalSince1970) }
    }

    static func readings(_ db: KDB, _ id: String) -> [KReading] {
        db.rows("SELECT observed_at, views, likes, comments, shares, saves FROM metric_reading WHERE post_id=? ORDER BY observed_at", id).map {
            KReading(at: KT.parse($0.s("observed_at")) ?? Date(), views: $0.oi("views"), interactions: $0.i("likes") + $0.i("comments") + $0.i("shares") + $0.i("saves"))
        }
    }

    static func echoes(_ db: KDB, _ row: KPostRow, now: Date = Date()) -> [KPostRow] {
        guard let root = row.rootId else { return [] }
        return db.rowsA(postSelect + " WHERE p.root_id = ?2 AND p.id <> ?3", [KT.iso(now.timeIntervalSince1970 - 2 * KT.day), root, row.id]).map { toRow($0, now: now.timeIntervalSince1970) }
    }

    static func comments(_ db: KDB, post: String) -> [KRow] {
        db.rows("SELECT id, author_name, body, published_at, like_count, by_owner FROM comment WHERE post_id=? ORDER BY published_at DESC LIMIT 30", post)
    }

    static func audience(_ db: KDB) -> [KAudienceBlock] {
        db.rows("""
            SELECT s.account_id, a.platform, a.handle, s.dimension, s.window_start, s.window_end, MAX(s.observed_at) observed_at, s.source
            FROM audience_slice s JOIN account a ON a.id = s.account_id
            WHERE s.window_end = (SELECT MAX(window_end) FROM audience_slice z WHERE z.account_id = s.account_id AND z.dimension = s.dimension)
            GROUP BY s.account_id, s.dimension, s.window_start, s.window_end ORDER BY a.platform, a.handle, s.dimension
            """).map { h in
            KAudienceBlock(accountId: h.s("account_id"), platform: KPlatform(rawValue: h.s("platform")) ?? .other, handle: h.s("handle"), dimension: h.s("dimension"),
                           windowStart: h.s("window_start"), windowEnd: h.s("window_end"), observedAt: h.s("observed_at"), source: h.s("source"),
                           slices: db.rows("SELECT bucket, share FROM audience_slice WHERE account_id=? AND dimension=? AND window_start=? AND window_end=? ORDER BY share DESC",
                                           h.s("account_id"), h.s("dimension"), h.s("window_start"), h.s("window_end")).map { ($0.s("bucket"), $0.d("share")) })
        }
    }

    // Each audience fetch or import is a dated window, so history builds on
    // its own. A trend is one group's share across windows, thinned to 12.
    static func trend(_ db: KDB, account: String) -> KTrend {
        func thin<T>(_ xs: [T], _ max: Int) -> [T] {
            guard xs.count > max else { return xs }
            return (0..<max).map { xs[Int((Double($0) * Double(xs.count - 1) / Double(max - 1)).rounded())] }
        }
        let fol = db.rows("SELECT substr(observed_at,1,10) d, MAX(observed_at) at, followers, source FROM profile_reading WHERE account_id=? AND followers IS NOT NULL GROUP BY d ORDER BY d", account)
            .map { (KT.parse($0.s("at")) ?? Date(), $0.i("followers"), $0.s("source")) }
        let dims = db.rows("SELECT DISTINCT dimension FROM audience_slice WHERE account_id=? AND dimension NOT IN ('age_gender','hour','city')", account).map { $0.s("dimension") }
        return KTrend(followers: thin(fol, 180), dims: dims.map { dim in
            let wins = thin(db.rows("SELECT window_start, window_end FROM audience_slice WHERE account_id=? AND dimension=? GROUP BY window_start, window_end ORDER BY window_end", account, dim), 12)
            let maps = wins.map { w in Dictionary(db.rows("SELECT bucket, share FROM audience_slice WHERE account_id=? AND dimension=? AND window_start=? AND window_end=?",
                                                          account, dim, w.s("window_start"), w.s("window_end")).map { ($0.s("bucket"), $0.d("share")) }, uniquingKeysWith: { a, _ in a }) }
            let latest = maps.last ?? [:]
            let buckets = latest.sorted { $0.value > $1.value }.prefix(6).map(\.key)
            return (dim, wins.map { $0.s("window_end") }, buckets.map { b in (b, maps.map { $0[b] }) })
        })
    }

    // Full export: every table as JSON Lines plus a flat posts CSV.
    // Credentials never leave the vault.
    static func export(_ db: KDB, to dir: URL, now: Date = Date()) throws -> URL {
        let folder = dir.appendingPathComponent("kristal-export-\(KT.iso(now).prefix(19).replacingOccurrences(of: ":", with: "-"))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tables = ["account", "content_root", "post", "metric_reading", "profile_reading", "comment", "follower", "audience_slice", "engagement_event",
                      "sync_run", "import_batch", "draft", "draft_media", "draft_variant", "saved_filter", "message"]
        var counts: [String: Int] = [:]
        for t in tables {
            let rows = db.rows("SELECT * FROM \(t)").map { r -> KRow in var x = r; x["vault_ref"] = nil; return x }
            let lines = rows.compactMap { (try? JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } }
            try lines.joined(separator: "\n").write(to: folder.appendingPathComponent("\(t).jsonl"), atomically: true, encoding: .utf8)
            counts[t] = rows.count
        }
        func cell(_ v: Any?) -> String {
            let s = v.map { "\($0)" } ?? ""
            return s.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        var csv = ["platform,handle,kind,title,published_at,permalink,views,likes,comments,shares,saves,interaction_ratio,echo_group,source"]
        for p in posts(db, now: now) {
            csv.append([p.platform.rawValue, p.handle, p.kind, p.title, p.publishedAt, p.permalink, p.views, p.likes, p.comments, p.shares, p.saves,
                        p.ratio.map { String(format: "%.4f", $0) }, p.rootId, p.source].map(cell).joined(separator: ","))
        }
        try csv.joined(separator: "\r\n").write(to: folder.appendingPathComponent("posts_flat.csv"), atomically: true, encoding: .utf8)
        let manifest: [String: Any] = ["app": "Tweakaroo · Kristal Command", "exportedAt": KT.iso(now), "counts": counts]
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]).write(to: folder.appendingPathComponent("manifest.json"))
        return folder
    }
}
