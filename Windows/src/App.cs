using System;
using System.Linq;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;

namespace Tweakaroo
{
    public static class App
    {
        static Application app;
        static TweakPanel panel;
        static TrayIcon tray;
        static HwndSource hotkeyWindow;
        static Mutex single;
        static EventWaitHandle showSignal;

        [STAThread]
        public static int Main(string[] args)
        {
            if (args.Contains("--kristal-test"))
            {
                // Runs Kristal Command's checks against a throwaway folder (exit code = failures).
                AttachConsole(-1);
                return Kristal.KChecks.Run(Console.WriteLine, new Kristal.KUserGuard()).GetAwaiter().GetResult();
            }
            if (args.Contains("--border-selftest"))
            {
                AttachConsole(-1);
                int code = 1;
                var test = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                test.Startup += (_, _) => FrontBorder.SelfTest(Console.WriteLine, c => { code = c; test.Shutdown(); });
                test.Run();
                return code;
            }
            int smoke = Array.IndexOf(args, "--smoke-test");
            if (smoke >= 0)
            {
                // Starts the app with throwaway settings, checks it, takes pictures and quits (see SmokeTest.cs).
                if (smoke + 1 >= args.Length) return 2;
                AttachConsole(-1);
                SmokeTest.Prepare(args[smoke + 1]);
                int failed = 1;
                app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                app.DispatcherUnhandledException += (_, e) => { e.Handled = true; Log(e.Exception); };
                app.Startup += async (_, _) =>
                {
                    try { Start(false); } catch (Exception e) { Log(e); }
                    failed = await SmokeTest.Run();
                    Quit();
                };
                app.Run();
                return failed;
            }
            single = new Mutex(true, "Tweakaroo.SingleInstance", out bool first);
            showSignal = new EventWaitHandle(false, EventResetMode.AutoReset, "Tweakaroo.ShowPanel");
            if (!first) { showSignal.Set(); return 0; }   // already running: bring its window up instead

            app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            app.DispatcherUnhandledException += (_, e) => { e.Handled = true; Log(e.Exception); };
            AppDomain.CurrentDomain.UnhandledException += (_, e) => { try { SystemTweaks.RestoreTakeover(); } catch { } };
            app.Startup += (_, _) =>
            {
                // Adults only: nothing starts until the 18-or-older box has been ticked once on this PC.
                if (!TweakPanel.M.AgeConfirmed)
                {
                    if (!AgeGate.Ask()) { app.Shutdown(); return; }
                    TweakPanel.M.AgeConfirmed = true;
                    TweakPanel.SaveMisc();
                }
                Start(args.Contains("--background"));
            };
            return app.Run();
        }

        static void Start(bool background)
        {
            Tray();
            // Kristal's reminders need its scheduler running, so once Kristal
            // has been used on this PC it starts quietly a little after launch.
            if (System.IO.File.Exists(System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Tweakaroo", "Kristal", "kristal.db")))
            {
                var later = new DispatcherTimer { Interval = TimeSpan.FromSeconds(20) };
                later.Tick += (_, _) => { later.Stop(); try { Kristal.KristalHub.Start(); } catch (Exception e) { Log(e); } };
                later.Start();
            }
            Hotkey();
            if (showSignal != null)
                new Thread(() => { while (showSignal.WaitOne()) app.Dispatcher.BeginInvoke(new Action(ShowPanel)); }) { IsBackground = true }.Start();

            // Takeover choices are re-applied each time, and undone when Tweakaroo quits.
            if (TweakPanel.M.HideTaskbar) SystemTweaks.TaskbarHidden = true;
            if (TweakPanel.M.HideIcons) SystemTweaks.IconsHidden = true;

            Guard.Start();
            Ticker.Sync();
            DesktopLayer.Start();
            Overlay.Start();
            FrontBorder.Start();
            Taskbar.Start();
            Widgets.Start();
            Studio.Start();

            if (AppState.Fx.Apps.BootSplash && !background) BootSplash.Play(AppState.Fx.Shell.Boot);
            if (!background) ShowPanel();
        }

        static Action balloonClick;

        // Kristal Command's reminders go through the notification-area icon.
        public static void Notify(string title, string text, Action click)
        {
            balloonClick = click;
            tray?.Balloon(title, text);
        }

        public static void ShowPanel()
        {
            if (panel == null)
            {
                panel = new TweakPanel();
                panel.Closed += (_, _) => panel = null;
                panel.Show();
            }
            if (panel.WindowState == WindowState.Minimized) panel.WindowState = WindowState.Normal;
            panel.Activate();
        }

        public static void Quit()
        {
            try { DesktopLayer.Stop(); } catch { }
            try { if (Widgets.Arranging) Widgets.Arrange(false); } catch { }
            try { Studio.Shutdown(); } catch { }
            try { Taskbar.Instance?.Close(); } catch { }
            try { SystemTweaks.RestoreTakeover(); } catch { }
            try { Store.Save("widgets.json", Widgets.Saved); Store.Save("fx.json", AppState.Fx); } catch { }
            tray?.Dispose();
            app.Shutdown();
        }

        static void Tray()
        {
            tray = new TrayIcon("Tweakaroo") { LeftClick = ShowPanel, BalloonClick = () => balloonClick?.Invoke() };
            // The menu is built when it opens, so it always shows the current state.
            tray.Menu = () =>
            {
                var m = new ContextMenu();
                MenuItem Item(string h, Action a) { var mi = new MenuItem { Header = h }; mi.Click += (_, _) => a(); return mi; }
                m.Items.Add(Item("Open Tweakaroo", ShowPanel));
                m.Items.Add(Item("Kristal Command", () => Kristal.KristalWindow.Open()));
                var fx = Item("Effects on", () => AppState.Update(f => f.Master = !f.Master));
                fx.IsCheckable = true; fx.IsChecked = AppState.Fx.Master;
                m.Items.Add(fx);
                var themes = new MenuItem { Header = "Themes" };
                foreach (var t in Theme.All) themes.Items.Add(Item(t.Name, () => AppState.Apply(t)));
                m.Items.Add(themes);
                m.Items.Add(new Separator());
                m.Items.Add(Item("Quit Tweakaroo", Quit));
                return m;
            };
        }

        /// Ctrl+Alt+T turns every effect on or off.
        static void Hotkey()
        {
            hotkeyWindow = new HwndSource(new HwndSourceParameters("TweakarooHotkey") { Width = 0, Height = 0, WindowStyle = 0 });
            Native.RegisterHotKey(hotkeyWindow.Handle, 1, 0x0002 | 0x0001 | 0x4000, 0x54);
            hotkeyWindow.AddHook((IntPtr h, int msg, IntPtr w, IntPtr l, ref bool handled) =>
            {
                if (msg == 0x0312 && w.ToInt32() == 1) { AppState.Update(f => f.Master = !f.Master); handled = true; }
                return IntPtr.Zero;
            });
        }

        [System.Runtime.InteropServices.DllImport("kernel32.dll")] static extern bool AttachConsole(int pid);

        internal static void Log(Exception e)
        {
            try
            {
                System.IO.Directory.CreateDirectory(Store.Dir);
                System.IO.File.AppendAllText(System.IO.Path.Combine(Store.Dir, "errors.log"), $"{DateTime.Now:u} {e}\n\n");
            }
            catch { }
        }
    }

    /// A short splash in the chosen boot style when Tweakaroo starts.
    public static class BootSplash
    {
        public static void Play(BootStyle style)
        {
            var fx = AppState.Fx;
            var s = SkinStyle.Current;
            string[] lines = style switch
            {
                BootStyle.SelfTest => new[] { "Tweakaroo Setup Utility  v2.0", "", "Memory test ........ 65536K OK", "Detecting effects engine ... found", "Detecting widgets .......... found", "Keyboard ........... OK", "", "Starting Tweakaroo..." },
                BootStyle.BootLog => new[] { "[  OK  ] Loaded theme " + fx.Theme, "[  OK  ] Started effects engine", "[  OK  ] Started desktop layer", "[  OK  ] Reached target: widgets", "[  OK  ] Reached target: studio", "[  OK  ] Tweakaroo is ready" },
                BootStyle.TerminalLinkUp => new[] { "> INITIATING LINK...", "> HANDSHAKE ........ OK", "> DECRYPTING SKIN DATA", "> ACCESS GRANTED", "> WELCOME, OPERATOR" },
                BootStyle.MissionBriefing => new[] { "MISSION: CUSTOMISE THE DESKTOP", "THEATRE: LOCAL MACHINE", "ASSETS: EFFECTS, WIDGETS, STUDIO", "STATUS: GREEN", "PROCEED" },
                BootStyle.HiveSignal => new[] { "signal detected", "the hive stirs", "cells awakening ·  ·  ·", "the hive is with you" },
                _ => new[] { "TWEAKAROO" },
            };
            var text = new TextBlock
            {
                FontFamily = style == BootStyle.LogoFlash ? new FontFamily("Segoe UI Black") : new FontFamily("Consolas"),
                FontSize = style == BootStyle.LogoFlash ? 64 : 18, Foreground = new SolidColorBrush(style == BootStyle.SelfTest ? Color.FromRgb(200, 200, 200) : fx.ColorA.C()),
                HorizontalAlignment = style == BootStyle.LogoFlash ? HorizontalAlignment.Center : HorizontalAlignment.Left,
                VerticalAlignment = style == BootStyle.LogoFlash ? VerticalAlignment.Center : VerticalAlignment.Top, Margin = new Thickness(36),
                Effect = new DropShadowEffect { Color = fx.ColorA.C(), BlurRadius = 18, ShadowDepth = 0 },
            };
            var bg = style == BootStyle.SelfTest ? new SolidColorBrush(Color.FromRgb(0, 0, 160)) : (Brush)new SolidColorBrush(Color.FromRgb(4, 6, 10));
            var w = new Window
            {
                WindowStyle = WindowStyle.None, AllowsTransparency = true, Background = Brushes.Transparent, Topmost = true, ShowInTaskbar = false,
                Width = 680, Height = 380, WindowStartupLocation = WindowStartupLocation.CenterScreen, ShowActivated = false,
                Content = new Border { Background = bg, CornerRadius = new CornerRadius(style == BootStyle.SelfTest ? 0 : 16), BorderBrush = new SolidColorBrush(fx.ColorA.C(0.6)), BorderThickness = new Thickness(1), Child = text },
            };
            int i = 0;
            var t = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(style == BootStyle.LogoFlash ? 900 : 230) };
            t.Tick += (_, _) =>
            {
                if (i < lines.Length) { text.Text += (i == 0 ? "" : "\n") + lines[i]; i++; return; }
                t.Stop();
                var fade = new DoubleAnimation(1, 0, TimeSpan.FromMilliseconds(450));
                fade.Completed += (_, _) => w.Close();
                w.BeginAnimation(UIElement.OpacityProperty, fade);
            };
            void Dismiss() { t.Stop(); EscapeKey.Pop("splash"); if (w.IsVisible) w.Close(); }
            w.MouseLeftButtonUp += (_, _) => Dismiss();
            w.Closed += (_, _) => { t.Stop(); EscapeKey.Pop("splash"); };
            EscapeKey.Push("splash", Dismiss);
            w.Show();
            t.Start();
        }
    }
}
