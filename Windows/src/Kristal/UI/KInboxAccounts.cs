using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using static Tweakaroo.Kristal.KUi;

namespace Tweakaroo.Kristal
{
    public sealed partial class KristalWindow
    {
        // ================================================================ Inbox

        sealed class InboxState { public KInboxFilter F = new(); public HashSet<string> Picked = new(); public string Open; public Dictionary<string, string> Drafts = new(); }
        readonly InboxState inbox = new();
        ContentControl inboxList;
        TextBlock inboxCount;
        bool busy;

        FrameworkElement Inbox()
        {
            var f = inbox.F;
            var items = KInbox.Items(Db, Snap, f);
            var search = Input(f.Text, "Search people and text"); search.MinWidth = 200;
            search.TextChanged += (_, _) => { f.Text = search.Text; FillInbox(); };
            var row1 = Spread(H(8,
                Segments(new[] { ("all", "All"), ("comment", "Comments"), ("dm", "Messages") }, f.Kinds.FirstOrDefault() ?? "all", v => { f.Kinds = v == "all" ? new List<string>() : new List<string> { v }; Rebuild(); }),
                Segments(new[] { ("new", "Open"), ("done", "Handled"), ("all", "Everything") }, f.Triage, v => { f.Triage = v; Rebuild(); }),
                Pick(new[] { ("", "All platforms") }.Concat(KP.All.Select(p => (p.Key(), p.Label()))), f.Platforms.FirstOrDefault() ?? "", v => { f.Platforms = v == "" ? new List<string>() : new List<string> { v }; Rebuild(); }, 140),
                Pick(new[] { ("priority", "Most worth answering"), ("newest", "Newest"), ("oldest", "Oldest"), ("likes", "Most liked") }, f.Sort, v => { f.Sort = v; Rebuild(); }, 190)), search);

            var saved = KInbox.SavedFilters(Db);
            var savedBtn = Btn("Saved filters" + (saved.Count > 0 ? $" ({saved.Count})" : "") + "  ▾", () => { }, small: true);
            var menu = new ContextMenu();
            foreach (var sv in saved) { var spec = sv.spec; var mi = new MenuItem { Header = sv.name }; mi.Click += (_, _) => { inbox.F = spec.Clone(); Rebuild(); }; menu.Items.Add(mi); }
            if (saved.Count > 0)
            {
                menu.Items.Add(new Separator());
                var del = new MenuItem { Header = "Delete" };
                foreach (var sv in saved) { var id = sv.id; var mi = new MenuItem { Header = sv.name }; mi.Click += (_, _) => { KInbox.DeleteFilter(Db, id); Rebuild(); }; del.Items.Add(mi); }
                menu.Items.Add(del);
            }
            else menu.Items.Add(new MenuItem { Header = "No saved filters yet", IsEnabled = false });
            savedBtn.ContextMenu = menu;
            savedBtn.Click += (_, _) => { menu.PlacementTarget = savedBtn; menu.IsOpen = true; };
            inboxCount = T("", 11.5, Dim, wrap: false);
            var row2 = Spread(H(8,
                Toggle("Unanswered", f.Unanswered, v => { f.Unanswered = v; Rebuild(); }),
                Toggle($"Questions · {items.Count(i => i.Question)}", f.Questions, v => { f.Questions = v; Rebuild(); }),
                Toggle($"Unhappy · {items.Count(i => i.Mood < -0.3)}", f.Unhappy, v => { f.Unhappy = v; Rebuild(); }),
                new Border { Width = 1, Height = 18, Background = Rim },
                savedBtn,
                Btn("Save filter", () =>
                {
                    var name = Prompt("Name this filter", "Save");
                    if (name == null) return;
                    KInbox.SaveFilter(Db, name, f.Clone()); Toast($"Saved “{name}”"); Rebuild();
                }, small: true)), inboxCount);
            row1.Margin = new Thickness(0, 0, 0, 8); row2.Margin = new Thickness(0, 0, 0, 10);

            var left = new DockPanel();
            DockPanel.SetDock(row1, Dock.Top); DockPanel.SetDock(row2, Dock.Top);
            left.Children.Add(row1); left.Children.Add(row2);
            if (inbox.Picked.Count > 0)
            {
                var sel = Box(H(8, T($"{inbox.Picked.Count} selected", 12.5, bold: true, wrap: false),
                    Btn("Mark handled", () => { int n = KInbox.SetTriage(Db, inbox.Picked.ToList(), "done"); inbox.Picked.Clear(); Toast($"{n} marked handled"); KristalHub.Touch(); }, primary: true, small: true),
                    Btn("Mark open", () => { KInbox.SetTriage(Db, inbox.Picked.ToList(), "new"); inbox.Picked.Clear(); KristalHub.Touch(); }, small: true),
                    Link("Clear", () => { inbox.Picked.Clear(); Rebuild(); })), Fade(Ice, 0.1), 8, 8, Fade(Ice, 0.3));
                sel.Margin = new Thickness(0, 0, 0, 10);
                DockPanel.SetDock(sel, Dock.Top);
                left.Children.Add(sel);
            }
            inboxList = new ContentControl();
            left.Children.Add(inboxList);
            FillInbox(items);

            var grid = new Grid { Margin = new Thickness(20) };
            grid.ColumnDefinitions.Add(new ColumnDefinition());
            grid.Children.Add(left);
            var open = inbox.Open == null ? null : items.FirstOrDefault(i => i.Key == inbox.Open);
            if (open != null)
            {
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(414) });
                var d = InboxDetail(open);
                d.Margin = new Thickness(14, 0, 0, 0);
                Grid.SetColumn(d, 1);
                grid.Children.Add(d);
            }
            return grid;
        }

        void FillInbox(List<KInboxItem> items = null)
        {
            items ??= KInbox.Items(Db, Snap, inbox.F);
            inboxCount.Text = $"{items.Count} items";
            var list = new StackPanel();
            if (items.Count == 0) list.Children.Add(Empty("Nothing here", "Comments arrive with sync and imports; messages come from your platforms' data exports (Sync & import)."));
            foreach (var i in items.Take(500))
            {
                var key = i.Key;
                var pick = Check("", inbox.Picked.Contains(key), on => { if (on) inbox.Picked.Add(key); else inbox.Picked.Remove(key); Rebuild(); });
                pick.VerticalAlignment = VerticalAlignment.Top; pick.Margin = new Thickness(0, 2, 10, 0);
                var tags = H(5, Tag(i.Platform, i.Handle));
                foreach (var why in i.Reasons) tags.Children.Add(Pill(why, why == "unhappy" ? Bad : Dim));
                if (i.Answered) tags.Children.Add(Pill("answered"));
                var text = V(3, H(5, T(i.Kind == "dm" ? "DM" : "❝", 11, Ice, wrap: false), T(i.Author, 12.5, bold: true, wrap: false),
                                  T(i.PostTitle != null ? $"on “{i.PostTitle}”" : i.Kind == "dm" ? "direct message" : "", 11, Dim, wrap: false)),
                             new TextBlock { Text = i.Body, FontSize = 12.5, Foreground = White, TextWrapping = TextWrapping.Wrap, MaxHeight = 36, TextTrimming = TextTrimming.WordEllipsis }, tags);
                var ago = T(Ago(i.At), 11, Dim, wrap: false); ago.Width = 70; ago.TextAlignment = TextAlignment.Right; ago.VerticalAlignment = VerticalAlignment.Top;
                var row = new DockPanel();
                DockPanel.SetDock(pick, Dock.Left); DockPanel.SetDock(ago, Dock.Right);
                row.Children.Add(pick); row.Children.Add(ago);
                if (i.Likes > 0) { var lk = T(i.Likes == 1 ? "1 like" : $"{i.Likes} likes", 11, Dim, wrap: false); lk.VerticalAlignment = VerticalAlignment.Top; DockPanel.SetDock(lk, Dock.Right); row.Children.Add(lk); }
                row.Children.Add(text);
                row.Margin = new Thickness(12, 8, 12, 8);
                var b = Clickable(row, () => { inbox.Open = key; Rebuild(); }, inbox.Open == key);
                b.Opacity = i.Triage == "done" ? 0.55 : 1;
                b.BorderBrush = Rim; b.BorderThickness = new Thickness(0, 0, 0, 1);
                list.Children.Add(b);
            }
            inboxList.Content = new Border { Child = Scroll(list), Background = Surface, BorderBrush = Rim, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(10), ClipToBounds = true };
        }

        FrameworkElement InboxDetail(KInboxItem i)
        {
            var s = new StackPanel { Margin = new Thickness(14) };
            var shell = new Border { Background = Surface, BorderBrush = Rim, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(11), Child = Scroll(s) };
            s.Children.Add(Spread(Tag(i.Platform, i.Handle), Link("✕", () => { inbox.Open = null; Rebuild(); }, 13)));
            s.Children.Add(Gap(T(i.Author, 15, bold: true), 9));
            s.Children.Add(T($"{(i.Kind == "dm" ? "Direct message" : "Comment")} · {DayTime(i.At)}" + (i.Likes > 0 ? (i.Likes == 1 ? " · 1 like" : $" · {i.Likes} likes") : ""), 11, Dim));
            if (i.PostId != null) { var pid = i.PostId; s.Children.Add(Gap(Link($"On “{i.PostTitle ?? "post"}” →", () => ShowPost(pid)), 6)); }
            if (i.Kind == "comment")
                s.Children.Add(Gap(Box(new TextBox { Text = i.Body, IsReadOnly = true, TextWrapping = TextWrapping.Wrap, Background = Brushes.Transparent, BorderThickness = new Thickness(0), Foreground = White, FontSize = 12.5 }, Inset, 10), 9));
            else
                foreach (var m in KInbox.Thread(Db, i.AccountId, i.ThreadId ?? "").TakeLast(40))
                {
                    bool mine = m.I("from_owner") == 1;
                    var bubble = Box(V(2, T(m.S("body"), 12.5), T($"{(mine ? "You" : m.S("sender"))} · {Local(m.S("sent_at"))?.ToString("MMM d HH:mm", CultureInfo.CurrentCulture)}", 10, Faint)),
                                     mine ? B(46, 143, 176, 90) : Raised, 10, 8);
                    bubble.MaxWidth = 300; bubble.HorizontalAlignment = mine ? HorizontalAlignment.Right : HorizontalAlignment.Left; bubble.Margin = new Thickness(0, 6, 0, 0);
                    s.Children.Add(bubble);
                }
            s.Children.Add(Caps("Reply"));
            inbox.Drafts.TryGetValue(i.Key, out var draft);
            var text = Input(draft ?? "", "Write a reply", 84, multi: true);
            text.TextChanged += (_, _) => inbox.Drafts[i.Key] = text.Text;
            s.Children.Add(Gap(text, 6));
            var err = T("", 12, Bad);
            s.Children.Add(err);
            var send = Btn(i.CanReply ? (busy ? "Posting…" : $"Post reply on {i.Platform.Label()}") : $"Copy & open {i.Platform.Label()}", () => _ = Send(i, text.Text, err), primary: true, small: true);
            send.IsEnabled = !busy;
            s.Children.Add(Gap(H(8, send, Btn(i.Triage == "done" ? "Reopen" : "Mark handled", () => { KInbox.SetTriage(Db, new[] { i.Key }, i.Triage == "done" ? "new" : "done"); KristalHub.Touch(); }, small: true)), 6));
            if (!i.CanReply)
                s.Children.Add(Gap(T(i.Kind == "dm" ? "Messages come from data exports; no platform lets a personal tool send DMs." : $"{i.Platform.Label()} doesn't offer personal reply access, so the reply is copied for you to paste.", 11.5, Dim), 8));
            return shell;
        }

        async Task Send(KInboxItem i, string raw, TextBlock err)
        {
            var body = raw.Trim();
            if (body.Length == 0) return;
            if (!i.CanReply)
            {
                Clipboard.SetText(body);
                KristalHub.OpenUrl(i.Permalink ?? (KPlan.UploadPages.TryGetValue(i.Platform, out var u) ? u : null));
                Toast($"Reply copied. {i.Platform.Label()} is opening so you can paste it.");
                return;
            }
            // A real public reply: show exactly what will be posted first.
            if (!Confirm($"Post this reply publicly on {i.Platform.Label()} as {i.Handle}?", $"“{body}”", "Post reply")) return;
            var account = KristalHub.Store.Account(i.AccountId);
            if (account == null) return;
            busy = true; err.Text = ""; Rebuild();
            try
            {
                string owner = account.Platform == KPlatform.VideoSite ? account.ExternalId : account.Handle.Replace("@", "");
                var parent = Db.One("SELECT external_id, post_external_id FROM comment WHERE id=?", i.RowId);
                string sentId, at, author;
                if (account.Platform == KPlatform.VideoSite) (sentId, at, author) = await KristalHub.VideoSite.Reply(account, i.ExternalId, body);
                else { sentId = await KristalHub.PhotoApp.Reply(account, i.ExternalId, body); at = KT.Iso(DateTime.UtcNow); author = owner; }
                KristalHub.Store.ApplyComments(account.Id, new List<KCommentDraft> { new() { ExternalId = sentId, PostExternalId = parent?.OS("post_external_id"), ParentExternalId = i.ExternalId, AuthorName = author,
                                                                                            AuthorExternalId = owner, Body = body, LikeCount = 0, PublishedAt = at } }, owner, DateTime.UtcNow);
                KInbox.SetTriage(Db, new[] { i.Key }, "done");
                inbox.Drafts.Remove(i.Key);
                Toast($"Reply posted on {account.Platform.Label()}");
            }
            catch (Exception e) { Toast("Reply not posted: " + e.Message); }
            busy = false;
            KristalHub.Touch();
        }

        // ================================================================ Audience

        static readonly Dictionary<string, string> DimTitles = new() { ["age_gender"] = "Age × gender", ["age"] = "Age", ["gender"] = "Gender", ["country"] = "Countries", ["city"] = "Cities", ["hour"] = "Active hours", ["weekday"] = "Active days" };
        static string Region(string c) { if (c.Length != 2) return c; try { return new RegionInfo(c).DisplayName; } catch { return c; } }

        FrameworkElement Audience()
        {
            var blocks = KViews.Audience(Db);
            var page = new StackPanel();
            if (blocks.Count == 0) page.Children.Add(Empty("No audience data yet", "The video site supplies age, gender and country once a channel has enough views; photo app for accounts with 100+ followers. For other platforms, import the demographics file from their analytics export."));
            foreach (var grp in blocks.GroupBy(b => b.AccountId).OrderBy(g => g.Key))
            {
                var bs = grp.ToList();
                bool hasAG = bs.Any(b => b.Dimension == "age_gender");
                var card = Card(bs[0].Handle, Tag(bs[0].Platform), out var body);
                var tiles = new WrapPanel();
                Trends(grp.Key, tiles);
                foreach (var b in bs.Where(b => !(hasAG && b.Dimension == "age"))) tiles.Children.Add(Tile(AudienceCard(b)));
                body.Children.Add(tiles);
                page.Children.Add(card);
            }
            return Page(page);
        }

        static Border Tile(UIElement content) { var b = Box(content, Inset, 8, 12, Rim); b.Width = 350; b.Margin = new Thickness(0, 0, 12, 12); b.VerticalAlignment = VerticalAlignment.Top; return b; }

        static UIElement AudienceCard(KAudienceBlock b)
        {
            var s = V(6, Spread(T(DimTitles.GetValueOrDefault(b.Dimension, b.Dimension), 13, bold: true), SourceBadge(b.Source, b.ObservedAt)),
                      T((b.WindowStart == b.WindowEnd ? "as exported " + b.WindowEnd : b.WindowStart + " → " + b.WindowEnd) + (b.Dimension == "country" && b.Source == "api" ? " · share of all views" : ""), 11, Dim));
            if (b.Dimension == "age_gender") s.Children.Add(Mirror(b.Slices));
            else if (b.Dimension == "hour") s.Children.Add(new KHourRing(b.Slices));
            else
            {
                var top = b.Slices.Take(12).ToList();
                double mx = Math.Max(0.0001, top.Select(x => x.share).DefaultIfEmpty(0).Max());
                foreach (var (bucket, share) in top)
                {
                    var name = T(b.Dimension == "country" ? Region(bucket) : bucket, 11.5, Dim, wrap: false); name.Width = 110;
                    var pct = Num((share * 100).ToString("F1") + "%", 11.5, null, 46);
                    var row = new DockPanel();
                    DockPanel.SetDock(name, Dock.Left); DockPanel.SetDock(pct, Dock.Right);
                    row.Children.Add(name); row.Children.Add(pct); row.Children.Add(new KShareBar(share / mx) { Margin = new Thickness(8, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center });
                    s.Children.Add(row);
                }
            }
            return s;
        }

        // Age × gender as mirrored bars around a centre spine.
        static UIElement Mirror(List<(string bucket, double share)> slices)
        {
            var ages = slices.Select(x => x.bucket.Split('|')[0]).Distinct().OrderBy(a => a, StringComparer.Ordinal).ToList();
            double Get(string a, string g) => slices.FirstOrDefault(x => x.bucket == a + "|" + g).share;
            double mx = Math.Max(0.0001, slices.Select(x => x.share).DefaultIfEmpty(0).Max());
            var g = new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(34) });
            g.ColumnDefinitions.Add(new ColumnDefinition());
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(56) });
            g.ColumnDefinitions.Add(new ColumnDefinition());
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(34) });
            void Cell(UIElement e, int row, int col) { Grid.SetRow(e, row); Grid.SetColumn(e, col); g.Children.Add(e); }
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            var fem = T("FEMALE", 9.5, Faint); fem.TextAlignment = TextAlignment.Right; Cell(fem, 0, 1);
            Cell(T("MALE", 9.5, Faint), 0, 3);
            for (int i = 0; i < ages.Count; i++)
            {
                g.RowDefinitions.Add(new RowDefinition { Height = new GridLength(17) });
                double f = Get(ages[i], "female"), m = Get(ages[i], "male");
                var fv = Num((f * 100).ToString("F1"), 9.5, Faint, 32); fv.VerticalAlignment = VerticalAlignment.Center; Cell(fv, i + 1, 0);
                Cell(new KShareBar(f / mx, Hue(KPlatform.PhotoApp), false, true, 10) { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(4, 0, 0, 0) }, i + 1, 1);
                var age = T(ages[i], 11, Dim, wrap: false); age.TextAlignment = TextAlignment.Center; age.VerticalAlignment = VerticalAlignment.Center; Cell(age, i + 1, 2);
                Cell(new KShareBar(m / mx, Ice, false, false, 10) { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 4, 0) }, i + 1, 3);
                var mv = T((m * 100).ToString("F1"), 9.5, Faint, wrap: false); mv.VerticalAlignment = VerticalAlignment.Center; Cell(mv, i + 1, 4);
            }
            return g;
        }

        // Follower history and how each audience group's share moved, drawn as
        // change in points since the first window around a zero line: a plain
        // 0–100 % scale flattens one- or two-point shifts into straight lines.
        static void Trends(string account, WrapPanel into)
        {
            var t = KViews.Trend(Db, account);
            var fl = t.Followers;
            var head = Spread(T("Followers", 13, bold: true), fl.Count > 0 ? SourceBadge(fl[^1].source, KT.Iso(fl[^1].at)) : null);
            var s = V(6, head);
            if (fl.Count < 2) s.Children.Add(T("Follower history appears after a second day of readings.", 11.5, Dim));
            else
            {
                long d = fl[^1].followers - fl[0].followers;
                s.Children.Add(H(8, T(KFmt.Compact(fl[^1].followers), 12.5, bold: true, wrap: false), T($"{(d >= 0 ? "+" : "")}{KFmt.Compact(d)} since {fl[0].at.ToLocalTime():MMM d}", 11.5, d >= 0 ? Good : Bad, wrap: false)));
                double lo = fl.Min(x => x.followers);
                s.Children.Add(new KLineChart(new List<KSeries> { new() { Points = fl.Select(x => (KT.Secs(x.at), (double)x.followers)).ToList(), Stroke = Ice, Area = true } }, 120)
                {
                    YMin = lo, XLabel = x => KT.FromSecs(x).ToLocalTime().ToString("MMM d"),
                    YLabel = v => v >= 1000 ? (v / 1000).ToString("F1") + "K" : KFmt.Compact(v),
                });
            }
            into.Children.Add(Tile(s));
            foreach (var (dim, windows, series) in t.Dims.Where(x => x.windows.Count >= 2))
            {
                var lines = new List<KSeries>();
                var legend = new WrapPanel { Margin = new Thickness(0, 4, 0, 0) };
                for (int k = 0; k < series.Count; k++)
                {
                    var (bucket, shares) = series[k];
                    var hue = Series[k % Series.Length];
                    var vals = shares.Where(x => x != null).Select(x => x.Value).ToList();
                    double first = vals.FirstOrDefault();
                    var line = new KSeries { Stroke = hue, Width = 1.6 };
                    for (int i = 0; i < shares.Count; i++) if (shares[i] is double v) line.Points.Add((i, (v - first) * 100));
                    lines.Add(line);
                    double pp = vals.Count > 1 ? (vals[^1] - vals[0]) * 100 : 0;
                    var item = H(4, new Border { Width = 8, Height = 8, CornerRadius = new CornerRadius(2), Background = hue },
                                 T($"{(dim == "country" ? Region(bucket) : bucket)} {(vals.LastOrDefault() * 100):F1}%", 11, Dim, wrap: false),
                                 Math.Abs(pp) >= 0.5 ? T($" {pp:+0.0;-0.0} pt", 11, pp > 0 ? Good : Bad, wrap: false) : null);
                    item.Width = 160; item.Margin = new Thickness(0, 0, 0, 3);
                    legend.Children.Add(item);
                }
                var chart = new KLineChart(lines, 110) { ZeroLine = true, YLabel = v => v.ToString("+0.0;-0.0;0.0") + " pt" };
                into.Children.Add(Tile(V(6, Spread(T(DimTitles.GetValueOrDefault(dim, dim) + " over time", 13, bold: true), T($"{windows.Count} windows", 11, Dim, wrap: false)),
                                         chart, Spread(T(windows[0], 10, Faint, wrap: false), T(windows[^1], 10, Faint, wrap: false)), legend)));
            }
        }

        // ================================================================ Accounts

        readonly HashSet<string> expanded = new();
        KPlatform manualPlatform = KPlatform.ShortVideo;

        async Task Act(string ok, Func<Task> work)
        {
            busy = true; Rebuild();
            try { await work(); Toast(ok); } catch (Exception e) { Toast(e.Message); }
            busy = false; KristalHub.Touch();
        }

        UIElement Steps(params string[] s) { var p = new StackPanel(); for (int i = 0; i < s.Length; i++) p.Children.Add(Gap(T($"{i + 1}. {s[i]}", 11.5, Dim), 3)); return p; }

        UIElement Expand(string key, string label, params UIElement[] kids)
        {
            bool on = expanded.Contains(key);
            var s = V(6, Link((on ? "▾ " : "▸ ") + label, () => { if (!expanded.Remove(key)) expanded.Add(key); Rebuild(); }));
            if (on) foreach (var k in kids) s.Children.Add(Gap((FrameworkElement)k, 6));
            s.Margin = new Thickness(0, 10, 0, 0);
            return s;
        }

        FrameworkElement Accounts()
        {
            var store = KristalHub.Store; var vault = KristalHub.Vault;
            var accounts = store.Accounts();
            var list = Card("Connected accounts", out var lb);
            if (accounts.Count == 0) lb.Children.Add(T("None yet.", 12, Dim));
            foreach (var a in accounts)
            {
                var kind = T(a.LinkKind == "oauth" ? "live sync" : a.LinkKind == "import" ? "file import" : "sample", 12, Dim, wrap: false); kind.Width = 80;
                var note = T(a.HealthNote ?? a.Health, 11.5, Dim); note.Width = 280;
                var acc = a;
                lb.Children.Add(Spread(H(0, HealthDot(a.Health), V(2, Tag(a.Platform, a.Handle), T(a.DisplayName, 11, Dim))), kind, note,
                    Btn("Remove", () =>
                    {
                        if (!Confirm($"Remove {acc.Handle} and all of its stored data from this PC?", "This can't be undone.", "Remove")) return;
                        if (acc.VaultRef != null) vault.Remove(acc.VaultRef);
                        store.RemoveAccount(acc.Id); KristalHub.Touch();
                    }, danger: true, small: true)));
                lb.Children.Add(Divider());
            }
            lb.Children.Add(accounts.Any(a => a.LinkKind == "sample")
                ? Btn("Clear sample workspace", () => { KSample.Clear(store); KristalHub.Touch(); })
                : Btn("Load sample workspace", () => { KSample.Load(store); KristalHub.Touch(); Toast("Sample workspace loaded (labelled “sample data” everywhere)"); }));

            // Video site
            var vsPart = Card("Video site · live sync", out var yb);
            bool videoReady = vault.Has(KVideoSite.ClientEntry);
            if (!videoReady) yb.Children.Add(Steps("In your cloud console create a project and enable the video site's data and analytics APIs.",
                                                "Configure the OAuth consent screen (External, add yourself as a test user).",
                                                "Create credentials → OAuth client ID → Desktop app, and paste the ID and secret below."));
            else
            {
                bool testing = vault.Get<KVideoSiteClient>(KVideoSite.ClientEntry)?.TestingMode == true;
                yb.Children.Add(T("OAuth client saved in the vault." + (testing ? " Testing mode: the provider ends sign-ins after 7 days; you'll be reminded to reconnect." : ""), 11.5, Dim));
                var c = Btn(busy ? "Waiting for browser sign-in…" : "Connect a video site channel", () => _ = Act("Video site channel connected; first sync started", async () =>
                    { var a = await KVideoSite.Connect(store, vault, KristalHub.OpenUrl); await KristalHub.Connected(a); }), primary: true);
                c.IsEnabled = !busy; yb.Children.Add(Gap(c, 8));
            }
            var videoClientId = Input("", "Client ID"); var videoClientSecret = Secret();
            bool videoTesting = true;
            yb.Children.Add(Expand("vsPart", videoReady ? "Replace OAuth client" : "OAuth client", videoClientId, Labeled("Client secret", videoClientSecret), Check("Consent screen is in “Testing” status", true, v => videoTesting = v),
                Btn("Save to vault", () =>
                {
                    var id = videoClientId.Text.Trim();
                    if (!id.EndsWith(".apps.googleusercontent.com")) { Toast("That doesn't look like a cloud OAuth client ID"); return; }
                    if (videoClientSecret.Password.Trim().Length == 0) { Toast("Paste the client secret too"); return; }
                    vault.Put(KVideoSite.ClientEntry, new KVideoSiteClient { ClientId = id, ClientSecret = videoClientSecret.Password.Trim(), TestingMode = videoTesting });
                    expanded.Remove("vsPart"); Toast("OAuth client saved in the vault"); KristalHub.Touch();
                })));

            // Short-video app
            var svPart = Card("Short-video app · live sync", out var tb);
            bool clipReady = vault.Has(KShortVideo.ClientEntry);
            if (!clipReady) tb.Children.Add(Steps("On the short-video app's developer site create an app with its desktop login product and its display API.",
                                                "Request user.info.basic, user.info.profile, user.info.stats and video.list; add your short-video app account as a sandbox target user.",
                                                "Add the redirect URI http://127.0.0.1:*/callback, then paste the client key and secret here."));
            else
            {
                tb.Children.Add(T("Client saved in the vault. Comments, saves and audience aren't offered by the short-video app's API; import them from the short-video app's own studio.", 11.5, Dim));
                var c = Btn(busy ? "Waiting for browser sign-in…" : "Connect a short-video app account", () => _ = Act("Short-video app account connected; first sync started", async () =>
                    { var a = await KShortVideo.Connect(store, vault, KristalHub.OpenUrl); await KristalHub.Connected(a); }), primary: true);
                c.IsEnabled = !busy; tb.Children.Add(Gap(c, 8));
            }
            var clipKey = Input("", "Client key"); var clipSecret = Secret();
            tb.Children.Add(Expand("svPart", clipReady ? "Replace client" : "Client key and secret", clipKey, Labeled("Client secret", clipSecret),
                Btn("Save to vault", () =>
                {
                    if (clipKey.Text.Trim().Length == 0 || clipSecret.Password.Trim().Length == 0) { Toast("Paste both the client key and the secret"); return; }
                    vault.Put(KShortVideo.ClientEntry, new KShortVideoClient { ClientKey = clipKey.Text.Trim(), ClientSecret = clipSecret.Password.Trim() });
                    expanded.Remove("svPart"); Toast("Short-video app client saved in the vault"); KristalHub.Touch();
                })));

            // Photo app
            var ig = Card("Photo app · live sync", out var ib);
            ib.Children.Add(Steps("Switch the photo app account to Professional (Business or Creator).",
                                  "On the photo app's developer site create an app with its photo product → API setup with business login, and add your account as a tester.",
                                  "Under Generate access tokens, generate a token for your account (with insights and comments permissions) and paste it here. It's checked, kept only in the vault, and renewed automatically."));
            var photoToken = Secret();
            ib.Children.Add(Gap(Labeled("Photo app access token", photoToken), 8));
            var photoBtn = Btn(busy ? "Checking…" : "Connect photo app", () =>
            {
                var tok = photoToken.Password.Trim();
                if (tok.Length < 20) { Toast("That token looks too short"); return; }
                _ = Act("Photo app account connected; first sync started", async () => { var a = await KPhotoApp.Connect(store, vault, tok); await KristalHub.Connected(a); });
            }, primary: true);
            photoBtn.IsEnabled = !busy; ib.Children.Add(Gap(photoBtn, 8));

            // Import-based
            var manual = Card("Import-based account", out var mb);
            mb.Children.Add(T("Create an account to receive file imports (X, personal accounts, anything else), then import its exports in Sync & import.", 11.5, Dim));
            var handle = Input("", "@handle"); handle.Width = 220;
            mb.Children.Add(Gap(H(8, Pick(KP.All.Select(p => (p, p.Label())), manualPlatform, p => manualPlatform = p, 130), handle, Btn("Add", () =>
            {
                var h = handle.Text.Trim(); if (h.Length == 0) return;
                var a = store.UpsertAccount(manualPlatform, "manual:" + h.ToLowerInvariant(), h, h, "import");
                store.SetHealth(a.Id, "manual", "Updated by file import"); Toast(h + " added"); KristalHub.Touch();
            })), 8));

            var how = Card("How each platform's data gets in", out var hb);
            foreach (var (p, kind, text) in new[]
            {
                (KPlatform.VideoSite, "live API", "Your own cloud OAuth client (Data API v3 + Analytics). Sync only reads; one extra permission lets you post comment replies from the Inbox, always after you confirm."),
                (KPlatform.ShortVideo, "live API", "Your own developer app on the short-video app (sandbox is enough): profile, videos and view/like/comment/share counts. Comments, saves and audience come from the short-video app's own studio exports; DMs from Download your data."),
                (KPlatform.PhotoApp, "live API", "Business/Creator accounts: posts, clips, stories, views/likes/saves/shares, comments and follower demographics (100+ followers). Personal accounts use Download your information (JSON, includes DMs)."),
                (KPlatform.Microblog, "file import", "The microblog app's analytics export or the account archive (posts and DMs). API read access is a paid tier, so import keeps this free."),
                (KPlatform.Other, "file import", "Any CSV or JSON with dates plus metrics, demographics, follower lists or messages. Columns are matched automatically and shown before anything is saved."),
            })
            {
                var tag = Tag(p); tag.Width = 100; tag.VerticalAlignment = VerticalAlignment.Top;
                var pill = Pill(kind, kind == "live API" ? Good : Warm, 0.14); var pillBox = new Border { Child = pill, Width = 86, VerticalAlignment = VerticalAlignment.Top };
                var d = new DockPanel();
                DockPanel.SetDock(tag, Dock.Left); DockPanel.SetDock(pillBox, Dock.Left);
                d.Children.Add(tag); d.Children.Add(pillBox); d.Children.Add(T(text, 11.5));
                hb.Children.Add(d); hb.Children.Add(Divider());
            }
            return Page(V(0, list, Cols(14, vsPart, svPart), Cols(14, ig, manual), how));
        }

        static UIElement Labeled(string label, UIElement field) => V(3, T(label, 11.5, Dim), field);

        // ================================================================ Sync & import

        KImport.Preview preview;
        List<string> extraFiles = new();
        string importTarget = "";

        FrameworkElement SyncView()
        {
            var store = KristalHub.Store;
            var imp = Card("Import an export file", T("CSV · TSV · JSON · JS", 11, Dim), out var ib);
            if (preview is KImport.Preview p)
            {
                ib.Children.Add(H(8, T(p.FileName, 12.5, bold: true, wrap: false), extraFiles.Count > 0 ? T($"+ {extraFiles.Count} more file(s)", 12.5, Dim, wrap: false) : null,
                                  T($"· {p.RowCount} {(p.Shape == "messages" ? "messages" : "rows")} · detected", 12.5, wrap: false), Pill(p.Shape)));
                ib.Children.Add(Gap(T($"Readings will be dated {p.ObservedAt.ToLocalTime():MMM d, yyyy HH:mm} (the file's modified time).", 11.5, Dim), 6));
                foreach (var (field, col) in p.Columns.OrderBy(c => c.Key, StringComparer.Ordinal))
                { var f = T(field, 11.5, Dim, wrap: false); f.Width = 110; ib.Children.Add(H(0, f, T($"← “{col}”", 11.5, wrap: false))); }
                if (p.Unmatched.Count > 0) ib.Children.Add(Gap(T("Ignored columns: " + string.Join(", ", p.Unmatched.Take(12)), 11.5, Dim), 6));
                if (p.Shape == "messages") ib.Children.Add(Gap(T("Direct messages show up in the Inbox. Your own messages are recognised by the account's handle or name.", 11.5, Dim), 6));
                if (p.Shape == "unknown") ib.Children.Add(Gap(T("No post, audience, follower or message data was recognised in this file.", 12, Bad), 6));
                else
                {
                    var targets = new List<(string, string)> { ("", "Import into account…") };
                    targets.AddRange(store.Accounts().Where(a => a.LinkKind != "sample").Select(a => (a.Id, $"{a.Platform.Label()} · {a.Handle}")));
                    var go = Btn("Import", () =>
                    {
                        int applied = 0, dup = 0; var notes = new List<string>();
                        foreach (var path in new[] { p.Path }.Concat(extraFiles))
                            try
                            {
                                var r = KImport.Commit(store, path, importTarget);
                                applied += r.Applied;
                                if (r.Status == "duplicate") dup++;
                                else if (r.Note != "All rows applied" && r.Note != "All messages applied") notes.Add(r.Note);
                            }
                            catch (Exception e) { notes.Add(System.IO.Path.GetFileName(path) + ": " + e.Message); }
                        Toast($"{applied} rows applied." + (dup > 0 ? $" {dup} file(s) were already imported." : "") + " " + string.Join(" ", notes.Distinct()));
                        preview = null; extraFiles = new(); KristalHub.Touch();
                    }, primary: true);
                    go.IsEnabled = importTarget != "";
                    ib.Children.Add(Gap(H(8, Pick(targets, importTarget, v => { importTarget = v; Rebuild(); }, 260), go), 8));
                }
                ib.Children.Add(Gap(Link("Cancel", () => { preview = null; extraFiles = new(); Rebuild(); }), 8));
            }
            else
            {
                ib.Children.Add(T("Pick one or more files exported from any platform (message exports come as one file per conversation). Nothing is saved until you confirm the preview, and importing the same file twice does nothing.", 11.5, Dim));
                ib.Children.Add(Gap(Btn("Choose files…", () =>
                {
                    var dlg = new Microsoft.Win32.OpenFileDialog { Multiselect = true, Filter = "Exports|*.csv;*.tsv;*.json;*.js;*.txt|All files|*.*" };
                    if (dlg.ShowDialog(this) != true || dlg.FileNames.Length == 0) return;
                    try { preview = KImport.Read(dlg.FileNames[0]); extraFiles = dlg.FileNames.Skip(1).ToList(); Rebuild(); }
                    catch (Exception e) { Toast($"Couldn't read {System.IO.Path.GetFileName(dlg.FileNames[0])}: {e.Message}"); }
                }, primary: true), 8));
            }

            var live = Card("Live sync", out var lb);
            var liveAccounts = store.Accounts().Where(a => a.LinkKind == "oauth").ToList();
            if (liveAccounts.Count == 0) lb.Children.Add(T("No live-sync accounts. Connect a video site, a short-video app or a photo app in Accounts.", 12, Dim));
            foreach (var a in liveAccounts)
            {
                var id = a.Id;
                var b = Btn(busy ? "Syncing…" : "Sync now", async () =>
                {
                    busy = true; Rebuild();
                    try { var r = await KristalHub.Engine.RunNow(id); Toast(string.Join(" · ", r)); }
                    catch (Exception e) { Toast(e.Message); }
                    busy = false; KristalHub.Touch();
                }, small: true);
                b.IsEnabled = !busy;
                lb.Children.Add(Spread(Tag(a.Platform, a.Handle), b));
            }
            foreach (var pl in new[] { KPlatform.VideoSite, KPlatform.PhotoApp }.Where(pl => liveAccounts.Any(a => a.Platform == pl)))
                if (new KQuota(store).Status(pl) is { } q && q is var (spent, budget, period))
                    lb.Children.Add(Gap(V(3, T($"{pl.Label()} API budget {period}{(pl == KPlatform.VideoSite ? " (Pacific)" : " (hour, UTC)")}: {spent} / {budget}", 11.5, Dim),
                                          new KShareBar(budget > 0 ? (double)spent / budget : 0, Ice, true, false, 6)), 10));

            var parts = new List<UIElement> { Cols(14, imp, live) };
            var lanes = store.Lanes();
            if (lanes.Count > 0)
            {
                var lc = Card("Sync lanes", T("each stream schedules itself", 11, Dim), out var lnb);
                foreach (var l in lanes)
                {
                    var a = store.Account(l.AccountId);
                    UIElement W(UIElement e, double w) { ((FrameworkElement)e).Width = w; return e; }
                    var row = H(0, a != null ? W(Tag(a.Platform, a.Handle), 220) : null, W(T(l.Stream.Key(), 12, wrap: false), 80), W(T("ok " + Ago(l.LastOkAt), 12, Dim, wrap: false), 110),
                                W(T("next " + Ago(l.NextDueAt), 12, Dim, wrap: false), 110), l.Cursor != null ? Pill("resuming") : null,
                                T(l.LastError != null ? $"{l.Failures}× {l.LastError}" : l.LastOkAt == null ? "pending" : "ok", 12, l.LastError == null ? Dim : Warm, wrap: false));
                    row.Margin = new Thickness(0, 2, 0, 2);
                    lnb.Children.Add(row);
                }
                parts.Add(lc);
            }
            var recent = Card("Recent imports", out var rb);
            var imports = Db.Rows("SELECT b.*, a.handle, a.platform FROM import_batch b JOIN account a ON a.id=b.account_id ORDER BY b.id DESC LIMIT 50");
            if (imports.Count == 0) rb.Children.Add(T("No imports yet.", 12, Dim));
            foreach (var i in imports)
                rb.Children.Add(Spread(H(6, T(i.S("file_name"), 11.5, wrap: false), T($"{i.S("platform")} · {i.S("handle")}", 11.5, Dim, wrap: false)),
                                       T(i.S("shape"), 11.5, wrap: false), Num($"{i.I("rows_applied")}/{i.I("rows_total")}", 11.5), T(Ago(i.S("imported_at")), 11.5, Dim, wrap: false)));
            var log = Card("Sync log", out var gb);
            var runs = Db.Rows("SELECT r.*, a.handle, a.platform FROM sync_run r LEFT JOIN account a ON a.id=r.account_id ORDER BY r.id DESC LIMIT 40");
            if (runs.Count == 0) gb.Children.Add(T("No runs yet.", 12, Dim));
            foreach (var r in runs)
            {
                var when = T(Ago(r.S("started_at")), 11.5, Dim, wrap: false); when.Width = 80;
                gb.Children.Add(H(6, when, T(r.S("handle"), 11.5, wrap: false), T(r.S("stream"), 11.5, wrap: false), T(r.OS("outcome") ?? "running", 11.5, r.OS("outcome") == "ok" ? White : Warm, wrap: false),
                                  Num(r.I("changed").ToString(), 11.5), T(r.S("note"), 11.5, Dim, wrap: false)));
            }
            parts.Add(Cols(14, recent, log));
            return Page(V(0, parts.ToArray()));
        }
    }
}
