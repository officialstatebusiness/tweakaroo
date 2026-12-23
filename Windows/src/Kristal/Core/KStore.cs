using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Tweakaroo.Kristal
{
    // Schema notes (shared with the Mac version, so both read the same layout)
    // - Measurements are append-only "readings", written only when a number
    //   moved; growth, velocity and anomalies come from the gaps between them.
    // - Every row carries `source` (api / import / sample).
    // - sync_lane holds the resume cursor next to the schedule.
    public static class KSchema
    {
        public const string V1 = @"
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
";
        public static readonly string[] Migrations = { V1 };
    }

    public sealed class KLane
    {
        public string AccountId, Cursor, HighWater, NextDueAt, LastStartedAt, LastOkAt, LastError;
        public KStream Stream;
        public long Failures;
        public KLane Copy() => (KLane)MemberwiseClone();
    }

    public sealed class KMsgIn { public string ExternalId, Sender, Body, At; public bool FromOwner; }

    public sealed class KStore : IDisposable
    {
        public readonly KDb Db;

        public KStore(string path)
        {
            Db = new KDb(path);
            for (int v = Db.UserVersion; v < KSchema.Migrations.Length; v++)
            {
                int next = v + 1;
                Db.Tx(() => { Db.Exec(KSchema.Migrations[v]); Db.UserVersion = next; });
            }
        }

        public void Dispose() => Db.Dispose();

        // Post refresh cadence decays with age: hourly in the first two days,
        // then less and less often, so old catalogues cost almost nothing.
        public static double MetricsCadence(double age) =>
            age < 2 * KT.Day ? KT.Hour : age < 14 * KT.Day ? 6 * KT.Hour : age < 90 * KT.Day ? KT.Day : 3 * KT.Day;

        // ---------------- accounts

        public KAccount UpsertAccount(KPlatform platform, string externalId, string handle, string displayName, string linkKind,
                                      string vaultRef = null, Dictionary<string, string> meta = null, DateTime? now = null)
        {
            string id = KID.Stable("a", platform.Key(), externalId);
            var merged = Account(id)?.Meta ?? new Dictionary<string, string>();
            if (meta != null) foreach (var kv in meta) merged[kv.Key] = kv.Value;
            Db.Run(@"INSERT INTO account (id, platform, external_id, handle, display_name, link_kind, vault_ref, meta, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET handle=excluded.handle, display_name=excluded.display_name, link_kind=excluded.link_kind,
                  vault_ref=COALESCE(excluded.vault_ref, account.vault_ref), meta=excluded.meta",
                id, platform.Key(), externalId, handle, displayName, linkKind, vaultRef, Json(merged), KT.Iso(now ?? DateTime.UtcNow));
            return Account(id);
        }

        public void PatchAccount(string id, string handle = null, string displayName = null, Dictionary<string, string> meta = null)
        {
            var a = Account(id); if (a == null) return;
            if (meta != null) foreach (var kv in meta) a.Meta[kv.Key] = kv.Value;
            Db.Run("UPDATE account SET handle=?, display_name=?, meta=? WHERE id=?", handle ?? a.Handle, displayName ?? a.DisplayName, Json(a.Meta), id);
        }

        public KAccount Account(string id) { var r = Db.One("SELECT * FROM account WHERE id=?", id); return r == null ? null : ToAccount(r); }
        public List<KAccount> Accounts() => Db.Rows("SELECT * FROM account ORDER BY platform, handle").Select(ToAccount).ToList();

        public void RemoveAccount(string id) => Db.Tx(() =>
        {
            Db.Run("DELETE FROM sync_lane WHERE account_id=?", id);
            Db.Run("DELETE FROM account WHERE id=?", id);
            Db.Run("DELETE FROM content_root WHERE id NOT IN (SELECT root_id FROM post WHERE root_id IS NOT NULL)");
        });

        public void SetHealth(string id, string health, string note) => Db.Run("UPDATE account SET health=?, health_note=? WHERE id=?", health, note, id);

        static string Json(Dictionary<string, string> m) => JsonSerializer.Serialize(new SortedDictionary<string, string>(m));

        static KAccount ToAccount(KRow r)
        {
            Dictionary<string, string> meta;
            try { meta = JsonSerializer.Deserialize<Dictionary<string, string>>(r.S("meta")) ?? new(); } catch { meta = new(); }
            return new KAccount { Id = r.S("id"), Platform = KP.Parse(r.S("platform")), ExternalId = r.S("external_id"), Handle = r.S("handle"), DisplayName = r.S("display_name"),
                                  LinkKind = r.S("link_kind"), VaultRef = r.OS("vault_ref"), Health = r.S("health"), HealthNote = r.OS("health_note"), Meta = meta, CreatedAt = r.S("created_at") };
        }

        // ---------------- posts and readings

        public string PostId(string accountId, string externalId) => KID.Stable("p", accountId, externalId);
        public HashSet<string> KnownPosts(string accountId, IEnumerable<string> ids) => ids.Where(e => Db.One("SELECT 1 FROM post WHERE id=?", PostId(accountId, e)) != null).ToHashSet();
        public string PostKind(string accountId, string externalId) => Db.One("SELECT kind FROM post WHERE id=?", PostId(accountId, externalId))?.S("kind");
        public List<string> RecentPosts(string accountId, DateTime now, double days, int limit) =>
            Db.Rows("SELECT external_id FROM post WHERE account_id=? AND published_at >= ? ORDER BY published_at DESC LIMIT ?", accountId, KT.Iso(KT.Secs(now) - days * KT.Day), limit).Select(r => r.S("external_id")).ToList();

        public KApply ApplyPosts(string accountId, IList<KPostDraft> drafts, string source, DateTime now)
        {
            var r = new KApply { Seen = drafts.Count };
            Db.Tx(() =>
            {
                foreach (var d in drafts)
                {
                    string id = PostId(accountId, d.ExternalId);
                    string shape = KID.Shape(d.Kind, d.Title, d.Caption, d.Permalink, d.ThumbnailUrl, d.PublishedAt, d.DurationS, d.ExpiresAt);
                    var prior = Db.One("SELECT shape_hash FROM post WHERE id=?", id);
                    if (prior?.S("shape_hash") == shape) continue;
                    string key = KEcho.Key(d.Title, d.Caption, d.DurationS);
                    if (prior != null)
                    {
                        Db.Run(@"UPDATE post SET kind=?, title=?, caption=?, permalink=?, thumbnail_url=?, published_at=?, duration_s=?, expires_at=?, echo_key=?, shape_hash=?, changed_at=? WHERE id=?",
                               d.Kind, d.Title, d.Caption, d.Permalink, d.ThumbnailUrl, d.PublishedAt, d.DurationS, d.ExpiresAt, key, shape, KT.Iso(now), id);
                        r.Changed++;
                    }
                    else
                    {
                        Db.Run(@"INSERT INTO post (id, account_id, external_id, kind, title, caption, permalink, thumbnail_url, published_at, duration_s, expires_at, echo_key, shape_hash, source, first_seen_at, changed_at)
                                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                               id, accountId, d.ExternalId, d.Kind, d.Title, d.Caption, d.Permalink, d.ThumbnailUrl, d.PublishedAt, d.DurationS, d.ExpiresAt, key, shape, source, KT.Iso(now), KT.Iso(now));
                        r.Fresh++;
                    }
                }
            });
            return r;
        }

        // A reading is written only when a known number moved, compared with
        // the reading just before it in time; a null never erases a value.
        public KApply ApplyMetrics(string accountId, IList<(string, KMetrics)> items, string source, DateTime observedAt)
        {
            var r = new KApply { Seen = items.Count };
            string at = KT.Iso(observedAt);
            string[] cols = { "views", "likes", "comments", "shares", "saves", "watch_seconds" };
            Db.Tx(() =>
            {
                foreach (var (ext, m) in items)
                {
                    string pid = PostId(accountId, ext);
                    if (Db.One("SELECT 1 FROM post WHERE id=?", pid) == null) continue;
                    Db.Run("UPDATE post SET metrics_checked_at=?1 WHERE id=?2 AND (metrics_checked_at IS NULL OR metrics_checked_at < ?1)", at, pid);
                    var prev = Db.One("SELECT * FROM metric_reading WHERE post_id=? AND observed_at <= ? ORDER BY observed_at DESC LIMIT 1", pid, at);
                    long?[] next = { m.Views, m.Likes, m.Comments, m.Shares, m.Saves, m.WatchSeconds };
                    var merged = next.Select((v, i) => v ?? prev?.OI(cols[i])).ToArray();
                    bool moved = prev == null || merged.Where((v, i) => v != prev.OI(cols[i])).Any();
                    if (!moved) continue;
                    Db.Run("INSERT OR REPLACE INTO metric_reading (post_id, observed_at, views, likes, comments, shares, saves, watch_seconds, source) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                           pid, at, merged[0], merged[1], merged[2], merged[3], merged[4], merged[5], source);
                    if (prev != null) r.Changed++; else r.Fresh++;
                }
            });
            return r;
        }

        public List<string> DuePosts(string accountId, DateTime now, int limit)
        {
            double t = KT.Secs(now);
            var due = new List<string>();
            foreach (var r in Db.Rows("SELECT external_id, published_at, metrics_checked_at FROM post WHERE account_id=? ORDER BY COALESCE(metrics_checked_at, '') ASC", accountId))
            {
                if (due.Count >= limit) break;
                double checkedAt = KT.Secs(r.OS("metrics_checked_at"));
                if (t - checkedAt >= MetricsCadence(t - KT.Secs(r.S("published_at")))) due.Add(r.S("external_id"));
            }
            return due;
        }

        // ---------------- comments, profile, audience, followers, messages

        public KApply ApplyComments(string accountId, IList<KCommentDraft> drafts, string owner, DateTime now)
        {
            var r = new KApply { Seen = drafts.Count };
            Db.Tx(() =>
            {
                foreach (var d in drafts)
                {
                    string id = KID.Stable("c", accountId, d.ExternalId);
                    string shape = KID.Shape(d.Body, d.LikeCount, d.ReplyCount, d.EditedAt);
                    var prior = Db.One("SELECT shape_hash FROM comment WHERE id=?", id);
                    if (prior?.S("shape_hash") == shape) continue;
                    string cand = d.PostExternalId == null ? null : PostId(accountId, d.PostExternalId);
                    string pid = cand != null && Db.One("SELECT 1 FROM post WHERE id=?", cand) != null ? cand : null;
                    bool byOwner = owner != null && d.AuthorExternalId == owner;
                    Db.Run(@"INSERT INTO comment (id, account_id, post_id, post_external_id, external_id, parent_external_id, author_name, author_external_id, body, like_count, reply_count, published_at, edited_at, by_owner, shape_hash, first_seen_at)
                             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                             ON CONFLICT(id) DO UPDATE SET body=excluded.body, like_count=excluded.like_count, reply_count=excluded.reply_count,
                               edited_at=excluded.edited_at, shape_hash=excluded.shape_hash, post_id=COALESCE(excluded.post_id, comment.post_id)",
                           id, accountId, pid, d.PostExternalId, d.ExternalId, d.ParentExternalId, d.AuthorName, d.AuthorExternalId, d.Body, d.LikeCount, d.ReplyCount, d.PublishedAt, d.EditedAt, byOwner, shape, KT.Iso(now));
                    if (prior != null) r.Changed++;
                    else
                    {
                        r.Fresh++;
                        if (!byOwner) Db.Run("INSERT OR IGNORE INTO engagement_event (account_id, post_id, kind, occurred_at, actor, ref) VALUES (?, ?, ?, ?, ?, ?)",
                                             accountId, pid, d.ParentExternalId == null ? "comment" : "reply", d.PublishedAt, d.AuthorName, id);
                    }
                }
            });
            return r;
        }

        public KApply ApplyProfile(string accountId, KProfileDraft p, string source, DateTime observedAt)
        {
            var prev = Db.One("SELECT * FROM profile_reading WHERE account_id=? ORDER BY observed_at DESC LIMIT 1", accountId);
            long?[] m = { p.Followers ?? prev?.OI("followers"), p.Following ?? prev?.OI("following"), p.TotalViews ?? prev?.OI("total_views"), p.PostCount ?? prev?.OI("post_count") };
            string[] cols = { "followers", "following", "total_views", "post_count" };
            if (prev != null && !m.Where((v, i) => v != prev.OI(cols[i])).Any()) return new KApply { Seen = 1 };
            Db.Run("INSERT OR REPLACE INTO profile_reading (account_id, observed_at, followers, following, total_views, post_count, source) VALUES (?, ?, ?, ?, ?, ?, ?)",
                   accountId, KT.Iso(observedAt), m[0], m[1], m[2], m[3], source);
            return new KApply { Seen = 1, Changed = prev == null ? 0 : 1, Fresh = prev == null ? 1 : 0 };
        }

        public KApply ApplyAudience(string accountId, IList<KSliceDraft> slices, string source, DateTime observedAt)
        {
            Db.Tx(() =>
            {
                foreach (var s in slices)
                    Db.Run(@"INSERT INTO audience_slice (account_id, dimension, bucket, window_start, window_end, share, observed_at, source) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                             ON CONFLICT DO UPDATE SET share=excluded.share, observed_at=excluded.observed_at, source=excluded.source",
                           accountId, s.Dimension, s.Bucket, s.WindowStart, s.WindowEnd, s.Share, KT.Iso(observedAt), source);
            });
            return new KApply { Seen = slices.Count, Changed = slices.Count };
        }

        public KApply ApplyFollowers(string accountId, IList<(string id, string handle, string at)> list, string source, DateTime now)
        {
            int fresh = 0;
            Db.Tx(() =>
            {
                foreach (var f in list)
                {
                    if (Db.Run("INSERT OR IGNORE INTO follower (account_id, external_id, handle, followed_at, source, first_seen_at) VALUES (?, ?, ?, ?, ?, ?)", accountId, f.id, f.handle, f.at, source, KT.Iso(now)) == 0) continue;
                    fresh++;
                    if (f.at != null) Db.Run("INSERT OR IGNORE INTO engagement_event (account_id, post_id, kind, occurred_at, actor, ref) VALUES (?, NULL, 'follow', ?, ?, ?)", accountId, f.at, f.handle, KID.Stable("f", accountId, f.id));
                }
            });
            return new KApply { Seen = list.Count, Fresh = fresh };
        }

        // Only messages new to us are inserted; a thread's newest message decides whether it shows as open.
        public KApply ApplyMessages(string accountId, IList<(string id, string label, List<KMsgIn> messages)> threads, string source)
        {
            var r = new KApply();
            Db.Tx(() =>
            {
                foreach (var t in threads)
                    foreach (var m in t.messages)
                    {
                        r.Seen++;
                        string id = KID.Stable("m", accountId, m.ExternalId);
                        if (Db.Run("INSERT OR IGNORE INTO message (id, account_id, thread_id, thread_label, external_id, sender, from_owner, body, sent_at, source) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                                   id, accountId, t.id, t.label, m.ExternalId, m.Sender, m.FromOwner, m.Body, m.At, source) == 0) continue;
                        r.Fresh++;
                        if (!m.FromOwner) Db.Run("INSERT OR IGNORE INTO engagement_event (account_id, post_id, kind, occurred_at, actor, ref) VALUES (?, NULL, 'dm', ?, ?, ?)", accountId, m.At, m.Sender, id);
                    }
            });
            return r;
        }

        // ---------------- sync lanes, runs, quota, imports

        public void EnsureLane(string accountId, KStream stream, DateTime now) =>
            Db.Run("INSERT OR IGNORE INTO sync_lane (account_id, stream, next_due_at) VALUES (?, ?, ?)", accountId, stream.Key(), KT.Iso(now));

        public List<KLane> Lanes(DateTime? dueBy = null)
        {
            var rows = dueBy.HasValue
                ? Db.Rows("SELECT l.* FROM sync_lane l JOIN account a ON a.id=l.account_id WHERE a.link_kind='oauth' AND l.next_due_at <= ? ORDER BY l.next_due_at", KT.Iso(dueBy.Value))
                : Db.Rows("SELECT * FROM sync_lane ORDER BY next_due_at");
            return rows.Where(r => KP.ParseStream(r.S("stream")) != null).Select(r => new KLane
            {
                AccountId = r.S("account_id"), Stream = KP.ParseStream(r.S("stream")).Value, Cursor = r.OS("cursor"), HighWater = r.OS("high_water"), NextDueAt = r.S("next_due_at"),
                LastStartedAt = r.OS("last_started_at"), LastOkAt = r.OS("last_ok_at"), LastError = r.OS("last_error"), Failures = r.I("failures"),
            }).ToList();
        }

        public KLane Lane(string accountId, KStream s) => Lanes().FirstOrDefault(l => l.AccountId == accountId && l.Stream == s);

        public void SaveLane(KLane l) =>
            Db.Run("UPDATE sync_lane SET cursor=?, high_water=?, next_due_at=?, last_started_at=?, last_ok_at=?, last_error=?, failures=? WHERE account_id=? AND stream=?",
                   l.Cursor, l.HighWater, l.NextDueAt, l.LastStartedAt, l.LastOkAt, l.LastError, l.Failures, l.AccountId, l.Stream.Key());

        public long BeginRun(string accountId, KStream s, DateTime now)
        {
            lock (this) { Db.Run("INSERT INTO sync_run (account_id, stream, started_at) VALUES (?, ?, ?)", accountId, s.Key(), KT.Iso(now)); return Db.LastRowId; }
        }

        public void FinishRun(long id, string outcome, int seen, int changed, string note, DateTime now) =>
            Db.Run("UPDATE sync_run SET finished_at=?, outcome=?, seen=?, changed=?, note=? WHERE id=?", KT.Iso(now), outcome, seen, changed, note, id);

        public long QuotaSpent(KPlatform p, string period) => Db.One("SELECT spent FROM quota_ledger WHERE platform=? AND period=?", p.Key(), period)?.I("spent") ?? 0;
        public void AddQuota(KPlatform p, string period, long units) =>
            Db.Run("INSERT INTO quota_ledger (platform, period, spent) VALUES (?, ?, ?) ON CONFLICT DO UPDATE SET spent = spent + excluded.spent", p.Key(), period, units);

        public bool FindImport(string accountId, string digest) => Db.One("SELECT 1 FROM import_batch WHERE account_id=? AND file_digest=?", accountId, digest) != null;
        public void RecordImport(string accountId, string file, string digest, string shape, int total, int applied, DateTime now) =>
            Db.Run("INSERT INTO import_batch (account_id, file_name, file_digest, shape, rows_total, rows_applied, imported_at) VALUES (?, ?, ?, ?, ?, ?, ?)", accountId, file, digest, shape, total, applied, KT.Iso(now));
    }

    // Cross-platform content identity ("echoes"). Reposts keep their core
    // vocabulary and clip length while hashtags, mentions, links and emoji
    // change per platform. Two posts on different accounts are echoes when their
    // distinctive words overlap strongly (relative to the smaller set), at least
    // 3 are shared, lengths agree and they went out within 10 days. Words in
    // more than a fifth of one account's posts describe the creator, not the
    // content, and are ignored.
    public static class KEcho
    {
        static readonly HashSet<string> Filler = new(("the and for you your with this that are was but not from have has just what when how why all out get can its our new will into about like follow " +
            "subscribe link bio part video watch comment share after before over some more than then them they were been here there also only very much every which who did does had his her she him one two three").Split(' '));
        static readonly Regex WordRx = new(@"[\p{L}\p{N}]{3,}", RegexOptions.Compiled);

        public static List<string> Words(string title, string caption)
        {
            string text = ((title ?? "") + " " + (caption ?? "")).ToLowerInvariant();
            text = Regex.Replace(text, @"https?://\S+", " ");
            text = Regex.Replace(text, @"[#@][\p{L}\p{N}_.]+", " ");
            var outW = new List<string>();
            foreach (Match m in WordRx.Matches(text))
            {
                string w = m.Value;
                if (Filler.Contains(w) || w.All(char.IsDigit) || outW.Contains(w)) continue;
                outW.Add(w);
                if (outW.Count == 14) break;
            }
            return outW;
        }

        public static string Key(string title, string caption, double? duration) =>
            string.Join(" ", Words(title, caption).OrderBy(w => w, StringComparer.Ordinal)) + "|" + (duration.HasValue ? ((long)Math.Round(duration.Value, MidpointRounding.AwayFromZero)).ToString() : "");

        public static (HashSet<string> words, double? duration) Parse(string key)
        {
            var parts = (key ?? "").Split('|');
            var w = parts[0].Length == 0 ? new HashSet<string>() : parts[0].Split(' ').ToHashSet();
            double? d = parts.Length > 1 && double.TryParse(parts[1], out var x) ? x : null;
            return (w, d);
        }

        public static double Affinity(string a, string b, Func<string, bool> ignore = null)
        {
            var ka = Parse(a); var kb = Parse(b);
            if (ignore != null) { ka.words.RemoveWhere(w => ignore(w)); kb.words.RemoveWhere(w => ignore(w)); }
            if (ka.words.Count < 3 || kb.words.Count < 3) return 0;
            if (ka.duration.HasValue && kb.duration.HasValue && Math.Abs(ka.duration.Value - kb.duration.Value) > Math.Max(2, 0.04 * Math.Max(ka.duration.Value, kb.duration.Value))) return 0;
            int shared = ka.words.Intersect(kb.words).Count();
            if (shared < 3) return 0;
            return (double)shared / Math.Min(ka.words.Count, kb.words.Count);
        }

        public static int Link(KDb db, DateTime? now = null)
        {
            var n = now ?? DateTime.UtcNow;
            var posts = db.Rows("SELECT id, account_id, title, caption, published_at, echo_key, root_id, root_locked FROM post WHERE published_at >= ? ORDER BY published_at", KT.Iso(KT.Secs(n) - 180 * KT.Day));
            var parent = posts.ToDictionary(p => p.S("id"), p => p.S("id"));
            string Find(string x) { var r = x; while (parent[r] != r) r = parent[r]; parent[x] = r; return r; }
            var per = new Dictionary<string, (int n, Dictionary<string, int> f)>();
            foreach (var p in posts)
            {
                if (!per.TryGetValue(p.S("account_id"), out var e)) e = (0, new());
                e.n++;
                foreach (var w in Parse(p.S("echo_key")).words) e.f[w] = e.f.GetValueOrDefault(w) + 1;
                per[p.S("account_id")] = e;
            }
            bool Habitual(string acc, string w) => per.TryGetValue(acc, out var e) && e.n >= 6 && (double)e.f.GetValueOrDefault(w) / e.n > 0.2;
            var byWord = new Dictionary<string, List<KRow>>();
            foreach (var p in posts.Where(p => p.I("root_locked") == 0))
                foreach (var w in Parse(p.S("echo_key")).words) { if (!byWord.TryGetValue(w, out var l)) byWord[w] = l = new(); l.Add(p); }
            var tried = new HashSet<string>();
            foreach (var list in byWord.Values.Where(l => l.Count <= 400))
                for (int i = 0; i < list.Count; i++)
                    for (int j = i + 1; j < list.Count; j++)
                    {
                        var a = list[i]; var b = list[j];
                        if (a.S("account_id") == b.S("account_id")) continue;
                        string pair = string.CompareOrdinal(a.S("id"), b.S("id")) < 0 ? a.S("id") + "|" + b.S("id") : b.S("id") + "|" + a.S("id");
                        if (!tried.Add(pair)) continue;
                        if (Math.Abs(KT.Secs(a.S("published_at")) - KT.Secs(b.S("published_at"))) > 10 * KT.Day) continue;
                        if (Affinity(a.S("echo_key"), b.S("echo_key"), w => Habitual(a.S("account_id"), w) || Habitual(b.S("account_id"), w)) >= 0.6) parent[Find(a.S("id"))] = Find(b.S("id"));
                    }
            var groups = posts.Where(p => p.I("root_locked") == 0).GroupBy(p => Find(p.S("id"))).Select(g => g.ToList()).ToList();
            int linked = 0;
            db.Tx(() =>
            {
                foreach (var g in groups)
                {
                    if (g.Count < 2) { if (g[0].OS("root_id") != null) db.Run("UPDATE post SET root_id=NULL WHERE id=?", g[0].S("id")); continue; }
                    string root = g.Select(p => p.OS("root_id")).FirstOrDefault(x => x != null);
                    if (root == null)
                    {
                        var named = g.FirstOrDefault(p => p.S("title").Length > 0) ?? g[0];
                        string label = named.S("title").Length > 0 ? named.S("title") : named.S("caption").Split('\n')[0];
                        root = KID.Random("r");
                        db.Run("INSERT INTO content_root (id, label, created_at) VALUES (?, ?, ?)", root, label.Length > 80 ? label.Substring(0, 80) : label, KT.Iso(n));
                    }
                    foreach (var p in g.Where(p => p.OS("root_id") != root)) { db.Run("UPDATE post SET root_id=? WHERE id=?", root, p.S("id")); linked++; }
                }
                db.Run("DELETE FROM content_root WHERE id NOT IN (SELECT root_id FROM post WHERE root_id IS NOT NULL)");
            });
            return linked;
        }

        public static void Unlink(KDb db, string postId)
        {
            db.Run("UPDATE post SET root_id=NULL, root_locked=1 WHERE id=?", postId);
            db.Run("DELETE FROM content_root WHERE id NOT IN (SELECT root_id FROM post WHERE root_id IS NOT NULL)");
        }
    }
}
