using System;
using System.Windows.Media;

// The parts of the model that need WPF. Model.cs stays free of it so it can be unit tested on any system.
namespace Tweakaroo
{
    public partial struct RGB
    {
        public Color C(double a = 1) => Color.FromArgb((byte)Math.Round(Math.Clamp(a, 0, 1) * 255), B8(R), B8(G), B8(B));
    }

    /// The one place settings live. Anything that draws listens to Changed.
    public static class AppState
    {
        public static FX Fx = Store.Load<FX>("fx.json");
        public static event Action Changed;
        static bool pending;

        public static void Update(Action<FX> change)
        {
            change(Fx);
            Fire();
        }

        public static void Apply(Theme t) { Fx = t.Make(Fx); Fire(); }

        public static void Fire()
        {
            Changed?.Invoke();
            if (pending) return;
            pending = true;
            System.Windows.Threading.Dispatcher.CurrentDispatcher.BeginInvoke(new Action(() => { pending = false; Store.Save("fx.json", Fx); }), System.Windows.Threading.DispatcherPriority.Background);
        }
    }
}
