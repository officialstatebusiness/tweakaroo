using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Tweakaroo
{
    /// The glowing outline around the front window. It is its own small click-through window, only as
    /// big as the outline, so following a moving window is just moving that window: nothing is redrawn,
    /// it never goes through the low-resolution effect cache, and it's always pin-sharp.
    ///
    /// Tracking is adaptive: whenever the front window's rectangle changes, it is re-read once for every
    /// frame the screen draws (in step with the display, so the outline never skips or doubles a frame)
    /// until it has stayed put for half a second, then drops back to a slow check: about 8 times a
    /// second while you are at the PC, twice a second when nothing has been touched for a while.
    /// Switching apps, minimising, starting or ending a drag, or switching desktops starts a fast burst
    /// straight away (Windows reports those through out-of-process accessibility events: nothing is
    /// injected into other programs). Moves jump straight to the new spot, with no easing.
    public static class FrontBorder
    {
        delegate void WinEventProc(IntPtr hook, uint ev, IntPtr hwnd, int obj, int child, uint thread, uint time);
        [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc proc, uint pid, uint tid, uint flags);
        [DllImport("user32.dll")] static extern bool UnhookWinEvent(IntPtr hook);

        static BorderWindow win;
        static readonly DispatcherTimer timer = new(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(Slow) };
        static readonly Stopwatch clock = Stopwatch.StartNew();
        static double lastChange = -10;
        static IntPtr front;
        static Native.RECT rect;
        static bool shown;
        static IntPtr[] hooks = Array.Empty<IntPtr>();
        static WinEventProc proc;   // kept alive while hooked
        const double Slow = 1000.0 / 8, Resting = 1000.0 / 2, Settle = 0.5;
        static bool everyFrame;   // following in step with the display

        [StructLayout(LayoutKind.Sequential)] struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
        [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO info);

        /// Seconds since the mouse or keyboard was last touched.
        static double IdleSeconds()
        {
            var i = new LASTINPUTINFO { cbSize = (uint)Marshal.SizeOf<LASTINPUTINFO>() };
            return GetLastInputInfo(ref i) ? unchecked((uint)Environment.TickCount - i.dwTime) / 1000.0 : 0;
        }

        /// Fast: once per drawn frame. Slow: on the timer.
        static void SetEveryFrame(bool on)
        {
            if (on == everyFrame) return;
            everyFrame = on;
            if (on) { timer.Stop(); CompositionTarget.Rendering += OnFrame; }
            else { CompositionTarget.Rendering -= OnFrame; if (Wanted) timer.Start(); }
        }

        static void OnFrame(object sender, EventArgs e) => Track();

        public static void Start()
        {
            timer.Tick += (_, _) => Track();
            AppState.Changed += Sync;
            Guard.Changed += Sync;
            Sync();
        }

        static bool Wanted => AppState.Fx.Master && AppState.Fx.Border.On && !Guard.Paused;

        public static void Sync()
        {
            if (Wanted)
            {
                win ??= new BorderWindow();
                win.RestyleIfChanged();
                if (hooks.Length == 0) Hook();
                Burst();
            }
            else
            {
                SetEveryFrame(false);
                timer.Stop();
                Unhook();
                win?.Close(); win = null; shown = false;
            }
        }

        static void Hook()
        {
            proc = (_, _, _, _, _, _, _) => Burst();
            const uint OutOfContext = 0x0000 | 0x0002;   // WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS
            hooks = new[]
            {
                SetWinEventHook(0x0003, 0x0003, IntPtr.Zero, proc, 0, 0, OutOfContext),   // front window changed
                SetWinEventHook(0x000A, 0x000B, IntPtr.Zero, proc, 0, 0, OutOfContext),   // drag/resize started, ended
                SetWinEventHook(0x0016, 0x0017, IntPtr.Zero, proc, 0, 0, OutOfContext),   // minimised, restored
                SetWinEventHook(0x0020, 0x0020, IntPtr.Zero, proc, 0, 0, OutOfContext),   // desktop switched
                SetWinEventHook(0x8001, 0x8001, IntPtr.Zero, proc, 0, 0, OutOfContext),   // a window closed
            };
        }

        static void Unhook()
        {
            foreach (var h in hooks) if (h != IntPtr.Zero) UnhookWinEvent(h);
            hooks = Array.Empty<IntPtr>();
        }

        static double Now => clock.Elapsed.TotalSeconds;

        /// Something just happened: track at full speed until things settle.
        public static void Burst()
        {
            if (!Wanted) return;
            lastChange = Now;
            SetEveryFrame(true);
            Track();
        }

        static void Track()
        {
            if (win == null) return;
            var h = Native.GetForegroundWindow();
            bool ok = h != IntPtr.Zero && (h == TestTarget || Native.ProcessId(h) != (uint)Environment.ProcessId) && !Native.IsIconic(h)
                      && Native.FrameBounds(h, out var r) && r.W > 40 && r.H > 30 && !Native.ForegroundIsFullScreen();
            if (ok)
            {
                var cls = Native.ClassOf(h);
                ok = cls != "Progman" && cls != "WorkerW" && cls != "Shell_TrayWnd" && cls != "Windows.UI.Core.CoreWindow";
            }
            Native.FrameBounds(h, out var now);
            bool changed = ok != shown || h != front || now.Left != rect.Left || now.Top != rect.Top || now.Right != rect.Right || now.Bottom != rect.Bottom;
            if (changed)
            {
                lastChange = Now;
                front = h; rect = now; shown = ok;
                if (ok) win.Follow(now); else win.Hide();
            }
            // Every frame while moving or just after; a slow check once it has been still for half a
            // second, slower again when nobody has touched the PC for a couple of seconds.
            bool moving = Now - lastChange < Settle;
            if (moving != everyFrame) SetEveryFrame(moving);
            if (!moving)
            {
                var want = TimeSpan.FromMilliseconds(IdleSeconds() > 2 ? Resting : Slow);
                if (timer.Interval != want) timer.Interval = want;
            }
        }

        /// For the self-test: where the outline is right now, in screen pixels.
        public static Native.RECT? Outline => win != null && win.Showing ? win.PixelRect : null;
        public static double Margin => win?.MarginPx ?? 0;
        /// Only for the self-test: lets the outline follow one of Tweakaroo's own windows.
        public static IntPtr TestTarget;

        /// Slides a test window 15 px per frame and measures how far the outline trails behind it.
        /// Changes no saved settings. Exit code 0 when the average gap is under 20 px.
        public static void SelfTest(Action<string> report, Action<int> done)
        {
            AppState.Fx.Master = true; AppState.Fx.Border.On = true;   // in memory only, never saved
            Start();
            var target = new Window { Title = "Tweakaroo border test", Width = 500, Height = 320, WindowStartupLocation = WindowStartupLocation.Manual, Left = 80, Top = 120, Background = Brushes.DimGray };
            target.Show(); target.Activate();
            TestTarget = Native.Handle(target);
            var work = Screen.PrimaryScreen.WorkingArea;
            int frame = 0, x = work.Left + 40, y = work.Top + 120, dir = 1;
            double sum = 0, worst = 0; int n = 0;
            var t = new DispatcherTimer(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(1000.0 / 60) };
            t.Tick += (_, _) =>
            {
                // Measure where the outline is relative to where the window is now, then move it on.
                if (frame > 10 && Outline is Native.RECT o && Native.FrameBounds(TestTarget, out var r))
                {
                    double gap = Math.Max(Math.Abs(o.Left + Margin - r.Left), Math.Abs(o.Top + Margin - r.Top));
                    sum += gap; n++; worst = Math.Max(worst, gap);
                }
                Native.GetWindowRect(TestTarget, out var wr);
                if (x + wr.W > work.Right - 40 || x < work.Left + 20) dir = -dir;
                x += 15 * dir;
                Native.SetWindowPos(TestTarget, IntPtr.Zero, x, y, 0, 0, Native.SWP_NOSIZE | Native.SWP_NOZORDER | Native.SWP_NOACTIVATE);
                if (++frame < 250) return;
                t.Stop();
                target.Close();
                double avg = n > 0 ? sum / n : double.NaN;
                report($"Front-window outline while dragging 15 px/frame: average gap {avg:0.0} px, worst {worst:0} px over {n} frames.");
                done(n > 0 && avg < 20 ? 0 : 1);
            };
            t.Start();
        }
    }

    /// The outline itself. Drawn once per size; moving it is a plain window move.
    class BorderWindow : Window
    {
        readonly System.Windows.Shapes.Rectangle glow = new(), line = new();
        readonly LinearGradientBrush spin = new() { MappingMode = BrushMappingMode.RelativeToBoundingBox };
        readonly RotateTransform turn = new(0, 0.5, 0.5);
        double dpi = 1;
        public int MarginPx;
        public Native.RECT PixelRect;

        public BorderWindow()
        {
            WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; Topmost = true;
            ShowInTaskbar = false; ShowActivated = false; ResizeMode = ResizeMode.NoResize; Title = "Tweakaroo border";
            var grid = new System.Windows.Controls.Grid();
            grid.Children.Add(glow); grid.Children.Add(line);
            Content = grid;
            // The colour chase is a gradient the size of the window, turned by the compositor (no redraws).
            spin.RelativeTransform = turn;
            SourceInitialized += (_, _) => { Native.MakeClickThrough(this); dpi = VisualTreeHelper.GetDpi(this).DpiScaleX; };
            Left = -10000; Top = -10000; Width = 10; Height = 10;
            Show();
        }

        public void Restyle()
        {
            var fx = AppState.Fx;
            double w = fx.Border.Width;
            MarginPx = (int)Math.Ceiling((w * 2.5 + 2) * dpi);
            double m = MarginPx / dpi;
            spin.GradientStops.Clear();
            spin.GradientStops.Add(new GradientStop(fx.ColorA.C(), 0));
            spin.GradientStops.Add(new GradientStop(fx.ColorB.C(), 0.5));
            spin.GradientStops.Add(new GradientStop(fx.ColorA.C(), 1));
            line.Stroke = fx.Border.Animated ? spin : new SolidColorBrush(fx.ColorA.C());
            line.StrokeThickness = w;
            line.Margin = new Thickness(m - w / 2);
            line.RadiusX = line.RadiusY = fx.Border.Radius;
            // The glow: one wide, soft, precomputed stroke under the line.
            var g = new SolidColorBrush(fx.ColorA.C(0.22)); g.Freeze();
            glow.Stroke = g;
            glow.StrokeThickness = w * 3;
            glow.Margin = new Thickness(m - w * 1.5);
            glow.RadiusX = glow.RadiusY = fx.Border.Radius + w;
            DoubleAnimation a = null;
            if (fx.Border.Animated)
            {
                a = new DoubleAnimation(0, 360, TimeSpan.FromSeconds(360.0 / 70)) { RepeatBehavior = RepeatBehavior.Forever };
                Timeline.SetDesiredFrameRate(a, (int)Math.Min(60, PerfNow.Effective.Hz));
            }
            turn.BeginAnimation(RotateTransform.AngleProperty, a);
            if (Showing) Follow(inner, force: true);   // a new thickness changes the margin
        }

        public bool Showing { get; private set; }
        Native.RECT inner;
        string styleKey;

        /// Restyles only when something that changes the look changed (not on every setting).
        public void RestyleIfChanged()
        {
            var fx = AppState.Fx;
            string key = $"{fx.Border.Width}|{fx.Border.Radius}|{fx.Border.Animated}|{fx.ColorA.Hex}|{fx.ColorB.Hex}|{PerfNow.Effective.Hz}";
            if (key == styleKey) return;
            styleKey = key;
            Restyle();
        }

        public void Follow(Native.RECT r, bool force = false)
        {
            inner = r;
            var p = new Native.RECT { Left = r.Left - MarginPx, Top = r.Top - MarginPx, Right = r.Right + MarginPx, Bottom = r.Bottom + MarginPx };
            if (!force && Showing && p.Left == PixelRect.Left && p.Top == PixelRect.Top && p.W == PixelRect.W && p.H == PixelRect.H) return;
            PixelRect = p;
            Showing = true;
            // Above the front window but below other always-on-top things; jump, don't ease.
            Native.SetWindowPos(Native.Handle(this), Native.HWND_TOPMOST, p.Left, p.Top, p.W, p.H, Native.SWP_NOACTIVATE | Native.SWP_SHOWWINDOW);
        }

        public new void Hide()
        {
            Native.ShowWindow(Native.Handle(this), 0);
            PixelRect = default;
            Showing = false;
        }
    }
}
