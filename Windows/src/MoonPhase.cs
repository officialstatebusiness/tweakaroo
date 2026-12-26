using System;

namespace Tweakaroo
{
    /// Where the moon is in its cycle. No window code, so it can be unit tested on any system.
    public static class MoonPhase
    {
        public static double Phase(DateTime utc)
        {
            var newMoon = new DateTime(2000, 1, 6, 18, 14, 0, DateTimeKind.Utc);
            double days = (utc - newMoon).TotalDays;
            double p = days / 29.530588853 % 1;
            return p < 0 ? p + 1 : p;
        }

        public static string PhaseName(double p) => p switch
        {
            < 0.03 or > 0.97 => "New moon", < 0.22 => "Waxing crescent", < 0.28 => "First quarter", < 0.47 => "Waxing gibbous",
            < 0.53 => "Full moon", < 0.72 => "Waning gibbous", < 0.78 => "Last quarter", _ => "Waning crescent",
        };
    }
}
