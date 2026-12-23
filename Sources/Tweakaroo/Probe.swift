import AppKit
import QuartzCore
import SwiftUI

// Measuring tools for the checks (never used in normal running).
//   --border-test   how closely the outline keeps up with a moving window
//   --soak <secs>   processor time and memory while idle, with features on, and after they are off again

/// How closely the outline keeps up with a moving window.
///
/// A small, nearly see-through window (it takes no clicks and no focus) slides along the bottom of the
/// main screen for about seven seconds. The outline itself is built in an invisible overlay. The
/// window's place is a known function of time, and the outline's place is noted every millisecond, so
/// for every screen refresh we know how far behind (or ahead) the outline was drawn.
enum BorderProbe {
    private struct Phase {
        let name: String
        let seconds: Double
        /// Points per second: x, width.
        let vx: Double, vw: Double
        /// Mouse button held (a drag) or not (a window moved by its app or the keyboard).
        let drag: Bool
    }
    private struct Change { let t: Double; let x: Double; let w: Double }

    @MainActor static func run() {
        var fx = FX(); fx.border.on = true; fx.border.width = 4
        fx.perf = Perf.preset(.medium)
        FXEngine.shared.hidden = true
        FXEngine.shared.start(fx)

        let vis = NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let home = CGRect(x: vis.minX + 60, y: vis.minY + 40, width: 240, height: 140)
        let w = NSWindow(contentRect: home, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.backgroundColor = .gray
        w.alphaValue = 0.08
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.transient, .ignoresCycle]
        w.orderFrontRegardless()
        let id = CGWindowID(w.windowNumber)

        let phases = [
            Phase(name: "rest", seconds: 0.9, vx: 0, vw: 0, drag: false),
            Phase(name: "moved by an app, fast", seconds: 0.7, vx: 900, vw: 0, drag: false),
            Phase(name: "stop", seconds: 0.5, vx: 0, vw: 0, drag: false),
            Phase(name: "press", seconds: 0.12, vx: 0, vw: 0, drag: true),
            Phase(name: "drag, fast", seconds: 0.7, vx: -900, vw: 0, drag: true),
            Phase(name: "stop while held", seconds: 0.4, vx: 0, vw: 0, drag: true),
            Phase(name: "drag, slow", seconds: 0.7, vx: 150, vw: 0, drag: true),
            Phase(name: "release", seconds: 0.4, vx: 0, vw: 0, drag: false),
            Phase(name: "press", seconds: 0.12, vx: 0, vw: 0, drag: true),
            Phase(name: "resize, fast", seconds: 0.6, vx: 0, vw: 600, drag: true),
            Phase(name: "release", seconds: 0.4, vx: 0, vw: 0, drag: false)
        ]

        var index = -1
        var phaseStart = 0.0
        var origin = (x: Double(home.minX), w: Double(home.width))
        var changes: [Change] = []
        var vsyncs: [Double] = []
        var last: CGRect?
        var disturbed = false
        var report: [String] = []
        let redrawsAtStart = FXEngine.shared.borderRedraws

        final class Beat: NSObject {
            var on: ((Double) -> Void)?
            @objc func tick(_ l: CADisplayLink) { on?(l.targetTimestamp) }
        }
        let beat = Beat()
        beat.on = { vsyncs.append($0) }
        let link = (NSScreen.screens.first)?.displayLink(target: beat, selector: #selector(Beat.tick(_:)))
        link?.add(to: .main, forMode: .common)

        func place(at t: Double) -> (x: Double, w: Double) {
            guard index >= 0, index < phases.count else { return origin }
            let p = phases[index]
            let dt = min(max(t - phaseStart, 0), p.seconds)
            return ((origin.x + p.vx * dt).rounded(), (origin.w + p.vw * dt).rounded())
        }

        func finishPhase(_ end: Double) {
            guard index >= 0 else { return }
            let p = phases[index]
            let from = phaseStart, to = end
            let startPlace = origin
            let endPlace = place(at: to)
            let mine = changes.filter { $0.t >= from && $0.t < to }
            if p.vx != 0 || p.vw != 0 {
                let v = p.vx != 0 ? p.vx : p.vw
                func shown(_ c: Change) -> Double { p.vx != 0 ? c.x : c.w }
                func truth(_ t: Double) -> Double { (p.vx != 0 ? startPlace.x : startPlace.w) + v * (t - from) }
                // First answer: from the first step of the window to the first step of the outline.
                let first = mine.first.map { ($0.t - from) * 1000 }
                // At each screen refresh: the outline drawn is the last one handed over 2 ms or more before it.
                var lags: [Double] = []
                var repeats = 0, frames = 0
                var prevShown: Double?
                for T in vsyncs where T > from + 0.2 && T < to {
                    guard let c = changes.last(where: { $0.t <= T - 0.002 }) else { continue }
                    let gap = (truth(T) - shown(c)) * (v > 0 ? 1 : -1)      // points behind (+) or ahead (-)
                    lags.append(gap)
                    frames += 1
                    if let prevShown, prevShown == shown(c) { repeats += 1 }
                    prevShown = shown(c)
                }
                let n = Double(max(lags.count, 1))
                let mean = lags.reduce(0, +) / n
                let worst = lags.map { abs($0) }.max() ?? 0
                var shake = 0.0
                if lags.count > 1 { for i in 1..<lags.count { shake += abs(lags[i] - lags[i - 1]) }; shake /= Double(lags.count - 1) }
                let step = abs(v) / 60
                report.append(String(format: "%@ (%.0f pt/s, %.1f pt a refresh): first answer %@ ms; behind by %.1f pt on average (%.1f ms), worst %.1f pt; shake %.1f pt a refresh; %d of %d refreshes without a new place",
                                     p.name, abs(v), step, first.map { String(format: "%.0f", $0) } ?? "none", mean, mean / abs(v) * 1000, worst, shake, repeats, frames))
            } else if index > 0, phases[index - 1].vx != 0 || phases[index - 1].vw != 0 {
                // After a stop: how long until the outline sits exactly on the window, and how far past it went.
                let prev = phases[index - 1]
                let target = prev.vx != 0 ? endPlace.x : endPlace.w
                func shown(_ c: Change) -> Double { prev.vx != 0 ? c.x : c.w }
                let dir = (prev.vx != 0 ? prev.vx : prev.vw) > 0 ? 1.0 : -1.0
                let before = changes.last(where: { $0.t < from })
                let all = (before.map { [$0] } ?? []) + mine
                let over = all.map { (shown($0) - target) * dir }.max() ?? 0
                let settled = all.last.map { shown($0) == target } ?? false
                let at = all.last(where: { shown($0) != target }).flatMap { c in all.first(where: { $0.t > c.t }) }.map { ($0.t - from) * 1000 }
                report.append(String(format: "  after it stops: exactly on the window %@, went past by %.1f pt",
                                     settled ? (at.map { String(format: "after %.0f ms", max($0, 0)) } ?? "at once") : "NOT within \(Int(p.seconds * 1000)) ms", max(over, 0)))
            }
            origin = endPlace
        }

        let t0 = CACurrentMediaTime()
        var boundary = t0
        func advance(_ now: Double) {
            while index < phases.count, now >= boundary {
                finishPhase(boundary)
                index += 1
                phaseStart = boundary
                guard index < phases.count else { return }
                boundary += phases[index].seconds
                let p = phases[index]
                BorderProbe.drag(p.drag)
                if p.name == "press" { BorderProbe.press() }
            }
        }

        let timer = Timer(timeInterval: 0.001, repeats: true) { timer in
            let now = CACurrentMediaTime()
            advance(now)
            if index >= phases.count {
                timer.invalidate()
                link?.invalidate()
                BorderProbe.drag(false)
                let redraws = FXEngine.shared.borderRedraws - redrawsAtStart
                w.close()
                print("outline against a moving window (\(vsyncs.count) screen refreshes, \(changes.count) outline moves, line re-made \(redraws) times)")
                report.forEach { print($0) }
                if disturbed { print("NOTE: another window came to the front during the run; run it again for clean numbers") }
                costs()
                exit(0)
            }
            let at = place(at: now)
            let f = CGRect(x: at.x, y: Double(home.minY), width: at.w, height: Double(home.height))
            if w.frame != f { w.setFrame(f, display: false) }
            let b = FXEngine.shared.borderOnMainScreen
            if b != last {
                last = b
                if let b { changes.append(Change(t: now, x: Double(b.minX), w: Double(b.width))) }
            }
            if Int((now - t0) * 1000) % 250 == 0, let front = FrontWindow.find(), front.id != id { disturbed = true }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// What one look costs on this Mac right now.
    private static func costs() {
        func time(_ n: Int, _ work: () -> Void) -> Double {
            let a = CACurrentMediaTime()
            for _ in 0..<n { work() }
            return (CACurrentMediaTime() - a) / Double(n) * 1e6
        }
        let count = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]])?.count ?? 0
        let whole = time(200) { _ = FrontWindow.find() }
        var one = 0.0
        if let hit = FrontWindow.find() { one = time(200) { _ = FrontWindow.frame(of: hit.id) } }
        let idle = time(2000) { _ = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }
        print(String(format: "cost of one look: whole window list (%d windows) %.0f µs; one window %.0f µs; \"any input since?\" %.2f µs", count, whole, one, idle))
    }
}

/// Processor time and memory in three states, in invisible windows: idle (nothing on), with features
/// on, and after they have been switched off again. Nothing is read from or written to saved settings.
enum Soak {
    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6 + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
    }

    @MainActor static func run(seconds: Double) {
        let engine = FXEngine.shared
        engine.hidden = true
        let state = AppState.shared
        engine.start(state.fx)
        let store = WidgetStore.shared
        store.start()
        var window: NSWindow?

        func hideWidgets() { NSApp.windows.compactMap { $0 as? WidgetWindow }.forEach { $0.alphaValue = 0 } }

        let steps: [(label: String, run: () -> Void)] = [
            ("idle, nothing on", {}),
            ("features on", {
                var fx = FX()
                fx.border.on = true
                fx.trail.style = .comet
                fx.click.style = .ripple
                fx.edge.style = .theme
                fx.shell.bar = .status
                state.fx = fx
                for kind in [WidgetKind.digitalClock, .cpu, .memory, .notes, .calendar] { store.add(kind, .small) }
                hideWidgets()
                DispatchQueue.main.async { hideWidgets() }
                let host = NSHostingView(rootView: PanelView().environmentObject(state).environmentObject(TweakStore.shared))
                host.frame = NSRect(x: 0, y: 0, width: 1000, height: 700)
                let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentView = host
                host.layoutSubtreeIfNeeded()
                window = w
            }),
            ("off after use", {
                state.fx = FX()
                store.removeAll()
                window?.contentView = nil; window?.close(); window = nil
            })
        ]
        var index = 0
        func next() {
            guard index < steps.count else {
                print("soak done")
                exit(0)
            }
            let step = steps[index]
            index += 1
            step.run()
            // Four seconds to settle (widgets step back from the front after 3.5 s), then the measured stretch.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                hideWidgets()
                let before = cpuSeconds()
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                    let used = cpuSeconds() - before
                    print(step.label.padding(toLength: 18, withPad: " ", startingAt: 0)
                          + String(format: "%7.0f ms of processor in %.0f s (%.2f%%)  %6.1f MB", used * 1000, seconds, used / seconds * 100, DevTools.footprint()))
                    next()
                }
            }
        }
        DispatchQueue.main.async { next() }
    }
}
