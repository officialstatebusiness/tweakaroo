using System.Collections.Generic;
using System.Text.RegularExpressions;

namespace Tweakaroo
{
    /// Reading chat lines and pasted links. No window code, so it can be unit tested on any system.
    public static class ChatParsing
    {
        public static (Dictionary<string, string>, string) SplitTags(string raw)
        {
            var tags = new Dictionary<string, string>();
            if (!raw.StartsWith("@")) return (tags, raw);
            int sp = raw.IndexOf(' ');
            if (sp < 0) return (tags, raw);
            foreach (var kv in raw.Substring(1, sp - 1).Split(';'))
            {
                int eq = kv.IndexOf('=');
                if (eq > 0) tags[kv.Substring(0, eq)] = kv.Substring(eq + 1).Replace("\\s", " ");
            }
            return (tags, raw.Substring(sp + 1));
        }

        public static string VideoId(string link)
        {
            link = (link ?? "").Trim();
            var m = Regex.Match(link, @"(?:v=|youtu\.be/|/live/|/shorts/|/embed/)([A-Za-z0-9_-]{11})");
            if (m.Success) return m.Groups[1].Value;
            return Regex.IsMatch(link, @"^[A-Za-z0-9_-]{11}$") ? link : null;
        }
    }
}
