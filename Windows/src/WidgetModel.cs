using System;
using System.Collections.Generic;
using System.Linq;

namespace Tweakaroo
{
    // What widgets.json holds. No window code here, so the unit tests can load it on any system.

    public enum WidgetKind
    {
        DigitalClock, AnalogClock, Date, Calendar, WorldClock,
        Stopwatch, FocusTimer, Cpu, Memory, Disk,
        Battery, Network, Uptime, SysInfo, Notes,
        Todo, Launcher, DesktopBundle, DownloadsBundle, Radar,
        OnlineVideo, WebPage, Dictionary, Thesaurus, WordOfDay,
        Picture, VideoLoop, Gif, Character, Stash,
        Countdown, Quote, Dice, Moon, Clipboard,
        Screenshots, Palette, Calculator, Habits, Marquee,
        Chibi,
    }

    public enum WidgetForm { Small, Wide, Tall, Large, Giant }

    public class WidgetItem
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        /// Starts as no kind at all, so a missing or unknown one stays recognisable after loading
        /// instead of turning into the first kind in the list.
        public WidgetKind Kind { get; set; } = (WidgetKind)(-1);
        public WidgetForm Form { get; set; } = WidgetForm.Small;
        public double X { get; set; }
        public double Y { get; set; }
        public string Text { get; set; } = "";
        public string Path { get; set; } = "";
        public List<string> List { get; set; } = new();
        public List<bool> Done { get; set; } = new();
        public long Date { get; set; }
        public Dictionary<string, string> Data { get; set; } = new();
    }

    public class WidgetSave
    {
        List<WidgetItem> items = new();
        /// Widgets of a kind this version doesn't know (and empty entries) are left out, as on the Mac.
        public List<WidgetItem> Items { get => items; set => items = value.Where(i => i != null && Enum.IsDefined(i.Kind)).ToList(); }
        public bool Hidden { get; set; }
    }
}
