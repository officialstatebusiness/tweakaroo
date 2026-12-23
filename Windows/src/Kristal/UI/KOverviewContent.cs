using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using static Tweakaroo.Kristal.KUi;

namespace Tweakaroo.Kristal
{
    public sealed partial class KristalWindow
    {
        static KDb Db => KristalHub.Db;
        static KSnapshot Snap => KristalHub.Snapshot;

        // ================================================================ Overview

        FrameworkElement Overview()
        {
            var o = KViews.Overview(Db, Days);
            if (o.Fresh.Count == 0)
            {
                var e = Empty("No accounts yet", "Connect a video site, a short-video app or a photo app, import an export from any platform, or load the sample workspace to look around.");
                var row = H(8, Btn("Add an account", () => Go(KSection.Accounts), primary: true), Btn("Load sample workspace", () => { KSample.Load(KristalHub.Store); KristalHub.Touch(); }));
                row.HorizontalAlignment = HorizontalAlignment.Center;
                e.Children.Add(row);
                return Page(e);
            }
            var t = o.Totals; var p = o.Previous;
            var kpis = new System.Windows.Controls.Primitives.UniformGrid { Columns = 6, Margin = new Thickness(0, 0, 0, 14) };
            void K(string label, string value, double? now, double? before, string help = null) => kpis.Children.Add(Kpi(label, value, now, before, help));
            K("Views gained", KFmt.Compact(t.Views), t.Views, p.Views, "Growth measured between readings, not lifetime totals");
            K("Interactions", KFmt.Compact(t.Interactions), t.Interactions, p.Interactions, "Likes + comments + shares + saves");
            K("Interaction ratio", KFmt.Pct(t.Ratio, 2), t.Ratio, p.Ratio, "Interactions gained ÷ views gained");
            K("Follower change", t.FollowerDelta is long fd ? (fd >= 0 ? "+" : "") + KFmt.Compact(fd) : "—", t.FollowerDelta, p.FollowerDelta);
            K("Posts published", t.Posts.ToString(), t.Posts, p.Posts);
            K("Comments received", KFmt.Compact(t.Comments), t.Comments, p.Comments);

            var pulse = Card($"Daily pulse · last {Days} days", T("views gained per day, by platform", 11, Dim), out var pb);
            pb.Children.Add(new KPulseChart(o.Pulse));

            var movers = Card("Moving now", T("most views gained in 48 h", 11, Dim), out var mb);
            if (o.Movers.Count == 0) mb.Children.Add(T("Nothing has moved in the last 48 hours.", 12, Dim));
            foreach (var m in o.Movers)
            {
                var left = V(2, T(m.Title, 13, wrap: false), H(4, Tag(m.Platform, m.Handle), T($"· {m.Kind} · {Day(m.PublishedAt)}", 11, Dim, wrap: false)));
                var id = m.Id;
                mb.Children.Add(Clickable(Spread(left, Num("+" + KFmt.Compact(m.Gained), 12.5, Good), Num(KFmt.Compact(m.Views), 12.5, Dim, 52)), () => ShowPost(id)));
                mb.Children.Add(Divider());
            }
            var fresh = Card("Data freshness", Link("Sync center →", () => Go(KSection.Sync)), out var fb);
            foreach (var f in o.Fresh)
            {
                var left = H(0, HealthDot(f.Health), V(2, Tag(f.Platform, f.Handle), f.Note != null ? T(f.Note, 11, Dim) : null));
                var right = new List<UIElement>(f.Sources.Select(s => (UIElement)SourceBadge(s)));
                var ago = T(Ago(f.LastData), 12, Dim, wrap: false); ago.Width = 76; ago.TextAlignment = TextAlignment.Right;
                right.Add(ago);
                fb.Children.Add(Spread(left, right.ToArray()));
                fb.Children.Add(Divider());
            }
            return Page(V(0, kpis, pulse, Cols(14, movers, fresh)));
        }

        static UIElement Kpi(string label, string value, double? now, double? before, string help)
        {
            TextBlock delta = null;
            if (now is double n && before is double b)
            {
                if (b == 0) delta = n == 0 ? T("±0", 11, Faint) : T("new", 11, Good);
                else
                {
                    double d = (n - b) / Math.Abs(b);
                    delta = Math.Abs(d) < 0.005 ? T("±0%", 11, Faint)
                          : T((d > 0 ? "+" : "") + (d * 100).ToString(Math.Abs(d) < 0.1 ? "F1" : "F0") + "% vs previous", 11, d > 0 ? Good : Bad);
                }
            }
            var v = Num(value, 22); v.TextAlignment = TextAlignment.Left; v.FontWeight = FontWeights.SemiBold;
            var s = V(3, T(label.ToUpperInvariant(), 10.5, Dim, true, false), v, delta);
            var g = new Grid();
            g.Children.Add(new Border { Child = s, Padding = new Thickness(12) });
            g.Children.Add(new Border { Height = 2, VerticalAlignment = VerticalAlignment.Top, Background = new LinearGradientBrush(new GradientStopCollection { new(Colors.Transparent, 0), new(Fade(Ice, 0.5).Color, 0.5), new(Colors.Transparent, 1) }, 0) });
            return new Border { Child = g, Background = Surface, BorderBrush = Rim, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(10), Margin = new Thickness(0, 0, 10, 0), ToolTip = help };
        }

        // ================================================================ Content

        sealed class ContentState
        {
            public string Text = "", Platform = "", Kind = "", Ask = "", Sort = "published";
            public bool AllTime, Desc = true;
            public (List<string> understood, List<string> leftover, List<string> notes, List<string> ids)? Asked;
        }
        readonly ContentState cs = new();
        ContentControl tableHost;
        TextBlock countText;

        FrameworkElement ContentView()
        {
            var askBox = Input(cs.Ask, "Ask your data, e.g. “clips from the last 30 days with over 5% engagement from 18-24”");
            askBox.BorderThickness = new Thickness(0);
            askBox.KeyDown += (_, e) => { if (e.Key == System.Windows.Input.Key.Enter) { cs.Ask = askBox.Text; RunAsk(); } };
            var askRow = Spread(H(8, T("✦", 13, Ice), askBox), cs.Asked != null ? Btn("Clear", () => { cs.Asked = null; cs.Ask = ""; Rebuild(); }, small: true) : null,
                                Btn("Ask", () => { cs.Ask = askBox.Text; RunAsk(); }, primary: true, small: true));
            askBox.MinWidth = 560;
            var askBar = new Border { Child = askRow, Padding = new Thickness(12, 6, 12, 6), CornerRadius = new CornerRadius(10), BorderBrush = Fade(Ice, 0.3), BorderThickness = new Thickness(1),
                                      Background = new LinearGradientBrush(Fade(Ice, 0.12).Color, Surface.Color, 0), Margin = new Thickness(0, 0, 0, 10) };
            UIElement filters;
            countText = T("", 11.5, Dim, wrap: false);
            if (cs.Asked.HasValue)
            {
                var (understood, leftover, notes, _) = cs.Asked.Value;
                var line = new WrapPanel();
                line.Children.Add(T("Understood:  ", 11.5, Dim, wrap: false));
                foreach (var u in understood) { var pl = Pill(u, Ice, 0.12); pl.Margin = new Thickness(0, 0, 6, 0); line.Children.Add(pl); }
                if (leftover.Count > 0) line.Children.Add(T("Not understood: " + string.Join(" ", leftover), 11.5, Warm, wrap: false));
                var s = V(4, line); foreach (var n in notes) s.Children.Add(T(n, 11.5, Dim));
                filters = s;
            }
            else
            {
                var search = Input(cs.Text, "Search titles and captions"); search.Width = 260;
                search.TextChanged += (_, _) => { cs.Text = search.Text; FillTable(); };
                filters = Spread(H(8, search,
                    Pick(new[] { ("", "All platforms") }.Concat(KP.All.Select(p => (p.Key(), p.Label()))), cs.Platform, v => { cs.Platform = v; FillTable(); }, 150),
                    Pick(new[] { ("", "All formats") }.Concat(KP.Kinds.Select(k => (k, k))), cs.Kind, v => { cs.Kind = v; FillTable(); }, 140),
                    Check("All time", cs.AllTime, v => { cs.AllTime = v; FillTable(); })), countText);
            }
            if (filters is FrameworkElement ff) ff.Margin = new Thickness(0, 0, 0, 10);
            tableHost = new ContentControl();
            var left = new DockPanel();
            DockPanel.SetDock(askBar, Dock.Top); DockPanel.SetDock(filters, Dock.Top);
            left.Children.Add(askBar); left.Children.Add(filters); left.Children.Add(tableHost);
            FillTable();

            var grid = new Grid { Margin = new Thickness(20) };
            grid.ColumnDefinitions.Add(new ColumnDefinition());
            grid.Children.Add(left);
            if (OpenPost != null)
            {
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(434) });
                var d = PostDetail(OpenPost);
                d.Margin = new Thickness(14, 0, 0, 0);
                Grid.SetColumn(d, 1);
                grid.Children.Add(d);
            }
            return grid;
        }

        void RunAsk()
        {
            if (string.IsNullOrWhiteSpace(cs.Ask)) { cs.Asked = null; Rebuild(); return; }
            var q = KAsk.Parse(cs.Ask);
            var (ids, notes) = KAsk.Run(Db, Snap, q);
            cs.Asked = (q.Understood, q.Leftover, notes, ids);
            cs.Sort = "none";
            Rebuild();
        }

        List<KPostRow> Rows()
        {
            if (cs.Asked.HasValue)
            {
                var ids = cs.Asked.Value.ids;
                var all = KViews.Posts(Db).GroupBy(r => r.Id).ToDictionary(g => g.Key, g => g.First());
                return ids.Where(all.ContainsKey).Select(i => all[i]).ToList();
            }
            return KViews.Posts(Db, cs.Platform == "" ? null : KP.Parse(cs.Platform), cs.Kind == "" ? null : cs.Kind, cs.Text, cs.AllTime ? null : Days);
        }

        double SortKey(KPostRow r)
        {
            Snap.Signals.TryGetValue(r.Id, out var s);
            return cs.Sort switch
            {
                "views" => r.Views ?? -1, "likes" => r.Likes ?? -1, "comments" => r.Comments ?? -1, "ratio" => r.Ratio ?? -1,
                "gain" => r.Gain48 ?? -1, "traction" => s?.Traction ?? -1, "velocity" => s?.Velocity ?? -1, _ => KT.Secs(r.PublishedAt),
            };
        }

        void FillTable()
        {
            var rows = Rows();
            if (countText != null) countText.Text = $"{rows.Count} posts · {KFmt.Compact(rows.Sum(r => r.Views ?? 0))} views";
            var sorted = cs.Sort == "none" ? rows : (cs.Desc ? rows.OrderByDescending(SortKey) : rows.OrderBy(SortKey)).ToList();
            bool compact = OpenPost != null;

            UIElement Head(string label, string key, double width, bool right = true)
            {
                var t = T(label.ToUpperInvariant() + (cs.Sort == key ? (cs.Desc ? " ▾" : " ▴") : ""), 10.5, Dim, true, false);
                t.Width = width; t.TextAlignment = right ? TextAlignment.Right : TextAlignment.Left;
                return Clickable(t, () => { if (cs.Sort == key) cs.Desc = !cs.Desc; else { cs.Sort = key; cs.Desc = true; } FillTable(); });
            }
            UIElement[] Cells(params (UIElement el, bool wide)[] cells) => cells.Where(c => !compact || !c.wide).Select(c => c.el).ToArray();

            var head = Spread(T("POST", 10.5, Dim, true), Cells((Head("Published", "published", 80, false), false), (Head("Traction", "traction", 62), false), (Head("Views", "views", 56), false),
                (Head("Likes", "likes", 52), false), (Head("Comments", "comments", 70), true), (Head("Ratio", "ratio", 52), false), (Head("48 h", "gain", 56), true), (Head("Views/h", "velocity", 62), true)));
            var headBox = new Border { Child = head, Background = B(0, 0, 0, 64), Padding = new Thickness(12, 8, 12, 8) };

            var list = new StackPanel();
            const int cap = 600;
            foreach (var r in sorted.Take(cap))
            {
                Snap.Signals.TryGetValue(r.Id, out var s);
                var meta = H(4, Tag(r.Platform, r.Handle), T("· " + r.Kind + (r.DurationS is double ds ? " · " + Dur(ds) : ""), 11, Dim, wrap: false));
                if (r.EchoCount > 0) { var e = T($"◇ {r.EchoCount + 1} places", 11, Ice, wrap: false); e.ToolTip = "Same content found on other accounts"; meta.Children.Add(e); e.Margin = new Thickness(6, 0, 0, 0); }
                var pub = T(Day(r.PublishedAt), 12.5, Dim, wrap: false); pub.Width = 80;
                var tr = new Border { Child = Traction(s?.Traction), Width = 62 };
                var line = Spread(V(2, T(r.Title, 13, wrap: false), meta), Cells((pub, false), (tr, false), (Num(KFmt.Compact(r.Views), 12.5, null, 56), false), (Num(KFmt.Compact(r.Likes), 12.5, null, 52), false),
                    (Num(KFmt.Compact(r.Comments), 12.5, null, 70), true), (Num(KFmt.Pct(r.Ratio), 12.5, null, 52), false),
                    (Num(r.Gain48 > 0 ? "+" + KFmt.Compact(r.Gain48) : "—", 12.5, r.Gain48 > 0 ? Good : Faint, 56), true),
                    (Num(s?.Velocity is double vel ? KFmt.Compact(Math.Max(0, vel)) : "—", 12.5, null, 62), true)));
                line.Margin = new Thickness(12, 7, 12, 7);
                var id = r.Id;
                var b = Clickable(line, () => { OpenPost = id; Rebuild(); }, OpenPost == id);
                b.BorderBrush = Rim; b.BorderThickness = new Thickness(0, 0, 0, 1);
                list.Children.Add(b);
            }
            if (rows.Count == 0) list.Children.Add(Empty("No posts match", "Change the filters, or connect or import an account."));
            if (rows.Count > cap) list.Children.Add(T($"Showing the first {cap} of {rows.Count}. Narrow the filters to see the rest.", 11.5, Dim));
            var dock = new DockPanel();
            DockPanel.SetDock(headBox, Dock.Top);
            dock.Children.Add(headBox); dock.Children.Add(Scroll(list));
            tableHost.Content = new Border { Child = dock, Background = Surface, BorderBrush = Rim, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(10), ClipToBounds = true };
        }

        FrameworkElement PostDetail(string id)
        {
            var r = KViews.Post(Db, id);
            var s = new StackPanel();
            var shell = new Border { Background = Surface, BorderBrush = Rim, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(11), Child = Scroll(s) };
            s.Margin = new Thickness(14);
            if (r == null) { s.Children.Add(Spread(T("This post is no longer stored."), Link("✕", () => { OpenPost = null; Rebuild(); }))); return shell; }
            Snap.Signals.TryGetValue(r.Id, out var sig);
            s.Children.Add(Spread(Tag(r.Platform, r.Handle), Link("✕", () => { OpenPost = null; Rebuild(); }, 13)));
            if (r.Thumbnail != null && r.Thumbnail.StartsWith("https://"))
                try { s.Children.Add(new Border { CornerRadius = new CornerRadius(8), ClipToBounds = true, Margin = new Thickness(0, 10, 0, 0), Child = new Image { Source = new BitmapImage(new Uri(r.Thumbnail)), MaxHeight = 240, Stretch = Stretch.Uniform } }); } catch { }
            s.Children.Add(Gap(T(r.Title, 15, bold: true)));
            s.Children.Add(T($"{r.Kind} · {DayTime(r.PublishedAt)}" + (r.DurationS is double ds ? " · " + Dur(ds) : ""), 11, Dim));
            var plat = r.Platform;
            s.Children.Add(Gap(H(10, SourceBadge(r.Source, r.CheckedAt), r.Permalink != null ? Link($"Open on {plat.Label()}", () => KristalHub.OpenUrl(r.Permalink)) : null)));
            var stats = new System.Windows.Controls.Primitives.UniformGrid { Columns = 4, Margin = new Thickness(0, 10, 0, 0) };
            foreach (var (l, v) in new[] { ("views", KFmt.Compact(r.Views)), ("likes", KFmt.Compact(r.Likes)), ("comments", KFmt.Compact(r.Comments)), ("inter. ratio", KFmt.Pct(r.Ratio)) })
            { var bx = Box(V(1, T(v, 15, bold: true, wrap: false), T(l, 10.5, Dim)), Inset, 8, 8); bx.Margin = new Thickness(0, 0, 6, 0); stats.Children.Add(bx); }
            s.Children.Add(stats);
            if (sig?.Traction is int tr)
            {
                var parts = new List<string>();
                if (sig.Lift is double lf) parts.Add($"Views ×{lf:F2} your usual at this age.");
                if (sig.DepthLift is double dl) parts.Add($"Interaction depth ×{dl:F2} your usual.");
                if (sig.Velocity is double vel) parts.Add($"{KFmt.Compact(Math.Max(0, vel))} views/h lately" + (sig.Accel is double ac ? $", {(ac >= 1 ? "speeding up" : "slowing")} (×{ac:F2})." : "."));
                s.Children.Add(Gap(Box(V(4, H(8, Traction(tr), T("traction", 12.5, bold: true, wrap: false), T("50 = typical for this account", 11, Dim, wrap: false)), T(string.Join(" ", parts), 11.5, Dim)), Inset)));
            }
            var readings = KViews.Readings(Db, id);
            s.Children.Add(Caps("Growth — views solid, interactions dashed"));
            var withViews = readings.Where(x => x.Views != null).ToList();
            if (withViews.Count < 2) s.Children.Add(T("Not enough readings yet to draw growth.", 11.5, Dim));
            else
            {
                double maxV = Math.Max(1, withViews.Max(x => x.Views.Value)), maxI = Math.Max(1, readings.Max(x => x.Interactions));
                var chart = new KLineChart(new List<KSeries>
                {
                    new() { Points = withViews.Select(x => (KT.Secs(x.At), (double)x.Views.Value)).ToList(), Stroke = Ice },
                    new() { Points = withViews.Select(x => (KT.Secs(x.At), x.Interactions / maxI * maxV)).ToList(), Stroke = Warm, Width = 1.4, Dashed = true },
                }, 150) { XLabel = x => KT.FromSecs(x).ToLocalTime().ToString("MMM d") };
                s.Children.Add(Gap(chart));
                s.Children.Add(T($"{readings.Count} readings stored", 11, Dim));
            }
            var echoes = KViews.Echoes(Db, r);
            if (echoes.Count > 0)
            {
                s.Children.Add(Caps("Echoes on other accounts"));
                foreach (var e in echoes) { var eid = e.Id; s.Children.Add(Clickable(Spread(Tag(e.Platform, e.Handle), Num(KFmt.Compact(e.Views)), Num(KFmt.Pct(e.Ratio), 12.5, Dim)), () => { OpenPost = eid; Rebuild(); })); }
                s.Children.Add(Link("Not the same content? Unlink this post", () => { KEcho.Unlink(Db, r.Id); KristalHub.Touch(); }, 11.5));
            }
            if (!string.IsNullOrEmpty(r.Caption))
            {
                s.Children.Add(Caps("Caption"));
                s.Children.Add(new TextBox { Text = r.Caption, IsReadOnly = true, TextWrapping = TextWrapping.Wrap, Background = Brushes.Transparent, BorderThickness = new Thickness(0), Foreground = Dim, FontSize = 12 });
            }
            var comments = KViews.Comments(Db, id);
            if (comments.Count > 0)
            {
                s.Children.Add(Caps("Latest comments"));
                foreach (var c in comments)
                {
                    var head = H(6, T(c.S("author_name"), 12, bold: true, wrap: false), T(Ago(c.S("published_at")) + (c.I("like_count") > 0 ? (c.I("like_count") == 1 ? " · 1 like" : $" · {c.I("like_count")} likes") : ""), 11, Dim, wrap: false));
                    var st = Striped(V(2, head, T(c.S("body"), 12)), c.I("by_owner") == 1 ? Ice : Rim, Brushes.Transparent, 2);
                    st.Margin = new Thickness(0, 6, 0, 0);
                    s.Children.Add(st);
                }
            }
            return shell;
        }

        static T2 Gap<T2>(T2 e, double top = 10) where T2 : UIElement { if (e is FrameworkElement f) f.Margin = new Thickness(0, top, 0, 0); return e; }
    }
}
