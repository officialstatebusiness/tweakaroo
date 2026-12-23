using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using static Tweakaroo.Kristal.KUi;

namespace Tweakaroo.Kristal
{
    public enum KSection { Overview, Content, Insights, Planner, Inbox, Audience, Accounts, Sync }

    // Kristal Command's own window. On Windows 11 22H2 and later the system
    // draws a translucent backdrop behind it (composited by the desktop window
    // manager, so it costs nothing while the dashboard scrolls); earlier
    // versions get a solid dark background instead.
    public sealed partial class KristalWindow : Window
    {
        static KristalWindow current;
        static readonly string[] Names = { "Overview", "Content", "Insights", "Planner", "Inbox", "Audience", "Accounts", "Sync & import" };
        static readonly string[] Icons = { "▤", "◫", "✦", "▦", "▥", "◔", "◉", "⟳" };

        public KSection Section = KSection.Overview;
        public int Days = 30;
        public string OpenPost, OpenDraft;

        readonly StackPanel nav = new();
        readonly TextBlock title = T("", 18, bold: true, wrap: false);
        readonly ContentControl daysHost = new();
        readonly Border toast;
        readonly TextBlock toastText = T("", 12);
        readonly ContentControl body = new();
        readonly Dictionary<KSection, double> scroll = new();
        ScrollViewer mainScroll;
        bool pending, queued;

        public static void Open(KSection? section = null, string draft = null)
        {
            KristalHub.Start();
            current ??= new KristalWindow();
            if (section is KSection s) current.Section = s;
            if (draft != null) current.OpenDraft = draft;
            current.Rebuild();
            if (!current.IsVisible) current.Show();
            if (current.WindowState == WindowState.Minimized) current.WindowState = WindowState.Normal;
            current.Activate();
        }

        public static void Say(string text) => current?.Toast(text);

        KristalWindow()
        {
            Title = "Kristal Command";
            Width = 1440; Height = 900; MinWidth = 1100; MinHeight = 700;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Foreground = White;
            FontFamily = new FontFamily("Segoe UI");
            Background = B(10, 13, 20);
            try { Icon = System.Windows.Media.Imaging.BitmapFrame.Create(new Uri("pack://application:,,,/Tweakaroo.ico")); } catch { }
            SourceInitialized += (_, _) => Backdrop();

            // Sidebar
            var brand = H(10, Gem(), new TextBlock { Text = "KRISTAL\nCOMMAND", FontSize = 11.5, FontWeight = FontWeights.Bold, Foreground = White, LineHeight = 14 });
            brand.Margin = new Thickness(8, 20, 8, 18);
            var export = Link("⤓  Export all", ExportAll, 12.5); export.Foreground = Dim; export.Margin = new Thickness(10);
            var side = new DockPanel { Width = 212, Background = B(13, 18, 28, 60) };
            DockPanel.SetDock(brand, Dock.Top); DockPanel.SetDock(export, Dock.Bottom);
            side.Children.Add(brand); side.Children.Add(export); side.Children.Add(nav);
            nav.Margin = new Thickness(8, 0, 8, 0);
            var sideEdge = new Border { Width = 1, Background = Rim, HorizontalAlignment = HorizontalAlignment.Right };
            var sideGrid = new Grid(); sideGrid.Children.Add(side); sideGrid.Children.Add(sideEdge);

            // Header
            var head = Spread(title, daysHost);
            head.Margin = new Thickness(22, 16, 22, 12);
            var headBox = new Border { Child = head, Background = B(10, 15, 23, 31), BorderBrush = Rim, BorderThickness = new Thickness(0, 0, 0, 1) };
            toast = new Border { Child = toastText, Background = Fade(Ice, 0.10), BorderBrush = Fade(Ice, 0.3), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(8),
                                 Padding = new Thickness(12, 7, 12, 7), Margin = new Thickness(22, 10, 22, 0), Visibility = Visibility.Collapsed, Cursor = Cursors.Hand };
            toast.MouseLeftButtonUp += (_, _) => toast.Visibility = Visibility.Collapsed;

            var main = new DockPanel { Background = B(10, 15, 23, 36) };
            DockPanel.SetDock(headBox, Dock.Top); DockPanel.SetDock(toast, Dock.Top);
            main.Children.Add(headBox); main.Children.Add(toast); main.Children.Add(body);

            var root = new Grid();
            root.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            root.ColumnDefinitions.Add(new ColumnDefinition());
            Grid.SetColumn(main, 1);
            root.Children.Add(sideGrid); root.Children.Add(main);
            Content = root;

            KristalHub.Changed += OnChanged;
            Closed += (_, _) => { KristalHub.Changed -= OnChanged; current = null; };
            // A rebuild that arrived while text was being typed waits for the
            // field to lose focus, so the caret never jumps.
            AddHandler(Keyboard.GotKeyboardFocusEvent, new KeyboardFocusChangedEventHandler((_, e) => { if (pending && e.NewFocus is not TextBox) { pending = false; Rebuild(); } }), true);
            PreviewKeyDown += (_, e) =>
            {
                if (e.Key != Key.Escape || e.Handled) return;
                if (Keyboard.FocusedElement is ComboBox { IsDropDownOpen: true } || Keyboard.FocusedElement is ComboBoxItem) return;
                if (Keyboard.FocusedElement is TextBox || Keyboard.FocusedElement is PasswordBox) { Keyboard.ClearFocus(); FocusManager.SetFocusedElement(this, this); e.Handled = true; return; }
                e.Handled = true; Close();
            };
        }

        void OnChanged()
        {
            if (queued) return;
            queued = true;
            Dispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() => { queued = false; Rebuild(); }));
        }

        public void Go(KSection s) { Section = s; Rebuild(); }
        public void ShowPost(string id) { OpenPost = id; Section = KSection.Content; Rebuild(); }

        public void Rebuild()
        {
            if (Keyboard.FocusedElement is TextBox tb && IsAncestorOf(tb)) { pending = true; return; }
            if (mainScroll != null) scroll[shownSection] = mainScroll.VerticalOffset;
            mainScroll = null;
            BuildNav();
            title.Text = Names[(int)Section];
            daysHost.Content = Section is KSection.Overview or KSection.Content
                ? Segments(new[] { (7, "7 d"), (30, "30 d"), (90, "90 d") }, Days, d => { Days = d; Rebuild(); }) : null;
            FrameworkElement view;
            try
            {
                view = Section switch
                {
                    KSection.Overview => Overview(),
                    KSection.Content => ContentView(),
                    KSection.Insights => Insights(),
                    KSection.Planner => Planner(),
                    KSection.Inbox => Inbox(),
                    KSection.Audience => Audience(),
                    KSection.Accounts => Accounts(),
                    _ => SyncView(),
                };
            }
            catch (Exception e) { App.Log(e); view = Empty("Something went wrong drawing this screen", e.Message); }
            body.Content = view;
            shownSection = Section;
            if (mainScroll != null && scroll.TryGetValue(Section, out var off))
            {
                var sv = mainScroll;
                sv.Loaded += (_, _) => sv.ScrollToVerticalOffset(off);
            }
        }
        KSection shownSection;

        // The screen's main scrolling area; its position survives rebuilds.
        ScrollViewer Page(UIElement content, double pad = 20)
        {
            if (content is FrameworkElement f) f.Margin = new Thickness(pad);
            mainScroll = Scroll(content);
            return mainScroll;
        }

        void BuildNav()
        {
            nav.Children.Clear();
            for (int i = 0; i < Names.Length; i++)
            {
                var s = (KSection)i; bool on = s == Section;
                var row = new Grid();
                var label = H(10, new TextBlock { Text = Icons[i], Width = 16, FontSize = 13, Foreground = Fade(Ice, 0.9), TextAlignment = TextAlignment.Center }, T(Names[i], 13, on ? White : Dim, wrap: false));
                label.Margin = new Thickness(10, 8, 10, 8);
                row.Children.Add(label);
                if (on) row.Children.Add(new Border { Width = 2, Background = Ice, HorizontalAlignment = HorizontalAlignment.Left });
                var b = Clickable(row, () => Go(s));
                b.Background = on ? new LinearGradientBrush(Fade(Ice, 0.20).Color, Fade(Ice, 0.03).Color, 0) : Brushes.Transparent;
                b.Margin = new Thickness(0, 1, 0, 1);
                nav.Children.Add(b);
            }
        }

        DispatcherTimer toastTimer;
        void Toast(string text)
        {
            toastText.Text = text;
            toast.Visibility = Visibility.Visible;
            toastTimer?.Stop();
            toastTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(5) };
            toastTimer.Tick += (_, _) => { toastTimer.Stop(); if (toastText.Text == text) toast.Visibility = Visibility.Collapsed; };
            toastTimer.Start();
        }

        void ExportAll()
        {
            var d = new Microsoft.Win32.OpenFolderDialog { Title = "Export Kristal data here" };
            if (d.ShowDialog(this) != true) return;
            var out_ = KViews.Export(KristalHub.Db, d.FolderName);
            Toast("Exported to " + out_);
            Reveal(out_);
        }

        public static void Reveal(string path)
        {
            try { Process.Start(new ProcessStartInfo("explorer.exe", "/select,\"" + path + "\"") { UseShellExecute = false }); } catch { }
        }

        // ------------------------------------------------------------ backdrop

        [StructLayout(LayoutKind.Sequential)] struct Margins { public int L, R, T, B; }
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int value, int size);
        [DllImport("dwmapi.dll")] static extern int DwmExtendFrameIntoClientArea(IntPtr h, ref Margins m);

        void Backdrop()
        {
            try
            {
                var h = new WindowInteropHelper(this).Handle;
                int dark = 1;
                DwmSetWindowAttribute(h, 20 /*DWMWA_USE_IMMERSIVE_DARK_MODE*/, ref dark, sizeof(int));
                if (Environment.OSVersion.Version.Build < 22621) return;   // the backdrop attribute arrived in 22H2
                var src = HwndSource.FromHwnd(h);
                var m = new Margins { L = -1, R = -1, T = -1, B = -1 };
                int kind = 2 /*DWMSBT_MAINWINDOW*/;
                if (DwmExtendFrameIntoClientArea(h, ref m) != 0) return;
                if (DwmSetWindowAttribute(h, 38 /*DWMWA_SYSTEMBACKDROP_TYPE*/, ref kind, sizeof(int)) != 0) return;
                src.CompositionTarget.BackgroundColor = Colors.Transparent;
                Background = Brushes.Transparent;
            }
            catch { /* stays solid */ }
        }

        // ------------------------------------------------------------ dialogs

        public bool Confirm(string message, string detail, string ok) => KDialog.Ask(this, message, detail, ok, null) != null;
        public string Prompt(string message, string ok) => KDialog.Ask(this, message, null, ok, "");
    }

    // A small dark dialog for confirmations and one-line prompts.
    public sealed class KDialog : Window
    {
        string result;
        public static string Ask(Window owner, string message, string detail, string ok, string field)
        {
            var d = new KDialog { Owner = owner };
            var box = field != null ? Input(field) : null;
            var panel = V(10, T(message, 14, bold: true), detail != null ? T(detail, 12.5, Dim) : null, box);
            var okB = Btn(ok, () => { d.result = box?.Text.Trim() ?? "yes"; d.DialogResult = true; }, primary: true);
            var cancel = Btn("Cancel", () => d.DialogResult = false);
            okB.IsDefault = true; cancel.IsCancel = true;
            var buttons = H(8, cancel, okB); buttons.HorizontalAlignment = HorizontalAlignment.Right; buttons.Margin = new Thickness(0, 16, 0, 0);
            panel.Children.Add(buttons);
            d.Content = new Border { Child = panel, Padding = new Thickness(20), Background = B(18, 23, 36), BorderBrush = B(191, 224, 255, 50), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(12) };
            d.Loaded += (_, _) => { if (box != null) box.Focus(); else okB.Focus(); };
            if (d.ShowDialog() != true) return null;
            return field != null && string.IsNullOrEmpty(d.result) ? null : d.result;
        }
        KDialog()
        {
            WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; ResizeMode = ResizeMode.NoResize;
            SizeToContent = SizeToContent.Height; Width = 440; WindowStartupLocation = WindowStartupLocation.CenterOwner; ShowInTaskbar = false;
            FontFamily = new FontFamily("Segoe UI");
            MouseLeftButtonDown += (_, e) => { if (e.ButtonState == MouseButtonState.Pressed) try { DragMove(); } catch { } };
        }
    }
}
