using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using Xunit;

namespace Tweakaroo.Tests
{
    public class WidgetLogicTests
    {
        const double SynodicMonth = 29.530588853;
        static readonly DateTime NewMoon = new(2000, 1, 6, 18, 14, 0, DateTimeKind.Utc);

        [Theory]
        [InlineData(0.01, "New moon")]
        [InlineData(0.25, "First quarter")]
        [InlineData(0.5, "Full moon")]
        [InlineData(-0.25, "Last quarter")]
        public void MoonPhaseIsNamedByItsPlaceInTheCycle(double months, string name) =>
            Assert.Equal(name, MoonPhase.PhaseName(MoonPhase.Phase(NewMoon.AddDays(months * SynodicMonth))));

        [Theory]
        [InlineData("https://video.test/watch?v=abcDEF_-123&t=5")]
        [InlineData("https://video.test/live/abcDEF_-123?si=x")]
        [InlineData("  abcDEF_-123  ")]
        public void VideoIdIsReadFromALinkOrABareId(string link) => Assert.Equal("abcDEF_-123", ChatParsing.VideoId(link));

        [Theory]
        [InlineData(null)]
        [InlineData("https://video.test/channel/sample")]
        public void ALinkWithoutAVideoIdGivesNone(string link) => Assert.Null(ChatParsing.VideoId(link));

        [Fact]
        public void ChatTagsAreSplitFromTheLine()
        {
            var (tags, line) = ChatParsing.SplitTags("@color=#1F4E8C;display-name=Sample\\sViewer;flag= :viewer!viewer@chat.test PRIVMSG #room :a=b;c");
            Assert.Equal("Sample Viewer", tags["display-name"]);
            Assert.Equal("#1F4E8C", tags["color"]);
            Assert.Equal("", tags["flag"]);
            Assert.Equal(":viewer!viewer@chat.test PRIVMSG #room :a=b;c", line);
        }

        [Theory]
        [InlineData("photo.PNG", "Pictures")]
        [InlineData("clip.webm", "Media")]
        [InlineData("tool.lnk", "Apps")]
        [InlineData("backup.tar.gz", "Archives")]
        [InlineData("notes.md", "Documents")]
        [InlineData("no-extension", "Other")]
        public void DesktopFilesAreGroupedByExtension(string name, string group) => Assert.Equal(group, FileGroups.GroupOf(name));

        [Fact]
        public void AFolderIsAFolderEvenWhenItsNameLooksLikeAFile()
        {
            using var temp = new TempFolder();
            var folder = Directory.CreateDirectory(temp.File("holiday.png")).FullName;
            Assert.Equal("Folders", FileGroups.GroupOf(folder));
        }

        [Fact]
        public void NullWidgetListKeepsTheOtherSettings()
        {
            var saved = TolerantJson.Read<WidgetSave>("""{ "Items": null, "Hidden": true }""", TolerantJson.Options());
            Assert.Empty(saved.Items);
            Assert.True(saved.Hidden);
        }
    }
}
