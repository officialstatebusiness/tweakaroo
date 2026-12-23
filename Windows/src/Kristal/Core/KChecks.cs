using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Tasks;

namespace Tweakaroo.Kristal
{
    // `Tweakaroo.exe --kristal-test` (and the Mac-side test project) runs these
    // against a throwaway folder and a fake platform. It never touches real
    // data or the network; the exit code is the number of failures.
    public static class KChecks
    {
        public static async Task<int> Run(Action<string> say, IKeyGuard guard)
        {
            int failures = 0;
            void Check(string name, bool ok, string detail = "") { say(ok ? "  ✓ " + name : "  ✗ " + name + " " + detail); if (!ok) failures++; }
            string dir = Path.Combine(Path.GetTempPath(), "kristal-test-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(dir);
            KStore Fresh() => new KStore(Path.Combine(dir, Guid.NewGuid().ToString("N") + ".db"));
            var now = KT.FromSecs(1_795_262_400);   // 2026-11-21 12:00 UTC
            static KMetrics M(long? v, long? l = null) => new KMetrics { Views = v, Likes = l };
            say("Kristal Command checks");
            var stores = new List<KStore>();
            try
            {
                {   // store
                    var s = Fresh(); stores.Add(s);
                    var a = s.UpsertAccount(KPlatform.VideoSite, "UC1", "@me", "Me", "oauth");
                    var p = new KPostDraft { ExternalId = "v1", Kind = "video", Title = "Post", PublishedAt = "2026-10-30T00:00:00.000Z", DurationS = 30 };
                    Check("posts upsert idempotently", s.ApplyPosts(a.Id, new[] { p }, "api", now).Fresh == 1 && s.ApplyPosts(a.Id, new[] { p }, "api", now).Fresh == 0);
                    var q = new KPostDraft { ExternalId = "v1", Kind = "video", Title = "Renamed", PublishedAt = p.PublishedAt, DurationS = 30 };
                    Check("real edits are detected", s.ApplyPosts(a.Id, new[] { q }, "api", now).Changed == 1);
                    double t = KT.Secs("2026-10-30T06:00:00.000Z");
                    s.ApplyMetrics(a.Id, new List<(string, KMetrics)> { ("v1", M(100, 5)) }, "api", KT.FromSecs(t));
                    s.ApplyMetrics(a.Id, new List<(string, KMetrics)> { ("v1", M(100, 5)) }, "api", KT.FromSecs(t + 3600));
                    s.ApplyMetrics(a.Id, new List<(string, KMetrics)> { ("v1", M(150)) }, "api", KT.FromSecs(t + 7200));
                    var rows = s.Db.Rows("SELECT views, likes FROM metric_reading ORDER BY observed_at").Select(r => r.I("views") + "/" + r.I("likes")).ToList();
                    Check("readings only when numbers move; null never erases", rows.SequenceEqual(new[] { "100/5", "150/5" }), string.Join(",", rows));
                }
                {   // gain baseline rule
                    var s = Fresh(); stores.Add(s);
                    var a = s.UpsertAccount(KPlatform.VideoSite, "UC1", "@me", "Me", "oauth");
                    var n = KT.Parse("2026-11-20T12:00:00.000Z").Value;
                    KPostDraft P(string id, string pub) => new() { ExternalId = id, Kind = "video", Title = id, PublishedAt = pub, DurationS = 30 };
                    s.ApplyPosts(a.Id, new[] { P("old", "2025-01-01T00:00:00.000Z"), P("new", "2026-11-19T00:00:00.000Z") }, "api", n);
                    s.ApplyMetrics(a.Id, new List<(string, KMetrics)> { ("old", M(1_000_000)), ("new", M(500)) }, "api", n.AddHours(-10));
                    s.ApplyMetrics(a.Id, new List<(string, KMetrics)> { ("old", M(1_000_200)), ("new", M(900)) }, "api", n.AddHours(-1));
                    var o = KViews.Overview(s.Db, 7, n);
                    Check("first readings count as gain only for fresh posts", o.Totals.Views == 1100, o.Totals.Views.ToString());
                    var due = s.DuePosts(a.Id, n, 50);
                    Check("decaying refresh cadence", due.SequenceEqual(new[] { "new" }), string.Join(",", due));
                }
                {   // vault
                    string vp = Path.Combine(dir, "vault.json");
                    var v = new KVault(vp, guard);
                    v.Put("oauth:a1", new Dictionary<string, string> { ["refreshToken"] = "super-secret-token-value" });
                    string raw = File.ReadAllText(vp);
                    Check("vault round-trips and keeps secrets off disk", new KVault(vp, guard).Get<Dictionary<string, string>>("oauth:a1")?["refreshToken"] == "super-secret-token-value" && !raw.Contains("super-secret"));
                    v.Put("b", new Dictionary<string, string> { ["x"] = "2" });
                    var file = JsonNode.Parse(File.ReadAllText(vp)).AsObject();
                    file["Entries"]["b"] = file["Entries"]["oauth:a1"].GetValue<string>();
                    File.WriteAllText(vp, file.ToJsonString());
                    var w = new KVault(vp, guard);
                    Check("an entry moved into another slot refuses to open", w.Get<Dictionary<string, string>>("b") == null && w.Get<Dictionary<string, string>>("oauth:a1") != null);
                }
                {   // import
                    var csv = KTabular.Csv("﻿Title,Views\r\n\"Hello, \"\"world\"\"\nline two\",1.2K\r\nPlain,\"3,400\"\r\n");
                    Check("CSV with quotes and newlines", csv.Select(r => r["Title"]).SequenceEqual(new[] { "Hello, \"world\"\nline two", "Plain" }));
                    Check("human counts", KTabular.Count("1.2K") == 1200 && KTabular.Count("3,400") == 3400 && KTabular.Count("2.5M") == 2_500_000 && KTabular.Count("—") == null);
                    Check("US dates and epochs", KTabular.Date("11/03/2026 9:05 PM") == "2026-11-03T21:05:00.000Z" && KTabular.Date("1700000000") == "2023-11-14T22:13:20.000Z", KTabular.Date("11/03/2026 9:05 PM") + " " + KTabular.Date("1700000000"));
                    var s = Fresh(); stores.Add(s);
                    var a = s.UpsertAccount(KPlatform.ShortVideo, "manual:@me", "@me", "@me", "import");
                    string f = Path.Combine(dir, "clips.csv");
                    File.WriteAllText(f, "Video link,Post time,Video views,Likes,Comments,Shares\nhttps://www.shortvideo.test/@me/video/111,2026-11-01 10:00,12.5K,900,40,12\nhttps://www.shortvideo.test/@me/video/222,2026-11-05 18:30,3400,210,9,2\n");
                    var r1 = KImport.Commit(s, f, a.Id);
                    var views = s.Db.Rows("SELECT p.external_id, m.views FROM post p JOIN metric_reading m ON m.post_id=p.id ORDER BY p.external_id").Select(r => r.S("external_id") + "=" + r.I("views")).ToList();
                    Check("post export imports once", r1.Applied == 2 && views.SequenceEqual(new[] { "111=12500", "222=3400" }), string.Join(",", views));
                    Check("same file twice is a duplicate", KImport.Commit(s, f, a.Id).Status == "duplicate");
                    string latin = new string(Encoding.UTF8.GetBytes("café 😍").Select(b => (char)b).ToArray());
                    Check("double-encoded text is repaired", KMessages.Repair(latin) == "café 😍" && KMessages.Repair("plain") == "plain");
                    var th = KMessages.Parse("{\"participants\":[{\"name\":\"alex\"},{\"name\":\"Me Myself\"}],\"title\":\"alex\",\"thread_path\":\"inbox/alex\",\"messages\":[{\"sender_name\":\"alex\",\"timestamp_ms\":1795258800000,\"content\":\"Can we collab?\"}]}");
                    Check("DM thread files and owner detection", th.FirstOrDefault()?.Messages.FirstOrDefault()?.Body == "Can we collab?" && KMessages.Owner(th, "@x", "Me Myself").SetEquals(new[] { "Me Myself" }));
                    var script = KMessages.Parse("window.YTD.direct_messages.part0 = [{\"dmConversation\":{\"conversationId\":\"1-2\",\"messages\":[{\"messageCreate\":{\"senderId\":\"2\",\"recipientId\":\"1\",\"text\":\"yo\",\"createdAt\":\"2026-11-01T10:00:00.000Z\"}}]}}]");
                    Check("DM archive scripts", script.FirstOrDefault()?.Messages.FirstOrDefault()?.Body == "yo");
                }
                {   // echoes
                    string vs = KEcho.Key("Quick pasta with roasted garlic and lemon", "Full recipe below. #cooking", 31);
                    string sv = KEcho.Key("", "quick pasta with roasted garlic and lemon ✨ #fyp @friend https://x.test", 30);
                    Check("echo matches reposts with platform captions", KEcho.Affinity(vs, sv) >= 0.6);
                    Check("echo rejects very different lengths", KEcho.Affinity(KEcho.Key("Quick pasta with roasted garlic and lemon", "", 30), KEcho.Key("Quick pasta with roasted garlic and lemon", "", 600)) == 0);
                }
                {   // intelligence on the sample
                    var s = Fresh(); stores.Add(s);
                    KSample.Load(s, now);
                    var snap = new KSnapshot(s.Db, now);
                    var kinds = KAnomalies.Detect(s.Db, snap).Select(a => a.Kind).ToHashSet();
                    Check("finds planted anomalies", kinds.IsSupersetOf(new[] { "like_spike", "follower_jump", "tone_shift" }), string.Join(",", kinds));
                    var time = KFacets.Map(snap).First(f => f.Key == "time");
                    Check("finds the evening advantage", time.Buckets.OrderByDescending(b => b.Lift).First().Bucket == "Evening 18–22", string.Join(" ", time.Buckets.Select(b => b.Bucket + " " + KFmt.F2(b.Lift))));
                    Check("makes timing suggestions", KSuggest.Make(s.Db, snap).Any(x => x.Kind == "timing"));
                    long echoes = s.Db.One("SELECT COUNT(*) n FROM post WHERE root_id IS NOT NULL").I("n");
                    Check("links echoes across sample accounts", echoes > 20, echoes.ToString());
                    var q = KAsk.Parse("show clips from last 30 days with >5% engagement from 18-24", now);
                    Check("Ask parses the brief's example", q.Kinds.SequenceEqual(new[] { "clip" }) && q.Conditions.Count == 1 && q.Conditions[0].metric == "engagement" && Math.Abs(q.Conditions[0].value - 0.05) < 1e-9
                          && q.Audience.FirstOrDefault().bucket == "18–24" && q.Leftover.Count == 0, string.Join("; ", q.Understood) + " leftover " + string.Join(",", q.Leftover));
                    var res = KAsk.Run(s.Db, snap, q);
                    Check("Ask answers it on the sample", res.ids.Count > 0 && res.ids.All(id => snap.Signals[id].Kind == "clip"));
                    var q2 = KAsk.Parse("top 5 short-video app shorts over 10k views this month", now);
                    Check("Ask reads rankings and shorthand", q2.Platforms.SequenceEqual(new[] { KPlatform.ShortVideo }) && q2.Limit == 5 && q2.Conditions.FirstOrDefault().value == 10_000);
                    var items = KInbox.Items(s.Db, snap, new KInboxFilter { Questions = true }, now);
                    Check("inbox finds questions incl. DMs", items.Count > 0 && items.Any(i => i.Kind == "dm") && items.All(i => i.Question));
                    var ig = s.Accounts().First(a => a.Platform == KPlatform.PhotoApp);
                    var sug = KPlan.SuggestTime(s.Db, snap, ig.Id, now);
                    Check("suggests a future posting slot", sug.at > now, sug.why);
                    var tr = KViews.Trend(s.Db, s.Accounts().First(a => a.Platform == KPlatform.ShortVideo).Id);
                    Check("audience trend history", tr.Dims.FirstOrDefault(d => d.dim == "age").windows?.Count == 6 && tr.Followers.Count > 30);
                    Check("caption check flags problems", KCaption.Check(new string('a', 290) + " teh the the #a #a", KPlatform.Microblog, null).Count(n => n.Level == "fix") >= 4);
                    Check("tone scoring", KTone.Score("This is amazing, thank you!") > 0.4 && KTone.Score("total clickbait, waste of time") < -0.4 && KTone.Score("not good") < 0);
                }
                {   // planner
                    var s = Fresh(); stores.Add(s);
                    var a = s.UpsertAccount(KPlatform.ShortVideo, "me", "@me", "me", "import");
                    string d = KPlan.Create(s.Db, "Strawberries", now);
                    KPlan.Update(s.Db, d, caption: "Window box strawberries grown in seven days on a tiny balcony", hashtags: "garden");
                    string v = KPlan.SetVariant(s.Db, d, KPlatform.ShortVideo, new KPlan.Patch { AccountId = a.Id, ScheduledAt = KT.Iso(now.AddMinutes(-5)) });
                    Check("reminds exactly once", KPlan.TakeDue(s.Db, now).Select(x => x.Id).SequenceEqual(new[] { v }) && KPlan.TakeDue(s.Db, now).Count == 0);
                    s.ApplyPosts(a.Id, new[] { new KPostDraft { ExternalId = "1", Kind = "short", Caption = "window box strawberries grown in seven days on a tiny balcony ✨ #fyp", PublishedAt = KT.Iso(now.AddHours(1)), DurationS = 30 } }, "import", now);
                    Check("matches the real post and marks it posted", KPlan.LinkPosted(s.Db) == 1 && KPlan.Drafts(s.Db).First().Variants.First().State == "posted");
                    Check("caption assembly", KPlan.FinalCaption("Base", "a, #b b", null, null) == "Base\n\n#a #b");
                }
                {   // a fake video site: interrupted backfill, resume, stop-at-known, reply
                    var s = Fresh(); stores.Add(s);
                    var v = new KVault(Path.Combine(dir, "v2.json"), guard);
                    var a = s.UpsertAccount(KPlatform.VideoSite, "UCme", "@me", "Me", "oauth");
                    v.Put(KVideoSite.ClientEntry, new KVideoSiteClient { ClientId = "x.apps.googleusercontent.com", ClientSecret = "s" });
                    v.Put("oauth:" + a.Id, new KVideoSiteTokens { AccessToken = "tok", RefreshToken = "r", ExpiresAt = KT.NowSecs + 3600, Scope = string.Join(" ", KVideoSite.Scopes), GrantedAt = KT.NowSecs });
                    var vids = Enumerable.Range(0, 120).Select(i => "vid" + i.ToString("000")).ToList();
                    var calls = new List<string>(); bool failPage2 = true;
                    var saved = KHttp.Transport;
                    KHttp.Transport = req =>
                    {
                        var u = req.RequestUri;
                        var q = u.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries).Select(x => x.Split('=', 2)).ToDictionary(x => Uri.UnescapeDataString(x[0]), x => x.Length > 1 ? Uri.UnescapeDataString(x[1]) : "");
                        calls.Add(u.AbsolutePath.Split('/').Last());
                        HttpResponseMessage Ok(object o) => new(HttpStatusCode.OK) { Content = new StringContent(JsonSerializer.Serialize(o)) };
                        if (u.AbsolutePath.EndsWith("/channels")) return Task.FromResult(Ok(new { items = new[] { new { id = "UCme", snippet = new { title = "Me", customUrl = "@me" }, statistics = new { subscriberCount = "1000" }, contentDetails = new { relatedPlaylists = new { uploads = "UUme" } } } } }));
                        if (u.AbsolutePath.EndsWith("/playlistItems"))
                        {
                            int page = int.Parse(q.GetValueOrDefault("pageToken", "0"));
                            if (page == 2 && failPage2) { failPage2 = false; throw new HttpRequestException("offline"); }
                            var items = vids.Skip(page * 50).Take(50).Select(id => new { contentDetails = new { videoId = id } }).ToArray();
                            return Task.FromResult(page < 2 ? Ok(new { items, nextPageToken = (page + 1).ToString() }) : Ok(new { items }));
                        }
                        if (u.AbsolutePath.EndsWith("/videos"))
                            return Task.FromResult(Ok(new { items = q["id"].Split(',').Select((id, i) => new { id, snippet = new { title = "Video " + id, publishedAt = KT.Iso(1_790_000_000 + i * 3600.0) }, contentDetails = new { duration = "PT3M" }, statistics = new { viewCount = "100", likeCount = "7" } }).ToArray() }));
                        if (u.AbsolutePath.EndsWith("/comments")) return Task.FromResult(Ok(new { id = "reply1", snippet = new { publishedAt = "2026-11-21T12:00:00Z", authorDisplayName = "Me" } }));
                        return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound) { Content = new StringContent("{}") });
                    };
                    try
                    {
                        var vs = new KVideoSite(v, new KQuota(s));
                        var engine = new KSyncEngine(s, new IKConnector[] { vs });
                        var first = await engine.RunNow(a.Id, KStream.Posts);
                        Check("interrupted backfill is offline, keeps its cursor", first.FirstOrDefault()?.StartsWith("offline") == true && s.Lane(a.Id, KStream.Posts)?.Cursor == "2", string.Join(" ", first));
                        await engine.RunNow(a.Id, KStream.Posts);
                        Check("resumes and finishes the backfill", s.Db.One("SELECT COUNT(*) n FROM post").I("n") == 120 && s.Lane(a.Id, KStream.Posts)?.Cursor == null);
                        calls.Clear();
                        await engine.RunNow(a.Id, KStream.Posts);
                        Check("routine run stops after one call", calls.SequenceEqual(new[] { "playlistItems" }), string.Join(",", calls));
                        var r = await vs.Reply(s.Account(a.Id), "p1", "Thanks!");
                        Check("Video site reply posts and charges 50 units", r.id == "reply1" && (new KQuota(s).Status(KPlatform.VideoSite)?.spent ?? 0) >= 50);
                    }
                    finally { KHttp.Transport = saved; }
                }
            }
            catch (Exception e) { Check("checks ran to the end", false, e.ToString()); }
            finally
            {
                foreach (var s in stores) s.Dispose();
                try { Directory.Delete(dir, true); } catch { }
            }
            say(failures == 0 ? "All Kristal checks passed" : failures + " Kristal check(s) failed");
            return failures;
        }
    }
}
