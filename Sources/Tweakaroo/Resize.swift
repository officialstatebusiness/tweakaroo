import AppKit
import Combine

/// A grip in the bottom-right corner of a borderless overlay window. Drag it to resize the window;
/// the top-left corner stays put. It hides itself while the screen recorder runs, so it never shows
/// up in a recording.
final class ResizeGrip: NSView {
    /// Turns a proposed size into an allowed one (minimum size, keeping a shape).
    var constrain: (CGSize) -> CGSize = { $0 }
    /// Called once, when the drag ends, with the final size.
    var finished: (CGSize) -> Void = { _ in }

    private var startMouse = CGPoint.zero
    private var startFrame = CGRect.zero
    private var hover = false { didSet { needsDisplay = true } }
    private var observer: NSKeyValueObservation?
    private var recording: AnyCancellable?

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.minXMargin, .maxYMargin]
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        // Hide while recording: told by the recorder when it starts and stops (no timer).
        isHidden = ScreenRecorder.shared.recording
        recording = ScreenRecorder.shared.$recording.receive(on: DispatchQueue.main).sink { [weak self] on in self?.isHidden = on }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }

    override func draw(_ dirtyRect: NSRect) {
        let c = NSColor.white.withAlphaComponent(hover ? 0.95 : 0.6)
        NSColor.black.withAlphaComponent(hover ? 0.55 : 0.35).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5).fill()
        c.setStroke()
        for i in 0..<3 {
            let p = NSBezierPath()
            let o = CGFloat(i) * 4 + 5
            p.move(to: CGPoint(x: bounds.maxX - 4, y: o))
            p.line(to: CGPoint(x: bounds.maxX - o, y: 4))
            p.lineWidth = 1.5
            p.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        startMouse = NSEvent.mouseLocation
        startFrame = window?.frame ?? .zero
    }

    override func mouseDragged(with event: NSEvent) {
        guard let w = window else { return }
        let m = NSEvent.mouseLocation
        let proposed = CGSize(width: startFrame.width + (m.x - startMouse.x), height: startFrame.height - (m.y - startMouse.y))
        let size = constrain(proposed)
        w.setFrame(CGRect(x: startFrame.minX, y: startFrame.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        if let w = window { finished(w.frame.size) }
    }

    /// Adds a grip to a window's content view.
    @discardableResult
    static func attach(to window: NSWindow) -> ResizeGrip {
        let content = window.contentView!
        let g = ResizeGrip(frame: CGRect(x: content.bounds.width - 22, y: 2, width: 20, height: 20))
        content.addSubview(g)
        return g
    }
}
