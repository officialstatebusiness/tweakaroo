using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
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

        public static void Connect()
        {
            Disconnect();
            var S = Studio.S;
            cts = new CancellationTokenSource();
            var token = cts.Token;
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
            });
        }

        public static void Disconnect()
        {
            try { cts?.Cancel(); } catch { }
            cts = null;
            SetState("Not connected");
        }

        public static void Add(string name, string text, Color? colour = null)
        {
            double hue = (name.Aggregate(7, (a, c) => a * 31 + c) & 0xFFFF) / 65535.0;
            Application.Current?.Dispatcher.BeginInvoke(new Action(() =>
            {
                Lines.Add(new ChatLine { Name = name, Text = text, Hue = hue, Colour = colour });
                while (Lines.Count > 60) Lines.RemoveAt(0);
            }));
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
                if (liveSite) { await Send(sock, "PASS SCHMOOPIIE", t); await Send(sock, "CAP REQ :twitch.tv/tags", t); }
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
                        var (tags, line) = SplitTags(raw);
                        if (line.StartsWith("PING")) { await Send(sock, "PONG" + line.Substring(4), t); continue; }
                        if (line.Contains(" RECONNECT")) { reconnect = true; break; }
                        if (line.Contains(" NOTICE ") && line.Contains("Login")) { SetState("The chat server refused the sign-in.", failed: true); return; }
                        if (line.Contains(" JOIN #") || line.Contains(" 366 ") || line.Contains(" ROOMSTATE ")) { attempts = 0; SetState(chan.Length > 0 ? $"Connected to #{chan} · reading only" : "Connected · reading only", connected: true); continue; }
                        if (line.Contains(" 001 ") && chan.Length == 0) { SetState("Connected · reading only", connected: true); continue; }
                        int p = line.IndexOf(" PRIVMSG ", StringComparison.Ordinal);
                        if (!line.StartsWith(":") || p < 0) continue;
                        int bang = line.IndexOf('!');
                        string nick = line.Substring(1, (bang > 0 && bang < p ? bang : p) - 1);
                        int colon = line.IndexOf(" :", p, StringComparison.Ordinal);
                        if (colon < 0) continue;
                        if (tags.TryGetValue("display-name", out var dn) && dn.Length > 0) nick = dn;
                        Color? col = tags.TryGetValue("color", out var hex) ? ParseHex(hex) : null;
                        var text = line.Substring(colon + 2);
                        if (text.StartsWith("\u0001ACTION ")) text = text.Substring(8).TrimEnd('\u0001');
                        Add(nick, text, col);
                    }
                    sb.Clear();
                }
                if (t.IsCancellationRequested) return;
                // Dropped or asked to reconnect: try again with a growing pause.
                attempts++;
                SetState($"Connection lost, reconnecting (try {attempts})…", failed: true);
                await Task.Delay(TimeSpan.FromSeconds(Math.Min(30, 2 * attempts)), t);
            }
        }

        static (Dictionary<string, string>, string) SplitTags(string raw)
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

        static Color? ParseHex(string hex)
        {
            if (string.IsNullOrEmpty(hex) || hex.Length != 7 || hex[0] != '#') return null;
            try { return (Color)ColorConverter.ConvertFromString(hex); } catch { return null; }
        }

        static Task Send(ClientWebSocket s, string line, CancellationToken t) => s.SendAsync(Encoding.UTF8.GetBytes(line + "\r\n"), WebSocketMessageType.Text, true, t);

        // ------------------------------------------------------------ Live video site

        static string VideoId(string link)
        {
            link = (link ?? "").Trim();
            var m = Regex.Match(link, @"(?:v=|youtu\.be/|/live/|/shorts/|/embed/)([A-Za-z0-9_-]{11})");
            if (m.Success) return m.Groups[1].Value;
            return Regex.IsMatch(link, @"^[A-Za-z0-9_-]{11}$") ? link : null;
        }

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

        static async Task LiveVideo(string key, string link, CancellationToken t)
        {
            key = (key ?? "").Trim();
            var id = VideoId(link);
            if (key.Length == 0) { SetState("Paste your video site API key first (see the note under it).", failed: true); return; }
            if (id == null) { SetState("Paste the link of the live stream.", failed: true); return; }
            SetState("Finding the live chat…");
            string chatId;
            using (var v = await GetJson($"https://www.googleapis.com/youtube/v3/videos?part=liveStreamingDetails&id={id}&key={Uri.EscapeDataString(key)}", t))
            {
                var items = v.RootElement.GetProperty("items");
                if (items.GetArrayLength() == 0) { SetState("That video wasn't found.", failed: true); return; }
                if (!items[0].TryGetProperty("liveStreamingDetails", out var d) || !d.TryGetProperty("activeLiveChatId", out var c))
                { SetState("That video isn't live right now, or its chat is off.", failed: true); return; }
                chatId = c.GetString();
            }
            SetState("Connected to video-site live chat · reading only", connected: true);
            string page = null;
            bool first = true;
            while (!t.IsCancellationRequested)
            {
                int wait = 5000;
                try
                {
                    var url = $"https://www.googleapis.com/youtube/v3/liveChat/messages?liveChatId={Uri.EscapeDataString(chatId)}&part=snippet,authorDetails&maxResults=200&key={Uri.EscapeDataString(key)}"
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
                        string text = sn.TryGetProperty("displayMessage", out var dm) ? dm.GetString() : "";
                        string name = it.TryGetProperty("authorDetails", out var a) && a.TryGetProperty("displayName", out var n) ? n.GetString() : "viewer";
                        if (!string.IsNullOrEmpty(text)) Add(name, text);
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
            root.Children.Add(area);
            if (!Studio.S.ChatClickThrough)
            {
                root.Children.Add(grip);
                grip.Dragged += (dx, dy) => { Width = Math.Max(160, startW + dx); Height = Math.Max(120, startH + dy); };
                grip.Started += () => { startW = Width; startH = Height; };
                grip.Released += () => { Studio.S.ChatW = Width; Studio.S.ChatH = Height; Studio.Save(); };
            }
            Content = root;
            ChatFeed.Lines.CollectionChanged += Changed;
            timer.Tick += (_, _) => Fade();
            timer.Start();
            Closed += (_, _) => { timer.Stop(); ChatFeed.Lines.CollectionChanged -= Changed; };
            MouseLeftButtonDown += (_, _) => { try { DragMove(); } catch { } Studio.S.ChatX = Left; Studio.S.ChatY = Top; Studio.Save(); };
            SourceInitialized += (_, _) => { Native.MakeToolWindow(this, true); if (Studio.S.ChatClickThrough) Native.MakeClickThrough(this); };
            Place();
        }

        public void Place()
        {
            Left = Studio.S.ChatX; Top = Studio.S.ChatY; Width = Studio.S.ChatW; Height = Studio.S.ChatH;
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

        void Rebuild() { list.Children.Clear(); shown.Clear(); Sync(); }

        /// Adds elements for new lines and removes old ones, without rebuilding the rest.
        void Sync()
        {
            var cut = DateTime.Now.AddSeconds(-Studio.S.Fade);
            var want = ChatFeed.Lines.Where(l => Studio.S.Fade <= 0 || l.Time > cut).TakeLast(30).ToList();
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
