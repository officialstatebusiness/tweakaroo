import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Escape closes whatever Tweakaroo put in your way, newest first: a scene screen, widgets brought in
/// front of your windows, an arrange mode. Those overlays never take keyboard focus (so they don't
/// interrupt the app you're using), which means a normal key handler can't see Escape. Instead, while
/// at least one of them is up, Escape is registered as a system-wide shortcut; when the last one
/// closes it is handed straight back, so other apps keep their own Escape the rest of the time.
/// Used only from the main thread, like the rest of Tweakaroo's interface.
enum EscapeKey {
    private struct Entry { let id: String; let close: () -> Void }
    private static var stack: [Entry] = []
    private static var ref: EventHotKeyRef?
    static let hotkeyID: UInt32 = 9

    /// `id` makes adding twice harmless; `close` must take the thing away (and should call `pop`).
    static func push(_ id: String, _ close: @escaping () -> Void) {
        stack.removeAll { $0.id == id }
        stack.append(Entry(id: id, close: close))
        update()
    }

    static func pop(_ id: String) {
        stack.removeAll { $0.id == id }
        update()
    }

    static var isActive: Bool { !stack.isEmpty }

    /// Called by the hotkey: closes the newest thing.
    static func pressed() {
        guard let top = stack.popLast() else { update(); return }
        top.close()
        update()
    }

    private static func update() {
        if stack.isEmpty, let r = ref {
            UnregisterEventHotKey(r)
            ref = nil
        } else if !stack.isEmpty, ref == nil {
            Hotkey.ensureHandler()
            Hotkey.setAction(hotkeyID) { EscapeKey.pressed() }
            var r: EventHotKeyRef?
            RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: OSType(0x54574B52), id: hotkeyID),
                                GetApplicationEventTarget(), 0, &r)
            ref = r
        }
    }
}

/// A round ✕ that stays out of recordings: it hides itself while the screen recorder runs (Escape
/// still works then).
struct CloseX: View {
    let action: () -> Void
    @ObservedObject private var rec = ScreenRecorder.shared
    @State private var hover = false

    var body: some View {
        if !rec.recording {
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                    Text("esc").font(.system(size: 11, weight: .semibold, design: .monospaced)).opacity(hover ? 1 : 0.7)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Capsule().fill(Color.black.opacity(hover ? 0.75 : 0.5)))
                .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help("Close (Esc)")
        }
    }
}

/// Lets a click land on a button in a panel that never becomes the key window.
final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
