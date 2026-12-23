using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows.Media;

namespace Tweakaroo
{
    // ---------- Colour ----------

    public struct RGB
    {
        public double R { get; set; }
        public double G { get; set; }
        public double B { get; set; }
        public RGB(double r, double g, double b) { R = r; G = g; B = b; }

        public Color C(double a = 1) => Color.FromArgb((byte)Math.Round(Math.Clamp(a, 0, 1) * 255), B8(R), B8(G), B8(B));
        static byte B8(double v) => (byte)Math.Round(Math.Clamp(v, 0, 1) * 255);
        public RGB Mix(RGB o, double t) => new RGB(R + (o.R - R) * t, G + (o.G - G) * t, B + (o.B - B) * t);
        public string Hex => $"#{B8(R):X2}{B8(G):X2}{B8(B):X2}";

        public static RGB Hue(double h, double s = 1, double v = 1)
        {
            h = (h - Math.Floor(h)) * 6;
            int i = (int)h; double f = h - i, p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f));
            return i switch { 0 => new RGB(v, t, p), 1 => new RGB(q, v, p), 2 => new RGB(p, v, t), 3 => new RGB(p, q, v), 4 => new RGB(t, p, v), _ => new RGB(v, p, q) };
        }
    }

    // ---------- Options (the label is what the panel shows) ----------

    public enum TrailStyle { Off, Comet, Sparkle, Rainbow, Ember, Bubbles }
    public enum ClickStyle { Off, Ripple, Shockwave, Burst, Confetti }
    public enum EdgeStyle { Off, ThemeSpin, Rainbow, Breathe, Chase }
    public enum WallStyle { Off, Aurora, WarpStars, GlyphFall, SynthGrid, FlatColour, DotGrid, Phosphor, Wireframe3D, HexHive, Radar, ConfettiRain, BubbleFloat, RainbowWaves, Starburst, LavaLamp }
    public enum LaunchStyle { Off, Zoom, Portal, Cube3D, Flip3D }
    public enum BarStyle { Off, RetroPC, StatusPanel, TerminalStrip, Y2KHud, HiveConsole, TacticalBar }
    public enum BootStyle { LogoFlash, SelfTest, BootLog, TerminalLinkUp, MissionBriefing, HiveSignal }
    public enum Skin { Glass, Neon, Phosphor, Y2K, Hive, Tactical, RetroPC, Paper }
    public enum Quality { Low, Medium, High, Ultra, Custom }
    public enum FrameCap { F24, F30, F60, Display }
    public enum RenderRes { R720, R1080, R1440, Native }
    public enum Upscale { Smooth, Crisp, PixelArt }
    public enum GuardMode { Off, Calm, Pause }
    public enum CamShape { Circle, Rounded, Square, Hexagon, Wide }
    public enum ChatLayout { Column, Bubbles, Floating }

    public static class Labels
    {
        static readonly Dictionary<string, string> map = new()
        {
            ["ThemeSpin"] = "Theme spin", ["WarpStars"] = "Warp stars", ["GlyphFall"] = "Glyph fall", ["SynthGrid"] = "Synth grid",
            ["FlatColour"] = "Flat colour", ["DotGrid"] = "Dot grid", ["Phosphor"] = "Phosphor terminal", ["Wireframe3D"] = "3D wireframe",
            ["HexHive"] = "Hex hive", ["Radar"] = "Tactical radar", ["Cube3D"] = "3D cube", ["Flip3D"] = "3D flip",
            ["RetroPC"] = "Retro PC", ["StatusPanel"] = "Status panel", ["TerminalStrip"] = "Terminal strip", ["Y2KHud"] = "Y2K HUD",
            ["HiveConsole"] = "Hive console", ["TacticalBar"] = "Tactical bar", ["LogoFlash"] = "Logo flash", ["SelfTest"] = "PC self-test",
            ["BootLog"] = "Boot log", ["TerminalLinkUp"] = "Terminal link-up", ["MissionBriefing"] = "Mission briefing", ["HiveSignal"] = "Hive signal",
            ["Y2K"] = "Y2K chrome", ["F24"] = "24 fps", ["F30"] = "30 fps", ["F60"] = "60 fps", ["Display"] = "Display rate",
            ["ConfettiRain"] = "Confetti rain", ["BubbleFloat"] = "Bubble float", ["RainbowWaves"] = "Rainbow waves", ["LavaLamp"] = "Lava lamp",
            ["Floating"] = "See-through", ["R720"] = "720p", ["R1080"] = "1080p", ["R1440"] = "1440p", ["PixelArt"] = "Pixel art", ["Wide"] = "Wide 16:9",
        };
        public static string Of(Enum e) => map.TryGetValue(e.ToString(), out var s) ? s : e.ToString();
        public static string Of(Skin s) => s == Skin.Phosphor ? "Phosphor CRT" : s == Skin.RetroPC ? "Retro PC" : Of((Enum)s);
    }

    // ---------- Effect settings ----------

    public class TrailFX { public TrailStyle Style { get; set; } = TrailStyle.Off; public double Size { get; set; } = 1; public double Life { get; set; } = 0.6; }
    public class ClickFX { public ClickStyle Style { get; set; } = ClickStyle.Off; public double Size { get; set; } = 1; }
    public class EdgeFX
    {
        public EdgeStyle Style { get; set; } = EdgeStyle.Off;
        public double Width { get; set; } = 5;
        public double Speed { get; set; } = 1;
        /// Secret: the edge light repeated inwards as reflections, like an infinity mirror.
        public bool Mirror { get; set; }
        public double MirrorGap { get; set; } = 0;
        public double MirrorFade { get; set; } = 0.6;
        public double MirrorTwist { get; set; } = 0.45;
    }
    public class BorderFX { public bool On { get; set; } public double Width { get; set; } = 3; public double Radius { get; set; } = 8; public bool Animated { get; set; } = true; }
    public class WallFX { public WallStyle Style { get; set; } = WallStyle.Off; public double Opacity { get; set; } = 0.85; public double Speed { get; set; } = 1; }
    public class FilterFX
    {
        public bool Tint { get; set; } public double TintStrength { get; set; } = 0.12;
        public bool Scanlines { get; set; }
        public bool Vignette { get; set; } public double VignetteStrength { get; set; } = 0.45;
    }
    public class TaskbarGlowFX { public bool On { get; set; } public double Strength { get; set; } = 0.5; public bool Animated { get; set; } = true; }
    public class AppsFX { public LaunchStyle Launch { get; set; } = LaunchStyle.Off; public bool SwitchHUD { get; set; } public bool BootSplash { get; set; } = true; }
    public class ShellFX { public BarStyle Bar { get; set; } = BarStyle.Off; public BootStyle Boot { get; set; } = BootStyle.LogoFlash; public bool BarOnTop { get; set; } }

    public class PerfFX
    {
        public Quality Quality { get; set; } = Quality.Medium;
        public FrameCap Fps { get; set; } = FrameCap.F30;
        public RenderRes Res { get; set; } = RenderRes.R1080;
        public Upscale Upscale { get; set; } = Upscale.Smooth;
        /// Multiplies how many particles trails, clicks and star fields make.
        public double Particles { get; set; } = 0.8;
        /// What happens while a full-screen app or game is in front.
        public GuardMode GameGuard { get; set; } = GuardMode.Pause;
        /// Program names (without .exe) that always count as games.
        public string GameList { get; set; } = "";
        /// On battery, drop to the Low preset.
        public bool BatterySaver { get; set; } = true;

        public static PerfFX Preset(Quality q, PerfFX keep)
        {
            var p = new PerfFX { Quality = q, GameGuard = keep.GameGuard, GameList = keep.GameList, BatterySaver = keep.BatterySaver, Upscale = keep.Upscale };
            switch (q)
            {
                case Quality.Low: p.Fps = FrameCap.F24; p.Res = RenderRes.R720; p.Particles = 0.45; break;
                case Quality.High: p.Fps = FrameCap.F60; p.Res = RenderRes.R1440; p.Particles = 1; break;
                case Quality.Ultra: p.Fps = FrameCap.Display; p.Res = RenderRes.Native; p.Particles = 1.2; break;
                default: p.Fps = FrameCap.F30; p.Res = RenderRes.R1080; p.Particles = 0.8; break;
            }
            return p;
        }

        public double Hz => Fps switch { FrameCap.F24 => 24, FrameCap.F30 => 30, FrameCap.F60 => 60, _ => 120 };
        public double? Lines => Res switch { RenderRes.R720 => 720, RenderRes.R1080 => 1080, RenderRes.R1440 => 1440, _ => null };
    }

    public class FX
    {
        public bool Master { get; set; } = true;
        public string Theme { get; set; } = "stock";
        public RGB ColorA { get; set; } = new RGB(0, 0.9, 1);
        public RGB ColorB { get; set; } = new RGB(1, 0.2, 0.8);
        public TrailFX Trail { get; set; } = new();
        public ClickFX Click { get; set; } = new();
        public EdgeFX Edge { get; set; } = new();
        public BorderFX Border { get; set; } = new();
        public WallFX Wall { get; set; } = new();
        public FilterFX Filter { get; set; } = new();
        public TaskbarGlowFX TaskbarGlow { get; set; } = new();
        public AppsFX Apps { get; set; } = new();
        public ShellFX Shell { get; set; } = new();
        public Skin Skin { get; set; } = Skin.Glass;
        public PerfFX Perf { get; set; } = new();

        /// The front-window border has its own small window (FrontBorder), so it isn't counted here.
        public bool UsesOverlay => Master && (Trail.Style != TrailStyle.Off || Click.Style != ClickStyle.Off || Edge.Style != EdgeStyle.Off
            || TaskbarGlow.On || Apps.Launch != LaunchStyle.Off || Apps.SwitchHUD);
        public bool UsesFilters => Master && (Filter.Tint || Filter.Scanlines || Filter.Vignette);

        public FX Copy() => JsonSerializer.Deserialize<FX>(JsonSerializer.Serialize(this, Store.Json), Store.Json);
    }

    // ---------- Themes (one click sets a whole look) ----------

    public class Theme
    {
        public string Id, Name, Blurb;
        public RGB A, B;
        public Action<FX> Build;

        public FX Make(FX old)
        {
            var f = new FX { ColorA = A, ColorB = B, Theme = Id };
            f.Apps.BootSplash = old.Apps.BootSplash;
            f.Perf = old.Perf;
            f.Shell.BarOnTop = old.Shell.BarOnTop;
            Build(f);
            // The infinity mirror is yours, not the theme's: keep it (and its gap, fade and spiral).
            f.Edge.Mirror = old.Edge.Mirror;
            f.Edge.MirrorGap = old.Edge.MirrorGap; f.Edge.MirrorFade = old.Edge.MirrorFade; f.Edge.MirrorTwist = old.Edge.MirrorTwist;
            if (f.Edge.Mirror && f.Edge.Style == EdgeStyle.Off) f.Edge.Style = EdgeStyle.Chase;   // the mirror needs an edge light to reflect
            return f;
        }

        static Theme T(string id, string name, string blurb, RGB a, RGB b, Action<FX> build) => new Theme { Id = id, Name = name, Blurb = blurb, A = a, B = b, Build = build };

        public static readonly List<Theme> All = new()
        {
            T("neon", "Neon", "Cyan and magenta glow on everything", new RGB(0, 0.9, 1), new RGB(1, 0.2, 0.8), f =>
            {
                f.Skin = Skin.Neon; f.Trail.Style = TrailStyle.Comet; f.Click.Style = ClickStyle.Ripple; f.Edge.Style = EdgeStyle.ThemeSpin;
                f.Border.On = true; f.TaskbarGlow.On = true; f.Wall.Style = WallStyle.Aurora; f.Apps.Launch = LaunchStyle.Portal; f.Apps.SwitchHUD = true;
            }),
            T("terminal", "Glyph Fall", "Falling runes in ice blue, scanlines, chase light", new RGB(0.35, 0.85, 1), new RGB(0.1, 0.3, 0.75), f =>
            {
                f.Skin = Skin.Phosphor; f.Trail.Style = TrailStyle.Sparkle; f.Click.Style = ClickStyle.Burst; f.Edge.Style = EdgeStyle.Chase; f.Edge.Width = 4;
                f.Border.On = true; f.Border.Radius = 10; f.Wall.Style = WallStyle.GlyphFall; f.Filter.Scanlines = true; f.Apps.Launch = LaunchStyle.Zoom; f.Apps.SwitchHUD = true;
            }),
            T("sunset", "Sunset Drive", "Retro grid horizon, pink and orange", new RGB(1, 0.45, 0.2), new RGB(0.95, 0.2, 0.75), f =>
            {
                f.Trail.Style = TrailStyle.Rainbow; f.Click.Style = ClickStyle.Shockwave; f.Edge.Style = EdgeStyle.Breathe;
                f.TaskbarGlow.On = true; f.Wall.Style = WallStyle.SynthGrid; f.Apps.Launch = LaunchStyle.Zoom;
            }),
            T("inferno", "Inferno", "Embers from the pointer, hot edges", new RGB(1, 0.55, 0.1), new RGB(1, 0.15, 0.1), f =>
            {
                f.Trail.Style = TrailStyle.Ember; f.Click.Style = ClickStyle.Burst; f.Edge.Style = EdgeStyle.ThemeSpin; f.Edge.Width = 7;
                f.Border.On = true; f.TaskbarGlow.On = true; f.TaskbarGlow.Strength = 0.7; f.Filter.Vignette = true; f.Apps.Launch = LaunchStyle.Portal;
            }),
            T("space", "Deep Space", "Warp stars behind your windows", new RGB(0.45, 0.6, 1), new RGB(0.65, 0.3, 1), f =>
            {
                f.Trail.Style = TrailStyle.Sparkle; f.Click.Style = ClickStyle.Ripple; f.Border.On = true; f.Border.Width = 2;
                f.Wall.Style = WallStyle.WarpStars; f.Filter.Vignette = true; f.Apps.Launch = LaunchStyle.Zoom; f.Apps.SwitchHUD = true;
            }),
            T("party", "Party", "Rainbow edges, confetti clicks, bubbles", new RGB(1, 0.85, 0.1), new RGB(0.2, 0.8, 1), f =>
            {
                f.Trail.Style = TrailStyle.Bubbles; f.Click.Style = ClickStyle.Confetti; f.Edge.Style = EdgeStyle.Rainbow; f.Edge.Width = 6;
                f.TaskbarGlow.On = true; f.Apps.Launch = LaunchStyle.Portal;
            }),
            T("retro", "Retro PC", "Grey taskbar, teal desktop, self-test on startup", new RGB(0, 0.62, 0.62), new RGB(0.1, 0.2, 0.75), f =>
            {
                f.Skin = Skin.RetroPC; f.Shell.Bar = BarStyle.RetroPC; f.Shell.Boot = BootStyle.SelfTest;
                f.Wall.Style = WallStyle.FlatColour; f.Wall.Opacity = 1;
                f.Border.On = true; f.Border.Width = 3; f.Border.Radius = 0; f.Border.Animated = false;
                f.Filter.Scanlines = true; f.Click.Style = ClickStyle.Ripple; f.Click.Size = 0.6;
            }),
            T("lab", "Mono Lab", "Status panel, dot-grid desktop, boot log", new RGB(0.53, 0.82, 0.76), new RGB(0.72, 0.58, 0.95), f =>
            {
                f.Shell.Bar = BarStyle.StatusPanel; f.Shell.Boot = BootStyle.BootLog; f.Wall.Style = WallStyle.DotGrid; f.Wall.Opacity = 1;
                f.Border.On = true; f.Border.Width = 2; f.Border.Radius = 8; f.Border.Animated = false; f.Apps.SwitchHUD = true;
            }),
            T("stealth", "Stealth", "Quiet: thin border and a soft vignette", new RGB(0.85, 0.87, 0.92), new RGB(0.4, 0.43, 0.5), f =>
            {
                f.Click.Style = ClickStyle.Ripple; f.Click.Size = 0.7; f.Border.On = true; f.Border.Width = 2; f.Border.Animated = false;
                f.Filter.Vignette = true; f.Filter.VignetteStrength = 0.3;
            }),
            T("wasteland", "Wasteland Terminal", "Green phosphor CRT, flicker, scanlines, link-up boot", new RGB(0.25, 1, 0.45), new RGB(0.05, 0.45, 0.15), f =>
            {
                f.Skin = Skin.Phosphor; f.Shell.Bar = BarStyle.TerminalStrip; f.Shell.Boot = BootStyle.TerminalLinkUp;
                f.Wall.Style = WallStyle.Phosphor; f.Wall.Opacity = 1;
                f.Filter.Scanlines = true; f.Filter.Vignette = true; f.Filter.VignetteStrength = 0.55; f.Filter.Tint = true; f.Filter.TintStrength = 0.06;
                f.Border.On = true; f.Border.Width = 2; f.Border.Radius = 4; f.Border.Animated = false;
                f.Click.Style = ClickStyle.Ripple; f.Click.Size = 0.7; f.Apps.Launch = LaunchStyle.Flip3D;
            }),
            T("amber", "Amber Terminal", "The same CRT in warm amber phosphor", new RGB(1, 0.7, 0.15), new RGB(0.55, 0.3, 0.02), f =>
            {
                f.Skin = Skin.Phosphor; f.Shell.Bar = BarStyle.TerminalStrip; f.Shell.Boot = BootStyle.TerminalLinkUp;
                f.Wall.Style = WallStyle.Phosphor; f.Wall.Opacity = 1;
                f.Filter.Scanlines = true; f.Filter.Vignette = true; f.Filter.VignetteStrength = 0.55;
                f.Border.On = true; f.Border.Width = 2; f.Border.Radius = 4; f.Border.Animated = false;
                f.Click.Style = ClickStyle.Ripple; f.Click.Size = 0.7; f.Apps.Launch = LaunchStyle.Flip3D;
            }),
            T("y2k", "Y2K Game", "Shiny metal HUD, spinning 3D wireframe, early-2000s game menus", new RGB(0.35, 0.75, 1), new RGB(0.85, 0.9, 1), f =>
            {
                f.Skin = Skin.Y2K; f.Shell.Bar = BarStyle.Y2KHud; f.Shell.Boot = BootStyle.LogoFlash;
                f.Wall.Style = WallStyle.Wireframe3D; f.Wall.Opacity = 1;
                f.Border.On = true; f.Border.Width = 3; f.Border.Radius = 10;
                f.Trail.Style = TrailStyle.Sparkle; f.Click.Style = ClickStyle.Shockwave; f.Apps.Launch = LaunchStyle.Cube3D; f.Apps.SwitchHUD = true;
                f.Edge.Style = EdgeStyle.ThemeSpin; f.Edge.Width = 3;
            }),
            T("hive", "Hive", "Living hive: hex grid, bio-glow, organic pulses", new RGB(0.55, 1, 0.75), new RGB(0.1, 0.35, 0.4), f =>
            {
                f.Skin = Skin.Hive; f.Shell.Bar = BarStyle.HiveConsole; f.Shell.Boot = BootStyle.HiveSignal;
                f.Wall.Style = WallStyle.HexHive; f.Wall.Opacity = 1; f.Filter.Vignette = true; f.Filter.VignetteStrength = 0.6;
                f.Border.On = true; f.Border.Width = 2; f.Border.Radius = 14;
                f.Trail.Style = TrailStyle.Bubbles; f.Click.Style = ClickStyle.Ripple; f.Apps.Launch = LaunchStyle.Portal; f.Edge.Style = EdgeStyle.Breathe; f.Edge.Width = 4;
            }),
            T("tactical", "Tactical", "Military command screen: radar, grid, stencil bar", new RGB(0.95, 0.75, 0.25), new RGB(0.35, 0.42, 0.22), f =>
            {
                f.Skin = Skin.Tactical; f.Shell.Bar = BarStyle.TacticalBar; f.Shell.Boot = BootStyle.MissionBriefing;
                f.Wall.Style = WallStyle.Radar; f.Wall.Opacity = 1;
                f.Filter.Scanlines = true; f.Filter.Vignette = true; f.Filter.VignetteStrength = 0.4;
                f.Border.On = true; f.Border.Width = 2; f.Border.Radius = 0; f.Border.Animated = false;
                f.Click.Style = ClickStyle.Shockwave; f.Click.Size = 0.6; f.Apps.Launch = LaunchStyle.Flip3D;
            }),
            // ---- Bright colourways (same names and looks as the Mac version) ----
            T("candypop", "Candy Pop", "Hot pink and aqua with confetti falling behind your windows", new RGB(1, 0.3, 0.7), new RGB(0.2, 0.9, 0.95), f =>
            {
                f.Skin = Skin.Neon; f.Wall.Style = WallStyle.ConfettiRain; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Sparkle; f.Click.Style = ClickStyle.Confetti;
                f.Edge.Style = EdgeStyle.ThemeSpin; f.Edge.Width = 4; f.Border.On = true; f.Border.Radius = 14; f.Apps.Launch = LaunchStyle.Portal;
            }),
            T("citrus", "Citrus Splash", "Orange and lime, a spinning starburst, zesty clicks", new RGB(1, 0.6, 0.1), new RGB(0.6, 0.95, 0.15), f =>
            {
                f.Skin = Skin.Glass; f.Wall.Style = WallStyle.Starburst; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Comet; f.Click.Style = ClickStyle.Burst;
                f.Edge.Style = EdgeStyle.Breathe; f.Edge.Width = 5; f.TaskbarGlow.On = true; f.Apps.Launch = LaunchStyle.Zoom;
            }),
            T("bubblegum", "Bubblegum", "Soft pink and lilac, bubbles drifting up", new RGB(1, 0.5, 0.8), new RGB(0.7, 0.55, 1), f =>
            {
                f.Skin = Skin.Hive; f.Wall.Style = WallStyle.BubbleFloat; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Bubbles; f.Click.Style = ClickStyle.Ripple;
                f.Border.On = true; f.Border.Radius = 18; f.Apps.Launch = LaunchStyle.Portal; f.Apps.SwitchHUD = true;
            }),
            T("limerush", "Lime Rush", "Electric lime and teal waves, chase lights", new RGB(0.65, 1, 0.1), new RGB(0.05, 0.8, 0.7), f =>
            {
                f.Skin = Skin.Neon; f.Wall.Style = WallStyle.RainbowWaves; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Comet; f.Click.Style = ClickStyle.Shockwave;
                f.Edge.Style = EdgeStyle.Chase; f.Edge.Width = 4; f.Apps.Launch = LaunchStyle.Zoom;
            }),
            T("ultraviolet", "Ultraviolet", "Deep violet and blacklight magenta, a lava lamp desktop", new RGB(0.6, 0.25, 1), new RGB(1, 0.2, 0.85), f =>
            {
                f.Skin = Skin.Neon; f.Wall.Style = WallStyle.LavaLamp; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Sparkle; f.Click.Style = ClickStyle.Ripple;
                f.Edge.Style = EdgeStyle.ThemeSpin; f.Edge.Width = 5; f.Filter.Vignette = true; f.Filter.VignetteStrength = 0.35; f.Apps.Launch = LaunchStyle.Portal;
            }),
            T("oceanpop", "Ocean Pop", "Bright sea blue and turquoise, rising bubbles", new RGB(0.1, 0.6, 1), new RGB(0.1, 0.95, 0.8), f =>
            {
                f.Skin = Skin.Glass; f.Wall.Style = WallStyle.BubbleFloat; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Bubbles; f.Click.Style = ClickStyle.Ripple;
                f.Edge.Style = EdgeStyle.Breathe; f.Edge.Width = 4; f.TaskbarGlow.On = true; f.Apps.Launch = LaunchStyle.Zoom;
            }),
            T("sherbet", "Sherbet", "Peach, raspberry and lemon in a slow lava lamp", new RGB(1, 0.65, 0.45), new RGB(1, 0.35, 0.55), f =>
            {
                f.Skin = Skin.Paper; f.Wall.Style = WallStyle.LavaLamp; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Rainbow; f.Click.Style = ClickStyle.Confetti;
                f.Border.On = true; f.Border.Radius = 16; f.Border.Animated = false; f.Apps.Launch = LaunchStyle.Flip3D;
            }),
            T("lemon", "Electric Lemon", "Zingy yellow and hot orange, a starburst desktop", new RGB(1, 0.92, 0.1), new RGB(1, 0.45, 0.05), f =>
            {
                f.Skin = Skin.Y2K; f.Wall.Style = WallStyle.Starburst; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Sparkle; f.Click.Style = ClickStyle.Shockwave;
                f.Edge.Style = EdgeStyle.Chase; f.Edge.Width = 3; f.Apps.Launch = LaunchStyle.Cube3D;
            }),
            T("coral", "Coral Reef", "Coral, sea green and sunny yellow in rolling waves", new RGB(1, 0.45, 0.4), new RGB(0.1, 0.8, 0.65), f =>
            {
                f.Skin = Skin.Hive; f.Wall.Style = WallStyle.RainbowWaves; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Bubbles; f.Click.Style = ClickStyle.Ripple;
                f.Border.On = true; f.Border.Radius = 16; f.TaskbarGlow.On = true; f.Apps.Launch = LaunchStyle.Portal;
            }),
            T("cottoncandy", "Cotton Candy", "Pastel pink and baby blue, soft aurora and a gentle glow", new RGB(1, 0.7, 0.85), new RGB(0.6, 0.8, 1), f =>
            {
                f.Skin = Skin.Paper; f.Wall.Style = WallStyle.Aurora; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Sparkle; f.Click.Style = ClickStyle.Ripple;
                f.Edge.Style = EdgeStyle.Breathe; f.Edge.Width = 6; f.Apps.SwitchHUD = true;
            }),
            T("arcade", "Arcade Glow", "Neon arcade cabinet: synth grid, scanlines, chase lights", new RGB(0.1, 1, 0.9), new RGB(1, 0.1, 0.6), f =>
            {
                f.Skin = Skin.Neon; f.Wall.Style = WallStyle.SynthGrid; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Comet; f.Click.Style = ClickStyle.Burst;
                f.Edge.Style = EdgeStyle.Chase; f.Edge.Width = 5; f.Filter.Scanlines = true; f.Shell.Bar = BarStyle.Y2KHud; f.Apps.Launch = LaunchStyle.Cube3D; f.Apps.SwitchHUD = true;
            }),
            T("rainbowriot", "Rainbow Riot", "Every colour at once: rainbow waves, edges and confetti", new RGB(1, 0.2, 0.4), new RGB(0.2, 0.5, 1), f =>
            {
                f.Skin = Skin.Neon; f.Wall.Style = WallStyle.RainbowWaves; f.Wall.Opacity = 1; f.Trail.Style = TrailStyle.Rainbow; f.Click.Style = ClickStyle.Confetti;
                f.Edge.Style = EdgeStyle.Rainbow; f.Edge.Width = 6; f.TaskbarGlow.On = true; f.Apps.Launch = LaunchStyle.Portal; f.Apps.SwitchHUD = true;
            }),
            // Goes with Tweakaroo's own space-office look: porcelain blue and jade, stars behind the windows.
            T("station", "Orbit Office", "Porcelain blue and jade, glass widgets, stars behind your windows", new RGB(0.165, 0.639, 0.925), new RGB(0.373, 0.639, 0.494), f =>
            {
                f.Skin = Skin.Glass; f.Wall.Style = WallStyle.WarpStars; f.Wall.Opacity = 0.9; f.Trail.Style = TrailStyle.Sparkle; f.Click.Style = ClickStyle.Ripple;
                f.Edge.Style = EdgeStyle.ThemeSpin; f.Edge.Width = 3; f.Border.On = true; f.Border.Width = 2; f.Border.Radius = 14; f.TaskbarGlow.On = true;
                f.Apps.Launch = LaunchStyle.Zoom; f.Apps.SwitchHUD = true;
            }),
            T("stock", "Stock", "Every effect off. Plain system look.", new RGB(0, 0.9, 1), new RGB(1, 0.2, 0.8), f => { }),
        };
    }

    // ---------- Saving ----------

    public static class Store
    {
        public static readonly string Dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Tweakaroo");
        public static readonly JsonSerializerOptions Json = new() { WriteIndented = true, Converters = { new JsonStringEnumConverter() } };

        public static T Load<T>(string name) where T : new()
        {
            try
            {
                var p = Path.Combine(Dir, name);
                if (File.Exists(p)) return JsonSerializer.Deserialize<T>(File.ReadAllText(p), Json) ?? new T();
            }
            catch { }
            return new T();
        }

        public static void Save<T>(string name, T value)
        {
            try
            {
                Directory.CreateDirectory(Dir);
                var p = Path.Combine(Dir, name);
                File.WriteAllText(p + ".tmp", JsonSerializer.Serialize(value, Json));
                File.Move(p + ".tmp", p, true);
            }
            catch { }
        }
    }

    /// The one place settings live. Anything that draws listens to Changed.
    public static class AppState
    {
        public static FX Fx = Store.Load<FX>("fx.json");
        public static event Action Changed;
        static bool pending;

        public static void Update(Action<FX> change)
        {
            change(Fx);
            Fire();
        }

        public static void Apply(Theme t) { Fx = t.Make(Fx); Fire(); }

        public static void Fire()
        {
            Changed?.Invoke();
            if (pending) return;
            pending = true;
            System.Windows.Threading.Dispatcher.CurrentDispatcher.BeginInvoke(new Action(() => { pending = false; Store.Save("fx.json", Fx); }), System.Windows.Threading.DispatcherPriority.Background);
        }
    }
}
