using System;
using System.IO;
using System.Linq;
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
        public void SavingSaysWhetherItWorked()
        {
            Assert.True(Store.Save("fx.json", new FX()));
            Store.Dir = temp.Write("a-file-not-a-folder", "");
            Assert.False(Store.Save("fx.json", new FX()));
        }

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

        [Theory]
        [InlineData("""{ "Theme": "neon", "Trail": { "Size": null, "Life": 2 } }""")]
        [InlineData("""{ "Theme": "neon", "Trail": { "Size": "big", "Life": 2 } }""")]
        [InlineData("""{ "Theme": "neon", "Trail": { "Size": [1], "Life": 2 } }""")]
        [InlineData("""{ "Theme": "neon", "Trail": { "Life": 2 }, "Border": { "On": null } }""")]
        [InlineData("""{ "Theme": "neon", "Trail": { "Life": 2 }, "Border": { "On": "yes" } }""")]
        public void UnusableValueCostsOnlyThatSetting(string content)
        {
            temp.Write("fx.json", content);
            var expected = new FX { Theme = "neon" };
            expected.Trail.Life = 2;
            Assert.Equal(Saved(expected), Saved(Store.Load<FX>("fx.json")));
        }

        [Theory]
        [InlineData("5")]
        [InlineData("\"Comet\"")]
        [InlineData("[]")]
        public void WrongTypeForASectionCostsOnlyThatSection(string value)
        {
            temp.Write("fx.json", $$"""{ "Theme": "neon", "Trail": {{value}}, "Click": { "Size": 2 } }""");
            var expected = new FX { Theme = "neon" };
            expected.Click.Size = 2;
            Assert.Equal(Saved(expected), Saved(Store.Load<FX>("fx.json")));
        }

        // Nothing saved today starts non-null, so this needs its own type.
        public class Optional { public int? Limit { get; set; } = 5; }

        [Fact]
        public void DeliberateNullOnANullableSettingIsKept()
        {
            temp.Write("optional.json", """{ "Limit": null }""");
            Assert.Null(Store.Load<Optional>("optional.json").Limit);
        }

        [Fact]
        public void UnknownWidgetKindsAreDroppedAndTheRestKept()
        {
            temp.Write("widgets.json", """
                { "Hidden": true, "Items": [
                    { "Kind": "Notes", "Text": "sample" },
                    { "Kind": "Hologram" }, { "Kind": 999 }, { "Kind": null }, { "Kind": {} }, { "Text": "no kind" }, null, 5,
                    { "Kind": "Todo", "X": "left", "List": ["one"] } ] }
                """);
            var saved = Store.Load<WidgetSave>("widgets.json");
            Assert.True(saved.Hidden);
            Assert.Equal(new[] { WidgetKind.Notes, WidgetKind.Todo }, saved.Items.Select(i => i.Kind));
            Assert.Equal("sample", saved.Items[0].Text);
            Assert.Equal("one", Assert.Single(saved.Items[1].List));
        }

        [Fact]
        public void AnEmptyWidgetEntryInAnOtherwiseGoodFileIsSkipped()
        {
            // Nothing here is the wrong type, so this takes the ordinary read, not the repair path.
            temp.Write("widgets.json", """{ "Items": [ { "Kind": "Notes" }, null, { "Kind": "Todo" } ] }""");
            var saved = Store.Load<WidgetSave>("widgets.json");
            Assert.Equal(new[] { WidgetKind.Notes, WidgetKind.Todo }, saved.Items.Select(i => i.Kind));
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
