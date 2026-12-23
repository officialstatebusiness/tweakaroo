using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

namespace Tweakaroo.Kristal
{
    // Sync failures are classified by what the scheduler should do next.
    public class KSyncException : Exception { public KSyncException(string m) : base(m) { } }
    public sealed class KQuotaDeferred : KSyncException { public readonly double Until; public KQuotaDeferred(double until) : base("Daily API budget spent") { Until = until; } }
    public sealed class KRateLimited : KSyncException { public readonly double After; public KRateLimited(double after, string m) : base(m) { After = after; } }
    public sealed class KAuthBroken : KSyncException { public KAuthBroken(string m) : base(m) { } }
    public sealed class KOffline : KSyncException { public KOffline() : base("No network; will retry") { } }

    public sealed class KBatch
    {
        public List<KPostDraft> Posts = new();
        public List<(string, KMetrics)> Metrics = new();
        public List<KCommentDraft> Comments = new();
        // When a platform identifies comment authors by name, the owner's name.
        public string CommentOwner;
        public KProfileDraft? Profile;
        public List<KSliceDraft> Audience = new();
        public string Handle, DisplayName;
        public Dictionary<string, string> Meta = new();
        // Where to resume if the run stops after this batch; null = finished.
        public string Cursor;
    }

    public struct KFeedback { public KApply Posts, Comments; }

    // A connector only translates: it pages through a platform and hands each
    // page to Commit, which stores it with its resume cursor in one transaction
    // and reports what changed, so the connector stops at data it already has.
    public sealed class KPull
    {
        public KAccount Account; public string Cursor; public bool Manual; public KStore Store;
        public Func<DateTime> Now; public Action<int> Spend; public Func<KBatch, KFeedback> Commit;
        public HashSet<string> KnownPosts(IEnumerable<string> ids) => Store.KnownPosts(Account.Id, ids);
        public List<string> DuePosts(int limit) => Store.DuePosts(Account.Id, Now(), limit);
        public string PostKind(string id) => Store.PostKind(Account.Id, id);
        public List<string> RecentPosts(double days, int limit) => Store.RecentPosts(Account.Id, Now(), days, limit);
    }

    public interface IKConnector
    {
        KPlatform Platform { get; }
        KStream[] Streams { get; }
        double Cadence(KStream s);
        Task Pull(KStream stream, KPull p);
    }

    // Quota ledger: every call is pre-paid against a budget in SQLite, so the
    // count survives restarts. Background sync leaves 20 % free for "Sync now"
    // presses and replies.
    public sealed class KQuota
    {
        sealed class Policy { public int Units; public bool PerHour; public double Headroom; public string Tz; }
        static readonly Dictionary<KPlatform, Policy> Policies = new()
        {
            [KPlatform.VideoSite] = new Policy { Units = 10_000, PerHour = false, Headroom = 0.2, Tz = "America/Los_Angeles" },
            [KPlatform.PhotoApp] = new Policy { Units = 200, PerHour = true, Headroom = 0.2, Tz = "UTC" },
        };
        readonly KStore store;
        public KQuota(KStore store) { this.store = store; }

        static TimeZoneInfo Zone(string id) { try { return TimeZoneInfo.FindSystemTimeZoneById(id); } catch { return id.StartsWith("America") ? TimeZoneInfo.FindSystemTimeZoneById("Pacific Standard Time") : TimeZoneInfo.Utc; } }
        static string Period(Policy p, DateTime now) => p.PerHour ? KT.Iso(now).Substring(0, 13) : TimeZoneInfo.ConvertTimeFromUtc(now.ToUniversalTime(), Zone(p.Tz)).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        static double UntilReset(Policy p, DateTime now)
        {
            if (p.PerHour) return KT.Hour - KT.Secs(now) % KT.Hour;
            var local = TimeZoneInfo.ConvertTimeFromUtc(now.ToUniversalTime(), Zone(p.Tz));
            return (local.Date.AddDays(1) - local).TotalSeconds;
        }

        public void Spend(KPlatform platform, int units, DateTime now, bool manual)
        {
            if (!Policies.TryGetValue(platform, out var p) || units <= 0) return;
            string period = Period(p, now);
            double ceiling = manual ? p.Units : p.Units * (1 - p.Headroom);
            if (store.QuotaSpent(platform, period) + units > ceiling) throw new KQuotaDeferred(KT.Secs(now) + UntilReset(p, now) + 5 * KT.Minute);
            store.AddQuota(platform, period, units);
        }

        public double Exhaust(KPlatform platform, DateTime now)
        {
            if (!Policies.TryGetValue(platform, out var p)) return KT.Secs(now) + KT.Hour;
            string period = Period(p, now);
            store.AddQuota(platform, period, Math.Max(0, p.Units - store.QuotaSpent(platform, period)));
            return KT.Secs(now) + UntilReset(p, now) + 5 * KT.Minute;
        }

        public (long spent, int budget, string period)? Status(KPlatform platform, DateTime? now = null)
        {
            if (!Policies.TryGetValue(platform, out var p)) return null;
            string period = Period(p, now ?? DateTime.UtcNow);
            return (store.QuotaSpent(platform, period), p.Units, period);
        }
    }

    // One lane per (account, stream), one lane at a time: serial pulls keep
    // quota spend, rate limits and SQLite writes predictable. Each lane
    // schedules itself from its outcome: ok -> its cadence; quota -> the
    // platform's reset; rate limit -> the platform's hint; offline -> 10 min
    // without counting as a failure; other errors -> backoff capped at 12 h.
    public sealed class KSyncEngine
    {
        readonly KStore store;
        readonly Dictionary<KPlatform, IKConnector> connectors;
        readonly SemaphoreSlim busy = new(1, 1);
        readonly Func<DateTime> clock;
        CancellationTokenSource loop;
        public event Action Changed;
        public readonly List<string> Log = new();

        public KSyncEngine(KStore store, IEnumerable<IKConnector> connectors, Func<DateTime> clock = null)
        {
            this.store = store;
            this.connectors = connectors.ToDictionary(c => c.Platform);
            this.clock = clock ?? (() => DateTime.UtcNow);
        }

        public bool IsBusy => busy.CurrentCount == 0;

        public void Start(double seconds = 60)
        {
            if (loop != null) return;
            loop = new CancellationTokenSource();
            var token = loop.Token;
            Task.Run(async () =>
            {
                while (!token.IsCancellationRequested)
                {
                    try { await Tick(); } catch { }
                    try { await Task.Delay(TimeSpan.FromSeconds(seconds), token); } catch { }
                }
            });
        }

        public void Stop() { loop?.Cancel(); loop = null; }

        public void EnsureLanes(string accountId)
        {
            var a = store.Account(accountId);
            if (a == null || a.LinkKind != "oauth" || !connectors.TryGetValue(a.Platform, out var c)) return;
            foreach (var s in c.Streams) store.EnsureLane(a.Id, s, clock());
        }

        public async Task Tick()
        {
            if (!await busy.WaitAsync(0)) return;
            try { foreach (var l in store.Lanes(clock())) await RunLane(l, false); }
            finally { busy.Release(); }
        }

        public async Task<List<string>> RunNow(string accountId, KStream? stream = null)
        {
            if (!await busy.WaitAsync(0)) return new List<string> { "A sync is already running" };
            try
            {
                EnsureLanes(accountId);
                var outList = new List<string>();
                foreach (var l in store.Lanes().Where(l => l.AccountId == accountId && (stream == null || l.Stream == stream)).OrderBy(l => (int)l.Stream).ToList())
                    outList.Add(await RunLane(l, true));
                return outList;
            }
            finally { busy.Release(); }
        }

        async Task<string> RunLane(KLane start, bool manual)
        {
            var account = store.Account(start.AccountId);
            if (account == null || !connectors.TryGetValue(account.Platform, out var c)) return "skipped";
            var lane = start.Copy();
            long runId = store.BeginRun(account.Id, lane.Stream, clock());
            lane.LastStartedAt = KT.Iso(clock());
            int seen = 0, changed = 0;
            var quota = new KQuota(store);
            var pull = new KPull
            {
                Account = account, Cursor = lane.Cursor, Manual = manual, Store = store, Now = clock,
                Spend = units => quota.Spend(account.Platform, units, clock(), manual),
                Commit = b => store.Db.Tx(() =>
                {
                    var now = clock();
                    var fb = new KFeedback();
                    if (b.Handle != null || b.DisplayName != null || b.Meta.Count > 0) store.PatchAccount(account.Id, b.Handle, b.DisplayName, b.Meta);
                    if (b.Posts.Count > 0) fb.Posts = store.ApplyPosts(account.Id, b.Posts, "api", now);
                    if (b.Metrics.Count > 0) { var m = store.ApplyMetrics(account.Id, b.Metrics, "api", now); seen += m.Seen; changed += m.Changed + m.Fresh; }
                    if (b.Comments.Count > 0) fb.Comments = store.ApplyComments(account.Id, b.Comments, b.CommentOwner ?? store.Account(account.Id)?.ExternalId, now);
                    if (b.Profile.HasValue) { var r = store.ApplyProfile(account.Id, b.Profile.Value, "api", now); seen += 1; changed += r.Changed + r.Fresh; }
                    if (b.Audience.Count > 0) { var r = store.ApplyAudience(account.Id, b.Audience, "api", now); seen += r.Seen; changed += r.Changed; }
                    seen += fb.Posts.Seen + fb.Comments.Seen;
                    changed += fb.Posts.Changed + fb.Posts.Fresh + fb.Comments.Changed + fb.Comments.Fresh;
                    lane.Cursor = b.Cursor;
                    store.SaveLane(lane);
                    return fb;
                }),
            };

            string Finish(string outcome, double next, string note, Action<KLane> patch = null)
            {
                lane.NextDueAt = KT.Iso(next);
                patch?.Invoke(lane);
                store.SaveLane(lane);
                store.FinishRun(runId, outcome, seen, changed, note, clock());
                lock (Log)
                {
                    Log.Add($"{DateTime.Now:HH:mm:ss}  {account.Platform.Label()} {account.Handle} {lane.Stream.Key()}: {outcome} ({seen} seen, {changed} changed){(note != null ? " – " + note : "")}");
                    if (Log.Count > 300) Log.RemoveRange(0, Log.Count - 300);
                }
                if (changed > 0) Changed?.Invoke();
                return $"{outcome}: {seen} seen, {changed} changed{(note != null ? " (" + note + ")" : "")}";
            }

            double nowS = KT.Secs(clock());
            try
            {
                await c.Pull(lane.Stream, pull);
                lane.Cursor = null;
                if (lane.Stream == KStream.Posts && changed > 0) KEcho.Link(store.Db, clock());
                if (account.Health != "expiring") store.SetHealth(account.Id, "ok", null);
                double t = KT.Secs(clock());
                return Finish("ok", t + c.Cadence(lane.Stream), null, l => { l.LastOkAt = KT.Iso(t); l.LastError = null; l.Failures = 0; });
            }
            catch (KQuotaDeferred e) { return Finish("deferred", e.Until, e.Message); }
            catch (KRateLimited e) { return Finish("deferred", nowS + Math.Max(e.After, KT.Minute), e.Message); }
            catch (KOffline e) { return Finish("offline", nowS + 10 * KT.Minute, e.Message); }
            catch (HttpRequestException) { return Finish("offline", nowS + 10 * KT.Minute, "No network; will retry"); }
            catch (KAuthBroken e) { store.SetHealth(account.Id, "expired", e.Message); return Finish("auth", nowS + 12 * KT.Hour, e.Message, l => l.LastError = e.Message); }
            catch (Exception e)
            {
                long failures = lane.Failures + 1;
                store.SetHealth(account.Id, "error", e.Message);
                return Finish("error", nowS + Math.Min(5 * KT.Minute * Math.Pow(2, failures - 1), 12 * KT.Hour), e.Message, l => { l.LastError = e.Message; l.Failures = failures; });
            }
        }
    }
}
