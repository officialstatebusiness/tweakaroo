using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Tweakaroo.Kristal
{
    // Manual import: the way in for anything a live connection doesn't cover
    // (the microblog app, personal photo-app accounts, short-video app comments and audience, DMs). The
    // file's columns are matched to model fields by name, the preview is shown,
    // and rows go through the same apply functions a live sync uses. The file's
    // SHA-256 is recorded per account, so importing it twice changes nothing.
    public static class KTabular
    {
        // A small state machine: quotes, doubled quotes, embedded newlines,
        // BOM, and whichever of , ; or tab dominates the header line.
        public static List<Dictionary<string, string>> Csv(string text)
        {
            string src = text.TrimStart('﻿');
            if (!src.EndsWith("\n")) src += "\n";
            string first = src.Split('\n')[0];
            char delim = new[] { ',', ';', '\t' }.OrderByDescending(d => first.Count(c => c == d)).First();
            var records = new List<List<string>>(); var rec = new List<string>(); var field = new StringBuilder(); bool quoted = false;
            for (int i = 0; i < src.Length; i++)
            {
                char ch = src[i];
                if (quoted)
                {
                    if (ch == '"') { if (i + 1 < src.Length && src[i + 1] == '"') { field.Append('"'); i++; } else quoted = false; }
                    else field.Append(ch);
                }
                else if (ch == '"' && field.Length == 0) quoted = true;
                else if (ch == delim) { rec.Add(field.ToString()); field.Clear(); }
                else if (ch == '\n' || ch == '\r')
                {
                    if (ch == '\r' && i + 1 < src.Length && src[i + 1] == '\n') i++;
                    rec.Add(field.ToString()); field.Clear(); records.Add(rec); rec = new List<string>();
                }
                else field.Append(ch);
            }
            var rows = records.Where(r => r.Any(c => c.Trim().Length > 0)).ToList();
            if (rows.Count == 0) return new();
            var header = rows[0].Select(h => h.Trim()).ToList();
            return rows.Skip(1).Select(r =>
            {
                var d = new Dictionary<string, string>();
                for (int c = 0; c < header.Count; c++) d.TryAdd(header[c], c < r.Count ? r[c].Trim() : "");
                return d;
            }).ToList();
        }

        // JSON exports: the largest array of objects anywhere in the document,
        // with nested objects and one-item arrays flattened to dotted keys.
        public static List<Dictionary<string, string>> Json(string text)
        {
            JsonNode doc; try { doc = JsonNode.Parse(text.TrimStart('﻿')); } catch { return new(); }
            List<JsonObject> best = new();
            void Visit(JsonNode v, int depth)
            {
                if (depth > 6 || v == null) return;
                if (v is JsonArray a)
                {
                    var objs = a.OfType<JsonObject>().ToList();
                    if (objs.Count > best.Count) best = objs;
                    foreach (var x in a.Take(3)) Visit(x, depth + 1);
                }
                else if (v is JsonObject o) foreach (var kv in o) Visit(kv.Value, depth + 1);
            }
            Visit(doc, 0);
            return best.Select(o => { var r = new Dictionary<string, string>(); Flatten(o, "", r, 0); return r; }).ToList();
        }

        static void Flatten(JsonNode v, string prefix, Dictionary<string, string> outRow, int depth)
        {
            if (v == null) return;
            if (v is JsonArray a)
            {
                if (a.Count == 1) Flatten(a[0], prefix, outRow, depth + 1);
                else if (a.All(x => x is JsonValue)) outRow[prefix] = string.Join(" ", a.Select(x => x.ToString()));
                return;
            }
            if (v is JsonObject o && depth < 5) { foreach (var kv in o) Flatten(kv.Value, prefix.Length == 0 ? kv.Key : prefix + "." + kv.Key, outRow, depth + 1); return; }
            outRow[prefix] = v is JsonValue jv && jv.TryGetValue<string>(out var s) ? s : v.ToJsonString();
        }

        // The patterns below say [0-9], not \d: \d also matches other scripts' digits, which Parse rejects.
        public static long? Count(string raw)
        {
            if (raw == null) return null;
            string s = raw.ToLowerInvariant().Replace(" ", "");
            if (s.Length == 0 || s == "-" || s == "n/a" || s == "—") return null;
            if (s.EndsWith("%")) s = s[..^1];
            var m = Regex.Match(s, @"^([0-9.,]+)([kmb])?$");
            if (!m.Success) return null;
            string body = m.Groups[1].Value; string suf = m.Groups[2].Value;
            double v;
            if (suf.Length > 0) { if (!double.TryParse(body.Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out v)) return null; }
            else if (Regex.IsMatch(body, @"^[0-9]{1,3}([.,][0-9]{3})+$")) v = double.Parse(new string(body.Where(char.IsDigit).ToArray()), CultureInfo.InvariantCulture);
            else if (!double.TryParse(body.Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out v)) return null;
            double mult = suf == "k" ? 1e3 : suf == "m" ? 1e6 : suf == "b" ? 1e9 : 1;
            double n = Math.Round(v * mult, MidpointRounding.AwayFromZero);
            return n < 9e18 ? (long)n : null;   // too large to hold: left out, not wrapped round to a wrong number
        }

        public static double? Share(string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return null;
            if (!double.TryParse(raw.Trim().Replace("%", "").Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out var n) || !double.IsFinite(n)) return null;   // "NaN" parses too
            return raw.Contains('%') || n > 1 ? n / 100 : n;
        }

        public static double? Duration(string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return null;
            string s = raw.Trim();
            double? seconds = Regex.IsMatch(s, @"^[0-9]+(:[0-9]{1,2}){1,2}$")
                ? s.Split(':').Aggregate(0.0, (acc, p) => acc * 60 + double.Parse(p, CultureInfo.InvariantCulture))
                : double.TryParse(s.TrimEnd('s', 'S'), NumberStyles.Float, CultureInfo.InvariantCulture, out var v) ? v : null;
            // "NaN" and "Infinity" parse too; a duration must be an ordinary number of seconds.
            return seconds is >= 0 and < 1e9 ? seconds : null;
        }

        public static string Date(string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return null;
            string s = raw.Trim();
            if (s.Length == 10 && s.All(char.IsAsciiDigit)) return KT.Iso(double.Parse(s, CultureInfo.InvariantCulture));
            if (s.Length == 13 && s.All(char.IsAsciiDigit)) return KT.Iso(double.Parse(s, CultureInfo.InvariantCulture) / 1000);
            var us = Regex.Match(s, @"^([0-9]{1,2})/([0-9]{1,2})/([0-9]{2,4})(?:[ ,T]+([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?\s*([ap]m)?)?$", RegexOptions.IgnoreCase);
            if (us.Success)
            {
                int year = int.Parse(us.Groups[3].Value); if (year < 100) year += 2000;
                int hour = us.Groups[4].Success ? int.Parse(us.Groups[4].Value) : 0;
                string ap = us.Groups[7].Value.ToLowerInvariant();
                if (ap == "pm" && hour < 12) hour += 12;
                if (ap == "am" && hour == 12) hour = 0;
                int month = int.Parse(us.Groups[1].Value), day = int.Parse(us.Groups[2].Value);
                int minute = us.Groups[5].Success ? int.Parse(us.Groups[5].Value) : 0, second = us.Groups[6].Success ? int.Parse(us.Groups[6].Value) : 0;
                // A date that cannot exist (month 25, 30 February) reads as no date instead of stopping
                // the import: a post row is then skipped, a follower is kept without its follow date.
                if (month < 1 || month > 12 || day < 1 || day > DateTime.DaysInMonth(year, month) || hour > 23 || minute > 59 || second > 59) return null;
                return KT.Iso(new DateTime(year, month, day, hour, minute, second, DateTimeKind.Utc));
            }
            foreach (var f in new[] { "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "MMM d, yyyy", "d MMM yyyy", "ddd MMM dd HH:mm:ss zzz yyyy" })
                if (DateTime.TryParseExact(s, f, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var d)) return KT.Iso(d);
            return KT.Parse(s) is DateTime p ? KT.Iso(p) : null;
        }
    }

    // Direct messages from data exports, recognised by structure: thread files
    // with participants + messages[{sender_name, timestamp_ms, content}]; an
    // archive script assigning a direct_messages array; or a nested "Chat
    // History with <name>:" map. Double-encoded text ("Ã©") is repaired.
    public static class KMessages
    {
        public sealed class Msg { public string Sender, At, Body; }
        public sealed class Thread { public string Id, Label; public List<string> Participants = new(); public List<Msg> Messages = new(); }

        public static string Repair(string s)
        {
            if (s == null || !Regex.IsMatch(s, "[ÃÂâð][\u0080-ÿ]") || s.Any(c => c > 0xff)) return s;
            var bytes = s.Select(c => (byte)c).ToArray();
            try { return new UTF8Encoding(false, true).GetString(bytes); } catch { return s; }
        }

        public static List<Thread> Parse(string text)
        {
            text = text.TrimStart('﻿');
            var script = Regex.Match(text, @"^\s*window\.YTD\.direct_messages(?:_group)?\.part\d+\s*=\s*");
            if (script.Success)
            {
                var arr = JsonNode.Parse(text.Substring(script.Length)) as JsonArray;
                return arr?.OfType<JsonObject>().Select(c => c.O("dmConversation")).Where(c => c.Count > 0).Select(conv =>
                {
                    var msgs = conv.A("messages").Select(m => m.O("messageCreate")).Where(m => m.Count > 0).ToList();
                    var t = new Thread { Id = conv.S("conversationId") ?? "", Label = "Conversation " + conv.S("conversationId") };
                    foreach (var m in msgs) foreach (var k in new[] { "senderId", "recipientId" }) if (m.S(k) is string p && !t.Participants.Contains(p)) t.Participants.Add(p);
                    t.Messages = msgs.Select(m => new Msg { Sender = m.S("senderId") ?? "", At = KT.Iso(KT.Parse(m.S("createdAt")) ?? DateTime.UtcNow), Body = m.S("text") ?? "" }).ToList();
                    return t;
                }).ToList() ?? new();
            }
            JsonObject doc; try { doc = JsonNode.Parse(text) as JsonObject; } catch { return new(); }
            if (doc == null) return new();
            var list = doc.A("messages");
            if (list.Any(m => m["sender_name"] != null))
            {
                var parts = doc.A("participants").Select(p => Repair(p.S("name") ?? "")).ToList();
                string label = Repair(doc.S("title") ?? string.Join(", ", parts));
                var t = new Thread { Id = doc.S("thread_path") ?? doc.S("thread_id") ?? label, Label = label, Participants = parts };
                foreach (var m in list)
                {
                    string body = m.S("content") is string c ? Repair(c) : m.O("share").S("link") is string l ? "[shared] " + l : (m["photos"] != null || m["videos"] != null || m["audio_files"] != null) ? "[attachment]" : null;
                    if (body == null) continue;
                    t.Messages.Add(new Msg { Sender = Repair(m.S("sender_name") ?? ""), At = KT.Iso((m.N("timestamp_ms") ?? 0) / 1000.0), Body = body });
                }
                return new() { t };
            }
            var found = new List<Thread>();
            void Visit(JsonNode v, int depth)
            {
                if (depth > 6 || v is not JsonObject o) return;
                foreach (var kv in o)
                {
                    var mm = Regex.Match(kv.Key, @"^(?i)chat history with (.+?):?$");
                    if (mm.Success && kv.Value is JsonArray rows)
                    {
                        string name = mm.Groups[1].Value;
                        var t = new Thread { Id = name, Label = name };
                        foreach (var r in rows.OfType<JsonObject>().Where(r => r["From"] != null))
                        {
                            string from = r.S("From") ?? "";
                            if (!t.Participants.Contains(from)) t.Participants.Add(from);
                            string d = (r.S("Date") ?? "").Replace(" ", "T");
                            t.Messages.Add(new Msg { Sender = from, At = KT.Iso(KT.Parse(d.Contains('Z') || d.Contains('+') ? d : d + "Z") ?? DateTime.UtcNow), Body = r.S("Content") ?? r.S("Message") ?? "" });
                        }
                        found.Add(t);
                    }
                    else Visit(kv.Value, depth + 1);
                }
            }
            Visit(doc, 0);
            return found;
        }

        // The owner is whoever matches the account's handle or name, or else the
        // one participant present in every conversation.
        public static HashSet<string> Owner(List<Thread> threads, string handle, string name)
        {
            string Norm(string s) => (s ?? "").ToLowerInvariant().Replace("@", "").Trim();
            var names = new HashSet<string> { Norm(handle), Norm(name) };
            var all = threads.SelectMany(t => t.Participants.Concat(t.Messages.Select(m => m.Sender))).ToHashSet();
            var direct = all.Where(p => names.Contains(Norm(p))).ToHashSet();
            if (direct.Count > 0) return direct;
            if (threads.Count >= 2)
            {
                var counts = new Dictionary<string, int>();
                foreach (var t in threads) foreach (var p in t.Participants.Concat(t.Messages.Select(m => m.Sender)).ToHashSet()) counts[p] = counts.GetValueOrDefault(p) + 1;
                var everywhere = counts.Where(kv => kv.Value == threads.Count).Select(kv => kv.Key).ToList();
                if (everywhere.Count == 1) return new HashSet<string>(everywhere);
            }
            return new HashSet<string>();
        }
    }

    public static class KImport
    {
        // Headers are compared lowercased with everything but letters and digits removed.
        static readonly (string field, string[] names)[] Synonyms =
        {
            ("externalId", new[] { "id", "postid", "videoid", "mediaid", "contentid", "tweetid", "itemid" }),
            ("permalink", new[] { "link", "url", "permalink", "postlink", "videolink", "sharelink", "href", "tweetpermalink" }),
            ("title", new[] { "title", "videotitle", "name" }),
            ("caption", new[] { "caption", "description", "text", "tweettext", "posttext", "tweet", "body" }),
            ("publishedAt", new[] { "date", "publishedat", "published", "posttime", "createtime", "createdat", "time", "posted", "publishtime", "datetime", "uploaddate", "videopublishtime", "publishdate" }),
            ("kind", new[] { "type", "posttype", "mediatype", "format", "kind", "contenttype" }),
            ("durationS", new[] { "duration", "durationsec", "durationseconds", "length", "videolength", "videoduration" }),
            ("views", new[] { "views", "videoviews", "plays", "viewcount", "totalplays", "videoplays", "totalviews" }),
            ("likes", new[] { "likes", "likecount", "hearts", "reactions", "favorites", "favoritecount", "totallikes" }),
            ("comments", new[] { "comments", "commentcount", "replies", "replycount", "totalcomments" }),
            ("shares", new[] { "shares", "sharecount", "retweets", "reposts", "retweetcount", "totalshares" }),
            ("saves", new[] { "saves", "savecount", "bookmarks", "saved", "favoritescollected" }),
            ("handle", new[] { "username", "handle", "value", "account", "user", "screenname" }),
            ("followedAt", new[] { "timestamp", "followedat", "followdate", "datefollowed" }),
            ("share", new[] { "percentage", "percent", "share", "viewerpercentage", "distribution", "pct", "audienceshare" }),
            ("age", new[] { "age", "agegroup", "agerange", "ages" }), ("gender", new[] { "gender", "sex" }),
            ("country", new[] { "country", "territory", "countryregion", "location", "topcountries", "region" }), ("city", new[] { "city", "topcities" }),
            ("hour", new[] { "hour", "hourofday", "activehour" }), ("weekday", new[] { "weekday", "dayofweek" }),
        };
        static readonly string[] Dims = { "age", "gender", "country", "city", "hour", "weekday" };

        public sealed class Preview
        {
            public string Path, FileName, Digest, Shape;
            public Dictionary<string, string> Columns = new();
            public List<string> Unmatched = new();
            public int RowCount;
            public DateTime ObservedAt;
            public List<Dictionary<string, string>> Rows = new();
            public List<KMessages.Thread> Threads = new();
        }

        static string Squash(string s) => new string(s.ToLowerInvariant().Where(char.IsLetterOrDigit).ToArray());

        public static Preview Read(string path)
        {
            var bytes = File.ReadAllBytes(path);
            string text = Encoding.UTF8.GetString(bytes);
            var p = new Preview { Path = path, FileName = System.IO.Path.GetFileName(path), Digest = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant(), ObservedAt = File.GetLastWriteTimeUtc(path) };
            string ext = System.IO.Path.GetExtension(path).ToLowerInvariant();
            if (ext == ".json" || ext == ".js")
            {
                p.Threads = KMessages.Parse(text);
                if (p.Threads.Count > 0) { p.Shape = "messages"; p.RowCount = p.Threads.Sum(t => t.Messages.Count); return p; }
            }
            p.Rows = ext == ".json" ? KTabular.Json(text) : KTabular.Csv(text);
            var headers = new List<string>();
            foreach (var r in p.Rows) foreach (var k in r.Keys.OrderBy(k => k, StringComparer.Ordinal)) if (!headers.Contains(k)) headers.Add(k);
            foreach (var (field, names) in Synonyms)
                foreach (var h in headers.Where(h => !p.Columns.ContainsValue(h)))
                {
                    string leaf = Squash(h.Split('.').Last());
                    if (names.Contains(Squash(h)) || names.Contains(leaf)) { p.Columns[field] = h; break; }
                }
            int metrics = new[] { "views", "likes", "comments", "shares", "saves" }.Count(p.Columns.ContainsKey);
            bool anyDim = Dims.Any(p.Columns.ContainsKey);
            p.Shape = anyDim && p.Columns.ContainsKey("share") && metrics == 0 ? "audience"
                : metrics > 0 || ((p.Columns.ContainsKey("externalId") || p.Columns.ContainsKey("permalink")) && p.Columns.ContainsKey("publishedAt")) ? "posts"
                : p.Columns.ContainsKey("handle") ? "followers" : "unknown";
            p.Unmatched = headers.Where(h => !p.Columns.ContainsValue(h)).ToList();
            p.RowCount = p.Rows.Count;
            // Exports rarely say when they were produced; the file's modified time
            // is the closest honest stand-in, and the preview says so.
            return p;
        }

        static string KindFrom(string raw, double? dur, KPlatform platform)
        {
            string s = (raw ?? "").ToLowerInvariant();
            foreach (var (needle, k) in new[] { ("story", "story"), ("reel", "clip"), ("carousel", "carousel"), ("album", "carousel"), ("image", "image"), ("photo", "image"), ("live", "live"), ("short", "short"), ("text", "text"), ("tweet", "text") })
                if (s.Contains(needle)) return k;
            return platform switch { KPlatform.ShortVideo => "short", KPlatform.PhotoApp => dur.HasValue ? "clip" : "image", KPlatform.Microblog => "text", _ => (dur ?? 999) <= 60 ? "short" : "video" };
        }

        // The "v" of a ".../watch?v=" link, else the last part of the path.
        static string LinkId(string link)
        {
            var watch = Regex.Match(link, @"/watch\?(?:[^#]*&)?v=([^&#]+)");
            return watch.Success ? watch.Groups[1].Value : link.Split('?')[0].TrimEnd('/').Split('/').Last();
        }

        public sealed class Result { public string Status, Shape, Note; public int Applied, Skipped; }

        public static Result Commit(KStore store, string path, string accountId, DateTime? nowArg = null)
        {
            var now = nowArg ?? DateTime.UtcNow;
            var p = Read(path);
            var account = store.Account(accountId) ?? throw new InvalidOperationException("Unknown account");
            if (store.FindImport(accountId, p.Digest)) return new Result { Status = "duplicate", Shape = p.Shape, Skipped = p.RowCount, Note = "This exact file was already imported for this account" };
            int applied = 0, skipped = 0;
            string V(Dictionary<string, string> r, string f) => p.Columns.TryGetValue(f, out var col) && r.TryGetValue(col, out var v) ? v : null;
            switch (p.Shape)
            {
                case "posts":
                {
                    var posts = new List<KPostDraft>(); var metrics = new List<(string, KMetrics)>();
                    foreach (var r in p.Rows)
                    {
                        string pub = KTabular.Date(V(r, "publishedAt"));
                        if (pub == null) { skipped++; continue; }
                        string caption = V(r, "caption") ?? "", title = V(r, "title") ?? "";
                        var dur = KTabular.Duration(V(r, "durationS"));
                        string ext = V(r, "externalId") ?? "";
                        if (ext.Length == 0 && V(r, "permalink") is string link && link.Length > 0) ext = LinkId(link);
                        if (ext.Length == 0) ext = "derived:" + KID.Shape(pub, caption.Length > 0 ? caption : title);
                        string firstLine = caption.Split('\n')[0];
                        posts.Add(new KPostDraft { ExternalId = ext, Kind = KindFrom(V(r, "kind"), dur, account.Platform), Title = title.Length > 0 ? title : firstLine.Length > 120 ? firstLine[..120] : firstLine,
                                                   Caption = caption, Permalink = string.IsNullOrEmpty(V(r, "permalink")) ? null : V(r, "permalink"), PublishedAt = pub, DurationS = dur });
                        metrics.Add((ext, new KMetrics { Views = KTabular.Count(V(r, "views")), Likes = KTabular.Count(V(r, "likes")), Comments = KTabular.Count(V(r, "comments")), Shares = KTabular.Count(V(r, "shares")), Saves = KTabular.Count(V(r, "saves")) }));
                        applied++;
                    }
                    store.Db.Tx(() => { store.ApplyPosts(accountId, posts, "import", now); store.ApplyMetrics(accountId, metrics, "import", p.ObservedAt); });
                    KEcho.Link(store.Db, now);
                    break;
                }
                case "audience":
                {
                    string day = KT.DayKey(p.ObservedAt);
                    var dims = Dims.Where(p.Columns.ContainsKey).ToList();
                    var slices = new List<KSliceDraft>();
                    foreach (var r in p.Rows)
                    {
                        if (KTabular.Share(V(r, "share")) is not double share) { skipped++; continue; }
                        if (dims.Contains("age") && dims.Contains("gender")) slices.Add(new KSliceDraft { Dimension = "age_gender", Bucket = V(r, "age") + "|" + (V(r, "gender") ?? "").ToLowerInvariant(), Share = share, WindowStart = day, WindowEnd = day });
                        else foreach (var d in dims) slices.Add(new KSliceDraft { Dimension = d, Bucket = V(r, d) ?? "", Share = share, WindowStart = day, WindowEnd = day });
                        applied++;
                    }
                    store.ApplyAudience(accountId, slices, "import", p.ObservedAt);
                    break;
                }
                case "followers":
                {
                    var list = new List<(string, string, string)>();
                    foreach (var r in p.Rows)
                    {
                        string h = V(r, "handle");
                        if (string.IsNullOrEmpty(h)) { skipped++; continue; }
                        list.Add((h.ToLowerInvariant(), h, KTabular.Date(V(r, "followedAt")))); applied++;
                    }
                    store.ApplyFollowers(accountId, list, "import", now);
                    break;
                }
                case "messages":
                {
                    var owner = KMessages.Owner(p.Threads, account.Handle, account.DisplayName);
                    var res = store.ApplyMessages(accountId, p.Threads.Select(t =>
                    {
                        string others = string.Join(", ", t.Participants.Where(x => !owner.Contains(x)));
                        return (t.Id, others.Length > 0 ? others : t.Label, t.Messages.Select(m => new KMsgIn { ExternalId = KID.Shape(t.Id, m.Sender, m.At, m.Body), Sender = m.Sender, FromOwner = owner.Contains(m.Sender), Body = m.Body, At = m.At }).ToList());
                    }).ToList(), "import");
                    store.RecordImport(accountId, p.FileName, p.Digest, p.Shape, res.Seen, res.Fresh, now);
                    return new Result { Status = "imported", Shape = "messages", Applied = res.Fresh, Skipped = res.Seen - res.Fresh,
                                        Note = owner.Count == 0 ? "Couldn't tell which sender is you, so every message counts as incoming. Make the account handle match your username in the export before importing." : "All messages applied" };
                }
                default:
                    return new Result { Status = "unusable", Shape = "unknown", Skipped = p.RowCount, Note = "No post, audience, follower or message data was recognised" };
            }
            store.RecordImport(accountId, p.FileName, p.Digest, p.Shape, p.RowCount, applied, now);
            return new Result { Status = "imported", Shape = p.Shape, Applied = applied, Skipped = skipped, Note = skipped > 0 ? skipped + " rows had no usable date or value" : "All rows applied" };
        }
    }
}
