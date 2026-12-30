using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Media;

namespace Tweakaroo
{
    // Tweakaroo's own window: the "space office" look (the same as the Mac version's Station.swift).
    //
    // A bright office on a station above the Earth, drawn the way glossy screens were drawn around the
    // turn of the century (gel buttons with a split highlight, glass panels, sky and water blues), with
    // porcelain blue and white, jade, a round moon gate, cloud scrolls and window lattice. Everything is
    // drawn here in code: no pictures, and nothing is animated while you are not touching it.
    //
    // This is only how Tweakaroo's own window looks. The themes and skins you put on your desktop are
    // separate and unchanged. The look Tweakaroo had before is still here as "Classic dark".

    /// How Tweakaroo's own window is drawn.
    public enum AppLook { Station, Night, Classic }

    public enum Tone { Plain, Hover, Blue, Jade, Sun, Red }

    /// Every colour the panel uses, for the look that is switched on.
    public static class Look
    {
        public static AppLook Mode => Enum.TryParse<AppLook>(TweakPanel.M.Look, out var l) ? l : AppLook.Station;
        public static bool Classic => Mode == AppLook.Classic;
        public static bool Night => Mode == AppLook.Night;

        public static string Name(AppLook l) => l switch { AppLook.Station => "Space office", AppLook.Night => "Night shift", _ => "Classic dark" };
        public static string Blurb(AppLook l) => l switch
        {
            AppLook.Station => "Bright porcelain and glass, with a window onto space.",
            AppLook.Night => "The same office with the lights down.",
            _ => "The dark look from before, in your theme's colours.",
        };

        public static Color Hex(uint v, double alpha = 1)
        {
            var (r, g, b) = HexColour.Unpack(v);
            return Color.FromArgb((byte)Math.Round(alpha * 255), r, g, b);
        }
        public static string Web(Color c) => $"#{c.A:X2}{c.R:X2}{c.G:X2}{c.B:X2}";
        static Color Pick(Color station, Color night, Color classic) => Mode switch { AppLook.Station => station, AppLook.Night => night, _ => classic };
        static Color ThemeColour => AppState.Fx.ColorA.C();

        // Named colours of the set.
        public static readonly Color Cobalt = Hex(0x1F4E8C), PorcelainBlue = Hex(0x6E9BD1), Porcelain = Hex(0xF4F1EA), Ink = Hex(0x0E1420), Silver = Hex(0xC9CED6);
        public static readonly Color Jade = Hex(0x5FA37E), JadeDeep = Hex(0x2F6B4F), Copper = Hex(0xB87333), Aqua = Hex(0x2AA3EC), Sky = Hex(0xBFE6FB), Tangerine = Hex(0xFF9A3D);

        /// Behind everything on the right-hand side.
        public static Color Bg => Pick(Hex(0xE4EFF7), Hex(0x081120), Color.FromRgb(13, 15, 21));
        /// The left-hand list (Classic only: the other looks draw a rail).
        public static Color Side => Pick(Hex(0x235C9E), Hex(0x10274A), Color.FromRgb(17, 19, 26));
        public static Color Card => Pick(Hex(0xF7FBFE), Hex(0x101B2E), Color.FromRgb(22, 25, 33));
        public static Color Line => Pick(Hex(0xC2D5E4), Hex(0x243955), Color.FromRgb(40, 44, 56));
        /// The edge of a card or a button.
        public static Color Rim => Pick(Hex(0x9FBBD2), Hex(0x34527A), Color.FromRgb(58, 63, 80));
        public static Color Text => Pick(Hex(0x0E1A2C), Hex(0xE8F2FB), Colors.White);
        public static Color Dim => Pick(Hex(0x506684), Hex(0x8FA7C4), Color.FromRgb(150, 156, 172));
        public static Color Heading => Pick(Cobalt, Hex(0x9CCBFF), Colors.White);
        /// The colour of switched-on things. Classic uses your theme's primary colour, as it always did.
        public static Color Accent => Pick(Hex(0x1F8FE0), Hex(0x4DB8FF), ThemeColour);
        public static Color OnAccent => Pick(Colors.White, Hex(0x04121F), Colors.Black);
        public static Color Field => Pick(Colors.White, Hex(0x0B1626), Color.FromRgb(12, 14, 19));
        public static Color Good => Pick(Hex(0x23805F), Hex(0x6FE0B0), Color.FromRgb(90, 220, 120));
        public static Color Bad => Pick(Hex(0xB32E1B), Hex(0xFF8A78), Color.FromRgb(255, 110, 100));

        public static Brush B(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }

        static readonly Point Top = new(0, 0), Bottom = new(0, 1), Left = new(0, 0), Right = new(1, 0);

        static LinearGradientBrush Stops(Point from, Point to, params (uint colour, double at)[] stops)
        {
            var g = new LinearGradientBrush { StartPoint = from, EndPoint = to };
            foreach (var (colour, at) in stops) g.GradientStops.Add(new GradientStop(Hex(colour), at));
            g.Freeze();
            return g;
        }

        /// The four colours of a gel, top to bottom: lighter above the middle, deeper just below it.
        public static uint[] GelStops(Tone tone) => tone switch
        {
            Tone.Plain => Night ? new uint[] { 0x36537A, 0x243C5F, 0x182C4B, 0x203758 } : new uint[] { 0xFFFFFF, 0xF2F8FC, 0xDFECF5, 0xEAF4FA },
            Tone.Hover => Night ? new uint[] { 0x416290, 0x2C4870, 0x1E3558, 0x284268 } : new uint[] { 0xFFFFFF, 0xE6F4FD, 0xCFE7F7, 0xE0F1FB },
            Tone.Blue => new uint[] { 0xA5DCFF, 0x55B1EF, 0x2190DE, 0x4AA9E8 },
            Tone.Jade => new uint[] { 0xA9ECD0, 0x58C49B, 0x2FA57B, 0x4DBB92 },
            Tone.Sun => new uint[] { 0xFFD9A8, 0xFFB05C, 0xFF9230, 0xFFA64D },
            _ => new uint[] { 0xFFB1A1, 0xF0624C, 0xDC3D27, 0xEC5A43 },
        };

        /// The glossy fill with a split highlight.
        public static LinearGradientBrush Gel(Tone tone)
        {
            var c = GelStops(tone);
            return Stops(Top, Bottom, (c[0], 0), (c[1], 0.46), (c[2], 0.54), (c[3], 1));
        }

        public static Color GelRim(Tone tone) => tone switch
        {
            Tone.Blue => Hex(0x1873BD), Tone.Jade => Hex(0x23805F), Tone.Sun => Hex(0xD9761C), Tone.Red => Hex(0xB32E1B), _ => Rim,
        };

        public static Color GelText(Tone tone) => tone switch
        {
            Tone.Blue or Tone.Jade or Tone.Red => Colors.White,
            Tone.Sun => Hex(0x3B1D00),
            _ => Night ? Hex(0xE8F2FB) : Cobalt,
        };

        /// A glass panel (the fill of a card).
        public static Brush Glass => Classic ? B(Card) : Night ? Stops(Top, Bottom, (0x142238, 0), (0x0E1929, 1)) : Stops(Top, Bottom, (0xFCFEFF, 0), (0xEEF6FB, 1));

        /// The cobalt glass rail down the left.
        public static Brush Rail => Night ? Stops(Left, Right, (0x16335C, 0), (0x10274A, 0.55), (0x0B1D3A, 1)) : Stops(Left, Right, (0x2F74BD, 0), (0x235C9E, 0.55), (0x1B4A84, 1));

        /// Jade to aqua to cobalt: the line under bars and banners.
        public static readonly Brush Ribbon = Stops(Left, Right, (0x5FA37E, 0), (0x2AA3EC, 0.5), (0x1F4E8C, 1));
    }

    /// The view out of the office window: night sky, stars and the bright edge of the Earth, behind a
    /// lattice screen. Drawn once for its size; nothing in it moves.
    public class SpaceWindow : FrameworkElement
    {
        public bool Lattice = true;

        static readonly Brush[] Stars = { Look.B(Look.Hex(0xFFFFFF, 0.3)), Look.B(Look.Hex(0xFFFFFF, 0.45)), Look.B(Look.Hex(0xFFFFFF, 0.65)), Look.B(Look.Hex(0xFFFFFF, 0.85)) };

        protected override void OnRender(DrawingContext dc)
        {
            double w = ActualWidth, h = ActualHeight;
            if (w < 2 || h < 2) return;
            var all = new Rect(0, 0, w, h);
            dc.PushClip(new RectangleGeometry(all));

            var sky = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(0, 1) };
            sky.GradientStops.Add(new GradientStop(Look.Hex(0x040A1A), 0));
            sky.GradientStops.Add(new GradientStop(Look.Hex(0x081A3A), 0.48));
            sky.GradientStops.Add(new GradientStop(Look.Hex(0x0F3466), 1));
            dc.DrawRectangle(sky, null, all);

            // Stars: the same ones every time.
            ulong seed = 0x51A7E0FFCE;
            double Rnd()
            {
                seed = unchecked(seed * 6364136223846793005UL + 1442695040888963407UL);
                return ((seed >> 33) % 10000) / 10000.0;
            }
            int count = (int)(w / 9);
            for (int i = 0; i < count; i++)
            {
                double x = Rnd() * w, y = Rnd() * h * 0.9, d = 0.6 + Rnd() * 1.3;
                dc.DrawEllipse(Stars[(int)(Rnd() * 3.999)], null, new Point(x, y), d / 2, d / 2);
            }

            // The Earth's edge, rising from the lower right.
            double radius = Math.Max(w * 0.62, 320);
            var centre = new Point(w * 0.70, h + radius * 0.80);
            foreach (var (grow, alpha) in new[] { (26.0, 0.05), (16.0, 0.09), (8.0, 0.16), (3.0, 0.3) })
                dc.DrawEllipse(Look.B(Look.Hex(0x7FD0F7, alpha)), null, centre, radius + grow, radius + grow);
            var earth = new RadialGradientBrush { MappingMode = BrushMappingMode.Absolute, Center = centre, GradientOrigin = centre, RadiusX = radius, RadiusY = radius };
            earth.GradientStops.Add(new GradientStop(Look.Hex(0x1B62B3), 0));
            earth.GradientStops.Add(new GradientStop(Look.Hex(0x2A86D6), 0.90));
            earth.GradientStops.Add(new GradientStop(Look.Hex(0x7FD0F7), 0.975));
            earth.GradientStops.Add(new GradientStop(Look.Hex(0xE4F8FF), 1));
            dc.DrawEllipse(earth, null, centre, radius, radius);

            // A few soft cloud bands on the planet, following its curve.
            foreach (var (inset, alpha) in new[] { (10.0, 0.16), (22.0, 0.10), (38.0, 0.07) })
            {
                double rr = radius - inset;
                Point At(double degrees) => new(centre.X + rr * Math.Cos(degrees * Math.PI / 180), centre.Y + rr * Math.Sin(degrees * Math.PI / 180));
                var arc = new StreamGeometry();
                using (var g = arc.Open())
                {
                    g.BeginFigure(At(-118), false, false);
                    g.ArcTo(At(-62), new Size(rr, rr), 0, false, SweepDirection.Clockwise, true, false);
                }
                var pen = new Pen(Look.B(Look.Hex(0xFFFFFF, alpha)), 5) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round, DashCap = PenLineCap.Round, DashStyle = new DashStyle(new[] { 9.2, 6.0, 3.6, 8.0 }, 0) };
                dc.DrawGeometry(null, pen, arc);
            }

            if (Lattice)
            {
                // The lattice screen at the right-hand end of the window, fading towards the middle.
                double wide = Math.Min(w * 0.34, 300);
                var box = new Rect(w - wide, -4, wide + 4, h + 8);
                var fade = new LinearGradientBrush { MappingMode = BrushMappingMode.Absolute, StartPoint = new Point(box.Left, 0), EndPoint = new Point(box.Right, 0) };
                fade.GradientStops.Add(new GradientStop(Color.FromArgb(0, 255, 255, 255), 0));
                fade.GradientStops.Add(new GradientStop(Colors.White, 1));
                dc.PushOpacityMask(fade);
                dc.DrawGeometry(Look.B(Look.Hex(0xF4F1EA, 0.34)), new Pen(Look.B(Look.Hex(0xF4F1EA, 0.34)), 1.5), Shapes.LatticeScreen(box, 24));
                dc.Pop();
            }
            dc.Pop();
        }
    }

    /// The shapes of the set, as geometry.
    public static class Shapes
    {
        /// A window screen: upright and level bars with small square knots where they would be tied.
        public static Geometry LatticeScreen(Rect r, double cell)
        {
            var group = new GeometryGroup { FillRule = FillRule.Nonzero };
            int cols = Math.Max((int)Math.Ceiling(r.Width / cell), 1), rows = Math.Max((int)Math.Ceiling(r.Height / cell), 1);
            for (int c = 0; c <= cols; c++) group.Children.Add(new LineGeometry(new Point(r.Left + c * cell, r.Top), new Point(r.Left + c * cell, r.Bottom)));
            for (int row = 0; row <= rows; row++) group.Children.Add(new LineGeometry(new Point(r.Left, r.Top + row * cell), new Point(r.Right, r.Top + row * cell)));
            // Every other crossing carries a small square, the way lattice screens are pieced together.
            double k = cell * 0.28;
            for (int c = 0; c <= cols; c++)
                for (int row = 0; row <= rows; row++)
                    if ((c + row) % 2 == 0) group.Children.Add(new RectangleGeometry(new Rect(r.Left + c * cell - k / 2, r.Top + row * cell - k / 2, k, k)));
            group.Freeze();
            return group;
        }

        /// Window lattice as a rule: a stepped fret.
        public static Geometry LatticeRule(double width, double height)
        {
            var geo = new StreamGeometry();
            using (var g = geo.Open())
            {
                const double unit = 16;
                double top = 0.5, bottom = height - 0.5, x = 0;
                g.BeginFigure(new Point(0, bottom), false, false);
                while (x + unit <= width)
                {
                    g.LineTo(new Point(x + 4, bottom), true, true);
                    g.LineTo(new Point(x + 4, top), true, true);
                    g.LineTo(new Point(x + 12, top), true, true);
                    g.LineTo(new Point(x + 12, bottom), true, true);
                    g.LineTo(new Point(x + unit, bottom), true, true);
                    x += unit;
                }
                g.LineTo(new Point(width, bottom), true, true);
            }
            geo.Freeze();
            return geo;
        }

        /// A cloud scroll: a curl that winds in on itself, with a trailing tail.
        public static Geometry CloudScroll(Rect r, bool flip = false)
        {
            Point P(double x, double y) => new(r.Left + (flip ? 1 - x : x) * r.Width, r.Top + y * r.Height);
            var geo = new StreamGeometry();
            using (var g = geo.Open())
            {
                g.BeginFigure(P(0.0, 0.86), false, false);
                g.BezierTo(P(0.10, 0.90), P(0.22, 0.80), P(0.30, 0.62), true, true);
                g.BezierTo(P(0.26, 0.38), P(0.42, 0.28), P(0.50, 0.34), true, true);
                g.BezierTo(P(0.56, 0.08), P(0.78, 0.06), P(0.84, 0.22), true, true);
                g.BezierTo(P(1.02, 0.36), P(0.98, 0.66), P(0.80, 0.70), true, true);
                g.BezierTo(P(0.66, 0.74), P(0.58, 0.60), P(0.62, 0.50), true, true);
                g.BezierTo(P(0.65, 0.40), P(0.74, 0.38), P(0.78, 0.44), true, true);
                g.BezierTo(P(0.82, 0.50), P(0.78, 0.56), P(0.74, 0.56), true, true);
            }
            geo.Freeze();
            return geo;
        }

        /// The bolt (the same six points as the Mac version).
        public static Geometry Bolt(Rect r)
        {
            var pts = new[] { (0.60, 0.04), (0.20, 0.56), (0.45, 0.56), (0.37, 0.96), (0.80, 0.41), (0.54, 0.41) };
            var geo = new StreamGeometry();
            using (var g = geo.Open())
            {
                g.BeginFigure(new Point(r.Left + pts[0].Item1 * r.Width, r.Top + pts[0].Item2 * r.Height), true, true);
                foreach (var (x, y) in pts.Skip(1)) g.LineTo(new Point(r.Left + x * r.Width, r.Top + y * r.Height), true, true);
            }
            geo.Freeze();
            return geo;
        }
    }

    /// A stepped lattice line under a card's heading.
    public class LatticeRule : FrameworkElement
    {
        public LatticeRule() { Height = 5; SnapsToDevicePixels = true; }

        protected override void OnRender(DrawingContext dc)
        {
            double w = ActualWidth;
            if (w < 8) return;
            // Strong at the heading's end, fading out along the card.
            var fade = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(1, 0) };
            fade.GradientStops.Add(new GradientStop(Look.Rim, 0));
            fade.GradientStops.Add(new GradientStop(Color.FromArgb(0, Look.Rim.R, Look.Rim.G, Look.Rim.B), 0.85));
            dc.DrawGeometry(null, new Pen(fade, 1), Shapes.LatticeRule(w, ActualHeight));
        }
    }

    /// The logo: a round moon gate looking out on the Earth's edge, with the bolt in the doorway.
    public class MoonGate : FrameworkElement
    {
        protected override void OnRender(DrawingContext dc)
        {
            double s = Math.Min(ActualWidth, ActualHeight);
            if (s < 4) return;
            var c = new Point(ActualWidth / 2, ActualHeight / 2);
            dc.PushClip(new EllipseGeometry(c, s / 2, s / 2));
            var sky = new LinearGradientBrush(Look.Hex(0x040A1A), Look.Hex(0x0F3466), 90);
            dc.DrawEllipse(sky, null, c, s / 2, s / 2);
            var earthCentre = new Point(c.X, c.Y + s * 0.86);
            var earth = new RadialGradientBrush { MappingMode = BrushMappingMode.Absolute, Center = earthCentre, GradientOrigin = earthCentre, RadiusX = s * 0.625, RadiusY = s * 0.625 };
            earth.GradientStops.Add(new GradientStop(Look.Hex(0x2A86D6), 0.48));
            earth.GradientStops.Add(new GradientStop(Look.Hex(0x7FD0F7), 0.9));
            earth.GradientStops.Add(new GradientStop(Look.Hex(0xE4F8FF), 1));
            dc.DrawEllipse(earth, null, earthCentre, s * 0.625, s * 0.625);
            var bolt = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(0, 1) };
            bolt.GradientStops.Add(new GradientStop(Colors.White, 0));
            bolt.GradientStops.Add(new GradientStop(Look.Hex(0xFFD9A8), 0.5));
            bolt.GradientStops.Add(new GradientStop(Look.Hex(0xFF9A3D), 1));
            dc.DrawGeometry(bolt, null, Shapes.Bolt(new Rect(c.X - s * 0.25, c.Y - s * 0.31, s * 0.5, s * 0.62)));
            dc.Pop();
            double ring = Math.Max(s * 0.085, 1.5);
            dc.DrawEllipse(null, new Pen(Look.Gel(Tone.Plain), ring), c, s / 2 - ring / 2, s / 2 - ring / 2);
            dc.DrawEllipse(null, new Pen(Look.B(Look.Hex(0x1B4A84, 0.55)), 0.5), c, s / 2 - 0.25, s / 2 - 0.25);
        }
    }

    /// The cobalt rail's backdrop: glass gradient, a bright inner edge and cloud scrolls low down.
    public class RailBackdrop : FrameworkElement
    {
        protected override void OnRender(DrawingContext dc)
        {
            double w = ActualWidth, h = ActualHeight;
            if (w < 2 || h < 2) return;
            dc.PushClip(new RectangleGeometry(new Rect(0, 0, w, h)));
            dc.DrawRectangle(Look.Rail, null, new Rect(0, 0, w, h));
            var soft = new Pen(Look.B(Look.Hex(0xFFFFFF, 0.10)), 2) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
            var softer = new Pen(Look.B(Look.Hex(0xFFFFFF, 0.07)), 2) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
            dc.DrawGeometry(null, soft, Shapes.CloudScroll(new Rect(w / 2 - 75 + 44, h - 92 - 148, 150, 70)));
            dc.DrawGeometry(null, softer, Shapes.CloudScroll(new Rect(w / 2 - 95 - 30, h - 92 - 84, 190, 84), flip: true));
            dc.DrawRectangle(Look.B(Look.Hex(0xFFFFFF, Look.Night ? 0.08 : 0.22)), null, new Rect(w - 1, 0, 1, h));
            dc.Pop();
        }
    }

    /// One thing the settings search can find.
    public record SearchHit(int Tab, string Card, string Title);

    /// Search for settings (the box at the top of the left-hand list, Ctrl+F). One line per card of
    /// the panel with the names of the rows inside it; the lists of choices (trail styles, skins,
    /// widget kinds, themes) and the Windows settings are read from where they are defined.
    /// When you add a card or a row to a tab, add its name here too.
    public static class SettingsSearch
    {
        // Tab numbers are the positions in TweakPanel.Tabs.
        const int Themes = 0, Cursor = 1, ScreenTab = 2, Desktop = 3, Apps = 4, WidgetsTab = 5, Takeover = 6, StudioTab = 7, KristalTab = 8, Graphics = 9, WinLook = 10, SystemTab = 11;

        static readonly (int tab, string card, string rows)[] Cards =
        {
            (Themes, "", "Themes; Pick a theme"),
            (Themes, "Colours and skin", "Primary colour; Second colour; Skin"),
            (Cursor, "Pointer trail", "Size; Length"),
            (Cursor, "Click effect", "Size"),
            (ScreenTab, "Screen edge glow", "Thickness; Speed"),
            (ScreenTab, "Infinity mirror", "Repeat the edge light inwards; Gap between rings; Fade into the distance; Spiral"),
            (ScreenTab, "Front window border", "Glowing border on the active window; Colours travel around the border; Thickness; Corner roundness; Outline"),
            (ScreenTab, "Taskbar glow", "Light rising from the taskbar; Colours drift; Strength"),
            (ScreenTab, "Whole-screen filters", "Colour wash; Wash strength; Scanlines; Vignette; Vignette strength"),
            (Desktop, "Animated desktop", "Strength over your wallpaper; Speed; Live wallpaper"),
            (Desktop, "Preview", ""),
            (Apps, "When an app opens", "Launch animation"),
            (Apps, "Switching apps", "App switch HUD"),
            (Apps, "Start-up splash", "Show a boot splash when Tweakaroo starts; Preview"),
            (WidgetsTab, "Your widgets", "Hide widgets; Show widgets; Peek (show over windows); Arrange widgets; Tidy my desktop; Remove all"),
            (WidgetsTab, "Add a widget", "Form"),
            (WidgetsTab, "Dancing characters", "Remove all characters"),
            (Takeover, "Put the stock parts away", "Hide the stock taskbar; Hide desktop icons"),
            (Takeover, "Tweakaroo's taskbar", "Put it at the top of the screen"),
            (StudioTab, "Camera bubble", "Show my camera; Size; Mirror; Arrange camera and chat"),
            (StudioTab, "Chat overlay", "Show chat on screen; Where the chat comes from; Connect; Disconnect; Show a line of your own; Lines fade after; Clicks pass through the chat; Fold chat"),
            (StudioTab, "Chat filters", "Hide a person; Bring back; Hide words; Slow mode; Chat delay; Subscribers and moderators only; Show the stream's chat rules"),
            (StudioTab, "Live status", "Messages; Viewer count; Hide message; Hide person"),
            (StudioTab, "Screen tile (Screen + face)", "Show a live view of another screen or a window; Screen refresh"),
            (StudioTab, "Templates", ""),
            (StudioTab, "Scenes", "Starting soon; Be right back; Thanks for watching"),
            (StudioTab, "Screen recording", "Start / stop recording; Open recordings"),
            (KristalTab, "Kristal Command", "Your social accounts in one place; Open Kristal Command"),
            (KristalTab, "Accounts", "Manage accounts"),
            (KristalTab, "Planner", "Open planner"),
            (Graphics, "Quality preset", "Low; Medium; High; Ultra; Custom"),
            (Graphics, "Custom", "Frame cap; Effect resolution; Stretching; Particles"),
            (Graphics, "Game guard", "Calm; Pause; Always count these programs as games; Battery saver"),
            (WinLook, "Appearance", "Window animations"),
            (WinLook, "Apply", "Restart File Explorer"),
            (SystemTab, "Tweakaroo's look", "Space office; Night shift; Classic dark; Appearance"),
            (SystemTab, "Tweakaroo", "Start with Windows"),
            (SystemTab, "Keyboard shortcuts", "Shortcuts; Keys"),
            (SystemTab, "Restore", "Restore everything; Undo everything"),
            (SystemTab, "Other", "Open settings folder; Quit Tweakaroo"),
        };

        record Entry(int Tab, string Card, string Title, string Words);
        static List<Entry> entries;

        static IEnumerable<string> Names<T>() where T : struct, Enum => Enum.GetValues(typeof(T)).Cast<T>().Select(v => Labels.Of(v)).Where(n => n != "Off");

        static List<Entry> Build()
        {
            var lines = Cards.Select(c => (c.tab, c.card, rows: c.rows.Split(';').Select(r => r.Trim()).Where(r => r.Length > 0))).ToList();
            // Lists of choices, read from where they are defined.
            lines.Add((Themes, "", Theme.All.Select(t => t.Name)));
            lines.Add((Themes, "Colours and skin", Names<Skin>()));
            lines.Add((Cursor, "Pointer trail", Names<TrailStyle>()));
            lines.Add((Cursor, "Click effect", Names<ClickStyle>()));
            lines.Add((ScreenTab, "Screen edge glow", Names<EdgeStyle>()));
            lines.Add((Desktop, "Animated desktop", Names<WallStyle>()));
            lines.Add((Apps, "When an app opens", Names<LaunchStyle>()));
            lines.Add((Apps, "Start-up splash", Names<BootStyle>()));
            lines.Add((Takeover, "Tweakaroo's taskbar", Names<BarStyle>()));
            lines.Add((WidgetsTab, "Add a widget", Enum.GetValues(typeof(WidgetKind)).Cast<WidgetKind>().Where(k => k != WidgetKind.Chibi).Select(WidgetInfo.Name)));
            lines.Add((WidgetsTab, "Dancing characters", Chibi.Names));
            lines.Add((StudioTab, "Templates", Enum.GetValues(typeof(StreamTemplate)).Cast<StreamTemplate>().Select(Studio.Name)));
            lines.Add((WinLook, "Appearance", SystemTweaks.Tweaks.Select(t => t.Title)));

            var outp = new List<Entry>();
            foreach (var (tab, card, rows) in lines)
            {
                string page = TweakPanel.Tabs[tab];
                if (card.Length > 0 && !outp.Any(e => e.Tab == tab && e.Title == card)) outp.Add(new Entry(tab, card, card, (page + " " + card).ToLowerInvariant()));
                foreach (var row in rows) outp.Add(new Entry(tab, card, row, (row + " " + card + " " + page).ToLowerInvariant()));
            }
            for (int i = 0; i < TweakPanel.Tabs.Length; i++) outp.Add(new Entry(i, "", TweakPanel.Tabs[i], (TweakPanel.Tabs[i] + " " + TweakPanel.Blurbs[i]).ToLowerInvariant()));
            return outp;
        }

        /// Every word of the query must appear. Names that start with the query come first.
        public static List<SearchHit> Find(string query, int limit = 40)
        {
            var words = (query ?? "").ToLowerInvariant().Split(new[] { ' ', ',' }, StringSplitOptions.RemoveEmptyEntries);
            var hits = new List<SearchHit>();
            if (words.Length == 0) return hits;
            entries ??= Build();
            string whole = string.Join(" ", words);
            var scored = new List<(int score, int index, Entry e)>();
            for (int i = 0; i < entries.Count; i++)
            {
                var e = entries[i];
                if (!words.All(w => e.Words.Contains(w))) continue;
                string title = e.Title.ToLowerInvariant();
                int score = title.StartsWith(whole) ? 0 : title.Contains(whole) ? 1 : words.All(w => title.Contains(w)) ? 2 : 3;
                scored.Add((score, i, e));
            }
            var seen = new HashSet<string>();
            foreach (var (_, _, e) in scored.OrderBy(s => s.score).ThenBy(s => s.index))
            {
                if (!seen.Add(e.Tab + "|" + e.Card + "|" + e.Title.ToLowerInvariant())) continue;
                hits.Add(new SearchHit(e.Tab, e.Card, e.Title));
                if (hits.Count >= limit) break;
            }
            return hits;
        }
    }
}
