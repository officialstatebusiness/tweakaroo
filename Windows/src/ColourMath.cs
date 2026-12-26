using System.Globalization;

namespace Tweakaroo
{
    /// Colour parsing with no WPF types, so it can be unit tested on any system.
    public static class ColourMath
    {
        /// Splits 0xRRGGBB into its three channels.
        public static (byte R, byte G, byte B) Unpack(uint v) => ((byte)(v >> 16), (byte)(v >> 8), (byte)v);

        /// Reads exactly "#RRGGBB"; anything else is null.
        public static (byte R, byte G, byte B)? ParseHex(string hex)
        {
            if (string.IsNullOrEmpty(hex) || hex.Length != 7 || hex[0] != '#') return null;
            for (int i = 1; i < 7; i++) if (!char.IsAsciiHexDigit(hex[i])) return null;
            return Unpack(uint.Parse(hex.Substring(1), NumberStyles.HexNumber, CultureInfo.InvariantCulture));
        }
    }
}
