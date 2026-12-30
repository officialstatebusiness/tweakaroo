using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.Linq;
using System.Net.Http;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;

namespace Tweakaroo
{
    public enum ChatSource { LiveStream, LiveVideo, Custom }

    public class ChatLine
    {
        public string Name, Text;
        public double Hue;
        public Color? Colour;   // the sender's own name colour, when the platform has one
        public DateTime Time = DateTime.Now;
        public string Id, UserId, Login;   // what the site calls the message and its sender, when it says
        public bool Own;                   // a line typed in Tweakaroo; never filtered
        public bool? Member;               // subscriber, moderator or owner; null when the site doesn't say
    }

    /// Which lines stay off this screen. Nothing here reaches the stream itself.
    public class ChatRules
    {
        readonly HashSet<string> people;
        readonly List<string> words;
        readonly bool membersOnly;

        ChatRules(IEnumerable<string> hidePeople, IEnumerable<string> hideWords, bool members)
        {
            people = new HashSet<string>((hidePeople ?? Enumerable.Empty<string>()).Select(Key).Where(k => k.Length > 0));
            words = (hideWords ?? Enumerable.Empty<string>()).Where(w => !string.IsNullOrWhiteSpace(w)).Select(w => w.Trim()).ToList();
            membersOnly = members;
        }

        public static ChatRules From(StudioSettings s) => new(s.HiddenPeople, s.HiddenWords, s.MembersOnly);

        public static string Key(string name)
        {
            var k = (name ?? "").Trim().ToLowerInvariant();
            return k.StartsWith("@") ? k.Substring(1) : k;
        }

        /// Case, accents and wide letters folded; every run of anything else becomes one space.
        static string Plain(string text)
        {
            var sb = new StringBuilder(" ");
            string d;
            try { d = (text ?? "").Normalize(NormalizationForm.FormKD); } catch (ArgumentException) { d = text; }   // broken half-characters
            foreach (var ch in d)
            {
                if (CharUnicodeInfo.GetUnicodeCategory(ch) == UnicodeCategory.NonSpacingMark) continue;
                if (char.IsLetterOrDigit(ch)) sb.Append(char.ToLowerInvariant(ch));
                else if (sb[^1] != ' ') sb.Append(' ');
            }
            if (sb[^1] != ' ') sb.Append(' ');
            return sb.ToString();
        }

        /// Whole words only, except for signs, emoji and scripts written without spaces.
        static bool Has(string word, string text)
        {
            var w = Plain(word);
            if (w.Trim().Length == 0 || word.Any(c => c >= 0x2E80)) return (text ?? "").Contains(word, StringComparison.OrdinalIgnoreCase);
            return Plain(text).Contains(w, StringComparison.Ordinal);
        }

        public bool Hides(ChatLine l)
        {
            if (l.Own) return false;
            if (people.Contains(Key(l.Name)) || (l.Login != null && people.Contains(Key(l.Login)))) return true;
            if (membersOnly && l.Member == false) return true;
            return words.Any(w => Has(w, l.Text));
        }
    }

    /// The rules the stream itself has on, as the site reports them.
    public class ChatRoom
    {
        public int Slow, Followers = -1;
        public bool Subs, Emotes, Unique;

        /// The site sends everything on joining and later only what changed.
        public void Merge(Dictionary<string, string> tags)
        {
            if (tags.TryGetValue("slow", out var s) && int.TryParse(s, out var sn)) Slow = sn;
            if (tags.TryGetValue("followers-only", out var f) && int.TryParse(f, out var fn)) Followers = fn;
            if (tags.TryGetValue("subs-only", out var o)) Subs = o == "1";
            if (tags.TryGetValue("emote-only", out var e)) Emotes = e == "1";
            if (tags.TryGetValue("r9k", out var u)) Unique = u == "1";
        }

        public string Notice
        {
            get
            {
                var n = new List<string>();
                if (Slow > 0) n.Add($"Slow mode ({Slow}s)");
                if (Followers >= 0) n.Add(Followers > 0 ? $"Followers only ({Followers} min)" : "Followers only");
                if (Subs) n.Add("Subscribers only");
                if (Emotes) n.Add("Emotes only");
                if (Unique) n.Add("No repeated messages");
                return string.Join(" · ", n);
            }
        }
    }

    /// Reads live chat. Every source is read-only: Tweakaroo never signs in as you and never posts.
    /// - Live-stream site: the public chat server, signed in anonymously.
    /// - Live video site: the official live-chat API with your own API key.
    /// - Custom: any IRC-style chat server over a web socket.
    public static class ChatFeed
    {
        public static readonly ObservableCollection<ChatLine> Lines = new();
        public static string State = "Not connected";
        public static bool Connected;
        public static bool Failed;
        public static event Action StateChanged;
        // Everything from here to the timers is used on the window thread only.
        public static int Received, Hidden, SinceFold;
        public static int? Viewers;
        public static ChatRoom Room = new();
        public static readonly List<ChatLine> Waiting = new();   // held back by the chat delay
        static readonly Dictionary<string, DateTime> lastSeen = new();
        static ChatRules rules;
        static DispatcherTimer release, touch;
        static CancellationTokenSource cts;
        static readonly HttpClient http = new() { Timeout = TimeSpan.FromSeconds(15) };

        static ChatFeed() { http.DefaultRequestHeaders.UserAgent.ParseAdd("Mozilla/5.0 (Windows NT 10.0; Win64; x64) Tweakaroo/2.0"); }

        static void SetState(string s, bool connected = false, bool failed = false)
        {
            Application.Current?.Dispatcher.BeginInvoke(new Action(() =>
            {
                State = s; Connected = connected; Failed = failed;
                StateChanged?.Invoke();
            }));
        }

        static void Ui(Action a) => Application.Current?.Dispatcher.BeginInvoke(a);
        /// Work from a connection; dropped when that connection has been closed in the meantime.
        static void Post(CancellationToken t, Action a) => Ui(() => { if (!t.IsCancellationRequested) a(); });

        public static ChatRules Rules => rules ??= ChatRules.From(Studio.S);

        /// Tells the window and the panel that something changed, at most about three times a second.
        static void Touch()
        {
            if (touch == null)
            {
                touch = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(300) };
                touch.Tick += (_, _) => { touch.Stop(); StateChanged?.Invoke(); };
            }
            if (!touch.IsEnabled) touch.Start();
        }

        static void Arrive(ChatLine l)
        {
            l.Time = DateTime.Now;
            Received++;
            Touch();
            if (Rules.Hides(l)) { Hidden++; return; }
            double slow = Studio.S.ChatSlow;
            if (slow > 0)
            {
                var who = l.UserId ?? ChatRules.Key(l.Name);
                if (lastSeen.TryGetValue(who, out var last) && (l.Time - last).TotalSeconds < slow) { Hidden++; return; }
                lastSeen[who] = l.Time;
                if (lastSeen.Count > 500)
                    foreach (var old in lastSeen.Where(k => (l.Time - k.Value).TotalSeconds >= slow).Select(k => k.Key).ToList()) lastSeen.Remove(old);
            }
            if (Studio.S.ChatDelay <= 0 && Waiting.Count == 0) { Show(l); return; }
            Waiting.Add(l);
            if (Waiting.Count > 600) Waiting.RemoveAt(0);
            if (release == null || !release.IsEnabled) Release();
        }

        static void Show(ChatLine l)
        {
            Lines.Add(l);
            while (Lines.Count > 60) Lines.RemoveAt(0);
            if (Studio.S.ChatFolded) SinceFold++;
            Touch();
        }

        /// Shows the waiting lines whose time has come and sets one timer for the next.
        static void Release()
        {
            release?.Stop();
            var delay = TimeSpan.FromSeconds(Math.Max(0, Studio.S.ChatDelay));
            while (Waiting.Count > 0 && DateTime.Now - Waiting[0].Time >= delay)
            {
                var l = Waiting[0];
                Waiting.RemoveAt(0);
                l.Time = DateTime.Now;   // it fades from when it is first seen
                Show(l);
            }
            if (Waiting.Count == 0) return;
            if (release == null)
            {
                release = new DispatcherTimer(DispatcherPriority.Background);
                release.Tick += (_, _) => Release();
            }
            var next = Waiting[0].Time + delay - DateTime.Now;
            release.Interval = next > TimeSpan.FromMilliseconds(50) ? next : TimeSpan.FromMilliseconds(50);
            release.Start();
        }

        static void ClearWaiting() { release?.Stop(); Waiting.Clear(); lastSeen.Clear(); Touch(); }

        static void HangUp() { Room = new ChatRoom(); Viewers = null; Touch(); }

        /// Takes lines off the screen and out of the waiting list. Your own lines stay.
        static void TakeOut(Func<ChatLine, bool> which)
        {
            for (int i = Lines.Count - 1; i >= 0; i--)
                if (!Lines[i].Own && which(Lines[i])) Lines.RemoveAt(i);
            Waiting.RemoveAll(l => which(l));
            Touch();
        }

        public static void HideLine(ChatLine l) => TakeOut(x => ReferenceEquals(x, l));

        /// Call after any chat filter changes.
        public static void RulesChanged()
        {
            rules = ChatRules.From(Studio.S);
            TakeOut(rules.Hides);
            Release();
        }

        public static void Connect()
        {
            Disconnect();
            var S = Studio.S;
            cts = new CancellationTokenSource();
            var token = cts.Token;
            Post(token, () => { Received = 0; Hidden = 0; Touch(); });
            Task.Run(async () =>
            {
                try
                {
                    switch (S.Source)
                    {
                        case ChatSource.LiveStream: await LiveStream(S.Channel, token); break;
                        case ChatSource.LiveVideo: await LiveVideo(S.LiveVideoKey, S.LiveVideoLink, token); break;
                        default: await Irc(S.Server, S.Channel, false, token); break;
                    }
                }
                catch (OperationCanceledException) { }
                catch (Exception e) { if (!token.IsCancellationRequested) SetState("Disconnected: " + e.Message, failed: true); }
                Post(token, HangUp);
            });
        }

        public static void Disconnect()
        {
            try { cts?.Cancel(); } catch { }
            cts = null;
            Ui(() => { ClearWaiting(); HangUp(); });
            SetState("Not connected");
        }

        static double HueOf(string name) => (name.Aggregate(7, (a, c) => a * 31 + c) & 0xFFFF) / 65535.0;

        /// A line of your own. It skips the filters and the delay.
        public static void Add(string name, string text, Color? colour = null)
        {
            Ui(() => Show(new ChatLine { Name = name, Text = text, Hue = HueOf(name), Colour = colour, Own = true }));
        }

        // ------------------------------------------------------------ IRC (live-stream site and custom)

        static Task LiveStream(string channel, CancellationToken t)
        {
            var chan = (channel ?? "").Trim().TrimStart('#').ToLowerInvariant();
            if (chan.Contains('/')) chan = chan.TrimEnd('/').Split('/').Last();   // a pasted channel link works too
            if (chan.Length == 0) { SetState("Type the live-stream site channel name first.", failed: true); return Task.CompletedTask; }
            return Irc("wss://irc-ws.chat.twitch.tv:443", chan, true, t);
        }

        static async Task Irc(string server, string channel, bool liveSite, CancellationToken t)
        {
            var addr = (server ?? "").Trim();
            if (addr.Length == 0) { SetState("No chat server set. Lines you type below still show.", failed: true); return; }
            if (!Uri.TryCreate(addr, UriKind.Absolute, out var uri) || (uri.Scheme != "wss" && uri.Scheme != "ws")) { SetState("The address must start with wss://", failed: true); return; }
            var chan = (channel ?? "").Trim().TrimStart('#').ToLowerInvariant();
            int attempts = 0;
            while (!t.IsCancellationRequested)
            {
                using var sock = new ClientWebSocket();
                SetState(liveSite ? $"Connecting to #{chan}…" : "Connecting…");
                await sock.ConnectAsync(uri, t);
                // Anonymous read-only sign-in. The live-stream site accepts "justinfan" + digits with no password.
                if (liveSite) { await Send(sock, "PASS SCHMOOPIIE", t); await Send(sock, "CAP REQ :twitch.tv/tags twitch.tv/commands", t); }
                await Send(sock, (liveSite ? "NICK justinfan" : "NICK viewer") + Random.Shared.Next(10000, 99999), t);
                if (chan.Length > 0) await Send(sock, "JOIN #" + chan, t);
                bool reconnect = false;
                var buf = new byte[32768];
                var sb = new StringBuilder();
                while (sock.State == WebSocketState.Open && !t.IsCancellationRequested && !reconnect)
                {
                    var res = await sock.ReceiveAsync(buf, t);
                    if (res.MessageType == WebSocketMessageType.Close) break;
                    sb.Append(Encoding.UTF8.GetString(buf, 0, res.Count));
                    if (!res.EndOfMessage) continue;
                    foreach (var raw in sb.ToString().Split("\r\n", StringSplitOptions.RemoveEmptyEntries))
                    {
                        var (tags, line) = ChatParsing.SplitTags(raw);
                        // The command word decides, so chat text that happens to contain one changes nothing.
                        var w = line.Split(' ');
                        var cmd = line.StartsWith(":") ? (w.Length > 1 ? w[1] : "") : w[0];
                        if (cmd == "PING") { await Send(sock, "PONG" + line.Substring(4), t); continue; }
                        if (cmd == "RECONNECT") { reconnect = true; break; }
                        if (cmd == "NOTICE" && line.Contains("Login")) { SetState("The chat server refused the sign-in.", failed: true); return; }
                        if (cmd == "ROOMSTATE") Post(t, () => { Room.Merge(tags); Touch(); });
                        if (cmd == "JOIN" || cmd == "366" || cmd == "ROOMSTATE") { attempts = 0; SetState(chan.Length > 0 ? $"Connected to #{chan} · reading only" : "Connected · reading only", connected: true); continue; }
                        if (cmd == "001" && chan.Length == 0) { SetState("Connected · reading only", connected: true); continue; }
                        if (cmd == "CLEARMSG")   // a moderator removed one message
                        {
                            if (tags.TryGetValue("target-msg-id", out var mid) && mid.Length > 0) Post(t, () => TakeOut(l => l.Id == mid));
                            continue;
                        }
                        if (cmd == "CLEARCHAT")   // someone was timed out or banned, or (with no name) the whole chat was cleared
                        {
                            int at = line.IndexOf(" :", 1, StringComparison.Ordinal);
                            var who = at < 0 ? "" : ChatRules.Key(line.Substring(at + 2));
                            tags.TryGetValue("target-user-id", out var uid);
                            if (who.Length == 0 && string.IsNullOrEmpty(uid)) Post(t, () => TakeOut(_ => true));
                            else Post(t, () => TakeOut(l => (!string.IsNullOrEmpty(uid) && l.UserId == uid) || (who.Length > 0 && ChatRules.Key(l.Login) == who)));
                            continue;
                        }
                        if (cmd != "PRIVMSG") continue;
                        int p = line.IndexOf(" PRIVMSG ", StringComparison.Ordinal);
                        if (!line.StartsWith(":") || p < 0) continue;
                        int bang = line.IndexOf('!');
                        string nick = line.Substring(1, (bang > 0 && bang < p ? bang : p) - 1);
                        int colon = line.IndexOf(" :", p, StringComparison.Ordinal);
                        if (colon < 0) continue;
                        var login = nick;
                        if (tags.TryGetValue("display-name", out var dn) && dn.Length > 0) nick = dn;
                        Color? col = tags.TryGetValue("color", out var hex) ? ParseHex(hex) : null;
                        var text = line.Substring(colon + 2);
                        if (text.StartsWith("\u0001ACTION ")) text = text.Substring(8).TrimEnd('\u0001');
                        var got = new ChatLine { Name = nick, Text = text, Hue = HueOf(nick), Colour = col, Login = login, Id = Tag(tags, "id"), UserId = Tag(tags, "user-id"), Member = MemberOf(tags) };
                        Post(t, () => Arrive(got));
                    }
                    sb.Clear();
                }
                if (t.IsCancellationRequested) return;
                // Dropped or asked to reconnect: try again with a growing pause.
                attempts++;
                Post(t, HangUp);
                SetState($"Connection lost, reconnecting (try {attempts})…", failed: true);
                await Task.Delay(TimeSpan.FromSeconds(Math.Min(30, 2 * attempts)), t);
            }
        }

        static string Tag(Dictionary<string, string> tags, string key) => tags.TryGetValue(key, out var v) && v.Length > 0 ? v : null;

        /// Null when the server says nothing about roles, so those lines still show.
        static bool? MemberOf(Dictionary<string, string> tags)
        {
            if (!tags.ContainsKey("mod") && !tags.ContainsKey("subscriber") && !tags.ContainsKey("badges")) return null;
            if (Tag(tags, "mod") == "1" || Tag(tags, "subscriber") == "1") return true;
            var badges = Tag(tags, "badges") ?? "";
            return new[] { "broadcaster", "moderator", "subscriber", "founder" }.Any(b => badges.Contains(b));
        }

        static Color? ParseHex(string hex)
        {
            return HexColour.ParseHex(hex) is { } c ? Color.FromRgb(c.R, c.G, c.B) : null;
        }

        static Task Send(ClientWebSocket s, string line, CancellationToken t) => s.SendAsync(Encoding.UTF8.GetBytes(line + "\r\n"), WebSocketMessageType.Text, true, t);

        // ------------------------------------------------------------ Live video site

        static async Task<JsonDocument> GetJson(string url, CancellationToken t)
        {
            using var resp = await http.GetAsync(url, t);
            var body = await resp.Content.ReadAsStringAsync(t);
            var doc = JsonDocument.Parse(body);
            if (!resp.IsSuccessStatusCode)
            {
                string msg = doc.RootElement.TryGetProperty("error", out var e) && e.TryGetProperty("message", out var m) ? m.GetString() : resp.ReasonPhrase;
                doc.Dispose();
                throw new InvalidOperationException(Regex.Replace(msg ?? "request failed", "<.*?>", ""));
            }
            return doc;
        }

        static string Str(JsonElement e, string name) => e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        static JsonElement Sub(JsonElement e, string name) => e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var v) ? v : default;

        static bool? MemberOf(JsonElement author)
        {
            bool? m = null;
            foreach (var f in new[] { "isChatOwner", "isChatModerator", "isChatSponsor" })
            {
                var k = Sub(author, f).ValueKind;
                if (k == JsonValueKind.True) return true;
                if (k == JsonValueKind.False) m = false;
            }
            return m;
        }

        static void SetViewers(JsonElement details, CancellationToken t)
        {
            int? n = int.TryParse(Str(details, "concurrentViewers"), out var c) ? c : null;
            Post(t, () => { Viewers = Studio.S.ShowViewers ? n : null; Touch(); });
        }

        /// The viewer count is an extra: if it can't be read, chat carries on.
        static async Task ReadViewers(string id, string key, CancellationToken t)
        {
            try
            {
                using var v = await GetJson($"https://www.googleapis.com/youtube/v3/videos?part=liveStreamingDetails&id={id}&key={Uri.EscapeDataString(key)}", t);
                var items = v.RootElement.GetProperty("items");
                SetViewers(items.GetArrayLength() > 0 ? Sub(items[0], "liveStreamingDetails") : default, t);
            }
            catch (Exception) when (!t.IsCancellationRequested) { SetViewers(default, t); }
        }

        static async Task LiveVideo(string key, string link, CancellationToken t)
        {
            key = (key ?? "").Trim();
            var id = ChatParsing.VideoId(link);
            if (key.Length == 0) { SetState("Paste your video site API key first (see the note under it).", failed: true); return; }
            if (id == null) { SetState("Paste the link of the live stream.", failed: true); return; }
            SetState("Finding the live chat…");
            string chatId;
            var nextViewers = DateTime.MinValue;
            using (var v = await GetJson($"https://www.googleapis.com/youtube/v3/videos?part=liveStreamingDetails&id={id}&key={Uri.EscapeDataString(key)}", t))
            {
                var items = v.RootElement.GetProperty("items");
                if (items.GetArrayLength() == 0) { SetState("That video wasn't found.", failed: true); return; }
                if (!items[0].TryGetProperty("liveStreamingDetails", out var d) || !d.TryGetProperty("activeLiveChatId", out var c))
                { SetState("That video isn't live right now, or its chat is off.", failed: true); return; }
                chatId = c.GetString();
                if (Studio.S.ShowViewers) { SetViewers(d, t); nextViewers = DateTime.UtcNow.AddMinutes(1); }
            }
            SetState("Connected to video-site live chat · reading only", connected: true);
            string page = null;
            bool first = true;
            while (!t.IsCancellationRequested)
            {
                int wait = 5000;
                try
                {
                    var url = $"https://www.googleapis.com/youtube/v3/liveChat/messages?liveChatId={Uri.EscapeDataString(chatId)}&part=id,snippet,authorDetails&maxResults=200&key={Uri.EscapeDataString(key)}"
                        + (page != null ? "&pageToken=" + Uri.EscapeDataString(page) : "");
                    using var doc = await GetJson(url, t);
                    var root = doc.RootElement;
                    page = root.TryGetProperty("nextPageToken", out var np) ? np.GetString() : page;
                    if (root.TryGetProperty("pollingIntervalMillis", out var pi)) wait = Math.Max(1000, pi.GetInt32());   // the site says how long to wait
                    var items = root.GetProperty("items").EnumerateArray().ToList();
                    if (first && items.Count > 8) items = items.Skip(items.Count - 8).ToList();   // only the last few on joining
                    first = false;
                    foreach (var it in items)
                    {
                        var sn = it.GetProperty("snippet");
                        var mid = Str(it, "id");
                        switch (Str(sn, "type"))
                        {
                            case "messageDeletedEvent":
                                var gone = Str(Sub(sn, "messageDeletedDetails"), "deletedMessageId");
                                if (gone != null) Post(t, () => TakeOut(l => l.Id == gone));
                                continue;
                            case "tombstone":
                                if (mid != null) Post(t, () => TakeOut(l => l.Id == mid));
                                continue;
                            case "userBannedEvent":
                                var banned = Str(Sub(Sub(sn, "userBannedDetails"), "bannedUserDetails"), "channelId");
                                if (banned != null) Post(t, () => TakeOut(l => l.UserId == banned));
                                break;
                            case "sponsorOnlyModeStartedEvent": Post(t, () => { Room.Subs = true; Touch(); }); break;
                            case "sponsorOnlyModeEndedEvent": Post(t, () => { Room.Subs = false; Touch(); }); break;
                        }
                        var text = Str(sn, "displayMessage");
                        if (string.IsNullOrEmpty(text)) continue;
                        var author = Sub(it, "authorDetails");
                        var name = Str(author, "displayName") ?? "viewer";
                        var got = new ChatLine { Name = name, Text = text, Hue = HueOf(name), Id = mid, UserId = Str(author, "channelId"), Member = MemberOf(author) };
                        Post(t, () => Arrive(got));
                    }
                    if (root.TryGetProperty("offlineAt", out _)) { SetState("The stream has ended.", failed: true); return; }
                    if (!Connected) SetState("Connected to video-site live chat · reading only", connected: true);
                }
                catch (OperationCanceledException) { throw; }
                catch (Exception e)
                {
                    SetState("Video site: " + e.Message + " (retrying)", failed: true);
                    wait = 15000;
                }
                if (Studio.S.ShowViewers && DateTime.UtcNow >= nextViewers)
                {
                    nextViewers = DateTime.UtcNow.AddMinutes(1);
                    await ReadViewers(id, key, t);
                }
                await Task.Delay(wait, t);
            }
        }
    }

    /// The chat on screen: Column, Bubbles, or See-through (no box at all: lines with a soft shadow that
    /// drift up as new ones arrive and fade out towards the top).
    class ChatWindow : Window
    {
        readonly StackPanel list = new() { VerticalAlignment = VerticalAlignment.Bottom };
        readonly TranslateTransform drift = new();
        readonly Grid area = new() { ClipToBounds = true };
        readonly Dictionary<ChatLine, FrameworkElement> shown = new();
        readonly DispatcherTimer timer = new(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(1) };
        readonly ResizeGrip grip = new();
        readonly ContentControl notice = new() { IsHitTestVisible = false, Focusable = false };   // the stream's own chat rules
        readonly ContentControl bar = new() { Focusable = false, HorizontalContentAlignment = HorizontalAlignment.Stretch, VerticalContentAlignment = VerticalAlignment.Stretch };   // chat folded away
        const double BarHeight = 40;
        string headKey;
        SkinStyle s = SkinStyle.Current;
        double startW, startH;

        public ChatWindow()
        {
            WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; Topmost = true; ShowInTaskbar = false; ResizeMode = ResizeMode.NoResize;
            Title = "Tweakaroo chat";
            list.RenderTransform = drift;
            area.Children.Add(list);
            area.Background = new SolidColorBrush(Color.FromArgb(1, 0, 0, 0));   // keeps the empty area draggable
            var root = new Grid();
            root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            root.RowDefinitions.Add(new RowDefinition());
            Grid.SetRow(area, 1);
            Grid.SetRowSpan(bar, 2);
            Grid.SetRowSpan(grip, 2);
            root.Children.Add(area); root.Children.Add(notice); root.Children.Add(bar);
            if (!Studio.S.ChatClickThrough)
            {
                root.Children.Add(grip);
                grip.Dragged += (dx, dy) => { Width = Math.Max(160, startW + dx); if (!Studio.S.ChatFolded) Height = Math.Max(120, startH + dy); };
                grip.Started += () => { startW = Width; startH = Height; };
                grip.Released += () => { Studio.S.ChatW = Width; if (!Studio.S.ChatFolded) Studio.S.ChatH = Height; Studio.Save(); };
            }
            Content = root;
            ChatFeed.Lines.CollectionChanged += Changed;
            ChatFeed.StateChanged += Head;
            timer.Tick += (_, _) => Fade();
            timer.Start();
            Closed += (_, _) => { timer.Stop(); ChatFeed.Lines.CollectionChanged -= Changed; ChatFeed.StateChanged -= Head; };
            MouseLeftButtonDown += (_, _) => { try { DragMove(); } catch { } Studio.S.ChatX = Left; Studio.S.ChatY = Top; Studio.Save(); };
            SourceInitialized += (_, _) => { Native.MakeToolWindow(this, true); if (Studio.S.ChatClickThrough) Native.MakeClickThrough(this); };
            Place();
        }

        public void Place()
        {
            Left = Studio.S.ChatX; Top = Studio.S.ChatY; Width = Studio.S.ChatW; Height = Studio.S.ChatFolded ? BarHeight : Studio.S.ChatH;
            // See-through: the top quarter fades lines away as they drift up.
            if (Studio.S.Layout == ChatLayout.Floating)
            {
                var mask = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(0, 1) };
                mask.GradientStops.Add(new GradientStop(Colors.Transparent, 0));
                mask.GradientStops.Add(new GradientStop(Colors.Black, 0.3));
                area.OpacityMask = mask;
            }
            else area.OpacityMask = null;
            Rebuild();
        }

        public void Restyle() { s = SkinStyle.Current; Rebuild(); }

        void Changed(object sender, System.Collections.Specialized.NotifyCollectionChangedEventArgs e)
        {
            int before = list.Children.Count;
            Sync();
            if (Studio.S.Layout == ChatLayout.Floating && e.NewItems != null && list.Children.Count >= before && list.Children.Count > 0)
            {
                // New line: everything glides up by its height instead of jumping.
                var last = (FrameworkElement)list.Children[^1];
                last.Measure(new Size(Width, double.PositiveInfinity));
                var a = new DoubleAnimation(last.DesiredSize.Height, 0, TimeSpan.FromMilliseconds(420)) { EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut } };
                Timeline.SetDesiredFrameRate(a, 30);
                drift.BeginAnimation(TranslateTransform.YProperty, a);
            }
        }

        void Rebuild() { list.Children.Clear(); shown.Clear(); headKey = null; Head(); Sync(); }

        /// The small bar when chat is folded, or the stream's rules above the lines. Redrawn only when the words change.
        void Head()
        {
            bool folded = Studio.S.ChatFolded;
            var rules = Studio.S.ShowRules ? ChatFeed.Room.Notice : "";
            var key = $"{folded}|{(folded ? ChatFeed.SinceFold : 0)}|{rules}";
            if (key == headKey) return;
            headKey = key;
            area.Visibility = folded ? Visibility.Collapsed : Visibility.Visible;
            bar.Content = folded ? Bar(rules) : null;
            notice.Content = folded || rules.Length == 0 ? null : Notice(rules);
        }

        UIElement Bar(string rules)
        {
            TextBlock T(string text, double size, Brush b) => new() { Text = text, FontFamily = s.Font, FontSize = size, Foreground = b, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };
            var row = new DockPanel { LastChildFill = true };
            var title = T(s.T("Chat"), 14, s.Dim);
            DockPanel.SetDock(title, Dock.Left);
            row.Children.Add(title);
            if (ChatFeed.SinceFold > 0)
            {
                var n = T($"{ChatFeed.SinceFold} new", 14, s.Accent);
                n.FontWeight = FontWeights.Bold; n.Margin = new Thickness(8, 0, 0, 0);
                DockPanel.SetDock(n, Dock.Left);
                row.Children.Add(n);
            }
            var r = T(rules, 12, s.Dim);
            r.TextAlignment = TextAlignment.Right; r.Margin = new Thickness(10, 0, 8, 0);
            row.Children.Add(r);
            return s.Card(row, new Thickness(12, 0, 12, 0));
        }

        UIElement Notice(string rules)
        {
            var layout = Studio.S.Layout;
            var tb = new TextBlock { Text = rules, TextWrapping = TextWrapping.Wrap, FontFamily = s.Font, FontSize = 13, Foreground = layout == ChatLayout.Bubbles ? s.Dim : new SolidColorBrush(Color.FromArgb(204, 255, 255, 255)) };
            if (layout == ChatLayout.Bubbles)
            {
                var card = s.Card(tb, new Thickness(12, 5, 12, 5));
                card.Margin = new Thickness(0, 0, 0, 6); card.HorizontalAlignment = HorizontalAlignment.Left;
                return card;
            }
            tb.Effect = new DropShadowEffect { Color = Colors.Black, BlurRadius = layout == ChatLayout.Floating ? 8 : 4, ShadowDepth = 1, Opacity = 0.9 };
            if (layout == ChatLayout.Floating) { tb.FontWeight = FontWeights.SemiBold; tb.Margin = new Thickness(4, 0, 4, 6); return tb; }
            return new Border { Child = tb, Background = new SolidColorBrush(Color.FromArgb(120, 0, 0, 0)), Padding = new Thickness(8, 4, 8, 4), Margin = new Thickness(0, 0, 0, 6) };
        }

        /// Adds elements for new lines and removes old ones, without rebuilding the rest.
        void Sync()
        {
            var cut = DateTime.Now.AddSeconds(-Studio.S.Fade);
            var want = ChatFeed.Lines.Where(l => !Studio.S.ChatFolded).Where(l => Studio.S.Fade <= 0 || l.Time > cut).TakeLast(30).ToList();
            foreach (var gone in shown.Keys.Except(want).ToList()) { list.Children.Remove(shown[gone]); shown.Remove(gone); }
            foreach (var l in want)
                if (!shown.ContainsKey(l)) { var e = Make(l); shown[l] = e; list.Children.Add(e); }
            Fade();
        }

        void Fade()
        {
            if (Studio.S.Fade <= 0) return;
            bool any = false;
            foreach (var (l, e) in shown)
            {
                double age = (DateTime.Now - l.Time).TotalSeconds;
                e.Opacity = Math.Clamp((Studio.S.Fade - age) / 3, 0, 1);
                any |= age > Studio.S.Fade;
            }
            if (any) Sync();
        }

        FrameworkElement Make(ChatLine l)
        {
            var layout = Studio.S.Layout;
            var tb = new TextBlock { TextWrapping = TextWrapping.Wrap, FontFamily = s.Font, FontSize = layout == ChatLayout.Floating ? 17 : 15 };
            var nameCol = l.Colour ?? RGB.Hue(l.Hue, 0.6, 1).C();
            tb.Inlines.Add(new System.Windows.Documents.Run(s.T(l.Name) + "  ") { Foreground = new SolidColorBrush(nameCol), FontWeight = FontWeights.Bold });
            tb.Inlines.Add(new System.Windows.Documents.Run(l.Text) { Foreground = layout == ChatLayout.Bubbles ? s.Text : Brushes.White });
            switch (layout)
            {
                case ChatLayout.Bubbles:
                {
                    var e = s.Card(tb, new Thickness(12, 8, 12, 8));
                    e.Margin = new Thickness(0, 4, 0, 4); e.HorizontalAlignment = HorizontalAlignment.Left;
                    return e;
                }
                case ChatLayout.Floating:
                    tb.Effect = new DropShadowEffect { Color = Colors.Black, BlurRadius = 8, ShadowDepth = 1.5, Opacity = 0.85 };
                    tb.Margin = new Thickness(4, 3, 4, 3);
                    return tb;
                default:
                    tb.Effect = new DropShadowEffect { Color = Colors.Black, BlurRadius = 4, ShadowDepth = 1, Opacity = 0.9 };
                    return new Border { Child = tb, Background = new SolidColorBrush(Color.FromArgb(120, 0, 0, 0)), Padding = new Thickness(8, 4, 8, 4), Margin = new Thickness(0, 1, 0, 1) };
            }
        }
    }
}
