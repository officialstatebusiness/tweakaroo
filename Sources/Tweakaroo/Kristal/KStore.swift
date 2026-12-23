import Foundation

// Schema notes
// - Measurements are append-only "readings", written only when a number
//   moved; growth, velocity and anomalies come from the gaps between them.
// - Every row carries `source` (api / import / sample) so the UI can say
//   where each number came from.
// - sync_lane holds the resume cursor next to the schedule, so a pull that
//   stops halfway continues from its last committed page.
// - Drafts reference media by path; DMs come only from the user's exports.
enum KSchema {
    static let v1 = """
    CREATE TABLE account (id TEXT PRIMARY KEY, platform TEXT NOT NULL, external_id TEXT NOT NULL, handle TEXT NOT NULL,
      display_name TEXT NOT NULL, link_kind TEXT NOT NULL, vault_ref TEXT, health TEXT NOT NULL DEFAULT 'unknown', health_note TEXT,
      meta TEXT NOT NULL DEFAULT '{}', created_at TEXT NOT NULL, UNIQUE (platform, external_id));
    CREATE TABLE content_root (id TEXT PRIMARY KEY, label TEXT NOT NULL, created_at TEXT NOT NULL);
    CREATE TABLE post (id TEXT PRIMARY KEY, account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE, external_id TEXT NOT NULL,
      kind TEXT NOT NULL, title TEXT NOT NULL DEFAULT '', caption TEXT NOT NULL DEFAULT '', permalink TEXT, thumbnail_url TEXT,
      published_at TEXT NOT NULL, duration_s REAL, expires_at TEXT, echo_key TEXT NOT NULL DEFAULT '',
      root_id TEXT REFERENCES content_root(id) ON DELETE SET NULL, root_locked INTEGER NOT NULL DEFAULT 0, shape_hash TEXT NOT NULL,
      source TEXT NOT NULL, first_seen_at TEXT NOT NULL, changed_at TEXT NOT NULL, metrics_checked_at TEXT, UNIQUE (account_id, external_id));
    CREATE INDEX post_published ON post(published_at);
    CREATE INDEX post_root ON post(root_id);
    CREATE TABLE metric_reading (post_id TEXT NOT NULL REFERENCES post(id) ON DELETE CASCADE, observed_at TEXT NOT NULL,
      views INTEGER, likes INTEGER, comments INTEGER, shares INTEGER, saves INTEGER, watch_seconds INTEGER, source TEXT NOT NULL,
      PRIMARY KEY (post_id, observed_at)) WITHOUT ROWID;
    CREATE TABLE profile_reading (account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE, observed_at TEXT NOT NULL,
      followers INTEGER, following INTEGER, total_views INTEGER, post_count INTEGER, source TEXT NOT NULL,
      PRIMARY KEY (account_id, observed_at)) WITHOUT ROWID;
    CREATE TABLE comment (id TEXT PRIMARY KEY, account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE,
      post_id TEXT REFERENCES post(id) ON DELETE SET NULL, post_external_id TEXT, external_id TEXT NOT NULL, parent_external_id TEXT,
      author_name TEXT NOT NULL, author_external_id TEXT, body TEXT NOT NULL, like_count INTEGER, reply_count INTEGER,
      published_at TEXT NOT NULL, edited_at TEXT, by_owner INTEGER NOT NULL DEFAULT 0, triage TEXT NOT NULL DEFAULT 'new',
      shape_hash TEXT NOT NULL, first_seen_at TEXT NOT NULL, UNIQUE (account_id, external_id));
    CREATE INDEX comment_post ON comment(post_id, published_at);
    CREATE TABLE follower (account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE, external_id TEXT NOT NULL,
      handle TEXT NOT NULL, followed_at TEXT, source TEXT NOT NULL, first_seen_at TEXT NOT NULL, PRIMARY KEY (account_id, external_id)) WITHOUT ROWID;
    CREATE TABLE audience_slice (account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE, dimension TEXT NOT NULL,
      bucket TEXT NOT NULL, window_start TEXT NOT NULL, window_end TEXT NOT NULL, share REAL NOT NULL, observed_at TEXT NOT NULL,
      source TEXT NOT NULL, PRIMARY KEY (account_id, dimension, bucket, window_start, window_end)) WITHOUT ROWID;
    CREATE TABLE engagement_event (id INTEGER PRIMARY KEY AUTOINCREMENT, account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE,
      post_id TEXT REFERENCES post(id) ON DELETE SET NULL, kind TEXT NOT NULL, occurred_at TEXT NOT NULL, actor TEXT, ref TEXT NOT NULL, UNIQUE (kind, ref));
    CREATE INDEX engagement_time ON engagement_event(account_id, occurred_at);
    CREATE TABLE sync_lane (account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE, stream TEXT NOT NULL, cursor TEXT,
      high_water TEXT, next_due_at TEXT NOT NULL, last_started_at TEXT, last_ok_at TEXT, last_error TEXT,
      failures INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (account_id, stream)) WITHOUT ROWID;
    CREATE TABLE sync_run (id INTEGER PRIMARY KEY AUTOINCREMENT, account_id TEXT NOT NULL, stream TEXT NOT NULL, started_at TEXT NOT NULL,
      finished_at TEXT, outcome TEXT, seen INTEGER NOT NULL DEFAULT 0, changed INTEGER NOT NULL DEFAULT 0, note TEXT);
    CREATE TABLE quota_ledger (platform TEXT NOT NULL, period TEXT NOT NULL, spent INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (platform, period)) WITHOUT ROWID;
    CREATE TABLE import_batch (id INTEGER PRIMARY KEY AUTOINCREMENT, account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE,
      file_name TEXT NOT NULL, file_digest TEXT NOT NULL, shape TEXT NOT NULL, rows_total INTEGER NOT NULL, rows_applied INTEGER NOT NULL,
      imported_at TEXT NOT NULL, UNIQUE (account_id, file_digest));
    CREATE TABLE draft (id TEXT PRIMARY KEY, title TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '', caption TEXT NOT NULL DEFAULT '',
      hashtags TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'idea', created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
    CREATE TABLE draft_media (id TEXT PRIMARY KEY, draft_id TEXT NOT NULL REFERENCES draft(id) ON DELETE CASCADE, path TEXT NOT NULL,
      kind TEXT NOT NULL, bytes INTEGER, position INTEGER NOT NULL, added_at TEXT NOT NULL);
    CREATE TABLE draft_variant (id TEXT PRIMARY KEY, draft_id TEXT NOT NULL REFERENCES draft(id) ON DELETE CASCADE, platform TEXT NOT NULL,
      account_id TEXT REFERENCES account(id) ON DELETE SET NULL, title TEXT, caption TEXT, hashtags TEXT, scheduled_at TEXT,
      state TEXT NOT NULL DEFAULT 'planned', posted_post_id TEXT REFERENCES post(id) ON DELETE SET NULL, posted_at TEXT, UNIQUE (draft_id, platform));
    CREATE INDEX variant_due ON draft_variant(state, scheduled_at);
    CREATE TABLE saved_filter (id TEXT PRIMARY KEY, scope TEXT NOT NULL, name TEXT NOT NULL, spec TEXT NOT NULL, created_at TEXT NOT NULL, UNIQUE (scope, name));
    CREATE TABLE message (id TEXT PRIMARY KEY, account_id TEXT NOT NULL REFERENCES account(id) ON DELETE CASCADE, thread_id TEXT NOT NULL,
      thread_label TEXT NOT NULL, external_id TEXT NOT NULL, sender TEXT NOT NULL, from_owner INTEGER NOT NULL DEFAULT 0, body TEXT NOT NULL,
      sent_at TEXT NOT NULL, triage TEXT NOT NULL DEFAULT 'new', source TEXT NOT NULL, UNIQUE (account_id, external_id));
    CREATE INDEX message_thread ON message(account_id, thread_id, sent_at);
    """
    static let migrations = [v1]
}

// Post refresh cadence decays with age: hourly in the first two days, then
// less and less often, so old catalogues cost almost nothing to keep current.
func kMetricsCadence(_ age: Double) -> Double {
    if age < 2 * KT.day { return KT.hour }
    if age < 14 * KT.day { return 6 * KT.hour }
    if age < 90 * KT.day { return KT.day }
    return 3 * KT.day
}

struct KLane {
    var accountId: String, stream: KStream, cursor: String?, highWater: String?, nextDueAt: String
    var lastStartedAt: String?, lastOkAt: String?, lastError: String?, failures: Int
}

final class KStore {
    let db: KDB

    init(path: String) throws {
        db = try KDB(path: path)
        let v = db.userVersion
        for i in v..<KSchema.migrations.count {
            try db.tx { try db.exec(KSchema.migrations[i]); db.userVersion = i + 1 }
        }
    }

    // MARK: accounts

    @discardableResult
    func upsertAccount(platform: KPlatform, externalId: String, handle: String, displayName: String, linkKind: String,
                       vaultRef: String? = nil, meta: [String: String] = [:], now: Date = Date()) -> KAccount {
        let id = KID.stable("a", platform.rawValue, externalId)
        var merged = account(id)?.meta ?? [:]
        merged.merge(meta) { $1 }
        db.run("""
            INSERT INTO account (id, platform, external_id, handle, display_name, link_kind, vault_ref, meta, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET handle=excluded.handle, display_name=excluded.display_name, link_kind=excluded.link_kind,
              vault_ref=COALESCE(excluded.vault_ref, account.vault_ref), meta=excluded.meta
            """, id, platform.rawValue, externalId, handle, displayName, linkKind, vaultRef, Self.json(merged), KT.iso(now))
        return account(id)!
    }

    func patchAccount(_ id: String, handle: String? = nil, displayName: String? = nil, meta: [String: String] = [:]) {
        guard let a = account(id) else { return }
        var m = a.meta; m.merge(meta) { $1 }
        db.run("UPDATE account SET handle=?, display_name=?, meta=? WHERE id=?", handle ?? a.handle, displayName ?? a.displayName, Self.json(m), id)
    }

    func account(_ id: String) -> KAccount? { db.one("SELECT * FROM account WHERE id=?", id).map(Self.toAccount) }
    func accounts() -> [KAccount] { db.rows("SELECT * FROM account ORDER BY platform, handle").map(Self.toAccount) }

    func removeAccount(_ id: String) {
        db.tx {
            db.run("DELETE FROM sync_lane WHERE account_id=?", id)
            db.run("DELETE FROM account WHERE id=?", id)
            db.run("DELETE FROM content_root WHERE id NOT IN (SELECT root_id FROM post WHERE root_id IS NOT NULL)")
        }
    }

    func setHealth(_ id: String, _ health: String, _ note: String?) {
        db.run("UPDATE account SET health=?, health_note=? WHERE id=?", health, note, id)
    }

    static func json(_ m: [String: String]) -> String {
        (try? String(data: JSONSerialization.data(withJSONObject: m, options: [.sortedKeys]), encoding: .utf8)) ?? "{}"
    }

    static func toAccount(_ r: KRow) -> KAccount {
        let meta = (try? JSONSerialization.jsonObject(with: Data(r.s("meta").utf8))) as? [String: String] ?? [:]
        return KAccount(id: r.s("id"), platform: KPlatform(rawValue: r.s("platform")) ?? .other, externalId: r.s("external_id"),
                        handle: r.s("handle"), displayName: r.s("display_name"), linkKind: r.s("link_kind"), vaultRef: r.os("vault_ref"),
                        health: r.s("health"), healthNote: r.os("health_note"), meta: meta, createdAt: r.s("created_at"))
    }

    // MARK: posts and readings

    func postId(_ accountId: String, _ externalId: String) -> String { KID.stable("p", accountId, externalId) }

    func knownPosts(_ accountId: String, _ ids: [String]) -> Set<String> {
        Set(ids.filter { db.one("SELECT 1 FROM post WHERE id=?", postId(accountId, $0)) != nil })
    }

    func postKind(_ accountId: String, _ externalId: String) -> KPostKind? {
        db.one("SELECT kind FROM post WHERE id=?", postId(accountId, externalId)).flatMap { KPostKind(rawValue: $0.s("kind")) }
    }

    func recentPosts(_ accountId: String, now: Date, days: Double, limit: Int) -> [String] {
        db.rows("SELECT external_id FROM post WHERE account_id=? AND published_at >= ? ORDER BY published_at DESC LIMIT ?",
                accountId, KT.iso(now.timeIntervalSince1970 - days * KT.day), limit).map { $0.s("external_id") }
    }

    @discardableResult
    func applyPosts(_ accountId: String, _ drafts: [KPostDraft], source: KSource, now: Date) -> KApply {
        var r = KApply(seen: drafts.count)
        db.tx {
            for d in drafts {
                let id = postId(accountId, d.externalId)
                let shape = KID.shape([d.kind.rawValue, d.title, d.caption, d.permalink, d.thumbnailUrl, d.publishedAt, d.durationS, d.expiresAt])
                let prior = db.one("SELECT shape_hash FROM post WHERE id=?", id)
                if prior?.s("shape_hash") == shape { continue }
                let key = KEcho.key(d.title, d.caption, d.durationS)
                if prior != nil {
                    db.run("""
                        UPDATE post SET kind=?, title=?, caption=?, permalink=?, thumbnail_url=?, published_at=?, duration_s=?, expires_at=?,
                          echo_key=?, shape_hash=?, changed_at=? WHERE id=?
                        """, d.kind.rawValue, d.title, d.caption, d.permalink, d.thumbnailUrl, d.publishedAt, d.durationS, d.expiresAt, key, shape, KT.iso(now), id)
                    r.changed += 1
                } else {
                    db.run("""
                        INSERT INTO post (id, account_id, external_id, kind, title, caption, permalink, thumbnail_url, published_at, duration_s,
                          expires_at, echo_key, shape_hash, source, first_seen_at, changed_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """, id, accountId, d.externalId, d.kind.rawValue, d.title, d.caption, d.permalink, d.thumbnailUrl, d.publishedAt,
                           d.durationS, d.expiresAt, key, shape, source.rawValue, KT.iso(now), KT.iso(now))
                    r.fresh += 1
                }
            }
        }
        return r
    }

    // A reading is written only when a known number moved, compared with the
    // reading just before it in time (so late imports slot in correctly).
    // A nil in a new reading means "not reported" and never erases a value.
    @discardableResult
    func applyMetrics(_ accountId: String, _ items: [(String, KMetrics)], source: KSource, observedAt: Date) -> KApply {
        var r = KApply(seen: items.count)
        let at = KT.iso(observedAt)
        db.tx {
            for (ext, m) in items {
                let pid = postId(accountId, ext)
                guard db.one("SELECT 1 FROM post WHERE id=?", pid) != nil else { continue }
                db.run("UPDATE post SET metrics_checked_at=?1 WHERE id=?2 AND (metrics_checked_at IS NULL OR metrics_checked_at < ?1)", at, pid)
                let prev = db.one("SELECT * FROM metric_reading WHERE post_id=? AND observed_at <= ? ORDER BY observed_at DESC LIMIT 1", pid, at)
                let cols = ["views", "likes", "comments", "shares", "saves", "watch_seconds"]
                let next = [m.views, m.likes, m.comments, m.shares, m.saves, m.watchSeconds]
                let merged: [Int?] = next.enumerated().map { i, v in v ?? prev?.oi(cols[i]) }
                let moved = prev == nil || merged.enumerated().contains { i, v in v != prev?.oi(cols[i]) }
                if !moved { continue }
                db.run("INSERT OR REPLACE INTO metric_reading (post_id, observed_at, views, likes, comments, shares, saves, watch_seconds, source) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                       pid, at, merged[0], merged[1], merged[2], merged[3], merged[4], merged[5], source.rawValue)
                if prev != nil { r.changed += 1 } else { r.fresh += 1 }
            }
        }
        return r
    }

    func duePosts(_ accountId: String, now: Date, limit: Int) -> [String] {
        let t = now.timeIntervalSince1970
        var due: [String] = []
        for r in db.rows("SELECT external_id, published_at, metrics_checked_at FROM post WHERE account_id=? ORDER BY COALESCE(metrics_checked_at, '') ASC", accountId) {
            if due.count >= limit { break }
            let checked = KT.secs(r.os("metrics_checked_at"))
            if t - checked >= kMetricsCadence(t - KT.secs(r.s("published_at"))) { due.append(r.s("external_id")) }
        }
        return due
    }

    // MARK: comments, profile, audience, followers, messages

    func knownComments(_ accountId: String, _ ids: [String]) -> Set<String> {
        Set(ids.filter { db.one("SELECT 1 FROM comment WHERE id=?", KID.stable("c", accountId, $0)) != nil })
    }

    @discardableResult
    func applyComments(_ accountId: String, _ drafts: [KCommentDraft], owner: String?, now: Date) -> KApply {
        var r = KApply(seen: drafts.count)
        db.tx {
            for d in drafts {
                let id = KID.stable("c", accountId, d.externalId)
                let shape = KID.shape([d.body, d.likeCount, d.replyCount, d.editedAt])
                let prior = db.one("SELECT shape_hash FROM comment WHERE id=?", id)
                if prior?.s("shape_hash") == shape { continue }
                let cand = d.postExternalId.map { postId(accountId, $0) }
                let pid = cand.flatMap { db.one("SELECT 1 FROM post WHERE id=?", $0) != nil ? $0 : nil }
                let byOwner = owner != nil && d.authorExternalId == owner
                db.run("""
                    INSERT INTO comment (id, account_id, post_id, post_external_id, external_id, parent_external_id, author_name, author_external_id,
                      body, like_count, reply_count, published_at, edited_at, by_owner, shape_hash, first_seen_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET body=excluded.body, like_count=excluded.like_count, reply_count=excluded.reply_count,
                      edited_at=excluded.edited_at, shape_hash=excluded.shape_hash, post_id=COALESCE(excluded.post_id, comment.post_id)
                    """, id, accountId, pid, d.postExternalId, d.externalId, d.parentExternalId, d.authorName, d.authorExternalId, d.body,
                       d.likeCount, d.replyCount, d.publishedAt, d.editedAt, byOwner, shape, KT.iso(now))
                if prior != nil { r.changed += 1 } else {
                    r.fresh += 1
                    if !byOwner {
                        db.run("INSERT OR IGNORE INTO engagement_event (account_id, post_id, kind, occurred_at, actor, ref) VALUES (?, ?, ?, ?, ?, ?)",
                               accountId, pid, d.parentExternalId == nil ? "comment" : "reply", d.publishedAt, d.authorName, id)
                    }
                }
            }
        }
        return r
    }

    @discardableResult
    func applyProfile(_ accountId: String, _ p: KProfileDraft, source: KSource, observedAt: Date) -> KApply {
        let prev = db.one("SELECT * FROM profile_reading WHERE account_id=? ORDER BY observed_at DESC LIMIT 1", accountId)
        let m = [p.followers ?? prev?.oi("followers"), p.following ?? prev?.oi("following"), p.totalViews ?? prev?.oi("total_views"), p.postCount ?? prev?.oi("post_count")]
        let cols = ["followers", "following", "total_views", "post_count"]
        if let prev, !m.enumerated().contains(where: { $1 != prev.oi(cols[$0]) }) { return KApply(seen: 1) }
        db.run("INSERT OR REPLACE INTO profile_reading (account_id, observed_at, followers, following, total_views, post_count, source) VALUES (?, ?, ?, ?, ?, ?, ?)",
               accountId, KT.iso(observedAt), m[0], m[1], m[2], m[3], source.rawValue)
        return KApply(seen: 1, changed: prev == nil ? 0 : 1, fresh: prev == nil ? 1 : 0)
    }

    @discardableResult
    func applyAudience(_ accountId: String, _ slices: [KSliceDraft], source: KSource, observedAt: Date) -> KApply {
        db.tx {
            for s in slices {
                db.run("""
                    INSERT INTO audience_slice (account_id, dimension, bucket, window_start, window_end, share, observed_at, source) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT DO UPDATE SET share=excluded.share, observed_at=excluded.observed_at, source=excluded.source
                    """, accountId, s.dimension, s.bucket, s.windowStart, s.windowEnd, s.share, KT.iso(observedAt), source.rawValue)
            }
        }
        return KApply(seen: slices.count, changed: slices.count)
    }

    @discardableResult
    func applyFollowers(_ accountId: String, _ list: [(id: String, handle: String, at: String?)], source: KSource, now: Date) -> KApply {
        var fresh = 0
        db.tx {
            for f in list where db.run("INSERT OR IGNORE INTO follower (account_id, external_id, handle, followed_at, source, first_seen_at) VALUES (?, ?, ?, ?, ?, ?)",
                                       accountId, f.id, f.handle, f.at, source.rawValue, KT.iso(now)) > 0 {
                fresh += 1
                if let at = f.at {
                    db.run("INSERT OR IGNORE INTO engagement_event (account_id, post_id, kind, occurred_at, actor, ref) VALUES (?, NULL, 'follow', ?, ?, ?)",
                           accountId, at, f.handle, KID.stable("f", accountId, f.id))
                }
            }
        }
        return KApply(seen: list.count, fresh: fresh)
    }

    struct MsgIn { var externalId: String, sender: String, fromOwner: Bool, body: String, at: String }

    // Only messages new to us are inserted; known ones keep their triage,
    // and a thread's newest message decides whether it shows as open.
    @discardableResult
    func applyMessages(_ accountId: String, _ threads: [(id: String, label: String, messages: [MsgIn])], source: KSource) -> KApply {
        var r = KApply()
        db.tx {
            for t in threads {
                for m in t.messages {
                    r.seen += 1
                    let id = KID.stable("m", accountId, m.externalId)
                    if db.run("INSERT OR IGNORE INTO message (id, account_id, thread_id, thread_label, external_id, sender, from_owner, body, sent_at, source) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                              id, accountId, t.id, t.label, m.externalId, m.sender, m.fromOwner, m.body, m.at, source.rawValue) > 0 {
                        r.fresh += 1
                        if !m.fromOwner {
                            db.run("INSERT OR IGNORE INTO engagement_event (account_id, post_id, kind, occurred_at, actor, ref) VALUES (?, NULL, 'dm', ?, ?, ?)", accountId, m.at, m.sender, id)
                        }
                    }
                }
            }
        }
        return r
    }

    // MARK: sync lanes, runs, quota, imports

    func ensureLane(_ accountId: String, _ stream: KStream, now: Date) {
        db.run("INSERT OR IGNORE INTO sync_lane (account_id, stream, next_due_at) VALUES (?, ?, ?)", accountId, stream.rawValue, KT.iso(now))
    }

    func lanes(dueBy: Date? = nil) -> [KLane] {
        let rows = dueBy.map {
            db.rows("SELECT l.* FROM sync_lane l JOIN account a ON a.id=l.account_id WHERE a.link_kind='oauth' AND l.next_due_at <= ? ORDER BY l.next_due_at", KT.iso($0))
        } ?? db.rows("SELECT * FROM sync_lane ORDER BY next_due_at")
        return rows.compactMap { r in
            KStream(rawValue: r.s("stream")).map {
                KLane(accountId: r.s("account_id"), stream: $0, cursor: r.os("cursor"), highWater: r.os("high_water"), nextDueAt: r.s("next_due_at"),
                      lastStartedAt: r.os("last_started_at"), lastOkAt: r.os("last_ok_at"), lastError: r.os("last_error"), failures: r.i("failures"))
            }
        }
    }

    func lane(_ accountId: String, _ stream: KStream) -> KLane? { lanes().first { $0.accountId == accountId && $0.stream == stream } }

    func saveLane(_ l: KLane) {
        db.run("UPDATE sync_lane SET cursor=?, high_water=?, next_due_at=?, last_started_at=?, last_ok_at=?, last_error=?, failures=? WHERE account_id=? AND stream=?",
               l.cursor, l.highWater, l.nextDueAt, l.lastStartedAt, l.lastOkAt, l.lastError, l.failures, l.accountId, l.stream.rawValue)
    }

    func beginRun(_ accountId: String, _ stream: KStream, now: Date) -> Int {
        db.run("INSERT INTO sync_run (account_id, stream, started_at) VALUES (?, ?, ?)", accountId, stream.rawValue, KT.iso(now))
        return db.lastRowId
    }

    func finishRun(_ id: Int, _ outcome: String, seen: Int, changed: Int, note: String?, now: Date) {
        db.run("UPDATE sync_run SET finished_at=?, outcome=?, seen=?, changed=?, note=? WHERE id=?", KT.iso(now), outcome, seen, changed, note, id)
    }

    func quotaSpent(_ platform: KPlatform, _ period: String) -> Int {
        db.one("SELECT spent FROM quota_ledger WHERE platform=? AND period=?", platform.rawValue, period)?.i("spent") ?? 0
    }

    func addQuota(_ platform: KPlatform, _ period: String, _ units: Int) {
        db.run("INSERT INTO quota_ledger (platform, period, spent) VALUES (?, ?, ?) ON CONFLICT DO UPDATE SET spent = spent + excluded.spent", platform.rawValue, period, units)
    }

    func findImport(_ accountId: String, _ digest: String) -> Bool {
        db.one("SELECT 1 FROM import_batch WHERE account_id=? AND file_digest=?", accountId, digest) != nil
    }

    func recordImport(_ accountId: String, file: String, digest: String, shape: String, total: Int, applied: Int, now: Date) {
        db.run("INSERT INTO import_batch (account_id, file_name, file_digest, shape, rows_total, rows_applied, imported_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
               accountId, file, digest, shape, total, applied, KT.iso(now))
    }
}

// MARK: - Cross-platform content identity ("echoes")

// The same content reposted on several platforms rarely keeps one caption;
// hashtags, mentions, links and emoji change per platform. What survives is
// the core vocabulary and the clip length. Two posts on different accounts
// are echoes when their distinctive words overlap strongly (relative to the
// smaller set), at least 3 words are shared, lengths agree, and they went out
// within 10 days. Words in more than a fifth of one account's posts describe
// the creator (a series name), not the content, and are ignored.
enum KEcho {
    static let filler: Set<String> = [
        "the", "and", "for", "you", "your", "with", "this", "that", "are", "was", "but", "not", "from", "have", "has", "just", "what",
        "when", "how", "why", "all", "out", "get", "can", "its", "our", "new", "will", "into", "about", "like", "follow", "subscribe",
        "link", "bio", "part", "video", "watch", "comment", "share", "after", "before", "over", "some", "more", "than", "then", "them",
        "they", "were", "been", "here", "there", "also", "only", "very", "much", "every", "which", "who", "did", "does", "had", "his",
        "her", "she", "him", "one", "two", "three",
    ]

    static func words(_ title: String, _ caption: String) -> [String] {
        var text = "\(title) \(caption)".lowercased()
        text = text.replacingOccurrences(of: #"https?://\S+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[#@][\p{L}\p{N}_.]+"#, with: " ", options: .regularExpression)
        var out: [String] = []
        let rx = try! NSRegularExpression(pattern: #"[\p{L}\p{N}]{3,}"#)
        for m in rx.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let w = String(text[Range(m.range, in: text)!])
            if filler.contains(w) || w.allSatisfy(\.isNumber) || out.contains(w) { continue }
            out.append(w)
            if out.count == 14 { break }
        }
        return out
    }

    static func key(_ title: String, _ caption: String, _ duration: Double?) -> String {
        words(title, caption).sorted().joined(separator: " ") + "|" + (duration.map { String(Int($0.rounded())) } ?? "")
    }

    static func parse(_ key: String) -> (words: Set<String>, duration: Double?) {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        let w = parts.first.map { Set($0.split(separator: " ").map(String.init)) } ?? []
        let d = parts.count > 1 ? Double(parts[1]) : nil
        return (w, d)
    }

    static func affinity(_ a: String, _ b: String, ignore: (String) -> Bool = { _ in false }) -> Double {
        var ka = parse(a), kb = parse(b)
        ka.words = ka.words.filter { !ignore($0) }; kb.words = kb.words.filter { !ignore($0) }
        guard ka.words.count >= 3, kb.words.count >= 3 else { return 0 }
        if let da = ka.duration, let dbb = kb.duration, abs(da - dbb) > max(2, 0.04 * max(da, dbb)) { return 0 }
        let shared = ka.words.intersection(kb.words).count
        if shared < 3 { return 0 }
        return Double(shared) / Double(min(ka.words.count, kb.words.count))
    }

    @discardableResult
    static func link(_ db: KDB, now: Date = Date()) -> Int {
        let posts = db.rows("SELECT id, account_id, title, caption, published_at, echo_key, root_id, root_locked FROM post WHERE published_at >= ? ORDER BY published_at",
                            KT.iso(now.timeIntervalSince1970 - 180 * KT.day))
        var parent: [String: String] = [:]
        for p in posts { parent[p.s("id")] = p.s("id") }
        func find(_ x: String) -> String { var r = x; while parent[r]! != r { r = parent[r]! }; parent[x] = r; return r }

        var perAccount: [String: (n: Int, freq: [String: Int])] = [:]
        for p in posts {
            var e = perAccount[p.s("account_id")] ?? (0, [:])
            e.n += 1
            for w in parse(p.s("echo_key")).words { e.freq[w, default: 0] += 1 }
            perAccount[p.s("account_id")] = e
        }
        func habitual(_ acc: String, _ w: String) -> Bool {
            guard let e = perAccount[acc], e.n >= 6 else { return false }
            return Double(e.freq[w] ?? 0) / Double(e.n) > 0.2
        }

        var byWord: [String: [KRow]] = [:]
        for p in posts where p.i("root_locked") == 0 { for w in parse(p.s("echo_key")).words { byWord[w, default: []].append(p) } }
        var tried = Set<String>()
        for list in byWord.values where list.count <= 400 {
            for i in 0..<list.count {
                for j in (i + 1)..<max(i + 1, list.count) {
                    let a = list[i], b = list[j]
                    if a.s("account_id") == b.s("account_id") { continue }
                    let pair = a.s("id") < b.s("id") ? a.s("id") + "|" + b.s("id") : b.s("id") + "|" + a.s("id")
                    if !tried.insert(pair).inserted { continue }
                    if abs(KT.secs(a.s("published_at")) - KT.secs(b.s("published_at"))) > 10 * KT.day { continue }
                    let ig = { (w: String) in habitual(a.s("account_id"), w) || habitual(b.s("account_id"), w) }
                    if affinity(a.s("echo_key"), b.s("echo_key"), ignore: ig) >= 0.6 { parent[find(a.s("id"))] = find(b.s("id")) }
                }
            }
        }
        var groups: [String: [KRow]] = [:]
        for p in posts where p.i("root_locked") == 0 { groups[find(p.s("id")), default: []].append(p) }
        var linked = 0
        db.tx {
            for g in groups.values {
                if g.count < 2 {
                    if g[0].os("root_id") != nil { db.run("UPDATE post SET root_id=NULL WHERE id=?", g[0].s("id")) }
                    continue
                }
                var root = g.compactMap { $0.os("root_id") }.first
                if root == nil {
                    let named = g.first { !$0.s("title").isEmpty } ?? g[0]
                    let label = named.s("title").isEmpty ? String(named.s("caption").split(separator: "\n").first ?? "") : named.s("title")
                    root = KID.random("r")
                    db.run("INSERT INTO content_root (id, label, created_at) VALUES (?, ?, ?)", root, String(label.prefix(80)), KT.iso(now))
                }
                for p in g where p.os("root_id") != root { db.run("UPDATE post SET root_id=? WHERE id=?", root, p.s("id")); linked += 1 }
            }
            db.run("DELETE FROM content_root WHERE id NOT IN (SELECT root_id FROM post WHERE root_id IS NOT NULL)")
        }
        return linked
    }

    static func unlink(_ db: KDB, _ postId: String) {
        db.run("UPDATE post SET root_id=NULL, root_locked=1 WHERE id=?", postId)
        db.run("DELETE FROM content_root WHERE id NOT IN (SELECT root_id FROM post WHERE root_id IS NOT NULL)")
    }
}
