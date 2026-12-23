using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Sh = System.Windows.Shapes;

namespace Tweakaroo
{
    /// What each widget kind shows. Every widget scales its layout to the form it is given.
    public static class WidgetBodies
    {
        static readonly Random rnd = new();

        public static FrameworkElement Build(WidgetWindow w, WidgetItem it, SkinStyle s)
        {
            bool big = it.Form != WidgetForm.Small;
            switch (it.Kind)
            {
                case WidgetKind.DigitalClock:
                {
                    var time = s.Label("", big ? 54 : 40, weight: FontWeights.SemiBold); time.HorizontalAlignment = HorizontalAlignment.Center;
                    var date = s.Label("", 13, true); date.HorizontalAlignment = HorizontalAlignment.Center;
                    w.EverySecond(() => { time.Text = DateTime.Now.ToString("HH:mm"); date.Text = s.T(DateTime.Now.ToString("dddd d MMMM")); });
                    return Center(Stack(time, date));
                }
                case WidgetKind.AnalogClock:
                {
                    var face = new ClockFace(s);
                    w.EverySecond(face.InvalidateVisual);
                    return face;
                }
                case WidgetKind.Date:
                {
                    var n = DateTime.Now;
                    var day = s.Label(n.Day.ToString(), big ? 90 : 64, weight: FontWeights.Bold); day.Foreground = s.Accent; day.HorizontalAlignment = HorizontalAlignment.Center;
                    var a = s.Label(n.ToString("dddd"), 16); a.HorizontalAlignment = HorizontalAlignment.Center;
                    var b = s.Label(n.ToString("MMMM yyyy"), 12, true); b.HorizontalAlignment = HorizontalAlignment.Center;
                    return Center(Stack(a, day, b));
                }
                case WidgetKind.Calendar: return Calendar(s, big);
                case WidgetKind.WorldClock:
                {
                    var zones = (string.IsNullOrWhiteSpace(it.Text) ? "London=GMT Standard Time;New York=Eastern Standard Time;Los Angeles=Pacific Standard Time;Tokyo=Tokyo Standard Time;Sydney=AUS Eastern Standard Time" : it.Text)
                        .Split(';').Select(z => z.Split('=')).Where(p => p.Length == 2).ToList();
                    var panel = new StackPanel();
                    var rows = new List<(TextBlock, TimeZoneInfo)>();
                    foreach (var z in zones.Take(big ? 8 : 4))
                    {
                        TimeZoneInfo tz; try { tz = TimeZoneInfo.FindSystemTimeZoneById(z[1].Trim()); } catch { continue; }
                        var t = s.Label("", 15, weight: FontWeights.SemiBold);
                        var row = new DockPanel { Margin = new Thickness(0, 2, 0, 2) };
                        DockPanel.SetDock(t, Dock.Right); row.Children.Add(t); row.Children.Add(s.Label(z[0].Trim(), 13, true));
                        panel.Children.Add(row); rows.Add((t, tz));
                    }
                    w.EverySecond(() => { foreach (var (t, tz) in rows) t.Text = TimeZoneInfo.ConvertTime(DateTime.Now, tz).ToString("HH:mm"); });
                    return Title(s, "World clock", panel);
                }
                case WidgetKind.Stopwatch:
                {
                    var sw = new System.Diagnostics.Stopwatch();
                    var label = s.Label("00:00.0", big ? 44 : 30, mono: true); label.HorizontalAlignment = HorizontalAlignment.Center;
                    var t = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(100) };
                    t.Tick += (_, _) => label.Text = sw.Elapsed.ToString(@"mm\:ss\.f");
                    w.Cleanup += t.Stop;
                    var go = Btn(s, "Start", () => { if (sw.IsRunning) { sw.Stop(); t.Stop(); } else { sw.Start(); t.Start(); } });
                    go.Click += (_, _) => go.Content = sw.IsRunning ? "Stop" : "Start";
                    var reset = Btn(s, "Reset", () => { sw.Reset(); label.Text = "00:00.0"; });
                    return Center(Stack(label, Row(go, reset)));
                }
                case WidgetKind.FocusTimer:
                {
                    int mins = int.TryParse(it.Text, out var m) && m > 0 ? m : 25;
                    var left = TimeSpan.FromMinutes(mins);
                    bool running = false;
                    var label = s.Label(left.ToString(@"mm\:ss"), big ? 48 : 34, mono: true); label.HorizontalAlignment = HorizontalAlignment.Center;
                    var go = Btn(s, "Start", null);
                    go.Click += (_, _) => { running = !running; go.Content = running ? "Pause" : "Start"; };
                    var reset = Btn(s, "Reset", () => { running = false; left = TimeSpan.FromMinutes(mins); go.Content = "Start"; label.Text = left.ToString(@"mm\:ss"); });
                    w.EverySecond(() =>
                    {
                        if (!running) return;
                        left -= TimeSpan.FromSeconds(1);
                        if (left <= TimeSpan.Zero) { running = false; left = TimeSpan.Zero; go.Content = "Start"; System.Media.SystemSounds.Asterisk.Play(); }
                        label.Text = left.ToString(@"mm\:ss");
                    });
                    return Center(Stack(s.Label("Focus", 12, true), label, Row(go, reset)));
                }
                case WidgetKind.Cpu:
                {
                    var hist = new List<double>();
                    var big1 = s.Label("", 34, weight: FontWeights.Bold);
                    var spark = new Sh.Polyline { Stroke = s.Accent, StrokeThickness = 2, Height = 50, Stretch = Stretch.None };
                    var host = new Canvas { Height = 54, ClipToBounds = true };
                    host.Children.Add(spark);
                    w.EverySecond(() =>
                    {
                        double c = Sys.Cpu;
                        big1.Text = $"{c * 100:0}%";
                        hist.Add(c); if (hist.Count > 60) hist.RemoveAt(0);
                        double width = Math.Max(10, host.ActualWidth);
                        spark.Points = new PointCollection(hist.Select((v, i) => new Point(width - (hist.Count - 1 - i) * width / 59, 50 - v * 48)));
                    });
                    return Title(s, "Processor", Stack(big1, host));
                }
                case WidgetKind.Memory:
                {
                    var pct = s.Label("", 34, weight: FontWeights.Bold);
                    var detail = s.Label("", 12, true);
                    var bar = Bar(s);
                    w.EverySecond(() =>
                    {
                        var (used, total) = Sys.Memory;
                        pct.Text = $"{used * 100:0}%";
                        detail.Text = $"{used * total / 1e9:0.0} of {total / 1e9:0.0} GB";
                        ((ProgressBar)bar).Value = used * 100;
                    });
                    return Title(s, "Memory", Stack(pct, bar, detail));
                }
                case WidgetKind.Disk:
                {
                    var panel = new StackPanel();
                    foreach (var d in DriveInfo.GetDrives().Where(d => d.IsReady && d.DriveType == DriveType.Fixed).Take(big ? 6 : 2))
                    {
                        var b = (ProgressBar)Bar(s); b.Value = 100.0 * (d.TotalSize - d.AvailableFreeSpace) / d.TotalSize;
                        panel.Children.Add(s.Label($"{d.Name.TrimEnd('\\')}  {d.AvailableFreeSpace / 1e9:0} GB free of {d.TotalSize / 1e9:0}", 12, true));
                        panel.Children.Add(b);
                    }
                    return Title(s, "Disk space", panel);
                }
                case WidgetKind.Battery:
                {
                    var pct = s.Label("", 36, weight: FontWeights.Bold);
                    var state = s.Label("", 12, true);
                    var bar = (ProgressBar)Bar(s);
                    w.EverySecond(() =>
                    {
                        var (p, ch, has) = Sys.Battery;
                        pct.Text = has ? $"{p}%" : "AC";
                        state.Text = s.T(has ? (ch ? "Charging" : "On battery") : "Plugged in, no battery");
                        bar.Value = has ? p : 100;
                    });
                    return Title(s, "Power", Stack(pct, bar, state));
                }
                case WidgetKind.Network:
                {
                    long lastIn = -1, lastOut = -1;
                    var down = s.Label("", 18, weight: FontWeights.SemiBold);
                    var up = s.Label("", 18, weight: FontWeights.SemiBold);
                    w.EverySecond(() =>
                    {
                        long i = 0, o = 0;
                        foreach (var n in NetworkInterface.GetAllNetworkInterfaces().Where(n => n.OperationalStatus == OperationalStatus.Up && n.NetworkInterfaceType != NetworkInterfaceType.Loopback))
                        { try { var st = n.GetIPStatistics(); i += st.BytesReceived; o += st.BytesSent; } catch { } }
                        if (lastIn >= 0) { down.Text = "↓ " + Rate(i - lastIn); up.Text = "↑ " + Rate(o - lastOut); }
                        lastIn = i; lastOut = o;
                    });
                    return Title(s, "Network", Stack(down, up));
                }
                case WidgetKind.Uptime:
                {
                    var l = s.Label("", 26, weight: FontWeights.Bold);
                    w.EverySecond(() => { var u = Sys.Uptime; l.Text = $"{(int)u.TotalDays}d {u.Hours}h {u.Minutes}m"; });
                    return Title(s, "Uptime", l);
                }
                case WidgetKind.SysInfo:
                {
                    var (_, total) = Sys.Memory;
                    var lines = new[]
                    {
                        Environment.MachineName, RuntimeInformation.OSDescription, $"{Environment.ProcessorCount} processor threads",
                        $"{total / 1e9:0} GB memory", $"{SystemParameters.PrimaryScreenWidth:0} × {SystemParameters.PrimaryScreenHeight:0} screen",
                    };
                    return Title(s, "This PC", Stack(lines.Select(x => (UIElement)s.Label(x, 12, x != lines[0])).ToArray()));
                }
                case WidgetKind.Notes:
                {
                    var box = Box(s, it.Text, true);
                    box.TextChanged += (_, _) => { it.Text = box.Text; Later(Widgets.Save); };
                    return Title(s, "Notes", box);
                }
                case WidgetKind.Todo: return Todo(s, it);
                case WidgetKind.Launcher: return Launcher(s, it);
                case WidgetKind.DesktopBundle: return FileList(w, s, "Desktop", () => Widgets.DesktopFiles(), Widgets.DesktopDir);
                case WidgetKind.DownloadsBundle:
                {
                    var dir = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
                    return FileList(w, s, "Downloads", () => Directory.Exists(dir) ? new DirectoryInfo(dir).EnumerateFileSystemInfos().OrderByDescending(f => f.LastWriteTime).Take(40).Select(f => f.FullName) : Enumerable.Empty<string>(), dir);
                }
                case WidgetKind.Radar: return new SceneView { Scene = Scene.Make(WallStyle.Radar, AppState.Fx.ColorA, AppState.Fx.ColorB) };
                case WidgetKind.OnlineVideo:
                case WidgetKind.WebPage: return Web.Make(w, s, it);
                case WidgetKind.Dictionary: return Words.Dictionary(s);
                case WidgetKind.Thesaurus: return Words.Thesaurus(s);
                case WidgetKind.WordOfDay: return Words.OfTheDay(s);
                case WidgetKind.Picture:
                    if (!System.IO.File.Exists(it.Path)) return Hint(s, "Right-click › Settings to pick a picture, or drop one here", w, it);
                    return Rounded(s, new Image { Source = Load(it.Path), Stretch = Stretch.UniformToFill });
                case WidgetKind.VideoLoop:
                {
                    if (!System.IO.File.Exists(it.Path)) return Hint(s, "Right-click › Settings to pick a video, or drop one here", w, it);
                    var me = new MediaElement { Source = new Uri(it.Path), LoadedBehavior = MediaState.Manual, IsMuted = true, Stretch = Stretch.UniformToFill };
                    me.MediaEnded += (_, _) => { me.Position = TimeSpan.Zero; me.Play(); };
                    me.Loaded += (_, _) => me.Play();
                    w.Cleanup += () => me.Close();
                    return Rounded(s, me);
                }
                case WidgetKind.Gif:
                    if (!System.IO.File.Exists(it.Path)) return Hint(s, "Right-click › Settings to pick a GIF, or drop one here", w, it);
                    return Rounded(s, GifPlayer.Make(it.Path, w));
                case WidgetKind.Character: return new DeskBuddy(w, s);
                case WidgetKind.Stash: return Stash.Make(w, s, it);
                case WidgetKind.Countdown:
                {
                    var target = new DateTime(it.Date == 0 ? DateTime.Today.AddDays(30).Ticks : it.Date);
                    var days = s.Label("", big ? 64 : 46, weight: FontWeights.Bold); days.Foreground = s.Accent; days.HorizontalAlignment = HorizontalAlignment.Center;
                    var rest = s.Label("", 12, true); rest.HorizontalAlignment = HorizontalAlignment.Center;
                    var name = s.Label(string.IsNullOrWhiteSpace(it.Text) ? target.ToString("d MMMM yyyy") : it.Text, 14); name.HorizontalAlignment = HorizontalAlignment.Center;
                    w.EverySecond(() =>
                    {
                        var d = target - DateTime.Now;
                        if (d < TimeSpan.Zero) { days.Text = "0"; rest.Text = s.T("It's here"); return; }
                        days.Text = ((int)d.TotalDays).ToString(); rest.Text = s.T($"days  {d.Hours}h {d.Minutes}m {d.Seconds}s");
                    });
                    return Center(Stack(name, days, rest));
                }
                case WidgetKind.Quote:
                {
                    var q = Words.Lines[DateTime.Today.DayOfYear % Words.Lines.Length];
                    var l = s.Label("“" + q + "”", big ? 18 : 14); l.FontStyle = FontStyles.Italic;
                    return Center(l);
                }
                case WidgetKind.Dice:
                {
                    var face = s.Label("1", big ? 80 : 56); face.HorizontalAlignment = HorizontalAlignment.Center; face.Foreground = s.Accent;
                    var res = s.Label("", 12, true); res.HorizontalAlignment = HorizontalAlignment.Center;
                    var roll = Btn(s, "Roll", () => { int n = rnd.Next(6); face.Text = (n + 1).ToString(); res.Text = s.T($"Rolled {n + 1}"); });
                    var coin = Btn(s, "Flip", () => { bool h = rnd.Next(2) == 0; face.Text = h ? "◉" : "◎"; res.Text = s.T(h ? "Heads" : "Tails"); });
                    return Center(Stack(face, res, Row(roll, coin)));
                }
                case WidgetKind.Moon: return new MoonView(s);
                case WidgetKind.Clipboard: return ClipHistory.Make(w, s, it);
                case WidgetKind.Screenshots:
                {
                    var dir = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Screenshots");
                    return FileList(w, s, "Screenshots", () => Directory.Exists(dir) ? new DirectoryInfo(dir).EnumerateFiles().OrderByDescending(f => f.LastWriteTime).Take(30).Select(f => f.FullName) : Enumerable.Empty<string>(), dir, thumbs: true);
                }
                case WidgetKind.Palette:
                {
                    var fx = AppState.Fx;
                    var cols = new List<RGB> { fx.ColorA, fx.ColorA.Mix(fx.ColorB, 0.33), fx.ColorA.Mix(fx.ColorB, 0.66), fx.ColorB, fx.ColorA.Mix(new RGB(0, 0, 0), 0.6), fx.ColorB.Mix(new RGB(1, 1, 1), 0.6) };
                    var grid = new UniformGrid { Columns = big ? 6 : 3 };
                    var msg = s.Label("Click a colour to copy it", 11, true);
                    foreach (var c in cols)
                    {
                        var b = new Border { Background = new SolidColorBrush(c.C()), Margin = new Thickness(3), CornerRadius = new CornerRadius(Math.Min(8, s.Radius)), Cursor = Cursors.Hand, ToolTip = c.Hex, MinHeight = 30 };
                        b.MouseLeftButtonUp += (_, e) => { try { Clipboard.SetText(c.Hex); msg.Text = s.T("Copied " + c.Hex); } catch { } e.Handled = true; };
                        grid.Children.Add(b);
                    }
                    return Title(s, "Palette", Stack(grid, msg));
                }
                case WidgetKind.Calculator: return Calc(s);
                case WidgetKind.Habits: return Habits(s, it);
                case WidgetKind.Marquee:
                {
                    var text = s.Label(string.IsNullOrWhiteSpace(it.Text) ? "Right-click › Settings to write your banner  ✦  " : it.Text + "   ✦   ", big ? 40 : 28, weight: FontWeights.Bold);
                    text.TextWrapping = TextWrapping.NoWrap; text.Foreground = s.Accent;
                    var tr = new TranslateTransform();
                    text.RenderTransform = tr;
                    var canvas = new Canvas { ClipToBounds = true };
                    canvas.Children.Add(text);
                    canvas.Loaded += (_, _) =>
                    {
                        text.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
                        Canvas.SetTop(text, (canvas.ActualHeight - text.DesiredSize.Height) / 2);
                        var anim = new DoubleAnimation(canvas.ActualWidth, -text.DesiredSize.Width, TimeSpan.FromSeconds((canvas.ActualWidth + text.DesiredSize.Width) / 90)) { RepeatBehavior = RepeatBehavior.Forever };
                        Timeline.SetDesiredFrameRate(anim, 30);
                        tr.BeginAnimation(TranslateTransform.XProperty, anim);
                    };
                    return canvas;
                }
            }
            return s.Label(WidgetInfo.Name(it.Kind));
        }

        /// The settings each kind has. Returns true when something changed.
        public static bool Configure(WidgetItem it)
        {
            string v;
            switch (it.Kind)
            {
                case WidgetKind.Picture: v = Ask.File("Pictures|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.webp|All files|*.*"); if (v == null) return false; it.Path = v; return true;
                case WidgetKind.VideoLoop: v = Ask.File("Videos|*.mp4;*.wmv;*.mov;*.avi|All files|*.*"); if (v == null) return false; it.Path = v; return true;
                case WidgetKind.Gif: v = Ask.File("GIF|*.gif"); if (v == null) return false; it.Path = v; return true;
                case WidgetKind.OnlineVideo: case WidgetKind.WebPage:
                    v = Ask.Text("Address", "Web address to show (https://…)", it.Text); if (v == null) return false; it.Text = v.Trim(); return true;
                case WidgetKind.Marquee: v = Ask.Text("Banner", "Text for the scrolling banner", it.Text); if (v == null) return false; it.Text = v; return true;
                case WidgetKind.FocusTimer: v = Ask.Text("Focus timer", "Minutes", string.IsNullOrEmpty(it.Text) ? "25" : it.Text); if (v == null) return false; it.Text = v; return true;
                case WidgetKind.WorldClock:
                    v = Ask.Text("World clock", "Places as Name=Windows time zone id, separated by ;  (for example Paris=Romance Standard Time)", it.Text, true);
                    if (v == null) return false; it.Text = v.Replace("\r", "").Replace("\n", ";"); return true;
                case WidgetKind.Countdown:
                {
                    v = Ask.Text("Countdown", "Date (year-month-day), then a name after a comma. Example: 2027-01-01, New Year", new DateTime(it.Date == 0 ? DateTime.Today.Ticks : it.Date).ToString("yyyy-MM-dd") + (string.IsNullOrEmpty(it.Text) ? "" : ", " + it.Text));
                    if (v == null) return false;
                    var parts = v.Split(',', 2);
                    if (DateTime.TryParse(parts[0].Trim(), CultureInfo.InvariantCulture, DateTimeStyles.None, out var d)) it.Date = d.Ticks;
                    it.Text = parts.Length > 1 ? parts[1].Trim() : "";
                    return true;
                }
                case WidgetKind.Stash:
                    if (!string.IsNullOrEmpty(it.Path)) { Icons.Open(it.Path); return false; }
                    return false;
                default:
                    MessageBox.Show("This widget has nothing to set. Right-click › Form changes its size.", WidgetInfo.Name(it.Kind));
                    return false;
            }
        }

        // ---------------------------------------------------------------- helpers

        static DispatcherTimer later;
        static void Later(Action a)
        {
            later ??= new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
            later.Stop();
            later.Tick -= Run; later.Tick += Run;
            pending = a;
            later.Start();
            static void Run(object o, EventArgs e) { later.Stop(); pending?.Invoke(); }
        }
        static Action pending;

        static string Rate(long bytes) => bytes > 1e6 ? $"{bytes / 1e6:0.0} MB/s" : $"{bytes / 1e3:0} KB/s";

        public static StackPanel Stack(params UIElement[] items) { var p = new StackPanel(); foreach (var i in items) p.Children.Add(i); return p; }
        public static StackPanel Row(params UIElement[] items) { var p = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 8, 0, 0) }; foreach (var i in items) p.Children.Add(i); return p; }
        static FrameworkElement Center(UIElement e) => new Viewbox { Child = e, Stretch = Stretch.Uniform, StretchDirection = StretchDirection.DownOnly };

        public static FrameworkElement Title(SkinStyle s, string title, UIElement body)
        {
            var d = new DockPanel();
            var t = s.Label(title, 11, true, weight: FontWeights.SemiBold); t.Margin = new Thickness(0, 0, 0, 6);
            DockPanel.SetDock(t, Dock.Top);
            d.Children.Add(t); d.Children.Add(body);
            return d;
        }

        public static Button Btn(SkinStyle s, string label, Action a)
        {
            var b = new Button
            {
                Content = s.T(label), Margin = new Thickness(3), Padding = new Thickness(10, 3, 10, 3), FontFamily = s.Font,
                Foreground = s.Bevel ? Brushes.Black : s.Text, Background = new SolidColorBrush(s.AccentColor) { Opacity = s.Bevel ? 0.15 : 0.25 },
                BorderBrush = s.Edge, Cursor = Cursors.Hand,
            };
            if (a != null) b.Click += (_, _) => a();
            return b;
        }

        public static TextBox Box(SkinStyle s, string text, bool multi) => new TextBox
        {
            Text = text ?? "", AcceptsReturn = multi, TextWrapping = multi ? TextWrapping.Wrap : TextWrapping.NoWrap, Background = Brushes.Transparent,
            Foreground = s.Text, BorderThickness = new Thickness(0), FontFamily = s.Font, FontSize = 13, CaretBrush = s.Accent,
            VerticalScrollBarVisibility = multi ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled,
        };

        static FrameworkElement Bar(SkinStyle s) => new ProgressBar { Height = 8, Maximum = 100, Foreground = s.Accent, Background = new SolidColorBrush(Color.FromArgb(50, 128, 128, 128)), BorderThickness = new Thickness(0), Margin = new Thickness(0, 4, 0, 4) };

        static FrameworkElement Rounded(SkinStyle s, FrameworkElement e)
        {
            var b = new Border { Child = e, CornerRadius = new CornerRadius(Math.Max(0, s.Radius - 6)), ClipToBounds = true, Margin = new Thickness(-6) };
            e.Loaded += (_, _) => e.Clip = new RectangleGeometry(new Rect(0, 0, e.ActualWidth, e.ActualHeight), Math.Max(0, s.Radius - 6), Math.Max(0, s.Radius - 6));
            return b;
        }

        static FrameworkElement Hint(SkinStyle s, string text, WidgetWindow w, WidgetItem it)
        {
            w.AllowDrop = true;
            w.Drop += (_, e) =>
            {
                if (e.Data.GetData(DataFormats.FileDrop) is string[] f && f.Length > 0) { it.Path = f[0]; Widgets.Reopen(it); }
            };
            var l = s.Label(text, 12, true); l.TextAlignment = TextAlignment.Center; l.VerticalAlignment = VerticalAlignment.Center;
            return l;
        }

        public static ImageSource Load(string path, int width = 800)
        {
            try
            {
                var b = new BitmapImage();
                b.BeginInit(); b.UriSource = new Uri(path); b.CacheOption = BitmapCacheOption.OnLoad; b.DecodePixelWidth = width; b.EndInit(); b.Freeze();
                return b;
            }
            catch { return null; }
        }

        static FrameworkElement Calendar(SkinStyle s, bool big)
        {
            var now = DateTime.Today;
            var grid = new UniformGrid { Columns = 7 };
            foreach (var d in new[] { "M", "T", "W", "T", "F", "S", "S" }) { var l = s.Label(d, 10, true); l.HorizontalAlignment = HorizontalAlignment.Center; grid.Children.Add(l); }
            var first = new DateTime(now.Year, now.Month, 1);
            int pad = ((int)first.DayOfWeek + 6) % 7;
            for (int i = 0; i < pad; i++) grid.Children.Add(new TextBlock());
            for (int d = 1; d <= DateTime.DaysInMonth(now.Year, now.Month); d++)
            {
                var l = s.Label(d.ToString(), big ? 14 : 10); l.HorizontalAlignment = HorizontalAlignment.Center;
                if (d == now.Day)
                {
                    l.Foreground = s.Bevel ? Brushes.White : Brushes.Black;
                    grid.Children.Add(new Border { Background = s.Accent, CornerRadius = new CornerRadius(8), Child = l });
                }
                else grid.Children.Add(l);
            }
            return Title(s, now.ToString("MMMM yyyy"), grid);
        }

        static FrameworkElement Todo(SkinStyle s, WidgetItem it)
        {
            var list = new StackPanel();
            void Rebuild()
            {
                list.Children.Clear();
                while (it.Done.Count < it.List.Count) it.Done.Add(false);
                for (int i = 0; i < it.List.Count; i++)
                {
                    int k = i;
                    var cb = new CheckBox { IsChecked = it.Done[k], Content = new TextBlock { Text = it.List[k], Foreground = s.Text, FontFamily = s.Font, TextDecorations = it.Done[k] ? TextDecorations.Strikethrough : null }, Margin = new Thickness(0, 2, 0, 2) };
                    cb.Click += (_, _) => { it.Done[k] = cb.IsChecked == true; Widgets.Save(); Rebuild(); };
                    cb.MouseRightButtonUp += (_, e) => { it.List.RemoveAt(k); it.Done.RemoveAt(k); Widgets.Save(); Rebuild(); e.Handled = true; };
                    list.Children.Add(cb);
                }
            }
            Rebuild();
            var add = Box(s, "", false);
            add.BorderThickness = new Thickness(0, 0, 0, 1); add.BorderBrush = s.Edge;
            add.KeyDown += (_, e) =>
            {
                if (e.Key != Key.Enter || string.IsNullOrWhiteSpace(add.Text)) return;
                it.List.Add(add.Text.Trim()); it.Done.Add(false); add.Text = ""; Widgets.Save(); Rebuild();
            };
            var d = new DockPanel();
            DockPanel.SetDock(add, Dock.Bottom);
            d.Children.Add(add);
            d.Children.Add(new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
            return Title(s, "To-do  (Enter adds, right-click removes)", d);
        }

        static FrameworkElement Launcher(SkinStyle s, WidgetItem it)
        {
            var wrap = new WrapPanel();
            void Rebuild()
            {
                wrap.Children.Clear();
                foreach (var p in it.List.ToList())
                {
                    var img = new Image { Source = Icons.For(p), Width = 32, Height = 32 };
                    var lab = s.Label(System.IO.Path.GetFileNameWithoutExtension(p), 10); lab.TextTrimming = TextTrimming.CharacterEllipsis; lab.TextAlignment = TextAlignment.Center; lab.TextWrapping = TextWrapping.NoWrap;
                    var cell = new StackPanel { Width = 64, Margin = new Thickness(2), Cursor = Cursors.Hand, ToolTip = p, Background = Brushes.Transparent };
                    cell.Children.Add(img); cell.Children.Add(lab);
                    cell.MouseLeftButtonUp += (_, e) => { Icons.Open(p); e.Handled = true; };
                    cell.MouseRightButtonUp += (_, e) => { it.List.Remove(p); Widgets.Save(); Rebuild(); e.Handled = true; };
                    wrap.Children.Add(cell);
                }
                if (it.List.Count == 0) wrap.Children.Add(s.Label("Drop programs or shortcuts here. Right-click one to remove it.", 11, true));
            }
            Rebuild();
            var sv = new ScrollViewer { Content = wrap, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, AllowDrop = true, Background = Brushes.Transparent };
            sv.Drop += (_, e) =>
            {
                if (e.Data.GetData(DataFormats.FileDrop) is string[] f) { it.List.AddRange(f.Where(x => !it.List.Contains(x))); Widgets.Save(); Rebuild(); }
            };
            return Title(s, "Launcher", sv);
        }

        public static FrameworkElement FileList(WidgetWindow w, SkinStyle s, string title, Func<IEnumerable<string>> files, string folder, bool thumbs = false)
        {
            var panel = new WrapPanel();
            void Rebuild()
            {
                panel.Children.Clear();
                foreach (var f in files().Take(60))
                {
                    var name = System.IO.Path.GetFileName(f);
                    var cell = new StackPanel { Width = thumbs ? 96 : 64, Margin = new Thickness(2), Cursor = Cursors.Hand, ToolTip = name, Background = Brushes.Transparent };
                    ImageSource src = thumbs ? Load(f, 160) : Icons.For(f);
                    cell.Children.Add(src != null ? new Image { Source = src, Height = thumbs ? 60 : 32, Stretch = Stretch.Uniform } : (UIElement)s.Label(Directory.Exists(f) ? "▣" : "▤", 24));
                    var lab = s.Label(name, 10); lab.TextTrimming = TextTrimming.CharacterEllipsis; lab.TextWrapping = TextWrapping.NoWrap; lab.TextAlignment = TextAlignment.Center;
                    cell.Children.Add(lab);
                    var path = f;
                    cell.MouseLeftButtonDown += (_, e) =>
                    {
                        if (e.ClickCount == 2) Icons.Open(path);
                        else DragDrop.DoDragDrop(cell, new DataObject(DataFormats.FileDrop, new[] { path }), DragDropEffects.Copy | DragDropEffects.Move | DragDropEffects.Link);
                        e.Handled = true;
                    };
                    panel.Children.Add(cell);
                }
                if (panel.Children.Count == 0) panel.Children.Add(s.Label("Empty", 12, true));
            }
            Rebuild();
            if (Directory.Exists(folder))
            {
                var watch = new FileSystemWatcher(folder) { EnableRaisingEvents = true, IncludeSubdirectories = false };
                FileSystemEventHandler h = (_, _) => w.Dispatcher.BeginInvoke(new Action(Rebuild));
                watch.Created += h; watch.Deleted += h; watch.Renamed += (_, _) => w.Dispatcher.BeginInvoke(new Action(Rebuild));
                w.Cleanup += watch.Dispose;
            }
            var t = Title(s, title + "  (double-click opens)", new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
            t.MouseRightButtonUp += (_, e) => { };
            return t;
        }

        static FrameworkElement Calc(SkinStyle s)
        {
            var display = s.Label("0", 26, mono: true); display.TextAlignment = TextAlignment.Right;
            double acc = 0; string op = null; bool fresh = true;
            var grid = new UniformGrid { Columns = 4 };
            void Press(string k)
            {
                double cur = double.TryParse(display.Text, NumberStyles.Float, CultureInfo.InvariantCulture, out var v) ? v : 0;
                if (char.IsDigit(k[0]) || k == ".")
                {
                    if (fresh) { display.Text = k == "." ? "0." : k; fresh = false; }
                    else if (!(k == "." && display.Text.Contains('.'))) display.Text += k;
                    return;
                }
                if (k == "C") { acc = 0; op = null; display.Text = "0"; fresh = true; return; }
                if (op != null && !fresh) cur = op switch { "+" => acc + cur, "−" => acc - cur, "×" => acc * cur, "÷" => cur == 0 ? double.NaN : acc / cur, _ => cur };
                display.Text = double.IsNaN(cur) ? "Error" : cur.ToString("G10", CultureInfo.InvariantCulture);
                acc = cur; op = k == "=" ? null : k; fresh = true;
            }
            foreach (var k in new[] { "7", "8", "9", "÷", "4", "5", "6", "×", "1", "2", "3", "−", "C", "0", ".", "+" })
            {
                var b = Btn(s, k, null); b.Margin = new Thickness(2); b.Padding = new Thickness(0, 4, 0, 4);
                b.Click += (_, _) => Press(k);
                grid.Children.Add(b);
            }
            var eq = Btn(s, "=", () => Press("=")); eq.Margin = new Thickness(2);
            var d = new DockPanel();
            DockPanel.SetDock(display, Dock.Top); DockPanel.SetDock(eq, Dock.Bottom);
            d.Children.Add(display); d.Children.Add(eq); d.Children.Add(grid);
            return d;
        }

        static FrameworkElement Habits(SkinStyle s, WidgetItem it)
        {
            var panel = new StackPanel();
            void Rebuild()
            {
                panel.Children.Clear();
                var header = new UniformGrid { Columns = 8 };
                header.Children.Add(new TextBlock());
                for (int d = 6; d >= 0; d--) { var l = s.Label(DateTime.Today.AddDays(-d).ToString("ddd").Substring(0, 1), 10, true); l.HorizontalAlignment = HorizontalAlignment.Center; header.Children.Add(l); }
                panel.Children.Add(header);
                foreach (var h in it.List.ToList())
                {
                    var row = new UniformGrid { Columns = 8, Margin = new Thickness(0, 2, 0, 2) };
                    var name = s.Label(h, 11); name.TextTrimming = TextTrimming.CharacterEllipsis; name.TextWrapping = TextWrapping.NoWrap;
                    name.MouseRightButtonUp += (_, e) => { it.List.Remove(h); Widgets.Save(); Rebuild(); e.Handled = true; };
                    row.Children.Add(name);
                    for (int d = 6; d >= 0; d--)
                    {
                        string key = $"{h}|{DateTime.Today.AddDays(-d):yyyy-MM-dd}";
                        bool on = it.Data.ContainsKey(key);
                        var dot = new Border { Width = 14, Height = 14, CornerRadius = new CornerRadius(7), BorderBrush = s.Accent, BorderThickness = new Thickness(1.5), Background = on ? s.Accent : Brushes.Transparent, Cursor = Cursors.Hand };
                        dot.MouseLeftButtonUp += (_, e) => { if (!it.Data.Remove(key)) it.Data[key] = "1"; Widgets.Save(); Rebuild(); e.Handled = true; };
                        row.Children.Add(dot);
                    }
                    panel.Children.Add(row);
                }
            }
            Rebuild();
            var add = Box(s, "", false); add.BorderThickness = new Thickness(0, 0, 0, 1); add.BorderBrush = s.Edge;
            add.KeyDown += (_, e) => { if (e.Key == Key.Enter && !string.IsNullOrWhiteSpace(add.Text)) { it.List.Add(add.Text.Trim()); add.Text = ""; Widgets.Save(); Rebuild(); } };
            var d = new DockPanel(); DockPanel.SetDock(add, Dock.Bottom); d.Children.Add(add); d.Children.Add(new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
            return Title(s, "Habits  (type one, Enter)", d);
        }
    }

    // ---------------------------------------------------------------- drawn widgets

    class ClockFace : FrameworkElement
    {
        readonly SkinStyle s;
        public ClockFace(SkinStyle s) { this.s = s; }
        protected override void OnRender(DrawingContext dc)
        {
            double r = Math.Min(ActualWidth, ActualHeight) / 2 - 2;
            var c = new Point(ActualWidth / 2, ActualHeight / 2);
            var tick = new Pen(s.Dim, 2);
            for (int i = 0; i < 12; i++)
            {
                double a = i * Math.PI / 6;
                dc.DrawLine(i % 3 == 0 ? new Pen(s.Text, 3) : tick, new Point(c.X + Math.Sin(a) * r * 0.82, c.Y - Math.Cos(a) * r * 0.82), new Point(c.X + Math.Sin(a) * r * 0.95, c.Y - Math.Cos(a) * r * 0.95));
            }
            var n = DateTime.Now;
            void Hand(double frac, double len, Pen p) { double a = frac * Math.PI * 2; dc.DrawLine(p, c, new Point(c.X + Math.Sin(a) * r * len, c.Y - Math.Cos(a) * r * len)); }
            Hand((n.Hour % 12 + n.Minute / 60.0) / 12, 0.5, new Pen(s.Text, 5) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round });
            Hand((n.Minute + n.Second / 60.0) / 60, 0.75, new Pen(s.Text, 3) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round });
            Hand(n.Second / 60.0, 0.85, new Pen(s.Accent, 1.5));
            dc.DrawEllipse(s.Accent, null, c, 4, 4);
        }
    }

    class MoonView : FrameworkElement
    {
        readonly SkinStyle s;
        public MoonView(SkinStyle s) { this.s = s; }

        public static double Phase(DateTime utc)
        {
            var newMoon = new DateTime(2000, 1, 6, 18, 14, 0, DateTimeKind.Utc);
            double days = (utc - newMoon).TotalDays;
            double p = days / 29.530588853 % 1;
            return p < 0 ? p + 1 : p;
        }

        public static string PhaseName(double p) => p switch
        {
            < 0.03 or > 0.97 => "New moon", < 0.22 => "Waxing crescent", < 0.28 => "First quarter", < 0.47 => "Waxing gibbous",
            < 0.53 => "Full moon", < 0.72 => "Waning gibbous", < 0.78 => "Last quarter", _ => "Waning crescent",
        };

        protected override void OnRender(DrawingContext dc)
        {
            double p = Phase(DateTime.UtcNow);
            double r = Math.Min(ActualWidth, ActualHeight - 24) / 2 - 4;
            var c = new Point(ActualWidth / 2, r + 4);
            dc.DrawEllipse(new SolidColorBrush(Color.FromArgb(60, 128, 128, 128)), null, c, r, r);
            // Lit part: half disc plus or minus an ellipse whose width follows the phase.
            double k = Math.Cos(p * Math.PI * 2);   // 1 new, -1 full
            bool waxing = p < 0.5;
            var geo = new StreamGeometry();
            using (var g = geo.Open())
            {
                g.BeginFigure(new Point(c.X, c.Y - r), true, true);
                g.ArcTo(new Point(c.X, c.Y + r), new Size(r, r), 0, false, waxing ? SweepDirection.Clockwise : SweepDirection.Counterclockwise, true, false);
                double ex = Math.Abs(k) * r;
                bool bulge = k < 0;
                g.ArcTo(new Point(c.X, c.Y - r), new Size(Math.Max(0.01, ex), r), 0, false,
                    (waxing ^ bulge) ? SweepDirection.Counterclockwise : SweepDirection.Clockwise, true, false);
            }
            dc.DrawGeometry(new SolidColorBrush(Color.FromRgb(240, 236, 220)), null, geo);
            var t = new FormattedText(s.T(PhaseName(p)), CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, new Typeface(s.Font, FontStyles.Normal, FontWeights.Normal, FontStretches.Normal), 12, s.Text, 1.0);
            dc.DrawText(t, new Point((ActualWidth - t.Width) / 2, ActualHeight - 18));
        }
    }

    /// The desk buddy: a small original creature that watches the pointer and blinks.
    class DeskBuddy : FrameworkElement
    {
        readonly SkinStyle s;
        readonly DispatcherTimer t = new() { Interval = TimeSpan.FromMilliseconds(80) };
        double blinkAt = 2, bob;
        public DeskBuddy(WidgetWindow w, SkinStyle s)
        {
            this.s = s;
            t.Tick += (_, _) => { if (!Guard.Paused) InvalidateVisual(); };
            t.Start();
            w.Cleanup += t.Stop;
            MouseLeftButtonUp += (_, _) => bob = 1;
        }

        protected override void OnRender(DrawingContext dc)
        {
            double now = Ticker.Now, W = ActualWidth, H = ActualHeight, r = Math.Min(W, H) * 0.34;
            bob *= 0.85;
            var c = new Point(W / 2, H * 0.56 + Math.Sin(now * 2) * 3 - bob * 18);
            var body = new RadialGradientBrush(AppState.Fx.ColorA.Mix(new RGB(1, 1, 1), 0.3).C(), AppState.Fx.ColorA.Mix(AppState.Fx.ColorB, 0.5).C()) { GradientOrigin = new Point(0.35, 0.3) };
            dc.DrawEllipse(new SolidColorBrush(Color.FromArgb(50, 0, 0, 0)), null, new Point(W / 2, H * 0.56 + r * 1.02), r * 0.8, r * 0.15);
            // antennae
            var ap = new Pen(new SolidColorBrush(AppState.Fx.ColorB.C()), 3) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
            for (int i = -1; i <= 1; i += 2)
            {
                var tip = new Point(c.X + i * r * 0.55 + Math.Sin(now * 3 + i) * 4, c.Y - r * 1.35);
                dc.DrawLine(ap, new Point(c.X + i * r * 0.3, c.Y - r * 0.8), tip);
                dc.DrawEllipse(new SolidColorBrush(AppState.Fx.ColorB.C()), null, tip, 5, 5);
            }
            dc.DrawEllipse(body, null, c, r * 1.1, r);
            // eyes follow the pointer
            Native.GetCursorPos(out var m);
            Point local;
            try { local = PointFromScreen(new Point(m.X, m.Y)); } catch { local = c; }
            var dir = local - c; if (dir.Length > 0) dir.Normalize();
            bool blink = now > blinkAt; if (now > blinkAt + 0.12) blinkAt = now + 2 + new Random().NextDouble() * 4;
            for (int i = -1; i <= 1; i += 2)
            {
                var e = new Point(c.X + i * r * 0.38, c.Y - r * 0.15);
                if (blink) { dc.DrawLine(new Pen(Brushes.Black, 3), new Point(e.X - r * 0.2, e.Y), new Point(e.X + r * 0.2, e.Y)); continue; }
                dc.DrawEllipse(Brushes.White, null, e, r * 0.24, r * 0.28);
                dc.DrawEllipse(Brushes.Black, null, new Point(e.X + dir.X * r * 0.1, e.Y + dir.Y * r * 0.12), r * 0.11, r * 0.13);
            }
            var mouth = new StreamGeometry();
            using (var g = mouth.Open()) { g.BeginFigure(new Point(c.X - r * 0.25, c.Y + r * 0.35), false, false); g.QuadraticBezierTo(new Point(c.X, c.Y + r * 0.55), new Point(c.X + r * 0.25, c.Y + r * 0.35), true, false); }
            dc.DrawGeometry(null, new Pen(Brushes.Black, 2.5) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round }, mouth);
        }
    }

    static class GifPlayer
    {
        public static FrameworkElement Make(string path, WidgetWindow w)
        {
            var img = new Image { Stretch = Stretch.UniformToFill };
            try
            {
                var dec = new GifBitmapDecoder(new Uri(path), BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
                var frames = new List<(ImageSource, int)>();
                var full = dec.Frames.Count > 0 ? dec.Frames[0] : null;
                int W = full?.PixelWidth ?? 1, H = full?.PixelHeight ?? 1;
                // Compose each frame over the last so partial frames show correctly.
                var canvas = new RenderTargetBitmap(W, H, 96, 96, PixelFormats.Pbgra32);
                foreach (var f in dec.Frames.Take(300))
                {
                    var md = f.Metadata as BitmapMetadata;
                    int delay = 100, left = 0, top = 0;
                    try { delay = Math.Max(20, Convert.ToInt32(md?.GetQuery("/grctlext/Delay") ?? 10) * 10); } catch { }
                    try { left = Convert.ToInt32(md?.GetQuery("/imgdesc/Left") ?? 0); top = Convert.ToInt32(md?.GetQuery("/imgdesc/Top") ?? 0); } catch { }
                    var dv = new DrawingVisual();
                    using (var dc = dv.RenderOpen()) dc.DrawImage(f, new Rect(left, top, f.PixelWidth, f.PixelHeight));
                    canvas.Render(dv);
                    var snap = new WriteableBitmap(canvas); snap.Freeze();
                    frames.Add((snap, delay));
                }
                int i = 0;
                var t = new DispatcherTimer();
                t.Tick += (_, _) => { if (frames.Count == 0) return; i = (i + 1) % frames.Count; img.Source = frames[i].Item1; t.Interval = TimeSpan.FromMilliseconds(frames[i].Item2); };
                if (frames.Count > 0) { img.Source = frames[0].Item1; t.Interval = TimeSpan.FromMilliseconds(frames[0].Item2); if (frames.Count > 1) t.Start(); }
                w.Cleanup += t.Stop;
            }
            catch { }
            return img;
        }
    }

    static class ClipHistory
    {
        public static FrameworkElement Make(WidgetWindow w, SkinStyle s, WidgetItem it)
        {
            var list = new StackPanel();
            uint seq = Native.GetClipboardSequenceNumber();
            void Rebuild()
            {
                list.Children.Clear();
                foreach (var t in it.List.Take(25))
                {
                    var l = s.Label(t.Replace("\n", " ").Replace("\r", ""), 12);
                    l.TextTrimming = TextTrimming.CharacterEllipsis; l.TextWrapping = TextWrapping.NoWrap; l.Cursor = Cursors.Hand; l.Margin = new Thickness(0, 2, 0, 2); l.ToolTip = "Click to copy again";
                    var text = t;
                    l.MouseLeftButtonUp += (_, e) => { try { Clipboard.SetText(text); } catch { } e.Handled = true; };
                    list.Children.Add(l);
                }
                if (it.List.Count == 0) list.Children.Add(s.Label("Copy some text and it shows up here. Kept on this PC only.", 11, true));
            }
            Rebuild();
            w.EverySecond(() =>
            {
                var n = Native.GetClipboardSequenceNumber();
                if (n == seq) return;
                seq = n;
                try
                {
                    if (!Clipboard.ContainsText()) return;
                    var t = Clipboard.GetText();
                    if (string.IsNullOrWhiteSpace(t) || (it.List.Count > 0 && it.List[0] == t)) return;
                    it.List.Remove(t); it.List.Insert(0, t.Length > 2000 ? t.Substring(0, 2000) : t);
                    if (it.List.Count > 25) it.List.RemoveRange(25, it.List.Count - 25);
                    Widgets.Save(); Rebuild();
                }
                catch { }
            });
            var clear = WidgetBodies.Btn(s, "Clear", () => { it.List.Clear(); Widgets.Save(); Rebuild(); });
            clear.HorizontalAlignment = HorizontalAlignment.Right;
            var d = new DockPanel(); DockPanel.SetDock(clear, Dock.Bottom); d.Children.Add(clear); d.Children.Add(new ScrollViewer { Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
            return WidgetBodies.Title(s, "Clipboard", d);
        }
    }

    /// Stash: a real folder you can drop files into (they move in, like any folder), or, when made by
    /// Tidy desktop, a view of one kind of file on the Desktop (nothing is moved).
    static class Stash
    {
        public static FrameworkElement Make(WidgetWindow w, SkinStyle s, WidgetItem it)
        {
            if (string.IsNullOrEmpty(it.Path))
            {
                string group = it.Text;
                return WidgetBodies.FileList(w, s, group, () => Widgets.DesktopFiles().Where(f => Widgets.GroupOf(f) == group), Widgets.DesktopDir);
            }
            Directory.CreateDirectory(it.Path);
            var view = WidgetBodies.FileList(w, s, "Stash", () => Directory.EnumerateFileSystemEntries(it.Path).OrderBy(f => f), it.Path);
            w.AllowDrop = true;
            w.Drop += (_, e) =>
            {
                if (e.Data.GetData(DataFormats.FileDrop) is not string[] files) return;
                foreach (var f in files)
                {
                    try
                    {
                        var dest = System.IO.Path.Combine(it.Path, System.IO.Path.GetFileName(f));
                        if (System.IO.File.Exists(dest) || Directory.Exists(dest) || System.IO.Path.GetFullPath(f).TrimEnd('\\') == System.IO.Path.GetFullPath(it.Path).TrimEnd('\\')) continue;
                        if (Directory.Exists(f)) Directory.Move(f, dest); else System.IO.File.Move(f, dest);
                    }
                    catch (Exception ex) { MessageBox.Show("Couldn't move " + System.IO.Path.GetFileName(f) + ": " + ex.Message, "Stash"); }
                }
            };
            var open = WidgetBodies.Btn(s, "Open folder", () => Icons.Open(it.Path));
            open.HorizontalAlignment = HorizontalAlignment.Right;
            var d = new DockPanel(); DockPanel.SetDock(open, Dock.Bottom); d.Children.Add(open); d.Children.Add(view);
            return d;
        }
    }
}
