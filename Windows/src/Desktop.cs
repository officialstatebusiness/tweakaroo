using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Tweakaroo
{
    /// One animated backdrop. Used behind the desktop icons, in Studio scenes and in widget previews.
    public abstract class Scene
    {
        public RGB A, B;
        public double Speed = 1;
        public virtual bool Animated => true;
        public abstract void Draw(DrawingContext dc, double W, double H, double t);

        protected static readonly Random Rnd = new(7);
        protected static SolidColorBrush Br(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }
        protected static Pen Pn(Color c, double w) { var p = new Pen(Br(c), w); p.Freeze(); return p; }

        public static Scene Make(WallStyle s, RGB a, RGB b, double speed = 1)
        {
            Scene sc = s switch
            {
                WallStyle.Aurora => new AuroraScene(),
                WallStyle.WarpStars => new StarScene(),
                WallStyle.GlyphFall => new GlyphScene(),
                WallStyle.SynthGrid => new SynthScene(),
                WallStyle.FlatColour => new FlatScene(),
                WallStyle.DotGrid => new DotScene(),
                WallStyle.Phosphor => new PhosphorScene(),
                WallStyle.Wireframe3D => new WireScene(),
                WallStyle.HexHive => new HexScene(),
                WallStyle.Radar => new RadarScene(),
                WallStyle.ConfettiRain => new ConfettiScene(),
                WallStyle.BubbleFloat => new BubbleScene(),
                WallStyle.RainbowWaves => new WavesScene(),
                WallStyle.Starburst => new StarburstScene(),
                WallStyle.LavaLamp => new LavaScene(),
                _ => null,
            };
            if (sc != null) { sc.A = a; sc.B = b; sc.Speed = speed; }
            return sc;
        }
    }

    /// A FrameworkElement that draws a Scene on the shared frame clock.
    public class SceneView : FrameworkElement
    {
        Scene scene;
        bool ticking;
        public Brush Under;

        public Scene Scene
        {
            get => scene;
            set { scene = value; InvalidateVisual(); Hook(); }
        }

        public SceneView()
        {
            Loaded += (_, _) => Hook();
            Unloaded += (_, _) => { if (ticking) { Ticker.Remove(Tick); ticking = false; } };
        }

        void Hook()
        {
            bool want = IsLoaded && scene != null && scene.Animated;
            if (want == ticking) return;
            ticking = want;
            if (want) Ticker.Add(Tick); else Ticker.Remove(Tick);
        }

        void Tick(double now, double dt) => InvalidateVisual();

        protected override void OnRender(DrawingContext dc)
        {
            var r = new Rect(0, 0, ActualWidth, ActualHeight);
            dc.PushClip(new RectangleGeometry(r));
            if (Under != null) dc.DrawRectangle(Under, null, r);
            scene?.Draw(dc, ActualWidth, ActualHeight, Ticker.Now * (scene?.Speed ?? 1));
            dc.Pop();
        }
    }

    // ------------------------------------------------------------------ scenes

    class FlatScene : Scene
    {
        public override bool Animated => false;
        public override void Draw(DrawingContext dc, double W, double H, double t) => dc.DrawRectangle(Br(A.Mix(new RGB(0, 0, 0), 0.15).C()), null, new Rect(0, 0, W, H));
    }

    class DotScene : Scene
    {
        public override bool Animated => false;
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            dc.DrawRectangle(Br(Color.FromRgb(16, 18, 22)), null, new Rect(0, 0, W, H));
            var dot = Br(A.C(0.35));
            for (double y = 14; y < H; y += 28)
                for (double x = 14; x < W; x += 28)
                    dc.DrawEllipse(dot, null, new Point(x, y), 1.6, 1.6);
        }
    }

    class AuroraScene : Scene
    {
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            dc.DrawRectangle(new LinearGradientBrush(Color.FromRgb(4, 6, 18), Color.FromRgb(10, 6, 26), 90), null, new Rect(0, 0, W, H));
            for (int band = 0; band < 4; band++)
            {
                var c = A.Mix(B, band / 3.0);
                var geo = new StreamGeometry();
                using (var g = geo.Open())
                {
                    double baseY = H * (0.25 + band * 0.1);
                    g.BeginFigure(new Point(0, H), true, true);
                    for (double x = 0; x <= W + 20; x += 20)
                    {
                        double y = baseY + Math.Sin(x / W * 5 + t * 0.35 + band) * H * 0.06 + Math.Sin(x / W * 11 - t * 0.5 + band * 2) * H * 0.025;
                        g.LineTo(new Point(x, y), true, false);
                    }
                    g.LineTo(new Point(W, H), true, false);
                }
                var fill = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(0, 1) };
                fill.GradientStops.Add(new GradientStop(c.C(0.38), 0));
                fill.GradientStops.Add(new GradientStop(c.C(0.0), 0.45));
                dc.DrawGeometry(fill, null, geo);
            }
        }
    }

    class StarScene : Scene
    {
        readonly List<double[]> stars = new();
        double last;
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            dc.DrawRectangle(Br(Color.FromRgb(2, 3, 10)), null, new Rect(0, 0, W, H));
            int want = (int)(380 * PerfNow.Particles);
            while (stars.Count < want) stars.Add(new[] { Rnd.NextDouble() * 2 - 1, Rnd.NextDouble() * 2 - 1, Rnd.NextDouble() });
            if (stars.Count > want) stars.RemoveRange(want, stars.Count - want);
            double dt = Math.Clamp(t - last, 0, 0.1); last = t;
            double cx = W / 2, cy = H / 2, f = Math.Max(W, H) * 0.5;
            foreach (var s in stars)
            {
                double z0 = s[2];
                s[2] -= dt * 0.35;
                if (s[2] <= 0.02) { s[0] = Rnd.NextDouble() * 2 - 1; s[1] = Rnd.NextDouble() * 2 - 1; s[2] = 1; continue; }
                var p0 = new Point(cx + s[0] / z0 * f * 0.3, cy + s[1] / z0 * f * 0.3);
                var p1 = new Point(cx + s[0] / s[2] * f * 0.3, cy + s[1] / s[2] * f * 0.3);
                double k = 1 - s[2];
                var col = A.Mix(new RGB(1, 1, 1), k * 0.6).C(Math.Min(1, k * 1.4));
                dc.DrawLine(new Pen(new SolidColorBrush(col), 0.6 + k * 2.2), p0, p1);
            }
        }
    }

    /// Glyph Fall: columns of Tweakaroo's own runes with light running down them. The runes are made up
    /// here from straight strokes on a small grid (no font or artwork from anywhere else).
    class GlyphScene : Scene
    {
        static readonly (Point, Point)[] strokes =
        {
            (new(0, 0), new(0, 3)), (new(2, 0), new(2, 3)), (new(1, 0), new(1, 3)), (new(0, 3), new(2, 3)),
            (new(0, 1.5), new(2, 1.5)), (new(0, 0), new(2, 0)), (new(0, 3), new(2, 1.5)), (new(0, 1.5), new(2, 0)),
            (new(2, 3), new(0, 1.5)), (new(1, 3), new(2, 2)), (new(0, 1), new(1, 0)), (new(0.6, 2.2), new(1.4, 2.2)),
        };
        static List<int[]> runes;
        static List<int[]> Runes
        {
            get
            {
                if (runes != null) return runes;
                runes = new();
                ulong seed = 0x7EA4A801;
                int Next(int n) { seed = seed * 6364136223846793005UL + 1442695040888963407UL; return (int)((seed >> 33) % (ulong)n); }
                var seen = new HashSet<string>();
                while (runes.Count < 48)
                {
                    var set = Enumerable.Range(0, 2 + Next(3)).Select(_ => Next(strokes.Length)).Distinct().OrderBy(x => x).ToArray();
                    if (set.Length >= 2 && seen.Add(string.Join(",", set))) runes.Add(set);
                }
                return runes;
            }
        }

        const int Levels = 6;
        ImageSource[,] images;
        (RGB, RGB) madeFor;
        const double CW = 16, CH = 22;
        int[][] cols;
        double[] heads, speeds;

        void Build()
        {
            images = new ImageSource[Runes.Count, Levels];
            for (int g = 0; g < Runes.Count; g++)
                for (int l = 0; l < Levels; l++)
                {
                    double k = (l + 1.0) / Levels;
                    var col = l == Levels - 1 ? Color.FromRgb(235, 250, 255) : A.Mix(B, 1 - k).C(0.25 + 0.75 * k);
                    var geo = new GeometryGroup();
                    foreach (var i in Runes[g]) geo.Children.Add(new LineGeometry(strokes[i].Item1, strokes[i].Item2));
                    var pen = new Pen(new SolidColorBrush(col), 0.42) { StartLineCap = PenLineCap.Square, EndLineCap = PenLineCap.Square };
                    var d = new DrawingGroup();
                    d.Children.Add(new GeometryDrawing(Brushes.Transparent, null, new RectangleGeometry(new Rect(-0.6, -0.6, 3.2, 4.2))));
                    d.Children.Add(new GeometryDrawing(null, pen, geo));
                    var img = new DrawingImage(d); img.Freeze();
                    images[g, l] = img;
                }
            madeFor = (A, B);
        }

        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            if (images == null || !madeFor.Equals((A, B))) Build();
            dc.DrawRectangle(Br(Color.FromRgb(1, 4, 10)), null, new Rect(0, 0, W, H));
            int nc = (int)(W / CW) + 1, nr = (int)(H / CH) + 1;
            if (cols == null || cols.Length != nc || cols[0].Length != nr)
            {
                cols = new int[nc][]; heads = new double[nc]; speeds = new double[nc];
                for (int c = 0; c < nc; c++)
                {
                    cols[c] = Enumerable.Range(0, nr).Select(_ => Rnd.Next(Runes.Count)).ToArray();
                    heads[c] = Rnd.NextDouble() * nr * 2 - nr; speeds[c] = 6 + Rnd.NextDouble() * 10;
                }
            }
            const int tail = 16;
            double dt = 1.0 / Math.Max(15, PerfNow.Effective.Hz);
            for (int c = 0; c < nc; c++)
            {
                heads[c] += speeds[c] * dt * Speed;
                if (heads[c] - tail > nr) { heads[c] = -Rnd.Next(nr); speeds[c] = 6 + Rnd.NextDouble() * 10; }
                if (Rnd.NextDouble() < 0.02) cols[c][Rnd.Next(nr)] = Rnd.Next(Runes.Count);
                int head = (int)heads[c];
                for (int k = 0; k < tail; k++)
                {
                    int row = head - k;
                    if (row < 0 || row >= nr) continue;
                    int level = k == 0 ? Levels - 1 : Math.Max(0, Levels - 2 - k * (Levels - 1) / tail);
                    dc.DrawImage(images[cols[c][row], level], new Rect(c * CW + 3, row * CH + 2, CW - 6, CH - 4));
                }
            }
        }
    }

    class SynthScene : Scene
    {
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            double hy = H * 0.55;
            var sky = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(0, 1) };
            sky.GradientStops.Add(new GradientStop(Color.FromRgb(10, 4, 30), 0));
            sky.GradientStops.Add(new GradientStop(B.Mix(new RGB(0, 0, 0), 0.55).C(), 1));
            dc.DrawRectangle(sky, null, new Rect(0, 0, W, hy));
            dc.DrawRectangle(Br(Color.FromRgb(8, 2, 18)), null, new Rect(0, hy, W, H - hy));
            // Sun with cut stripes
            double r = H * 0.18;
            var sun = new LinearGradientBrush(A.C(), B.C(), 90);
            dc.PushClip(new RectangleGeometry(new Rect(0, 0, W, hy)));
            dc.DrawEllipse(sun, null, new Point(W / 2, hy - r * 0.35), r, r);
            for (int i = 0; i < 6; i++)
            {
                double y = hy - r * 0.35 + i * r * 0.16, h = 2 + i * 1.4;
                dc.DrawRectangle(Br(Color.FromRgb(20, 4, 34)), null, new Rect(W / 2 - r, y, r * 2, h));
            }
            dc.Pop();
            var pen = Pn(A.C(0.8), 1.4);
            double scroll = (t * 0.6) % 1;
            for (int i = 0; i < 18; i++)
            {
                double z = (i + 1 - scroll) / 18.0, y = hy + (H - hy) * z * z;
                dc.DrawLine(pen, new Point(0, y), new Point(W, y));
            }
            for (int i = -20; i <= 20; i++)
                dc.DrawLine(pen, new Point(W / 2 + i * W * 0.015, hy), new Point(W / 2 + i * W * 0.12, H));
            dc.DrawLine(Pn(A.C(), 2.5), new Point(0, hy), new Point(W, hy));
        }
    }

    class PhosphorScene : Scene
    {
        readonly List<FormattedText> lines = new();
        double next;
        static readonly string[] words = { "VAULT", "RELAY", "SECTOR", "ARRAY", "NODE", "GRID", "CORE", "LINK", "CACHE", "PUMP", "FILTER", "DRIVE", "SIGNAL", "ARCHIVE" };
        RGB madeFor;

        string MakeLine()
        {
            string W() => words[Rnd.Next(words.Length)];
            return Rnd.Next(7) switch
            {
                0 => $"> {W()}.{W()} STATUS ........ OK",
                1 => $"  0x{Rnd.Next(0xFFFF):X4}  {new string('#', 4 + Rnd.Next(24))}",
                2 => $"  CHECKSUM {Rnd.Next(9999)}.{Rnd.Next(99)}   SECTOR {Rnd.Next(512)}/512",
                3 => $"> MOUNT /{W().ToLowerInvariant()}/{Rnd.Next(64)}  [ READY ]",
                4 => "",
                5 => $"  ENTRY {Rnd.Next(100, 999)}: {W()} {W()} {W()}",
                _ => $"> {W()} TEMP {Rnd.Next(20, 90)}C  LOAD {Rnd.Next(100)}%",
            };
        }

        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            if (!madeFor.Equals(A)) { lines.Clear(); madeFor = A; }
            var bg = new RadialGradientBrush(A.Mix(new RGB(0, 0, 0), 0.88).C(), Color.FromRgb(0, 3, 1));
            dc.DrawRectangle(bg, null, new Rect(0, 0, W, H));
            const double lh = 22;
            int max = (int)(H / lh) - 2;
            if (t > next || lines.Count == 0)
            {
                next = t + 0.18 + Rnd.NextDouble() * 0.5;
                lines.Add(new FormattedText(MakeLine(), CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface("Consolas"), 16, Br(A.C(0.85)), 1.0));
                while (lines.Count > max) lines.RemoveAt(0);
            }
            double flicker = 0.92 + 0.08 * Math.Sin(t * 47) * Math.Sin(t * 13);
            dc.PushOpacity(flicker);
            for (int i = 0; i < lines.Count; i++) dc.DrawText(lines[i], new Point(40, 30 + i * lh));
            if ((int)(t * 2) % 2 == 0) dc.DrawRectangle(Br(A.C()), null, new Rect(40, 30 + lines.Count * lh + 2, 10, 17));
            dc.Pop();
        }
    }

    class WireScene : Scene
    {
        static readonly double[][] verts;
        static readonly int[][] edges;
        static WireScene()
        {
            double p = (1 + Math.Sqrt(5)) / 2;
            verts = new[]
            {
                new[]{-1, p, 0.0}, new[]{1, p, 0.0}, new[]{-1, -p, 0.0}, new[]{1, -p, 0.0},
                new[]{0.0, -1, p}, new[]{0.0, 1, p}, new[]{0.0, -1, -p}, new[]{0.0, 1, -p},
                new[]{p, 0.0, -1}, new[]{p, 0.0, 1}, new[]{-p, 0.0, -1}, new[]{-p, 0.0, 1},
            };
            var list = new List<int[]>();
            for (int i = 0; i < 12; i++)
                for (int j = i + 1; j < 12; j++)
                {
                    double dx = verts[i][0] - verts[j][0], dy = verts[i][1] - verts[j][1], dz = verts[i][2] - verts[j][2];
                    if (Math.Abs(Math.Sqrt(dx * dx + dy * dy + dz * dz) - 2) < 0.01) list.Add(new[] { i, j });
                }
            edges = list.ToArray();
        }

        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            var bg = new LinearGradientBrush(Color.FromRgb(4, 10, 24), Color.FromRgb(14, 26, 50), 90);
            dc.DrawRectangle(bg, null, new Rect(0, 0, W, H));
            // Floor grid
            double hy = H * 0.62;
            var gp = Pn(A.C(0.35), 1);
            double scroll = (t * 0.4) % 1;
            for (int i = 0; i < 14; i++) { double z = (i + 1 - scroll) / 14.0, y = hy + (H - hy) * z * z; dc.DrawLine(gp, new Point(0, y), new Point(W, y)); }
            for (int i = -16; i <= 16; i++) dc.DrawLine(gp, new Point(W / 2 + i * W * 0.02, hy), new Point(W / 2 + i * W * 0.14, H));
            // Spinning icosahedron
            double ay = t * 0.5, ax = t * 0.31, s = Math.Min(W, H) * 0.17;
            var pts = verts.Select(v =>
            {
                double x = v[0] * Math.Cos(ay) - v[2] * Math.Sin(ay), z = v[0] * Math.Sin(ay) + v[2] * Math.Cos(ay), y = v[1];
                double y2 = y * Math.Cos(ax) - z * Math.Sin(ax), z2 = y * Math.Sin(ax) + z * Math.Cos(ax);
                double k = 4 / (5 + z2);
                return (new Point(W / 2 + x * s * k, H * 0.4 + y2 * s * k), z2);
            }).ToArray();
            foreach (var e in edges)
            {
                double depth = (pts[e[0]].z2 + pts[e[1]].z2) / 2;
                var c = A.Mix(B, (depth + 2) / 4).C(0.5 + 0.5 * (2 - depth) / 4);
                dc.DrawLine(new Pen(new SolidColorBrush(c), 2), pts[e[0]].Item1, pts[e[1]].Item1);
            }
        }
    }

    class HexScene : Scene
    {
        StreamGeometry grid;
        Size madeFor;
        List<Point> centres;
        const double R = 26;

        void Build(double W, double H)
        {
            grid = new StreamGeometry();
            centres = new();
            double hw = Math.Sqrt(3) * R;
            using (var g = grid.Open())
            {
                for (int row = 0; row * R * 1.5 < H + R; row++)
                    for (int col = 0; col * hw < W + hw; col++)
                    {
                        var c = new Point(col * hw + (row % 2) * hw / 2, row * R * 1.5);
                        centres.Add(c);
                        Hex(g, c, R - 2);
                    }
            }
            grid.Freeze();
            madeFor = new Size(W, H);
        }

        static void Hex(StreamGeometryContext g, Point c, double r)
        {
            for (int i = 0; i < 6; i++)
            {
                double a = Math.PI / 3 * i + Math.PI / 6;
                var p = new Point(c.X + r * Math.Cos(a), c.Y + r * Math.Sin(a));
                if (i == 0) g.BeginFigure(p, true, true); else g.LineTo(p, true, false);
            }
        }

        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            if (grid == null || madeFor != new Size(W, H)) Build(W, H);
            dc.DrawRectangle(new RadialGradientBrush(B.Mix(new RGB(0, 0, 0), 0.75).C(), Color.FromRgb(2, 8, 8)), null, new Rect(0, 0, W, H));
            dc.DrawGeometry(null, Pn(A.C(0.16), 1.2), grid);
            // Organic pulses travel out from a few slowly drifting centres
            var lit = new StreamGeometry();
            var bright = new StreamGeometry();
            var p1 = new Point(W * (0.5 + 0.3 * Math.Sin(t * 0.13)), H * (0.5 + 0.3 * Math.Cos(t * 0.11)));
            var p2 = new Point(W * (0.5 + 0.35 * Math.Cos(t * 0.07)), H * (0.5 + 0.25 * Math.Sin(t * 0.17)));
            using (var g = lit.Open())
            using (var gb = bright.Open())
                foreach (var c in centres)
                {
                    double d1 = (c - p1).Length, d2 = (c - p2).Length;
                    double v = Math.Max(Math.Sin(d1 / 60 - t * 1.4), Math.Sin(d2 / 75 - t * 1.1));
                    if (v > 0.93) Hex(gb, c, R - 4);
                    else if (v > 0.75) Hex(g, c, R - 4);
                }
            dc.DrawGeometry(Br(A.C(0.10)), Pn(A.C(0.35), 1.2), lit);
            dc.DrawGeometry(Br(A.C(0.25)), Pn(A.C(0.8), 1.6), bright);
        }
    }

    class RadarScene : Scene
    {
        readonly List<(double ang, double dist, double seen)> blips = new();
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            dc.DrawRectangle(Br(Color.FromRgb(10, 12, 7)), null, new Rect(0, 0, W, H));
            var grid = Pn(B.Mix(A, 0.3).C(0.25), 1);
            for (double x = 0; x < W; x += 60) dc.DrawLine(grid, new Point(x, 0), new Point(x, H));
            for (double y = 0; y < H; y += 60) dc.DrawLine(grid, new Point(0, y), new Point(W, y));
            var c = new Point(W / 2, H / 2);
            double R = Math.Min(W, H) * 0.42;
            var ring = Pn(A.C(0.45), 1.5);
            for (int i = 1; i <= 4; i++) dc.DrawEllipse(null, ring, c, R * i / 4, R * i / 4);
            dc.DrawLine(ring, new Point(c.X - R, c.Y), new Point(c.X + R, c.Y));
            dc.DrawLine(ring, new Point(c.X, c.Y - R), new Point(c.X, c.Y + R));
            double sweep = (t * 1.1) % (Math.PI * 2);
            for (int k = 0; k < 24; k++)
            {
                double a = sweep - k * 0.03;
                dc.DrawLine(Pn(A.C(0.55 * (1 - k / 24.0)), 3), c, new Point(c.X + Math.Cos(a) * R, c.Y + Math.Sin(a) * R));
            }
            while (blips.Count < 9) blips.Add((Rnd.NextDouble() * Math.PI * 2, 0.15 + Rnd.NextDouble() * 0.8, -10));
            for (int i = 0; i < blips.Count; i++)
            {
                var b = blips[i];
                double diff = ((sweep - b.ang) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2);
                if (diff < 0.08) b.seen = t;
                blips[i] = b;
                double age = t - b.seen;
                if (age < 3)
                {
                    var p = new Point(c.X + Math.Cos(b.ang) * R * b.dist, c.Y + Math.Sin(b.ang) * R * b.dist);
                    dc.DrawEllipse(Br(A.C(1 - age / 3)), null, p, 5, 5);
                }
                if (age > 2.9 && age < 3.1 && Rnd.NextDouble() < 0.05) blips[i] = (Rnd.NextDouble() * Math.PI * 2, 0.15 + Rnd.NextDouble() * 0.8, -10);
            }
        }
    }

    // ------------------------------------------------------------------ desktop windows

    /// Draws the animated desktop behind the desktop icons, one window per screen.
    public static class DesktopLayer
    {
        static readonly List<Window> windows = new();
        static WallStyle shown = WallStyle.Off;
        static RGB shownA;

        public static void Start()
        {
            AppState.Changed += Sync;
            Guard.Changed += Sync;
            Microsoft.Win32.SystemEvents.DisplaySettingsChanged += (_, _) => Application.Current?.Dispatcher.BeginInvoke(new Action(Rebuild));
            Sync();
        }

        /// New windows, for when a screen was added, removed or resized, or Explorer (which holds them) restarted.
        public static void Rebuild() { Stop(); Sync(); }

        public static void Sync()
        {
            var fx = AppState.Fx;
            var style = fx.Master ? fx.Wall.Style : WallStyle.Off;
            bool rebuild = style != shown || !shownA.Equals(fx.ColorA);
            if (rebuild) Stop();
            shown = style; shownA = fx.ColorA;
            if (style == WallStyle.Off) return;
            if (windows.Count == 0)
                foreach (var s in Screen.AllScreens) { var w = Make(s, fx); windows.Add(w); }
            foreach (var w in windows)
            {
                if (w.Content is SceneView v && v.Scene != null)
                {
                    v.Scene.B = fx.ColorB; v.Scene.Speed = fx.Wall.Speed;
                    v.Opacity = fx.Wall.Opacity;
                    v.Visibility = Guard.Paused ? Visibility.Hidden : Visibility.Visible;
                }
            }
        }

        public static void Stop()
        {
            foreach (var w in windows) w.Close();
            bool had = windows.Count > 0;
            windows.Clear();
            if (had) Native.RepaintDesktop();
        }

        static Brush Wallpaper()
        {
            try
            {
                var path = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Control Panel\Desktop", "WallPaper", "") as string;
                if (string.IsNullOrEmpty(path) || !File.Exists(path)) return Brushes.Black;
                var img = new BitmapImage();
                img.BeginInit(); img.UriSource = new Uri(path); img.CacheOption = BitmapCacheOption.OnLoad; img.DecodePixelWidth = 1920; img.EndInit(); img.Freeze();
                var b = new ImageBrush(img) { Stretch = Stretch.UniformToFill }; b.Freeze();
                return b;
            }
            catch { return Brushes.Black; }
        }

        static Window Make(Screen s, FX fx)
        {
            var under = Wallpaper();
            var view = new SceneView { Scene = Scene.Make(fx.Wall.Style, fx.ColorA, fx.ColorB, fx.Wall.Speed), Opacity = fx.Wall.Opacity };
            var w = new Window
            {
                WindowStyle = WindowStyle.None, ResizeMode = ResizeMode.NoResize, ShowInTaskbar = false, ShowActivated = false,
                Left = s.Bounds.X, Top = s.Bounds.Y, Width = s.Bounds.Width, Height = s.Bounds.Height, Background = under, Content = view,
                Title = "Tweakaroo desktop",
            };
            w.SourceInitialized += (_, _) =>
            {
                var h = Native.Handle(w);
                var layer = Native.DesktopLayer();
                if (layer != IntPtr.Zero)
                {
                    long st = Native.GetWindowLongPtr(h, Native.GWL_STYLE).ToInt64();
                    st = (st | Native.WS_CHILD) & ~Native.WS_POPUP;
                    Native.SetWindowLongPtr(h, Native.GWL_STYLE, new IntPtr(st));
                    Native.SetParent(h, layer);
                    var v = Screen.VirtualScreen;
                    Native.SetWindowPos(h, IntPtr.Zero, s.Bounds.X - v.X, s.Bounds.Y - v.Y, s.Bounds.Width, s.Bounds.Height, Native.SWP_NOZORDER | Native.SWP_NOACTIVATE | Native.SWP_SHOWWINDOW | Native.SWP_FRAMECHANGED);
                }
                else
                {
                    // Fallback: a click-through window at the very back.
                    Native.MakeClickThrough(w, false);
                    Native.PlacePixels(w, s.Bounds, Native.HWND_BOTTOM);
                }
                PerfNow.ApplyCache(view, s.Bounds.Height);
            };
            w.Show();
            return w;
        }
    }
}
