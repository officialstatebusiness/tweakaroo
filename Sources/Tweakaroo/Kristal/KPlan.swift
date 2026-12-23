import Foundation

// MARK: - Planner
//
// A draft is one idea; each platform it should go to is a variant with its
// own account, caption override, video-site title and schedule. Media stay where
// they are on disk. Kristal never posts for you: personal access can't
// publish to the short-video or photo app, microblog posting is a paid tier, and the video site locks
// uploads from unaudited personal projects to private. So a schedule becomes
// a reminder that copies the caption, shows the media and opens the upload
// page; when the real post arrives through sync or import it is matched by
// its words and marked posted.

struct KMedia: Identifiable, Hashable { var id: String; var path: String; var kind: String; var bytes: Int?; var missing: Bool; var name: String { (path as NSString).lastPathComponent } }
struct KVariant: Identifiable, Hashable {
    var id: String, draftId: String, platform: KPlatform, accountId: String?, handle: String?, title: String?, caption: String?, hashtags: String?
    var scheduledAt: String?, state: String, postedPostId: String?, postedAt: String?, finalCaption: String, draftTitle: String
}
struct KDraft: Identifiable, Hashable {
    var id: String, title: String, notes: String, caption: String, hashtags: String, status: String, createdAt: String, updatedAt: String
    var media: [KMedia], variants: [KVariant]
}

enum KPlan {
    static let uploadPages: [KPlatform: String] = [.videoSite: "https://studio.youtube.com/", .shortVideo: "https://www.tiktok.com/upload",
                                                   .photoApp: "https://www.instagram.com/", .microblog: "https://x.com/compose/post"]

    // "garden, diy #home" -> "#garden #diy #home"
    static func tags(_ raw: String) -> String {
        var seen: [String] = []
        for t in raw.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" }) {
            let w = "#" + t.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            if w.count > 1 && !seen.contains(w) { seen.append(w) }
        }
        return seen.joined(separator: " ")
    }

    static func finalCaption(base: String, baseTags: String, caption: String?, hashtags: String?) -> String {
        [(caption ?? base).trimmingCharacters(in: .whitespacesAndNewlines), tags(hashtags ?? baseTags)].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    @discardableResult
    static func create(_ db: KDB, title: String, now: Date = Date(), id: String? = nil) -> String {
        let id = id ?? KID.random("d")
        db.run("INSERT INTO draft (id, title, created_at, updated_at) VALUES (?, ?, ?, ?)", id, title, KT.iso(now), KT.iso(now))
        return id
    }

    static func update(_ db: KDB, _ id: String, title: String? = nil, notes: String? = nil, caption: String? = nil, hashtags: String? = nil, status: String? = nil) {
        guard let c = db.one("SELECT * FROM draft WHERE id=?", id) else { return }
        db.run("UPDATE draft SET title=?, notes=?, caption=?, hashtags=?, status=?, updated_at=? WHERE id=?",
               title ?? c.s("title"), notes ?? c.s("notes"), caption ?? c.s("caption"), hashtags ?? c.s("hashtags"), status ?? c.s("status"), KT.iso(Date()), id)
    }

    static func delete(_ db: KDB, _ id: String) { db.run("DELETE FROM draft WHERE id=?", id) }

    static func addMedia(_ db: KDB, _ draft: String, _ urls: [URL]) {
        let pos = db.one("SELECT COALESCE(MAX(position), -1) p FROM draft_media WHERE draft_id=?", draft)?.i("p") ?? -1
        db.tx {
            for (i, u) in urls.enumerated() {
                let ext = u.pathExtension.lowercased()
                let kind = ["mp4", "mov", "m4v", "webm", "avi", "mkv"].contains(ext) ? "video" : ["jpg", "jpeg", "png", "gif", "webp", "heic", "avif"].contains(ext) ? "image" : ["mp3", "wav", "m4a", "aac"].contains(ext) ? "audio" : "other"
                let size = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.intValue
                db.run("INSERT INTO draft_media (id, draft_id, path, kind, bytes, position, added_at) VALUES (?, ?, ?, ?, ?, ?, ?)", KID.random("f"), draft, u.path, kind, size, pos + 1 + i, KT.iso(Date()))
            }
        }
    }

    static func removeMedia(_ db: KDB, _ id: String) { db.run("DELETE FROM draft_media WHERE id=?", id) }

    struct Patch { var accountId: String?? = nil, title: String?? = nil, caption: String?? = nil, hashtags: String?? = nil, scheduledAt: String?? = nil }

    @discardableResult
    static func setVariant(_ db: KDB, draft: String, platform: KPlatform, _ p: Patch) -> String {
        let cur = db.one("SELECT * FROM draft_variant WHERE draft_id=? AND platform=?", draft, platform.rawValue)
        let acc = p.accountId ?? cur?.os("account_id"), title = p.title ?? cur?.os("title"), cap = p.caption ?? cur?.os("caption")
        let tg = p.hashtags ?? cur?.os("hashtags"), when = p.scheduledAt ?? cur?.os("scheduled_at")
        var state = cur?.s("state") ?? "planned"
        if state != "posted" && state != "skipped" && p.scheduledAt != nil { state = (when ?? nil) != nil ? "scheduled" : "planned" }
        if let cur {
            db.run("UPDATE draft_variant SET account_id=?, title=?, caption=?, hashtags=?, scheduled_at=?, state=? WHERE id=?", acc ?? nil, title ?? nil, cap ?? nil, tg ?? nil, when ?? nil, state, cur.s("id"))
            return cur.s("id")
        }
        let id = KID.random("v")
        db.run("INSERT INTO draft_variant (id, draft_id, platform, account_id, title, caption, hashtags, scheduled_at, state) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
               id, draft, platform.rawValue, acc ?? nil, title ?? nil, cap ?? nil, tg ?? nil, when ?? nil, state)
        return id
    }

    static func removeVariant(_ db: KDB, _ id: String) { db.run("DELETE FROM draft_variant WHERE id=?", id) }

    static func setState(_ db: KDB, _ id: String, _ state: String) {
        db.run("UPDATE draft_variant SET state=?1, posted_at=CASE WHEN ?1='posted' THEN COALESCE(posted_at, ?2) ELSE posted_at END WHERE id=?3", state, KT.iso(Date()), id)
    }

    private static func variants(_ db: KDB, _ wh: String, _ args: [Any?]) -> [KVariant] {
        db.rowsA("""
            SELECT v.*, a.handle, d.title AS d_title, d.caption AS d_caption, d.hashtags AS d_tags FROM draft_variant v
            JOIN draft d ON d.id = v.draft_id LEFT JOIN account a ON a.id = v.account_id WHERE \(wh)
            """, args).map { r in
            KVariant(id: r.s("id"), draftId: r.s("draft_id"), platform: KPlatform(rawValue: r.s("platform")) ?? .other, accountId: r.os("account_id"), handle: r.os("handle"),
                     title: r.os("title"), caption: r.os("caption"), hashtags: r.os("hashtags"), scheduledAt: r.os("scheduled_at"), state: r.s("state"),
                     postedPostId: r.os("posted_post_id"), postedAt: r.os("posted_at"),
                     finalCaption: finalCaption(base: r.s("d_caption"), baseTags: r.s("d_tags"), caption: r.os("caption"), hashtags: r.os("hashtags")),
                     draftTitle: r.s("d_title").isEmpty ? "(untitled draft)" : r.s("d_title"))
        }
    }

    static func drafts(_ db: KDB, archived: Bool = false) -> [KDraft] {
        let order = KPlatform.allCases
        return db.rows("SELECT * FROM draft \(archived ? "" : "WHERE status <> 'archived'") ORDER BY updated_at DESC").map { d in
            KDraft(id: d.s("id"), title: d.s("title"), notes: d.s("notes"), caption: d.s("caption"), hashtags: d.s("hashtags"), status: d.s("status"),
                   createdAt: d.s("created_at"), updatedAt: d.s("updated_at"),
                   media: db.rows("SELECT * FROM draft_media WHERE draft_id=? ORDER BY position", d.s("id")).map {
                       KMedia(id: $0.s("id"), path: $0.s("path"), kind: $0.s("kind"), bytes: $0.oi("bytes"), missing: !FileManager.default.fileExists(atPath: $0.s("path")))
                   },
                   variants: variants(db, "v.draft_id = ?", [d.s("id")]).sorted { order.firstIndex(of: $0.platform)! < order.firstIndex(of: $1.platform)! })
        }
    }

    static func calendar(_ db: KDB, from: Date, to: Date) -> [KVariant] {
        variants(db, "v.scheduled_at >= ? AND v.scheduled_at < ?", [KT.iso(from), KT.iso(to)]).sorted { ($0.scheduledAt ?? "") < ($1.scheduledAt ?? "") }
    }

    static func queue(_ db: KDB) -> [KVariant] {
        variants(db, "v.state IN ('scheduled','due') AND v.scheduled_at IS NOT NULL", []).sorted { ($0.scheduledAt ?? "") < ($1.scheduledAt ?? "") }
    }

    // Moves every scheduled variant whose time has come to "due", exactly once.
    static func takeDue(_ db: KDB, now: Date = Date()) -> [KVariant] {
        variants(db, "v.state = 'scheduled' AND v.scheduled_at <= ?", [KT.iso(now)]).filter { db.run("UPDATE draft_variant SET state='due' WHERE id=? AND state='scheduled'", $0.id) > 0 }
    }

    // Matches waiting variants to posts that arrived through sync or import.
    @discardableResult
    static func linkPosted(_ db: KDB) -> Int {
        var n = 0
        for v in variants(db, "v.state IN ('scheduled','due') AND v.account_id IS NOT NULL AND v.scheduled_at IS NOT NULL", []) {
            let t = KT.secs(v.scheduledAt)
            let posts = db.rows("""
                SELECT id, echo_key, published_at FROM post WHERE account_id=? AND published_at >= ? AND published_at <= ?
                AND id NOT IN (SELECT posted_post_id FROM draft_variant WHERE posted_post_id IS NOT NULL)
                """, v.accountId!, KT.iso(t - 12 * KT.hour), KT.iso(t + 3 * KT.day))
            let key = KEcho.key(v.title ?? v.draftTitle, v.finalCaption, nil)
            if let best = posts.map({ ($0, KEcho.affinity(key, $0.s("echo_key"))) }).max(by: { $0.1 < $1.1 }), best.1 >= 0.5 {
                db.run("UPDATE draft_variant SET state='posted', posted_post_id=?, posted_at=? WHERE id=?", best.0.s("id"), best.0.s("published_at"), v.id)
                n += 1
            }
        }
        return n
    }

    // Next good slot from the account's own performance map, kept 3 hours
    // away from anything else already scheduled on it.
    static func suggestTime(_ db: KDB, _ snap: KSnapshot, account: String?, now: Date = Date()) -> (Date?, String) {
        guard let account else { return (nil, "Choose an account first.") }
        let map = KFacets.map(snap, account: account)
        let times = (map.first { $0.facet == "time" }?.buckets ?? []).filter { $0.n >= 3 }.sorted { $0.lift > $1.lift }
        guard let best = times.first, let band = KFacets.bands.first(where: { $0.2 == best.bucket }) else { return (nil, "Not enough scored posts on this account to suggest a time yet.") }
        let day = (map.first { $0.facet == "weekday" }?.buckets ?? []).filter { $0.n >= 3 && $0.lift > 1.1 }.max { $0.lift < $1.lift }
        let dayIdx = day.flatMap { KFacets.weekdays.firstIndex(of: $0.bucket) }
        let taken = db.rows("SELECT scheduled_at FROM draft_variant WHERE account_id=? AND scheduled_at IS NOT NULL AND state IN ('scheduled','due')", account).map { KT.secs($0.s("scheduled_at")) }
        let cal = Calendar.current
        let startHour = band.0 == 0 ? 1 : band.0 + 1
        for i in 0..<21 {
            guard let d = cal.date(bySettingHour: startHour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: i, to: now)!) else { continue }
            if d.timeIntervalSince(now) < 1800 { continue }
            if let dayIdx, i < 14, cal.component(.weekday, from: d) - 1 != dayIdx { continue }
            if taken.contains(where: { abs($0 - d.timeIntervalSince1970) < 3 * KT.hour }) { continue }
            return (d, "\(best.bucket) posts on this account reach ×\(String(format: "%.2f", best.lift)) your usual views (\(best.n) posts)" +
                    (day.map { "; \(KFacets.weekdayNames[$0.bucket]!)s ×\(String(format: "%.2f", $0.lift))." } ?? "."))
        }
        return (nil, "Every good slot in the next three weeks is already taken.")
    }
}

// MARK: - Inbox
//
// Comments and DM threads in one list with one priority score: recency
// (halving every 48 h) boosted for likes, questions, unhappy tone, posts that
// are taking off, and regulars. A DM thread's state is its newest message's,
// so a new incoming message reopens it on its own.

struct KInboxFilter: Codable, Equatable {
    var kinds: [String] = []
    var platforms: [String] = []
    var triage = "new"
    var unanswered = false
    var questions = false
    var unhappy = false
    var text = ""
    var sort = "priority"
    var days = 90
}

struct KInboxItem: Identifiable, Hashable {
    var key: String, kind: String, rowId: String, accountId: String, platform: KPlatform, handle: String, author: String, body: String, at: String
    var postId: String?, postTitle: String?, permalink: String?, externalId: String, threadId: String?, likes: Int?
    var triage: String, answered: Bool, question: Bool, mood: Double, priority: Double, reasons: [String], canReply: Bool
    var id: String { key }
}

enum KInbox {
    static func priority(ageH: Double, likes: Int?, body: String, hot: Bool, regular: Bool) -> (Double, [String], Bool, Double) {
        var score = pow(0.5, ageH / 48), reasons: [String] = []
        if let l = likes, l > 0 { score *= 1 + log1p(Double(l)) / 2; if l >= 5 { reasons.append("\(l) likes") } }
        let q = KTone.isQuestion(body)
        if q { score *= 1.6; reasons.append("question") }
        let mood = KTone.score(body)
        if mood < -0.3 { score *= 1.4; reasons.append("unhappy") }
        if hot { score *= 1.3; reasons.append("post is taking off") }
        if regular { score *= 1.2; reasons.append("regular") }
        if ageH < 24 { reasons.append("new") }
        return (score, reasons, q, mood)
    }

    static func items(_ db: KDB, _ snap: KSnapshot?, _ f: KInboxFilter, now: Date = Date()) -> [KInboxItem] {
        let since = KT.iso(now.timeIntervalSince1970 - Double(f.days) * KT.day)
        let kinds = f.kinds.isEmpty ? ["comment", "dm"] : f.kinds
        var out: [KInboxItem] = []
        if kinds.contains("comment") {
            let rows = db.rows("""
                SELECT c.*, a.platform, a.handle, a.link_kind, p.title AS p_title, p.caption AS p_caption, p.permalink,
                  EXISTS (SELECT 1 FROM comment r WHERE r.account_id = c.account_id AND r.parent_external_id = c.external_id AND r.by_owner = 1) AS answered
                FROM comment c JOIN account a ON a.id = c.account_id LEFT JOIN post p ON p.id = c.post_id
                WHERE c.by_owner = 0 AND c.parent_external_id IS NULL AND c.published_at >= ?
                """, since)
            var counts: [String: Int] = [:]
            for r in rows { counts[r.s("account_id") + "|" + r.s("author_name"), default: 0] += 1 }
            for r in rows {
                let sig = r.os("post_id").flatMap { snap?.signals[$0] }
                let pr = priority(ageH: (now.timeIntervalSince1970 - KT.secs(r.s("published_at"))) / KT.hour, likes: r.oi("like_count"), body: r.s("body"),
                                  hot: (sig?.traction ?? 0) >= 70, regular: counts[r.s("account_id") + "|" + r.s("author_name"), default: 0] >= 3)
                let p = KPlatform(rawValue: r.s("platform")) ?? .other
                let title = r.os("p_title").flatMap { $0.isEmpty ? nil : $0 } ?? r.os("p_caption").map { String($0.split(separator: "\n").first?.prefix(80) ?? "") }
                out.append(KInboxItem(key: "c:" + r.s("id"), kind: "comment", rowId: r.s("id"), accountId: r.s("account_id"), platform: p, handle: r.s("handle"),
                                      author: r.s("author_name"), body: r.s("body"), at: r.s("published_at"), postId: r.os("post_id"), postTitle: title,
                                      permalink: r.os("permalink"), externalId: r.s("external_id"), threadId: nil, likes: r.oi("like_count"),
                                      triage: r.i("answered") == 1 ? "done" : r.s("triage"), answered: r.i("answered") == 1, question: pr.2, mood: pr.3,
                                      priority: pr.0, reasons: pr.1, canReply: (p == .videoSite || p == .photoApp) && r.s("link_kind") == "oauth"))
            }
        }
        if kinds.contains("dm") {
            for r in db.rows("""
                SELECT m.*, a.platform, a.handle,
                  (SELECT COUNT(*) FROM message x WHERE x.account_id = m.account_id AND x.thread_id = m.thread_id AND x.from_owner = 0) AS incoming
                FROM message m JOIN account a ON a.id = m.account_id
                WHERE m.sent_at = (SELECT MAX(sent_at) FROM message z WHERE z.account_id = m.account_id AND z.thread_id = m.thread_id) AND m.sent_at >= ?
                """, since) {
                let mine = r.i("from_owner") == 1
                let pr = priority(ageH: (now.timeIntervalSince1970 - KT.secs(r.s("sent_at"))) / KT.hour, likes: nil, body: r.s("body"), hot: false, regular: r.i("incoming") >= 6)
                out.append(KInboxItem(key: "m:" + r.s("id"), kind: "dm", rowId: r.s("id"), accountId: r.s("account_id"), platform: KPlatform(rawValue: r.s("platform")) ?? .other,
                                      handle: r.s("handle"), author: mine ? r.s("thread_label") : r.s("sender"), body: mine ? "You: " + r.s("body") : r.s("body"), at: r.s("sent_at"),
                                      postId: nil, postTitle: nil, permalink: nil, externalId: r.s("external_id"), threadId: r.s("thread_id"), likes: nil,
                                      triage: mine ? "done" : r.s("triage"), answered: mine, question: pr.2, mood: pr.3, priority: mine ? pr.0 * 0.2 : pr.0, reasons: pr.1, canReply: false))
            }
        }
        let text = f.text.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = out.filter { i in
            (f.platforms.isEmpty || f.platforms.contains(i.platform.rawValue)) && (f.triage == "all" || i.triage == f.triage) && (!f.unanswered || !i.answered) &&
            (!f.questions || i.question) && (!f.unhappy || i.mood < -0.3) && (text.isEmpty || "\(i.author) \(i.body) \(i.postTitle ?? "")".lowercased().contains(text))
        }
        let sorted: [KInboxItem]
        switch f.sort {
        case "newest": sorted = filtered.sorted { $0.at > $1.at }
        case "oldest": sorted = filtered.sorted { $0.at < $1.at }
        case "likes": sorted = filtered.sorted { ($0.likes ?? 0) > ($1.likes ?? 0) }
        default: sorted = filtered.sorted { $0.priority > $1.priority }
        }
        return Array(sorted.prefix(1000))
    }

    @discardableResult
    static func setTriage(_ db: KDB, _ keys: [String], _ triage: String) -> Int {
        db.tx { keys.reduce(0) { n, k in n + db.run(k.hasPrefix("c:") ? "UPDATE comment SET triage=? WHERE id=?" : "UPDATE message SET triage=? WHERE id=?", triage, String(k.dropFirst(2))) } }
    }

    static func thread(_ db: KDB, account: String, thread: String) -> [KRow] {
        db.rows("SELECT sender, from_owner, body, sent_at FROM message WHERE account_id=? AND thread_id=? ORDER BY sent_at", account, thread)
    }

    // Saved filters are JSON, so they survive updates that add filter fields.
    static func savedFilters(_ db: KDB) -> [(id: String, name: String, spec: KInboxFilter)] {
        db.rows("SELECT id, name, spec FROM saved_filter WHERE scope='inbox' ORDER BY name").compactMap { r in
            (try? JSONDecoder().decode(KInboxFilter.self, from: Data(r.s("spec").utf8))).map { (r.s("id"), r.s("name"), $0) }
        }
    }

    static func saveFilter(_ db: KDB, name: String, _ f: KInboxFilter) {
        let spec = String(data: (try? JSONEncoder().encode(f)) ?? Data(), encoding: .utf8) ?? "{}"
        db.run("INSERT INTO saved_filter (id, scope, name, spec, created_at) VALUES (?, 'inbox', ?, ?, ?) ON CONFLICT(scope, name) DO UPDATE SET spec=excluded.spec",
               "sf_inbox_\(name)", name, spec, KT.iso(Date()))
    }

    static func deleteFilter(_ db: KDB, _ id: String) { db.run("DELETE FROM saved_filter WHERE id=?", id) }
}
