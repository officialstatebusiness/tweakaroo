using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;

namespace Tweakaroo.Kristal
{
    // Planner. A draft is one idea; each platform it should go to is a variant
    // with its own account, caption override, video-site title and schedule. Media
    // stay where they are on disk. Kristal never posts for you: personal access
    // can't publish to the short-video or photo app, microblog posting is a paid tier, and the video site
    // locks uploads from unaudited personal projects to private. So a schedule
    // becomes a reminder that copies the caption, shows the media and opens the
    // upload page; the real post is matched by its words and marked posted.
    public sealed class KMedia { public string Id, Path, Kind; public long? Bytes; public bool Missing; public string Name => System.IO.Path.GetFileName(Path); }
    public sealed class KVariant
    {
        public string Id, DraftId, AccountId, Handle, Title, Caption, Hashtags, ScheduledAt, State, PostedPostId, PostedAt, FinalCaption, DraftTitle;
        public KPlatform Platform;
    }
    public sealed class KDraft { public string Id, Title, Notes, Caption, Hashtags, Status, CreatedAt, UpdatedAt; public List<KMedia> Media = new(); public List<KVariant> Variants = new(); }

    // Optional patch field: Set = true means "change it to Value" (which may be null).
    public struct KOpt<T> { public bool Set; public T Value; public static implicit operator KOpt<T>(T v) => new() { Set = true, Value = v }; }

    public static class KPlan
    {
        public static readonly Dictionary<KPlatform, string> UploadPages = new() { [KPlatform.VideoSite] = "https://studio.youtube.com/", [KPlatform.ShortVideo] = "https://www.tiktok.com/upload", [KPlatform.PhotoApp] = "https://www.instagram.com/", [KPlatform.Microblog] = "https://x.com/compose/post" };

        // "garden, diy #home" -> "#garden #diy #home"
        public static string Tags(string raw)
        {
            var seen = new List<string>();
            foreach (var t in (raw ?? "").Split(new[] { ' ', ',', '\n' }, StringSplitOptions.RemoveEmptyEntries)) { string w = "#" + t.Trim('#'); if (w.Length > 1 && !seen.Contains(w)) seen.Add(w); }
            return string.Join(" ", seen);
        }

        public static string FinalCaption(string baseCaption, string baseTags, string caption, string hashtags) =>
            string.Join("\n\n", new[] { (caption ?? baseCaption ?? "").Trim(), Tags(hashtags ?? baseTags) }.Where(x => x.Length > 0));

        public static string Create(KDb db, string title, DateTime? now = null, string id = null)
        {
            id ??= KID.Random("d");
            db.Run("INSERT INTO draft (id, title, created_at, updated_at) VALUES (?, ?, ?, ?)", id, title, KT.Iso(now ?? DateTime.UtcNow), KT.Iso(now ?? DateTime.UtcNow));
            return id;
        }

        public static void Update(KDb db, string id, string title = null, string notes = null, string caption = null, string hashtags = null, string status = null)
        {
            var c = db.One("SELECT * FROM draft WHERE id=?", id); if (c == null) return;
            db.Run("UPDATE draft SET title=?, notes=?, caption=?, hashtags=?, status=?, updated_at=? WHERE id=?", title ?? c.S("title"), notes ?? c.S("notes"), caption ?? c.S("caption"), hashtags ?? c.S("hashtags"), status ?? c.S("status"), KT.Iso(DateTime.UtcNow), id);
        }

        public static void Delete(KDb db, string id) => db.Run("DELETE FROM draft WHERE id=?", id);

        public static void AddMedia(KDb db, string draft, IEnumerable<string> paths)
        {
            long pos = db.One("SELECT COALESCE(MAX(position), -1) p FROM draft_media WHERE draft_id=?", draft)?.I("p") ?? -1;
            db.Tx(() =>
            {
                foreach (var p in paths)
                {
                    string ext = Path.GetExtension(p).ToLowerInvariant().TrimStart('.');
                    string kind = new[] { "mp4", "mov", "m4v", "webm", "avi", "mkv", "wmv" }.Contains(ext) ? "video" : new[] { "jpg", "jpeg", "png", "gif", "webp", "heic", "avif", "bmp" }.Contains(ext) ? "image" : new[] { "mp3", "wav", "m4a", "aac", "wma" }.Contains(ext) ? "audio" : "other";
                    db.Run("INSERT INTO draft_media (id, draft_id, path, kind, bytes, position, added_at) VALUES (?, ?, ?, ?, ?, ?, ?)", KID.Random("f"), draft, p, kind, File.Exists(p) ? new FileInfo(p).Length : null, ++pos, KT.Iso(DateTime.UtcNow));
                }
            });
        }

        public static void RemoveMedia(KDb db, string id) => db.Run("DELETE FROM draft_media WHERE id=?", id);

        public sealed class Patch { public KOpt<string> AccountId, Title, Caption, Hashtags, ScheduledAt; }

        public static string SetVariant(KDb db, string draft, KPlatform platform, Patch p)
        {
            var cur = db.One("SELECT * FROM draft_variant WHERE draft_id=? AND platform=?", draft, platform.Key());
            string Pick(KOpt<string> o, string col) => o.Set ? o.Value : cur?.OS(col);
            string acc = Pick(p.AccountId, "account_id"), title = Pick(p.Title, "title"), cap = Pick(p.Caption, "caption"), tg = Pick(p.Hashtags, "hashtags"), when = Pick(p.ScheduledAt, "scheduled_at");
            string state = cur?.S("state") ?? "planned";
            if (state != "posted" && state != "skipped" && p.ScheduledAt.Set) state = when != null ? "scheduled" : "planned";
            if (cur != null) { db.Run("UPDATE draft_variant SET account_id=?, title=?, caption=?, hashtags=?, scheduled_at=?, state=? WHERE id=?", acc, title, cap, tg, when, state, cur.S("id")); return cur.S("id"); }
            string id = KID.Random("v");
            db.Run("INSERT INTO draft_variant (id, draft_id, platform, account_id, title, caption, hashtags, scheduled_at, state) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", id, draft, platform.Key(), acc, title, cap, tg, when, state);
            return id;
        }

        public static void RemoveVariant(KDb db, string id) => db.Run("DELETE FROM draft_variant WHERE id=?", id);
        public static void SetState(KDb db, string id, string state) =>
            db.Run("UPDATE draft_variant SET state=?1, posted_at=CASE WHEN ?1='posted' THEN COALESCE(posted_at, ?2) ELSE posted_at END WHERE id=?3", state, KT.Iso(DateTime.UtcNow), id);

        static List<KVariant> Variants(KDb db, string where, params object[] args) => db.Rows(@"SELECT v.*, a.handle, d.title AS d_title, d.caption AS d_caption, d.hashtags AS d_tags FROM draft_variant v
                JOIN draft d ON d.id = v.draft_id LEFT JOIN account a ON a.id = v.account_id WHERE " + where, args).Select(r => new KVariant
        {
            Id = r.S("id"), DraftId = r.S("draft_id"), Platform = KP.Parse(r.S("platform")), AccountId = r.OS("account_id"), Handle = r.OS("handle"), Title = r.OS("title"), Caption = r.OS("caption"),
            Hashtags = r.OS("hashtags"), ScheduledAt = r.OS("scheduled_at"), State = r.S("state"), PostedPostId = r.OS("posted_post_id"), PostedAt = r.OS("posted_at"),
            FinalCaption = FinalCaption(r.S("d_caption"), r.S("d_tags"), r.OS("caption"), r.OS("hashtags")), DraftTitle = r.S("d_title").Length == 0 ? "(untitled draft)" : r.S("d_title"),
        }).ToList();

        public static List<KDraft> Drafts(KDb db, bool archived = false) => db.Rows("SELECT * FROM draft " + (archived ? "" : "WHERE status <> 'archived' ") + "ORDER BY updated_at DESC").Select(d => new KDraft
        {
            Id = d.S("id"), Title = d.S("title"), Notes = d.S("notes"), Caption = d.S("caption"), Hashtags = d.S("hashtags"), Status = d.S("status"), CreatedAt = d.S("created_at"), UpdatedAt = d.S("updated_at"),
            Media = db.Rows("SELECT * FROM draft_media WHERE draft_id=? ORDER BY position", d.S("id")).Select(m => new KMedia { Id = m.S("id"), Path = m.S("path"), Kind = m.S("kind"), Bytes = m.OI("bytes"), Missing = !File.Exists(m.S("path")) }).ToList(),
            Variants = Variants(db, "v.draft_id = ?", d.S("id")).OrderBy(v => (int)v.Platform).ToList(),
        }).ToList();

        public static List<KVariant> Calendar(KDb db, DateTime from, DateTime to) => Variants(db, "v.scheduled_at >= ? AND v.scheduled_at < ?", KT.Iso(from), KT.Iso(to)).OrderBy(v => v.ScheduledAt, StringComparer.Ordinal).ToList();
        public static List<KVariant> Queue(KDb db) => Variants(db, "v.state IN ('scheduled','due') AND v.scheduled_at IS NOT NULL").OrderBy(v => v.ScheduledAt, StringComparer.Ordinal).ToList();

        // Moves every scheduled variant whose time has come to "due", exactly once.
        public static List<KVariant> TakeDue(KDb db, DateTime? now = null) =>
            Variants(db, "v.state = 'scheduled' AND v.scheduled_at <= ?", KT.Iso(now ?? DateTime.UtcNow)).Where(v => db.Run("UPDATE draft_variant SET state='due' WHERE id=? AND state='scheduled'", v.Id) > 0).ToList();

        // Matches waiting variants to posts that arrived through sync or import.
        public static int LinkPosted(KDb db)
        {
            int n = 0;
            foreach (var v in Variants(db, "v.state IN ('scheduled','due') AND v.account_id IS NOT NULL AND v.scheduled_at IS NOT NULL"))
            {
                double t = KT.Secs(v.ScheduledAt);
                var posts = db.Rows(@"SELECT id, echo_key, published_at FROM post WHERE account_id=? AND published_at >= ? AND published_at <= ?
                    AND id NOT IN (SELECT posted_post_id FROM draft_variant WHERE posted_post_id IS NOT NULL)", v.AccountId, KT.Iso(t - 12 * KT.Hour), KT.Iso(t + 3 * KT.Day));
                string key = KEcho.Key(v.Title ?? v.DraftTitle, v.FinalCaption, null);
                var best = posts.Select(p => (p, a: KEcho.Affinity(key, p.S("echo_key")))).OrderByDescending(x => x.a).FirstOrDefault();
                if (best.p != null && best.a >= 0.5) { db.Run("UPDATE draft_variant SET state='posted', posted_post_id=?, posted_at=? WHERE id=?", best.p.S("id"), best.p.S("published_at"), v.Id); n++; }
            }
            return n;
        }

        // Next good slot from the account's own performance map, kept 3 hours
        // away from anything else already scheduled on it.
        public static (DateTime? at, string why) SuggestTime(KDb db, KSnapshot snap, string account, DateTime? nowArg = null)
        {
            if (account == null) return (null, "Choose an account first.");
            var now = nowArg ?? DateTime.UtcNow;
            var map = KFacets.Map(snap, account);
            var times = (map.FirstOrDefault(f => f.Key == "time")?.Buckets ?? new()).Where(b => b.N >= 3).OrderByDescending(b => b.Lift).ToList();
            if (times.Count == 0) return (null, "Not enough scored posts on this account to suggest a time yet.");
            var best = times[0]; var band = KFacets.Bands.First(b => b.name == best.Bucket);
            var day = (map.FirstOrDefault(f => f.Key == "weekday")?.Buckets ?? new()).Where(b => b.N >= 3 && b.Lift > 1.1).OrderByDescending(b => b.Lift).FirstOrDefault();
            int dayIdx = day != null ? Array.IndexOf(KFacets.Weekdays, day.Bucket) : -1;
            var taken = db.Rows("SELECT scheduled_at FROM draft_variant WHERE account_id=? AND scheduled_at IS NOT NULL AND state IN ('scheduled','due')", account).Select(r => KT.Secs(r.S("scheduled_at"))).ToList();
            int startHour = band.lo == 0 ? 1 : band.lo + 1;
            var local = now.ToLocalTime();
            for (int i = 0; i < 21; i++)
            {
                var d = local.Date.AddDays(i).AddHours(startHour);
                if ((d - local).TotalMinutes < 30) continue;
                if (dayIdx >= 0 && i < 14 && (int)d.DayOfWeek != dayIdx) continue;
                double ds = KT.Secs(d.ToUniversalTime());
                if (taken.Any(x => Math.Abs(x - ds) < 3 * KT.Hour)) continue;
                return (d.ToUniversalTime(), $"{best.Bucket} posts on this account reach ×{KFmt.F2(best.Lift)} your usual views ({best.N} posts)" + (day != null ? $"; {KFacets.WeekdayNames[day.Bucket]}s ×{KFmt.F2(day.Lift)}." : "."));
            }
            return (null, "Every good slot in the next three weeks is already taken.");
        }
    }

    // Inbox: comments and DM threads in one list with one priority score:
    // recency (halving every 48 h) boosted for likes, questions, unhappy tone,
    // posts that are taking off, and regulars. A DM thread's state is its
    // newest message's, so a new incoming message reopens it on its own.
    public sealed class KInboxFilter
    {
        public List<string> Kinds { get; set; } = new();
        public List<string> Platforms { get; set; } = new();
        public string Triage { get; set; } = "new";
        public bool Unanswered { get; set; }
        public bool Questions { get; set; }
        public bool Unhappy { get; set; }
        public string Text { get; set; } = "";
        public string Sort { get; set; } = "priority";
        public int Days { get; set; } = 90;
        public KInboxFilter Clone() => JsonSerializer.Deserialize<KInboxFilter>(JsonSerializer.Serialize(this));
    }

    public sealed class KInboxItem
    {
        public string Key, Kind, RowId, AccountId, Handle, Author, Body, At, PostId, PostTitle, Permalink, ExternalId, ThreadId, Triage;
        public KPlatform Platform; public long? Likes; public bool Answered, Question, CanReply; public double Mood, Priority; public List<string> Reasons = new();
    }

    public static class KInbox
    {
        public static (double score, List<string> reasons, bool q, double mood) Priority(double ageH, long? likes, string body, bool hot, bool regular)
        {
            double score = Math.Pow(0.5, ageH / 48); var reasons = new List<string>();
            if (likes > 0) { score *= 1 + Math.Log(1 + likes.Value) / 2; if (likes >= 5) reasons.Add(likes + " likes"); }
            bool q = KTone.IsQuestion(body); if (q) { score *= 1.6; reasons.Add("question"); }
            double mood = KTone.Score(body); if (mood < -0.3) { score *= 1.4; reasons.Add("unhappy"); }
            if (hot) { score *= 1.3; reasons.Add("post is taking off"); }
            if (regular) { score *= 1.2; reasons.Add("regular"); }
            if (ageH < 24) reasons.Add("new");
            return (score, reasons, q, mood);
        }

        public static List<KInboxItem> Items(KDb db, KSnapshot snap, KInboxFilter f, DateTime? nowArg = null)
        {
            double now = KT.Secs(nowArg ?? DateTime.UtcNow);
            string since = KT.Iso(now - f.Days * KT.Day);
            var kinds = f.Kinds.Count == 0 ? new List<string> { "comment", "dm" } : f.Kinds;
            var outI = new List<KInboxItem>();
            if (kinds.Contains("comment"))
            {
                var rows = db.Rows(@"SELECT c.*, a.platform, a.handle, a.link_kind, p.title AS p_title, p.caption AS p_caption, p.permalink,
                      EXISTS (SELECT 1 FROM comment r WHERE r.account_id = c.account_id AND r.parent_external_id = c.external_id AND r.by_owner = 1) AS answered
                    FROM comment c JOIN account a ON a.id = c.account_id LEFT JOIN post p ON p.id = c.post_id
                    WHERE c.by_owner = 0 AND c.parent_external_id IS NULL AND c.published_at >= ?", since);
                var counts = rows.GroupBy(r => r.S("account_id") + "|" + r.S("author_name")).ToDictionary(g => g.Key, g => g.Count());
                foreach (var r in rows)
                {
                    KSignal sig = null; if (r.OS("post_id") is string pid) snap?.Signals.TryGetValue(pid, out sig);
                    var pr = Priority((now - KT.Secs(r.S("published_at"))) / KT.Hour, r.OI("like_count"), r.S("body"), (sig?.Traction ?? 0) >= 70, counts[r.S("account_id") + "|" + r.S("author_name")] >= 3);
                    var p = KP.Parse(r.S("platform"));
                    string title = r.OS("p_title") is string pt && pt.Length > 0 ? pt : r.OS("p_caption")?.Split('\n')[0];
                    if (title?.Length > 80) title = title[..80];
                    bool answered = r.I("answered") == 1;
                    outI.Add(new KInboxItem { Key = "c:" + r.S("id"), Kind = "comment", RowId = r.S("id"), AccountId = r.S("account_id"), Platform = p, Handle = r.S("handle"), Author = r.S("author_name"), Body = r.S("body"),
                                              At = r.S("published_at"), PostId = r.OS("post_id"), PostTitle = title, Permalink = r.OS("permalink"), ExternalId = r.S("external_id"), Likes = r.OI("like_count"),
                                              Triage = answered ? "done" : r.S("triage"), Answered = answered, Question = pr.q, Mood = pr.mood, Priority = pr.score, Reasons = pr.reasons,
                                              CanReply = (p == KPlatform.VideoSite || p == KPlatform.PhotoApp) && r.S("link_kind") == "oauth" });
                }
            }
            if (kinds.Contains("dm"))
            {
                foreach (var r in db.Rows(@"SELECT m.*, a.platform, a.handle,
                      (SELECT COUNT(*) FROM message x WHERE x.account_id = m.account_id AND x.thread_id = m.thread_id AND x.from_owner = 0) AS incoming
                    FROM message m JOIN account a ON a.id = m.account_id
                    WHERE m.sent_at = (SELECT MAX(sent_at) FROM message z WHERE z.account_id = m.account_id AND z.thread_id = m.thread_id) AND m.sent_at >= ?", since))
                {
                    bool mine = r.I("from_owner") == 1;
                    var pr = Priority((now - KT.Secs(r.S("sent_at"))) / KT.Hour, null, r.S("body"), false, r.I("incoming") >= 6);
                    outI.Add(new KInboxItem { Key = "m:" + r.S("id"), Kind = "dm", RowId = r.S("id"), AccountId = r.S("account_id"), Platform = KP.Parse(r.S("platform")), Handle = r.S("handle"),
                                              Author = mine ? r.S("thread_label") : r.S("sender"), Body = mine ? "You: " + r.S("body") : r.S("body"), At = r.S("sent_at"), ExternalId = r.S("external_id"),
                                              ThreadId = r.S("thread_id"), Triage = mine ? "done" : r.S("triage"), Answered = mine, Question = pr.q, Mood = pr.mood, Priority = mine ? pr.score * 0.2 : pr.score, Reasons = pr.reasons });
                }
            }
            string text = (f.Text ?? "").Trim().ToLowerInvariant();
            var filtered = outI.Where(i => (f.Platforms.Count == 0 || f.Platforms.Contains(i.Platform.Key())) && (f.Triage == "all" || i.Triage == f.Triage) && (!f.Unanswered || !i.Answered) &&
                                           (!f.Questions || i.Question) && (!f.Unhappy || i.Mood < -0.3) && (text.Length == 0 || (i.Author + " " + i.Body + " " + i.PostTitle).ToLowerInvariant().Contains(text)));
            filtered = f.Sort switch
            {
                "newest" => filtered.OrderByDescending(i => i.At, StringComparer.Ordinal),
                "oldest" => filtered.OrderBy(i => i.At, StringComparer.Ordinal),
                "likes" => filtered.OrderByDescending(i => i.Likes ?? 0),
                _ => filtered.OrderByDescending(i => i.Priority),
            };
            return filtered.Take(1000).ToList();
        }

        public static int SetTriage(KDb db, IEnumerable<string> keys, string triage) =>
            db.Tx(() => keys.Sum(k => db.Run(k.StartsWith("c:") ? "UPDATE comment SET triage=? WHERE id=?" : "UPDATE message SET triage=? WHERE id=?", triage, k[2..])));

        public static List<KRow> Thread(KDb db, string account, string thread) => db.Rows("SELECT sender, from_owner, body, sent_at FROM message WHERE account_id=? AND thread_id=? ORDER BY sent_at", account, thread);

        // Saved filters are JSON, so they survive updates that add filter fields.
        public static List<(string id, string name, KInboxFilter spec)> SavedFilters(KDb db) =>
            db.Rows("SELECT id, name, spec FROM saved_filter WHERE scope='inbox' ORDER BY name").Select(r => { try { return (r.S("id"), r.S("name"), JsonSerializer.Deserialize<KInboxFilter>(r.S("spec"))); } catch { return (null, null, null); } }).Where(x => x.Item1 != null).ToList();
        public static void SaveFilter(KDb db, string name, KInboxFilter f) =>
            db.Run("INSERT INTO saved_filter (id, scope, name, spec, created_at) VALUES (?, 'inbox', ?, ?, ?) ON CONFLICT(scope, name) DO UPDATE SET spec=excluded.spec", "sf_inbox_" + name, name, JsonSerializer.Serialize(f), KT.Iso(DateTime.UtcNow));
        public static void DeleteFilter(KDb db, string id) => db.Run("DELETE FROM saved_filter WHERE id=?", id);
    }
}
