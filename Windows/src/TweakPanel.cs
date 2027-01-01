using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Effects;

namespace Tweakaroo
{
    public class Misc
    {
        public bool Secret { get; set; }
        public bool HideTaskbar { get; set; }
        public bool HideIcons { get; set; }
        public bool Welcomed { get; set; }
        /// Set once the first-run "18 or older" box has been ticked on this PC.
        public bool AgeConfirmed { get; set; }
        /// How Tweakaroo's own window is drawn: Station (the default), Night or Classic.
        public string Look { get; set; }
    }

    /// The Tweakaroo window: tabs on the left, settings on the right.
    public class TweakPanel : Window
    {
        public static Misc M = Store.Load<Misc>("misc.json");
        public static void SaveMisc() => Store.Save("misc.json", M);

        public static readonly string[] Tabs = { "Themes", "Cursor", "Screen FX", "Desktop", "App animations", "Widgets", "Takeover", "Studio", "Kristal", "Graphics", "Windows look", "System" };
        static readonly string[] Glyphs = { "◐", "➶", "✦", "▣", "◳", "▦", "▧", "◉", "◆", "◈", "◰", "◍" };
        public static readonly string[] Blurbs =
        {
            "One click sets a whole look. Fine-tune it in the other tabs.",
            "Trails that follow the pointer and effects on every click.",
            "Glowing edges, a border on the front window, tints and filters.",
            "Animated layers behind your desktop icons.",
            "Animations when apps open and when you switch between them.",
            "Desktop widgets in 40 kinds and 5 forms, drawn in the current theme's style.",
            "Put the stock taskbar and desktop icons away so Tweakaroo's versions take their place.",
            "Camera, chat, layouts, scenes and screen recording for streaming.",
            "Kristal Command: your social accounts, content, planner and inbox in one place.",
            "Frame rate, effect resolution and the game guard. Lower settings use less of your PC.",
            "Per-user appearance settings for Windows itself.",
            "Start with Windows, restore everything, quit.",
        };

        /// The left-hand list in three groups (the same grouping as the Mac version).
        static readonly (string name, int[] tabs)[] Groups =
        {
            ("LOOK", new[] { 0, 1, 2, 3, 4 }), ("TOOLS", new[] { 5, 6, 7, 8, 9 }), ("WINDOWS SETTINGS", new[] { 10, 11 }),
        };

        // Colours follow the look chosen in System › Tweakaroo's look (see Station.cs).
        static Brush BgBrush => Look.B(Look.Bg);
        static Brush CardBrush => Look.Glass;
        static Brush LineBrush => Look.B(Look.Classic ? Look.Line : Look.Rim);
        static Brush DimBrush => Look.B(Look.Dim);
        static Brush TextBrush => Look.B(Look.Text);
        static Brush FieldBrush => Look.B(Look.Field);
        static Brush Accent => Look.B(Look.Accent);

        ListBox tabs;
        ScrollViewer body;
        TextBlock heading, blurb, toast;
        Border toastBox;
        TextBox search;
        CheckBox master;
        /// The page that is showing, the card to scroll to once it is built, and "don't react" while the panel changes things itself.
        int current;
        string wantCard;
        bool quiet;
        readonly Dictionary<string, FrameworkElement> cards = new();
        Action chatWatch;

        public TweakPanel()
        {
            Title = "Tweakaroo";
            Width = 1080; Height = 760; MinWidth = 820; MinHeight = 560;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            try { Icon = System.Windows.Media.Imaging.BitmapFrame.Create(new Uri("pack://application:,,,/Tweakaroo.ico")); } catch { }
            Build();
            // One listener for the life of the window, taken off again when it closes (before, every
            // window that was ever opened stayed in memory, still listening).
            AppState.Changed += OnFx;
            Closed += (_, _) =>
            {
                AppState.Changed -= OnFx;
                if (chatWatch != null) ChatFeed.StateChanged -= chatWatch;
                chatWatch = null;
            };
            PreviewKeyDown += Keys;
        }

        void OnFx() { if (master != null) master.IsChecked = AppState.Fx.Master; }

        /// Builds everything in the window for the look that is chosen. Called again when the look changes.
        void Build()
        {
            bool classic = Look.Classic;
            Background = BgBrush; Foreground = TextBrush;
            Resources.MergedDictionaries.Clear();
            Resources.MergedDictionaries.Add(Styles());
            Brush onRail = classic ? TextBrush : Brushes.White;
            Brush quietOnRail = classic ? DimBrush : Look.B(Look.Hex(0xFFFFFF, 0.68));

            body = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Padding = new Thickness(24, classic ? 10 : 16, 24, 24) };
            heading = new TextBlock { FontSize = 26, FontWeight = FontWeights.Bold, Foreground = classic ? TextBrush : Brushes.White };
            blurb = new TextBlock { FontSize = 13, Foreground = classic ? DimBrush : Look.B(Look.Hex(0xFFFFFF, 0.84)), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 4, 0, 6) };
            toast = new TextBlock { Foreground = classic ? Brushes.White : Look.B(Look.GelText(Tone.Sun)), FontSize = 12, FontWeight = classic ? FontWeights.Normal : FontWeights.SemiBold, Margin = new Thickness(16, 6, 16, 6) };

            // The list of pages. Group names are only labels: they can't be picked.
            tabs = new ListBox { Background = Brushes.Transparent, BorderThickness = new Thickness(0), Foreground = onRail };
            ScrollViewer.SetHorizontalScrollBarVisibility(tabs, ScrollBarVisibility.Disabled);
            foreach (var (name, list) in Groups)
            {
                if (!classic)
                    tabs.Items.Add(new ListBoxItem { Content = new TextBlock { Text = name, FontSize = 10.5, FontWeight = FontWeights.Bold, Foreground = Look.B(Look.Hex(0xFFFFFF, 0.6)) }, Padding = new Thickness(14, 10, 14, 2), IsEnabled = false, IsHitTestVisible = false, Focusable = false });
                foreach (int i in list)
                    tabs.Items.Add(new ListBoxItem { Tag = i, Content = new TextBlock { Text = Glyphs[i] + "   " + Tabs[i], FontSize = 14 }, Padding = new Thickness(14, classic ? 8 : 7, 14, classic ? 8 : 7) });
            }
            tabs.SelectionChanged += (_, _) =>
            {
                if (quiet || tabs.SelectedItem is not ListBoxItem { Tag: int i }) return;
                quiet = true; search.Text = ""; quiet = false;
                Show(i);
            };

            master = new CheckBox { Content = "Effects on", IsChecked = AppState.Fx.Master, Margin = new Thickness(20, 12, 10, 16), Foreground = onRail };
            master.Click += (_, _) => AppState.Update(f => f.Master = master.IsChecked == true);

            // Search for settings (Ctrl+F). Enter opens the first thing found; Esc clears it.
            search = new TextBox
            {
                Margin = new Thickness(14, 0, 14, 8), Padding = new Thickness(8, 5, 8, 5), FontSize = 13, ToolTip = "Search settings (Ctrl+F)",
                Background = classic ? FieldBrush : Look.B(Look.Hex(0xFFFFFF, 0.16)), Foreground = onRail, CaretBrush = onRail,
                BorderBrush = classic ? LineBrush : Look.B(Look.Hex(0xFFFFFF, 0.34)),
            };
            var hint = new TextBlock { Text = "Search settings", IsHitTestVisible = false, Foreground = quietOnRail, Margin = new Thickness(25, 6, 0, 0), FontSize = 13 };
            search.TextChanged += (_, _) =>
            {
                hint.Visibility = search.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
                if (quiet) return;
                if (search.Text.Trim().Length > 0) ShowResults(search.Text); else Show(current);
            };
            search.KeyDown += (_, e) =>
            {
                if (e.Key != Key.Enter) return;
                var first = SettingsSearch.Find(search.Text, 1).FirstOrDefault();
                if (first != null) Jump(first);
                e.Handled = true;
            };
            var searchBox = new Grid();
            searchBox.Children.Add(search); searchBox.Children.Add(hint);

            FrameworkElement left;
            var top = new StackPanel();
            if (classic)
            {
                var logo = new TextBlock { Text = "Tweakaroo", FontSize = 22, FontWeight = FontWeights.Black, Foreground = Accent, Margin = new Thickness(18, 18, 18, 2) };
                logo.Effect = new DropShadowEffect { Color = AppState.Fx.ColorA.C(), BlurRadius = 16, ShadowDepth = 0, Opacity = 0.8 };
                top.Children.Add(logo);
                top.Children.Add(new TextBlock { Text = "for Windows · Alpha 2.0 · Esc closes", FontSize = 11, Foreground = DimBrush, Margin = new Thickness(20, 0, 18, 12) });
                top.Children.Add(searchBox);
                var dock = new DockPanel { Width = 230, Background = Look.B(Look.Side) };
                DockPanel.SetDock(top, Dock.Top); DockPanel.SetDock(master, Dock.Bottom);
                dock.Children.Add(top); dock.Children.Add(master); dock.Children.Add(tabs);
                left = dock;
            }
            else
            {
                // The cobalt glass rail: the moon-gate mark, the name, search, the pages in groups.
                var brand = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(16, 16, 16, 2) };
                brand.Children.Add(new MoonGate { Width = 38, Height = 38, Margin = new Thickness(0, 0, 10, 0) });
                brand.Children.Add(new TextBlock { Text = "Tweakaroo", FontSize = 21, FontWeight = FontWeights.Bold, Foreground = Brushes.White, VerticalAlignment = VerticalAlignment.Center });
                top.Children.Add(brand);
                top.Children.Add(new TextBlock { Text = "for Windows · Alpha 2.0 · Esc closes", FontSize = 11, Foreground = quietOnRail, Margin = new Thickness(18, 4, 18, 12) });
                top.Children.Add(searchBox);
                var dock = new DockPanel();
                DockPanel.SetDock(top, Dock.Top); DockPanel.SetDock(master, Dock.Bottom);
                dock.Children.Add(top); dock.Children.Add(master); dock.Children.Add(tabs);
                var rail = new Grid { Width = 236 };
                rail.Children.Add(new RailBackdrop());
                rail.Children.Add(dock);
                left = rail;
            }

            FrameworkElement head;
            if (classic)
            {
                var h = new StackPanel { Margin = new Thickness(24, 20, 24, 0) };
                h.Children.Add(heading); h.Children.Add(blurb);
                head = h;
                toastBox = new Border { Child = toast, Background = new SolidColorBrush(Color.FromArgb(230, 30, 34, 46)), CornerRadius = new CornerRadius(10), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(20), Visibility = Visibility.Collapsed, BorderBrush = Accent, BorderThickness = new Thickness(1) };
            }
            else
            {
                // The window onto space, with the page's name over it and the ribbon line underneath.
                var words = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(26, 0, 220, 0) };
                words.Children.Add(heading); words.Children.Add(blurb);
                var banner = new Grid { Height = 104 };
                banner.Children.Add(new SpaceWindow());
                banner.Children.Add(words);
                var ribbon = new Border { Height = 3, Background = Look.Ribbon };
                var h = new DockPanel();
                DockPanel.SetDock(banner, Dock.Top);
                h.Children.Add(banner); h.Children.Add(ribbon);
                head = h;
                toastBox = new Border { Child = toast, Background = Look.Gel(Tone.Sun), CornerRadius = new CornerRadius(15), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(20), Visibility = Visibility.Collapsed, BorderBrush = Look.B(Look.GelRim(Tone.Sun)), BorderThickness = new Thickness(1) };
            }

            var right = new DockPanel();
            DockPanel.SetDock(head, Dock.Top);
            right.Children.Add(head); right.Children.Add(body);
            var rightGrid = new Grid(); rightGrid.Children.Add(right); rightGrid.Children.Add(toastBox);

            var root = new DockPanel();
            DockPanel.SetDock(left, Dock.Left);
            root.Children.Add(left); root.Children.Add(rightGrid);
            Content = root;
            quiet = true; SelectTab(current); quiet = false;
            Show(current);
        }

        void SelectTab(int i)
        {
            foreach (var item in tabs.Items)
                if (item is ListBoxItem { Tag: int t } li && t == i) { tabs.SelectedItem = li; return; }
        }

        /// Goes to a page (and, when a card is named in wantCard, scrolls to it).
        internal void GoTo(int i)
        {
            quiet = true; search.Text = ""; SelectTab(i); quiet = false;
            Show(i);
        }

        void Jump(SearchHit hit)
        {
            wantCard = hit.Card;
            GoTo(hit.Tab);
        }

        // Escape closes the panel (Tweakaroo keeps running in the notification area). Open menus and
        // dropdowns get the key first and close themselves; a text box being typed in keeps it too.
        // Ctrl+F searches, Ctrl+1 to Ctrl+9 pick a page, Ctrl+Page Up / Page Down step through them.
        void Keys(object sender, KeyEventArgs e)
        {
            if (e.Handled) return;
            if (Keyboard.Modifiers == ModifierKeys.Control)
            {
                if (e.Key == Key.F) { search.Focus(); search.SelectAll(); e.Handled = true; return; }
                if (e.Key >= Key.D1 && e.Key <= Key.D9 && e.Key - Key.D1 < Tabs.Length) { GoTo(e.Key - Key.D1); e.Handled = true; return; }
                if (e.Key == Key.PageDown || e.Key == Key.PageUp) { GoTo((current + (e.Key == Key.PageDown ? 1 : Tabs.Length - 1)) % Tabs.Length); e.Handled = true; return; }
            }
            if (e.Key != Key.Escape) return;
            if (Keyboard.FocusedElement is ComboBox { IsDropDownOpen: true } || Keyboard.FocusedElement is ComboBoxItem) return;   // the dropdown closes itself
            if (ReferenceEquals(Keyboard.FocusedElement, search) && search.Text.Length > 0) { search.Text = ""; e.Handled = true; return; }
            if (Keyboard.FocusedElement is TextBox || Keyboard.FocusedElement is PasswordBox) { Keyboard.ClearFocus(); FocusManager.SetFocusedElement(this, this); e.Handled = true; return; }
            e.Handled = true;
            Close();
        }

        /// What the search found, in place of a page. Each line goes to its page and card.
        void ShowResults(string query)
        {
            var hits = SettingsSearch.Find(query);
            heading.Text = "Search";
            blurb.Text = hits.Count == 0 ? "Nothing matches. Try one plain word, like border, clock or camera." : $"{hits.Count} found. Press Enter for the first one, or pick from the list.";
            var p = new StackPanel();
            cards.Clear();
            var c = Card(p, hits.Count == 0 ? "Nothing found" : "Found");
            if (hits.Count == 0) c.Children.Add(Sub("Check the spelling, or use fewer words. Every page is also in the list on the left."));
            foreach (var h in hits)
            {
                var hit = h;
                var b = Button(h.Title, () => Jump(hit));
                b.MinWidth = 260; b.HorizontalContentAlignment = HorizontalAlignment.Left;
                c.Children.Add(Row(b, Sub(h.Card.Length == 0 || h.Card == h.Title ? Tabs[h.Tab] : Tabs[h.Tab] + " › " + h.Card)));
            }
            body.Content = p;
            body.ScrollToTop();
        }

        public void Message(string text)
        {
            toast.Text = text;
            toastBox.Visibility = Visibility.Visible;
            var t = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(3.5) };
            t.Tick += (_, _) => { t.Stop(); toastBox.Visibility = Visibility.Collapsed; };
            t.Start();
        }

        void Show(int i)
        {
            if (i < 0 || i >= Tabs.Length) return;
            current = i;
            cards.Clear();
            heading.Text = Tabs[i]; blurb.Text = Blurbs[i];
            var p = new StackPanel();
            try
            {
                switch (i)
                {
                    case 0: ThemesTab(p); break;
                    case 1: CursorTab(p); break;
                    case 2: ScreenTab(p); break;
                    case 3: DesktopTab(p); break;
                    case 4: AppsTab(p); break;
                    case 5: WidgetsTab(p); break;
                    case 6: TakeoverTab(p); break;
                    case 7: StudioTab(p); break;
                    case 8: KristalTab(p); break;
                    case 9: GraphicsTab(p); break;
                    case 10: LookTab(p); break;
                    case 11: SystemTab(p); break;
                }
            }
            catch (Exception e) { App.Log(e); p.Children.Add(Text("Something went wrong drawing this tab: " + e.Message)); }
            body.Content = p;
            body.ScrollToTop();
            // Arriving from the search: bring the card that was asked for into view once it is laid out.
            if (wantCard != null && cards.TryGetValue(wantCard, out var target))
                Dispatcher.BeginInvoke(new Action(() => target.BringIntoView()), System.Windows.Threading.DispatcherPriority.Loaded);
            wantCard = null;
        }

        /// The work behind the "Restore everything" button. Returns what could not be put back.
        internal static System.Collections.Generic.List<string> RestoreEverything()
        {
            M.HideIcons = false; M.HideTaskbar = false; SaveMisc();
            var left = SystemTweaks.RestoreAll();
            AppState.Apply(Theme.All.First(t => t.Id == "stock"));
            return left;
        }

        void Refresh()
        {
            if (search.Text.Trim().Length > 0) ShowResults(search.Text); else Show(current);
        }

        // ================================================================ tabs

        void ThemesTab(StackPanel p)
        {
            var grid = new WrapPanel();
            foreach (var t in Theme.All)
            {
                bool on = AppState.Fx.Theme == t.Id;
                var sw = new Border { Height = 46, CornerRadius = new CornerRadius(8), Background = new LinearGradientBrush(t.A.C(), t.B.C(), 0), Margin = new Thickness(0, 0, 0, 8) };
                var stack = new StackPanel();
                stack.Children.Add(sw);
                stack.Children.Add(new TextBlock { Text = t.Name, FontSize = 15, FontWeight = FontWeights.SemiBold, Foreground = TextBrush });
                stack.Children.Add(new TextBlock { Text = t.Blurb, FontSize = 11, Foreground = DimBrush, TextWrapping = TextWrapping.Wrap });
                var card = new Border
                {
                    Width = 220, Height = 150, Margin = new Thickness(0, 0, 12, 12), Padding = new Thickness(12), CornerRadius = new CornerRadius(12),
                    Background = CardBrush, BorderBrush = on ? new SolidColorBrush(t.A.C()) : LineBrush, BorderThickness = new Thickness(on ? 2 : 1), Child = stack, Cursor = Cursors.Hand,
                };
                card.MouseLeftButtonUp += (_, _) => { AppState.Apply(t); Message(t.Name + " applied."); Refresh(); };
                grid.Children.Add(card);
            }
            p.Children.Add(grid);

            var colours = Card(p, "Colours and skin");
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(ColourButton("Primary colour", () => AppState.Fx.ColorA, c => AppState.Update(f => f.ColorA = c)));
            row.Children.Add(ColourButton("Second colour", () => AppState.Fx.ColorB, c => AppState.Update(f => f.ColorB = c)));
            colours.Children.Add(row);
            colours.Children.Add(Sub("Skin: how widgets, the bar, camera frames and chat are drawn"));
            colours.Children.Add(Chips(() => AppState.Fx.Skin, v => AppState.Update(f => f.Skin = v), v => Labels.Of(v)));
        }

        void CursorTab(StackPanel p)
        {
            var c = Card(p, "Pointer trail");
            c.Children.Add(Chips(() => AppState.Fx.Trail.Style, v => AppState.Update(f => f.Trail.Style = v)));
            c.Children.Add(Dial("Size", () => AppState.Fx.Trail.Size, v => AppState.Update(f => f.Trail.Size = v), 0.4, 2.5, pct: true));
            c.Children.Add(Dial("Length", () => AppState.Fx.Trail.Life, v => AppState.Update(f => f.Trail.Life = v), 0.2, 1.6, unit: "s"));
            var k = Card(p, "Click effect");
            k.Children.Add(Chips(() => AppState.Fx.Click.Style, v => AppState.Update(f => f.Click.Style = v)));
            k.Children.Add(Dial("Size", () => AppState.Fx.Click.Size, v => AppState.Update(f => f.Click.Size = v), 0.4, 2.5, pct: true));
            k.Children.Add(Sub("Click anywhere to try it. Clicks still go to whatever is underneath."));
        }

        void ScreenTab(StackPanel p)
        {
            var e = Card(p, "Screen edge glow");
            e.Children.Add(Chips(() => AppState.Fx.Edge.Style, v => AppState.Update(f => f.Edge.Style = v)));
            e.Children.Add(Dial("Thickness", () => AppState.Fx.Edge.Width, v => AppState.Update(f => f.Edge.Width = v), 2, 16, step: 1, unit: "px"));
            e.Children.Add(Dial("Speed", () => AppState.Fx.Edge.Speed, v => AppState.Update(f => f.Edge.Speed = v), 0.25, 4, pct: true));
            var mirror = Card(p, "Infinity mirror");
            mirror.Children.Add(Switch("Repeat the edge light inwards", "Rings of the edge light packed down to the centre, each a smaller, dimmer reflection, with their lights staggered so they spiral in. Turning it on with no edge style picks Chase. It stays on when you change themes.",
                () => AppState.Fx.Edge.Mirror, v => { AppState.Update(f => { f.Edge.Mirror = v; if (v && f.Edge.Style == EdgeStyle.Off) f.Edge.Style = EdgeStyle.Chase; }); if (v) Refresh(); }));
            mirror.Children.Add(Dial("Gap between rings", () => AppState.Fx.Edge.MirrorGap, v => AppState.Update(f => f.Edge.MirrorGap = v), 0, 3, step: 0.1));
            mirror.Children.Add(Dial("Fade into the distance", () => AppState.Fx.Edge.MirrorFade, v => AppState.Update(f => f.Edge.MirrorFade = v), 0, 0.95, pct: true));
            mirror.Children.Add(Dial("Spiral", () => AppState.Fx.Edge.MirrorTwist, v => AppState.Update(f => f.Edge.MirrorTwist = v), 0, 3, pct: true));
            var b = Card(p, "Front window border");
            b.Children.Add(Switch("Glowing border on the active window", "Follows whichever window is in front, keeping up while you drag it. Always drawn at full sharpness.", () => AppState.Fx.Border.On, v => AppState.Update(f => f.Border.On = v)));
            b.Children.Add(Switch("Colours travel around the border", null, () => AppState.Fx.Border.Animated, v => AppState.Update(f => f.Border.Animated = v)));
            b.Children.Add(Dial("Thickness", () => AppState.Fx.Border.Width, v => AppState.Update(f => f.Border.Width = v), 1, 10, step: 1, unit: "px"));
            b.Children.Add(Dial("Corner roundness", () => AppState.Fx.Border.Radius, v => AppState.Update(f => f.Border.Radius = v), 0, 30, step: 1, unit: "px"));
            var t = Card(p, "Taskbar glow");
            t.Children.Add(Switch("Light rising from the taskbar", "Works with the stock taskbar and with Tweakaroo's own bar.", () => AppState.Fx.TaskbarGlow.On, v => AppState.Update(f => f.TaskbarGlow.On = v)));
            t.Children.Add(Switch("Colours drift", null, () => AppState.Fx.TaskbarGlow.Animated, v => AppState.Update(f => f.TaskbarGlow.Animated = v)));
            t.Children.Add(Dial("Strength", () => AppState.Fx.TaskbarGlow.Strength, v => AppState.Update(f => f.TaskbarGlow.Strength = v), 0.15, 1, pct: true));
            var f2 = Card(p, "Whole-screen filters");
            f2.Children.Add(Switch("Colour wash", "Tints everything with the primary colour.", () => AppState.Fx.Filter.Tint, v => AppState.Update(f => f.Filter.Tint = v)));
            f2.Children.Add(Dial("Wash strength", () => AppState.Fx.Filter.TintStrength, v => AppState.Update(f => f.Filter.TintStrength = v), 0.03, 0.4, pct: true));
            f2.Children.Add(Switch("Scanlines", "Old CRT monitor lines.", () => AppState.Fx.Filter.Scanlines, v => AppState.Update(f => f.Filter.Scanlines = v)));
            f2.Children.Add(Switch("Vignette", "Darkens the corners.", () => AppState.Fx.Filter.Vignette, v => AppState.Update(f => f.Filter.Vignette = v)));
            f2.Children.Add(Dial("Vignette strength", () => AppState.Fx.Filter.VignetteStrength, v => AppState.Update(f => f.Filter.VignetteStrength = v), 0.1, 0.9, pct: true));
        }

        void DesktopTab(StackPanel p)
        {
            var c = Card(p, "Animated desktop");
            c.Children.Add(Chips(() => AppState.Fx.Wall.Style, v => AppState.Update(f => f.Wall.Style = v)));
            c.Children.Add(Dial("Strength over your wallpaper", () => AppState.Fx.Wall.Opacity, v => AppState.Update(f => f.Wall.Opacity = v), 0.1, 1, pct: true));
            c.Children.Add(Dial("Speed", () => AppState.Fx.Wall.Speed, v => AppState.Update(f => f.Wall.Speed = v), 0.25, 3, pct: true));
            c.Children.Add(Sub("Drawn behind the desktop icons, so the icons and right-click menu keep working. Your wallpaper setting isn't changed; turning this off shows it again."));
            var prev = Card(p, "Preview");
            var view = new SceneView { Height = 260, Scene = Scene.Make(AppState.Fx.Wall.Style == WallStyle.Off ? WallStyle.Aurora : AppState.Fx.Wall.Style, AppState.Fx.ColorA, AppState.Fx.ColorB, AppState.Fx.Wall.Speed) };
            prev.Children.Add(new Border { Child = view, CornerRadius = new CornerRadius(10), ClipToBounds = true });
        }

        void AppsTab(StackPanel p)
        {
            var c = Card(p, "When an app opens");
            c.Children.Add(Chips(() => AppState.Fx.Apps.Launch, v => AppState.Update(f => f.Apps.Launch = v)));
            c.Children.Add(Sub("Plays over the new window the first time it comes to the front."));
            var s = Card(p, "Switching apps");
            s.Children.Add(Switch("App switch HUD", "Shows the name of the app you switch to, in the theme's colours.", () => AppState.Fx.Apps.SwitchHUD, v => AppState.Update(f => f.Apps.SwitchHUD = v)));
            var b = Card(p, "Start-up splash");
            b.Children.Add(Switch("Show a boot splash when Tweakaroo starts", null, () => AppState.Fx.Apps.BootSplash, v => AppState.Update(f => f.Apps.BootSplash = v)));
            b.Children.Add(Chips(() => AppState.Fx.Shell.Boot, v => AppState.Update(f => f.Shell.Boot = v)));
            b.Children.Add(Button("Preview", () => BootSplash.Play(AppState.Fx.Shell.Boot)));
        }

        void WidgetsTab(StackPanel p)
        {
            var top = Card(p, "Your widgets");
            var row = new WrapPanel();
            row.Children.Add(Button(Widgets.Saved.Hidden ? "Show widgets" : "Hide widgets", () => { Widgets.SetHidden(!Widgets.Saved.Hidden); Refresh(); }));
            row.Children.Add(Button("Peek (show over windows)", () => Widgets.Peek()));
            row.Children.Add(Button(Widgets.Arranging ? "Done arranging" : "Arrange widgets", () => { Widgets.Arrange(!Widgets.Arranging); Refresh(); }));
            row.Children.Add(Button("Tidy my desktop", () => { Widgets.TidyDesktop(); Message("Made a stash for each kind of file on your Desktop. Nothing was moved."); }));
            row.Children.Add(Button("Remove all", () => { if (Ask.Confirm("Remove every widget? Stash folders and their files stay where they are.", "Remove all")) { Widgets.RemoveAll(); Refresh(); } }));
            top.Children.Add(row);
            top.Children.Add(Sub($"{Widgets.Saved.Items.Count} on the desktop. Drag one to move it; right-click it to change its form, set it up or remove it. Tidy my desktop makes a stash for each kind of file (nothing is moved); hide the real icons in Takeover for a clean look."));

            var form = WidgetForm.Small;
            var add = Card(p, "Add a widget");
            add.Children.Add(Sub("Form"));
            add.Children.Add(Chips(() => form, v => form = v));
            var grid = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            foreach (WidgetKind k in Enum.GetValues(typeof(WidgetKind)))
            {
                if (k == WidgetKind.Chibi) continue;   // characters have their own card below
                var b = Button("＋ " + WidgetInfo.Name(k), () => { Widgets.Add(k, form); Message(WidgetInfo.Name(k) + " added to the desktop."); });
                b.Width = 200; b.HorizontalContentAlignment = HorizontalAlignment.Left;
                grid.Children.Add(b);
            }
            add.Children.Add(grid);

            var chars = Card(p, "Dancing characters");
            chars.Children.Add(Sub("Eight little characters that dance on your desktop. Right-click one to pick its dance or remove it; in Arrange mode each has an X."));
            var cg = new WrapPanel();
            for (int i = 0; i < Chibi.Names.Length; i++)
            {
                int who = i;
                var preview = new ChibiPreview(who) { Width = 74, Height = 86 };
                var label = new StackPanel();
                label.Children.Add(preview);
                label.Children.Add(new TextBlock { Text = Chibi.Names[i], HorizontalAlignment = HorizontalAlignment.Center, FontWeight = FontWeights.SemiBold });
                label.Children.Add(new TextBlock { Text = Chibi.Blurbs[i], HorizontalAlignment = HorizontalAlignment.Center, FontSize = 10, Foreground = DimBrush });
                var b = new Button { Content = label, Margin = new Thickness(0, 4, 8, 4), Padding = new Thickness(6), Width = 104, ToolTip = "Add " + Chibi.Names[i] + " to the desktop" };
                b.Click += (_, _) => { Widgets.AddCharacter(who); Message(Chibi.Names[who] + " is dancing on your desktop."); };
                cg.Children.Add(b);
            }
            chars.Children.Add(cg);
            chars.Children.Add(Button("Remove all characters", () => { Widgets.RemoveCharacters(); Message("All characters removed."); }));
        }

        void TakeoverTab(StackPanel p)
        {
            var c = Card(p, "Put the stock parts away");
            c.Children.Add(Switch("Hide the stock taskbar", "Turns on the taskbar's own auto-hide setting while Tweakaroo runs. It slides back when the pointer touches the edge, and returns to normal when Tweakaroo quits.",
                () => M.HideTaskbar, v => { M.HideTaskbar = v; SaveMisc(); SystemTweaks.TaskbarHidden = v; }));
            c.Children.Add(Switch("Hide desktop icons", "The same switch as right-click Desktop › View › Show desktop icons. The files stay on your Desktop; widgets like Stash can show them instead.",
                () => M.HideIcons, v => { M.HideIcons = v; SaveMisc(); SystemTweaks.IconsHidden = v; }));
            var b = Card(p, "Tweakaroo's taskbar");
            b.Children.Add(Chips(() => AppState.Fx.Shell.Bar, v => AppState.Update(f => f.Shell.Bar = v)));
            b.Children.Add(Switch("Put it at the top of the screen", null, () => AppState.Fx.Shell.BarOnTop, v => AppState.Update(f => f.Shell.BarOnTop = v)));
            b.Children.Add(Sub("Lists your open windows (click to switch, click again to minimise), with a menu, the time and system load. Maximised windows stop at its edge."));
        }

        void StudioTab(StackPanel p)
        {
            var S = Studio.S;
            var cam = Card(p, "Camera bubble");
            cam.Children.Add(Switch("Show my camera", "A movable camera bubble that stays on top. Drag it anywhere; right-click it for shape and size.", () => S.CamOn, v => { S.CamOn = v; Studio.Sync(); }));
            cam.Children.Add(Chips(() => S.Shape, v => { S.Shape = v; Studio.Sync(); }, v => Labels.Of(v)));
            cam.Children.Add(Dial("Size", () => S.CamSize, v => { S.CamSize = v; Studio.Sync(); }, 100, 900, step: 10, unit: "px"));
            cam.Children.Add(Switch("Mirror", null, () => S.Mirror, v => { S.Mirror = v; Studio.Sync(); }));

            cam.Children.Add(Button(Studio.Arranging ? "Done arranging" : "Arrange camera and chat", () => { Studio.Arrange(!Studio.Arranging); Refresh(); }));
            cam.Children.Add(Sub("Arrange keeps both on top and lets you drag the chat too. Escape or the X in the corner ends it."));

            var chat = Card(p, "Chat overlay");
            chat.Children.Add(Switch("Show chat on screen", null, () => S.ChatOn, v => { S.ChatOn = v; Studio.Sync(); }));
            chat.Children.Add(Switch("Fold chat", "Shrinks chat to a small bar that counts new messages.", () => S.ChatFolded, v => { S.ChatFolded = v; ChatFeed.SinceFold = 0; Studio.Sync(); }));
            chat.Children.Add(Sub("Where the chat comes from"));
            chat.Children.Add(Chips(() => S.Source, v => { S.Source = v; Studio.Save(); Refresh(); }, v => v switch { ChatSource.LiveVideo => "Live video site", ChatSource.LiveStream => "Live-stream site", ChatSource.Custom => "Custom IRC / web socket", _ => v.ToString() }));
            Func<string> read = () => "";
            switch (S.Source)
            {
                case ChatSource.LiveStream:
                {
                    var ch = Field("Live-stream site channel name (or its link)", S.Channel);
                    chat.Children.Add(ch.Item1);
                    chat.Children.Add(Sub("Reads the channel's public chat anonymously. No account or password needed."));
                    read = () => { S.Channel = ch.Item2.Text.Trim(); return null; };
                    break;
                }
                case ChatSource.LiveVideo:
                {
                    var link = Field("Link to the live stream", S.LiveVideoLink);
                    var keyBox = new PasswordBox { Password = S.LiveVideoKey ?? "", Margin = new Thickness(0, 2, 0, 6), Padding = new Thickness(6, 4, 6, 4), Background = FieldBrush, Foreground = TextBrush, BorderBrush = LineBrush };
                    chat.Children.Add(link.Item1);
                    chat.Children.Add(Sub("Your video-site data API key"));
                    chat.Children.Add(keyBox);
                    chat.Children.Add(Sub("Make a free key in your cloud console: create a project, turn on \"the video site's data API\", then Credentials › Create API key. It's saved only on this PC. Tweakaroo asks for new messages as often as the video site says to; the free daily allowance covers a few hours of streaming."));
                    read = () => { S.LiveVideoLink = link.Item2.Text.Trim(); S.LiveVideoKey = keyBox.Password.Trim(); return null; };
                    break;
                }
                default:
                {
                    var server = Field("Chat server (wss://…)", S.Server);
                    var channel = Field("Channel", S.Channel);
                    chat.Children.Add(server.Item1); chat.Children.Add(channel.Item1);
                    chat.Children.Add(Sub("Any IRC-style chat server that offers a secure web socket."));
                    read = () => { S.Server = server.Item2.Text.Trim(); S.Channel = channel.Item2.Text.Trim(); return null; };
                    break;
                }
            }
            var state = new TextBlock { FontSize = 13, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 6, 0, 4) };
            Action live = null;   // the Live status card, further down, updates with the same listener
            Action upd = () =>
            {
                live?.Invoke();
                state.Text = (ChatFeed.Connected ? "● " : ChatFeed.Failed ? "▲ " : "○ ") + ChatFeed.State;
                state.Foreground = ChatFeed.Connected ? Look.B(Look.Good) : ChatFeed.Failed ? Look.B(Look.Bad) : DimBrush;
            };
            upd();
            // One listener at a time: the one from the last time this page was drawn is taken off first.
            if (chatWatch != null) ChatFeed.StateChanged -= chatWatch;
            chatWatch = upd;
            ChatFeed.StateChanged += upd;
            var btns = new WrapPanel();
            btns.Children.Add(Button("Connect", () => { read(); Studio.Save(); ChatFeed.Connect(); }));
            btns.Children.Add(Button("Disconnect", ChatFeed.Disconnect));
            chat.Children.Add(btns); chat.Children.Add(state);
            chat.Children.Add(Sub("Read-only: Tweakaroo never signs in as you and never posts."));
            var say = Field("Show a line of your own (Enter)", "");
            say.Item2.KeyDown += (_, e) => { if (e.Key == Key.Enter && say.Item2.Text.Trim().Length > 0) { ChatFeed.Add("me", say.Item2.Text.Trim()); say.Item2.Text = ""; } };
            chat.Children.Add(say.Item1);
            chat.Children.Add(Sub("Look (See-through: no box, just the lines with a soft shadow, drifting up and fading at the top)"));
            chat.Children.Add(Chips(() => S.Layout, v => { S.Layout = v; Studio.Sync(); }));
            chat.Children.Add(Dial("Lines fade after", () => S.Fade, v => { S.Fade = v; Studio.Save(); }, 0, 120, step: 5, unit: "s"));
            chat.Children.Add(Switch("Clicks pass through the chat", "Turn off to drag the chat somewhere else and resize it from its corner.", () => S.ChatClickThrough, v => { S.ChatClickThrough = v; S.ChatOn = false; Studio.Sync(); S.ChatOn = true; Studio.Sync(); }));

            var hidePerson = ChatFilters(p);
            live = LiveStatus(p, hidePerson);
            live();

            var tile = Card(p, "Screen tile (Screen + face)");
            tile.Children.Add(Switch("Show a live view of another screen or a window", "A movable tile you can resize from its corner, to sit next to your camera so one stream shows a second screen and your face. Right-click the tile to change what it shows.", () => S.TileOn, v => { S.TileOn = v; Studio.Sync(); }));
            var pick = new ComboBox { Margin = new Thickness(0, 4, 0, 6), MinWidth = 380, HorizontalAlignment = HorizontalAlignment.Left };
            var sources = TileSource.All();
            foreach (var src in sources) pick.Items.Add(src.Label);
            int cur = S.TileMonitor >= 0 ? sources.FindIndex(x => x.Monitor == S.TileMonitor) : sources.FindIndex(x => x.Window != IntPtr.Zero && x.WindowTitle == S.TileWindowTitle);
            pick.SelectedIndex = cur;
            pick.SelectionChanged += (_, _) => { if (pick.SelectedIndex >= 0) Studio.UseTileSource(sources[pick.SelectedIndex]); };
            tile.Children.Add(Sub("Show"));
            tile.Children.Add(pick);
            tile.Children.Add(Dial("Screen refresh (windows are always live)", () => S.TileFps, v => { S.TileFps = (int)v; Studio.Save(); }, 5, 30, step: 5, unit: "fps"));
            tile.Children.Add(Sub("A window is shown by Windows itself, live and almost free. A whole screen is copied at the tile's size, at the rate above. Lower is lighter next to a game."));

            var tp = Card(p, "Templates");
            foreach (StreamTemplate t in Enum.GetValues(typeof(StreamTemplate)))
            {
                var b = Button(Studio.Name(t), () => { Studio.Apply(t); Message(Studio.Name(t) + " set up."); Refresh(); });
                b.ToolTip = Studio.Describe(t);
                tp.Children.Add(Row(b, Sub(Studio.Describe(t))));
            }
            var sc = Card(p, "Scenes");
            var sr = new WrapPanel();
            sr.Children.Add(Button("Starting soon", () => Studio.ShowScene(SceneKind.StartingSoon)));
            sr.Children.Add(Button("Be right back", () => Studio.ShowScene(SceneKind.BeRightBack)));
            sr.Children.Add(Button("Thanks for watching", () => Studio.ShowScene(SceneKind.ThanksForWatching)));
            sc.Children.Add(sr);
            sc.Children.Add(Sub("Full-screen cards over the theme's animated backdrop. Esc closes them."));

            var rec = Card(p, "Screen recording");
            var rr = new WrapPanel();
            rr.Children.Add(Button("Start / stop recording", Studio.ToggleRecording));
            rr.Children.Add(Button("Open recordings", Studio.OpenRecordings));
            rec.Children.Add(rr);
            rec.Children.Add(Sub("Close buttons on scenes and arrange modes hide while recording, and screen capture never sees them anyway. Uses the recorder built into Windows (Win+Alt+R), which records the app in front with everything Tweakaroo draws over it, and saves to Videos › Captures. If nothing happens, turn on screen capture in Settings › Gaming › Captures."));
        }

        void GraphicsTab(StackPanel p)
        {
            var q = Card(p, "Quality preset");
            q.Children.Add(Chips(() => AppState.Fx.Perf.Quality, v => { AppState.Update(f => f.Perf = PerfFX.Preset(v, f.Perf)); Ticker.Sync(); Overlay.Sync(); Refresh(); }));
            q.Children.Add(Sub("Medium is tuned to run next to a game on an older laptop at 30 fps. On battery, battery saver drops to Low."));
            var c = Card(p, "Custom");
            c.Children.Add(Sub("Frame cap"));
            c.Children.Add(Chips(() => AppState.Fx.Perf.Fps, v => { AppState.Update(f => { f.Perf.Fps = v; f.Perf.Quality = Quality.Custom; }); Ticker.Sync(); }));
            c.Children.Add(Sub("Effect resolution: effects are drawn at this many lines and stretched to the screen"));
            c.Children.Add(Chips(() => AppState.Fx.Perf.Res, v => { AppState.Update(f => { f.Perf.Res = v; f.Perf.Quality = Quality.Custom; }); Overlay.Sync(); DesktopLayer.Stop(); DesktopLayer.Sync(); }));
            c.Children.Add(Sub("Stretching"));
            c.Children.Add(Chips(() => AppState.Fx.Perf.Upscale, v => { AppState.Update(f => f.Perf.Upscale = v); Overlay.Sync(); DesktopLayer.Stop(); DesktopLayer.Sync(); }));
            c.Children.Add(Dial("Particles", () => AppState.Fx.Perf.Particles, v => AppState.Update(f => { f.Perf.Particles = v; f.Perf.Quality = Quality.Custom; }), 0.2, 1.5, pct: true));
            var g = Card(p, "Game guard");
            g.Children.Add(Chips(() => AppState.Fx.Perf.GameGuard, v => AppState.Update(f => f.Perf.GameGuard = v)));
            g.Children.Add(Sub("While a full-screen app or a listed game is in front: Calm drops effects to 15 fps with fewer particles, Pause stops them completely (nothing is drawn)."));
            var list = Field("Always count these programs as games (names, comma separated, e.g. mygame, othergame)", AppState.Fx.Perf.GameList);
            list.Item2.LostFocus += (_, _) => AppState.Update(f => f.Perf.GameList = list.Item2.Text);
            g.Children.Add(list.Item1);
            g.Children.Add(Switch("Battery saver", "On battery, use the Low preset.", () => AppState.Fx.Perf.BatterySaver, v => AppState.Update(f => f.Perf.BatterySaver = v)));
            g.Children.Add(Sub(Guard.Paused ? "Right now: paused for a game." : Guard.Calm ? "Right now: calm for a game." : PerfNow.OnBattery ? "Right now: on battery." : "Right now: running normally."));
        }

        void LookTab(StackPanel p)
        {
            var c = Card(p, "Appearance");
            foreach (var t in SystemTweaks.Tweaks)
            {
                var tw = t;
                c.Children.Add(Switch(t.Title, t.Detail + (t.NeedsShellRestart ? " Shows after Restart File Explorer." : ""), () => SystemTweaks.Get(tw), v => SystemTweaks.Set(tw, v)));
            }
            c.Children.Add(Switch("Window animations", "Windows' own minimise and maximise animations.", () => SystemTweaks.WindowAnimations, v => SystemTweaks.WindowAnimations = v));
            var r = Card(p, "Apply");
            r.Children.Add(Button("Restart File Explorer", () => { if (Ask.Confirm("Restart File Explorer now? Open Explorer windows will close.", "Restart")) SystemTweaks.RestartShell(); }));
            r.Children.Add(Sub("Every switch here is a normal per-user setting. System › Restore everything puts them all back the way they were."));
        }

        void SystemTab(StackPanel p)
        {
            var lk = Card(p, "Tweakaroo's look");
            lk.Children.Add(Sub("How this window is drawn. The themes and skins on your desktop are separate and stay exactly as they are."));
            lk.Children.Add(Chips(() => Look.Mode, v =>
            {
                M.Look = v.ToString(); SaveMisc();
                Dispatcher.BeginInvoke(new Action(Build));      // redrawn once this click has finished
            }, v => Look.Name(v)));
            lk.Children.Add(Sub(Look.Blurb(Look.Mode)));
            var c = Card(p, "Tweakaroo");
            c.Children.Add(Switch("Start with Windows", "Opens quietly in the notification area when you sign in.", () => SystemTweaks.StartAtLogin, v => SystemTweaks.StartAtLogin = v));
            c.Children.Add(Sub("Ctrl+Alt+T turns all effects on or off from anywhere. Closing this window keeps Tweakaroo running in the notification area."));
            var keys = Card(p, "Keyboard shortcuts");
            foreach (var (k, what) in new[]
            {
                ("Ctrl+Alt+T", "All effects on or off, from anywhere"),
                ("Ctrl+F", "Search settings"),
                ("Ctrl+1 to Ctrl+9", "Go to one of the first nine pages"),
                ("Ctrl+Page Down / Page Up", "Next or previous page"),
                ("Esc", "Close this window, or whatever Tweakaroo has put over the screen"),
            })
                keys.Children.Add(Row(new TextBlock { Text = k, Width = 200, FontWeight = FontWeights.SemiBold, Foreground = TextBrush, VerticalAlignment = VerticalAlignment.Center }, Sub(what)));
            var r = Card(p, "Restore");
            r.Children.Add(Button("Restore everything", () =>
            {
                if (!Ask.Confirm("Turn every effect off and put every Windows setting Tweakaroo changed back the way it was?", "Restore")) return;
                var left = RestoreEverything();
                Message(left.Count == 0 ? "Everything is back to normal." : "Windows refused to put these back: " + string.Join(", ", left) + ". Please try again.");
                Refresh();
            }));
            var q = Card(p, "Other");
            var row = new WrapPanel();
            row.Children.Add(Button("Open settings folder", () => { System.IO.Directory.CreateDirectory(Store.Dir); Icons.Open(Store.Dir); }));
            row.Children.Add(Button("Quit Tweakaroo", App.Quit));
            q.Children.Add(row);
        }

        void KristalTab(StackPanel p)
        {
            var store = Kristal.KristalHub.Store;
            var accounts = store.Accounts();
            int due = Kristal.KPlan.Queue(store.Db).Count(v => v.State == "due");
            var c = Card(p, "Kristal Command");
            c.Children.Add(Text("Your social accounts in one place"));
            c.Children.Add(Sub("Live sync for a video site, a short-video app and a photo app, imports for everything else (including DMs), traction scores and signals measured against your own history, a posting planner with reminders, and one inbox for comments and messages. Everything stays on this PC; sign-ins are sealed with Windows data protection for your user account."));
            c.Children.Add(Button("Open Kristal Command", () => Kristal.KristalWindow.Open()));
            var a = Card(p, "Accounts");
            a.Children.Add(Sub(accounts.Count == 0 ? "None yet. Connect one, import an export, or load the sample workspace." : string.Join(" · ", accounts.Select(x => Kristal.KP.Label(x.Platform) + " " + x.Handle))));
            a.Children.Add(Button("Manage accounts", () => Kristal.KristalWindow.Open(Kristal.KSection.Accounts)));
            var pl = Card(p, "Planner");
            pl.Children.Add(Sub(due > 0 ? $"{due} post{(due == 1 ? " is" : "s are")} due now." : "Nothing due right now. Kristal reminds you from the notification area when a scheduled post is due."));
            pl.Children.Add(Button("Open planner", () => Kristal.KristalWindow.Open(Kristal.KSection.Planner)));
        }

        // ================================================================ building blocks

        /// The "Chat filters" card. Returns the action that hides a person, for the Live status card.
        static Action<string> ChatFilters(StackPanel p, Func<StackPanel, string, StackPanel> card)
        {
            var S = Studio.S;
            S.HiddenPeople ??= new(); S.HiddenWords ??= new();
            void Changed() { Studio.Save(); ChatFeed.RulesChanged(); }

            var c = card(p, "Chat filters");
            c.Children.Add(Sub("These only change your screen. Nobody is banned or told."));

            // A box to type in, and under it what is hidden now with a button to undo each one.
            Action<string> Entry(string label, string detail, List<string> all, string undo, Func<string, string> same)
            {
                var box = Field(label, "");
                var rows = new StackPanel { Margin = new Thickness(0, 0, 0, 6) };
                void Fill()
                {
                    rows.Children.Clear();
                    foreach (var item in all.ToList())
                        rows.Children.Add(Row(Button(undo, () => { all.Remove(item); Fill(); Changed(); }), Text(item)));
                }
                void AddItem(string text)
                {
                    text = (text ?? "").Trim();
                    if (same(text).Length == 0 || all.Any(x => same(x) == same(text))) return;
                    all.Add(text); Fill(); Changed();
                }
                box.Item2.KeyDown += (_, e) => { if (e.Key == Key.Enter) { AddItem(box.Item2.Text); box.Item2.Text = ""; } };
                c.Children.Add(box.Item1); c.Children.Add(Sub(detail)); c.Children.Add(rows);
                Fill();
                return AddItem;
            }

            var person = Entry("Hide a person (Enter)", "Their messages disappear from your chat.", S.HiddenPeople, "Bring back", ChatRules.Key);
            Entry("Hide words (Enter)", "Messages with this word or phrase don't show. Whole words only.", S.HiddenWords, "Remove", x => (x ?? "").Trim().ToLowerInvariant());
            c.Children.Add(Dial("Slow mode", () => S.ChatSlow, v => { S.ChatSlow = v; Studio.Save(); }, 0, 60, step: 1, unit: "s"));
            c.Children.Add(Sub("Each person shows at most once in this many seconds; their other messages in between are skipped. 0 is off."));
            c.Children.Add(Dial("Chat delay", () => S.ChatDelay, v => { S.ChatDelay = v; Changed(); }, 0, 30, step: 1, unit: "s"));
            c.Children.Add(Sub("Messages wait this long before they show, so you can hide one first. 0 is off."));
            c.Children.Add(Switch("Subscribers and moderators only", "Works where the site says who they are. If it doesn't say, everyone shows.", () => S.MembersOnly, v => { S.MembersOnly = v; Changed(); }));
            c.Children.Add(Switch("Show the stream's chat rules", "A small line such as Slow mode or Followers only, when the stream has it on.", () => S.ShowRules, v => { S.ShowRules = v; Studio.Sync(); }));
            return person;
        }

        Action<string> ChatFilters(StackPanel p) => ChatFilters(p, Card);

        /// The "Live status" card. Returns the action that brings it up to date.
        Action LiveStatus(StackPanel p, Action<string> hidePerson)
        {
            var S = Studio.S;
            var c = Card(p, "Live status");
            var on = Text(""); on.FontWeight = FontWeights.SemiBold;
            var state = Sub(""); var counts = Text(""); var rules = Text(""); var viewers = Text("");
            counts.Margin = rules.Margin = viewers.Margin = new Thickness(0, 4, 0, 0);
            c.Children.Add(on); c.Children.Add(state);
            c.Children.Add(counts); c.Children.Add(Sub("Messages since the last connect."));
            c.Children.Add(rules);
            if (S.Source == ChatSource.LiveVideo)
            {
                c.Children.Add(Switch("Viewer count", "Checked once a minute with your key, which uses a little of its daily allowance.", () => S.ShowViewers, v => { S.ShowViewers = v; if (!v) ChatFeed.Viewers = null; Studio.Save(); viewers.Visibility = v ? Visibility.Visible : Visibility.Collapsed; }));
                c.Children.Add(viewers);
                viewers.Visibility = S.ShowViewers ? Visibility.Visible : Visibility.Collapsed;
            }
            var rows = new StackPanel { Background = Brushes.Transparent, Margin = new Thickness(0, 6, 0, 0) };
            c.Children.Add(rows);
            var shown = new List<(ChatLine line, bool waiting)>();

            void Fill()
            {
                // Under the pointer nothing moves, so a click always lands on the line it was meant for.
                if (rows.IsMouseOver) return;
                var now = ChatFeed.Waiting.AsEnumerable().Reverse().Select(l => (l, true))
                    .Concat(ChatFeed.Lines.Reverse().Where(l => !l.Own).Select(l => (l, false))).Take(8).ToList();
                if (now.SequenceEqual(shown)) return;
                shown = now;
                rows.Children.Clear();
                foreach (var (l, waits) in now)
                {
                    var tb = Text("");
                    tb.TextWrapping = TextWrapping.NoWrap; tb.TextTrimming = TextTrimming.CharacterEllipsis; tb.VerticalAlignment = VerticalAlignment.Center;
                    if (waits) tb.Inlines.Add(new System.Windows.Documents.Run("waiting  ") { Foreground = DimBrush, FontSize = 11 });
                    tb.Inlines.Add(new System.Windows.Documents.Run(l.Name + "  ") { FontWeight = FontWeights.Bold });
                    tb.Inlines.Add(new System.Windows.Documents.Run(l.Text));
                    var both = new StackPanel { Orientation = Orientation.Horizontal };
                    var row = Row(both, tb);
                    row.Tag = l;
                    both.Children.Add(Button("Hide message", () => { ChatFeed.HideLine(l); Off(row); }));
                    both.Children.Add(Button("Hide person", () =>
                    {
                        hidePerson(l.Name);
                        foreach (FrameworkElement r in rows.Children) if (r.Tag is ChatLine x && ChatFeed.Rules.Hides(x)) Off(r);
                    }));
                    rows.Children.Add(row);
                }
            }
            static void Off(FrameworkElement row) { row.IsEnabled = false; row.Opacity = 0.35; }
            rows.MouseLeave += (_, _) => Fill();

            return () =>
            {
                on.Text = ChatFeed.Connected ? "Chat is connected" : "Chat is not connected";
                state.Text = ChatFeed.State;
                counts.Text = $"{ChatFeed.Received} in · {ChatFeed.Hidden} hidden · {ChatFeed.Waiting.Count} waiting";
                var n = ChatFeed.Room.Notice;
                rules.Text = "The stream's chat rules: " + n;
                rules.Visibility = n.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
                viewers.Text = ChatFeed.Viewers is int v ? $"{v:N0} watching" : "Not known";
                Fill();
            };
        }

        StackPanel Card(StackPanel parent, string title)
        {
            var inner = new StackPanel();
            if (Look.Classic)
            {
                inner.Children.Add(new TextBlock { Text = title, FontSize = 15, FontWeight = FontWeights.SemiBold, Foreground = TextBrush, Margin = new Thickness(0, 0, 0, 10) });
            }
            else
            {
                // A jade gel dot, the heading, and a lattice line running out to the edge of the card.
                var dot = new Border { Width = 10, Height = 10, CornerRadius = new CornerRadius(5), Background = Look.Gel(Tone.Jade), BorderBrush = Look.B(Look.GelRim(Tone.Jade)), BorderThickness = new Thickness(0.5), Margin = new Thickness(0, 1, 8, 0), VerticalAlignment = VerticalAlignment.Center };
                var name = new TextBlock { Text = title, FontSize = 15, FontWeight = FontWeights.Bold, Foreground = Look.B(Look.Heading), VerticalAlignment = VerticalAlignment.Center };
                var rule = new LatticeRule { Margin = new Thickness(12, 3, 0, 0), VerticalAlignment = VerticalAlignment.Center };
                var head = new DockPanel { Margin = new Thickness(0, 0, 0, 10) };
                DockPanel.SetDock(dot, Dock.Left); DockPanel.SetDock(name, Dock.Left);
                head.Children.Add(dot); head.Children.Add(name); head.Children.Add(rule);
                inner.Children.Add(head);
            }
            var box = new Border { Child = inner, Background = CardBrush, BorderBrush = LineBrush, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(Look.Classic ? 12 : 14), Padding = new Thickness(16), Margin = new Thickness(0, 0, 0, 14) };
            parent.Children.Add(box);
            cards[title] = box;
            return inner;
        }

        static TextBlock Text(string t) => new() { Text = t, Foreground = TextBrush, TextWrapping = TextWrapping.Wrap };
        static TextBlock Sub(string t) => new() { Text = t, Foreground = DimBrush, FontSize = 12, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 4, 0, 4) };

        static FrameworkElement Row(UIElement a, UIElement b)
        {
            var d = new DockPanel { Margin = new Thickness(0, 2, 0, 2) };
            DockPanel.SetDock(a, Dock.Left);
            d.Children.Add(a); d.Children.Add(b);
            if (b is FrameworkElement fe) { fe.VerticalAlignment = VerticalAlignment.Center; fe.Margin = new Thickness(10, 0, 0, 0); }
            return d;
        }

        static Button Button(string label, Action a)
        {
            var b = new Button { Content = label, Margin = new Thickness(0, 4, 8, 4) };
            b.Click += (_, _) => a();
            return b;
        }

        static FrameworkElement Switch(string title, string detail, Func<bool> get, Action<bool> set)
        {
            var cb = new CheckBox { IsChecked = get(), VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 2, 12, 0) };
            cb.Click += (_, _) => set(cb.IsChecked == true);
            var text = new StackPanel();
            text.Children.Add(new TextBlock { Text = title, Foreground = TextBrush, FontSize = 13, TextWrapping = TextWrapping.Wrap });
            if (!string.IsNullOrEmpty(detail)) text.Children.Add(new TextBlock { Text = detail, Foreground = DimBrush, FontSize = 11.5, TextWrapping = TextWrapping.Wrap });
            var d = new DockPanel { Margin = new Thickness(0, 6, 0, 6) };
            DockPanel.SetDock(cb, Dock.Left);
            d.Children.Add(cb); d.Children.Add(text);
            text.MouseLeftButtonUp += (_, _) => { cb.IsChecked = !(cb.IsChecked == true); set(cb.IsChecked == true); };
            return d;
        }

        static FrameworkElement Chips<T>(Func<T> get, Action<T> set, Func<T, string> label = null) where T : struct, Enum
        {
            var wrap = new WrapPanel { Margin = new Thickness(0, 2, 0, 6) };
            var all = new List<(ToggleButton, T)>();
            foreach (T v in Enum.GetValues(typeof(T)))
            {
                var tb = new ToggleButton { Content = label != null ? label(v) : Labels.Of(v), Margin = new Thickness(0, 0, 6, 6), IsChecked = get().Equals(v) };
                var val = v;
                tb.Click += (_, _) => { set(val); foreach (var (b, x) in all) b.IsChecked = get().Equals(x); };
                all.Add((tb, v));
                wrap.Children.Add(tb);
            }
            return wrap;
        }

        static FrameworkElement Dial(string title, Func<double> get, Action<double> set, double min, double max, double step = 0.01, bool pct = false, string unit = "")
        {
            string Fmt(double v) => pct ? $"{v * 100:0}%" : step >= 1 ? $"{v:0} {unit}" : $"{v:0.0#} {unit}";
            var val = new TextBlock { Text = Fmt(get()), Foreground = DimBrush, Width = 70, TextAlignment = TextAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            var s = new Slider { Minimum = min, Maximum = max, Value = get(), VerticalAlignment = VerticalAlignment.Center, IsMoveToPointEnabled = true };
            if (step >= 0.1) { s.TickFrequency = step; s.IsSnapToTickEnabled = true; }
            s.ValueChanged += (_, e) => { set(e.NewValue); val.Text = Fmt(e.NewValue); };
            var d = new DockPanel { Margin = new Thickness(0, 4, 0, 4) };
            var t = new TextBlock { Text = title, Foreground = TextBrush, Width = 190, VerticalAlignment = VerticalAlignment.Center };
            DockPanel.SetDock(t, Dock.Left); DockPanel.SetDock(val, Dock.Right);
            d.Children.Add(t); d.Children.Add(val); d.Children.Add(s);
            return d;
        }

        static (FrameworkElement, TextBox) Field(string label, string value)
        {
            var box = new TextBox { Text = value ?? "", Margin = new Thickness(0, 2, 0, 6), Padding = new Thickness(6, 4, 6, 4), Background = FieldBrush, Foreground = TextBrush, BorderBrush = LineBrush, CaretBrush = TextBrush };
            var s = new StackPanel();
            s.Children.Add(Sub(label));
            s.Children.Add(box);
            return (s, box);
        }

        FrameworkElement ColourButton(string label, Func<RGB> get, Action<RGB> set)
        {
            var sw = new Border { Width = 22, Height = 22, CornerRadius = new CornerRadius(11), Background = new SolidColorBrush(get().C()), Margin = new Thickness(0, 0, 8, 0) };
            var sp = new StackPanel { Orientation = Orientation.Horizontal };
            sp.Children.Add(sw); sp.Children.Add(new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center });
            var b = new Button { Content = sp, Margin = new Thickness(0, 0, 10, 8) };
            b.Click += (_, _) =>
            {
                var picked = Dialogs.PickColour(this, get());
                if (picked is not RGB n) return;
                set(n);
                sw.Background = new SolidColorBrush(n.C());
            };
            return b;
        }

        static ResourceDictionary Styles()
        {
            if (!Look.Classic)
            {
                // If anything in the new styles is refused, the window still opens with the styles it had before.
                try { return (ResourceDictionary)XamlReader.Parse(StationXaml()); }
                catch (Exception e) { App.Log(e); }
            }
            return ClassicStyles();
        }

        /// The office looks: gel buttons with a split highlight, capsule chips, a jade switch.
        static string StationXaml()
        {
            string Stops(Tone t)
            {
                var c = Look.GelStops(t);
                return $"<GradientStop Color='#{c[0]:X6}' Offset='0'/><GradientStop Color='#{c[1]:X6}' Offset='0.46'/><GradientStop Color='#{c[2]:X6}' Offset='0.54'/><GradientStop Color='#{c[3]:X6}' Offset='1'/>";
            }
            string Gel(string key, Tone t) => $"<LinearGradientBrush x:Key='{key}' StartPoint='0,0' EndPoint='0,1'>{Stops(t)}</LinearGradientBrush>";
            bool night = Look.Night;
            return (@"
<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>
  " + Gel("GelPlain", Tone.Plain) + Gel("GelHover", Tone.Hover) + Gel("GelBlue", Tone.Blue) + Gel("GelJade", Tone.Jade) + @"
  <Style TargetType='Button'>
    <Setter Property='Foreground' Value='GELTEXT'/>
    <Setter Property='Background' Value='{StaticResource GelPlain}'/>
    <Setter Property='BorderBrush' Value='RIM'/>
    <Setter Property='Padding' Value='14,6'/>
    <Setter Property='FontWeight' Value='SemiBold'/>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='Button'>
          <Border x:Name='b' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='1' CornerRadius='15' Padding='{TemplateBinding Padding}'>
            <ContentPresenter HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}' VerticalAlignment='Center'/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Background' Value='{StaticResource GelHover}'/><Setter TargetName='b' Property='BorderBrush' Value='ACC'/></Trigger>
            <Trigger Property='IsPressed' Value='True'><Setter TargetName='b' Property='Opacity' Value='0.82'/></Trigger>
            <Trigger Property='IsEnabled' Value='False'><Setter TargetName='b' Property='Opacity' Value='0.45'/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType='ToggleButton'>
    <Setter Property='Foreground' Value='GELTEXT'/>
    <Setter Property='FontWeight' Value='SemiBold'/>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='ToggleButton'>
          <Border x:Name='b' Background='{StaticResource GelPlain}' BorderBrush='RIM' BorderThickness='1' CornerRadius='14' Padding='12,5'>
            <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center'/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Background' Value='{StaticResource GelHover}'/></Trigger>
            <Trigger Property='IsChecked' Value='True'><Setter TargetName='b' Property='Background' Value='{StaticResource GelBlue}'/><Setter TargetName='b' Property='BorderBrush' Value='BLUERIM'/><Setter Property='Foreground' Value='White'/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType='CheckBox'>
    <Setter Property='Foreground' Value='TEXT'/>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='CheckBox'>
          <StackPanel Orientation='Horizontal' Background='Transparent'>
            <Border x:Name='track' Width='42' Height='24' CornerRadius='12' Background='TRACK' BorderBrush='RIM' BorderThickness='1'>
              <Ellipse x:Name='knob' Width='18' Height='18' Fill='{StaticResource GelPlain}' Stroke='RIM' StrokeThickness='0.5' HorizontalAlignment='Left' Margin='2,0,0,0'/>
            </Border>
            <ContentPresenter Margin='8,0,0,0' VerticalAlignment='Center'/>
          </StackPanel>
          <ControlTemplate.Triggers>
            <Trigger Property='IsChecked' Value='True'>
              <Setter TargetName='track' Property='Background' Value='{StaticResource GelJade}'/>
              <Setter TargetName='track' Property='BorderBrush' Value='JADERIM'/>
              <Setter TargetName='knob' Property='HorizontalAlignment' Value='Right'/>
              <Setter TargetName='knob' Property='Margin' Value='0,0,2,0'/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType='ListBoxItem'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='ListBoxItem'>
          <Border x:Name='b' Background='Transparent' BorderBrush='Transparent' BorderThickness='1' CornerRadius='15' Margin='8,1' Padding='{TemplateBinding Padding}'>
            <ContentPresenter/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Background' Value='#24FFFFFF'/></Trigger>
            <Trigger Property='IsSelected' Value='True'><Setter TargetName='b' Property='Background' Value='{StaticResource GelPlain}'/><Setter TargetName='b' Property='BorderBrush' Value='#66FFFFFF'/><Setter Property='Foreground' Value='GELTEXT'/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
</ResourceDictionary>")
                .Replace("GELTEXT", Look.Web(Look.GelText(Tone.Plain))).Replace("BLUERIM", Look.Web(Look.GelRim(Tone.Blue))).Replace("JADERIM", Look.Web(Look.GelRim(Tone.Jade)))
                .Replace("TRACK", night ? "#FF0B1626" : "#FFCBD9E6").Replace("RIM", Look.Web(Look.Rim)).Replace("ACC", Look.Web(Look.Accent)).Replace("TEXT", Look.Web(Look.Text));
        }

        static ResourceDictionary ClassicStyles()
        {
            var a = AppState.Fx.ColorA.C();
            string acc = $"#{a.R:X2}{a.G:X2}{a.B:X2}";
            string xaml = @"
<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>
  <Style TargetType='Button'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='Background' Value='#262A36'/>
    <Setter Property='BorderBrush' Value='#3A3F50'/>
    <Setter Property='Padding' Value='14,7'/>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='Button'>
          <Border x:Name='b' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='1' CornerRadius='8' Padding='{TemplateBinding Padding}'>
            <ContentPresenter HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}' VerticalAlignment='Center'/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='ACC'/></Trigger>
            <Trigger Property='IsPressed' Value='True'><Setter TargetName='b' Property='Background' Value='#333848'/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType='ToggleButton'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='ToggleButton'>
          <Border x:Name='b' Background='#20242F' BorderBrush='#3A3F50' BorderThickness='1' CornerRadius='14' Padding='12,5'>
            <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center'/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='ACC'/></Trigger>
            <Trigger Property='IsChecked' Value='True'><Setter TargetName='b' Property='Background' Value='ACC'/><Setter Property='Foreground' Value='Black'/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType='CheckBox'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='CheckBox'>
          <StackPanel Orientation='Horizontal' Background='Transparent'>
            <Border x:Name='track' Width='38' Height='22' CornerRadius='11' Background='#3A3F50'>
              <Ellipse x:Name='knob' Width='16' Height='16' Fill='White' HorizontalAlignment='Left' Margin='3,0,0,0'/>
            </Border>
            <ContentPresenter Margin='8,0,0,0' VerticalAlignment='Center'/>
          </StackPanel>
          <ControlTemplate.Triggers>
            <Trigger Property='IsChecked' Value='True'>
              <Setter TargetName='track' Property='Background' Value='ACC'/>
              <Setter TargetName='knob' Property='HorizontalAlignment' Value='Right'/>
              <Setter TargetName='knob' Property='Margin' Value='0,0,3,0'/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType='ListBoxItem'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='Template'>
      <Setter.Value>
        <ControlTemplate TargetType='ListBoxItem'>
          <Border x:Name='b' Background='Transparent' CornerRadius='8' Margin='8,1' Padding='{TemplateBinding Padding}'>
            <ContentPresenter/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Background' Value='#1F2330'/></Trigger>
            <Trigger Property='IsSelected' Value='True'><Setter TargetName='b' Property='Background' Value='#2A3040'/><Setter Property='Foreground' Value='ACC'/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
</ResourceDictionary>".Replace("ACC", acc);
            return (ResourceDictionary)XamlReader.Parse(xaml);
        }
    }
}
