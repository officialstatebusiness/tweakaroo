using System;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using Sh = System.Windows.Shapes;

namespace Tweakaroo
{
    /// The corner handle that resizes a streaming piece (camera, chat, screen tile). Drag it and it
    /// reports how far the pointer moved, in screen units. It hides while recording so it never shows
    /// up on stream.
    public sealed class ResizeGrip : System.Windows.Controls.Grid
    {
        Native.POINT start;
        bool dragging;
        public event Action<double, double> Dragged;   // total change since the drag began, in DIPs
        public event Action Released;
        public event Action Started;

        public ResizeGrip()
        {
            Width = 26; Height = 26;
            HorizontalAlignment = HorizontalAlignment.Right; VerticalAlignment = VerticalAlignment.Bottom;
            Cursor = Cursors.SizeNWSE; ToolTip = "Drag to resize";
            Background = Brushes.Transparent;
            var tri = new Sh.Path
            {
                Data = Geometry.Parse("M26,4 L26,26 L4,26 Z"), Fill = new SolidColorBrush(Color.FromArgb(200, 20, 22, 30)),
                Stroke = new SolidColorBrush(AppState.Fx.ColorA.C(0.95)), StrokeThickness = 1.5,
            };
            var lines = new Sh.Path { Data = Geometry.Parse("M24,12 L12,24 M24,18 L18,24"), Stroke = Brushes.White, StrokeThickness = 1.5 };
            Children.Add(tri); Children.Add(lines);
            MouseLeftButtonDown += (_, e) => { Native.GetCursorPos(out start); dragging = true; Started?.Invoke(); CaptureMouse(); e.Handled = true; };
            MouseMove += (_, e) =>
            {
                if (!dragging) return;
                Native.GetCursorPos(out var p);
                double dpi = VisualTreeHelper.GetDpi(this).DpiScaleX;
                Dragged?.Invoke((p.X - start.X) / dpi, (p.Y - start.Y) / dpi);
            };
            MouseLeftButtonUp += (_, e) => { if (!dragging) return; dragging = false; ReleaseMouseCapture(); Released?.Invoke(); e.Handled = true; };
            Action sync = () => Visibility = Recording.On ? Visibility.Hidden : Visibility.Visible;
            Recording.Changed += sync;
            Unloaded += (_, _) => Recording.Changed -= sync;
            sync();
        }
    }
}
