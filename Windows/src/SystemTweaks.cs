using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using Microsoft.Win32;

namespace Tweakaroo
{
    /// Takeover and Windows-look settings. Every change here is an ordinary per-user setting (the same
    /// ones the Settings app and right-click menus change). Nothing needs administrator rights, no system
    /// file is touched, and the value before Tweakaroo changed it is remembered so Restore puts it back.
    public class Originals
    {
        public bool? TaskbarAutoHide { get; set; }
        public bool? DesktopIcons { get; set; }
        public Dictionary<string, int?> Registry { get; set; } = new();
        public bool? WindowAnimations { get; set; }
    }

    public static class SystemTweaks
    {
        static Originals orig = Store.Load<Originals>("originals.json");
        static bool Save() => Store.Save("originals.json", orig);

        /// Forgets what is in memory and reads the file again (for the smoke test).
        internal static void Reload() => orig = Store.Load<Originals>("originals.json");

        // ---- Takeover ----

        public static bool TaskbarHidden
        {
            get => Native.TaskbarAutoHide;
            set
            {
                orig.TaskbarAutoHide ??= Native.TaskbarAutoHide;
                if (!Save()) return;     // never change what could not be remembered
                Native.TaskbarAutoHide = value || orig.TaskbarAutoHide == true;
            }
        }

        public static bool IconsHidden
        {
            get => !Native.DesktopIconsVisible;
            set
            {
                orig.DesktopIcons ??= Native.DesktopIconsVisible;
                if (!Save()) return;
                Native.DesktopIconsVisible = !value && orig.DesktopIcons != false;
            }
        }

        // ---- Windows look (per-user registry values) ----

        public class Tweak
        {
            public string Key, Name, Title, Detail, Area;
            public int On, Off, Default;
            public bool NeedsShellRestart;
        }

        const string Personalize = @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
        const string Advanced = @"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced";
        const string Dwm = @"Software\Microsoft\Windows\DWM";

        public static readonly Tweak[] Tweaks =
        {
            new() { Key = Personalize, Name = "AppsUseLightTheme", Title = "Dark apps", Detail = "Apps that follow the system draw in dark mode.", On = 0, Off = 1, Default = 1, Area = "ImmersiveColorSet" },
            new() { Key = Personalize, Name = "SystemUsesLightTheme", Title = "Dark taskbar and Start", Detail = "The stock taskbar, Start and notifications in dark mode.", On = 0, Off = 1, Default = 1, Area = "ImmersiveColorSet" },
            new() { Key = Personalize, Name = "EnableTransparency", Title = "See-through panels", Detail = "The frosted-glass look on the taskbar and Start.", On = 1, Off = 0, Default = 1, Area = "ImmersiveColorSet" },
            new() { Key = Personalize, Name = "ColorPrevalence", Title = "Accent colour on taskbar and Start", Detail = "Tints the stock taskbar with your accent colour (needs dark taskbar).", On = 1, Off = 0, Default = 0, Area = "ImmersiveColorSet" },
            new() { Key = Dwm, Name = "ColorPrevalence", Title = "Accent colour on title bars", Detail = "Window title bars and borders use your accent colour.", On = 1, Off = 0, Default = 0, Area = "ImmersiveColorSet" },
            new() { Key = Advanced, Name = "TaskbarAl", Title = "Taskbar buttons on the left", Detail = "Windows 11: line the stock taskbar up on the left instead of the middle.", On = 0, Off = 1, Default = 1, Area = "TraySettings" },
            new() { Key = Advanced, Name = "HideFileExt", Title = "Show file name extensions", Detail = "File Explorer shows .txt, .png and so on.", On = 0, Off = 1, Default = 1, Area = "", NeedsShellRestart = true },
            new() { Key = Advanced, Name = "TaskbarSmallIcons", Title = "Small taskbar buttons", Detail = "Windows 10 only.", On = 1, Off = 0, Default = 0, Area = "TraySettings" },
        };

        public static bool Get(Tweak t)
        {
            using var k = Registry.CurrentUser.OpenSubKey(t.Key);
            var v = k?.GetValue(t.Name) as int? ?? t.Default;
            return v == t.On;
        }

        public static void Set(Tweak t, bool on)
        {
            string id = t.Key + "\\" + t.Name;
            if (!orig.Registry.ContainsKey(id))
            {
                using var r = Registry.CurrentUser.OpenSubKey(t.Key);
                object old = r?.GetValue(t.Name);
                if (old != null && old is not int) return;     // not a value Windows writes here, and Restore could not put it back
                orig.Registry[id] = old as int?;
                if (!Save()) { orig.Registry.Remove(id); return; }
            }
            if (t.Name == "HideFileExt") Native.ShowFileExtensions(on);      // first, so Windows sees it change
            using (var k = Registry.CurrentUser.CreateSubKey(t.Key)) k.SetValue(t.Name, on ? t.On : t.Off, RegistryValueKind.DWord);
            Native.BroadcastSettingChange(t.Area ?? "");
        }

        public static bool WindowAnimations
        {
            get => Native.WindowAnimations;
            set { orig.WindowAnimations ??= Native.WindowAnimations; if (!Save()) return; Native.WindowAnimations = value; }
        }

        /// Restarts File Explorer (the desktop and stock taskbar), which some settings need to show.
        public static void RestartShell()
        {
            try
            {
                foreach (var p in Process.GetProcessesByName("explorer")) { try { p.Kill(); } catch { } }
                System.Threading.Thread.Sleep(800);
                if (Process.GetProcessesByName("explorer").Length == 0) Process.Start(new ProcessStartInfo("explorer.exe") { UseShellExecute = true });
            }
            catch { }
        }

        /// Puts every setting Tweakaroo changed back to how it was before, and returns what could not be
        /// put back. Those stay remembered, so Restore can be tried again.
        public static List<string> RestoreAll()
        {
            var left = new List<string>();
            bool Try(string what, Action a) { try { a(); return true; } catch { left.Add(what); return false; } }
            if (orig.TaskbarAutoHide is bool a && Try("taskbar", () => Native.TaskbarAutoHide = a)) orig.TaskbarAutoHide = null;
            if (orig.DesktopIcons is bool d && Try("desktop icons", () => Native.DesktopIconsVisible = d)) orig.DesktopIcons = null;
            if (orig.WindowAnimations is bool w && Try("window animations", () => Native.WindowAnimations = w)) orig.WindowAnimations = null;
            foreach (var (id, val) in orig.Registry.ToList())
            {
                int cut = id.LastIndexOf('\\');
                string key = id.Substring(0, cut), name = id.Substring(cut + 1);
                if (Try(name, () =>
                {
                    if (name == "HideFileExt") Native.ShowFileExtensions(val == 0);     // first: it writes the value too
                    using var k = Registry.CurrentUser.CreateSubKey(key);
                    if (val is int v) k.SetValue(name, v, RegistryValueKind.DWord); else k.DeleteValue(name, false);
                })) orig.Registry.Remove(id);
            }
            Native.BroadcastSettingChange("ImmersiveColorSet");
            Native.BroadcastSettingChange("TraySettings");
            Save();
            return left;
        }

        /// The stock taskbar and desktop icons come back when Tweakaroo quits, so nothing is left hidden.
        public static void RestoreTakeover()
        {
            if (orig.TaskbarAutoHide is bool a) Native.TaskbarAutoHide = a;
            if (orig.DesktopIcons is bool d) Native.DesktopIconsVisible = d;
            orig.TaskbarAutoHide = null; orig.DesktopIcons = null;
            Save();
        }

        // ---- Start with Windows ----

        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

        public static bool StartAtLogin
        {
            get { using var k = Registry.CurrentUser.OpenSubKey(RunKey); return k?.GetValue("Tweakaroo") != null; }
            set
            {
                using var k = Registry.CurrentUser.CreateSubKey(RunKey);
                if (value) k.SetValue("Tweakaroo", "\"" + Environment.ProcessPath + "\" --background");
                else k.DeleteValue("Tweakaroo", false);
            }
        }
    }
}
