using System.Windows;
using System.Windows.Controls;

namespace Tweakaroo
{
    /// First run: nothing in the app starts until the 18-or-older box has been ticked once.
    /// The wording is the agreed adults-only wording, used word for word. Do not reword it here.
    public static class AgeGate
    {
        public const string Statement = "Tweakaroo is made for adults. It is intended for people 18 and older and is not directed at children.";
        public const string Rule = "You must be at least 18 years old to use the App. By using it, you confirm that you are.";
        public const string Tick = "I am 18 or older";

        /// Shows the question. True only when the box was ticked and Continue was pressed.
        public static bool Ask()
        {
            var win = new Window
            {
                Title = "Tweakaroo", SizeToContent = SizeToContent.WidthAndHeight, ResizeMode = ResizeMode.NoResize,
                WindowStartupLocation = WindowStartupLocation.CenterScreen, ShowInTaskbar = true,
            };
            var tick = new CheckBox { Content = Tick, FontSize = 14, Margin = new Thickness(0, 14, 0, 0) };
            var go = new Button { Content = "Continue", IsDefault = true, IsEnabled = false, Padding = new Thickness(18, 6, 18, 6), Margin = new Thickness(8, 0, 0, 0) };
            var quit = new Button { Content = "Quit", IsCancel = true, Padding = new Thickness(18, 6, 18, 6) };
            tick.Checked += (_, _) => go.IsEnabled = true;
            tick.Unchecked += (_, _) => go.IsEnabled = false;
            bool ok = false;
            go.Click += (_, _) => { ok = tick.IsChecked == true; win.Close(); };
            quit.Click += (_, _) => win.Close();

            var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 18, 0, 0) };
            buttons.Children.Add(quit);
            buttons.Children.Add(go);

            var body = new StackPanel { Margin = new Thickness(24), Width = 420 };
            body.Children.Add(new TextBlock { Text = "Tweakaroo", FontSize = 22, FontWeight = FontWeights.Bold });
            body.Children.Add(new TextBlock { Text = Statement, TextWrapping = TextWrapping.Wrap, FontSize = 14, Margin = new Thickness(0, 12, 0, 0) });
            body.Children.Add(new TextBlock { Text = Rule, TextWrapping = TextWrapping.Wrap, FontSize = 14, Margin = new Thickness(0, 8, 0, 0) });
            body.Children.Add(tick);
            body.Children.Add(buttons);
            win.Content = body;
            win.ShowDialog();
            return ok;
        }
    }
}
