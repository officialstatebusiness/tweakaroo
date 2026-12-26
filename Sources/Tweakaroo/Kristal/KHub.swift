import Foundation
import AppKit
import UserNotifications

// One hub per app run: storage, vault, connectors and the sync scheduler.
// Data lives in ~/Library/Application Support/Tweakaroo/Kristal. Test and
// snapshot runs use a throwaway folder and a separate Keychain item, so
// they never touch real data.
@MainActor
final class KristalHub: ObservableObject {
    nonisolated(unsafe) static var override: URL?
    static let shared = KristalHub()

    let folder: URL
    let store: KStore
    let vault: KVault
    let videoSite: KVideoSite
    let shortVideo: KShortVideo
    let photoApp: KPhotoApp
    let engine: KSyncEngine
    @Published private(set) var revision = 0
    private var snap: KSnapshot?
    private var started = false
    private var reminders: Timer?

    private init() {
        let base = Self.override ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tweakaroo/Kristal")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        folder = base
        store = try! KStore(path: base.appendingPathComponent("kristal.db").path)
        vault = KVault(path: base.appendingPathComponent("vault.json"), service: Self.override == nil ? "local.tweakaroo.kristal" : "local.tweakaroo.kristal.test")
        let quota = KQuota(store: store)
        videoSite = KVideoSite(vault: vault, quota: quota)
        shortVideo = KShortVideo(vault: vault)
        photoApp = KPhotoApp(vault: vault, quota: quota)
        let box = WeakBox()
        engine = KSyncEngine(store: store, connectors: [videoSite, shortVideo, photoApp], onChange: { Task { @MainActor in box.hub?.changed() } })
        box.hub = self
    }

    private final class WeakBox: @unchecked Sendable { weak var hub: KristalHub? }

    // Sync and reminders only start once the Kristal window is first opened,
    // so the feature costs nothing until it's used.
    func start() {
        guard !started else { return }
        started = true
        refreshHealth()
        Task { await engine.start() }
        reminders = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in Task { @MainActor in KristalHub.shared.remind() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.remind() }
    }

    func changed() {
        KPlan.linkPosted(store.db)
        snap = nil
        revision += 1
    }

    // The intelligence snapshot is rebuilt lazily after data changes.
    var snapshot: KSnapshot {
        if let snap { return snap }
        let s = KSnapshot(store.db)
        snap = s
        return s
    }

    // Notifications need a real app bundle; a bare debug binary skips them
    // (the planner still shows what's due).
    static var canNotify: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app" }

    func remind() {
        let due = KPlan.takeDue(store.db)
        guard !due.isEmpty else { return }
        guard Self.canNotify else { changed(); return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        for v in due {
            let c = UNMutableNotificationContent()
            c.title = "Time to post on \(v.platform.label)"
            c.body = "\(v.draftTitle)\(v.handle.map { " · \($0)" } ?? ""). Open Kristal Command to copy the caption and media."
            c.userInfo = ["draft": v.draftId]
            center.add(UNNotificationRequest(identifier: "kristal-\(v.id)", content: c, trigger: nil))
        }
        changed()
    }

    // Session health: short-video app refresh tokens end after 180 days, photo app
    // tokens after 60, the video site's after 7 while its cloud project is in testing.
    func refreshHealth() {
        let now = Date().timeIntervalSince1970
        for a in store.accounts() where a.linkKind == "oauth" {
            let ref = a.vaultRef ?? "oauth:\(a.id)"
            switch a.platform {
            case .shortVideo:
                guard let t = vault.get(ref, as: KShortVideoTokens.self) else { store.setHealth(a.id, "expired", "No saved sign-in; reconnect"); continue }
                let left = t.refreshExpiresAt - now
                if left < 7 * KT.day { store.setHealth(a.id, left > 0 ? "expiring" : "expired", "Short-video app sign-in ends in \(max(0, Int(left / KT.day))) days; reconnect to keep syncing") }
            case .photoApp:
                guard let t = vault.get(ref, as: KPhotoAppTokens.self) else { store.setHealth(a.id, "expired", "No saved token; reconnect"); continue }
                let left = t.expiresAt - now
                if left <= 0 { store.setHealth(a.id, "expired", "Photo app token expired; paste a new one from the provider's app dashboard") }
                else if left < 7 * KT.day { store.setHealth(a.id, "expiring", "Photo app token ends in \(Int(left / KT.day) + 1) days; keep Kristal open to renew it, or paste a new one") }
            case .videoSite:
                guard let t = vault.get(ref, as: KVideoSiteTokens.self) else { store.setHealth(a.id, "expired", "No saved sign-in; reconnect"); continue }
                if vault.get(KVideoSite.clientEntry, as: KVideoSiteClient.self)?.testingMode == true {
                    let left = t.grantedAt + 7 * KT.day - now
                    if left <= 0 { store.setHealth(a.id, "expired", "Testing-mode sign-in passed 7 days; reconnect") }
                    else if left < 1.5 * KT.day { store.setHealth(a.id, "expiring", "Testing-mode sign-in ends in \(Int(left / KT.hour) + 1) h; reconnect soon") }
                }
            default: break
            }
        }
    }

    func openURL(_ url: URL) { NSWorkspace.shared.open(url) }

    func connected(_ a: KAccount) async {
        await engine.ensureLanes(a.id)
        changed()
        Task { _ = await engine.runNow(a.id); changed() }
    }
}
