using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace Tweakaroo.Kristal
{
    // Everything here runs locally and is deterministic: no model, no network.
    // Every score is relative to the account's own history.

    // A small lexicon meant to notice a comment stream changing tone, not to
    // judge one comment. A negator flips the next three words, an intensifier
    // boosts the next one, and the sum is squashed into -1...1.
    public static class KTone
    {
        static readonly Dictionary<string, double> Pos = Lex("love 2 loved 2 loving 2 amazing 2 awesome 2 great 1.5 good 1 nice 1 beautiful 2 perfect 2 best 1.5 thanks 1.5 thank 1.5 helpful 2 helped 1.5 useful 1.5 brilliant 2 excellent 2 cool 1 wow 1.5 fun 1 favorite 1.5 favourite 1.5 incredible 2 inspiring 2 saved 1 works 1 worked 1 easy 1 clear 1 fantastic 2 legend 1.5 gorgeous 2 obsessed 1.5 wholesome 1.5 underrated 1 recommend 1.5 glad 1 happy 1.5 enjoy 1.5 enjoyed 1.5");
        static readonly Dictionary<string, double> Neg = Lex("hate -2 hated -2 bad -1.5 terrible -2 awful -2 worst -2 boring -1.5 useless -2 fake -2 scam -2.5 clickbait -2 wrong -1.5 annoying -1.5 cringe -1.5 disappointed -2 disappointing -2 waste -2 stupid -2 trash -2 ugly -1.5 broke -1.5 broken -1.5 unfollow -2 unfollowed -2 misleading -2 lies -2 lied -2 poor -1.5 ruined -2 sad -1 confusing -1.5 confused -1 problem -1 issue -1 refund -1.5 dangerous -2 mess -1.5 overpriced -1.5 meh -1");
        static readonly HashSet<string> Negators = new("not no never dont isnt wasnt didnt cant wont nothing hardly".Split(' '));
        static readonly HashSet<string> Boost = new("very so really super extremely totally absolutely".Split(' '));
        static readonly Regex Word = new("[a-z']+", RegexOptions.Compiled);
        static Dictionary<string, double> Lex(string s) { var p = s.Split(' '); var d = new Dictionary<string, double>(); for (int i = 0; i + 1 < p.Length; i += 2) d[p[i]] = double.Parse(p[i + 1], CultureInfo.InvariantCulture); return d; }

        public static double Score(string text)
        {
            string lower = (text ?? "").ToLowerInvariant().Replace('\u2019', '\'');
            double sum = 0, mult = 1; int flip = 0;
            foreach (Match m in Word.Matches(lower))
            {
                string w = m.Value.Replace("'", "");
                if (Negators.Contains(w)) { flip = 3; continue; }
                if (Boost.Contains(w)) { mult = 1.5; continue; }
                double v = Pos.TryGetValue(w, out var a) ? a : Neg.TryGetValue(w, out var b) ? b : 0;
                if (v != 0) sum += (flip > 0 ? -0.7 : 1) * v * mult;
                mult = 1;
                if (flip > 0) flip--;
            }
            foreach (var e in new[] { "❤", "😍", "🥰", "😊", "👏", "🙌", "💯", "🔥", "✨", "😂", "🤩", "👍", "💕", "😁" }) if (lower.Contains(e)) sum += 1;
            foreach (var e in new[] { "😡", "🤬", "👎", "🤮", "😒", "🙄", "😤", "😞", "💔" }) if (lower.Contains(e)) sum -= 1.5;
            if ((text ?? "").Contains("!!") && sum != 0) sum *= 1.2;
            return Math.Tanh(sum / 2.5);
        }

        public static bool IsQuestion(string t) => (t ?? "").Contains('?') || Regex.IsMatch((t ?? "").Trim(), @"^(?i)(how|what|where|which|why|when|can|could|do|does|is|are|will|would)\b");
    }

    public sealed class KSignal
    {
        public string PostId, AccountId, Handle, Kind, Title, Caption, PublishedAt, RootId;
        public KPlatform Platform;
        public double? DurationS, Depth, Lift, DepthLift, Velocity, Accel;
        public double AgeH;
        public long? Views, Interactions;
        public int? Traction;
        public string Name { get { if (Title.Length > 0) return Title; var l = Caption.Split('\n')[0]; return l.Length == 0 ? "(untitled)" : l.Length > 80 ? l[..80] : l; } }
    }

    public struct KPt { public double T; public long? Views, Likes, Comments, Shares, Saves; }

    // One in-memory snapshot of posts and readings feeds every intelligence
    // view; it's rebuilt only after data changes.
    public sealed class KSnapshot
    {
        public readonly double Now;
        public readonly Dictionary<string, KSignal> Signals = new();
        public readonly Dictionary<string, List<KPt>> Readings = new();

        // lift = views now ÷ this account's typical views at the same age (median
        // at fixed age checkpoints, log-interpolated; an age cohort when history is
        // thin), re-centred so the median post is ×1.0. depth = weighted
        // interactions per view (like 1, comment 3, share 4, save 3). traction =
        // 100·σ(1.6·(0.6·log₂lift + 0.25·log₂depthLift + 0.15·log₂accel)), with
        // momentum only counting in a post's first two weeks.
        public KSnapshot(KDb db, DateTime? now = null)
        {
            Now = KT.Secs(now ?? DateTime.UtcNow);
            var posts = db.Rows("SELECT p.id, p.account_id, a.platform, a.handle, p.kind, p.title, p.caption, p.published_at, p.duration_s, p.root_id FROM post p JOIN account a ON a.id=p.account_id");
            foreach (var r in db.Rows("SELECT post_id, observed_at, views, likes, comments, shares, saves FROM metric_reading ORDER BY post_id, observed_at"))
            {
                if (!Readings.TryGetValue(r.S("post_id"), out var l)) Readings[r.S("post_id")] = l = new();
                l.Add(new KPt { T = KT.Secs(r.S("observed_at")), Views = r.OI("views"), Likes = r.OI("likes"), Comments = r.OI("comments"), Shares = r.OI("shares"), Saves = r.OI("saves") });
            }
            double[] cps = new double[] { 3, 6, 12, 24, 48, 72, 168, 336, 720, 2160 }.Select(h => h * KT.Hour).ToArray();
            double Clamp(double? x) => x is double v && v > 0 ? Math.Max(-3, Math.Min(3, Math.Log2(v))) : 0;
            foreach (var list in posts.GroupBy(p => p.S("account_id")).Select(g => g.ToList()))
            {
                var curve = new List<(double age, double v)>();
                foreach (var cp in cps)
                {
                    var vals = list.Select(p => ViewsAt(Readings.GetValueOrDefault(p.S("id")) ?? new(), KT.Secs(p.S("published_at")), KT.Secs(p.S("published_at")) + cp)).Where(v => v.HasValue).Select(v => v.Value).ToList();
                    if (vals.Count >= 3 && KFmt.Median(vals) is double m && m > 0) curve.Add((cp, m));
                }
                var cohort = new List<(double age, double v)>();
                foreach (var p in list) { var last = (Readings.GetValueOrDefault(p.S("id")) ?? new()).LastOrDefault(x => x.Views.HasValue); if (last.Views.HasValue) cohort.Add((Math.Max(KT.Hour, last.T - KT.Secs(p.S("published_at"))), last.Views.Value)); }
                double? Baseline(double age, double? own)
                {
                    if (curve.Count >= 2)
                    {
                        if (age <= curve[0].age) return curve[0].v * Math.Max(age, KT.Hour) / curve[0].age;
                        if (age >= curve[^1].age) return curve[^1].v;
                        for (int i = 0; i < curve.Count - 1; i++)
                            if (age >= curve[i].age && age <= curve[i + 1].age)
                            {
                                double f = Math.Log(age / curve[i].age) / Math.Log(curve[i + 1].age / curve[i].age);
                                return Math.Exp(Math.Log(Math.Max(curve[i].v, 1)) + f * (Math.Log(Math.Max(curve[i + 1].v, 1)) - Math.Log(Math.Max(curve[i].v, 1))));
                            }
                    }
                    var peers = cohort.Where(c => c.age >= age / 2 && c.age <= age * 2).Select(c => c.v).ToList();
                    if (own.HasValue) { int i = peers.IndexOf(own.Value); if (i >= 0) peers.RemoveAt(i); }
                    return peers.Count >= 3 ? KFmt.Median(peers) : null;
                }
                var part = new List<KSignal>(); var depths = new List<double>();
                foreach (var p in list)
                {
                    var pts = (Readings.GetValueOrDefault(p.S("id")) ?? new()).Where(x => x.Views.HasValue).ToList();
                    double pub = KT.Secs(p.S("published_at"));
                    KPt? last = pts.Count > 0 ? pts[^1] : null;
                    long? views = last?.Views;
                    long? inter = last.HasValue ? (last.Value.Likes ?? 0) + (last.Value.Comments ?? 0) + (last.Value.Shares ?? 0) + (last.Value.Saves ?? 0) : null;
                    double? depth = null;
                    if (last.HasValue && views >= 50) { var l = last.Value; depth = (double)((l.Likes ?? 0) + 3 * (l.Comments ?? 0) + 4 * (l.Shares ?? 0) + 3 * (l.Saves ?? 0)) / views.Value; depths.Add(depth.Value); }
                    double? baseV = last.HasValue ? Baseline(Math.Max(KT.Hour, last.Value.T - pub), views) : null;
                    double? vel = null, acc = null;
                    if (pts.Count >= 2)
                    {
                        var L = pts[^1]; int i = pts.Count - 2;
                        while (i >= 0 && L.T - pts[i].T < 1800) i--;
                        if (i >= 0)
                        {
                            vel = (L.Views.Value - pts[i].Views.Value) / ((L.T - pts[i].T) / KT.Hour);
                            int j = i - 1;
                            while (j >= 0 && pts[i].T - pts[j].T < 1800) j--;
                            double? prior = j >= 0 ? (pts[i].Views.Value - pts[j].Views.Value) / ((pts[i].T - pts[j].T) / KT.Hour)
                                : pts[i].T - pub <= 2 * KT.Day ? pts[i].Views.Value / Math.Max(1, (pts[i].T - pub) / KT.Hour) : null;
                            if (prior > 0) acc = vel / prior;
                        }
                    }
                    part.Add(new KSignal { PostId = p.S("id"), AccountId = p.S("account_id"), Platform = KP.Parse(p.S("platform")), Handle = p.S("handle"), Kind = p.S("kind"), Title = p.S("title"),
                                           Caption = p.S("caption"), PublishedAt = p.S("published_at"), DurationS = p.OD("duration_s"), RootId = p.OS("root_id"), AgeH = (Now - pub) / KT.Hour,
                                           Views = views, Interactions = inter, Depth = depth, Lift = views.HasValue && baseV > 0 ? views.Value / baseV.Value : null, Velocity = vel, Accel = acc });
                }
                double? medDepth = KFmt.Median(depths);
                if (KFmt.Median(part.Where(s => s.Lift > 0).Select(s => s.Lift.Value)) is double medLift && medLift > 0) foreach (var s in part) if (s.Lift.HasValue) s.Lift /= medLift;
                foreach (var s in part)
                {
                    s.DepthLift = s.Depth.HasValue && medDepth > 0 ? s.Depth / medDepth : null;
                    if (s.Lift.HasValue)
                    {
                        double momentum = s.AgeH < 14 * 24 ? Clamp(s.Accel) : 0;
                        double z = 0.6 * Clamp(s.Lift) + 0.25 * Clamp(s.DepthLift) + 0.15 * momentum;
                        s.Traction = (int)Math.Round(100 / (1 + Math.Exp(-1.6 * z)), MidpointRounding.AwayFromZero);
                    }
                    Signals[s.PostId] = s;
                }
            }
        }

        public static double? ViewsAt(List<KPt> pts, double pub, double t)
        {
            var v = pts.Where(p => p.Views.HasValue).ToList();
            if (v.Count == 0 || t > v[^1].T) return null;
            if (t < v[0].T) { if (v[0].T - pub > 2 * KT.Day || t < pub) return null; return v[0].Views.Value * (t - pub) / Math.Max(1, v[0].T - pub); }
            for (int i = 0; i < v.Count - 1; i++)
                if (t >= v[i].T && t <= v[i + 1].T) { double f = (t - v[i].T) / Math.Max(1, v[i + 1].T - v[i].T); return v[i].Views.Value + f * (v[i + 1].Views.Value - v[i].Views.Value); }
            return v[^1].Views;
        }
    }

    public sealed class KAlert { public string Id, Kind, At, AccountId, Handle, PostId, Title, Detail; public int Severity; }

    // Judged against each thing's own past with median and median absolute
    // deviation, so one earlier spike can't hide the next.
    public static class KAnomalies
    {
        static (double med, double mad) Mad(IEnumerable<double> xs) { var l = xs.ToList(); double m = KFmt.Median(l) ?? 0; return (m, KFmt.Median(l.Select(x => Math.Abs(x - m))) ?? 0); }

        public static List<KAlert> Detect(KDb db, KSnapshot s)
        {
            var outA = new List<KAlert>();
            double since = s.Now - 14 * KT.Day;
            foreach (var sig in s.Signals.Values)
            {
                var pts = (s.Readings.GetValueOrDefault(sig.PostId) ?? new()).Where(p => p.Views.HasValue).ToList();
                double pub = KT.Secs(sig.PublishedAt);
                var steps = new List<(double t, double rate, long dv, long dl, long dc, double dt)>();
                for (int i = 1; i < pts.Count; i++)
                {
                    int j = i - 1;
                    while (j >= 0 && pts[i].T - pts[j].T < 1800) j--;
                    if (j < 0) continue;
                    double dt = (pts[i].T - pts[j].T) / KT.Hour; long dv = pts[i].Views.Value - pts[j].Views.Value;
                    steps.Add((pts[i].T, dv / dt, dv, (pts[i].Likes ?? 0) - (pts[j].Likes ?? 0), (pts[i].Comments ?? 0) - (pts[j].Comments ?? 0), dt));
                }
                if (steps.Count < 3 || steps[^1].t < since) continue;
                var latest = steps[^1];
                var hist = steps.Take(steps.Count - 1).Where(x => x.t - pub > 2 * KT.Day).ToList();
                if (latest.t - pub > 2 * KT.Day && hist.Count >= 2)
                {
                    var (m, d) = Mad(hist.Select(x => x.rate));
                    double bar = Math.Max(Math.Max(m * 3, m + 6 * d), 20);
                    if (latest.rate > bar && latest.dv >= 200)
                        outA.Add(new KAlert { Id = "sw:" + sig.PostId, Kind = "second_wind", Severity = latest.rate > bar * 3 ? 3 : 2, At = KT.Iso(latest.t), AccountId = sig.AccountId, Handle = sig.Handle, PostId = sig.PostId,
                                              Title = "Second wind: " + sig.Name, Detail = $"{(int)latest.rate} views/h now vs a usual {(int)m}/h for this post ({(int)(sig.AgeH / 24)} days old)." });
                }
                var last = pts[^1];
                if (last.Views > 0)
                {
                    double life = (double)(last.Likes ?? 0) / last.Views.Value;
                    double stepRate = latest.dv > 0 ? (double)latest.dl / latest.dv : double.PositiveInfinity;
                    if (life > 0 && latest.dl >= 30 && stepRate > life * 4)
                        outA.Add(new KAlert { Id = "ls:" + sig.PostId, Kind = "like_spike", Severity = stepRate > life * 10 ? 3 : 2, At = KT.Iso(latest.t), AccountId = sig.AccountId, Handle = sig.Handle, PostId = sig.PostId,
                                              Title = "Likes outpacing views: " + sig.Name,
                                              Detail = $"+{latest.dl} likes on +{Math.Max(0, latest.dv)} views in {(int)latest.dt} h. Normal for this post is {(life * 100).ToString("0.0", CultureInfo.InvariantCulture)} likes per 100 views. Could be bought or bot likes." });
                }
                var cHist = hist.Select(x => x.dc / x.dt).ToList();
                if (cHist.Count >= 2 && latest.dc >= 15)
                {
                    var (m, d) = Mad(cHist);
                    if (latest.dc / latest.dt > Math.Max(Math.Max(m * 4, m + 6 * d), 2))
                        outA.Add(new KAlert { Id = "cb:" + sig.PostId, Kind = "comment_burst", Severity = 1, At = KT.Iso(latest.t), AccountId = sig.AccountId, Handle = sig.Handle, PostId = sig.PostId,
                                              Title = "Comment burst: " + sig.Name, Detail = $"+{latest.dc} comments in {(int)latest.dt} h, well above this post's usual pace." });
                }
            }
            long ViewsGained(string acc, double t0, double t1)
            {
                long g = 0;
                foreach (var sig in s.Signals.Values.Where(x => x.AccountId == acc))
                {
                    var pts = (s.Readings.GetValueOrDefault(sig.PostId) ?? new()).Where(p => p.Views.HasValue).ToList();
                    var after = pts.LastOrDefault(p => p.T <= t1); if (!after.Views.HasValue) continue;
                    var before = pts.LastOrDefault(p => p.T <= t0);
                    g += after.Views.Value - (before.Views ?? (KT.Secs(sig.PublishedAt) >= t0 ? 0 : after.Views.Value));
                }
                return g;
            }
            var accounts = db.Rows("SELECT id, handle FROM account");
            foreach (var a in accounts)
            {
                var rows = db.Rows("SELECT observed_at, followers FROM profile_reading WHERE account_id=? AND followers IS NOT NULL ORDER BY observed_at", a.S("id")).Select(r => (t: KT.Secs(r.S("observed_at")), f: r.I("followers"))).ToList();
                var daily = new List<(double t, double d, double dt)>();
                for (int i = 1; i < rows.Count; i++) { double dt = (rows[i].t - rows[i - 1].t) / KT.Day; if (dt >= 0.5) daily.Add((rows[i].t, (rows[i].f - rows[i - 1].f) / dt, dt)); }
                if (daily.Count < 8) continue;
                var (m, d) = Mad(daily.Take(daily.Count - 1).Select(x => x.d));
                long totalV = ViewsGained(a.S("id"), rows[0].t, rows[^1].t);
                double? typical = totalV > 0 ? (double)(rows[^1].f - rows[0].f) / totalV : null;
                foreach (var day in daily.Where(x => x.t >= since && x.d > m + Math.Max(Math.Max(6 * d, Math.Abs(m) * 2), 10)))
                {
                    long v = ViewsGained(a.S("id"), day.t - day.dt * KT.Day, day.t);
                    double per = v > 0 ? day.d * day.dt / v : double.PositiveInfinity;
                    bool thin = typical.HasValue && per > typical.Value * 4;
                    outA.Add(new KAlert { Id = "fj:" + a.S("id") + ":" + day.t, Kind = "follower_jump", Severity = thin ? 3 : 1, At = KT.Iso(day.t), AccountId = a.S("id"), Handle = a.S("handle"),
                                          Title = thin ? "Follower jump without matching views: " + a.S("handle") : "Follower jump: " + a.S("handle"),
                                          Detail = $"+{(int)(day.d * day.dt)} followers in a day vs a usual {(int)m}/day." + (thin ? $" Only {v} new views in that time, so many of these may be low-quality or automated follows." : " Views rose with it, so it looks organic.") });
                }
            }
            var cmts = db.Rows("SELECT account_id, body, published_at FROM comment WHERE by_owner=0 AND published_at >= ?", KT.Iso(s.Now - 35 * KT.Day));
            foreach (var a in accounts)
            {
                var mine = cmts.Where(c => c.S("account_id") == a.S("id")).ToList();
                var recent = mine.Where(c => KT.Secs(c.S("published_at")) >= s.Now - 7 * KT.Day).Select(c => (body: c.S("body"), v: KTone.Score(c.S("body")))).ToList();
                var before = mine.Where(c => KT.Secs(c.S("published_at")) < s.Now - 7 * KT.Day).Select(c => KTone.Score(c.S("body"))).ToList();
                if (recent.Count < 8 || before.Count < 8) continue;
                double mR = recent.Average(x => x.v), mB = before.Average();
                if (Math.Abs(mR - mB) < 0.25) continue;
                bool worse = mR < mB;
                string ex = string.Join(" ", recent.Where(x => worse ? x.v < -0.2 : x.v > 0.2).Take(2).Select(x => "“" + (x.body.Length > 70 ? x.body[..70] : x.body) + "”"));
                outA.Add(new KAlert { Id = "ts:" + a.S("id"), Kind = "tone_shift", Severity = worse ? 2 : 1, At = KT.Iso(s.Now), AccountId = a.S("id"), Handle = a.S("handle"),
                                      Title = "Comment tone turned more " + (worse ? "negative" : "positive") + ": " + a.S("handle"),
                                      Detail = string.Format(CultureInfo.InvariantCulture, "Average tone {0:0.00} over the last 7 days vs {1:0.00} before (scale −1 to +1, {2} recent comments). ", mR, mB, recent.Count) + ex });
            }
            return outA.OrderByDescending(x => x.Severity).ThenByDescending(x => x.At, StringComparer.Ordinal).ToList();
        }
    }

    // Performance map: readable facets instead of opaque clusters. Each group
    // scores the mean log-lift of its posts with a prior worth three typical
    // posts, so a couple of lucky posts can't make a category look golden.
    public sealed class KBucket { public string Bucket; public int N; public double Lift; public double? DepthLift; public List<string> Examples = new(); }
    public sealed class KFacet { public string Key, Label; public List<KBucket> Buckets = new(); }

    public static class KFacets
    {
        public static readonly (int lo, int hi, string name)[] Bands = { (0, 6, "Night 00–06"), (6, 10, "Morning 06–10"), (10, 14, "Midday 10–14"), (14, 18, "Afternoon 14–18"), (18, 22, "Evening 18–22"), (22, 24, "Late 22–24") };
        public static readonly string[] Weekdays = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" };
        public static readonly Dictionary<string, string> WeekdayNames = new() { ["Sun"] = "Sunday", ["Mon"] = "Monday", ["Tue"] = "Tuesday", ["Wed"] = "Wednesday", ["Thu"] = "Thursday", ["Fri"] = "Friday", ["Sat"] = "Saturday" };
        static readonly Regex TagRx = new(@"#[\p{L}\p{N}_]+", RegexOptions.Compiled);

        static DateTime Local(string iso) => (KT.Parse(iso) ?? DateTime.UtcNow).ToLocalTime();
        public static string Band(string iso) { int h = Local(iso).Hour; return Bands.First(b => h >= b.lo && h < b.hi).name; }
        public static string Weekday(string iso) => Weekdays[(int)Local(iso).DayOfWeek];
        public static int Tags(string t) => TagRx.Matches(t ?? "").Count;
        public static string Length(double? s) => s == null ? null : s <= 15 ? "≤15 s" : s <= 30 ? "16–30 s" : s <= 60 ? "31–60 s" : s <= 180 ? "1–3 min" : s <= 600 ? "3–10 min" : "10 min+";

        static (double lift, double? depth) Score(List<KSignal> g)
        {
            var logs = g.Select(x => Math.Max(-4, Math.Min(4, Math.Log2(x.Lift.Value)))).ToList();
            var d = g.Where(x => x.DepthLift.HasValue).Select(x => Math.Log2(Math.Max(0.01, x.DepthLift.Value))).ToList();
            return (Math.Pow(2, logs.Sum() / (g.Count + 3)), d.Count == 0 ? null : Math.Pow(2, d.Sum() / (d.Count + 3)));
        }

        static KBucket Make(string name, List<KSignal> g) { var (l, d) = Score(g); return new KBucket { Bucket = name, N = g.Count, Lift = l, DepthLift = d, Examples = g.OrderByDescending(x => x.Lift).Take(2).Select(x => x.Name).ToList() }; }

        public static List<KFacet> Map(KSnapshot s, string account = null)
        {
            var pool = s.Signals.Values.Where(x => x.Lift > 0 && (account == null || x.AccountId == account)).ToList();
            KFacet Facet(string key, string label, string[] order, Func<KSignal, string> pick)
            {
                var b = pool.Select(p => (k: pick(p), p)).Where(x => x.k != null).GroupBy(x => x.k).Select(g => Make(g.Key, g.Select(x => x.p).ToList())).ToList();
                b = order != null ? b.OrderBy(x => Array.IndexOf(order, x.Bucket) is int i && i >= 0 ? i : 99).ToList() : b.OrderByDescending(x => x.Lift).ToList();
                return new KFacet { Key = key, Label = label, Buckets = b };
            }
            // Topic words: shared by 3+ posts, excluding each account's template
            // words (in over 30 % of its posts); words always found together merge.
            var per = new Dictionary<string, (int n, Dictionary<string, int> f)>();
            foreach (var p in pool) { if (!per.TryGetValue(p.AccountId, out var e)) e = (0, new()); e.n++; foreach (var w in KEcho.Words(p.Title, p.Caption).Distinct()) e.f[w] = e.f.GetValueOrDefault(w) + 1; per[p.AccountId] = e; }
            var template = new HashSet<string>();
            foreach (var e in per.Values.Where(e => e.n >= 6)) foreach (var kv in e.f.Where(kv => (double)kv.Value / e.n > 0.3)) template.Add(kv.Key);
            var wordPosts = new Dictionary<string, List<KSignal>>();
            foreach (var p in pool) foreach (var w in KEcho.Words(p.Title, p.Caption).Distinct().Where(w => !template.Contains(w))) { if (!wordPosts.TryGetValue(w, out var l)) wordPosts[w] = l = new(); l.Add(p); }
            var merged = new Dictionary<string, (List<string> words, List<KSignal> g)>();
            foreach (var kv in wordPosts.OrderBy(k => k.Key, StringComparer.Ordinal).Where(k => k.Value.Count >= 3 && k.Value.Count <= pool.Count * 0.35))
            {
                string key = string.Join(",", kv.Value.Select(x => x.PostId).OrderBy(x => x, StringComparer.Ordinal));
                if (merged.TryGetValue(key, out var m)) m.words.Add(kv.Key); else merged[key] = (new List<string> { kv.Key }, kv.Value);
            }
            var topics = merged.Values.Select(m => Make(string.Join(" · ", m.words.Take(3)), m.g)).OrderByDescending(b => Math.Abs(Math.Log2(b.Lift))).Take(10).OrderByDescending(b => b.Lift).ToList();
            return new List<KFacet>
            {
                Facet("format", "Format", null, x => x.Kind),
                Facet("length", "Length", new[] { "≤15 s", "16–30 s", "31–60 s", "1–3 min", "3–10 min", "10 min+" }, x => Length(x.DurationS)),
                Facet("time", "Posting time (local)", Bands.Select(b => b.name).ToArray(), x => Band(x.PublishedAt)),
                Facet("weekday", "Weekday", Weekdays, x => Weekday(x.PublishedAt)),
                Facet("caption", "Caption length", new[] { "≤50 chars", "51–150 chars", "151–400 chars", "400+ chars" }, x => { int n = (x.Caption.Length > 0 ? x.Caption : x.Title).Length; return n <= 50 ? "≤50 chars" : n <= 150 ? "51–150 chars" : n <= 400 ? "151–400 chars" : "400+ chars"; }),
                Facet("hashtags", "Hashtags", new[] { "none", "1–3", "4–8", "9+" }, x => { int n = Tags(x.Title + " " + x.Caption); return n == 0 ? "none" : n <= 3 ? "1–3" : n <= 8 ? "4–8" : "9+"; }),
                new KFacet { Key = "topic", Label = "Topic words", Buckets = topics },
            }.Where(f => f.Buckets.Count > 0).ToList();
        }
    }

    public sealed class KSuggestion { public string Id, Kind, Title, Detail, PostId; public double Strength; }

    // Suggested actions, generated only from the user's own history.
    public static class KSuggest
    {
        static string F(double v) => KFmt.F2(v);

        public static double? Activity(KDb db, string acc, string band)
        {
            var hours = db.Rows("SELECT bucket, share FROM audience_slice WHERE account_id=?1 AND dimension='hour' AND window_end=(SELECT MAX(window_end) FROM audience_slice WHERE account_id=?1 AND dimension='hour')", acc);
            var b = KFacets.Bands.FirstOrDefault(x => x.name == band);
            if (hours.Count == 0 || b.name == null) return null;
            double share = hours.Where(h => int.TryParse(h.S("bucket"), out var hr) && hr >= b.lo && hr < b.hi).Sum(h => h.D("share"));
            return share / ((b.hi - b.lo) / 24.0);
        }

        public static List<KSuggestion> Make(KDb db, KSnapshot s)
        {
            var outS = new List<KSuggestion>();
            var accounts = db.Rows("SELECT id, platform, handle FROM account");
            foreach (var a in accounts.Where(a => s.Signals.Values.Count(x => x.AccountId == a.S("id") && x.Lift.HasValue) >= 8))
            {
                var map = KFacets.Map(s, a.S("id"));
                List<KBucket> Get(string f) => map.FirstOrDefault(m => m.Key == f)?.Buckets ?? new();
                var times = Get("time").Where(b => b.N >= 3).Select(b => { var act = Activity(db, a.S("id"), b.Bucket); return (b, act, score: Math.Log2(b.Lift) + (act.HasValue ? 0.5 * Math.Log2(act.Value) : 0)); }).OrderByDescending(x => x.score).ToList();
                var days = Get("weekday").Where(b => b.N >= 3).OrderByDescending(b => b.Lift).ToList();
                if (times.Count >= 2 && times[0].score > 0.15)
                {
                    var t = times[0]; var day = days.FirstOrDefault(d => d.Lift > 1.1);
                    string window = t.b.Bucket.Split(' ').Last();
                    outS.Add(new KSuggestion { Id = "time:" + a.S("id"), Kind = "timing", Strength = t.score,
                        Title = a.S("handle") + ": post " + (day != null ? "on " + KFacets.WeekdayNames[day.Bucket] + "s, " : "") + t.b.Bucket.ToLowerInvariant(),
                        Detail = $"Posts published {window} reached ×{F(t.b.Lift)} your usual views ({t.b.N} posts)" +
                                 (t.act.HasValue ? $", and your audience is {(t.act >= 1 ? t.act.Value.ToString("0.0", CultureInfo.InvariantCulture) + "× more" : "less")} active then than average" : "") +
                                 (day != null ? $". {KFacets.WeekdayNames[day.Bucket]} posts: ×{F(day.Lift)} ({day.N})." : ".") + $" Weakest window: {times[^1].b.Bucket} (×{F(times[^1].b.Lift)})." });
                }
                foreach (var (f, label) in new[] { ("format", "posts"), ("length", "clips") })
                {
                    var bs = Get(f).Where(b => b.N >= 3).OrderByDescending(b => b.Lift).ToList();
                    if (bs.Count < 2 || bs[0].Lift < 1.1 || bs[0].Lift / bs[^1].Lift < 1.3) continue;
                    outS.Add(new KSuggestion { Id = f + ":" + a.S("id"), Kind = "format", Strength = Math.Log2(bs[0].Lift / bs[^1].Lift), Title = $"{a.S("handle")}: lean into {bs[0].Bucket} {label}",
                        Detail = $"{char.ToUpperInvariant(bs[0].Bucket[0]) + bs[0].Bucket[1..]} {label} average ×{F(bs[0].Lift)} your usual views ({bs[0].N} posts, e.g. “{bs[0].Examples.FirstOrDefault()}”); {bs[^1].Bucket} only ×{F(bs[^1].Lift)} ({bs[^1].N})." });
                }
                var topic = Get("topic").FirstOrDefault(b => b.Lift >= 1.4);
                if (topic != null) outS.Add(new KSuggestion { Id = "topic:" + a.S("id"), Kind = "topic", Strength = Math.Log2(topic.Lift), Title = $"{a.S("handle")}: “{topic.Bucket}” content keeps outperforming",
                    Detail = $"{topic.N} posts mentioning “{topic.Bucket}” average ×{F(topic.Lift)} your usual views. Strongest: “{topic.Examples.FirstOrDefault()}”." });
            }
            var owned = new Dictionary<KPlatform, string>();
            foreach (var a in accounts) { var p = KP.Parse(a.S("platform")); owned.TryAdd(p, a.S("handle")); }
            foreach (var sig in s.Signals.Values.Where(x => x.Traction > 0 && x.AgeH <= 7 * 24))
            {
                int tr = sig.Traction.Value;
                if (tr >= 70 && (sig.Accel ?? 0) >= 0.8)
                    outS.Add(new KSuggestion { Id = "boost:" + sig.PostId, Kind = "boost", PostId = sig.PostId, Strength = tr / 40.0, Title = "Still climbing: " + sig.Name,
                        Detail = $"Traction {tr}/100, ×{F(sig.Lift ?? 0)} your usual views at {(int)sig.AgeH} h old, {(int)(sig.Velocity ?? 0)} views/h. Reply to its comments and pin or share it while it's moving." });
                if (tr >= 65 && owned.Count > 1)
                {
                    var echoed = new HashSet<KPlatform> { sig.Platform };
                    if (sig.RootId != null) foreach (var o in s.Signals.Values.Where(o => o.RootId == sig.RootId)) echoed.Add(o.Platform);
                    var missing = owned.Keys.Where(p => !echoed.Contains(p) && p != KPlatform.Other).OrderBy(p => p.Key(), StringComparer.Ordinal).ToList();
                    if (missing.Count > 0)
                        outS.Add(new KSuggestion { Id = "cross:" + sig.PostId, Kind = "cross-post", PostId = sig.PostId, Strength = tr / 50.0, Title = "Not yet on " + string.Join(" or ", missing.Select(m => m.Label())) + ": " + sig.Name,
                            Detail = $"It's at ×{F(sig.Lift ?? 0)} your usual on {sig.Platform.Label()} and no matching post was found on {string.Join(", ", missing.Select(m => owned[m]))}." });
                }
            }
            // At most three of any one kind, so strong catalogues don't bury the rest.
            var perKind = new Dictionary<string, int>();
            return outS.OrderByDescending(x => x.Strength).Where(x => (perKind[x.Kind] = perKind.GetValueOrDefault(x.Kind) + 1) <= 3).Take(12).ToList();
        }
    }

    // Ask your data: a phrase recogniser, not a grammar or a model. Each rule
    // finds a phrase, turns it into a condition and blanks it out; recognised
    // phrases come back as chips, leftovers as "not understood". Audience
    // phrases apply per account: platforms report demographics per account.
    public sealed class KQuery
    {
        public List<KPlatform> Platforms = new(); public List<string> Kinds = new();
        public double? Since, Until;
        public List<(string metric, string op, double value)> Conditions = new();
        public List<(string dim, string bucket)> Audience = new();
        public (string key, bool desc)? Sort; public int? Limit;
        public List<string> Understood = new(), Leftover = new();
    }

    public static class KAsk
    {
        const string MetricRx = @"(engagement(?:\s+rate)?|er|interactions?(?:\s+rate)?|views?\s+per\s+hour|views?|plays?|likes?|comments?|shares?|reposts?|retweets?|saves?|bookmarks?|traction|lift|velocity)";
        const string OpRx = @"(>=|<=|≥|≤|>|<|over|above|more than|greater than|at least|under|below|less than|fewer than|at most)";
        static readonly Dictionary<string, string> Ops = new() { [">"] = ">", [">="] = ">=", ["≥"] = ">=", ["<"] = "<", ["<="] = "<=", ["≤"] = "<=", ["over"] = ">", ["above"] = ">", ["more than"] = ">", ["greater than"] = ">", ["at least"] = ">=", ["under"] = "<", ["below"] = "<", ["less than"] = "<", ["fewer than"] = "<", ["at most"] = "<=" };
        static readonly string[] Months = { "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december" };
        static readonly Dictionary<string, string> Countries = new() { ["us"] = "US", ["usa"] = "US", ["united states"] = "US", ["america"] = "US", ["uk"] = "GB", ["united kingdom"] = "GB", ["britain"] = "GB", ["england"] = "GB", ["canada"] = "CA", ["australia"] = "AU", ["germany"] = "DE", ["india"] = "IN", ["brazil"] = "BR", ["france"] = "FR", ["mexico"] = "MX", ["japan"] = "JP", ["philippines"] = "PH", ["spain"] = "ES", ["italy"] = "IT" };
        static readonly HashSet<string> Filler = new("show me my all the with that which have has had in on of a an and or posts post content give list find what were are is for than by any only did do i get got performing perform performed well from among audience viewers aged age was everything stuff things whose where to it they their please some rate over last past days ones items".Split(' '));

        static string Metric(string w, string unit)
        {
            if (!string.IsNullOrEmpty(w))
            {
                w = w.Trim();
                if (w.StartsWith("engag") || w == "er" || w.StartsWith("interaction")) return "engagement";
                if (w.Contains("per hour") || w == "velocity") return "velocity";
                if (w.StartsWith("view") || w.StartsWith("play")) return "views";
                if (w.StartsWith("like")) return "likes";
                if (w.StartsWith("comment")) return "comments";
                if (w.StartsWith("share") || w.StartsWith("repost") || w.StartsWith("retweet")) return "shares";
                if (w.StartsWith("save") || w.StartsWith("bookmark")) return "saves";
                if (w == "traction" || w == "lift") return w;
            }
            return unit == "%" ? "engagement" : unit == "x" ? "lift" : "views";
        }

        public static KQuery Parse(string input, DateTime? nowArg = null)
        {
            var now = nowArg ?? DateTime.UtcNow;
            string s = " " + Regex.Replace(Regex.Replace((input ?? "").ToLowerInvariant(), "[“”\"]", " "), @"\s+", " ") + " ";
            var q = new KQuery();
            double t = KT.Secs(now);
            void Take(string pattern, Action<GroupCollection> fn)
            {
                foreach (Match m in Regex.Matches(s, pattern).Cast<Match>().ToList()) { fn(m.Groups); int i = s.IndexOf(m.Value, StringComparison.Ordinal); if (i >= 0) s = s.Remove(i, m.Value.Length).Insert(i, " "); }
            }
            string G(GroupCollection g, int i) => g[i].Success && g[i].Value.Length > 0 ? g[i].Value : null;
            // Numbers are [0-9], not \d: \d also matches other scripts' digits, which the parsers can't read.
            Take(@"\b(?:in the |over the |during the )?(?:last|past|previous)\s+([0-9]+)\s*(hours?|hrs?|h|days?|d|weeks?|wks?|w|months?|mo|years?|yrs?|y)\b", g =>
            {
                // Capped: a very long number would otherwise show as "the last -2147483648 days".
                double n = Math.Min(double.Parse(g[1].Value, CultureInfo.InvariantCulture), 1_000_000); string u = g[2].Value;
                var (secs, word) = u.StartsWith("h") ? (KT.Hour, "hours") : u.StartsWith("d") ? (KT.Day, "days") : u.StartsWith("w") ? (7 * KT.Day, "weeks") : u.StartsWith("mo") ? (30 * KT.Day, "months") : (365 * KT.Day, "years");
                q.Since = t - n * secs; q.Understood.Add($"published in the last {(int)n} {word}");
            });
            Take(@"\b(?:in the |over the )?(?:last|past|this)\s+(week|month|year)\b", g => { double d = g[1].Value == "week" ? 7 : g[1].Value == "month" ? 30 : 365; q.Since = t - d * KT.Day; q.Understood.Add($"published in the last {(int)d} days"); });
            Take(@"\btoday\b", _ => { q.Since = KT.Secs(now.ToLocalTime().Date.ToUniversalTime()); q.Understood.Add("published today"); });
            Take(@"\byesterday\b", _ => { double st = KT.Secs(now.ToLocalTime().Date.ToUniversalTime()) - KT.Day; q.Since = st; q.Until = st + KT.Day; q.Understood.Add("published yesterday"); });
            Take(@"\bin\s+(" + string.Join("|", Months) + @")\b", g =>
            {
                int mi = Array.IndexOf(Months, g[1].Value) + 1; int y = now.ToLocalTime().Year;
                if (new DateTime(y, mi, 1) > now.ToLocalTime()) y--;
                q.Since = KT.Secs(new DateTime(y, mi, 1).ToUniversalTime()); q.Until = KT.Secs(new DateTime(y, mi, 1).AddMonths(1).ToUniversalTime());
                q.Understood.Add($"published in {CultureInfo.InvariantCulture.TextInfo.ToTitleCase(g[1].Value)} {y}");
            });
            void Cond(string op, string num, string unit, string word)
            {
                string m = Metric(word, unit);
                double v = double.TryParse(num.Replace(",", ""), NumberStyles.Float, CultureInfo.InvariantCulture, out var x) ? x : 0;
                if (unit == "k") v *= 1e3; else if (unit == "m") v *= 1e6; else if (unit == "%") v /= 100;
                if (m == "engagement" && unit != "%" && v > 1) v /= 100;
                q.Conditions.Add((m, op, v));
                q.Understood.Add($"{m} {op} " + (m == "engagement" ? (v * 100).ToString("0.##", CultureInfo.InvariantCulture) + "%" : m == "lift" ? "×" + v.ToString("0.##", CultureInfo.InvariantCulture) : KFmt.Compact(v)));
            }
            // The metric can come after the number ("over 100 likes") or before ("likes over 100"); after wins.
            Take(@"(?:\b(?<!most )" + MetricRx + @"\s+)?(?:\b(?:with|having)\s+)?" + OpRx + @"\s*([0-9.,]+)\s*(k|m|%|x)?\s*(?:of\s+|in\s+)?" + MetricRx + "?", g => Cond(Ops[g[2].Value], g[3].Value, G(g, 4), G(g, 5) ?? G(g, 1)));
            Take(@"([0-9.,]+)\s*(k|m|%|x)?\s*(\+|or more|and up|or higher)\s*" + MetricRx + "?", g => Cond(">=", g[1].Value, G(g, 2), G(g, 4)));
            Take(@"\b(?:with\s+)?([0-9.,]+)\s*(k|m|%|x)?\s*" + MetricRx + @"\s*(or more|and up|or higher|\+)", g => Cond(">=", g[1].Value, G(g, 2), G(g, 3)));
            Take(@"\b(top|best)\s*([0-9]+)?\b", g => { q.Sort = ("traction", true); if (int.TryParse(G(g, 2), out var n)) q.Limit = n; q.Understood.Add(G(g, 2) != null ? $"best {G(g, 2)} by traction" : "best by traction"); });
            Take(@"\b(worst|bottom|weakest|underperforming|flops?)\s*([0-9]+)?\b", g => { q.Sort = ("traction", false); if (int.TryParse(G(g, 2), out var n)) q.Limit = n; q.Understood.Add("weakest by traction"); });
            Take(@"\bmost\s+(viewed|views|liked|likes|commented|comments|shared|shares|saved|saves|engaging|engagement)\b", g => { string k = Metric(g[1].Value.Replace("ed", "e"), null); q.Sort = (k, true); q.Understood.Add("sorted by " + k); });
            Take(@"\b(trending|rising|fastest|hot|taking off|picking up|growing)\b", _ => { q.Sort = ("velocity", true); q.Understood.Add("sorted by current views per hour"); });
            Take(@"\b(newest|latest|most recent|recent)\b", _ => { q.Sort = ("published", true); q.Understood.Add("newest first"); });
            Take(@"\boldest\b", _ => { q.Sort = ("published", false); q.Understood.Add("oldest first"); });
            Take(@"\b(13|18|25|35|45|55)\s*(?:-|–|—|to)\s*(17|24|34|44|54|64)\b", g => { q.Audience.Add(("age", g[1].Value + "–" + g[2].Value)); q.Understood.Add($"audience aged {g[1].Value}–{g[2].Value}"); });
            Take(@"\b(women|woman|female|females|girls)\b", _ => { q.Audience.Add(("gender", "female")); q.Understood.Add("audience: women"); });
            Take(@"\b(men|man|male|males|guys)\b", _ => { q.Audience.Add(("gender", "male")); q.Understood.Add("audience: men"); });
            Take(@"\b(?:from|in)\s+(?:the\s+)?(" + string.Join("|", Countries.Keys.OrderByDescending(k => k.Length)) + @")\b", g => { q.Audience.Add(("country", Countries[g[1].Value])); q.Understood.Add("audience in " + Countries[g[1].Value]); });
            foreach (var (rx, p) in new[] { (@"\b(video site|youtube|yt)\b", KPlatform.VideoSite), (@"\b(short-video app|tiktok|tik tok|tt)\b", KPlatform.ShortVideo), (@"\b(photo app|instagram|insta|ig)\b", KPlatform.PhotoApp), (@"\b(microblog app|microblog|twitter|tweets?|on x)\b", KPlatform.Microblog) })
                Take(rx, _ => { if (!q.Platforms.Contains(p)) { q.Platforms.Add(p); q.Understood.Add("on " + p.Label()); } });
            foreach (var (rx, k) in new[] { (@"\b(clips?|reels?)\b", "clip"), (@"\bshorts?\b", "short"), (@"\b(videos?|vids?|long-?form)\b", "video"), (@"\b(stories|story)\b", "story"), (@"\b(images?|photos?|pics?|pictures?)\b", "image"), (@"\b(carousels?|albums?)\b", "carousel"), (@"\b(lives?|livestreams?|streams?)\b", "live") })
                Take(rx, _ => { if (!q.Kinds.Contains(k)) { q.Kinds.Add(k); q.Understood.Add(k + "s"); } });
            q.Leftover = Regex.Matches(s, @"[\p{L}\p{N}%+<>]+").Select(m => m.Value).Where(w => !Filler.Contains(w)).ToList();
            return q;
        }

        static double? Value(KSignal s, string m, KDb db) => m switch
        {
            "engagement" => s.Views > 0 ? (double)(s.Interactions ?? 0) / s.Views.Value : null,
            "traction" => s.Traction, "lift" => s.Lift, "velocity" => s.Velocity, "views" => s.Views,
            _ => db.One($"SELECT {m} v FROM metric_reading WHERE post_id=? ORDER BY observed_at DESC LIMIT 1", s.PostId)?.OD("v"),
        };

        public static (List<string> ids, List<string> notes) Run(KDb db, KSnapshot snap, KQuery q)
        {
            var notes = new List<string>();
            IEnumerable<KSignal> pool = snap.Signals.Values;
            if (q.Platforms.Count > 0) pool = pool.Where(x => q.Platforms.Contains(x.Platform));
            if (q.Kinds.Count > 0) { var kinds = q.Kinds.ToHashSet(); if (kinds.SetEquals(new[] { "video" })) kinds.UnionWith(new[] { "short", "clip", "live" }); pool = pool.Where(x => kinds.Contains(x.Kind)); }
            if (q.Since.HasValue) pool = pool.Where(x => KT.Secs(x.PublishedAt) >= q.Since);
            if (q.Until.HasValue) pool = pool.Where(x => KT.Secs(x.PublishedAt) < q.Until);
            foreach (var c in q.Conditions)
            {
                var cc = c;
                pool = pool.Where(x => Value(x, cc.metric, db) is double v && (cc.op == ">" ? v > cc.value : cc.op == ">=" ? v >= cc.value : cc.op == "<" ? v < cc.value : v <= cc.value));
            }
            var list = pool.ToList();
            if (q.Audience.Count > 0)
            {
                string Norm(string b) => b.Replace("-", "–").Replace("—", "–");
                var keep = new HashSet<string>(); int noData = 0;
                foreach (var acc in list.Select(x => x.AccountId).Distinct())
                {
                    bool ok = true, any = false;
                    foreach (var (dim, bucket) in q.Audience)
                    {
                        var rows = db.Rows("SELECT bucket, share FROM audience_slice s WHERE account_id=?1 AND dimension=?2 AND window_end=(SELECT MAX(window_end) FROM audience_slice z WHERE z.account_id=?1 AND z.dimension=?2)", acc, dim)
                                     .Select(r => (b: Norm(r.S("bucket")), v: r.D("share"))).ToList();
                        if (rows.Count == 0 && dim != "country")
                        {
                            var agg = new Dictionary<string, double>();
                            foreach (var r in db.Rows("SELECT bucket, share FROM audience_slice WHERE account_id=? AND dimension='age_gender'", acc))
                            { var parts = r.S("bucket").Split('|'); if (parts.Length == 2) { string k = Norm(dim == "age" ? parts[0] : parts[1]); agg[k] = agg.GetValueOrDefault(k) + r.D("share"); } }
                            rows = agg.Select(kv => (kv.Key, kv.Value)).ToList();
                        }
                        if (rows.Count == 0) { ok = false; continue; }
                        any = true;
                        rows = rows.OrderByDescending(r => r.v).ToList();
                        int i = rows.FindIndex(r => r.b == Norm(bucket));
                        if (i < 0 || !(i < 2 || rows[i].v >= 0.25)) ok = false;
                    }
                    if (!any) noData++;
                    if (ok) keep.Add(acc);
                }
                list = list.Where(x => keep.Contains(x.AccountId)).ToList();
                notes.Add("Audience filters apply per account: platforms report demographics for an account, not for each post. Kept accounts where that group is one of the two largest or at least 25%.");
                if (noData > 0) notes.Add($"{noData} account(s) have no audience data and were left out.");
            }
            var sort = q.Sort ?? (q.Conditions.FirstOrDefault().metric ?? "traction", true);
            double Key(KSignal x) => sort.key == "published" ? KT.Secs(x.PublishedAt) : Value(x, sort.key, db) ?? double.NegativeInfinity;
            list = sort.desc ? list.OrderByDescending(Key).ToList() : list.OrderBy(Key).ToList();
            if (q.Limit.HasValue) list = list.Take(q.Limit.Value).ToList();
            if (q.Understood.Count == 0) notes.Add("Nothing in that question was recognised, so this shows everything by traction. Try: “clips from the last 30 days with over 5% engagement”.");
            return (list.Take(500).Select(x => x.PostId).ToList(), notes);
        }
    }

    public sealed class KNote { public string Level, Text; }

    public static class KCaption
    {
        static readonly Dictionary<KPlatform, (int chars, int? tags, string label)> Limits = new() { [KPlatform.Microblog] = (280, null, "Microblog posts"), [KPlatform.PhotoApp] = (2200, 30, "Photo app captions"), [KPlatform.ShortVideo] = (4000, null, "Short-video app captions"), [KPlatform.VideoSite] = (5000, null, "Video site descriptions") };
        static readonly Dictionary<string, string> Typos = "teh the recieve receive recieved received definately definitely seperate separate occured occurred untill until alot a_lot wierd weird accomodate accommodate goverment government tommorow tomorrow tomorow tomorrow begining beginning beleive believe freind friend thier their wich which becuase because embarass embarrass existance existence calender calendar neccessary necessary occassion occasion publically publicly reccomend recommend recomend recommend truely truly arguement argument basicly basically completly completely enviroment environment finaly finally happend happened immediatly immediately knowlege knowledge posible possible realy really sucess success suprise surprise wether whether writting writing excercise exercise grammer grammar"
            .Split(' ').Select((w, i) => (w, i)).GroupBy(x => x.i / 2).ToDictionary(g => g.First().w, g => g.Last().w.Replace('_', ' '));

        public static List<KNote> Check(string text, KPlatform platform, KSnapshot snap)
        {
            var notes = new List<KNote>();
            string t = (text ?? "").Trim();
            if (t.Length == 0) return new() { new KNote { Level = "info", Text = "Type or paste a caption to check it." } };
            int len = platform == KPlatform.Microblog ? Regex.Replace(t, @"https?://\S+", new string('x', 23)).Length : new StringInfo(t).LengthInTextElements;
            var tags = Regex.Matches(t, @"#[\p{L}\p{N}_]+").Select(m => m.Value.ToLowerInvariant()).ToList();
            if (Limits.TryGetValue(platform, out var l))
            {
                if (len > l.chars) notes.Add(new KNote { Level = "fix", Text = $"{len} characters; {l.label} allow {l.chars}." });
                if (l.tags is int mx && tags.Count > mx) notes.Add(new KNote { Level = "fix", Text = $"{tags.Count} hashtags; the photo app rejects more than {mx}." });
            }
            string firstLine = t.Split('\n')[0];
            if (platform == KPlatform.VideoSite && firstLine.Length > 100) notes.Add(new KNote { Level = "consider", Text = $"The first line is {firstLine.Length} characters; if it's the title, the video site cuts titles at 100." });
            if (platform == KPlatform.PhotoApp)
            {
                if (firstLine.Length > 125) notes.Add(new KNote { Level = "consider", Text = "The photo app shows about the first 125 characters before “more”. Put the hook first." });
                if (t.Contains("http")) notes.Add(new KNote { Level = "consider", Text = "Links in photo app captions aren't clickable; point to your bio or a link sticker instead." });
            }
            if (platform == KPlatform.Microblog && tags.Count > 2) notes.Add(new KNote { Level = "consider", Text = $"{tags.Count} hashtags is a lot for a microblog app; one or two reads better." });
            var dup = tags.GroupBy(x => x).Where(g => g.Count() > 1).Select(g => g.Key).OrderBy(x => x, StringComparer.Ordinal).ToList();
            if (dup.Count > 0) notes.Add(new KNote { Level = "fix", Text = "Repeated hashtag" + (dup.Count > 1 ? "s" : "") + ": " + string.Join(", ", dup) + "." });
            string body = Regex.Replace(Regex.Replace(t, @"https?://\S+", " "), @"[#@][\p{L}\p{N}_.]+", " ");
            var words = Regex.Matches(body, @"[\p{L}']+").Select(m => m.Value).ToList();
            foreach (var w in words.Select(w => w.ToLowerInvariant()).Distinct().OrderBy(x => x, StringComparer.Ordinal)) if (Typos.TryGetValue(w, out var fix)) notes.Add(new KNote { Level = "fix", Text = $"“{w}” → “{fix}”." });
            var dbl = Regex.Match(body, @"(?i)\b(\p{L}{2,})\s+\1\b");
            if (dbl.Success) notes.Add(new KNote { Level = "fix", Text = $"Doubled word: “{dbl.Value}”." });
            // A stand-in word, not a space: removing "#tag" in "#tag!" must not leave a gap before the "!".
            if (Regex.IsMatch(Regex.Replace(t, @"https?://\S+|[#@][\p{L}\p{N}_.]+", "x"), @" [,.!?;:](\s|$)")) notes.Add(new KNote { Level = "fix", Text = "There is a space before a punctuation mark." });
            if (t.Replace("\n", "").Contains("  ")) notes.Add(new KNote { Level = "consider", Text = "Double spaces found." });
            if (Regex.IsMatch(body, @"[!?]{3,}")) notes.Add(new KNote { Level = "consider", Text = "Stacked punctuation (“!!!”, “???”) can read as shouting." });
            if (Regex.IsMatch(body, @",[^\s\d]")) notes.Add(new KNote { Level = "consider", Text = "A comma is missing a space after it." });
            var caps = words.Where(w => w.Length >= 4 && w == w.ToUpperInvariant()).ToList();
            if (words.Count >= 6 && (double)caps.Count / words.Count > 0.3) notes.Add(new KNote { Level = "consider", Text = "Much of the caption is in capitals; that reads as shouting." });
            var sentences = body.Split(new[] { '.', '!', '?', '\n' }).Select(x => x.Trim()).Where(x => x.Length > 0).ToList();
            int longest = sentences.Select(x => x.Split(' ', StringSplitOptions.RemoveEmptyEntries).Length).DefaultIfEmpty(0).Max();
            if (longest > 30) notes.Add(new KNote { Level = "consider", Text = $"One sentence runs {longest} words; splitting it helps on small screens." });
            if (sentences.Any(x => char.IsLower(x[0])) && sentences.Any(x => char.IsUpper(x[0]))) notes.Add(new KNote { Level = "consider", Text = "Sentence capitalisation is mixed." });
            int emoji = 0; var e = StringInfo.GetTextElementEnumerator(t);
            while (e.MoveNext()) { var el = (string)e.Current; if (char.IsSurrogatePair(el, 0) || el.Contains('️')) emoji++; }
            if (emoji > 12) notes.Add(new KNote { Level = "consider", Text = $"{emoji} emoji; past a dozen they start to bury the words." });
            if (snap != null)
            {
                var scored = snap.Signals.Values.Where(x => x.Platform == platform && x.Lift.HasValue).OrderByDescending(x => x.Lift).ToList();
                if (scored.Count >= 12)
                {
                    var top = scored.Take((scored.Count + 3) / 4).ToList();
                    string Txt(KSignal x) => x.Caption.Length > 0 ? x.Caption : x.Title;
                    double topLen = KFmt.Median(top.Select(x => (double)Txt(x).Length)).Value, topTags = KFmt.Median(top.Select(x => (double)KFacets.Tags(x.Title + " " + x.Caption))).Value;
                    if (len > topLen * 2.5 && len - topLen > 80) notes.Add(new KNote { Level = "info", Text = $"Your best {top.Count} {platform.Label()} posts have captions around {(int)topLen} characters; this one is {len}." });
                    if (len < topLen / 3 && topLen - len > 40) notes.Add(new KNote { Level = "info", Text = $"Your best {platform.Label()} posts use longer captions (around {(int)topLen} characters)." });
                    if (Math.Abs(tags.Count - topTags) >= 3) notes.Add(new KNote { Level = "info", Text = $"Your best {platform.Label()} posts use about {(int)topTags} hashtags; this has {tags.Count}." });
                    var withQ = scored.Where(x => Txt(x).Contains('?') && x.DepthLift.HasValue).ToList(); var withoutQ = scored.Where(x => !Txt(x).Contains('?') && x.DepthLift.HasValue).ToList();
                    if (withQ.Count >= 4 && withoutQ.Count >= 4 && !t.Contains('?') && KFmt.Median(withQ.Select(x => x.DepthLift.Value)) is double a && KFmt.Median(withoutQ.Select(x => x.DepthLift.Value)) is double b && a > b * 1.15)
                        notes.Add(new KNote { Level = "info", Text = $"Your captions that ask a question get {(int)((a / b - 1) * 100)}% more interaction per view. Consider ending with one." });
                }
            }
            if (!notes.Any(n => n.Level != "info")) notes.Insert(0, new KNote { Level = "info", Text = "No problems found." });
            return notes;
        }
    }
}
