using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using Tweakaroo.Kristal;
using Xunit;

namespace Tweakaroo.Tests
{
    /// The store, importer, planner, inbox and dashboard, each on a throwaway database.
    public sealed class KristalDataTests : IDisposable
    {
        static readonly DateTime Now = new(2026, 6, 15, 12, 0, 0, DateTimeKind.Utc);
        readonly TempFolder temp = new();
        readonly KStore store;
        readonly KAccount account;

        public KristalDataTests()
        {
            store = new KStore(temp.File("sample.db"));
            account = store.UpsertAccount(KPlatform.ShortVideo, "sample", "@sample", "Sample", "oauth", now: Now);
        }

        public void Dispose() { store.Dispose(); temp.Dispose(); }

        void AddPost(string id, DateTime published) =>
            store.ApplyPosts(account.Id, new[] { new KPostDraft { ExternalId = id, PublishedAt = KT.Iso(published) } }, "api", Now);

        void Read(string id, long? views, long? likes, DateTime at) =>
            store.ApplyMetrics(account.Id, new[] { (id, new KMetrics { Views = views, Likes = likes }) }, "api", at);

        long Count(string table) => store.Db.One("SELECT COUNT(*) n FROM " + table).I("n");

        [Fact]
        public void AReadingIsKeptOnlyWhenANumberMovedAndUnknownsKeepTheLastValue()
        {
            AddPost("p", Now.AddDays(-1));
            Read("p", 100, 5, Now.AddHours(-3));
            Read("p", 100, null, Now.AddHours(-2));
            Read("p", null, 9, Now.AddHours(-1));
            Assert.Equal(2, Count("metric_reading"));
            var latest = KViews.Post(store.Db, store.PostId(account.Id, "p"));
            Assert.Equal((100L, 9L), (latest.Views.Value, latest.Likes.Value));
        }

        [Fact]
        public void OlderPostsAreRefreshedLessOften()
        {
            AddPost("new", Now.AddDays(-1));
            AddPost("old", Now.AddDays(-30));
            Read("new", 1, 0, Now.AddHours(-2));
            Read("old", 1, 0, Now.AddHours(-2));
            Assert.Equal(new[] { "new" }, store.DuePosts(account.Id, Now, 10));
        }

        [Fact]
        public void AnOldPostsFirstReadingIsABaselineNotTodaysGain()
        {
            AddPost("old", Now.AddDays(-30));
            Read("old", 5000, 0, Now.AddHours(-5));
            Read("old", 5200, 0, Now.AddHours(-1));
            var overview = KViews.Overview(store.Db, 7, Now);
            Assert.Equal(200, overview.Totals.Views);
            Assert.Equal(200, Assert.Single(overview.Movers).Gained);
        }

        [Fact]
        public void ImportedPostsAreMatchedByTheirLinkWhenThereIsNoId()
        {
            var first = temp.Write("monday.csv", "link,date,views\nhttps://site.test/v/abc123?ref=mail,2026-06-01,10\n");
            var later = temp.Write("friday.csv", "link,date,views\nhttps://site.test/v/abc123/,2026-06-01,25\n");
            KImport.Commit(store, first, account.Id, Now);
            KImport.Commit(store, later, account.Id, Now);
            Assert.Equal("abc123", store.Db.One("SELECT external_id FROM post").S("external_id"));
            Assert.Equal(1, Count("post"));
        }

        [Fact]
        public void WatchLinksAreToldApartByTheirVideoId()
        {
            var file = temp.Write("videos.csv", "link,date,views\n" +
                "https://site.test/watch?v=first111,2026-06-01,10\n" +
                "https://site.test/watch?feature=share&v=second22,2026-06-02,20\n");
            KImport.Commit(store, file, account.Id, Now);
            Assert.Equal(new[] { "first111", "second22" }, store.Db.Rows("SELECT external_id FROM post ORDER BY published_at").Select(r => r.S("external_id")));
        }

        [Fact]
        public void AnAudienceRowThatIsNotANumberIsSkippedNotFatal()
        {
            var file = temp.Write("audience.csv", "gender,percentage\nfemale,NaN\nmale,40%\n");
            var result = KImport.Commit(store, file, account.Id, Now);
            Assert.Equal((1, 1), (result.Applied, result.Skipped));
        }

        [Theory]
        [InlineData("Video ID,Publish time,Views\n1,2026-06-01,5\n", "posts")]
        [InlineData("Gender,Viewer percentage\nfemale,60%\n", "audience")]
        [InlineData("Username,Follow date\nsample_viewer,2026-06-01\n", "followers")]
        [InlineData("colour,size\nred,large\n", "unknown")]
        public void ImportRecognisesTheKindOfFileFromItsHeaders(string csv, string shape) =>
            Assert.Equal(shape, KImport.Read(temp.Write("export.csv", csv)).Shape);

        [Fact]
        public void TheOwnerIsWhoeverAppearsInEveryConversation()
        {
            var threads = new List<KMessages.Thread>
            {
                new() { Participants = { "Sam Sample", "Viewer One" } },
                new() { Participants = { "Sam Sample", "Viewer Two" } },
            };
            Assert.Equal(new[] { "Sam Sample" }, KMessages.Owner(threads, "@other", "Other Name"));
            Assert.Empty(KMessages.Owner(threads.Take(1).ToList(), "@other", "Other Name"));
        }

        [Fact]
        public void ADueReminderFiresOnlyOnceItsTimeHasCome()
        {
            var draft = KPlan.Create(store.Db, "Sample idea", Now);
            KPlan.SetVariant(store.Db, draft, KPlatform.ShortVideo, new KPlan.Patch { ScheduledAt = KT.Iso(Now.AddMinutes(1)) });
            Assert.Empty(KPlan.TakeDue(store.Db, Now));
            Assert.Single(KPlan.TakeDue(store.Db, Now.AddMinutes(1)));
            Assert.Empty(KPlan.TakeDue(store.Db, Now.AddMinutes(2)));
        }

        [Fact]
        public void ClearingTheScheduleReturnsAVariantToPlannedUnlessItWasPosted()
        {
            var draft = KPlan.Create(store.Db, "Sample idea", Now);
            var id = KPlan.SetVariant(store.Db, draft, KPlatform.ShortVideo, new KPlan.Patch { Caption = "kept", ScheduledAt = KT.Iso(Now) });
            KVariantNow("scheduled");
            KPlan.SetVariant(store.Db, draft, KPlatform.ShortVideo, new KPlan.Patch { ScheduledAt = (string)null });
            KVariantNow("planned");
            KPlan.SetState(store.Db, id, "posted");
            KPlan.SetVariant(store.Db, draft, KPlatform.ShortVideo, new KPlan.Patch { ScheduledAt = KT.Iso(Now) });
            KVariantNow("posted");

            void KVariantNow(string state)
            {
                var v = Assert.Single(Assert.Single(KPlan.Drafts(store.Db)).Variants);
                Assert.Equal((state, "kept"), (v.State, v.Caption));
            }
        }

        [Fact]
        public void AReplyMarksAThreadDoneAndANewMessageReopensIt()
        {
            void Message(string id, bool mine, int minutesAgo) => store.ApplyMessages(account.Id, new[]
            {
                ("t", "viewer", new List<KMsgIn> { new() { ExternalId = id, Sender = mine ? "Sample" : "viewer", FromOwner = mine, Body = id, At = KT.Iso(Now.AddMinutes(-minutesAgo)) } }),
            }, "import");
            List<KInboxItem> Open() => KInbox.Items(store.Db, null, new KInboxFilter(), Now);

            Message("question", false, 30);
            Assert.Single(Open());
            Message("answer", true, 20);
            Assert.Empty(Open());
            Message("follow-up", false, 10);
            Assert.Equal("follow-up", Assert.Single(Open()).Body);
        }

        [Fact]
        public void BackgroundSyncLeavesAFifthOfTheDailyBudgetForManualUse()
        {
            var quota = new KQuota(store);
            quota.Spend(KPlatform.VideoSite, 8000, Now, false);
            Assert.Throws<KQuotaDeferred>(() => quota.Spend(KPlatform.VideoSite, 1, Now, false));
            quota.Spend(KPlatform.VideoSite, 2000, Now, true);
            Assert.Throws<KQuotaDeferred>(() => quota.Spend(KPlatform.VideoSite, 1, Now, true));
            Assert.Equal(10_000, quota.Status(KPlatform.VideoSite, Now).Value.spent);
        }

        sealed class FailingConnector : IKConnector
        {
            public Exception Error;
            public KPlatform Platform => KPlatform.ShortVideo;
            public KStream[] Streams => new[] { KStream.Posts };
            public double Cadence(KStream s) => KT.Hour;
            public Task Pull(KStream stream, KPull p) => Task.FromException(Error);
        }

        async Task<(double wait, long failures)> Sync(Exception error)
        {
            var engine = new KSyncEngine(store, new[] { new FailingConnector { Error = error } }, () => Now);
            await engine.RunNow(account.Id);
            var lane = store.Lane(account.Id, KStream.Posts);
            return (KT.Secs(lane.NextDueAt) - KT.Secs(Now), lane.Failures);
        }

        [Fact]
        public async Task RepeatedSyncErrorsBackOffTwiceAsLongEachTime()
        {
            var error = new InvalidOperationException("sample");
            Assert.Equal((5 * KT.Minute, 1L), await Sync(error));
            Assert.Equal((10 * KT.Minute, 2L), await Sync(error));
            Assert.Equal((20 * KT.Minute, 3L), await Sync(error));
        }

        [Fact]
        public async Task BeingOfflineOrRateLimitedIsNotCountedAsAFailure()
        {
            Assert.Equal((10 * KT.Minute, 0L), await Sync(new KOffline()));
            Assert.Equal((KT.Minute, 0L), await Sync(new KRateLimited(1, "slow down")));
        }

        [Theory]
        [InlineData("PT45S", 45.0)]
        [InlineData("PT1H2M3S", 3723.0)]
        [InlineData("P1DT1S", 86401.0)]
        [InlineData("1:00", null)]
        public void VideoSiteDurationsAreReadAsSeconds(string text, double? seconds) => Assert.Equal(seconds, KVideoSite.Duration(text));

        [Theory]
        [InlineData("PT60S", "", "short")]
        [InlineData("PT61S", "", "video")]
        [InlineData("PT3M", "#shorts", "short")]
        [InlineData("PT3M1S", "#shorts", "video")]
        public void AShortIsUpToAMinuteOrTaggedAndUpToThree(string duration, string title, string kind)
        {
            var json = new JsonObject { ["id"] = "x", ["snippet"] = new JsonObject { ["title"] = title }, ["contentDetails"] = new JsonObject { ["duration"] = duration } };
            Assert.Equal(kind, KVideoSite.Video(json).Item1.Kind);
        }
    }
}
