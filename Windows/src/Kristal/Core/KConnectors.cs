using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Tweakaroo.Kristal
{
    // --------------------------------------------------------------- Video site
    // Data API v3 + Analytics v2. Quota: channels/playlistItems/videos/
    // commentThreads 1 unit each, comments.insert 50. Sync only reads; the
    // force-ssl scope exists so replies can be posted from the Inbox.
    public sealed class KVideoSiteClient { public string ClientId { get; set; } public string ClientSecret { get; set; } public bool TestingMode { get; set; } }
    public sealed class KVideoSiteTokens { public string AccessToken { get; set; } public string RefreshToken { get; set; } public double ExpiresAt { get; set; } public string Scope { get; set; } public double GrantedAt { get; set; } }

    public sealed class KVideoSite : IKConnector
    {
        public const string ClientEntry = "client:videoSite";
        public static readonly string[] Scopes = { "https://www.googleapis.com/auth/youtube.readonly", "https://www.googleapis.com/auth/yt-analytics.readonly", "https://www.googleapis.com/auth/youtube.force-ssl" };
        const string Api = "https://www.googleapis.com/youtube/v3";
        readonly KVault vault; readonly KQuota quota;
        public KVideoSite(KVault vault, KQuota quota) { this.vault = vault; this.quota = quota; }
        public KPlatform Platform => KPlatform.VideoSite;
        public KStream[] Streams => new[] { KStream.Profile, KStream.Posts, KStream.Metrics, KStream.Comments, KStream.Audience };
        public double Cadence(KStream s) => s switch { KStream.Profile => 6 * KT.Hour, KStream.Comments => 2 * KT.Hour, KStream.Audience => KT.Day, _ => KT.Hour };

        public async Task Pull(KStream s, KPull p)
        {
            switch (s)
            {
                case KStream.Profile: p.Commit(await Profile(p)); break;
                case KStream.Posts: await Posts(p); break;
                case KStream.Metrics: await Metrics(p); break;
                case KStream.Comments: await Comments(p); break;
                case KStream.Audience: p.Commit(await Audience(p)); break;
            }
        }

        public static double? Duration(string s)
        {
            if (s == null) return null;
            var m = Regex.Match(s, @"^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d+)?)S)?)?$");
            if (!m.Success) return null;
            double G(int i) => m.Groups[i].Success ? double.Parse(m.Groups[i].Value, System.Globalization.CultureInfo.InvariantCulture) : 0;
            return G(1) * 86400 + G(2) * 3600 + G(3) * 60 + G(4);
        }

        // No "is a Short" flag exists: 60 s or less, or tagged #shorts up to 3 min.
        public static (KPostDraft, KMetrics) Video(JsonObject v)
        {
            var sn = v.O("snippet"); var st = v.O("statistics");
            var dur = Duration(v.O("contentDetails").S("duration"));
            bool tagged = Regex.IsMatch((sn.S("title") ?? "") + " " + (sn.S("description") ?? ""), @"#shorts\b", RegexOptions.IgnoreCase);
            bool live = (sn.S("liveBroadcastContent") ?? "none") != "none";
            string kind = live ? "live" : dur.HasValue && (dur <= 60 || (tagged && dur <= 180)) ? "short" : "video";
            string id = v.S("id") ?? "";
            var th = sn.O("thumbnails");
            return (new KPostDraft { ExternalId = id, Kind = kind, Title = sn.S("title") ?? "", Caption = sn.S("description") ?? "",
                                     Permalink = kind == "short" ? "https://www.youtube.com/shorts/" + id : "https://www.youtube.com/watch?v=" + id,
                                     ThumbnailUrl = th.O("medium").S("url") ?? th.O("default").S("url") ?? th.O("high").S("url"), PublishedAt = sn.S("publishedAt") ?? KT.Iso(0), DurationS = dur },
                    new KMetrics { Views = st.N("viewCount"), Likes = st.N("likeCount"), Comments = st.N("commentCount") });
        }

        async Task<KBatch> Profile(KPull p)
        {
            p.Spend(1);
            var r = await Get(p.Account, Api + "/channels", new() { ["part"] = "snippet,statistics,contentDetails", ["mine"] = "true" });
            var ch = r.A("items").FirstOrDefault() ?? throw new KAuthBroken("This provider sign-in has no video site channel");
            var st = ch.O("statistics");
            var b = new KBatch { Profile = new KProfileDraft { Followers = st.B("hiddenSubscriberCount") ? null : st.N("subscriberCount"), TotalViews = st.N("viewCount"), PostCount = st.N("videoCount") },
                                 Handle = ch.O("snippet").S("customUrl"), DisplayName = ch.O("snippet").S("title") };
            var up = ch.O("contentDetails").O("relatedPlaylists").S("uploads");
            if (up != null) b.Meta["uploadsPlaylistId"] = up;
            return b;
        }

        // Newest first; routine runs stop at the first page of known videos,
        // an interrupted backfill resumes from its saved page token.
        async Task Posts(KPull p)
        {
            p.Account.Meta.TryGetValue("uploadsPlaylistId", out var uploads);
            if (string.IsNullOrEmpty(uploads)) { var b = await Profile(p); p.Commit(b); b.Meta.TryGetValue("uploadsPlaylistId", out uploads); }
            if (string.IsNullOrEmpty(uploads)) return;
            bool resuming = p.Cursor != null;
            string token = p.Cursor;
            do
            {
                p.Spend(1);
                var q = new Dictionary<string, string> { ["part"] = "contentDetails", ["playlistId"] = uploads, ["maxResults"] = "50" };
                if (token != null) q["pageToken"] = token;
                var page = await Get(p.Account, Api + "/playlistItems", q);
                var ids = page.A("items").Select(i => i.O("contentDetails").S("videoId")).Where(x => x != null).ToList();
                string next = page.S("nextPageToken");
                if (!resuming && ids.Count > 0 && p.KnownPosts(ids).Count == ids.Count) return;
                var batch = new KBatch { Cursor = next };
                if (ids.Count > 0)
                {
                    p.Spend(1);
                    var vids = await Get(p.Account, Api + "/videos", new() { ["part"] = "snippet,statistics,contentDetails", ["id"] = string.Join(",", ids) });
                    foreach (var v in vids.A("items")) { var (post, m) = Video(v); batch.Posts.Add(post); batch.Metrics.Add((post.ExternalId, m)); }
                }
                p.Commit(batch);
                token = next;
            } while (token != null);
        }

        async Task Metrics(KPull p)
        {
            for (int round = 0; round < 10; round++)
            {
                var due = p.DuePosts(50);
                if (due.Count == 0) return;
                p.Spend(1);
                var vids = await Get(p.Account, Api + "/videos", new() { ["part"] = "statistics", ["id"] = string.Join(",", due) });
                var got = vids.A("items").GroupBy(v => v.S("id") ?? "").ToDictionary(g => g.Key, g => g.First());
                var b = new KBatch();
                foreach (var id in due) b.Metrics.Add((id, got.TryGetValue(id, out var v) ? Video(v).Item2 : KMetrics.None));
                p.Commit(b);
            }
        }

        async Task Comments(KPull p)
        {
            bool resuming = p.Cursor != null;
            string token = p.Cursor;
            for (int page = 0; page < 20; page++)
            {
                p.Spend(1);
                var q = new Dictionary<string, string> { ["part"] = "snippet,replies", ["allThreadsRelatedToChannelId"] = p.Account.ExternalId, ["maxResults"] = "100", ["order"] = "time", ["textFormat"] = "plainText" };
                if (token != null) q["pageToken"] = token;
                var r = await Get(p.Account, Api + "/commentThreads", q);
                var b = new KBatch { Cursor = r.S("nextPageToken") };
                foreach (var t in r.A("items"))
                {
                    var sn = t.O("snippet"); var top = sn.O("topLevelComment"); string vid = sn.S("videoId");
                    KCommentDraft C(string id, JsonObject s, string parent, long? replies)
                    {
                        string up = s.S("updatedAt"), pub = s.S("publishedAt") ?? KT.Iso(DateTime.UtcNow);
                        return new KCommentDraft { ExternalId = id, PostExternalId = vid, ParentExternalId = parent, AuthorName = s.S("authorDisplayName") ?? "unknown",
                                                   AuthorExternalId = s.O("authorChannelId").S("value"), Body = s.S("textOriginal") ?? s.S("textDisplay") ?? "",
                                                   LikeCount = s.N("likeCount"), ReplyCount = replies, PublishedAt = pub, EditedAt = up != pub ? up : null };
                    }
                    if (top.S("id") != null) b.Comments.Add(C(top.S("id"), top.O("snippet"), null, sn.N("totalReplyCount")));
                    foreach (var rp in t.O("replies").A("comments")) if (rp.S("id") != null) b.Comments.Add(C(rp.S("id"), rp.O("snippet"), top.S("id"), null));
                }
                var fb = p.Commit(b);
                if (b.Cursor == null) return;
                if (!resuming && fb.Comments.Fresh == 0 && fb.Comments.Changed == 0) return;
                token = b.Cursor;
            }
        }

        async Task<KBatch> Audience(KPull p)
        {
            var end = p.Now().AddDays(-2); var start = end.AddDays(-27);
            string ws = KT.DayKey(start), we = KT.DayKey(end);
            const string url = "https://youtubeanalytics.googleapis.com/v2/reports";
            Dictionary<string, string> Q(params (string, string)[] extra) { var d = new Dictionary<string, string> { ["ids"] = "channel==MINE", ["startDate"] = ws, ["endDate"] = we }; foreach (var (k, v) in extra) d[k] = v; return d; }
            static List<Dictionary<string, JsonNode>> Rows(JsonObject r)
            {
                var names = r.A("columnHeaders").Select(h => h.S("name")).ToList();
                return (r["rows"] as JsonArray)?.OfType<JsonArray>().Select(row => names.Select((n, i) => (n, row[i])).ToDictionary(x => x.n, x => x.Item2)).ToList() ?? new();
            }
            var ag = Rows(await Get(p.Account, url, Q(("metrics", "viewerPercentage"), ("dimensions", "ageGroup,gender"))));
            var totalRows = Rows(await Get(p.Account, url, Q(("metrics", "views"))));
            double total = totalRows.FirstOrDefault()?.GetValueOrDefault("views")?.GetValue<double>() ?? 0;
            var countries = Rows(await Get(p.Account, url, Q(("metrics", "views"), ("dimensions", "country"), ("sort", "-views"), ("maxResults", "25"))));
            var b = new KBatch();
            var byAge = new Dictionary<string, double>(); var byGender = new Dictionary<string, double>();
            var gname = new Dictionary<string, string> { ["female"] = "female", ["male"] = "male", ["user_specified"] = "other" };
            foreach (var r in ag)
            {
                string age = (r["ageGroup"]?.ToString() ?? "").Replace("age", "").Replace("-", "–");
                string g = gname.GetValueOrDefault(r["gender"]?.ToString() ?? "", r["gender"]?.ToString() ?? "");
                double share = (r["viewerPercentage"]?.GetValue<double>() ?? 0) / 100;
                b.Audience.Add(new KSliceDraft { Dimension = "age_gender", Bucket = age + "|" + g, Share = share, WindowStart = ws, WindowEnd = we });
                byAge[age] = byAge.GetValueOrDefault(age) + share; byGender[g] = byGender.GetValueOrDefault(g) + share;
            }
            foreach (var kv in byAge) b.Audience.Add(new KSliceDraft { Dimension = "age", Bucket = kv.Key, Share = kv.Value, WindowStart = ws, WindowEnd = we });
            foreach (var kv in byGender) b.Audience.Add(new KSliceDraft { Dimension = "gender", Bucket = kv.Key, Share = kv.Value, WindowStart = ws, WindowEnd = we });
            if (total > 0) foreach (var r in countries) b.Audience.Add(new KSliceDraft { Dimension = "country", Bucket = r["country"]?.ToString() ?? "", Share = (r["views"]?.GetValue<double>() ?? 0) / total, WindowStart = ws, WindowEnd = we });
            return b;
        }

        // Posts a public reply under a comment; the caller confirms the text first.
        public async Task<(string id, string at, string author)> Reply(KAccount a, string parent, string text)
        {
            var t = vault.Get<KVideoSiteTokens>(a.VaultRef ?? "oauth:" + a.Id);
            if (t == null || !(t.Scope ?? "").Contains("youtube.force-ssl")) throw new KAuthBroken("This video site sign-in can't post replies yet. Reconnect the channel in Kristal › Accounts.");
            quota?.Spend(KPlatform.VideoSite, 50, DateTime.UtcNow, true);
            var r = await Call(a, Api + "/comments", new() { ["part"] = "snippet" }, "POST", new JsonObject { ["snippet"] = new JsonObject { ["parentId"] = parent, ["textOriginal"] = text } });
            return (r.S("id") ?? KID.Random("reply"), r.O("snippet").S("publishedAt") ?? KT.Iso(DateTime.UtcNow), r.O("snippet").S("authorDisplayName") ?? a.DisplayName);
        }

        public static async Task<KVideoSiteTokens> Exchange(Dictionary<string, string> form, KVideoSiteTokens prior)
        {
            var r = await KHttp.Send(KHttp.Request("https://oauth2.googleapis.com/token", "POST", form: form));
            if (r.Status != 200 || r.Json.S("access_token") == null)
            {
                string reason = r.Json.S("error") ?? r.Status.ToString();
                throw new KAuthBroken(reason == "invalid_grant" ? "The provider revoked or expired this sign-in; reconnect the channel" : "Provider sign-in failed: " + reason);
            }
            double now = KT.NowSecs;
            return new KVideoSiteTokens { AccessToken = r.Json.S("access_token"), RefreshToken = r.Json.S("refresh_token") ?? prior?.RefreshToken ?? "", ExpiresAt = now + (r.Json.N("expires_in") ?? 3600),
                                       Scope = r.Json.S("scope") ?? prior?.Scope ?? "", GrantedAt = r.Json.S("refresh_token") != null ? now : prior?.GrantedAt ?? now };
        }

        async Task<string> Token(KAccount a, bool force)
        {
            string reference = a.VaultRef ?? "oauth:" + a.Id;
            var c = vault.Get<KVideoSiteClient>(ClientEntry); var t = vault.Get<KVideoSiteTokens>(reference);
            if (c == null || t == null) throw new KAuthBroken("No saved sign-in for this channel; reconnect it");
            if (!force && t.ExpiresAt - KT.NowSecs > 120) return t.AccessToken;
            var fresh = await Exchange(new() { ["grant_type"] = "refresh_token", ["refresh_token"] = t.RefreshToken, ["client_id"] = c.ClientId, ["client_secret"] = c.ClientSecret }, t);
            vault.Put(reference, fresh);
            return fresh.AccessToken;
        }

        Task<JsonObject> Get(KAccount a, string url, Dictionary<string, string> q) => Call(a, url, q);

        async Task<JsonObject> Call(KAccount a, string url, Dictionary<string, string> q, string method = "GET", JsonNode body = null)
        {
            for (int attempt = 0; attempt < 2; attempt++)
            {
                string tok = await Token(a, attempt > 0);
                var r = await KHttp.Send(KHttp.Request(url, method, q, new Dictionary<string, string> { ["Authorization"] = "Bearer " + tok }, json: body));
                if (r.Status == 401 && attempt == 0) continue;
                if (r.Status >= 200 && r.Status < 300) return r.Json;
                var err = r.Json.O("error");
                string reason = err.A("errors").FirstOrDefault()?.S("reason") ?? err.S("status") ?? r.Status.ToString();
                if (r.Status == 401) throw new KAuthBroken("The provider rejected the saved sign-in; reconnect the channel");
                if (reason == "quotaExceeded" || reason == "dailyLimitExceeded")
                {
                    double until = quota?.Exhaust(KPlatform.VideoSite, DateTime.UtcNow) ?? KT.NowSecs + 6 * KT.Hour;
                    throw new KRateLimited(until - KT.NowSecs, "The video site reports the daily quota is used up");
                }
                if (r.Status == 429 || reason.EndsWith("ateLimitExceeded"))
                    throw new KRateLimited(r.Raw.Headers.RetryAfter?.Delta?.TotalSeconds ?? 15 * KT.Minute, "The video site asked us to slow down");
                if (reason == "commentsDisabled" && method == "GET") return new JsonObject { ["items"] = new JsonArray() };
                if (reason == "forbidden" || reason == "insufficientPermissions") throw new KAuthBroken("Missing permission (" + reason + "); reconnect and approve all requested access");
                throw new KSyncException("Video site " + r.Status + ": " + (err.S("message") ?? reason));
            }
            throw new KAuthBroken("The provider rejected the refreshed sign-in");
        }

        public static async Task<KAccount> Connect(KStore store, KVault vault, Action<string> open)
        {
            var c = vault.Get<KVideoSiteClient>(ClientEntry) ?? throw new KSyncException("Add your cloud OAuth client first");
            var res = await KLoopback.Authorize(false, open, (redirect, state, challenge) => KLoopback.Url("https://accounts.google.com/o/oauth2/v2/auth",
                ("client_id", c.ClientId), ("redirect_uri", redirect), ("response_type", "code"), ("scope", string.Join(" ", Scopes)),
                ("code_challenge", challenge), ("code_challenge_method", "S256"), ("state", state), ("access_type", "offline"), ("prompt", "consent")));
            var tokens = await Exchange(new() { ["grant_type"] = "authorization_code", ["code"] = res.Code, ["code_verifier"] = res.Verifier, ["redirect_uri"] = res.RedirectUri,
                                                ["client_id"] = c.ClientId, ["client_secret"] = c.ClientSecret }, null);
            var r = await KHttp.Send(KHttp.Request(Api + "/channels", query: new Dictionary<string, string> { ["part"] = "snippet,contentDetails", ["mine"] = "true" },
                                                   headers: new Dictionary<string, string> { ["Authorization"] = "Bearer " + tokens.AccessToken }));
            var ch = r.Json.A("items").FirstOrDefault();
            if (ch?.S("id") == null) throw new KSyncException("Signed in, but that provider account has no video site channel");
            string id = KID.Stable("a", "videoSite", ch.S("id"));
            vault.Put("oauth:" + id, tokens);
            var a = store.UpsertAccount(KPlatform.VideoSite, ch.S("id"), ch.O("snippet").S("customUrl") ?? ch.S("id"), ch.O("snippet").S("title") ?? ch.S("id"), "oauth", "oauth:" + id,
                                        new() { ["uploadsPlaylistId"] = ch.O("contentDetails").O("relatedPlaylists").S("uploads") ?? "" });
            store.SetHealth(a.Id, "ok", null);
            return a;
        }
    }

    // ---------------------------------------------------------- Short-video app
    // Login Kit for Desktop + Display API v2. Offered: profile, follower
    // counts, public videos with view/like/comment/share counts. Not offered:
    // comments, saves, demographics. Access tokens last 2 h; refresh tokens
    // 180 days and rotate on every refresh, so the new pair is saved first.
    public sealed class KShortVideoClient { public string ClientKey { get; set; } public string ClientSecret { get; set; } }
    public sealed class KShortVideoTokens { public string AccessToken { get; set; } public string RefreshToken { get; set; } public double ExpiresAt { get; set; } public double RefreshExpiresAt { get; set; } public string Scope { get; set; } public string OpenId { get; set; } public double GrantedAt { get; set; } }

    public sealed class KShortVideo : IKConnector
    {
        public const string ClientEntry = "client:shortVideo";
        public static readonly string[] Scopes = { "user.info.basic", "user.info.profile", "user.info.stats", "video.list" };
        const string Api = "https://open.tiktokapis.com/v2";
        const string Fields = "id,title,video_description,duration,cover_image_url,share_url,create_time,like_count,comment_count,share_count,view_count";
        readonly KVault vault;
        public KShortVideo(KVault vault) { this.vault = vault; }
        public KPlatform Platform => KPlatform.ShortVideo;
        public KStream[] Streams => new[] { KStream.Profile, KStream.Posts, KStream.Metrics };
        public double Cadence(KStream s) => s == KStream.Profile ? 6 * KT.Hour : KT.Hour;

        public async Task Pull(KStream s, KPull p)
        {
            if (s == KStream.Profile) p.Commit(await Profile(p.Account));
            else if (s == KStream.Posts) await Posts(p);
            else if (s == KStream.Metrics) await Metrics(p);
        }

        public async Task<KBatch> Profile(KAccount a)
        {
            var d = (await Call(a, "GET", "/user/info/?fields=open_id,display_name,username,avatar_url,follower_count,following_count,likes_count,video_count")).O("user");
            var b = new KBatch { Profile = new KProfileDraft { Followers = d.N("follower_count"), Following = d.N("following_count"), PostCount = d.N("video_count") },
                                 Handle = d.S("username") != null ? "@" + d.S("username") : null, DisplayName = d.S("display_name") };
            if (d.N("likes_count") is long l) b.Meta["totalLikes"] = l.ToString();
            return b;
        }

        public static KPostDraft Post(JsonObject v) => new()
        {
            ExternalId = v.S("id") ?? "", Kind = "short", Title = v.S("title") ?? "", Caption = v.S("video_description") ?? "", Permalink = v.S("share_url"),
            ThumbnailUrl = v.S("cover_image_url"), PublishedAt = KT.Iso(v.N("create_time") ?? 0), DurationS = v.N("duration"),
        };
        public static KMetrics Counts(JsonObject v) => new() { Views = v.N("view_count"), Likes = v.N("like_count"), Comments = v.N("comment_count"), Shares = v.N("share_count") };

        async Task Posts(KPull p)
        {
            bool resuming = p.Cursor != null;
            string cursor = p.Cursor;
            for (int page = 0; page < 100; page++)
            {
                var body = new JsonObject { ["max_count"] = 20 };
                if (cursor != null && long.TryParse(cursor, out var c)) body["cursor"] = c;
                var d = await Call(p.Account, "POST", "/video/list/?fields=" + Fields, body);
                var vids = d.A("videos");
                string next = d.B("has_more") ? d.S("cursor") : null;
                var ids = vids.Select(v => v.S("id")).Where(x => x != null).ToList();
                if (!resuming && ids.Count > 0 && p.KnownPosts(ids).Count == ids.Count) return;
                var b = new KBatch { Cursor = next };
                foreach (var v in vids) { b.Posts.Add(Post(v)); b.Metrics.Add((v.S("id") ?? "", Counts(v))); }
                p.Commit(b);
                if (next == null) return;
                cursor = next;
            }
        }

        async Task Metrics(KPull p)
        {
            for (int round = 0; round < 15; round++)
            {
                var due = p.DuePosts(20);
                if (due.Count == 0) return;
                var d = await Call(p.Account, "POST", "/video/query/?fields=id,like_count,comment_count,share_count,view_count",
                                   new JsonObject { ["filters"] = new JsonObject { ["video_ids"] = new JsonArray(due.Select(x => (JsonNode)x).ToArray()) } });
                var got = d.A("videos").GroupBy(v => v.S("id") ?? "").ToDictionary(g => g.Key, g => g.First());
                var b = new KBatch();
                foreach (var id in due) b.Metrics.Add((id, got.TryGetValue(id, out var v) ? Counts(v) : KMetrics.None));
                p.Commit(b);
            }
        }

        public static async Task<KShortVideoTokens> Tokens(Dictionary<string, string> form)
        {
            var r = await KHttp.Send(KHttp.Request(Api + "/oauth/token/", "POST", form: form));
            if (r.Status != 200 || r.Json.S("access_token") == null)
                throw new KAuthBroken("Short-video app sign-in failed: " + (r.Json.S("error_description") ?? r.Json.S("error") ?? r.Status.ToString()) + ". Reconnect the account.");
            double now = KT.NowSecs;
            return new KShortVideoTokens { AccessToken = r.Json.S("access_token"), RefreshToken = r.Json.S("refresh_token") ?? "", ExpiresAt = now + (r.Json.N("expires_in") ?? 7200),
                                       RefreshExpiresAt = now + (r.Json.N("refresh_expires_in") ?? 180 * 86400), Scope = r.Json.S("scope") ?? "", OpenId = r.Json.S("open_id") ?? "", GrantedAt = now };
        }

        async Task<string> Token(KAccount a, bool force)
        {
            string reference = a.VaultRef ?? "oauth:" + a.Id;
            var t = vault.Get<KShortVideoTokens>(reference); var c = vault.Get<KShortVideoClient>(ClientEntry);
            if (t == null || c == null) throw new KAuthBroken("No saved short-video app sign-in; reconnect the account");
            double now = KT.NowSecs;
            if (!force && t.ExpiresAt - now > 300) return t.AccessToken;
            if (t.RefreshExpiresAt <= now) throw new KAuthBroken("Short-video app sign-in expired after 180 days; reconnect the account");
            var fresh = await Tokens(new() { ["client_key"] = c.ClientKey, ["client_secret"] = c.ClientSecret, ["grant_type"] = "refresh_token", ["refresh_token"] = t.RefreshToken });
            if (string.IsNullOrEmpty(fresh.OpenId)) fresh.OpenId = t.OpenId;
            fresh.GrantedAt = t.GrantedAt;
            vault.Put(reference, fresh);
            return fresh.AccessToken;
        }

        async Task<JsonObject> Call(KAccount a, string method, string path, JsonNode body = null)
        {
            for (int attempt = 0; attempt < 2; attempt++)
            {
                string tok = await Token(a, attempt > 0);
                var r = await KHttp.Send(KHttp.Request(Api + path, method, headers: new Dictionary<string, string> { ["Authorization"] = "Bearer " + tok }, json: body));
                string code = r.Json.O("error").S("code") ?? (r.Status >= 200 && r.Status < 300 ? "ok" : r.Status.ToString());
                if (code == "ok") return r.Json.O("data");
                if ((code == "access_token_invalid" || r.Status == 401) && attempt == 0) continue;
                if (code == "rate_limit_exceeded" || r.Status == 429) throw new KRateLimited(15 * KT.Minute, "The short-video app asked us to slow down");
                if (code.StartsWith("scope_")) throw new KAuthBroken("A short-video app permission is missing; reconnect and approve all requested access");
                if (code == "access_token_invalid") throw new KAuthBroken("The short-video app rejected the saved sign-in; reconnect the account");
                throw new KSyncException("Short-video app " + code + ": " + (r.Json.O("error").S("message") ?? r.Status.ToString()));
            }
            throw new KAuthBroken("The short-video app rejected the refreshed sign-in");
        }

        public static async Task<KAccount> Connect(KStore store, KVault vault, Action<string> open)
        {
            var c = vault.Get<KShortVideoClient>(ClientEntry) ?? throw new KSyncException("Add your short-video app client key and secret first");
            var res = await KLoopback.Authorize(true, open, (redirect, state, challenge) => KLoopback.Url("https://www.tiktok.com/v2/auth/authorize/",
                ("client_key", c.ClientKey), ("response_type", "code"), ("scope", string.Join(",", Scopes)), ("redirect_uri", redirect), ("state", state),
                ("code_challenge", challenge), ("code_challenge_method", "S256")));
            var t = await Tokens(new() { ["client_key"] = c.ClientKey, ["client_secret"] = c.ClientSecret, ["code"] = res.Code, ["grant_type"] = "authorization_code",
                                         ["redirect_uri"] = res.RedirectUri, ["code_verifier"] = res.Verifier });
            string id = KID.Stable("a", "shortVideo", t.OpenId);
            vault.Put("oauth:" + id, t);
            var a = store.UpsertAccount(KPlatform.ShortVideo, t.OpenId, "Short-video app", "Short-video app", "oauth", "oauth:" + id);
            var b = await new KShortVideo(vault).Profile(a);
            store.PatchAccount(a.Id, b.Handle, b.DisplayName, b.Meta);
            if (b.Profile.HasValue) store.ApplyProfile(a.Id, b.Profile.Value, "api", DateTime.UtcNow);
            store.SetHealth(a.Id, "ok", null);
            return store.Account(a.Id);
        }
    }

    // ---------------------------------------------------------------- Photo app
    // The photo app's API with its own login, for Business/
    // Creator accounts, no linked page needed. The provider only accepts registered
    // https redirect pages, so instead of a sign-in loop the user pastes a
    // long-lived token generated for their own account in the provider's app dashboard;
    // it lasts 60 days and is renewed once a day old with under 50 days left.
    // `views` replaces the deprecated `impressions`; per-post saves are `saved`;
    // albums have no per-post insights; demographics need 100+ followers.
    public sealed class KPhotoAppTokens { public string AccessToken { get; set; } public double ExpiresAt { get; set; } public bool Estimated { get; set; } public double GrantedAt { get; set; } public string UserId { get; set; } }
    public sealed class KGraphException : Exception { public readonly long Code; public KGraphException(long code, string m) : base("Photo app " + code + ": " + m) { Code = code; } }

    public sealed class KPhotoApp : IKConnector
    {
        public const string Graph = "https://graph.instagram.com", Version = "v23.0";
        const string MediaFields = "id,caption,media_type,media_product_type,permalink,thumbnail_url,media_url,timestamp,like_count,comments_count";
        readonly KVault vault; readonly KQuota quota;
        public KPhotoApp(KVault vault, KQuota quota) { this.vault = vault; this.quota = quota; }
        public KPlatform Platform => KPlatform.PhotoApp;
        public KStream[] Streams => new[] { KStream.Profile, KStream.Posts, KStream.Metrics, KStream.Comments, KStream.Audience };
        public double Cadence(KStream s) => s switch { KStream.Profile => 6 * KT.Hour, KStream.Comments => 2 * KT.Hour, KStream.Audience => KT.Day, _ => KT.Hour };

        public async Task Pull(KStream s, KPull p)
        {
            switch (s)
            {
                case KStream.Profile:
                    p.Spend(1);
                    var me = await Call(p.Account, "/me", new() { ["fields"] = "user_id,username,name,followers_count,follows_count,media_count" });
                    p.Commit(new KBatch { Profile = new KProfileDraft { Followers = me.N("followers_count"), Following = me.N("follows_count"), PostCount = me.N("media_count") },
                                          Handle = me.S("username") != null ? "@" + me.S("username") : null, DisplayName = me.S("name") });
                    break;
                case KStream.Posts: await Posts(p); break;
                case KStream.Metrics: await Metrics(p); break;
                case KStream.Comments: await Comments(p); break;
                case KStream.Audience: await Audience(p); break;
            }
        }

        public static KPostDraft Post(JsonObject m)
        {
            string product = m.S("media_product_type"), type = m.S("media_type");
            string kind = product == "STORY" ? "story" : product == "REELS" ? "clip" : type == "CAROUSEL_ALBUM" ? "carousel" : type == "VIDEO" ? "video" : "image";
            var ts = KT.Parse(m.S("timestamp")) ?? DateTime.UtcNow;
            return new KPostDraft { ExternalId = m.S("id") ?? "", Kind = kind, Caption = m.S("caption") ?? "", Permalink = m.S("permalink"),
                                    ThumbnailUrl = m.S("thumbnail_url") ?? (type == "VIDEO" ? null : m.S("media_url")), PublishedAt = KT.Iso(ts),
                                    ExpiresAt = kind == "story" ? KT.Iso(ts.AddDays(1)) : null };
        }

        async Task Posts(KPull p)
        {
            string uid = p.Account.ExternalId;
            bool resuming = p.Cursor != null;
            if (!resuming)
            {
                // Stories vanish after 24 h, so they're read on every run.
                p.Spend(1);
                JsonObject st;
                try { st = await Call(p.Account, "/" + uid + "/stories", new() { ["fields"] = "id,caption,media_type,permalink,thumbnail_url,media_url,timestamp" }); } catch (KGraphException) { st = new JsonObject(); }
                var list = st.A("data");
                if (list.Count > 0) { var b = new KBatch(); foreach (var s in list) { s["media_product_type"] = "STORY"; b.Posts.Add(Post(s)); } p.Commit(b); }
            }
            string after = p.Cursor;
            for (int page = 0; page < 60; page++)
            {
                p.Spend(1);
                var q = new Dictionary<string, string> { ["fields"] = MediaFields, ["limit"] = "50" };
                if (after != null) q["after"] = after;
                var r = await Call(p.Account, "/" + uid + "/media", q);
                var items = r.A("data");
                string next = r.O("paging")["next"] != null ? r.O("paging").O("cursors").S("after") : null;
                var ids = items.Select(i => i.S("id")).Where(x => x != null).ToList();
                if (!resuming && ids.Count > 0 && p.KnownPosts(ids).Count == ids.Count) return;
                var b = new KBatch { Cursor = next };
                foreach (var i in items) { b.Posts.Add(Post(i)); b.Metrics.Add((i.S("id") ?? "", new KMetrics { Likes = i.N("like_count"), Comments = i.N("comments_count") })); }
                p.Commit(b);
                if (next == null) return;
                after = next;
            }
        }

        // One insights call per due post, picked by the decaying cadence.
        async Task Metrics(KPull p)
        {
            var outList = new List<(string, KMetrics)>();
            foreach (var id in p.DuePosts(40))
            {
                p.Spend(1);
                string kind = p.PostKind(id);
                try
                {
                    if (kind == "carousel")
                    {
                        var m = await Call(p.Account, "/" + id, new() { ["fields"] = "like_count,comments_count" });
                        outList.Add((id, new KMetrics { Likes = m.N("like_count"), Comments = m.N("comments_count") }));
                    }
                    else
                    {
                        string metric = kind == "story" ? "views,reach,shares,replies" : "views,reach,likes,comments,shares,saved";
                        var r = await Call(p.Account, "/" + id + "/insights", new() { ["metric"] = metric });
                        long? V(string name)
                        {
                            var row = r.A("data").FirstOrDefault(x => x.S("name") == name);
                            if (row == null) return null;
                            return (row["values"] as JsonArray)?.OfType<JsonObject>().FirstOrDefault()?.N("value") ?? row.O("total_value").N("value");
                        }
                        outList.Add((id, new KMetrics { Views = V("views"), Likes = V("likes"), Comments = V("comments") ?? V("replies"), Shares = V("shares"), Saves = V("saved") }));
                    }
                }
                catch (KGraphException e) when (e.Code == 10 || e.Code == 100) { outList.Add((id, KMetrics.None)); }   // too few viewers, deleted, or an expired story
                if (outList.Count == 10) { var b = new KBatch(); b.Metrics.AddRange(outList); p.Commit(b); outList.Clear(); }
            }
            if (outList.Count > 0) { var b = new KBatch(); b.Metrics.AddRange(outList); p.Commit(b); }
        }

        async Task Comments(KPull p)
        {
            string owner = p.Account.Handle.TrimStart('@');
            foreach (var id in p.RecentPosts(30, 40).Where(x => p.PostKind(x) != "story").Take(15))
            {
                p.Spend(1);
                JsonObject r;
                try { r = await Call(p.Account, "/" + id + "/comments", new() { ["fields"] = "id,text,username,timestamp,like_count,replies{id,text,username,timestamp,like_count}", ["limit"] = "50" }); }
                catch (KGraphException e) when (e.Code == 100) { continue; }
                var b = new KBatch { CommentOwner = owner };
                foreach (var c in r.A("data"))
                {
                    string cid = c.S("id") ?? "";
                    var reps = c.O("replies").A("data");
                    b.Comments.Add(new KCommentDraft { ExternalId = cid, PostExternalId = id, AuthorName = c.S("username") ?? "unknown", AuthorExternalId = c.S("username"), Body = c.S("text") ?? "",
                                                       LikeCount = c.N("like_count"), ReplyCount = reps.Count, PublishedAt = KT.Iso(KT.Parse(c.S("timestamp")) ?? DateTime.UtcNow) });
                    foreach (var x in reps)
                        b.Comments.Add(new KCommentDraft { ExternalId = x.S("id") ?? "", PostExternalId = id, ParentExternalId = cid, AuthorName = x.S("username") ?? "unknown", AuthorExternalId = x.S("username"),
                                                           Body = x.S("text") ?? "", LikeCount = x.N("like_count"), PublishedAt = KT.Iso(KT.Parse(x.S("timestamp")) ?? DateTime.UtcNow) });
                }
                if (b.Comments.Count > 0) p.Commit(b);
            }
        }

        async Task Audience(KPull p)
        {
            string we = KT.DayKey(p.Now()), ws = KT.DayKey(p.Now().AddDays(-30));
            var b = new KBatch();
            var gender = new Dictionary<string, string> { ["F"] = "female", ["M"] = "male", ["U"] = "other" };
            foreach (var breakdown in new[] { "age", "gender", "country", "city" })
            {
                p.Spend(1);
                JsonObject r;
                try { r = await Call(p.Account, "/" + p.Account.ExternalId + "/insights", new() { ["metric"] = "follower_demographics", ["period"] = "lifetime", ["metric_type"] = "total_value", ["timeframe"] = "this_month", ["breakdown"] = breakdown }); }
                catch (KGraphException e) when (e.Code == 10 || e.Code == 100) { continue; }   // under 100 followers
                var results = r.A("data").FirstOrDefault()?.O("total_value").A("breakdowns").FirstOrDefault()?.A("results") ?? new List<JsonObject>();
                double total = results.Sum(x => (double)(x.N("value") ?? 0));
                if (total <= 0) continue;
                foreach (var x in results)
                {
                    string raw = (x["dimension_values"] as JsonArray)?.FirstOrDefault()?.ToString() ?? "";
                    string bucket = breakdown == "gender" ? gender.GetValueOrDefault(raw, raw) : breakdown == "age" ? raw.Replace("-", "–").Replace("+", "–") : raw;
                    b.Audience.Add(new KSliceDraft { Dimension = breakdown, Bucket = bucket, Share = (x.N("value") ?? 0) / total, WindowStart = ws, WindowEnd = we });
                }
            }
            p.Commit(b);
        }

        public async Task<string> Reply(KAccount a, string comment, string text)
        {
            quota?.Spend(KPlatform.PhotoApp, 1, DateTime.UtcNow, true);
            return (await Call(a, "/" + comment + "/replies", new() { ["message"] = text }, "POST")).S("id") ?? KID.Random("reply");
        }

        async Task<string> Token(KAccount a)
        {
            string reference = a.VaultRef ?? "oauth:" + a.Id;
            var t = vault.Get<KPhotoAppTokens>(reference) ?? throw new KAuthBroken("No saved photo app token; reconnect the account");
            double now = KT.NowSecs;
            if (t.ExpiresAt <= now) throw new KAuthBroken("The photo app token expired; generate a new one in the provider's app dashboard");
            if (now - t.GrantedAt > KT.Day && t.ExpiresAt - now < 50 * KT.Day)
            {
                var r = await KHttp.Send(KHttp.Request(Graph + "/refresh_access_token", query: new Dictionary<string, string> { ["grant_type"] = "ig_refresh_token", ["access_token"] = t.AccessToken }));
                if (r.Status == 200 && r.Json.S("access_token") is string fresh)
                {
                    t = new KPhotoAppTokens { AccessToken = fresh, ExpiresAt = now + (r.Json.N("expires_in") ?? 60 * 86400), Estimated = false, GrantedAt = now, UserId = t.UserId };
                    vault.Put(reference, t);
                }
            }
            return t.AccessToken;
        }

        public static JsonObject Parse(KHttp.Reply r)
        {
            if (r.Status >= 200 && r.Status < 300 && r.Json["error"] == null) return r.Json;
            var e = r.Json.O("error");
            long code = e.N("code") ?? r.Status;
            string msg = e.S("message") ?? r.Status.ToString();
            if (code == 190) throw new KAuthBroken("The photo app rejected the token (expired or revoked); paste a new one from the provider's app dashboard");
            if (code is 4 or 17 or 32 or 613 || r.Status == 429) throw new KRateLimited(KT.Hour, "The photo app hourly call limit reached");
            if (code == 200 || (code == 10 && msg.ToLowerInvariant().Contains("permission"))) throw new KAuthBroken("Photo app permission missing: " + msg);
            throw new KGraphException(code, msg);
        }

        async Task<JsonObject> Call(KAccount a, string path, Dictionary<string, string> q, string method = "GET")
        {
            q["access_token"] = await Token(a);
            return Parse(await KHttp.Send(KHttp.Request(Graph + "/" + Version + path, method, q)));
        }

        public static async Task<KAccount> Connect(KStore store, KVault vault, string token)
        {
            string tok = (token ?? "").Trim();
            if (tok.Length < 20) throw new KSyncException("That doesn't look like a photo app access token");
            var me = Parse(await KHttp.Send(KHttp.Request(Graph + "/" + Version + "/me", query: new Dictionary<string, string> { ["fields"] = "user_id,username,name,account_type,followers_count,follows_count,media_count", ["access_token"] = tok })));
            string uid = me.S("user_id") ?? throw new KSyncException("The photo app didn't return an account for this token");
            string id = KID.Stable("a", "photoApp", uid);
            double now = KT.NowSecs;
            vault.Put("oauth:" + id, new KPhotoAppTokens { AccessToken = tok, ExpiresAt = now + 60 * KT.Day, Estimated = true, GrantedAt = now, UserId = uid });
            var a = store.UpsertAccount(KPlatform.PhotoApp, uid, "@" + (me.S("username") ?? uid), me.S("name") ?? me.S("username") ?? uid, "oauth", "oauth:" + id,
                                        new() { ["accountType"] = me.S("account_type") ?? "" });
            store.ApplyProfile(a.Id, new KProfileDraft { Followers = me.N("followers_count"), Following = me.N("follows_count"), PostCount = me.N("media_count") }, "api", DateTime.UtcNow);
            store.SetHealth(a.Id, "ok", null);
            return a;
        }
    }
}
