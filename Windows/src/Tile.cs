using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Tweakaroo
{
    /// What the screen tile shows: a whole monitor, or one window.
    public class TileSource
    {
        public string Label;
        public int Monitor = -1;        // index into Screen.AllScreens, or -1 for a window
        public IntPtr Window;
        public string WindowTitle;

        public static List<TileSource> All()
        {
            var list = new List<TileSource>();
            var screens = Screen.AllScreens;
            for (int i = 0; i < screens.Length; i++)
                list.Add(new TileSource { Monitor = i, Label = $"Screen {i + 1}{(screens[i].Primary ? " (main)" : "")} · {screens[i].Bounds.Width}×{screens[i].Bounds.Height}" });
            foreach (var h in Native.AppWindows())
            {
                var t = Native.Title(h);
                list.Add(new TileSource { Window = h, WindowTitle = t, Label = "Window · " + (t.Length > 60 ? t.Substring(0, 59) + "…" : t) });
            }
            return list;
        }
    }

    /// Screen + face: a movable, resizable tile with a live view of another monitor or a chosen window,
    /// to sit next to the camera so one stream shows a second screen and your face.
    /// A window is shown through a DWM thumbnail (the same live preview the taskbar uses: drawn by the
    /// GPU, almost free). A monitor is copied at the tile's size a few times a second on a background thread.
    class TileWindow : Window
    {
        [StructLayout(LayoutKind.Sequential)]
        struct THUMBPROPS { public uint dwFlags; public Native.RECT rcDestination, rcSource; public byte opacity; public int fVisible, fSourceClientAreaOnly; }
        [DllImport("dwmapi.dll")] static extern int DwmRegisterThumbnail(IntPtr dest, IntPtr src, out IntPtr thumb);
        [DllImport("dwmapi.dll")] static extern int DwmUnregisterThumbnail(IntPtr thumb);
        [DllImport("dwmapi.dll")] static extern int DwmUpdateThumbnailProperties(IntPtr thumb, ref THUMBPROPS p);
        [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
        [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
        [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
        [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
        [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
        [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr obj);
        [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr obj);
        [DllImport("gdi32.dll")] static extern int SetStretchBltMode(IntPtr dc, int mode);
        [DllImport("gdi32.dll")] static extern bool SetBrushOrgEx(IntPtr dc, int x, int y, IntPtr old);
        [DllImport("gdi32.dll")] static extern bool StretchBlt(IntPtr dst, int x, int y, int w, int h, IntPtr src, int sx, int sy, int sw, int sh, uint rop);
        [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr dc, ref BITMAPINFO bi, uint usage, out IntPtr bits, IntPtr section, uint offset);
        [StructLayout(LayoutKind.Sequential)]
        struct BITMAPINFO { public int biSize, biWidth, biHeight; public short biPlanes, biBitCount; public int biCompression, biSizeImage, biXPelsPerMeter, biYPelsPerMeter, biClrUsed, biClrImportant; }

        const double Pad = 6;   // frame thickness around the picture
        const double Strip = 26;   // the bottom strip with the label and grip
        readonly TextBlock label = new() { Foreground = new SolidColorBrush(Color.FromRgb(170, 175, 190)), FontSize = 11, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(8, 0, 4, 0), TextTrimming = TextTrimming.CharacterEllipsis };
        readonly Border frame = new();
        readonly Image image = new() { Stretch = Stretch.Uniform };
        readonly TextBlock status = new() { Foreground = Brushes.White, TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(16) };
        readonly ResizeGrip grip = new();
        IntPtr thumb;
        Thread capture;
        volatile bool running;
        volatile int capW, capH;
        WriteableBitmap bmp;
        int busy;
        double startW, startH;
        readonly DispatcherTimer watch = new() { Interval = TimeSpan.FromSeconds(2) };

        public TileWindow()
        {
            // Not see-through: a DWM thumbnail needs an ordinary window to draw into.
            WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize; Topmost = true; ShowInTaskbar = false;
            Background = new SolidColorBrush(Color.FromRgb(12, 13, 18)); Title = "Tweakaroo screen tile";
            var grid = new Grid();
            grid.Children.Add(status);
            grid.Children.Add(image);
            frame.Child = grid;
            // Bottom strip: what's showing, and the resize grip. The live window view never covers it,
            // and it folds away while recording so the stream only shows the picture.
            var strip = new DockPanel { Height = Strip, Background = new SolidColorBrush(Color.FromRgb(20, 22, 30)) };
            grip.HorizontalAlignment = HorizontalAlignment.Right; grip.VerticalAlignment = VerticalAlignment.Bottom;
            DockPanel.SetDock(grip, Dock.Right);
            strip.Children.Add(grip);
            strip.Children.Add(label);
            var root = new DockPanel();
            DockPanel.SetDock(strip, Dock.Bottom);
            root.Children.Add(strip);
            root.Children.Add(frame);
            Content = root;
            Action rec = () => { strip.Visibility = Recording.On ? Visibility.Collapsed : Visibility.Visible; Dispatcher.BeginInvoke(new Action(UpdateThumb), DispatcherPriority.Loaded); };
            Recording.Changed += rec;
            Closed += (_, _) => Recording.Changed -= rec;
            rec();
            grip.Started += () => { startW = Width; startH = Height; };
            grip.Dragged += (dx, dy) => { Width = Math.Max(200, startW + dx); Height = Math.Max(120, startH + dy); };
            grip.Released += () => { Studio.S.TileW = Width; Studio.S.TileH = Height; Studio.Save(); Restart(); };
            SizeChanged += (_, _) => UpdateThumb();
            MouseLeftButtonDown += (_, _) => { try { DragMove(); } catch { } Studio.S.TileX = Left; Studio.S.TileY = Top; Studio.Save(); };
            ContextMenu = Menu();
            SourceInitialized += (_, _) => { Native.MakeToolWindow(this, true); };
            Loaded += (_, _) => Restart();
            Closed += (_, _) => Stop();
            watch.Tick += (_, _) => { if (thumb != IntPtr.Zero && !IsWindow(source.Window)) { Stop(); status.Text = "That window was closed. Right-click to pick another."; } };
            Place();
            Restyle();
        }

        TileSource source;

        public void Place() { Left = Studio.S.TileX; Top = Studio.S.TileY; Width = Studio.S.TileW; Height = Studio.S.TileH; }

        public void Restyle()
        {
            var st = SkinStyle.Current;
            frame.BorderBrush = st.Bevel ? Brushes.Silver : st.Accent;
            frame.BorderThickness = new Thickness(Pad);
        }

        ContextMenu Menu()
        {
            var cm = new ContextMenu();
            cm.Opened += (_, _) =>
            {
                cm.Items.Clear();
                foreach (var src in TileSource.All())
                {
                    var mi = new MenuItem { Header = src.Label };
                    var x = src;
                    mi.Click += (_, _) => { Studio.UseTileSource(x); Restart(); };
                    cm.Items.Add(mi);
                }
                cm.Items.Add(new Separator());
                var hide = new MenuItem { Header = "Hide screen tile" };
                hide.Click += (_, _) => { Studio.S.TileOn = false; Studio.Sync(); };
                cm.Items.Add(hide);
            };
            cm.Items.Add(new MenuItem());   // filled when opened
            return cm;
        }

        /// Finds what to show (the saved monitor, or the saved window by its title) and starts it.
        public void Restart()
        {
            Stop();
            if (!IsLoaded) return;
            var all = TileSource.All();
            source = Studio.S.TileMonitor >= 0
                ? all.FirstOrDefault(x => x.Monitor == Studio.S.TileMonitor)
                : all.FirstOrDefault(x => x.Window != IntPtr.Zero && x.WindowTitle == Studio.S.TileWindowTitle)
                  ?? all.FirstOrDefault(x => x.Window != IntPtr.Zero && !string.IsNullOrEmpty(Studio.S.TileWindowTitle) && x.WindowTitle.Contains(Studio.S.TileWindowTitle, StringComparison.OrdinalIgnoreCase));
            if (source == null) { status.Text = "Right-click to pick a screen or a window to show."; return; }
            status.Text = "";
            label.Text = source.Label + "  ·  right-click to change";
            if (source.Monitor >= 0) StartMonitor(Screen.AllScreens[source.Monitor]);
            else StartWindow(source.Window);
        }

        void StartWindow(IntPtr src)
        {
            image.Source = null;
            if (DwmRegisterThumbnail(Native.Handle(this), src, out thumb) != 0) { thumb = IntPtr.Zero; status.Text = "Windows wouldn't share a view of that window."; return; }
            UpdateThumb();
            watch.Start();
        }

        void UpdateThumb()
        {
            if (thumb == IntPtr.Zero) return;
            double dpi = VisualTreeHelper.GetDpi(this).DpiScaleX;
            int strip = Recording.On ? 0 : (int)(Strip * dpi);
            int pad = (int)(Pad * dpi), w = (int)(ActualWidth * dpi), h = (int)(ActualHeight * dpi) - strip;
            // Keep the window's shape inside the tile (letterboxed).
            Native.FrameBounds(source.Window, out var sr);
            double aspect = sr.H > 0 ? (double)sr.W / sr.H : 16.0 / 9;
            int iw = w - pad * 2, ih = h - pad * 2;
            if (iw <= 0 || ih <= 0) return;
            if (iw / (double)ih > aspect) { int nw = (int)(ih * aspect); var x0 = pad + (iw - nw) / 2; Set(x0, pad, x0 + nw, pad + ih); }
            else { int nh = (int)(iw / aspect); var y0 = pad + (ih - nh) / 2; Set(pad, y0, pad + iw, y0 + nh); }

            void Set(int l, int t, int r, int b)
            {
                var p = new THUMBPROPS { dwFlags = 0x1 | 0x4 | 0x8 | 0x10, rcDestination = new Native.RECT { Left = l, Top = t, Right = r, Bottom = b }, opacity = 255, fVisible = 1, fSourceClientAreaOnly = 0 };
                DwmUpdateThumbnailProperties(thumb, ref p);
            }
        }

        void StartMonitor(Screen mon)
        {
            // The picture is copied at the size it's shown (not full resolution), which keeps it cheap.
            double dpi = VisualTreeHelper.GetDpi(this).DpiScaleX;
            double boxW = Math.Max(1, (ActualWidth - Pad * 2) * dpi), boxH = Math.Max(1, (ActualHeight - Pad * 2 - Strip) * dpi);
            double scale = Math.Min(boxW / mon.Bounds.Width, boxH / mon.Bounds.Height);
            capW = Math.Max(16, (int)(mon.Bounds.Width * scale)); capH = Math.Max(16, (int)(mon.Bounds.Height * scale));
            bmp = new WriteableBitmap(capW, capH, 96, 96, PixelFormats.Bgr32, null);
            image.Source = bmp;
            RenderOptions.SetBitmapScalingMode(image, BitmapScalingMode.Linear);
            running = true;
            var b = mon.Bounds;
            int fps = Math.Clamp(Studio.S.TileFps, 5, 30);
            capture = new Thread(() => Capture(b, capW, capH, fps)) { IsBackground = true, Name = "Tweakaroo screen tile" };
            capture.Start();
        }

        void Capture(PxRect b, int w, int h, int fps)
        {
            IntPtr screen = GetDC(IntPtr.Zero), mem = CreateCompatibleDC(screen);
            var bi = new BITMAPINFO { biSize = 40, biWidth = w, biHeight = -h, biPlanes = 1, biBitCount = 32 };
            IntPtr dib = CreateDIBSection(mem, ref bi, 0, out IntPtr bits, IntPtr.Zero, 0);
            IntPtr old = SelectObject(mem, dib);
            SetStretchBltMode(mem, 4 /*HALFTONE: smooth downscale*/);
            SetBrushOrgEx(mem, 0, 0, IntPtr.Zero);
            var frame = new byte[w * h * 4];
            try
            {
                while (running)
                {
                    long t0 = Environment.TickCount64;
                    if (StretchBlt(mem, 0, 0, w, h, screen, b.X, b.Y, b.Width, b.Height, 0x00CC0020 /*SRCCOPY*/) && Interlocked.CompareExchange(ref busy, 1, 0) == 0)
                    {
                        Marshal.Copy(bits, frame, 0, frame.Length);
                        Dispatcher.BeginInvoke(new Action(() =>
                        {
                            try { if (running && bmp != null && bmp.PixelWidth == w) bmp.WritePixels(new Int32Rect(0, 0, w, h), frame, w * 4, 0); }
                            finally { busy = 0; }
                        }), DispatcherPriority.Render);
                    }
                    int wait = 1000 / fps - (int)(Environment.TickCount64 - t0);
                    if (wait > 0) Thread.Sleep(wait);
                }
            }
            finally
            {
                SelectObject(mem, old); DeleteObject(dib); DeleteDC(mem); ReleaseDC(IntPtr.Zero, screen);
            }
        }

        void Stop()
        {
            running = false;
            capture?.Join(500); capture = null;
            watch.Stop();
            if (thumb != IntPtr.Zero) { DwmUnregisterThumbnail(thumb); thumb = IntPtr.Zero; }
        }
    }
}
