using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.IO;
using System.Linq;
using System.Net.WebSockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Sh = System.Windows.Shapes;

namespace Tweakaroo
{
    public class StudioSettings
    {
        public bool CamOn { get; set; }
        public CamShape Shape { get; set; } = CamShape.Circle;
        public double CamSize { get; set; } = 240;
        public bool Mirror { get; set; } = true;
        public double CamX { get; set; } = 40;
        public double CamY { get; set; } = 500;
        public bool ChatOn { get; set; }
        public string Server { get; set; } = "";
        public string Channel { get; set; } = "";
        public ChatLayout Layout { get; set; } = ChatLayout.Column;
        public double Fade { get; set; } = 30;
        public double ChatX { get; set; } = 1500;
        public double ChatY { get; set; } = 200;
        public double ChatW { get; set; } = 340;
        public double ChatH { get; set; } = 520;
        public bool ChatClickThrough { get; set; } = true;
        // chat source
        public ChatSource Source { get; set; } = ChatSource.LiveStream;
        public string LiveVideoKey { get; set; } = "";
        public string LiveVideoLink { get; set; } = "";
        // chat filters (only what this screen shows; nobody is banned)
        public List<string> HiddenPeople { get; set; } = new();
        public List<string> HiddenWords { get; set; } = new();
        public double ChatSlow { get; set; }
        public double ChatDelay { get; set; }
        public bool MembersOnly { get; set; }
        public bool ShowRules { get; set; }
        public bool ShowViewers { get; set; }
        public bool ChatFolded { get; set; }
        // screen tile (Screen + face)
        public bool TileOn { get; set; }
        public int TileMonitor { get; set; } = -1;
        public string TileWindowTitle { get; set; } = "";
        public int TileFps { get; set; } = 15;
        public double TileX { get; set; } = 60;
        public double TileY { get; set; } = 60;
        public double TileW { get; set; } = 960;
        public double TileH { get; set; } = 566;
    }

    public enum StreamTemplate { GameplayCorner, JustChatting, SideColumn, Vertical, ScreenAndFace }
    public enum SceneKind { StartingSoon, BeRightBack, ThanksForWatching }

    /// Camera, chat, layouts and scenes for streaming. Everything here only draws on your own screen;
    /// a streaming or recording program picks it up as part of the screen.
    public static class Studio
    {
        public static StudioSettings S = Store.Load<StudioSettings>("studio.json");
        static CameraWindow cam;
        static ChatWindow chat;
        static TileWindow tile;

        public static void Save() => Store.Save("studio.json", S);

        public static void Start()
        {
            AppState.Changed += () => { cam?.Restyle(); chat?.Restyle(); tile?.Restyle(); };
            Sync();
        }

        public static void Sync()
        {
            if (S.CamOn && cam == null) { cam = new CameraWindow(); cam.Closed += (_, _) => cam = null; cam.Show(); }
            if (!S.CamOn && cam != null) cam.Close();
            cam?.Reshape();
            if (S.ChatOn && chat == null) { chat = new ChatWindow(); chat.Closed += (_, _) => chat = null; chat.Show(); }
            if (!S.ChatOn && chat != null) chat.Close();
            chat?.Place();
            if (S.TileOn && tile == null) { tile = new TileWindow(); tile.Closed += (_, _) => tile = null; tile.Show(); }
            if (!S.TileOn && tile != null) tile.Close();
            // Stacking: screen tile at the back, then chat, camera on top.
            foreach (var w in new Window[] { chat, cam })
                if (w != null && w.IsLoaded) Native.SetWindowPos(Native.Handle(w), Native.HWND_TOPMOST, 0, 0, 0, 0, Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE);
            Save();
        }

        /// Points the screen tile at a monitor or a window (remembered by title, since window handles
        /// change between sessions).
        public static void UseTileSource(TileSource src)
        {
            S.TileMonitor = src.Monitor;
            S.TileWindowTitle = src.Monitor >= 0 ? "" : src.WindowTitle;
            S.TileOn = true;
            Sync();
            tile?.Restart();
        }

        public static string Describe(StreamTemplate t) => t switch
        {
            StreamTemplate.GameplayCorner => "Small round camera bottom-left, slim chat column on the right.",
            StreamTemplate.JustChatting => "Big camera in the middle, chat bubbles beside it.",
            StreamTemplate.SideColumn => "Wide camera on top of a full-height chat panel on the right.",
            StreamTemplate.ScreenAndFace => "A big live view of your other screen (or a window), your camera in the corner, see-through chat beside it.",
            _ => "A 9:16 column for short clips: camera on top, chat below.",
        };

        public static string Name(StreamTemplate t) => t switch
        {
            StreamTemplate.GameplayCorner => "Gameplay corner", StreamTemplate.JustChatting => "Just chatting",
            StreamTemplate.SideColumn => "Side column", StreamTemplate.ScreenAndFace => "Screen + face", _ => "Vertical 9:16",
        };

        public static void Apply(StreamTemplate t)
        {
            double W = SystemParameters.WorkArea.Width, H = SystemParameters.WorkArea.Height, X0 = SystemParameters.WorkArea.Left, Y0 = SystemParameters.WorkArea.Top;
            S.CamOn = true; S.ChatOn = true;
            if (t != StreamTemplate.ScreenAndFace) S.TileOn = false;
            switch (t)
            {
                case StreamTemplate.GameplayCorner:
                    S.Shape = CamShape.Circle; S.CamSize = 220; S.CamX = X0 + 30; S.CamY = Y0 + H - 250;
                    S.Layout = ChatLayout.Column; S.ChatW = 320; S.ChatH = H * 0.6; S.ChatX = X0 + W - 340; S.ChatY = Y0 + H * 0.2; break;
                case StreamTemplate.JustChatting:
                    S.Shape = CamShape.Rounded; S.CamSize = Math.Min(520, H * 0.6); S.CamX = X0 + W / 2 - S.CamSize * 0.75; S.CamY = Y0 + H / 2 - S.CamSize / 2;
                    S.Layout = ChatLayout.Bubbles; S.ChatW = 360; S.ChatH = S.CamSize; S.ChatX = S.CamX + S.CamSize + 30; S.ChatY = S.CamY; break;
                case StreamTemplate.SideColumn:
                    S.Shape = CamShape.Wide; S.CamSize = 380; S.CamX = X0 + W - 400; S.CamY = Y0 + 20;
                    S.Layout = ChatLayout.Column; S.ChatW = 380; S.ChatH = H - 260; S.ChatX = X0 + W - 400; S.ChatY = Y0 + 240; break;
                case StreamTemplate.ScreenAndFace:
                {
                    // Second screen by default (the one you're not streaming from), else the main one.
                    var screens = Screen.AllScreens;
                    if (S.TileMonitor < 0 && string.IsNullOrEmpty(S.TileWindowTitle)) S.TileMonitor = screens.Length > 1 ? Array.FindIndex(screens, x => !x.Primary) : 0;
                    S.TileOn = true;
                    S.TileW = Math.Round(W * 0.66); S.TileH = Math.Round(S.TileW * 9 / 16 + 26); S.TileX = X0 + 24; S.TileY = Y0 + (H - S.TileH) / 2;
                    S.Shape = CamShape.Circle; S.CamSize = Math.Round(H * 0.28); S.CamX = S.TileX + S.TileW - S.CamSize * 0.7; S.CamY = S.TileY + S.TileH - S.CamSize * 0.75;
                    S.Layout = ChatLayout.Floating; S.ChatW = Math.Max(260, W - S.TileW - 80); S.ChatH = H * 0.7; S.ChatX = X0 + W - S.ChatW - 24; S.ChatY = Y0 + H * 0.15;
                    break;
                }
                case StreamTemplate.Vertical:
                {
                    double colW = H * 9 / 16;
                    S.Shape = CamShape.Rounded; S.CamSize = colW - 40; S.CamX = X0 + (W - colW) / 2 + 20; S.CamY = Y0 + 20;
                    S.Layout = ChatLayout.Bubbles; S.ChatW = colW - 40; S.ChatH = H - S.CamSize - 60; S.ChatX = S.CamX; S.ChatY = Y0 + S.CamSize + 40; break;
                }
            }
            cam?.Close(); chat?.Close(); tile?.Close();
            Sync();
        }

        public static void ShowScene(SceneKind k) => new SceneWindow(k).Show();

        /// Uses the screen recorder built into Windows (it saves to Videos › Captures).
        public static void ToggleRecording()
        {
            Native.PressKeys(0x5B /*Win*/, 0x12 /*Alt*/, 0x52 /*R*/);
            Recording.Set(!Recording.On);   // close buttons hide while recording
        }

        /// Arrange mode: the camera and chat stay on top and can both be dragged (chat stops letting
        /// clicks through). Escape or the X ends it.
        public static bool Arranging { get; private set; }
        static CloseBadge arrangeBadge;
        static bool chatThroughBefore;

        public static void Arrange(bool on)
        {
            if (on == Arranging) return;
            Arranging = on;
            if (on)
            {
                chatThroughBefore = S.ChatClickThrough;
                S.ChatClickThrough = false;
                chat?.Close();
                Sync();
                EscapeKey.Push("arrange-studio", () => Arrange(false));
                arrangeBadge = CloseBadge.Show(Screen.PrimaryScreen, "Done arranging camera and chat", () => Arrange(false));
            }
            else
            {
                EscapeKey.Pop("arrange-studio");
                arrangeBadge?.Close(); arrangeBadge = null;
                S.ChatClickThrough = chatThroughBefore;
                chat?.Close();
                Sync();
            }
        }

        public static void OpenRecordings()
        {
            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), "Captures");
            Directory.CreateDirectory(dir);
            Icons.Open(dir);
        }

        public static void Shutdown() { if (Arranging) Arrange(false); cam?.Close(); chat?.Close(); tile?.Close(); ChatFeed.Disconnect(); }

        public static Geometry ShapeGeometry(CamShape shape, double w, double h)
        {
            var r = new Rect(0, 0, w, h);
            switch (shape)
            {
                case CamShape.Circle: return new EllipseGeometry(r);
                case CamShape.Square: return new RectangleGeometry(r);
                case CamShape.Hexagon:
                {
                    var g = new StreamGeometry();
                    using (var c = g.Open())
                        for (int i = 0; i < 6; i++)
                        {
                            double a = Math.PI / 3 * i;
                            var p = new Point(w / 2 + w / 2 * Math.Cos(a), h / 2 + h / 2 * Math.Sin(a) * 0.95);
                            if (i == 0) c.BeginFigure(p, true, true); else c.LineTo(p, true, false);
                        }
                    return g;
                }
                default: return new RectangleGeometry(r, h * 0.16, h * 0.16);
            }
        }
    }

    // ---------------------------------------------------------------- camera bubble

    class CameraWindow : Window
    {
        readonly Image image = new() { Stretch = Stretch.UniformToFill };
        readonly Grid root = new();
        readonly Sh.Path frame = new() { IsHitTestVisible = false };
        readonly TextBlock status = new() { Foreground = Brushes.White, TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(20) };
        CameraReader camera;
        WriteableBitmap bmp;
        int busy;

        public CameraWindow()
        {
            WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; Topmost = true; ShowInTaskbar = false; ResizeMode = ResizeMode.NoResize;
            Title = "Tweakaroo camera";
            root.Children.Add(new Border { Background = new SolidColorBrush(Color.FromRgb(16, 16, 20)) });
            root.Children.Add(status);
            root.Children.Add(image);
            var host = new Grid();
            host.Children.Add(root);
            host.Children.Add(frame);
            // Corner grip: resizing keeps the camera's shape (it changes one size number).
            var grip = new ResizeGrip();
            double startSize = 0;
            grip.Started += () => startSize = Studio.S.CamSize;
            grip.Dragged += (dx, dy) =>
            {
                double aspect = Studio.S.Shape == CamShape.Wide ? 16.0 / 9 : 1;
                Studio.S.CamSize = Math.Clamp(startSize + Math.Max(dx / aspect, dy), 100, 900);
                Reshape();
            };
            grip.Released += () => Studio.Save();
            host.Children.Add(grip);
            Content = host;
            status.Text = "Starting camera…";
            MouseLeftButtonDown += (_, _) => { try { DragMove(); } catch { } Studio.S.CamX = Left; Studio.S.CamY = Top; Studio.Save(); };
            ContextMenu = Menu();
            SourceInitialized += (_, _) => Native.MakeToolWindow(this, true);
            Loaded += async (_, _) => await StartCamera();
            Closed += (_, _) => Stop();
            Reshape();
        }

        ContextMenu Menu()
        {
            var cm = new ContextMenu();
            var shape = new MenuItem { Header = "Shape" };
            foreach (CamShape c in Enum.GetValues(typeof(CamShape)))
            {
                var mi = new MenuItem { Header = Labels.Of(c) };
                mi.Click += (_, _) => { Studio.S.Shape = c; Studio.Sync(); };
                shape.Items.Add(mi);
            }
            cm.Items.Add(shape);
            foreach (var (label, d) in new[] { ("Bigger", 1.15), ("Smaller", 1 / 1.15) })
            {
                var mi = new MenuItem { Header = label };
                mi.Click += (_, _) => { Studio.S.CamSize = Math.Clamp(Studio.S.CamSize * d, 100, 900); Studio.Sync(); };
                cm.Items.Add(mi);
            }
            var mir = new MenuItem { Header = "Mirror" };
            mir.Click += (_, _) => { Studio.S.Mirror = !Studio.S.Mirror; Studio.Sync(); };
            cm.Items.Add(mir);
            var close = new MenuItem { Header = "Hide camera" };
            close.Click += (_, _) => { Studio.S.CamOn = false; Studio.Sync(); };
            cm.Items.Add(close);
            return cm;
        }

        public void Reshape()
        {
            var s = Studio.S;
            double w = s.CamSize * (s.Shape == CamShape.Wide ? 16.0 / 9 : 1), h = s.CamSize;
            Width = w; Height = h; Left = s.CamX; Top = s.CamY;
            var g = Studio.ShapeGeometry(s.Shape, w, h);
            root.Clip = g;
            image.RenderTransformOrigin = new Point(0.5, 0.5);
            image.RenderTransform = new ScaleTransform(s.Mirror ? -1 : 1, 1);
            frame.Data = g;
            Restyle();
        }

        public void Restyle()
        {
            var st = SkinStyle.Current;
            frame.Stroke = st.Edge is SolidColorBrush || st.Edge is LinearGradientBrush ? st.Edge : st.Accent;
            if (st.Bevel) frame.Stroke = Brushes.Silver;
            frame.StrokeThickness = st.Bevel ? 6 : 4;
            frame.Effect = st.Glow > 0 ? new DropShadowEffect { Color = st.AccentColor, BlurRadius = st.Glow * 1.5, ShadowDepth = 0 } : null;
        }

        Task StartCamera()
        {
            // Opening a camera can take a moment, so it happens off the UI thread.
            return Task.Run(() =>
            {
                var cam = new CameraReader();
                string err;
                try { err = cam.Open(); } catch (Exception e) { err = "Camera couldn't start: " + e.Message; }
                Dispatcher.BeginInvoke(new Action(() =>
                {
                    if (err != null || !IsLoaded) { status.Text = err ?? ""; cam.Dispose(); return; }
                    camera = cam;
                    status.Text = "";
                    int w = cam.Width, h = cam.Height;
                    bmp = new WriteableBitmap(w, h, 96, 96, PixelFormats.Bgr32, null);
                    image.Source = bmp;
                    cam.Frame = bytes =>
                    {
                        if (Interlocked.CompareExchange(ref busy, 1, 0) != 0) return;   // UI still drawing the last one: skip
                        Dispatcher.BeginInvoke(new Action(() =>
                        {
                            try { bmp.WritePixels(new Int32Rect(0, 0, w, h), bytes, w * 4, 0); }
                            finally { busy = 0; }
                        }), DispatcherPriority.Render);
                    };
                }));
            });
        }

        void Stop()
        {
            try { camera?.Dispose(); } catch { }
            camera = null;
        }
    }

    // ---------------------------------------------------------------- scenes

    class SceneWindow : Window
    {
        public SceneWindow(SceneKind k)
        {
            var fx = AppState.Fx;
            var s = SkinStyle.Current;
            var b = Screen.PrimaryScreen.Bounds;
            WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize; Topmost = true; Background = Brushes.Black; Title = "Tweakaroo scene";
            var style = fx.Skin switch
            {
                Skin.Phosphor => WallStyle.Phosphor, Skin.Y2K => WallStyle.Wireframe3D, Skin.Hive => WallStyle.HexHive, Skin.Tactical => WallStyle.Radar,
                Skin.Neon => WallStyle.SynthGrid, Skin.RetroPC => WallStyle.DotGrid, Skin.Paper => WallStyle.DotGrid, _ => WallStyle.Aurora,
            };
            var grid = new Grid();
            grid.Children.Add(new SceneView { Scene = Scene.Make(style, fx.ColorA, fx.ColorB) });
            string title = k switch { SceneKind.StartingSoon => "Starting soon", SceneKind.BeRightBack => "Be right back", _ => "Thanks for watching" };
            string sub = k switch { SceneKind.StartingSoon => "Grab a drink, we're nearly live", SceneKind.BeRightBack => "Stretching legs, back in a moment", _ => "See you next stream" };
            var t1 = s.Label(title, 72, weight: FontWeights.Bold); t1.HorizontalAlignment = HorizontalAlignment.Center; t1.Foreground = s.Accent;
            var t2 = s.Label(sub, 24); t2.HorizontalAlignment = HorizontalAlignment.Center;
            var clock = s.Label(DateTime.Now.ToString("t"), 18, true); clock.HorizontalAlignment = HorizontalAlignment.Center;
            var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
            timer.Tick += (_, _) => clock.Text = s.T(DateTime.Now.ToString("t"));
            timer.Start();
            var card = s.Card(WidgetBodies.Stack(t1, t2, clock), new Thickness(60, 40, 60, 40));
            card.HorizontalAlignment = HorizontalAlignment.Center; card.VerticalAlignment = VerticalAlignment.Center;
            grid.Children.Add(card);
            var hint = new TextBlock { Text = "", Foreground = new SolidColorBrush(Color.FromArgb(90, 255, 255, 255)), Margin = new Thickness(12), VerticalAlignment = VerticalAlignment.Bottom, HorizontalAlignment = HorizontalAlignment.Right };
            grid.Children.Add(hint);
            Content = grid;
            Left = b.X; Top = b.Y; Width = b.Width; Height = b.Height;
            SourceInitialized += (_, _) => Native.PlacePixels(this, b, Native.HWND_TOPMOST);
            // Escape closes it from anywhere (even with another app in front), and there's an X in the
            // corner that screen capture can't see and that hides while recording.
            KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };
            MouseDoubleClick += (_, _) => Close();
            CloseBadge badge = null;
            string id = "scene:" + GetHashCode();
            Loaded += (_, _) => { EscapeKey.Push(id, Close); badge = CloseBadge.Show(Screen.PrimaryScreen, "Close scene", Close); };
            Closed += (_, _) => { timer.Stop(); EscapeKey.Pop(id); badge?.Close(); };
        }
    }
}
