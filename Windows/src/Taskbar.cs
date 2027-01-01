using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

namespace Tweakaroo
{
    /// Tweakaroo's own themed taskbar. It registers as a desktop toolbar (the same mechanism any
    /// docked toolbar uses), so maximised windows stop at its edge. Hide the stock taskbar in Takeover
    /// for the full look.
    public class Taskbar : Window
    {
        public static Taskbar Instance;
        const int BarHeight = 40;
        readonly StackPanel apps = new() { Orientation = Orientation.Horizontal };
        readonly TextBlock clock = new(), stats = new();
        readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(1) };
        bool registered;
        IntPtr bar;             // kept, because a closed window can no longer be asked for its handle
        uint callbackMsg;
        BarStyle style;
        SkinStyle s;
        Brush activeBrush;

        public PxRect PixelRect
        {
            get { Native.GetWindowRect(Native.Handle(this), out var r); return new PxRect(r.Left, r.Top, r.W, r.H); }
        }

        public static void Start()
        {
            AppState.Changed += Sync;
            Sync();
        }

        public static void Sync()
        {
            var fx = AppState.Fx;
            var want = fx.Master ? fx.Shell.Bar : BarStyle.Off;
            if (Instance != null && (want == BarStyle.Off || want != Instance.style || Instance.top != fx.Shell.BarOnTop || Instance.skinFor != fx.Skin || !Instance.colourFor.Equals(fx.ColorA)))
            {
                Instance.Close();
                Instance = null;
            }
            if (want != BarStyle.Off && Instance == null) { Instance = new Taskbar(want); Instance.Show(); }
        }

        readonly bool top;
        readonly Skin skinFor;
        readonly RGB colourFor;

        Taskbar(BarStyle st)
        {
            style = st;
            top = AppState.Fx.Shell.BarOnTop;
            skinFor = AppState.Fx.Skin;
            colourFor = AppState.Fx.ColorA;
            s = SkinStyle.For(BarSkin(st), AppState.Fx.ColorA, AppState.Fx.ColorB);
            WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize; ShowInTaskbar = false; Topmost = true; Title = "Tweakaroo bar";
            Background = s.Back;
            activeBrush = new SolidColorBrush(s.AccentColor) { Opacity = s.Bevel ? 0.25 : 0.35 };
            activeBrush.Freeze();
            Content = Build();
            SourceInitialized += (_, _) => { Native.MakeToolWindow(this, true); Register(); };
            Closed += (_, _) => { timer.Stop(); Unregister(); };
            timer.Tick += (_, _) => Refresh();
            timer.Start();
            Refresh();
        }

        static Skin BarSkin(BarStyle b) => b switch
        {
            BarStyle.RetroPC => Skin.RetroPC,
            BarStyle.TerminalStrip => Skin.Phosphor,
            BarStyle.Y2KHud => Skin.Y2K,
            BarStyle.HiveConsole => Skin.Hive,
            BarStyle.TacticalBar => Skin.Tactical,
            _ => Skin.Glass,
        };

        UIElement Build()
        {
            var dock = new DockPanel { LastChildFill = true };
            var edge = new Border { BorderBrush = s.Bevel ? Brushes.White : s.Accent, BorderThickness = top ? new Thickness(0, 0, 0, 2) : new Thickness(0, 2, 0, 0) };
            edge.Child = dock;

            var menu = new Button
            {
                Content = MenuLabel(), Padding = new Thickness(12, 2, 12, 2), Margin = new Thickness(4),
                Foreground = s.Bevel ? Brushes.Black : s.Text, Background = s.Bevel ? s.Back : new SolidColorBrush(s.AccentColor) { Opacity = 0.18 },
                BorderBrush = s.Edge, FontFamily = s.Font, FontWeight = FontWeights.Bold, Cursor = Cursors.Hand,
            };
            menu.Click += (_, _) => ShowMenu(menu);
            DockPanel.SetDock(menu, Dock.Left);
            dock.Children.Add(menu);

            var right = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(8, 0, 10, 0), VerticalAlignment = VerticalAlignment.Center };
            foreach (var tb in new[] { stats, clock })
            {
                tb.Foreground = s.Text; tb.FontFamily = style == BarStyle.StatusPanel ? s.Mono : s.Font; tb.FontSize = 13; tb.Margin = new Thickness(10, 0, 0, 0);
                tb.VerticalAlignment = VerticalAlignment.Center;
                right.Children.Add(tb);
            }
            DockPanel.SetDock(right, Dock.Right);
            dock.Children.Add(right);

            var scroll = new ScrollViewer { HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled, Content = apps };
            dock.Children.Add(scroll);
            return edge;
        }

        string MenuLabel() => style switch
        {
            BarStyle.RetroPC => "▦ Programs",
            BarStyle.StatusPanel => "◉ apps",
            BarStyle.TerminalStrip => "> MENU_",
            BarStyle.Y2KHud => "◆ MENU",
            BarStyle.HiveConsole => "⬢ HIVE",
            BarStyle.TacticalBar => "[ OPS ]",
            _ => "Menu",
        };

        void ShowMenu(UIElement anchor)
        {
            var cm = new ContextMenu { PlacementTarget = anchor, Placement = top ? PlacementMode.Bottom : PlacementMode.Top };
            void Item(string label, Action a) { var mi = new MenuItem { Header = s.T(label) }; mi.Click += (_, _) => a(); cm.Items.Add(mi); }
            Item("Tweakaroo panel", () => App.ShowPanel());
            cm.Items.Add(new Separator());
            foreach (var path in Pins.Load())
                Item(Path.GetFileNameWithoutExtension(path), () => Launch(path));
            Item("Add a program…", () =>
            {
                var dlg = new Microsoft.Win32.OpenFileDialog { Filter = "Programs and shortcuts|*.exe;*.lnk;*.url|All files|*.*" };
                if (dlg.ShowDialog() == true) { var l = Pins.Load(); l.Add(dlg.FileName); Pins.Save(l); }
            });
            cm.Items.Add(new Separator());
            Item("File Explorer", () => Launch("explorer.exe"));
            Item("Settings", () => Launch("ms-settings:"));
            Item("Hide this bar", () => AppState.Update(f => f.Shell.Bar = BarStyle.Off));
            cm.IsOpen = true;
        }

        public static void Launch(string path)
        {
            try { Process.Start(new ProcessStartInfo(path) { UseShellExecute = true }); } catch { }
        }

        readonly Dictionary<IntPtr, Button> buttons = new();

        void Refresh()
        {
            if (Guard.Paused) return;   // a full-screen game is in front: nobody sees the bar
            var now = DateTime.Now;
            clock.Text = style switch
            {
                BarStyle.TerminalStrip => s.T(now.ToString("HH:mm:ss")),
                BarStyle.TacticalBar => now.ToString("HHmm") + "H  " + now.ToString("dd MMM").ToUpperInvariant(),
                BarStyle.StatusPanel => now.ToString("ddd HH:mm"),
                _ => now.ToString("t"),
            };
            var (mem, _) = Sys.Memory;
            stats.Text = style == BarStyle.RetroPC ? "" : s.T($"CPU {Sys.Cpu * 100:0}%  MEM {mem * 100:0}%");

            var list = Native.AppWindows();
            var front = Native.GetForegroundWindow();
            foreach (var gone in buttons.Keys.Except(list).ToList()) { apps.Children.Remove(buttons[gone]); buttons.Remove(gone); }
            foreach (var h in list)
            {
                if (!buttons.TryGetValue(h, out var b))
                {
                    b = new Button
                    {
                        Margin = new Thickness(3, 5, 3, 5), Padding = new Thickness(10, 0, 10, 0), MaxWidth = 190, MinWidth = 90,
                        FontFamily = s.Font, FontSize = 12, Cursor = Cursors.Hand, HorizontalContentAlignment = HorizontalAlignment.Left,
                        BorderBrush = s.Edge, BorderThickness = new Thickness(1),
                    };
                    var hh = h;
                    b.Click += (_, _) =>
                    {
                        if (hh == Native.GetForegroundWindow()) Native.ShowWindow(hh, 6 /*minimise*/);
                        else Native.Activate(hh);
                    };
                    buttons[h] = b;
                    apps.Children.Add(b);
                }
                // Only touch a button when its title or highlight actually changed.
                var title = Native.Title(h);
                bool active = h == front;
                if (b.Tag is not (string t, bool a) || t != title || a != active)
                {
                    b.Tag = (title, active);
                    if (b.Content is TextBlock tb) tb.Text = s.T(title);
                    else b.Content = new TextBlock { Text = s.T(title), TextTrimming = TextTrimming.CharacterEllipsis };
                    b.Foreground = s.Bevel ? Brushes.Black : s.Text;
                    b.Background = active ? activeBrush : (s.Bevel ? s.Back : Brushes.Transparent);
                    b.ToolTip = title;
                }
            }
        }

        // ---- desktop toolbar registration ----

        void Register()
        {
            var h = bar = Native.Handle(this);
            callbackMsg = RegisterWindowMessage("TweakarooBar");
            var d = new Native.APPBARDATA { cbSize = Marshal.SizeOf<Native.APPBARDATA>(), hWnd = h, uCallbackMessage = callbackMsg };
            Native.SHAppBarMessage(0 /*ABM_NEW*/, ref d);
            registered = true;
            HwndSource.FromHwnd(h).AddHook(WndProc);
            Place();
        }

        void Place()
        {
            var h = Native.Handle(this);
            var scr = Screen.PrimaryScreen.Bounds;
            double dpi = VisualTreeHelper.GetDpi(this).DpiScaleY;
            int px = (int)(BarHeight * dpi);
            var d = new Native.APPBARDATA { cbSize = Marshal.SizeOf<Native.APPBARDATA>(), hWnd = h, uEdge = top ? 1u : 3u };
            d.rc = new Native.RECT { Left = scr.Left, Right = scr.Right, Top = top ? scr.Top : scr.Bottom - px, Bottom = top ? scr.Top + px : scr.Bottom };
            Native.SHAppBarMessage(3 /*ABM_QUERYPOS*/, ref d);
            if (top) d.rc.Bottom = d.rc.Top + px; else d.rc.Top = d.rc.Bottom - px;
            Native.SHAppBarMessage(2 /*ABM_SETPOS*/, ref d);
            Native.SetWindowPos(h, Native.HWND_TOPMOST, d.rc.Left, d.rc.Top, d.rc.W, d.rc.H, Native.SWP_NOACTIVATE | Native.SWP_SHOWWINDOW);
        }

        void Unregister()
        {
            if (!registered) return;
            registered = false;
            var d = new Native.APPBARDATA { cbSize = Marshal.SizeOf<Native.APPBARDATA>(), hWnd = bar };
            Native.SHAppBarMessage(1 /*ABM_REMOVE*/, ref d);
        }

        IntPtr WndProc(IntPtr hwnd, int msg, IntPtr w, IntPtr l, ref bool handled)
        {
            if (msg == callbackMsg && w.ToInt32() == 1 /*ABN_POSCHANGED*/) Place();
            // A full-screen app or game came to the front: step out of its way until it leaves.
            if (msg == callbackMsg && w.ToInt32() == 2 /*ABN_FULLSCREENAPP*/)
                Native.SetWindowPos(hwnd, l != IntPtr.Zero ? Native.HWND_BOTTOM : Native.HWND_TOPMOST, 0, 0, 0, 0, Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE);
            return IntPtr.Zero;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
    }

    /// Programs pinned to the bar menu and the launcher widget.
    public static class Pins
    {
        public static List<string> Load() => Store.Load<List<string>>("pins.json");
        public static void Save(List<string> l) => Store.Save("pins.json", l);
    }
}
