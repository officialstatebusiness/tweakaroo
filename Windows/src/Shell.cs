using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Tweakaroo
{
    /// A rectangle in screen pixels.
    public struct PxRect
    {
        public int X, Y, Width, Height;
        public PxRect(int x, int y, int w, int h) { X = x; Y = y; Width = w; Height = h; }
        public int Left => X;
        public int Top => Y;
        public int Right => X + Width;
        public int Bottom => Y + Height;
    }

    /// The displays, read straight from Windows (no WinForms needed).
    public sealed class Screen
    {
        public PxRect Bounds, WorkingArea;
        public bool Primary;

        [StructLayout(LayoutKind.Sequential)] struct MONITORINFO { public int cbSize; public Native.RECT rcMonitor, rcWork; public uint dwFlags; }
        delegate bool MonitorEnum(IntPtr mon, IntPtr hdc, IntPtr rc, IntPtr data);
        [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnum f, IntPtr data);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfo(IntPtr mon, ref MONITORINFO mi);
        [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);

        static PxRect R(Native.RECT r) => new(r.Left, r.Top, r.W, r.H);

        public static Screen[] AllScreens
        {
            get
            {
                var list = new List<Screen>();
                EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (m, _, _, _) =>
                {
                    var mi = new MONITORINFO { cbSize = Marshal.SizeOf<MONITORINFO>() };
                    if (GetMonitorInfo(m, ref mi)) list.Add(new Screen { Bounds = R(mi.rcMonitor), WorkingArea = R(mi.rcWork), Primary = (mi.dwFlags & 1) != 0 });
                    return true;
                }, IntPtr.Zero);
                if (list.Count == 0) list.Add(new Screen { Bounds = new PxRect(0, 0, GetSystemMetrics(0), GetSystemMetrics(1)), WorkingArea = new PxRect(0, 0, GetSystemMetrics(0), GetSystemMetrics(1)), Primary = true });
                return list.ToArray();
            }
        }

        public static Screen PrimaryScreen => Array.Find(AllScreens, s => s.Primary) ?? AllScreens[0];

        public static PxRect VirtualScreen => new(GetSystemMetrics(76), GetSystemMetrics(77), GetSystemMetrics(78), GetSystemMetrics(79));
    }

    /// The notification-area icon and its menu, using the shell's own Shell_NotifyIcon.
    public sealed class TrayIcon : IDisposable
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct NOTIFYICONDATA
        {
            public int cbSize; public IntPtr hWnd; public uint uID, uFlags, uCallbackMessage; public IntPtr hIcon;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string szTip;
            public uint dwState, dwStateMask;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string szInfo;
            public uint uVersion;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string szInfoTitle;
            public uint dwInfoFlags; public Guid guidItem; public IntPtr hBalloonIcon;
        }
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern bool Shell_NotifyIcon(uint msg, ref NOTIFYICONDATA d);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern uint ExtractIconEx(string file, int index, IntPtr[] large, IntPtr[] small, uint n);
        [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);

        const uint WM_CALLBACK = 0x8001;
        readonly HwndSource host;
        readonly uint taskbarCreated = RegisterWindowMessage("TaskbarCreated");
        readonly IntPtr icon;
        public Action LeftClick;
        public Action BalloonClick;
        public Func<ContextMenu> Menu;

        public TrayIcon(string tip)
        {
            host = new HwndSource(new HwndSourceParameters("TweakarooTray") { Width = 0, Height = 0, WindowStyle = 0 });
            host.AddHook(Hook);
            var small = new IntPtr[1];
            ExtractIconEx(Environment.ProcessPath, 0, null, small, 1);
            icon = small[0];
            Add(tip);
        }

        void Add(string tip)
        {
            var d = new NOTIFYICONDATA { cbSize = Marshal.SizeOf<NOTIFYICONDATA>(), hWnd = host.Handle, uID = 1, uFlags = 1 | 2 | 4, uCallbackMessage = WM_CALLBACK, hIcon = icon, szTip = tip };
            Shell_NotifyIcon(0 /*NIM_ADD*/, ref d);
        }

        IntPtr Hook(IntPtr h, int msg, IntPtr w, IntPtr l, ref bool handled)
        {
            if (msg == WM_CALLBACK)
            {
                int ev = l.ToInt32() & 0xFFFF;
                if (ev == 0x0202 /*LBUTTONUP*/) LeftClick?.Invoke();
                if (ev == 0x0405 /*NIN_BALLOONUSERCLICK*/) BalloonClick?.Invoke();
                if (ev == 0x0205 /*RBUTTONUP*/ && Menu != null)
                {
                    // The menu only closes on an outside click if Tweakaroo owns the foreground.
                    Native.SetForegroundWindow(host.Handle);
                    var m = Menu();
                    m.Placement = System.Windows.Controls.Primitives.PlacementMode.MousePoint;
                    m.IsOpen = true;
                }
                handled = true;
            }
            else if (msg == taskbarCreated) { Add("Tweakaroo"); DesktopLayer.Rebuild(); }   // Explorer restarted: put the icon and the animated desktop back
            return IntPtr.Zero;
        }

        // Shows a notification from Tweakaroo's own icon (Windows presents it as a
        // regular notification); clicking it raises BalloonClick.
        public void Balloon(string title, string text)
        {
            var d = new NOTIFYICONDATA { cbSize = Marshal.SizeOf<NOTIFYICONDATA>(), hWnd = host.Handle, uID = 1, uFlags = 0x10 /*NIF_INFO*/,
                                         szInfoTitle = title.Length > 63 ? title[..63] : title, szInfo = text.Length > 255 ? text[..255] : text, dwInfoFlags = 1 /*NIIF_INFO*/ };
            Shell_NotifyIcon(1 /*NIM_MODIFY*/, ref d);
        }

        public void Dispose()
        {
            var d = new NOTIFYICONDATA { cbSize = Marshal.SizeOf<NOTIFYICONDATA>(), hWnd = host.Handle, uID = 1 };
            Shell_NotifyIcon(2 /*NIM_DELETE*/, ref d);
            if (icon != IntPtr.Zero) DestroyIcon(icon);
            host.Dispose();
        }
    }

    public static class Dialogs
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct CHOOSECOLOR { public int lStructSize; public IntPtr hwndOwner, hInstance; public int rgbResult; public IntPtr lpCustColors; public int Flags; public IntPtr lCustData, lpfnHook, lpTemplateName; }
        [DllImport("comdlg32.dll", CharSet = CharSet.Unicode)] static extern bool ChooseColor(ref CHOOSECOLOR c);
        static readonly IntPtr custom = Marshal.AllocHGlobal(16 * 4);

        /// Windows' own colour picker. Returns null if cancelled.
        public static RGB? PickColour(Window owner, RGB start)
        {
            int cref = (int)(Math.Round(start.R * 255)) | ((int)Math.Round(start.G * 255) << 8) | ((int)Math.Round(start.B * 255) << 16);
            var c = new CHOOSECOLOR { lStructSize = Marshal.SizeOf<CHOOSECOLOR>(), hwndOwner = owner != null ? Native.Handle(owner) : IntPtr.Zero, rgbResult = cref, lpCustColors = custom, Flags = 0x1 | 0x2 /*RGBINIT | FULLOPEN*/ };
            if (!ChooseColor(ref c)) return null;
            return new RGB((c.rgbResult & 0xFF) / 255.0, ((c.rgbResult >> 8) & 0xFF) / 255.0, ((c.rgbResult >> 16) & 0xFF) / 255.0);
        }
    }

    public static class FileIcons
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct SHFILEINFO { public IntPtr hIcon; public int iIcon; public uint attrs; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string name; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 80)] public string type; }
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SHGetFileInfo(string path, uint attrs, ref SHFILEINFO info, uint size, uint flags);
        [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);

        /// The icon Explorer shows for a file or folder.
        public static ImageSource Get(string path)
        {
            var info = new SHFILEINFO();
            if (SHGetFileInfo(path, 0, ref info, (uint)Marshal.SizeOf<SHFILEINFO>(), 0x100 /*SHGFI_ICON*/) == IntPtr.Zero || info.hIcon == IntPtr.Zero) return null;
            try
            {
                var img = Imaging.CreateBitmapSourceFromHIcon(info.hIcon, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
                img.Freeze();
                return img;
            }
            finally { DestroyIcon(info.hIcon); }
        }
    }
}
