using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Media;

namespace Tweakaroo
{
    // The bright animated desktops (Confetti rain, Bubble float, Rainbow waves, Starburst, Lava lamp).
    // All drawn from plain shapes; particle counts follow the Graphics particle setting.

    class ConfettiScene : Scene
    {
        readonly List<double[]> bits = new();   // x, y, speed, size, hue, angle, spin
        double last;
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            var bg = new LinearGradientBrush(A.Mix(new RGB(1, 1, 1), 0.85).C(), B.Mix(new RGB(1, 1, 1), 0.8).C(), 90);
            dc.DrawRectangle(bg, null, new Rect(0, 0, W, H));
            int want = (int)(220 * PerfNow.Particles);
            while (bits.Count < want) bits.Add(new[] { Rnd.NextDouble() * W, Rnd.NextDouble() * H, 40 + Rnd.NextDouble() * 70, 6 + Rnd.NextDouble() * 9, Rnd.NextDouble(), Rnd.NextDouble() * 6.3, (Rnd.NextDouble() - 0.5) * 4 });
            if (bits.Count > want) bits.RemoveRange(want, bits.Count - want);
            double dt = Math.Clamp(t - last, 0, 0.1); last = t;
            foreach (var b in bits)
            {
                b[1] += b[2] * dt; b[5] += b[6] * dt;
                b[0] += Math.Sin(t * 1.3 + b[4] * 10) * 18 * dt;
                if (b[1] > H + 20) { b[1] = -20; b[0] = Rnd.NextDouble() * W; }
                double flip = Math.Abs(Math.Cos(b[5] * 1.7));   // tumbling: the piece narrows as it turns
                dc.PushTransform(new RotateTransform(b[5] * 57.3, b[0], b[1]));
                dc.DrawRectangle(Br(RGB.Hue(b[4], 0.75, 1).C()), null, new Rect(b[0] - b[3] / 2, b[1] - b[3] * 0.3 * flip, b[3], Math.Max(1, b[3] * 0.6 * flip)));
                dc.Pop();
            }
        }
    }

    class BubbleScene : Scene
    {
        readonly List<double[]> bubbles = new();   // x, y, r, speed, wobble
        double last;
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            var bg = new LinearGradientBrush(A.Mix(new RGB(0, 0, 0), 0.35).C(), B.Mix(new RGB(0, 0, 0), 0.6).C(), 90);
            dc.DrawRectangle(bg, null, new Rect(0, 0, W, H));
            int want = (int)(70 * PerfNow.Particles);
            while (bubbles.Count < want) bubbles.Add(new[] { Rnd.NextDouble() * W, Rnd.NextDouble() * H, 8 + Rnd.NextDouble() * 40, 20 + Rnd.NextDouble() * 50, Rnd.NextDouble() * 6 });
            if (bubbles.Count > want) bubbles.RemoveRange(want, bubbles.Count - want);
            double dt = Math.Clamp(t - last, 0, 0.1); last = t;
            var rim = Pn(Color.FromArgb(150, 255, 255, 255), 1.5);
            foreach (var b in bubbles)
            {
                b[1] -= b[3] * dt;
                if (b[1] < -b[2] * 2) { b[1] = H + b[2] * 2; b[0] = Rnd.NextDouble() * W; }
                var c = new Point(b[0] + Math.Sin(t * 0.8 + b[4]) * 14, b[1]);
                var fill = new RadialGradientBrush(Color.FromArgb(10, 255, 255, 255), A.Mix(B, (Math.Sin(b[4]) + 1) / 2).C(0.35)) { GradientOrigin = new Point(0.35, 0.3) };
                dc.DrawEllipse(fill, rim, c, b[2], b[2]);
                dc.DrawEllipse(Br(Color.FromArgb(170, 255, 255, 255)), null, new Point(c.X - b[2] * 0.35, c.Y - b[2] * 0.4), b[2] * 0.16, b[2] * 0.1);
            }
        }
    }

    class WavesScene : Scene
    {
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            dc.DrawRectangle(Br(Color.FromRgb(12, 10, 28)), null, new Rect(0, 0, W, H));
            const int bands = 7;
            for (int i = 0; i < bands; i++)
            {
                double baseY = H * (0.25 + i * 0.1), amp = H * (0.05 + 0.01 * i);
                var col = RGB.Hue(i / (double)bands + t * 0.03).Mix(A.Mix(B, i / (double)bands), 0.25);
                var geo = new StreamGeometry();
                using (var g = geo.Open())
                {
                    g.BeginFigure(new Point(0, H), true, true);
                    for (double x = 0; x <= W + 24; x += 24)
                        g.LineTo(new Point(x, baseY + Math.Sin(x / W * 6.3 * 1.5 + t * (0.6 + i * 0.07) + i) * amp), true, false);
                    g.LineTo(new Point(W, H), true, false);
                }
                geo.Freeze();
                dc.DrawGeometry(Br(col.C(0.55)), null, geo);
            }
        }
    }

    class StarburstScene : Scene
    {
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            var c = new Point(W / 2, H / 2);
            double R = Math.Sqrt(W * W + H * H);
            dc.DrawRectangle(Br(A.Mix(new RGB(1, 1, 1), 0.2).C()), null, new Rect(0, 0, W, H));
            const int rays = 24;
            double spin = t * 0.15;
            var ray = Br(B.C(0.85));
            for (int i = 0; i < rays; i += 2)
            {
                double a0 = spin + i * Math.PI * 2 / rays, a1 = spin + (i + 1) * Math.PI * 2 / rays;
                var geo = new StreamGeometry();
                using (var g = geo.Open())
                {
                    g.BeginFigure(c, true, true);
                    g.LineTo(new Point(c.X + Math.Cos(a0) * R, c.Y + Math.Sin(a0) * R), false, false);
                    g.LineTo(new Point(c.X + Math.Cos(a1) * R, c.Y + Math.Sin(a1) * R), false, false);
                }
                geo.Freeze();
                dc.DrawGeometry(ray, null, geo);
            }
            double pulse = 1 + 0.08 * Math.Sin(t * 2.4);
            double r = Math.Min(W, H) * 0.12 * pulse;
            var glow = new RadialGradientBrush(Color.FromArgb(255, 255, 255, 240), A.C(0));
            dc.DrawEllipse(glow, null, c, r * 2.2, r * 2.2);
            dc.DrawEllipse(Br(Color.FromRgb(255, 255, 245)), null, c, r, r);
        }
    }

    class LavaScene : Scene
    {
        readonly double[][] blobs;
        public LavaScene()
        {
            blobs = new double[9][];
            for (int i = 0; i < blobs.Length; i++) blobs[i] = new[] { 0.15 + Rnd.NextDouble() * 0.7, Rnd.NextDouble() * 6.3, 0.08 + Rnd.NextDouble() * 0.08, 0.05 + Rnd.NextDouble() * 0.08 };
        }
        public override void Draw(DrawingContext dc, double W, double H, double t)
        {
            var bg = new LinearGradientBrush(B.Mix(new RGB(0, 0, 0), 0.7).C(), A.Mix(new RGB(0, 0, 0), 0.55).C(), 90);
            dc.DrawRectangle(bg, null, new Rect(0, 0, W, H));
            // Soft-edged blobs rising and sinking; overlapping glows read as melting into each other.
            foreach (var b in blobs)
            {
                double y = (Math.Sin(t * b[3] + b[1]) * 0.5 + 0.5) * H;
                double x = b[0] * W + Math.Sin(t * 0.21 + b[1] * 2) * W * 0.05;
                double r = b[2] * Math.Min(W, H) * (1 + 0.15 * Math.Sin(t * 0.7 + b[1]));
                var col = A.Mix(B, (Math.Sin(b[1] * 3) + 1) / 2);
                var g = new RadialGradientBrush();
                g.GradientStops.Add(new GradientStop(col.Mix(new RGB(1, 1, 0.8), 0.35).C(0.95), 0));
                g.GradientStops.Add(new GradientStop(col.C(0.85), 0.55));
                g.GradientStops.Add(new GradientStop(col.C(0), 1));
                dc.DrawEllipse(g, null, new Point(x, y), r * 1.4, r * 1.6);
            }
        }
    }
}
