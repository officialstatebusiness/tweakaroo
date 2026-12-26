using System;
using System.Linq;
using Tweakaroo.Kristal;
using Xunit;

namespace Tweakaroo.Tests
{
    /// Questions typed into "Ask your data", comment tone and the caption check.
    public class KristalWritingTests
    {
        static readonly DateTime Now = new(2026, 6, 15, 12, 0, 0, DateTimeKind.Utc);
        const string SpaceNote = "There is a space before a punctuation mark.";

        [Theory]
        [InlineData("likes over 100", "likes", ">", 100)]
        [InlineData("comments under 5", "comments", "<", 5)]
        [InlineData("traction at least 70", "traction", ">=", 70)]
        public void AMetricNamedBeforeTheComparisonIsTheOneCompared(string text, string metric, string op, double value)
        {
            var q = KAsk.Parse(text, Now);
            Assert.Equal((metric, op, value), Assert.Single(q.Conditions));
            Assert.Empty(q.Leftover);
        }

        [Fact]
        public void AMetricAfterTheNumberWinsOverOneBeforeIt() =>
            Assert.Equal("likes", Assert.Single(KAsk.Parse("views over 100 likes", Now).Conditions).metric);

        [Fact]
        public void MostLikesStillSortsWhenAComparisonFollows()
        {
            var q = KAsk.Parse("most likes over 1k", Now);
            Assert.Equal(("likes", true), q.Sort);
            Assert.Equal(("views", ">", 1000d), Assert.Single(q.Conditions));
        }

        [Theory]
        [InlineData("I don't love this")]
        [InlineData("I don\u2019t love this")]   // the apostrophe phone keyboards type
        public void ANegatedComplimentReadsAsUnhappyWithEitherApostrophe(string text) => Assert.True(KTone.Score(text) < -0.3);

        [Theory]
        [InlineData("Planted with #care!")]
        [InlineData("Thanks @sample.friend!")]
        public void RemovingTagsDoesNotInventASpaceBeforePunctuation(string caption) =>
            Assert.DoesNotContain(KCaption.Check(caption, KPlatform.PhotoApp, null), n => n.Text == SpaceNote);

        [Fact]
        public void ARealSpaceBeforePunctuationIsStillReported() =>
            Assert.Contains(KCaption.Check("Ready for spring #garden , are you ?", KPlatform.PhotoApp, null), n => n.Text == SpaceNote);

        [Theory]
        [InlineData(256, false)]   // 256 + a space + 23 = 280
        [InlineData(257, true)]
        public void ALinkCountsAsTwentyThreeCharactersOnTheMicroblog(int letters, bool tooLong)
        {
            var caption = new string('a', letters) + " https://site.test/" + new string('b', 100);
            Assert.Equal(tooLong, KCaption.Check(caption, KPlatform.Microblog, null).Any(n => n.Text.Contains("allow 280")));
        }

        [Theory]
        [InlineData(999_499, "999K")]
        [InlineData(999_999, "1.0M")]
        [InlineData(999_999_999, "1.0B")]
        public void CompactNumbersRollOverToTheNextUnit(double n, string expected) => Assert.Equal(expected, KFmt.Compact(n));

        [Theory]
        [InlineData("NaN")]
        [InlineData("Infinity")]
        [InlineData("-5")]
        [InlineData("99999999999999999999:00")]
        public void ADurationMustBeAnOrdinaryNumberOfSeconds(string raw) => Assert.Null(KTabular.Duration(raw));

        [Fact]
        public void AnOrdinaryDurationIsStillRead() => Assert.Equal((0d, 90.5, 125d), (KTabular.Duration("0").Value, KTabular.Duration("90.5").Value, KTabular.Duration("2:05").Value));

        [Fact]
        public void ACountTooLargeToHoldIsLeftOut()
        {
            Assert.Null(KTabular.Count("99999999999999999999"));
            Assert.Null(KTabular.Count("99999999999b"));
            Assert.Equal(3_000_000_000L, KTabular.Count("3b"));
        }

        [Fact]
        public void AnEnormousTimeWindowIsCappedNotWrappedRound()
        {
            var q = KAsk.Parse("last 99999999999999999999 days", Now);
            Assert.Contains("published in the last 1000000 days", q.Understood);
            Assert.True(q.Since < 0);
        }

        [Theory]
        [InlineData("01-02-2026", "2026-01-02T00:00:00.000Z")]
        [InlineData("2 Jan 2026 10:00 +0200", "2026-01-02T08:00:00.000Z")]
        public void ATimeZoneOffsetIsOnlyReadAfterATime(string raw, string expected) => Assert.Equal(expected, KTabular.Date(raw));
    }
}
