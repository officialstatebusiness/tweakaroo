using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows;
using System.Windows.Interop;

namespace Tweakaroo
{
    /// Plain Win32 calls. Everything here reads state or changes Tweakaroo's own windows, apart from
    /// the per-user shell settings in Shell* (taskbar auto-hide, desktop icons) that Takeover toggles.
    /// Nothing is injected into other programs (the only event hooks are out-of-process ones, in FrontBorder).
    public static class Native
    {
        [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; public int W => Right - Left; public int H => Bottom - Top; }

        [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
        [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vKey);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
        [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] public static extern IntPtr SetWindowLongPtr(IntPtr h, int i, IntPtr v);
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
        [DllImport("user32.dll")] public static extern IntPtr SetParent(IntPtr child, IntPtr parent);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string name);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string name);
        [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
        [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] public static extern bool RedrawWindow(IntPtr h, IntPtr rc, IntPtr rgn, uint flags);
        [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
        [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr h, int id);
        [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
        [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr h, uint flags);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool GetMonitorInfo(IntPtr mon, ref MONITORINFO mi);
        [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool SystemParametersInfo(uint action, uint param, ref ANIMATIONINFO info, uint winIni);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, string l, uint flags, uint timeout, out IntPtr result);

        public delegate bool EnumProc(IntPtr h, IntPtr l);
        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);

        [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);
        [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int v, int size);

        [DllImport("shell32.dll")] public static extern UIntPtr SHAppBarMessage(uint msg, ref APPBARDATA data);

        [DllImport("kernel32.dll")] public static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
        [DllImport("kernel32.dll")] public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX m);
        [DllImport("kernel32.dll")] public static extern bool GetSystemPowerStatus(out SYSTEM_POWER_STATUS s);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct MONITORINFO { public int cbSize; public RECT rcMonitor, rcWork; public uint dwFlags; }

        [StructLayout(LayoutKind.Sequential)]
        public struct APPBARDATA { public int cbSize; public IntPtr hWnd; public uint uCallbackMessage, uEdge; public RECT rc; public IntPtr lParam; }

        [StructLayout(LayoutKind.Sequential)]
        public struct MEMORYSTATUSEX { public uint dwLength, dwMemoryLoad; public ulong ullTotalPhys, ullAvailPhys, ullTotalPageFile, ullAvailPageFile, ullTotalVirtual, ullAvailVirtual, ullAvailExtendedVirtual; }

        [StructLayout(LayoutKind.Sequential)]
        public struct SYSTEM_POWER_STATUS { public byte ACLineStatus, BatteryFlag, BatteryLifePercent, SystemStatusFlag; public int BatteryLifeTime, BatteryFullLifeTime; }

        [StructLayout(LayoutKind.Sequential)]
        public struct ANIMATIONINFO { public uint cbSize; public int iMinAnimate; }

        [StructLayout(LayoutKind.Sequential)]
        public struct INPUT { public uint type; public KEYBDINPUT ki; public long pad1; }
        [StructLayout(LayoutKind.Sequential)]
        public struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }

        public const int GWL_EXSTYLE = -20, GWL_STYLE = -16;
        public const long WS_EX_TRANSPARENT = 0x20, WS_EX_TOOLWINDOW = 0x80, WS_EX_LAYERED = 0x80000, WS_EX_NOACTIVATE = 0x8000000, WS_EX_TOPMOST = 0x8, WS_EX_APPWINDOW = 0x40000;
        public const long WS_CHILD = 0x40000000, WS_POPUP = 0x80000000;
        public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1), HWND_BOTTOM = new IntPtr(1), HWND_NOTOPMOST = new IntPtr(-2);
        public const uint SWP_NOSIZE = 1, SWP_NOMOVE = 2, SWP_NOZORDER = 4, SWP_NOACTIVATE = 0x10, SWP_SHOWWINDOW = 0x40, SWP_FRAMECHANGED = 0x20;

        public static IntPtr Handle(Window w) => new WindowInteropHelper(w).EnsureHandle();

        /// Overlay windows: never take focus, never in Alt+Tab, clicks pass straight through.
        public static void MakeClickThrough(Window w, bool topmost = true)
        {
            var h = Handle(w);
            long ex = GetWindowLongPtr(h, GWL_EXSTYLE).ToInt64();
            ex |= WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED;
            ex &= ~WS_EX_APPWINDOW;
            SetWindowLongPtr(h, GWL_EXSTYLE, new IntPtr(ex));
            if (topmost) SetWindowPos(h, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }

        /// Keeps a window out of Alt+Tab and the taskbar and stops it stealing focus when shown.
        public static void MakeToolWindow(Window w, bool noActivate)
        {
            var h = Handle(w);
            long ex = GetWindowLongPtr(h, GWL_EXSTYLE).ToInt64();
            ex |= WS_EX_TOOLWINDOW;
            if (noActivate) ex |= WS_EX_NOACTIVATE;
            ex &= ~WS_EX_APPWINDOW;
            SetWindowLongPtr(h, GWL_EXSTYLE, new IntPtr(ex));
        }

        public static void PlacePixels(Window w, PxRect r, IntPtr after, uint extra = 0)
        {
            SetWindowPos(Handle(w), after, r.X, r.Y, r.Width, r.Height, SWP_NOACTIVATE | extra | (after == IntPtr.Zero ? SWP_NOZORDER : 0));
        }

        public static string Title(IntPtr h)
        {
            int n = GetWindowTextLength(h);
            if (n <= 0) return "";
            var sb = new StringBuilder(n + 1);
            GetWindowText(h, sb, sb.Capacity);
            return sb.ToString();
        }

        public static string ClassOf(IntPtr h)
        {
            var sb = new StringBuilder(256);
            GetClassName(h, sb, sb.Capacity);
            return sb.ToString();
        }

        public static bool IsCloaked(IntPtr h) => DwmGetWindowAttribute(h, 14, out int c, 4) == 0 && c != 0;

        /// The window's visible bounds without the invisible resize border.
        public static bool FrameBounds(IntPtr h, out RECT r)
        {
            if (DwmGetWindowAttribute(h, 9, out r, Marshal.SizeOf<RECT>()) == 0) return true;
            return GetWindowRect(h, out r);
        }

        public static uint ProcessId(IntPtr h) { GetWindowThreadProcessId(h, out uint pid); return pid; }

        /// Top-level windows a person would think of as "open apps" (what a taskbar lists).
        public static List<IntPtr> AppWindows()
        {
            var list = new List<IntPtr>();
            uint me = (uint)Environment.ProcessId;
            EnumWindows((h, _) =>
            {
                if (!IsWindowVisible(h) || GetWindow(h, 4 /*GW_OWNER*/) != IntPtr.Zero) return true;
                long ex = GetWindowLongPtr(h, GWL_EXSTYLE).ToInt64();
                if ((ex & WS_EX_TOOLWINDOW) != 0 && (ex & WS_EX_APPWINDOW) == 0) return true;
                if (GetWindowTextLength(h) == 0 || IsCloaked(h) || ProcessId(h) == me) return true;
                var cls = ClassOf(h);
                if (cls == "Progman" || cls == "WorkerW" || cls == "Shell_TrayWnd") return true;
                list.Add(h);
                return true;
            }, IntPtr.Zero);
            return list;
        }

        public static void Activate(IntPtr h)
        {
            if (IsIconic(h)) ShowWindow(h, 9 /*SW_RESTORE*/);
            SetForegroundWindow(h);
        }

        public static PxRect MonitorBounds(IntPtr h, bool work = false)
        {
            var mi = new MONITORINFO { cbSize = Marshal.SizeOf<MONITORINFO>() };
            GetMonitorInfo(MonitorFromWindow(h, 2), ref mi);
            var r = work ? mi.rcWork : mi.rcMonitor;
            return new PxRect(r.Left, r.Top, r.W, r.H);
        }

        /// True when the front window covers its whole screen (a game or a full-screen video).
        public static bool ForegroundIsFullScreen()
        {
            var h = GetForegroundWindow();
            if (h == IntPtr.Zero || ProcessId(h) == (uint)Environment.ProcessId) return false;
            var cls = ClassOf(h);
            if (cls == "Progman" || cls == "WorkerW" || cls == "Shell_TrayWnd") return false;
            if (!GetWindowRect(h, out var r)) return false;
            var m = MonitorBounds(h);
            return r.Left <= m.Left && r.Top <= m.Top && r.Right >= m.Right && r.Bottom >= m.Bottom;
        }

        // ---- Desktop layer: the window behind the desktop icons that wallpaper apps draw into ----

        public static IntPtr DesktopLayer()
        {
            IntPtr progman = FindWindow("Progman", null);
            if (progman == IntPtr.Zero) return IntPtr.Zero;
            // Asks the shell to split the wallpaper into its own window (the shell itself does this when
            // it fades between wallpapers). Nothing is changed in the shell's files or settings.
            SendMessageTimeout(progman, 0x052C, new IntPtr(0xD), new IntPtr(1), 0, 1000, out _);
            SendMessageTimeout(progman, 0x052C, IntPtr.Zero, IntPtr.Zero, 0, 1000, out _);
            // Newer Windows 11 keeps it inside Progman. That is looked at first, because there the search below
            // could pick up some other program's window that happens to have the same class.
            IntPtr worker = FindWindowEx(progman, IntPtr.Zero, "WorkerW", null);
            if (worker != IntPtr.Zero) return worker;
            EnumWindows((top, _) =>
            {
                if (FindWindowEx(top, IntPtr.Zero, "SHELLDLL_DefView", null) != IntPtr.Zero)
                    worker = FindWindowEx(IntPtr.Zero, top, "WorkerW", null);
                return true;
            }, IntPtr.Zero);
            return worker;
        }

        public static void RepaintDesktop()
        {
            var w = DesktopLayer();
            if (w != IntPtr.Zero) RedrawWindow(w, IntPtr.Zero, IntPtr.Zero, 0x0001 | 0x0004 | 0x0080 | 0x0100);
        }

        // ---- Per-user shell settings used by Takeover ----

        public static bool TaskbarAutoHide
        {
            get
            {
                var d = new APPBARDATA { cbSize = Marshal.SizeOf<APPBARDATA>() };
                return ((ulong)SHAppBarMessage(4 /*ABM_GETSTATE*/, ref d) & 1) != 0;
            }
            set
            {
                var d = new APPBARDATA { cbSize = Marshal.SizeOf<APPBARDATA>(), hWnd = FindWindow("Shell_TrayWnd", null), lParam = new IntPtr(value ? 1 : 2) };
                SHAppBarMessage(10 /*ABM_SETSTATE*/, ref d);
            }
        }

        static IntPtr DefView()
        {
            IntPtr found = IntPtr.Zero;
            var progman = FindWindow("Progman", null);
            found = FindWindowEx(progman, IntPtr.Zero, "SHELLDLL_DefView", null);
            if (found != IntPtr.Zero) return found;
            EnumWindows((top, _) =>
            {
                var d = FindWindowEx(top, IntPtr.Zero, "SHELLDLL_DefView", null);
                if (d != IntPtr.Zero) { found = d; return false; }
                return true;
            }, IntPtr.Zero);
            return found;
        }

        /// Same switch as right-click Desktop › View › Show desktop icons.
        public static bool DesktopIconsVisible
        {
            get
            {
                var list = FindWindowEx(DefView(), IntPtr.Zero, "SysListView32", null);
                return list == IntPtr.Zero || IsWindowVisible(list);
            }
            set
            {
                if (DesktopIconsVisible == value) return;
                var d = DefView();
                if (d != IntPtr.Zero) SendMessage(d, 0x0111 /*WM_COMMAND*/, new IntPtr(0x7402), IntPtr.Zero);
            }
        }

        [DllImport("shell32.dll")] static extern void SHGetSetSettings(byte[] state, uint mask, [MarshalAs(UnmanagedType.Bool)] bool set);

        /// File Explorer keeps its own copy of this setting and writes it back whenever it saves, for example when
        /// the desktop icons are hidden. So it is told through Windows, not only through the registry.
        public static void ShowFileExtensions(bool show)
        {
            var state = new byte[64];                       // SHELLSTATE (32 bytes), with room to spare
            SHGetSetSettings(state, 0x2 /*SSF_SHOWEXTENSIONS*/, false);
            if (show) state[0] |= 0x2; else state[0] &= 0xFD;   // fShowExtensions is the second bit
            SHGetSetSettings(state, 0x2, true);
        }

        public static void BroadcastSettingChange(string area)
        {
            SendMessageTimeout(new IntPtr(0xFFFF), 0x001A, IntPtr.Zero, area, 2, 1000, out _);
        }

        public static bool WindowAnimations
        {
            get { var a = new ANIMATIONINFO { cbSize = 8 }; SystemParametersInfo(0x0048, 8, ref a, 0); return a.iMinAnimate != 0; }
            set { var a = new ANIMATIONINFO { cbSize = 8, iMinAnimate = value ? 1 : 0 }; SystemParametersInfo(0x0049, 8, ref a, 3); }
        }

        /// Presses a key combination (used for the recorder built into Windows).
        public static void PressKeys(params ushort[] vks)
        {
            var list = new List<INPUT>();
            foreach (var vk in vks) list.Add(new INPUT { type = 1, ki = new KEYBDINPUT { wVk = vk } });
            for (int i = vks.Length - 1; i >= 0; i--) list.Add(new INPUT { type = 1, ki = new KEYBDINPUT { wVk = vks[i], dwFlags = 2 } });
            SendInput((uint)list.Count, list.ToArray(), Marshal.SizeOf<INPUT>());
        }
    }
}
