using System;
using System.IO;
using System.Text.Json;
using Xunit;

namespace Tweakaroo.Tests
{
    // Store.Dir is global, and xUnit runs collections in parallel: any class that touches Store belongs in this one.
    [Collection("Store")]
    public sealed class SettingsTests : IDisposable
    {
        readonly TempFolder temp = new();
        readonly string original = Store.Dir;

        public SettingsTests() => Store.Dir = temp.Root;
        public void Dispose() { Store.Dir = original; temp.Dispose(); }

        [Fact]
        public void MissingFileGivesDefaults()
        {
            var fx = Store.Load<FX>("absent.json");
            Assert.True(fx.Master);
            Assert.Equal("stock", fx.Theme);
            Assert.Equal(Quality.Medium, fx.Perf.Quality);
        }

        [Theory]
        [InlineData("")]
        [InlineData("not json {{{")]
        [InlineData("null")]
        [InlineData("[1,2,3]")]
        public void UnreadableFileGivesDefaults(string content)
        {
            temp.Write("fx.json", content);
            var fx = Store.Load<FX>("fx.json");
            Assert.Equal("stock", fx.Theme);
            Assert.Equal(Skin.Glass, fx.Skin);
        }

        [Fact]
        public void PartialFileKeepsDefaultsForTheRest()
        {
            temp.Write("fx.json", "{\"Theme\":\"neon\",\"Trail\":{\"Style\":\"Comet\"},\"Unknown\":5}");
            var fx = Store.Load<FX>("fx.json");
            Assert.Equal("neon", fx.Theme);
            Assert.Equal(TrailStyle.Comet, fx.Trail.Style);
            Assert.Equal(1, fx.Trail.Size);
            Assert.True(fx.Apps.BootSplash);
        }

        [Fact]
        public void NullSectionsGiveDefaults()
        {
            temp.Write("fx.json", """
                { "Theme": null, "Trail": null, "Click": null, "Edge": null, "Border": null, "Wall": null,
                  "Filter": null, "TaskbarGlow": null, "Apps": null, "Shell": null, "Perf": null }
                """);
            var fx = Store.Load<FX>("fx.json");
            Assert.False(fx.UsesOverlay);
            Assert.Equal(Saved(new FX()), Saved(fx));
        }

        [Fact]
        public void NullInsideASectionKeepsTheRest()
        {
            temp.Write("fx.json", """{ "Perf": { "GameList": null, "Particles": 0.5 } }""");
            var fx = Store.Load<FX>("fx.json");
            Assert.Equal("", fx.Perf.GameList);
            Assert.Equal(0.5, fx.Perf.Particles);
        }

        // GameGuard, Quality and Fps have defaults that are not their enum's first value.
        [Theory]
        [InlineData("\"SomeFutureValue\"")]
        [InlineData("99")]
        [InlineData("null")]
        [InlineData("{}")]
        public void UnrecognisedChoiceOnlyResetsThatField(string value)
        {
            temp.Write("fx.json", $$"""
                { "Theme": "neon", "Skin": {{value}},
                  "Trail": { "Style": {{value}}, "Size": 2 },
                  "Perf": { "Quality": {{value}}, "Fps": {{value}}, "GameGuard": {{value}}, "GameList": "sample" } }
                """);
            var fx = Store.Load<FX>("fx.json");
            Assert.Equal("neon", fx.Theme);
            Assert.Equal(Skin.Glass, fx.Skin);
            Assert.Equal(TrailStyle.Off, fx.Trail.Style);
            Assert.Equal(2, fx.Trail.Size);
            Assert.Equal(Quality.Medium, fx.Perf.Quality);
            Assert.Equal(FrameCap.F30, fx.Perf.Fps);
            Assert.Equal(GuardMode.Pause, fx.Perf.GameGuard);
            Assert.Equal("sample", fx.Perf.GameList);
        }

        [Fact]
        public void ChoicesAreReadFromNamesInAnyCaseOrFromNumbers()
        {
            temp.Write("fx.json", """{ "Skin": "hIVE", "Perf": { "GameGuard": 1 } }""");
            var fx = Store.Load<FX>("fx.json");
            Assert.Equal(Skin.Hive, fx.Skin);
            Assert.Equal(GuardMode.Calm, fx.Perf.GameGuard);
        }

        static string Saved(FX fx) => JsonSerializer.Serialize(fx, Store.Json);

        [Fact]
        public void SaveThenLoadRoundTrips()
        {
            var fx = new FX { Theme = "sample", Skin = Skin.Hive, ColorA = new RGB(0.1, 0.2, 0.3) };
            fx.Edge.Mirror = true;
            fx.Perf.GameList = "sample-game";
            Store.Save("fx.json", fx);
            var back = Store.Load<FX>("fx.json");
            Assert.Equal("sample", back.Theme);
            Assert.Equal(Skin.Hive, back.Skin);
            Assert.Equal(fx.ColorA.Hex, back.ColorA.Hex);
            Assert.True(back.Edge.Mirror);
            Assert.Equal("sample-game", back.Perf.GameList);
        }

        [Fact]
        public void SaveWritesEnumsAsNamesAndLeavesNoTempFile()
        {
            Store.Save("fx.json", new FX { Skin = Skin.Neon });
            using var doc = JsonDocument.Parse(File.ReadAllText(temp.File("fx.json")));
            Assert.Equal("Neon", doc.RootElement.GetProperty("Skin").GetString());
            Assert.False(File.Exists(temp.File("fx.json.tmp")));
        }

        [Fact]
        public void SaveReplacesAnExistingFileAndCreatesTheFolder()
        {
            Store.Dir = temp.File("nested");
            Store.Save("fx.json", new FX { Theme = "first" });
            Store.Save("fx.json", new FX { Theme = "second" });
            Assert.Equal("second", Store.Load<FX>("fx.json").Theme);
        }

        [Fact]
        public void CopyIsIndependent()
        {
            var fx = new FX();
            var copy = fx.Copy();
            copy.Trail.Style = TrailStyle.Ember;
            Assert.Equal(TrailStyle.Off, fx.Trail.Style);
        }

        [Fact]
        public void PresetKeepsUserChoices()
        {
            var keep = new PerfFX { GameGuard = GuardMode.Calm, GameList = "sample", BatterySaver = false, Upscale = Upscale.PixelArt };
            var low = PerfFX.Preset(Quality.Low, keep);
            Assert.Equal(24, low.Hz);
            Assert.Equal(720, low.Lines);
            Assert.Equal(GuardMode.Calm, low.GameGuard);
            Assert.Equal("sample", low.GameList);
            Assert.False(low.BatterySaver);
            Assert.Equal(Upscale.PixelArt, low.Upscale);
            Assert.Null(PerfFX.Preset(Quality.Ultra, keep).Lines);
        }

        [Fact]
        public void OverlayAndFiltersFollowTheMasterSwitch()
        {
            var fx = new FX();
            Assert.False(fx.UsesOverlay);
            fx.Click.Style = ClickStyle.Ripple;
            fx.Filter.Scanlines = true;
            Assert.True(fx.UsesOverlay);
            Assert.True(fx.UsesFilters);
            fx.Master = false;
            Assert.False(fx.UsesOverlay);
            Assert.False(fx.UsesFilters);
        }

        [Fact]
        public void LabelsAreReadable()
        {
            Assert.Equal("Theme spin", Labels.Of(EdgeStyle.ThemeSpin));
            Assert.Equal("Phosphor CRT", Labels.Of(Skin.Phosphor));
            Assert.Equal("Glass", Labels.Of(Skin.Glass));
        }
    }
}
