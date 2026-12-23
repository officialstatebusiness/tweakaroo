using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace Tweakaroo.Kristal
{
    // Sample workspace: a clearly labelled synthetic dataset so every screen
    // can be explored before any real account is connected. Everything sits on
    // link_kind='sample' accounts or 'd_sample_' drafts, and clearing removes
    // exactly those. Planted patterns (an evening advantage, bought-looking
    // likes, a hollow follower jump, a sour week of comments, a drifting
    // audience) give the intelligence features something real to find.
    public static class KSample
    {
        sealed class Rng { uint x; public Rng(uint s) { x = s; } public double Next() { x ^= x << 13; x ^= x >> 17; x ^= x << 5; return (x % 1_000_000) / 1_000_000.0; } }

        static readonly string[] Topics = { "Quick pasta with roasted garlic and lemon", "Morning desk setup tour for small apartments", "Three budget travel hacks for rainy cities",
            "Beginner watercolor sunset in ten minutes", "Fixing a squeaky door hinge without tools", "Weekly meal prep with only five ingredients",
            "Learning guitar chords day thirty progress", "Thrift store jacket restyle challenge", "Houseplant rescue after winter neglect",
            "Sourdough starter mistakes and recovery", "Night photography with an older phone", "Minimal packing list for weekend hikes",
            "Coffee brewing ratios compared side by side", "Organizing cables behind a standing desk", "Cheap balcony garden for herbs and tomatoes",
            "Reading challenge books finished this month", "Rainy day indoor workout without equipment", "Repainting old furniture with chalk paint" };
        static readonly string[] Commenters = { "maple_fox", "quietharbor", "tinycactus", "loops_and_lines", "northbound_kay", "pixel_moth", "sunday_baker", "river.oak" };
        static readonly string[] Lines = { "This saved my week, thank you", "What brand is that?", "Tried it and it worked first time", "Can you do a longer version?", "The lighting in this is so good", "Part two please", "Where did you get the music?", "Not sure this works for small spaces" };
        static readonly string[] Warm = { "Love this, thank you!", "This helped so much", "Amazing idea 😍", "So useful, saved it", "Best tip I have seen this week", "Great video as always", "Wow this actually works", "Brilliant, trying it tonight", "Love the music in this", "Thank you, really clear" };
        static readonly string[] Sour = { "This is clickbait, did not work at all", "Where did you get that jacket?", "Waste of time honestly", "Not helpful, the steps are wrong", "How long did this take you?", "Disappointed, the last few videos feel fake",
            "Kind of boring lately 😒", "Does this work on older doors?", "Every video pushes the same product, feels misleading", "Meh, confusing instructions", "Can you do a part two?", "Unfollowed, too many ads" };

        sealed class Prof { public KPlatform P; public string Handle, Name; public double Reach, Like, Share, Save, Followers; }
        static readonly Prof[] Profs =
        {
            new() { P = KPlatform.VideoSite, Handle = "@sample.studio", Name = "Sample Studio (sample)", Reach = 9000, Like = 0.045, Followers = 18_400 },
            new() { P = KPlatform.ShortVideo, Handle = "@sample.clips", Name = "Sample Clips (sample)", Reach = 22000, Like = 0.085, Share = 0.008, Save = 0.006, Followers = 41_200 },
            new() { P = KPlatform.PhotoApp, Handle = "@sample.frames", Name = "Sample Frames (sample)", Reach = 6000, Like = 0.07, Share = 0.004, Save = 0.012, Followers = 12_900 },
        };

        public static void Load(KStore store, DateTime? nowArg = null)
        {
            var now = nowArg ?? DateTime.UtcNow;
            Clear(store);
            var r = new Rng(20261121);
            double nowS = KT.Secs(now);
            var topicDays = Topics.Select((_, i) => nowS - (58 - i * 3.2) * KT.Day - r.Next() * KT.Day).ToArray();
            var topicDur = Topics.Select(_ => 25 + Math.Round(r.Next() * 40, MidpointRounding.AwayFromZero)).ToArray();
            string[] ages = { "13–17", "18–24", "25–34", "35–44", "45–54", "55–64", "65–" };
            foreach (var prof in Profs)
            {
                var a = store.UpsertAccount(prof.P, "sample-" + prof.P.Key(), prof.Handle, prof.Name, "sample", now: now);
                store.SetHealth(a.Id, "manual", "Synthetic sample data");
                string Kind() => prof.P switch { KPlatform.VideoSite => r.Next() < 0.55 ? "short" : "video", KPlatform.ShortVideo => "short", _ => r.Next() < 0.65 ? "clip" : r.Next() < 0.5 ? "carousel" : "image" };
                var posts = new List<KPostDraft>();
                for (int i = 0; i < Topics.Length; i++)
                {
                    if (r.Next() < 0.2) continue;
                    double pub = topicDays[i] + r.Next() * 2 * KT.Day;
                    if (pub > nowS - KT.Hour) continue;
                    string caption = prof.P == KPlatform.VideoSite ? Topics[i] + ". Full steps below.\n\nEverything I used is listed in the notes. #howto #everyday"
                        : Topics[i].ToLowerInvariant() + " ✨ #" + (prof.P == KPlatform.ShortVideo ? "trending" : "clips") + " #dailylife @sample.friend";
                    posts.Add(new KPostDraft { ExternalId = prof.P.Key() + "-" + i, Kind = Kind(), Title = prof.P == KPlatform.VideoSite ? Topics[i] : "", Caption = caption, PublishedAt = KT.Iso(pub), DurationS = topicDur[i] });
                }
                string[] spot = { "studio", "kitchen", "street", "garden" };
                for (int i = 0; i < 10; i++)
                {
                    double pub = nowS - r.Next() * 55 * KT.Day - KT.Hour;
                    posts.Add(new KPostDraft { ExternalId = prof.P.Key() + "-solo-" + i, Kind = Kind(), Title = prof.P == KPlatform.VideoSite ? "Behind the scenes " + (i + 1) : "",
                                               Caption = $"{prof.Name.Split(' ')[1]} diary {i + 1}: {spot[(i + (int)prof.Reach) % 4]} moments", PublishedAt = KT.Iso(pub), DurationS = 15 + Math.Round(r.Next() * 30, MidpointRounding.AwayFromZero) });
                }
                store.ApplyPosts(a.Id, posts, "sample", now);
                store.Db.Tx(() =>
                {
                    foreach (var p in posts)
                    {
                        double pub = KT.Secs(p.PublishedAt);
                        int hour = KT.FromSecs(pub).ToLocalTime().Hour;
                        double quality = (0.25 + r.Next() * r.Next() * 3.5) * (hour >= 18 && hour < 22 ? 2.2 : hour < 6 ? 0.6 : 1);
                        double ceiling = prof.Reach * quality, tau = (0.6 + r.Next() * 2.5) * KT.Day;
                        (double at, double extra)? revival = r.Next() < 0.12 ? (pub + (5 + r.Next() * 20) * KT.Day, ceiling * (0.5 + r.Next())) : null;
                        double like = prof.Like * (0.6 + r.Next() * 0.8);
                        var steps = new List<double>();
                        for (double t = pub + 3 * KT.Hour; t < nowS; t += t - pub < 2 * KT.Day ? 6 * KT.Hour : KT.Day) steps.Add(t);
                        steps.Add(nowS - 600);
                        foreach (var t in steps)
                        {
                            double v = ceiling * (1 - Math.Exp(-(t - pub) / tau));
                            if (revival.HasValue && t > revival.Value.at) v += revival.Value.extra * (1 - Math.Exp(-(t - revival.Value.at) / (1.5 * KT.Day)));
                            long views = (long)Math.Round(v, MidpointRounding.AwayFromZero);
                            store.ApplyMetrics(a.Id, new List<(string, KMetrics)> { (p.ExternalId, new KMetrics { Views = views, Likes = (long)(views * like), Comments = (long)(views * like * 0.06),
                                Shares = prof.Share > 0 ? (long)(views * prof.Share) : null, Saves = prof.Save > 0 ? (long)(views * prof.Save) : null }) }, "sample", KT.FromSecs(t));
                        }
                    }
                });
                if (prof.P == KPlatform.PhotoApp)
                {
                    var target = posts.FirstOrDefault(p => nowS - KT.Secs(p.PublishedAt) > 4 * KT.Day && nowS - KT.Secs(p.PublishedAt) < 12 * KT.Day);
                    var last = target == null ? null : store.Db.One("SELECT views, likes FROM metric_reading WHERE post_id=? ORDER BY observed_at DESC LIMIT 1", store.PostId(a.Id, target.ExternalId));
                    if (last != null) store.ApplyMetrics(a.Id, new List<(string, KMetrics)> { (target.ExternalId, new KMetrics { Views = last.I("views") + 25, Likes = last.I("likes") + 640 }) }, "sample", KT.FromSecs(nowS - 120));
                }
                double followers = prof.Followers * 0.86;
                for (double t = nowS - 60 * KT.Day; t <= nowS; t += KT.Day)
                {
                    followers += prof.Followers * 0.0025 * (0.4 + r.Next() * 1.4);
                    if (prof.P == KPlatform.ShortVideo && t > nowS - 3 * KT.Day && t <= nowS - 2 * KT.Day) followers += 2600;
                    store.ApplyProfile(a.Id, new KProfileDraft { Followers = (long)followers }, "sample", KT.FromSecs(t));
                }
                var comments = new List<KCommentDraft>();
                void C(string post, string id, string who, string body, double at, long likes) =>
                    comments.Add(new KCommentDraft { ExternalId = post + "-" + id, PostExternalId = post, AuthorName = who, Body = body, LikeCount = likes, ReplyCount = 0, PublishedAt = KT.Iso(at) });
                for (int i = 0; i < Math.Min(12, posts.Count); i++) for (int k = 0; k < 3; k++) C(posts[i].ExternalId, "c" + k, Commenters[(i + k) % 8], Lines[(i * 3 + k) % 8], KT.Secs(posts[i].PublishedAt) + (k + 1) * 5 * KT.Hour, (long)(r.Next() * 40));
                if (prof.P == KPlatform.ShortVideo)
                {
                    var recent = posts.Where(p => nowS - KT.Secs(p.PublishedAt) < 30 * KT.Day).ToList();
                    for (int k = 0; k < Warm.Length; k++) C(recent[k % recent.Count].ExternalId, "warm" + k, Commenters[k % 8], Warm[k], nowS - (9 + k * 2) * KT.Day, (long)(r.Next() * 20));
                    for (int k = 0; k < Sour.Length; k++) C(recent[(k * 3) % recent.Count].ExternalId, "sour" + k, Commenters[(k + 3) % 8], Sour[k], nowS - (0.3 + k * 0.6) * KT.Day, (long)(r.Next() * 30));
                }
                store.ApplyComments(a.Id, comments, null, now);

                // Audience: five earlier monthly windows drifting toward today's.
                double[] baseW = prof.P == KPlatform.ShortVideo ? new double[] { 8, 38, 30, 13, 6, 3, 2 } : prof.P == KPlatform.PhotoApp ? new double[] { 3, 30, 36, 17, 8, 4, 2 } : new double[] { 4, 22, 33, 20, 11, 6, 4 };
                double[] drift = prof.P == KPlatform.ShortVideo ? new[] { 1.5, 1.25, 0.95, 0.9, 0.85, 0.8, 0.8 } : prof.P == KPlatform.VideoSite ? new[] { 0.8, 0.85, 1, 1.05, 1.1, 1.15, 1.2 } : new[] { 1, 1.05, 1, 0.97, 1, 1, 1.0 };
                double female = prof.P == KPlatform.PhotoApp ? 0.61 : prof.P == KPlatform.ShortVideo ? 0.54 : 0.43;
                var slices = new List<KSliceDraft>();
                for (int k = 5; k >= 0; k--)
                {
                    double wEnd = nowS - 2 * KT.Day - k * 30 * KT.Day;
                    string ws = KT.DayKey(KT.FromSecs(wEnd - 27 * KT.Day)), we = KT.DayKey(KT.FromSecs(wEnd));
                    double f = k / 5.0;
                    var w = baseW.Select((v, i) => v * (1 + (drift[i] - 1) * f)).ToArray(); double sum = w.Sum();
                    double fem = female - (prof.P == KPlatform.VideoSite ? 0.02 * f : 0);
                    var genders = new[] { ("female", fem), ("male", (1 - fem) * 0.97), ("other", (1 - fem) * 0.03) };
                    for (int i = 0; i < ages.Length; i++)
                    {
                        slices.Add(new KSliceDraft { Dimension = "age", Bucket = ages[i], Share = w[i] / sum, WindowStart = ws, WindowEnd = we });
                        if (k == 0) foreach (var (g, sh) in genders) slices.Add(new KSliceDraft { Dimension = "age_gender", Bucket = ages[i] + "|" + g, Share = w[i] / sum * sh, WindowStart = ws, WindowEnd = we });
                    }
                    foreach (var (g, sh) in genders) slices.Add(new KSliceDraft { Dimension = "gender", Bucket = g, Share = sh, WindowStart = ws, WindowEnd = we });
                    foreach (var (cc, sh) in new[] { ("US", 0.41 + 0.02 * f), ("GB", 0.12), ("CA", 0.08), ("AU", 0.06), ("DE", 0.05 - 0.01 * f), ("IN", 0.05 - 0.015 * f), ("PH", 0.04 - 0.01 * f), ("BR", 0.03) })
                        slices.Add(new KSliceDraft { Dimension = "country", Bucket = cc, Share = sh * (k == 0 ? 0.85 + r.Next() * 0.3 : 1), WindowStart = ws, WindowEnd = we });
                    if (k == 0)
                    {
                        var hours = Enumerable.Range(0, 24).Select(h => Math.Max(0.2, Math.Sin((h - 7) / 24.0 * Math.PI * 2) + 1.2 + (h >= 18 && h <= 22 ? 0.8 : 0))).ToArray();
                        double hs = hours.Sum();
                        for (int h = 0; h < 24; h++) slices.Add(new KSliceDraft { Dimension = "hour", Bucket = h.ToString("00", CultureInfo.InvariantCulture), Share = hours[h] / hs, WindowStart = ws, WindowEnd = we });
                    }
                }
                store.ApplyAudience(a.Id, slices, "sample", now);
            }
            KEcho.Link(store.Db, now);
            PlanAndMessages(store, nowS);
        }

        // The "due now" draft is set straight to due so loading the sample never
        // fires a real reminder; every other time is in the future.
        static void PlanAndMessages(KStore store, double nowS)
        {
            var db = store.Db;
            string Acc(KPlatform p) => store.Accounts().First(a => a.LinkKind == "sample" && a.Platform == p).Id;
            string At(int day, int hour)
            {
                var d = KT.FromSecs(nowS).ToLocalTime().Date.AddDays(day).AddHours(hour);
                if (KT.Secs(d.ToUniversalTime()) <= nowS + KT.Hour) d = d.AddDays(1);
                return KT.Iso(d.ToUniversalTime());
            }
            var drafts = new (string id, string title, string notes, string caption, string tags, (KPlatform p, string when, bool due)[] v)[]
            {
                ("d_sample_1", "Window box strawberries in a week", "Hook: time-lapse first 2 s. End on the taste test.", "I grew strawberries in a window box and here is what happened after seven days. What should I grow next?", "balcony garden strawberries",
                 new[] { (KPlatform.ShortVideo, At(0, 19), false), (KPlatform.PhotoApp, At(1, 19), false), (KPlatform.VideoSite, At(2, 18), false) }),
                ("d_sample_2", "Ten-minute desk reset", "Before/after split screen.", "My ten minute desk reset routine for busy weeks.", "desk setup productivity", new[] { (KPlatform.ShortVideo, KT.Iso(nowS - 1200), true), (KPlatform.PhotoApp, At(3, 20), false) }),
                ("d_sample_3", "Coffee ratio part two", "Viewers asked for cold brew.", "Cold brew ratios compared side by side, part two.", "coffee brewing", new[] { (KPlatform.VideoSite, (string)null, false) }),
                ("d_sample_4", "Thrift haul idea", "", "", "", Array.Empty<(KPlatform, string, bool)>()),
            };
            foreach (var d in drafts)
            {
                KPlan.Create(db, d.title, KT.FromSecs(nowS), d.id);
                KPlan.Update(db, d.id, notes: d.notes, caption: d.caption, hashtags: d.tags, status: d.v.Length == 0 ? "idea" : d.v.Any(x => x.when != null) ? "ready" : "draft");
                foreach (var v in d.v)
                {
                    string id = KPlan.SetVariant(db, d.id, v.p, new KPlan.Patch { AccountId = Acc(v.p), Title = v.p == KPlatform.VideoSite ? d.title : null, ScheduledAt = v.when });
                    if (v.due) KPlan.SetState(db, id, "due");
                }
            }
            var threads = new (string who, (string from, double minsAgo, string body)[] msgs)[]
            {
                ("maple_fox", new[] { ("maple_fox", 3000.0, "Hi! Loved the balcony series"), ("Sample Frames (sample)", 2900.0, "Thank you so much!"), ("maple_fox", 95.0, "Would you be up for a collab on a herb garden video?") }),
                ("quietharbor", new[] { ("quietharbor", 600.0, "What camera do you use for the close ups?") }),
                ("pixel_moth", new[] { ("pixel_moth", 4000.0, "Your last clip was great"), ("Sample Frames (sample)", 3900.0, "Appreciate it!") }),
            };
            store.ApplyMessages(Acc(KPlatform.PhotoApp), threads.Select(t => ("sample-" + t.who, t.who, t.msgs.Select(m => new KMsgIn { ExternalId = KID.Stable("sm", t.who, m.body), Sender = m.from, FromOwner = m.from.StartsWith("Sample"), Body = m.body, At = KT.Iso(nowS - m.minsAgo * 60) }).ToList())).ToList(), "sample");
        }

        public static void Clear(KStore store)
        {
            store.Db.Run("DELETE FROM draft WHERE id LIKE 'd_sample_%'");
            foreach (var a in store.Accounts().Where(a => a.LinkKind == "sample")) store.RemoveAccount(a.Id);
        }
    }
}
