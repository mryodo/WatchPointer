import AppKit

/// The red dot of presentation mode: a click-through window above everything, even full-screen slideshows.
/// The real cursor stays put, so slideshows that hide it keep it hidden.
final class Laser {
    private let size = 22.0
    private let panel: NSPanel
    /// Trace mode: the dot draws its path, which stays for `traceLinger` seconds after the laser is let go.
    var tracing = false
    private let traceLinger = 1.5
    private let tracePanel: NSPanel
    private let line = CAShapeLayer()
    private var path = CGMutablePath()
    private var traceScreen = CGRect.null // global top-left coordinates of the display the trace is on
    private var fading = false

    init() {
        panel = Laser.overlay(NSRect(x: 0, y: 0, width: size, height: size))
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.layer?.cornerRadius = size / 2
        dot.layer?.borderColor = NSColor.white.withAlphaComponent(0.8).cgColor
        dot.layer?.borderWidth = 2
        panel.contentView = dot

        tracePanel = Laser.overlay(.zero)
        let canvas = NSView()
        canvas.wantsLayer = true
        line.strokeColor = NSColor.systemRed.withAlphaComponent(0.75).cgColor
        line.fillColor = nil
        line.lineWidth = 6
        line.lineCap = .round
        line.lineJoin = .round
        line.shadowColor = NSColor.systemRed.cgColor
        line.shadowRadius = 6
        line.shadowOpacity = 0.6
        line.shadowOffset = .zero
        canvas.layer?.addSublayer(line)
        tracePanel.contentView = canvas
    }

    private static func overlay(_ frame: NSRect) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = .screenSaver
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        return p
    }

    /// `p` in global display coordinates (top-left origin, like CGEvent); nil hides the dot. Main thread only.
    func show(at p: CGPoint?) {
        guard let p else {
            panel.orderOut(nil)
            fadeTrace()
            return
        }
        let flip = NSScreen.screens.first?.frame.height ?? 0 // AppKit counts up from the primary screen's bottom
        panel.setFrameOrigin(NSPoint(x: p.x - size / 2, y: flip - p.y - size / 2))
        if tracing { trace(to: p) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    // ponytail: the trace stays on the display where it started; drawing onto another display is clipped.
    private func trace(to p: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if path.isEmpty || fading { // new stroke: wipe the old one and move to this display
            line.removeAllAnimations()
            fading = false
            path = CGMutablePath()
            let id = Displays.display(containing: p)
            traceScreen = CGDisplayBounds(id)
            if let screen = NSScreen.screens.first(where: { $0.displayID == id }) {
                tracePanel.setFrame(screen.frame, display: false)
            }
            tracePanel.orderFrontRegardless()
            panel.orderFrontRegardless() // dot above its trace
            path.move(to: local(p))
        } else {
            path.addLine(to: local(p))
        }
        line.path = path
    }

    /// Global top-left coordinates → the trace window's own, which count up from its bottom edge.
    private func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - traceScreen.minX, y: traceScreen.maxY - p.y) }

    /// Holds the trace a moment, then fades it out.
    private func fadeTrace() {
        guard !path.isEmpty, !fading else { return }
        fading = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.beginTime = CACurrentMediaTime() + traceLinger - 0.5
        fade.duration = 0.5
        fade.fillMode = .both
        fade.isRemovedOnCompletion = false
        line.add(fade, forKey: "fade")
        let stroke = path
        DispatchQueue.main.asyncAfter(deadline: .now() + traceLinger) { [self] in
            guard path === stroke, fading else { return } // a new stroke started meanwhile
            path = CGMutablePath()
            line.path = nil
            line.removeAllAnimations()
            tracePanel.orderOut(nil)
        }
    }
}
