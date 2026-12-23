import AppKit
import SwiftUI

// The menu-bar panel: click the bolt in the menu bar and the things you reach for most are one click
// away, drawn in Tweakaroo's current look. It holds exactly the commands of the plain menu, which is
// still there on a right-click (and is what a click opens in the Classic dark look).
//
// It is a small panel that never takes focus from the app you are in. It closes on a click anywhere
// else, on Escape, or when you pick something. While it is closed nothing of it exists or runs.

/// What the panel's buttons do. The app delegate fills these in with the same actions the menu uses.
struct QuickActions {
    var open: () -> Void = {}
    var reshell: () -> Void = {}
    var record: () -> Void = {}
    var arrange: () -> Void = {}
    var widgetsFront: () -> Void = {}
    var scene: (SceneKind) -> Void = { _ in }
    var hideScene: () -> Void = {}
    var lumina: () -> Void = {}
    var quit: () -> Void = {}
}

final class QuickPanel: NSObject {
    static let shared = QuickPanel()
    /// Checks: build and place the panel without showing it.
    static var hidden = false

    private var panel: NSPanel?
    private var watchers: [Any] = []
    var isShown: Bool { panel != nil }
    var frame: CGRect? { panel?.frame }

    func toggle(under button: NSView, actions: QuickActions) {
        if isShown { close() } else { show(under: button, actions: actions) }
    }

    func show(under button: NSView, actions: QuickActions) {
        close()
        var wrapped = actions
        // Every button closes the panel first, then does its job.
        func closing(_ work: @escaping () -> Void) -> () -> Void { { [weak self] in self?.close(); work() } }
        wrapped.open = closing(actions.open); wrapped.reshell = closing(actions.reshell); wrapped.record = closing(actions.record)
        wrapped.arrange = closing(actions.arrange); wrapped.widgetsFront = closing(actions.widgetsFront)
        wrapped.hideScene = closing(actions.hideScene); wrapped.lumina = closing(actions.lumina)
        wrapped.quit = closing(actions.quit)
        let pick = actions.scene
        wrapped.scene = { [weak self] kind in self?.close(); pick(kind) }

        let host = NSHostingView(rootView: QuickPanelView(actions: wrapped).environmentObject(AppState.shared))
        let size = host.fittingSize
        let p = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.appearance = NSAppearance(named: Look.scheme == .light ? .aqua : .darkAqua)
        p.contentView = host
        if QuickPanel.hidden { p.alphaValue = 0 }

        // Under the menu-bar bolt, kept on its screen.
        let anchor = button.window?.frame ?? CGRect(x: NSEvent.mouseLocation.x, y: NSEvent.mouseLocation.y, width: 1, height: 1)
        let screen = (button.window?.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        var x = anchor.midX - size.width / 2
        x = min(max(x, screen.minX + 8), screen.maxX - size.width - 8)
        p.setFrameOrigin(CGPoint(x: x, y: anchor.minY - size.height - 6))
        p.orderFrontRegardless()
        panel = p

        // A click anywhere else closes it: in another app (global) or in one of Tweakaroo's own windows (local).
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.close() }) { watchers.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            if let self, let panel = self.panel, event.window !== panel, event.window !== button.window { self.close() }
            return event
        }) { watchers.append(l) }
        EscapeKey.push("quick-panel") { [weak self] in self?.close() }
    }

    func close() {
        guard let p = panel else { return }
        panel = nil
        watchers.forEach { NSEvent.removeMonitor($0) }
        watchers.removeAll()
        EscapeKey.pop("quick-panel")
        p.contentView = nil
        p.close()
    }
}

struct QuickPanelView: View {
    let actions: QuickActions
    @EnvironmentObject var state: AppState
    @ObservedObject var rec = ScreenRecorder.shared
    @ObservedObject var widgets = WidgetStore.shared
    @ObservedObject var kit = StreamKit.shared

    private func wide(_ title: String, _ icon: String, tone: Look.Tone = .plain, keys: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold)).frame(width: 18)
                Text(title)
                Spacer(minLength: 4)
                if !keys.isEmpty { Text(keys).font(Look.mono(10, .semibold)).opacity(0.7) }
            }
        }
        .buttonStyle(GelButtonStyle(tone: tone, radius: 9, padH: 10, padV: 7))
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased()).font(Look.title(10, .bold)).kerning(1.1).foregroundStyle(Look.dim).padding(.top, 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                MoonGateLogo().frame(width: 26, height: 26)
                Text("Tweakaroo").font(Look.title(15, .heavy)).foregroundStyle(.white)
                Spacer()
                Text("Effects").font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.sky)
                Switch(isOn: $state.fx.master).help("Every effect on or off (⌃⌥⌘0)")
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(SpaceWindow(lattice: false))
            .overlay(alignment: .bottom) { Rectangle().fill(Look.ribbon).frame(height: 2) }

            VStack(alignment: .leading, spacing: 6) {
                wide("Open Tweakaroo", "macwindow", tone: .blue, action: actions.open)
                HStack(spacing: 6) {
                    wide(rec.recording ? "Stop recording" : "Start recording", rec.recording ? "stop.fill" : "record.circle", tone: rec.recording ? .red : .plain, keys: "⌃⌥⌘R", action: actions.record)
                    wide("Reshell", "arrow.triangle.2.circlepath", action: actions.reshell)
                        .frame(width: 104)
                        .help("Restart the Dock, Finder and menu bar so waiting changes show")
                }

                label("Widgets")
                HStack(spacing: 6) {
                    wide(widgets.editing ? "Stop arranging" : "Arrange widgets", "square.grid.3x3.square", tone: widgets.editing ? .jade : .plain, action: actions.arrange)
                    wide(widgets.showAll ? "Send back" : "Over windows", "square.stack.3d.up", tone: widgets.showAll ? .jade : .plain, keys: "⌃⌥⌘W", action: actions.widgetsFront)
                        .help("Show widgets over windows (⌃⌥⌘W)")
                }

                label("Scene")
                HStack(spacing: 6) {
                    ForEach(SceneKind.allCases) { kind in
                        Button(kind.rawValue) { actions.scene(kind) }
                            .buttonStyle(GelButtonStyle(tone: kit.scene == kind ? .blue : .plain, padH: 9, padV: 6))
                    }
                }
                wide("Back to the stream", "arrow.uturn.backward", action: actions.hideScene)
                    .disabled(kit.scene == nil)
                    .help(kit.scene == nil ? "No scene is showing" : "Take the scene away")

                label("Tools")
                HStack(spacing: 6) {
                    wide("Lumina video editor", "film.stack", action: actions.lumina)
                }

                Rectangle().fill(Look.line).frame(height: 1).padding(.vertical, 2)
                HStack {
                    Text("Right-click the bolt for the plain menu").font(.system(size: 10)).foregroundStyle(Look.dim)
                    Spacer()
                    Button("Quit Tweakaroo", action: actions.quit).buttonStyle(GelButtonStyle(tone: .plain, padH: 10, padV: 5))
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 12)
        }
        .frame(width: 388)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Look.bg))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Look.rim, lineWidth: 1))
        .preferredColorScheme(Look.scheme)
    }
}
