import AppKit
import QuartzCore

// Following the front window, for the outline drawn around it.
//
// macOS has no public way to be told "that window moved" without the Accessibility permission, so its
// place is read from the window list (positions only: no permission, nothing private). What makes an
// outline look glued on or left behind is WHEN it is read and how soon the new place reaches the screen:
//   - While a window moves, its place is read once per screen refresh, on the display's own beat, and
//     only that one window is asked for (a fraction of the cost of the whole list).
//   - A press of the mouse button is seen the moment it happens, so the first step of a drag is not missed.
//   - While you drag, the outline is drawn one step ahead (where the window will be when the frame
//     lands on screen), which cancels the one frame every overlay is otherwise behind.
//   - While nothing moves, the list is read ten times a second, and twice a second when nobody is
//     using the Mac.

/// Where the front ordinary window is.
enum FrontWindow {
    struct Hit: Equatable {
        let id: CGWindowID
        /// AppKit screen coordinates (origin bottom-left of the main display).
        let frame: CGRect
    }

    /// The whole on-screen list, front to back: the first ordinary window wins.
    static func find() -> Hit? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        for w in list { if let hit = read(w, top) { return hit } }
        return nil
    }

    /// One window, by its number. Nil when it has gone, left the screen or stopped being an ordinary window.
    static func frame(of id: CGWindowID) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]], let w = list.first,
              (w[kCGWindowIsOnscreen as String] as? Bool) == true,
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        return read(w, top)?.frame
    }

    private static func read(_ w: [String: Any], _ top: CGFloat) -> Hit? {
        guard (w[kCGWindowLayer as String] as? Int) == 0,
              (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
              let number = w[kCGWindowNumber as String] as? Int,
              let dict = w[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: dict as CFDictionary),
              r.width > 80, r.height > 80 else { return nil }
        return Hit(id: CGWindowID(truncatingIfNeeded: number), frame: CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height))
    }
}

/// Keeps the outline on the front window. Runs nothing at all while switched off.
final class WindowFollower: NSObject {
    /// Where to draw the outline (nil: no window), in AppKit screen coordinates.
    var onPlace: ((CGRect?) -> Void)?
    /// The window started (true) or stopped (false) moving. Used by the "fade while it moves" choice.
    var onMoving: ((Bool) -> Void)?
    /// Draw one step ahead while the window is being dragged.
    var leads = true
    /// Checks only: behave as if a mouse button were held, so the one-step lead can be measured.
    var pretendDragging = false

    private(set) var active = false
    private var slow: Timer?
    private var looks = 0
    private var link: CADisplayLink?
    /// The front window as last read, and the place last handed to `onPlace`.
    private var hit: FrontWindow.Hit?
    private var shown: CGRect?
    private var lastChange = 0.0
    private var trackUntil = 0.0
    private var eagerUntil = 0.0
    private var frames = 0
    private var moving = false

    /// How often the slow look runs while nothing moves.
    private static let lookInterval = 0.1
    private static let anyInput = CGEventType(rawValue: ~0)!

    private var buttonDown: Bool { pretendDragging || NSEvent.pressedMouseButtons & 1 != 0 }

    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        if on {
            hit = FrontWindow.find()
            place(hit?.frame, always: true)
            startSlow()
        } else {
            stopLink()
            slow?.invalidate(); slow = nil
            setMoving(false)
        }
    }

    /// The outline's layers were rebuilt: hand them the place again.
    func replace() {
        guard active else { return }
        place(hit?.frame, always: true)
    }

    /// Follow at the screen's own rate for at least this long. Called on a mouse press, on an app or
    /// Space switch, and when the slow look notices a change. `eager` also re-checks which window is
    /// in front more often for a moment (a click may be bringing another one forward).
    func track(for seconds: Double, eager: Bool = false) {
        guard active else { return }
        let now = CACurrentMediaTime()
        trackUntil = max(trackUntil, now + seconds)
        if eager { eagerUntil = now + 0.3 }
        guard link == nil else { return }
        slow?.invalidate(); slow = nil
        frames = 0                      // the first refresh re-checks which window is in front
        guard let l = (NSScreen.main ?? NSScreen.screens.first)?.displayLink(target: self, selector: #selector(frame(_:))) else {
            startSlow()
            return
        }
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    private func startSlow() {
        guard active, link == nil, slow == nil else { return }
        let t = Timer(timeInterval: WindowFollower.lookInterval, repeats: true) { [weak self] _ in self?.look() }
        t.tolerance = WindowFollower.lookInterval * 0.2
        RunLoop.main.add(t, forMode: .common)
        slow = t
    }

    private func place(_ rect: CGRect?, always: Bool = false) {
        guard always || rect != shown else { return }
        shown = rect
        onPlace?(rect)
    }

    private func setMoving(_ on: Bool) {
        guard on != moving else { return }
        moving = on
        onMoving?(on)
    }

    /// The slow look while nothing is moving: ten times a second while the Mac is in use. When nobody
    /// has touched it for two seconds, four looks out of five only ask "any input since?" (which costs
    /// next to nothing) and the window list is read twice a second.
    private func look() {
        if buttonDown { track(for: 0.3, eager: true); return }
        looks += 1
        if looks % 5 != 0, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: WindowFollower.anyInput) > 2 { return }
        let found = FrontWindow.find()
        guard found != hit else { return }
        hit = found
        lastChange = CACurrentMediaTime()
        place(found?.frame)
        track(for: 0.5)              // it may be on its way somewhere: follow closely for a moment
    }

    /// Once per screen refresh while a window is moving, or may be about to.
    @objc private func frame(_ sender: CADisplayLink) {
        let now = CACurrentMediaTime()
        frames += 1
        let down = buttonDown
        // A button held with nothing moving (selecting text, a long press): look four times less often.
        if down, now - lastChange > 1, frames % 4 != 0 { return }

        // Which window is in front is re-checked every sixth refresh (every second one just after a
        // press or a switch); in between, only the place of the window being followed is read.
        var found: FrontWindow.Hit?
        if frames % (now < eagerUntil ? 2 : 6) == 1 || hit == nil {
            found = FrontWindow.find()
        } else if let id = hit?.id {
            if let r = FrontWindow.frame(of: id) { found = FrontWindow.Hit(id: id, frame: r) } else { found = FrontWindow.find() }
        }
        let last = hit
        hit = found
        let period = max(sender.targetTimestamp - sender.timestamp, 1.0 / 240)
        if found != last {
            var target = found?.frame
            let sinceLast = now - lastChange
            if leads, down, sinceLast < 0.1, let f = found, let p = last, p.id == f.id {
                // One refresh further along the way it is going. A window whose steps arrive less often
                // than the screen refreshes gets a proportionally shorter lead.
                target = WindowFollower.lead(from: p.frame, to: f.frame, by: min(1, period / max(sinceLast, period)))
            }
            lastChange = now
            place(target)
            if let f = found, let p = last, p.id == f.id { setMoving(true) }
        } else {
            // One refresh without a step is normal in the middle of a drag (the mouse and the screen do
            // not tick together): the led place is kept, because jumping back and forth would shake.
            // After that the window has stopped: settle exactly on it.
            if !(leads && down && now - lastChange < period * 1.6) { place(found?.frame) }
            if now - lastChange > 0.12 { setMoving(false) }
        }

        if !down, now > trackUntil, now - lastChange > 0.5 {
            stopLink()
            setMoving(false)
            startSlow()
        }
    }

    /// `k` steps further along the way the window just went (1 = a whole step). Big jumps (a snap to
    /// the screen edge, a zoom) are not carried on: only steps a drag can make. Whole points, so the
    /// thin line stays sharp.
    static func lead(from a: CGRect, to b: CGRect, by k: Double = 1) -> CGRect {
        let dx = b.minX - a.minX, dy = b.minY - a.minY, dw = b.width - a.width, dh = b.height - a.height
        guard abs(dx) < 160, abs(dy) < 160, abs(dw) < 160, abs(dh) < 160 else { return b }
        return CGRect(x: b.minX + (dx * k).rounded(), y: b.minY + (dy * k).rounded(),
                      width: max(b.width + (dw * k).rounded(), 1), height: max(b.height + (dh * k).rounded(), 1))
    }
}

// The outline check (Probe.swift) stands in for a held mouse button and a press through these two.
extension BorderProbe {
    static func drag(_ on: Bool) { FXEngine.shared.follower.pretendDragging = on }
    static func press() { FXEngine.shared.follower.track(for: 0.35, eager: true) }
}
