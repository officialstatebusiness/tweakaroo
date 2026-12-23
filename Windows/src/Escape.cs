using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;

namespace Tweakaroo
{
    /// Everything that takes over the screen (scenes, arrange modes, widget peek, the boot splash)
    /// registers here. While at least one is up, Escape is a global hotkey that closes the newest one,
    /// from anywhere. The rest of the time Escape is left alone for other apps.
    public static class EscapeKey
    {
        sealed class Entry { public string Id; public Action Close; }
        static readonly List<Entry> stack = new();
        static HwndSource host;
        static bool registered;
        const int Id = 2;

        [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
        [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);

        /// Escape will run close (once). Pushing the same id again replaces the old entry.
        public static void Push(string id, Action close)
        {
            stack.RemoveAll(e => e.Id == id);
            stack.Add(new Entry { Id = id, Close = close });
            Sync();
        }

        /// The thing closed by other means (its X, a timer, a button): stop listening for it.
        public static void Pop(string id)
        {
            stack.RemoveAll(e => e.Id == id);
            Sync();
        }

        public static bool Has(string id) => stack.Exists(e => e.Id == id);

        /// Closes the newest one, as if Escape was pressed.
        public static bool CloseTop()
        {
            if (stack.Count == 0) return false;
            var top = stack[^1];
            stack.RemoveAt(stack.Count - 1);
            Sync();
            top.Close();
            return true;
        }

        static void Sync()
        {
            if (host == null)
            {
                host = new HwndSource(new HwndSourceParameters("TweakarooEscape") { Width = 0, Height = 0, WindowStyle = 0 });
                host.AddHook((IntPtr h, int msg, IntPtr w, IntPtr l, ref bool handled) =>
                {
                    if (msg == 0x0312 && w.ToInt32() == Id) { handled = true; CloseTop(); }
                    return IntPtr.Zero;
                });
            }
            bool want = stack.Count > 0;
            if (want == registered) return;
            registered = want && RegisterHotKey(host.Handle, Id, 0x4000 /*no repeat*/, 0x1B /*Esc*/);
            if (!want) UnregisterHotKey(host.Handle, Id);
        }
    }

    /// Screen recording state as far as Tweakaroo knows (it starts and stops the built-in recorder).
    public static class Recording
    {
        public static bool On { get; private set; }
        public static event Action Changed;
        public static void Set(bool on) { if (On == on) return; On = on; Changed?.Invoke(); }
    }

    /// A clear round X in the top-right corner of a screen. It is its own small window that screen
    /// capture is told to leave out, and it hides while Tweakaroo is recording, so it never ends up in
    /// a recording or a stream.
    public sealed class CloseBadge : Window
    {
        [DllImport("user32.dll")] static extern bool SetWindowDisplayAffinity(IntPtr h, uint affinity);
        readonly Action onClose;
        readonly Action recordingChanged;

        public CloseBadge(Screen screen, string label, Action close)
        {
            onClose = close;
            WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; Topmost = true;
            ShowInTaskbar = false; ShowActivated = false; ResizeMode = ResizeMode.NoResize; SizeToContent = SizeToContent.WidthAndHeight;
            Title = "Close";
            var text = new StackPanel { Orientation = Orientation.Horizontal };
            text.Children.Add(new TextBlock { Text = "✕", FontSize = 18, FontWeight = FontWeights.Bold, Foreground = Brushes.White, VerticalAlignment = VerticalAlignment.Center });
            if (!string.IsNullOrEmpty(label)) text.Children.Add(new TextBlock { Text = "  " + label + "  ·  Esc", FontSize = 13, Foreground = Brushes.White, VerticalAlignment = VerticalAlignment.Center });
            var b = new Border
            {
                Child = text, Background = new SolidColorBrush(Color.FromArgb(215, 20, 22, 30)), BorderBrush = new SolidColorBrush(AppState.Fx.ColorA.C(0.9)),
                BorderThickness = new Thickness(1.5), CornerRadius = new CornerRadius(22), Padding = new Thickness(14, 9, 14, 9), Cursor = Cursors.Hand,
                ToolTip = "Close (Esc)",
            };
            b.MouseLeftButtonUp += (_, _) => onClose();
            Content = b;
            SourceInitialized += (_, _) =>
            {
                Native.MakeToolWindow(this, true);
                SetWindowDisplayAffinity(Native.Handle(this), 0x11 /*WDA_EXCLUDEFROMCAPTURE, Windows 10 2004+*/);
            };
            // Sit in the top-right corner of the screen once the size is known.
            ContentRendered += (_, _) =>
            {
                double dpi = VisualTreeHelper.GetDpi(this).DpiScaleX;
                int w = (int)(ActualWidth * dpi), h = (int)(ActualHeight * dpi), m = (int)(18 * dpi);
                Native.SetWindowPos(Native.Handle(this), Native.HWND_TOPMOST, screen.Bounds.Right - w - m, screen.Bounds.Top + m, w, h, Native.SWP_NOACTIVATE);
                recordingChanged();
            };
            recordingChanged = () => Visibility = Recording.On ? Visibility.Hidden : Visibility.Visible;
            Recording.Changed += recordingChanged;
            Closed += (_, _) => Recording.Changed -= recordingChanged;
            KeyDown += (_, e) => { if (e.Key == Key.Escape) onClose(); };
        }

        /// Shows a badge, or nothing while recording (it appears if recording stops).
        public static CloseBadge Show(Screen screen, string label, Action close)
        {
            var b = new CloseBadge(screen, label, close);
            b.Show();
            return b;
        }
    }
}
