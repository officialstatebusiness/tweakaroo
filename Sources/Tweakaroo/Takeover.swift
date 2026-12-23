import AppKit

// MARK: - Takeover: put the stock pieces away so Tweakaroo's take their place

/// Uses only your own user preferences (the same switches as System Settings or Finder's own options),
/// so everything comes back with one switch. No system files are touched and nothing is injected.
extension TweakStore {
    var menuBarHidden: Bool { (PrefValue(Prefs.read(Prefs.global, "_HIHideMenuBar"))?.number ?? 0) == 1 }
    var desktopIconsHidden: Bool { (PrefValue(Prefs.read("com.apple.finder", "CreateDesktop"))?.number ?? 1) == 0 }

    func setMenuBarHidden(_ on: Bool) {
        writeTakeover(Prefs.global, "_HIHideMenuBar", on ? true : nil, restart: .systemUI)
        DistributedNotificationCenter.default().postNotificationName(.init("AppleInterfaceMenuBarHidingChangedNotification"), object: nil, userInfo: nil, deliverImmediately: true)
    }

    func setDesktopIconsHidden(_ on: Bool) {
        writeTakeover("com.apple.finder", "CreateDesktop", on ? false : nil, restart: .finder)
    }

    /// Everything at once: the skinned taskbar, no Dock, auto-hiding menu bar, desktop icons swapped for a bundle widget.
    func takeOver(_ on: Bool) {
        setDockHidden(on)
        setMenuBarHidden(on)
        setDesktopIconsHidden(on)
        if on {
            if AppState.shared.fx.shell.bar == .off { AppState.shared.fx.shell.bar = .status }
            if !WidgetStore.shared.items.contains(where: { $0.kind == .desktopBundle }) { WidgetStore.shared.add(.desktopBundle, .giant) }
        } else {
            AppState.shared.fx.shell.bar = .off
        }
        reshell(everything: true)
    }
}
