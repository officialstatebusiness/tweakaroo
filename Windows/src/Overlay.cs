using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Media;

namespace Tweakaroo
{
    /// A full-screen, see-through, click-through window on one screen. It never takes focus and every
    /// click goes to whatever is underneath.
    public class ClearWindow : Window
    {
        public readonly Screen Screen;
        public double Dpi = 1;

        public ClearWindow(Screen screen, bool topmost = true)
        {
            Screen = screen;
            WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent;
            ShowInTaskbar = false; ShowActivated = false; Topmost = topmost; ResizeMode = ResizeMode.NoResize;
            Left = screen.Bounds.X; Top = screen.Bounds.Y; Width = screen.Bounds.Width; Height = screen.Bounds.Height;
            SourceInitialized += (_, _) =>
            {
                Native.MakeClickThrough(this, topmost);
                Native.PlacePixels(this, screen.Bounds, topmost ? Native.HWND_TOPMOST : IntPtr.Zero);
                Dpi = VisualTreeHelper.GetDpi(this).DpiScaleX;
            };
        }

        public Point Local(double px, double py) => new((px - Screen.Bounds.X) / Dpi, (py - Screen.Bounds.Y) / Dpi);
        public Rect Local(Native.RECT r) => new(Local(r.Left, r.Top), Local(r.Right, r.Bottom));
        public Rect Local(PxRect r) => new(Local(r.Left, r.Top), Local(r.Right, r.Bottom));
    }

    public class Particle
    {
        public double X, Y, VX, VY, Age, Life, Size, Hue, Spin, Angle;
        public int Kind;
        public Color Color;
    }

    public class Anim
    {
        public Native.RECT Rect;
        public double Start, Length;
        public string Text, Sub;
        public bool Hud;
    }

    /// Everything that draws on top of the screen: pointer trails, click effects, the edge glow (and its
    /// secret infinity-mirror rings), the front-window border, taskbar glow, app launch animations and
    /// the app switch HUD. One shared particle list in screen pixels; each screen's window draws its part.
    public static class Overlay
    {
        static readonly List<FxWindow> windows = new();
        static readonly List<FilterWindow> filters = new();
        public static readonly List<Particle> Parts = new();
        public static readonly List<Anim> Anims = new();
        static readonly Random rnd = new();
        static Native.POINT lastPt;
        static bool hasLast;
        static IntPtr lastFront;
        static readonly HashSet<IntPtr> seen = new();
        public static Native.RECT FrontRect;
        public static bool HasFront;
        static bool running;
        static string filterKey = "", perfKey = "";

        public static void Start()
        {
            AppState.Changed += Sync;
            Guard.Changed += Sync;
            Microsoft.Win32.SystemEvents.DisplaySettingsChanged += (_, _) => Application.Current.Dispatcher.BeginInvoke(new Action(() => { Rebuild(); }));
            foreach (var h in Native.AppWindows()) seen.Add(h);
            Sync();
        }

        static void Rebuild()
        {
            foreach (var w in windows) w.Close();
            foreach (var w in filters) w.Close();
            windows.Clear(); filters.Clear(); filterKey = "";
            Sync();
        }

        public static void Sync()
        {
            var fx = AppState.Fx;
            bool show = fx.UsesOverlay && !Guard.Paused;
            if (show && windows.Count == 0)
                foreach (var s in Screen.AllScreens) { var w = new FxWindow(s); w.Show(); windows.Add(w); }
            if (!show && windows.Count > 0) { foreach (var w in windows) w.Close(); windows.Clear(); Parts.Clear(); Anims.Clear(); }
            if (show != running)
            {
                running = show;
                if (show) Ticker.Add(Tick); else Ticker.Remove(Tick);
            }

            // Filters are drawn once, so their windows are only rebuilt when a filter setting changes.
            bool filt = fx.UsesFilters && !Guard.Paused;
            var f = fx.Filter;
            string key = filt ? $"{f.Tint}{f.TintStrength}{f.Scanlines}{f.Vignette}{f.VignetteStrength}{fx.ColorA.Hex}{filters.Count}" : "";
            if (key != filterKey || (filt && filters.Count == 0))
            {
                foreach (var w in filters) w.Close();
                filters.Clear();
                if (filt) foreach (var s in Screen.AllScreens) { var w = new FilterWindow(s); w.Show(); filters.Add(w); }
                filterKey = filt ? $"{f.Tint}{f.TintStrength}{f.Scanlines}{f.Vignette}{f.VignetteStrength}{fx.ColorA.Hex}{filters.Count}" : "";
            }
            string perf = $"{PerfNow.Effective.Res}{PerfNow.Effective.Upscale}";
            foreach (var w in windows) { if (perf != perfKey) w.ApplyPerf(); w.Redraw(); }
            perfKey = perf;
        }

        static Color Col(double t) => AppState.Fx.ColorA.Mix(AppState.Fx.ColorB, t).C();

        static void Tick(double now, double dt)
        {
            var fx = AppState.Fx;
            double pm = PerfNow.Particles;
            Native.GetCursorPos(out var pt);

            // Pointer trail
            if (fx.Trail.Style != TrailStyle.Off && hasLast)
            {
                double dx = pt.X - lastPt.X, dy = pt.Y - lastPt.Y, dist = Math.Sqrt(dx * dx + dy * dy);
                int n = (int)Math.Min(24, dist / 9 * pm) + (dist > 1 && pm > 0.2 ? 1 : 0);
                for (int i = 0; i < n; i++)
                {
                    double f = (i + 1.0) / n;
                    SpawnTrail(fx, lastPt.X + dx * f, lastPt.Y + dy * f, now);
                }
            }
            lastPt = pt; hasLast = true;

            // Clicks (the low bit says "pressed since the last look", so short clicks are never missed)
            bool clicked = (Native.GetAsyncKeyState(0x01) & 1) != 0 | (Native.GetAsyncKeyState(0x02) & 1) != 0;
            if (clicked && fx.Click.Style != ClickStyle.Off) SpawnClick(fx, pt.X, pt.Y, now, pm);

            // Front window: border, launch animations, switch HUD. Only looked at when something uses it,
            // and in detail only when the front window changes or every quarter second (to follow moves).
            bool frontMoved = false;
            if (fx.Apps.Launch != LaunchStyle.Off || fx.Apps.SwitchHUD)
            {
                var front = Native.GetForegroundWindow();
                bool changed = front != lastFront;
                if (changed || now - frontCheckedAt > 0.25)
                {
                    frontCheckedAt = now;
                    bool had = HasFront; var oldRect = FrontRect;
                    HasFront = false;
                    if (changed) { frontOk = front != IntPtr.Zero && Native.ProcessId(front) != (uint)Environment.ProcessId && !IsShell(Native.ClassOf(front)); }
                    if (frontOk && !Native.IsIconic(front) && Native.FrameBounds(front, out var r) && r.W > 40 && r.H > 30)
                    {
                        HasFront = !Native.ForegroundIsFullScreen();
                        FrontRect = r;
                        if (changed)
                        {
                            bool fresh = seen.Add(front);
                            if (fresh && fx.Apps.Launch != LaunchStyle.Off) Anims.Add(new Anim { Rect = r, Start = now, Length = 0.5 });
                            else if (!fresh && fx.Apps.SwitchHUD) Anims.Add(new Anim { Rect = r, Start = now, Length = 1.2, Hud = true, Text = Native.Title(front), Sub = ProcName(front) });
                        }
                    }
                    frontMoved = had != HasFront || oldRect.Left != FrontRect.Left || oldRect.Top != FrontRect.Top || oldRect.Right != FrontRect.Right || oldRect.Bottom != FrontRect.Bottom;
                    lastFront = front;
                }
            }

            // Age everything
            for (int i = Parts.Count - 1; i >= 0; i--)
            {
                var p = Parts[i];
                p.Age += dt;
                if (p.Age >= p.Life) { Parts.RemoveAt(i); continue; }
                p.X += p.VX * dt; p.Y += p.VY * dt; p.Angle += p.Spin * dt;
                if (p.Kind == 9) p.VY += 900 * dt;          // confetti falls
                if (p.Kind == 4) p.VX += (rnd.NextDouble() - 0.5) * 400 * dt;   // embers waver
            }
            Anims.RemoveAll(a => now - a.Start > a.Length);
            if (Parts.Count > 1500) Parts.RemoveRange(0, Parts.Count - 1500);

            bool alwaysMoving = fx.Edge.Style != EdgeStyle.Off || (fx.TaskbarGlow.On && fx.TaskbarGlow.Animated);
            // Nothing moving means nothing is redrawn: a still border is only redrawn when its window moves.
            bool dirty = alwaysMoving || Parts.Count > 0 || Anims.Count > 0 || frontMoved;
            if (dirty || lastDirty) foreach (var w in windows) w.Redraw();
            lastDirty = dirty;
        }
        static bool lastDirty, frontOk;
        static double frontCheckedAt;
        static bool IsShell(string cls) => cls == "Progman" || cls == "WorkerW" || cls == "Shell_TrayWnd";

        static string ProcName(IntPtr h)
        {
            try { return Process.GetProcessById((int)Native.ProcessId(h)).ProcessName; } catch { return ""; }
        }

        static void SpawnTrail(FX fx, double x, double y, double now)
        {
            double s = fx.Trail.Size, life = fx.Trail.Life;
            var p = new Particle { X = x, Y = y, Life = life, Size = 7 * s, Kind = (int)fx.Trail.Style };
            switch (fx.Trail.Style)
            {
                case TrailStyle.Comet: p.Color = Col(rnd.NextDouble() * 0.3); break;
                case TrailStyle.Sparkle:
                    p.X += (rnd.NextDouble() - 0.5) * 14 * s; p.Y += (rnd.NextDouble() - 0.5) * 14 * s;
                    p.VX = (rnd.NextDouble() - 0.5) * 40; p.VY = (rnd.NextDouble() - 0.5) * 40; p.Size = (3 + rnd.NextDouble() * 5) * s;
                    p.Color = Col(rnd.NextDouble()); p.Spin = 4; break;
                case TrailStyle.Rainbow: p.Color = RGB.Hue(now * 0.4 + rnd.NextDouble() * 0.05).C(); break;
                case TrailStyle.Ember:
                    p.VX = (rnd.NextDouble() - 0.5) * 50; p.VY = -60 - rnd.NextDouble() * 90; p.Size = (2 + rnd.NextDouble() * 4) * s;
                    p.Color = Col(rnd.NextDouble()); p.Life = life * 1.6; break;
                case TrailStyle.Bubbles:
                    if (rnd.NextDouble() > 0.35) return;
                    p.VX = (rnd.NextDouble() - 0.5) * 30; p.VY = -40 - rnd.NextDouble() * 40; p.Size = (4 + rnd.NextDouble() * 8) * s;
                    p.Color = Col(rnd.NextDouble()); p.Life = life * 2; break;
            }
            Parts.Add(p);
        }

        static void SpawnClick(FX fx, double x, double y, double now, double pm)
        {
            double s = fx.Click.Size;
            switch (fx.Click.Style)
            {
                case ClickStyle.Ripple: Parts.Add(new Particle { X = x, Y = y, Life = 0.6, Size = 46 * s, Kind = 6, Color = Col(0) }); break;
                case ClickStyle.Shockwave:
                    Parts.Add(new Particle { X = x, Y = y, Life = 0.5, Size = 80 * s, Kind = 7, Color = Col(0) });
                    Parts.Add(new Particle { X = x, Y = y, Life = 0.7, Size = 120 * s, Kind = 7, Color = Col(1) });
                    break;
                case ClickStyle.Burst:
                    int n = (int)(16 * pm) + 4;
                    for (int i = 0; i < n; i++)
                    {
                        double a = i * Math.PI * 2 / n, v = (180 + rnd.NextDouble() * 160) * s;
                        Parts.Add(new Particle { X = x, Y = y, VX = Math.Cos(a) * v, VY = Math.Sin(a) * v, Life = 0.45, Size = 3 * s, Kind = 8, Color = Col(rnd.NextDouble()) });
                    }
                    break;
                case ClickStyle.Confetti:
                    int m = (int)(26 * pm) + 6;
                    for (int i = 0; i < m; i++)
                    {
                        double a = -Math.PI / 2 + (rnd.NextDouble() - 0.5) * 2.2, v = (250 + rnd.NextDouble() * 300) * s;
                        Parts.Add(new Particle { X = x, Y = y, VX = Math.Cos(a) * v, VY = Math.Sin(a) * v, Life = 1.2, Size = (4 + rnd.NextDouble() * 4) * s, Kind = 9, Spin = (rnd.NextDouble() - 0.5) * 20, Color = RGB.Hue(rnd.NextDouble(), 0.8).C() });
                    }
                    break;
            }
        }

        public static IEnumerable<Anim> Active => Anims;
    }

    /// The per-screen drawing surface for Overlay.
    class FxWindow : ClearWindow
    {
        readonly FxCanvas canvas;
        public FxWindow(Screen s) : base(s)
        {
            canvas = new FxCanvas(this);
            Content = canvas;
            SourceInitialized += (_, _) => ApplyPerf();
        }
        public void ApplyPerf() => PerfNow.ApplyCache(canvas, Screen.Bounds.Height);
        public void Redraw() => canvas.InvalidateVisual();
    }

    class FxCanvas : FrameworkElement
    {
        readonly ClearWindow win;
        public FxCanvas(ClearWindow w) { win = w; IsHitTestVisible = false; }

        static Pen P(Color c, double w) => new(new SolidColorBrush(c), w) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };

        protected override void OnRender(DrawingContext dc)
        {
            var fx = AppState.Fx;
            double now = Ticker.Now, W = ActualWidth, H = ActualHeight;
            if (W <= 0) return;
            var b = win.Screen.Bounds;

            if (fx.Edge.Style != EdgeStyle.Off) Edge.Draw(dc, fx, W, H, now);
            if (fx.TaskbarGlow.On) DrawTaskbarGlow(dc, fx, now);

            foreach (var p in Overlay.Parts)
            {
                if (p.X < b.Left - 200 || p.X > b.Right + 200 || p.Y < b.Top - 200 || p.Y > b.Bottom + 200) continue;
                var c = win.Local(p.X, p.Y);
                double t = p.Age / p.Life, fade = 1 - t;
                var col = p.Color;
                switch (p.Kind)
                {
                    case 1: case 3:   // comet, rainbow
                        col.A = (byte)(220 * fade);
                        dc.DrawEllipse(new SolidColorBrush(col), null, c, p.Size * fade, p.Size * fade); break;
                    case 2:           // sparkle: a four-point star
                        col.A = (byte)(255 * fade * (0.6 + 0.4 * Math.Sin(p.Age * 30)));
                        double r = p.Size * (0.5 + fade * 0.5);
                        var pen = P(col, 1.6);
                        dc.DrawLine(pen, new Point(c.X - r, c.Y), new Point(c.X + r, c.Y));
                        dc.DrawLine(pen, new Point(c.X, c.Y - r), new Point(c.X, c.Y + r));
                        break;
                    case 4:           // ember
                        col.A = (byte)(255 * fade);
                        dc.DrawEllipse(new SolidColorBrush(col), null, c, p.Size, p.Size);
                        break;
                    case 5:           // bubble
                        col.A = (byte)(200 * fade);
                        dc.DrawEllipse(null, P(col, 1.4), c, p.Size * (1 + t), p.Size * (1 + t)); break;
                    case 6:           // ripple
                        col.A = (byte)(230 * fade);
                        dc.DrawEllipse(null, P(col, 3 * fade + 1), c, p.Size * Ease(t), p.Size * Ease(t)); break;
                    case 7:           // shockwave
                        col.A = (byte)(200 * fade);
                        dc.DrawEllipse(null, P(col, 9 * fade + 1), c, p.Size * Ease(t), p.Size * Ease(t));
                        if (t < 0.15) dc.DrawEllipse(new SolidColorBrush(Color.FromArgb((byte)(160 * (1 - t / 0.15)), 255, 255, 255)), null, c, 14, 14);
                        break;
                    case 8:           // burst streak
                        col.A = (byte)(255 * fade);
                        dc.DrawLine(P(col, p.Size), c, new Point(c.X - p.VX * 0.04 / win.Dpi, c.Y - p.VY * 0.04 / win.Dpi)); break;
                    case 9:           // confetti
                        col.A = (byte)(255 * Math.Min(1, fade * 2));
                        dc.PushTransform(new RotateTransform(p.Angle * 57.3, c.X, c.Y));
                        dc.DrawRectangle(new SolidColorBrush(col), null, new Rect(c.X - p.Size / 2, c.Y - p.Size / 4, p.Size, p.Size / 2));
                        dc.Pop(); break;
                }
            }

            foreach (var a in Overlay.Active)
            {
                var r = win.Local(a.Rect);
                if (!r.IntersectsWith(new Rect(0, 0, W, H))) continue;
                double t = Math.Clamp((now - a.Start) / a.Length, 0, 1);
                if (a.Hud) DrawHud(dc, a, t, W, H);
                else DrawLaunch(dc, fx, r, t);
            }
        }

        static double Ease(double t) => 1 - Math.Pow(1 - t, 3);

        void DrawTaskbarGlow(DrawingContext dc, FX fx, double now)
        {
            var bar = Native.FindWindow("Shell_TrayWnd", null);
            Rect r;
            if (Taskbar.Instance != null && Taskbar.Instance.IsVisible) r = win.Local(Taskbar.Instance.PixelRect);
            else if (bar != IntPtr.Zero && Native.IsWindowVisible(bar) && Native.GetWindowRect(bar, out var tr) && !Native.TaskbarAutoHide) r = win.Local(tr);
            else return;
            if (r.Width <= 0 || !r.IntersectsWith(new Rect(0, 0, ActualWidth, ActualHeight))) return;
            double k = fx.TaskbarGlow.Strength, drift = fx.TaskbarGlow.Animated ? (Math.Sin(now * 0.6) + 1) / 2 : 0;
            var c = fx.ColorA.Mix(fx.ColorB, drift);
            bool top = r.Top < 4;
            double h = 70 * k + 20;
            var area = top ? new Rect(r.Left, r.Bottom, r.Width, h) : new Rect(r.Left, r.Top - h, r.Width, h);
            var g = new LinearGradientBrush(c.C(0), c.C(0.55 * k), 90);
            if (top) g = new LinearGradientBrush(c.C(0.55 * k), c.C(0), 90);
            dc.DrawRectangle(g, null, area);
            dc.DrawLine(new Pen(new SolidColorBrush(c.C(0.9)), 2), top ? area.TopLeft : area.BottomLeft, top ? area.TopRight : area.BottomRight);
        }

        void DrawLaunch(DrawingContext dc, FX fx, Rect r, double t)
        {
            double e = Ease(t), fade = 1 - t;
            var pen = new Pen(new SolidColorBrush(fx.ColorA.C(fade)), 3);
            var c = new Point(r.X + r.Width / 2, r.Y + r.Height / 2);
            switch (fx.Apps.Launch)
            {
                case LaunchStyle.Zoom:
                    for (int i = 0; i < 3; i++)
                    {
                        double s = 0.4 + 0.6 * Math.Clamp(e - i * 0.12, 0, 1);
                        dc.DrawRectangle(null, pen, new Rect(c.X - r.Width * s / 2, c.Y - r.Height * s / 2, r.Width * s, r.Height * s));
                    }
                    break;
                case LaunchStyle.Portal:
                    for (int i = 0; i < 4; i++)
                    {
                        double s = Math.Clamp(e * 1.2 - i * 0.1, 0, 1) * Math.Max(r.Width, r.Height) * 0.6;
                        var col = (i % 2 == 0 ? fx.ColorA : fx.ColorB).C(fade);
                        dc.DrawEllipse(null, new Pen(new SolidColorBrush(col), 6 - i), c, s, s * 0.8);
                    }
                    break;
                case LaunchStyle.Cube3D:
                {
                    double ang = (1 - e) * Math.PI / 2, w = r.Width * Math.Cos(ang), side = r.Width * Math.Sin(ang) * 0.35;
                    var front = new Rect(c.X - w / 2 + side / 2, r.Y, Math.Max(1, w), r.Height);
                    dc.DrawRectangle(new SolidColorBrush(fx.ColorA.C(0.12 * fade)), pen, front);
                    var sideGeo = new StreamGeometry();
                    using (var g = sideGeo.Open())
                    {
                        g.BeginFigure(front.TopLeft, true, true);
                        g.LineTo(new Point(front.Left - side, front.Top + r.Height * 0.08), true, false);
                        g.LineTo(new Point(front.Left - side, front.Bottom - r.Height * 0.08), true, false);
                        g.LineTo(front.BottomLeft, true, false);
                    }
                    dc.DrawGeometry(new SolidColorBrush(fx.ColorB.C(0.2 * fade)), new Pen(new SolidColorBrush(fx.ColorB.C(fade)), 2), sideGeo);
                    break;
                }
                case LaunchStyle.Flip3D:
                {
                    double h = r.Height * e;
                    dc.DrawRectangle(new SolidColorBrush(fx.ColorA.C(0.1 * fade)), pen, new Rect(r.X, r.Y, r.Width, Math.Max(1, h)));
                    break;
                }
            }
        }

        void DrawHud(DrawingContext dc, Anim a, double t, double W, double H)
        {
            double alpha = t < 0.15 ? t / 0.15 : t > 0.75 ? (1 - t) / 0.25 : 1;
            var s = SkinStyle.Current;
            var title = new FormattedText(Trim(a.Text, 60), System.Globalization.CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
                new Typeface(s.Font, FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal), 18, Brushes.White, 1.0);
            var sub = new FormattedText(a.Sub ?? "", System.Globalization.CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
                new Typeface(s.Font, FontStyles.Normal, FontWeights.Normal, FontStretches.Normal), 12, new SolidColorBrush(AppState.Fx.ColorA.C()), 1.0);
            double w = Math.Max(title.Width, sub.Width) + 48, h = 64;
            var box = new Rect((W - w) / 2, H * 0.78, w, h);
            dc.PushOpacity(alpha);
            dc.DrawRoundedRectangle(new SolidColorBrush(Color.FromArgb(215, 12, 14, 20)), new Pen(new SolidColorBrush(AppState.Fx.ColorA.C(0.8)), 1.5), box, 14, 14);
            dc.DrawText(title, new Point(box.X + 24, box.Y + 10));
            dc.DrawText(sub, new Point(box.X + 24, box.Y + 38));
            dc.Pop();
        }

        static string Trim(string s, int n) => string.IsNullOrEmpty(s) ? "" : s.Length <= n ? s : s.Substring(0, n - 1) + "…";
    }

    /// The screen edge glow, including the secret infinity-mirror rings.
    static class Edge
    {
        public static void Draw(DrawingContext dc, FX fx, double W, double H, double now)
        {
            var e = fx.Edge;
            double w = e.Width, step = w * (1 + e.MirrorGap);
            int rings = e.Mirror ? (int)Math.Min(64, Math.Min(W, H) / 2 / Math.Max(2, step)) : 1;
            double alpha = 1;
            for (int i = 0; i < rings; i++)
            {
                double inset = i * step + w / 2;
                var r = new Rect(inset, inset, W - inset * 2, H - inset * 2);
                if (r.Width < w || r.Height < w) break;
                double phase = i * e.MirrorTwist;
                DrawRing(dc, fx, r, now * e.Speed, phase, alpha, i == 0);
                alpha *= 1 - e.MirrorFade * 0.5;
                if (alpha < 0.03) break;
            }
        }

        static void DrawRing(DrawingContext dc, FX fx, Rect r, double t, double phase, double alpha, bool glow)
        {
            double w = fx.Edge.Width;
            switch (fx.Edge.Style)
            {
                case EdgeStyle.ThemeSpin:
                {
                    var g = new LinearGradientBrush();
                    g.GradientStops.Add(new GradientStop(fx.ColorA.C(alpha), 0));
                    g.GradientStops.Add(new GradientStop(fx.ColorB.C(alpha), 0.5));
                    g.GradientStops.Add(new GradientStop(fx.ColorA.C(alpha), 1));
                    g.RelativeTransform = new RotateTransform((t * 60 + phase * 90) % 360, 0.5, 0.5);
                    if (glow) { dc.PushOpacity(0.3); dc.DrawRectangle(null, new Pen(g, w * 2.5), r); dc.Pop(); }
                    dc.DrawRectangle(null, new Pen(g, w), r);
                    break;
                }
                case EdgeStyle.Rainbow:
                {
                    var g = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(1, 1) };
                    for (int k = 0; k <= 6; k++) g.GradientStops.Add(new GradientStop(RGB.Hue(k / 6.0 + t * 0.2 + phase * 0.15).C(alpha), k / 6.0));
                    dc.DrawRectangle(null, new Pen(g, w), r);
                    break;
                }
                case EdgeStyle.Breathe:
                {
                    double k = (Math.Sin(t * 1.6 - phase * 1.5) + 1) / 2;
                    var c = fx.ColorA.Mix(fx.ColorB, k).C(alpha * (0.35 + 0.65 * k));
                    if (glow) dc.DrawRectangle(null, new Pen(new SolidColorBrush(Color.FromArgb((byte)(c.A / 3), c.R, c.G, c.B)), w * 3), r);
                    dc.DrawRectangle(null, new Pen(new SolidColorBrush(c), w), r);
                    break;
                }
                case EdgeStyle.Chase:
                {
                    // A dim track with bright lights running around it. The pens are made once and reused;
                    // each ring's dimming is a single opacity push instead of new pens per ring.
                    var pens = ChasePens(fx, w);
                    dc.PushOpacity(alpha);
                    dc.DrawRectangle(null, pens[segs], r);
                    double per = 2 * (r.Width + r.Height);
                    const int lights = 4;
                    double len = per / lights * 0.35;
                    for (int l = 0; l < lights; l++)
                    {
                        double head = ((t * 260 + l * per / lights + phase * per / lights) % per + per) % per;
                        for (int s = 0; s < segs; s++)
                        {
                            double d0 = head - len * s / segs, d1 = head - len * (s + 1) / segs;
                            dc.DrawLine(pens[s], At(r, d0, per), At(r, d1, per));
                        }
                    }
                    dc.Pop();
                    break;
                }
            }
        }

        const int segs = 10;
        static Pen[] chasePens;
        static string chaseKey;

        /// segs fading pens for the light tails, then the dim track pen.
        static Pen[] ChasePens(FX fx, double w)
        {
            string key = fx.ColorA.Hex + fx.ColorB.Hex + w;
            if (key == chaseKey) return chasePens;
            var pens = new Pen[segs + 1];
            for (int s = 0; s < segs; s++)
            {
                double a = 1 - (double)s / segs;
                var col = s == 0 ? Color.FromArgb((byte)(255 * a), 255, 255, 255) : fx.ColorA.C(a);
                pens[s] = new Pen(new SolidColorBrush(col), w) { StartLineCap = PenLineCap.Flat, EndLineCap = PenLineCap.Square };
                pens[s].Freeze();
            }
            pens[segs] = new Pen(new SolidColorBrush(fx.ColorB.C(0.35)), w);
            pens[segs].Freeze();
            chasePens = pens; chaseKey = key;
            return pens;
        }

        /// The point a distance d clockwise around the rectangle from its top-left corner.
        static Point At(Rect r, double d, double per)
        {
            d = (d % per + per) % per;
            if (d < r.Width) return new Point(r.Left + d, r.Top);
            d -= r.Width;
            if (d < r.Height) return new Point(r.Right, r.Top + d);
            d -= r.Height;
            if (d < r.Width) return new Point(r.Right - d, r.Bottom);
            d -= r.Width;
            return new Point(r.Left, r.Bottom - d);
        }
    }

    /// Whole-screen filters (tint, scanlines, vignette). Drawn once; costs nothing per frame.
    class FilterWindow : ClearWindow
    {
        public FilterWindow(Screen s) : base(s) { Content = new FilterCanvas(); }

        class FilterCanvas : FrameworkElement
        {
            protected override void OnRender(DrawingContext dc)
            {
                var f = AppState.Fx;
                var all = new Rect(0, 0, ActualWidth, ActualHeight);
                if (f.Filter.Tint) dc.DrawRectangle(new SolidColorBrush(f.ColorA.C(f.Filter.TintStrength)), null, all);
                if (f.Filter.Scanlines)
                {
                    var tile = new DrawingBrush(new GeometryDrawing(new SolidColorBrush(Color.FromArgb(46, 0, 0, 0)), null, new RectangleGeometry(new Rect(0, 0, 1, 1))))
                    {
                        TileMode = TileMode.Tile, Viewport = new Rect(0, 0, 3, 3), ViewportUnits = BrushMappingMode.Absolute,
                        Viewbox = new Rect(0, 0, 1, 3), ViewboxUnits = BrushMappingMode.Absolute, Stretch = Stretch.None,
                    };
                    dc.DrawRectangle(tile, null, all);
                }
                if (f.Filter.Vignette)
                {
                    var g = new RadialGradientBrush { GradientOrigin = new Point(0.5, 0.5), RadiusX = 0.75, RadiusY = 0.75 };
                    g.GradientStops.Add(new GradientStop(Color.FromArgb(0, 0, 0, 0), 0.45));
                    g.GradientStops.Add(new GradientStop(Color.FromArgb((byte)(255 * f.Filter.VignetteStrength), 0, 0, 0), 1));
                    dc.DrawRectangle(g, null, all);
                }
            }
        }
    }
}
