using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;

namespace Tweakaroo
{
    /// `Tweakaroo.exe --smoke-test FOLDER` starts the real app with throwaway settings in that folder, opens
    /// every page of the panel, turns effects and widgets on, flips every Windows setting it knows, restores
    /// them, and saves pictures and results.txt there. The exit code is the number of failures.
    /// It briefly changes the real per-user Windows settings, so it is meant for a test PC.
    static class SmokeTest
    {
        static string folder;
        static int failures;

        static void Say(string line)
        {
            Console.WriteLine(line);
            File.AppendAllText(Path.Combine(folder, "results.txt"), line + Environment.NewLine);
        }

        static void Check(bool good, string what)
        {
            if (!good) failures++;
            Say((good ? "ok    " : "FAIL  ") + what);
        }

        /// Has to run before anything reads a setting, so the settings land in the throwaway folder.
        public static void Prepare(string dir)
        {
            folder = Path.GetFullPath(dir);
            Store.Dir = Path.Combine(folder, "settings");
            if (Directory.Exists(Store.Dir)) Directory.Delete(Store.Dir, true);
            Directory.CreateDirectory(Store.Dir);
            File.Delete(Path.Combine(folder, "results.txt"));
            Store.Save("misc.json", new Misc { AgeConfirmed = true });
        }

        public static async Task<int> Run()
        {
            try { await Steps(); }
            catch (Exception e) { Check(false, "stopped by an error: " + e); }
            finally { try { SystemTweaks.RestoreAll(); } catch { } }
            var log = Path.Combine(Store.Dir, "errors.log");
            Check(!File.Exists(log), "no errors were logged" + (File.Exists(log) ? ":\n" + File.ReadAllText(log) : ""));
            Say(failures == 0 ? "All good." : failures + " failed.");
            return failures;
        }

        static async Task Steps()
        {
            await Task.Delay(3000);
            var panel = Application.Current.Windows.OfType<TweakPanel>().FirstOrDefault();
            Check(panel is { IsVisible: true, ActualWidth: > 500 }, "the panel opens");
            if (panel == null) return;
            for (int i = 0; i < TweakPanel.Tabs.Length; i++)
            {
                panel.GoTo(i);
                await Task.Delay(400);
                string name = TweakPanel.Tabs[i].ToLowerInvariant().Replace(' ', '-');
                Check(SavePicture(panel, $"panel-{i + 1:00}-{name}.png") > 50, $"the {TweakPanel.Tabs[i]} page is drawn");
            }

            // Effects and widgets.
            double x = 40;
            foreach (var kind in new[] { WidgetKind.DigitalClock, WidgetKind.AnalogClock, WidgetKind.Calendar, WidgetKind.Cpu, WidgetKind.Notes })
            {
                Widgets.Saved.Items.Add(new WidgetItem { Kind = kind, X = x, Y = 60, Text = "Water the plants" });
                x += 190;
            }
            Widgets.Refresh();
            AppState.Apply(Theme.All.First(t => t.Id == "arcade"));
            AppState.Update(f => { f.Master = true; f.Wall.Style = WallStyle.SynthGrid; f.Edge.Style = EdgeStyle.Rainbow; });
            panel.WindowState = WindowState.Minimized;
            await Task.Delay(2500);
            var open = Application.Current.Windows;
            Check(open.OfType<WidgetWindow>().Count(w => w.IsVisible) == 5, "five widgets are open");
            Check(open.OfType<FxWindow>().Any(w => w.IsVisible), "the effects overlay is open");
            Check(open.OfType<Window>().Any(w => w.Title == "Tweakaroo desktop" && w.IsVisible), "the animated desktop is open");
            Say("note  the desktop layer behind the icons " + (Native.DesktopLayer() == IntPtr.Zero ? "was not found, so the fallback window is used" : "was found"));
            SaveScreen("screen-effects.png");

            // Every setting is flipped, then put back by the same code as the Restore button.
            var before = Settings();
            foreach (var t in SystemTweaks.Tweaks) SystemTweaks.Set(t, !SystemTweaks.Get(t));
            SystemTweaks.WindowAnimations = !SystemTweaks.WindowAnimations;
            SystemTweaks.TaskbarHidden = true;
            SystemTweaks.IconsHidden = true;
            await Task.Delay(1000);
            var changed = Settings();
            foreach (var t in SystemTweaks.Tweaks)
                Check(changed[t.Key + "\\" + t.Name] != before[t.Key + "\\" + t.Name], "changed: " + t.Title);
            Check(File.ReadAllText(Path.Combine(Store.Dir, "originals.json")).Contains("AppsUseLightTheme"), "the values from before are on disk");
            SystemTweaks.Reload();      // as after a crash: only what is on disk is known
            var left = TweakPanel.RestoreEverything();
            await Task.Delay(1500);
            Check(left.Count == 0, "restore reports no problems" + (left.Count > 0 ? ": " + string.Join(", ", left) : ""));
            var after = Settings();
            foreach (var (k, v) in before) Check(after[k] == v, $"restored: {k} = {v}" + (after[k] == v ? "" : $" (is {after[k]})"));
            Check(!AppState.Fx.UsesOverlay && AppState.Fx.Wall.Style == WallStyle.Off, "every effect is off after restore");
            SaveScreen("screen-restored.png");
        }

        /// Everything Restore promises to put back, read straight from Windows.
        static Dictionary<string, string> Settings()
        {
            var all = new Dictionary<string, string>
            {
                ["taskbar auto-hide"] = Native.TaskbarAutoHide.ToString(),
                ["desktop icons"] = Native.DesktopIconsVisible.ToString(),
                ["window animations"] = Native.WindowAnimations.ToString(),
            };
            foreach (var t in SystemTweaks.Tweaks)
            {
                using var k = Registry.CurrentUser.OpenSubKey(t.Key);
                all[t.Key + "\\" + t.Name] = k?.GetValue(t.Name)?.ToString() ?? "(not set)";
            }
            return all;
        }

        /// Saves a window's contents and returns how many different colours are in it.
        static int SavePicture(Window w, string name)
        {
            w.UpdateLayout();
            var content = (FrameworkElement)w.Content;
            var bmp = new RenderTargetBitmap(Math.Max(1, (int)content.ActualWidth), Math.Max(1, (int)content.ActualHeight), 96, 96, PixelFormats.Pbgra32);
            var v = new DrawingVisual();
            using (var dc = v.RenderOpen())
            {
                var r = new Rect(0, 0, bmp.PixelWidth, bmp.PixelHeight);
                dc.DrawRectangle(w.Background ?? Brushes.Black, null, r);
                dc.DrawRectangle(new VisualBrush(content) { Stretch = Stretch.None }, null, r);
            }
            bmp.Render(v);
            return Write(bmp, name);
        }

        /// The real screen. It may not be available on every test machine, so a failure is only noted.
        static void SaveScreen(string name)
        {
            IntPtr screen = GetDC(IntPtr.Zero), mem = CreateCompatibleDC(screen);
            var b = Screen.PrimaryScreen.Bounds;
            IntPtr bits = CreateCompatibleBitmap(screen, (int)b.Width, (int)b.Height), old = SelectObject(mem, bits);
            try
            {
                if (!BitBlt(mem, 0, 0, (int)b.Width, (int)b.Height, screen, (int)b.X, (int)b.Y, 0x40CC0020)) { Say("note  the screen could not be copied for " + name); return; }
                SelectObject(mem, old);
                Say($"note  {name} has {Write(Imaging.CreateBitmapSourceFromHBitmap(bits, IntPtr.Zero, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions()), name)} colours");
            }
            catch (Exception e) { Say("note  no picture of the screen: " + e.Message); }
            finally { DeleteObject(bits); DeleteDC(mem); ReleaseDC(IntPtr.Zero, screen); }
        }

        static int Write(BitmapSource bmp, string name)
        {
            var png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(bmp));
            using (var f = File.Create(Path.Combine(folder, name))) png.Save(f);
            var flat = new FormatConvertedBitmap(bmp, PixelFormats.Bgr32, null, 0);
            var px = new int[flat.PixelWidth * flat.PixelHeight];
            flat.CopyPixels(px, flat.PixelWidth * 4, 0);
            return px.Select(p => p & 0xFFFFFF).Distinct().Count();
        }

        [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
        [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
        [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
        [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleBitmap(IntPtr dc, int w, int h);
        [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
        [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
        [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
        [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr to, int x, int y, int w, int h, IntPtr from, int fx, int fy, uint how);
    }
}
