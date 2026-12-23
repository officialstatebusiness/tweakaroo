using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Tweakaroo
{
    public enum WidgetKind
    {
        DigitalClock, AnalogClock, Date, Calendar, WorldClock,
        Stopwatch, FocusTimer, Cpu, Memory, Disk,
        Battery, Network, Uptime, SysInfo, Notes,
        Todo, Launcher, DesktopBundle, DownloadsBundle, Radar,
        OnlineVideo, WebPage, Dictionary, Thesaurus, WordOfDay,
        Picture, VideoLoop, Gif, Character, Stash,
        Countdown, Quote, Dice, Moon, Clipboard,
        Screenshots, Palette, Calculator, Habits, Marquee,
        Chibi,
    }

    public enum WidgetForm { Small, Wide, Tall, Large, Giant }

    public static class WidgetInfo
    {
        public static string Name(WidgetKind k) => k switch
        {
            WidgetKind.DigitalClock => "Digital clock", WidgetKind.AnalogClock => "Dial clock", WidgetKind.Date => "Date", WidgetKind.Calendar => "Month",
            WidgetKind.WorldClock => "World clock", WidgetKind.Stopwatch => "Stopwatch", WidgetKind.FocusTimer => "Focus timer", WidgetKind.Cpu => "Processor",
            WidgetKind.Memory => "Memory", WidgetKind.Disk => "Disk space", WidgetKind.Battery => "Power", WidgetKind.Network => "Network",
            WidgetKind.Uptime => "Uptime", WidgetKind.SysInfo => "This PC", WidgetKind.Notes => "Notes", WidgetKind.Todo => "To-do",
            WidgetKind.Launcher => "App launcher", WidgetKind.DesktopBundle => "Desktop bundle", WidgetKind.DownloadsBundle => "Downloads bundle",
            WidgetKind.Radar => "Radar", WidgetKind.OnlineVideo => "Online video", WidgetKind.WebPage => "Web page", WidgetKind.Dictionary => "Dictionary",
            WidgetKind.Thesaurus => "Similar words", WidgetKind.WordOfDay => "Word of the day", WidgetKind.Picture => "Picture frame",
            WidgetKind.VideoLoop => "Video loop", WidgetKind.Gif => "GIF", WidgetKind.Character => "Desk buddy", WidgetKind.Stash => "Stash (acts as a folder)",
            WidgetKind.Countdown => "Countdown", WidgetKind.Quote => "Daily line", WidgetKind.Dice => "Dice & coin", WidgetKind.Moon => "Moon phase",
            WidgetKind.Clipboard => "Clipboard history", WidgetKind.Screenshots => "Screenshot shelf", WidgetKind.Palette => "Colour palette",
            WidgetKind.Calculator => "Calculator", WidgetKind.Habits => "Habit tracker", WidgetKind.Marquee => "Scrolling banner",
            WidgetKind.Chibi => "Dancing character", _ => k.ToString(),
        };

        public static Size Size(WidgetForm f) => f switch
        {
            WidgetForm.Wide => new Size(360, 170), WidgetForm.Tall => new Size(170, 360), WidgetForm.Large => new Size(360, 360),
            WidgetForm.Giant => new Size(560, 480), _ => new Size(170, 170),
        };
    }

    public class WidgetItem
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public WidgetKind Kind { get; set; }
        public WidgetForm Form { get; set; } = WidgetForm.Small;
        public double X { get; set; }
        public double Y { get; set; }
        public string Text { get; set; } = "";
        public string Path { get; set; } = "";
        public List<string> List { get; set; } = new();
        public List<bool> Done { get; set; } = new();
        public long Date { get; set; }
        public Dictionary<string, string> Data { get; set; } = new();
    }

    public class WidgetSave { public List<WidgetItem> Items { get; set; } = new(); public bool Hidden { get; set; } }

    public static class Widgets
    {
        public static WidgetSave Saved = Store.Load<WidgetSave>("widgets.json");
        static readonly Dictionary<Guid, WidgetWindow> open = new();
        public static event Action ListChanged;

        public static void Start()
        {
            AppState.Changed += () => { if (skinKey != SkinKey()) Refresh(); };
            skinKey = SkinKey();
            Refresh();
        }

        static string skinKey;
        static string SkinKey() => AppState.Fx.Skin + AppState.Fx.ColorA.Hex + AppState.Fx.ColorB.Hex;

        public static void Save() => Store.Save("widgets.json", Saved);

        /// Rebuilds every widget window (after a skin or theme change, or a change of form).
        public static void Refresh()
        {
            skinKey = SkinKey();
            foreach (var w in open.Values.ToList()) w.Close();
            open.Clear();
            if (Saved.Hidden) return;
            foreach (var it in Saved.Items) Open(it);
        }

        static void Open(WidgetItem it, bool pop = false)
        {
            var w = new WidgetWindow(it) { Pop = pop || Arranging };
            open[it.Id] = w;
            w.Show();
        }

        /// Brings every widget over the open windows for a few seconds, then back to the desktop.
        public static void Peek(double seconds = 5)
        {
            foreach (var w in open.Values) w.PopUp(seconds);
            EscapeKey.Push("widgets-peek", EndPeek);
            peekTimer?.Stop();
            peekTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seconds) };
            peekTimer.Tick += (_, _) => { peekTimer.Stop(); EscapeKey.Pop("widgets-peek"); };
            peekTimer.Start();
        }
        static DispatcherTimer peekTimer;

        static void EndPeek()
        {
            peekTimer?.Stop();
            EscapeKey.Pop("widgets-peek");
            if (!Arranging) foreach (var w in open.Values) w.EndPopUp();
        }

        /// Arrange mode: every widget stays over the open windows so you can drag them into place,
        /// until Escape, the X or the button ends it.
        public static bool Arranging { get; private set; }
        static CloseBadge arrangeBadge;

        public static void Arrange(bool on)
        {
            if (on == Arranging) return;
            Arranging = on;
            if (on)
            {
                if (Saved.Hidden) SetHidden(false);
                foreach (var w in open.Values) { w.PopUp(0); w.SetArrange(true); }
                EscapeKey.Push("arrange-widgets", () => Arrange(false));
                arrangeBadge = CloseBadge.Show(Screen.PrimaryScreen, "Done arranging widgets", () => Arrange(false));
            }
            else
            {
                EscapeKey.Pop("arrange-widgets");
                arrangeBadge?.Close(); arrangeBadge = null;
                foreach (var w in open.Values) { w.EndPopUp(); w.SetArrange(false); }
            }
            ListChanged?.Invoke();
        }

        /// Adds a dancing character (0-7: Mochi, Bolt, Pip, Boo, Nova, Hop, Rex, Zap) along the bottom of the screen.
        public static void AddCharacter(int who)
        {
            var wa = Screen.PrimaryScreen.WorkingArea;
            double dpi = 1;
            try { dpi = Screen.PrimaryScreen.Bounds.Width / SystemParameters.PrimaryScreenWidth; } catch { }
            int n = Saved.Items.Count(i => i.Kind == WidgetKind.Chibi);
            var it = new WidgetItem { Kind = WidgetKind.Chibi, Form = WidgetForm.Small, X = wa.Left / dpi + 40 + (n % 9) * 150, Y = wa.Bottom / dpi - 190 - (n / 9) * 170 };
            it.Data["who"] = who.ToString();
            it.Data["dance"] = Chibi.Mix.ToString();
            Saved.Items.Add(it);
            Saved.Hidden = false;
            Save();
            Open(it, pop: true);
            ListChanged?.Invoke();
        }

        public static void RemoveCharacters()
        {
            foreach (var it in Saved.Items.Where(i => i.Kind == WidgetKind.Chibi).ToList())
            {
                Saved.Items.Remove(it);
                if (open.Remove(it.Id, out var w)) w.Close();
            }
            Save();
            ListChanged?.Invoke();
        }

        public static void Add(WidgetKind k, WidgetForm f)
        {
            var wa = Screen.PrimaryScreen.WorkingArea;
            var sz = WidgetInfo.Size(f);
            // First free spot on a grid across the top-left of the screen.
            double gx = 40, gy = 40;
            for (int i = 0; i < 60; i++)
            {
                double x = 40 + (i % 6) * 190, y = 40 + (i / 6) * 190;
                if (!Saved.Items.Any(o => Math.Abs(o.X - x) < 100 && Math.Abs(o.Y - y) < 100)) { gx = x; gy = y; break; }
            }
            var it = new WidgetItem { Kind = k, Form = f, X = gx, Y = gy };
            if (k == WidgetKind.Stash) it.Path = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Tweakaroo Stash", it.Id.ToString("N").Substring(0, 6));
            if (k == WidgetKind.Countdown) it.Date = DateTime.Today.AddDays(30).Ticks;
            Saved.Items.Add(it);
            Saved.Hidden = false;
            Save();
            Open(it, pop: true);
            ListChanged?.Invoke();
        }

        public static void Remove(WidgetItem it)
        {
            Saved.Items.Remove(it);
            if (open.Remove(it.Id, out var w)) w.Close();
            Save();
            ListChanged?.Invoke();
        }

        public static void Reopen(WidgetItem it)
        {
            if (open.Remove(it.Id, out var w)) w.Close();
            Save();
            Open(it);
        }

        public static void SetHidden(bool h) { Saved.Hidden = h; Save(); Refresh(); ListChanged?.Invoke(); }

        public static void RemoveAll() { Saved.Items.Clear(); Save(); Refresh(); ListChanged?.Invoke(); }

        // ---- Tidy desktop: one stash per kind of file, nothing is moved ----

        public static readonly string DesktopDir = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);

        public static string GroupOf(string path)
        {
            if (Directory.Exists(path)) return "Folders";
            var ext = System.IO.Path.GetExtension(path).ToLowerInvariant();
            if (new[] { ".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".heic", ".tif", ".tiff", ".svg" }.Contains(ext)) return "Pictures";
            if (new[] { ".mp4", ".mov", ".mkv", ".avi", ".mp3", ".wav", ".flac", ".m4a", ".ogg", ".webm" }.Contains(ext)) return "Media";
            if (new[] { ".exe", ".lnk", ".url", ".msi", ".bat", ".cmd" }.Contains(ext)) return "Apps";
            if (new[] { ".zip", ".7z", ".rar", ".tar", ".gz", ".iso" }.Contains(ext)) return "Archives";
            if (new[] { ".pdf", ".doc", ".docx", ".txt", ".rtf", ".md", ".xls", ".xlsx", ".csv", ".ppt", ".pptx", ".odt" }.Contains(ext)) return "Documents";
            return "Other";
        }

        public static IEnumerable<string> DesktopFiles()
        {
            var dirs = new[] { DesktopDir, Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory) };
            foreach (var d in dirs.Distinct().Where(Directory.Exists))
                foreach (var f in Directory.EnumerateFileSystemEntries(d))
                {
                    var name = System.IO.Path.GetFileName(f);
                    if (name.StartsWith(".") || name.Equals("desktop.ini", StringComparison.OrdinalIgnoreCase)) continue;
                    yield return f;
                }
        }

        public static void TidyDesktop()
        {
            Saved.Items.RemoveAll(i => i.Kind == WidgetKind.Stash && string.IsNullOrEmpty(i.Path) && !string.IsNullOrEmpty(i.Text));
            var groups = DesktopFiles().GroupBy(GroupOf).Select(g => g.Key).OrderBy(g => g).ToList();
            var wa = Screen.PrimaryScreen.WorkingArea;
            double dpi = 1;
            try { dpi = Screen.PrimaryScreen.Bounds.Width / SystemParameters.PrimaryScreenWidth; } catch { }
            var size = WidgetInfo.Size(WidgetForm.Small);
            double right = wa.Right / dpi - 20, topY = wa.Top / dpi + 20, h = wa.Height / dpi - 40;
            int col = 0, row = 0;
            foreach (var g in groups)
            {
                Saved.Items.Add(new WidgetItem { Kind = WidgetKind.Stash, Form = WidgetForm.Small, Text = g, X = right - size.Width - col * (size.Width + 14), Y = topY + row * (size.Height + 14) });
                row++;
                if ((row + 1) * (size.Height + 14) > h) { row = 0; col++; }
            }
            Saved.Hidden = false;
            Save();
            Refresh();
            Peek();
            ListChanged?.Invoke();
        }
    }

    /// One widget on the desktop. Drag it anywhere; right-click for its form, settings or to remove it.
    public class WidgetWindow : Window
    {
        public readonly WidgetItem Item;
        readonly SkinStyle s = SkinStyle.Current;
        readonly List<Action> ticks = new();
        /// One clock for every widget, running only while some widget needs it.
        static readonly DispatcherTimer timer = new(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(1) };
        static readonly HashSet<WidgetWindow> ticking = new();
        static WidgetWindow()
        {
            timer.Tick += (_, _) =>
            {
                if (Guard.Paused) return;   // a full-screen game is in front
                foreach (var w in ticking.ToArray()) foreach (var t in w.ticks) t();
            };
        }

        public WidgetWindow(WidgetItem it)
        {
            Item = it;
            var sz = WidgetInfo.Size(it.Form);
            // Web widgets host a browser window, which can't live inside a see-through window.
            bool web = it.Kind == WidgetKind.WebPage || it.Kind == WidgetKind.OnlineVideo;
            WindowStyle = WindowStyle.None; AllowsTransparency = !web; Background = web ? s.Back : Brushes.Transparent; ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = false; ShowActivated = false; Width = sz.Width; Height = sz.Height; Left = it.X; Top = it.Y; Title = WidgetInfo.Name(it.Kind);
            FrameworkElement body;
            if (it.Kind == WidgetKind.Chibi) body = new ChibiView(it);   // characters stand on the desktop, no card
            else
            {
                try { body = WidgetBodies.Build(this, it, s); }
                catch (Exception e) { body = s.Label("This widget could not start: " + e.Message, 11, true); }
                body = s.Card(body, new Thickness(12));
            }
            // In arrange mode every widget gets an X to remove it (hidden while recording).
            var x = new Button
            {
                Content = "✕", Width = 26, Height = 26, Padding = new Thickness(0), FontWeight = FontWeights.Bold, Foreground = Brushes.White,
                Background = new SolidColorBrush(Color.FromArgb(220, 210, 40, 70)), BorderBrush = Brushes.White, Cursor = Cursors.Hand,
                HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(2), ToolTip = "Remove this widget",
                Visibility = Visibility.Collapsed,
            };
            x.Click += (_, _) => Widgets.Remove(Item);
            removeX = x;
            var root = new Grid();
            root.Children.Add(body);
            root.Children.Add(x);
            Content = root;
            Action rec = () => SetArrange(Widgets.Arranging);
            Recording.Changed += rec;
            Closed += (_, _) => Recording.Changed -= rec;
            SetArrange(Widgets.Arranging);
            ContextMenu = Menu();
            MouseLeftButtonDown += (_, e) =>
            {
                if (e.OriginalSource is TextBox || e.ButtonState != MouseButtonState.Pressed) return;
                try { DragMove(); } catch { }
                Item.X = Left; Item.Y = Top; Widgets.Save();
                SendBack();
            };
            SourceInitialized += (_, _) => { Native.MakeToolWindow(this, false); if (Pop) PopUp(Widgets.Arranging ? 0 : 4); else SendBack(); };
            Deactivated += (_, _) => { if (popTimer == null) SendBack(); };
            Closed += (_, _) => { ticking.Remove(this); if (ticking.Count == 0) timer.Stop(); Cleanup?.Invoke(); };
        }

        public event Action Cleanup;
        Button removeX;

        public void SetArrange(bool on) => removeX.Visibility = on && !Recording.On ? Visibility.Visible : Visibility.Collapsed;

        /// Runs once a second while the widget is open.
        public void EverySecond(Action a)
        {
            ticks.Add(a);
            a();
            ticking.Add(this);
            if (!timer.IsEnabled) timer.Start();
        }

        /// New widgets show over the open windows for a moment so you can see where they went.
        public bool Pop;
        DispatcherTimer popTimer;

        /// Over the open windows for a while (0 = until EndPopUp).
        public void PopUp(double seconds)
        {
            popTimer?.Stop();
            Native.SetWindowPos(Native.Handle(this), Native.HWND_TOPMOST, 0, 0, 0, 0, Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE | Native.SWP_SHOWWINDOW);
            popTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seconds > 0 ? seconds : 1e6) };
            popTimer.Tick += (_, _) => EndPopUp();
            popTimer.Start();
        }

        public void EndPopUp()
        {
            popTimer?.Stop(); popTimer = null;
            Native.SetWindowPos(Native.Handle(this), Native.HWND_NOTOPMOST, 0, 0, 0, 0, Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE);
            SendBack();
        }

        void SendBack() => Native.SetWindowPos(Native.Handle(this), Native.HWND_BOTTOM, 0, 0, 0, 0, Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE);

        ContextMenu Menu()
        {
            var cm = new ContextMenu();
            var form = new MenuItem { Header = "Form" };
            foreach (WidgetForm f in Enum.GetValues(typeof(WidgetForm)))
            {
                var mi = new MenuItem { Header = f.ToString(), IsCheckable = true, IsChecked = f == Item.Form };
                mi.Click += (_, _) => { Item.Form = f; Widgets.Reopen(Item); };
                form.Items.Add(mi);
            }
            cm.Items.Add(form);
            if (Item.Kind == WidgetKind.Chibi)
            {
                var who = new MenuItem { Header = "Character" };
                for (int i = 0; i < Chibi.Names.Length; i++)
                {
                    int k = i;
                    var mi = new MenuItem { Header = $"{Chibi.Names[i]} ({Chibi.Blurbs[i]})", IsCheckable = true, IsChecked = ChibiView.Who(Item) == i };
                    mi.Click += (_, _) => { Item.Data["who"] = k.ToString(); Widgets.Reopen(Item); };
                    who.Items.Add(mi);
                }
                cm.Items.Add(who);
                var dance = new MenuItem { Header = "Dance" };
                for (int i = -1; i < Chibi.Dances.Length; i++)
                {
                    int k = i;
                    var mi = new MenuItem { Header = i < 0 ? "Mix them up" : Chibi.Dances[i], IsCheckable = true, IsChecked = ChibiView.Dance(Item) == i };
                    mi.Click += (_, _) => { Item.Data["dance"] = k.ToString(); Widgets.Save(); };
                    dance.Items.Add(mi);
                }
                cm.Items.Add(dance);
                var rmAll = new MenuItem { Header = "Remove all characters" };
                rmAll.Click += (_, _) => Widgets.RemoveCharacters();
                cm.Items.Add(rmAll);
            }
            var set = new MenuItem { Header = "Settings…" };
            set.Click += (_, _) => { if (WidgetBodies.Configure(Item)) Widgets.Reopen(Item); };
            if (Item.Kind != WidgetKind.Chibi) cm.Items.Add(set);
            var rm = new MenuItem { Header = Item.Kind == WidgetKind.Chibi ? "Remove " + Chibi.Names[ChibiView.Who(Item)] : "Remove widget" };
            rm.Click += (_, _) => Widgets.Remove(Item);
            cm.Items.Add(rm);
            return cm;
        }
    }

    /// Small text prompt used by widget settings.
    public static class Ask
    {
        public static string Text(string title, string prompt, string value, bool multiline = false)
        {
            var box = new TextBox { Text = value ?? "", Margin = new Thickness(0, 8, 0, 8), AcceptsReturn = multiline, MinHeight = multiline ? 120 : 0, TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap };
            var ok = new Button { Content = "OK", IsDefault = true, Width = 80 };
            var cancel = new Button { Content = "Cancel", IsCancel = true, Width = 80, Margin = new Thickness(8, 0, 0, 0) };   // Escape = Cancel
            var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            buttons.Children.Add(ok); buttons.Children.Add(cancel);
            var panel = new StackPanel { Margin = new Thickness(16) };
            panel.Children.Add(new TextBlock { Text = prompt, TextWrapping = TextWrapping.Wrap });
            panel.Children.Add(box);
            panel.Children.Add(buttons);
            var w = new Window { Title = title, Content = panel, Width = 420, SizeToContent = SizeToContent.Height, WindowStartupLocation = WindowStartupLocation.CenterScreen, ResizeMode = ResizeMode.NoResize, Topmost = true };
            string result = null;
            ok.Click += (_, _) => { result = box.Text; w.Close(); };
            w.Loaded += (_, _) => { box.Focus(); box.SelectAll(); };
            w.ShowDialog();
            return result;
        }

        /// A yes/no question. Escape, Cancel or the window's X all mean no.
        public static bool Confirm(string question, string yes = "Yes")
        {
            var ok = new Button { Content = yes, IsDefault = true, MinWidth = 90, Padding = new Thickness(10, 3, 10, 3) };
            var cancel = new Button { Content = "Cancel", IsCancel = true, MinWidth = 90, Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(8, 0, 0, 0) };
            var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 14, 0, 0) };
            buttons.Children.Add(ok); buttons.Children.Add(cancel);
            var panel = new StackPanel { Margin = new Thickness(18) };
            panel.Children.Add(new TextBlock { Text = question, TextWrapping = TextWrapping.Wrap });
            panel.Children.Add(buttons);
            var w = new Window { Title = "Tweakaroo", Content = panel, Width = 440, SizeToContent = SizeToContent.Height, WindowStartupLocation = WindowStartupLocation.CenterScreen, ResizeMode = ResizeMode.NoResize, Topmost = true };
            bool result = false;
            ok.Click += (_, _) => { result = true; w.Close(); };
            w.ShowDialog();
            return result;
        }

        public static string File(string filter)
        {
            var d = new Microsoft.Win32.OpenFileDialog { Filter = filter };
            return d.ShowDialog() == true ? d.FileName : null;
        }
    }

    public static class Icons
    {
        static readonly Dictionary<string, ImageSource> cache = new();
        public static ImageSource For(string path)
        {
            if (cache.TryGetValue(path, out var img)) return img;
            try { img = FileIcons.Get(path); } catch { }
            cache[path] = img;
            return img;
        }

        public static void Open(string path)
        {
            try { Process.Start(new ProcessStartInfo(path) { UseShellExecute = true }); } catch { }
        }
    }
}
