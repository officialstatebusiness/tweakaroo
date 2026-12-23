using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Tweakaroo
{
    /// Word widgets. Windows has no built-in offline dictionary, so these use a small word list written
    /// for Tweakaroo. Nothing is looked up online.
    static class Words
    {
        public static readonly (string word, string kind, string meaning)[] List =
        {
            ("luminous", "adjective", "giving off light; bright, especially in the dark"),
            ("ephemeral", "adjective", "lasting a very short time"),
            ("serendipity", "noun", "finding something good without looking for it"),
            ("quixotic", "adjective", "hopeful and idealistic in a way that isn't practical"),
            ("halcyon", "adjective", "calm, happy and peaceful, usually about the past"),
            ("petrichor", "noun", "the earthy smell after rain falls on dry ground"),
            ("sonder", "noun", "the feeling that every passer-by has a life as full as your own"),
            ("liminal", "adjective", "at a boundary or threshold, between two states"),
            ("vivid", "adjective", "producing strong, clear pictures in the mind; bright and intense"),
            ("resilient", "adjective", "able to recover quickly from difficulty"),
            ("meander", "verb", "to wander slowly with no fixed direction"),
            ("zenith", "noun", "the highest point reached"),
            ("eloquent", "adjective", "fluent and persuasive in speaking or writing"),
            ("candor", "noun", "the quality of being open and honest"),
            ("tenacious", "adjective", "keeping a firm hold; not giving up easily"),
            ("lucid", "adjective", "clear and easy to understand"),
            ("ineffable", "adjective", "too great or strange to be described in words"),
            ("gregarious", "adjective", "fond of company; sociable"),
            ("wistful", "adjective", "with a gentle, sad longing"),
            ("nebula", "noun", "a cloud of gas and dust in space"),
            ("cascade", "noun", "a small waterfall, or a series of things that follow quickly"),
            ("kinetic", "adjective", "to do with movement"),
            ("pristine", "adjective", "in its original condition; spotless"),
            ("reverie", "noun", "a pleasant daydream"),
            ("solace", "noun", "comfort in a time of sadness"),
            ("verdant", "adjective", "green with plants"),
            ("whimsical", "adjective", "playfully quaint or fanciful"),
            ("zephyr", "noun", "a soft, gentle breeze"),
            ("audacious", "adjective", "bold and willing to take risks"),
            ("benevolent", "adjective", "kind and meaning well"),
            ("catalyst", "noun", "something that makes a change happen faster"),
            ("diligent", "adjective", "careful and hard-working"),
            ("enigma", "noun", "a person or thing that is mysterious"),
            ("fervent", "adjective", "showing strong, warm feeling"),
            ("glimmer", "noun", "a faint, wavering light"),
            ("hubris", "noun", "too much pride or self-confidence"),
            ("idyllic", "adjective", "extremely happy, peaceful or picturesque"),
            ("jubilant", "adjective", "feeling or showing great happiness"),
            ("labyrinth", "noun", "a complicated network of paths; a maze"),
            ("mellifluous", "adjective", "sweet and smooth to hear"),
            ("nostalgia", "noun", "a fond longing for the past"),
            ("oblivion", "noun", "the state of being unaware or forgotten"),
            ("panache", "noun", "confident, stylish flair"),
            ("radiant", "adjective", "shining brightly; glowing with happiness"),
            ("tranquil", "adjective", "free from disturbance; calm"),
            ("ubiquitous", "adjective", "found everywhere"),
            ("vortex", "noun", "a whirling mass, like a whirlpool"),
            ("wanderlust", "noun", "a strong wish to travel"),
        };

        static readonly string[][] Groups =
        {
            new[] { "happy", "glad", "cheerful", "joyful", "content", "upbeat", "delighted" },
            new[] { "sad", "unhappy", "gloomy", "downcast", "blue", "glum", "sorrowful" },
            new[] { "big", "large", "huge", "vast", "giant", "massive", "enormous" },
            new[] { "small", "little", "tiny", "compact", "minute", "petite", "slight" },
            new[] { "fast", "quick", "rapid", "swift", "speedy", "brisk", "hasty" },
            new[] { "slow", "unhurried", "leisurely", "gradual", "sluggish", "plodding" },
            new[] { "smart", "clever", "bright", "sharp", "wise", "brilliant", "astute" },
            new[] { "good", "fine", "great", "excellent", "solid", "decent", "superb" },
            new[] { "bad", "poor", "awful", "dreadful", "lousy", "faulty", "inferior" },
            new[] { "beautiful", "lovely", "pretty", "gorgeous", "stunning", "striking" },
            new[] { "strange", "odd", "weird", "unusual", "curious", "peculiar", "bizarre" },
            new[] { "angry", "mad", "furious", "irate", "cross", "annoyed", "livid" },
            new[] { "calm", "peaceful", "tranquil", "serene", "still", "relaxed", "quiet" },
            new[] { "brave", "bold", "daring", "fearless", "heroic", "valiant", "plucky" },
            new[] { "begin", "start", "launch", "open", "kick off", "set off", "commence" },
            new[] { "end", "finish", "stop", "close", "wrap up", "conclude", "complete" },
            new[] { "make", "build", "create", "craft", "form", "produce", "assemble" },
            new[] { "look", "see", "watch", "view", "glance", "observe", "gaze" },
            new[] { "say", "tell", "state", "speak", "mention", "remark", "declare" },
            new[] { "easy", "simple", "effortless", "plain", "basic", "painless" },
            new[] { "hard", "difficult", "tough", "tricky", "demanding", "challenging" },
            new[] { "bright", "shiny", "glowing", "luminous", "radiant", "vivid", "dazzling" },
            new[] { "dark", "dim", "shadowy", "murky", "gloomy", "unlit", "inky" },
            new[] { "funny", "amusing", "comic", "witty", "hilarious", "playful" },
            new[] { "tired", "sleepy", "weary", "drained", "worn out", "drowsy" },
            new[] { "cold", "chilly", "icy", "frosty", "freezing", "cool", "nippy" },
            new[] { "hot", "warm", "heated", "baking", "scorching", "sweltering" },
            new[] { "old", "aged", "ancient", "vintage", "antique", "elderly" },
            new[] { "new", "fresh", "modern", "recent", "novel", "latest" },
        };

        /// Daily lines, written for Tweakaroo.
        public static readonly string[] Lines =
        {
            "Small steps still cover the whole distance.",
            "Make it work, then make it beautiful.",
            "The best time to tidy the desktop was yesterday. The second best is now.",
            "Curiosity is a lamp you carry yourself.",
            "Rest is part of the work.",
            "A clear screen makes room for a clear head.",
            "Every expert was once confused by the settings.",
            "Do one thing today that future you will thank you for.",
            "Good ideas like a blank page and a quiet room.",
            "If it glows, it goes.",
            "Ship it, then shine it.",
            "Your pace is the right pace.",
            "Questions open more doors than answers.",
            "Be the colour on someone's grey day.",
            "The shortest path is the one you actually take.",
            "Mistakes are just drafts.",
            "Keep the fun in the machine.",
            "Notice three good things before lunch.",
            "Finish the small task first; it makes room for the big one.",
            "Kindness takes no extra memory.",
            "Today's practice is tomorrow's talent.",
            "Leave things a little better than you found them.",
            "Breathe out, then decide.",
            "Light travels fast; so can good news.",
            "There's always one more setting to tweak.",
            "Focus is choosing what to ignore.",
            "Make room for wonder.",
            "Even the moon has phases.",
            "Start where you are, with what you have.",
            "Done is a feature.",
        };

        public static FrameworkElement Dictionary(SkinStyle s)
        {
            var box = WidgetBodies.Box(s, "", false);
            box.BorderThickness = new Thickness(0, 0, 0, 1); box.BorderBrush = s.Edge;
            var res = s.Label("Type a word and press Enter", 12, true);
            box.KeyDown += (_, e) =>
            {
                if (e.Key != Key.Enter) return;
                var w = box.Text.Trim().ToLowerInvariant();
                var hit = List.FirstOrDefault(x => x.word == w);
                res.Text = hit.word != null ? $"{hit.word} ({hit.kind}): {hit.meaning}" : s.T("Not in the built-in word list.");
            };
            return WidgetBodies.Title(s, "Dictionary", WidgetBodies.Stack(box, res));
        }

        public static FrameworkElement Thesaurus(SkinStyle s)
        {
            var box = WidgetBodies.Box(s, "", false);
            box.BorderThickness = new Thickness(0, 0, 0, 1); box.BorderBrush = s.Edge;
            var res = s.Label("Type a word and press Enter", 12, true);
            box.KeyDown += (_, e) =>
            {
                if (e.Key != Key.Enter) return;
                var w = box.Text.Trim().ToLowerInvariant();
                var g = Groups.FirstOrDefault(x => x.Contains(w));
                res.Text = g == null ? s.T("No similar words in the built-in list.") : string.Join(", ", g.Where(x => x != w));
            };
            return WidgetBodies.Title(s, "Similar words", WidgetBodies.Stack(box, res));
        }

        public static FrameworkElement OfTheDay(SkinStyle s)
        {
            var w = List[DateTime.Today.DayOfYear % List.Length];
            var word = s.Label(w.word, 26, weight: FontWeights.Bold); word.Foreground = s.Accent;
            return WidgetBodies.Title(s, "Word of the day", WidgetBodies.Stack(word, s.Label(w.kind, 11, true), s.Label(w.meaning, 13)));
        }
    }

    /// Web page and online video widgets, using the browser control built into Windows 10/11.
    static class Web
    {
        public static FrameworkElement Make(WidgetWindow w, SkinStyle s, WidgetItem it)
        {
            if (string.IsNullOrWhiteSpace(it.Text) || !Uri.TryCreate(it.Text.Contains("://") ? it.Text : "https://" + it.Text, UriKind.Absolute, out var uri))
                return s.Label("Right-click › Settings to set a web address", 12, true);
            try { CoreWebView2Environment.GetAvailableBrowserVersionString(); }
            catch { return s.Label("This widget needs the web view runtime that comes with Windows 11 and up-to-date Windows 10.", 11, true); }
            var view = new WebView2
            {
                CreationProperties = new CoreWebView2CreationProperties { UserDataFolder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Tweakaroo", "Web") },
                Source = uri,
            };
            w.Cleanup += view.Dispose;
            return new Border { Child = view, Margin = new Thickness(-6) };
        }
    }
}
