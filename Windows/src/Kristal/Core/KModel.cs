using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Security.Cryptography;
using System.Text;

namespace Tweakaroo.Kristal
{
    // The unified vocabulary every connector and importer translates into.
    // Counts are nullable: null means "the source did not say", which is not zero.
    public enum KPlatform { VideoSite, ShortVideo, PhotoApp, Microblog, Other }
    public enum KStream { Profile, Posts, Metrics, Comments, Audience }

    public static class KP
    {
        public static readonly KPlatform[] All = (KPlatform[])Enum.GetValues(typeof(KPlatform));
        public static string Key(this KPlatform p) => p switch { KPlatform.VideoSite => "videoSite", KPlatform.ShortVideo => "shortVideo", KPlatform.PhotoApp => "photoApp", KPlatform.Microblog => "microblog", _ => "other" };
        public static string Label(this KPlatform p) => p switch { KPlatform.VideoSite => "Video site", KPlatform.ShortVideo => "Short-video app", KPlatform.PhotoApp => "Photo app", KPlatform.Microblog => "Microblog app", _ => "Other" };
        public static KPlatform Parse(string s) => All.FirstOrDefault(p => p.Key() == s, KPlatform.Other);
        public static string Key(this KStream s) => s.ToString().ToLowerInvariant();
        public static KStream? ParseStream(string s) => Enum.TryParse<KStream>(s, true, out var v) ? v : null;
        public static readonly string[] Kinds = { "video", "short", "clip", "story", "image", "carousel", "text", "live" };
    }

    public sealed class KAccount
    {
        public string Id, ExternalId, Handle, DisplayName, LinkKind, VaultRef, Health, HealthNote, CreatedAt;
        public KPlatform Platform;
        public Dictionary<string, string> Meta = new();
    }

    public sealed class KPostDraft
    {
        public string ExternalId, Kind = "video", Title = "", Caption = "", Permalink, ThumbnailUrl, PublishedAt, ExpiresAt;
        public double? DurationS;
    }

    public struct KMetrics
    {
        public long? Views, Likes, Comments, Shares, Saves, WatchSeconds;
        public static KMetrics None => new();
    }

    public sealed class KCommentDraft
    {
        public string ExternalId, PostExternalId, ParentExternalId, AuthorName, AuthorExternalId, Body, PublishedAt, EditedAt;
        public long? LikeCount, ReplyCount;
    }

    public struct KProfileDraft { public long? Followers, Following, TotalViews, PostCount; }
    public sealed class KSliceDraft { public string Dimension, Bucket, WindowStart, WindowEnd; public double Share; }
    public struct KApply { public int Seen, Changed, Fresh; }

    public static class KT
    {
        public const double Minute = 60, Hour = 3600, Day = 86400;
        public static string Iso(DateTime d) => d.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);
        public static string Iso(double secs) => Iso(DateTimeOffset.FromUnixTimeMilliseconds((long)Math.Round(secs * 1000)).UtcDateTime);
        public static DateTime? Parse(string s)
        {
            if (string.IsNullOrWhiteSpace(s)) return null;
            // "+0000" offsets (no colon) are common in platform APIs.
            s = System.Text.RegularExpressions.Regex.Replace(s, @"(:\d{2}.*[+-]\d{2})(\d{2})$", "$1:$2");   // only after a time, or "01-02-2026" reads as an offset
            if (DateTimeOffset.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var d)) return d.UtcDateTime;
            return null;
        }
        public static double Secs(string s) => Parse(s) is DateTime d ? (d - DateTime.UnixEpoch).TotalSeconds : 0;
        public static double Secs(DateTime d) => (d.ToUniversalTime() - DateTime.UnixEpoch).TotalSeconds;
        public static DateTime FromSecs(double s) => DateTime.UnixEpoch.AddSeconds(s);
        public static string DayKey(DateTime d) => Iso(d).Substring(0, 10);
        public static double NowSecs => Secs(DateTime.UtcNow);
    }

    public static class KID
    {
        // Row ids derive from the platform's own ids, so re-pulling or
        // re-importing the same item always lands on the same row.
        public static string Stable(string prefix, params string[] parts) => prefix + "_" + B64Url(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join("\0", parts)))).Substring(0, 20);
        public static string Random(string prefix) => prefix + "_" + B64Url(RandomNumberGenerator.GetBytes(12));
        public static string Shape(params object[] parts) => B64Url(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join("\u0001", parts.Select(p => p == null ? "∅" : Convert.ToString(p, CultureInfo.InvariantCulture)))))).Substring(0, 22);
        public static string B64Url(byte[] b) => Convert.ToBase64String(b).Replace('+', '-').Replace('/', '_').TrimEnd('=');
    }

    public static class KFmt
    {
        public static string Compact(double? n)
        {
            if (n == null) return "—";
            double v = n.Value, a = Math.Abs(v);
            var ci = CultureInfo.InvariantCulture;
            if (a >= 999.5e6) return (v / 1e9).ToString(a >= 1e10 ? "0" : "0.0", ci) + "B";
            if (a >= 999.5e3) return (v / 1e6).ToString(a >= 1e7 ? "0" : "0.0", ci) + "M";
            if (a >= 1e4) return (v / 1e3).ToString("0", ci) + "K";
            if (a >= 1e3) return (v / 1e3).ToString("0.0", ci) + "K";
            return Math.Round(v).ToString(ci);
        }
        public static string Compact(long? n) => Compact(n.HasValue ? (double?)n.Value : null);
        public static string Pct(double? r, int digits = 1) => r == null ? "—" : (r.Value * 100).ToString("F" + digits, CultureInfo.InvariantCulture) + "%";
        public static string F2(double v) => v.ToString("0.00", CultureInfo.InvariantCulture);
        public static string Ago(string iso)
        {
            if (KT.Parse(iso) is not DateTime d) return "never";
            double s = (DateTime.UtcNow - d).TotalSeconds;
            if (s < 0) { double f = -s; return f < 3600 ? $"in {Math.Max(1, (int)(f / 60))} min" : f < 86400 ? $"in {(int)(f / 3600)} h" : $"in {(int)(f / 86400)} d"; }
            if (s < 90) return "just now";
            if (s < 3600) return $"{(int)(s / 60)} min ago";
            if (s < 86400) return $"{(int)(s / 3600)} h ago";
            return $"{(int)(s / 86400)} d ago";
        }
        public static double? Median(IEnumerable<double> xs)
        {
            var s = xs.OrderBy(x => x).ToList();
            if (s.Count == 0) return null;
            int m = s.Count / 2;
            return s.Count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2;
        }
    }
}
