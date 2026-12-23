using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Shapes;

namespace Tweakaroo.Kristal
{
    // Palette and building blocks shared by every Kristal screen. Chrome is the
    // most see-through layer; reading surfaces stay mostly solid so numbers
    // keep their contrast over whatever the system backdrop shows.
    public static class KUi
    {
        public static SolidColorBrush B(byte r, byte g, byte b, byte a = 255) { var s = new SolidColorBrush(Color.FromArgb(a, r, g, b)); s.Freeze(); return s; }
        public static readonly SolidColorBrush Ice = B(128, 217, 242), Warm = B(242, 181, 107), Good = B(112, 219, 161), Bad = B(255, 138, 138),
            Deep = B(46, 143, 176), Surface = B(18, 23, 36, 214), Inset = B(0, 0, 0, 82), Rim = B(191, 224, 255, 26),
            Dim = B(255, 255, 255, 150), Faint = B(255, 255, 255, 100), White = B(255, 255, 255), Field = B(0, 0, 0, 92), Raised = B(31, 41, 61, 200);
        public static Color C(this SolidColorBrush b) => b.Color;
        public static SolidColorBrush Fade(SolidColorBrush b, double a) => B(b.Color.R, b.Color.G, b.Color.B, (byte)(255 * a));

        public static SolidColorBrush Hue(KPlatform p) => p switch
        {
            KPlatform.VideoSite => B(255, 122, 107),
            KPlatform.ShortVideo => B(107, 224, 217),
            KPlatform.PhotoApp => B(199, 156, 255),
            KPlatform.Microblog => B(201, 212, 227),
            _ => B(242, 201, 107),
        };
        public static readonly SolidColorBrush[] Series = { Ice, B(199, 156, 255), Warm, Good, Bad, B(201, 212, 227) };

        // ------------------------------------------------------------ text

        public static TextBlock T(string text, double size = 12.5, Brush fg = null, bool bold = false, bool wrap = true) => new()
        {
            Text = text ?? "", FontSize = size, Foreground = fg ?? White, FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
            TextWrapping = wrap ? TextWrapping.Wrap : TextWrapping.NoWrap, TextTrimming = wrap ? TextTrimming.None : TextTrimming.CharacterEllipsis,
        };
        public static TextBlock Caps(string text) { var t = T(text.ToUpperInvariant(), 10.5, Dim, true); t.Margin = new Thickness(0, 6, 0, 0); return t; }
        public static TextBlock Num(string text, double size = 12.5, Brush fg = null, double width = double.NaN)
        {
            var t = T(text, size, fg, wrap: false); t.TextAlignment = TextAlignment.Right; t.Width = width;
            t.FontFeatures(); return t;
        }
        static void FontFeatures(this TextBlock t) => Typography.SetNumeralAlignment(t, FontNumeralAlignment.Tabular);

        public static string Ago(string iso) => KFmt.Ago(iso);
        public static string Day(string iso) => KT.Parse(iso) is DateTime d ? d.ToLocalTime().ToString("MMM d", CultureInfo.CurrentCulture) : "";
        public static string DayTime(string iso) => KT.Parse(iso) is DateTime d ? d.ToLocalTime().ToString("MMM d, yyyy  HH:mm", CultureInfo.CurrentCulture) : "";
        public static string Dur(double s) { int m = (int)s / 60, r = (int)s % 60; return m >= 60 ? $"{m / 60}:{m % 60:00}:{r:00}" : $"{m}:{r:00}"; }

        // ------------------------------------------------------------ layout

        public static StackPanel V(double gap, params UIElement[] kids)
        {
            var s = new StackPanel();
            foreach (var k in kids.Where(k => k != null)) { if (s.Children.Count > 0 && k is FrameworkElement f && f.Margin == default) f.Margin = new Thickness(0, gap, 0, 0); s.Children.Add(k); }
            return s;
        }
        public static StackPanel H(double gap, params UIElement[] kids)
        {
            var s = new StackPanel { Orientation = Orientation.Horizontal };
            foreach (var k in kids.Where(k => k != null)) { if (k is FrameworkElement f) { if (s.Children.Count > 0 && f.Margin == default) f.Margin = new Thickness(gap, 0, 0, 0); f.VerticalAlignment = VerticalAlignment.Center; } s.Children.Add(k); }
            return s;
        }
        // Left content fills; the right-hand items hug the edge in the order given.
        public static DockPanel Spread(UIElement left, params UIElement[] right)
        {
            var d = new DockPanel { LastChildFill = true };
            foreach (var r in right.Where(r => r != null).Reverse())
            {
                DockPanel.SetDock(r, Dock.Right);
                if (r is FrameworkElement f) { f.VerticalAlignment = VerticalAlignment.Center; if (f.Margin == default) f.Margin = new Thickness(8, 0, 0, 0); }
                d.Children.Add(r);
            }
            if (left != null) { if (left is FrameworkElement f) f.VerticalAlignment = VerticalAlignment.Center; d.Children.Add(left); }
            return d;
        }
        // Equal columns side by side, top-aligned.
        public static Grid Cols(double gap, params UIElement[] kids)
        {
            var g = new Grid();
            for (int i = 0; i < kids.Length; i++)
            {
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                if (kids[i] is FrameworkElement f) { f.Margin = new Thickness(i == 0 ? 0 : gap / 2, 0, i == kids.Length - 1 ? 0 : gap / 2, 0); f.VerticalAlignment = VerticalAlignment.Top; }
                Grid.SetColumn(kids[i], i);
                g.Children.Add(kids[i]);
            }
            return g;
        }
        public static Border Divider() => new() { Height = 1, Background = Rim, Margin = new Thickness(0, 6, 0, 6) };
        public static Border Box(UIElement child, Brush bg, double radius = 8, double pad = 10, Brush edge = null) =>
            new() { Child = child, Background = bg, CornerRadius = new CornerRadius(radius), Padding = new Thickness(pad), BorderBrush = edge, BorderThickness = new Thickness(edge != null ? 1 : 0) };
        // A box with a coloured stripe down its left edge.
        public static Border Striped(UIElement child, Brush stripe, Brush bg, double width = 3)
        {
            var g = new Grid();
            g.Children.Add(new Border { Child = child, Padding = new Thickness(10, 8, 10, 8) });
            g.Children.Add(new Rectangle { Fill = stripe, Width = width, HorizontalAlignment = HorizontalAlignment.Left });
            return new Border { Child = g, Background = bg, CornerRadius = new CornerRadius(8), ClipToBounds = true };
        }

        public static Border Card(string title, UIElement aside, out StackPanel body)
        {
            body = new StackPanel();
            var head = Spread(T(title.ToUpperInvariant(), 11, Dim, true), aside);
            head.Margin = new Thickness(0, 0, 0, 10);
            var inner = new DockPanel();
            DockPanel.SetDock(head, Dock.Top);
            inner.Children.Add(head); inner.Children.Add(body);
            var glint = new Rectangle { Height = 1, Width = 160, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(14, 0, 0, 0),
                                        Fill = new LinearGradientBrush(Fade(Ice, 0.6).Color, Colors.Transparent, 0) };
            var g = new Grid();
            g.Children.Add(new Border { Child = inner, Padding = new Thickness(14) });
            g.Children.Add(glint);
            return new Border { Child = g, Background = Surface, BorderBrush = Rim, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(11), Margin = new Thickness(0, 0, 0, 14) };
        }
        public static Border Card(string title, out StackPanel body) => Card(title, null, out body);

        // ------------------------------------------------------------ small pieces

        public static UIElement Diamond(Brush fill, double size = 7, double opacity = 1) =>
            new Rectangle { Width = size, Height = size, Fill = fill, Opacity = opacity, RenderTransformOrigin = new Point(0.5, 0.5), RenderTransform = new RotateTransform(45), VerticalAlignment = VerticalAlignment.Center };

        public static StackPanel Tag(KPlatform p, string handle = null)
        {
            var s = H(5, Diamond(Hue(p)), T(p.Label(), 11.5, Dim, wrap: false));
            if (!string.IsNullOrEmpty(handle)) s.Children.Add(new TextBlock { Text = handle, FontSize = 11.5, Foreground = White, Margin = new Thickness(5, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center });
            return s;
        }

        public static Border Pill(string text, Brush tint = null, Brush fill = null) => new()
        {
            Child = T(text, 10.5, tint ?? Dim, wrap: false), Background = fill ?? B(255, 255, 255, 18), CornerRadius = new CornerRadius(9),
            Padding = new Thickness(7, 2, 7, 2), VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Left,
        };
        public static Border Pill(string text, SolidColorBrush tint, double fill) => Pill(text, tint, Fade(tint, fill));

        public static Border SourceBadge(string source, string at = null)
        {
            string label = source switch { "api" => "live API", "import" => "file import", "sample" => "sample data", _ => source };
            var tint = source == "api" ? Good : source == "import" ? Warm : Dim;
            var r = new Rectangle { Stroke = Fade(tint, 0.45), StrokeThickness = 1, RadiusX = 4, RadiusY = 4, StrokeDashArray = source == "sample" ? new DoubleCollection { 3, 2 } : null };
            var t = T(at != null ? label + " · " + Ago(at) : label, 10.5, tint, wrap: false);
            t.Margin = new Thickness(6, 1.5, 6, 1.5);
            var g = new Grid { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Left };
            g.Children.Add(r); g.Children.Add(t);
            return new Border { Child = g };
        }

        public static UIElement Traction(int? v)
        {
            if (v == null) return Num("—", 12, Faint);
            var tint = v >= 70 ? Good : v <= 30 ? Bad : White;
            var bg = v >= 70 ? Fade(Good, 0.16) : v <= 30 ? Fade(Bad, 0.13) : B(255, 255, 255, 20);
            var t = Num(v.ToString(), 11.5, tint); t.FontWeight = FontWeights.SemiBold; t.TextAlignment = TextAlignment.Center;
            return new Border { Child = t, Background = bg, CornerRadius = new CornerRadius(5), MinWidth = 30, Padding = new Thickness(3, 1.5, 3, 1.5), HorizontalAlignment = HorizontalAlignment.Right, ToolTip = "0–100, 50 = typical for this account" };
        }

        public static Ellipse HealthDot(string health)
        {
            var fill = health == "ok" ? Good : health == "expiring" ? Warm : health is "expired" or "error" ? Bad : health == "manual" ? Deep : Faint;
            return new Ellipse { Width = 8, Height = 8, Fill = fill, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0),
                                 Effect = health == "ok" ? new System.Windows.Media.Effects.DropShadowEffect { Color = Good.Color, BlurRadius = 6, ShadowDepth = 0 } : null };
        }

        public static StackPanel Empty(string title, string text)
        {
            var s = V(8, T(title, 15, bold: true), T(text, 12.5, Dim));
            foreach (TextBlock t in s.Children) t.TextAlignment = TextAlignment.Center;
            s.Margin = new Thickness(40); s.HorizontalAlignment = HorizontalAlignment.Center; s.MaxWidth = 560;
            return s;
        }

        // The feature's mark: a gem cut from two facets.
        public static UIElement Gem(double size = 24)
        {
            var c = new Canvas { Width = size, Height = size };
            Point P(double x, double y) => new(x * size, y * size);
            var body = new Polygon { Points = new PointCollection { P(0.5, 0), P(1, 0.38), P(0.5, 1), P(0, 0.38) },
                                     Fill = new LinearGradientBrush(new GradientStopCollection { new(Color.FromRgb(232, 250, 255), 0), new(Ice.Color, 0.5), new(Deep.Color, 1) }, new Point(0, 0), new Point(1, 1)) };
            var facet = new Polygon { Points = new PointCollection { P(0.5, 0), P(1, 0.38), P(0.5, 0.38) }, Fill = B(255, 255, 255, 115) };
            c.Children.Add(body); c.Children.Add(facet);
            c.Effect = new System.Windows.Media.Effects.DropShadowEffect { Color = Ice.Color, BlurRadius = 10, ShadowDepth = 0, Opacity = 0.45 };
            return c;
        }

        // ------------------------------------------------------------ controls

        public static ResourceDictionary Res => res ??= (ResourceDictionary)XamlReader.Parse(Xaml);
        static ResourceDictionary res;

        public static Button Btn(string title, Action click, bool primary = false, bool danger = false, bool small = false)
        {
            var b = new Button { Content = title, Style = (Style)Res[primary ? "KPrimary" : "KBtn"], FontSize = small ? 11.5 : 12.5, Padding = small ? new Thickness(9, 3.5, 9, 3.5) : new Thickness(12, 6, 12, 6),
                                 Foreground = primary ? B(5, 33, 43) : danger ? Bad : White, FontWeight = primary ? FontWeights.SemiBold : FontWeights.Normal, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Left };
            b.Click += (_, _) => { try { click(); } catch (Exception e) { KristalWindow.Say(e.Message); } };
            return b;
        }
        public static Button Link(string title, Action click, double size = 12)
        {
            var b = new Button { Content = title, Style = (Style)Res["KLink"], FontSize = size, Foreground = Ice, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center };
            b.Click += (_, _) => { try { click(); } catch (Exception e) { KristalWindow.Say(e.Message); } };
            return b;
        }
        // Wraps arbitrary content as a flat clickable row.
        public static Button Clickable(UIElement content, Action click, bool selected = false)
        {
            var b = new Button { Content = content, Style = (Style)Res["KRow"], Background = selected ? Fade(Ice, 0.10) : Brushes.Transparent, HorizontalContentAlignment = HorizontalAlignment.Stretch };
            b.Click += (_, _) => { try { click(); } catch (Exception e) { KristalWindow.Say(e.Message); } };
            return b;
        }

        public static TextBox Input(string text = "", string hint = null, double height = double.NaN, bool multi = false, double size = 12.5)
        {
            var t = new TextBox { Text = text ?? "", Style = (Style)Res["KInput"], FontSize = size, Height = height, AcceptsReturn = multi, TextWrapping = multi ? TextWrapping.Wrap : TextWrapping.NoWrap,
                                  VerticalScrollBarVisibility = multi ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled, VerticalContentAlignment = multi ? VerticalAlignment.Top : VerticalAlignment.Center };
            if (hint != null) t.Tag = hint;
            return t;
        }
        public static PasswordBox Secret()
        {
            return new PasswordBox { Style = (Style)Res["KSecret"], FontSize = 12.5 };
        }

        public static ComboBox Pick<T>(IEnumerable<(T value, string label)> options, T current, Action<T> changed, double width = 160)
        {
            var c = new ComboBox { Style = (Style)Res["KCombo"], Width = width, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Left };
            var list = options.ToList();
            foreach (var (_, label) in list) c.Items.Add(new ComboBoxItem { Content = label, Style = (Style)Res["KComboItem"] });
            c.SelectedIndex = Math.Max(0, list.FindIndex(o => Equals(o.value, current)));
            c.SelectionChanged += (_, _) => { if (c.SelectedIndex >= 0) changed(list[c.SelectedIndex].value); };
            return c;
        }

        // A row of mutually exclusive choices.
        public static StackPanel Segments<T>(IEnumerable<(T value, string label)> options, T current, Action<T> changed)
        {
            var s = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var all = new List<(ToggleButton, T)>();
            foreach (var (v, label) in options)
            {
                var tb = new ToggleButton { Content = label, Style = (Style)Res["KSeg"], IsChecked = Equals(v, current), Margin = new Thickness(0, 0, 4, 0) };
                var val = v;
                tb.Click += (_, _) => { foreach (var (b, x) in all) b.IsChecked = Equals(x, val); changed(val); };
                all.Add((tb, v));
                s.Children.Add(tb);
            }
            return s;
        }
        public static ToggleButton Toggle(string label, bool on, Action<bool> changed)
        {
            var tb = new ToggleButton { Content = label, Style = (Style)Res["KSeg"], IsChecked = on, VerticalAlignment = VerticalAlignment.Center };
            tb.Click += (_, _) => changed(tb.IsChecked == true);
            return tb;
        }
        public static CheckBox Check(string label, bool on, Action<bool> changed, double size = 12)
        {
            var c = new CheckBox { Content = label, IsChecked = on, Style = (Style)Res["KCheck"], FontSize = size, VerticalAlignment = VerticalAlignment.Center };
            c.Click += (_, _) => changed(c.IsChecked == true);
            return c;
        }

        public static ScrollViewer Scroll(UIElement content) => new() { Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Style = (Style)Res["KScroll"] };

        // ------------------------------------------------------------ styles

        const string Xaml = @"
<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>
  <SolidColorBrush x:Key='edge' Color='#1ABFE0FF'/>
  <SolidColorBrush x:Key='ice' Color='#80D9F2'/>
  <Style x:Key='KBtn' TargetType='Button'>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Background' Value='#BF1F293D'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='Button'>
        <Border x:Name='b' Background='{TemplateBinding Background}' BorderBrush='{StaticResource edge}' BorderThickness='1' CornerRadius='7' Padding='{TemplateBinding Padding}'>
          <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center' TextElement.Foreground='{TemplateBinding Foreground}'/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='{StaticResource ice}'/></Trigger>
          <Trigger Property='IsPressed' Value='True'><Setter TargetName='b' Property='Background' Value='#E02A3650'/></Trigger>
          <Trigger Property='IsEnabled' Value='False'><Setter TargetName='b' Property='Opacity' Value='0.45'/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KPrimary' TargetType='Button'>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='Button'>
        <Border x:Name='b' CornerRadius='7' Padding='{TemplateBinding Padding}'>
          <Border.Background><LinearGradientBrush StartPoint='0,0' EndPoint='0,1'><GradientStop Color='#8FE0F5' Offset='0'/><GradientStop Color='#4FB3D4' Offset='1'/></LinearGradientBrush></Border.Background>
          <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center' TextElement.Foreground='{TemplateBinding Foreground}'/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Opacity' Value='0.88'/></Trigger>
          <Trigger Property='IsEnabled' Value='False'><Setter TargetName='b' Property='Opacity' Value='0.45'/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KLink' TargetType='Button'>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='Button'>
        <ContentPresenter x:Name='c' TextElement.Foreground='{TemplateBinding Foreground}'/>
        <ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='c' Property='Opacity' Value='0.75'/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KRow' TargetType='Button'>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='Button'>
        <Border x:Name='b' Background='{TemplateBinding Background}' CornerRadius='6'>
          <ContentPresenter HorizontalAlignment='Stretch'/>
        </Border>
        <ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Background' Value='#0FFFFFFF'/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KSeg' TargetType='ToggleButton'>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Foreground' Value='#D9FFFFFF'/>
    <Setter Property='FontSize' Value='12'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='ToggleButton'>
        <Border x:Name='b' Background='#99141C2A' BorderBrush='{StaticResource edge}' BorderThickness='1' CornerRadius='7' Padding='10,4'>
          <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center'/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='#8080D9F2'/></Trigger>
          <Trigger Property='IsChecked' Value='True'><Setter TargetName='b' Property='Background' Value='#4080D9F2'/><Setter TargetName='b' Property='BorderBrush' Value='{StaticResource ice}'/><Setter Property='Foreground' Value='White'/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KCheck' TargetType='CheckBox'>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='CheckBox'>
        <StackPanel Orientation='Horizontal' Background='Transparent'>
          <Border x:Name='box' Width='15' Height='15' CornerRadius='4' BorderBrush='#66FFFFFF' BorderThickness='1' Background='#5C000000' VerticalAlignment='Center'>
            <Path x:Name='tick' Data='M2.5,7.5 L6,11 L12.5,3.5' Stroke='#05212B' StrokeThickness='2' Visibility='Collapsed'/>
          </Border>
          <ContentPresenter Margin='7,0,0,0' VerticalAlignment='Center'/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property='IsChecked' Value='True'><Setter TargetName='box' Property='Background' Value='{StaticResource ice}'/><Setter TargetName='box' Property='BorderBrush' Value='{StaticResource ice}'/><Setter TargetName='tick' Property='Visibility' Value='Visible'/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KInput' TargetType='TextBox'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='CaretBrush' Value='White'/>
    <Setter Property='SelectionBrush' Value='{StaticResource ice}'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='TextBox'>
        <Border x:Name='b' Background='#5C000000' BorderBrush='{StaticResource edge}' BorderThickness='1' CornerRadius='7'>
          <Grid>
            <TextBlock x:Name='hint' Text='{TemplateBinding Tag}' Foreground='#64FFFFFF' Margin='9,6' Visibility='Collapsed' IsHitTestVisible='False' TextWrapping='Wrap'
                       VerticalAlignment='{TemplateBinding VerticalContentAlignment}'/>
            <ScrollViewer x:Name='PART_ContentHost' Margin='6,4' VerticalAlignment='{TemplateBinding VerticalContentAlignment}'/>
          </Grid>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property='Text' Value=''><Setter TargetName='hint' Property='Visibility' Value='Visible'/></Trigger>
          <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='#9980D9F2'/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KSecret' TargetType='PasswordBox'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='CaretBrush' Value='White'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='PasswordBox'>
        <Border x:Name='b' Background='#5C000000' BorderBrush='{StaticResource edge}' BorderThickness='1' CornerRadius='7'>
          <ScrollViewer x:Name='PART_ContentHost' Margin='6,4' VerticalAlignment='Center'/>
        </Border>
        <ControlTemplate.Triggers><Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='#9980D9F2'/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KComboItem' TargetType='ComboBoxItem'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='ComboBoxItem'>
        <Border x:Name='b' Background='Transparent' Padding='9,5' CornerRadius='5'><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property='IsHighlighted' Value='True'><Setter TargetName='b' Property='Background' Value='#3380D9F2'/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KCombo' TargetType='ComboBox'>
    <Setter Property='Foreground' Value='White'/>
    <Setter Property='FontSize' Value='12'/>
    <Setter Property='Cursor' Value='Hand'/>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='ComboBox'>
        <Grid>
          <ToggleButton Focusable='False' ClickMode='Press' IsChecked='{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}'>
            <ToggleButton.Template>
              <ControlTemplate TargetType='ToggleButton'>
                <Border x:Name='b' Background='#99141C2A' BorderBrush='{StaticResource edge}' BorderThickness='1' CornerRadius='7'>
                  <Path Data='M0,0 L4,4 L8,0' Stroke='#99FFFFFF' StrokeThickness='1.4' HorizontalAlignment='Right' VerticalAlignment='Center' Margin='0,0,10,0'/>
                </Border>
                <ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='#8080D9F2'/></Trigger></ControlTemplate.Triggers>
              </ControlTemplate>
            </ToggleButton.Template>
          </ToggleButton>
          <ContentPresenter IsHitTestVisible='False' Margin='10,5,26,5' VerticalAlignment='Center' Content='{TemplateBinding SelectionBoxItem}'/>
          <Popup x:Name='PART_Popup' IsOpen='{TemplateBinding IsDropDownOpen}' Placement='Bottom' AllowsTransparency='True' Focusable='False' PopupAnimation='Fade'>
            <Border Background='#F2141A26' BorderBrush='#33BFE0FF' BorderThickness='1' CornerRadius='8' Padding='4' MinWidth='{TemplateBinding ActualWidth}' MaxHeight='320'>
              <ScrollViewer VerticalScrollBarVisibility='Auto'><StackPanel IsItemsHost='True'/></ScrollViewer>
            </Border>
          </Popup>
        </Grid>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style x:Key='KScroll' TargetType='ScrollViewer'>
    <Setter Property='Template'><Setter.Value>
      <ControlTemplate TargetType='ScrollViewer'>
        <Grid>
          <ScrollContentPresenter CanContentScroll='{TemplateBinding CanContentScroll}'/>
          <ScrollBar x:Name='PART_VerticalScrollBar' HorizontalAlignment='Right' Width='8' Opacity='0.5' Maximum='{TemplateBinding ScrollableHeight}' ViewportSize='{TemplateBinding ViewportHeight}'
                     Value='{TemplateBinding VerticalOffset}' Visibility='{TemplateBinding ComputedVerticalScrollBarVisibility}'>
            <ScrollBar.Template>
              <ControlTemplate TargetType='ScrollBar'>
                <Track x:Name='PART_Track' IsDirectionReversed='True'>
                  <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType='Thumb'><Border Background='#80FFFFFF' CornerRadius='3' Margin='1,2'/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
                </Track>
              </ControlTemplate>
            </ScrollBar.Template>
          </ScrollBar>
        </Grid>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
</ResourceDictionary>";
    }
}
