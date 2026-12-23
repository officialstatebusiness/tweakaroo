using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;

namespace Tweakaroo
{
    /// One shared frame clock for everything animated, capped at the Graphics frame rate. It only runs
    /// while something is subscribed, so a still screen costs nothing.
    public static class Ticker
    {
        static readonly List<Action<double, double>> subs = new();
        static DispatcherTimer timer;
        static readonly Stopwatch clock = Stopwatch.StartNew();
        static double last;

        /// Seconds since Tweakaroo started.
        public static double Now => clock.Elapsed.TotalSeconds;

        public static void Add(Action<double, double> f) { if (!subs.Contains(f)) subs.Add(f); Sync(); }
        public static void Remove(Action<double, double> f) { subs.Remove(f); Sync(); }

        public static void Sync()
        {
            double hz = Guard.Calm ? 15 : PerfNow.Effective.Hz;
            if (subs.Count == 0 || Guard.Paused)
            {
                timer?.Stop();
                return;
            }
            if (timer == null)
            {
                timer = new DispatcherTimer(DispatcherPriority.Render);
                timer.Tick += (_, _) =>
                {
                    double now = Now, dt = Math.Min(0.1, now - last);
                    last = now;
                    foreach (var f in subs.ToArray()) f(now, dt);
                };
            }
            var iv = TimeSpan.FromMilliseconds(1000.0 / hz);
            if (timer.Interval != iv) timer.Interval = iv;
            if (!timer.IsEnabled) { last = Now; timer.Start(); }
        }
    }

    public static class PerfNow
    {
        public static bool OnBattery;

        /// The settings in force right now (battery saver can lower them).
        public static PerfFX Effective
        {
            get
            {
                var p = AppState.Fx.Perf;
                if (!p.BatterySaver || !OnBattery || p.Quality == Quality.Low) return p;
                return PerfFX.Preset(Quality.Low, p);
            }
        }

        public static double Particles => Effective.Particles * (Guard.Calm ? 0.4 : 1);

        /// Effects are drawn into a GPU cache at no more than the chosen number of lines and stretched
        /// to the screen. A 1800-line panel at 1080p draws about a third of the pixels.
        public static double CacheScale(double screenPixelHeight)
        {
            var lines = Effective.Lines;
            if (lines == null || screenPixelHeight <= 0) return 1;
            return Math.Clamp(lines.Value / screenPixelHeight, 0.35, 1);
        }

        public static BitmapScalingMode Scaling => Effective.Upscale switch
        {
            Upscale.PixelArt => BitmapScalingMode.NearestNeighbor,
            Upscale.Crisp => BitmapScalingMode.Linear,
            _ => BitmapScalingMode.HighQuality,
        };

        public static void ApplyCache(UIElement e, double screenPixelHeight)
        {
            double s = CacheScale(screenPixelHeight);
            if (s >= 0.999) { e.CacheMode = null; return; }
            e.CacheMode = new BitmapCache(s) { SnapsToDevicePixels = false };
            RenderOptions.SetBitmapScalingMode(e, Scaling);
        }
    }

    /// Game guard: while a full-screen app or a listed game is in front, effects calm down or pause.
    public static class Guard
    {
        public static bool Paused { get; private set; }
        public static bool Calm { get; private set; }
        public static event Action Changed;
        static DispatcherTimer timer;

        public static void Start()
        {
            timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1.5) };
            timer.Tick += (_, _) => Check();
            timer.Start();
            Check();
        }

        public static bool GameInFront()
        {
            if (Native.ForegroundIsFullScreen()) return true;
            var list = AppState.Fx.Perf.GameList;
            if (string.IsNullOrWhiteSpace(list)) return false;
            try
            {
                var pid = Native.ProcessId(Native.GetForegroundWindow());
                var name = Process.GetProcessById((int)pid).ProcessName;
                return list.Split(',', ';', '\n').Any(s => s.Trim().Replace(".exe", "", StringComparison.OrdinalIgnoreCase).Equals(name, StringComparison.OrdinalIgnoreCase));
            }
            catch { return false; }
        }

        static void Check()
        {
            Native.GetSystemPowerStatus(out var ps);
            bool battery = ps.ACLineStatus == 0;
            bool game = AppState.Fx.Perf.GameGuard != GuardMode.Off && GameInFront();
            bool p = game && AppState.Fx.Perf.GameGuard == GuardMode.Pause;
            bool c = game && AppState.Fx.Perf.GameGuard == GuardMode.Calm;
            if (p == Paused && c == Calm && battery == PerfNow.OnBattery) return;
            Paused = p; Calm = c; PerfNow.OnBattery = battery;
            Ticker.Sync();
            Changed?.Invoke();
        }
    }

    /// Small system readings shared by the bar and widgets (one sample a second at most).
    public static class Sys
    {
        static long lastIdle, lastTotal;
        static double cpu;
        static double cpuAt = -10;

        public static double Cpu
        {
            get
            {
                if (Ticker.Now - cpuAt < 0.9) return cpu;
                cpuAt = Ticker.Now;
                if (Native.GetSystemTimes(out long idle, out long kernel, out long user))
                {
                    long total = kernel + user;
                    long dIdle = idle - lastIdle, dTotal = total - lastTotal;
                    if (lastTotal != 0 && dTotal > 0) cpu = Math.Clamp(1 - (double)dIdle / dTotal, 0, 1);
                    lastIdle = idle; lastTotal = total;
                }
                return cpu;
            }
        }

        public static (double used, ulong total) Memory
        {
            get
            {
                var m = new Native.MEMORYSTATUSEX { dwLength = (uint)System.Runtime.InteropServices.Marshal.SizeOf<Native.MEMORYSTATUSEX>() };
                Native.GlobalMemoryStatusEx(ref m);
                return (m.dwMemoryLoad / 100.0, m.ullTotalPhys);
            }
        }

        public static (int percent, bool charging, bool hasBattery) Battery
        {
            get
            {
                Native.GetSystemPowerStatus(out var s);
                bool has = s.BatteryFlag != 128 && s.BatteryFlag != 255;
                return (s.BatteryLifePercent == 255 ? 100 : s.BatteryLifePercent, s.ACLineStatus == 1, has);
            }
        }

        public static TimeSpan Uptime => TimeSpan.FromMilliseconds(Environment.TickCount64);
    }
}
