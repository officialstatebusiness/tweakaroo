using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Media;

namespace Tweakaroo
{
    /// Tweakaroo's own little big-headed characters, drawn from circles, rectangles and curves (no images).
    /// Same cast as the Mac version: Mochi, Bolt, Pip, Boo, Nova, Hop, Rex and Zap.
    public static class Chibi
    {
        public static readonly string[] Names = { "Mochi", "Bolt", "Pip", "Boo", "Nova", "Hop", "Rex", "Zap" };
        public static readonly string[] Blurbs = { "cat hood", "robot", "frog", "ghost", "astronaut", "bunny hood", "dino", "wizard" };
        public static readonly string[] Dances = { "Bounce", "Sway", "Spin", "Wave", "Shuffle" };
        public const int Mix = -1;   // change dance every few seconds

        static SolidColorBrush B(byte r, byte g, byte b, byte a = 255) { var x = new SolidColorBrush(Color.FromArgb(a, r, g, b)); x.Freeze(); return x; }
        static Pen P(Brush b, double w) { var p = new Pen(b, w) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round, LineJoin = PenLineJoin.Round }; p.Freeze(); return p; }

        static readonly Brush Skin = B(255, 224, 200), Ink = B(40, 30, 40), White = B(255, 255, 255), Blush = B(255, 130, 150, 140);

        // Per character: suit (body/hood), accent, and whether the face is skin-coloured.
        static readonly (Brush suit, Brush accent, bool skinFace)[] Looks =
        {
            (B(255, 170, 200), B(255, 105, 160), true),    // Mochi: pink cat hood
            (B(176, 190, 210), B(60, 230, 255), false),    // Bolt: steel robot, cyan lights
            (B(110, 210, 90), B(70, 160, 60), false),      // Pip: green frog
            (B(245, 245, 255, 225), B(190, 190, 230), false), // Boo: ghost
            (B(240, 242, 250), B(255, 140, 40), true),     // Nova: white suit, orange trim
            (B(225, 215, 255), B(255, 160, 200), true),    // Hop: lilac bunny hood
            (B(120, 200, 110), B(255, 210, 70), true),     // Rex: dino hood, yellow spikes
            (B(120, 80, 210), B(255, 220, 70), true),      // Zap: purple robe, gold star
        };

        /// Draws one character dancing, filling a W×H box (feet at the bottom).
        public static void Draw(DrawingContext dc, int who, int dance, double W, double H, double t, double phase)
        {
            who = Math.Clamp(who, 0, Names.Length - 1);
            var (suit, accent, skinFace) = Looks[who];
            double u = Math.Min(W / 90, H / 112);                  // one design unit
            var feet = new Point(W / 2, H - 4 * u);
            t += phase;
            int d = dance == Mix ? (int)(t / 6) % Dances.Length : Math.Clamp(dance, 0, Dances.Length - 1);

            // Dance pose
            double hop = 0, sway = 0, shift = 0, flip = 1, armL = 120, armR = 60, legL = 0, legR = 0;   // arm angles in degrees (90 = straight down)
            switch (d)
            {
                case 0: hop = Math.Abs(Math.Sin(t * 4)) * 9; armL = 150 - Math.Sin(t * 8) * 45; armR = 30 + Math.Sin(t * 8) * 45; break;            // Bounce
                case 1: sway = Math.Sin(t * 2.6) * 13; armL = 160; armR = 20; break;                                                                    // Sway
                case 2: flip = Math.Cos(t * 3); if (Math.Abs(flip) < 0.18) flip = 0.18 * Math.Sign(flip == 0 ? 1 : flip); armL = 175; armR = 5; hop = 3; break;   // Spin
                case 3: hop = Math.Max(0, Math.Sin(t * 6)) * 5; armL = 115; armR = -60 + Math.Sin(t * 10) * 28; break;                                // Wave
                default: shift = Math.Sin(t * 3) * 10; legL = Math.Max(0, Math.Sin(t * 6)) * 6; legR = Math.Max(0, -Math.Sin(t * 6)) * 6;
                         armL = 110 + Math.Sin(t * 6) * 30; armR = 70 - Math.Sin(t * 6) * 30; break;                                                    // Shuffle
            }

            // Shadow stays on the floor
            dc.DrawEllipse(B(0, 0, 0, 45), null, new Point(feet.X + shift * u, feet.Y + 1 * u), (20 - hop * 0.6) * u, 4 * u);

            dc.PushTransform(new TranslateTransform(feet.X + shift * u, feet.Y - hop * u));
            dc.PushTransform(new RotateTransform(sway));
            dc.PushTransform(new ScaleTransform(flip, 1));
            bool back = flip < 0;

            Point Pt(double x, double y) => new(x * u, y * u);
            Rect R(double x, double y, double w, double h) => new(x * u, y * u, w * u, h * u);

            // --- legs and feet (the ghost floats instead)
            if (who != 3)
            {
                dc.DrawRoundedRectangle(who == 1 ? suit : accent, null, R(-11, -14 - legL, 8, 14), 3 * u, 3 * u);
                dc.DrawRoundedRectangle(who == 1 ? suit : accent, null, R(3, -14 - legR, 8, 14), 3 * u, 3 * u);
                dc.DrawEllipse(Ink, null, Pt(-7, -1 - legL), 5.5 * u, 3 * u);
                dc.DrawEllipse(Ink, null, Pt(7, -1 - legR), 5.5 * u, 3 * u);
            }

            // --- extras behind the body
            if (who == 6)   // Rex's tail
            {
                var tail = new StreamGeometry();
                using (var g = tail.Open()) { g.BeginFigure(Pt(-10, -16), true, true); g.QuadraticBezierTo(Pt(-30, -14 + Math.Sin(t * 5) * 3), Pt(-34, -26), true, false); g.LineTo(Pt(-9, -28), true, false); }
                dc.DrawGeometry(suit, null, tail);
            }
            if (who == 4) dc.DrawRoundedRectangle(B(200, 205, 220), null, R(-16, -36, 32, 22), 5 * u, 5 * u);   // Nova's backpack

            // --- body
            if (who == 3)
            {
                // Boo: one soft blob with a wavy hem
                var blob = new StreamGeometry();
                using (var g = blob.Open())
                {
                    g.BeginFigure(Pt(-22, -60), true, true);
                    g.LineTo(Pt(-22, -10), true, false);
                    for (int i = 0; i < 4; i++) g.QuadraticBezierTo(Pt(-22 + i * 11 + 5.5, -4 + Math.Sin(t * 6 + i) * 2.5), Pt(-22 + (i + 1) * 11, -10), true, false);
                    g.LineTo(Pt(22, -60), true, false);
                }
                dc.DrawGeometry(suit, P(accent, 1.2 * u), blob);
            }
            else if (who == 7)
            {
                var robe = new StreamGeometry();
                using (var g = robe.Open()) { g.BeginFigure(Pt(-10, -36), true, true); g.LineTo(Pt(10, -36), true, false); g.LineTo(Pt(17, -11), true, false); g.LineTo(Pt(-17, -11), true, false); }
                dc.DrawGeometry(suit, null, robe);
                dc.DrawLine(P(accent, 1.5 * u), Pt(-15, -13), Pt(15, -13));
            }
            else
            {
                dc.DrawRoundedRectangle(suit, null, R(-14, -36, 28, 25), 9 * u, 9 * u);
                if (who == 1) { dc.DrawRoundedRectangle(B(60, 70, 90), null, R(-7, -31, 14, 9), 2 * u, 2 * u); dc.DrawEllipse(accent, null, Pt(-3, -26.5), 1.6 * u, 1.6 * u); dc.DrawEllipse(B(255, 90, 120), null, Pt(3, -26.5), 1.6 * u, 1.6 * u); }
                if (who == 4) dc.DrawRectangle(accent, null, R(-14, -22, 28, 3));
                if (who == 0 || who == 5) dc.DrawEllipse(accent, null, Pt(0, -24), 4 * u, 4 * u);   // pom-pom button
            }

            // --- arms
            void Arm(double sx, double angle)
            {
                var sh = Pt(sx, -32);
                double a = angle * Math.PI / 180, L = 15 * u;
                var hand = new Point(sh.X + Math.Cos(a) * L, sh.Y + Math.Sin(a) * L);
                dc.DrawLine(P(who == 3 ? suit : suit, 6.5 * u), sh, hand);
                dc.DrawEllipse(who == 1 ? B(120, 130, 150) : (skinFace || who == 6 ? Skin : suit), null, hand, 3.6 * u, 3.6 * u);
                if (who == 7 && sx > 0) // Zap's wand with a twinkle
                {
                    var tip = new Point(hand.X + Math.Cos(a - 0.6) * 12 * u, hand.Y + Math.Sin(a - 0.6) * 12 * u);
                    dc.DrawLine(P(B(110, 70, 40), 1.8 * u), hand, tip);
                    double tw = 2.2 + Math.Sin(t * 9) * 1.2;
                    dc.DrawLine(P(accent, 1.4 * u), new Point(tip.X - tw * u, tip.Y), new Point(tip.X + tw * u, tip.Y));
                    dc.DrawLine(P(accent, 1.4 * u), new Point(tip.X, tip.Y - tw * u), new Point(tip.X, tip.Y + tw * u));
                }
            }
            if (who != 3) { Arm(-12, armL); Arm(12, armR); }
            else { Arm(-19, armL); Arm(19, armR); }

            // --- head
            var hc = Pt(0, -62);
            double hr = 25 * u;
            switch (who)
            {
                case 0: case 5: case 6:   // hoods: Mochi (cat), Hop (bunny), Rex (dino)
                    if (who == 0)
                    {
                        foreach (int sx in new[] { -1, 1 })
                        {
                            var ear = new StreamGeometry();
                            using (var g = ear.Open()) { g.BeginFigure(Pt(sx * 22, -74), true, true); g.LineTo(Pt(sx * 20, -96), true, false); g.LineTo(Pt(sx * 6, -84), true, false); }
                            dc.DrawGeometry(suit, null, ear);
                            var inner = new StreamGeometry();
                            using (var g = inner.Open()) { g.BeginFigure(Pt(sx * 18, -78), true, true); g.LineTo(Pt(sx * 18, -90), true, false); g.LineTo(Pt(sx * 10, -84), true, false); }
                            dc.DrawGeometry(accent, null, inner);
                        }
                    }
                    if (who == 5)
                        foreach (int sx in new[] { -1, 1 })
                        {
                            double flop = Math.Sin(t * 4 + sx) * 6;
                            dc.PushTransform(new RotateTransform(sx * (12 + flop), sx * 10 * u, -82 * u));
                            dc.DrawEllipse(suit, null, Pt(sx * 10, -100), 6.5 * u, 19 * u);
                            dc.DrawEllipse(accent, null, Pt(sx * 10, -100), 3.2 * u, 14 * u);
                            dc.Pop();
                        }
                    if (who == 6)
                        for (int i = -2; i <= 2; i++)
                        {
                            var spike = new StreamGeometry();
                            double ax = i * 8;
                            using (var g = spike.Open()) { g.BeginFigure(Pt(ax - 5, -84 + Math.Abs(i) * 2.5), true, true); g.LineTo(Pt(ax, -95 + Math.Abs(i) * 3), true, false); g.LineTo(Pt(ax + 5, -84 + Math.Abs(i) * 2.5), true, false); }
                            dc.DrawGeometry(accent, null, spike);
                        }
                    dc.DrawEllipse(suit, null, hc, hr * 1.1, hr * 1.06);                          // hood
                    if (!back) dc.DrawEllipse(Skin, null, new Point(hc.X, hc.Y + 3 * u), hr * 0.8, hr * 0.74);   // face opening
                    if (who == 6 && !back) for (int i = -3; i <= 3; i++) dc.DrawLine(P(White, 1.6 * u), Pt(i * 5, -82), Pt(i * 5 + 1.5, -79));   // little hood teeth
                    break;
                case 1:   // Bolt: rounded-square head, antenna, visor
                    dc.DrawLine(P(B(120, 130, 150), 2 * u), Pt(0, -86), Pt(0, -96));
                    dc.DrawEllipse(Math.Sin(t * 5) > 0 ? accent : B(255, 90, 120), null, Pt(0, -98), 3.5 * u, 3.5 * u);
                    dc.DrawRoundedRectangle(suit, P(B(120, 130, 150), 1.5 * u), R(-24, -86, 48, 44), 12 * u, 12 * u);
                    if (!back) dc.DrawRoundedRectangle(B(30, 36, 50), null, R(-18, -76, 36, 22), 8 * u, 8 * u);
                    break;
                case 2:   // Pip: wide frog head with eye bumps
                    dc.DrawEllipse(suit, null, Pt(-12, -82), 9 * u, 9 * u);
                    dc.DrawEllipse(suit, null, Pt(12, -82), 9 * u, 9 * u);
                    dc.DrawEllipse(suit, null, hc, hr * 1.2, hr * 0.9);
                    break;
                case 3:   // Boo: the blob is the head
                    break;
                case 4:   // Nova: face inside a glass helmet
                    if (!back) dc.DrawEllipse(Skin, null, hc, hr * 0.82, hr * 0.82);
                    else dc.DrawEllipse(B(230, 232, 240), null, hc, hr * 0.82, hr * 0.82);
                    break;
                case 7:   // Zap: face under a tall star hat
                    dc.DrawEllipse(B(250, 240, 230), null, hc, hr * 0.92, hr * 0.92);
                    if (back) dc.DrawEllipse(B(200, 190, 230), null, hc, hr * 0.92, hr * 0.92);
                    break;
            }

            // --- face
            if (!back)
            {
                double fy = who == 3 ? -46 : -60, spread = who == 2 ? 12 : 9;
                bool blink = (t % 4.3) < 0.13;
                if (who == 1)
                {
                    // LED eyes and a pixel smile
                    double glow = 0.7 + 0.3 * Math.Sin(t * 6);
                    var led = B(60, 230, 255, (byte)(255 * glow));
                    if (blink) { dc.DrawLine(P(led, 2 * u), Pt(-10, -66), Pt(-4, -66)); dc.DrawLine(P(led, 2 * u), Pt(4, -66), Pt(10, -66)); }
                    else { dc.DrawRoundedRectangle(led, null, R(-11, -70, 6, 7), u, u); dc.DrawRoundedRectangle(led, null, R(5, -70, 6, 7), u, u); }
                    dc.DrawLine(P(led, 1.6 * u), Pt(-5, -59), Pt(5, -59));
                }
                else
                {
                    if (who == 2) { dc.DrawEllipse(White, null, Pt(-12, -83), 6 * u, 6 * u); dc.DrawEllipse(White, null, Pt(12, -83), 6 * u, 6 * u); fy = -83; }
                    foreach (int sx in new[] { -1, 1 })
                    {
                        var e = Pt(sx * spread, fy);
                        if (blink) dc.DrawLine(P(Ink, 1.8 * u), new Point(e.X - 3 * u, e.Y), new Point(e.X + 3 * u, e.Y));
                        else
                        {
                            dc.DrawEllipse(Ink, null, e, 3.4 * u, 4.4 * u);
                            dc.DrawEllipse(White, null, new Point(e.X + 1.1 * u, e.Y - 1.6 * u), 1.2 * u, 1.2 * u);
                        }
                    }
                    double my = who == 2 ? -60 : who == 3 ? -36 : -50;
                    if (who != 3) foreach (int sx in new[] { -1, 1 }) dc.DrawEllipse(Blush, null, Pt(sx * 14, my + 2), 3.6 * u, 2.2 * u);
                    var mouth = new StreamGeometry();
                    double mw = who == 2 ? 10 : 4;
                    using (var g = mouth.Open()) { g.BeginFigure(Pt(-mw, my), who == 3, who == 3); g.QuadraticBezierTo(Pt(0, my + (who == 3 ? 6 : 4)), Pt(mw, my), true, false); }
                    dc.DrawGeometry(who == 3 ? Ink : null, P(Ink, 1.6 * u), mouth);
                }
            }

            // --- in front of the head
            if (who == 4)   // Nova's helmet glass
            {
                dc.DrawEllipse(B(170, 220, 255, 70), P(B(220, 230, 245), 2.5 * u), hc, hr * 1.12, hr * 1.12);
                dc.DrawEllipse(B(255, 255, 255, 130), null, new Point(hc.X - hr * 0.5, hc.Y - hr * 0.55), hr * 0.22, hr * 0.12);
            }
            if (who == 7)   // Zap's hat
            {
                var hat = new StreamGeometry();
                using (var g = hat.Open()) { g.BeginFigure(Pt(-22, -78), true, true); g.QuadraticBezierTo(Pt(-2, -100), Pt(6 + Math.Sin(t * 3) * 3, -118), true, false); g.LineTo(Pt(22, -78), true, false); }
                dc.DrawGeometry(suit, null, hat);
                dc.DrawRoundedRectangle(B(90, 55, 170), null, R(-27, -81, 54, 6), 3 * u, 3 * u);
                Star(dc, Pt(2, -95), 4.5 * u, accent);
            }
            if (who == 2 && back) { dc.DrawEllipse(suit, null, Pt(-12, -82), 9 * u, 9 * u); dc.DrawEllipse(suit, null, Pt(12, -82), 9 * u, 9 * u); }

            dc.Pop(); dc.Pop(); dc.Pop();
        }

        static void Star(DrawingContext dc, Point c, double r, Brush fill)
        {
            var g = new StreamGeometry();
            using (var x = g.Open())
                for (int i = 0; i < 10; i++)
                {
                    double a = -Math.PI / 2 + i * Math.PI / 5, rr = i % 2 == 0 ? r : r * 0.45;
                    var p = new Point(c.X + Math.Cos(a) * rr, c.Y + Math.Sin(a) * rr);
                    if (i == 0) x.BeginFigure(p, true, true); else x.LineTo(p, true, false);
                }
            dc.DrawGeometry(fill, null, g);
        }
    }

    /// A character widget: dances on the shared frame clock (capped by Graphics, paused for games).
    class ChibiView : FrameworkElement
    {
        readonly WidgetItem item;
        readonly double phase;
        bool ticking;
        public ChibiView(WidgetItem it)
        {
            item = it;
            phase = (it.Id.GetHashCode() & 0xFFF) / 100.0;   // characters side by side don't move in lockstep
            Loaded += (_, _) => { if (!ticking) { ticking = true; Ticker.Add(Tick); } };
            Unloaded += (_, _) => { if (ticking) { ticking = false; Ticker.Remove(Tick); } };
        }
        void Tick(double now, double dt) => InvalidateVisual();

        public static int Who(WidgetItem it) => int.TryParse(it.Data.GetValueOrDefault("who"), out var w) ? w : 0;
        public static int Dance(WidgetItem it) => int.TryParse(it.Data.GetValueOrDefault("dance"), out var d) ? d : Chibi.Mix;

        protected override void OnRender(DrawingContext dc)
        {
            dc.DrawRectangle(Brushes.Transparent, null, new Rect(0, 0, ActualWidth, ActualHeight));   // whole box is grabbable
            Chibi.Draw(dc, Who(item), Dance(item), ActualWidth, ActualHeight, Ticker.Now, phase);
        }
    }

    /// A small dancing preview for the panel.
    class ChibiPreview : FrameworkElement
    {
        readonly int who;
        Window host;
        public ChibiPreview(int w)
        {
            who = w;
            // The preview dances only while its window is the active one. Behind other windows, or
            // minimised, it holds still and asks for no redraws (before, it redrew for as long as the
            // Widgets page was open).
            Loaded += (_, _) =>
            {
                host = Window.GetWindow(this);
                if (host != null) { host.Activated += OnActive; host.Deactivated += OnInactive; }
                if (host == null || host.IsActive) Ticker.Add(Tick);
            };
            Unloaded += (_, _) =>
            {
                Ticker.Remove(Tick);
                if (host != null) { host.Activated -= OnActive; host.Deactivated -= OnInactive; host = null; }
            };
        }
        void OnActive(object sender, EventArgs e) => Ticker.Add(Tick);
        void OnInactive(object sender, EventArgs e) => Ticker.Remove(Tick);
        void Tick(double now, double dt) => InvalidateVisual();
        protected override void OnRender(DrawingContext dc) => Chibi.Draw(dc, who, Chibi.Mix, ActualWidth, ActualHeight, Ticker.Now, who * 0.7);
    }
}
