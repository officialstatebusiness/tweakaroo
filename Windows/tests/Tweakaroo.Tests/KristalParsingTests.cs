using System;
using Tweakaroo.Kristal;
using Xunit;

namespace Tweakaroo.Tests
{
    public class KristalParsingTests
    {
        static readonly DateTime Now = new(2026, 6, 15, 12, 0, 0, DateTimeKind.Utc);

        [Theory]
        [InlineData("2026-01-02T03:04:05Z")]
        [InlineData("2026-01-02T05:04:05+0200")]
        [InlineData("2026-01-02 03:04:05")]
        public void DatesAreReadAsUtc(string text) => Assert.Equal("2026-01-02T03:04:05.000Z", KT.Iso(KT.Parse(text).Value));

        [Theory]
        [InlineData(null)]
        [InlineData("   ")]
        [InlineData("soon")]
        public void UnreadableDatesAreNull(string text) => Assert.Null(KT.Parse(text));

        [Theory]
        [InlineData("1767323045", "2026-01-02T03:04:05.000Z")]
        [InlineData("1767323045000", "2026-01-02T03:04:05.000Z")]
        [InlineData("1/2/2026 3:04 pm", "2026-01-02T15:04:00.000Z")]
        [InlineData("1/2/26", "2026-01-02T00:00:00.000Z")]
        [InlineData("Jan 2, 2026", "2026-01-02T00:00:00.000Z")]
        public void ImportedDatesAreNormalised(string raw, string expected) => Assert.Equal(expected, KTabular.Date(raw));

        [Theory]
        [InlineData("25/12/2026")]
        [InlineData("2/30/2026")]
        [InlineData("1/2/2026 25:00")]
        public void ImpossibleDatesAreSkippedNotThrown(string raw) => Assert.Null(KTabular.Date(raw));

        // Other scripts have digits too. They read as "nothing here", never as a crash mid-import.
        [Theory]
        [InlineData("١/٢/٢٠٢٦")]
        [InlineData("1/2/2026 ٣:04")]
        [InlineData("١٧٦٧٣٢٣٠٤٥")]
        [InlineData("١٧٦٧٣٢٣٠٤٥٠٠٠")]
        public void DatesInOtherDigitsAreSkippedNotThrown(string raw) => Assert.Null(KTabular.Date(raw));

        [Fact]
        public void CountsAndDurationsInOtherDigitsAreSkippedNotThrown()
        {
            Assert.Null(KTabular.Count("١,٠٠٠"));
            Assert.Null(KTabular.Duration("١:٠٢"));
        }

        [Theory]
        [InlineData("1,234", 1234L)]
        [InlineData("12.5K", 12500L)]
        [InlineData("3m", 3000000L)]
        [InlineData("0", 0L)]
        [InlineData("n/a", null)]
        [InlineData("", null)]
        [InlineData("many", null)]
        public void CountsParse(string raw, long? expected) => Assert.Equal(expected, KTabular.Count(raw));

        [Theory]
        [InlineData("45%", 0.45)]
        [InlineData("45", 0.45)]
        [InlineData("0.45", 0.45)]
        public void SharesBecomeFractions(string raw, double expected) => Assert.Equal(expected, KTabular.Share(raw).Value, 6);

        [Theory]
        [InlineData("1:02:03", 3723.0)]
        [InlineData("2:05", 125.0)]
        [InlineData("15s", 15.0)]
        [InlineData("long", null)]
        public void DurationsParse(string raw, double? expected) => Assert.Equal(expected, KTabular.Duration(raw));

        [Fact]
        public void CsvHandlesQuotesAndEmbeddedNewlines()
        {
            var rows = KTabular.Csv("\uFEFFtitle,caption\r\n\"a, b\",\"say \"\"hi\"\"\nagain\"\r\n");
            var row = Assert.Single(rows);
            Assert.Equal("a, b", row["title"]);
            Assert.Equal("say \"hi\"\nagain", row["caption"]);
        }

        [Fact]
        public void CsvDetectsSemicolonsAndPadsShortRows()
        {
            var row = Assert.Single(KTabular.Csv("a;b;c\n1;2\n\n"));
            Assert.Equal("2", row["b"]);
            Assert.Equal("", row["c"]);
        }

        [Fact]
        public void JsonExportsAreFlattened()
        {
            var row = Assert.Single(KTabular.Json("{\"data\":{\"items\":[{\"id\":\"1\",\"stats\":{\"views\":9},\"tags\":[\"x\",\"y\"]}]}}"));
            Assert.Equal("9", row["stats.views"]);
            Assert.Equal("x y", row["tags"]);
        }

        [Theory]
        [InlineData("not json")]
        [InlineData("")]
        public void GarbageJsonGivesNoRows(string text)
        {
            Assert.Empty(KTabular.Json(text));
            Assert.Empty(KMessages.Parse(text));
        }

        [Fact]
        public void DoubleEncodedTextIsRepaired()
        {
            Assert.Equal("\u00e9", KMessages.Repair("\u00c3\u00a9"));
            Assert.Equal("caf\u00e9", KMessages.Repair("caf\u00e9"));
        }

        [Fact]
        public void RowIdsAreStableAndKeepPartsApart()
        {
            Assert.Equal(KID.Stable("a", "one", "two"), KID.Stable("a", "one", "two"));
            Assert.NotEqual(KID.Stable("a", "ab", "c"), KID.Stable("a", "a", "bc"));
            Assert.NotEqual(KID.Shape((object)null), KID.Shape(""));
        }

        [Theory]
        [InlineData(null, "\u2014")]
        [InlineData(999.0, "999")]
        [InlineData(1500.0, "1.5K")]
        [InlineData(25000.0, "25K")]
        [InlineData(2500000.0, "2.5M")]
        public void NumbersAreCompacted(double? n, string expected) => Assert.Equal(expected, KFmt.Compact(n));

        [Fact]
        public void MedianHandlesEmptyOddAndEven()
        {
            Assert.Null(KFmt.Median(Array.Empty<double>()));
            Assert.Equal(2, KFmt.Median(new double[] { 3, 1, 2 }));
            Assert.Equal(2.5, KFmt.Median(new double[] { 4, 1, 3, 2 }));
        }

        [Fact]
        public void QueryReadsWindowConditionAndSort()
        {
            var q = KAsk.Parse("top 5 videos from the last 7 days over 10k views", Now);
            Assert.Equal(KT.Secs(Now) - 7 * KT.Day, q.Since);
            Assert.Contains(("views", ">", 10000d), q.Conditions);
            Assert.Equal(("traction", true), q.Sort);
            Assert.Equal(5, q.Limit);
            Assert.Equal(new[] { "video" }, q.Kinds);
            Assert.Empty(q.Leftover);
        }

        [Fact]
        public void QueryReadsPercentagesAndAudience()
        {
            var q = KAsk.Parse("engagement over 5% with women 18-24", Now);
            Assert.Contains(("engagement", ">", 0.05), q.Conditions);
            Assert.Contains(("gender", "female"), q.Audience);
            Assert.Contains(("age", "18\u201324"), q.Audience);
        }

        [Theory]
        [InlineData("most viewed", "views")]
        [InlineData("most liked", "likes")]
        [InlineData("most commented", "comments")]
        [InlineData("most engaging", "engagement")]
        public void QuerySortsByTheNamedMetric(string text, string key) => Assert.Equal((key, true), KAsk.Parse(text, Now).Sort);

        /// Regression: \d matched other scripts' digits, and double.Parse or int.Parse then threw
        /// while the user was typing a question. A number too big for int threw as well.
        [Theory]
        [InlineData("clips from the last \u0665 days")]
        [InlineData("top \u0663")]
        [InlineData("worst 99999999999999999999")]
        public void QueryWithUnreadableNumbersDoesNotThrow(string text)
        {
            var q = KAsk.Parse(text, Now);
            Assert.Null(q.Since);
            Assert.Null(q.Limit);
        }

        [Fact]
        public void QueryReportsWordsItDidNotUnderstand() =>
            Assert.Equal(new[] { "zebra" }, KAsk.Parse("newest zebra", Now).Leftover);
    }
}
