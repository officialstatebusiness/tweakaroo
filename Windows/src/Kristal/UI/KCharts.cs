using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Media;

namespace Tweakaroo.Kristal
{
    // Charts are drawn straight into the visual layer: a handful of shapes per
    // chart, no templates or per-point elements, so redraws stay cheap.
    public abstract class KChart : FrameworkElement
    {
        protected FormattedText Text(string s, double size, Brush fg, bool bold = false) =>
            new(s, CultureInfo.CurrentCulture, FlowDirection.LeftToRight, new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal, bold ? FontWeights.SemiBold : FontWeights.Normal, FontStretches.Normal),
                size, fg, VisualTreeHelper.GetDpi(this).PixelsPerDip);
        protected static Pen P(Brush b, double w, params double[] dash) { var p = new Pen(b, w); if (dash.Length > 0) p.DashStyle = new DashStyle(dash, 0); p.Freeze(); return p; }
        // Three round-ish ticks between lo and hi.
        protected static double[] Ticks(double lo, double hi, int n = 3)
        {
            if (hi <= lo) return new[] { lo };
            double raw = (hi - lo) / n, mag = Math.Pow(10, Math.Floor(Math.Log10(raw))), step = new[] { 1, 2, 2.5, 5, 10 }.Select(m => m * mag).First(s => s >= raw);
            var t = new List<double>();
            for (double v = Math.Ceiling(lo / step) * step; v <= hi + step * 1e-6; v += step) t.Add(v);
            return t.ToArray();
        }
    }

    // Views gained per day, stacked by platform, with a legend underneath.
    public sealed class KPulseChart : KChart
    {
        readonly List<KPulseDay> days; readonly List<KPlatform> present;
        public KPulseChart(List<KPulseDay> days) { this.days = days; present = KP.All.Where(p => days.Any(d => d.ByPlatform.TryGetValue(p, out var v) && v > 0)).ToList(); Height = 230; }
        protected override void OnRender(DrawingContext dc)
        {
            double w = ActualWidth, h = ActualHeight - 40, left = 44;
            if (days.Count == 0 || w < 100) return;
            double max = Math.Max(1, days.Max(d => d.ByPlatform.Values.Where(v => v > 0).Sum()));
            var ticks = Ticks(0, max);
            max = Math.Max(max, ticks.Last());
            foreach (var t in ticks)
            {
                double y = h - t / max * h;
                dc.DrawLine(P(KUi.Rim, 1), new Point(left, y), new Point(w, y));
                var ft = Text(KFmt.Compact(t), 10, KUi.Faint);
                dc.DrawText(ft, new Point(left - 6 - ft.Width, y - ft.Height / 2));
            }
            double slot = (w - left) / days.Count, bar = Math.Max(2, slot * 0.72);
            int every = Math.Max(1, days.Count / 8);
            for (int i = 0; i < days.Count; i++)
            {
                double x = left + i * slot + (slot - bar) / 2, y = h;
                foreach (var p in present)
                {
                    long v = days[i].ByPlatform.TryGetValue(p, out var n) ? Math.Max(0, n) : 0;
                    if (v == 0) continue;
                    double bh = v / max * h;
                    dc.DrawRoundedRectangle(KUi.Hue(p), null, new Rect(x, y - bh, bar, bh), 1.5, 1.5);
                    y -= bh;
                }
                if (i % every == 0 && KT.Parse(days[i].Day + "T12:00:00.000Z") is DateTime d)
                    dc.DrawText(Text(d.ToString("MMM d", CultureInfo.CurrentCulture), 10, KUi.Faint), new Point(x, h + 4));
            }
            double lx = left;
            foreach (var p in present)
            {
                dc.DrawRectangle(KUi.Hue(p), null, new Rect(lx, h + 26, 9, 9));
                var ft = Text(p.Label(), 11, KUi.Dim);
                dc.DrawText(ft, new Point(lx + 13, h + 23));
                lx += 13 + ft.Width + 16;
            }
        }
    }

    public sealed class KSeries
    {
        public List<(double x, double y)> Points = new();
        public Brush Stroke = KUi.Ice; public double Width = 2; public bool Dashed, Area;
    }

    // Line chart for growth curves, follower history and share changes.
    public sealed class KLineChart : KChart
    {
        readonly List<KSeries> series;
        public Func<double, string> YLabel = v => KFmt.Compact(v);
        public Func<double, string> XLabel;   // null hides the x axis
        public bool ZeroLine; public double? YMin;
        public KLineChart(List<KSeries> series, double height) { this.series = series; Height = height; }
        protected override void OnRender(DrawingContext dc)
        {
            var pts = series.SelectMany(s => s.Points).ToList();
            if (pts.Count < 2 || ActualWidth < 60) return;
            double left = 46, w = ActualWidth - left, h = ActualHeight - (XLabel != null ? 18 : 4);
            double x0 = pts.Min(p => p.x), x1 = Math.Max(x0 + 1e-9, pts.Max(p => p.x));
            double y0 = YMin ?? pts.Min(p => p.y), y1 = pts.Max(p => p.y);
            if (ZeroLine) { y0 = Math.Min(y0, 0); y1 = Math.Max(y1, 0); }
            if (y1 - y0 < 1e-9) { y0 -= 1; y1 += 1; }
            double pad = (y1 - y0) * 0.08; if (YMin == null) y0 -= pad; y1 += pad;
            Point Map(double x, double y) => new(left + (x - x0) / (x1 - x0) * w, h - (y - y0) / (y1 - y0) * h);
            foreach (var t in Ticks(y0, y1))
            {
                var a = Map(x0, t);
                dc.DrawLine(P(ZeroLine && Math.Abs(t) < 1e-9 ? KUi.Fade(KUi.White, 0.25) : KUi.Rim, 1), a, new Point(left + w, a.Y));
                var ft = Text(YLabel(t), 9.5, KUi.Faint);
                dc.DrawText(ft, new Point(left - 6 - ft.Width, a.Y - ft.Height / 2));
            }
            if (XLabel != null)
                for (int i = 0; i < 3; i++)
                {
                    double x = x0 + (x1 - x0) * i / 2;
                    var ft = Text(XLabel(x), 9.5, KUi.Faint);
                    var at = Map(x, y0);
                    dc.DrawText(ft, new Point(Math.Clamp(at.X - ft.Width / 2, left, left + w - ft.Width), h + 4));
                }
            foreach (var s in series.Where(s => s.Points.Count > 1))
            {
                var ordered = s.Points.OrderBy(p => p.x).ToList();
                var geo = new StreamGeometry();
                using (var g = geo.Open())
                {
                    g.BeginFigure(Map(ordered[0].x, ordered[0].y), false, false);
                    g.PolyLineTo(ordered.Skip(1).Select(p => Map(p.x, p.y)).ToList(), true, true);
                }
                if (s.Area)
                {
                    var area = new StreamGeometry();
                    using (var g = area.Open())
                    {
                        g.BeginFigure(Map(ordered[0].x, y0), true, true);
                        g.PolyLineTo(ordered.Select(p => Map(p.x, p.y)).Append(Map(ordered[^1].x, y0)).ToList(), false, false);
                    }
                    dc.DrawGeometry(KUi.Fade((SolidColorBrush)s.Stroke, 0.12), null, area);
                }
                dc.DrawGeometry(null, s.Dashed ? P(s.Stroke, s.Width, 4, 3) : P(s.Stroke, s.Width), geo);
            }
        }
    }

    // Diverging bar on a log scale around ×1.00, so ×2 and ×0.5 are equally long.
    public sealed class KLiftBar : KChart
    {
        readonly double lift, span;
        static readonly Brush Up = new LinearGradientBrush(KUi.Deep.Color, KUi.Ice.Color, 0), Down = new LinearGradientBrush(Color.FromRgb(176, 107, 122), Color.FromRgb(107, 74, 89), 0);
        public KLiftBar(double lift, double span) { this.lift = lift; this.span = span; Height = 10; }
        protected override void OnRender(DrawingContext dc)
        {
            double half = ActualWidth / 2, l = Math.Log2(Math.Max(1e-6, lift)), w = Math.Max(1, half * Math.Abs(l) / span);
            dc.DrawRectangle(KUi.Rim, null, new Rect(half, 0, 1, 10));
            dc.DrawRoundedRectangle(l >= 0 ? Up : Down, null, new Rect(l >= 0 ? half : half - w, 1, w, 8), 2, 2);
        }
    }

    // A capsule filled to a fraction; mirrored bars fill from the right.
    public sealed class KShareBar : KChart
    {
        readonly double frac; readonly Brush fill; readonly bool track, fromRight;
        static readonly Brush Grad = new LinearGradientBrush(KUi.Deep.Color, KUi.Ice.Color, 0);
        public KShareBar(double frac, Brush fill = null, bool track = true, bool fromRight = false, double height = 8)
        { this.frac = Math.Clamp(frac, 0, 1); this.fill = fill ?? Grad; this.track = track; this.fromRight = fromRight; Height = height; }
        protected override void OnRender(DrawingContext dc)
        {
            double h = ActualHeight, r = track ? h / 2 : 2, w = Math.Max(track ? 0 : 1, ActualWidth * frac);
            if (track) dc.DrawRoundedRectangle(KUi.B(0, 0, 0, 102), null, new Rect(0, 0, ActualWidth, h), r, r);
            if (w > 0) dc.DrawRoundedRectangle(fill, null, new Rect(fromRight ? ActualWidth - w : 0, 0, w, h), r, r);
        }
    }

    // Activity by hour as a ring of 24 wedges, midnight at the top.
    public sealed class KHourRing : KChart
    {
        readonly List<(string bucket, double share)> slices;
        public KHourRing(List<(string, double)> slices) { this.slices = slices; Height = 200; }
        protected override void OnRender(DrawingContext dc)
        {
            var c = new Point(ActualWidth / 2, ActualHeight / 2);
            double R = Math.Min(ActualWidth, ActualHeight) * 0.36, mx = Math.Max(0.0001, slices.Select(s => s.share).DefaultIfEmpty(0).Max());
            dc.DrawEllipse(null, P(KUi.Rim, 1), c, R * 0.45, R * 0.45);
            Point At(double a, double r) => new(c.X + r * Math.Cos(a), c.Y + r * Math.Sin(a));
            for (int hr = 0; hr < 24; hr++)
            {
                double s = slices.FirstOrDefault(x => int.TryParse(x.bucket, out var n) && n == hr).share;
                double a0 = (hr - 6) / 24.0 * 2 * Math.PI, a1 = (hr + 1 - 6) / 24.0 * 2 * Math.PI - 0.02, r0 = R * 0.5, r1 = r0 + s / mx * R * 0.7;
                var g = new StreamGeometry();
                using (var ctx = g.Open())
                {
                    ctx.BeginFigure(At(a0, r0), true, true);
                    ctx.LineTo(At(a0, r1), false, false);
                    ctx.ArcTo(At(a1, r1), new Size(r1, r1), 0, false, SweepDirection.Clockwise, false, false);
                    ctx.LineTo(At(a1, r0), false, false);
                    ctx.ArcTo(At(a0, r0), new Size(r0, r0), 0, false, SweepDirection.Counterclockwise, false, false);
                }
                dc.DrawGeometry(KUi.Fade(KUi.Ice, 0.35 + s / mx * 0.65), null, g);
            }
            foreach (var hr in new[] { 0, 6, 12, 18 })
            {
                var ft = Text(hr.ToString("00"), 10, KUi.Faint);
                var p = At((hr - 6) / 24.0 * 2 * Math.PI, R * 1.32);
                dc.DrawText(ft, new Point(p.X - ft.Width / 2, p.Y - ft.Height / 2));
            }
        }
    }
}
