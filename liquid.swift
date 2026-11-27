import Cocoa

// MARK: constants
let outlineN = 384                 // points per outline (multiple of 4)
let blobD: CGFloat = 44            // resting blob diameter
let liquidMargin: CGFloat = 44     // transparent room around the shape (overshoot, stretch, shadow)
let paneRadius: CGFloat = 16
let minPane = CGSize(width: 240, height: 140)

// MARK: geometry

/// Rounded-rect outline sampled so the four corner midpoints land on indices 0, N/4, N/2, 3N/4
/// (matching the blob's 45°/135°/225°/315° directions). Counter-clockwise, y-up.
func rectOutline(_ r: CGRect, radius: CGFloat = paneRadius) -> [CGPoint] {
    let q = outlineN / 4, cr = max(0.5, min(radius, r.width / 2, r.height / 2))
    let C = [CGPoint(x: r.maxX - cr, y: r.maxY - cr), CGPoint(x: r.minX + cr, y: r.maxY - cr),
             CGPoint(x: r.minX + cr, y: r.minY + cr), CGPoint(x: r.maxX - cr, y: r.minY + cr)]
    let arc = CGFloat.pi * cr / 4
    var pts: [CGPoint] = []; pts.reserveCapacity(outlineN)
    for k in 0..<4 {
        let c0 = C[k], c1 = C[(k + 1) % 4]
        let a0 = CGFloat.pi / 4 + CGFloat(k) * .pi / 2
        let edge = hypot(c1.x - c0.x, c1.y - c0.y), L = 2 * arc + edge
        for j in 0..<q {
            let s = CGFloat(j) / CGFloat(q) * L
            if s < arc {
                let a = a0 + s / cr
                pts.append(CGPoint(x: c0.x + cr * cos(a), y: c0.y + cr * sin(a)))
            } else if s < arc + edge {
                let a = a0 + .pi / 4, t = (s - arc) / max(edge, 1e-6)
                pts.append(CGPoint(x: c0.x + (c1.x - c0.x) * t + cr * cos(a), y: c0.y + (c1.y - c0.y) * t + cr * sin(a)))
            } else {
                let a = a0 + .pi / 4 + (s - arc - edge) / cr
                pts.append(CGPoint(x: c1.x + cr * cos(a), y: c1.y + cr * sin(a)))
            }
        }
    }
    return pts
}

struct BlobState {
    var jiggleT = -100.0, jiggleAxis = 0.0, jiggleAmp = 0.0
    var squish = 0.0, squishTarget = 0.0
    var vel = CGVector.zero
}

/// Radius of the living blob at angle φ, time t. A sum of slow, incommensurate waves never visibly repeats.
func blobRadius(_ φ: Double, _ t: Double, _ s: BlobState, base R: Double = Double(blobD / 2)) -> Double {
    let τ = 2 * Double.pi
    var f = 0.024 * sin(τ * t / 3.7)                                          // breathing
    f += 0.018 * cos(φ - τ * t / 8.3)                                         // slow drift of mass
    let tug = pow(max(0, sin(τ * t / 13.0 + 0.7)), 8) * 0.11                 // an occasional long pull
    let ax2 = 0.9 * sin(τ * t / 23) + τ * t / 31
    f += (0.05 + 0.025 * sin(τ * t / 5.3 + 1) + tug) * cos(2 * (φ - ax2))     // stretch along a wandering axis
    f += (0.028 + 0.012 * sin(τ * t / 4.1 + 2)) * cos(3 * φ - τ * t / 9.5)
    f += (0.014 + 0.008 * sin(τ * t / 3.3)) * cos(4 * φ + τ * t / 7.3 + 1.3)
    f += 0.007 * cos(5 * φ - τ * t / 5.9 + 0.4)
    let dj = t - s.jiggleT                                                    // wobble after landing / release
    if dj > 0 && dj < 3 { f += s.jiggleAmp * exp(-dj * 4.2) * sin(τ * dj / 0.34) * cos(2 * (φ - s.jiggleAxis)) }
    f -= 0.08 * s.squish                                                      // pressed
    return R * (1 + f)
}

/// `lag` is where the blob's mass sits relative to the held point: the side facing away from the motion
/// is pulled out by it (a teardrop), the body thins to conserve volume, the leading side stays put.
func blobOutline(center c: CGPoint, t: Double, s: BlobState, base R: Double = Double(blobD / 2), lag: CGVector = .zero) -> [CGPoint] {
    let L = hypot(lag.dx, lag.dy)
    let ux = L > 0.01 ? Double(lag.dx / L) : 0, uy = L > 0.01 ? Double(lag.dy / L) : 0
    let thin = 1 / sqrt(1 + Double(L) / (2.2 * R))
    return (0..<outlineN).map { i in
        let φ = Double.pi / 4 + 2 * Double.pi * Double(i) / Double(outlineN)
        let r = blobRadius(φ, t, s, base: R)
        var vx = r * cos(φ), vy = r * sin(φ)
        if L > 0.01 {
            let par = vx * ux + vy * uy
            let px = vx - par * ux, py = vy - par * uy
            vx = par * ux + px * thin; vy = par * uy + py * thin
            let w = pow((cos(φ) * ux + sin(φ) * uy + 1) / 2, 2.2)
            vx += Double(lag.dx) * w; vy += Double(lag.dy) * w
        }
        return CGPoint(x: c.x + CGFloat(vx), y: c.y + CGFloat(vy))
    }
}

/// Closed centripetal Catmull-Rom spline through the points (no cusps, no self-loops).
func smoothPath(_ p: [CGPoint]) -> CGPath {
    let n = p.count, path = CGMutablePath()
    path.move(to: p[0])
    for i in 0..<n {
        let p0 = p[(i - 1 + n) % n], p1 = p[i], p2 = p[(i + 1) % n], p3 = p[(i + 2) % n]
        let d1 = max(sqrt(hypot(p1.x - p0.x, p1.y - p0.y)), 1e-4)
        let d2 = max(sqrt(hypot(p2.x - p1.x, p2.y - p1.y)), 1e-4)
        let d3 = max(sqrt(hypot(p3.x - p2.x, p3.y - p2.y)), 1e-4)
        let a = 2 * d1 * d1 + 3 * d1 * d2 + d2 * d2, an = 3 * d1 * (d1 + d2)
        let b = 2 * d3 * d3 + 3 * d3 * d2 + d2 * d2, bn = 3 * d3 * (d3 + d2)
        let c1 = CGPoint(x: (d1 * d1 * p2.x - d2 * d2 * p0.x + a * p1.x) / an, y: (d1 * d1 * p2.y - d2 * d2 * p0.y + a * p1.y) / an)
        let c2 = CGPoint(x: (d3 * d3 * p1.x - d2 * d2 * p3.x + b * p2.x) / bn, y: (d3 * d3 * p1.y - d2 * d2 * p3.y + b * p2.y) / bn)
        path.addCurve(to: p2, control1: c1, control2: c2)
    }
    path.closeSubpath()
    return path
}

func spring(_ t: Double, zeta: Double, omega: Double) -> Double {
    if t <= 0 { return 0 }
    let wd = omega * sqrt(1 - zeta * zeta)
    return 1 - exp(-zeta * omega * t) * (cos(wd * t) + zeta * omega / wd * sin(wd * t))
}

func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t)
}

// MARK: soft body

/// The blob as a ring of point masses riding on its living outline. Each node holds a displacement from
/// its rest spot; nodes near the grab point are held stiffly to the cursor, the rest follow by inertia,
/// neighbours pull on each other (surface tension) and the enclosed area is kept (volume).
struct SoftBody {
    static let n = outlineN / 4
    var d = [CGVector](repeating: .zero, count: n), v = [CGVector](repeating: .zero, count: n)
    var grabAngle: Double? = nil

    mutating func reset() { d = .init(repeating: .zero, count: Self.n); v = .init(repeating: .zero, count: Self.n); grabAngle = nil }

    /// `shift`: how far the frame (held point) moved this tick; nodes keep their world position, so they lag.
    mutating func step(dt: Double, shift: CGVector, rest: [CGPoint], center: CGPoint) {
        let n = Self.n
        for j in 0..<n { d[j].dx -= shift.dx; d[j].dy -= shift.dy }
        // rest area for volume preservation
        func area(_ p: (Int) -> CGPoint) -> Double {
            var a = 0.0
            for j in 0..<n { let p0 = p(j), p1 = p((j + 1) % n); a += Double(p0.x * p1.y - p1.x * p0.y) }
            return a / 2
        }
        let a0 = area { rest[$0 * 4] }
        let kBase = 55.0, kGrab = 1100.0, kNeighbor = 420.0, kPressure = 2600.0, sigma = 0.55
        var k = [Double](repeating: kBase, count: n)
        if let g = grabAngle {
            for j in 0..<n {
                let φ = Double.pi / 4 + 2 * Double.pi * Double(j) / Double(n)
                var dd = abs(φ - g).truncatingRemainder(dividingBy: 2 * .pi); if dd > .pi { dd = 2 * .pi - dd }
                k[j] += kGrab * exp(-dd * dd / (2 * sigma * sigma))
            }
        }
        let steps = 8, h = dt / Double(steps)
        for _ in 0..<steps {
            let pos = (0..<n).map { CGPoint(x: rest[$0 * 4].x + d[$0].dx, y: rest[$0 * 4].y + d[$0].dy) }
            let a = area { pos[$0] }
            let pressure = kPressure * (a0 - a) / max(a0, 1)
            for j in 0..<n {
                let jp = (j + 1) % n, jm = (j - 1 + n) % n
                // outward normal from neighbours (counter-clockwise outline)
                let tx = pos[jp].x - pos[jm].x, ty = pos[jp].y - pos[jm].y, tl = max(hypot(tx, ty), 1e-6)
                let nx = Double(ty / tl), ny = Double(-tx / tl)
                let damp = 2 * 0.42 * sqrt(k[j])
                var ax = -k[j] * Double(d[j].dx) - damp * Double(v[j].dx)
                var ay = -k[j] * Double(d[j].dy) - damp * Double(v[j].dy)
                ax += kNeighbor * Double(d[jm].dx + d[jp].dx - 2 * d[j].dx)
                ay += kNeighbor * Double(d[jm].dy + d[jp].dy - 2 * d[j].dy)
                ax += pressure * nx; ay += pressure * ny
                v[j].dx += CGFloat(ax * h); v[j].dy += CGFloat(ay * h)
            }
            for j in 0..<n {
                d[j].dx += v[j].dx * CGFloat(h); d[j].dy += v[j].dy * CGFloat(h)
                let m = hypot(d[j].dx, d[j].dy), cap: CGFloat = 40      // never tear: soft limit on stretch
                if m > cap { let s = cap * tanh(m / cap) / m; d[j].dx *= s; d[j].dy *= s }
            }
            // keep only broad, smooth deformations: no ripples, the drop stays round
            d = Self.lowPass(d); v = Self.lowPass(v)
        }
    }

    static let harmonics = 4
    static let basis: [(c: [Double], s: [Double])] = (0...harmonics).map { m in
        let φ = (0..<n).map { Double.pi / 4 + 2 * Double.pi * Double($0) / Double(n) }
        return (φ.map { cos(Double(m) * $0) }, φ.map { sin(Double(m) * $0) })
    }

    /// Projects a field onto the first few Fourier harmonics around the ring.
    static func lowPass(_ f: [CGVector]) -> [CGVector] {
        var out = [CGVector](repeating: .zero, count: n)
        for m in 0...harmonics {
            let (cb, sb) = basis[m], w = m == 0 ? 1.0 / Double(n) : 2.0 / Double(n)
            var cx = 0.0, cy = 0.0, sx = 0.0, sy = 0.0
            for j in 0..<n {
                cx += Double(f[j].dx) * cb[j]; cy += Double(f[j].dy) * cb[j]
                sx += Double(f[j].dx) * sb[j]; sy += Double(f[j].dy) * sb[j]
            }
            cx *= w; cy *= w; sx *= w; sy *= w
            for j in 0..<n {
                out[j].dx += CGFloat(cx * cb[j] + sx * sb[j]); out[j].dy += CGFloat(cy * cb[j] + sy * sb[j])
            }
        }
        return out
    }

    /// Displacement for any of the `outlineN` outline points (linear between nodes; the spline smooths it).
    func displacement(_ i: Int) -> CGVector {
        let n = Self.n, j = i / 4, t = CGFloat(i % 4) / 4
        let p0 = d[(j - 1 + n) % n], p1 = d[j], p2 = d[(j + 1) % n], p3 = d[(j + 2) % n]
        func cr(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ e: CGFloat) -> CGFloat {
            0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - e) * t * t + (3 * b - a - 3 * c + e) * t * t * t)
        }
        return CGVector(dx: cr(p0.dx, p1.dx, p2.dx, p3.dx), dy: cr(p0.dy, p1.dy, p2.dy, p3.dy))
    }
}

// MARK: views

final class Stage: NSView {
    weak var liquid: Liquid?
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard let l = liquid else { return super.hitTest(p) }
        let lp = convert(p, from: superview)
        if l.resizeZone(lp) != nil { return self }
        if !l.contains(lp) { return nil }
        if l.collapsed || l.morph != nil { return self }
        return super.hitTest(p)
    }
    override func mouseDown(with e: NSEvent) { liquid?.mouseDown(e) }
    override func mouseDragged(with e: NSEvent) { liquid?.mouseDragged(e) }
    override func mouseUp(with e: NSEvent) { liquid?.mouseUp(e) }
    override func mouseMoved(with e: NSEvent) { liquid?.hover(convert(e.locationInWindow, from: nil)) }
    override func mouseExited(with e: NSEvent) { liquid?.hover(nil) }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
}

/// Never the click target itself, but lets clicks reach its subviews.
final class PassiveView: NSView {
    override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v === self ? nil : v }
}

struct Zone: OptionSet { let rawValue: Int
    static let left = Zone(rawValue: 1), right = Zone(rawValue: 2), top = Zone(rawValue: 4), bottom = Zone(rawValue: 8) }

struct Morph {
    let expanding: Bool, start: Double
    let rect: [CGPoint], delays: [Double]
    let paneLocal: CGRect, blobCenter: CGPoint
    let end: Double, finalPane: CGRect          // finalPane in screen coords (expand only)
}

// MARK: controller

final class Liquid: NSObject {
    let panel: NSPanel, stage = Stage(), pane = NSView()
    private let shadowView = PassiveView(), shapeHost = PassiveView(), shadeView = PassiveView()
    private var glass: NSView!
    private let maskLayer = CAShapeLayer(), shadowMask = CAShapeLayer()
    // 3D lighting for the liquid state (all fade to zero as it solidifies into the pane)
    private let vignette = CAGradientLayer(), specular = CAGradientLayer(), hotspot = CAGradientLayer()
    private let caustic = CAGradientLayer(), rim = CAGradientLayer(), rimStroke = CAShapeLayer(), rimSoft = CAShapeLayer()
    private(set) var path: CGPath = CGMutablePath()
    var anchor: CGPoint            // screen top-right of pane == top-right of blob
    var paneSize: CGSize
    private(set) var collapsed: Bool
    private(set) var morph: Morph?
    private var blob = BlobState()
    private var link: CADisplayLink?
    private var lastTick = 0.0, lastOrigin = CGPoint.zero
    private var press: (mouse: CGPoint, origin: CGPoint, moved: Bool)?
    private var resize: (zone: Zone, mouse: CGPoint, rect: CGRect)?
    private var cursorSet = false
    private var body = SoftBody()
    var onExpanded: (() -> Void)?, onCollapse: (() -> Void)?

    init(panel: NSPanel, anchor: CGPoint, paneSize: CGSize, collapsed: Bool) {
        self.panel = panel; self.anchor = anchor; self.paneSize = paneSize; self.collapsed = collapsed
        super.init()
        panel.setFrame(paneScreen.insetBy(dx: -liquidMargin, dy: -liquidMargin), display: false)
        stage.liquid = self
        stage.wantsLayer = true
        panel.contentView = stage

        shadowView.wantsLayer = true
        shadowView.layer?.shadowColor = NSColor.black.cgColor
        shadowView.layer?.shadowOpacity = 0.28
        shadowView.layer?.shadowRadius = 14
        shadowView.layer?.shadowOffset = CGSize(width: 0, height: -5)
        shadowMask.fillRule = .evenOdd
        shadowView.layer?.mask = shadowMask
        shadowView.frame = stage.bounds; shadowView.autoresizingMask = [.width, .height]
        stage.addSubview(shadowView)

        shapeHost.wantsLayer = true
        shapeHost.layer?.mask = maskLayer
        shapeHost.frame = stage.bounds; shapeHost.autoresizingMask = [.width, .height]
        stage.addSubview(shapeHost)

        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView(); g.style = .regular; g.cornerRadius = 0; glass = g
        } else {
            let v = NSVisualEffectView(); v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active; glass = v
        }
        shapeHost.addSubview(glass)

        let shade = CALayer()
        shadeView.layer = shade; shadeView.wantsLayer = true
        shadeView.frame = stage.bounds; shadeView.autoresizingMask = [.width, .height]
        func radial(_ g: CAGradientLayer, _ colors: [NSColor], _ locs: [NSNumber]? = nil) {
            g.type = .radial; g.colors = colors.map(\.cgColor); g.locations = locs
            g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1)
            shade.addSublayer(g)
        }
        radial(vignette, [NSColor(white: 0, alpha: 0), NSColor(white: 0, alpha: 0), NSColor(white: 0, alpha: 0.20)], [0, 0.5, 1])
        radial(caustic, [NSColor(white: 1, alpha: 0.16), NSColor(white: 1, alpha: 0)])
        radial(specular, [NSColor(white: 1, alpha: 0.30), NSColor(white: 1, alpha: 0.07), NSColor(white: 1, alpha: 0)], [0, 0.55, 1])
        radial(hotspot, [NSColor(white: 1, alpha: 0.65), NSColor(white: 1, alpha: 0)])
        // fresnel rim: bright at the top, dimmer at the bottom, only inside the silhouette
        rim.colors = [NSColor(white: 1, alpha: 0.06).cgColor, NSColor(white: 1, alpha: 0.34).cgColor]
        rim.startPoint = CGPoint(x: 0.6, y: 0); rim.endPoint = CGPoint(x: 0.4, y: 1)
        let rimMask = CALayer()
        for (l, w, a) in [(rimSoft, 7.0, 0.24), (rimStroke, 1.8, 1.0)] {
            l.fillColor = nil; l.strokeColor = NSColor(white: 1, alpha: a).cgColor; l.lineWidth = w
            rimMask.addSublayer(l)
        }
        rim.mask = rimMask
        shade.addSublayer(rim)
        shapeHost.addSubview(shadeView)

        pane.frame = paneRest
        shapeHost.addSubview(pane)

        if collapsed { pane.isHidden = true; pane.alphaValue = 0 }
        layoutRest()

        link = stage.displayLink(target: self, selector: #selector(tick(_:)))
        link?.add(to: .main, forMode: .common)
        setRate(idle: true)

        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in self?.updatePassThrough() }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] e in self?.updatePassThrough(); return e }
        panel.acceptsMouseMovedEvents = true
        render(CACurrentMediaTime())
        updatePassThrough()
    }

    // MARK: frames
    var paneScreen: CGRect { CGRect(x: anchor.x - paneSize.width, y: anchor.y - paneSize.height, width: paneSize.width, height: paneSize.height) }
    var paneRest: CGRect { CGRect(origin: CGPoint(x: liquidMargin, y: liquidMargin), size: paneSize) }
    var blobRestCenter: CGPoint { CGPoint(x: paneRest.maxX - blobD / 2, y: paneRest.maxY - blobD / 2) }

    private func layoutRest() {
        if collapsed {
            let c = blobRestCenter, h: CGFloat = 46
            glass.frame = CGRect(x: c.x - h, y: c.y - h, width: 2 * h, height: 2 * h)
        } else {
            glass.frame = stage.bounds
            pane.frame = paneRest
        }
    }

    private func setWindow(_ f: CGRect) {
        panel.setFrame(f, display: false)
        stage.frame = CGRect(origin: .zero, size: f.size)
    }

    // MARK: expand / collapse
    func expand() {
        guard collapsed, morph == nil else { return }
        if grabCursor { NSCursor.arrow.set(); grabCursor = false }
        let now = CACurrentMediaTime()
        var target = paneScreen
        if let vf = (screen(for: anchor) ?? NSScreen.main)?.visibleFrame {
            target.origin.x = min(max(target.minX, vf.minX), vf.maxX - target.width)
            target.origin.y = min(max(target.minY, vf.minY), vf.maxY - target.height)
        }
        let blobBox = CGRect(x: anchor.x - blobD, y: anchor.y - blobD, width: blobD, height: blobD)
        let need = target.union(blobBox).insetBy(dx: -liquidMargin, dy: -liquidMargin)
        let blobCenterScreen = CGPoint(x: anchor.x - blobD / 2, y: anchor.y - blobD / 2)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if need != panel.frame { setWindow(need) }
        let o = panel.frame.origin
        let pl = target.offsetBy(dx: -o.x, dy: -o.y)
        let bc = CGPoint(x: blobCenterScreen.x - o.x, y: blobCenterScreen.y - o.y)
        glass.frame = stage.bounds
        pane.frame = pl; pane.alphaValue = 0; pane.isHidden = false
        let rect = rectOutline(pl), a = CGPoint(x: pl.maxX, y: pl.maxY)
        let d = rect.map { Double(hypot($0.x - a.x, $0.y - a.y)) }, mx = max(d.max() ?? 1, 1)
        morph = Morph(expanding: true, start: now, rect: rect, delays: d.map { 0.14 * $0 / mx },
                      paneLocal: pl, blobCenter: bc, end: 0.14 + 1.5, finalPane: target)
        collapsed = false
        render(now)
        CATransaction.commit()
        setRate(idle: false)
    }

    func collapse() {
        guard !collapsed, morph == nil else { return }
        onCollapse?()
        let now = CACurrentMediaTime()
        let pl = paneRest, bc = blobRestCenter
        let rect = rectOutline(pl), a = CGPoint(x: pl.maxX, y: pl.maxY)
        let d = rect.map { Double(hypot($0.x - a.x, $0.y - a.y)) }, mx = max(d.max() ?? 1, 1)
        blob.jiggleT = now + 0.55
        blob.jiggleAxis = atan2(Double(pl.midY - bc.y), Double(pl.midX - bc.x))
        blob.jiggleAmp = 0.10
        morph = Morph(expanding: false, start: now, rect: rect, delays: d.map { 0.10 + 0.14 * (1 - $0 / mx) },
                      paneLocal: pl, blobCenter: bc, end: 0.24 + 1.4, finalPane: paneScreen)
        collapsed = true
        setRate(idle: false)
        persist()
    }

    private func finish(_ m: Morph) {
        morph = nil
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if m.expanding {
            anchor = CGPoint(x: m.finalPane.maxX, y: m.finalPane.maxY)
            let rest = m.finalPane.insetBy(dx: -liquidMargin, dy: -liquidMargin)
            if rest != panel.frame { setWindow(rest) }
            layoutRest()
            pane.alphaValue = 1
        } else {
            pane.isHidden = true
            layoutRest()
        }
        CATransaction.commit()
        setRate(idle: true)
        persist()
        if m.expanding { onExpanded?() }
    }

    // MARK: frame loop
    private func setRate(idle: Bool) {
        guard let l = link else { return }
        if !collapsed && morph == nil { l.isPaused = true; return }
        l.isPaused = false
        l.preferredFrameRateRange = idle ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                                         : CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastTick, 1.0 / 240), 0.05); lastTick = now
        // drag velocity (smoothed) and press squish
        // the mass stays where it was in the world while the held point moves, then springs after it
        let o = panel.frame.origin
        if collapsed && morph == nil {
            let rest = blobOutline(center: blobRestCenter, t: now, s: blob)
            body.step(dt: dt, shift: CGVector(dx: o.x - lastOrigin.x, dy: o.y - lastOrigin.y), rest: rest, center: blobRestCenter)
        } else { body.reset() }
        lastOrigin = o
        blob.squish += (blob.squishTarget - blob.squish) * (1 - exp(-dt * 20))
        render(now)
        if collapsed { updatePassThrough(); updateGrabCursor() }
    }

    private func render(_ now: Double) {
        var blobness: CGFloat = collapsed ? 1 : 0
        var center = blobRestCenter
        if let m = morph {
            let τ = now - m.start
            if τ > m.end { finish(m); render(now); return }
            center = m.blobCenter
            let bp = blobOutline(center: m.blobCenter, t: now, s: blob)
            var sum = 0.0
            var pts = [CGPoint](repeating: .zero, count: outlineN)
            for i in 0..<outlineN {
                let p = m.expanding ? spring(τ - m.delays[i], zeta: 0.86, omega: 9.5)
                                    : spring(τ - m.delays[i], zeta: 0.95, omega: 8.5)
                sum += p
                let w = CGFloat(m.expanding ? p : 1 - p)       // weight on the pane outline
                pts[i] = CGPoint(x: bp[i].x + (m.rect[i].x - bp[i].x) * w, y: bp[i].y + (m.rect[i].y - bp[i].y) * w)
            }
            let avg = sum / Double(outlineN)
            blobness = CGFloat(m.expanding ? 1 - avg : avg)
            pane.alphaValue = m.expanding ? smoothstep(0.42, 0.78, τ) : 1 - smoothstep(0, 0.20, τ)
            path = smoothPath(pts)
        } else if collapsed {
            var pts = blobOutline(center: center, t: now, s: blob)
            for i in 0..<outlineN { let d = body.displacement(i); pts[i].x += d.dx; pts[i].y += d.dy }
            path = smoothPath(pts)
        } else {
            path = CGPath(roundedRect: paneRest, cornerWidth: paneRadius, cornerHeight: paneRadius, transform: nil)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        maskLayer.path = path
        shadowView.layer?.shadowPath = path
        let sm = CGMutablePath(); sm.addRect(stage.bounds.insetBy(dx: -40, dy: -40)); sm.addPath(path)
        shadowMask.path = sm
        let b = Float(max(0, min(1, blobness)))
        shadeView.layer?.opacity = b
        glass.alphaValue = 1 - 0.15 * CGFloat(b)        // the liquid is more see-through than the pane
        if b > 0.001 {
            let bb = path.boundingBoxOfPath, w = bb.width, h = bb.height
            func place(_ l: CALayer, _ fx: CGFloat, _ fy: CGFloat, _ fw: CGFloat, _ fh: CGFloat) {
                l.frame = CGRect(x: bb.minX + w * fx - w * fw / 2, y: bb.minY + h * fy - h * fh / 2, width: w * fw, height: h * fh)
            }
            vignette.frame = bb.insetBy(dx: -1, dy: -1)
            place(caustic, 0.64, 0.24, 0.70, 0.42)
            place(specular, 0.38, 0.72, 0.62, 0.42)
            place(hotspot, 0.31, 0.80, 0.16, 0.12)
            rim.frame = bb.insetBy(dx: -2, dy: -2)
            rim.mask?.frame = rim.bounds
            var t = CGAffineTransform(translationX: -rim.frame.minX, y: -rim.frame.minY)
            let local = path.copy(using: &t)
            rimStroke.path = local; rimSoft.path = local
        }
        CATransaction.commit()
    }

    // MARK: hit testing
    func contains(_ p: CGPoint) -> Bool { path.contains(p) }

    func resizeZone(_ p: CGPoint) -> Zone? {
        guard !collapsed, morph == nil else { return nil }
        let r = paneRest, inset: CGFloat = 5, out: CGFloat = 4, corner: CGFloat = 14
        guard p.x >= r.minX - out, p.x <= r.maxX + out, p.y >= r.minY - out, p.y <= r.maxY + out else { return nil }
        var z: Zone = []
        let nl = p.x < r.minX + inset, nr = p.x > r.maxX - inset, nb = p.y < r.minY + inset, nt = p.y > r.maxY - inset
        let cl = p.x < r.minX + corner, cr = p.x > r.maxX - corner, cb = p.y < r.minY + corner, ct = p.y > r.maxY - corner
        if nl || (cl && (nb || nt)) { z.insert(.left) }
        if nr || (cr && (nb || nt)) { z.insert(.right) }
        if nb || (cb && (nl || nr)) { z.insert(.bottom) }
        if nt || (ct && (nl || nr)) { z.insert(.top) }
        return z.isEmpty ? nil : z
    }

    func updatePassThrough() {
        if press != nil || resize != nil { if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }; return }
        let m = NSEvent.mouseLocation, o = panel.frame.origin
        let lp = CGPoint(x: m.x - o.x, y: m.y - o.y)
        let inside = contains(lp) || resizeZone(lp) != nil
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
    }

    /// Open hand over the blob, closed fist while holding/dragging it.
    private var grabCursor = false
    private func updateGrabCursor() {
        let m = NSEvent.mouseLocation, o = panel.frame.origin
        let over = press != nil || (morph == nil && contains(CGPoint(x: m.x - o.x, y: m.y - o.y)))
        if over { (press != nil ? NSCursor.closedHand : NSCursor.openHand).set(); grabCursor = true }
        else if grabCursor { NSCursor.arrow.set(); grabCursor = false }
    }

    func hover(_ p: CGPoint?) {
        if collapsed { updateGrabCursor(); return }
        if let p = p, let z = resizeZone(p) { cursor(for: z).set(); cursorSet = true }
        else if cursorSet { NSCursor.arrow.set(); cursorSet = false }
    }

    private func cursor(for z: Zone) -> NSCursor {
        if #available(macOS 15.0, *) {
            let pos: NSCursor.FrameResizePosition
            switch (z.contains(.left), z.contains(.right), z.contains(.top), z.contains(.bottom)) {
            case (true, _, true, _): pos = .topLeft
            case (true, _, _, true): pos = .bottomLeft
            case (_, true, true, _): pos = .topRight
            case (_, true, _, true): pos = .bottomRight
            case (true, _, _, _): pos = .left
            case (_, true, _, _): pos = .right
            case (_, _, true, _): pos = .top
            default: pos = .bottom
            }
            return NSCursor.frameResize(position: pos, directions: .all)
        }
        return z.contains(.left) || z.contains(.right) ? .resizeLeftRight : .resizeUpDown
    }

    // MARK: mouse
    func mouseDown(_ e: NSEvent) {
        let lp = stage.convert(e.locationInWindow, from: nil)
        if let z = resizeZone(lp) { resize = (z, NSEvent.mouseLocation, paneScreen); return }
        if collapsed && morph == nil {
            press = (NSEvent.mouseLocation, panel.frame.origin, false)
            lastOrigin = panel.frame.origin
            blob.squishTarget = 1
            NSCursor.closedHand.set()
            let c = blobRestCenter
            body.grabAngle = atan2(Double(lp.y - c.y), Double(lp.x - c.x))
        }
    }

    func mouseDragged(_ e: NSEvent) {
        let m = NSEvent.mouseLocation
        if let r = resize {
            let dx = m.x - r.mouse.x, dy = m.y - r.mouse.y, s = r.rect
            var f = s
            if r.zone.contains(.left) { let x = min(s.minX + dx, s.maxX - minPane.width); f.origin.x = x; f.size.width = s.maxX - x }
            if r.zone.contains(.right) { f.size.width = max(minPane.width, s.width + dx) }
            if r.zone.contains(.bottom) { let y = min(s.minY + dy, s.maxY - minPane.height); f.origin.y = y; f.size.height = s.maxY - y }
            if r.zone.contains(.top) { f.size.height = max(minPane.height, s.height + dy) }
            anchor = CGPoint(x: f.maxX, y: f.maxY); paneSize = f.size
            CATransaction.begin(); CATransaction.setDisableActions(true)
            setWindow(f.insetBy(dx: -liquidMargin, dy: -liquidMargin))
            layoutRest()
            render(CACurrentMediaTime())
            CATransaction.commit()
            return
        }
        guard var p = press else { return }
        let dx = m.x - p.mouse.x, dy = m.y - p.mouse.y
        if !p.moved && hypot(dx, dy) > 3 { p.moved = true; blob.squishTarget = 0 }
        if p.moved { panel.setFrameOrigin(CGPoint(x: p.origin.x + dx, y: p.origin.y + dy)) }
        press = p
    }

    func mouseUp(_ e: NSEvent) {
        if resize != nil { resize = nil; persist(); return }
        guard let p = press else { return }
        press = nil
        body.grabAngle = nil
        blob.squishTarget = 0
        if p.moved {
            persist()
        } else {
            expand()
        }
    }

    /// Scripted grab for the demo: hold the blob at `angle` (radians) or let go (nil).
    func demoGrab(_ angle: Double?) { body.grabAngle = angle; blob.squishTarget = angle == nil ? 0 : 1 }

    func windowMoved() {
        guard morph == nil, resize == nil else { return }
        anchor = CGPoint(x: panel.frame.maxX - liquidMargin, y: panel.frame.maxY - liquidMargin)
        persist()
    }

    func setVisible(_ v: Bool) {
        v ? panel.orderFrontRegardless() : panel.orderOut(nil)
        link?.isPaused = !v || (!collapsed && morph == nil)
    }

    private func screen(for p: CGPoint) -> NSScreen? { NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(p) } }

    func persist() {
        ud.set(NSStringFromPoint(anchor), forKey: "anchor")
        ud.set(NSStringFromSize(paneSize), forKey: "paneSize")
        ud.set(collapsed, forKey: "collapsed")
    }
}

