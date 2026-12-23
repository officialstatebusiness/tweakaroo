using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;

namespace Tweakaroo.Kristal
{
    // Read models behind the dashboard. "Gain" is growth between readings,
    // not a lifetime total. A post's first reading only counts as gain when
    // taken within two days of publishing; otherwise it's a baseline, so
    // connecting an old channel doesn't paint its whole history onto today.
    public sealed class KTotals { public long Views, Interactions; public int Posts, Comments; public long? FollowerDelta; public double? Ratio => Views > 0 ? (double)Interactions / Views : null; }
    public sealed class KPulseDay { public string Day; public Dictionary<KPlatform, long> ByPlatform = new(); public long Interactions; }
    public sealed class KMover { public string Id, Title, Handle, Kind, PublishedAt; public KPlatform Platform; public long Gained; public long? Views; }
    public sealed class KFresh { public string Id, Handle, LinkKind, Health, Note, LastData; public KPlatform Platform; public List<string> Sources = new(); }
    public sealed class KOverview { public KTotals Totals, Previous; public List<KPulseDay> Pulse; public List<KMover> Movers; public List<KFresh> Fresh; }

    public sealed class KPostRow
    {
        public string Id, AccountId, Handle, Kind, Title, Caption, Permalink, Thumbnail, PublishedAt, RootId, Source, CheckedAt;
        public KPlatform Platform; public double? DurationS; public long? Views, Likes, Comments, Shares, Saves, Gain48; public long EchoCount;
        public double? Ratio => Views > 0 ? (double)((Likes ?? 0) + (Comments ?? 0) + (Shares ?? 0) + (Saves ?? 0)) / Views.Value : null;
    }

    public sealed class KReading { public DateTime At; public long? Views; public long Interactions; }
    public sealed class KAudienceBlock { public string AccountId, Handle, Dimension, WindowStart, WindowEnd, ObservedAt, Source; public KPlatform Platform; public List<(string bucket, double share)> Slices = new(); }
    public sealed class KTrend { public List<(DateTime at, long followers, string source)> Followers = new(); public List<(string dim, List<string> windows, List<(string bucket, List<double?> shares)> series)> Dims = new(); }

    public static class KViews
    {
        sealed class Step { public string Post; public double At; public long Views, Inter; }

        static (List<Step>, Dictionary<string, KRow>) Steps(KDb db)
        {
            var meta = db.Rows("SELECT p.id, p.account_id, a.platform, a.handle, p.title, p.caption, p.kind, p.published_at FROM post p JOIN account a ON a.id=p.account_id").ToDictionary(r => r.S("id"));
            var outS = new List<Step>(); KRow prev = null;
            long Inter(KRow r) => r.I("likes") + r.I("comments") + r.I("shares") + r.I("saves");
            foreach (var r in db.Rows("SELECT post_id, observed_at, views, likes, comments, shares, saves FROM metric_reading ORDER BY post_id, observed_at"))
            {
                if (!meta.TryGetValue(r.S("post_id"), out var m)) continue;
                double at = KT.Secs(r.S("observed_at"));
                if (prev == null || prev.S("post_id") != r.S("post_id"))
                {
                    double pub = KT.Secs(m.S("published_at"));
                    if (at - pub <= 2 * KT.Day) outS.Add(new Step { Post = r.S("post_id"), At = pub, Views = r.I("views"), Inter = Inter(r) });
                }
                else outS.Add(new Step { Post = r.S("post_id"), At = at, Views = (r.OI("views") ?? prev.I("views")) - prev.I("views"), Inter = Inter(r) - Inter(prev) });
                prev = r;
            }
            return (outS, meta);
        }

        static KTotals Totals(KDb db, List<Step> st, Dictionary<string, KRow> meta, double from, double to)
        {
            var t = new KTotals();
            foreach (var s in st.Where(s => s.At >= from && s.At < to)) { t.Views += s.Views; t.Interactions += s.Inter; }
            t.Posts = meta.Values.Count(m => { double p = KT.Secs(m.S("published_at")); return p >= from && p < to; });
            foreach (var a in meta.Values.Select(m => m.S("account_id")).Distinct())
            {
                var start = db.One("SELECT followers FROM profile_reading WHERE account_id=? AND observed_at <= ? AND followers IS NOT NULL ORDER BY observed_at DESC LIMIT 1", a, KT.Iso(from))
                         ?? db.One("SELECT followers FROM profile_reading WHERE account_id=? AND observed_at >= ? AND followers IS NOT NULL ORDER BY observed_at ASC LIMIT 1", a, KT.Iso(from));
                var end = db.One("SELECT followers FROM profile_reading WHERE account_id=? AND observed_at <= ? AND followers IS NOT NULL ORDER BY observed_at DESC LIMIT 1", a, KT.Iso(to));
                if (start != null && end != null) t.FollowerDelta = (t.FollowerDelta ?? 0) + end.I("followers") - start.I("followers");
            }
            t.Comments = (int)(db.One("SELECT COUNT(*) n FROM engagement_event WHERE kind IN ('comment','reply') AND occurred_at >= ? AND occurred_at < ?", KT.Iso(from), KT.Iso(to))?.I("n") ?? 0);
            return t;
        }

        public static KOverview Overview(KDb db, int days, DateTime? nowArg = null)
        {
            var (st, meta) = Steps(db);
            double to = KT.Secs(nowArg ?? DateTime.UtcNow), from = to - days * KT.Day;
            var pulse = new Dictionary<string, KPulseDay>();
            for (double t = from; t <= to; t += KT.Day) { string k = KT.Iso(t)[..10]; pulse[k] = new KPulseDay { Day = k }; }
            foreach (var s in st.Where(s => s.At >= from && s.At < to))
            {
                string k = KT.Iso(s.At)[..10];
                if (!pulse.TryGetValue(k, out var d) || !meta.TryGetValue(s.Post, out var m)) continue;
                var p = KP.Parse(m.S("platform"));
                d.ByPlatform[p] = d.ByPlatform.GetValueOrDefault(p) + s.Views; d.Interactions += s.Inter;
            }
            var gained = st.Where(s => s.At >= to - 2 * KT.Day && s.At < to).GroupBy(s => s.Post).ToDictionary(g => g.Key, g => g.Sum(x => x.Views));
            var movers = gained.Where(kv => kv.Value > 0).OrderByDescending(kv => kv.Value).Take(8).Select(kv =>
            {
                var m = meta[kv.Key];
                string title = m.S("title").Length > 0 ? m.S("title") : m.S("caption").Split('\n')[0];
                return new KMover { Id = kv.Key, Title = title.Length == 0 ? "(untitled)" : title, Platform = KP.Parse(m.S("platform")), Handle = m.S("handle"), Kind = m.S("kind"), Gained = kv.Value,
                                    Views = db.One("SELECT views FROM metric_reading WHERE post_id=? ORDER BY observed_at DESC LIMIT 1", kv.Key)?.OI("views"), PublishedAt = m.S("published_at") };
            }).ToList();
            return new KOverview { Totals = Totals(db, st, meta, from, to), Previous = Totals(db, st, meta, from - days * KT.Day, from), Pulse = pulse.Values.OrderBy(d => d.Day, StringComparer.Ordinal).ToList(), Movers = movers, Fresh = Freshness(db) };
        }

        public static List<KFresh> Freshness(KDb db) => db.Rows("SELECT * FROM account ORDER BY platform, handle").Select(a => new KFresh
        {
            Id = a.S("id"), Platform = KP.Parse(a.S("platform")), Handle = a.S("handle"), LinkKind = a.S("link_kind"), Health = a.S("health"), Note = a.OS("health_note"),
            LastData = db.One(@"SELECT MAX(t) t FROM (SELECT MAX(m.observed_at) t FROM metric_reading m JOIN post p ON p.id=m.post_id WHERE p.account_id=?1
                                UNION ALL SELECT MAX(observed_at) FROM profile_reading WHERE account_id=?1 UNION ALL SELECT MAX(metrics_checked_at) FROM post WHERE account_id=?1)", a.S("id"))?.OS("t"),
            Sources = db.Rows("SELECT DISTINCT source FROM post WHERE account_id=?", a.S("id")).Select(r => r.S("source")).ToList(),
        }).ToList();

        const string PostSelect = @"SELECT p.id, p.account_id, a.platform, a.handle, p.kind, p.title, p.caption, p.permalink, p.thumbnail_url, p.published_at, p.duration_s, p.root_id,
              p.source, p.metrics_checked_at, m.views, m.likes, m.comments, m.shares, m.saves,
              (SELECT COUNT(*) FROM post e WHERE e.root_id = p.root_id AND e.id <> p.id) AS echo_count,
              (SELECT o.views FROM metric_reading o WHERE o.post_id = p.id AND o.observed_at <= ?1 ORDER BY o.observed_at DESC LIMIT 1) AS views48
            FROM post p JOIN account a ON a.id = p.account_id
            LEFT JOIN metric_reading m ON m.post_id = p.id AND m.observed_at = (SELECT MAX(observed_at) FROM metric_reading x WHERE x.post_id = p.id)";

        static KPostRow ToRow(KRow r, double now)
        {
            long? gain = null;
            if (r.OI("views") is long v) { if (r.OI("views48") is long v48) gain = v - v48; else if (now - KT.Secs(r.S("published_at")) <= 2 * KT.Day) gain = v; }
            string title = r.S("title").Length > 0 ? r.S("title") : r.S("caption").Split('\n')[0];
            if (title.Length > 120) title = title[..120];
            return new KPostRow { Id = r.S("id"), AccountId = r.S("account_id"), Platform = KP.Parse(r.S("platform")), Handle = r.S("handle"), Kind = r.S("kind"), Title = title.Length == 0 ? "(untitled)" : title,
                                  Caption = r.S("caption"), Permalink = r.OS("permalink"), Thumbnail = r.OS("thumbnail_url"), PublishedAt = r.S("published_at"), DurationS = r.OD("duration_s"),
                                  Views = r.OI("views"), Likes = r.OI("likes"), Comments = r.OI("comments"), Shares = r.OI("shares"), Saves = r.OI("saves"), Gain48 = gain, RootId = r.OS("root_id"),
                                  EchoCount = r.OS("root_id") == null ? 0 : r.I("echo_count"), Source = r.S("source"), CheckedAt = r.OS("metrics_checked_at") };
        }

        public static List<KPostRow> Posts(KDb db, KPlatform? platform = null, string kind = null, string text = "", int? days = null, DateTime? nowArg = null)
        {
            var now = nowArg ?? DateTime.UtcNow;
            var wh = new List<string>(); var args = new List<object> { KT.Iso(KT.Secs(now) - 2 * KT.Day) };
            if (platform.HasValue) { args.Add(platform.Value.Key()); wh.Add("a.platform = ?" + args.Count); }
            if (!string.IsNullOrEmpty(kind)) { args.Add(kind); wh.Add("p.kind = ?" + args.Count); }
            if (!string.IsNullOrWhiteSpace(text)) { args.Add("%" + text.Trim() + "%"); wh.Add($"(p.title LIKE ?{args.Count} OR p.caption LIKE ?{args.Count})"); }
            if (days.HasValue) { args.Add(KT.Iso(KT.Secs(now) - days.Value * KT.Day)); wh.Add("p.published_at >= ?" + args.Count); }
            string sql = PostSelect + (wh.Count > 0 ? " WHERE " + string.Join(" AND ", wh) : "") + " ORDER BY p.published_at DESC LIMIT 2000";
            return db.Rows(sql, args.ToArray()).Select(r => ToRow(r, KT.Secs(now))).ToList();
        }

        public static KPostRow Post(KDb db, string id) => db.Rows(PostSelect + " WHERE p.id = ?2", KT.Iso(KT.NowSecs - 2 * KT.Day), id).Select(r => ToRow(r, KT.NowSecs)).FirstOrDefault();
        public static List<KPostRow> Echoes(KDb db, KPostRow row) => row.RootId == null ? new() : db.Rows(PostSelect + " WHERE p.root_id = ?2 AND p.id <> ?3", KT.Iso(KT.NowSecs - 2 * KT.Day), row.RootId, row.Id).Select(r => ToRow(r, KT.NowSecs)).ToList();
        public static List<KReading> Readings(KDb db, string id) => db.Rows("SELECT observed_at, views, likes, comments, shares, saves FROM metric_reading WHERE post_id=? ORDER BY observed_at", id)
            .Select(r => new KReading { At = KT.Parse(r.S("observed_at")) ?? DateTime.UtcNow, Views = r.OI("views"), Interactions = r.I("likes") + r.I("comments") + r.I("shares") + r.I("saves") }).ToList();
        public static List<KRow> Comments(KDb db, string post) => db.Rows("SELECT id, author_name, body, published_at, like_count, by_owner FROM comment WHERE post_id=? ORDER BY published_at DESC LIMIT 30", post);

        public static List<KAudienceBlock> Audience(KDb db) => db.Rows(@"
            SELECT s.account_id, a.platform, a.handle, s.dimension, s.window_start, s.window_end, MAX(s.observed_at) observed_at, s.source
            FROM audience_slice s JOIN account a ON a.id = s.account_id
            WHERE s.window_end = (SELECT MAX(window_end) FROM audience_slice z WHERE z.account_id = s.account_id AND z.dimension = s.dimension)
            GROUP BY s.account_id, s.dimension, s.window_start, s.window_end ORDER BY a.platform, a.handle, s.dimension").Select(h => new KAudienceBlock
        {
            AccountId = h.S("account_id"), Platform = KP.Parse(h.S("platform")), Handle = h.S("handle"), Dimension = h.S("dimension"), WindowStart = h.S("window_start"), WindowEnd = h.S("window_end"),
            ObservedAt = h.S("observed_at"), Source = h.S("source"),
            Slices = db.Rows("SELECT bucket, share FROM audience_slice WHERE account_id=? AND dimension=? AND window_start=? AND window_end=? ORDER BY share DESC", h.S("account_id"), h.S("dimension"), h.S("window_start"), h.S("window_end"))
                       .Select(r => (r.S("bucket"), r.D("share"))).ToList(),
        }).ToList();

        // Each audience fetch or import is a dated window, so history builds on
        // its own. A trend is one group's share across windows, thinned to 12.
        public static KTrend Trend(KDb db, string account)
        {
            static List<T> Thin<T>(List<T> xs, int max) => xs.Count <= max ? xs : Enumerable.Range(0, max).Select(i => xs[(int)Math.Round(i * (xs.Count - 1) / (double)(max - 1))]).ToList();
            var t = new KTrend();
            t.Followers = Thin(db.Rows("SELECT substr(observed_at,1,10) d, MAX(observed_at) at, followers, source FROM profile_reading WHERE account_id=? AND followers IS NOT NULL GROUP BY d ORDER BY d", account)
                                 .Select(r => (KT.Parse(r.S("at")) ?? DateTime.UtcNow, r.I("followers"), r.S("source"))).ToList(), 180);
            foreach (var dim in db.Rows("SELECT DISTINCT dimension FROM audience_slice WHERE account_id=? AND dimension NOT IN ('age_gender','hour','city')", account).Select(r => r.S("dimension")))
            {
                var wins = Thin(db.Rows("SELECT window_start, window_end FROM audience_slice WHERE account_id=? AND dimension=? GROUP BY window_start, window_end ORDER BY window_end", account, dim), 12);
                var maps = wins.Select(w => db.Rows("SELECT bucket, share FROM audience_slice WHERE account_id=? AND dimension=? AND window_start=? AND window_end=?", account, dim, w.S("window_start"), w.S("window_end"))
                                              .ToDictionary(r => r.S("bucket"), r => r.D("share"))).ToList();
                var latest = maps.LastOrDefault() ?? new();
                var buckets = latest.OrderByDescending(kv => kv.Value).Take(6).Select(kv => kv.Key).ToList();
                t.Dims.Add((dim, wins.Select(w => w.S("window_end")).ToList(), buckets.Select(b => (b, maps.Select(m => m.TryGetValue(b, out var v) ? v : (double?)null).ToList())).ToList()));
            }
            return t;
        }

        // Full export: every table as JSON Lines plus a flat posts CSV.
        // Credentials never leave the vault.
        public static string Export(KDb db, string dir)
        {
            string folder = Path.Combine(dir, "kristal-export-" + KT.Iso(DateTime.UtcNow)[..19].Replace(":", "-"));
            Directory.CreateDirectory(folder);
            var counts = new Dictionary<string, int>();
            foreach (var t in new[] { "account", "content_root", "post", "metric_reading", "profile_reading", "comment", "follower", "audience_slice", "engagement_event", "sync_run", "import_batch", "draft", "draft_media", "draft_variant", "saved_filter", "message" })
            {
                var rows = db.Rows("SELECT * FROM " + t);
                foreach (var r in rows) r.Remove("vault_ref");
                File.WriteAllLines(Path.Combine(folder, t + ".jsonl"), rows.Select(r => JsonSerializer.Serialize(r)));
                counts[t] = rows.Count;
            }
            string Cell(object v) { string s = v == null ? "" : Convert.ToString(v, System.Globalization.CultureInfo.InvariantCulture); return s.IndexOfAny(new[] { ',', '"', '\n', '\r' }) >= 0 ? "\"" + s.Replace("\"", "\"\"") + "\"" : s; }
            var csv = new List<string> { "platform,handle,kind,title,published_at,permalink,views,likes,comments,shares,saves,interaction_ratio,echo_group,source" };
            foreach (var p in Posts(db)) csv.Add(string.Join(",", new object[] { p.Platform.Key(), p.Handle, p.Kind, p.Title, p.PublishedAt, p.Permalink, p.Views, p.Likes, p.Comments, p.Shares, p.Saves, p.Ratio?.ToString("0.0000", System.Globalization.CultureInfo.InvariantCulture), p.RootId, p.Source }.Select(Cell)));
            File.WriteAllText(Path.Combine(folder, "posts_flat.csv"), string.Join("\r\n", csv));
            File.WriteAllText(Path.Combine(folder, "manifest.json"), JsonSerializer.Serialize(new { app = "Tweakaroo · Kristal Command", exportedAt = KT.Iso(DateTime.UtcNow), counts }, new JsonSerializerOptions { WriteIndented = true }));
            return folder;
        }
    }
}
