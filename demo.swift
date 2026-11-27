import Cocoa

/// Scripted demo (`--sandbox <dir> --demo`): a neutral backdrop, then drag → release → expand → type → collapse.
extension AppDelegate {
    private func at(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }

    /// Programmatic drag of the blob by `delta` over `dur` seconds, held at `grab` (radians).
    private func demoDrag(_ delta: CGPoint, _ dur: Double, grab: Double) {
        let start = panel.frame.origin, t0 = CACurrentMediaTime()
        liquid.demoGrab(grab)
        Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { tm in
            let u = min(1, (CACurrentMediaTime() - t0) / dur)
            let e = u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
            self.panel.setFrameOrigin(CGPoint(x: start.x + delta.x * e, y: start.y + delta.y * e + 40 * sin(.pi * e)))
            if u > 0.85 { self.liquid.demoGrab(nil) }
            if u >= 1 { tm.invalidate(); self.liquid.windowMoved() }
        }
    }

    private func demoType(_ text: String) {
        for (i, ch) in text.enumerated() {
            at(Double(i) * 0.05) { self.textView.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
    }

    /// Over full-screen apps (the shell switches Spaces at ~9.6s and ~18.6s).
    func runFullScreenDemo() {
        panel.orderFrontRegardless()
        at(1.4) { self.demoDrag(CGPoint(x: -300, y: -170), 1.4, grab: .pi * 1.1) }
        at(3.8) { self.liquid.expand() }
        at(5.3) { self.demoType("- glass is an amorphous solid\n- ask about tempering") }
        at(8.2) { self.liquid.collapse() }
        at(11.6) { self.liquid.expand() }
        at(13.0) { self.demoType("\n- liquids flow, glass waits") }
        at(15.2) { self.liquid.collapse() }
        at(16.6) { self.demoDrag(CGPoint(x: 230, y: 120), 1.1, grab: .pi * 0.2) }
        at(21.5) { self.saveNote(); NSApp.terminate(nil) }
    }

    func runDemo() {
        let region = NSRect(x: 280, y: 330, width: 860, height: 560)   // screen points, matches the recording rect
        let back = NSWindow(contentRect: region.insetBy(dx: -40, dy: -40), styleMask: .borderless, backing: .buffered, defer: false)
        back.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
        back.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        back.contentView = Backdrop()
        back.orderFrontRegardless()
        demoBackdrop = back
        panel.orderFrontRegardless()

        let start = panel.frame.origin
        let path: (Double) -> CGPoint = { u in          // an easy S-curve to the left
            let e = u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
            return CGPoint(x: start.x - 390 * e, y: start.y - 70 * e + 46 * sin(.pi * e))
        }
        func at(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }

        at(1.6) { self.liquid.demoGrab(.pi * 0.95) }
        at(1.75) {
            let t0 = CACurrentMediaTime(), dur = 1.5
            Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { tm in
                let u = min(1, (CACurrentMediaTime() - t0) / dur)
                self.panel.setFrameOrigin(path(u))
                if u > 0.82 { self.liquid.demoGrab(nil) }
                if u >= 1 { tm.invalidate(); self.liquid.windowMoved() }
            }
        }
        at(4.6) { self.liquid.expand() }
        at(6.4) {
            let text = "- oat milk\n- coffee filters\n- lemons"
            for (i, ch) in text.enumerated() {
                at(Double(i) * 0.055) { self.textView.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
            }
        }
        at(9.6) { self.liquid.collapse() }
        at(12.5) { self.saveNote(); NSApp.terminate(nil) }
    }
}

final class Backdrop: NSView {
    override func draw(_ r: NSRect) {
        NSGradient(colors: [NSColor(srgbRed: 0.05, green: 0.055, blue: 0.07, alpha: 1),
                            NSColor(srgbRed: 0.09, green: 0.10, blue: 0.12, alpha: 1)])!.draw(in: bounds, angle: 90)
        NSGradient(colors: [NSColor(white: 1, alpha: 0.10), NSColor(white: 1, alpha: 0)])!
            .draw(fromCenter: NSPoint(x: bounds.width * 0.62, y: bounds.height * 0.7), radius: 0,
                  toCenter: NSPoint(x: bounds.width * 0.62, y: bounds.height * 0.7), radius: bounds.width * 0.5, options: [])
        var g = SystemRandomNumberGenerator()
        for _ in 0..<170 {
            let p = NSPoint(x: CGFloat.random(in: 0...bounds.width, using: &g), y: CGFloat.random(in: 0...bounds.height, using: &g))
            let s = CGFloat.random(in: 0.6...1.8, using: &g)
            NSColor(white: 1, alpha: CGFloat.random(in: 0.15...0.7, using: &g)).setFill()
            NSBezierPath(ovalIn: NSRect(x: p.x, y: p.y, width: s, height: s)).fill()
        }
        let font = NSFont.systemFont(ofSize: 54, weight: .semibold)
        ("notes that float" as NSString).draw(at: NSPoint(x: 70, y: bounds.height * 0.42),
            withAttributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: 0.16)])
    }
}
