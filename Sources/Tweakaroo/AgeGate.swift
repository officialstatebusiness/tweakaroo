import AppKit
import SwiftUI

/// The agreed adults-only wording, used word for word. Do not reword it here.
enum AgeWords {
    static let statement = "Tweakaroo is made for adults. It is intended for people 18 and older and is not directed at children."
    static let rule = "You must be at least 18 years old to use the App. By using it, you confirm that you are."
    static let tick = "I am 18 or older"
    static let savedKey = "ageConfirmed18"
}

/// First run: nothing in the app starts until the 18-or-older box has been ticked once.
@MainActor
final class AgeGate: NSObject, NSWindowDelegate {
    static let shared = AgeGate()
    private var window: NSWindow?
    private var answered = false

    /// True once the box has been ticked on this Mac.
    nonisolated static var confirmed: Bool { UserDefaults.standard.bool(forKey: AgeWords.savedKey) }

    /// Shows the question. `go` runs once, after the box is ticked and Continue is pressed.
    func ask(then go: @escaping () -> Void) {
        if window != nil { front(); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 260),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Tweakaroo"
        w.isReleasedWhenClosed = false
        w.delegate = self
        let view = NSHostingView(rootView: AgeGateView { [weak self] in
            guard let self, !self.answered else { return }
            UserDefaults.standard.set(true, forKey: AgeWords.savedKey)
            self.answered = true
            self.window?.close()
            self.window = nil
            go()
        })
        w.contentView = view
        w.setContentSize(view.fittingSize)
        w.center()
        window = w
        front()
    }

    func front() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing the question without answering it quits: the app has not started.
    func windowWillClose(_ note: Notification) {
        if !answered { NSApp.terminate(nil) }
    }
}

private struct AgeGateView: View {
    let accept: () -> Void
    @State private var ticked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tweakaroo").font(.system(size: 22, weight: .bold))
            Text(AgeWords.statement).fixedSize(horizontal: false, vertical: true)
            Text(AgeWords.rule).fixedSize(horizontal: false, vertical: true)
            Toggle(AgeWords.tick, isOn: $ticked).toggleStyle(.checkbox)
            HStack {
                Button("Quit") { NSApp.terminate(nil) }
                Spacer()
                Button("Continue") { accept() }.keyboardShortcut(.defaultAction).disabled(!ticked)
            }.padding(.top, 6)
        }
        .padding(24)
        .frame(width: 460, alignment: .leading)
    }
}
