using System.Linq;
using Xunit;

namespace Tweakaroo.Tests
{
    public class ColourAndThemeTests
    {
        [Theory]
        [InlineData(0, 0, 0, "#000000")]
        [InlineData(1, 1, 1, "#FFFFFF")]
        [InlineData(1, 0.5, 0, "#FF8000")]
        [InlineData(-3, 2, 0.2, "#00FF33")]
        public void HexClampsAndRounds(double r, double g, double b, string expected) =>
            Assert.Equal(expected, new RGB(r, g, b).Hex);

        [Theory]
        [InlineData(0, "#000000")]
        [InlineData(0.5, "#804020")]
        [InlineData(1, "#FF8040")]
        public void MixInterpolates(double t, string expected) =>
            Assert.Equal(expected, new RGB(0, 0, 0).Mix(new RGB(1, 128 / 255.0, 64 / 255.0), t).Hex);

        [Theory]
        [InlineData(0, "#FF0000")]
        [InlineData(1.0 / 3, "#00FF00")]
        [InlineData(2.0 / 3, "#0000FF")]
        [InlineData(1, "#FF0000")]
        [InlineData(-1.0 / 3, "#0000FF")]
        public void HueWrapsAroundTheWheel(double h, string expected) => Assert.Equal(expected, RGB.Hue(h).Hex);

        [Fact]
        public void HueWithoutSaturationIsGrey() => Assert.Equal("#808080", RGB.Hue(0.4, 0, 0.5).Hex);

        [Fact]
        public void UnpackSplitsChannels() => Assert.Equal(((byte)0x1F, (byte)0x4E, (byte)0x8C), ColourMath.Unpack(0x1F4E8C));

        [Theory]
        [InlineData("#1F4E8C")]
        [InlineData("#1f4e8c")]
        public void ParseHexReadsSixDigits(string text) => Assert.Equal(((byte)0x1F, (byte)0x4E, (byte)0x8C), ColourMath.ParseHex(text));

        [Theory]
        [InlineData(null)]
        [InlineData("")]
        [InlineData("1F4E8C0")]
        [InlineData("#FFF")]
        [InlineData("#GGGGGG")]
        [InlineData("#12345 ")]
        [InlineData("#FF1F4E8C")]
        public void ParseHexRejectsOtherShapes(string text) => Assert.Null(ColourMath.ParseHex(text));

        [Fact]
        public void ThemeIdsAreUnique() => Assert.Equal(Theme.All.Count, Theme.All.Select(t => t.Id).Distinct().Count());

        [Fact]
        public void EveryThemeBuildsAndRecordsItself()
        {
            foreach (var theme in Theme.All)
            {
                var fx = theme.Make(new FX());
                Assert.Equal(theme.Id, fx.Theme);
                Assert.Equal(theme.A.Hex, fx.ColorA.Hex);
                Assert.Equal(theme.B.Hex, fx.ColorB.Hex);
            }
        }

        [Fact]
        public void ApplyingAThemeKeepsMirrorAndPerformanceSettings()
        {
            var old = new FX();
            old.Edge.Mirror = true;
            old.Edge.MirrorGap = 7;
            old.Perf.Quality = Quality.Low;
            old.Apps.BootSplash = false;
            var fx = Theme.All.Single(t => t.Id == "stock").Make(old);
            Assert.True(fx.Edge.Mirror);
            Assert.Equal(7, fx.Edge.MirrorGap);
            Assert.Equal(EdgeStyle.Chase, fx.Edge.Style);   // the mirror needs an edge light
            Assert.Equal(Quality.Low, fx.Perf.Quality);
            Assert.False(fx.Apps.BootSplash);
        }
    }
}
