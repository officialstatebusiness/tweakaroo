import AppKit
import Security

// `Tweakaroo --kristal-show <dir>` opens the Kristal window on a throwaway
// folder with the sample workspace, saves a picture of every screen as the
// window server draws it (backdrop included), then quits.
@MainActor
enum KristalShow {
    static func run(_ dir: String) async {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("kristal-show-\(UUID().uuidString)")
        KristalHub.override = tmp
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let hub = KristalHub.shared
        KSample.load(hub.store)
        hub.changed()
        let w = KristalWindow.shared
        w.show()
        w.window?.setContentSize(NSSize(width: 1480, height: 920))
        w.window?.center()
        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        await wait(1.5)
        let shots: [(String, KSection, () -> Void)] = [
            ("1-overview", .overview, {}),
            ("2-content", .content, { w.nav.openPost = KViews.posts(hub.store.db, days: 30).first?.id }),
            ("3-insights", .insights, {}),
            ("4-planner", .planner, { w.nav.openDraft = "d_sample_1" }),
            ("5-inbox", .inbox, {}),
            ("6-audience", .audience, {}),
            ("7-accounts", .accounts, {}),
            ("8-sync", .sync, {}),
        ]
        for (name, section, prep) in shots {
            w.nav.section = section
            prep()
            await wait(1.2)
            if let num = w.window?.windowNumber {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                p.arguments = ["-x", "-o", "-l\(num)", "\(dir)/\(name).png"]
                try? p.run(); p.waitUntilExit()
            }
        }
        // The panel tab as it appears inside Tweakaroo.
        try? FileManager.default.removeItem(at: tmp)
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.tweakaroo.kristal.test"] as CFDictionary)
        print("Kristal screens saved to \(dir)")
        exit(0)
    }
}
