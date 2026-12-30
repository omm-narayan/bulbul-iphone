import Accelerate
import SwiftUI

struct Spring {
    var x: Double, v = 0.0
    mutating func go(to t: Double, _ stiff: Double, _ damp: Double, _ dt: Double) { v += (stiff * (t - x) - damp * v) * dt; x += v * dt }
}

/// The voice bar of the Mac app (Flow in app/mac/Bulbul.swift), in the place of the letters: a seed that opens into
/// the ribbon while Bulbul listens, and gathers into a running pulse while it writes.
final class Silk {
    enum State { case idle, listening, writing }
    private var width = Spring(x: 44), height = Spring(x: 44), voice = Spring(x: 0), gather = Spring(x: 0), ribbon = Spring(x: 0)
    private var sharp = 0.0, loud = 0.0, tone = 0.0, phase = 0.0, speed = 0.0, pulse = 0.0, due = 0.0, last: Date?
    private var coming = [(loud: Double, sharp: Double)]()
    var state = State.idle { didSet { if state != oldValue { loud = 0; coming = [] } } }
    var calm = UIAccessibility.isReduceMotionEnabled

    func hear(_ l: [(loud: Double, sharp: Double)]) { coming += l }

    func step(_ now: Date, _ room: Double) {
        let dt = min(0.05, max(0, last.map { now.timeIntervalSince($0) } ?? 1 / 60))  // the clock may be set back
        last = now
        for _ in 0..<4 { move(dt / 4, room) }
    }

    private func move(_ dt: Double, _ room: Double) {
        due += dt * (coming.count > 8 ? 75 : 50)
        while due >= 1 { due -= 1; if !coming.isEmpty { let n = coming.removeFirst(); loud += (n.loud - loud) * 0.45; tone = n.sharp } }
        sharp += (tone - sharp) * min(1, dt * 5)
        let size: (Double, Double) = switch state { case .idle: (44, 44); case .listening: (room, 92); case .writing: (170, 58) }
        width.go(to: size.0, 210, 25, dt); height.go(to: size.1, 260, 26, dt)
        ribbon.go(to: state == .idle ? 0 : 1, 200, 28, dt)
        let target = state == .listening ? loud : 0
        voice.go(to: target, target > voice.x ? 300 : 70, target > voice.x ? 33 : 17, dt)
        gather.go(to: state == .writing ? 1 : 0, 90, 17, dt)
        speed += ((calm ? 0.4 : 1.5 + 4.2 * max(0, voice.x) + 1.5 * gather.x) - speed) * min(1, dt * 6)
        phase += dt * speed
        if gather.x > 0.02 { pulse += dt * (calm ? 0.35 : 0.95) } else { pulse = 0 }
    }

    static let crimson = Color(red: 0.84, green: 0.10, blue: 0.22), coral = Color(red: 1, green: 0.38, blue: 0.28)
    static let apricot = Color(red: 1, green: 0.70, blue: 0.46), cheek = Color(red: 1, green: 0.96, blue: 0.92)

    private static func ink(_ c: Color, _ o: Double = 1) -> CGColor { UIColor(c.opacity(o)).cgColor }
    private static let space = CGColorSpace(name: CGColorSpace.extendedSRGB)!
    private func fill(_ c: CGContext, _ p: CGPath, _ colors: [CGColor], _ at: [CGFloat]?, _ a: CGPoint, _ b: CGPoint) {
        c.saveGState(); c.addPath(p); c.clip()
        c.drawLinearGradient(CGGradient(colorsSpace: Self.space, colors: colors as CFArray, locations: at)!, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }

    func draw(_ c: CGContext, _ size: CGSize) {
        let v = max(0, voice.x), g = min(1, max(0, gather.x)), r = min(1, max(0, ribbon.x))
        let w = max(4, min(size.width - 8, width.x)), h = max(4, height.x + 3 * v)
        let box = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
        let pill = UIBezierPath(roundedRect: box, cornerRadius: min(w, h) / 2).cgPath
        let top = CGPoint(x: 0, y: box.minY), bottom = CGPoint(x: 0, y: box.maxY), dark = Self.ink(Color(red: 0.095, green: 0.05, blue: 0.05))
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: 3), blur: 14, color: UIColor.black.withAlphaComponent(0.28).cgColor)
        c.addPath(pill); c.setFillColor(dark); c.fillPath(); c.restoreGState()
        fill(c, pill, [Self.ink(Color(red: 0.20, green: 0.115, blue: 0.105)), dark], nil, top, bottom)
        if r > 0.01 {
            c.saveGState(); c.addPath(pill); c.clip(); c.setAlpha(r); c.beginTransparencyLayer(auxiliaryInfo: nil)
            silk(c, box.insetBy(dx: h * 0.34, dy: 0), v, g)
            c.endTransparencyLayer(); c.restoreGState()
        }
        fill(c, pill.copy(strokingWithWidth: 0.8, lineCap: .butt, lineJoin: .round, miterLimit: 1), [Self.ink(Self.cheek, 0.30), Self.ink(Self.cheek, 0.05)], nil, top, bottom)
    }

    private func silk(_ c: CGContext, _ box: CGRect, _ v: Double, _ g: Double) {
        guard box.width > 10 else { return }
        let n = max(32, Int(box.width / 3)), at = pulse.truncatingRemainder(dividingBy: 1) * 1.16 - 0.08
        let tall = Double(box.height) * 0.40, waves = 1.15 + 0.9 * sharp
        func body(_ x: Double) -> Double {
            let rest = pow(sin(.pi * x), 1.5), run = exp(-pow((x - at) / 0.13, 2)) * pow(sin(.pi * x), 0.4)
            return rest * (1 - g) + run * g
        }
        let swell = (0.13 + 0.95 * v) * (1 - g) + 0.62 * g
        func strand(_ k: Double, _ share: Double, _ thick: Double) -> CGPath {
            var up = [CGPoint](), down = [CGPoint]()
            for i in 0...n {
                let x = min(1, Double(i) / Double(n)), e = body(x)
                let a = 2 * .pi * waves * (1 + 0.17 * k) * (x - 0.5) - phase * (1 + 0.13 * k) + k * 1.9
                let y = (sin(a) * 0.72 + sin(a * 1.9 + phase * 0.6 + k) * 0.28 * (0.5 + sharp)) * tall * swell * share * e
                let t = 0.45 + thick * tall * e * (0.25 + swell) * (0.55 + 0.45 * sin(a * 0.5 + phase * 0.8 + k * 2.3))
                let px = box.minX + box.width * x
                up.append(CGPoint(x: px, y: box.midY + y - t)); down.append(CGPoint(x: px, y: box.midY + y + t))
            }
            let p = CGMutablePath()
            p.addLines(between: up + down.reversed())
            p.closeSubpath()
            return p
        }
        func dye(_ c: CGContext, _ p: CGPath, _ a: Color, _ b: Color, _ o: Double) {
            fill(c, p, [Self.ink(a, 0), Self.ink(a, o), Self.ink(b, o), Self.ink(a, o), Self.ink(a, 0)], [0, 0.2, 0.55, 0.82, 1], CGPoint(x: box.minX, y: 0), CGPoint(x: box.maxX, y: 0))
        }
        c.setBlendMode(.plusLighter)
        glow(c, box.insetBy(dx: 0, dy: -12)) { dye($0, strand(0, 0.9, 0.5), Self.crimson, Self.coral, 0.55 + 0.3 * v) }
        dye(c, strand(0, 1.0, 0.42), Self.crimson, Self.crimson, 0.80)
        dye(c, strand(1, 0.86, 0.32), Self.coral, Self.coral, 0.60)
        dye(c, strand(2, 0.78, 0.24), Self.apricot, Self.apricot, 0.58)
        dye(c, strand(0.5, 0.88, 0.045), Self.apricot, Self.cheek, 0.95)
    }

    /// Blurred by 7 points: drawn at half size, where that is quick.
    private func glow(_ c: CGContext, _ r: CGRect, _ paint: (CGContext) -> Void) {
        let w = Int(r.width / 2), h = Int(r.height / 2)
        guard w > 8, h > 8, let s = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue),
              let d = s.data else { return }
        s.scaleBy(x: Double(w) / r.width, y: Double(h) / r.height); s.translateBy(x: -r.minX, y: -r.minY)
        paint(s)
        var a = vImage_Buffer(data: d, height: UInt(h), width: UInt(w), rowBytes: w * 4)
        let m = UnsafeMutableRawPointer.allocate(byteCount: w * h * 4, alignment: 16); defer { m.deallocate() }
        var b = vImage_Buffer(data: m, height: UInt(h), width: UInt(w), rowBytes: w * 4)
        for _ in 0..<2 {  // two tents of 9 = a bell of 3.6 pixels = 7 points
            vImageTentConvolve_ARGB8888(&a, &b, nil, 0, 0, 9, 9, nil, vImage_Flags(kvImageBackgroundColorFill)); swap(&a, &b)
        }
        if let i = s.makeImage() { c.draw(i, in: r) }
    }
}

/// Draws the voice bar the plain way, picture by picture. In a keyboard that went to another app and back, iOS shows nothing new from
/// SwiftUI's Canvas, although it keeps drawing: the wave was blank.
final class Wave: UIView {
    private let silk: Silk
    private var link: CADisplayLink?
    var on = false {
        didSet {
            guard on != oldValue else { return }
            link?.invalidate(); link = nil
            if on { link = CADisplayLink(target: self, selector: #selector(tick)); link?.preferredFrameRateRange = .init(minimum: 60, maximum: 60, preferred: 60); link?.add(to: .main, forMode: .common) }
        }
    }
    init(_ s: Silk) { silk = s; super.init(frame: .zero); isOpaque = false; backgroundColor = .clear; contentMode = .redraw; isUserInteractionEnabled = false }
    required init?(coder _: NSCoder) { fatalError() }
    @objc private func tick() { silk.step(Date(), bounds.width - 24); setNeedsDisplay() }
    override func draw(_: CGRect) { if let c = UIGraphicsGetCurrentContext() { silk.draw(c, bounds.size) } }
}

struct Ribbon: UIViewRepresentable {
    let wave: Wave
    func makeUIView(context _: Context) -> Wave { wave }
    func updateUIView(_: Wave, context _: Context) {}
}
