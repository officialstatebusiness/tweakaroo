using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using Sh = System.Windows.Shapes;

namespace Tweakaroo
{
    /// How widgets, bars, camera frames and chat are drawn for each skin.
    public class SkinStyle
    {
        public Brush Back, Edge, Text, Dim, Accent;
        public Color AccentColor;
        public Thickness EdgeWidth = new(1);
        public double Radius = 14;
        public FontFamily Font = new("Segoe UI");
        public FontFamily Mono = new("Consolas");
        public double Glow;
        public bool Upper, Bevel, Brackets;

        public static SkinStyle Current => For(AppState.Fx.Skin, AppState.Fx.ColorA, AppState.Fx.ColorB);

        static Brush S(Color c) { var b = new SolidColorBrush(c); b.Freeze(); return b; }
        static Brush V(Color top, Color bottom) { var b = new LinearGradientBrush(top, bottom, 90); b.Freeze(); return b; }

        public static SkinStyle For(Skin skin, RGB a, RGB b)
        {
            var s = new SkinStyle { AccentColor = a.C() };
            s.Accent = S(a.C());
            switch (skin)
            {
                case Skin.Neon:
                    s.Back = V(Color.FromArgb(230, 10, 6, 24), Color.FromArgb(230, 24, 6, 34)); s.Edge = S(a.C()); s.EdgeWidth = new(1.5);
                    s.Text = S(Colors.White); s.Dim = S(b.Mix(new RGB(1, 1, 1), 0.5).C()); s.Glow = 14; break;
                case Skin.Phosphor:
                    s.Back = S(Color.FromArgb(240, 2, 8, 4)); s.Edge = S(a.C(0.8)); s.Text = S(a.C()); s.Dim = S(a.C(0.6));
                    s.Font = s.Mono; s.Radius = 4; s.Glow = 8; s.Upper = true; break;
                case Skin.Y2K:
                    s.Back = V(Color.FromArgb(235, 210, 222, 236), Color.FromArgb(235, 120, 140, 170)); s.Edge = V(Colors.White, a.C()); s.EdgeWidth = new(2);
                    s.Text = S(Color.FromRgb(10, 20, 40)); s.Dim = S(Color.FromRgb(50, 70, 100)); s.Radius = 12; s.Font = new FontFamily("Tahoma"); break;
                case Skin.Hive:
                    s.Back = V(Color.FromArgb(235, 6, 28, 26), Color.FromArgb(235, 4, 14, 18)); s.Edge = S(a.C(0.7)); s.EdgeWidth = new(2);
                    s.Text = S(a.Mix(new RGB(1, 1, 1), 0.5).C()); s.Dim = S(a.C(0.65)); s.Radius = 22; s.Glow = 10; break;
                case Skin.Tactical:
                    s.Back = S(Color.FromArgb(235, 22, 24, 16)); s.Edge = S(a.C(0.55)); s.Text = S(a.C()); s.Dim = S(b.Mix(new RGB(1, 1, 1), 0.35).C());
                    s.Radius = 0; s.Font = s.Mono; s.Upper = true; s.Brackets = true; break;
                case Skin.RetroPC:
                    s.Back = S(Color.FromRgb(192, 192, 192)); s.Edge = S(Color.FromRgb(64, 64, 64)); s.EdgeWidth = new(2);
                    s.Text = S(Colors.Black); s.Dim = S(Color.FromRgb(70, 70, 70)); s.Accent = S(Color.FromRgb(0, 0, 128)); s.AccentColor = Color.FromRgb(0, 0, 128);
                    s.Radius = 0; s.Font = new FontFamily("Tahoma"); s.Bevel = true; break;
                case Skin.Paper:
                    s.Back = S(Color.FromArgb(245, 250, 246, 236)); s.Edge = S(Color.FromRgb(200, 190, 170)); s.Text = S(Color.FromRgb(40, 34, 28));
                    s.Dim = S(Color.FromRgb(120, 110, 96)); s.Radius = 6; s.Font = new FontFamily("Georgia"); break;
                default:
                    s.Back = S(Color.FromArgb(205, 24, 26, 32)); s.Edge = S(Color.FromArgb(90, 255, 255, 255)); s.Text = S(Colors.White);
                    s.Dim = S(Color.FromArgb(170, 255, 255, 255)); s.Radius = 16; break;
            }
            return s;
        }

        public string T(string text) => Upper ? text.ToUpperInvariant() : text;

        /// A skinned card around some content.
        public FrameworkElement Card(UIElement content, Thickness? pad = null)
        {
            var border = new Border
            {
                Background = Back, BorderBrush = Edge, BorderThickness = EdgeWidth, CornerRadius = new CornerRadius(Radius),
                Padding = pad ?? new Thickness(10), Child = content,
            };
            if (Glow > 0) border.Effect = new DropShadowEffect { Color = AccentColor, BlurRadius = Glow, ShadowDepth = 0, Opacity = 0.7 };
            if (!Bevel && !Brackets) return border;
            var grid = new Grid();
            grid.Children.Add(border);
            if (Bevel)
            {
                grid.Children.Add(new Border { BorderBrush = S(Colors.White), BorderThickness = new Thickness(2, 2, 0, 0), IsHitTestVisible = false });
                grid.Children.Add(new Border { BorderBrush = S(Color.FromRgb(128, 128, 128)), BorderThickness = new Thickness(0, 0, 2, 2), Margin = new Thickness(2), IsHitTestVisible = false });
            }
            if (Brackets)
            {
                var p = new Sh.Path { Stroke = Accent, StrokeThickness = 2, Stretch = Stretch.Fill, IsHitTestVisible = false };
                p.Data = Geometry.Parse("M0,10 L0,0 L10,0 M90,0 L100,0 L100,10 M100,90 L100,100 L90,100 M10,100 L0,100 L0,90");
                grid.Children.Add(p);
            }
            return grid;
        }

        public TextBlock Label(string text, double size = 13, bool dim = false, bool mono = false, FontWeight? weight = null) => new TextBlock
        {
            Text = T(text), FontSize = size, Foreground = dim ? Dim : Text, FontFamily = mono ? Mono : Font,
            FontWeight = weight ?? FontWeights.Normal, TextWrapping = TextWrapping.Wrap,
        };
    }
}
