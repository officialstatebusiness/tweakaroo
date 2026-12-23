using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Threading;

namespace Tweakaroo.Kristal
{
    // One hub per app run: storage, vault, connectors and the scheduler.
    // Data lives in %APPDATA%\Tweakaroo\Kristal. Sync and reminders only start
    // once the Kristal window is first opened, so the feature costs nothing
    // until it's used.
    public static class KristalHub
    {
        static KStore store;
        public static string Folder { get; private set; }
        public static KVault Vault { get; private set; }
        public static KVideoSite VideoSite { get; private set; }
        public static KShortVideo ShortVideo { get; private set; }
        public static KPhotoApp PhotoApp { get; private set; }
        public static KSyncEngine Engine { get; private set; }
        public static event Action Changed;
        static KSnapshot snap;
        static bool started;
        static DispatcherTimer reminders, health;

        public static KStore Store
        {
            get
            {
                if (store != null) return store;
                Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Tweakaroo", "Kristal");
                Directory.CreateDirectory(Folder);
                store = new KStore(Path.Combine(Folder, "kristal.db"));
                Vault = new KVault(Path.Combine(Folder, "vault.json"), new KUserGuard());
                var quota = new KQuota(store);
                VideoSite = new KVideoSite(Vault, quota);
                ShortVideo = new KShortVideo(Vault);
                PhotoApp = new KPhotoApp(Vault, quota);
                Engine = new KSyncEngine(store, new IKConnector[] { VideoSite, ShortVideo, PhotoApp });
                Engine.Changed += () => System.Windows.Application.Current?.Dispatcher.BeginInvoke(new Action(Touch));
                return store;
            }
        }

        public static KDb Db => Store.Db;

        public static void Start()
        {
            _ = Store;
            if (started) return;
            started = true;
            RefreshHealth();
            Engine.Start();
            reminders = new DispatcherTimer { Interval = TimeSpan.FromSeconds(30) };
            reminders.Tick += (_, _) => Remind();
            reminders.Start();
            health = new DispatcherTimer { Interval = TimeSpan.FromMinutes(30) };
            health.Tick += (_, _) => { RefreshHealth(); Touch(); };
            health.Start();
            var first = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
            first.Tick += (_, _) => { first.Stop(); Remind(); };
            first.Start();
        }

        public static void Touch()
        {
            KPlan.LinkPosted(Db);
            snap = null;
            Changed?.Invoke();
        }

        // The intelligence snapshot is rebuilt lazily after data changes.
        public static KSnapshot Snapshot => snap ??= new KSnapshot(Db);

        // Each due post is announced once, through Tweakaroo's own icon in the
        // notification area; clicking it opens the draft.
        public static void Remind()
        {
            var due = KPlan.TakeDue(Db);
            foreach (var v in due)
            {
                var draft = v.DraftId;
                App.Notify("Time to post on " + v.Platform.Label(), v.DraftTitle + (v.Handle != null ? " · " + v.Handle : "") + ". Open Kristal Command to copy the caption and media.",
                           () => KristalWindow.Open(KSection.Planner, draft));
            }
            if (due.Count > 0) Touch();
        }

        // Session health: short-video app refresh tokens end after 180 days, photo app
        // tokens after 60, the video site's after 7 while its cloud project is in testing.
        public static void RefreshHealth()
        {
            double now = KT.NowSecs;
            foreach (var a in Store.Accounts().Where(a => a.LinkKind == "oauth"))
            {
                string reference = a.VaultRef ?? "oauth:" + a.Id;
                switch (a.Platform)
                {
                    case KPlatform.ShortVideo:
                    {
                        var t = Vault.Get<KShortVideoTokens>(reference);
                        if (t == null) { Store.SetHealth(a.Id, "expired", "No saved sign-in; reconnect"); break; }
                        double left = t.RefreshExpiresAt - now;
                        if (left < 7 * KT.Day) Store.SetHealth(a.Id, left > 0 ? "expiring" : "expired", $"Short-video app sign-in ends in {Math.Max(0, (int)(left / KT.Day))} days; reconnect to keep syncing");
                        break;
                    }
                    case KPlatform.PhotoApp:
                    {
                        var t = Vault.Get<KPhotoAppTokens>(reference);
                        if (t == null) { Store.SetHealth(a.Id, "expired", "No saved token; reconnect"); break; }
                        double left = t.ExpiresAt - now;
                        if (left <= 0) Store.SetHealth(a.Id, "expired", "Photo app token expired; paste a new one from the provider's app dashboard");
                        else if (left < 7 * KT.Day) Store.SetHealth(a.Id, "expiring", $"Photo app token ends in {(int)(left / KT.Day) + 1} days; keep Kristal open to renew it, or paste a new one");
                        break;
                    }
                    case KPlatform.VideoSite:
                    {
                        var t = Vault.Get<KVideoSiteTokens>(reference);
                        if (t == null) { Store.SetHealth(a.Id, "expired", "No saved sign-in; reconnect"); break; }
                        if (Vault.Get<KVideoSiteClient>(KVideoSite.ClientEntry)?.TestingMode == true)
                        {
                            double left = t.GrantedAt + 7 * KT.Day - now;
                            if (left <= 0) Store.SetHealth(a.Id, "expired", "Testing-mode sign-in passed 7 days; reconnect");
                            else if (left < 1.5 * KT.Day) Store.SetHealth(a.Id, "expiring", $"Testing-mode sign-in ends in {(int)(left / KT.Hour) + 1} h; reconnect soon");
                        }
                        break;
                    }
                }
            }
        }

        public static void OpenUrl(string url)
        {
            if (string.IsNullOrEmpty(url) || !url.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) return;
            try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); } catch { }
        }

        public static async Task Connected(KAccount a)
        {
            Engine.EnsureLanes(a.Id);
            Touch();
            await Engine.RunNow(a.Id);
            Touch();
        }
    }
}
