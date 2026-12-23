using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using static Tweakaroo.Kristal.KUi;

namespace Tweakaroo.Kristal
{
    public sealed partial class KristalWindow
    {
        // ================================================================ Insights

        string insightScope = "", capText = "";
        KPlatform capPlatform = KPlatform.PhotoApp;

        FrameworkElement Insights()
        {
            var s = Snap;
            var signals = Card("Signals", T("last 14 days, against each post's own history", 11, Dim), out var sb);
            var alerts = KAnomalies.Detect(Db, s);
            if (alerts.Count == 0) sb.Children.Add(T("Nothing unusual.", 12, Dim));
            foreach (var a in alerts)
            {
                var tint = a.Severity == 3 ? Bad : a.Severity == 2 ? Warm : Dim;
                var head = Spread(H(8, Pill(new[] { "", "NOTE", "WATCH", "ACT" }[Math.Clamp(a.Severity, 0, 3)], tint, 0.14), T(a.Title, 12.5, bold: true, wrap: false)), T(Ago(a.At), 11, Dim, wrap: false));
                var pid = a.PostId;
                var st = Striped(V(3, head, T(a.Detail, 11.5, Dim)), a.Severity >= 2 ? tint : Rim, Inset);
                var b = Clickable(st, () => { if (pid != null) ShowPost(pid); }); b.Margin = new Thickness(0, 0, 0, 6);
                sb.Children.Add(b);
            }
            var tips = Card("Suggested actions", T("from your own history only", 11, Dim), out var tb);
            var suggestions = KSuggest.Make(Db, s);
            if (suggestions.Count == 0) tb.Children.Add(T("Not enough history yet. Suggestions need at least 8 scored posts per account.", 12, Dim));
            foreach (var t in suggestions)
            {
                var pid = t.PostId;
                var b = Clickable(Box(V(3, H(8, Pill(t.Kind), T(t.Title, 12.5, bold: true, wrap: false)), T(t.Detail, 11.5, Dim)), Inset), () => { if (pid != null) ShowPost(pid); });
                b.Margin = new Thickness(0, 0, 0, 6);
                tb.Children.Add(b);
            }

            var queue = Card("Reply queue", T("unanswered comments, most worth answering first", 11, Dim), out var qb);
            var replies = KInbox.Items(Db, s, new KInboxFilter { Kinds = new() { "comment" }, Unanswered = true, Days = 14 });
            if (replies.Count == 0) qb.Children.Add(T("No unanswered comments from the last 14 days.", 12, Dim));
            foreach (var r in replies.Take(12))
            {
                var tags = H(5, Tag(r.Platform, r.Handle));
                foreach (var why in r.Reasons) tags.Children.Add(Pill(why, why == "unhappy" ? Bad : Dim));
                var key = r.Key;
                qb.Children.Add(Spread(V(3, H(6, T(r.Author, 12.5, bold: true, wrap: false), T($"on “{r.PostTitle ?? "post"}” · {Ago(r.At)}", 11, Dim, wrap: false)), T(r.Body, 12.5), tags),
                    Btn("Answer in Inbox", () => { inbox.Open = key; Go(KSection.Inbox); }, small: true), Btn("Handled", () => { KInbox.SetTriage(Db, new[] { key }, "done"); KristalHub.Touch(); }, small: true)));
                qb.Children.Add(Divider());
            }

            var scopes = new List<(string, string)> { ("", "All accounts") };
            scopes.AddRange(KristalHub.Store.Accounts().Select(a => (a.Id, $"{a.Platform.Label()} · {a.Handle}")));
            var map = Card("Performance map", Pick(scopes, insightScope, v => { insightScope = v; Rebuild(); }, 240), out var mb);
            mb.Children.Add(T("Each bar compares a group's posts with what that account usually gets at the same age (×1.00 = typical). Small groups are pulled toward ×1.00 so a lucky post or two can't dominate.", 11.5, Dim));
            var facets = new WrapPanel { Margin = new Thickness(0, 10, 0, 0) };
            foreach (var f in KFacets.Map(s, insightScope == "" ? null : insightScope)) facets.Children.Add(FacetCard(f));
            mb.Children.Add(facets);

            var cap = Card("Caption check", T("checked on this PC; nothing is sent anywhere", 11, Dim), out var cb);
            var notesHost = new ContentControl { Margin = new Thickness(14, 0, 0, 0) };
            var count = T("", 11, Dim);
            var box = Input(capText, "Paste or write a caption", 130, multi: true);
            void Check() { capText = box.Text; notesHost.Content = Notes(KCaption.Check(capText, capPlatform, Snap)); count.Text = $"{capText.Length} characters · {KFacets.Tags(capText)} hashtags"; }
            box.TextChanged += (_, _) => Check();
            var picker = Pick(new[] { KPlatform.PhotoApp, KPlatform.ShortVideo, KPlatform.VideoSite, KPlatform.Microblog }.Select(p => (p, p.Label())), capPlatform, p => { capPlatform = p; Check(); }, 180);
            var capGrid = new Grid();
            capGrid.ColumnDefinitions.Add(new ColumnDefinition()); capGrid.ColumnDefinitions.Add(new ColumnDefinition());
            var leftCol = V(6, picker, box, count);
            Grid.SetColumn(notesHost, 1);
            capGrid.Children.Add(leftCol); capGrid.Children.Add(notesHost);
            cb.Children.Add(capGrid);
            Check();

            return Page(V(0, Cols(14, signals, tips), queue, map, cap));
        }

        static UIElement Notes(List<KNote> notes)
        {
            var s = new StackPanel();
            foreach (var n in notes)
            {
                var tint = n.Level == "fix" ? Bad : n.Level == "consider" ? Warm : Dim;
                var pill = Pill(n.Level == "fix" ? "FIX" : n.Level == "consider" ? "CONSIDER" : "NOTE", tint, 0.14);
                pill.VerticalAlignment = VerticalAlignment.Top; pill.Margin = new Thickness(0, 1, 8, 0);
                var d = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
                DockPanel.SetDock(pill, Dock.Left);
                d.Children.Add(pill); d.Children.Add(T(n.Text, 12));
                s.Children.Add(d);
            }
            return s;
        }

        static UIElement FacetCard(KFacet f)
        {
            double span = Math.Max(1, f.Buckets.Select(b => Math.Abs(Math.Log2(Math.Max(1e-6, b.Lift)))).DefaultIfEmpty(1).Max());
            var s = V(5, T(f.Label, 12.5, bold: true));
            foreach (var b in f.Buckets)
            {
                var name = T(b.Bucket, 11.5, Dim, wrap: false); name.Width = 112;
                var row = new DockPanel { ToolTip = b.Examples.Count == 0 ? null : "e.g. " + string.Join(" · ", b.Examples) };
                var n = Num(b.N.ToString(), 10.5, Faint, 24); var lift = Num($"×{b.Lift:F2}", 11.5, null, 48);
                DockPanel.SetDock(name, Dock.Left); DockPanel.SetDock(n, Dock.Right); DockPanel.SetDock(lift, Dock.Right);
                var bar = new KLiftBar(b.Lift, span) { Margin = new Thickness(8, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center };
                row.Children.Add(name); row.Children.Add(n); row.Children.Add(lift); row.Children.Add(bar);
                s.Children.Add(row);
            }
            var card = Box(s, Inset, 8, 10, Rim);
            card.Width = 360; card.Margin = new Thickness(0, 0, 12, 12);
            return card;
        }

        // ================================================================ Planner

        DateTime week = WeekOf(DateTime.Now);
        static DateTime WeekOf(DateTime d)
        {
            var first = CultureInfo.CurrentCulture.DateTimeFormat.FirstDayOfWeek;
            int back = ((int)d.DayOfWeek - (int)first + 7) % 7;
            return d.Date.AddDays(-back);
        }
        static DateTime? Local(string iso) => KT.Parse(iso)?.ToLocalTime();

        FrameworkElement Planner()
        {
            var items = KPlan.Calendar(Db, week, week.AddDays(7));
            var queue = KPlan.Queue(Db);
            var drafts = KPlan.Drafts(Db);

            var weekCard = Card("Week", H(6, Btn("‹", () => { week = week.AddDays(-7); Rebuild(); }, small: true), Btn("This week", () => { week = WeekOf(DateTime.Now); Rebuild(); }, small: true),
                                           Btn("›", () => { week = week.AddDays(7); Rebuild(); }, small: true)), out var wb);
            var days = new System.Windows.Controls.Primitives.UniformGrid { Columns = 7 };
            for (int i = 0; i < 7; i++)
            {
                var day = week.AddDays(i);
                var col = V(4, H(4, T(day.ToString("ddd", CultureInfo.CurrentCulture).ToUpperInvariant(), 11, Dim, wrap: false), T(day.Day.ToString(), 11, bold: true, wrap: false)));
                foreach (var v in items.Where(v => Local(v.ScheduledAt)?.Date == day.Date))
                {
                    var tile = Striped(V(1, T(Local(v.ScheduledAt)?.ToString("t", CultureInfo.CurrentCulture) ?? "", 10.5, Dim), T(v.DraftTitle, 11.5, wrap: false),
                                         T(v.Platform.Label() + (v.State != "scheduled" ? " · " + (v.State == "due" ? "due now" : v.State) : ""), 10, Faint)),
                                       Hue(v.Platform), v.State == "due" ? Fade(Warm, 0.16) : Raised);
                    tile.Opacity = v.State == "posted" ? 0.6 : v.State == "skipped" ? 0.4 : 1;
                    var did = v.DraftId;
                    col.Children.Add(Clickable(tile, () => { OpenDraft = did; Rebuild(); }));
                }
                var cell = Box(col, Inset, 8, 6, day.Date == DateTime.Today ? Fade(Ice, 0.5) : Rim);
                cell.MinHeight = 150; cell.Margin = new Thickness(0, 0, i < 6 ? 6 : 0, 0);
                days.Children.Add(cell);
            }
            wb.Children.Add(days);

            var qCard = Card("Queue", T("due and upcoming", 11, Dim), out var qb);
            if (queue.Count == 0) qb.Children.Add(T("Nothing scheduled. Give a draft's platform version a time and it shows up here.", 12, Dim));
            foreach (var v in queue)
            {
                bool due = v.State == "due";
                var did = v.DraftId;
                var head = Spread(Link(v.DraftTitle, () => { OpenDraft = did; Rebuild(); }, 12.5), Pill(due ? "due now" : Local(v.ScheduledAt)?.ToString("ddd MMM d, HH:mm", CultureInfo.CurrentCulture) ?? "", due ? Warm : Dim, due ? Fade(Warm, 0.16) : null));
                ((Button)head.Children[^1]).Foreground = White;
                var bx = Box(V(6, head, Tag(v.Platform, v.Handle), due ? PublishBar(v) : null), Inset, 8, 9, due ? Fade(Warm, 0.5) : Rim);
                bx.Margin = new Thickness(0, 0, 0, 6);
                qb.Children.Add(bx);
            }

            var dCard = Card("Drafts", Btn("New draft", () => { OpenDraft = KPlan.Create(Db, ""); KristalHub.Touch(); }, primary: true, small: true), out var db);
            if (drafts.Count == 0) db.Children.Add(T("No drafts yet. Start one per idea and add a version for every platform it should go to.", 12, Dim));
            foreach (var d in drafts)
            {
                var marks = H(4);
                foreach (var v in d.Variants) marks.Children.Add(Diamond(Hue(v.Platform), 7, v.State == "planned" ? 0.4 : 1));
                if (d.Media.Count > 0) marks.Children.Add(T($"· {d.Media.Count} file{(d.Media.Count > 1 ? "s" : "")}", 11, Dim, wrap: false));
                var did = d.Id;
                var row = Spread(V(3, T(string.IsNullOrEmpty(d.Title) ? "(untitled draft)" : d.Title, 12.5, wrap: false), marks), Pill(d.Status, d.Status == "ready" ? Ice : Dim));
                row.Margin = new Thickness(4);
                db.Children.Add(Clickable(row, () => { OpenDraft = did; Rebuild(); }, OpenDraft == d.Id));
                db.Children.Add(Divider());
            }

            var note = T("Kristal never posts for you. At the scheduled time it reminds you, copies the caption, shows the media file and opens the platform's upload page. Once the post appears through sync or import it's matched and marked posted automatically.", 11.5, Dim);
            var page = Page(V(0, weekCard, Cols(14, qCard, dCard), note));

            var open = OpenDraft == null ? null : drafts.FirstOrDefault(d => d.Id == OpenDraft);
            if (open == null) return page;
            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition());
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(490) });
            var editor = DraftEditor(open);
            editor.Margin = new Thickness(0, 20, 20, 20);
            Grid.SetColumn(editor, 1);
            grid.Children.Add(page); grid.Children.Add(editor);
            return grid;
        }

        UIElement PublishBar(KVariant v)
        {
            var bar = new WrapPanel();
            void Add(UIElement e) { if (e is FrameworkElement f) f.Margin = new Thickness(0, 0, 6, 4); bar.Children.Add(e); }
            Add(Btn("Copy caption + show media", () =>
            {
                Clipboard.SetText(v.FinalCaption ?? "");
                var media = KPlan.Drafts(Db, archived: true).FirstOrDefault(d => d.Id == v.DraftId)?.Media.FirstOrDefault(m => !m.Missing);
                if (media != null) Reveal(media.Path);
                Toast(media != null ? "Caption copied and media shown in File Explorer." : "Caption copied. No media file is attached.");
            }, primary: true, small: true));
            if (KPlan.UploadPages.TryGetValue(v.Platform, out var url)) Add(Btn($"Open {v.Platform.Label()} upload", () => KristalHub.OpenUrl(url), small: true));
            Add(Btn("Mark posted", () => { KPlan.SetState(Db, v.Id, "posted"); KristalHub.Touch(); }, small: true));
            Add(Btn("Skip", () => { KPlan.SetState(Db, v.Id, "skipped"); KristalHub.Touch(); }, small: true));
            return bar;
        }

        FrameworkElement DraftEditor(KDraft d)
        {
            var s = new StackPanel { Margin = new Thickness(14) };
            var shell = new Border { Background = Surface, BorderBrush = Rim, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(11), Child = Scroll(s) };

            var title = Input(d.Title, "Working title", size: 16); title.FontWeight = FontWeights.SemiBold;
            var notes = Input(d.Notes, "Notes: hook, shot list, references…", 48, multi: true);
            var caption = Input(d.Caption, "Caption", 100, multi: true);
            var tags = Input(d.Hashtags, "Hashtags, e.g. garden diy balcony");
            // Typing saves quietly after a short pause; leaving a field also
            // refreshes the rest of the planner.
            string sT = d.Title, sN = d.Notes, sC = d.Caption, sH = d.Hashtags; bool dirty = false;
            void Save(bool touch)
            {
                if (title.Text != sT || notes.Text != sN || caption.Text != sC || tags.Text != sH)
                {
                    KPlan.Update(Db, d.Id, title: title.Text, notes: notes.Text, caption: caption.Text, hashtags: tags.Text);
                    sT = title.Text; sN = notes.Text; sC = caption.Text; sH = tags.Text; dirty = true;
                }
                if (touch && dirty) { dirty = false; KristalHub.Touch(); }
            }
            var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(0.6) };
            timer.Tick += (_, _) => { timer.Stop(); Save(false); };
            foreach (var box in new[] { title, notes, caption, tags })
            {
                box.TextChanged += (_, _) => { timer.Stop(); timer.Start(); };
                box.LostKeyboardFocus += (_, _) => { timer.Stop(); Save(true); };
            }

            s.Children.Add(Spread(Pick(new[] { "idea", "draft", "ready", "archived" }.Select(x => (x, x)), d.Status, v => { KPlan.Update(Db, d.Id, status: v); KristalHub.Touch(); }, 120),
                Btn("Delete", () => { if (Confirm("Delete this draft and its schedule?", "Attached files are not touched.", "Delete")) { KPlan.Delete(Db, d.Id); OpenDraft = null; KristalHub.Touch(); } }, danger: true, small: true),
                Link("✕", () => { Save(true); OpenDraft = null; Rebuild(); }, 13)));
            s.Children.Add(Gap(title, 9)); s.Children.Add(Gap(notes, 9));
            s.Children.Add(Caps("Media"));
            var media = new WrapPanel { Margin = new Thickness(0, 6, 0, 0) };
            foreach (var m in d.Media)
            {
                var mid = m.Id;
                var tile = new DockPanel { Width = 136 };
                var foot = Spread(T(m.Name, 10.5, Dim, wrap: false), Link("✕", () => { KPlan.RemoveMedia(Db, mid); KristalHub.Touch(); }, 10));
                foot.Margin = new Thickness(5);
                DockPanel.SetDock(foot, Dock.Bottom);
                tile.Children.Add(foot); tile.Children.Add(Thumb(m));
                var bx = new Border { Child = tile, Background = Inset, CornerRadius = new CornerRadius(8), ClipToBounds = true, BorderBrush = m.Missing ? Fade(Bad, 0.5) : Rim, BorderThickness = new Thickness(1), Margin = new Thickness(0, 0, 6, 6) };
                media.Children.Add(bx);
            }
            var attachLabel = T("+ Attach files", 12, Dim); attachLabel.HorizontalAlignment = HorizontalAlignment.Center; attachLabel.VerticalAlignment = VerticalAlignment.Center;
            var dashed = new Grid { Width = 136, Height = 112 };
            dashed.Children.Add(new System.Windows.Shapes.Rectangle { Stroke = Rim, StrokeDashArray = new DoubleCollection { 4, 3 }, RadiusX = 8, RadiusY = 8 });
            dashed.Children.Add(attachLabel);
            media.Children.Add(Clickable(dashed, () =>
            {
                var dlg = new Microsoft.Win32.OpenFileDialog { Multiselect = true, Filter = "Media|*.mp4;*.mov;*.m4v;*.webm;*.avi;*.mkv;*.jpg;*.jpeg;*.png;*.gif;*.webp;*.heic;*.mp3;*.wav;*.m4a|All files|*.*" };
                if (dlg.ShowDialog(this) == true) { KPlan.AddMedia(Db, d.Id, dlg.FileNames); KristalHub.Touch(); }
            }));
            s.Children.Add(media);
            s.Children.Add(Caps("Caption — shared by every platform unless a version overrides it"));
            s.Children.Add(Gap(caption, 6)); s.Children.Add(Gap(tags, 6));
            s.Children.Add(Caps("Platforms"));
            var chips = new WrapPanel { Margin = new Thickness(0, 6, 0, 4) };
            foreach (var p in new[] { KPlatform.VideoSite, KPlatform.ShortVideo, KPlatform.PhotoApp, KPlatform.Microblog })
            {
                var v = d.Variants.FirstOrDefault(x => x.Platform == p);
                var chip = new Border { Child = T((v != null ? "✓ " : "+ ") + p.Label(), 12, wrap: false), Padding = new Thickness(11, 4, 11, 4), CornerRadius = new CornerRadius(12),
                                        Background = v != null ? Fade(Ice, 0.14) : B(255, 255, 255, 15), BorderBrush = v != null ? Hue(p) : Rim, BorderThickness = new Thickness(1) };
                var b = Clickable(chip, () =>
                {
                    if (v != null)
                    {
                        if (v.State != "planned" && !Confirm($"Remove the {p.Label()} version and its schedule?", null, "Remove")) return;
                        KPlan.RemoveVariant(Db, v.Id);
                    }
                    else KPlan.SetVariant(Db, d.Id, p, new KPlan.Patch { AccountId = KristalHub.Store.Accounts().FirstOrDefault(a => a.Platform == p)?.Id });
                    KristalHub.Touch();
                });
                b.Margin = new Thickness(0, 0, 6, 6);
                chips.Children.Add(b);
            }
            s.Children.Add(chips);
            foreach (var v in d.Variants) { var vc = VariantCard(d, v); vc.Margin = new Thickness(0, 8, 0, 0); s.Children.Add(vc); }
            return shell;
        }

        static UIElement Thumb(KMedia m)
        {
            var g = new Grid { Height = 86, Background = Brushes.Black, ClipToBounds = true };
            bool image = m.Kind == "image";
            if (!m.Missing && image)
                try
                {
                    var bi = new BitmapImage();
                    bi.BeginInit(); bi.UriSource = new Uri(m.Path); bi.DecodePixelWidth = 272; bi.CacheOption = BitmapCacheOption.OnLoad; bi.EndInit();
                    g.Children.Add(new Image { Source = bi, Stretch = Stretch.UniformToFill });
                    return g;
                }
                catch { }
            var label = T(m.Missing ? "file moved or deleted" : m.Kind == "video" ? "video" : m.Kind, 10.5, Faint, wrap: false);
            label.HorizontalAlignment = HorizontalAlignment.Center; label.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(label);
            return g;
        }

        FrameworkElement VariantCard(KDraft d, KVariant v)
        {
            void Set(KPlan.Patch p) { KPlan.SetVariant(Db, d.Id, v.Platform, p); KristalHub.Touch(); }
            var s = new StackPanel();
            var accounts = new List<(string, string)> { ("", "No account yet") };
            accounts.AddRange(KristalHub.Store.Accounts().Where(a => a.Platform == v.Platform).Select(a => (a.Id, a.Handle)));
            var stateTint = v.State == "due" ? Warm : v.State == "posted" ? Good : v.State == "scheduled" ? Ice : Dim;
            s.Children.Add(Spread(H(10, Tag(v.Platform), Pick(accounts, v.AccountId ?? "", id => Set(new KPlan.Patch { AccountId = id == "" ? null : id }), 180)),
                Pill(v.State switch { "planned" => "not scheduled", "due" => "due now", _ => v.State }, stateTint)));
            if (v.Platform == KPlatform.VideoSite)
            {
                var title = Input(v.Title, "Video title (max 100)");
                void Commit() { var t = title.Text.Trim(); if (t != (v.Title ?? "")) Set(new KPlan.Patch { Title = t == "" ? null : t }); }
                title.LostKeyboardFocus += (_, _) => Commit();
                title.KeyDown += (_, e) => { if (e.Key == Key.Enter) Commit(); };
                s.Children.Add(Gap(title, 7));
            }
            s.Children.Add(Gap(Check($"Custom caption for {v.Platform.Label()}", v.Caption != null, on => Set(new KPlan.Patch { Caption = on ? d.Caption ?? "" : null })), 7));
            if (v.Caption != null)
            {
                var custom = Input(v.Caption, "Caption for " + v.Platform.Label(), 64, multi: true);
                custom.LostKeyboardFocus += (_, _) => { if (custom.Text != v.Caption) Set(new KPlan.Patch { Caption = custom.Text }); };
                s.Children.Add(Gap(custom, 6));
            }
            TextBlock why = T("", 11, Dim);
            if (v.State != "posted")
            {
                var when = Input(Local(v.ScheduledAt)?.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture) ?? "", "date and time, e.g. " + DateTime.Now.AddHours(1).ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture));
                when.Width = 200;
                void Commit()
                {
                    var text = when.Text.Trim();
                    if (text == "") { if (v.ScheduledAt != null) Set(new KPlan.Patch { ScheduledAt = (string)null }); return; }
                    if (DateTime.TryParse(text, CultureInfo.CurrentCulture, DateTimeStyles.AssumeLocal, out var at) || DateTime.TryParse(text, CultureInfo.InvariantCulture, DateTimeStyles.AssumeLocal, out at))
                    { var iso = KT.Iso(at); if (iso != v.ScheduledAt) Set(new KPlan.Patch { ScheduledAt = iso }); }
                    else Toast("Couldn't read that date. Try something like " + DateTime.Now.AddHours(1).ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture));
                }
                when.LostKeyboardFocus += (_, _) => Commit();
                when.KeyDown += (_, e) => { if (e.Key == Key.Enter) Commit(); };
                var row = H(8, when, Btn("Suggest time", () =>
                {
                    var (at, reason) = KPlan.SuggestTime(Db, Snap, v.AccountId);
                    suggestWhy[v.Id] = reason;
                    if (at is DateTime t) Set(new KPlan.Patch { ScheduledAt = KT.Iso(t) }); else Rebuild();
                }, small: true), v.ScheduledAt != null ? Link("Clear", () => Set(new KPlan.Patch { ScheduledAt = (string)null })) : null);
                s.Children.Add(Gap(row, 7));
            }
            if (suggestWhy.TryGetValue(v.Id, out var w)) { why.Text = w; s.Children.Add(Gap(why, 4)); }
            if (v.State is "due" or "scheduled") s.Children.Add(Gap(PublishBar(v), 7));
            if (v.State == "posted")
            {
                var pid = v.PostedPostId;
                s.Children.Add(Gap(H(8, T("Posted" + (v.PostedAt != null ? " " + DayTime(v.PostedAt) : "") + ".", 12, wrap: false), pid != null ? Link("Open post", () => ShowPost(pid)) : null), 7));
            }
            var text = v.Platform == KPlatform.VideoSite && !string.IsNullOrEmpty(v.Title) ? v.Title + "\n" + v.FinalCaption : v.FinalCaption;
            var notes = KCaption.Check(text ?? "", v.Platform, null).Where(n => n.Text != "No problems found.").ToList();
            if (notes.Count > 0) { var n = Notes(notes); ((FrameworkElement)n).Margin = new Thickness(0, 8, 0, 0); s.Children.Add(n); }
            return Striped(s, Hue(v.Platform), Inset);
        }
        readonly Dictionary<string, string> suggestWhy = new();
    }
}
